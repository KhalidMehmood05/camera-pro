import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../../settings/services/app_settings.dart';
import '../tracking/card_detector.dart';
import 'homography.dart';
import 'trigger_engine.dart';

/// Ties detector + trigger together and owns the smoothed tracked quad the
/// renderer draws. Corners are kept in normalised *preview* coordinates
/// (after the camera screen maps image coordinates to preview space).
class MagicController extends ChangeNotifier {
  MagicController(this.settings)
      : detector = CardDetector(minConfidence: settings.detectionConfidence),
        trigger = TriggerEngine(settings);

  final AppSettings settings;
  final CardDetector detector;
  final TriggerEngine trigger;

  /// Smoothed corners in normalised preview space, or null when untracked.
  List<Offset>? corners;
  double confidence = 0;
  DateTime? _lastDetectedAt;

  /// Consecutive consistent detections. The overlay (and the trigger
  /// clock) only start once a card has been seen stably, so a single
  /// false-positive frame can never paint a card over an empty scene.
  int _stableFrames = 0;
  Offset? _lastRawCentroid;
  static const _stableFramesRequired = 2;

  bool get revealed => trigger.revealed;
  int get stableFrames => _stableFrames;
  bool get isTracking => corners != null;

  /// Whether the selected card should be drawn over the physical card now.
  ///
  /// Flow (as performed): plain camera with no card in view -> card enters
  /// and is tracked stably -> the selected card is shown in its place ->
  /// trigger fires -> overlay is removed and the real card shows (or the
  /// replacement card is drawn, if configured that way).
  bool get overlayVisible {
    if (!settings.magicEnabled || !settings.overlayEnabled) return false;
    if (corners == null || _stableFrames < _stableFramesRequired) {
      return false;
    }
    final last = _lastDetectedAt;
    if (last == null ||
        DateTime.now().difference(last).inMilliseconds > 450) {
      return false; // stale track: never paint over an empty frame
    }
    if (trigger.revealed && settings.revealShowsOriginal) return false;
    return true;
  }

  void reset() {
    corners = null;
    confidence = 0;
    _lastDetectedAt = null;
    _stableFrames = 0;
    _lastRawCentroid = null;
    trigger.reset();
    notifyListeners();
  }

  /// Process one luminance plane. [mapPoint] converts a normalised image
  /// point into normalised preview space (rotation / mirroring).
  void processFrame(
    Uint8List luminance,
    int width,
    int height,
    int bytesPerRow,
    Offset Function(Offset imagePoint) mapPoint,
  ) {
    if (!settings.magicEnabled || !settings.trackingEnabled) return;
    detector.minConfidence = settings.detectionConfidence;
    final now = DateTime.now();
    final detection = detector.detect(luminance, width, height, bytesPerRow);
    if (settings.showDiagnostics) {
      debugPrint(
        'CameraPro detect: ${detection == null ? 'null' : 'conf=${detection.confidence.toStringAsFixed(2)} area=${detection.areaFraction.toStringAsFixed(2)}'} '
        'stable=$_stableFrames revealed=${trigger.revealed} overlay=$overlayVisible frame=${width}x$height',
      );
    }

    if (detection == null) {
      final lostFor = _lastDetectedAt == null
          ? Duration.zero
          : now.difference(_lastDetectedAt!);
      if (lostFor.inMilliseconds > 450) {
        corners = null;
        confidence = 0;
        _stableFrames = 0;
        _lastRawCentroid = null;
      }
      trigger.update(centroid: null, now: now);
      notifyListeners();
      return;
    }

    _lastDetectedAt = now;
    confidence = detection.confidence;
    // Re-order after mapping: front-camera mirroring reverses the
    // winding, which would twist the homography if left as-is.
    final mapped = orderCorners(
      [for (final c in detection.corners) mapPoint(c)],
    );
    final rawCentroid =
        mapped.fold<Offset>(Offset.zero, (a, p) => a + p) / 4;
    if (_lastRawCentroid != null &&
        (rawCentroid - _lastRawCentroid!).distance < 0.12) {
      _stableFrames++;
    } else {
      _stableFrames = 1;
    }
    _lastRawCentroid = rawCentroid;

    final previous = corners;
    if (previous == null) {
      corners = mapped;
    } else {
      // Exponential smoothing; snap when the card genuinely jumps
      // (reacquisition) instead of sliding across the screen.
      final jump = (mapped[0] - previous[0]).distance;
      final alpha = jump > 0.25 ? 1.0 : (1.0 - settings.smoothing * 0.85);
      corners = [
        for (var i = 0; i < 4; i++)
          Offset(
            previous[i].dx + (mapped[i].dx - previous[i].dx) * alpha,
            previous[i].dy + (mapped[i].dy - previous[i].dy) * alpha,
          ),
      ];
    }

    final centroid = corners!.fold<Offset>(
          Offset.zero,
          (a, p) => a + p,
        ) /
        4;
    // The trigger clock/gesture only runs on a stably presented card.
    trigger.update(
      centroid: _stableFrames >= _stableFramesRequired ? centroid : null,
      now: now,
    );
    notifyListeners();
  }
}

