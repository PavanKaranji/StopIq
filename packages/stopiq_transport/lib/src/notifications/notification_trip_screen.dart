import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../core/firebase/firebase_providers.dart';
import '../live/live_trip_repository.dart';
import '../maps/transport_map.dart';
import '../features/admin/domain/route_model.dart';

/// A notification always opens its own trip, never a newer trip on the same bus.
class NotificationTripScreen extends ConsumerWidget {
  const NotificationTripScreen({
    super.key,
    required this.tripId,
    required this.studentId,
  });
  final String tripId, studentId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(userProfileProvider).valueOrNull;
    if (p == null) return const SizedBox.shrink();
    final doc = ref
        .watch(firestoreProvider)
        .doc('${p.scopePath}/trips/$tripId');
    return Scaffold(
      appBar: AppBar(title: const Text('Trip update')),
      body: StreamBuilder(
        stream: doc.snapshots().scoped(ref.watch(scopedListenersProvider)),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: Text('Trip unavailable: ${snapshot.error}'));
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final t = snapshot.data?.data();
          if (t == null) {
            return const Center(child: Text('This trip is unavailable.'));
          }
          final active = t['status'] == 'in_progress';
          return Column(
            children: [
              ListTile(
                title: Text('Bus ${t['busId']} · ${t['status']}'),
                subtitle: Text('Student: $studentId\nTrip: $tripId'),
              ),
              if (active)
                Expanded(
                  child: Consumer(
                    builder: (context, ref, _) {
                      final location = ref.watch(
                        liveTripPositionProvider(tripId),
                      );
                      return location.when(
                        loading: () =>
                            const Center(child: CircularProgressIndicator()),
                        error: (e, _) => Center(
                          child: Text('Live position unavailable: $e'),
                        ),
                        data: (p) => Stack(
                          children: [
                            TransportMap(
                              path: (t['polyline'] as List? ?? [])
                                  .map(
                                    (v) => LatLng(
                                      (v['lat'] as num).toDouble(),
                                      (v['lng'] as num).toDouble(),
                                    ),
                                  )
                                  .toList(),
                              stops: (t['stops'] as List? ?? [])
                                  .map(
                                    (v) => RouteStop.fromJson(
                                      Map<String, dynamic>.from(v),
                                    ),
                                  )
                                  .toList(),
                              bus: p == null ? null : LatLng(p.lat, p.lng),
                              heading: p?.heading ?? 0,
                            ),
                            if (p == null)
                              const Align(
                                alignment: Alignment.topCenter,
                                child: Text('Waiting for GPS'),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              if (!active)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'This trip has ended. Open Home to track the current trip.',
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
