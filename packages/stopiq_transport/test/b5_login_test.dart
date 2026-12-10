import 'package:stopiq_transport/src/core/firebase/firebase_providers.dart';
import 'package:stopiq_transport/src/features/driver/presentation/screens/driver_home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stopiq_transport/src/integration/erp_login_screen.dart';
import 'package:stopiq_transport/src/integration/erp_session.dart';
import 'demo_login_test.dart' show TestAuth;

class StateSession extends ErpSession {
  String? chosen;
  StateSession(ErpSessionState initial) : super(TestAuth()) {
    state = initial;
  }
  @override
  Future<void> selectScope(String key) async {
    chosen = key;
  }
}

const scopes = [
  TransportScope(
    key: 'opaque-north',
    displayName: 'Parent One',
    schoolName: 'Demo School',
    branchName: 'North',
    roles: ['parent'],
  ),
  TransportScope(
    key: 'opaque-south',
    displayName: 'Parent One',
    schoolName: 'Demo School',
    branchName: 'South',
    roles: ['parent'],
  ),
];

class OptionsApi extends SessionHttp {
  final int count;
  OptionsApi(this.count);
  @override
  Future<Map<String, dynamic>> post(
    String origin,
    String path,
    Map<String, dynamic> data, {
    String? bearer,
    String? clientType,
  }) async {
    expect(path, '/api/integrations/stopiq/v1/identity/options');
    expect(data, isEmpty);
    return {
      'identityKey': 'account',
      'scopes': scopes
          .take(count)
          .map(
            (s) => {
              'scopeKey': s.key,
              'displayName': s.displayName,
              'schoolName': s.schoolName,
              'branchName': s.branchName,
              'roles': s.roles,
            },
          )
          .toList(),
    };
  }
}

class DiscoverySession extends ErpSession {
  String? selectedKey;
  DiscoverySession(int count)
    : super(
        TestAuth(),
        api: OptionsApi(count),
        loadPreference: (_) async => 'opaque-south',
      );
  @override
  Future<void> selectScope(String key) async {
    selectedKey = key;
    state = ErpSessionState(selected: state.scopes.single);
  }
}

void main() {
  testWidgets(
    'driver screen releases protected providers when identity disappears',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            userProfileProvider.overrideWith((ref) => Stream.value(null)),
          ],
          child: const MaterialApp(home: DriverHomeScreen()),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  test(
    'single scope automatically selects; multiple scopes wait with remembered preference',
    () async {
      final single = DiscoverySession(1);
      await single.discover();
      expect(single.selectedKey, 'opaque-north');
      expect(single.state.choosing, isFalse);
      single.dispose();
      final multi = DiscoverySession(2);
      await multi.discover();
      expect(multi.selectedKey, isNull);
      expect(multi.state.choosing, isTrue);
      expect(multi.state.rememberedKey, 'opaque-south');
      multi.dispose();
    },
  );
  for (final error in [
    sessionErrorMessage('invalid_credentials', 401, '/login'),
    sessionErrorMessage('no_transport_access', 403, ''),
    sessionErrorMessage('identity_revoked', 403, ''),
    sessionErrorMessage('', 503, ''),
  ]) {
    testWidgets('one accessible error: $error', (tester) async {
      final session = StateSession(ErpSessionState(message: error));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [erpSessionProvider.overrideWith((ref) => session)],
          child: const MaterialApp(home: ErpLoginScreen()),
        ),
      );
      expect(find.text(error), findsOneWidget);
      await tester.tap(find.text('Phone'));
      await tester.pumpAndSettle();
      expect(find.text(error), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  }
  testWidgets('fresh login has no revocation banner', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          erpSessionProvider.overrideWith(
            (ref) => StateSession(const ErpSessionState()),
          ),
        ],
        child: const MaterialApp(home: ErpLoginScreen()),
      ),
    );
    expect(find.textContaining('revoked'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'named multi-scope chooser remembers preference without exposing handles',
    (tester) async {
      final session = StateSession(
        const ErpSessionState(
          scopes: scopes,
          choosing: true,
          rememberedKey: 'opaque-south',
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [erpSessionProvider.overrideWith((ref) => session)],
          child: const MaterialApp(home: ErpLoginScreen()),
        ),
      );
      expect(find.text('Demo School · North'), findsOneWidget);
      expect(find.text('Demo School · South'), findsOneWidget);
      expect(find.textContaining('opaque-'), findsNothing);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      await tester.tap(find.text('Demo School · North'));
      expect(session.chosen, 'opaque-north');
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('small screen and enlarged text scroll with keyboard', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 500));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          erpSessionProvider.overrideWith(
            (ref) => StateSession(const ErpSessionState()),
          ),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.6),
              viewInsets: const EdgeInsets.only(bottom: 200),
            ),
            child: child!,
          ),
          home: const ErpLoginScreen(),
        ),
      ),
    );
    await tester.ensureVisible(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
