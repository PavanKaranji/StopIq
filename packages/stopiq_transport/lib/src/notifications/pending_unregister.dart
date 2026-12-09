import 'dart:convert';

/// Persists only registration identifiers, never auth or refresh tokens.
class PendingUnregister {
  final Future<String?> Function() load;
  final Future<void> Function(String) save;
  PendingUnregister(this.load, this.save);
  Future<List<Map<String, dynamic>>> read() async =>
      ((jsonDecode(await load() ?? '[]')) as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
  Future<void> add(Map<String, dynamic> item) async {
    final items = await read();
    items.removeWhere(
      (v) =>
          v['uid'] == item['uid'] &&
          v['tenantId'] == item['tenantId'] &&
          v['branchId'] == item['branchId'] &&
          v['deviceId'] == item['deviceId'],
    );
    items.add(item);
    await save(jsonEncode(items));
  }

  Future<void> flush({
    required String uid,
    required String tenantId,
    required String branchId,
    required Future<void> Function(String deviceId) remove,
  }) async {
    final items = await read();
    for (final item in List.of(items)) {
      if (item['uid'] != uid ||
          item['tenantId'] != tenantId ||
          item['branchId'] != branchId) {
        continue;
      }
      try {
        await remove(item['deviceId'] as String);
      } catch (_) {
        continue;
      }
      items.remove(item);
      await save(jsonEncode(items));
    }
  }
}
