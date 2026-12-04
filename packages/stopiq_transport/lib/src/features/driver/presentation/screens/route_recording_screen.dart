import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../maps/route_editor.dart';
import '../../../admin/domain/route_model.dart';
import '../../domain/route_submission_model.dart';
import '../driver_providers.dart';

class RouteRecordingScreen extends ConsumerWidget {
  final String? parentRouteId, initialRouteName;
  const RouteRecordingScreen({
    super.key,
    this.parentRouteId,
    this.initialRouteName,
  });
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(driverRepositoryProvider);
    return RouteEditor(
      recording: true,
      route: RouteModel(
        routeId: parentRouteId ?? '',
        schoolId: repo.profile.branchId,
        name: initialRouteName ?? '',
        polyline: const [],
        stops: const [],
      ),
      save: (route) => repo.submitRouteSubmission(
        RouteSubmission(
          submissionId: repo.newCommandId(),
          schoolId: repo.profile.branchId,
          routeName: route.name,
          submittedBy: repo.profile.uid,
          submittedAt: DateTime.now(),
          rawPolyline: route.polyline,
          stops: route.stops.map((s) => s.toJson()).toList(),
          parentRouteId: parentRouteId,
        ),
      ),
    );
  }
}
