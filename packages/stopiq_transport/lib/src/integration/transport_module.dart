import '../notifications/notification_lifecycle.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'tenant_context.dart';
import '../core/firebase/firebase_providers.dart';
import '../core/theme/theme_providers.dart';
import '../features/admin/presentation/screens/admin_dashboard_screen.dart';
import '../features/driver/presentation/screens/driver_home_screen.dart';
import '../features/parent/presentation/screens/parent_home_screen.dart';

/// Mount beneath the host MaterialApp/Navigator. Firebase remains host-owned.
class TransportModuleScope extends StatefulWidget {
  final FirebaseApp app;
  final TenantAuthAdapter authAdapter;
  final SharedPreferences preferences;
  final String databaseUrl;
  final Widget child;
  final void Function(String)? onNotificationNavigate;
  const TransportModuleScope({
    super.key,
    required this.app,
    required this.authAdapter,
    required this.preferences,
    required this.databaseUrl,
    this.onNotificationNavigate,
    this.child = const TransportHome(),
  });
  @override
  State<TransportModuleScope> createState() => _TransportModuleScopeState();
}

class _TransportModuleScopeState extends State<TransportModuleScope> {
  late ProviderContainer container;
  @override
  void initState() {
    super.initState();
    container = createContainer();
  }

  @override
  void didUpdateWidget(covariant TransportModuleScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.app != widget.app ||
        oldWidget.authAdapter != widget.authAdapter ||
        oldWidget.databaseUrl != widget.databaseUrl ||
        oldWidget.preferences != widget.preferences ||
        oldWidget.onNotificationNavigate != widget.onNotificationNavigate) {
      container.dispose();
      container = createContainer();
    }
  }

  @override
  void dispose() {
    container.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => UncontrolledProviderScope(
    container: container,
    child: NotificationLifecycle(child: widget.child),
  );
  ProviderContainer createContainer() => ProviderContainer(
    overrides: [
      if (widget.onNotificationNavigate != null)
        notificationNavigateProvider.overrideWithValue(
          widget.onNotificationNavigate!,
        ),
      firebaseAuthProvider.overrideWithValue(
        FirebaseAuth.instanceFor(app: widget.app),
      ),
      firestoreProvider.overrideWithValue(
        FirebaseFirestore.instanceFor(app: widget.app, databaseId: 'transport'),
      ),
      functionsProvider.overrideWithValue(
        FirebaseFunctions.instanceFor(app: widget.app),
      ),
      realtimeProvider.overrideWithValue(
        FirebaseDatabase.instanceFor(
          app: widget.app,
          databaseURL: widget.databaseUrl,
        ),
      ),
      tenantAuthAdapterProvider.overrideWithValue(widget.authAdapter),
      sharedPreferencesProvider.overrideWithValue(widget.preferences),
    ],
  );
}

class TransportHome extends ConsumerWidget {
  const TransportHome({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(userProfileProvider)
      .when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) =>
            Center(child: Text('Transport access unavailable: $error')),
        data: (profile) {
          if (profile == null) {
            return const Center(
              child: Text('Sign in to VidyaNexus to open transport.'),
            );
          }
          return switch (profile.role) {
            'transport_admin' => const AdminDashboardScreen(),
            'driver' => const DriverHomeScreen(),
            'parent' => const ParentHomeScreen(),
            _ => const Center(child: Text('Transport role required.')),
          };
        },
      );
}
