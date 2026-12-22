import 'dart:ui';

import '../../settings/services/app_settings.dart';

/// Pure state machine deciding when the transformation fires.
///
/// Countdown mode: once a card is tracked confidently, the clock runs for
/// the configured duration, then the reveal fires. Losing the card for more
/// than a short grace period resets the clock, so the effect cannot fire
/// on an empty frame.
///
/// Movement mode: the card centroid is compared against a baseline captured
/// while the card is steady. A deliberate travel beyond the configured
/// distance (in the configured direction, sustained across frames) fires
/// the reveal; a cooldown prevents the same gesture firing twice, and a
/// second qualifying gesture after the cooldown toggles back - a clean way
/// to reset between performances. Small jitter and ordinary hand tremor
/// stay below the distance floor, which is how intentional movement is
/// separated from camera shake as far as centroid tracking allows.
///
/// Coordinates are normalised preview coordinates (0..1, y down).
class TriggerEngine {
  TriggerEngine(this.settings);

  final AppSettings settings;

  bool revealed = false;
  DateTime? _countdownStart;
  DateTime? _lastSeen;
  DateTime? _lastTrigger;
  Offset? _baseline;
  int _sustainedFrames = 0;

  /// 0..1 countdown progress (for optional diagnostics; not shown on the
  /// camera screen during a performance).
  double countdownProgress = 0;

  void reset() {
    revealed = false;
    _countdownStart = null;
    _lastSeen = null;
    _baseline = null;
    _sustainedFrames = 0;
    countdownProgress = 0;
  }

  /// Feed one processed frame. [centroid] is null when no card is tracked.
  /// Returns true if [revealed] changed on this frame.
  bool update({Offset? centroid, required DateTime now}) {
    if (centroid == null) {
      final lostFor = _lastSeen == null
          ? Duration.zero
          : now.difference(_lastSeen!);
      if (lostFor.inMilliseconds > 600) {
        _countdownStart = null;
        countdownProgress = 0;
        _baseline = null;
        _sustainedFrames = 0;
      }
      if (settings.autoReacquire &&
          lostFor.inMilliseconds >
              (settings.lostTimeoutSeconds * 1000).round()) {
        if (revealed) {
          revealed = false;
          return true;
        }
      }
      return false;
    }
    _lastSeen = now;

    switch (settings.triggerMode) {
      case TriggerMode.countdown:
        if (revealed) return false;
        _countdownStart ??= now;
        final elapsed = now.difference(_countdownStart!).inMilliseconds /
            1000.0;
        countdownProgress =
            (elapsed / settings.countdownSeconds).clamp(0.0, 1.0);
        if (elapsed >= settings.countdownSeconds) {
          revealed = true;
          _lastTrigger = now;
          countdownProgress = 1;
          return true;
        }
        return false;

      case TriggerMode.movement:
        _baseline ??= centroid;
        final delta = centroid - _baseline!;
        // Sensitivity scales the effective distance: at sensitivity 1 the
        // performer needs half the configured travel, at 0 double.
        final scale = 1.5 - settings.movementSensitivity;
        final needed = settings.movementDistance * scale;
        final travel = switch (settings.movementDirection) {
          MovementDirection.any => delta.distance,
          MovementDirection.left => -delta.dx,
          MovementDirection.right => delta.dx,
          MovementDirection.up => -delta.dy,
          MovementDirection.down => delta.dy,
        };
        final inCooldown = _lastTrigger != null &&
            now.difference(_lastTrigger!).inMilliseconds <
                settings.cooldownSeconds * 1000;
        if (travel >= needed && !inCooldown) {
          _sustainedFrames++;
          // Require the displacement to persist across two processed
          // frames so a single noisy detection cannot fire the effect.
          if (_sustainedFrames >= 2) {
            revealed = !revealed;
            _lastTrigger = now;
            _baseline = centroid;
            _sustainedFrames = 0;
            return true;
          }
        } else {
          _sustainedFrames = 0;
          // Slowly re-baseline while the card is roughly steady, so slow
          // drift never accumulates into a trigger.
          if (delta.distance < needed * 0.5) {
            _baseline = Offset(
              _baseline!.dx + delta.dx * 0.08,
              _baseline!.dy + delta.dy * 0.08,
            );
          }
        }
        return false;
    }
  }
}
