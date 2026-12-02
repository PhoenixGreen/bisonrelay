import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/sprite_frame_bounds.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/sprite_settings.dart'
    show SpriteFrameThumb;
import 'package:bruig/plugin_system/canvas/ui/sidebar/cast_panel.dart';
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
    for (var s in [1.1, 1.3, 1.6, 2.0]) {
      tester.binding.handlePointerEvent(fingers.panZoomUpdate(at, scale: s));
      await tester.pump();
    }
    expect(c.zoom, closeTo(2, 0.05));
    // Back in again, past where it began: no lower than the view's floor, and
    // the fingers closing as far as they spread brings it back.
    for (var s in [1.7, 1.4, 1.2, 1.0]) {
      tester.binding.handlePointerEvent(fingers.panZoomUpdate(at, scale: s));
      await tester.pump();
    }
    expect(c.zoom, closeTo(1, 0.05));
    tester.binding.handlePointerEvent(fingers.panZoomEnd());
    await tester.pump();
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
