import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stopiq_transport/stopiq_transport.dart';
import 'package:stopiq_transport/src/features/admin/domain/student_model.dart';
import 'package:stopiq_transport/src/features/parent/data/parent_repository.dart';
import 'package:stopiq_transport/src/features/parent/presentation/parent_providers.dart';

class HostAdapter implements TenantAuthAdapter {
  final StreamController<TenantContext?> controller =
      StreamController.broadcast();
  @override
  Stream<TenantContext?> watchContext() => controller.stream;
}

class ChildrenSource extends Fake implements ParentRepository {
  final controller = StreamController<List<StudentModel>>.broadcast();
  TenantContext? requestedScope;
  @override
  Stream<List<StudentModel>> watchChildren(TenantContext scope) {
    requestedScope = scope;
    return controller.stream;
  }
}

TenantContext contextFor({
  String uid = 'guardian',
  String tenant = 'tenantA',
  String branch = 'branchA',
  String role = 'parent',
  List<String> children = const [],
}) => TenantContext.fromClaims(uid, {
  'tenantId': tenant,
  'branchId': branch,
  'role': role,
  'guardianOf': children,
});
StudentModel student(String id, String bus) => StudentModel(
  studentId: id,
  schoolId: 'branchA',
  name: id,
  parentId: 'guardian',
  busId: bus,
  defaultStopId: 'stop1',
);
Future<void> flush() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  test('adapter validates canonical claims and immutable guardian hints', () {
    final scope = contextFor(children: ['one', 'two', 'one']);
    expect(scope.guardianOf, ['one', 'two']);
    expect(scope.scopePath, 'tenants/tenantA/branches/branchA');
    expect(() => scope.guardianOf.add('forged'), throwsUnsupportedError);
    for (final claims in [
      <String, dynamic>{},
      {'tenantId': 'a', 'branchId': 'b', 'role': 'transportAdmin'},
      {'tenantId': '../a', 'branchId': 'b', 'role': 'parent'},
      {
        'tenantId': 'a',
        'branchId': 'b',
        'role': 'parent',
        'guardianOf': [123],
      },
    ]) {
      expect(() => TenantContext.fromClaims('uid', claims), throwsStateError);
    }
  });
  test(
    'host token stream updates scope and sign-out without a second auth system',
    () async {
      final adapter = HostAdapter();
      final host = ProviderContainer(
        overrides: [tenantAuthAdapterProvider.overrideWithValue(adapter)],
      );
      final subscription = host.listen(tenantContextProvider, (_, next) {});
      adapter.controller.add(contextFor());
      await flush();
      expect(host.read(tenantContextProvider).value?.branchId, 'branchA');
      adapter.controller.add(contextFor(branch: 'branchB'));
      await flush();
      expect(host.read(tenantContextProvider).value?.branchId, 'branchB');
      adapter.controller.add(null);
      await flush();
      expect(host.read(tenantContextProvider).value, isNull);
      subscription.close();
      host.dispose();
      await adapter.controller.close();
    },
  );
  test(
    'parent resolves multiple real snapshots, selected bus, empty and error states',
    () async {
      final source = ChildrenSource();
      final scope = contextFor(children: []);
      final container = ProviderContainer(
        overrides: [
          tenantContextProvider.overrideWith((ref) => Stream.value(scope)),
          parentRepositoryProvider.overrideWithValue(source),
        ],
      );
      final sub = container.listen(parentChildrenProvider, (_, next) {});
      expect(container.read(parentChildrenProvider).isLoading, isTrue);
      await flush();
      expect(source.requestedScope?.uid, 'guardian');
      expect(source.requestedScope?.branchId, 'branchA');
      source.controller.add([
        student('erp-one', 'bus-real-1'),
        student('erp-two', 'bus-real-2'),
      ]);
      await flush();
      expect(container.read(parentSelectedChildProvider)?.busId, 'bus-real-1');
      container.read(selectedChildIdProvider.notifier).state = 'erp-two';
      expect(container.read(parentSelectedChildProvider)?.busId, 'bus-real-2');
      source.controller.add([]);
      await flush();
      expect(container.read(parentSelectedChildProvider), isNull);
      source.controller.addError(StateError('Snapshot unavailable'));
      await flush();
      expect(container.read(parentChildrenProvider).hasError, isTrue);
      sub.close();
      container.dispose();
      await source.controller.close();
    },
  );
  test(
    'invalid claims are surfaced instead of a false empty child roster',
    () async {
      final container = ProviderContainer(
        overrides: [
          tenantContextProvider.overrideWith(
            (ref) => Stream.error(StateError('Invalid scope')),
          ),
        ],
      );
      final sub = container.listen(parentChildrenProvider, (_, next) {});
      await flush();
      expect(container.read(parentChildrenProvider).hasError, isTrue);
      sub.close();
      container.dispose();
    },
  );
  test(
    'position decoder preserves real RTDB speed heading time and status',
    () {
      final position = LiveTripPosition.fromJson({
        'lat': 13,
        'lng': 77,
        'speed': 4.5,
        'heading': 90,
        'ts': 123,
        'status': 'en_route',
      });
      expect(position.speed, 4.5);
      expect(position.heading, 90);
      expect(position.ts, 123);
    },
  );
  test(
    'driver entrypoint rejects a parent token before opening a role screen',
    () async {
      final container = ProviderContainer(
        overrides: [
          tenantContextProvider.overrideWith(
            (ref) => Stream.value(contextFor()),
          ),
          driverOnlyProvider.overrideWithValue(true),
        ],
      );
      final subscription = container.listen(userProfileProvider, (_, next) {});
      await flush();
      expect(container.read(userProfileProvider).hasError, isTrue);
      expect(
        container.read(userProfileProvider).error.toString(),
        contains('for drivers'),
      );
      subscription.close();
      container.dispose();
    },
  );
}
