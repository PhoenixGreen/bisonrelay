import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/components/paint_spec.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_geometry.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_adjustment.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_effects.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_layers.dart';
import 'package:bruig/plugin_system/canvas/model/elements/layer_space.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_mask.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_strokes.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_element.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/adjust_painter.dart';
import 'package:bruig/plugin_system/canvas/render/brush_painter.dart';
import 'package:bruig/plugin_system/canvas/render/image_silhouette.dart';
import 'package:bruig/plugin_system/canvas/imaging/background_removal.dart';
import 'package:bruig/plugin_system/canvas/render/layer_effects.dart';
import 'package:bruig/plugin_system/canvas/render/render_caches.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/render/text_flow.dart';
import 'package:bruig/plugin_system/canvas/render/text_wrap.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/stage_hit_test.dart';

import 'support/kept_pictures.dart';

// canvas_image_pictures_test.dart keeps what the renderer draws of a picture,
// to the byte, in each of nearly seventy states, all on an oblong picture: a
// layer of each kind alone and all of them stacked; the picture cut to each
// frame shape, with layers clipped and not; padded, framed and padded,
// warped (alone and under an adjustment), slanted, turned, its layers
// flipped; masked by a found subject and by marks; its background taken out
// by each way there is, each with brush strokes; each effect a layer can
// have; each family of adjustment; an outline in each style; an overlay in
// several blends; and moved by a clip and turned by keys at once. Beside
// each picture it keeps the numbers the stage, the model and the wrap ask
// of the same picture: where it is drawn (visualBoundsOf), which points of a
// grid the stage's press counts as on it and which of those take a layer
// over the base, the corners of the base and each placed picture as the
// layer space lays them on the page, the box round its content and the
// frame grown to it, and the lines words beside it are set in.
//
// Each state is drawn as an export draws it (paintCanvasDocument) with the
// shaders an export waits for loaded, from pictures made here: a photograph
// with a flat background, a disc, a square and a white patch; a checked
// picture for a placed layer; and a grey subject. A background taken out is
// worked out as the picture store works it out (applyRemoval), and
// the ink words go round is read from the result (silhouetteOf).
//
// To use it, set IMAGE_PICTURES to a folder and run this file on the code
// as it is: each state's picture (<state>.rgba and .png) and numbers
// (<state>.txt) are written there. Run it again to see that every one is
// stable from run to run. Then make the change and run it after each step:
// a state whose picture differs fails, saying how many pixels changed and
// where, and leaves the new picture beside the kept one as <state>.new.png;
// numbers that differ fail with both. Without IMAGE_PICTURES each state is
// still drawn and measured, and nothing is kept, so the test is harmless in
// the whole suite.
//
// Every frame shape, way of taking a background out, effect and outline
// style is taken from its enum's values, so a new one gets its state
// without anyone remembering to add it.

const _orange = Color(0xFFFFA726);
const _blue = Color(0xFF3D7EFF);
const _red = Color(0xFFE53935);
const _purple = Color(0xFF8E24AA);
const _green = Color(0xFF28B43C);

/// The page, and where the picture sits on it: twice as wide as tall.
const _pageW = 260, _pageH = 200;
const _box = Rect.fromLTWH(50, 50, 160, 80);

const _photo = "photo", _checks = "checks", _subject = "subject";

/// _State is one thing kept: a page drawn on [frame].
typedef _State = ({String name, CanvasDocument doc, int frame});

_State _state(String name, ImageElement e, {int frame = 0}) =>
    (name: name, doc: _page([e]), frame: frame);

/// _page is the page holding [elements] over a grey ground, so what a
/// picture leaves clear shows.
CanvasDocument _page(List<CanvasElement> elements) => CanvasDocument(
    size: const CanvasSize(
        width: _pageW, ratio: CanvasRatio.custom, customRatio: _pageW / _pageH),
    elements: [
      const ShapeElement(
          ElementBase(
              id: "page", x: 0, y: 0, width: 260, height: 200, locked: true),
          fill: Color(0xFF8A8F99)),
      ...elements,
    ],
    frames: 48);

ElementBase get _base => ElementBase(
    id: "i", x: _box.left, y: _box.top, width: _box.width, height: _box.height);

/// _picture is the photograph on [_box], with whatever [layers] are over it.
ImageElement _picture({ElementBase? base, List<ImageLayer>? layers}) =>
    ImageElement(base ?? _base, assetId: _photo, layers: layers ?? const []);

/// _keyed is [base] keyed from rest on frame 0 to [to] on frame 24.
ElementBase _keyed(ElementBase base, Keyframe to) => base.copyWith(
    track: ElementTrack([const Keyframe(frame: 0), to.copyWith(frame: 24)]));

/// _clipped is [base] carried 60 across and 30 down in two seconds by a
/// clip.
ElementBase _clipped(ElementBase base) => base.copyWith(
        motion: const ElementMotion(clips: [
      MotionClip(id: "go", kind: MotionKind.action, length: 2, keys: {
        MotionProp.x: [
          MotionKey(0, MotionNumber(0)),
          MotionKey(2, MotionNumber(60))
        ],
        MotionProp.y: [
          MotionKey(0, MotionNumber(0)),
          MotionKey(2, MotionNumber(30))
        ],
      }),
    ], placed: [
      ClipPlacement(id: "p", clip: "go", length: 2)
    ]));

// ---- Layers ---------------------------------------------------------------

/// _placed is a checked picture, part of it past the frame's right.
ImageLayer get _placed => ImageLayer(
    id: "placed",
    kind: LayerKind.picture,
    look: const PictureLook(
        place: Rect.fromLTWH(620, 150, 480, 600),
        assetId: _checks,
        fit: ImageFit.stretch));

const _fill = ImageLayer.holding(
    FillContent(
        PaintSpec(_orange, gradient: GradientSpec(to: _blue, angle: 90))),
    id: "fill",
    opacity: 0.6);

const _invert = ImageLayer.holding(
    AdjustmentContent(ImageAdjustment(kind: AdjustKind.invert),
        mask: ImageMask(marks: [
          MaskMark(
              kind: MaskMarkKind.fade,
              points: [Offset(0.2, 0.5), Offset(0.8, 0.5)])
        ])),
    id: "invert");

const _halftone = ImageLayer.holding(
    TextureContent(
        TextureSpec(kind: TextureKind.halftone, values: {"cell": 12})),
    id: "halftone",
    blend: LayerBlend.multiply);

/// _paint is a stroke of red from inside the frame out past its right.
const _paint = ImageLayer.holding(
    PaintContent([
      StrokeMark(
          kind: StrokeKind.paint,
          points: [Offset(0.3, 0.2), Offset(0.7, 0.6), Offset(1.08, 0.5)],
          radius: 0.06,
          hardness: 0.9,
          colour: _red),
    ]),
    id: "paint");

List<_State> _layerStates() => [
      _state("layer-base-alone", _picture()),
      _state(
          "layer-base-moved",
          _picture(layers: [
            ImageLayer.base
                .copyWith(basePlace: const Rect.fromLTWH(100, 150, 700, 700))
          ])),
      _state("layer-picture", _picture(layers: [ImageLayer.base, _placed])),
      _state("layer-fill", _picture(layers: [ImageLayer.base, _fill])),
      _state("layer-adjustment", _picture(layers: [ImageLayer.base, _invert])),
      _state("layer-texture", _picture(layers: [ImageLayer.base, _halftone])),
      _state("layer-paint", _picture(layers: [ImageLayer.base, _paint])),
      _state(
          "layer-stacked",
          _picture(layers: [
            _fill.copyWith(id: "under", opacity: 1),
            ImageLayer.base,
            _placed,
            _halftone,
            _paint,
            _invert,
            _fill,
          ])),
      _state(
          "layer-stacked-clipped",
          _picture(layers: [
            ImageLayer.base,
            _placed,
            _fill.copyWith(clip: true),
            _paint,
          ]).copyWith(clip: true)),
    ];

// ---- Frames, padding, warp, slant, turn, flips ------------------------------

ImageWarp get _bent {
  var warp = ImageWarp.even(4, 4);
  return warp.withPoints([
    for (var (i, p) in warp.points.indexed)
      switch (i) {
        6 => p + const Offset(0.12, 0.08),
        12 => p + const Offset(-0.1, 0.1),
        18 => p + const Offset(0.05, -0.15),
        _ => p,
      }
  ]);
}

const _padded = BoxSpec(
    padding: 12,
    fill: Color(0xFFDDE6F0),
    borderWidth: 3,
    borderColor: Color(0xFF111111));

List<_State> _frameStates() => [
      for (var kind in ShapeKind.values)
        _state("frame-${kind.name}", _picture().copyWith(frame: kind)),
      _state(
          "frame-circle-layered-clipped",
          _picture(layers: [ImageLayer.base, _placed, _paint])
              .copyWith(frame: ShapeKind.circle, clip: true)),
      _state(
          "frame-circle-layered-unclipped",
          _picture(layers: [ImageLayer.base, _placed, _paint])
              .copyWith(frame: ShapeKind.circle, clip: false)),
      _state("padded", _picture().copyWith(box: _padded)),
      _state("padded-layered",
          _picture(layers: [ImageLayer.base, _placed]).copyWith(box: _padded)),
      _state("framed-and-padded",
          _picture().copyWith(box: _padded, frame: ShapeKind.circle)),
      _state("rounded-and-padded",
          _picture().copyWith(box: _padded.copyWith(borderRadius: 20))),
      _state("warped", _picture().copyWith(warp: _bent)),
      _state("warped-under-an-adjustment",
          _picture(layers: [ImageLayer.base, _invert]).copyWith(warp: _bent)),
      _state(
          "warped-layer",
          _picture(layers: [
            ImageLayer.base,
            _placed.copyWith(look: _placed.look!.copyWith(warp: _bent)),
          ])),
      _state("slanted", _picture(base: _base.copyWith(skewX: 20))),
      _state(
          "slanted-layered",
          _picture(
              base: _base.copyWith(skewX: 20),
              layers: [ImageLayer.base, _placed, _paint])),
      _state("turned", _picture(base: _base.copyWith(rotation: 30))),
      _state(
          "turned-layered",
          _picture(
              base: _base.copyWith(rotation: 30),
              layers: [ImageLayer.base, _placed, _paint])),
      _state(
          "turned-layer",
          _picture(layers: [
            ImageLayer.base,
            _placed.placed(_placed.place, turn: 35),
          ])),
      _state(
          "flipped-layers",
          _picture(layers: [
            ImageLayer.base.copyWith(flipX: true),
            _placed.copyWith(flipY: true),
          ])),
    ];

// ---- Masks and taking the background out -----------------------------------

const _marks = [
  MaskMark(
      kind: MaskMarkKind.brush,
      points: [Offset(0.1, 0.2), Offset(0.4, 0.3), Offset(0.6, 0.2)],
      radius: 0.08,
      hardness: 0.8),
  MaskMark(
      kind: MaskMarkKind.lasso,
      hide: false,
      points: [Offset(0.05, 0.6), Offset(0.3, 0.6), Offset(0.2, 0.95)]),
  MaskMark(
      kind: MaskMarkKind.fade,
      points: [Offset(0.75, 0.5), Offset(0.95, 0.5)],
      radial: true,
      strength: 0.8),
];

/// _strokes are a stroke of the removal brush taking part of the disc out,
/// and one putting a corner of the background back.
const _strokes = [
  RemovalStroke(
      points: [Offset(0.4, 0.3), Offset(0.6, 0.3)], radius: 0.08, keep: false),
  RemovalStroke(points: [Offset(0.08, 0.1)], radius: 0.1, keep: true),
];

/// _removal is the way [mode] takes the photograph's background out, set
/// for it: the green for a colour key, the white patch for brightness,
/// marked examples for learning.
BackgroundRemoval _removal(RemovalMode mode) => switch (mode) {
      RemovalMode.chromaKey => const BackgroundRemoval(
          mode: RemovalMode.chromaKey, keyColor: _green, tolerance: 0.2),
      RemovalMode.luminance =>
        const BackgroundRemoval(mode: RemovalMode.luminance, threshold: 0.8),
      RemovalMode.learn =>
        const BackgroundRemoval(mode: RemovalMode.learn, hints: [
          RemovalStroke(points: [Offset(0.05, 0.5)], radius: 0.05, keep: false),
          RemovalStroke(points: [Offset(0.5, 0.5)], radius: 0.05, keep: true),
        ]),
      _ => BackgroundRemoval(mode: mode),
    };

List<_State> _maskStates() => [
      _state("mask-subject",
          _picture().copyWith(mask: const ImageMask(subject: _subject))),
      _state("mask-marks",
          _picture().copyWith(mask: const ImageMask(marks: _marks))),
      _state(
          "mask-subject-and-marks-inverted",
          _picture().copyWith(
              mask: const ImageMask(
                  subject: _subject, marks: _marks, invert: true))),
      _state(
          "mask-on-a-layer",
          _picture(layers: [
            ImageLayer.base,
            _placed.copyWith(mask: const ImageMask(marks: _marks)),
          ])),
      for (var mode in RemovalMode.values)
        _state(
            "removal-${mode.name}",
            _picture()
                .copyWith(removal: _removal(mode).copyWith(strokes: _strokes))),
    ];

// ---- Effects, adjustments, outlines, overlays --------------------------------

List<_State> _lookStates() => [
      for (var kind in EffectKind.values)
        _state(
            "effect-${kind.name}",
            _picture(layers: [
              ImageLayer.base.copyWith(effects: [LayerEffect(kind: kind)]),
            ])),
      for (var (name, adjust) in [
        (
          "curves",
          const ImageAdjustment(kind: AdjustKind.curves).withCurve(
              CurveChannel.rgb,
              const [Offset(0, 0.2), Offset(0.5, 0.8), Offset(1, 1)])
        ),
        (
          "mixer",
          const ImageAdjustment(
              kind: AdjustKind.colourMixer,
              values: {"orangeHue": 1, "greenSat": -1, "blueLum": 0.5})
        ),
        (
          "colour-table",
          const ImageAdjustment(kind: AdjustKind.colourTable, table: "bw-press")
        ),
        (
          "gradient-map",
          const ImageAdjustment(
              kind: AdjustKind.gradientMap,
              fade: PaintSpec(_purple, gradient: GradientSpec(to: _orange)))
        ),
      ])
        _state(
            "adjustment-$name",
            _picture(layers: [
              ImageLayer.base,
              ImageLayer(
                  id: "adjust", kind: LayerKind.adjustment, adjust: adjust),
            ])),
      for (var style in OutlineStyle.values)
        _state(
            "outline-${style.name}",
            _picture().copyWith(
                removal: _removal(RemovalMode.chromaKey),
                outline: ImageOutline(color: _orange, width: 6, style: style))),
      _state(
          "outline-round-the-whole-picture",
          _picture()
              .copyWith(outline: const ImageOutline(color: _orange, width: 4))),
      for (var blend in [
        OverlayBlend.wash,
        OverlayBlend.multiply,
        OverlayBlend.screen,
        OverlayBlend.colour,
      ])
        _state(
            "overlay-${blend.name}",
            _picture().copyWith(
                overlay: _purple.withValues(alpha: 0.7), blend: blend)),
    ];

// ---- Moved by a clip and turned by keys -------------------------------------

List<_State> _motionStates() => [
      _state(
          "clip-moved-and-keys-turned",
          _picture(
              base: _keyed(
                  _clipped(_base), const Keyframe(frame: 0, rotate: 40))),
          frame: 12),
      _state(
          "clip-moved-and-keys-turned-layered",
          _picture(
              base:
                  _keyed(_clipped(_base), const Keyframe(frame: 0, rotate: 40)),
              layers: [ImageLayer.base, _placed, _paint]),
          frame: 12),
    ];

List<_State> _states() => [
      ..._layerStates(),
      ..._frameStates(),
      ..._maskStates(),
      ..._lookStates(),
      ..._motionStates(),
    ];

// ---- The pictures drawn from -------------------------------------------------

/// _made is a [w] by [h] picture whose straight RGBA at each pixel [pixel]
/// gives.
Future<ui.Image> _made(int w, int h, List<int> Function(int x, int y) pixel) {
  var pixels = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var p = pixel(x, y), i = (y * w + x) * 4, a = p[3] / 255;
      pixels[i] = (p[0] * a).round();
      pixels[i + 1] = (p[1] * a).round();
      pixels[i + 2] = (p[2] * a).round();
      pixels[i + 3] = p[3];
    }
  }
  var done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
      pixels, w, h, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

/// _photograph is 160 by 80: a flat green ground with an orange disc in the
/// middle, a blue square low on the left and a white patch high on the
/// right.
Future<ui.Image> _photograph() => _made(160, 80, (x, y) {
      if (math.pow(x - 80, 2) + math.pow(y - 40, 2) <= 26 * 26) {
        return [255, 167, 38, 255];
      }
      if (x >= 12 && x < 40 && y >= 46 && y < 72) return [61, 126, 255, 255];
      if (x >= 120 && x < 148 && y >= 8 && y < 32) return [255, 255, 255, 255];
      return [40, 180, 60, 255];
    });

/// _checked is a 60 by 60 purple and yellow chequer.
Future<ui.Image> _checked() => _made(
    60,
    60,
    (x, y) =>
        (x ~/ 10 + y ~/ 10).isEven ? [142, 36, 170, 255] : [253, 216, 53, 255]);

/// _subjectMask is the photograph's found subject: white over an ellipse
/// round the disc, black elsewhere.
Future<ui.Image> _subjectMask() => _made(160, 80, (x, y) {
      var inside = math.pow((x - 80) / 50, 2) + math.pow((y - 40) / 34, 2) <= 1;
      return inside ? [255, 255, 255, 255] : [0, 0, 0, 255];
    });

/// _Pictures hands the painter the pictures made here, each with its
/// background taken out as the picture store would, and the ink of each.
class _Pictures implements CanvasImageSource {
  final Map<String, ui.Image> plain;
  final Map<String, ui.Image> _treated = {};
  final Map<String, ImageSilhouette> _ink = {};

  _Pictures(this.plain);

  @override
  bool get loading => false;

  @override
  ui.Image? resolve(String assetId, BackgroundRemoval removal) =>
      removal.active ? _treated[removal.cacheKey(assetId)] : plain[assetId];

  @override
  CanvasVector? resolveVector(String assetId) => null;

  @override
  ImageSilhouette? resolveOutline(String assetId, BackgroundRemoval removal) =>
      _ink[removal.active ? removal.cacheKey(assetId) : assetId];

  /// prepare works out each picture in [doc] with its background taken out
  /// and reads the ink of each, as the store does before it can hand them
  /// over.
  Future<void> prepare(CanvasDocument doc) async {
    var asked = <(String, BackgroundRemoval)>[];
    for (var e in doc.elements.whereType<ImageElement>()) {
      asked.add((e.assetId, e.removal));
      for (var l in e.stack) {
        if (l.look case var look?) asked.add((look.assetId, look.removal));
      }
    }
    for (var (id, removal) in asked) {
      var key = removal.active ? removal.cacheKey(id) : id;
      var source = plain[id];
      if (source == null) continue;
      if (removal.active && !_treated.containsKey(key)) {
        var data = await source.toByteData(format: ui.ImageByteFormat.rawRgba);
        var pixels = data!.buffer.asUint8List();
        applyRemoval(pixels, source.width, source.height, removal);
        var done = Completer<ui.Image>();
        ui.decodeImageFromPixels(pixels, source.width, source.height,
            ui.PixelFormat.rgba8888, done.complete);
        _treated[key] = await done.future;
      }
      if (!_ink.containsKey(key)) {
        var ink = await silhouetteOf(resolve(id, removal)!);
        if (ink != null) _ink[key] = ink;
      }
    }
  }

  void dispose() {
    for (var image in [...plain.values, ..._treated.values]) {
      image.dispose();
    }
  }
}

// ---- The numbers kept beside each picture ---------------------------------

/// _gridStep is how far apart the points a press is asked about are, in
/// design units: fine enough that a moved corner or edge shows.
const _gridStep = 4.0;

/// _n is [v] to a ten-thousandth: far finer than a pixel, and coarse enough
/// that the same sum done in another order still agrees.
String _n(double v) {
  var s = v.toStringAsFixed(4);
  return s == "-0.0000" ? "0.0000" : s;
}

String _point(Offset p) => "(${_n(p.dx)}, ${_n(p.dy)})";

String _rect(Rect r) =>
    "[${_n(r.left)}, ${_n(r.top)}, ${_n(r.right)}, ${_n(r.bottom)}]";

/// _digest is which points of a grid over [page] [inside] holds for: how
/// many, and a hash of which, so any point that changes changes it.
String _digest(Rect page, bool Function(Offset) inside) {
  var hash = 0x811c9dc5, count = 0, total = 0;
  for (var y = page.top + _gridStep / 2; y < page.bottom; y += _gridStep) {
    for (var x = page.left + _gridStep / 2; x < page.right; x += _gridStep) {
      var hit = inside(Offset(x, y));
      total++;
      if (hit) count++;
      hash = ((hash ^ (hit ? 1 : 0)) * 0x01000193) & 0xFFFFFFFF;
    }
  }
  return "$count/$total #${hash.toRadixString(16).padLeft(8, "0")}";
}

/// _words is a page of words set round whatever is on it.
final _words = TextElement(
  const ElementBase(id: "words", x: 0, y: 0, width: 260, height: 200),
  text: List.filled(80, "words wrap round").join(" "),
  box: const BoxSpec(padding: 0),
  textSpec: const TextSpec(
      fontSize: 10, align: TextAlignSpec.left, color: Color(0xFF000000)),
  wrap: const TextWrap(on: true, gap: 4),
);

/// _wrapLines is each line [_words] are set in beside what [doc] holds on
/// [frame], the grey ground left out.
List<String> _wrapLines(CanvasDocument doc, int frame, _Pictures images) {
  var page = doc.copyWith(elements: [
    for (var e in doc.elements)
      if (e.id != "page") e,
    _words,
  ]);
  var inner = _words.bounds;
  var flow = flowFor(_words, page, inner, _words.textSpec,
      frame: frame, images: images);
  var lines = layoutWrapped(
      flow.text, _words.textSpec, inner, flow.blocked, _words.wrap,
      parts: const []).lines;
  return [
    for (var l in lines)
      "${l.from}-${l.to} at ${_n(l.box.left)}, ${_n(l.box.top)} "
          "width ${_n(l.box.width)}"
  ];
}

/// _numbers is what the stage, the model and the wrap ask of each picture
/// in [doc] on [frame], one line each.
String _numbers(CanvasDocument doc, int frame, _Pictures images) {
  var out = StringBuffer();
  var page = doc.size.rect;
  var hits = StageHitTest(document: doc, frame: frame, scale: 1);
  for (var e in doc.elements.whereType<ImageElement>()) {
    out.writeln("${e.id} drawn ${_rect(visualBoundsOf(e, doc, frame))}");
    out.writeln("${e.id} pressed ${_digest(page, (p) => hits.contains(e, p))}");
    var on = hits.placed(e);
    out.writeln("${e.id} layer pressed over the base ${_digest(page, (p) {
      if (!hits.contains(e, p)) return false;
      return !layerAt(e, p, place: on.place, box: on.box).isBase;
    })}");
    for (var layer in e.stack) {
      if (!layer.isBase && layer.kind != LayerKind.picture) continue;
      var corners = LayerSpace(e, layer, on.place, on.box).corners;
      out.writeln("${e.id} layer ${layer.id} corners "
          "${corners.map(_point).join(" ")}");
    }
    var inner = e.box.inner(e.bounds);
    var content = contentRectOf(e, inner);
    out.writeln("${e.id} content "
        "${content == null ? "none" : _rect(content)}, grown to "
        "${_rect(e.grownToFit().bounds)}");
  }
  for (var line in _wrapLines(doc, frame, images)) {
    out.writeln("wrap $line");
  }
  return out.toString();
}

void main() {
  late _Pictures images;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // What an export waits for before it draws (renderFrame).
    await AdjustShader.load();
    await TextureShader.load();
    await SharpenShader.load();
    await HealShader.load();
    images = _Pictures({
      _photo: await _photograph(),
      _checks: await _checked(),
      _subject: await _subjectMask(),
    });
  });
  tearDownAll(() {
    images.dispose();
    clearRenderCaches();
  });

  /// keep draws [state] as an export does, and compares the picture and
  /// numbers with those kept under its name, or keeps them. The caches are
  /// emptied first, so no state is drawn from what one before it left.
  Future<void> keep(_State state) async {
    clearRenderCaches();
    await images.prepare(state.doc);
    var size = state.doc.size;
    var recorder = ui.PictureRecorder();
    paintCanvasDocument(ui.Canvas(recorder), state.doc,
        frame: state.frame, images: images);
    var (raw, png) = await imageBytes(
        await recorder.endRecording().toImage(size.width, size.height));
    keepOrCompare("IMAGE_PICTURES", state.name,
        raw: raw,
        png: png,
        width: size.width,
        numbers: _numbers(state.doc, state.frame, images));
  }

  var states = _states();
  test("there are as many states as meant", () {
    expect(states.length, greaterThan(60));
    expect({for (var s in states) s.name}.length, states.length,
        reason: "every state has a name of its own");
  });
  test("the shaders an export waits for are loaded", () {
    expect(AdjustShader.ready.value, isTrue);
    expect(TextureShader.ready.value, isTrue);
  });
  for (var state in states) {
    test(state.name, () => keep(state));
  }
}
