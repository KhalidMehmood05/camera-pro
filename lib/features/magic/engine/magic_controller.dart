import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../../settings/services/app_settings.dart';
import '../tracking/card_detector.dart';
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

  bool get revealed => trigger.revealed;
  bool get isTracking => corners != null;

  /// Whether the replacement (or masking original) should be drawn now.
  bool get overlayVisible =>
      settings.magicEnabled &&
      settings.overlayEnabled &&
      corners != null &&
      (trigger.revealed || settings.maskOriginal);

  void reset() {
    corners = null;
    confidence = 0;
    _lastDetectedAt = null;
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

    if (detection == null) {
      final lostFor = _lastDetectedAt == null
          ? Duration.zero
          : now.difference(_lastDetectedAt!);
      // Hold the last quad briefly through a dropped frame or two - this
      // is what stops visible flicker - then release it.
      if (lostFor.inMilliseconds > 350) {
        corners = null;
        confidence = 0;
      }
      trigger.update(centroid: null, now: now);
      notifyListeners();
      return;
    }

    _lastDetectedAt = now;
    confidence = detection.confidence;
    final mapped = [for (final c in detection.corners) mapPoint(c)];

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
    trigger.update(centroid: centroid, now: now);
    notifyListeners();
  }
}

extension on Offset {
  Offset operator /(double d) => Offset(dx / d, dy / d);
}
