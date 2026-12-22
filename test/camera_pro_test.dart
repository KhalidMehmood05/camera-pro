import 'dart:typed_data';

import 'package:camera_pro/features/magic/engine/homography.dart';
import 'package:camera_pro/features/magic/engine/trigger_engine.dart';
import 'package:camera_pro/features/magic/models/playing_card.dart';
import 'package:camera_pro/features/magic/tracking/card_detector.dart';
import 'package:camera_pro/features/magic/engine/magic_controller.dart';
import 'package:camera_pro/features/settings/services/app_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('52-card library', () {
    test('deck has 52 unique cards, all ranks and suits', () {
      expect(PlayingCard.deck.length, 52);
      expect(PlayingCard.deck.map((c) => c.id).toSet().length, 52);
      for (final suit in Suit.values) {
        expect(
          PlayingCard.deck.where((c) => c.suit == suit).length,
          13,
        );
      }
      expect(PlayingCard.fromId('king_hearts').label, 'King of Hearts');
      expect(PlayingCard.fromId('nonsense').id, 'ace_spades');
    });
  });

  group('settings persistence format', () {
    test('JSON round-trips every field', () {
      final a = AppSettings()
        ..magicEnabled = true
        ..originalCardId = 'queen_clubs'
        ..replacementCardId = 'ace_diamonds'
        ..triggerMode = TriggerMode.movement
        ..movementDirection = MovementDirection.left
        ..countdownSeconds = 5
        ..movementSensitivity = 0.8
        ..processingFps = 18;
      final b = AppSettings()..applyJson(a.toJson());
      expect(b.magicEnabled, isTrue);
      expect(b.originalCard.label, 'Queen of Clubs');
      expect(b.replacementCard.label, 'Ace of Diamonds');
      expect(b.triggerMode, TriggerMode.movement);
      expect(b.movementDirection, MovementDirection.left);
      expect(b.countdownSeconds, 5);
      expect(b.movementSensitivity, 0.8);
      expect(b.processingFps, 18);
    });
  });

  group('homography', () {
    test('maps rectangle corners onto a perspective quad', () {
      final src = [
        Offset.zero,
        const Offset(252, 0),
        const Offset(252, 352),
        const Offset(0, 352),
      ];
      final dst = [
        const Offset(100, 80),
        const Offset(320, 120),
        const Offset(290, 460),
        const Offset(70, 420),
      ];
      final h = solveHomography(src, dst)!;
      for (var i = 0; i < 4; i++) {
        final p = applyHomography(h, src[i]);
        expect(p.dx, closeTo(dst[i].dx, 0.01));
        expect(p.dy, closeTo(dst[i].dy, 0.01));
      }
      // Centre maps inside the quad.
      final centre = applyHomography(h, const Offset(126, 176));
      expect(centre.dx, inInclusiveRange(70, 320));
      expect(centre.dy, inInclusiveRange(80, 460));
    });

    test('corner ordering starts top-left and runs clockwise', () {
      final ordered = orderCorners(const [
        Offset(0.8, 0.9),
        Offset(0.2, 0.1),
        Offset(0.2, 0.9),
        Offset(0.8, 0.1),
      ]);
      expect(ordered.first, const Offset(0.2, 0.1));
      expect(ordered[1], const Offset(0.8, 0.1));
      expect(ordered[2], const Offset(0.8, 0.9));
      expect(ordered[3], const Offset(0.2, 0.9));
    });
  });

  group('card detector', () {
    Uint8List syntheticFrame({
      required int width,
      required int height,
      required bool Function(int x, int y) isCard,
      int background = 60,
      int card = 235,
    }) {
      final bytes = Uint8List(width * height);
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          if (!isCard(x, y)) {
            bytes[y * width + x] = background;
          } else if (x % 44 < 14 && y % 44 < 14) {
            // Pip/pattern texture, like a real printed card.
            bytes[y * width + x] = card > background ? 40 : 230;
          } else {
            bytes[y * width + x] = card;
          }
        }
      }
      return bytes;
    }

    test('detects an upright bright card on a dark background', () {
      const w = 640, h = 480;
      final frame = syntheticFrame(
        width: w,
        height: h,
        // Card occupying x 220..420 (200 wide), y 90..370 (280 tall):
        // aspect 0.714, like a real card.
        isCard: (x, y) => x >= 220 && x < 420 && y >= 90 && y < 370,
      );
      final result = CardDetector().detect(frame, w, h, w);
      expect(result, isNotNull);
      expect(result!.confidence, greaterThan(0.6));
      expect(result.corners[0].dx, closeTo(220 / w, 0.03));
      expect(result.corners[0].dy, closeTo(90 / h, 0.03));
      expect(result.corners[2].dx, closeTo(420 / w, 0.03));
      expect(result.corners[2].dy, closeTo(370 / h, 0.03));
    });

    test('detects a rotated card', () {
      const w = 640, h = 480;
      // Rotated rectangle via inverse rotation about the centre.
      bool isCard(int x, int y) {
        const cx = 320.0, cy = 240.0;
        const cosA = 0.94, sinA = 0.342; // ~20 degrees
        final dx = x - cx, dy = y - cy;
        final rx = dx * cosA + dy * sinA;
        final ry = -dx * sinA + dy * cosA;
        return rx.abs() < 95 && ry.abs() < 133;
      }

      final frame = syntheticFrame(width: w, height: h, isCard: isCard);
      final result = CardDetector().detect(frame, w, h, w);
      expect(result, isNotNull);
      expect(result!.centroid.dx, closeTo(0.5, 0.04));
      expect(result.centroid.dy, closeTo(0.5, 0.04));
    });

    test('rejects an empty dark scene and a uniformly bright scene', () {
      const w = 320, h = 240;
      final dark = Uint8List(w * h)..fillRange(0, w * h, 40);
      expect(CardDetector().detect(dark, w, h, w), isNull);
      final bright = Uint8List(w * h)..fillRange(0, w * h, 240);
      expect(CardDetector().detect(bright, w, h, w), isNull);
    });

    test('rejects a bright non-card rectangle (wrong aspect)', () {
      const w = 640, h = 480;
      final frame = syntheticFrame(
        width: w,
        height: h,
        isCard: (x, y) => x >= 100 && x < 540 && y >= 200 && y < 280,
      );
      expect(CardDetector().detect(frame, w, h, w), isNull);
    });

    test('detects a dark card back on a light background', () {
      const w = 640, h = 480;
      final frame = syntheticFrame(
        width: w,
        height: h,
        background: 210,
        card: 70,
        isCard: (x, y) => x >= 220 && x < 420 && y >= 90 && y < 370,
      );
      final result = CardDetector().detect(frame, w, h, w);
      expect(result, isNotNull);
      expect(result!.centroid.dx, closeTo(0.5, 0.04));
    });

    test('rejects a uniform card-shaped bright region (wall/window)', () {
      const w = 640, h = 480;
      final bytes = Uint8List(w * h)..fillRange(0, w * h, 60);
      for (var y = 90; y < 370; y++) {
        for (var x = 220; x < 420; x++) {
          bytes[y * w + x] = 235; // no pips/pattern: not a card
        }
      }
      expect(CardDetector().detect(bytes, w, h, w), isNull);
    });

    test('detects a white card on a cream background (low contrast)', () {
      const w = 640, h = 480;
      // Card 235 on board 212: brightness thresholding merges them, the
      // edge contour must still find the card.
      final frame = syntheticFrame(
        width: w,
        height: h,
        background: 212,
        card: 238,
        isCard: (x, y) => x >= 220 && x < 420 && y >= 90 && y < 370,
      );
      final result = CardDetector().detect(frame, w, h, w);
      expect(result, isNotNull);
      expect(result!.centroid.dx, closeTo(0.5, 0.05));
      expect(result.centroid.dy, closeTo(230 / h, 0.05));
    });

    test('finds card in front of a bordered cream board', () {
      const w = 640, h = 480;
      final bytes = Uint8List(w * h)..fillRange(0, w * h, 212);
      // Red-ish board border (dark in luminance) near frame edges.
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          if (x < 24 || x > w - 24 || y < 24 || y > h - 24) {
            bytes[y * w + x] = 90;
          }
        }
      }
      // White card with pips, centre-right, overlapping nothing else.
      for (var y = 100; y < 380; y++) {
        for (var x = 300; x < 500; x++) {
          bytes[y * w + x] =
              (x % 44 < 14 && y % 44 < 14) ? 80 : 238;
        }
      }
      final result = CardDetector().detect(bytes, w, h, w);
      expect(result, isNotNull);
      expect(result!.centroid.dx, closeTo(400 / w, 0.06));
      expect(result.centroid.dy, closeTo(240 / h, 0.06));
    });

    test('rejects a bright board extending to the frame edges', () {
      const w = 640, h = 480;
      // Cream board filling the frame, dark border at the edges, a few
      // irregular spots: no card present, nothing may be detected.
      final bytes = Uint8List(w * h)..fillRange(0, w * h, 225);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          if (x < 20 || x > w - 20 || y < 20 || y > h - 20) {
            bytes[y * w + x] = 90;
          }
        }
      }
      for (final (cx, cy) in [(150, 120), (420, 200), (260, 340)]) {
        for (var y = cy - 8; y < cy + 8; y++) {
          for (var x = cx - 8; x < cx + 8; x++) {
            bytes[y * w + x] = 150;
          }
        }
      }
      expect(CardDetector().detect(bytes, w, h, w), isNull);
    });
  });

  group('image-to-preview mapping', () {
    test('rear camera sensor 90 rotates buffer upright', () {
      final q = imageToPreviewPoint(
        const Offset(0, 0),
        sensorOrientation: 90,
        isFront: false,
        mirrorFront: true,
      );
      expect(q, const Offset(1, 0));
    });

    test('front camera sensor 270 rotates then mirrors', () {
      final q = imageToPreviewPoint(
        const Offset(0, 0),
        sensorOrientation: 270,
        isFront: true,
        mirrorFront: true,
      );
      expect(q, const Offset(1, 1));
      final centre = imageToPreviewPoint(
        const Offset(0.5, 0.5),
        sensorOrientation: 270,
        isFront: true,
        mirrorFront: true,
      );
      expect(centre, const Offset(0.5, 0.5));
    });
  });

  group('magic flow', () {
    Uint8List frameWithCard() {
      const w = 640, h = 480;
      final bytes = Uint8List(w * h)..fillRange(0, w * h, 60);
      for (var y = 90; y < 370; y++) {
        for (var x = 220; x < 420; x++) {
          bytes[y * w + x] =
              (x % 44 < 14 && y % 44 < 14) ? 40 : 235;
        }
      }
      return bytes;
    }

    test('no card in view -> no overlay; stable card -> overlay; '
        'trigger -> real card (overlay off)', () async {
      final settings = AppSettings()
        ..magicEnabled = true
        ..countdownSeconds = 0.05;
      final controller = MagicController(settings);
      const w = 640, h = 480;
      final empty = Uint8List(w * h)..fillRange(0, w * h, 60);
      for (var i = 0; i < 5; i++) {
        controller.processFrame(empty, w, h, w, (p) => p);
      }
      expect(controller.overlayVisible, isFalse);

      final card = frameWithCard();
      controller.processFrame(card, w, h, w, (p) => p);
      expect(controller.overlayVisible, isFalse,
          reason: 'one frame is not a stable presentation');
      controller.processFrame(card, w, h, w, (p) => p);
      controller.processFrame(card, w, h, w, (p) => p);
      expect(controller.overlayVisible, isTrue,
          reason: 'selected card shown once presented stably');

      await Future<void>.delayed(const Duration(milliseconds: 80));
      controller.processFrame(card, w, h, w, (p) => p);
      expect(controller.revealed, isTrue);
      expect(controller.overlayVisible, isFalse,
          reason: 'after trigger the real card shows');
    });
  });

  group('trigger engine', () {
    test('countdown fires after the configured duration', () {
      final settings = AppSettings()..countdownSeconds = 3;
      final engine = TriggerEngine(settings);
      final t0 = DateTime(2026);
      expect(
        engine.update(centroid: const Offset(0.5, 0.5), now: t0),
        isFalse,
      );
      expect(
        engine.update(
          centroid: const Offset(0.5, 0.5),
          now: t0.add(const Duration(seconds: 2)),
        ),
        isFalse,
      );
      expect(engine.revealed, isFalse);
      expect(
        engine.update(
          centroid: const Offset(0.5, 0.5),
          now: t0.add(const Duration(seconds: 3)),
        ),
        isTrue,
      );
      expect(engine.revealed, isTrue);
    });

    test('countdown resets when the card is lost', () {
      final settings = AppSettings()..countdownSeconds = 3;
      final engine = TriggerEngine(settings);
      final t0 = DateTime(2026);
      engine.update(centroid: const Offset(0.5, 0.5), now: t0);
      engine.update(
        centroid: null,
        now: t0.add(const Duration(seconds: 2)),
      );
      engine.update(
        centroid: const Offset(0.5, 0.5),
        now: t0.add(const Duration(seconds: 3)),
      );
      expect(engine.revealed, isFalse);
    });

    test('movement fires on deliberate travel, not on jitter', () {
      final settings = AppSettings()
        ..triggerMode = TriggerMode.movement
        ..movementDistance = 0.08
        ..movementSensitivity = 0.5
        ..cooldownSeconds = 1;
      final engine = TriggerEngine(settings);
      final t0 = DateTime(2026);
      // Jitter around the baseline: no trigger.
      for (var i = 0; i < 10; i++) {
        engine.update(
          centroid: Offset(0.5 + (i.isEven ? 0.005 : -0.005), 0.5),
          now: t0.add(Duration(milliseconds: 100 * i)),
        );
      }
      expect(engine.revealed, isFalse);
      // Deliberate sustained move right: triggers.
      engine.update(
        centroid: const Offset(0.65, 0.5),
        now: t0.add(const Duration(seconds: 2)),
      );
      final changed = engine.update(
        centroid: const Offset(0.66, 0.5),
        now: t0.add(const Duration(milliseconds: 2100)),
      );
      expect(changed, isTrue);
      expect(engine.revealed, isTrue);
      // Immediate movement back is inside the cooldown: no re-trigger.
      engine.update(
        centroid: const Offset(0.5, 0.5),
        now: t0.add(const Duration(milliseconds: 2200)),
      );
      engine.update(
        centroid: const Offset(0.49, 0.5),
        now: t0.add(const Duration(milliseconds: 2300)),
      );
      expect(engine.revealed, isTrue);
    });

    test('directional movement ignores travel the wrong way', () {
      final settings = AppSettings()
        ..triggerMode = TriggerMode.movement
        ..movementDirection = MovementDirection.left
        ..movementDistance = 0.08;
      final engine = TriggerEngine(settings);
      final t0 = DateTime(2026);
      engine.update(centroid: const Offset(0.5, 0.5), now: t0);
      engine.update(
        centroid: const Offset(0.7, 0.5),
        now: t0.add(const Duration(milliseconds: 200)),
      );
      engine.update(
        centroid: const Offset(0.71, 0.5),
        now: t0.add(const Duration(milliseconds: 300)),
      );
      expect(engine.revealed, isFalse);
    });
  });
}
