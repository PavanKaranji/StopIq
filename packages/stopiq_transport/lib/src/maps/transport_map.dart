import '../integration/local_demo.dart';
import 'local_route_diagram.dart';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../core/design/design_tokens.dart';
import '../features/admin/domain/route_model.dart';

/// All transport views share actual coordinates, heading and follow behaviour.
class TransportMap extends StatefulWidget {
  final List<LatLng> path;
  final Set<Marker> extraMarkers;
  final List<RouteStop> stops;
  final LatLng? bus;
  final double heading;
  final bool follow;
  final ValueChanged<LatLng>? onLongPress;
  final void Function(String, LatLng)? onStopDrag;
  const TransportMap({
    super.key,
    this.extraMarkers = const {},
    this.path = const [],
    this.stops = const [],
    this.bus,
    this.heading = 0,
    this.follow = true,
    this.onLongPress,
    this.onStopDrag,
  });
  @override
  State<TransportMap> createState() => _TransportMapState();
}

class _TransportMapState extends State<TransportMap>
    with SingleTickerProviderStateMixin {
  GoogleMapController? controller;
  late final AnimationController animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..addListener(() => setState(() {}));
  LatLng? from, to;
  double fromHeading = 0, toHeading = 0;
  late bool following = widget.follow;
  BitmapDescriptor? busIcon;
  final icons = <int, BitmapDescriptor>{};
  @override
  void initState() {
    super.initState();
    from = to = widget.bus;
    fromHeading = toHeading = widget.heading;
    if (!localDemoEnabled) _icons();
  }

  Future<void> _icons() async {
    if (busIcon == null) {
      final recorder = ui.PictureRecorder(), canvas = Canvas(recorder);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(8, 4, 32, 44),
          const Radius.circular(7),
        ),
        Paint()..color = const Color(0xFFFFC107),
      );
      canvas.drawRect(
        const Rect.fromLTWH(12, 10, 24, 12),
        Paint()..color = const Color(0xFF14232D),
      );
      canvas.drawRect(
        const Rect.fromLTWH(12, 28, 24, 12),
        Paint()..color = Colors.white,
      );
      final img = await recorder.endRecording().toImage(48, 52),
          data = await img.toByteData(format: ui.ImageByteFormat.png);
      if (!mounted) return;
      busIcon = BitmapDescriptor.bytes(
        data!.buffer.asUint8List(),
        width: 32,
        height: 36,
      );
    }
    for (final stop in widget.stops) {
      if (icons.containsKey(stop.sequence)) continue;
      final recorder = ui.PictureRecorder(), canvas = Canvas(recorder);
      canvas.drawCircle(
        const Offset(24, 24),
        22,
        Paint()..color = const Color(0xFF10B981),
      );
      final text = TextPainter(
        text: TextSpan(
          text: '${stop.sequence}',
          style: const TextStyle(
            fontSize: 22,
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(canvas, Offset(24 - text.width / 2, 24 - text.height / 2));
      final img = await recorder.endRecording().toImage(48, 48),
          data = await img.toByteData(format: ui.ImageByteFormat.png);
      if (!mounted) return;
      icons[stop.sequence] = BitmapDescriptor.bytes(
        data!.buffer.asUint8List(),
        width: 32,
        height: 32,
      );
    }
    if (mounted) setState(() {});
  }

  LatLng? get location => to == null
      ? null
      : LatLng(
          (from?.latitude ?? to!.latitude) +
              (to!.latitude - (from?.latitude ?? to!.latitude)) *
                  animation.value,
          (from?.longitude ?? to!.longitude) +
              (to!.longitude - (from?.longitude ?? to!.longitude)) *
                  animation.value,
        );
  void fitFleet() {
    final points = widget.extraMarkers.map((m) => m.position).toList();
    if (points.isEmpty) return;
    if (points.length == 1) {
      controller?.animateCamera(CameraUpdate.newLatLngZoom(points.first, 14));
      return;
    }
    final latitudes = points.map((p) => p.latitude).toList()..sort();
    final longitudes = points.map((p) => p.longitude).toList()..sort();
    if (latitudes.first == latitudes.last &&
        longitudes.first == longitudes.last) {
      controller?.animateCamera(CameraUpdate.newLatLngZoom(points.first, 14));
      return;
    }
    controller?.animateCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(latitudes.first, longitudes.first),
          northeast: LatLng(latitudes.last, longitudes.last),
        ),
        48,
      ),
    );
  }

  @override
  void didUpdateWidget(covariant TransportMap old) {
    super.didUpdateWidget(old);
    if (!localDemoEnabled) _icons();
    if (!setEquals(
      old.extraMarkers.map((m) => m.markerId).toSet(),
      widget.extraMarkers.map((m) => m.markerId).toSet(),
    )) {
      fitFleet();
    }
    if (widget.bus == null && old.path.isEmpty && widget.path.isNotEmpty) {
      controller?.animateCamera(
        CameraUpdate.newLatLngZoom(widget.path.first, 15),
      );
    }
    if (widget.bus != old.bus || widget.heading != old.heading) {
      from = location ?? widget.bus;
      to = widget.bus;
      fromHeading =
          fromHeading +
          ((toHeading - fromHeading + 540) % 360 - 180) * animation.value;
      toHeading = widget.heading;
      animation.forward(from: 0);
      if (following && to != null) {
        controller?.animateCamera(CameraUpdate.newLatLng(to!));
      }
    }
  }

  @override
  void dispose() {
    animation.dispose();
    controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (localDemoEnabled) {
      return LocalRouteDiagram(
        path: widget.path,
        stops: widget.stops.map((s) => LatLng(s.lat, s.lng)).toList(),
        bus: location,
        heading: widget.heading,
        fleet: widget.extraMarkers.map((m) => m.position).toList(),
      );
    }
    // Tests/unsupported desktop targets display a truthful fallback, never a painted mock map.
    if (!kIsWeb &&
        defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return const Center(
        child: Text(
          'Map preview requires Android, iOS or a configured web host.',
        ),
      );
    }
    final center =
        widget.bus ??
        (widget.path.isNotEmpty
            ? widget.path.first
            : widget.stops.isNotEmpty
            ? LatLng(widget.stops.first.lat, widget.stops.first.lng)
            : widget.extraMarkers.isNotEmpty
            ? widget.extraMarkers.first.position
            : const LatLng(20.5937, 78.9629));
    final dark = Theme.of(context).brightness == Brightness.dark;
    final rotation =
        fromHeading +
        ((toHeading - fromHeading + 540) % 360 - 180) * animation.value;
    return Stack(
      children: [
        GoogleMap(
          initialCameraPosition: CameraPosition(
            target: center,
            zoom:
                widget.path.isEmpty &&
                    widget.bus == null &&
                    widget.stops.isEmpty
                ? 4
                : 15,
          ),
          onMapCreated: (value) {
            controller = value;
            fitFleet();
          },
          style: dark
              ? '[{"elementType":"geometry","stylers":[{"color":"#14232D"}]},{"elementType":"labels.text.fill","stylers":[{"color":"#C9DDD7"}]},{"featureType":"water","elementType":"geometry","stylers":[{"color":"#0B1822"}]}]'
              : null,
          myLocationButtonEnabled: false,
          zoomControlsEnabled: false,
          onLongPress: widget.onLongPress,
          onCameraMoveStarted: () {
            if (animation.isAnimating) return;
          },
          onCameraMove: (_) {},
          polylines: {
            if (widget.path.length > 1)
              Polyline(
                polylineId: const PolylineId('route'),
                points: widget.path,
                width: 5,
                color: AppColors.emerald,
              ),
          },
          markers: {
            ...widget.extraMarkers,
            for (final stop in widget.stops)
              Marker(
                markerId: MarkerId(stop.stopId),
                position: LatLng(stop.lat, stop.lng),
                icon:
                    icons[stop.sequence] ??
                    BitmapDescriptor.defaultMarkerWithHue(
                      BitmapDescriptor.hueGreen,
                    ),
                infoWindow: InfoWindow(
                  title: '${stop.sequence}. ${stop.name}',
                  snippet: stop.scheduledTime,
                ),
                draggable: widget.onStopDrag != null,
                onDragEnd: (point) =>
                    widget.onStopDrag?.call(stop.stopId, point),
              ),
            if (location != null)
              Marker(
                markerId: const MarkerId('bus'),
                position: location!,
                rotation: rotation,
                flat: true,
                anchor: const Offset(.5, .5),
                icon:
                    busIcon ??
                    BitmapDescriptor.defaultMarkerWithHue(
                      BitmapDescriptor.hueAzure,
                    ),
                infoWindow: const InfoWindow(title: 'Bus'),
              ),
          },
        ),
        Positioned(
          right: 8,
          bottom: 8,
          child: Column(
            children: [
              FloatingActionButton.small(
                heroTag: null,
                tooltip: following ? 'Pause camera follow' : 'Follow bus',
                onPressed: () => setState(() => following = !following),
                child: Icon(following ? Icons.gps_fixed : Icons.gps_not_fixed),
              ),
              FloatingActionButton.small(
                heroTag: null,
                tooltip: 'Recenter',
                onPressed: () {
                  if (widget.extraMarkers.isNotEmpty) {
                    fitFleet();
                    return;
                  }
                  setState(() => following = true);
                  controller?.animateCamera(
                    CameraUpdate.newLatLngZoom(location ?? center, 15),
                  );
                },
                child: const Icon(Icons.my_location),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
