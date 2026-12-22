import 'package:flutter/material.dart';

import '../../settings/services/app_settings.dart';
import '../engine/homography.dart';
import '../engine/magic_controller.dart';
import 'playing_card_widget.dart';

/// Renders the replacement card warped onto the tracked physical card.
///
/// [previewRect] is where the camera preview is actually drawn on screen
/// (cover-cropped), and the controller's corners are normalised to that
/// rect, so the overlay stays registered with the preview at any screen
/// aspect ratio.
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

  // Reference card size the homography maps from (standard 63x88mm ratio).
  static const _cardSize = Size(252, 352);

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final corners = controller.corners;
        if (!controller.overlayVisible || corners == null) {
          return const SizedBox.shrink();
        }
        final screenCorners = [
          for (final c in corners)
            Offset(
              previewRect.left + c.dx * previewRect.width,
              previewRect.top + c.dy * previewRect.height,
            ),
        ];
        final oriented = orientCardCorners(
          screenCorners,
          flip180: settings.overlayFlip180,
        );
        final src = [
          Offset.zero,
          Offset(_cardSize.width, 0),
          Offset(_cardSize.width, _cardSize.height),
          Offset(0, _cardSize.height),
        ];
        final h = solveHomography(src, oriented);
        if (h == null) return const SizedBox.shrink();

        final revealed = controller.revealed;
        final card = revealed
            ? settings.replacementCard
            : settings.originalCard;
        // Column-major Matrix4 storage for the row-major homography.
        final matrix = Matrix4.fromList([
          h[0], h[3], 0, h[6],
          h[1], h[4], 0, h[7],
          0, 0, 1, 0,
          h[2], h[5], 0, h[8],
        ]);
        return IgnorePointer(
          child: Stack(
            children: [
              Positioned(
                left: 0,
                top: 0,
                width: _cardSize.width,
                height: _cardSize.height,
                child: Transform(
                  transform: matrix,
                  child: AnimatedOpacity(
                    // Short crossfade sells the transformation and hides
                    // any sub-pixel registration error at the switch.
                    opacity: 1,
                    duration: const Duration(milliseconds: 180),
                    child: PlayingCardWidget(
                      card: card,
                      faceDown: revealed && settings.revealAsBack,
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

/// Tuning overlay: tracked quad + detector state. Only shown when the
/// hidden diagnostics setting is on; never during a performance.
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
        final corners = controller.corners;
        return IgnorePointer(
          child: Stack(
            children: [
              if (corners != null)
                Positioned.fill(
                  child: CustomPaint(
                    painter: _QuadPainter([
                      for (final c in corners)
                        Offset(
                          previewRect.left + c.dx * previewRect.width,
                          previewRect.top + c.dy * previewRect.height,
                        ),
                    ]),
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
                      'conf ${controller.confidence.toStringAsFixed(2)} '
                      'stable ${controller.stableFrames} '
                      'revealed ${controller.revealed} '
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

class _QuadPainter extends CustomPainter {
  _QuadPainter(this.points);
  final List<Offset> points;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.limeAccent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    final path = Path()..moveTo(points[0].dx, points[0].dy);
    for (final p in points.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    path.close();
    canvas.drawPath(path, paint);
    for (final p in points) {
      canvas.drawCircle(p, 6, Paint()..color = Colors.redAccent);
    }
  }

  @override
  bool shouldRepaint(_QuadPainter old) => old.points != points;
}
