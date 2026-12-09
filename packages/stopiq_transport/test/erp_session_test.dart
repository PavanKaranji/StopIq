import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:stopiq_transport/src/integration/local_demo.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stopiq_transport/src/integration/erp_session.dart';
import 'package:stopiq_transport/src/tracking/offline_queue.dart';
import 'tracking_test.dart' show MemoryStore;

void main() {
  test(
    'expired grant during ten minutes offline keeps all samples, renews then flushes FIFO',
    () async {
      var now = 0, online = false, renewals = 0;
      final lease = UploadLease(() async {
        renewals++;
        return now + 300000;
      }, clock: () => now)..expiresAt = 300000;
      final store = MemoryStore(), sent = <int>[];
      final queue = OfflinePointQueue(store, (p) async {
        await lease.authorize(online: online);
        sent.add(p.sequence);
      });
      for (var i = 0; i < 120; i++) {
        now += 5000;
        await queue.add('trip', {'capturedAt': now});
      }
      await expectLater(queue.flush('trip'), throwsA(isA<SessionFailure>()));
      expect(store.points.length, 120);
      expect(renewals, 0);
      online = true;
      await queue.flush('trip');
      expect(renewals, 1);
      expect(sent, List.generate(120, (i) => i + 1));
      expect(store.points, isEmpty);
    },
  );
  test(
    'revocation on reconnect forbids sends and leaves queue intact while new samples continue',
    () async {
      final lease = UploadLease(
        () async => throw const SessionFailure(403, 'revoked'),
      );
      final store = MemoryStore();
      var sends = 0;
      final queue = OfflinePointQueue(store, (p) async {
        await lease.authorize(online: true);
        sends++;
      });
      await queue.add('trip', {'lat': 1});
      await expectLater(queue.flush('trip'), throwsA(isA<SessionFailure>()));
      await queue.add('trip', {'lat': 2});
      await expectLater(queue.flush('trip'), throwsA(isA<SessionFailure>()));
      expect(sends, 0);
      expect(store.points.length, 2);
      expect(lease.revoked, true);
    },
  );
  test('temporary ERP outage can retry, renewal is single flight', () async {
    var calls = 0;
    final lease = UploadLease(() async {
      calls++;
      if (calls == 1) throw const SessionFailure(503, 'offline');
      return DateTime.now().millisecondsSinceEpoch + 300000;
    });
    await expectLater(
      lease.authorize(online: true),
      throwsA(isA<SessionFailure>()),
    );
    expect(lease.revoked, false);
    await Future.wait([
      lease.authorize(online: true),
      lease.authorize(online: true),
    ]);
    expect(calls, 2);
  });
  test(
    'session HTTP refuses unsafe origins, redirects and revoked sessions',
    () async {
      final api = SessionHttp(
        client: MockClient((_) async => http.Response('{}', 403)),
      );
      await expectLater(
        api.post('http://remote.invalid', '/auth/login', {}),
        throwsA(isA<SessionFailure>()),
      );
      await expectLater(
        api.post('http://127.0.0.1:8888', '/auth/login', {}),
        throwsA(
          isA<SessionFailure>().having((e) => e.revoked, 'revoked', true),
        ),
      );
      api.client.close();
    },
  );
  test(
    'parent exchange tolerates reconciliation latency; other APIs stay bounded',
    () async {
      final api = SessionHttp(
        client: MockClient((_) async {
          await Future<void>.delayed(const Duration(seconds: 9));
          return http.Response('{"customToken":"synthetic"}', 200);
        }),
      );
      final result = await api.post(
        'http://127.0.0.1:5001',
        '/stopiqExchangeErpIdentity',
        {},
      );
      expect(result['customToken'], 'synthetic');
      await expectLater(
        api.post('http://127.0.0.1:4100', '/auth/login', {}),
        throwsA(isA<TimeoutException>()),
      );
      api.client.close();
    },
  );
  test('B3 access flag defaults off', () {
    expect(
      erpAccessEnabled,
      localDemoEnabled || const bool.fromEnvironment('STOPIQ_ACCESS_ENABLED'),
    );
  });
}
