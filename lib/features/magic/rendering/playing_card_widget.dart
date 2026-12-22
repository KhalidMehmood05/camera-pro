import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/playing_card.dart';

/// Vector-drawn playing card face (and back). Drawing cards in code keeps
/// the full 52-card library offline with zero image assets, crisp at any
/// overlay size, and consistent in style.
class PlayingCardWidget extends StatelessWidget {
  const PlayingCardWidget({
    super.key,
    required this.card,
    this.faceDown = false,
    this.backIsRed = false,
  });

  final PlayingCard card;
  final bool faceDown;
  final bool backIsRed;

  static const _red = Color(0xFFC0272D);
  static const _black = Color(0xFF1A1A1E);

  Color get _ink => card.suit.isRed ? _red : _black;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        final radius = Radius.circular(w * 0.055);
        return Container(
          decoration: BoxDecoration(
            color: const Color(0xFFFCFCFA),
            borderRadius: BorderRadius.all(radius),
            border: Border.all(color: const Color(0xFFD8D8D2), width: w * 0.006),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                blurRadius: w * 0.03,
                offset: Offset(0, h * 0.008),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.all(radius),
            child: faceDown
                ? CustomPaint(
                    size: Size(w, h),
                    painter: _CardBackPainter(red: backIsRed),
                  )
                : Stack(
                    children: [
                      _cornerIndex(w, topLeft: true),
                      _cornerIndex(w, topLeft: false),
                      Positioned.fill(
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: w * 0.16,
                            vertical: h * 0.07,
                          ),
                          child: _center(w, h),
                        ),
                      ),
                    ],
                  ),
          ),
        );
      },
    );
  }

  Widget _cornerIndex(double w, {required bool topLeft}) {
    final index = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          card.rank.shortLabel,
          style: TextStyle(
            color: _ink,
            fontSize: w * 0.115,
            fontWeight: FontWeight.w700,
            height: 1.0,
            fontFamily: 'serif',
          ),
        ),
        Text(
          card.suit.symbol,
          style: TextStyle(color: _ink, fontSize: w * 0.10, height: 1.0),
        ),
      ],
    );
    return Positioned(
      left: topLeft ? w * 0.045 : null,
      right: topLeft ? null : w * 0.045,
      top: topLeft ? w * 0.04 : null,
      bottom: topLeft ? null : w * 0.04,
      child: topLeft
          ? index
          : Transform.rotate(angle: math.pi, child: index),
    );
  }

  Widget _center(double w, double h) {
    if (card.rank == Rank.ace) {
      return Center(
        child: Text(
          card.suit.symbol,
          style: TextStyle(color: _ink, fontSize: w * 0.52, height: 1.0),
        ),
      );
    }
    if (card.rank.isFace) {
      return Container(
        decoration: BoxDecoration(
          border: Border.all(color: _ink.withValues(alpha: 0.55), width: w * 0.008),
          borderRadius: BorderRadius.circular(w * 0.03),
          color: _ink.withValues(alpha: 0.05),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              card.suit.symbol,
              style: TextStyle(color: _ink, fontSize: w * 0.20, height: 1.0),
            ),
            Text(
              card.rank.shortLabel,
              style: TextStyle(
                color: _ink,
                fontSize: w * 0.34,
                fontWeight: FontWeight.w800,
                height: 1.05,
                fontFamily: 'serif',
              ),
            ),
            Transform.rotate(
              angle: math.pi,
              child: Text(
                card.suit.symbol,
                style: TextStyle(color: _ink, fontSize: w * 0.20, height: 1.0),
              ),
            ),
          ],
        ),
      );
    }
    // Number cards: standard pip layouts on a 3-column grid.
    final positions = _pipLayouts[card.rank.value]!;
    return LayoutBuilder(
      builder: (context, c) {
        return Stack(
          children: [
            for (final (fx, fy, flipped) in positions)
              Positioned(
                left: fx * c.maxWidth - w * 0.085,
                top: fy * c.maxHeight - w * 0.085,
                width: w * 0.17,
                height: w * 0.17,
                child: Transform.rotate(
                  angle: flipped ? math.pi : 0,
                  child: Center(
                    child: Text(
                      card.suit.symbol,
                      style: TextStyle(
                        color: _ink,
                        fontSize: w * 0.16,
                        height: 1.0,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// (x, y, upsideDown) pip positions, fractions of the centre area.
  static const Map<int, List<(double, double, bool)>> _pipLayouts = {
    2: [(0.5, 0.06, false), (0.5, 0.94, true)],
    3: [(0.5, 0.06, false), (0.5, 0.5, false), (0.5, 0.94, true)],
    4: [
      (0.18, 0.06, false), (0.82, 0.06, false),
      (0.18, 0.94, true), (0.82, 0.94, true),
    ],
    5: [
      (0.18, 0.06, false), (0.82, 0.06, false), (0.5, 0.5, false),
      (0.18, 0.94, true), (0.82, 0.94, true),
    ],
    6: [
      (0.18, 0.06, false), (0.82, 0.06, false),
      (0.18, 0.5, false), (0.82, 0.5, false),
      (0.18, 0.94, true), (0.82, 0.94, true),
    ],
    7: [
      (0.18, 0.06, false), (0.82, 0.06, false), (0.5, 0.28, false),
      (0.18, 0.5, false), (0.82, 0.5, false),
      (0.18, 0.94, true), (0.82, 0.94, true),
    ],
    8: [
      (0.18, 0.06, false), (0.82, 0.06, false), (0.5, 0.28, false),
      (0.18, 0.5, false), (0.82, 0.5, false), (0.5, 0.72, true),
      (0.18, 0.94, true), (0.82, 0.94, true),
    ],
    9: [
      (0.18, 0.06, false), (0.82, 0.06, false),
      (0.18, 0.36, false), (0.82, 0.36, false), (0.5, 0.5, false),
      (0.18, 0.64, true), (0.82, 0.64, true),
      (0.18, 0.94, true), (0.82, 0.94, true),
    ],
    10: [
      (0.18, 0.06, false), (0.82, 0.06, false), (0.5, 0.21, false),
      (0.18, 0.36, false), (0.82, 0.36, false),
      (0.18, 0.64, true), (0.82, 0.64, true), (0.5, 0.79, true),
      (0.18, 0.94, true), (0.82, 0.94, true),
    ],
  };
}

class _CardBackPainter extends CustomPainter {
  _CardBackPainter({required this.red});
  final bool red;

  @override
  void paint(Canvas canvas, Size size) {
    final base = red ? const Color(0xFF9E1B23) : const Color(0xFF1D3E8F);
    canvas.drawRect(Offset.zero & size, Paint()..color = base);
    final inset = size.width * 0.045;
    final inner = Rect.fromLTRB(
      inset,
      inset,
      size.width - inset,
      size.height - inset,
    );
    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(inner, Radius.circular(size.width * 0.035)),
    );
    final line = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..strokeWidth = size.width * 0.008;
    final gap = size.width * 0.09;
    for (var x = -size.height; x < size.width + size.height; x += gap) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(x + size.height, size.height),
        line,
      );
      canvas.drawLine(
        Offset(x + size.height, 0),
        Offset(x, size.height),
        line,
      );
    }
    canvas.restore();
    canvas.drawRRect(
      RRect.fromRectAndRadius(inner, Radius.circular(size.width * 0.035)),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.width * 0.012,
    );
  }

  @override
  bool shouldRepaint(_CardBackPainter old) => old.red != red;
}
