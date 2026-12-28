import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bruig/components/paint_spec.dart';

import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_choices.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_effects.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_light.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_metal.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_rings.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_spec.dart';
import 'package:bruig/plugin_system/canvas/render/procedural/blockchain.dart';
import 'package:bruig/plugin_system/canvas/render/procedural/noise.dart';
import 'package:bruig/plugin_system/canvas/render/procedural/pitch.dart';
import 'package:bruig/plugin_system/canvas/render/procedural/procedural_kit.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/painting.dart';

part 'effects.dart';
part 'graphic.dart';
part 'glow.dart';
part 'lighting.dart';
part 'metals.dart';
part 'organic.dart';
part 'rings.dart';
part 'surfaces.dart';
part 'tech.dart';

// generators.dart draws every procedural background: paintProcedural is one
// pure function of (rect, spec, time, detail), a function of each style's
// in the other parts, with no state and no Random(), so a background is the
// same picture everywhere (see noise.dart). What it keeps between draws (the
// lit surfaces' grids, laid-out texts) is only the same result again. Every style
// reads the same five controls (density: how much it fills; scale: its unit,
// of the short side; intensity; variation; seed), so the sliders and shuffle
// work without the settings bar knowing the style.

/// proceduralPass is one turn of a pattern's own clock, in seconds: one
/// ring's life, and the pass of every style with no natural cycle.
@visibleForTesting
const double proceduralPass = 1 / 0.15;

/// proceduralRunSeconds is how long a complete run of [spec] takes in the
/// pattern's own time. For rings that is until the last ring has dissolved,
/// close to two lives; other styles run for one [proceduralPass].
@visibleForTesting
double proceduralRunSeconds(ProceduralSpec spec) {
  if (spec.style != ProceduralStyle.rings) return proceduralPass;
  var many = spec.rings.count.clamp(1, 200);
  var last = (many - 1) / many;
  return proceduralPass * (1 + last);
}

/// pausedFrame is the frame the pattern shows at the document's [frame],
/// given the spec's rest (pauseAt, pauseFor, pauseEase). The pattern's clock
/// stops while the document's goes on, so nothing is skipped or repeated;
/// each ease covers half the ground of full speed.
@visibleForTesting
double pausedFrame(double frame, ProceduralSpec spec) {
  var hold = spec.pauseFor.toDouble();
  if (hold <= 0) return frame;
  var ease = spec.pauseEase.toDouble().clamp(0.0, hold * 4);
  var stops = spec.pauseAt.toDouble();

  var slowing = stops - ease;
  var still = stops;
  var going = stops + hold;
  var upToSpeed = going + ease;

  // Distance through a ramp of length one whose speed eases from one to
  // nought: x minus the integral of smoothstep (x^3 - x^4 / 2).
  double slowed(double x) => x - (x * x * x - x * x * x * x / 2);
  double sped(double x) => x * x * x - x * x * x * x / 2;

  if (frame <= slowing) return frame;
  if (frame <= still) {
    return slowing + ease * slowed((frame - slowing) / (ease <= 0 ? 1 : ease));
  }
  var atRest = slowing + ease * 0.5;
  if (frame <= going) return atRest;
  if (frame <= upToSpeed) {
    return atRest + ease * sped((frame - going) / (ease <= 0 ? 1 : ease));
  }
  // Afterwards, late by everything the rest cost.
  return frame - hold - ease;
}

/// ProceduralDetail is how finely the lit surfaces (Metal, Surface) are
/// worked out: lattice points per design unit, up to a most a side.
/// Nothing else a background draws depends on it.
class ProceduralDetail {
  final double _perUnit;
  final int _most;

  /// ProceduralDetail is [_perUnit] points a unit, at most 448 a side, where
  /// the page is drawn often and seen at screen size: one on the canvas,
  /// fewer for a thumbnail drawn shrunk.
  const ProceduralDetail(this._perUnit) : _most = 448;

  /// _editor is the canvas's.
  static const _editor = ProceduralDetail(1);

  /// ProceduralDetail.export is an export's own pixels, [_perUnit] a design
  /// unit, up to 4096 a side. At the editor's 448, a 1920-wide export would
  /// blow each point up to four pixels, and the metal would come out
  /// blotchy and grainy.
  const ProceduralDetail.export(this._perUnit) : _most = _exportMost;
  static const _exportMost = 4096;

  /// latticeSize is how many lattice points the lit surfaces take across and
  /// down [rect], and no coarser: a feature under two cells across cannot be
  /// shown. Public for a test that an export's detail reaches it.
  @visibleForTesting
  (int, int) latticeSize(Rect rect) => (
        (rect.width * _perUnit).round().clamp(8, _most),
        (rect.height * _perUnit).round().clamp(8, _most),
      );

  /// exporting is whether this is an export's detail: its canvas is in the
  /// frame's own pixels, with no screen's pixel ratio over it.
  bool get exporting => _most == _exportMost;

  /// drawn is the detail a draw that names none is worked out at: the one
  /// [atDetail] is running with, or the editor's.
  static ProceduralDetail get drawn => _scoped ?? _editor;
  static ProceduralDetail? _scoped;

  @override
  bool operator ==(Object other) =>
      other is ProceduralDetail &&
      other._perUnit == _perUnit &&
      other._most == _most;

  @override
  int get hashCode => Object.hash(_perUnit, _most);
}

/// atDetail runs [draw] with every background in it worked out at [detail]
/// (see ProceduralDetail.drawn): an export draws the whole document through
/// the renderer, which passes no detail down to each pattern it reaches.
/// [draw] must not wait: the setting is the app's while it runs.
T atDetail<T>(ProceduralDetail detail, T Function() draw) {
  var was = ProceduralDetail._scoped;
  ProceduralDetail._scoped = detail;
  try {
    return draw();
  } finally {
    ProceduralDetail._scoped = was;
  }
}

/// proceduralPaints counts the backgrounds generated, for a test that an
/// export generates a still one once rather than once a frame.
@visibleForTesting
int proceduralPaints = 0;

/// paintProcedural draws [spec] into [rect] at [time] seconds; 0 is a still.
/// [detail] is how finely its lit surfaces are worked out; by default the
/// editor's, or that of the [atDetail] it is drawn in.
void paintProcedural(ui.Canvas canvas, Rect rect, ProceduralSpec input,
    {double time = 0,
    double frameRate = 0,
    CanvasImageSource? images,
    ProceduralDetail? detail}) {
  if (rect.width <= 0 || rect.height <= 0) return;
  proceduralPaints++;
  var d = detail ?? ProceduralDetail.drawn;
  if (!input.seamless) {
    return _paintOnce(canvas, rect, input, time, frameRate, images, d);
  }

  // A seamless loop: over its last part the picture from one loop earlier
  // fades in, so the end runs straight into frame one. The whole background
  // is drawn twice, so layers and grain loop too.
  var rate = frameRate > 0 ? frameRate : 30.0;
  var length = input.loopFrames / rate;
  var at = time % length;
  var blend = (input.loopBlend * length).clamp(1 / rate, length);
  var into = at - (length - blend);
  _paintOnce(canvas, rect, input, at, frameRate, images, d);
  if (into <= 0) return;
  // Eased, so the weight has no corner either.
  var w = smoothstep(0, 1, into / blend);
  canvas.saveLayer(rect, Paint()..color = Color.fromRGBO(0, 0, 0, w));
  _paintOnce(canvas, rect, input, at - length, frameRate, images, d);
  canvas.restore();
}

/// _paintOnce draws the background at one moment. See paintProcedural.
void _paintOnce(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double time,
    double frameRate, CanvasImageSource? images, ProceduralDetail detail) {
  var fx = spec.effects;

  // The grade covers all but the grain (the film, not the scene).
  if (fx.grades) {
    canvas.saveLayer(rect, Paint()..colorFilter = _gradeFilter(fx));
  }

  // The clip keeps a turned pattern's overspill off the canvas.
  canvas.save();
  canvas.clipRect(rect);

  _paintBase(canvas, rect, spec);
  var (:moment, :t, :round) = _patternClock(spec, time, frameRate);
  _patternLayer(canvas, rect, spec, t, round, images, detail);
  _paintLayers(canvas, rect, spec, moment, round, images, detail);

  canvas.restore();

  // The light is part of the scene; the vignette is the lens, so after it.
  if (spec.light.on) _paintLight(canvas, rect, spec.light);

  if (spec.vignette > 0) _vignette(canvas, rect, spec.vignette);

  if (fx.scanlines > 0) _scanlines(canvas, rect, fx);

  if (fx.grades) canvas.restore();

  if (fx.grain > 0) {
    var frame = spec.animated && fx.grainMoves
        ? (time * (frameRate > 0 ? frameRate : 24)).floor()
        : 0;
    _grain(canvas, rect, fx, spec.seed * 7919 + frame);
  }
}

/// _patternClock is where [spec]'s pattern is at the document's [time]:
/// [moment], the document's time after any rest, which the layers keep to
/// at their own pace; [t], the pattern's own time; and [round], which run
/// the movement is on (see RingIcon.firstRunOnly).
({double moment, double t, int round}) _patternClock(
    ProceduralSpec spec, double time, double frameRate) {
  // A rest, first, so speed and pass length are in the pattern's own time.
  var moment = time;
  if (spec.animated && spec.pauseFor > 0 && frameRate > 0) {
    moment = pausedFrame(time * frameRate, spec) / frameRate;
  }

  var t = spec.animated ? moment * spec.speed : 0.0;
  var round = 0;
  if (spec.inRuns) {
    // Counted in runs, timed in frames (passFrames); speed is ignored.
    var run = proceduralRunSeconds(spec);
    var frames = spec.passFrames.clamp(1, 100000).toDouble();
    var at = frameRate > 0 ? moment * frameRate : moment;

    // One run of `frames`, then `loopGap` frames of the finished picture.
    var cycle = frames + spec.loopGap.clamp(0, 100000);
    round = (at / cycle).floor();
    var done = spec.loopTimes > 0 && round >= spec.loopTimes;
    // Held at the end after the last run and through each gap.
    var within = done ? frames : at - round * cycle;
    var through = within / frames;
    // A life past the end: roughened spacing can leave a ring at the last
    // instant of its life, held at full strength for the rest of the canvas.
    t = through >= 1 ? run + proceduralPass : through * run;
    if (done) round = spec.loopTimes - 1;
  } else if (spec.animated) {
    // Looping for ever still has runs, for firstRunOnly.
    var run = proceduralRunSeconds(spec);
    if (run > 0) round = (t / run).floor();
  }
  return (moment: moment, t: t, round: round);
}

/// _paintLayers draws [spec]'s layers over its pattern, each through its own
/// saveLayer so its opacity and blend apply to it as a whole, on the
/// background's clock ([moment], [round]) at the layer's own pace. A plain
/// layer is a wash of its colour.
void _paintLayers(
    ui.Canvas canvas,
    Rect rect,
    ProceduralSpec spec,
    double moment,
    int round,
    CanvasImageSource? images,
    ProceduralDetail detail) {
  for (var layer in spec.layers) {
    if (!layer.visible || layer.opacity <= 0) continue;
    var ls = layer.spec;
    canvas.saveLayer(
        rect,
        Paint()
          ..blendMode = layer.blend.flutter
          ..color = Color.fromRGBO(0, 0, 0, layer.opacity.clamp(0.0, 1.0)));
    if (ls.style == ProceduralStyle.plain) _paintBase(canvas, rect, ls);
    _patternLayer(canvas, rect, ls, spec.animated ? moment * ls.speed : 0,
        round, images, detail);
    canvas.restore();
  }
}

/// _patternLayer draws [spec]'s pattern, turned, faded and finished by its
/// own effects, at [t]: for the background's pattern and for each layer.
void _patternLayer(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t,
    int round, CanvasImageSource? images, ProceduralDetail detail) {
  var (area, turned) = _turnAllowance(rect, spec);
  void pattern(ui.Canvas canvas, ProceduralSpec s) =>
      _drawStyle(canvas, area, rect, s, t,
          round: round, images: images, detail: detail, givenScale: spec.scale);
  _throughEffects(canvas, rect, turned.effects,
      (canvas) => _drawTurnedFaded(canvas, rect, area, turned, pattern));
}

/// _turnAllowance is the area a pattern turned by [spec]'s rotation is drawn
/// over, grown so its short side is [rect]'s diagonal, covering any turn,
/// and [spec] with its scale cut to match (units are of the short side), or
/// a turn would zoom.
(Rect, ProceduralSpec) _turnAllowance(Rect rect, ProceduralSpec spec) {
  if (spec.rotation == 0) return (rect, spec);
  var diagonal = math.sqrt(rect.width * rect.width + rect.height * rect.height);
  var area = rect.inflate((diagonal - math.min(rect.width, rect.height)) / 2);
  var grown =
      math.min(area.width, area.height) / math.min(rect.width, rect.height);
  return (area, grown > 0 ? spec.copyWith(scale: spec.scale / grown) : spec);
}

/// _drawStyle draws [s]'s style over [area] at [t], the page being [rect].
/// [givenScale] is the size as set, before any allowance for a turn.
void _drawStyle(
    ui.Canvas canvas, Rect area, Rect rect, ProceduralSpec s, double t,
    {required int round,
    required CanvasImageSource? images,
    required ProceduralDetail detail,
    required double givenScale}) {
  switch (s.style) {
    case ProceduralStyle.plain:
      break;
    case ProceduralStyle.gradientMesh:
      _gradientMesh(canvas, area, s, t);
    case ProceduralStyle.dotGrid:
      _dotGrid(canvas, area, s, t);
    case ProceduralStyle.lineGrid:
      _lineGrid(canvas, area, s, t);
    case ProceduralStyle.hexGrid:
      _hexGrid(canvas, area, s, t);
    case ProceduralStyle.contours:
      _contours(canvas, area, s, t);
    case ProceduralStyle.flowWaves:
      _flowWaves(canvas, area, s, t);
    case ProceduralStyle.bokeh:
      _bokeh(canvas, area, s, t);
    case ProceduralStyle.starfield:
      _starfield(canvas, area, s, t);
    case ProceduralStyle.circuit:
      _circuit(canvas, area, s, t);
    case ProceduralStyle.rain:
      _rain(canvas, area, s, t);
    case ProceduralStyle.blockchain:
      paintBlockchain(canvas, area, s, t);
    case ProceduralStyle.rings:
      _rings(canvas, rect, s, t, round, images);
    case ProceduralStyle.halftone:
      _halftone(canvas, area, s, t);
    case ProceduralStyle.speedLines:
      _speedLines(canvas, area, s, t);
    case ProceduralStyle.crosshatch:
      _crosshatch(canvas, area, s);
    case ProceduralStyle.splatter:
      _splatter(canvas, area, s, t);
    case ProceduralStyle.flames:
      _flames(canvas, area, s, t);
    case ProceduralStyle.pitch:
      // Fitted to the page, not the grown area, or a turned pitch would
      // jump bigger; only its ground fills the grown area ([cover]).
      paintPitch(canvas, rect, s.copyWith(scale: givenScale), cover: area);
    case ProceduralStyle.metal:
      _lattice(
          canvas,
          area,
          s,
          detail,
          s.choiceOf(MetalFinish.values, "finish") == MetalFinish.brushed
              ? _metalColours
              : _metalFinishColours);
    case ProceduralStyle.surface:
      _lattice(canvas, area, s, detail, _surfaceColours);
  }
}

/// _drawTurnedFaded draws [pattern] of [spec] turned about [rect]'s middle.
/// A faded foreground or accent is drawn on its own layer, then the fade
/// painted through it (srcIn): generators draw flat colours only.
void _drawTurnedFaded(ui.Canvas canvas, Rect rect, Rect area,
    ProceduralSpec spec, void Function(ui.Canvas, ProceduralSpec) pattern) {
  canvas.save();
  if (spec.rotation != 0) {
    canvas.translate(rect.center.dx, rect.center.dy);
    canvas.rotate(spec.rotation * math.pi / 180);
    canvas.translate(-rect.center.dx, -rect.center.dy);
  }
  var fg = spec.foregroundFade, ac = spec.accentFade;
  if (fg == null && ac == null) {
    pattern(canvas, spec);
  } else {
    const clear = Color(0x00000000);
    Color white(Color c) => Color.fromRGBO(255, 255, 255, c.a);
    void through(ProceduralSpec masked, Color colour, GradientSpec fade) {
      canvas.saveLayer(area, Paint());
      pattern(canvas, masked);
      canvas.drawRect(
          area,
          Paint()
            ..blendMode = BlendMode.srcIn
            ..shader = PaintSpec(colour, gradient: fade).shaderFor(rect));
      canvas.restore();
    }

    if (fg != null) {
      through(spec.copyWith(foreground: white(spec.foreground), accent: clear),
          spec.foreground, fg);
    } else {
      pattern(canvas, spec.copyWith(accent: clear));
    }
    if (ac != null) {
      through(spec.copyWith(accent: white(spec.accent), foreground: clear),
          spec.accent, ac);
    } else {
      pattern(canvas, spec.copyWith(foreground: clear));
    }
  }
  canvas.restore();
}

/// _throughEffects lays what [draw] draws over [rect] through [fx]: straight
/// on when no effect applies; otherwise recorded once and laid through a
/// masking, blurring, fading layer: once, then per glow unit.
void _throughEffects(ui.Canvas canvas, Rect rect, EffectsSpec fx,
    void Function(ui.Canvas canvas) draw) {
  if (fx.opacity >= 1 && !fx.masks && fx.blur <= 0 && fx.glow <= 0) {
    draw(canvas);
    return;
  }
  if (fx.opacity <= 0) return;
  var short = math.min(rect.width, rect.height);
  var recorder = ui.PictureRecorder();
  draw(ui.Canvas(recorder));
  var picture = recorder.endRecording();
  void lay(Paint paint) {
    canvas.saveLayer(rect, paint);
    canvas.drawPicture(picture);
    if (fx.masks) _masks(canvas, rect, fx);
    canvas.restore();
  }

  var soft = fx.blur * short * 0.02;
  lay(Paint()
    ..color = Color.fromRGBO(0, 0, 0, fx.opacity.clamp(0.0, 1.0))
    ..imageFilter =
        soft > 0.05 ? ui.ImageFilter.blur(sigmaX: soft, sigmaY: soft) : null);
  // Glow: the pattern blurred wide and added, a pass per whole unit.
  var spread = math.max(0.5, short * (0.004 + fx.glowSize * 0.04));
  for (var left = fx.glow * fx.opacity; left > 0.001; left -= 1) {
    lay(Paint()
      ..blendMode = BlendMode.plus
      ..color = Color.fromRGBO(0, 0, 0, left.clamp(0.0, 1.0))
      ..imageFilter = ui.ImageFilter.blur(sigmaX: spread, sigmaY: spread));
  }
  picture.dispose();
}

/// _paintBase fills the frame before the generator runs.
void _paintBase(ui.Canvas canvas, Rect rect, ProceduralSpec spec) {
  // Through PaintSpec, so the background gets the app's gradients.
  var shader =
      PaintSpec(spec.background, gradient: spec.gradient).shaderFor(rect);
  canvas.drawRect(
      rect,
      shader == null
          ? (Paint()..color = spec.background)
          : (Paint()..shader = shader));
}

/// _unit is the generator's repeating unit in pixels (a grid cell, a rain
/// glyph): [ProceduralSpec.scale] of the shorter side, at least 2.
double _unit(Rect rect, ProceduralSpec spec) =>
    math.max(2, math.min(rect.width, rect.height) * spec.scale);
