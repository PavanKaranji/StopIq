import 'dart:async';
import 'dart:convert';
import 'package:sqflite/sqflite.dart';

class QueuedPoint {
  final int sequence;
  final String tripId;
  final Map<String, dynamic> data;
  const QueuedPoint(this.sequence, this.tripId, this.data);
  String get pointId => sequence.toString().padLeft(12, '0');
}

abstract interface class PointStore {
  Future<QueuedPoint> append(String tripId, Map<String, dynamic> point);
  Future<List<QueuedPoint>> pending(String tripId);
  Future<void> acknowledge(int sequence);
}

class SqlitePointStore implements PointStore {
  final Database database;
  SqlitePointStore(this.database);
  static Future<SqlitePointStore> open() async => SqlitePointStore(
    await openDatabase(
      '${await getDatabasesPath()}/stopiq_tracking.db',
      version: 1,
      onCreate: (db, version) async {
        await db.execute(
          'CREATE TABLE points (sequence INTEGER PRIMARY KEY AUTOINCREMENT, tripId TEXT NOT NULL, payload TEXT NOT NULL)',
        );
        await db.execute(
          'CREATE INDEX pending_trip ON points(tripId, sequence)',
        );
      },
    ),
  );
  Future<void> ensureSequenceAbove(int floor) async {
    await database.transaction((tx) async {
      final rows = await tx.rawQuery(
        "SELECT seq FROM sqlite_sequence WHERE name = 'points'",
      );
      if (rows.isEmpty) {
        await tx.rawInsert(
          "INSERT INTO sqlite_sequence(name,seq) VALUES('points',?)",
          [floor],
        );
      } else if ((rows.first['seq'] as num).toInt() < floor) {
        await tx.rawUpdate(
          "UPDATE sqlite_sequence SET seq = ? WHERE name = 'points'",
          [floor],
        );
      }
    });
  }

  @override
  Future<QueuedPoint> append(String tripId, Map<String, dynamic> point) async {
    final sequence = await database.insert('points', {
      'tripId': tripId,
      'payload': jsonEncode(point),
    });
    return QueuedPoint(sequence, tripId, point);
  }

  @override
  Future<List<QueuedPoint>> pending(String tripId) async =>
      (await database.query(
            'points',
            where: 'tripId = ?',
            whereArgs: [tripId],
            orderBy: 'sequence ASC',
          ))
          .map(
            (r) => QueuedPoint(
              r['sequence'] as int,
              tripId,
              Map<String, dynamic>.from(
                jsonDecode(r['payload'] as String) as Map,
              ),
            ),
          )
          .toList();
  @override
  Future<void> acknowledge(int sequence) async {
    await database.delete(
      'points',
      where: 'sequence = ?',
      whereArgs: [sequence],
    );
  }
}

/// Single flight, strict FIFO, remove only after server acknowledgement.
class OfflinePointQueue {
  final PointStore store;
  final Future<void> Function(QueuedPoint) send;
  Future<void>? _flushing;
  OfflinePointQueue(this.store, this.send);
  Future<void> add(String tripId, Map<String, dynamic> point) async {
    await store.append(tripId, point);
  }

  Future<void> flush(String tripId) {
    return _flushing ??= _flush(tripId).whenComplete(() => _flushing = null);
  }

  Future<void> _flush(String tripId) async {
    while (true) {
      final points = await store.pending(tripId);
      if (points.isEmpty) return;
      for (final point in points) {
        await send(point);
        await store.acknowledge(point.sequence);
      }
    }
  }
}

Duration sampleInterval({required double speed, required int battery}) =>
    Duration(
      seconds: speed > 1.5 ? (battery < 20 ? 5 : 3) : (battery < 20 ? 30 : 15),
    );
