import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_geometry.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_guides.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/canvas_stage.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/stage_geometry.dart';

import 'support/canvas_app.dart';

// canvas_gesture_keys_test.dart is the page's keys while a gesture is under
// way on the stage: a move, a resize and a turn of the selection, each
// with Undo, Redo, an arrow, Delete or Escape pressed half-way through.
// None of the keys does anything while the gesture goes on, so the drag
// ends where it would have and is one undo step; Escape alone cancels the
// gesture, putting back what it changed, and does nothing else: the
// selection stays, and the rest of the press moves nothing.

const _page = 300;

const _shape = ShapeElement(
    ElementBase(id: "e", x: 100, y: 100, width: 80, height: 60),
    fill: Color(0xFFFFA726));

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

  CanvasElement? get now => c.document.elementById("e");
}

Future<_Stage> _open(WidgetTester tester) async {
  var c = CanvasController(CanvasDocument(
      size: const CanvasSize(width: _page, ratio: CanvasRatio.square),
      elements: const [_shape],
      frames: 48,
      guides: const CanvasGuides(snap: false)));
  addTearDown(c.dispose);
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

/// _Gesture is one of the selection's drags: its name and where on the page
/// it is pressed.
typedef _Gesture = (String, Offset Function(_Stage s));

final List<_Gesture> _gestures = [
  ("a move", (s) => const Offset(140, 130)),
  ("a resize", (s) => s.toDoc(s.stage.handleAt(StageHandle.bottomRight))),
  ("a turn", (s) => s.toDoc(s.stage.handleAt(StageHandle.rotate))),
];

const _by = Offset(30, 20);

/// _key is one of the keys pressed half-way: its name and the pressing.
typedef _Key = (String, Future<void> Function(WidgetTester tester));

Future<void> _withCommand(WidgetTester tester, LogicalKeyboardKey key,
    {bool shift = false}) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
}

final List<_Key> _keys = [
  ("Undo", (t) => _withCommand(t, LogicalKeyboardKey.keyZ)),
  ("Redo", (t) => _withCommand(t, LogicalKeyboardKey.keyZ, shift: true)),
  ("an arrow", (t) => t.sendKeyEvent(LogicalKeyboardKey.arrowRight)),
  ("Delete", (t) => t.sendKeyEvent(LogicalKeyboardKey.delete)),
];

/// _dragWith takes [gesture] [_by] in two steps, with [between] done after
/// the first, and answers the element as it stood just before and just
/// after [between].
Future<(CanvasElement?, CanvasElement?)> _dragWith(
    WidgetTester tester, _Stage s, _Gesture gesture,
    [Future<void> Function()? between]) async {
  var g = await tester.startGesture(s.toScreen(gesture.$2(s)));
  await tester.pump();
  await g.moveBy(_by * s.scale / 2);
  await tester.pump();
  var before = s.now;
  if (between != null) await between();
  await tester.pump();
  var after = s.now;
  await g.moveBy(_by * s.scale / 2);
  await tester.pump();
  await g.up();
  await tester.pumpAndSettle();
  return (before, after);
}

/// _plainly is where [gesture] leaves the element with no key pressed.
Future<CanvasElement?> _plainly(WidgetTester tester, _Gesture gesture) async {
  var s = await _open(tester);
  await _dragWith(tester, s, gesture);
  return s.now;
}

/// _saved is [e] as it is written down, to compare two elements by.
Map<String, dynamic>? _saved(CanvasElement? e) => e?.toJson();

void main() {
  for (var gesture in _gestures) {
    group("during ${gesture.$1}", () {
      for (var (name, press) in _keys) {
        testWidgets("$name does nothing, and the drag is one undo step",
            (tester) async {
          var plain = await _plainly(tester, gesture);
          var s = await _open(tester);
          // Something to redo, so Redo has a step it could take.
          s.c.replaceElement(_shape.withBase(x: 120));
          s.c.undo();
          expect(s.c.canRedo, isTrue);

          var redoable = false;
          var (before, after) = await _dragWith(tester, s, gesture, () async {
            await press(tester);
            redoable = s.c.canRedo;
          });
          expect(redoable, isTrue,
              reason: "$name left the history as it was mid-drag");
          expect(_saved(before), isNot(_saved(_shape)),
              reason: "the drag was under way");
          expect(_saved(after), _saved(before),
              reason: "$name changed nothing mid-drag");
          expect(_saved(s.now), _saved(plain),
              reason: "the drag ends where it would have");
          expect(s.c.selection, {"e"});
          s.c.undo();
          expect(_saved(s.now), _saved(_shape),
              reason: "one undo puts it back");
          expect(s.c.canUndo, isFalse, reason: "and it was one step");
        });
      }

      testWidgets(
          "Escape cancels it, putting back what it changed, and does "
          "nothing else", (tester) async {
        var s = await _open(tester);
        var (before, after) = await _dragWith(tester, s, gesture, () async {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          expect(s.stage.gestureUnderWay, isFalse,
              reason: "the gesture is over");
        });
        expect(_saved(before), isNot(_saved(_shape)),
            reason: "the drag was under way");
        expect(_saved(after), _saved(_shape), reason: "Escape put it back");
        expect(_saved(s.now), _saved(_shape),
            reason: "the rest of the press moved nothing");
        expect(s.c.selection, {"e"}, reason: "the selection stays");
        expect(s.c.canUndo, isFalse, reason: "no undo step is left");
      });
    });
  }
}
