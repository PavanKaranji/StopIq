import 'package:stopiq_transport/src/integration/tenant_context.dart';
import 'package:flutter/material.dart';
import 'package:stopiq_transport/src/features/driver/presentation/attendance_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stopiq_transport/src/core/theme/theme_providers.dart';
import 'package:stopiq_transport/src/core/design/app_theme.dart';
import 'package:stopiq_transport/src/core/design/design_tokens.dart';
import 'package:stopiq_transport/src/core/widgets/app_button.dart';
import 'package:stopiq_transport/src/operations/screens.dart';
import 'package:stopiq_transport/src/operations/strings.dart';
import 'package:stopiq_transport/src/notifications/notification_screens.dart';

void main() {
  test(
    'M6 mounted adapter reads transport namespace and preserves host role',
    () {
      final claims = {
        'role': 'teacher',
        'transport': {
          'tenantId': 'tenant',
          'branchId': 'branch',
          'role': 'driver',
        },
      };
      expect(TenantContext.fromClaims('uid', claims).role, 'driver');
      expect(claims['role'], 'teacher');
      expect(
        () => TenantContext.fromClaims('uid', {
          'role': 'driver',
          'tenantId': 't',
          'branchId': 'b',
          'transport': null,
        }),
        throwsStateError,
      );
    },
  );
  testWidgets('M6 system health shows server metrics and handles large text', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          operationsApiProvider.overrideWithValue(
            (name, data) async => {
              'lastSyncAt': null,
              'backlog': 12,
              'oldestBacklogSeconds': 120,
              'failedSends24h': 2,
              'staleTrips': 1,
              'truncated': true,
            },
          ),
        ],
        child: const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(2)),
            child: SystemHealthScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Queued deliveries'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  test('driver PM preview uses PM order/time and reversed geometry', () {
    final a = {
      'stopId': 'a',
      'name': 'A',
      'sequence': 1,
      'lat': 13.0,
      'lng': 77.0,
      'scheduledTime': '08:00',
    };
    final b = {...a, 'stopId': 'b', 'name': 'B', 'sequence': 2};
    final data = {
      'routeId': 'r',
      'schoolId': 'b',
      'name': 'Route',
      'polyline': [
        {'lat': 13.0, 'lng': 77.0},
        {'lat': 14.0, 'lng': 78.0},
      ],
      'stops': [a, b],
      'pmStops': [
        {...b, 'sequence': 1, 'scheduledTime': '16:00'},
        {...a, 'sequence': 2, 'scheduledTime': '16:10'},
      ],
    };
    expect(routeForDirection(data, 'pickup').stops.first.stopId, 'a');
    final pm = routeForDirection(data, 'drop');
    expect(pm.stops.first.stopId, 'b');
    expect(pm.stops.first.scheduledTime, '16:00');
    expect(pm.polyline.first['lat'], 14);
  });

  test('every M5 label has English and Kannada text', () {
    for (final entry in words.entries) {
      expect(entry.value.length, 2, reason: entry.key);
      expect(entry.value.every((v) => v.trim().isNotEmpty), true);
      expect(
        entry.value[1],
        matches(RegExp(r'[\u0C80-\u0CFF]')),
        reason: entry.key,
      );
    }
  });
  test('action colours and body text meet 4.5:1 contrast', () {
    double ratio(Color a, Color b) {
      final l = [a.computeLuminance(), b.computeLuminance()]..sort();
      return (l[1] + 0.05) / (l[0] + 0.05);
    }

    for (final bg in [AppColors.actionBackground, AppColors.dangerBackground]) {
      expect(ratio(Colors.white, bg), greaterThanOrEqualTo(4.5));
    }
    expect(
      ratio(AppColorsLight.textSecondary, AppColorsLight.bgPrimary),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      ratio(AppColorsDark.textSecondary, AppColorsDark.bgPrimary),
      greaterThanOrEqualTo(4.5),
    );
  });
  Future<void> mount(
    WidgetTester tester,
    Widget child,
    OperationsCall call, {
    String language = 'en',
  }) async {
    SharedPreferences.setMockInitialValues({'transportLanguage': language});
    final prefs = await SharedPreferences.getInstance();
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          operationsApiProvider.overrideWithValue(call),
          notificationInboxProvider.overrideWith((ref) => Stream.value([])),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: child,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('admin home is scrollable at 200% text scale in Kannada', (
    tester,
  ) async {
    await mount(
      tester,
      const OperationsHome(),
      (n, d) async => {},
      language: 'kn',
    );
    expect(find.text(tr('operations', 'kn')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(GridView), const Offset(0, -550));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'parent resolves contact and paginated child history with 48dp actions',
    (tester) async {
      final requests = <Map<String, dynamic>>[];
      await mount(tester, const ParentOperationsScreen(studentId: 'child'), (
        name,
        data,
      ) async {
        requests.add({'name': name, ...data});
        if (name == 'transportContact') {
          return {
            'vehicleNumber': 'KA-01',
            'driverFirstName': 'Ravi',
            'officePhone': '+918000000000',
            'driverPhone': '',
          };
        }
        return {
          'items': [
            {
              'id': 'trip',
              'startedAt': '2026-11-29',
              'attendance': {
                'status': 'deboarded',
                'boardedAt': '08:10',
                'deboardedAt': '08:40',
              },
            },
          ],
          'nextCursor': null,
        };
      });
      expect(requests.every((r) => r['studentId'] == 'child'), true);
      expect(find.text('KA-01 · Ravi'), findsOneWidget);
      expect(find.textContaining('Dropped'), findsOneWidget);
      expect(tester.takeException(), isNull);
      for (final element in find.byType(IconButton).evaluate()) {
        final box = element.renderObject as RenderBox;
        expect(box.size.height, greaterThanOrEqualTo(48));
      }
    },
  );
  testWidgets('parent failure is visible and no fabricated trip is shown', (
    tester,
  ) async {
    await mount(
      tester,
      const ParentOperationsScreen(studentId: 'child'),
      (name, data) async => throw StateError('offline'),
    );
    expect(find.textContaining('offline'), findsOneWidget);
    expect(find.byType(ListTile), findsNothing);
  });
  testWidgets('driver action handles 200% text scaling and 48dp minimum', (
    tester,
  ) async {
    await mount(
      tester,
      Scaffold(
        body: AppButton(label: tr('summary', 'kn'), onPressed: () {}),
      ),
      (n, d) async => {},
    );
    expect(
      tester.getSize(find.byType(ElevatedButton)).height,
      greaterThanOrEqualTo(48),
    );
    expect(tester.takeException(), isNull);
  });
}
