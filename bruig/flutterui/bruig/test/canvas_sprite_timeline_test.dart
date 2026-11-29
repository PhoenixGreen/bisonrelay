import 'support/canvas_app.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_cues.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
import 'package:bruig/plugin_system/canvas/model/lip_sync.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/timeline/canvas_timeline.dart';
import 'package:bruig/plugin_system/canvas/ui/timeline/sprite_timeline.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_sprite_timeline_test.dart is a selected sprite's cues on the
// timeline: a block per animation, dragged to move its cue (snapping to a
// word), double-clicked to take it off; its mouths and the words said.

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

void main() {
  test("each animation runs from its cue to the next", () {
    expect(cueSpans(_sprite(), 240).map((s) => (s.from, s.to, s.action, s.cue)),
        [(0, 48, "idle", -1), (48, 120, "angry", 0), (120, 240, "happy", 1)]);
    var lanes = spriteLanesOf(_sprite(), words: true);
    expect(lanes.map((l) => l.kind), ["words", "cues", "cues", "mouth"]);
  });

  testWidgets("a block dragged moves its cue onto a word, one undo; a double-click takes it off", (tester) async {
    setTestScreen(tester, const Size(1200, 800));
    var c = CanvasController(CanvasDocument(frames: 240, frameRate: 24, elements: [_sprite()], words: const [
      SpokenWord(text: "Exactly", frame: 72, end: 84, from: "voice:v"),
    ]));
    addTearDown(c.dispose);
    c.selectOnly("s");
    await tester.pumpWidget(canvasApp(
        Align(alignment: Alignment.bottomCenter, child: CanvasTimeline(controller: c, showBar: true, height: 400))));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey("spriteCueLanes")), findsOneWidget);
    SpriteElement get() => c.document.elementById("s") as SpriteElement;
    var box = tester.getRect(find.byKey(const ValueKey("spriteCueLanesPaint")));
    Offset at(num frame, int row) =>
        Offset(box.left + box.width * frame / 240, box.top + spriteLaneHeight * row + spriteLaneHeight / 2);
    // The angry block, taken at its start, dropped near the word's start.
    var g = await tester.startGesture(at(50, 1));
    await g.moveBy(const Offset(10, 0));
    await tester.pump();
    await g.moveTo(at(73, 1));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(get().cues.first.frame, 72, reason: "moved, and snapped onto the word");
    c.undo();
    expect(get().cues.first.frame, 48, reason: "one undo step");
    await tester.pumpAndSettle();
    // Dragged past the next cue, it stops short of it.
    g = await tester.startGesture(at(50, 1));
    await g.moveBy(const Offset(10, 0));
    await tester.pump();
    await g.moveTo(at(200, 1));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(get().cues.first.frame, 119);
    // A double-click on the happy block takes its cue off.
    await tester.tapAt(at(180, 1));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(at(180, 1));
    await tester.pumpAndSettle();
    expect(get().cues.map((c) => c.action), ["angry"]);
  });

  testWidgets("unselected, or with no animations, no lanes", (tester) async {
    setTestScreen(tester, const Size(1200, 800));
    var c = CanvasController(CanvasDocument(frames: 240, elements: [_sprite()]));
    addTearDown(c.dispose);
    await tester.pumpWidget(canvasApp(
        Align(alignment: Alignment.bottomCenter, child: CanvasTimeline(controller: c, showBar: true, height: 400))));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey("spriteCueLanes")), findsNothing);
  });
}
