import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// Keyless, offline demo diagram of actual route/RTDB coordinates. No tile provider.
class LocalRouteDiagram extends StatelessWidget {
  final List<LatLng> path;
  final List<LatLng> stops;
  final LatLng? bus;
  final double heading;
  final List<LatLng> fleet;
  const LocalRouteDiagram({
    super.key,
    required this.path,
    required this.stops,
    this.bus,
    this.heading = 0,
    this.fleet = const [],
  });
  @override
  Widget build(BuildContext context) => Semantics(
    label:
        'Local route diagram, ${stops.length} stops, ${bus == null ? "no position" : "live bus position"}',
    child: Stack(
      fit: StackFit.expand,
      children: [
        CustomPaint(
          painter: _RoutePainter(
            path,
            stops,
            bus,
            heading,
            fleet,
            Theme.of(context).colorScheme,
          ),
        ),
        const Positioned(
          left: 12,
          top: 12,
          child: Card(
            child: Padding(
              padding: EdgeInsets.all(8),
              child: Text('LOCAL DEMO · Route diagram'),
            ),
          ),
        ),
      ],
    ),
  );
}

class _RoutePainter extends CustomPainter {
  final List<LatLng> path, stops, fleet;
  final LatLng? bus;
  final double heading;
  final ColorScheme colors;
  _RoutePainter(
    this.path,
    this.stops,
    this.bus,
    this.heading,
    this.fleet,
    this.colors,
  );
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = colors.surface);
    final points = [...path, ...stops, ...fleet];
    if (points.isEmpty && bus != null) points.add(bus!);
    if (points.isEmpty) return;
    final lats = points.map((p) => p.latitude).toList()..sort();
    final lngs = points.map((p) => p.longitude).toList()..sort();
    final dy = math.max(.0005, lats.last - lats.first);
    final dx = math.max(.0005, lngs.last - lngs.first);
    Offset project(LatLng p) => Offset(
      32 + (p.longitude - lngs.first) / dx * math.max(1, size.width - 64),
      size.height -
          32 -
          (p.latitude - lats.first) / dy * math.max(1, size.height - 100),
    );
    if (path.isNotEmpty) {
      final line = Path()
        ..moveTo(project(path.first).dx, project(path.first).dy);
      for (final p in path.skip(1)) {
        final xy = project(p);
        line.lineTo(xy.dx, xy.dy);
      }
      canvas.drawPath(
        line,
        Paint()
          ..color = colors.primary
          ..strokeWidth = 5
          ..style = PaintingStyle.stroke,
      );
    }
    for (var i = 0; i < stops.length; i++) {
      final xy = project(stops[i]);
      canvas.drawCircle(xy, 14, Paint()..color = colors.primary);
      final text = TextPainter(
        text: TextSpan(
          text: '${i + 1}',
          style: TextStyle(color: colors.onPrimary, fontSize: 16),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(canvas, xy - Offset(text.width / 2, text.height / 2));
    }
    for (final p in [...fleet, ?bus]) {
      final xy = project(p);
      canvas.save();
      canvas.translate(xy.dx, xy.dy);
      canvas.rotate(heading * math.pi / 180);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(-10, -16, 20, 32),
          const Radius.circular(4),
        ),
        Paint()..color = Colors.amber,
      );
      canvas.drawRect(
        const Rect.fromLTWH(-7, -11, 14, 8),
        Paint()..color = Colors.black,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _RoutePainter oldDelegate) => true;
}
