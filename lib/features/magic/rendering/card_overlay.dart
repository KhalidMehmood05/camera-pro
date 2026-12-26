import 'package:flutter/material.dart';

import '../../settings/services/app_settings.dart';
import '../engine/magic_controller.dart';
import 'playing_card_widget.dart';

/// Fixed-frame overlay (Below-style). The selected card is drawn at the
/// configured frame, instantly, when a card is presented over it; the
/// trigger removes it (real card shows) or swaps it for the after card.
/// In idle nothing is painted except optional subtle alignment corners,
/// which read as ordinary camera focus marks.
class CardOverlay extends StatelessWidget {
  const CardOverlay({
    super.key,
    required this.controller,
    required this.settings,
    required this.previewRect,
  });

  final MagicController controller;
  final AppSettings settings;
  final Rect previewRect;

  Rect get _frame {
    final n = controller.frameRectNormalized(
      previewRect.width / previewRect.height,
    );
    final o = controller.overlayOffset;
    return Rect.fromLTWH(
      previewRect.left + (n.left + o.dx) * previewRect.width,
      previewRect.top + (n.top + o.dy) * previewRect.height,
      n.width * previewRect.width,
      n.height * previewRect.height,
    );
  }

  Rect get _guideFrame {
    final n = controller.frameRectNormalized(
      previewRect.width / previewRect.height,
    );
    return Rect.fromLTWH(
      previewRect.left + n.left * previewRect.width,
      previewRect.top + n.top * previewRect.height,
      n.width * previewRect.width,
      n.height * previewRect.height,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        if (!settings.magicEnabled) return const SizedBox.shrink();
        final frame = _frame;
        return IgnorePointer(
          child: Stack(
            children: [
              if (settings.showGuide &&
                  controller.state == PerformanceState.idle)
                Positioned.fromRect(
                  rect: _guideFrame,
                  child: const CustomPaint(painter: _GuidePainter()),
                ),
              if (controller.overlayVisible)
                Positioned.fromRect(
                  rect: frame,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 160),
                    switchInCurve: Curves.easeOut,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: ScaleTransition(
                        scale: Tween(begin: 0.97, end: 1.0).animate(animation),
                        child: child,
                      ),
                    ),
                    child: RotatedBox(
                      key: ValueKey(
                        '${controller.displayCard.id}-'
                        '${controller.revealed && settings.revealAsBack}',
                      ),
                      quarterTurns: settings.overlayFlip180 ? 2 : 0,
                      child: PlayingCardWidget(
                        card: controller.displayCard,
                        faceDown:
                            controller.revealed && settings.revealAsBack,
                        backIsRed: settings.backIsRed,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Four small corner ticks: where to align the physical card.
class _GuidePainter extends CustomPainter {
  const _GuidePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.55)
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;
    const len = 22.0;
    final corners = [
      (Offset.zero, const Offset(len, 0), const Offset(0, len)),
      (Offset(size.width, 0), const Offset(-len, 0), const Offset(0, len)),
      (Offset(0, size.height), const Offset(len, 0), const Offset(0, -len)),
      (
        Offset(size.width, size.height),
        const Offset(-len, 0),
        const Offset(0, -len)
      ),
    ];
    for (final (origin, dx, dy) in corners) {
      canvas.drawLine(origin, origin + dx, paint);
      canvas.drawLine(origin, origin + dy, paint);
    }
  }

  @override
  bool shouldRepaint(_GuidePainter old) => false;
}

/// Tuning overlay: frame outline + presence state. Hidden-settings only.
class DiagnosticsOverlay extends StatelessWidget {
  const DiagnosticsOverlay({
    super.key,
    required this.controller,
    required this.previewRect,
  });

  final MagicController controller;
  final Rect previewRect;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final n = controller.frameRectNormalized(
          previewRect.width / previewRect.height,
        );
        final frame = Rect.fromLTWH(
          previewRect.left + n.left * previewRect.width,
          previewRect.top + n.top * previewRect.height,
          n.width * previewRect.width,
          n.height * previewRect.height,
        );
        return IgnorePointer(
          child: Stack(
            children: [
              Positioned.fromRect(
                rect: frame,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.limeAccent, width: 2),
                  ),
                ),
              ),
              Positioned(
                left: 12,
                top: 90,
                child: ColoredBox(
                  color: Colors.black54,
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Text(
                      'state ${controller.state.name} '
                      'mean ${controller.lastMean.toStringAsFixed(0)} '
                      'base ${controller.baselineMean.toStringAsFixed(0)} '
                      'diff ${controller.presenceDiff.toStringAsFixed(0)} '
                      'overlay ${controller.overlayVisible}',
                      style: const TextStyle(
                        color: Colors.limeAccent,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
