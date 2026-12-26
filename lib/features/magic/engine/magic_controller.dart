import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../../settings/services/app_settings.dart';
import '../models/playing_card.dart';

/// Performance state machine (Below-style fixed alignment).
///
/// idle      -> plain camera, nothing painted. The performer brings the
///              physical card over the fixed frame.
/// presented -> the selected card is shown on screen in place of the
///              physical card, instantly, at the fixed frame.
/// revealed  -> trigger fired: overlay vanishes and the real card shows
///              (or the after-trigger card is drawn, if configured).
/// Card removed -> back to idle, ready for the next performance.
///
/// There is deliberately NO card detection/tracking: the overlay lives at
/// a fixed frame and the performer's hand does the aligning, exactly how
/// the reference app works. The only sensing is *presence*: whether the
/// fixed frame region is covered, judged against an empty-scene baseline.
/// That is a one-region brightness comparison, so it cannot lock onto a
/// board, flicker between objects, or paint a card over an empty scene.
enum PerformanceState { idle, presented, revealed }

class MagicController extends ChangeNotifier {
  MagicController(this.settings);

  final AppSettings settings;

  PerformanceState state = PerformanceState.idle;

  /// Empty-scene baseline of the frame region (mean/std luminance).
  double? _baselineMean;
  double _baselineStd = 0;

  /// Latest frame-region statistics (for diagnostics).
  double lastMean = 0;
  double lastStd = 0;
  double get baselineMean => _baselineMean ?? 0;
  double get presenceDiff => (lastMean - baselineMean).abs();

  int _presentFrames = 0;
  int _absentFrames = 0;
  bool _manualLatch = false;
  DateTime? _presentedAt;

  bool get revealed => state == PerformanceState.revealed;
  bool get isPresented => state != PerformanceState.idle;

  /// Whether the card overlay should be drawn right now. Never in idle:
  /// nothing is painted when no card is presented.
  bool get overlayVisible {
    if (!settings.magicEnabled || !settings.overlayEnabled) return false;
    if (state == PerformanceState.idle) return false;
    if (revealed && settings.revealShowsOriginal) return false;
    return true;
  }

  /// Card drawn on screen: the selected card while presented, the
  /// after-trigger card once revealed (when not showing the real card).
  PlayingCard get displayCard =>
      revealed ? settings.replacementCard : settings.originalCard;

  /// Fixed frame rectangle in normalised preview coordinates.
  /// [previewAspect] is preview width / height.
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
    _presentFrames = 0;
    _absentFrames = 0;
    _manualLatch = false;
    _presentedAt = null;
    notifyListeners();
  }

  /// Forget the empty-scene baseline; the next frames re-learn it.
  /// Use if the overlay ever appears with nothing presented (lighting
  /// changed): remove the card, recalibrate, present again.
  void recalibrate() {
    _baselineMean = null;
    reset();
  }

  /// Performer control (volume up / double-tap): idle -> show the
  /// selected card now; presented -> fire the trigger.
  void advance() {
    if (!settings.magicEnabled) return;
    switch (state) {
      case PerformanceState.idle:
        _manualLatch = true;
        _enterPresented();
      case PerformanceState.presented:
        fireTrigger();
      case PerformanceState.revealed:
        reset();
    }
  }

  /// Performer control (volume down): hide/reset immediately.
  void hide() => reset();

  /// Shake trigger: only meaningful once the card is presented, so
  /// handling the phone beforehand can never fire the effect early.
  void onShake() {
    if (state == PerformanceState.presented) fireTrigger();
  }

  void fireTrigger() {
    if (state != PerformanceState.presented) return;
    state = PerformanceState.revealed;
    _absentFrames = 0;
    notifyListeners();
  }

  void _enterPresented() {
    state = PerformanceState.presented;
    _presentedAt = DateTime.now();
    _absentFrames = 0;
    notifyListeners();
  }

  /// Process one luminance plane: sample the fixed frame region and run
  /// the presence state machine. [mapPreviewToImage] converts a
  /// normalised preview point to normalised image coordinates.
  void processFrame(
    Uint8List luminance,
    int width,
    int height,
    int bytesPerRow,
    Offset Function(Offset previewPoint) mapPreviewToImage, {
    required double previewAspect,
  }) {
    if (!settings.magicEnabled) return;
    final stats = _regionStats(
      luminance, width, height, bytesPerRow, mapPreviewToImage,
      previewAspect,
    );
    if (stats == null) return;
    lastMean = stats.$1;
    lastStd = stats.$2;

    final threshold = 26 - 16 * settings.presenceSensitivity.clamp(0.0, 1.0);
    final baseline = _baselineMean;
    if (baseline == null) {
      _baselineMean = lastMean;
      _baselineStd = lastStd;
      notifyListeners();
      return;
    }
    final diff = (lastMean - baseline).abs();
    final covered = diff > threshold || (lastStd - _baselineStd) > 20;
    final clear = diff < threshold * 0.55 && (lastStd - _baselineStd) < 12;

    switch (state) {
      case PerformanceState.idle:
        if (covered) {
          _presentFrames++;
          if (_presentFrames >= 2) {
            _presentFrames = 0;
            _enterPresented();
          }
        } else {
          _presentFrames = 0;
          // Slowly track lighting drift while the scene is empty.
          _baselineMean = baseline + (lastMean - baseline) * 0.05;
          _baselineStd += (lastStd - _baselineStd) * 0.05;
        }
      case PerformanceState.presented:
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
        // Card taken away after the reveal: reset for the next time.
        if (clear) {
          if (++_absentFrames >= 8) reset();
        } else {
          _absentFrames = 0;
        }
    }
    if (settings.showDiagnostics) {
      debugPrint(
        'CameraPro below: state=${state.name} mean=${lastMean.toStringAsFixed(0)} '
        'baseline=${baselineMean.toStringAsFixed(0)} diff=${diff.toStringAsFixed(0)} '
        'thr=${threshold.toStringAsFixed(0)} overlay=$overlayVisible',
      );
    }
    notifyListeners();
  }

  /// Mean/std luminance inside the (inset) fixed frame region.
  (double, double)? _regionStats(
    Uint8List luminance,
    int width,
    int height,
    int bytesPerRow,
    Offset Function(Offset) mapPreviewToImage,
    double previewAspect,
  ) {
    final frame = frameRectNormalized(previewAspect);
    // Inset so fingers/background at the card edge do not dominate.
    final region = Rect.fromCenter(
      center: frame.center,
      width: frame.width * 0.72,
      height: frame.height * 0.72,
    );
    const grid = 20;
    var sum = 0.0;
    var sumSq = 0.0;
    var count = 0;
    for (var gy = 0; gy < grid; gy++) {
      for (var gx = 0; gx < grid; gx++) {
        final preview = Offset(
          region.left + region.width * (gx + 0.5) / grid,
          region.top + region.height * (gy + 0.5) / grid,
        );
        final image = mapPreviewToImage(preview);
        final x = (image.dx * width).round().clamp(0, width - 1);
        final y = (image.dy * height).round().clamp(0, height - 1);
        final idx = y * bytesPerRow + x;
        if (idx < 0 || idx >= luminance.length) continue;
        final v = luminance[idx].toDouble();
        sum += v;
        sumSq += v * v;
        count++;
      }
    }
    if (count == 0) return null;
    final mean = sum / count;
    final variance = math.max(0.0, sumSq / count - mean * mean);
    return (mean, math.sqrt(variance));
  }
}
