import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../../settings/services/app_settings.dart';
import '../models/playing_card.dart';

/// Performance engine, written from scratch around the exact required
/// flow:
///
///   plain camera, nothing painted
///   -> card presented over the frame: selected card appears instantly,
///      in place of the physical card, and follows its small movements
///   -> trigger (shake / volume / double-tap / countdown): overlay
///      vanishes and the real card shows
///   -> card taken away: reset for the next performance
///
/// How, realistically:
/// * No full card detection. That was tried and failed in a real room
///   (white card, cream board) — the edge contrast is not in the image.
/// * Presentation is sensed only inside the fixed frame: the region must
///   be covered AND brightness-stable for consecutive frames. A hand or
///   body moving through the camera changes brightness unstably and
///   never shows the card.
/// * While presented, the overlay follows the card: each frame is
///   compared with a stored empty-scene thumbnail, and the centroid of
///   the changed pixels inside/around the frame gives the card's offset
///   from where it was presented. The overlay is shifted by that offset
///   (smoothed, clamped), so small hand movements move the screen card
///   with the physical card instead of leaving it behind.
enum PerformanceState { idle, presented, revealed }

class MagicController extends ChangeNotifier {
  MagicController(this.settings);

  final AppSettings settings;

  PerformanceState state = PerformanceState.idle;

  // Empty-scene baseline of the frame region.
  double? _baselineMean;
  double _baselineStd = 0;

  // Empty-scene thumbnail (grid luminance) for movement following.
  static const _gridW = 48;
  static const _gridH = 84;
  Float64List? _baselineGrid;
  Offset? _anchorCentroid;

  /// Overlay shift in normalised preview coordinates, following the card.
  Offset overlayOffset = Offset.zero;

  double lastMean = 0;
  double lastStd = 0;
  double get baselineMean => _baselineMean ?? 0;
  double get presenceDiff => (lastMean - baselineMean).abs();

  int _stableCoveredFrames = 0;
  double? _lastCoveredMean;
  int _absentFrames = 0;
  bool _manualLatch = false;
  DateTime? _presentedAt;

  bool get revealed => state == PerformanceState.revealed;

  /// Never painted in idle: nothing shows when no card is presented.
  bool get overlayVisible {
    if (!settings.magicEnabled || !settings.overlayEnabled) return false;
    if (state == PerformanceState.idle) return false;
    if (revealed && settings.revealShowsOriginal) return false;
    return true;
  }

  PlayingCard get displayCard =>
      revealed ? settings.replacementCard : settings.originalCard;

  /// Fixed frame rectangle in normalised preview coordinates.
  Rect frameRectNormalized(double previewAspect) {
    final w = settings.frameWidthFraction.clamp(0.2, 0.95);
    final h = (w * previewAspect * 88 / 63).clamp(0.1, 0.95);
    return Rect.fromCenter(
      center: Offset(settings.frameCenterX, settings.frameCenterY),
      width: w,
      height: h,
    );
  }

  void reset() {
    state = PerformanceState.idle;
    _stableCoveredFrames = 0;
    _lastCoveredMean = null;
    _absentFrames = 0;
    _manualLatch = false;
    _presentedAt = null;
    _anchorCentroid = null;
    overlayOffset = Offset.zero;
    notifyListeners();
  }

  void recalibrate() {
    _baselineMean = null;
    _baselineGrid = null;
    reset();
  }

  /// Volume up / double-tap: idle -> show selected card; presented ->
  /// trigger; revealed -> reset.
  void advance() {
    if (!settings.magicEnabled) return;
    switch (state) {
      case PerformanceState.idle:
        _manualLatch = true;
        _enterPresented(null);
      case PerformanceState.presented:
        fireTrigger();
      case PerformanceState.revealed:
        reset();
    }
  }

  void hide() => reset();

  /// Shake only fires once presented, never while handling the phone.
  void onShake() {
    if (state == PerformanceState.presented) fireTrigger();
  }

  void fireTrigger() {
    if (state != PerformanceState.presented) return;
    state = PerformanceState.revealed;
    _absentFrames = 0;
    notifyListeners();
  }

  void _enterPresented(Offset? centroid) {
    state = PerformanceState.presented;
    _presentedAt = DateTime.now();
    _absentFrames = 0;
    _anchorCentroid = centroid;
    overlayOffset = Offset.zero;
    notifyListeners();
  }

  void processFrame(
    Uint8List luminance,
    int width,
    int height,
    int bytesPerRow,
    Offset Function(Offset previewPoint) mapPreviewToImage, {
    required double previewAspect,
  }) {
    if (!settings.magicEnabled) return;
    final grid = _sampleGrid(
        luminance, width, height, bytesPerRow, mapPreviewToImage);
    final stats = _regionStats(grid, previewAspect);
    lastMean = stats.$1;
    lastStd = stats.$2;

    final threshold =
        34 - 20 * settings.presenceSensitivity.clamp(0.0, 1.0);
    final baseline = _baselineMean;
    if (baseline == null) {
      _baselineMean = lastMean;
      _baselineStd = lastStd;
      _baselineGrid = grid;
      notifyListeners();
      return;
    }
    final diff = (lastMean - baseline).abs();
    final covered = diff > threshold || (lastStd - _baselineStd) > 22;
    final clear = diff < threshold * 0.5 && (lastStd - _baselineStd) < 12;

    switch (state) {
      case PerformanceState.idle:
        final stable = _lastCoveredMean != null &&
            (lastMean - _lastCoveredMean!).abs() < 7;
        if (covered && stable) {
          if (++_stableCoveredFrames >= 3) {
            _stableCoveredFrames = 0;
            _lastCoveredMean = null;
            _enterPresented(_diffCentroid(grid, previewAspect));
          }
        } else if (covered) {
          _stableCoveredFrames = 0;
          _lastCoveredMean = lastMean;
        } else {
          _stableCoveredFrames = 0;
          _lastCoveredMean = null;
          // Track lighting drift + refresh empty-scene thumbnail.
          _baselineMean = baseline + (lastMean - baseline) * 0.05;
          _baselineStd += (lastStd - _baselineStd) * 0.05;
          _baselineGrid = grid;
        }
      case PerformanceState.presented:
        _followMovement(grid, previewAspect);
        if (settings.countdownEnabled && _presentedAt != null) {
          final elapsed = DateTime.now().difference(_presentedAt!);
          if (elapsed.inMilliseconds >= settings.countdownSeconds * 1000) {
            fireTrigger();
            break;
          }
        }
        if (clear && !_manualLatch) {
          if (++_absentFrames >= 8) reset();
        } else {
          _absentFrames = 0;
        }
      case PerformanceState.revealed:
        if (clear) {
          if (++_absentFrames >= 8) reset();
        } else {
          _absentFrames = 0;
        }
    }
    if (settings.showDiagnostics) {
      debugPrint(
        'CameraPro below: state=${state.name} '
        'mean=${lastMean.toStringAsFixed(0)} '
        'base=${baselineMean.toStringAsFixed(0)} '
        'diff=${diff.toStringAsFixed(0)} '
        'offset=(${overlayOffset.dx.toStringAsFixed(3)},'
        '${overlayOffset.dy.toStringAsFixed(3)}) '
        'overlay=$overlayVisible',
      );
    }
    notifyListeners();
  }

  /// Shift the overlay by the card's movement since presentation.
  void _followMovement(Float64List grid, double previewAspect) {
    final centroid = _diffCentroid(grid, previewAspect);
    if (centroid == null) return;
    _anchorCentroid ??= centroid;
    final raw = centroid - _anchorCentroid!;
    final clamped = Offset(
      raw.dx.clamp(-0.09, 0.09),
      raw.dy.clamp(-0.09, 0.09),
    );
    // Smooth: follow the hand without jitter.
    overlayOffset = Offset.lerp(overlayOffset, clamped, 0.45)!;
  }

  /// Centroid (normalised preview coords) of pixels that changed versus
  /// the empty scene, searched in/around the frame. Null if too little
  /// changed to mean anything.
  Offset? _diffCentroid(Float64List grid, double previewAspect) {
    final base = _baselineGrid;
    if (base == null) return null;
    final frame = frameRectNormalized(previewAspect);
    final search = Rect.fromCenter(
      center: frame.center,
      width: frame.width * 1.5,
      height: frame.height * 1.4,
    );
    var sumX = 0.0, sumY = 0.0, weight = 0.0;
    for (var gy = 0; gy < _gridH; gy++) {
      final py = (gy + 0.5) / _gridH;
      if (py < search.top || py > search.bottom) continue;
      for (var gx = 0; gx < _gridW; gx++) {
        final px = (gx + 0.5) / _gridW;
        if (px < search.left || px > search.right) continue;
        final d = (grid[gy * _gridW + gx] - base[gy * _gridW + gx]).abs();
        if (d < 28) continue;
        final w = d - 28;
        sumX += px * w;
        sumY += py * w;
        weight += w;
      }
    }
    if (weight < 400) return null;
    return Offset(sumX / weight, sumY / weight);
  }

  Float64List _sampleGrid(
    Uint8List luminance,
    int width,
    int height,
    int bytesPerRow,
    Offset Function(Offset) mapPreviewToImage,
  ) {
    final grid = Float64List(_gridW * _gridH);
    for (var gy = 0; gy < _gridH; gy++) {
      for (var gx = 0; gx < _gridW; gx++) {
        final image = mapPreviewToImage(
          Offset((gx + 0.5) / _gridW, (gy + 0.5) / _gridH),
        );
        final x = (image.dx * width).round().clamp(0, width - 1);
        final y = (image.dy * height).round().clamp(0, height - 1);
        final idx = y * bytesPerRow + x;
        grid[gy * _gridW + gx] =
            (idx >= 0 && idx < luminance.length) ? luminance[idx].toDouble() : 0;
      }
    }
    return grid;
  }

  (double, double) _regionStats(Float64List grid, double previewAspect) {
    final frame = frameRectNormalized(previewAspect);
    final region = Rect.fromCenter(
      center: frame.center,
      width: frame.width * 0.72,
      height: frame.height * 0.72,
    );
    var sum = 0.0, sumSq = 0.0, count = 0;
    for (var gy = 0; gy < _gridH; gy++) {
      final py = (gy + 0.5) / _gridH;
      if (py < region.top || py > region.bottom) continue;
      for (var gx = 0; gx < _gridW; gx++) {
        final px = (gx + 0.5) / _gridW;
        if (px < region.left || px > region.right) continue;
        final v = grid[gy * _gridW + gx];
        sum += v;
        sumSq += v * v;
        count++;
      }
    }
    if (count == 0) return (0, 0);
    final mean = sum / count;
    return (mean, math.sqrt(math.max(0.0, sumSq / count - mean * mean)));
  }
}
