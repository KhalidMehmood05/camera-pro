import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../engine/homography.dart';

/// A detected card in one frame. Corners are normalised image coordinates
/// (0..1) ordered clockwise from top-left.
class DetectedCard {
  const DetectedCard({
    required this.corners,
    required this.confidence,
    required this.areaFraction,
  });

  final List<Offset> corners;
  final double confidence;
  final double areaFraction;

  Offset get centroid => centroidOf(corners);

  DetectedCard copyWith({List<Offset>? corners}) => DetectedCard(
        corners: corners ?? this.corners,
        confidence: confidence,
        areaFraction: areaFraction,
      );
}

/// Lightweight on-device card detector working on the camera's luminance
/// (Y) plane.
///
/// Pipeline (deliberately dependency-free so it runs offline at 10-15 fps on
/// modest hardware without OpenCV's APK size / native build cost):
///   1. Downsample the Y plane to a ~160px-wide grid.
///   2. Adaptive threshold: a playing-card face is bright against most
///      performance backgrounds.
///   3. Largest 4-connected bright component (rejects windows, lamps and
///      other bright clutter as separate components).
///   4. Convex hull of the component, simplified to a quadrilateral.
///   5. Geometric validation: area fraction, card aspect ratio
///      (short/long ~= 0.71) and fill ratio. Anything implausible is
///      rejected, so the overlay never renders on a bad guess.
///
/// Known limits (documented in the README): it finds the card's position,
/// not its rank/suit - the original card is the one configured in settings,
/// which is how the effect is performed anyway. It needs reasonable
/// contrast between the white card face and the background.
class CardDetector {
  CardDetector({this.minConfidence = 0.45});

  double minConfidence;

  /// [luminance] is the Y plane bytes, [width]/[height] the frame size and
  /// [bytesPerRow] the plane stride (may exceed width).
  DetectedCard? detect(
    Uint8List luminance,
    int width,
    int height,
    int bytesPerRow,
  ) {
    if (width < 32 || height < 32) return null;
    final step = math.max(2, width ~/ 160);
    final gw = width ~/ step;
    final gh = height ~/ step;
    if (gw < 16 || gh < 16) return null;

    // Sample grid + statistics.
    final grid = Uint8List(gw * gh);
    var sum = 0.0;
    for (var gy = 0; gy < gh; gy++) {
      final row = gy * step * bytesPerRow;
      for (var gx = 0; gx < gw; gx++) {
        final v = luminance[row + gx * step];
        grid[gy * gw + gx] = v;
        sum += v;
      }
    }
    final mean = sum / grid.length;
    var varSum = 0.0;
    for (final v in grid) {
      final d = v - mean;
      varSum += d * d;
    }
    final std = math.sqrt(varSum / grid.length);

    // A card face is near-white. Threshold adapts to scene brightness but
    // stays in a sane absolute band so a uniformly bright scene (or a dark
    // one with no card) produces no detection.
    var threshold = mean + 0.85 * std;
    threshold = threshold.clamp(135.0, 215.0);
    // Higher required confidence -> stricter (brighter) threshold.
    threshold += (minConfidence - 0.45) * 40;

    final bright = Uint8List(gw * gh);
    var brightCount = 0;
    for (var i = 0; i < grid.length; i++) {
      if (grid[i] > threshold) {
        bright[i] = 1;
        brightCount++;
      }
    }
    final brightFraction = brightCount / grid.length;
    if (brightFraction < 0.015 || brightFraction > 0.8) return null;

    // Largest 4-connected component (iterative flood fill).
    final label = Int32List(gw * gh);
    var bestLabel = 0;
    var bestSize = 0;
    var currentLabel = 0;
    final stack = <int>[];
    for (var i = 0; i < bright.length; i++) {
      if (bright[i] == 0 || label[i] != 0) continue;
      currentLabel++;
      var size = 0;
      stack
        ..clear()
        ..add(i);
      label[i] = currentLabel;
      while (stack.isNotEmpty) {
        final p = stack.removeLast();
        size++;
        final x = p % gw;
        final y = p ~/ gw;
        if (x > 0 && bright[p - 1] == 1 && label[p - 1] == 0) {
          label[p - 1] = currentLabel;
          stack.add(p - 1);
        }
        if (x < gw - 1 && bright[p + 1] == 1 && label[p + 1] == 0) {
          label[p + 1] = currentLabel;
          stack.add(p + 1);
        }
        if (y > 0 && bright[p - gw] == 1 && label[p - gw] == 0) {
          label[p - gw] = currentLabel;
          stack.add(p - gw);
        }
        if (y < gh - 1 && bright[p + gw] == 1 && label[p + gw] == 0) {
          label[p + gw] = currentLabel;
          stack.add(p + gw);
        }
      }
      if (size > bestSize) {
        bestSize = size;
        bestLabel = currentLabel;
      }
    }
    if (bestSize == 0) return null;
    final componentFraction = bestSize / grid.length;
    if (componentFraction < 0.02 || componentFraction > 0.75) return null;

    // Component points in aspect-corrected coordinates (x scaled by the
    // frame aspect ratio). Normalised 0..1 coordinates would distort the
    // card's aspect ratio on any non-square frame, breaking validation.
    final aspect = width / height;
    final points = <Offset>[];
    for (var gy = 0; gy < gh; gy++) {
      for (var gx = 0; gx < gw; gx++) {
        if (label[gy * gw + gx] == bestLabel) {
          points.add(Offset((gx + 0.5) / gw * aspect, (gy + 0.5) / gh));
        }
      }
    }

    final hull = _convexHull(points);
    if (hull.length < 4) return null;
    final quad = _approximateQuad(hull);
    if (quad == null) return null;
    // Validate geometry in aspect-corrected space, then convert the
    // corners back to normalised image coordinates for the caller.
    final corrected = orderCorners(quad);
    final corners = [
      for (final c in corrected) Offset(c.dx / aspect, c.dy),
    ];

    // Geometric validation (aspect-corrected space; area is scaled by
    // the aspect ratio, so divide it back out for the fraction checks).
    final quadArea = polygonArea(corrected) / aspect;
    if (quadArea < 0.02 || quadArea > 0.8) return null;
    final edges = [
      for (var i = 0; i < 4; i++)
        (corrected[(i + 1) % 4] - corrected[i]).distance,
    ];
    final shortEdge = (edges[0] + edges[2]) / 2;
    final longEdge = (edges[1] + edges[3]) / 2;
    final ratio = math.min(shortEdge, longEdge) /
        math.max(shortEdge, longEdge);
    // Standard card ratio is 0.714; allow perspective foreshortening.
    if (ratio < 0.42 || ratio > 0.92) return null;
    final fill = componentFraction / quadArea;
    if (fill < 0.62 || fill > 1.15) return null;

    final ratioScore = 1 - ((ratio - 0.714).abs() / 0.714).clamp(0.0, 1.0);
    final fillScore = (1 - (1 - fill).abs()).clamp(0.0, 1.0);
    final confidence = (0.55 * ratioScore + 0.45 * fillScore).clamp(0.0, 1.0);
    if (confidence < minConfidence) return null;

    return DetectedCard(
      corners: corners,
      confidence: confidence,
      areaFraction: quadArea,
    );
  }

  /// Andrew's monotone chain convex hull.
  List<Offset> _convexHull(List<Offset> points) {
    final pts = [...points]..sort((a, b) {
        final c = a.dx.compareTo(b.dx);
        return c != 0 ? c : a.dy.compareTo(b.dy);
      });
    if (pts.length < 4) return pts;
    double cross(Offset o, Offset a, Offset b) =>
        (a.dx - o.dx) * (b.dy - o.dy) - (a.dy - o.dy) * (b.dx - o.dx);
    final lower = <Offset>[];
    for (final p in pts) {
      while (lower.length >= 2 &&
          cross(lower[lower.length - 2], lower.last, p) <= 0) {
        lower.removeLast();
      }
      lower.add(p);
    }
    final upper = <Offset>[];
    for (final p in pts.reversed) {
      while (upper.length >= 2 &&
          cross(upper[upper.length - 2], upper.last, p) <= 0) {
        upper.removeLast();
      }
      upper.add(p);
    }
    lower.removeLast();
    upper.removeLast();
    return [...lower, ...upper];
  }

  /// Simplifies a hull to four corners. Tries Douglas-Peucker with growing
  /// epsilon; falls back to extreme points.
  List<Offset>? _approximateQuad(List<Offset> hull) {
    if (hull.length == 4) return hull;
    var perimeter = 0.0;
    for (var i = 0; i < hull.length; i++) {
      perimeter += (hull[(i + 1) % hull.length] - hull[i]).distance;
    }
    for (final factor in [0.01, 0.02, 0.03, 0.045, 0.06, 0.09]) {
      final approx = _douglasPeuckerClosed(hull, perimeter * factor);
      if (approx.length == 4) return approx;
      if (approx.length < 4) break;
    }
    // Extreme-point fallback: TL/BR by x+y, TR/BL by x-y.
    Offset? tl, tr, br, bl;
    var minSum = double.infinity, maxSum = -double.infinity;
    var minDiff = double.infinity, maxDiff = -double.infinity;
    for (final p in hull) {
      final s = p.dx + p.dy;
      final d = p.dx - p.dy;
      if (s < minSum) {
        minSum = s;
        tl = p;
      }
      if (s > maxSum) {
        maxSum = s;
        br = p;
      }
      if (d > maxDiff) {
        maxDiff = d;
        tr = p;
      }
      if (d < minDiff) {
        minDiff = d;
        bl = p;
      }
    }
    final quad = [tl, tr, br, bl];
    if (quad.toSet().length < 4) return null;
    return quad.cast<Offset>();
  }

  List<Offset> _douglasPeuckerClosed(List<Offset> pts, double epsilon) {
    if (pts.length < 5) return pts;
    // Split the ring at the point farthest from pts[0], simplify both arcs.
    var far = 0;
    var best = -1.0;
    for (var i = 1; i < pts.length; i++) {
      final d = (pts[i] - pts[0]).distanceSquared;
      if (d > best) {
        best = d;
        far = i;
      }
    }
    final arcA = pts.sublist(0, far + 1);
    final arcB = [...pts.sublist(far), pts[0]];
    final a = _douglasPeucker(arcA, epsilon);
    final b = _douglasPeucker(arcB, epsilon);
    // Join, dropping duplicated join endpoints.
    return [...a.sublist(0, a.length - 1), ...b.sublist(0, b.length - 1)];
  }

  List<Offset> _douglasPeucker(List<Offset> pts, double epsilon) {
    if (pts.length < 3) return pts;
    final start = pts.first;
    final end = pts.last;
    final line = end - start;
    final len = line.distance;
    var maxDist = 0.0;
    var index = 0;
    for (var i = 1; i < pts.length - 1; i++) {
      final p = pts[i] - start;
      final dist = len == 0
          ? p.distance
          : (line.dx * p.dy - line.dy * p.dx).abs() / len;
      if (dist > maxDist) {
        maxDist = dist;
        index = i;
      }
    }
    if (maxDist <= epsilon) return [start, end];
    final left = _douglasPeucker(pts.sublist(0, index + 1), epsilon);
    final right = _douglasPeucker(pts.sublist(index), epsilon);
    return [...left.sublist(0, left.length - 1), ...right];
  }
}
