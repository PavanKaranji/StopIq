import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stopiq_transport/src/features/admin/presentation/admin_providers.dart';

/// Exposes the routeId currently being set up or edited.
/// If null, a new route creation flow is started.
final guidedFlowRouteIdProvider = StateProvider<String?>((ref) => null);

/// Exposes the current active step index (0 to 3) in the creation flow.
final guidedFlowCurrentStepProvider = StateProvider<int>((ref) => 0);

/// Exposes the busId created or selected in Step 1.
final guidedFlowBusIdProvider = StateProvider<String?>((ref) => null);

/// Exposes the resume step based on the routeSetupStatus of the active route.
final guidedFlowResumeStepProvider = Provider<int>((ref) {
  final routeId = ref.watch(guidedFlowRouteIdProvider);
  if (routeId == null) return 0;

  final routesAsync = ref.watch(adminRoutesStreamProvider);
  return routesAsync.when(
    data: (routes) {
      final routeIndex = routes.indexWhere((r) => r.routeId == routeId);
      if (routeIndex == -1) return 0;

      final route = routes[routeIndex];
      switch (route.routeSetupStatus) {
        case 'draft':
          return 0;
        case 'bus_added':
          return 1;
        case 'stops_added':
          return 2;
        case 'driver_assigned':
          return 3;
        case 'students_assigned':
        case 'active':
          return 3; // Stay at final step (or can review/edit)
        default:
          return 0;
      }
    },
    error: (_, _) => 0,
    loading: () => 0,
  );
});

/// Temporary state for parsed CSV student rows.
final csvParsedRowsProvider = StateProvider<List<Map<String, dynamic>>?>(
  (ref) => null,
);
