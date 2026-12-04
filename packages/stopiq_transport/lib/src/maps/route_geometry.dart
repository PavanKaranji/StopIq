import 'dart:math' as math;

class GeoPoint {
  final double lat, lng;
  const GeoPoint(this.lat, this.lng);
  Map<String, double> toJson() => {'lat': lat, 'lng': lng};
}

double distanceMeters(GeoPoint a, GeoPoint b) {
  const r = 6371000.0;
  final p1 = a.lat * math.pi / 180, p2 = b.lat * math.pi / 180;
  final dp = p2 - p1, dl = (b.lng - a.lng) * math.pi / 180;
  final h =
      math.pow(math.sin(dp / 2), 2) +
      math.cos(p1) * math.cos(p2) * math.pow(math.sin(dl / 2), 2);
  return 2 * r * math.asin(math.sqrt(h.clamp(0, 1)));
}

double segmentDistance(GeoPoint p, GeoPoint a, GeoPoint b) {
  final scale = math.cos(p.lat * math.pi / 180),
      x = (b.lng - a.lng) * scale,
      y = b.lat - a.lat;
  final px = (p.lng - a.lng) * scale, py = p.lat - a.lat;
  final t = x * x + y * y == 0
      ? 0.0
      : ((px * x + py * y) / (x * x + y * y)).clamp(0.0, 1.0);
  return distanceMeters(
    p,
    GeoPoint(a.lat + t * (b.lat - a.lat), a.lng + t * (b.lng - a.lng)),
  );
}

List<GeoPoint> simplifyRoute(
  List<GeoPoint> points, {
  double toleranceMeters = 8,
}) {
  if (points.length < 3) return List.of(points);
  var farthest = 0.0, index = 0;
  for (var i = 1; i < points.length - 1; i++) {
    final distance = segmentDistance(points[i], points.first, points.last);
    if (distance > farthest) {
      farthest = distance;
      index = i;
    }
  }
  if (farthest <= toleranceMeters) return [points.first, points.last];
  final left = simplifyRoute(
    points.sublist(0, index + 1),
    toleranceMeters: toleranceMeters,
  );
  return [
    ...left.take(left.length - 1),
    ...simplifyRoute(points.sublist(index), toleranceMeters: toleranceMeters),
  ];
}

class DwellDetector {
  GeoPoint? anchor;
  DateTime? since;
  bool suggested = false;
  bool add(GeoPoint point, DateTime at) {
    if (anchor == null || distanceMeters(anchor!, point) > 25) {
      anchor = point;
      since = at;
      suggested = false;
    }
    if (!suggested && at.difference(since!).inSeconds >= 45) {
      suggested = true;
      return true;
    }
    return false;
  }
}
