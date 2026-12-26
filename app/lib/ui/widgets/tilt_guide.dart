import 'dart:math';

import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

/// Colours of the two answers everywhere in Head Rush, always paired with an
/// icon and a word.
abstract final class Rush {
  static const got = Gn.correct;
  static const skip = Gn.warning;
}

/// Shows the two moves: a head in profile with the phone on its forehead,
/// nodding down for "Got it" and leaning back for "Skip".
class TiltGuide extends StatefulWidget {
  const TiltGuide({super.key, this.height = 150});
  final double height;

  @override
  State<TiltGuide> createState() => _TiltGuideState();
}

class _TiltGuideState extends State<TiltGuide>
    with SingleTickerProviderStateMixin {
  late final _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) {
      _loop
        ..stop()
        ..value = 0.5; // both heads held at the end of the move
    } else if (!_loop.isAnimating) {
      _loop.repeat();
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Tilt the phone down for got it. Tilt it up to skip.',
    excludeSemantics: true,
    child: SizedBox(
      height: widget.height,
      child: Row(
        children: [
          Expanded(child: _panel(true)),
          const SizedBox(width: 12),
          Expanded(child: _panel(false)),
        ],
      ),
    ),
  );

  Widget _panel(bool down) {
    final color = down ? Rush.got : Rush.skip;
    return Container(
      decoration: BoxDecoration(
        color: Gn.surface1,
        borderRadius: BorderRadius.circular(Gn.rXl),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Expanded(
            child: AnimatedBuilder(
              animation: _loop,
              builder: (_, _) {
                // Rest, move, hold, return.
                final t = _loop.value;
                final p = t < .2
                    ? 0.0
                    : t < .38
                    ? Curves.easeOut.transform((t - .2) / .18)
                    : t < .68
                    ? 1.0
                    : t < .86
                    ? 1 - Curves.easeInOut.transform((t - .68) / .18)
                    : 0.0;
                return CustomPaint(
                  painter: _HeadPainter(down: down, p: p, color: color),
                  size: Size.infinite,
                );
              },
            ),
          ),
          Container(
            width: double.infinity,
            color: color,
            padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 8),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    down
                        ? Icons.arrow_downward_rounded
                        : Icons.arrow_upward_rounded,
                    size: 18,
                    color: Gn.ink,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    down ? 'Down: got it' : 'Up: skip',
                    style: Gn.displayStyle(17, color: Gn.ink, spacing: 0),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeadPainter extends CustomPainter {
  _HeadPainter({required this.down, required this.p, required this.color});
  final bool down;
  final double p;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // Drawn on a 100-unit square, face to the right.
    final k = min(size.width, size.height) / 100;
    canvas.translate(
      size.width / 2 - (down ? 38 : 30) * k,
      size.height / 2 - 33 * k,
    );
    canvas.scale(k * 0.72);
    final skin = Paint()..color = Gn.text2;

    // Shoulders stay still; the head turns about the neck.
    canvas.drawPath(
      Path()
        ..moveTo(8, 104)
        ..quadraticBezierTo(12, 84, 40, 82)
        ..quadraticBezierTo(68, 84, 72, 104)
        ..close(),
      Paint()..color = Gn.border,
    );
    canvas.drawRRect(
      RRect.fromLTRBR(31, 58, 49, 90, const Radius.circular(8)),
      skin,
    );
    canvas.save();
    canvas.translate(40, 62);
    canvas.rotate((down ? 1 : -1) * p * 38 * pi / 180);
    canvas.translate(-40, -62);
    canvas.drawCircle(const Offset(41, 44), 25, skin);
    canvas.drawPath(
      Path()
        ..moveTo(63, 42)
        ..lineTo(72, 53)
        ..lineTo(62, 56)
        ..close(),
      skin,
    );
    // The phone, edge-on, with its screen glowing away from the face.
    canvas.drawPath(
      Path()
        ..moveTo(72, 14)
        ..lineTo(98, 4)
        ..lineTo(98, 50)
        ..lineTo(72, 42)
        ..close(),
      Paint()..color = color.withValues(alpha: 0.16 + 0.3 * p),
    );
    canvas.drawRRect(
      RRect.fromLTRBR(64, 11, 73, 45, const Radius.circular(3.5)),
      Paint()..color = Gn.card,
    );
    canvas.drawRect(
      const Rect.fromLTRB(71, 14, 73.5, 42),
      Paint()..color = color,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_HeadPainter o) => o.p != p || o.color != color;
}
