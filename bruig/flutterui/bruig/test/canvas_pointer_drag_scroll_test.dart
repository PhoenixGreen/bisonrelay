import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/pointer_drag_scroll.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/vector_layers.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/canvas_app.dart';
import 'support/canvas_sidebar_host.dart';

// canvas_pointer_drag_scroll_test.dart is one finger on the owner's Wacom pen
// display, which is a mouse: it scrolls the sidebar and the settings, up and
// down and across, and a click that wobbles is still a click. With the scroll
// views taking mouse drags, a drag began at one pixel and the vector tools
// took two clicks.

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Widget panel(
          {required VoidCallback onTap,
          VoidCallback? onDragged,
          required ScrollController down,
          required ScrollController across}) =>
      canvasApp(SizedBox(
        width: 300,
        height: 400,
        child: PointerDragScroll(
          child: ListView(controller: down, children: [
            SizedBox(
              height: 80,
              child: ListView(
                controller: across,
                scrollDirection: Axis.horizontal,
                children: [
                  for (var i = 0; i < 12; i++)
                    Padding(
                      padding: const EdgeInsets.all(4),
                      child: i == 0
                          ? TextButton(
                              key: const ValueKey("tool"),
                              onPressed: onTap,
                              child: const Text("Pen"))
                          : SizedBox(width: 70, child: Text("tile $i")),
                    ),
                ],
              ),
            ),
            Draggable<int>(
              key: const ValueKey("tile"),
              data: 1,
              onDragStarted: onDragged,
              feedback: const SizedBox(width: 20, height: 20),
              child: const SizedBox(height: 60, child: Text("drag me")),
            ),
            for (var i = 0; i < 30; i++)
              SizedBox(height: 40, child: Text("row $i")),
          ]),
        ),
      ));

  testWidgets("a click that wobbles is a click", (tester) async {
    var taps = 0;
    var down = ScrollController(), across = ScrollController();
    addTearDown(down.dispose);
    addTearDown(across.dispose);
    await tester
        .pumpWidget(panel(onTap: () => taps++, down: down, across: across));
    var g = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey("tool"))),
        kind: PointerDeviceKind.mouse);
    await g.moveBy(const Offset(3, 4));
    await tester.pump();
    await g.moveBy(const Offset(-2, 5));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(taps, 1, reason: "nine pixels of wobble: the button's");
    expect((down.offset, across.offset), (0.0, 0.0));
  });

  testWidgets("a mouse drag scrolls the list it is on, the way it goes",
      (tester) async {
    var down = ScrollController(), across = ScrollController();
    addTearDown(down.dispose);
    addTearDown(across.dispose);
    await tester.pumpWidget(panel(onTap: () {}, down: down, across: across));
    await tester.dragFrom(const Offset(150, 300), const Offset(0, -150),
        kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(down.offset, greaterThan(100), reason: "up and down: the panel");
    expect(across.offset, 0);
    down.jumpTo(0);
    await tester.pump();
    await tester.dragFrom(
        tester.getCenter(find.text("tile 3")), const Offset(-150, 0),
        kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(across.offset, greaterThan(100),
        reason: "across, on the row: the row");
    expect(down.offset, 0);
  });

  testWidgets("a tile dragged of its own is dragged, not scrolled",
      (tester) async {
    var dragged = 0;
    var down = ScrollController(), across = ScrollController();
    addTearDown(down.dispose);
    addTearDown(across.dispose);
    await tester.pumpWidget(panel(
        onTap: () {}, onDragged: () => dragged++, down: down, across: across));
    var g = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey("tile"))),
        kind: PointerDeviceKind.mouse);
    for (var i = 0; i < 10; i++) {
      await g.moveBy(const Offset(0, 15));
      await tester.pump();
    }
    await g.up();
    await tester.pumpAndSettle();
    expect(dragged, 1);
    expect(down.offset, 0);
  });

  // the owner's log: the Layers header read a picked layer past the end of the
  // drawing's shapes, as a deletion or an undo left the pick behind.
  testWidgets("a pick left past the drawing's shapes is no pick",
      (tester) async {
    VectorShape square(double at) =>
        VectorShape(fill: const Color(0xFF00AA00), paths: [
          VectorPath([
            VectorNode(at, 0),
            VectorNode(at + 10, 0),
            VectorNode(at + 10, 10),
            VectorNode(at, 10)
          ], closed: true)
        ]);
    var v = VectorElement(const ElementBase(id: "v", width: 100, height: 100),
        viewBox: const Rect.fromLTWH(0, 0, 100, 100),
        shapes: [for (var i = 0; i < 6; i++) square(i * 12.0)]);
    var c = CanvasController(const CanvasDocument().addElement(v));
    addTearDown(c.dispose);
    c.selectOnly("v");
    c.editVector("v");
    c.pickVectorShape(5);
    Widget list() => canvasApp(SizedBox(
        width: 300,
        child: SingleChildScrollView(
            child: VectorLayersList(
                controller: c,
                element: c.document.elementById("v") as VectorElement,
                onChanged: c.replaceElement))));
    await tester.pumpWidget(list());
    c.replaceElement(v.copyWith(shapes: v.shapes!.take(3).toList()));
    await tester.pumpWidget(list());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  // the owner: after one finger stopped taking clicks from the buttons, it stopped
  // scrolling the sidebar up and down: in the gaps between tiles no list
  // was found under it, and on the Add panel's tiles the tile took the drag.
  testWidgets(
      "one finger scrolls the real sidebar up and down, tiles and gaps alike",
      (tester) async {
    VectorShape square(double at) =>
        VectorShape(fill: const Color(0xFF00AA00), paths: [
          VectorPath([
            VectorNode(at, 0),
            VectorNode(at + 10, 0),
            VectorNode(at + 10, 10),
            VectorNode(at, 10)
          ], closed: true)
        ]);
    var c = CanvasController(const CanvasDocument().addElement(VectorElement(
        const ElementBase(id: "v", width: 100, height: 100),
        viewBox: const Rect.fromLTWH(0, 0, 100, 100),
        shapes: [for (var i = 0; i < 6; i++) square(i * 12.0)])));
    addTearDown(c.dispose);
    c.selectOnly("v");
    setTestScreen(tester, const Size(360, 900));
    await tester.pumpWidget(
        canvasApp(SizedBox(width: 340, height: 880, child: designSidebar(c))));
    await tester.pumpAndSettle();
    ScrollPosition list(String label) {
      var at = tester.getCenter(find.text(label).first);
      return tester
          .stateList<ScrollableState>(find.byType(Scrollable))
          .where((s) =>
              s.widget.axisDirection == AxisDirection.down &&
              s.position.maxScrollExtent > 0)
          .firstWhere((s) {
        var b = s.context.findRenderObject() as RenderBox;
        return (b.localToGlobal(Offset.zero) & b.size).contains(at);
      }).position;
    }

    // The Add panel: on a tile, and beside one.
    var add = list("Line");
    var tile = tester.getCenter(find.text("Line").first);
    await tester.dragFrom(tile, const Offset(0, -60),
        kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(add.pixels, greaterThan(30),
        reason: "up and down on a tile scrolls its list");
    // The selection's settings.
    var settings = list("Layers");
    await tester.dragFrom(
        tester.getCenter(find.text("Layers").first) + const Offset(0, 40),
        const Offset(0, -100),
        kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(settings.pixels, greaterThan(50));
    expect(tester.takeException(), isNull);
  });

  testWidgets("an Add tile carried sideways is carried, not scrolled",
      (tester) async {
    var c = CanvasController(const CanvasDocument());
    addTearDown(c.dispose);
    setTestScreen(tester, const Size(360, 900));
    await tester.pumpWidget(
        canvasApp(SizedBox(width: 340, height: 880, child: designSidebar(c))));
    await tester.pumpAndSettle();
    var g = await tester.startGesture(tester.getCenter(find.text("Line").first),
        kind: PointerDeviceKind.mouse);
    for (var i = 0; i < 6; i++) {
      await g.moveBy(const Offset(12, 2));
      await tester.pump();
    }
    expect(find.text("Line"), findsNWidgets(2),
        reason: "the tile and the one carried");
    await g.up();
    await tester.pumpAndSettle();
  });
}
