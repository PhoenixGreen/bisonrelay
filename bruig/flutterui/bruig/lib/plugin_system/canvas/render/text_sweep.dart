import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/model/elements/text_animation.dart'
    show TextAnimationScope;
import 'package:bruig/plugin_system/canvas/model/emphasis.dart';
import 'package:flutter/painting.dart';

// text_sweep.dart draws a text sweep (EmphasisFamily.sweep): the text laid
// down piece by piece -- a letter, word or line, each clipped to itself --
// moved, coloured, blurred or dimmed as much as the selector is on it
// (Emphasis.sweepWeight). The pieces it is not on are drawn as they are, in
// one go, so a sweep costs a drawing per piece it is on, not per piece.

/// paintTextSweep draws [body] with [em] swept across [pieces], its
/// selector at [at] (Emphasis.sweepAt). [body] draws the whole text onto
/// the canvas, as often as asked.
void paintTextSweep(ui.Canvas canvas, Rect bounds, Emphasis em,
    List<Rect> pieces, double at, void Function() body) {
  var weights = [
    for (var i = 0; i < pieces.length; i++) em.sweepWeight(i, at),
  ];
  bool on(int i) => weights[i] > 0.001;
  if (!pieces.indexed.any((x) => on(x.$1))) return body();

  // A highlighter moves nothing: its marks, as one shape so where two
  // meet is not darker, then the words over them, once.
  if (em.preset == EmphasisPreset.highlighter) {
    var marks = Path();
    for (var (i, r) in pieces.indexed) {
      if (!on(i)) continue;
      var pad = em.unit == TextAnimationScope.letter ? 0.0 : r.height * 0.12;
      marks.addRect(Rect.fromLTWH(r.left - pad, r.top - pad * 0.5,
          (r.width + pad * 2) * weights[i], r.height + pad));
    }
    canvas.drawPath(
        marks,
        Paint()
          ..color = em.colour.color.withValues(
              alpha: (0.45 * math.min(1.5, em.strength)).clamp(0.0, 1.0)));
    return body();
  }

  // Each piece's clip: room above and below for ascenders, and a little to
  // the sides for ink past its box -- into the space between words, but
  // barely for a letter, or it drags its neighbours.
  var side = em.unit == TextAnimationScope.letter ? 0.5 : null;
  Rect clipOf(Rect r) {
    var x = side ?? r.height * 0.1;
    return Rect.fromLTRB(r.left - x, r.top - r.height * 0.35, r.right + x,
        r.bottom + r.height * 0.35);
  }

  // What the selector is not on, as it is.
  var room = bounds.inflate(math.max(bounds.width, bounds.height));
  var swept = Path();
  for (var (i, r) in pieces.indexed) {
    if (on(i)) swept.addRect(clipOf(r));
  }
  // Hard edged, the base's hole and each piece's clip meet with no
  // hairline between them.
  canvas.save();
  canvas.clipPath(
      Path.combine(PathOperation.difference, Path()..addRect(room), swept),
      doAntiAlias: false);
  body();
  canvas.restore();

  var s = em.strength;
  var colour = em.colour.color;
  for (var (i, r) in pieces.indexed) {
    if (!on(i)) continue;
    var w = weights[i];
    var clip = clipOf(r);
    canvas.save();
    switch (em.preset) {
      case EmphasisPreset.waveUp:
        var lift = r.height * 0.3 * s * w;
        canvas.translate(0, -lift);
        canvas.clipRect(clip, doAntiAlias: false);
        body();
      case EmphasisPreset.swell:
        var k = 1 + 0.3 * s * w;
        canvas.translate(r.center.dx, r.center.dy);
        canvas.scale(k);
        canvas.translate(-r.center.dx, -r.center.dy);
        canvas.clipRect(clip, doAntiAlias: false);
        body();
      case EmphasisPreset.colourAcross || EmphasisPreset.colourAlong:
        canvas.clipRect(clip, doAntiAlias: false);
        body();
        var a = (w * math.min(1.0, s)).clamp(0.0, 1.0);
        canvas.saveLayer(
            clip,
            Paint()
              ..colorFilter = ColorFilter.mode(
                  colour.withValues(alpha: a), BlendMode.srcIn));
        body();
        canvas.restore();
      case EmphasisPreset.fadeAcross:
        canvas.clipRect(clip, doAntiAlias: false);
        canvas.saveLayer(
            clip,
            Paint()
              ..color = Color.fromRGBO(
                  0, 0, 0, (1 - 0.75 * w * math.min(1.0, s)).clamp(0.0, 1.0)));
        body();
        canvas.restore();
      case EmphasisPreset.blurAcross:
        // Blurred, it spreads past its clip: the clip is inside the blur.
        var sigma = r.height * 0.08 * s * w;
        canvas.saveLayer(
            clip.inflate(sigma * 3),
            Paint()
              ..imageFilter =
                  ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma));
        canvas.clipRect(clip, doAntiAlias: false);
        body();
        canvas.restore();
      default:
        canvas.clipRect(clip, doAntiAlias: false);
        body();
    }
    canvas.restore();
  }
}
