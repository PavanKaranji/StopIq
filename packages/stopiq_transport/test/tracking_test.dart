import 'package:flutter_test/flutter_test.dart';
import 'package:stopiq_transport/src/maps/route_geometry.dart';
import 'package:stopiq_transport/src/tracking/offline_queue.dart';

class MemoryStore implements PointStore {
  final points = <QueuedPoint>[];
  int sequence = 0;
  @override
  Future<QueuedPoint> append(String tripId, Map<String, dynamic> data) async {
    final p = QueuedPoint(++sequence, tripId, data);
    points.add(p);
    return p;
  }

  @override
  Future<void> acknowledge(int sequence) async =>
      points.removeWhere((p) => p.sequence == sequence);
  @override
  Future<List<QueuedPoint>> pending(String id) async =>
      points.where((p) => p.tripId == id).toList();
}

void main() {
  test(
    'M6 ten-minute offline buffer flushes 120 five-second samples in order',
    () async {
      final store = MemoryStore(), sent = <int>[];
      var online = false;
      final queue = OfflinePointQueue(store, (point) async {
        if (!online) throw StateError('offline');
        sent.add(point.sequence);
      });
      for (var i = 0; i < 120; i++) {
        await queue.add('trip', {'capturedAt': i * 5000});
      }
      await expectLater(queue.flush('trip'), throwsStateError);
      expect(store.points.length, 120);
      online = true;
      await queue.flush('trip');
      expect(sent, List.generate(120, (i) => i + 1));
      expect(store.points, isEmpty);
    },
  );
  test(
    'simplification retains endpoints and corners, removes sub-tolerance jitter',
    () {
      final a = GeoPoint(0, 0), b = GeoPoint(0, .01), c = GeoPoint(.01, .01);
      final result = simplifyRoute([a, const GeoPoint(.000001, .005), b, c]);
      expect(result, [a, b, c]);
      expect(simplifyRoute([]), isEmpty);
      expect(simplifyRoute([a]), [a]);
    },
  );
  test('dwell suggests once at 45s and resets after movement', () {
    final dwell = DwellDetector(), at = DateTime(2026);
    const point = GeoPoint(0, 0);
    expect(dwell.add(point, at), false);
    expect(dwell.add(point, at.add(const Duration(seconds: 45))), true);
    expect(dwell.add(point, at.add(const Duration(seconds: 60))), false);
    expect(
      dwell.add(const GeoPoint(1, 1), at.add(const Duration(seconds: 65))),
      false,
    );
  });
  test(
    'offline FIFO survives failure and worker reconstruction; concurrent flush does not duplicate',
    () async {
      final store = MemoryStore(), sent = <int>[];
      bool online = false;
      Future<void> send(QueuedPoint p) async {
        if (!online) throw StateError('offline');
        sent.add(p.sequence);
      }

      final queue = OfflinePointQueue(store, send);
      await queue.add('trip', {'lat': 1});
      await queue.add('trip', {'lat': 2});
      await queue.add('other', {'lat': 3});
      await expectLater(queue.flush('trip'), throwsStateError);
      expect(store.points.length, 3);
      online = true;
      final restarted = OfflinePointQueue(store, send);
      await Future.wait([restarted.flush('trip'), restarted.flush('trip')]);
      expect(sent, [1, 2]);
      expect(store.points.single.tripId, 'other');
    },
  );
  test(
    'failed head blocks later points; acknowledgement retry is idempotent at sink',
    () async {
      final store = MemoryStore(), delivered = <int>{};
      var fail = true;
      final queue = OfflinePointQueue(store, (p) async {
        delivered.add(p.sequence);
        if (fail) throw StateError('ack lost');
      });
      await queue.add('t', {});
      await queue.add('t', {});
      await expectLater(queue.flush('t'), throwsStateError);
      expect(delivered, {1});
      fail = false;
      await queue.flush('t');
      expect(delivered, {1, 2});
      expect(store.points, isEmpty);
    },
  );
  test('adaptive sampling reduces stationary and low-battery traffic', () {
    expect(sampleInterval(speed: 5, battery: 90).inSeconds, 3);
    expect(sampleInterval(speed: 0, battery: 90).inSeconds, 15);
    expect(sampleInterval(speed: 5, battery: 10).inSeconds, 5);
    expect(sampleInterval(speed: 0, battery: 10).inSeconds, 30);
  });
}
