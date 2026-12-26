import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../magic/models/playing_card.dart';

enum TriggerMode { countdown, movement }

enum MovementDirection { any, left, right, up, down }

/// All persisted configuration: ordinary camera settings plus the concealed
/// performance settings. Stored as one JSON document in Android
/// SharedPreferences (via a small platform channel in MainActivity, so the
/// app needs no settings plugin and no native-assets build hooks) so it
/// survives restarts and works fully offline.
class AppSettings extends ChangeNotifier {
  static const _key = 'camera_pro_settings_v1';
  static const _channel = MethodChannel('com.khalid.camerapro/settings');

  // ---- Normal camera ----
  /// 0 medium, 1 high, 2 veryHigh, 3 ultraHigh, 4 max (camera plugin presets).
  int resolutionIndex = 2;
  bool showGrid = false;
  bool saveToGallery = true;
  bool mirrorFrontCamera = true;

  // ---- Concealed performance system ----
  bool magicEnabled = false;
  bool trackingEnabled = true;
  bool overlayEnabled = true;

  /// Legacy flag, kept for stored-settings compatibility. The selected
  /// card is now always drawn over the physical card while it is presented.
  bool maskOriginal = true;

  /// After the trigger fires, remove the overlay so the real physical card
  /// is what the camera shows (the performed effect). Off instead draws
  /// [replacementCardId] after the trigger.
  bool revealShowsOriginal = true;

  /// Reveal the card back instead of the replacement face.
  bool revealAsBack = false;
  bool backIsRed = false;

  /// Rotate the replacement 180 degrees (for cards presented upside down).
  bool overlayFlip180 = false;

  /// Draw detection diagnostics (corners/confidence) for tuning.
  bool showDiagnostics = false;

  String originalCardId = 'ace_spades';
  String replacementCardId = 'king_hearts';

  TriggerMode triggerMode = TriggerMode.countdown;
  double countdownSeconds = 3;

  MovementDirection movementDirection = MovementDirection.any;

  /// 0..1, higher = smaller movements trigger.
  double movementSensitivity = 0.5;

  /// Minimum centroid travel, as a fraction of frame width.
  double movementDistance = 0.08;
  double cooldownSeconds = 1.5;

  /// Minimum detector confidence (0..1) before a card is trusted.
  double detectionConfidence = 0.6;

  /// 0..1 corner smoothing; higher is steadier but laggier.
  double smoothing = 0.35;

  /// Seconds of lost tracking before the effect resets.
  double lostTimeoutSeconds = 2.5;
  bool autoReacquire = true;

  /// Frames per second fed to presence sensing (throttled for heat).
  int processingFps = 15;

  // ---- Below-style fixed frame ----
  /// Overlay card width as a fraction of preview width.
  double frameWidthFraction = 0.62;

  /// Overlay frame centre, normalised preview coordinates.
  double frameCenterX = 0.5;
  double frameCenterY = 0.45;

  /// Subtle corner marks showing where to align the physical card.
  bool showGuide = true;

  /// 0..1; higher = a smaller brightness change counts as "card presented".
  double presenceSensitivity = 0.5;

  /// Auto-fire the trigger N seconds after presentation (off = manual
  /// shake / volume / double-tap only, like the reference app).
  bool countdownEnabled = false;
  bool shakeTriggerEnabled = true;
  bool volumeTriggerEnabled = true;
  bool tapTriggerEnabled = true;

  PlayingCard get originalCard => PlayingCard.fromId(originalCardId);
  PlayingCard get replacementCard => PlayingCard.fromId(replacementCardId);

  Map<String, Object?> toJson() => {
        'resolutionIndex': resolutionIndex,
        'showGrid': showGrid,
        'saveToGallery': saveToGallery,
        'mirrorFrontCamera': mirrorFrontCamera,
        'magicEnabled': magicEnabled,
        'trackingEnabled': trackingEnabled,
        'overlayEnabled': overlayEnabled,
        'maskOriginal': maskOriginal,
        'revealShowsOriginal': revealShowsOriginal,
        'revealAsBack': revealAsBack,
        'backIsRed': backIsRed,
        'overlayFlip180': overlayFlip180,
        'showDiagnostics': showDiagnostics,
        'originalCardId': originalCardId,
        'replacementCardId': replacementCardId,
        'triggerMode': triggerMode.name,
        'countdownSeconds': countdownSeconds,
        'movementDirection': movementDirection.name,
        'movementSensitivity': movementSensitivity,
        'movementDistance': movementDistance,
        'cooldownSeconds': cooldownSeconds,
        'detectionConfidence': detectionConfidence,
        'smoothing': smoothing,
        'lostTimeoutSeconds': lostTimeoutSeconds,
        'autoReacquire': autoReacquire,
        'processingFps': processingFps,
        'frameWidthFraction': frameWidthFraction,
        'frameCenterX': frameCenterX,
        'frameCenterY': frameCenterY,
        'showGuide': showGuide,
        'presenceSensitivity': presenceSensitivity,
        'countdownEnabled': countdownEnabled,
        'shakeTriggerEnabled': shakeTriggerEnabled,
        'volumeTriggerEnabled': volumeTriggerEnabled,
        'tapTriggerEnabled': tapTriggerEnabled,
      };

  void applyJson(Map<String, dynamic> j) {
    resolutionIndex = (j['resolutionIndex'] as num?)?.toInt() ?? resolutionIndex;
    showGrid = j['showGrid'] as bool? ?? showGrid;
    saveToGallery = j['saveToGallery'] as bool? ?? saveToGallery;
    mirrorFrontCamera = j['mirrorFrontCamera'] as bool? ?? mirrorFrontCamera;
    magicEnabled = j['magicEnabled'] as bool? ?? magicEnabled;
    trackingEnabled = j['trackingEnabled'] as bool? ?? trackingEnabled;
    overlayEnabled = j['overlayEnabled'] as bool? ?? overlayEnabled;
    maskOriginal = j['maskOriginal'] as bool? ?? maskOriginal;
    revealShowsOriginal =
        j['revealShowsOriginal'] as bool? ?? revealShowsOriginal;
    revealAsBack = j['revealAsBack'] as bool? ?? revealAsBack;
    backIsRed = j['backIsRed'] as bool? ?? backIsRed;
    overlayFlip180 = j['overlayFlip180'] as bool? ?? overlayFlip180;
    showDiagnostics = j['showDiagnostics'] as bool? ?? showDiagnostics;
    originalCardId = j['originalCardId'] as String? ?? originalCardId;
    replacementCardId = j['replacementCardId'] as String? ?? replacementCardId;
    triggerMode = TriggerMode.values.firstWhere(
      (e) => e.name == j['triggerMode'],
      orElse: () => triggerMode,
    );
    countdownSeconds =
        (j['countdownSeconds'] as num?)?.toDouble() ?? countdownSeconds;
    movementDirection = MovementDirection.values.firstWhere(
      (e) => e.name == j['movementDirection'],
      orElse: () => movementDirection,
    );
    movementSensitivity =
        (j['movementSensitivity'] as num?)?.toDouble() ?? movementSensitivity;
    movementDistance =
        (j['movementDistance'] as num?)?.toDouble() ?? movementDistance;
    cooldownSeconds =
        (j['cooldownSeconds'] as num?)?.toDouble() ?? cooldownSeconds;
    detectionConfidence = ((j['detectionConfidence'] as num?)?.toDouble() ??
            detectionConfidence)
        .clamp(0.5, 0.95);
    smoothing = (j['smoothing'] as num?)?.toDouble() ?? smoothing;
    lostTimeoutSeconds =
        (j['lostTimeoutSeconds'] as num?)?.toDouble() ?? lostTimeoutSeconds;
    autoReacquire = j['autoReacquire'] as bool? ?? autoReacquire;
    processingFps = (j['processingFps'] as num?)?.toInt() ?? processingFps;
    frameWidthFraction =
        (j['frameWidthFraction'] as num?)?.toDouble() ?? frameWidthFraction;
    frameCenterX = (j['frameCenterX'] as num?)?.toDouble() ?? frameCenterX;
    frameCenterY = (j['frameCenterY'] as num?)?.toDouble() ?? frameCenterY;
    showGuide = j['showGuide'] as bool? ?? showGuide;
    presenceSensitivity =
        (j['presenceSensitivity'] as num?)?.toDouble() ?? presenceSensitivity;
    countdownEnabled = j['countdownEnabled'] as bool? ?? countdownEnabled;
    shakeTriggerEnabled =
        j['shakeTriggerEnabled'] as bool? ?? shakeTriggerEnabled;
    volumeTriggerEnabled =
        j['volumeTriggerEnabled'] as bool? ?? volumeTriggerEnabled;
    tapTriggerEnabled = j['tapTriggerEnabled'] as bool? ?? tapTriggerEnabled;
  }

  Future<void> load() async {
    String? raw;
    try {
      raw = await _channel.invokeMethod<String>('getString', {'key': _key});
    } on MissingPluginException {
      raw = null; // Tests / non-Android hosts: defaults apply.
    } on PlatformException {
      raw = null;
    }
    if (raw != null) {
      try {
        applyJson(jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {
        // Corrupt settings fall back to defaults rather than crashing.
      }
    }
    notifyListeners();
  }

  /// Mutate + persist + notify in one call from the settings UI.
  Future<void> update(void Function(AppSettings s) change) async {
    change(this);
    notifyListeners();
    try {
      await _channel.invokeMethod<void>('setString', {
        'key': _key,
        'value': jsonEncode(toJson()),
      });
    } on MissingPluginException {
      // Tests / non-Android hosts: nothing to persist to.
    } on PlatformException {
      // Persistence failure must not crash the settings UI.
    }
  }
}
