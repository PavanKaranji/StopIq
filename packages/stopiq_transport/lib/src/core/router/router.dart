import '../../integration/erp_session.dart';
import '../../integration/demo_setup_screen.dart';
import '../../integration/erp_login_screen.dart';
import '../../notifications/notification_trip_screen.dart';
import '../../notifications/notification_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:stopiq_transport/src/core/firebase/firebase_providers.dart';
import 'package:stopiq_transport/src/core/router/route_notifier.dart';
import 'package:stopiq_transport/src/features/admin/presentation/screens/admin_dashboard_screen.dart';
import 'package:stopiq_transport/src/features/admin/presentation/screens/admin_fleet_dashboard_screen.dart';
import 'package:stopiq_transport/src/features/driver/presentation/screens/driver_home_screen.dart';
import 'package:stopiq_transport/src/features/parent/presentation/screens/parent_home_screen.dart';
import 'package:stopiq_transport/src/features/auth/presentation/screens/login_screen.dart';
import 'package:stopiq_transport/src/integration/session_end.dart';

import '../../operations/screens.dart';

/// Configures application routes and role-based guards.
final routerProvider = Provider<GoRouter>((ref) {
  final notifier = ref.watch(routerNotifierProvider);

  return GoRouter(
    initialLocation: '/',
    refreshListenable: notifier,
    redirect: (context, state) {
      final authState = ref.read(authStateChangesProvider);
      final profileState = ref.read(userProfileProvider);

      final isLoggedIn = authState.value != null;
      final isLoggingIn = state.matchedLocation == '/login';

      // A terminal Auth failure must end the session and leave protected
      // routes immediately. RouterNotifier performs local sign-out and cleanup.
      if ((authState.hasError && isEndedFirebaseSession(authState.error!)) ||
          (profileState.hasError &&
              isEndedFirebaseSession(profileState.error!))) {
        return isLoggingIn ? null : '/login';
      }

      // Never offer the legacy Firebase-only login for the ERP demo.
      if (useEmulators &&
          !erpAccessEnabled &&
          (!isLoggedIn || profileState.hasError)) {
        return isLoggingIn ? null : '/login';
      }

      // 1. Not Logged In -> Redirect to /login
      if (!isLoggedIn) {
        return isLoggingIn ? null : '/login';
      }

      // 2. Logged In, profile is loading -> Stay on current page or wait
      if (profileState.hasError) {
        return state.matchedLocation == '/' ? null : '/';
      }
      if (profileState.isLoading) {
        return null;
      }

      final profile = profileState.value;

      // 3. Logged In, but no profile document found yet.
      // Don't redirect to /login — that creates a loop for phone users.
      // Stay on root '/' which shows a loading spinner while the profile loads
      // or while the admin sets up the account.
      if (profile == null) {
        return isLoggingIn || state.matchedLocation == '/' ? null : '/';
      }

      final role = profile.role;
      final matchedPath = state.matchedLocation;

      // Determine home route based on role
      String homeRoute;
      switch (role) {
        case 'transport_admin':
          homeRoute = '/admin';
          break;
        case 'driver':
          homeRoute = '/driver';
          break;
        case 'parent':
          homeRoute = '/parent';
          break;
        default:
          // Unknown role — sign out to prevent soft-lock
          ref.read(firebaseAuthProvider).signOut();
          return '/login';
      }

      // 4. If logged in and at /login or root /, go to their designated home route
      if (isLoggingIn || matchedPath == '/') {
        return homeRoute;
      }

      // 5. Role guarding: block illegal route access
      if (matchedPath.startsWith('/admin') && role != 'transport_admin') {
        return homeRoute;
      }
      if (matchedPath.startsWith('/driver') && role != 'driver') {
        return homeRoute;
      }
      if (matchedPath.startsWith('/parent') && role != 'parent') {
        return homeRoute;
      }

      // Allow navigation
      return null;
    },
    routes: [
      GoRoute(
        path: '/parent/trips/:tripId',
        builder: (context, state) => NotificationTripScreen(
          tripId: state.pathParameters['tripId']!,
          studentId: state.uri.queryParameters['child'] ?? '',
        ),
      ),
      GoRoute(
        path: '/notifications',
        builder: (context, state) => const NotificationInboxScreen(),
      ),
      GoRoute(
        path: '/notifications/settings',
        builder: (context, state) => const NotificationSettingsScreen(),
      ),
      GoRoute(
        path: '/admin/broadcast',
        builder: (context, state) => const BroadcastScreen(),
      ),
      GoRoute(
        path: '/admin/notifications/:eventKey',
        builder: (context, state) => NotificationDetailScreen(
          eventKey: state.pathParameters['eventKey']!,
        ),
      ),
      GoRoute(
        path: '/login',
        builder: (context, state) => erpAccessEnabled
            ? const ErpLoginScreen()
            : useEmulators
            ? const DemoSetupScreen()
            : const LoginScreen(),
      ),
      GoRoute(
        path: '/driver',
        builder: (context, state) => const DriverHomeScreen(),
      ),
      GoRoute(
        path: '/admin',
        builder: (context, state) => const AdminDashboardScreen(),
        routes: [
          GoRoute(
            path: 'fleet',
            builder: (context, state) => const AdminFleetDashboardScreen(),
          ),
          GoRoute(
            path: 'setup',
            builder: (context, state) => const OperationsScreen(kind: 'buses'),
          ),
        ],
      ),
      GoRoute(
        path: '/parent',
        builder: (context, state) => const ParentHomeScreen(),
      ),
      // Fallback fallback root route to handle redirect calculation
      GoRoute(
        path: '/',
        builder: (context, state) => Consumer(
          builder: (context, ref, _) {
            final profile = ref.watch(userProfileProvider);
            return Scaffold(
              body: Center(
                child: profile.hasError
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'We couldn’t load your account. Check your connection and try again.',
                            textAlign: TextAlign.center,
                          ),
                          TextButton(
                            onPressed: () =>
                                ref.read(firebaseAuthProvider).signOut(),
                            child: const Text('Sign out'),
                          ),
                        ],
                      )
                    : const CircularProgressIndicator(),
              ),
            );
          },
        ),
      ),
    ],
  );
});
