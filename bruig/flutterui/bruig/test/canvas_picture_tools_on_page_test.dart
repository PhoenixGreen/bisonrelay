import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_geometry.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_guides.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_animation.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_loop.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_layers.dart';
import 'package:bruig/plugin_system/canvas/model/elements/layer_space.dart';
import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/tile_map_element.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart';
import 'package:bruig/plugin_system/canvas/render/image_placement.dart';
import 'package:bruig/plugin_system/canvas/render/motion_document.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controller/image_tools.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/sprite_painting.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_editing.dart'
    show boxHandles;
import 'package:bruig/plugin_system/canvas/ui/stage/canvas_stage.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/stage_painter.dart';

import 'support/canvas_app.dart';

// canvas_picture_tools_on_page_test.dart is a picture's own tools on a frame
// where the picture is drawn away from where it rests: turned or slanted as
// it rests, turned or sized by its keys about a corner, squashed, spun by
// its loop, moved by a clip. Each tool is used through the real stage where
// the painter draws the picture (a point of its box laid on the page by
// placeOnPage), and what it did is read back: the picture reframed under
// the pointer and its frame drawn on it, a layer picked and its handles on
// it and moved with the pointer, a warp point drawn on the picture and
// carried under the pointer, a brush's, a mask's and a retouching dab
// landing on the picture's pixel drawn there, a sprite's pixel picked and a
// tile laid in the cell drawn under the pointer. The picture at rest is the
// control: every tool has always worked there.

const _page = 1000;

/// _failingYet are the tests here of what the app does not do yet, each
/// with why, skipped until it does.
const _failingYet = <String, String>{};

/// _midway is the frame each is used on: half-way through its keys and its
/// clip, and a quarter of the way round its loop.
const _midway = 12;

/// _near is how close, in document units, what a tool did must come to the
/// point of the picture drawn under the pointer.
const _near = 0.5;

/// _keyed is [base] with a key at rest on frame 0 and [to] on frame 24.
ElementBase _keyed(ElementBase base, Keyframe to) => base.copyWith(
    track: ElementTrack([const Keyframe(frame: 0), to.copyWith(frame: 24)]));

/// _clip carries an element [x] across and [y] down in two seconds.
ElementMotion _clip(double x, double y) => ElementMotion(clips: [
      MotionClip(id: "go", kind: MotionKind.action, length: 2, keys: {
        MotionProp.x: [
          const MotionKey(0, MotionNumber(0)),
          MotionKey(2, MotionNumber(x))
        ],
        MotionProp.y: [
          const MotionKey(0, MotionNumber(0)),
          MotionKey(2, MotionNumber(y))
        ],
      }),
    ], placed: const [
      ClipPlacement(id: "p", clip: "go", length: 2)
    ]);

const _spin = ElementLoop(preset: LoopPreset.spin, cycle: 48);

/// _Motion is one way an element is laid out on [_midway]: its name, what
/// it does to the element's base, and the loop it is given, if any.
typedef _Motion = (String, ElementBase Function(ElementBase), ElementLoop?);

final List<_Motion> _motions = [
  ("at rest", (b) => b, null),
  ("turned as it rests", (b) => b.copyWith(rotation: 30), null),
  ("slanted as it rests", (b) => b.copyWith(skewX: 20), null),
  (
    "turned by its keys about an anchor at its corner",
    (b) => _keyed(b.copyWith(anchorX: 0, anchorY: 0),
        const Keyframe(frame: 0, rotate: 50)),
    null
  ),
  (
    "sized by its keys about an anchor at its corner",
    (b) => _keyed(b.copyWith(anchorX: 0, anchorY: 0),
        const Keyframe(frame: 0, scale: 1.6)),
    null
  ),
  (
    "squashed by its keys",
    (b) => _keyed(
        b,
        const Keyframe(frame: 0, values: {
          KeyframeChannel.squash: 1.6,
          KeyframeChannel.squashAngle: 0,
        })),
    null
  ),
  ("spun by its loop", (b) => b, _spin),
  ("moved by a clip", (b) => b.copyWith(motion: _clip(60, 30)), null),
];

/// _Stage is a controller on a real stage, the element worked on, and the
/// way between the page and the stage's points.
class _Stage {
  final CanvasController c;
  final CanvasStageState stage;
  final String id;
  _Stage(this.c, this.stage, this.id);

  double get scale => stage.pageRect.width / _page;
  Offset toScreen(Offset doc) => stage.toStagePoint(doc);

  CanvasElement get now => c.document.elementById(id)!;

  /// on is the element as the painter lays it out on [_midway] now.
  ElementOnPage get on => placeOnPage(now, _midway, c.document, null);

  /// drawn is [p], a point of the element's box, where it is drawn.
  Offset drawn(Offset p) => on.place.place(p);

  /// inner is the picture's frame inside its box, as the painter draws it
  /// before laying the box on the page.
  Rect get inner => (now as ImageElement).box.inner(on.box);

  /// inFrame is [f], a share of [inner] across and down, where it is drawn.
  Offset inFrame(Offset f) =>
      drawn(inner.topLeft + Offset(f.dx * inner.width, f.dy * inner.height));

  /// marks is what the painter draws for the tool in hand.
  StageToolMarks get marks {
    for (var w in find
        .byType(CustomPaint)
        .evaluate()
        .map((e) => e.widget as CustomPaint)) {
      if (w.painter case StagePainter p) return p.inputs.tools;
    }
    throw StateError("no stage painter");
  }
}

/// _Tool is one of a picture's tools: its name, the element at rest put on
/// [c] (its id), the element given [loop] (null where the kind has no loop),
/// what is opened on it once it is laid out, and the check: use the tool
/// where the element is drawn and read what it did.
class _Tool {
  final String name;
  final String Function(CanvasController c) make;
  final CanvasElement Function(CanvasElement e, ElementLoop loop)? looped;
  final void Function(CanvasController c) open;
  final Future<void> Function(WidgetTester tester, _Stage s) check;
  const _Tool(this.name, this.make, this.looped, this.open, this.check);
}

CanvasDocument _empty() => const CanvasDocument(
    size: CanvasSize(width: _page, ratio: CanvasRatio.square),
    frames: 1440,
    frameRate: 12,
    guides: CanvasGuides(snap: false));

const _base = ElementBase(id: "e", x: 300, y: 300, width: 360, height: 180);

/// _wide is a 72 by 36 picture, drawn 5 units a pixel in [_base] stretched;
/// _square a 72 by 72 one, which a cover fit leaves room to reframe up and
/// down.
const _wide = "wide";
const _square = "square";

/// _pixel is the colour of a sprite sheet's pixel ([x], [y]): each its own.
Color _pixel(int x, int y) =>
    Color.fromARGB(255, 40 + x * 25, 30 + y * 50, 200);

Future<ui.Image> _picture(int w, int h, Color Function(int x, int y) f) {
  var pixels = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var c = f(x, y);
      var i = (y * w + x) * 4;
      pixels[i] = (c.r * 255).round();
      pixels[i + 1] = (c.g * 255).round();
      pixels[i + 2] = (c.b * 255).round();
      pixels[i + 3] = 255;
    }
  }
  var done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
      pixels, w, h, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

/// _put adds [e] to [c] and answers its id.
String _put(CanvasController c, CanvasElement e) {
  c.addElement(e);
  return e.id;
}

CanvasElement _imageLooped(CanvasElement e, ElementLoop loop) =>
    (e as ImageElement).copyWith(animation: ElementAnimation(loop: loop));

/// _drag presses at document point [from] and takes the pointer [by], in
/// document units, in two steps.
Future<void> _drag(
    WidgetTester tester, _Stage s, Offset from, Offset by) async {
  var g = await tester.startGesture(s.toScreen(from));
  await tester.pump();
  await g.moveBy(by * s.scale / 2);
  await tester.pump();
  await g.moveBy(by * s.scale / 2);
  await tester.pump();
  await g.up();
  await tester.pumpAndSettle();
}

/// _tap presses and lets go at document point [at].
Future<void> _tap(WidgetTester tester, _Stage s, Offset at) async {
  await tester.tapAt(s.toScreen(at));
  await tester.pumpAndSettle();
}

/// _stayed is that the tool worked inside the picture, not on the element:
/// its box, its keys and its motion are as they were.
void _stayed(_Stage s, CanvasElement was) {
  expect(s.now.base, was.base,
      reason: "the tool worked in the picture, not on the element round it");
}

void _close(Offset got, Offset want, String what) {
  expect((got - want).distance, lessThan(_near),
      reason: "$what: at $got, drawn under the pointer at $want");
}

/// _rotated is [p] turned [degrees] about [about].
Offset _rotated(Offset p, Offset about, double degrees) {
  var a = degrees * math.pi / 180;
  var d = p - about;
  return about +
      Offset(d.dx * math.cos(a) - d.dy * math.sin(a),
          d.dx * math.sin(a) + d.dy * math.cos(a));
}

/// _framingCorners is [r]'s corners as paintFraming lays the reframed
/// picture on the page.
List<Offset> _framingCorners(StageFraming f, Rect r) => f.place.corners(r);

/// _framedPixel is the point of the picture, a share of it across and down,
/// under page point [q] of [s]'s picture reframed as it is now.
Offset? _framedPixel(_Stage s, Offset q) {
  var e = s.now as ImageElement;
  var placement = placeImage(const Size(72, 72), s.inner, e.fit,
      crop: e.crop, framing: e.framing);
  var at = s.on.place.unplace(q);
  var src = placement.src, dst = placement.dst;
  var fx = (at.dx - dst.left) / dst.width;
  var fy = (at.dy - dst.top) / dst.height;
  if (fx < 0 || fx > 1 || fy < 0 || fy > 1) return null;
  return Offset(
      (src.left + fx * src.width) / 72, (src.top + fy * src.height) / 72);
}

/// _layered is the picture with one picture layer, turned 20 degrees in a
/// place of its own.
ImageElement _layered() {
  const place = Rect.fromLTWH(450, 200, 300, 500);
  var layer = ImageLayer.picture(_wide, place).placed(place, turn: 20);
  return ImageElement(_base,
      assetId: _wide, fit: ImageFit.stretch, layers: [layer]);
}

String _layerId(_Stage s) =>
    (s.now as ImageElement).stack.firstWhere((l) => !l.isBase).id;

/// _layerRect is the layer's frame rectangle in the picture's box, unturned.
Rect _layerRect(_Stage s, String id) =>
    layerRect(s.inner, (s.now as ImageElement).layerById(id)!.place);

final List<_Tool> _tools = [
  _Tool(
    "reframing, its view of the whole picture",
    (c) => _put(
        c, const ImageElement(_base, assetId: _square, fit: ImageFit.cover)),
    _imageLooped,
    (c) => c.editImage("e", layer: baseLayerId),
    (tester, s) async {
      var f = s.marks.framing;
      expect(f, isNotNull, reason: "the picture is being reframed");
      var e = s.now as ImageElement;
      var placement =
          placeImage(const Size(72, 72), s.inner, e.fit, framing: e.framing);
      for (var (what, rect) in [
        ("its frame", s.inner),
        ("the whole picture", placement.wholeDst),
      ]) {
        var painted = _framingCorners(f!, rect);
        var drawn = s.on.place.corners(rect);
        for (var i = 0; i < 4; i++) {
          _close(painted[i], drawn[i], "$what, corner $i");
        }
      }
    },
  ),
  _Tool(
    "reframing, dragged",
    (c) => _put(
        c, const ImageElement(_base, assetId: _square, fit: ImageFit.cover)),
    _imageLooped,
    (c) => c.editImage("e", layer: baseLayerId),
    (tester, s) async {
      // Along the picture's height as drawn: the way a cover-fitted
      // picture in a wide frame has room to go.
      var b = s.inner.center + const Offset(40, 0);
      var from = s.drawn(b);
      var by = s.drawn(b + const Offset(0, 30)) - from;
      var under = _framedPixel(s, from)!;
      var was = s.now;
      await _drag(tester, s, from, by);
      _stayed(s, was);
      expect(
          (s.now as ImageElement).framing, isNot((was as ImageElement).framing),
          reason: "the picture moved in its frame");
      var after = _framedPixel(s, from + by)!;
      // Shares of the picture: a fifth of a pixel of its 72.
      expect((after - under).distance, lessThan(0.003),
          reason: "the pixel pressed stays under the pointer: $after, was "
              "$under");
    },
  ),
  _Tool(
    "a layer, picked where it is drawn, its handles on it",
    (c) => _put(c, _layered()),
    _imageLooped,
    (c) => c.editImage("e"),
    (tester, s) async {
      var id = _layerId(s);
      var rect = _layerRect(s, id);
      await _tap(tester, s, s.drawn(rect.center));
      expect(s.c.pickedLayer?.id, id, reason: "the layer under the press");
      var handles = s.marks.layers?.handles ?? const [];
      var want = boxHandles(rect);
      expect(handles, hasLength(want.length));
      for (var (i, h) in want.indexed) {
        _close(handles[i], s.drawn(_rotated(h, rect.center, 20)), "handle $i");
      }
    },
  ),
  _Tool(
    "a layer, moved",
    (c) => _put(c, _layered()),
    _imageLooped,
    (c) => c.editImage("e"),
    (tester, s) async {
      var id = _layerId(s);
      var middle = _layerRect(s, id).center;
      var from = s.drawn(middle);
      // Down and right across the picture as drawn, by little enough that
      // the turned layer stays inside its frame, which would grow round it.
      var by = s.drawn(middle + const Offset(15, 10)) - from;
      var was = s.now;
      await _drag(tester, s, from, by);
      _stayed(s, was);
      _close(s.drawn(_layerRect(s, id).center), from + by, "its middle");
    },
  ),
  _Tool(
    "a warp point, drawn and dragged",
    (c) => _put(
        c, const ImageElement(_base, assetId: _wide, fit: ImageFit.stretch)),
    _imageLooped,
    (c) => c.editWarp("e", baseLayerId),
    (tester, s) async {
      // The second point of the second row: inside the picture.
      const k = 6;
      Offset drawnPoint() {
        var e = s.now as ImageElement;
        var r = layerRect(s.inner, e.layerById(baseLayerId)!.place);
        var f = s.c.warpOf(e, baseLayerId).grid[k];
        return s.drawn(r.topLeft + Offset(f.dx * r.width, f.dy * r.height));
      }

      var from = drawnPoint();
      var shown = s.marks.layers?.warp?.points ?? const [];
      expect(shown.length, greaterThan(k));
      _close(shown[k], from, "the point shown");
      const by = Offset(25, -15);
      var was = s.now;
      await _drag(tester, s, from, by);
      _stayed(s, was);
      _close(drawnPoint(), from + by, "the point dragged");
    },
  ),
  _Tool(
    "a paint brush's dab",
    (c) => _put(
        c, const ImageElement(_base, assetId: _wide, fit: ImageFit.stretch)),
    _imageLooped,
    (c) => c
      ..editImage("e")
      ..imageTool = ImageTool.paint,
    (tester, s) async {
      var at = s.inFrame(const Offset(0.3, 0.6));
      await _tap(tester, s, at);
      var paint = (s.now as ImageElement).stack.last;
      expect(paint.kind, LayerKind.paint);
      _close(s.inFrame(paint.strokes.single.points.first), at, "the paint");
    },
  ),
  _Tool(
    "a blur brush's dab",
    (c) => _put(
        c, const ImageElement(_base, assetId: _wide, fit: ImageFit.stretch)),
    _imageLooped,
    (c) => c
      ..editImage("e")
      ..imageTool = ImageTool.soften,
    (tester, s) async {
      var at = s.inFrame(const Offset(0.7, 0.35));
      await _tap(tester, s, at);
      var marks = (s.now as ImageElement).retouch;
      expect(marks, hasLength(1), reason: "the dab is the picture's");
      // A picture stretched over its frame: a share of the picture is that
      // share of the frame.
      _close(s.inFrame(marks.single.points.first), at, "the blur");
    },
  ),
  _Tool(
    "a mask brush's dab",
    (c) => _put(
        c, const ImageElement(_base, assetId: _wide, fit: ImageFit.stretch)),
    _imageLooped,
    (c) => c
      ..editImage("e")
      ..imageTool = ImageTool.brush,
    (tester, s) async {
      var at = s.inFrame(const Offset(0.25, 0.3));
      await _tap(tester, s, at);
      var marks = (s.now as ImageElement).mask.marks;
      expect(marks, hasLength(1), reason: "the dab is the picture's mask's");
      _close(s.inFrame(marks.single.points.first), at, "the mask");
    },
  ),
  _Tool(
    "a learning mark's dab",
    (c) => _put(
        c, const ImageElement(_base, assetId: _wide, fit: ImageFit.stretch)),
    _imageLooped,
    (c) => c.markBrush = MarkBrush.markBackground,
    (tester, s) async {
      var at = s.inFrame(const Offset(0.6, 0.7));
      await _tap(tester, s, at);
      var held = s.c.pendingStroke;
      expect(held, isNotNull, reason: "the mark is held");
      // A share of the picture, which is stretched over its frame.
      _close(s.inFrame(held!.first), at, "the stroke");
    },
  ),
  _Tool(
    "a sprite's pixel, picked where it is drawn",
    (c) => _put(
        c,
        const SpriteElement(_base,
            sheet: "sheet", sheetW: 8, sheetH: 4, columns: 1, rows: 1)),
    null,
    (c) => c.paintSprite("e"),
    (tester, s) async {
      var session = s.c.spritePaint!;
      session.set(tool: SpriteTool.picker);
      // The sheet's pixels read once, off the press, as a stroke does.
      await tester.runAsync(() => session.strokeStart(const Offset(-1e4, 0)));
      // Shown 45 units a pixel: the middle of pixel (6, 0), in the top row
      // so that a slant moves it a pixel.
      var b = s.now.bounds.topLeft + const Offset(6.5 * 45, 0.5 * 45);
      await _tap(tester, s, s.drawn(b));
      expect(session.colour, _pixel(6, 0),
          reason: "the pixel drawn under the pointer");
    },
  ),
  _Tool(
    "a tile, laid in the cell drawn under the pointer",
    (c) => _put(
        c,
        const TileMapElement(_base,
            sources: [
              TileSource(
                  sheet: "tiles",
                  name: "Two",
                  sheetW: 33,
                  sheetH: 16,
                  tileW: 16,
                  tileH: 16,
                  spacing: 1)
            ],
            layers: [TileLayer(name: "Ground")],
            cell: 36)),
    null,
    (c) {
      c.paintTiles("e");
      c.tilePaint!.set(brush: TileRef.of(0, 1));
    },
    (tester, s) async {
      var m = s.now as TileMapElement;
      // In the top row, so that a slant moves it a cell.
      await _tap(tester, s, s.drawn(m.cellRect(6, 0).center));
      var laid = (s.now as TileMapElement).layers.first.cells.keys;
      expect([for (var k in laid) (colOf(k), rowOf(k))], [(6, 0)]);
    },
  ),
];

void main() {
  Future<_Stage> open(WidgetTester tester, _Tool tool, _Motion motion) async {
    var (_, moved, loop) = motion;
    var c = CanvasController(_empty());
    addTearDown(c.dispose);
    var id = tool.make(c);
    var e = c.document.elementById(id)!;
    e = e.rebase(moved(e.base));
    if (loop != null) e = tool.looped!(e, loop);
    c.replaceElement(e);
    c.frame = _midway;
    c.selectOnly(id);
    var key = GlobalKey<CanvasStageState>();
    const viewport = Size(1200, 1000);
    setTestScreen(tester, viewport);
    await tester.pumpWidget(canvasApp(SizedBox(
        width: viewport.width,
        height: viewport.height,
        child: CanvasStage(key: key, controller: c))));
    await tester.runAsync(() async {
      c.images.putForTest(
          _wide, await _picture(72, 36, (x, y) => const Color(0xFFC8C8C8)));
      c.images.putForTest(
          _square, await _picture(72, 72, (x, y) => const Color(0xFF8899AA)));
      c.images.putForTest("sheet", await _picture(8, 4, _pixel));
    });
    tool.open(c);
    await tester.pumpAndSettle();
    return _Stage(c, key.currentState!, id);
  }

  for (var tool in _tools) {
    group(tool.name, () {
      for (var motion in _motions) {
        var (what, _, loop) = motion;
        if (loop != null && tool.looped == null) continue;
        testWidgets("works where the picture is drawn, $what", (tester) async {
          var s = await open(tester, tool, motion);
          await tool.check(tester, s);
        });
      }
    });
  }

  // A hint for learning what to remove is a share of the base picture,
  // wherever the base is placed in its frame.
  var name = "a learning hint lands on the base picture where it is drawn, "
      "the base placed in the right half of its frame";
  testWidgets(name, (tester) async {
    var tool = _Tool(
      "a learning hint",
      (c) => _put(
          c,
          ImageElement(_base,
              assetId: _wide,
              fit: ImageFit.stretch,
              removal: const BackgroundRemoval(mode: RemovalMode.learn),
              layers: [
                ImageLayer.base.placed(const Rect.fromLTWH(
                    layerUnits / 2, 0, layerUnits / 2, layerUnits)),
              ])),
      null,
      (c) => c.markBrush = MarkBrush.markBackground,
      (tester, s) async {},
    );
    var s = await open(tester, tool, _motions.first);
    // The middle of the base, drawn three quarters of the way across.
    await _tap(tester, s, s.inFrame(const Offset(0.75, 0.5)));
    var held = s.c.pendingStroke;
    expect(held, isNotNull, reason: "the hint is held");
    expect(held!.first.dx, closeTo(0.5, 0.02), reason: "the base's middle");
    expect(held.first.dy, closeTo(0.5, 0.02));
  }, skip: _failingYet.containsKey(name));

  group("the mask view", () {
    for (var motion in _motions) {
      var (what, moved, loop) = motion;
      test("lies on the picture where it is drawn, $what", () async {
        var picture = await _picture(72, 36, (x, y) => const Color(0xFFC8C8C8));
        addTearDown(picture.dispose);
        CanvasElement e =
            ImageElement(moved(_base), assetId: _wide, fit: ImageFit.stretch);
        if (loop != null) e = _imageLooped(e, loop);
        var doc = _empty().copyWith(elements: [e]);
        var on = placeOnPage(e, _midway, doc, null);
        // The mask alone, in black and white: with nothing masked, white
        // all over the picture and nothing past it.
        var shown = e as ImageElement;
        var recorder = ui.PictureRecorder();
        paintMaskView(
            ui.Canvas(recorder), shown, baseLayerId, _OnePicture(picture),
            overlay: false, place: on.place, box: on.box);
        var image = await recorder.endRecording().toImage(_page, _page);
        var raw = (await image.toByteData(
                format: ui.ImageByteFormat.rawStraightRgba))!
            .buffer
            .asUint8List();
        image.dispose();
        int alphaAt(Offset f) {
          var inner = shown.box.inner(on.box);
          var p = on.place.place(
              inner.topLeft + Offset(f.dx * inner.width, f.dy * inner.height));
          return raw[(p.dy.round() * _page + p.dx.round()) * 4 + 3];
        }

        for (var f in const [
          Offset(0.06, 0.1),
          Offset(0.5, 0.5),
          Offset(0.94, 0.9),
        ]) {
          expect(alphaAt(f), 255, reason: "on the picture at $f");
        }
        for (var f in const [
          Offset(-0.06, 0.5),
          Offset(1.06, 0.5),
          Offset(0.5, -0.1),
          Offset(0.5, 1.1),
        ]) {
          expect(alphaAt(f), 0, reason: "past the picture at $f");
        }
      });
    }
  });
}

/// _OnePicture hands over [image] for any picture asked for.
class _OnePicture extends CanvasImageSource {
  final ui.Image image;
  _OnePicture(this.image);
  @override
  ui.Image? resolve(String assetId, BackgroundRemoval removal) => image;
}
