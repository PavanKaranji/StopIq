import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stopiq_transport/src/features/auth/data/auth_repository.dart';
import 'package:stopiq_transport/src/features/auth/presentation/auth_providers.dart';
import 'package:stopiq_transport/src/integration/session_end.dart';
import 'package:stopiq_transport/src/notifications/pending_unregister.dart';

import 'demo_login_test.dart' show ProofUser, TestAuth;

void main() {
  group('terminal Firebase session errors', () {
    for (final code in [
      'invalid-refresh-token',
      'user-not-found',
      'user-disabled',
      'id-token-revoked',
      'user-token-expired',
      'token-expired',
      'session-expired',
      'invalid-user-token',
    ]) {
      test('$code ends the session with a safe message', () {
        final error = FirebaseAuthException(code: code);
        expect(isEndedFirebaseSession(error), isTrue);
        expect(endedSessionMessage(error), isNot(contains('[')));
        expect(endedSessionMessage(error), isNot(contains(code)));
      });
    }

    test('native INVALID_REFRESH_TOKEN platform error is terminal', () {
      final error = PlatformException(
        code: 'unknown',
        message: 'An internal error has occurred. [ INVALID_REFRESH_TOKEN ]',
      );
      expect(isEndedFirebaseSession(error), isTrue);
      expect(
        endedSessionMessage(error),
        'Your session expired. Sign in again.',
      );
    });

    test('unknown platform code with no message is not terminal', () {
      expect(
        isEndedFirebaseSession(PlatformException(code: 'unknown')),
        isFalse,
      );
    });

    for (final code in [
      'network-request-failed',
      'wrong-password',
      'too-many-requests',
      'unknown',
    ]) {
      test('$code does not clear a potentially recoverable session', () {
        expect(
          isEndedFirebaseSession(FirebaseAuthException(code: code)),
          isFalse,
        );
      });
    }
  });

  test(
    'a silently discarded cached user is reported as an ended session',
    () async {
      String? cachedUid = 'previous-user';
      await expectLater(
        reconcilePersistedAuthEvent(
          user: null,
          readCachedUid: () async => cachedUid,
          persistUid: (uid) async => cachedUid = uid,
          clearCachedUid: () async => cachedUid = null,
        ),
        throwsA(
          isA<FirebaseAuthException>().having(
            (error) => error.code,
            'code',
            'session-expired',
          ),
        ),
      );
      expect(cachedUid, isNull);

      expect(
        await reconcilePersistedAuthEvent(
          user: null,
          readCachedUid: () async => cachedUid,
          persistUid: (uid) async => cachedUid = uid,
          clearCachedUid: () async => cachedUid = null,
        ),
        isNull,
      );

      final user = ProofUser({});
      expect(
        await reconcilePersistedAuthEvent(
          user: user,
          readCachedUid: () async => cachedUid,
          persistUid: (uid) async => cachedUid = uid,
          clearCachedUid: () async => cachedUid = null,
        ),
        same(user),
      );
      expect(cachedUid, user.uid);
    },
  );

  test(
    'startup refresh detects revoked users but tolerates network loss',
    () async {
      for (final code in [
        'invalid-refresh-token',
        'user-not-found',
        'user-disabled',
        'id-token-revoked',
        'user-token-expired',
        'token-expired',
        'session-expired',
        'invalid-user-token',
      ]) {
        final user = _FailingTokenUser(code);
        await expectLater(
          verifyInitialFirebaseUser(user),
          throwsA(
            isA<FirebaseAuthException>().having(
              (error) => error.code,
              'code',
              code,
            ),
          ),
        );
        expect(user.forced, isTrue);
      }

      final offline = _FailingTokenUser('network-request-failed');
      expect(await verifyInitialFirebaseUser(offline), same(offline));
      expect(offline.forced, isTrue);
    },
  );

  test(
    'session handler pauses scopes, queues unregister, and signs out once',
    () async {
      final auth = TestAuth()..user = ProofUser({});
      String? persisted;
      final pending = PendingUnregister(() async => persisted, (value) async {
        persisted = value;
      });
      var paused = 0;
      var message = '';
      final repository = AuthRepository(
        auth,
        beforeLogout: () async {
          paused++;
          await pending.add({
            'uid': 'parent-uid',
            'tenantId': 'tenant-id',
            'branchId': 'branch-id',
            'deviceId': 'persisted-device-id',
          });
        },
      );
      final handler = EndedFirebaseSessionHandler(
        signOut: repository.signOut,
        showMessage: (value) => message = value,
      );

      await Future.wait([
        handler.handle(FirebaseAuthException(code: 'user-disabled')),
        handler.handle(FirebaseAuthException(code: 'user-disabled')),
      ]);

      expect(
        message,
        'Your access is no longer active. Contact your school administrator.',
      );
      expect(paused, 1);
      expect(auth.signOuts, 1);
      expect(auth.currentUser, isNull);
      expect((await pending.read()).single['deviceId'], 'persisted-device-id');
    },
  );
}

class _FailingTokenUser extends ProofUser {
  _FailingTokenUser(this.failureCode) : super({});
  final String failureCode;
  bool forced = false;

  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async {
    forced = forceRefresh;
    throw FirebaseAuthException(code: failureCode);
  }
}
