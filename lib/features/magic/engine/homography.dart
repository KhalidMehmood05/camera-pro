import 'dart:math' as math;
import 'dart:ui';

/// Geometry helpers for the perspective replacement renderer.
///
/// A homography maps the flat replacement-card rectangle onto the four
/// detected corners of the physical card, so the overlay inherits the
/// card's perspective, rotation and scale instead of floating as a
/// screen-aligned rectangle.

/// Orders four points clockwise starting at the visual top-left.
List<Offset> orderCorners(List<Offset> points) {
  assert(points.length == 4);
  final cx = points.fold<double>(0, (a, p) => a + p.dx) / 4;
  final cy = points.fold<double>(0, (a, p) => a + p.dy) / 4;
  final sorted = [...points]..sort((a, b) {
      final aa = math.atan2(a.dy - cy, a.dx - cx);
      final ab = math.atan2(b.dy - cy, b.dx - cx);
      return aa.compareTo(ab);
    });
  // atan2 order is clockwise in screen coords (y down), starting at angle
  // -pi (pointing left). Rotate so index 0 is the top-left-most corner.
  var start = 0;
  var best = double.infinity;
  for (var i = 0; i < 4; i++) {
    final score = sorted[i].dx + sorted[i].dy;
    if (score < best) {
      best = score;
      start = i;
    }
  }
  return [for (var i = 0; i < 4; i++) sorted[(start + i) % 4]];
}

/// Ensures the top edge is a short edge of the card (a playing card is
/// taller than wide). If the card is presented sideways, rotates the corner
/// list so the replacement is not stretched. [flip180] additionally rotates
/// by two corners for upside-down presentation.
List<Offset> orientCardCorners(List<Offset> corners, {bool flip180 = false}) {
  var c = corners;
  final top = (c[1] - c[0]).distance;
  final side = (c[3] - c[0]).distance;
  if (top > side) {
    c = [c[1], c[2], c[3], c[0]];
  }
  if (flip180) {
    c = [c[2], c[3], c[0], c[1]];
  }
  return c;
}

double polygonArea(List<Offset> p) {
  var sum = 0.0;
  for (var i = 0; i < p.length; i++) {
    final a = p[i];
    final b = p[(i + 1) % p.length];
    sum += a.dx * b.dy - b.dx * a.dy;
  }
  return sum.abs() / 2;
}

Offset centroidOf(List<Offset> p) {
  var x = 0.0, y = 0.0;
  for (final o in p) {
    x += o.dx;
    y += o.dy;
  }
  return Offset(x / p.length, y / p.length);
}

/// Solves the 3x3 homography mapping [src] (4 points) onto [dst] (4 points).
/// Returns 9 row-major coefficients with h[8] == 1, or null if degenerate.
List<double>? solveHomography(List<Offset> src, List<Offset> dst) {
  // Build the 8x8 linear system A h = b.
  final a = List.generate(8, (_) => List<double>.filled(8, 0));
  final b = List<double>.filled(8, 0);
  for (var i = 0; i < 4; i++) {
    final x = src[i].dx, y = src[i].dy;
    final u = dst[i].dx, v = dst[i].dy;
    a[2 * i] = [x, y, 1, 0, 0, 0, -u * x, -u * y];
    b[2 * i] = u;
    a[2 * i + 1] = [0, 0, 0, x, y, 1, -v * x, -v * y];
    b[2 * i + 1] = v;
  }
  final h = _gaussianElimination(a, b);
  if (h == null) return null;
  return [...h, 1.0];
}

List<double>? _gaussianElimination(List<List<double>> a, List<double> b) {
  final n = b.length;
  final m = [for (var i = 0; i < n; i++) [...a[i], b[i]]];
  for (var col = 0; col < n; col++) {
    var pivot = col;
    for (var r = col + 1; r < n; r++) {
      if (m[r][col].abs() > m[pivot][col].abs()) pivot = r;
    }
    if (m[pivot][col].abs() < 1e-12) return null;
    if (pivot != col) {
      final tmp = m[col];
      m[col] = m[pivot];
      m[pivot] = tmp;
    }
    final div = m[col][col];
    for (var j = col; j <= n; j++) {
      m[col][j] /= div;
    }
    for (var r = 0; r < n; r++) {
      if (r == col) continue;
      final factor = m[r][col];
      if (factor == 0) continue;
      for (var j = col; j <= n; j++) {
        m[r][j] -= factor * m[col][j];
      }
    }
  }
  return [for (var i = 0; i < n; i++) m[i][n]];
}

/// Applies homography [h] to point [p].
Offset applyHomography(List<double> h, Offset p) {
  final w = h[6] * p.dx + h[7] * p.dy + h[8];
  return Offset(
    (h[0] * p.dx + h[1] * p.dy + h[2]) / w,
    (h[3] * p.dx + h[4] * p.dy + h[5]) / w,
  );
}

/// Maps a normalised image-stream point to normalised preview space for a
/// portrait-locked device.
///
/// The image buffer is in sensor orientation. Rotating it by the sensor
/// orientation (clockwise) makes it upright for both lenses in portrait
/// (the standard ML Kit rotation-compensation formula with device
/// rotation 0). The front preview is additionally mirrored horizontally,
/// while the image stream is not, so front points are mirrored after
/// rotation. Mirroring reverses corner winding; callers must re-order
/// mapped corners (see orderCorners) before rendering.
Offset imageToPreviewPoint(
  Offset p, {
  required int sensorOrientation,
  required bool isFront,
  required bool mirrorFront,
}) {
  final rotation = sensorOrientation % 360;
  var q = switch (rotation) {
    90 => Offset(1 - p.dy, p.dx),
    180 => Offset(1 - p.dx, 1 - p.dy),
    270 => Offset(p.dy, 1 - p.dx),
    _ => p,
  };
  if (isFront && mirrorFront) {
    q = Offset(1 - q.dx, q.dy);
  }
  return q;
}
