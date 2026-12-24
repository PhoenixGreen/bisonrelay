import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/bones.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_geometry.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_guides.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_animation.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_loop.dart';
import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart';
import 'package:bruig/plugin_system/canvas/model/sprite_frames.dart';
import 'package:bruig/plugin_system/canvas/model/svg_import.dart';
import 'package:bruig/plugin_system/canvas/model/vector_cut.dart';
import 'package:bruig/plugin_system/canvas/model/vector_drawn.dart';
import 'package:bruig/plugin_system/canvas/model/vector_points.dart';
import 'package:bruig/plugin_system/canvas/model/vector_space.dart';
import 'package:bruig/plugin_system/canvas/render/motion_document.dart';
import 'package:bruig/plugin_system/canvas/render/vector_painter.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_library.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_media.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_storage.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_editing.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/canvas_stage.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/stage_paint_tools.dart' show paintVectorEditing;
import 'package:bruig/plugin_system/canvas/ui/stage/canvas_stage_painter.dart';

import 'support/canvas_app.dart';

// canvas_vector_tools_on_page_test.dart is a drawing's own tools on a frame
// where the drawing is drawn away from where it rests: turned or slanted as
// it rests, turned or sized by its keys about a corner, squashed, spun by
// its loop, moved by a clip. Each tool is used through the real stage where
// the painter draws the drawing (a point of its own units laid in its box,
// and the box laid on the page by placeOnPage), and what it did is read
// back: a point dragged under the pointer, a shape picked by a press on it
// and its outline and points painted on it, the pen's point put down under
// the pointer, the knife cutting along the line drawn, the quick fill
// filling the area drawn under the pointer, a paste and a rounded corner
// as far on the page as asked. A sprite's frame opened for drawing on is
// laid on the sprite as drawn, and what is drawn on it saved back where it
// was drawn. A still click on the drawing as drawn keeps it open. The
// drawing at rest is the control: every tool has always worked there.

const _page = 1000;

/// _midway is the frame each is used on: half-way through its keys and its
/// clip, and a quarter of the way round its loop.
const _midway = 12;

/// _near is how close, in document units, what a tool did must come to the
/// point of the drawing drawn under the pointer.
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

bool _squashed(_Motion m) => m.$1.startsWith("squashed");

CanvasDocument _empty() => const CanvasDocument(
    size: CanvasSize(width: _page, ratio: CanvasRatio.square),
    frames: 1440,
    frameRate: 12,
    guides: CanvasGuides(snap: false));

/// _base is the drawing's box: its 200 by 100 units drawn 1.8 page units
/// each.
const _base = ElementBase(id: "e", x: 300, y: 300, width: 360, height: 180);

VectorPath _rect(double l, double t, double r, double b) => VectorPath([
      VectorNode(l, t),
      VectorNode(r, t),
      VectorNode(r, b),
      VectorNode(l, b),
    ], closed: true);

/// _filled is two filled boxes: shape 0 from (40, 20) to (100, 80), shape 1
/// from (130, 30) to (180, 70).
VectorElement _filled() =>
    VectorElement(_base, viewBox: const Rect.fromLTWH(0, 0, 200, 100), shapes: [
      VectorShape(
          paths: [_rect(40, 20, 100, 80)], fill: const Color(0xFFCC3030)),
      VectorShape(
          paths: [_rect(130, 30, 180, 70)], fill: const Color(0xFF3030CC)),
    ]);

/// _rings is two closed lines with nothing filled, for the quick fill: a
/// small one round (70, 30), so that a press anywhere else misses it.
VectorElement _rings() =>
    VectorElement(_base, viewBox: const Rect.fromLTWH(0, 0, 200, 100), shapes: [
      for (var r in [_rect(64, 24, 76, 36), _rect(130, 20, 190, 80)])
        VectorShape(
            paths: [r], stroke: const Color(0xFF000000), strokeWidth: 2),
    ]);

/// _Stage is a controller on a real stage, the drawing worked on, and the
/// way between the page and the stage's points.
class _Stage {
  final CanvasController c;
  final CanvasStageState stage;
  _Stage(this.c, this.stage);

  double get scale => stage.pageRect.width / _page;
  Offset toScreen(Offset doc) => stage.toStagePoint(doc);

  VectorElement get now => c.document.elementById("e")! as VectorElement;

  /// on is the drawing as the painter lays it out on [_midway] now.
  ElementOnPage get on => placeOnPage(now, _midway, c.document, null);

  /// drawn is [v], a point in the drawing's own units, where it is drawn:
  /// fitted into its box, the box laid on the page.
  Offset drawn(Offset v) {
    var e = now, at = on;
    var p = e.placement(at.box, e.viewBox);
    return at.place.place(Offset(v.dx * p.sx + p.dx, v.dy * p.sy + p.dy));
  }

  /// inDrawing is page point [q] in the drawing's units, as drawn.
  Offset inDrawing(Offset q) {
    var e = now, at = on;
    var p = e.placement(at.box, e.viewBox);
    var b = at.place.unplace(q);
    return Offset((b.dx - p.dx) / p.sx, (b.dy - p.dy) / p.sy);
  }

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

void _close(Offset got, Offset want, String what) {
  expect((got - want).distance, lessThan(_near),
      reason: "$what: at $got, drawn under the pointer at $want");
}

/// _inked is whether anything is painted within a pixel of [at] in [image]
/// ([bytes] its pixels), painted at a unit a pixel.
bool _inked(ui.Image image, List<int> bytes, Offset at) {
  for (var dy = -1; dy <= 1; dy++) {
    for (var dx = -1; dx <= 1; dx++) {
      var x = at.dx.round() + dx, y = at.dy.round() + dy;
      if (x < 0 || y < 0 || x >= image.width || y >= image.height) continue;
      if (bytes[(y * image.width + x) * 4 + 3] > 0) return true;
    }
  }
  return false;
}

/// _Tool is one of a drawing's tools: its name, the drawing it works on,
/// what is set up once the drawing is open for editing, and the check: use
/// the tool where the drawing is drawn and read what it did.
class _Tool {
  final String name;
  final VectorElement Function() make;
  final void Function(CanvasController c) open;
  final Future<void> Function(WidgetTester tester, _Stage s, _Motion m) check;
  const _Tool(this.name, this.make, this.open, this.check);
}

final List<_Tool> _tools = [
  _Tool(
    "a point, pressed and dragged",
    _filled,
    (c) => c.pickVectorShape(0),
    (tester, s, m) async {
      const corner = Offset(100, 20);
      var from = s.drawn(corner);
      const by = Offset(25, -15);
      await _drag(tester, s, from, by);
      var moved = s.now.shapes![0].paths.single.nodes[1].point;
      expect(moved, isNot(corner), reason: "the point was taken hold of");
      _close(s.drawn(moved), from + by, "the point dragged");
    },
  ),
  _Tool(
    "a shape, picked by a press, its outline and points painted on it",
    _filled,
    (c) {},
    (tester, s, m) async {
      await _tap(tester, s, s.drawn(const Offset(155, 50)));
      expect(s.c.vectorShape, 1, reason: "the shape drawn under the press");
      var editing = s.marks.vector!;
      var rec = ui.PictureRecorder();
      paintVectorEditing(Canvas(rec), editing, 1, Offset.zero);
      var image =
          await tester.runAsync(() => rec.endRecording().toImage(_page, _page));
      var bytes = (await tester.runAsync(() => image!.toByteData()))!
          .buffer
          .asUint8List();
      for (var (what, v) in [
        ("a point", const Offset(180, 70)),
        ("the middle of its top", const Offset(155, 30)),
        ("the middle of its left side", const Offset(130, 50)),
      ]) {
        expect(_inked(image!, bytes, s.drawn(v)), isTrue,
            reason: "$what, painted where it is drawn at ${s.drawn(v)}");
      }
      image!.dispose();
    },
  ),
  _Tool(
    "a click on the drawing's empty part, where it is drawn, keeps it open",
    _filled,
    (c) {},
    (tester, s, m) async {
      await _tap(tester, s, s.drawn(const Offset(190, 95)));
      expect(s.c.vectorEditing, "e",
          reason: "a click on the drawing is not a click off it");
      expect(s.c.vectorShape, -1, reason: "nothing there to pick");
    },
  ),
  _Tool(
    "the pen, a point put down",
    _filled,
    (c) => c.vectorTool = VectorTool.pen,
    (tester, s, m) async {
      var at = s.drawn(const Offset(150, 90));
      await _tap(tester, s, at);
      var shapes = s.now.shapes!;
      expect(shapes, hasLength(3), reason: "a new shape, its first point");
      _close(s.drawn(shapes.last.paths.single.nodes.single.point), at,
          "the point put down");
    },
  ),
  _Tool(
    "the knife, cutting along the line drawn",
    _filled,
    (c) {
      c.vectorTool = VectorTool.knife;
      c.vectorKnifeGap = 0;
    },
    (tester, s, m) async {
      var from = s.drawn(const Offset(70, 5));
      var to = s.drawn(const Offset(70, 95));
      await _drag(tester, s, from, to - from);
      var cut = s.now.shapes![0];
      expect(partsOf(cut).length, greaterThan(1),
          reason: "the shape the knife was drawn across is cut");
      for (var run in cut.paths) {
        for (var n in run.nodes) {
          var p = n.point;
          if (p.dx == 40 || p.dx == 100) continue;
          expect((p.dx - 70).abs(), lessThan(_near),
              reason: "a point the cut made, on the knife's line: $p");
        }
      }
      expect(partsOf(s.now.shapes![1]).length, 1,
          reason: "the shape the knife missed is whole");
    },
  ),
  _Tool(
    "the quick fill, filling the area drawn under the pointer",
    _rings,
    (c) {
      c.vectorTool = VectorTool.pencil;
      c.vectorQuickFill = true;
      c.vectorPencilFill = const Color(0xFF00AA00);
    },
    (tester, s, m) async {
      var at = s.drawn(const Offset(70, 30));
      await _tap(tester, s, at);
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pumpAndSettle();
      var fills = [
        for (var shape in s.now.shapes!)
          if (shape.fill != null && shape.stroke == null) shape
      ];
      expect(fills, hasLength(1), reason: "the area under the pointer filled");
      var area = vectorShapePath(fills.single);
      expect(area.contains(s.inDrawing(at)), isTrue,
          reason: "filled where the pointer was");
      expect(area.contains(const Offset(160, 50)), isFalse,
          reason: "not the other ring");
    },
  ),
  _Tool(
    "a paste, set down and right as far as asked on the page",
    _filled,
    (c) {},
    (tester, s, m) async {
      s.c.pickVectorPoints({for (var n = 0; n < 4; n++) VectorPick(0, 0, n)});
      expect(s.c.copyVectorPoints(), isTrue);
      expect(s.c.pasteVectorPoints(), isTrue);
      await tester.pumpAndSettle();
      var pasted = s.now.shapes!.last.paths.single.nodes.first.point;
      var step = pasted - const Offset(40, 20);
      // Ten page units down and ten right: in the drawing's box (1.8 page
      // units a drawing unit), shrunk by what the frame grows it by, so
      // that the frame grows it back to ten.
      var grows = s.on.place.stretch;
      for (var along in [step.dx, step.dy]) {
        expect((along * 1.8 * grows - 10).abs(), lessThan(0.05),
            reason: "ten page units as the frame grows it: $step");
      }
      // Unsquashed, that is ten down and ten right as the drawing is
      // turned and slanted as it rests.
      if (!_squashed(m)) {
        var reach = (s.drawn(pasted) - s.drawn(const Offset(40, 20))).distance;
        var asked = s.now.boxFrame.apply(const Offset(10, 10)).distance;
        expect((reach - asked).abs(), lessThan(_near),
            reason: "as far on the page as asked: $reach, not $asked");
      }
    },
  ),
  _Tool(
    "a corner rounded by a drag, as far as the pointer went",
    _filled,
    (c) => c.vectorTool = VectorTool.corner,
    (tester, s, m) async {
      const corner = Offset(100, 20);
      var from = s.drawn(corner);
      var was = s.now.shapes![0];
      await _drag(tester, s, from, const Offset(18, 24));
      expect(s.now.shapes![0].paths.single.nodes.length,
          greaterThan(was.paths.single.nodes.length),
          reason: "the corner drawn under the press was rounded");
      var picks = s.c.vectorPicks;
      expect(picks, hasLength(2), reason: "the corner's two new points");
      var points = [for (var p in picks) vectorNodeAt(s.now, p)!.point];
      // Thirty page units, the pointer's travel: along each side in the
      // drawing's box, shrunk by what the frame grows it by.
      var grows = s.on.place.stretch;
      for (var p in points) {
        expect(((p - corner).distance * 1.8 * grows - 30).abs(), lessThan(0.6),
            reason: "cut back as far as the pointer went: $points");
      }
      // Unsquashed and unslanted, that is thirty along both sides as drawn.
      if (!_squashed(m) && !m.$1.startsWith("slanted")) {
        for (var p in points) {
          var r = (s.drawn(p) - from).distance;
          expect((r - 30).abs(), lessThan(0.6),
              reason: "along both sides on the page: $r");
        }
      }
    },
  ),
];

/// _art is a 60 by 72 drawing, a sprite's frame.
const _art = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 60 72">'
    '<path d="M10,10 L50,10 L50,62 L10,62 Z" fill="#ff0000"/></svg>';

/// _faceSpot is where the mouth is on the body, and _mouthTurn its turn.
const _faceSpot = Rect.fromLTWH(0.4, 0.4, 0.2, 0.2);
const _mouthTurn = 10.0;

/// _drawnOnSprite is [q], a point of part [partId]'s frame drawing (its
/// units, [view] its view box), where the painter draws it on sprite [e] on
/// [_midway] of [doc]: the part's box laid out in the sprite's, the drawing
/// fitted into it and turned with it, and the sprite's box laid on the
/// page.
Offset _drawnOnSprite(
    SpriteElement e, String partId, Rect view, Offset q, CanvasDocument doc) {
  var on = placeOnPage(e, _midway, doc, null);
  var part = partId == e.id ? e : e.layerById(partId)!;
  var spot = placedIn(part, on.box);
  var dst =
      (part.place == null ? spriteFit : spriteFitCentred)(view.size, spot);
  var p = dst.topLeft +
      Offset((q.dx - view.left) * dst.width / view.width,
          (q.dy - view.top) * dst.height / view.height);
  var turn = part.place == null ? 0.0 : turnedIn(part);
  p = BoxFrame(turn, 0, 0).place(p, spot.center);
  return on.place.place(p);
}

/// _drawnOnCanvas is [q], a point of drawing [v] in its units, where it is
/// drawn on the canvas at rest.
Offset _drawnOnCanvas(VectorElement v, Offset q) {
  var (kx, ky, by) = onCanvas(v);
  return v.boxFrame
      .place(Offset(q.dx * kx + by.dx, q.dy * ky + by.dy), v.bounds.center);
}

void main() {
  testWidgets(
      "a drawing is drawn at rest for its skeleton's building only by the "
      "stage building it", (tester) async {
    var c = CanvasController(_empty());
    addTearDown(c.dispose);
    var posed = _filled().copyWith(bones: const [
      VectorBone(id: "b", x: 40, y: 20, angle: 0, length: 30),
    ], pose: const BonePose(turns: {"b": 30}));
    c.addElement(posed);
    c.editVector("e");
    c.vectorTool = VectorTool.bones;
    c.vectorBoneRig = true;
    await tester.pumpWidget(canvasApp(
        SizedBox(width: 800, height: 600, child: CanvasStage(controller: c))));
    var painter = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((w) => w.painter)
        .whereType<StagePainter>()
        .single;
    expect(painter.inputs.live.atRest, "e",
        reason: "the stage building it draws it at rest");
    await tester.pumpWidget(const SizedBox());
    expect(identical(shownDrawing(posed), posed), isFalse,
        reason: "drawn anywhere else, it is posed");
  });

  Future<_Stage> open(WidgetTester tester, _Tool tool, _Motion motion) async {
    var (_, moved, loop) = motion;
    var c = CanvasController(_empty());
    addTearDown(c.dispose);
    var e = tool.make();
    e = e.rebase(moved(e.base));
    if (loop != null) e = e.copyWith(animation: ElementAnimation(loop: loop));
    c.addElement(e);
    c.frame = _midway;
    c.selectOnly("e");
    var key = GlobalKey<CanvasStageState>();
    const viewport = Size(1200, 1000);
    setTestScreen(tester, viewport);
    await tester.pumpWidget(canvasApp(SizedBox(
        width: viewport.width,
        height: viewport.height,
        child: CanvasStage(key: key, controller: c))));
    c.editVector("e");
    tool.open(c);
    await tester.pumpAndSettle();
    return _Stage(c, key.currentState!);
  }

  for (var tool in _tools) {
    group(tool.name, () {
      for (var motion in _motions) {
        testWidgets("works where the drawing is drawn, ${motion.$1}",
            (tester) async {
          var s = await open(tester, tool, motion);
          await tool.check(tester, s, motion);
        });
      }
    });
  }

  test(
      "a drawing at rest, upright or turned, is worked in the very numbers it "
      "always was", () {
    for (var turn in [0.0, 30.0]) {
      var e = _filled();
      e = e.rebase(e.base.copyWith(rotation: turn));
      var doc = _empty().addElement(e);
      var on = placeOnPage(e, _midway, doc, null);
      var drawn = VectorSpace(e, on.place, on.box);
      var rest = VectorSpace.atRest(e);
      // Worked as it always was: the drawing's box turned about its middle.
      var p = e.placement(e.bounds, e.viewBox);
      var c = e.bounds.center;
      var cos = math.cos(turn * math.pi / 180),
          sin = math.sin(turn * math.pi / 180);
      Offset was(Offset v) {
        var at = Offset(v.dx * p.sx + p.dx, v.dy * p.sy + p.dy) - c;
        return c + Offset(at.dx * cos - at.dy * sin, at.dx * sin + at.dy * cos);
      }

      for (var v in const [
        Offset(0, 0),
        Offset(37.5, 81.25),
        Offset(200, 100)
      ]) {
        expect(drawn.toCanvas(v), was(v));
        expect(rest.toCanvas(v), was(v));
        expect(drawn.toDrawing(was(v)), rest.toDrawing(was(v)));
      }
      expect(drawn.unitsPer, 1 / math.min(p.sx, p.sy));
    }
  });

  group("a sprite's frame drawn on the canvas", () {
    late Directory root;
    setUp(() {
      root = Directory.systemTemp.createTempSync("sprite_on_page");
      CanvasStorage.rootOverride = root.path;
      CanvasLibrary.resetForTest();
    });
    tearDown(() {
      CanvasStorage.rootOverride = null;
      root.deleteSync(recursive: true);
    });

    /// sprite is a 200 square body at (300, 300) drawn [motion], a mouth
    /// on its face turned [_mouthTurn], both drawn by [art].
    Future<CanvasController> sprite(_Motion motion) async {
      var art = await CanvasMedia.saveVector(utf8.encode(_art));
      var mouth = SpriteElement(const ElementBase(id: "mo", name: "Mouth"),
          vectorFrames: [art!],
          sheetW: 60,
          sheetH: 72,
          actions: const [
            SpriteAction("rest", frames: {
              SpriteFacing.front: [0]
            })
          ],
          action: "rest",
          place: _faceSpot,
          turn: _mouthTurn);
      var body = SpriteElement(
          motion.$2(const ElementBase(
              id: "s", x: 300, y: 300, width: 200, height: 200)),
          vectorFrames: [art],
          sheetW: 60,
          sheetH: 72,
          actions: const [
            SpriteAction("idle", frames: {
              SpriteFacing.front: [0]
            })
          ],
          action: "idle",
          layers: [mouth]);
      var c = CanvasController(_empty().addElement(body));
      c.frame = _midway;
      return c;
    }

    for (var motion in _motions) {
      if (motion.$3 != null) continue;
      for (var (what, part) in [("the body's", "s"), ("a mouth's", "mo")]) {
        test("$what frame opened is laid on the sprite as drawn, ${motion.$1}",
            () async {
          var c = await sprite(motion);
          addTearDown(c.dispose);
          var e = c.document.elementById("s") as SpriteElement;
          expect(await c.editSpriteFrame("s", part, 0), isNull);
          var v = c.document.elementById(c.spriteFrameEditing!.vector)
              as VectorElement;
          const view = Rect.fromLTWH(0, 0, 60, 72);
          for (var q in const [
            Offset(0, 0),
            Offset(60, 0),
            Offset(60, 72),
            Offset(0, 72),
            Offset(30, 36),
          ]) {
            _close(_drawnOnCanvas(v, q),
                _drawnOnSprite(e, part, view, q, c.document), "its point $q");
          }
        });
      }

      test(
          "a mouth's frame drawn on and moved is saved where it was drawn, "
          "${motion.$1}", () async {
        var c = await sprite(motion);
        addTearDown(c.dispose);
        expect(await c.editSpriteFrame("s", "mo", 0), isNull);
        var v = c.document.elementById(c.spriteFrameEditing!.vector)
            as VectorElement;
        // A stroke drawn on it, and the drawing moved on the page.
        const stroke = Offset(20, 30);
        v = v.copyWith(shapes: [
          ...v.shapes!,
          VectorShape(paths: const [
            VectorPath([VectorNode(20, 30), VectorNode(40, 50)])
          ], stroke: const Color(0xFF000000), strokeWidth: 2),
        ]);
        v = v.rebase(v.base.copyWith(x: v.x + 20, y: v.y + 10));
        c.replaceElement(v);
        var want = [
          for (var q in const [Offset(0, 0), Offset(60, 72), stroke])
            _drawnOnCanvas(v, q)
        ];
        await c.finishSpriteFrameEdit();
        var after = c.document.elementById("s") as SpriteElement;
        var mouth = after.layerById("mo")!;
        var saved = importSvg(utf8.decode((await CanvasMedia.load(
            MediaKind.vector, mouth.vectorFrames.first))!))!;
        for (var (i, q)
            in const [Offset(0, 0), Offset(60, 72), stroke].indexed) {
          _close(_drawnOnSprite(after, "mo", saved.viewBox, q, c.document),
              want[i], "its point $q, saved");
        }
      });

      test(
          "the body's only frame drawn on is saved where it was drawn, the "
          "sprite fitted to it, ${motion.$1}", () async {
        var c = await sprite(motion);
        addTearDown(c.dispose);
        expect(await c.editSpriteFrame("s", "s", 0), isNull);
        var v = c.document.elementById(c.spriteFrameEditing!.vector)
            as VectorElement;
        // A stroke drawn past the frame: the sprite is made to fit it.
        v = v.copyWith(shapes: [
          ...v.shapes!,
          VectorShape(paths: const [
            VectorPath([VectorNode(-20, 30), VectorNode(70, 80)])
          ], stroke: const Color(0xFF000000), strokeWidth: 2),
        ]);
        c.replaceElement(v);
        var want = [
          _drawnOnCanvas(v, const Offset(-20, 30)),
          _drawnOnCanvas(v, const Offset(70, 80)),
        ];
        await c.finishSpriteFrameEdit();
        var after = c.document.elementById("s") as SpriteElement;
        var saved = importSvg(utf8.decode((await CanvasMedia.load(
            MediaKind.vector, after.vectorFrames.first))!))!;
        var line = saved.shapes.firstWhere((s) => s.stroke != null);
        for (var (i, n) in line.paths.single.nodes.indexed) {
          _close(_drawnOnSprite(after, "s", saved.viewBox, n.point, c.document),
              want[i], "the stroke's point $i, saved");
        }
      });
    }
  });
}
