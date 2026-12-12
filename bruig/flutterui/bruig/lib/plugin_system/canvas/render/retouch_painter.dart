import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/model/elements/image_strokes.dart';
import 'package:bruig/plugin_system/canvas/render/brush_painter.dart';
import 'package:bruig/plugin_system/canvas/render/picture_shaders.dart';
import 'package:bruig/plugin_system/canvas/render/raster_cache.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

// retouch_painter.dart draws retouching (image_strokes.dart): strokes that
// draw something made of the picture under them (moved, healed, lightened,
// smudged, sharpened, blurred) and keep it only where the brush's dabs went
// (brush_painter.dart). On a picture they work in its own pixels; on a
// paint layer, on everything under the layer as one picture. Strokes
// already made are worked once and kept as pixels, so only the newest is
// drawn again each frame.

/// _alphaToOne makes every pixel opaque, keeping its colour: a blur of the
/// picture with a hole cut in it becomes the colour round the hole.
const _alphaToOne = ColorFilter.matrix([
  1, 0, 0, 0, 0, //
  0, 1, 0, 0, 0, //
  0, 0, 1, 0, 0, //
  0, 0, 0, 0, 255, //
]);

/// _healFill draws [r]'s fill: what is round the spot, blurred across it,
/// with the spot cut out first so none of it is averaged in. In passes,
/// widest first: one brush-wide blur cannot reach the middle of a wider
/// stroke, and each narrower pass covers only as far as it reached.
void _healFill(ui.Canvas canvas, _Retouching r) {
  var stroke = strokeBounds(r.points, r.radius * 1.1);
  var widest = math.max(stroke.width, stroke.height);
  var sigmas = <double>[];
  for (var sigma = math.max(1.0, r.radius * 0.9);; sigma *= 2) {
    sigmas.add(sigma);
    if (sigma >= widest || sigmas.length >= 8) break;
  }
  canvas.saveLayer(r.reach, Paint()..colorFilter = _alphaToOne);
  for (var sigma in sigmas.reversed) {
    // Room for the blur to reach in from outside the stroke.
    var room = r.reach.inflate(sigma * 3);
    canvas.saveLayer(
        room,
        Paint()
          ..imageFilter = ui.ImageFilter.blur(
              sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.decal));
    canvas.drawImage(r.image, Offset.zero, r.picturePaint);
    // The spot cut out, so none of it is averaged in.
    canvas.saveLayer(room, Paint()..blendMode = BlendMode.dstOut);
    paintDabs(canvas, r.points, r.s.pressure, r.radius * 1.1, 1,
        Paint()..color = const Color(0xFFFFFFFF));
    canvas.restore();
    canvas.restore();
  }
  canvas.restore();
}

/// healSource is where a heal stroke started at [f] (a fraction of a picture
/// of [size]) takes its texture from, as a distance: a couple of brush
/// widths to the side, towards the middle so it stays inside the picture.
Offset healSource(Offset f, double radius, Size size) {
  var short = math.min(size.width, size.height);
  var reach = 2.4 * radius * short;
  var sideways = f.dx > 0.5 ? -1.0 : 1.0;
  return Offset(sideways * reach / size.width, 0);
}

/// _blurred is [image] blurred by [sigma] of its own pixels, made once and
/// kept: what sharpening pushes the picture away from. Only the [_blursKept]
/// most recently used are kept: each is a whole picture of pixels.
final _blurs = <(ui.Image, double), ui.Image>{};
const int _blursKept = 4;
ui.Image _blurred(ui.Image image, double sigma) {
  var kept = _blurs;
  var made = kept.remove((image, sigma));
  if (made != null) return kept[(image, sigma)] = made;
  var recorder = ui.PictureRecorder();
  var c = ui.Canvas(recorder);
  c.saveLayer(
      null,
      Paint()
        ..imageFilter = ui.ImageFilter.blur(
            sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.clamp));
  c.drawImage(image, Offset.zero, Paint());
  c.restore();
  var picture = recorder.endRecording();
  made = picture.toImageSync(image.width, image.height);
  picture.dispose();
  kept[(image, sigma)] = made;
  while (kept.length > _blursKept) {
    kept.remove(kept.keys.first)!.dispose();
  }
  return made;
}

/// clearBrushBlurs lets go of the blurs kept for sharpening: each is a
/// whole picture's pixels, keyed by a picture the store may since have let
/// go of.
void clearBrushBlurs() {
  for (var blur in _blurs.values) {
    blur.dispose();
  }
  _blurs.clear();
}

/// blursKeptForTest is how many whole-picture blurs are kept.
@visibleForTesting
int get blursKeptForTest => _blurs.length;

/// _alongPath is [points] walked at [spacing], each with its pressure.
List<(Offset, double)> _alongPath(
    List<Offset> points, List<double> pressure, double spacing) {
  double at(int i) =>
      pressure.isEmpty ? 1 : pressure[math.min(i, pressure.length - 1)];
  var out = <(Offset, double)>[(points.first, at(0))];
  for (var i = 1; i < points.length; i++) {
    var a = points[i - 1], b = points[i];
    var steps = math.max(1, ((b - a).distance / spacing).ceil());
    for (var s = 1; s <= steps; s++) {
      var t = s / steps;
      out.add((Offset.lerp(a, b, t)!, at(i - 1) + (at(i) - at(i - 1)) * t));
    }
  }
  return out;
}

/// _paintSmudge drags the picture along [stroke] like a finger through wet paint:
/// each dab is a weighted average of the picture further back along the
/// stroke. Higher strength carries colour further.
void _paintSmudge(ui.Canvas canvas, _Retouching stroke) {
  var (s, points, radius) = (stroke.s, stroke.points, stroke.radius);
  var (image, picturePaint) = (stroke.image, stroke.picturePaint);
  // A dab every quarter brush, at most 150: each is its own layer.
  var length = 0.0;
  for (var i = 1; i < points.length; i++) {
    length += (points[i] - points[i - 1]).distance;
  }
  var spacing = math.max(math.max(0.5, radius * 0.25), length / 150);
  var dabs = _alongPath(points, s.pressure, spacing);
  // Each step back is most of a brush; how much each counts falls away by
  // [keep], more slowly the stronger the smudge.
  var step = math.max(1, (radius * 0.8 / spacing).round());
  var keep = 0.55 + 0.4 * s.strength;
  const copies = 16;
  var soft = (1 - s.hardness).clamp(0.0, 1.0);
  for (var (i, (at, p)) in dabs.indexed) {
    var r = radius * (0.25 + 0.75 * p);
    var dab = Rect.fromCircle(center: at, radius: r);
    var weights = <(Offset, double)>[];
    var total = 0.0;
    var w = 1.0;
    for (var k = 1; k <= copies; k++) {
      var j = i - k * step;
      var from = dabs[math.max(0, j)].$1;
      weights.add((at - from, w));
      total += w;
      w *= keep;
      if (j <= 0) break;
    }
    canvas.saveLayer(dab, Paint());
    canvas.clipRect(dab);
    for (var (shift, weight) in weights) {
      canvas.save();
      canvas.translate(shift.dx, shift.dy);
      // Summed, the copies are their weighted average.
      canvas.drawImage(
          image,
          Offset.zero,
          Paint()
            ..filterQuality = FilterQuality.medium
            ..colorFilter = picturePaint.colorFilter
            ..blendMode = BlendMode.plus
            ..color = Color.fromRGBO(0, 0, 0, weight / total));
      canvas.restore();
    }
    var sigma = r * soft * 0.35;
    var mask = Paint()
      ..color = const Color(0xFFFFFFFF)
      ..blendMode = BlendMode.dstIn;
    if (sigma > 0.3) mask.maskFilter = MaskFilter.blur(BlurStyle.normal, sigma);
    canvas.drawCircle(at, math.max(0.5, r - sigma), mask);
    canvas.restore();
  }
}

/// paintRetouchUnder draws the retouching among [strokes] (in fractions of
/// the frame) worked on [below], everything under their layer, into [frame].
/// [below] is rasterised and cached as [key] while [from] is unchanged.
void paintRetouchUnder(
    ui.Canvas canvas, Rect frame, ui.Picture below, List<StrokeMark> strokes,
    {String? key, List<Object?> from = const []}) {
  var marks = [
    for (var s in strokes)
      if (s.kind.retouches) s
  ];
  if (marks.isEmpty || frame.isEmpty) return;
  var (w, h) = rasterSize(frame.size, deviceScaleOf(canvas));
  var made = key == null
      ? null
      : RasterCache.instance.sized(key, [frame.size, ...from], w, h);
  var kept = made != null;
  if (made == null) {
    var recorder = ui.PictureRecorder();
    var raster = ui.Canvas(recorder);
    raster.scale(w / frame.width, h / frame.height);
    raster.translate(-frame.left, -frame.top);
    raster.drawPicture(below);
    var picture = recorder.endRecording();
    made = picture.toImageSync(w, h);
    picture.dispose();
    if (key != null) {
      RasterCache.instance.putSized(key, [frame.size, ...from], made);
      kept = true;
    }
  }
  var size = Size(made.width.toDouble(), made.height.toDouble());
  canvas.save();
  canvas.clipRect(frame);
  canvas.translate(frame.left, frame.top);
  canvas.scale(frame.width / size.width, frame.height / size.height);
  paintRetouchKept(canvas, made, size, marks, null);
  canvas.restore();
  if (!kept) made.dispose();
}

/// paintRetouchKept is _paintRetouch with every stroke but the last kept as
/// pixels, worked once and cached (they change only on undo), so only the
/// last is drawn again each frame. See retouchedPicture.
void paintRetouchKept(ui.Canvas canvas, ui.Image image, Size size,
    List<StrokeMark> marks, ColorFilter? colour) {
  var strokes = [
    for (var s in marks)
      if (s.points.isNotEmpty && s.kind.retouches) s
  ];
  if (strokes.length < 2 || size.isEmpty) {
    _paintRetouch(canvas, image, size, strokes, colour);
    return;
  }
  var settled = strokes.sublist(0, strokes.length - 1);
  // Keyed by the picture and its first stroke, which stay put as strokes add.
  var key = "retouch|${identityHashCode(image)}|"
      "${identityHashCode(settled.first)}";
  var from = <Object?>[image, size, ...settled];
  // [size] is the picture's own pixels: never more than one a pixel.
  var (w, h) = rasterSize(size, 1);
  var kept = RasterCache.instance.sized(key, from, w, h);
  if (kept == null) {
    // Most likely a stroke was just added: work only it onto the cached result.
    var before = RasterCache.instance.sized(
        key, [image, size, ...settled.sublist(0, settled.length - 1)], w, h);
    kept = before != null && before.width == w && before.height == h
        ? retouchedPicture(before, [settled.last])
        : retouchedPicture(image, settled, width: w, height: h);
    RasterCache.instance.putSized(key, from, kept);
  }
  // Only what the kept strokes changed; the rest stays at full sharpness.
  var touched = Path();
  for (var s in settled) {
    touched.addRect(_reachOf(s, size));
  }
  canvas.save();
  canvas.clipPath(touched);
  canvas.drawImageRect(
      kept,
      Rect.fromLTWH(0, 0, kept.width.toDouble(), kept.height.toDouble()),
      Offset.zero & size,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = colour);
  canvas.restore();
  // The last stroke works on the cached result, unless it is nowhere near
  // the others, when the sharper original will do.
  var last = strokes.last;
  var near = settled.any(
      (s) => _reachOf(s, size).overlaps(_reachOf(last, size, sampling: true)));
  if (!near) {
    _paintRetouch(canvas, image, size, [last], colour);
    return;
  }
  canvas.save();
  canvas.scale(size.width / kept.width, size.height / kept.height);
  _paintRetouch(canvas, kept,
      Size(kept.width.toDouble(), kept.height.toDouble()), [last], colour);
  canvas.restore();
}

/// _reachOf is the part of a picture of [size] that [s] changes -- or, with
/// [sampling], the part it reads from: where it clones or heals from too.
Rect _reachOf(StrokeMark s, Size size, {bool sampling = false}) {
  var short = math.min(size.width, size.height);
  var radius = s.radius * short;
  var points = [
    for (var p in s.points) Offset(p.dx * size.width, p.dy * size.height)
  ];
  var bounds = strokeBounds(points, radius);
  if (!sampling) return bounds;
  // A blur or heal reads round the spot as far as its widest blur reaches.
  var reach = bounds.inflate(math.max(bounds.width, bounds.height) * 3);
  // A clone or a heal reads the patch its source puts it beside, too.
  if (s.source != Offset.zero &&
      (s.kind == StrokeKind.clone || s.kind == StrokeKind.heal)) {
    reach = reach.expandToInclude(bounds
        .shift(Offset(s.source.dx * size.width, s.source.dy * size.height))
        .inflate(radius * 2));
  }
  return reach;
}

/// retouchedPicture is [image] with [strokes] worked on it in turn, each on
/// the result of the ones before (so a healed spot stays healed). [width] by
/// [height] pixels, or [image]'s own size. Strokes that read nothing an
/// earlier one in their run changed share one pass. Public for tests.
ui.Image retouchedPicture(ui.Image image, List<StrokeMark> strokes,
    {int? width, int? height}) {
  var w = width ?? image.width, h = height ?? image.height;
  var size = Size(w.toDouble(), h.toDouble());
  var current = image;
  var start = 0;
  while (start < strokes.length) {
    var end = start + 1;
    while (end < strokes.length) {
      var reads = _reachOf(strokes[end], size, sampling: true);
      if (strokes
          .sublist(start, end)
          .any((s) => _reachOf(s, size).overlaps(reads))) {
        break;
      }
      end++;
    }
    var recorder = ui.PictureRecorder();
    var c = ui.Canvas(recorder);
    var drawn = current;
    if (drawn.width != w || drawn.height != h) {
      // The picture first, at the size the strokes are worked at.
      var r = ui.PictureRecorder();
      ui.Canvas(r).drawImageRect(
          drawn,
          Rect.fromLTWH(0, 0, drawn.width.toDouble(), drawn.height.toDouble()),
          Offset.zero & size,
          Paint()..filterQuality = FilterQuality.medium);
      var p = r.endRecording();
      drawn = p.toImageSync(w, h);
      p.dispose();
      if (!identical(current, image)) current.dispose();
      current = drawn;
    }
    c.drawImage(drawn, Offset.zero, Paint());
    _paintRetouch(c, drawn, size, strokes.sublist(start, end), null);
    var picture = recorder.endRecording();
    var next = picture.toImageSync(w, h);
    picture.dispose();
    if (!identical(current, image)) current.dispose();
    current = next;
    start = end;
  }
  return current;
}

/// _paintRetouch draws [marks] (retouching, in fractions of the picture) over
/// [image] already drawn at its pixel size [size]. [colour] is the filter
/// the picture was drawn with, so what is cloned or blurred matches it.
void _paintRetouch(ui.Canvas canvas, ui.Image image, Size size,
    List<StrokeMark> marks, ColorFilter? colour) {
  var picturePaint = Paint()
    ..filterQuality = FilterQuality.medium
    ..colorFilter = colour;
  for (var s in marks) {
    if (s.points.isEmpty || !s.kind.retouches) continue;
    var r = _Retouching(s, image, size, picturePaint);
    canvas.saveLayer(
        r.bounds, Paint()..color = Color.fromRGBO(0, 0, 0, s.strength));
    // What the stroke puts down over its whole reach...
    switch (s.kind) {
      case StrokeKind.clone:
        _cloneFill(canvas, r);
      case StrokeKind.heal:
        _healStroke(canvas, r);
      case StrokeKind.dodge || StrokeKind.burn:
        _dodgeOrBurnFill(canvas, r);
      case StrokeKind.sharpen:
        _sharpenFill(canvas, r);
      case StrokeKind.blur:
        _blurFill(canvas, r);
      case StrokeKind.smudge:
        _paintSmudge(canvas, r);
      // Not retouching: left out above.
      case StrokeKind.paint || StrokeKind.erase:
        break;
    }
    // ...kept only where the brush went; a smudge's dabs are cut already.
    if (s.kind != StrokeKind.smudge) {
      canvas.saveLayer(r.bounds, Paint()..blendMode = BlendMode.dstIn);
      paintDabs(canvas, r.points, s.pressure, r.radius, s.hardness,
          Paint()..color = const Color(0xFFFFFFFF));
      canvas.restore();
    }
    canvas.restore();
  }
}

/// _Retouching is one retouching stroke [s] on [image], a picture of
/// [size] pixels: its points and radius in those pixels, where its dabs go
/// ([bounds]), and how far round them its fill is drawn ([reach]).
/// [picturePaint] draws the picture as it was drawn under the stroke.
class _Retouching {
  final StrokeMark s;
  final ui.Image image;
  final Size size;
  final Paint picturePaint;
  final List<Offset> points;
  final double radius;
  final Rect bounds;
  final Rect reach;

  factory _Retouching(
      StrokeMark s, ui.Image image, Size size, Paint picturePaint) {
    var points = [
      for (var p in s.points) Offset(p.dx * size.width, p.dy * size.height)
    ];
    var radius = s.radius * math.min(size.width, size.height);
    var bounds = strokeBounds(points, radius);
    return _Retouching._(s, image, size, picturePaint, points, radius, bounds,
        bounds.inflate(radius * 3));
  }

  _Retouching._(this.s, this.image, this.size, this.picturePaint, this.points,
      this.radius, this.bounds, this.reach);

  /// colour is the filter the picture was drawn with.
  ColorFilter? get colour => picturePaint.colorFilter;

  /// source is where a clone or a heal takes from, as a distance in pixels.
  Offset get source =>
      Offset(s.source.dx * size.width, s.source.dy * size.height);
}

/// _cloneFill is the picture moved over from [r]'s source.
void _cloneFill(ui.Canvas canvas, _Retouching r) {
  canvas.save();
  canvas.translate(-r.source.dx, -r.source.dy);
  canvas.drawImage(r.image, Offset.zero, r.picturePaint);
  canvas.restore();
}

/// _healStroke is a heal's fill (the spot's light and colour, see
/// _healFill) with its source patch's fine detail laid on it, without the
/// patch's colour (heal.frag). With no source, or no shader yet, the fill
/// alone.
void _healStroke(ui.Canvas canvas, _Retouching r) {
  var program = healShader.program;
  if (r.s.source == Offset.zero || program == null) {
    _healFill(canvas, r);
    return;
  }
  // The fill as its own pixels.
  var area = r.reach.intersect(Offset.zero & r.size);
  if (area.isEmpty) return;
  var fw = math.max(1, area.width.ceil()), fh = math.max(1, area.height.ceil());
  var recorder = ui.PictureRecorder();
  var fc = ui.Canvas(recorder);
  fc.translate(-area.left, -area.top);
  _healFill(fc, r);
  var drawn = recorder.endRecording();
  var fill = drawn.toImageSync(fw, fh);
  drawn.dispose();
  var shader = program.fragmentShader()
    ..setFloat(0, r.size.width)
    ..setFloat(1, r.size.height)
    ..setFloat(2, r.source.dx)
    ..setFloat(3, r.source.dy)
    ..setFloat(4, area.left)
    ..setFloat(5, area.top)
    ..setFloat(6, fw.toDouble())
    ..setFloat(7, fh.toDouble())
    ..setImageSampler(0, r.image)
    ..setImageSampler(1, _blurred(r.image, math.max(1.2, r.radius * 0.45)))
    ..setImageSampler(2, fill);
  canvas.drawRect(
      area,
      Paint()
        ..shader = shader
        ..colorFilter = r.colour);
  shader.dispose();
  fill.dispose();
}

/// _dodgeOrBurnFill is the picture lightened (dodge) or darkened (burn).
void _dodgeOrBurnFill(ui.Canvas canvas, _Retouching r) {
  var dodge = r.s.kind == StrokeKind.dodge;
  var k = dodge ? 1 + 0.8 : 1 - 0.6;
  var lift = dodge ? 12.0 : 0.0;
  canvas.saveLayer(
      r.reach,
      Paint()
        ..colorFilter = ColorFilter.matrix([
          k, 0, 0, 0, lift, //
          0, k, 0, 0, lift, //
          0, 0, k, 0, lift, //
          0, 0, 0, 1, 0, //
        ]));
  canvas.drawImage(r.image, Offset.zero, r.picturePaint);
  canvas.restore();
}

/// _sharpenFill is the picture through an unsharp mask of about a pixel
/// (detail, not halos), up to 2.5 times as strong; nothing until the
/// shader has loaded.
void _sharpenFill(ui.Canvas canvas, _Retouching r) {
  var program = sharpenShader.program;
  if (program == null) return;
  var sigma = math.max(1.2, math.min(r.size.width, r.size.height) / 350);
  var shader = program.fragmentShader()
    ..setFloat(0, r.size.width)
    ..setFloat(1, r.size.height)
    ..setFloat(2, 1 + 1.5 * r.s.strength)
    ..setImageSampler(0, r.image)
    ..setImageSampler(1, _blurred(r.image, sigma));
  canvas.drawRect(
      r.reach,
      Paint()
        ..shader = shader
        ..colorFilter = r.colour);
  shader.dispose();
}

/// _blurFill is the picture blurred by half the brush.
void _blurFill(ui.Canvas canvas, _Retouching r) {
  canvas.saveLayer(
      r.reach,
      Paint()
        ..imageFilter = ui.ImageFilter.blur(
            sigmaX: r.radius * 0.5,
            sigmaY: r.radius * 0.5,
            tileMode: TileMode.decal));
  canvas.drawImage(r.image, Offset.zero, r.picturePaint);
  canvas.restore();
}
