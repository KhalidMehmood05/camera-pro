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
  CardDetector({this.minConfidence = 0.6});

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

    // A card face is near-white against most backgrounds; a card back is
    // dark/mid-toned against a lighter table or window. Try both
    // polarities and keep the more confident, geometrically valid result.
    // Strict validation is what stops the overlay painting a card over an
    // empty scene: bright windows/walls fail aspect, fill or texture.
    DetectedCard? best;
    for (final brightPolarity in [true, false]) {
      final result = _detectPolarity(
        grid, gw, gh, mean, std, width / height,
        brightPolarity: brightPolarity,
      );
      if (result != null &&
          (best == null || result.confidence > best.confidence)) {
        best = result;
      }
    }
    // Fallback: edge-based detection. A white card on a cream board/wall
    // has almost no brightness contrast, so polarity thresholding merges
    // card and background - but the card's outline is still a strong
    // closed contour. Find contours, fit quads, validate geometry.
    best ??= _detectHough(grid, gw, gh, width / height);
    best ??= _detectEdges(grid, gw, gh, width / height);
    return best;
  }

  DetectedCard? _detectEdges(Uint8List grid, int gw, int gh, double aspect) {
    // Light 3x3 blur to suppress sensor noise before gradients.
    final blur = Uint8List(gw * gh);
    for (var y = 0; y < gh; y++) {
      for (var x = 0; x < gw; x++) {
        var s = 0, n = 0;
        for (var dy = -1; dy <= 1; dy++) {
          for (var dx = -1; dx <= 1; dx++) {
            final xx = x + dx, yy = y + dy;
            if (xx < 0 || yy < 0 || xx >= gw || yy >= gh) continue;
            s += grid[yy * gw + xx];
            n++;
          }
        }
        blur[y * gw + x] = s ~/ n;
      }
    }
    // Gradient magnitude + adaptive threshold.
    final grad = Float64List(gw * gh);
    var gSum = 0.0;
    // Wide (±2) differences: a white-on-cream card edge is a gradual
    // ramp, and a narrow difference under-reads it below threshold.
    for (var y = 2; y < gh - 2; y++) {
      for (var x = 2; x < gw - 2; x++) {
        final gx = blur[y * gw + x + 2] - blur[y * gw + x - 2];
        final gy = blur[(y + 2) * gw + x] - blur[(y - 2) * gw + x];
        final m = (gx.abs() + gy.abs()).toDouble();
        grad[y * gw + x] = m;
        gSum += m;
      }
    }
    final gMean = gSum / grad.length;
    var gVar = 0.0;
    for (final m in grad) {
      final d = m - gMean;
      gVar += d * d;
    }
    final gStd = math.sqrt(gVar / grad.length);
    final threshold = (gMean + 0.5 * gStd).clamp(18.0, 42.0);

    final edges = Uint8List(gw * gh);
    for (var i = 0; i < grad.length; i++) {
      if (grad[i] > threshold) edges[i] = 1;
    }
    // Connected components of edge pixels (8-connected: outlines are
    // diagonal). Evaluate the largest few as candidate card outlines.
    final label = Int32List(gw * gh);
    final components = <int, List<int>>{};
    var current = 0;
    final stack = <int>[];
    for (var i = 0; i < edges.length; i++) {
      if (edges[i] == 0 || label[i] != 0) continue;
      current++;
      final members = <int>[];
      stack
        ..clear()
        ..add(i);
      label[i] = current;
      while (stack.isNotEmpty) {
        final p = stack.removeLast();
        members.add(p);
        final x = p % gw, y = p ~/ gw;
        for (var dy = -1; dy <= 1; dy++) {
          for (var dx = -1; dx <= 1; dx++) {
            final xx = x + dx, yy = y + dy;
            if (xx < 0 || yy < 0 || xx >= gw || yy >= gh) continue;
            final q = yy * gw + xx;
            if (edges[q] == 1 && label[q] == 0) {
              label[q] = current;
              stack.add(q);
            }
          }
        }
      }
      if (members.length >= 60) components[current] = members;
    }
    final sorted = components.values.toList()
      ..sort((a, b) => b.length.compareTo(a.length));

    DetectedCard? best;
    for (final members in sorted.take(8)) {
      final result = _quadFromOutline(members, grid, edges, gw, gh, aspect);
      if (result != null &&
          (best == null || result.confidence > best.confidence)) {
        best = result;
      }
    }
    return best;
  }

  /// Validates one edge component as a card outline: hull -> quad ->
  /// geometry, frame margin, perimeter edge support, interior print.
  DetectedCard? _quadFromOutline(
    List<int> members,
    Uint8List grid,
    Uint8List edges,
    int gw,
    int gh,
    double aspect,
  ) {
    final points = [
      for (final p in members)
        Offset(((p % gw) + 0.5) / gw * aspect, ((p ~/ gw) + 0.5) / gh),
    ];
    final hull = _convexHull(points);
    if (hull.length < 4) return null;
    final quad = _approximateQuad(hull);
    if (quad == null) return null;
    final corrected = orderCorners(quad);
    final corners = [
      for (final c in corrected) Offset(c.dx / aspect, c.dy),
    ];
    final quadArea = polygonArea(corrected) / aspect;
    if (quadArea < 0.03 || quadArea > 0.45) return null;
    final edgeLens = [
      for (var i = 0; i < 4; i++)
        (corrected[(i + 1) % 4] - corrected[i]).distance,
    ];
    final shortEdge = (edgeLens[0] + edgeLens[2]) / 2;
    final longEdge = (edgeLens[1] + edgeLens[3]) / 2;
    final ratio =
        math.min(shortEdge, longEdge) / math.max(shortEdge, longEdge);
    if (ratio < 0.52 || ratio > 0.85) return null;
    for (final c in corners) {
      if (c.dx < 0.015 || c.dx > 0.985 || c.dy < 0.015 || c.dy > 0.985) {
        return null;
      }
    }

    // Perimeter support: most of the quad boundary must sit on real
    // edge pixels (within 2 grid cells), not be an invented hull.
    var supported = 0, sampled = 0;
    for (var i = 0; i < 4; i++) {
      final a = corners[i], b = corners[(i + 1) % 4];
      const steps = 40;
      for (var s = 0; s <= steps; s++) {
        final px = a.dx + (b.dx - a.dx) * s / steps;
        final py = a.dy + (b.dy - a.dy) * s / steps;
        final cx = (px * gw).round(), cy = (py * gh).round();
        sampled++;
        var found = false;
        for (var dy = -2; dy <= 2 && !found; dy++) {
          for (var dx = -2; dx <= 2; dx++) {
            final xx = cx + dx, yy = cy + dy;
            if (xx >= 0 && yy >= 0 && xx < gw && yy < gh &&
                edges[yy * gw + xx] == 1) {
              found = true;
              break;
            }
          }
        }
        if (found) supported++;
      }
    }
    final support = supported / sampled;
    if (support < 0.45) return null;

    // Interior print + texture, sampled on a shrunken quad.
    final centroid = centroidOf(corners);
    final inner = [
      for (final c in corners) centroid + (c - centroid) * 0.9,
    ];
    var inside = 0;
    var sum = 0.0, sqSum = 0.0;
    final values = <int>[];
    for (var gy = 0; gy < gh; gy++) {
      for (var gx = 0; gx < gw; gx++) {
        if (!_insideQuad((gx + 0.5) / gw, (gy + 0.5) / gh, inner)) {
          continue;
        }
        final v = grid[gy * gw + gx];
        inside++;
        sum += v;
        sqSum += v * v;
        values.add(v);
      }
    }
    if (inside < 40) return null;
    final mean = sum / inside;
    final std = math.sqrt(
        (sqSum / inside - mean * mean).clamp(0.0, double.infinity));
    if (std < 12) return null;
    var contrast = 0;
    for (final v in values) {
      if ((v - mean).abs() > 45) contrast++;
    }
    final contrastFraction = contrast / inside;
    if (contrastFraction < 0.015 || contrastFraction > 0.55) return null;

    final ratioScore = 1 - ((ratio - 0.714).abs() / 0.714).clamp(0.0, 1.0);
    final textureScore = (std / 40).clamp(0.0, 1.0);
    final confidence =
        (0.35 * ratioScore + 0.4 * support + 0.25 * textureScore)
            .clamp(0.0, 1.0);
    if (confidence < minConfidence - 0.08) return null;
    return DetectedCard(
      corners: corners,
      confidence: confidence,
      areaFraction: quadArea,
    );
  }

  /// Hough-transform line detection: a presented card is four long
  /// straight edges. Unlike contour tracing, this still works when the
  /// outline is fragmented, weak (white on cream), or touching fingers
  /// and clothing, because each edge votes as a whole line.
  DetectedCard? _detectHough(Uint8List grid, int gw, int gh, double aspect) {
    // Blur + wide-difference gradients (see _detectEdges).
    final blur = Uint8List(gw * gh);
    for (var y = 0; y < gh; y++) {
      for (var x = 0; x < gw; x++) {
        var s = 0, n = 0;
        for (var dy = -1; dy <= 1; dy++) {
          for (var dx = -1; dx <= 1; dx++) {
            final xx = x + dx, yy = y + dy;
            if (xx < 0 || yy < 0 || xx >= gw || yy >= gh) continue;
            s += grid[yy * gw + xx];
            n++;
          }
        }
        blur[y * gw + x] = s ~/ n;
      }
    }
    final gradX = Float64List(gw * gh);
    final gradY = Float64List(gw * gh);
    final gradM = Float64List(gw * gh);
    var gSum = 0.0;
    for (var y = 2; y < gh - 2; y++) {
      for (var x = 2; x < gw - 2; x++) {
        final gx = (blur[y * gw + x + 2] - blur[y * gw + x - 2]).toDouble();
        final gy = (blur[(y + 2) * gw + x] - blur[(y - 2) * gw + x])
            .toDouble();
        gradX[y * gw + x] = gx;
        gradY[y * gw + x] = gy;
        final m = gx.abs() + gy.abs();
        gradM[y * gw + x] = m;
        gSum += m;
      }
    }
    final gMean = gSum / gradM.length;
    var gVar = 0.0;
    for (final m in gradM) {
      final d = m - gMean;
      gVar += d * d;
    }
    final gStd = math.sqrt(gVar / gradM.length);
    final threshold = (gMean + 0.3 * gStd).clamp(13.0, 24.0);

    // Edge points in aspect-corrected coordinates, strongest first.
    final edgeIdx = <int>[];
    final edges = Uint8List(gw * gh);
    for (var i = 0; i < gradM.length; i++) {
      if (gradM[i] > threshold) {
        edgeIdx.add(i);
        edges[i] = 1;
      }
    }
    if (edgeIdx.length < 80) return null;
    edgeIdx.sort((a, b) => gradM[b].compareTo(gradM[a]));
    final points = edgeIdx.take(14000).toList();

    // Hough accumulator: theta 0..179 (line normal), rho bins of 0.008.
    const thetaBins = 180;
    const rhoMin = -1.6;
    const rhoStep = 0.008;
    const rhoBins = 450;
    final acc = Int32List(thetaBins * rhoBins);
    final cosT = [for (var i = 0; i < thetaBins; i++) math.cos(i * math.pi / 180)];
    final sinT = [for (var i = 0; i < thetaBins; i++) math.sin(i * math.pi / 180)];
    for (final i in points) {
      final x = i % gw, y = i ~/ gw;
      final px = (x + 0.5) / gw * aspect;
      final py = (y + 0.5) / gh;
      // Gradient normal in corrected space.
      final nx = gradX[i] / aspect;
      final ny = gradY[i];
      var theta = math.atan2(ny, nx) * 180 / math.pi;
      if (theta < 0) theta += 180;
      final centre = theta.round() % thetaBins;
      for (var dt = -2; dt <= 2; dt++) {
        final tb = (centre + dt) % thetaBins;
        final rho = px * cosT[tb] + py * sinT[tb];
        final rb = ((rho - rhoMin) / rhoStep).round();
        if (rb >= 0 && rb < rhoBins) acc[tb * rhoBins + rb]++;
      }
    }

    // Peak lines with non-maximum suppression.
    final cells = <int>[];
    for (var i = 0; i < acc.length; i++) {
      if (acc[i] >= 12) cells.add(i);
    }
    cells.sort((a, b) => acc[b].compareTo(acc[a]));
    final lines = <({double theta, double rho, int votes})>[];
    for (final cell in cells) {
      if (lines.length >= 30) break;
      final tb = cell ~/ rhoBins;
      final rb = cell % rhoBins;
      final theta = tb.toDouble();
      final rho = rhoMin + rb * rhoStep;
      var suppressed = false;
      for (final l in lines) {
        var dTheta = (l.theta - theta).abs();
        if (dTheta > 90) dTheta = 180 - dTheta;
        // Parallel lines on opposite sides have rho of opposite sign
        // when theta wraps; compare in a canonical frame.
        final sameSide = (l.theta - theta).abs() <= 90;
        final dRho = sameSide ? (l.rho - rho).abs() : (l.rho + rho).abs();
        if (dTheta < 5 && dRho < 0.035) {
          suppressed = true;
          break;
        }
      }
      if (!suppressed) {
        lines.add((theta: theta, rho: rho, votes: acc[cell]));
      }
    }
    if (lines.length < 4) return null;

    // Candidate quads: two pairs of near-parallel lines, pairs roughly
    // perpendicular, forming a card-ratio rectangle. Collect candidates
    // first and validate only the strongest by total line votes, so a
    // busy scene cannot make this combinatorially slow.
    final pairs = <({int a, int b, double sep})>[];
    for (var a = 0; a < lines.length; a++) {
      for (var b = a + 1; b < lines.length; b++) {
        if (!_nearParallel(lines[a].theta, lines[b].theta)) continue;
        final sep = _lineSeparation(lines[a], lines[b]);
        if (sep < 0.12 || sep > 0.85) continue;
        pairs.add((a: a, b: b, sep: sep));
      }
    }
    final candidates = <({List<Offset> quad, int votes})>[];
    for (var i = 0; i < pairs.length; i++) {
      for (var j = i + 1; j < pairs.length; j++) {
        final p1 = pairs[i], p2 = pairs[j];
        if ({p1.a, p1.b}.intersection({p2.a, p2.b}).isNotEmpty) continue;
        if (!_nearPerpendicular(lines[p1.a].theta, lines[p2.a].theta)) {
          continue;
        }
        final ratio = math.min(p1.sep, p2.sep) / math.max(p1.sep, p2.sep);
        if (ratio < 0.55 || ratio > 0.85) continue;
        final quad = _quadFromLines(
          lines[p1.a], lines[p1.b], lines[p2.a], lines[p2.b], aspect,
        );
        if (quad == null) continue;
        candidates.add((
          quad: quad,
          votes: lines[p1.a].votes +
              lines[p1.b].votes +
              lines[p2.a].votes +
              lines[p2.b].votes,
        ));
      }
    }
    candidates.sort((a, b) => b.votes.compareTo(a.votes));
    DetectedCard? best;
    var bestScore = -1.0;
    for (final cand in candidates.take(14)) {
      final result = _validateHoughQuad(
          cand.quad, grid, edges, gw, gh, aspect, cand.votes);
      if (result != null && result.confidence > bestScore) {
        bestScore = result.confidence;
        best = result;
      }
    }
    return best;
  }

  bool _nearParallel(double t1, double t2) {
    var d = (t1 - t2).abs() % 180;
    if (d > 90) d = 180 - d;
    return d < 7;
  }

  bool _nearPerpendicular(double t1, double t2) {
    var d = (t1 - t2).abs() % 180;
    if (d > 90) d = 180 - d;
    return d > 80;
  }

  double _lineSeparation(
    ({double theta, double rho, int votes}) a,
    ({double theta, double rho, int votes}) b,
  ) {
    // Canonicalise b into a's theta frame (flip rho if theta wrapped).
    final sameSide = (a.theta - b.theta).abs() <= 90;
    final rhoB = sameSide ? b.rho : -b.rho;
    return (a.rho - rhoB).abs();
  }

  List<Offset>? _quadFromLines(
    ({double theta, double rho, int votes}) a,
    ({double theta, double rho, int votes}) b,
    ({double theta, double rho, int votes}) c,
    ({double theta, double rho, int votes}) d,
    double aspect,
  ) {
    Offset? intersect(
      ({double theta, double rho, int votes}) l1,
      ({double theta, double rho, int votes}) l2,
    ) {
      final t1 = l1.theta * math.pi / 180;
      final t2 = l2.theta * math.pi / 180;
      final a1 = math.cos(t1), b1 = math.sin(t1);
      final a2 = math.cos(t2), b2 = math.sin(t2);
      final det = a1 * b2 - a2 * b1;
      if (det.abs() < 0.2) return null;
      final x = (l1.rho * b2 - l2.rho * b1) / det;
      final y = (a1 * l2.rho - a2 * l1.rho) / det;
      return Offset(x, y);
    }

    final pts = [
      intersect(a, c),
      intersect(a, d),
      intersect(b, c),
      intersect(b, d),
    ];
    if (pts.any((p) => p == null)) return null;
    final corrected = orderCorners(pts.cast<Offset>());
    return [
      for (final p in corrected) Offset(p.dx / aspect, p.dy),
    ];
  }

  DetectedCard? _validateHoughQuad(
    List<Offset> corners,
    Uint8List grid,
    Uint8List edges,
    int gw,
    int gh,
    double aspect,
    int votes,
  ) {
    for (final c in corners) {
      if (c.dx < 0.03 || c.dx > 0.97 || c.dy < 0.03 || c.dy > 0.97) {
        return null;
      }
    }
    final corrected = [
      for (final c in corners) Offset(c.dx * aspect, c.dy),
    ];
    final quadArea = polygonArea(corrected) / aspect;
    if (quadArea < 0.055 || quadArea > 0.45) return null;

    // Perimeter edge support.
    var supported = 0, sampled = 0;
    for (var i = 0; i < 4; i++) {
      final a = corners[i], b = corners[(i + 1) % 4];
      const steps = 40;
      for (var s = 0; s <= steps; s++) {
        final px = a.dx + (b.dx - a.dx) * s / steps;
        final py = a.dy + (b.dy - a.dy) * s / steps;
        final cx = (px * gw).round(), cy = (py * gh).round();
        sampled++;
        var found = false;
        for (var dy = -2; dy <= 2 && !found; dy++) {
          for (var dx = -2; dx <= 2; dx++) {
            final xx = cx + dx, yy = cy + dy;
            if (xx >= 0 && yy >= 0 && xx < gw && yy < gh &&
                edges[yy * gw + xx] == 1) {
              found = true;
              break;
            }
          }
        }
        if (found) supported++;
      }
    }
    final support = supported / sampled;
    if (support < 0.38) return null;

    // Interior print/texture on a shrunken quad.
    final centroid = centroidOf(corners);
    final inner = [
      for (final c in corners) centroid + (c - centroid) * 0.9,
    ];
    var inside = 0;
    var sum = 0.0, sqSum = 0.0;
    final values = <int>[];
    for (var gy = 0; gy < gh; gy++) {
      for (var gx = 0; gx < gw; gx++) {
        if (!_insideQuad((gx + 0.5) / gw, (gy + 0.5) / gh, inner)) {
          continue;
        }
        final v = grid[gy * gw + gx];
        inside++;
        sum += v;
        sqSum += v * v;
        values.add(v);
      }
    }
    if (inside < 40) return null;
    final mean = sum / inside;
    final std = math.sqrt(
        (sqSum / inside - mean * mean).clamp(0.0, double.infinity));
    if (std < 11) return null;
    var contrast = 0;
    for (final v in values) {
      if ((v - mean).abs() > 42) contrast++;
    }
    final contrastFraction = contrast / inside;
    if (contrastFraction < 0.012 || contrastFraction > 0.55) return null;

    // The card must differ from its immediate surroundings. A sub-rectangle
    // invented inside a patterned board/wall has the same mean inside and
    // out; a real card (even white-on-cream) does not.
    final outer = [
      for (final c in corners) centroid + (c - centroid) * 1.18,
    ];
    var ringCount = 0;
    var ringSum = 0.0;
    for (var gy = 0; gy < gh; gy++) {
      for (var gx = 0; gx < gw; gx++) {
        final px = (gx + 0.5) / gw, py = (gy + 0.5) / gh;
        if (!_insideQuad(px, py, outer) || _insideQuad(px, py, corners)) {
          continue;
        }
        ringCount++;
        ringSum += grid[gy * gw + gx];
      }
    }
    if (ringCount > 20 && (mean - ringSum / ringCount).abs() < 10) {
      return null;
    }

    final edgeLens = [
      for (var i = 0; i < 4; i++)
        (corrected[(i + 1) % 4] - corrected[i]).distance,
    ];
    final shortEdge = (edgeLens[0] + edgeLens[2]) / 2;
    final longEdge = (edgeLens[1] + edgeLens[3]) / 2;
    final ratio =
        math.min(shortEdge, longEdge) / math.max(shortEdge, longEdge);
    final ratioScore = 1 - ((ratio - 0.714).abs() / 0.714).clamp(0.0, 1.0);
    final textureScore = (std / 40).clamp(0.0, 1.0);
    final voteScore = (votes / 220).clamp(0.0, 1.0);
    final confidence =
        (0.3 * ratioScore + 0.35 * support + 0.2 * textureScore +
                0.15 * voteScore)
            .clamp(0.0, 1.0);
    if (confidence < minConfidence - 0.12) return null;
    return DetectedCard(
      corners: corners,
      confidence: confidence,
      areaFraction: quadArea,
    );
  }


  DetectedCard? _detectPolarity(
    Uint8List grid,
    int gw,
    int gh,
    double mean,
    double std,
    double aspect, {
    required bool brightPolarity,
  }) {
    double threshold;
    if (brightPolarity) {
      threshold = (mean + 0.85 * std).clamp(135.0, 215.0);
      threshold += (minConfidence - 0.6) * 40;
    } else {
      threshold = (mean - 0.85 * std).clamp(35.0, 125.0);
      threshold -= (minConfidence - 0.6) * 40;
    }

    final mask = Uint8List(gw * gh);
    var maskCount = 0;
    for (var i = 0; i < grid.length; i++) {
      final hit = brightPolarity ? grid[i] > threshold : grid[i] < threshold;
      if (hit) {
        mask[i] = 1;
        maskCount++;
      }
    }
    final maskFraction = maskCount / grid.length;
    if (maskFraction < 0.02 || maskFraction > 0.6) return null;

    // Largest 4-connected component (iterative flood fill).
    final label = Int32List(gw * gh);
    var bestLabel = 0;
    var bestSize = 0;
    var currentLabel = 0;
    final stack = <int>[];
    for (var i = 0; i < mask.length; i++) {
      if (mask[i] == 0 || label[i] != 0) continue;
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
        if (x > 0 && mask[p - 1] == 1 && label[p - 1] == 0) {
          label[p - 1] = currentLabel;
          stack.add(p - 1);
        }
        if (x < gw - 1 && mask[p + 1] == 1 && label[p + 1] == 0) {
          label[p + 1] = currentLabel;
          stack.add(p + 1);
        }
        if (y > 0 && mask[p - gw] == 1 && label[p - gw] == 0) {
          label[p - gw] = currentLabel;
          stack.add(p - gw);
        }
        if (y < gh - 1 && mask[p + gw] == 1 && label[p + gw] == 0) {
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
    if (componentFraction < 0.025 || componentFraction > 0.55) return null;

    var compSum = 0.0;
    for (var i = 0; i < grid.length; i++) {
      if (label[i] == bestLabel) compSum += grid[i];
    }
    final compMean = compSum / bestSize;

    // Component points in aspect-corrected coordinates.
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
    final ordered = orderCorners(quad);
    // Pip/index holes erode the bright component at the card edges, so
    // the hull sits slightly inside the true card. Expand a touch about
    // the centroid so the overlay covers the whole physical card.
    final quadCentroid = centroidOf(ordered);
    final corrected = [
      for (final c in ordered)
        quadCentroid + (c - quadCentroid) * 1.05,
    ];
    final corners = [
      for (final c in corrected) Offset(c.dx / aspect, c.dy),
    ];

    final quadArea = polygonArea(corrected) / aspect;
    if (quadArea < 0.03 || quadArea > 0.45) return null;
    final edges = [
      for (var i = 0; i < 4; i++)
        (corrected[(i + 1) % 4] - corrected[i]).distance,
    ];
    final shortEdge = (edges[0] + edges[2]) / 2;
    final longEdge = (edges[1] + edges[3]) / 2;
    final ratio = math.min(shortEdge, longEdge) /
        math.max(shortEdge, longEdge);
    // Standard card ratio is 0.714; allow modest perspective foreshortening
    // only. A loose range here is what let room features pass as cards.
    if (ratio < 0.52 || ratio > 0.85) return null;
    final fill = componentFraction / quadArea;
    if (fill < 0.75 || fill > 1.12) return null;

    // The whole card must be inside the frame. A background board/wall
    // rectangle extends to (or beyond) the frame edges; a presented card
    // does not. This rejects the classic false lock onto a white board.
    for (final c in corners) {
      if (c.dx < 0.015 || c.dx > 0.985 || c.dy < 0.015 || c.dy > 0.985) {
        return null;
      }
    }

    // Interior print check: inside the quad there must be a meaningful
    // fraction of strongly contrasting pixels - pips/indices on a face,
    // the printed pattern on a back. A plain board has almost none.
    // Sample a shrunken quad so the background ring around the card
    // cannot masquerade as interior print.
    final cornerCentroid = centroidOf(corners);
    final innerQuad = [
      for (final c in corners) cornerCentroid + (c - cornerCentroid) * 0.9,
    ];
    var inside = 0;
    var contrast = 0;
    var insideSum = 0.0;
    var insideSqSum = 0.0;
    for (var gy = 0; gy < gh; gy++) {
      for (var gx = 0; gx < gw; gx++) {
        final px = (gx + 0.5) / gw;
        final py = (gy + 0.5) / gh;
        if (!_insideQuad(px, py, innerQuad)) continue;
        inside++;
        final v = grid[gy * gw + gx];
        insideSum += v;
        insideSqSum += v * v;
        final isContrast =
            brightPolarity ? v < compMean - 55 : v > compMean + 55;
        if (isContrast) contrast++;
      }
    }
    if (inside == 0) return null;
    // Texture over the whole interior (print included): a real card has
    // substantial internal variance; a plain board/wall does not.
    final insideMean = insideSum / inside;
    final insideStd =
        math.sqrt((insideSqSum / inside - insideMean * insideMean)
            .clamp(0.0, double.infinity));
    if (insideStd < 14) return null;
    final contrastFraction = contrast / inside;
    if (contrastFraction < 0.02 || contrastFraction > 0.5) return null;

    final ratioScore = 1 - ((ratio - 0.714).abs() / 0.714).clamp(0.0, 1.0);
    final fillScore = (1 - (1 - fill).abs()).clamp(0.0, 1.0);
    final textureScore = (insideStd / 40).clamp(0.0, 1.0);
    final confidence =
        (0.5 * ratioScore + 0.3 * fillScore + 0.2 * textureScore)
            .clamp(0.0, 1.0);
    if (confidence < minConfidence) return null;

    return DetectedCard(
      corners: corners,
      confidence: confidence,
      areaFraction: quadArea,
    );
  }

  /// Point-in-convex-quad test (corners ordered clockwise).
  bool _insideQuad(double x, double y, List<Offset> quad) {
    var sign = 0;
    for (var i = 0; i < 4; i++) {
      final a = quad[i];
      final b = quad[(i + 1) % 4];
      final cross = (b.dx - a.dx) * (y - a.dy) - (b.dy - a.dy) * (x - a.dx);
      if (cross == 0) continue;
      final s = cross > 0 ? 1 : -1;
      if (sign == 0) {
        sign = s;
      } else if (s != sign) {
        return false;
      }
    }
    return true;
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
