/** Preserve the prototype's Douglas–Peucker simplification (degree-space epsilon). */
export function simplifyPolyline(
  points: Array<{ lat: number; lng: number }>,
  epsilon = 0.00015,
): Array<{ lat: number; lng: number }> {
  if (points.length <= 2) return points;
  const first = points[0],
    last = points[points.length - 1],
    dx = last.lng - first.lng,
    dy = last.lat - first.lat;
  let furthest = 0,
    index = 0;
  for (let i = 1; i < points.length - 1; i++) {
    const p = points[i],
      length = dx * dx + dy * dy;
    const fraction =
      length === 0
        ? 0
        : Math.max(
            0,
            Math.min(
              1,
              ((p.lng - first.lng) * dx + (p.lat - first.lat) * dy) / length,
            ),
          );
    const distance = Math.hypot(
      p.lng - first.lng - fraction * dx,
      p.lat - first.lat - fraction * dy,
    );
    if (distance > furthest) {
      furthest = distance;
      index = i;
    }
  }
  if (furthest <= epsilon) return [first, last];
  const left = simplifyPolyline(points.slice(0, index + 1), epsilon),
    right = simplifyPolyline(points.slice(index), epsilon);
  return [...left.slice(0, -1), ...right];
}
