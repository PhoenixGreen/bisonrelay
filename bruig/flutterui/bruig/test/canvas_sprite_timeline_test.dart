import 'support/canvas_app.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_cues.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
import 'package:bruig/plugin_system/canvas/model/lip_sync.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/element_panel.dart';
import 'package:bruig/plugin_system/canvas/ui/timeline/canvas_timeline.dart';
import 'package:bruig/plugin_system/canvas/ui/timeline/sprite_timeline.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_sprite_timeline_test.dart is the lanes under an element's row: its
// keyed movement as a Moves clip (moved and stretched whole; its keys are the
// Chain's), and a sprite's poses (a block per animation, dragged to move its
// cue onto a word, double-clicked to take it off), layers and lip sync.

SpriteElement _sprite() => const SpriteElement(
      ElementBase(id: "s", name: "Stakey"),
      sheet: "x",
      sheetW: 40,
      sheetH: 10,
      columns: 4,
      actions: [SpriteAction("idle"), SpriteAction("angry"), SpriteAction("happy")],
      action: "idle",
      cues: [(frame: 48, action: "angry", facing: null), (frame: 120, action: "happy", facing: null)],
      layers: [
        SpriteElement(ElementBase(id: "m", name: "Mouth"),
            sheet: "y",
            actions: [SpriteAction("rest"), SpriteAction("open")],
            action: "rest",
            mouths: {MouthShape.rest: "rest", MouthShape.open: "open"},
            spoken: [(frame: 20, shape: MouthShape.open), (frame: 30, shape: MouthShape.rest)]),
      ],
    );

ShapeElement _walker() => ShapeElement(ElementBase(
    id: "w",
    name: "Walker",
    track: ElementTrack(const [Keyframe(frame: 24, dx: -300), Keyframe(frame: 72), Keyframe(frame: 96, dy: 20)])));

void main() {
  test("each animation runs from its cue to the next; a sprite's lanes", () {
    expect(cueSpans(_sprite(), 240).map((s) => (s.from, s.to, s.action, s.cue)),
        [(0, 48, "idle", -1), (48, 120, "angry", 0), (120, 240, "happy", 1)]);
    expect(partLanesOf(_sprite()).map((l) => (l.kind, l.label)), [("cues", "Poses"), ("mouth", "Lip sync")],
        reason: "the mouth layer's own animations are the lip sync's, not a lane of poses");
    expect(partLanesOf(_sprite(), folded: true).single.label, "Poses");
    expect(partLanesOf(_walker()).single.kind, "moves");
    expect(hasPartLanes(ShapeElement(const ElementBase(id: "still"))), isFalse);
  });

  test("keyed movement: its span, the Motion summary, retimed whole", () {
    expect(elementKeyedSpan(_walker()), (from: 24, to: 96, keys: 3));
    expect(motionSaid(_walker()), "Moves · 3 keys", reason: "not Still");
    var c = CanvasController(CanvasDocument(frames: 240, elements: [_walker()]));
    addTearDown(c.dispose);
    c.retimeKeys("w", 24, 96, 48, 192);
    expect(c.document.elementById("w")!.track!.keys.map((k) => k.frame), [48, 144, 192], reason: "twice as long");
    expect(c.document.elementById("w")!.track!.keys.first.dx, -300, reason: "the same moves");
  });

  Future<CanvasController> show(WidgetTester tester, List<CanvasElement> elements) async {
    setTestScreen(tester, const Size(1200, 800));
    var c = CanvasController(CanvasDocument(frames: 240, frameRate: 24, elements: elements, words: const [
      SpokenWord(text: "Exactly", frame: 72, end: 84, from: "voice:v"),
    ]));
    addTearDown(c.dispose);
    await tester.pumpWidget(canvasApp(
        Align(alignment: Alignment.bottomCenter, child: CanvasTimeline(controller: c, showBar: true, height: 400))));
    await tester.pumpAndSettle();
    return c;
  }

  testWidgets("a sprite's poses under its row, picked or not: moved onto a word, one undo; double-click takes one off",
      (tester) async {
    var c = await show(tester, [_sprite()]);
    expect(find.byKey(const ValueKey("partLanes-s")), findsOneWidget, reason: "shown without picking it");
    SpriteElement get() => c.document.elementById("s") as SpriteElement;
    var box = tester.getRect(find.byKey(const ValueKey("partLanesPaint-s")));
    Offset at(num frame, int row) =>
        Offset(box.left + box.width * frame / 240, box.top + spriteLaneHeight * row + spriteLaneHeight / 2);
    var g = await tester.startGesture(at(50, 0));
    await g.moveBy(const Offset(10, 0));
    await tester.pump();
    await g.moveTo(at(73, 0));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(get().cues.first.frame, 72, reason: "moved, and snapped onto the word");
    c.undo();
    expect(get().cues.first.frame, 48, reason: "one undo step");
    await tester.pumpAndSettle();
    await tester.tapAt(at(180, 0));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(at(180, 0));
    await tester.pumpAndSettle();
    expect(get().cues.map((c) => c.action), ["angry"]);
  });

  testWidgets("keyed movement is a Moves clip: dragged it moves, stretched it retimes; one undo each",
      (tester) async {
    var c = await show(tester, [_walker()]);
    expect(find.byKey(const ValueKey("partLanes-w")), findsOneWidget);
    List<int> frames() => [for (var k in c.document.elementById("w")!.track!.keys) k.frame];
    var box = tester.getRect(find.byKey(const ValueKey("partLanesPaint-w")));
    Offset at(num frame) => Offset(box.left + box.width * frame / 240, box.top + spriteLaneHeight / 2);
    Future<void> drag(num from, num to) async {
      var g = await tester.startGesture(at(from));
      await g.moveBy(const Offset(10, 0));
      await tester.pump();
      await g.moveTo(at(to));
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();
    }

    await drag(60, 84);
    expect(frames(), [48, 96, 120], reason: "the whole movement 24 frames later");
    c.undo();
    expect(frames(), [24, 72, 96]);
    await tester.pumpAndSettle();
    await drag(96, 168);
    expect(frames(), [24, 120, 168], reason: "stretched by its end, in proportion");
  });

  testWidgets("a pose block clicked: its dropdown makes it another, splits it, takes it off; edges and Alt-drag",
      (tester) async {
    var c = await show(tester, [_sprite()]);
    SpriteElement get() => c.document.elementById("s") as SpriteElement;
    var box = tester.getRect(find.byKey(const ValueKey("partLanesPaint-s")));
    Offset at(num frame) => Offset(box.left + box.width * frame / 240, box.top + spriteLaneHeight / 2);
    Future<void> menu(num frame, String item) async {
      await tester.tapAt(at(frame));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey("poseMenu-$item")));
      await tester.pumpAndSettle();
    }

    // The angry block made happy.
    await menu(80, "happy");
    expect(get().cues.first.action, "happy");
    c.undo();
    expect(get().cues.first.action, "angry", reason: "one undo step");
    await tester.pumpAndSettle();
    // The opening stretch made angry: the animation it is set to.
    await menu(20, "angry");
    expect(get().action, "angry");
    // Split at the frame clicked, then the new half removed.
    await menu(100, "split");
    expect(get().cues.map((c) => (c.frame, c.action)), [(48, "angry"), (100, "angry"), (120, "happy")]);
    await menu(105, "remove");
    expect(get().cues.length, 2);
    // Taken by its right edge, the angry block ends later: happy starts at 150.
    var g = await tester.startGesture(at(120) - const Offset(2, 0));
    await g.moveBy(const Offset(-10, 0));
    await tester.pump();
    await g.moveTo(at(150));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(get().cues.map((c) => c.frame), [48, 150]);
    // Alt-dragged, a copy goes where it is dropped; the pose stays.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    g = await tester.startGesture(at(60));
    await g.moveBy(const Offset(10, 0));
    await tester.pump();
    await g.moveTo(at(100));
    await tester.pump();
    await g.up();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(get().cues.map((c) => (c.frame, c.action)), [(48, "angry"), (88, "angry"), (150, "happy")]);
  });
}
