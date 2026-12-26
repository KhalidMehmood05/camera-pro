import 'dart:typed_data';

import 'package:camera_pro/features/magic/engine/magic_controller.dart';
import 'package:camera_pro/features/magic/engine/preview_mapping.dart';
import 'package:camera_pro/features/magic/models/playing_card.dart';
import 'package:camera_pro/features/settings/services/app_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('52-card library', () {
    test('deck has 52 unique cards, all ranks and suits', () {
      expect(PlayingCard.deck.length, 52);
      expect(PlayingCard.deck.map((c) => c.id).toSet().length, 52);
      for (final suit in Suit.values) {
        expect(PlayingCard.deck.where((c) => c.suit == suit).length, 13);
      }
      expect(PlayingCard.fromId('king_hearts').label, 'King of Hearts');
      expect(PlayingCard.fromId('nonsense').id, 'ace_spades');
    });
  });

  group('settings persistence format', () {
    test('JSON round-trips the performance fields', () {
      final a = AppSettings()
        ..magicEnabled = true
        ..originalCardId = 'queen_clubs'
        ..replacementCardId = 'ace_diamonds'
        ..frameWidthFraction = 0.7
        ..frameCenterY = 0.4
        ..presenceSensitivity = 0.8
        ..countdownEnabled = true
        ..countdownSeconds = 5
        ..processingFps = 18;
      final b = AppSettings()..applyJson(a.toJson());
      expect(b.magicEnabled, isTrue);
      expect(b.originalCard.label, 'Queen of Clubs');
      expect(b.replacementCard.label, 'Ace of Diamonds');
      expect(b.frameWidthFraction, 0.7);
      expect(b.frameCenterY, 0.4);
      expect(b.presenceSensitivity, 0.8);
      expect(b.countdownEnabled, isTrue);
      expect(b.countdownSeconds, 5);
      expect(b.processingFps, 18);
    });
  });

  group('preview mapping', () {
    test('forward and inverse round-trip for both lenses', () {
      for (final sensor in [0, 90, 180, 270]) {
        for (final front in [false, true]) {
          const p = Offset(0.2, 0.7);
          final q = imageToPreviewPoint(
            p,
            sensorOrientation: sensor,
            isFront: front,
            mirrorFront: true,
          );
          final back = previewToImagePoint(
            q,
            sensorOrientation: sensor,
            isFront: front,
            mirrorFront: true,
          );
          expect(back.dx, closeTo(p.dx, 1e-9));
          expect(back.dy, closeTo(p.dy, 1e-9));
        }
      }
    });
  });

  group('Below-style performance flow', () {
    const w = 200, h = 400;

    Uint8List frame(int value) =>
        Uint8List(w * h)..fillRange(0, w * h, value);

    MagicController controller(AppSettings s) => MagicController(s);

    void feed(MagicController c, int value, [int times = 1]) {
      for (var i = 0; i < times; i++) {
        c.processFrame(frame(value), w, h, w, (p) => p,
            previewAspect: w / h);
      }
    }

    test(
        'empty scene paints nothing; card presented shows selected card '
        'instantly; trigger reveals the real card; removal resets', () {
      final s = AppSettings()..magicEnabled = true;
      final c = controller(s);

      feed(c, 80, 5); // empty room: baseline learned, nothing painted
      expect(c.state, PerformanceState.idle);
      expect(c.overlayVisible, isFalse);

      feed(c, 210); // card entering: movement alone must not show it
      expect(c.overlayVisible, isFalse);
      feed(c, 210, 3); // covered and held stable: selected card appears
      expect(c.state, PerformanceState.presented);
      expect(c.overlayVisible, isTrue);
      expect(c.displayCard.id, s.originalCardId);

      c.onShake(); // trigger: overlay vanishes, real card shows
      expect(c.state, PerformanceState.revealed);
      expect(c.overlayVisible, isFalse);

      feed(c, 80, 10); // card taken away: ready for next performance
      expect(c.state, PerformanceState.idle);
    });

    test('white card on cream board still registers as presented', () {
      final s = AppSettings()..magicEnabled = true;
      final c = controller(s);
      feed(c, 228, 5); // cream board baseline
      feed(c, 185, 4); // white card, darker than board from this angle
      expect(c.state, PerformanceState.presented);
      expect(c.overlayVisible, isTrue);
    });

    test('after-trigger card mode swaps instead of vanishing', () {
      final s = AppSettings()
        ..magicEnabled = true
        ..revealShowsOriginal = false;
      final c = controller(s);
      feed(c, 80, 3);
      feed(c, 210, 4);
      expect(c.displayCard.id, s.originalCardId);
      c.fireTrigger();
      expect(c.overlayVisible, isTrue);
      expect(c.displayCard.id, s.replacementCardId);
    });

    test('shake in idle never fires; volume advance shows then triggers',
        () {
      final s = AppSettings()..magicEnabled = true;
      final c = controller(s);
      c.onShake();
      expect(c.state, PerformanceState.idle);
      c.advance(); // volume up: show selected card manually
      expect(c.state, PerformanceState.presented);
      expect(c.overlayVisible, isTrue);
      c.advance(); // volume up again: trigger
      expect(c.state, PerformanceState.revealed);
      c.hide(); // volume down: reset
      expect(c.state, PerformanceState.idle);
      expect(c.overlayVisible, isFalse);
    });

    test('passing movement never shows the card', () {
      final s = AppSettings()..magicEnabled = true;
      final c = controller(s);
      feed(c, 80, 5); // baseline
      // Hand/body sweeping through: brightness keeps changing.
      for (final v in [150, 210, 120, 230, 90, 200, 140, 80]) {
        feed(c, v);
        expect(c.overlayVisible, isFalse);
      }
      expect(c.state, PerformanceState.idle);
    });

    test('overlay follows the card when it moves', () {
      final s = AppSettings()..magicEnabled = true;
      final c = controller(s);
      Uint8List cardAt(int shiftX) {
        final f = frame(80);
        for (var y = 120; y < 280; y++) {
          for (var x = 40 + shiftX; x < 160 + shiftX; x++) {
            f[y * w + x] = 210;
          }
        }
        return f;
      }

      void feedBytes(Uint8List f, [int times = 1]) {
        for (var i = 0; i < times; i++) {
          c.processFrame(f, w, h, w, (p) => p, previewAspect: w / h);
        }
      }

      feedBytes(frame(80), 5);
      feedBytes(cardAt(0), 5);
      expect(c.state, PerformanceState.presented);
      expect(c.overlayOffset.dx.abs(), lessThan(0.02));
      feedBytes(cardAt(16), 6); // card moves right
      expect(c.overlayOffset.dx, greaterThan(0.03));
    });

    test('disabled performance mode never paints', () {
      final s = AppSettings()..magicEnabled = false;
      final c = controller(s);
      feed(c, 80, 3);
      feed(c, 210, 3);
      c.advance();
      expect(c.overlayVisible, isFalse);
    });
  });
}
