import 'dart:math';

import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

/// A term laid out for reading from across the room.
@immutable
class TermFit {
  const TermFit(this.size, this.lines);
  final double size;
  final List<String> lines;
}

const _lineHeight = 0.96;

/// Spare height, in ems, so a last-line "g" keeps clear of the time bar.
const _descenderRoom = 0.22;

TextStyle _style(double size, Color color) =>
    Gn.displayStyle(size, color: color, height: _lineHeight, spacing: -0.025);

double _widthAt100(String line) {
  final tp = TextPainter(
    text: TextSpan(text: line, style: _style(100, Gn.ink)),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  final w = tp.width;
  tp.dispose();
  return w;
}

/// Finds the line breaks that allow the biggest type: every way of splitting
/// the words over at most [maxLines] lines is tried, and words are never cut.
/// "Zimbabwe Independence Day" becomes three huge lines rather than one thin
/// one.
TermFit fitTerm(String term, Size box, {int maxLines = 3}) {
  final words = term.trim().split(RegExp(r'\s+'));
  // At one line per gap: 2^(n-1) splits. Terms are at most a handful of words;
  // anything longer has its tail joined so the search stays instant.
  while (words.length > 8) {
    final last = words.removeLast();
    words[words.length - 1] = '${words.last} $last';
  }
  final widths = <String, double>{};
  var best = TermFit(0, [term]);
  for (var mask = 0; mask < 1 << (words.length - 1); mask++) {
    final lines = [words.first];
    for (var i = 1; i < words.length; i++) {
      if (mask & (1 << (i - 1)) != 0) {
        lines.add(words[i]);
      } else {
        lines[lines.length - 1] += ' ${words[i]}';
      }
    }
    if (lines.length > maxLines) continue;
    final widest = lines
        .map((l) => widths[l] ??= _widthAt100(l))
        .fold(1.0, max);
    final size = min(
      box.width / widest * 100,
      box.height / (lines.length * _lineHeight + _descenderRoom),
    );
    if (size > best.size + 0.5) best = TermFit(size, lines);
  }
  return best;
}

/// The term as big as its box allows. The system text size is ignored on
/// purpose: this already fills the screen, and scaling it would only clip it.
class BigTerm extends StatelessWidget {
  const BigTerm(this.term, {super.key, this.color = Gn.ink});
  final String term;
  final Color color;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final fit = fitTerm(term, box.biggest);
      return Center(
        child: Text(
          fit.lines.join('\n'),
          textAlign: TextAlign.center,
          softWrap: false,
          overflow: TextOverflow.visible,
          textScaler: TextScaler.noScaling,
          // A hair under the exact fit, so rounding never overflows.
          style: _style(fit.size * 0.985, color),
        ),
      );
    },
  );
}
