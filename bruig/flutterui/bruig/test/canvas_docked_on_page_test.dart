import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_geometry.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_guides.dart';
import 'package:bruig/plugin_system/canvas/model/elements/layout_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/layout_geometry.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/layout_painter.dart';
import 'package:bruig/plugin_system/canvas/render/motion_document.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/canvas_stage.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/stage_geometry.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/stage_hit_test.dart';

import 'support/canvas_app.dart';

// canvas_docked_on_page_test.dart is an element docked in a Layout's cell on
// a frame where the layout is drawn away from where it rests: moved by its
// keys or a clip, turned or sized by its keys about a corner, or turned by
// its loop. What is docked is drawn in its cell's place, carried as the
// layout is, on top of its own motion; so its ink stays in the cell as the
// cell is drawn, and is not cut by a cell that has moved off it. Its press,
// its selection box, a corner pulled and a move all work on it there, and
// each drag is one undo step. The layout at rest is the control: a docked
// element has always been drawn and worked on right there. Each is checked
// in a Panels cell and in a Free cell, the docked element at rest and moved
// by its own keys.

const _page = 300;
const _orange = Color(0xFFFFA726);

/// _midway is the frame each is drawn on: half-way through its keys and its
/// clip.
const _midway = 12;

/// _near is how close, in document units, what is drawn must come to where
/// it should be.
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

const _layoutBase = ElementBase(id: "L", x: 40, y: 60, width: 180, height: 120);

/// _LayoutMotion is one way the layout is laid out on [_midway], and whether
/// it leaves the layout where it rests (the control).
typedef _LayoutMotion = (String, ElementBase, bool);

final List<_LayoutMotion> _layoutMotions = [
  ("at rest", _layoutBase, true),
  (
    "moved by its keys",
    _keyed(_layoutBase, const Keyframe(frame: 0, dx: 60, dy: 30)),
    false
  ),
  ("moved by a clip", _layoutBase.copyWith(motion: _clip(60, 30)), false),
  (
    "turned by its keys about its corner",
    _keyed(_layoutBase.copyWith(anchorX: 0, anchorY: 0),
        const Keyframe(frame: 0, rotate: 50)),
    false
  ),
  (
    "sized by its keys about its corner",
    _keyed(_layoutBase.copyWith(anchorX: 0, anchorY: 0),
        const Keyframe(frame: 0, scale: 1.6)),
    false
  ),
  (
    // A layout has no loop of its own to choose; its loop's turn keyed is
    // what a loop lays on any element.
    "turned by its loop",
    _keyed(_layoutBase,
        const Keyframe(frame: 0, values: {KeyframeChannel.loopTurn: 90})),
    false
  ),
];

/// _Cell is a layout with the cell an element is docked in, and the docked
/// element's resting box inside it.
typedef _Cell = (String, LayoutElement Function(ElementBase), String, Rect);

final List<_Cell> _cells = [
  (
    "a Panels cell",
    (b) => LayoutElement(b,
        root: const LayoutNode.cut(
            vertical: true, a: LayoutNode.leaf("a"), b: LayoutNode.leaf("b")),
        cells: const [LayoutCell(id: "a"), LayoutCell(id: "b")],
        gutter: 10,
        rowGutter: 10,
        cellStyle: const BoxSpec()),
    "b",
    const Rect.fromLTWH(145, 80, 60, 80),
  ),
  (
    "a Free cell",
    (b) => LayoutElement(b,
        mode: LayoutMode.free,
        cells: const [
          LayoutCell(id: "f", x: 0.5, y: 0.15, width: 0.4, height: 0.7)
        ],
        cellStyle: const BoxSpec()),
    "f",
    const Rect.fromLTWH(140, 90, 48, 56),
  ),
];

/// _owns is the docked element's own motion: none, or moved by its keys.
final List<(String, ElementBase Function(ElementBase))> _owns = [
  ("at rest", (b) => b),
  (
    "moved by its own keys",
    (b) => _keyed(b, const Keyframe(frame: 0, dx: 16, dy: 0))
  ),
];

CanvasDocument _pageOf(List<CanvasElement> elements) => CanvasDocument(
    size: const CanvasSize(width: _page, ratio: CanvasRatio.square),
    elements: elements,
    frames: 48,
    frameRate: 12,
    guides: const CanvasGuides(snap: false));

/// _drawnAt is [p], a point of [e]'s box, where it should be drawn on
/// [_midway] of [doc]: laid out by its own pose, then carried as its layout
/// is carried from where it rests to where it is drawn on that frame. Worked
/// out here from the poses, not asked of placeOnPage, which is under test.
Offset _drawnAt(CanvasDocument doc, CanvasElement e, Offset p) {
  var own = e.placedIn(e.bounds, poseWithMotion(e, _midway, doc));
  var l = doc.elementById("L")!;
  var now = l.placedIn(l.bounds, poseWithMotion(l, _midway, doc));
  var rest = l.placedBy(Keyframe.rest);
  return now.place(rest.unplace(own.place(p)));
}

/// _share is the point [f] of the way across and down [box].
Offset _share(Rect box, Offset f) =>
    Offset(box.left + box.width * f.dx, box.top + box.height * f.dy);

/// _inside are points well inside [e]'s box, [e] where it is drawn.
List<Offset> _inside(CanvasDocument doc, CanvasElement e) => [
      for (var y = 0.15; y < 0.9; y += 0.14)
        for (var x = 0.15; x < 0.9; x += 0.14)
          _drawnAt(doc, e, _share(e.bounds, Offset(x, y))),
    ];

/// _Ink is a page as drawn, to ask which pixels are inked.
class _Ink {
  final Uint8List rgba;
  _Ink(this.rgba);

  bool at(int x, int y) {
    if (x < 0 || y < 0 || x >= _page || y >= _page) return false;
    var i = (y * _page + x) * 4;
    var d = 0;
    for (var c = 0; c < 3; c++) {
      d += (rgba[i + c] - rgba[c]).abs();
    }
    return d > 90;
  }

  bool atPoint(Offset p) => at(p.dx.floor(), p.dy.floor());

  /// solid is the centre of every inked pixel whose four neighbours are
  /// inked too: the ink less its softened edge.
  List<Offset> get solid => [
        for (var y = 0; y < _page; y++)
          for (var x = 0; x < _page; x++)
            if (at(x, y) &&
                at(x - 1, y) &&
                at(x + 1, y) &&
                at(x, y - 1) &&
                at(x, y + 1))
              Offset(x + 0.5, y + 0.5),
      ];
}

Future<_Ink> _drawAt(CanvasDocument doc) async {
  var recorder = ui.PictureRecorder();
  paintCanvasDocument(ui.Canvas(recorder), doc, frame: _midway);
  var image = await recorder.endRecording().toImage(_page, _page);
  var data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  image.dispose();
  return _Ink(data!.buffer.asUint8List());
}

/// _Stage is a controller on a real stage, and the way between the page and
/// the stage's points.
class _Stage {
  final CanvasController c;
  final CanvasStageState stage;
  _Stage(this.c, this.stage);

  double get scale => stage.pageRect.width / _page;
  Offset toScreen(Offset doc) => stage.toStagePoint(doc);
  Offset toDoc(Offset screen) =>
      (screen - stage.toStagePoint(Offset.zero)) / scale;
  CanvasElement get now => c.document.elementById("e")!;
}

Future<_Stage> _open(WidgetTester tester, CanvasDocument doc) async {
  var c = CanvasController(doc);
  addTearDown(c.dispose);
  c.frame = _midway;
  c.selectOnly("e");
  var key = GlobalKey<CanvasStageState>();
  const viewport = Size(800, 600);
  setTestScreen(tester, viewport);
  await tester.pumpWidget(canvasApp(SizedBox(
      width: viewport.width,
      height: viewport.height,
      child: CanvasStage(key: key, controller: c))));
  await tester.pumpAndSettle();
  return _Stage(c, key.currentState!);
}

/// _drag presses at [from] on the page and takes the pointer [by], in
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

/// _undone undoes the drag once and expects the document as it was.
void _undone(_Stage s, CanvasElement was) {
  s.c.undo();
  expect(s.now, was, reason: "one undo puts it back");
  expect(s.c.canUndo, isFalse, reason: "and it was one step");
}

String _n(double v) => v.toStringAsFixed(1);

void main() {
  test(
      "a layout moved where it rests takes what is docked in it along once, "
      "its motion carrying it on top", () {
    var layout = _cells.first.$2(_layoutMotions[1].$2);
    var e = ShapeElement(
        const ElementBase(
            id: "e", x: 145, y: 80, width: 60, height: 80, dock: "L:b"),
        fill: _orange);
    var c = CanvasController(_pageOf([layout, e]));
    addTearDown(c.dispose);
    var was = _drawnAt(c.document, e, e.bounds.topLeft);
    c.replaceElement(layout.withBase(x: layout.x + 20, y: layout.y + 10));
    var now = c.document.elementById("e")!;
    expect(now.bounds.topLeft, const Offset(165, 90),
        reason: "its resting box moved with the layout's");
    var drawn = placeOnPage(now, _midway, c.document, null)
        .place
        .place(now.bounds.topLeft);
    expect((drawn - (was + const Offset(20, 10))).distance, lessThan(1e-9),
        reason: "drawn as far again as the layout was moved, no further");
  });

  for (var (motion, layoutBase, _) in _layoutMotions) {
    for (var (cellName, makeLayout, cellId, rest) in _cells) {
      for (var (own, ownMotion) in _owns) {
        var layout = makeLayout(layoutBase);
        var e = ShapeElement(
            ownMotion(ElementBase(
                id: "e",
                x: rest.left,
                y: rest.top,
                width: rest.width,
                height: rest.height,
                dock: "L:$cellId")),
            fill: _orange);
        var doc = _pageOf([layout, e]);
        var name = "docked in $cellName of a layout $motion, itself $own";

        test("$name: its ink is in its cell as drawn, carried with it",
            () async {
          var ink = await _drawAt(doc);
          var cell = layoutPlaceOf(layout, layout.bounds, cellId)!;
          var drawnCell =
              layoutFrameAt(layout, _midway, doc).pathOnPage(cell.path);
          var solid = ink.solid;
          var stray = [
            for (var p in solid)
              if (!drawnCell.contains(p)) p
          ];
          expect(stray, isEmpty,
              reason: "${stray.length} inked pixels outside the cell as "
                  "drawn, the first ${stray.take(3).toList()}");
          var bare = [
            for (var p in _inside(doc, e))
              if (!ink.atPoint(p)) p
          ];
          expect(bare, isEmpty,
              reason: "${bare.length} of ${_inside(doc, e).length} points "
                  "inside it where it is carried are not inked, the first "
                  "${bare.take(3).toList()}");
        });

        test("$name: it is pressed where it is drawn", () {
          var hits = StageHitTest(document: doc, frame: _midway, scale: 1);
          var missed = [
            for (var p in _inside(doc, e))
              if (!hits.contains(e, p)) p
          ];
          expect(missed, isEmpty,
              reason: "${missed.length} points of it as drawn not pressed, "
                  "the first ${missed.take(3).toList()}");
        });

        testWidgets("$name: its selection box is on it as drawn",
            (tester) async {
          var s = await _open(tester, doc);
          var corners = [
            for (var (h, f) in [
              (StageHandle.topLeft, const Offset(0, 0)),
              (StageHandle.topRight, const Offset(1, 0)),
              (StageHandle.bottomRight, const Offset(1, 1)),
              (StageHandle.bottomLeft, const Offset(0, 1)),
            ])
              (
                h,
                s.toDoc(s.stage.handleAt(h)),
                _drawnAt(doc, e, _share(e.bounds, f))
              ),
          ];
          for (var (h, got, want) in corners) {
            expect((got - want).distance, lessThan(_near),
                reason: "$h at $got, drawn at $want");
          }
        });

        testWidgets(
            "$name: a corner pulled keeps the opposite one where it is drawn "
            "and goes under the pointer, in one undo step", (tester) async {
          var s = await _open(tester, doc);
          var heldWas = _drawnAt(doc, e, e.bounds.topLeft);
          var from = _drawnAt(doc, e, e.bounds.bottomRight);
          var by =
              _drawnAt(doc, e, _share(e.bounds, const Offset(1.2, 1.1))) - from;
          var pointer = from + by;
          await _drag(tester, s, from, by);
          var now = s.now;
          expect(now.width, greaterThan(e.width + 5), reason: "it was resized");
          var drift =
              (_drawnAt(s.c.document, now, now.bounds.topLeft) - heldWas)
                  .distance;
          var off =
              (_drawnAt(s.c.document, now, now.bounds.bottomRight) - pointer)
                  .distance;
          expect(math.max(drift, off), lessThan(_near),
              reason: "the held corner drifts ${_n(drift)}, the pulled one "
                  "is ${_n(off)} off the pointer");
          expect(now.base.dock, e.base.dock, reason: "still docked");
          expect(s.c.document.elementById("L"), layout,
              reason: "the element was resized, not its layout");
          _undone(s, e);
        });

        testWidgets(
            "$name: moved, what is drawn goes as far as the pointer, in one "
            "undo step", (tester) async {
          var s = await _open(tester, doc);
          var middle = const Offset(0.5, 0.5);
          var from = _drawnAt(doc, e, _share(e.bounds, middle));
          const by = Offset(14, -9);
          await _drag(tester, s, from, by);
          expect(s.c.document.elementById("L"), layout,
              reason: "the element was moved, not its layout");
          var now = s.now;
          var landed = _drawnAt(s.c.document, now, _share(now.bounds, middle));
          expect((landed - (from + by)).distance, lessThan(_near),
              reason: "its middle lands at $landed, the pointer at "
                  "${from + by}");
          _undone(s, e);
        });

        testWidgets(
            "$name: nudged by the arrow keys, what is drawn goes the way each "
            "points", (tester) async {
          var s = await _open(tester, doc);
          var middle = const Offset(0.5, 0.5);
          var from = _drawnAt(doc, e, _share(e.bounds, middle));
          // A press on it gives the canvas the keyboard.
          await tester.tapAt(s.toScreen(from));
          await tester.pumpAndSettle();
          expect(s.c.selection, {"e"});
          Offset drawn() =>
              _drawnAt(s.c.document, s.now, _share(s.now.bounds, middle));
          for (var (key, way) in const [
            (LogicalKeyboardKey.arrowRight, Offset(1, 0)),
            (LogicalKeyboardKey.arrowDown, Offset(1, 1)),
            (LogicalKeyboardKey.arrowLeft, Offset(0, 1)),
            (LogicalKeyboardKey.arrowUp, Offset(0, 0)),
          ]) {
            await tester.sendKeyEvent(key);
            await tester.pumpAndSettle();
            expect((drawn() - (from + way)).distance, lessThan(0.01),
                reason: "after $key its middle is drawn at ${drawn()}, "
                    "${from + way} wanted");
          }
          expect(s.c.document.elementById("L"), layout,
              reason: "the element was moved, not its layout");
        });
      }
    }
  }
}
