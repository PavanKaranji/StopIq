import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stopiq_transport/src/integration/erp_login_screen.dart';
import 'package:stopiq_transport/src/integration/erp_session.dart';
import 'package:stopiq_transport/src/integration/local_demo.dart';
import 'package:stopiq_transport/src/integration/tenant_context.dart';

class PhoneProvider extends Fake implements UserInfo {
  @override
  String get providerId => 'phone';
}

class TestTokenResult extends Fake implements IdTokenResult {
  @override
  final Map<String, dynamic> claims;
  TestTokenResult(this.claims);
}

class ProofUser extends Fake implements User {
  final Map<String, dynamic> claims;
  ProofUser(this.claims);
  @override
  String get uid => 'phone-proof';
  @override
  List<UserInfo> get providerData =>
      claims['firebase'] is Map &&
          (claims['firebase'] as Map)['sign_in_provider'] == 'phone'
      ? [PhoneProvider()]
      : [];
  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async =>
      'phone-proof-token';
  @override
  Future<IdTokenResult> getIdTokenResult([bool forceRefresh = false]) async =>
      TestTokenResult(claims);
}

class OfflinePhoneUser extends ProofUser {
  OfflinePhoneUser(super.claims);
  @override
  Future<IdTokenResult> getIdTokenResult([bool forceRefresh = false]) async =>
      throw FirebaseAuthException(code: 'network-request-failed');
}

class Credential extends Fake implements UserCredential {}

class TestAuth extends Fake implements FirebaseAuth {
  User? user;
  String? customToken;
  int signOuts = 0;
  @override
  User? get currentUser => user;
  @override
  Future<void> signOut() async {
    signOuts++;
    user = null;
  }

  @override
  Future<UserCredential> signInWithCustomToken(String token) async {
    customToken = token;
    return Credential();
  }
}

class RecordingApi extends SessionHttp {
  String? path, bearer;
  Map<String, dynamic>? data;
  @override
  Future<Map<String, dynamic>> post(
    String origin,
    String path,
    Map<String, dynamic> data, {
    String? bearer,
    String? clientType,
  }) async {
    this.path = path;
    this.data = data;
    this.bearer = bearer;
    return {'uid': 'vn_driver1', 'customToken': 'transport-token'};
  }
}

class FormSession extends ErpSession {
  String? sentPhone, verifiedCode;
  FormSession() : super(TestAuth());
  @override
  Future<void> sendCode(String phone) async {
    sentPhone = phone;
  }

  @override
  Future<void> verifyCode(String code) async {
    verifiedCode = code;
  }
}

void main() {
  const rawPhone = <String, dynamic>{
    'firebase': {'sign_in_provider': 'phone'},
  };
  test(
    'raw phone OTP identity reproduces missing scope; recovery clears only the proof',
    () async {
      expect(
        () => TenantContext.fromClaims('phone-proof', rawPhone),
        throwsStateError,
      );
      final auth = TestAuth()..user = ProofUser(rawPhone);
      expect(await clearLegacyPhoneProof(auth), isTrue);
      expect(auth.signOuts, 1);
      expect(auth.currentUser, isNull);
    },
  );
  test('offline recovery never signs out a cached phone session', () async {
    final auth = TestAuth()..user = OfflinePhoneUser(rawPhone);
    expect(await clearLegacyPhoneProof(auth), isFalse);
    expect(auth.signOuts, 0);
  });
  test(
    'recovery preserves scoped phone and custom transport sessions',
    () async {
      for (final claims in [
        {
          ...rawPhone,
          'tenantId': demoTenantId,
          'branchId': demoNorthBranchId,
          'role': 'driver',
        },
        {
          'firebase': {'sign_in_provider': 'custom'},
          'transport': {
            'tenantId': demoTenantId,
            'branchId': demoNorthBranchId,
            'role': 'driver',
          },
        },
      ]) {
        final auth = TestAuth()..user = ProofUser(claims);
        expect(await clearLegacyPhoneProof(auth), isFalse);
        expect(auth.signOuts, 0);
        expect(auth.currentUser, isNotNull);
      }
    },
  );
  test(
    'driver exchange sends exact demo tenant/branch and phone proof before custom sign-in',
    () async {
      final main = TestAuth(),
          proof = TestAuth()..user = ProofUser(rawPhone),
          api = RecordingApi();
      await exchangeDriverSession(
        main,
        demoTenantId,
        demoNorthBranchId,
        phoneProof: proof,
        api: api,
      );
      expect(api.path, '/stopiqExchangeDriverPhone');
      expect(api.data, {
        'tenantId': demoTenantId,
        'branchId': demoNorthBranchId,
      });
      expect(api.bearer, 'phone-proof-token');
      expect(main.customToken, 'transport-token');
      expect(proof.currentUser?.uid, 'phone-proof');
      api.client.close();
    },
  );
  test(
    'explicit local demo enables the ERP flow; non-demo default stays off',
    () {
      expect(
        erpAccessEnabled,
        localDemoEnabled || const bool.fromEnvironment('STOPIQ_ACCESS_ENABLED'),
      );
    },
  );
  testWidgets(
    'driver form sends documented phone/code with visible tenant and branch',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final session = FormSession();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [erpSessionProvider.overrideWith((ref) => session)],
          child: const MaterialApp(home: ErpLoginScreen()),
        ),
      );
      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Driver — phone verification').last);
      await tester.pumpAndSettle();
      Finder field(String label) => find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == label,
      );
      if (localDemoEnabled) {
        expect(
          tester.widget<TextField>(field('Tenant ID')).controller!.text,
          demoTenantId,
        );
        expect(
          tester.widget<TextField>(field('Branch ID')).controller!.text,
          demoNorthBranchId,
        );
      } else {
        await tester.enterText(field('Tenant ID'), demoTenantId);
        await tester.enterText(field('Branch ID'), demoNorthBranchId);
      }
      await tester.enterText(
        field('Phone including country code'),
        '+15555550101',
      );
      await tester.tap(find.text('Send SMS code'));
      await tester.pumpAndSettle();
      await tester.enterText(field('SMS code'), '123456');
      await tester.tap(find.text('Verify and sign in'));
      await tester.pumpAndSettle();
      expect(session.sentPhone, '+15555550101');
      expect(session.verifiedCode, '123456');
      expect(session.tenantId, demoTenantId);
      expect(session.branchId, demoNorthBranchId);
      expect(session.mode, 'driver');
      if (localDemoEnabled) {
        await tester.tap(find.byType(DropdownButtonFormField<String>).last);
        await tester.pumpAndSettle();
        await tester.tap(
          find.text('South — driver 3, parents 7–9, transport2').last,
        );
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(field('Branch ID')).controller!.text,
          demoSouthBranchId,
        );
      }
      await tester.pumpWidget(const SizedBox());
    },
  );
}
