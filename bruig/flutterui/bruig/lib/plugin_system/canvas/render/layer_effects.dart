import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/model/elements/image_effects.dart';
import 'package:bruig/plugin_system/canvas/render/picture_shaders.dart';
import 'package:bruig/plugin_system/canvas/render/raster_cache.dart';
import 'package:flutter/painting.dart';

// layer_effects.dart draws a texture layer (shaders/texture.frag) and a
// layer with its effects (image_effects.dart): a shadow and glow under it, a
// blur through it, an inner shadow over it. Shadows, glows and plain blurs
// are compositor layers with an image filter; motion and zoom blurs and the
// colour fringe draw the picture several times, so the layer is rasterised
// once at the drawn size and kept in [RasterCache].

/// textureNumbers is how many of a texture's settings texture.frag is
/// handed (its uA): a TextureKind is set by no more.
const textureNumbers = 4;

/// paintTexture draws [spec] across [frame], laid on by [blendMode]: dstOut
/// for one taking its marks out of what is under it (Wear).
void paintTexture(ui.Canvas canvas, Rect frame, TextureSpec spec,
    {BlendMode blendMode = BlendMode.srcOver}) {
  var program = textureShader.program;
  if (program == null || frame.isEmpty) return;
  var unit = math.min(frame.width, frame.height) / 1000;
  var a = [for (var p in spec.kind.params) spec.value(p.key)];
  while (a.length < textureNumbers) {
    a.add(0);
  }
  var c = spec.colour, s = spec.second;
  var floats = <double>[
    frame.left, frame.top, frame.width, frame.height, //
    spec.kind.mode.toDouble(),
    // Never a whole number: a hash fed whole numbers repeats itself.
    spec.seed * 1.618 + 0.37,
    unit,
    ...a.take(textureNumbers),
    c.r, c.g, c.b, c.a, //
    s.r, s.g, s.b, s.a,
  ];
  var shader = program.fragmentShader();
  for (var (i, v) in floats.indexed) {
    shader.setFloat(i, v);
  }
  canvas.drawRect(
      frame,
      Paint()
        ..shader = shader
        ..blendMode = blendMode);
  shader.dispose();
}

final List<ui.Image> _loose = [];

/// clearEffectRasters lets go of the effects' unkeyed pictures.
void clearEffectRasters() {
  for (var image in _loose) {
    image.dispose();
  }
  _loose.clear();
}

/// _raster is [content] (covering [room]) as pixels at the size [canvas] is
/// drawn at, within rasterSize's cap. With a [key] it is kept in
/// [RasterCache] against [from]; without, the last few are kept in [_loose].
(ui.Image, Rect) _raster(ui.Canvas canvas, Rect room, ui.Picture content,
    String? key, List<Object?> from) {
  var (w, h) = rasterSize(room.size, deviceScaleOf(canvas));
  var made = key == null
      ? null
      : RasterCache.instance.sized(key, [room.size, ...from], w, h);
  if (made != null) {
    return (
      made,
      Rect.fromLTWH(0, 0, made.width.toDouble(), made.height.toDouble())
    );
  }
  var src = Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
  var recorder = ui.PictureRecorder();
  var raster = ui.Canvas(recorder);
  raster.scale(w / room.width, h / room.height);
  raster.translate(-room.left, -room.top);
  raster.drawPicture(content);
  var picture = recorder.endRecording();
  made = picture.toImageSync(w, h);
  picture.dispose();
  if (key != null) {
    RasterCache.instance.putSized(key, [room.size, ...from], made);
  } else {
    _loose.add(made);
    while (_loose.length > 8) {
      _loose.removeAt(0).dispose();
    }
  }
  return (made, src);
}

/// _towards is the offset [distance] along [angle] degrees, the way a light
/// at that angle throws a shadow: 135 is a light up and to the left.
Offset _towards(double angle, double distance) {
  var t = angle * math.pi / 180;
  return Offset(-math.cos(t) * distance, math.sin(t) * distance);
}

ui.ImageFilter? _chain(List<ui.ImageFilter> filters) {
  if (filters.isEmpty) return null;
  var f = filters.first;
  for (var next in filters.skip(1)) {
    f = ui.ImageFilter.compose(outer: next, inner: f);
  }
  return f;
}

/// _brightnessAsShape is a picture as its brightness: white solid, black gone.
const _brightnessAsShape = ColorFilter.matrix([
  0, 0, 0, 0, 255, //
  0, 0, 0, 0, 255, //
  0, 0, 0, 0, 255, //
  0.2126, 0.7152, 0.0722, 0, 0, //
]);

/// paintWithEffects draws [content] (a layer, covering [room]) with [effects],
/// [unit] canvas units to a thousandth of the frame's shorter side. [key] names
/// what is rasterised, drawn from [from], so it is kept. [lightening] is the
/// blend of a layer that only lightens (screen, add): it shows where it is
/// bright, so its shadow and glow take their shape from its brightness;
/// otherwise a screened light on black would glow as a rectangle.
void paintWithEffects(ui.Canvas canvas, Rect room, double unit,
    List<LayerEffect> effects, ui.Picture content,
    {String? key, List<Object?> from = const [], BlendMode? lightening}) {
  var byBrightness = lightening != null;
  // Each effect sorted by how it is drawn: under the layer, blurring it,
  // as copies of it, or over it. A switch with no default, so a new kind
  // has to say which.
  var behind = <LayerEffect>[], copies = <LayerEffect>[];
  var over = <LayerEffect>[];
  var blur = 0.0;
  for (var f in effects) {
    if (!f.on) continue;
    switch (f.kind) {
      case EffectKind.dropShadow || EffectKind.outerGlow:
        behind.add(f);
      case EffectKind.blur:
        blur += f.value("amount") * unit / 2;
      case EffectKind.motionBlur || EffectKind.zoomBlur || EffectKind.fringe:
        copies.add(f);
      case EffectKind.innerShadow:
        over.add(f);
    }
  }
  var reach = room.inflate(room.shortestSide);

  // Under the layer: its shadow and its glow, its own shape in one colour.
  for (var f in behind) {
    _paintBehind(canvas, reach, unit, f, content, byBrightness: byBrightness);
  }

  // The layer itself, blurred if it is, in a layer of its own so an inner
  // shadow lands on it and not on the shadow under it.
  canvas.saveLayer(
      reach,
      Paint()
        ..blendMode = lightening ?? BlendMode.srcOver
        ..imageFilter = blur > 0.05
            ? ui.ImageFilter.blur(
                sigmaX: blur, sigmaY: blur, tileMode: TileMode.decal)
            : null);
  if (copies.isEmpty) {
    canvas.drawPicture(content);
  } else {
    var (image, src) = _raster(canvas, room, content, key, [effects, ...from]);
    _paintCopies(canvas, room, unit, copies, image, src);
  }
  for (var f in over) {
    _paintInnerShadow(canvas, reach, unit, f, content);
  }
  canvas.restore();
}

/// _paintBehind draws [f], a shadow or a glow, under the layer [content]:
/// the layer's own shape in [f]'s colour, spread, softened and (a shadow)
/// moved, within [reach]. [byBrightness] takes the shape from how bright
/// the layer is rather than from where it is drawn (see paintWithEffects).
void _paintBehind(ui.Canvas canvas, Rect reach, double unit, LayerEffect f,
    ui.Picture content,
    {required bool byBrightness}) {
  var colour = f.colour.withValues(alpha: f.colour.a * f.value("opacity"));
  var spread = f.value("spread") * unit;
  var sigma =
      (f.kind == EffectKind.dropShadow ? f.value("blur") : f.value("size")) *
          unit /
          2;
  canvas.saveLayer(
      reach,
      Paint()
        ..colorFilter = ColorFilter.mode(colour, BlendMode.srcIn)
        ..imageFilter = _chain([
          if (spread > 0.05)
            ui.ImageFilter.dilate(radiusX: spread, radiusY: spread),
          if (sigma > 0.05)
            ui.ImageFilter.blur(
                sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.decal),
        ]));
  if (f.kind == EffectKind.dropShadow) {
    var d = _towards(f.value("angle"), f.value("distance") * unit);
    canvas.translate(d.dx, d.dy);
  }
  if (byBrightness) {
    canvas.saveLayer(reach, Paint()..colorFilter = _brightnessAsShape);
    canvas.drawPicture(content);
    canvas.restore();
  } else {
    canvas.drawPicture(content);
  }
  canvas.restore();
}

/// _paintInnerShadow draws [f], an inner shadow, over the layer [content]
/// just drawn: the colour everywhere, with the layer's own shape (moved and
/// softened) cut out of it, laid on only where the layer is.
void _paintInnerShadow(ui.Canvas canvas, Rect reach, double unit, LayerEffect f,
    ui.Picture content) {
  var colour = f.colour.withValues(alpha: f.colour.a * f.value("opacity"));
  var d = _towards(f.value("angle"), f.value("distance") * unit);
  var sigma = f.value("blur") * unit / 2;
  canvas.saveLayer(reach, Paint()..blendMode = BlendMode.srcATop);
  canvas.drawRect(reach, Paint()..color = colour);
  canvas.saveLayer(
      reach,
      Paint()
        ..blendMode = BlendMode.dstOut
        ..imageFilter = sigma > 0.05
            ? ui.ImageFilter.blur(
                sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.decal)
            : null);
  canvas.translate(d.dx, d.dy);
  canvas.drawPicture(content);
  canvas.restore();
  canvas.restore();
}

/// _paintCopies draws [image] (the layer, rasterised over [room]) as the
/// averaged copies its motion blur, zoom blur and fringe make.
void _paintCopies(ui.Canvas canvas, Rect room, double unit,
    List<LayerEffect> effects, ui.Image image, Rect src) {
  // Every copy of each effect, as where it goes and how it is coloured.
  var copies = <(Rect, ColorFilter?)>[(room, null)];
  // The fringes drawn, for how bright each copy is drawn.
  var fringes = 0;
  for (var f in effects) {
    var next = _copiesOf(f, copies, room, unit);
    // Each effect multiplies the copies: one that would take them past 256
    // is left out, and so is everything after it.
    if (next.length > 256) break;
    copies = next;
    if (f.kind == EffectKind.fringe) fringes++;
  }
  // A fringe's three copies add up to one picture; the blurs' copies are
  // averaged. Plus blending sums them; each blur copy brings its share.
  var share = 1 / (copies.length / math.pow(3, fringes));
  canvas.saveLayer(room.inflate(room.shortestSide), Paint());
  for (var (r, c) in copies) {
    canvas.drawImageRect(
        image,
        src,
        r,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..blendMode = BlendMode.plus
          ..colorFilter = c
          ..color = Color.fromRGBO(0, 0, 0, share.clamp(0.0, 1.0)));
  }
  canvas.restore();
}

/// _copiesOf is [copies] (each where it goes and how it is coloured) made
/// again by [f]: each moved along a motion blur, grown about a zoom blur's
/// middle, or split into a fringe's three colours.
List<(Rect, ColorFilter?)> _copiesOf(
    LayerEffect f, List<(Rect, ColorFilter?)> copies, Rect room, double unit) {
  var next = <(Rect, ColorFilter?)>[];
  switch (f.kind) {
    case EffectKind.motionBlur:
      var d = _towards(f.value("angle") + 180, f.value("distance") * unit);
      var n = (d.distance / (unit * 4)).clamp(6, 32).round();
      for (var (r, c) in copies) {
        for (var i = 0; i < n; i++) {
          var t = n == 1 ? 0.0 : i / (n - 1) - 0.5;
          next.add((r.shift(d * t), c));
        }
      }
    case EffectKind.zoomBlur:
      var amount = f.value("amount");
      var centre = Offset(room.left + room.width * f.value("x"),
          room.top + room.height * f.value("y"));
      var n = (amount * 60).clamp(6, 32).round();
      for (var (r, c) in copies) {
        for (var i = 0; i < n; i++) {
          var k = 1 + amount * i / math.max(1, n - 1);
          next.add((
            Rect.fromLTRB(
                centre.dx + (r.left - centre.dx) * k,
                centre.dy + (r.top - centre.dy) * k,
                centre.dx + (r.right - centre.dx) * k,
                centre.dy + (r.bottom - centre.dy) * k),
            c
          ));
        }
      }
    case EffectKind.fringe:
      var d = _towards(f.value("angle"), f.value("distance") * unit);
      for (var (r, _) in copies) {
        next.add((r.shift(d), _channel(0)));
        next.add((r, _channel(1)));
        next.add((r.shift(-d), _channel(2)));
      }
    // Drawn otherwise, never handed here: see paintWithEffects.
    case EffectKind.dropShadow ||
          EffectKind.outerGlow ||
          EffectKind.innerShadow ||
          EffectKind.blur:
      return copies;
  }
  return next;
}

/// _channel keeps one colour channel of a picture, with all of its alpha:
/// a colour at no alpha is no colour at all once it is premultiplied. Laid
/// back together, the three are the picture again where it is solid; at a
/// soft edge their alphas add, which the plus blend holds at one.
ColorFilter _channel(int which) => ColorFilter.matrix([
      which == 0 ? 1 : 0, 0, 0, 0, 0, //
      0, which == 1 ? 1 : 0, 0, 0, 0, //
      0, 0, which == 2 ? 1 : 0, 0, 0, //
      0, 0, 0, 1, 0, //
    ]);
