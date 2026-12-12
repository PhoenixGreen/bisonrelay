import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/model/elements/image_strokes.dart';
import 'package:flutter/painting.dart';

// brush_painter.dart draws a round brush's dabs (image_strokes.dart) and a
// paint layer's strokes. Every stroke is dabs along the path, sized by pen
// pressure. Paint is the dabs in its colour; a retouching stroke
// (retouch_painter.dart) draws something only where the dabs are, and a
// mask's brush (image_mask_painter.dart) walks its path as paint does.

/// paintDabs lays [points] (in [canvas]'s units) down as dabs, [radius]
/// across at full pressure, in [paint]'s colour, shaped as [tip] says.
/// [tilt] is the pen's lean at each point; [seed] fixes the scatter and the
/// grain, so a stroke drawn again comes out the same.
void paintDabs(ui.Canvas canvas, List<Offset> points, List<double> pressure,
    double radius, double hardness, Paint paint,
    {BrushTip tip = const BrushTip(),
    List<Offset> tilt = const [],
    int seed = 0}) {
  if (points.isEmpty || radius <= 0) return;
  var soft = (1 - hardness).clamp(0.0, 1.0);
  double pressureAt(int i) {
    if (pressure.isEmpty) return 1;
    var p = pressure[math.min(i, pressure.length - 1)];
    return tip.pressureCurve == 1
        ? p
        : math.pow(p.clamp(0.0, 1.0), tip.pressureCurve).toDouble();
  }

  Offset tiltAt(int i) =>
      tilt.isEmpty ? Offset.zero : tilt[math.min(i, tilt.length - 1)];

  // A light touch thins a dab by tip.pressureSize; a lean widens it.
  double sizeAt(double p, Offset t) =>
      radius *
      (1 - tip.pressureSize * (1 - p)) *
      (1 + tip.tiltSize * math.min(1.0, t.distance));

  var n = 0;
  void dab(Offset c, double p, Offset t) {
    n++;
    var r = sizeAt(p, t);
    if (r <= 0.2) return;
    var alpha = 1 - tip.pressureOpacity * (1 - p);
    if (tip.pressureOpacity > 0 && alpha < 1) {
      // About 2/spacing dabs overlap at any spot, so each is weakened until
      // the overlap comes to the asked opacity ("flow").
      var over = (2 / tip.spacing).clamp(1.0, 60.0);
      alpha = 1 - math.pow(1 - alpha, 1 / over).toDouble();
    }
    var at = c;
    if (tip.scatter > 0) {
      var a = _noise(n, 3, seed) * math.pi * 2;
      var d = _noise(n, 4, seed) * tip.scatter * r;
      at = c + Offset(math.cos(a), math.sin(a)) * d;
    }
    var sigma = r * soft * 0.35;
    var dabPaint = Paint()
      ..color = paint.color.withValues(alpha: paint.color.a * alpha)
      ..blendMode = paint.blendMode;
    if (sigma > 0.3) {
      dabPaint.maskFilter = MaskFilter.blur(BlurStyle.normal, sigma);
    }
    var body = math.max(0.5, r - sigma);
    if (tip.grain > 0) {
      _grainDab(canvas, at, body, t, tip, dabPaint, n, seed);
    } else if (tip.roundness >= 0.999) {
      canvas.drawCircle(at, body, dabPaint);
    } else {
      _nibDab(canvas, at, body, t, tip, dabPaint);
    }
  }

  walkDabs(points, pressureAt, tiltAt, (pa, pb, ta, tb) {
    var least = math.min(sizeAt(pa, ta), sizeAt(pb, tb));
    // A flat nib is spaced by its thin side, or it leaves a dotted line.
    var across = least * math.min(1.0, math.max(tip.roundness, 0.15));
    return math.max(0.5, across * tip.spacing);
  }, dab);
}

/// _noise is a number in 0..1 for the n-th dab, the same every time for one
/// [seed].
double _noise(int n, int salt, int seed) {
  var v = math.sin(n * 12.9898 + salt * 78.233 + seed * 0.618) * 43758.5453;
  return v - v.floorToDouble();
}

/// _nibAngle is which way [tip] lies, in radians: across at its angle, or
/// along the pen's lean [t] where it follows the tilt.
double _nibAngle(BrushTip tip, Offset t) => tip.followTilt && t.distance > 0.05
    ? math.atan2(t.dy, t.dx) + math.pi / 2
    : tip.angle * math.pi / 180;

/// _grainDab is the [n]-th dab, [body] across at [at], as specks: covering
/// enough that, with the overlapping dabs, the paper shows through as much
/// as [tip]'s grain says at any size.
void _grainDab(ui.Canvas canvas, Offset at, double body, Offset t, BrushTip tip,
    Paint paint, int n, int seed) {
  var over = (2 / tip.spacing).clamp(1.0, 60.0);
  var paper = tip.grain * 0.8;
  var share = 1 - math.pow(paper, 1 / over).toDouble();
  var area = share * body * body * tip.roundness;
  var specks = (area / 0.36).floor().clamp(1, 40);
  var speck = math.sqrt(area / specks);
  var angle = _nibAngle(tip, t);
  var ca = math.cos(angle), sa = math.sin(angle);
  for (var k = 0; k < specks; k++) {
    var a = _noise(n * 97 + k, 5, seed) * math.pi * 2;
    var d = math.sqrt(_noise(n * 97 + k, 6, seed)) * body;
    var x = math.cos(a) * d, y = math.sin(a) * d * tip.roundness;
    canvas.drawCircle(
        at + Offset(x * ca - y * sa, x * sa + y * ca), speck, paint);
  }
}

/// _nibDab is a dab of a flat nib, [body] across at [at]: an oval at the
/// tip's angle, or along the pen's lean [t].
void _nibDab(ui.Canvas canvas, Offset at, double body, Offset t, BrushTip tip,
    Paint paint) {
  canvas.save();
  canvas.translate(at.dx, at.dy);
  canvas.rotate(_nibAngle(tip, t));
  canvas.drawOval(
      Rect.fromCenter(
          center: Offset.zero,
          width: body * 2,
          height: math.max(1.0, body * 2 * tip.roundness)),
      paint);
  canvas.restore();
}

/// walkDabs is where a round brush puts its dabs along [points]: one on
/// the first, then along each stretch to the next point as many as its
/// [gap] (worked from the pressure and tilt at the stretch's two ends) asks
/// for, the last on the point itself. [dab] is given each place with the
/// pressure and tilt there, between the ends' ([pressureAt], [tiltAt]).
void walkDabs(
    List<Offset> points,
    double Function(int i) pressureAt,
    Offset Function(int i) tiltAt,
    double Function(double pa, double pb, Offset ta, Offset tb) gap,
    void Function(Offset at, double pressure, Offset tilt) dab) {
  dab(points.first, pressureAt(0), tiltAt(0));
  for (var i = 1; i < points.length; i++) {
    var a = points[i - 1], b = points[i];
    var pa = pressureAt(i - 1), pb = pressureAt(i);
    var ta = tiltAt(i - 1), tb = tiltAt(i);
    var steps = ((b - a).distance / gap(pa, pb, ta, tb)).ceil();
    for (var s = 1; s <= steps; s++) {
      var t = s / steps;
      dab(Offset.lerp(a, b, t)!, pa + (pb - pa) * t, Offset.lerp(ta, tb, t)!);
    }
  }
}

/// strokeBounds is the area a stroke can touch, in its points' units.
Rect strokeBounds(List<Offset> points, double radius) {
  var box = Rect.fromCircle(center: points.first, radius: radius);
  for (var p in points) {
    box = box.expandToInclude(Rect.fromCircle(center: p, radius: radius));
  }
  return box.inflate(radius * 0.5);
}

void _paintStroke(ui.Canvas canvas, StrokeMark s, Size size) {
  if (s.points.isEmpty) return;
  var short = math.min(size.width, size.height);
  var points = [
    for (var p in s.points) Offset(p.dx * size.width, p.dy * size.height)
  ];
  var radius = s.radius * short;
  var reach = strokeReach(s, short);
  // A layer per stroke, so its dabs build up to its strength and no further.
  canvas.saveLayer(
      strokeBounds(points, reach),
      Paint()
        ..color = Color.fromRGBO(0, 0, 0, s.strength)
        ..blendMode =
            s.kind == StrokeKind.erase ? BlendMode.dstOut : BlendMode.srcOver);
  paintDabs(
      canvas,
      points,
      s.pressure,
      radius,
      s.hardness,
      Paint()
        ..color =
            s.kind == StrokeKind.erase ? const Color(0xFFFFFFFF) : s.colour,
      tip: s.tip,
      tilt: s.tilt,
      seed: (s.points.first.dx * 100003 + s.points.first.dy * 7919).round());
  canvas.restore();
}

/// _Painted is a paint layer's strokes as last drawn: all but the last
/// flattened into a picture, so the stroke being drawn costs only its dabs.
class _Painted {
  final List<StrokeMark> settled;
  final Size size;
  final ui.Picture picture;
  final ui.Image? raster;
  _Painted(this.settled, this.size, this.picture, this.raster);
}

final Map<String, _Painted> _painted = {};

/// clearPaintLayers lets go of every paint layer kept.
void clearPaintLayers() {
  for (var p in _painted.values) {
    p.picture.dispose();
    p.raster?.dispose();
  }
  _painted.clear();
}

/// _side is how big a paint layer is flattened at, on its longer side.
const double _side = 2048;

/// paintPaintLayer draws [strokes] (a paint layer's, in fractions of the
/// frame) across [frame]. [key] names the layer, so it can be kept.
void paintPaintLayer(
    ui.Canvas canvas, Rect frame, List<StrokeMark> strokes, String key) {
  // Retouching on a paint layer is drawn from what is under it -- see
  // paintRetouchUnder -- not laid down as colour.
  if (strokes.any((s) => s.kind.retouches)) {
    strokes = [
      for (var s in strokes)
        if (!s.kind.retouches) s
    ];
  }
  if (strokes.isEmpty || frame.isEmpty) return;
  var aspect = frame.width / frame.height;
  var size = aspect >= 1
      ? Size(_side, (_side / aspect).roundToDouble())
      : Size((_side * aspect).roundToDouble(), _side);
  var settled = strokes.sublist(0, strokes.length - 1);
  var kept = _painted[key];
  var reusable = kept != null &&
      kept.size == size &&
      kept.settled.length <= settled.length &&
      _samePrefix(kept.settled, settled);
  if (!reusable || kept.settled.length != settled.length) {
    var recorder = ui.PictureRecorder();
    var c = ui.Canvas(recorder);
    var from = 0;
    if (reusable) {
      c.drawPicture(kept.picture);
      from = kept.settled.length;
    }
    for (var s in settled.sublist(from)) {
      _paintStroke(c, s, size);
    }
    var picture = recorder.endRecording();
    ui.Image? raster;
    // Every 24 strokes the picture is flattened into pixels.
    if (settled.length % 24 == 0 && settled.isNotEmpty) {
      raster = picture.toImageSync(size.width.round(), size.height.round());
      var flat = ui.PictureRecorder();
      // Medium filtering, or the 2048-pixel copy is jagged when shrunk.
      ui.Canvas(flat).drawImage(
          raster, Offset.zero, Paint()..filterQuality = FilterQuality.medium);
      picture = flat.endRecording();
    }
    var was = _painted[key];
    kept = _Painted(List.of(settled), size, picture, raster);
    _painted[key] = kept;
    // Disposed now, not at GC: the new picture holds what it needs.
    was?.picture.dispose();
    was?.raster?.dispose();
    while (_painted.length > 24) {
      var gone = _painted.remove(_painted.keys.first);
      gone?.picture.dispose();
      gone?.raster?.dispose();
    }
  }
  canvas.save();
  canvas.clipRect(frame);
  canvas.translate(frame.left, frame.top);
  canvas.scale(frame.width / size.width, frame.height / size.height);
  // Its own layer, so an eraser removes paint, not what is under it.
  canvas.saveLayer(Offset.zero & size, Paint());
  canvas.drawPicture(kept.picture);
  _paintStroke(canvas, strokes.last, size);
  canvas.restore();
  canvas.restore();
}

bool _samePrefix(List<StrokeMark> a, List<StrokeMark> b) {
  if (a.length > b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!identical(a[i], b[i])) return false;
  }
  return true;
}
