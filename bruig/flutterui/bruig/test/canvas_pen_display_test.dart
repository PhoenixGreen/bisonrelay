import 'dart:math' as math;

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/sprite_frame_bounds.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/sprite_settings.dart'
    show SpriteFrameThumb;
import 'package:bruig/plugin_system/canvas/ui/sidebar/cast_panel.dart';
import 'package:bruig/plugin_system/canvas/ui/sidebar/settings_panel.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/canvas_stage.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/canvas_app.dart';

// canvas_pen_display_test.dart is the owner's Wacom pen display (2026-12-02), and
// the frame tiles he drew on it in a dark pencil on a dark theme.
//
// Two fingers on the display's glass arrive as runs of small scrolls, not as
// a trackpad's pan: each zoomed the view a tenth, so a slide ran it down to
// its smallest in a moment, and a sideways slide zoomed in. A pinch worked
// its zoom out from where the fingers landed, over the scroll views' own pan
// with the same fingers, so the view jumped about.

void main() {
  const viewport = Size(800, 600);

  Future<void> pump(WidgetTester tester, CanvasController c) async {
    setTestScreen(tester, viewport);
    await tester.pumpWidget(canvasApp(SizedBox(
        width: viewport.width,
        height: viewport.height,
        child: CanvasStage(controller: c))));
    await tester.pumpAndSettle();
  }

  test("a scroll zooms by as much as it scrolled", () {
    expect(scrollZoomFactor(0), 1);
    expect(scrollZoomFactor(40), closeTo(0.905, 0.01),
        reason: "a wheel's click: about a tenth");
    expect(scrollZoomFactor(-40), closeTo(1.105, 0.01));
    expect(scrollZoomFactor(2), greaterThan(0.99),
        reason: "a pen display's small scroll: a little");
    expect(scrollZoomFactor(5000), 0.8, reason: "a fling held to a quarter");
  });

  testWidgets("a run of small scrolls zooms smoothly; sideways pans",
      (tester) async {
    var c = CanvasController(const CanvasDocument());
    addTearDown(c.dispose);
    await pump(tester, c);
    c.tool = CanvasTool.pan;
    c.zoom = 2;
    await tester.pump();
    var at = const Offset(400, 300);
    for (var i = 0; i < 40; i++) {
      tester.binding.handlePointerEvent(
          PointerScrollEvent(position: at, scrollDelta: const Offset(0, 2)));
      await tester.pump();
    }
    expect(c.zoom, closeTo(2 * scrollZoomFactor(80), 0.02),
        reason: "not a tenth a scroll: 0.9^40 is the floor");
    var zoom = c.zoom, pan = c.pan;
    for (var i = 0; i < 10; i++) {
      tester.binding.handlePointerEvent(
          PointerScrollEvent(position: at, scrollDelta: const Offset(6, 0.5)));
      await tester.pump();
    }
    expect(c.zoom, zoom, reason: "a sideways slide does not zoom");
    expect(c.pan.dx, lessThan(pan.dx), reason: "it moves the page along");
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      "a pinch zooms about the fingers and closes back to where it began",
      (tester) async {
    var c = CanvasController(const CanvasDocument());
    addTearDown(c.dispose);
    await pump(tester, c);
    var fingers = TestPointer(7, PointerDeviceKind.trackpad);
    var at = const Offset(400, 300);
    tester.binding.handlePointerEvent(fingers.panZoomStart(at));
    for (var s in [1.1, 1.3, 1.5, 1.7, 2.0]) {
      tester.binding.handlePointerEvent(fingers.panZoomUpdate(at, scale: s));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    // Eased, and the allowance still catching up: near the fingers.
    expect(c.zoom, closeTo(2, 0.1));
    for (var s in [1.75, 1.5, 1.3, 1.15, 1.0]) {
      tester.binding.handlePointerEvent(fingers.panZoomUpdate(at, scale: s));
      await tester.pump();
    }
    tester.binding.handlePointerEvent(fingers.panZoomEnd());
    await tester.pump();
    expect(c.zoom, closeTo(1, 1e-9), reason: "where the fingers left it");
    expect(tester.takeException(), isNull);
  });

  // the owner: a two-finger slide had to go a long way before the page moved, and
  // often did not at all -- the scroll views took it, each waiting for it to
  // go far enough their own way. The stage takes it now, from the start.
  testWidgets("two fingers sliding move the page straight away, and never zoom",
      (tester) async {
    var c = CanvasController(const CanvasDocument());
    addTearDown(c.dispose);
    await pump(tester, c);
    c.zoom = 2;
    await tester.pump();
    var pan = c.pan;
    var fingers = TestPointer(7, PointerDeviceKind.trackpad);
    var at = const Offset(400, 300);
    tester.binding.handlePointerEvent(fingers.panZoomStart(at));
    for (var i = 1; i <= 4; i++) {
      // A slide never holds the fingers quite apart.
      tester.binding.handlePointerEvent(fingers.panZoomUpdate(at,
          pan: Offset(-3.0 * i, 2.0 * i), scale: 1 + 0.004 * i));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(c.zoom, 2, reason: "a slide's small spread is not a zoom");
    expect(c.pan.dx, closeTo(pan.dx - 12, 0.5),
        reason: "twelve pixels moved, twelve moved");
    expect(c.pan.dy, closeTo(pan.dy + 8, 0.5));
    tester.binding.handlePointerEvent(fingers.panZoomEnd());
    await tester.pump();
  });

  // the owner: after the zoom stopped flickering, small two-finger slides moved
  // nothing on screen and big ones jumped -- on the pen display and the
  // Mac's trackpad. The view was moved, but the scroll views were set
  // without being told, so they were not drawn again until something else
  // laid them out. What is checked here is where they are scrolled to, after
  // each frame: what is drawn.
  testWidgets("small slides move the page on screen, a frame at a time",
      (tester) async {
    var c = CanvasController(const CanvasDocument());
    addTearDown(c.dispose);
    await pump(tester, c);
    c.zoom = 2;
    await tester.pumpAndSettle();
    var views = tester
        .widgetList<SingleChildScrollView>(find.byType(SingleChildScrollView))
        .toList();
    var across = views
        .firstWhere((v) => v.scrollDirection == Axis.horizontal)
        .controller!;
    var down =
        views.firstWhere((v) => v.scrollDirection == Axis.vertical).controller!;
    var at = const Offset(400, 300);
    var fingers = TestPointer(7, PointerDeviceKind.trackpad);
    tester.binding.handlePointerEvent(fingers.panZoomStart(at));
    var x = across.offset, y = down.offset;
    // A scroll view is drawn again when its scroll tells it it moved: set
    // without telling, it showed the old place.
    var told = 0;
    void heard() => told++;
    across.addListener(heard);
    addTearDown(() => across.removeListener(heard));
    for (var i = 1; i <= 6; i++) {
      var before = told;
      tester.binding.handlePointerEvent(
          fingers.panZoomUpdate(at, pan: Offset(-4.0 * i, -3.0 * i)));
      await tester.pumpAndSettle();
      expect(across.offset, closeTo(x + 4 * i, 0.6),
          reason: "step $i: four pixels left, scrolled four");
      expect(down.offset, closeTo(y + 3 * i, 0.6));
      expect(told, greaterThan(before),
          reason: "step $i: the scroll view told, so drawn there");
    }
    tester.binding.handlePointerEvent(fingers.panZoomEnd());
    await tester.pumpAndSettle();
    expect(across.offset, closeTo(x + 24, 0.6),
        reason: "where the fingers left it");
    expect(tester.takeException(), isNull);
  });

  testWidgets("a finger landing or lifting is not a leap of the view",
      (tester) async {
    var c = CanvasController(const CanvasDocument());
    addTearDown(c.dispose);
    await pump(tester, c);
    var fingers = TestPointer(7, PointerDeviceKind.trackpad);
    var at = const Offset(400, 300);
    Duration ms(int n) => Duration(milliseconds: n);
    tester.binding
        .handlePointerEvent(fingers.panZoomStart(at, timeStamp: ms(0)));
    var t = 0;
    for (var s = 1.05; s < 2.01; s += 0.05) {
      t += 16;
      tester.binding.handlePointerEvent(
          fingers.panZoomUpdate(at, scale: s, timeStamp: ms(t)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    var zoom = c.zoom;
    // One step leaps: half again, and far across.
    tester.binding.handlePointerEvent(fingers.panZoomUpdate(at,
        pan: const Offset(300, 0), scale: 4, timeStamp: ms(t += 8)));
    await tester.pump();
    expect(c.zoom, zoom, reason: "a leap in one step is left out");
    // Holding still, then closing fast as they lift: put back.
    for (var i = 0; i < 6; i++) {
      tester.binding.handlePointerEvent(fingers.panZoomUpdate(at,
          pan: const Offset(300, 0), scale: 4, timeStamp: ms(t += 16)));
    }
    for (var s in [3.6, 3.2, 2.8]) {
      tester.binding.handlePointerEvent(fingers.panZoomUpdate(at,
          pan: const Offset(300, 0), scale: s, timeStamp: ms(t += 8)));
    }
    await tester.pumpAndSettle();
    expect(c.zoom, lessThan(zoom * 0.8),
        reason: "followed while the fingers are down");
    tester.binding
        .handlePointerEvent(fingers.panZoomEnd(timeStamp: ms(t += 8)));
    await tester.pump();
    expect(c.zoom, closeTo(2, 1e-6),
        reason: "the lift's sudden close put back, to where the fingers were");
  });

  testWidgets(
      "two fingers turn the view; a near-square turn squares; the frame buttons straighten it",
      (tester) async {
    var c = CanvasController(const CanvasDocument());
    addTearDown(c.dispose);
    await pump(tester, c);
    var fingers = TestPointer(7, PointerDeviceKind.trackpad);
    var at = const Offset(400, 300);
    tester.binding.handlePointerEvent(fingers.panZoomStart(at));
    for (var r = 0.05; r < 0.41; r += 0.05) {
      tester.binding.handlePointerEvent(fingers.panZoomUpdate(at, rotation: r));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(c.viewTurn, inExclusiveRange(0.2, 0.4),
        reason: "turned from where a turn was found, no jump, catching up");
    expect(c.zoom, 1);
    tester.binding.handlePointerEvent(fingers.panZoomEnd());
    await tester.pump();
    expect(c.viewTurn, closeTo(0.4, 1e-9), reason: "where the fingers left it");

    // Turned to nearly a quarter: squared as the fingers lift.
    c.viewTurn = 1.55;
    tester.binding.handlePointerEvent(fingers.panZoomStart(at));
    tester.binding.handlePointerEvent(fingers.panZoomUpdate(at, scale: 1.001));
    tester.binding.handlePointerEvent(fingers.panZoomEnd());
    await tester.pump();
    expect(c.viewTurn, closeTo(1.5708, 1e-3));

    c.zoom = 3;
    c.fitWidth();
    expect((c.viewTurn, c.zoom, c.pan), (0.0, 1.0, Offset.zero));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  // the owner: turned, the canvas's area was cut off at its corners -- the box
  // it is laid out in turned with it. Turned, it is laid out big enough to
  // cover the window at that angle, and still fitted to the window.
  testWidgets("a turned view fills the window and keeps its size",
      (tester) async {
    var c = CanvasController(const CanvasDocument());
    addTearDown(c.dispose);
    await pump(tester, c);
    var page =
        tester.state<CanvasStageState>(find.byType(CanvasStage)).pageRect;
    c.viewTurn = 0.6;
    await tester.pumpAndSettle();
    var turned = find
        .descendant(
            of: find.byType(OverflowBox), matching: find.byType(Transform))
        .first;
    var box = tester.getSize(turned);
    // As big as the window's diagonal both ways: room at every angle, so a
    // turn never lays the page out again.
    var side = math.sqrt(
        viewport.width * viewport.width + viewport.height * viewport.height);
    expect(box.width, closeTo(side, 1));
    expect(box.height, closeTo(side, 1));
    c.viewTurn = 1.1;
    await tester.pump();
    expect(tester.getSize(turned), box);
    var now = tester.state<CanvasStageState>(find.byType(CanvasStage)).pageRect;
    expect(now.size.width, closeTo(page.size.width, 0.5),
        reason: "the page as big as before");
    c.showWhole();
    await tester.pumpAndSettle();
    // Straight again: the same box, the window's own size.
    expect(tester.getSize(turned), viewport);
    expect(tester.takeException(), isNull);
  });

  // the owner: one finger on a pen display is the mouse, and the panel's rows
  // following it across felt right -- so up and down too.
  testWidgets("one finger, or a mouse held down, scrolls the settings",
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    SettingsPanelBody.forgetForTest();
    var c = CanvasController(const CanvasDocument().addElement(
        const ShapeElement(
            ElementBase(id: "box", name: "Box", width: 100, height: 100))));
    addTearDown(c.dispose);
    c.selectOnly("box");
    setTestScreen(tester, const Size(320, 420));
    await tester.pumpWidget(canvasApp(SizedBox(
        width: 300, height: 400, child: SettingsPanelBody(controller: c))));
    await tester.pumpAndSettle();
    var scroll = tester
        .widget<SingleChildScrollView>(find.byType(SingleChildScrollView).first)
        .controller!;
    expect(scroll.position.maxScrollExtent, greaterThan(100),
        reason: "settings to scroll through");
    await tester.dragFrom(const Offset(150, 300), const Offset(0, -150),
        kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(scroll.offset, greaterThan(50));
    expect(tester.takeException(), isNull);
  });

  group("frame tiles", () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test("the backdrop goes light, dark, checks, and is kept", () async {
      spriteThumbBackdrop.value = ThumbBackdrop.light;
      nextSpriteThumbBackdrop();
      expect(spriteThumbBackdrop.value, ThumbBackdrop.dark);
      nextSpriteThumbBackdrop();
      expect(spriteThumbBackdrop.value, ThumbBackdrop.checks);
      nextSpriteThumbBackdrop();
      expect(spriteThumbBackdrop.value, ThumbBackdrop.light);
      nextSpriteThumbBackdrop();
      await Future<void>.delayed(Duration.zero);
      var prefs = await SharedPreferences.getInstance();
      expect(prefs.getString("canvasSpriteThumbBackdrop"), "dark");
      spriteThumbBackdrop.value = ThumbBackdrop.light;
    });

    testWidgets("a Cast member is shown by its first frame", (tester) async {
      var c = CanvasController(const CanvasDocument().addElement(
          const SpriteElement(
              ElementBase(id: "bodie", name: "Bodie", width: 120, height: 160),
              vectorFrames: ["a", "b"])));
      addTearDown(c.dispose);
      c.addToCast("bodie");
      await tester.pumpWidget(
          canvasApp(SizedBox(width: 320, child: CastPanel(controller: c))));
      await tester.pump();
      expect(find.byType(SpriteFrameThumb), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
