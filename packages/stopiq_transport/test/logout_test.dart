import 'package:flutter_test/flutter_test.dart';
import 'package:stopiq_transport/src/features/auth/data/auth_repository.dart';
import 'package:stopiq_transport/src/notifications/pending_unregister.dart';
import 'demo_login_test.dart' show TestAuth, ProofUser;

void main() {
  test(
    'failed unregister never retains the local authenticated session',
    () async {
      final auth = TestAuth()..user = ProofUser({});
      String? persisted;
      final pending = PendingUnregister(() async => persisted, (v) async {
        persisted = v;
      });
      final repo = AuthRepository(
        auth,
        beforeLogout: () async {
          await pending.add({
            'uid': 'parent',
            'tenantId': 'tenant',
            'branchId': 'north',
            'deviceId': 'old-device',
          });
          throw StateError('local plugin failure');
        },
      );
      await expectLater(repo.signOut(), throwsStateError);
      expect(auth.currentUser, isNull);
      expect(auth.signOuts, 1);
      expect((await pending.read()).single['deviceId'], 'old-device');
      final removals = <String>[];
      await pending.flush(
        uid: 'different',
        tenantId: 'tenant',
        branchId: 'north',
        remove: (id) async {
          removals.add(id);
        },
      );
      expect(removals, isEmpty);
      await pending.flush(
        uid: 'parent',
        tenantId: 'tenant',
        branchId: 'north',
        remove: (_) async {
          throw StateError('offline');
        },
      );
      expect((await pending.read()).length, 1);
      // Simulated process restart: only identifiers survive, retry remains scoped.
      final restored = PendingUnregister(() async => persisted, (v) async {
        persisted = v;
      });
      await restored.flush(
        uid: 'parent',
        tenantId: 'tenant',
        branchId: 'north',
        remove: (id) async {
          removals.add(id);
        },
      );
      expect(removals, ['old-device']);
      expect(await restored.read(), isEmpty);
    },
  );
}
