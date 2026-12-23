import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

// procedural_kit.dart is what more than one background generator draws
// with: fades, a glowing point, the smooth step, a colour packed for a
// lattice, a cube's faces, and laid-out text kept between frames.

/// faded is [c] at [a] of its own opacity.
Color faded(Color c, double a) =>
    c.withValues(alpha: (c.a * a).clamp(0.0, 1.0));

/// pulseDot is something travelling (a signal on a trace, a transaction in
/// flight): a bright point with a soft halo round it, [halo] strong.
void pulseDot(ui.Canvas canvas, Offset at, double r, Color color,
    {double halo = 0.5}) {
  canvas.drawCircle(
      at,
      r * 4,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
            at, r * 4, [faded(color, halo), faded(color, 0)]));
  canvas.drawCircle(at, r, Paint()..color = color);
}

/// smoothstep is the smooth step from nought at [a] to one at [b].
double smoothstep(double a, double b, double x) {
  var t = ((x - a) / (b - a)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

/// packArgb is a colour as a lattice holds one (0xAARRGGBB), each channel
/// nought to one and held there.
int packArgb(double a, double r, double g, double b) =>
    ((a.clamp(0.0, 1.0) * 255).round() << 24) |
    ((r.clamp(0.0, 1.0) * 255).round() << 16) |
    ((g.clamp(0.0, 1.0) * 255).round() << 8) |
    (b.clamp(0.0, 1.0) * 255).round();

/// argbOf is [c] packed (see packArgb) at [alpha] of its own opacity.
int argbOf(Color c, [double alpha = 1]) => packArgb(c.a * alpha, c.r, c.g, c.b);

/// cubeFaces is the top and right side of a cube whose front is [face], seen
/// from a little above and right, going back [depth].
({Path top, Path side, Offset back}) cubeFaces(Rect face, double depth) {
  var d = Offset(depth * 0.8, -depth * 0.6);
  return (
    top: Path()
      ..moveTo(face.left, face.top)
      ..lineTo(face.right, face.top)
      ..relativeLineTo(d.dx, d.dy)
      ..lineTo(face.left + d.dx, face.top + d.dy)
      ..close(),
    side: Path()
      ..moveTo(face.right, face.top)
      ..relativeLineTo(d.dx, d.dy)
      ..lineTo(face.right + d.dx, face.bottom + d.dy)
      ..lineTo(face.right, face.bottom)
      ..close(),
    back: d,
  );
}

/// _TextKey is what makes two laid-out texts the same: plain values, since
/// building a string for every glyph cost more than the lookup. The size is
/// rounded to [sizeSteps] a unit and the colour is its red, green and blue
/// bytes and the alpha it was rounded to.
typedef _TextKey = ({
  String text,
  String? family,
  int size,
  int sizeSteps,
  int rgb,
  double alpha,
  int? maxLines,
});

/// _laidOut is text laid out once and kept: layout is the costliest thing
/// in a symbol rain or a ledger, which draw the same few hundred texts a
/// frame, a little moved. Alpha is rounded, so fading tails reuse painters
/// and the cache stays bounded.
final Map<_TextKey, TextPainter> _laidOut = {};

/// _mostLaidOut is where the cache is emptied wholesale: rare, and cheaper
/// than tracking ages on every lookup.
const int _mostLaidOut = 4096;

/// clearLaidOutText lets go of every laid-out text kept, disposing of each.
void clearLaidOutText() {
  for (var painter in _laidOut.values) {
    painter.dispose();
  }
  _laidOut.clear();
}

/// laidOutText is [text] at [size] in [color], laid out, its alpha rounded
/// to one of [alphaSteps] and its size to one of [sizeSteps] a unit. It is
/// laid out at the rounded size, so the painter kept is the same whichever
/// of the sizes rounding to it came first.
TextPainter laidOutText(String text,
    {required double size,
    required Color color,
    String? family,
    required int alphaSteps,
    int sizeSteps = 1,
    int? maxLines}) {
  var alpha = (color.a * alphaSteps).round() / alphaSteps;
  var key = (
    text: text,
    family: family,
    size: (size * sizeSteps).round(),
    sizeSteps: sizeSteps,
    rgb: color.toARGB32() & 0xffffff,
    alpha: alpha,
    maxLines: maxLines,
  );
  if (_laidOut[key] case var painter?) return painter;
  if (_laidOut.length >= _mostLaidOut) clearLaidOutText();
  return _laidOut[key] = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: family,
        fontSize: key.size / sizeSteps,
        height: 1,
        color: color.withValues(alpha: alpha),
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: maxLines,
  )..layout();
}
