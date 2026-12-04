import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:geolocator/geolocator.dart';
import '../features/admin/domain/route_model.dart';
import '../tracking/location_access.dart';
import 'route_geometry.dart';
import 'transport_map.dart';

/// Shared preview/editor. Recording uses measured GPS, never synthetic coordinates.
class RouteEditor extends StatefulWidget {
  final RouteModel route;
  final bool recording;
  final Future<void> Function(RouteModel) save;
  const RouteEditor({
    super.key,
    required this.route,
    required this.save,
    this.recording = false,
  });
  @override
  State<RouteEditor> createState() => _RouteEditorState();
}

class _RouteEditorState extends State<RouteEditor> {
  late final name = TextEditingController(text: widget.route.name);
  late final path = widget.route.polyline
      .map((p) => GeoPoint(p['lat']!, p['lng']!))
      .toList();
  late final stops = [...widget.route.stops];
  final dwell = DwellDetector();
  StreamSubscription<Position>? subscription;
  GeoPoint? current;
  bool recording = false, busy = false;
  String? error;
  @override
  void dispose() {
    subscription?.cancel();
    name.dispose();
    super.dispose();
  }

  void reorder() {
    for (var i = 0; i < stops.length; i++) {
      stops[i] = RouteStop.fromJson({...stops[i].toJson(), 'sequence': i + 1});
    }
  }

  Future<void> record() async {
    if (recording) {
      await subscription?.cancel();
      if (mounted) setState(() => recording = false);
      return;
    }
    if (!await requestTripLocation(context) || !mounted) return;
    setState(() => recording = true);
    final permission = await Geolocator.checkPermission();
    if (!mounted) return;
    final settings = Theme.of(context).platform == TargetPlatform.android
        ? AndroidSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter:
                0, // Keep stationary fixes flowing for dwell detection.
            intervalDuration: const Duration(seconds: 3),
            foregroundNotificationConfig: const ForegroundNotificationConfig(
              notificationTitle: 'Recording bus route',
              notificationText: 'GPS path recording is active',
              enableWakeLock: true,
            ),
          )
        : AppleSettings(
            accuracy: LocationAccuracy.best,
            activityType: ActivityType.automotiveNavigation,
            distanceFilter:
                0, // Keep stationary fixes flowing for dwell detection.
            pauseLocationUpdatesAutomatically: false,
            showBackgroundLocationIndicator: true,
            allowBackgroundLocationUpdates:
                permission == LocationPermission.always,
          );
    subscription = Geolocator.getPositionStream(locationSettings: settings)
        .listen(
          (p) {
            if (!mounted || p.accuracy > 50) return;
            final point = GeoPoint(p.latitude, p.longitude);
            setState(() {
              current = point;
              if (path.isEmpty || distanceMeters(path.last, point) > 3) {
                path.add(point);
              }
            });
            if (path.length >= 10000) {
              subscription?.cancel();
              setState(() {
                recording = false;
                error = 'Recording limit reached. Preview and save this route.';
              });
            }
            if (dwell.add(point, p.timestamp)) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: const Text(
                    'Stopped here for 45 seconds. Add a stop?',
                  ),
                  action: SnackBarAction(
                    label: 'Confirm',
                    onPressed: () => editStop(LatLng(point.lat, point.lng)),
                  ),
                ),
              );
            }
          },
          onError: (Object e) {
            if (mounted) {
              setState(() {
                error = 'GPS unavailable: $e';
                recording = false;
              });
            }
            subscription?.cancel();
          },
        );
  }

  Future<void> editStop(LatLng location, {int? index}) async {
    var point = GeoPoint(location.latitude, location.longitude);
    // Snap to the closest captured point within 100 m; distant long-presses remain explicit.
    if (path.isNotEmpty) {
      final sorted = [...path]
        ..sort(
          (a, b) =>
              distanceMeters(a, point).compareTo(distanceMeters(b, point)),
        );
      if (distanceMeters(sorted.first, point) < 100) point = sorted.first;
    }
    final existing = index == null ? null : stops[index];
    final label = TextEditingController(
          text: existing?.name ?? 'Stop ${stops.length + 1}',
        ),
        time = TextEditingController(text: existing?.scheduledTime ?? '08:00');
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm stop'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: label,
              decoration: const InputDecoration(labelText: 'Stop name'),
            ),
            TextField(
              controller: time,
              decoration: const InputDecoration(
                labelText: 'Scheduled time (HH:mm)',
              ),
            ),
            Text(
              '${point.lat.toStringAsFixed(6)}, ${point.lng.toStringAsFixed(6)}',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              if (label.text.trim().isNotEmpty &&
                  RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(time.text)) {
                Navigator.pop(context, true);
              }
            },
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    if (result == true && mounted) {
      setState(() {
        final stop = RouteStop(
          stopId:
              existing?.stopId ??
              'stop_${DateTime.now().microsecondsSinceEpoch}',
          name: label.text.trim(),
          lat: point.lat,
          lng: point.lng,
          sequence: (index ?? stops.length) + 1,
          scheduledTime: time.text,
        );
        if (index == null) {
          if (stops.length < 100) stops.add(stop);
        } else {
          stops[index] = stop;
        }
      });
    }
    // Dialog transitions can still reference controllers briefly; no long-lived listeners.
  }

  Future<void> save() async {
    if (name.text.trim().isEmpty ||
        stops.isEmpty ||
        (widget.recording && path.length < 2)) {
      setState(
        () => error =
            'Add a name, a recorded path and at least one confirmed stop.',
      );
      return;
    }
    setState(() => busy = true);
    await subscription?.cancel();
    try {
      reorder();
      await widget.save(
        widget.route.copyWith(
          name: name.text.trim(),
          polyline: simplifyRoute(path).map((p) => p.toJson()).toList(),
          stops: stops,
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          recording = false;
          error = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.recording ? 'Record route' : 'Edit route map'),
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          controller: name,
          decoration: const InputDecoration(labelText: 'Route name'),
        ),
        const Text(
          'Long-press to add a stop; drag a marker to move it. Drag list handles to change order. Confirm edits while safely parked.',
        ),
        SizedBox(
          height: 320,
          child: TransportMap(
            path: path.map((p) => LatLng(p.lat, p.lng)).toList(),
            stops: stops,
            bus: current == null ? null : LatLng(current!.lat, current!.lng),
            onLongPress: (p) => editStop(p),
            onStopDrag: (id, p) =>
                editStop(p, index: stops.indexWhere((s) => s.stopId == id)),
          ),
        ),
        if (widget.recording)
          FilledButton.icon(
            onPressed: busy ? null : record,
            icon: Icon(recording ? Icons.pause : Icons.gps_fixed),
            label: Text(recording ? 'Pause and preview' : 'Capture GPS path'),
          ),
        Text(
          '${path.length} GPS points · ${simplifyRoute(path).length} simplified points',
        ),
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: stops.length,
          onReorder: (old, next) => setState(() {
            if (next > old) next--;
            stops.insert(next, stops.removeAt(old));
            reorder();
          }),
          itemBuilder: (context, i) => ListTile(
            key: ValueKey(stops[i].stopId),
            title: Text('${i + 1}. ${stops[i].name}'),
            subtitle: Text(stops[i].scheduledTime),
            onTap: () => editStop(LatLng(stops[i].lat, stops[i].lng), index: i),
            trailing: IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: () => setState(() {
                stops.removeAt(i);
                reorder();
              }),
            ),
          ),
        ),
        if (error != null)
          Text(error!, style: const TextStyle(color: Colors.red)),
        FilledButton(
          onPressed: busy || recording ? null : save,
          child: Text(
            busy
                ? 'Saving…'
                : widget.recording
                ? 'Submit preview for approval'
                : 'Save route',
          ),
        ),
      ],
    ),
  );
}
