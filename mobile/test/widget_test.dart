import 'package:stopiq_transport/src/notifications/notification_screens.dart';
import 'package:stopiq_transport/src/notifications/notification_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stopiq_transport/src/app.dart';
import 'package:stopiq_transport/src/core/firebase/firebase_providers.dart';
import 'package:stopiq_transport/src/core/models/user_profile.dart';
import 'package:stopiq_transport/src/core/theme/theme_providers.dart';
import 'package:stopiq_transport/src/features/auth/data/auth_repository.dart';
import 'package:stopiq_transport/src/features/auth/presentation/auth_providers.dart';
import 'package:stopiq_transport/src/features/admin/presentation/admin_providers.dart';
import 'package:stopiq_transport/src/features/admin/presentation/fleet_providers.dart';
import 'package:stopiq_transport/src/features/driver/data/driver_repository.dart';
import 'package:stopiq_transport/src/features/driver/presentation/driver_providers.dart';
import 'package:stopiq_transport/src/features/driver/presentation/attendance_providers.dart';
import 'package:stopiq_transport/src/features/parent/presentation/parent_providers.dart';

class TestNotificationClient extends NotificationClient {
  TestNotificationClient(super.ref);
  @override
  bool get supported => false;
}

class FakeUser extends Fake implements User {
  @override
  String get uid => 'user123';
  @override
  String get email => 'test@school.com';
}

class FakeUserCredential extends Fake implements UserCredential {}

class FakeAuthRepository extends Fake implements AuthRepository {
  @override
  User? get currentUser => null;

  @override
  Future<UserCredential> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    return FakeUserCredential();
  }
}

class FakeDriverRepository extends Fake implements DriverRepository {
  @override
  Stream<DriverConfig> watchConfig() {
    return Stream.value(DriverConfig.defaultConfig());
  }

  @override
  Future<void> updateBusStatus(String status) async {}

  @override
  Future<void> updateBusLocation({
    required double lat,
    required double lng,
    required String status,
    required int estimatedDelayMinutes,
  }) async {}

  @override
  Future<void> sendHeartbeat({required String status}) async {}

  @override
  Stream<Map<String, Map<String, dynamic>>> watchTripAttendance(String tripId) {
    return Stream.value({});
  }
}

void main() {
  // Initialize mock preferences for testing
  SharedPreferences.setMockInitialValues({});

  testWidgets('GoRouter redirects unauthenticated user to /login', (
    WidgetTester tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          notificationInboxProvider.overrideWith((ref) => Stream.value([])),
          notificationClientProvider.overrideWith(
            (ref) => TestNotificationClient(ref),
          ),
          parentChildrenProvider.overrideWith((ref) => Stream.value([])),
          activeBusLocationStreamProvider(
            '',
          ).overrideWith((ref) => Stream.value(null)),
          parentEtasStreamProvider('').overrideWith((ref) => Stream.value([])),
          sharedPreferencesProvider.overrideWithValue(prefs),
          authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
          authStateChangesProvider.overrideWith((ref) => Stream.value(null)),
          userProfileProvider.overrideWith((ref) => Stream.value(null)),
          adminRoutesStreamProvider.overrideWith((ref) => Stream.value([])),
          adminBusesStreamProvider.overrideWith((ref) => Stream.value([])),
          adminStudentsStreamProvider.overrideWith((ref) => Stream.value([])),
          adminDriversStreamProvider.overrideWith((ref) => Stream.value([])),
          adminParentsStreamProvider.overrideWith((ref) => Stream.value([])),
          driverRepositoryProvider.overrideWithValue(FakeDriverRepository()),
          driverStudentsProvider.overrideWith((ref) => Stream.value([])),
          driverAssignedBusProvider.overrideWith((ref) => Stream.value(null)),
          driverRouteProvider.overrideWith((ref) => Stream.value(null)),
          tripAttendanceProvider.overrideWith((ref) => Stream.value({})),
          activeBusLocationStreamProvider(
            'bus_1',
          ).overrideWith((ref) => Stream.value(null)),
          parentEtasStreamProvider(
            'bus_1',
          ).overrideWith((ref) => Stream.value([])),
          parentOverridesProvider.overrideWith((ref) => Stream.value([])),
          adminActiveBusesStreamProvider.overrideWith(
            (ref) => Stream.value([]),
          ),
          adminPendingOverridesStreamProvider.overrideWith(
            (ref) => Stream.value([]),
          ),
        ],
        child: const StopIQApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Verify we are on the login screen
    expect(find.text('Demo configuration required'), findsOneWidget);
    expect(find.textContaining('config/demo.android.json'), findsOneWidget);
    expect(find.text('Email Address'), findsNothing);
  });

  testWidgets('GoRouter redirects driver to /driver home screen', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final prefs = await SharedPreferences.getInstance();
    final mockUser = FakeUser();
    final mockProfile = UserProfile(
      uid: 'user123',
      email: 'driver@school.com',
      name: 'Ramesh K',
      role: 'driver',
      schoolId: 'branchA',
      tenantId: 'tenantA',
      branchId: 'branchA',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          notificationInboxProvider.overrideWith((ref) => Stream.value([])),
          notificationClientProvider.overrideWith(
            (ref) => TestNotificationClient(ref),
          ),
          parentChildrenProvider.overrideWith((ref) => Stream.value([])),
          activeBusLocationStreamProvider(
            '',
          ).overrideWith((ref) => Stream.value(null)),
          parentEtasStreamProvider('').overrideWith((ref) => Stream.value([])),
          sharedPreferencesProvider.overrideWithValue(prefs),
          authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
          authStateChangesProvider.overrideWith(
            (ref) => Stream.value(mockUser),
          ),
          userProfileProvider.overrideWith((ref) => Stream.value(mockProfile)),
          adminRoutesStreamProvider.overrideWith((ref) => Stream.value([])),
          adminBusesStreamProvider.overrideWith((ref) => Stream.value([])),
          adminStudentsStreamProvider.overrideWith((ref) => Stream.value([])),
          adminDriversStreamProvider.overrideWith((ref) => Stream.value([])),
          adminParentsStreamProvider.overrideWith((ref) => Stream.value([])),
          driverRepositoryProvider.overrideWithValue(FakeDriverRepository()),
          driverStudentsProvider.overrideWith((ref) => Stream.value([])),
          driverAssignedBusProvider.overrideWith((ref) => Stream.value(null)),
          driverRouteProvider.overrideWith((ref) => Stream.value(null)),
          tripAttendanceProvider.overrideWith((ref) => Stream.value({})),
          activeBusLocationStreamProvider(
            'bus_1',
          ).overrideWith((ref) => Stream.value(null)),
          parentEtasStreamProvider(
            'bus_1',
          ).overrideWith((ref) => Stream.value([])),
          parentOverridesProvider.overrideWith((ref) => Stream.value([])),
          adminActiveBusesStreamProvider.overrideWith(
            (ref) => Stream.value([]),
          ),
          adminPendingOverridesStreamProvider.overrideWith(
            (ref) => Stream.value([]),
          ),
        ],
        child: const StopIQApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Verify we are on the Driver Home Screen
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Image &&
            w.image is AssetImage &&
            ((w.image as AssetImage).assetName ==
                    'packages/stopiq_transport/assets/images/AppBarImg.png' ||
                (w.image as AssetImage).assetName ==
                    'packages/stopiq_transport/assets/images/AppBarLight.png'),
      ),
      findsWidgets,
    );
    expect(find.text('Bus No.'), findsOneWidget);
    expect(find.text('No bus assigned'), findsOneWidget);
    expect(find.text('Today\'s Schedule'), findsOneWidget);
  });

  testWidgets('GoRouter redirects admin to /admin dashboard', (
    WidgetTester tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final mockUser = FakeUser();
    final mockProfile = UserProfile(
      uid: 'user123',
      email: 'admin@school.com',
      name: 'Admin User',
      role: 'transport_admin',
      schoolId: 'branchA',
      tenantId: 'tenantA',
      branchId: 'branchA',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          notificationInboxProvider.overrideWith((ref) => Stream.value([])),
          notificationClientProvider.overrideWith(
            (ref) => TestNotificationClient(ref),
          ),
          parentChildrenProvider.overrideWith((ref) => Stream.value([])),
          activeBusLocationStreamProvider(
            '',
          ).overrideWith((ref) => Stream.value(null)),
          parentEtasStreamProvider('').overrideWith((ref) => Stream.value([])),
          sharedPreferencesProvider.overrideWithValue(prefs),
          authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
          authStateChangesProvider.overrideWith(
            (ref) => Stream.value(mockUser),
          ),
          userProfileProvider.overrideWith((ref) => Stream.value(mockProfile)),
          adminRoutesStreamProvider.overrideWith((ref) => Stream.value([])),
          adminBusesStreamProvider.overrideWith((ref) => Stream.value([])),
          adminStudentsStreamProvider.overrideWith((ref) => Stream.value([])),
          adminDriversStreamProvider.overrideWith((ref) => Stream.value([])),
          adminParentsStreamProvider.overrideWith((ref) => Stream.value([])),
          driverRepositoryProvider.overrideWithValue(FakeDriverRepository()),
          driverStudentsProvider.overrideWith((ref) => Stream.value([])),
          driverAssignedBusProvider.overrideWith((ref) => Stream.value(null)),
          driverRouteProvider.overrideWith((ref) => Stream.value(null)),
          tripAttendanceProvider.overrideWith((ref) => Stream.value({})),
          activeBusLocationStreamProvider(
            'bus_1',
          ).overrideWith((ref) => Stream.value(null)),
          parentEtasStreamProvider(
            'bus_1',
          ).overrideWith((ref) => Stream.value([])),
          parentOverridesProvider.overrideWith((ref) => Stream.value([])),
          adminActiveBusesStreamProvider.overrideWith(
            (ref) => Stream.value([]),
          ),
          adminPendingOverridesStreamProvider.overrideWith(
            (ref) => Stream.value([]),
          ),
        ],
        child: const StopIQApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Verify we are on the Admin Dashboard Screen
    expect(find.text('Transport operations'), findsOneWidget);
    expect(find.text('Live fleet'), findsOneWidget);
    expect(find.text('Student assignment'), findsOneWidget);
    expect(find.text('Vehicles'), findsOneWidget);
  });

  testWidgets('GoRouter redirects parent to /parent home screen', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final prefs = await SharedPreferences.getInstance();
    final mockUser = FakeUser();
    final mockProfile = UserProfile(
      uid: 'user123',
      email: 'parent@school.com',
      name: 'Parent User',
      role: 'parent',
      schoolId: 'branchA',
      tenantId: 'tenantA',
      branchId: 'branchA',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          notificationInboxProvider.overrideWith((ref) => Stream.value([])),
          notificationClientProvider.overrideWith(
            (ref) => TestNotificationClient(ref),
          ),
          parentChildrenProvider.overrideWith((ref) => Stream.value([])),
          activeBusLocationStreamProvider(
            '',
          ).overrideWith((ref) => Stream.value(null)),
          parentEtasStreamProvider('').overrideWith((ref) => Stream.value([])),
          sharedPreferencesProvider.overrideWithValue(prefs),
          authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
          authStateChangesProvider.overrideWith(
            (ref) => Stream.value(mockUser),
          ),
          userProfileProvider.overrideWith((ref) => Stream.value(mockProfile)),
          adminRoutesStreamProvider.overrideWith((ref) => Stream.value([])),
          adminBusesStreamProvider.overrideWith((ref) => Stream.value([])),
          adminStudentsStreamProvider.overrideWith((ref) => Stream.value([])),
          adminDriversStreamProvider.overrideWith((ref) => Stream.value([])),
          adminParentsStreamProvider.overrideWith((ref) => Stream.value([])),
          driverRepositoryProvider.overrideWithValue(FakeDriverRepository()),
          driverStudentsProvider.overrideWith((ref) => Stream.value([])),
          driverAssignedBusProvider.overrideWith((ref) => Stream.value(null)),
          driverRouteProvider.overrideWith((ref) => Stream.value(null)),
          tripAttendanceProvider.overrideWith((ref) => Stream.value({})),
          activeBusLocationStreamProvider(
            'bus_1',
          ).overrideWith((ref) => Stream.value(null)),
          parentEtasStreamProvider(
            'bus_1',
          ).overrideWith((ref) => Stream.value([])),
          parentOverridesProvider.overrideWith((ref) => Stream.value([])),
          adminActiveBusesStreamProvider.overrideWith(
            (ref) => Stream.value([]),
          ),
          adminPendingOverridesStreamProvider.overrideWith(
            (ref) => Stream.value([]),
          ),
        ],
        child: const StopIQApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Verify we are on the Parent Home Screen
    expect(find.text('No children assigned to transport.'), findsOneWidget);
  });
}
