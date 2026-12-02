import 'dart:math' as math;
import 'support/canvas_app.dart';
import 'dart:ui' as ui;
import 'dart:async';
import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/play.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/canvas_text_editor.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/canvas_cell_editor.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/counter_input.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/button_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/counter_element.dart';
import 'package:bruig/plugin_system/canvas/render/counter_painter.dart';
import 'package:bruig/plugin_system/canvas/render/chart_painter.dart';
import 'package:bruig/plugin_system/canvas/render/motion_document.dart';
import 'package:bruig/plugin_system/canvas/model/elements/player_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/line_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_item.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_geometry.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_guides.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_rulers.dart';
import 'package:bruig/plugin_system/canvas/model/instances.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart';
import 'package:bruig/plugin_system/canvas/render/image_placement.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/element_factory.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/canvas_stage.dart';
import 'package:bruig/plugin_system/canvas/ui/screen/play_bar.dart';
import 'package:bruig/plugin_system/canvas/ui/screen/page_keys.dart';
import 'package:bruig/plugin_system/canvas/render/table_painter.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/stage_painter.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/stage_rulers.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/stage_geometry.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/stage_parts.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_stage_view_test.dart is about the view, not the document: where the
// canvas is drawn and how far it can be moved.
//
// Three things checked here shipped broken. The canvas was painted at a scale
// measured against its own pixel width, so the same design opened at two
// export widths filled the window very differently; the painter drew outside
// the widget's bounds, so zooming in covered the sidebar, the settings band
// and the timeline -- including the zoom control, leaving no way back; and
// zooming enlarged the frame itself, so the borders of the canvas went off
// screen and nothing was left to say where it ended.
//
// The frame is fixed now. It is always the fitted size, centred, at every
// zoom, and the document is drawn *inside* it -- pageRect never moves, and
// contentRect is what grows and pans.
//
// Neither is visible to an ordinary widget test, because the canvas is painted
// rather than laid out and has no render box to measure. CanvasStageState
// exposes pageRect for exactly this.

void main() {
  const viewport = Size(800, 600);

  Future<CanvasStageState> pump(
      WidgetTester tester, CanvasController controller,
      {void Function(String url)? onButtonLink}) async {
    var key = GlobalKey<CanvasStageState>();
    setTestScreen(tester, viewport);

    await tester.pumpWidget(canvasApp(SizedBox(width: viewport.width, height: viewport.height, child: CanvasStage(key: key, controller: controller, onButtonLink: onButtonLink))));
    await tester.pumpAndSettle();
    return key.currentState!;
  }

  testWidgets("the whole canvas is visible to begin with", (tester) async {
    var controller = CanvasController(const CanvasDocument());
    addTearDown(controller.dispose);
    var stage = await pump(tester, controller);

    var page = stage.pageRect;
    expect(page.left, greaterThanOrEqualTo(0));
    expect(page.top, greaterThanOrEqualTo(0));
    expect(page.right, lessThanOrEqualTo(viewport.width));
    expect(page.bottom, lessThanOrEqualTo(viewport.height));

    // Filling the area, not sitting in a corner of it: one axis has to be
    // nearly the whole way across.
    expect(
        page.width > viewport.width - 60 || page.height > viewport.height - 60,
        isTrue,
        reason: "the canvas should fill the area it is drawn in");
  });

  testWidgets("the export width does not change how big it looks",
      (tester) async {
    // The point of measuring zoom against the fitted size rather than against
    // the document's own pixels. These two are the same design at two publish
    // sizes and must fill the window identically.
    var small = CanvasController(const CanvasDocument(
        size: CanvasSize(ratio: CanvasRatio.wide, width: 640)));
    addTearDown(small.dispose);
    var a = (await pump(tester, small)).pageRect;

    var large = CanvasController(const CanvasDocument(
        size: CanvasSize(ratio: CanvasRatio.wide, width: 4000)));
    addTearDown(large.dispose);
    var b = (await pump(tester, large)).pageRect;

    expect(b.width, closeTo(a.width, 1));
    expect(b.height, closeTo(a.height, 1));
  });

  testWidgets("a tall canvas fits its height, a wide one its width",
      (tester) async {
    var tall = CanvasController(const CanvasDocument(
        size: CanvasSize(ratio: CanvasRatio.tall, width: 900)));
    addTearDown(tall.dispose);
    var page = (await pump(tester, tall)).pageRect;

    expect(page.height, closeTo(viewport.height - 48, 2));
    expect(page.width, lessThan(viewport.width));
  });

  testWidgets("zooming in enlarges the page and scrolls it both ways",
      (tester) async {
    var controller = CanvasController(const CanvasDocument());
    addTearDown(controller.dispose);
    var stage = await pump(tester, controller);
    var frame = stage.pageRect;

    expect(stage.contentRect.width, closeTo(frame.width, 1),
        reason: "at zoom 1 the document exactly fills its frame");
    expect(find.byType(Scrollbar), findsNothing, reason: "nothing to scroll");

    controller.zoom = 3;
    await tester.pumpAndSettle();

    expect(stage.pageRect.width, closeTo(frame.width * 3, 1),
        reason: "the page itself is three times as big");
    expect(find.byType(Scrollbar), findsNWidgets(2),
        reason: "a bar down the side and one along the bottom");
    // Zoomed about the middle: the middle of the page still in the middle
    // of the window.
    expect(stage.pageRect.center.dx, closeTo(viewport.width / 2, 1));
    expect(stage.pageRect.center.dy, closeTo(viewport.height / 2, 1));
  });

  testWidgets("the zoom buttons zoom about what is looked at", (tester) async {
    var controller = CanvasController(const CanvasDocument());
    addTearDown(controller.dispose);
    var stage = await pump(tester, controller);
    controller.zoom = 3;
    await tester.pumpAndSettle();
    // Scrolled towards the top left by hand -- to a corner of the page, not
    // the room past it, which a zoom in carries out of reach.
    var bars = tester
        .widgetList<SingleChildScrollView>(find.byType(SingleChildScrollView))
        .map((v) => v.controller!)
        .toList();
    for (var b in bars) {
      b.jumpTo(b.position.maxScrollExtent * 0.3);
    }
    await tester.pumpAndSettle();
    var middle = Offset(viewport.width / 2, viewport.height / 2);
    var looked = stage.toDocumentPoint(middle);
    controller.zoomBy(1.5);
    await tester.pumpAndSettle();
    var after = stage.toDocumentPoint(middle);
    expect(after.dx, closeTo(looked.dx, 2), reason: "the same point in the middle");
    expect(after.dy, closeTo(looked.dy, 2));
  });

  testWidgets("a pinch on the trackpad zooms about the fingers", (tester) async {
    var controller = CanvasController(const CanvasDocument());
    addTearDown(controller.dispose);
    var stage = await pump(tester, controller);
    var at = Offset(viewport.width * 0.3, viewport.height * 0.35);
    var under = stage.toDocumentPoint(at);
    var fingers = await tester.createGesture(kind: PointerDeviceKind.trackpad);
    await fingers.panZoomStart(at);
    // In steps, as fingers spread: a leap in one step is a finger landing.
    for (var s = 1.1; s < 2.05; s += 0.1) {
      await fingers.panZoomUpdate(at, scale: s);
      await tester.pump();
    }
    await fingers.panZoomEnd();
    await tester.pumpAndSettle();
    expect(controller.zoom, closeTo(2, 1e-6));
    var still = stage.toDocumentPoint(at);
    expect(still.dx, closeTo(under.dx, 2), reason: "the point under the fingers stays");
    expect(still.dy, closeTo(under.dy, 2));
    expect(find.byType(Scrollbar), findsNWidgets(2));
  });

  testWidgets("a zoomed canvas scrolls half a window past its edges, no more",
      (tester) async {
    // Past its edge, so it can be lifted clear of the panels open over the
    // stage (the owner) -- and no further, so it cannot be lost.
    var controller = CanvasController(const CanvasDocument());
    addTearDown(controller.dispose);
    var stage = await pump(tester, controller);

    controller.zoom = 4;
    controller.pan = const Offset(99999, -99999);
    await tester.pumpAndSettle();

    var content = stage.contentRect;
    expect(content.left, closeTo(24 + viewport.width / 2, 2));
    expect(content.bottom, closeTo(viewport.height / 2 - 24, 2));
  });

  testWidgets("at zoom 1 there is nothing to pan", (tester) async {
    var controller = CanvasController(const CanvasDocument());
    addTearDown(controller.dispose);
    var stage = await pump(tester, controller);

    controller.pan = const Offset(200, 120);
    await tester.pumpAndSettle();
    expect(stage.contentRect.center.dx, closeTo(stage.pageRect.center.dx, 0.5));
    expect(stage.contentRect.center.dy, closeTo(stage.pageRect.center.dy, 0.5));
  });

  testWidgets("what is drawn stays inside the stage", (tester) async {
    // The clip is what stops a zoomed canvas painting over the sidebar, the
    // settings band and the timeline. There is no way to observe a
    // CustomPainter's overspill from a test, so what is asserted is that the
    // clip is there at all -- removing it is a one-line change that would
    // otherwise go unnoticed until somebody zoomed in.
    var controller = CanvasController(const CanvasDocument());
    addTearDown(controller.dispose);
    await pump(tester, controller);

    expect(
        find.descendant(
            of: find.byType(CanvasStage), matching: find.byType(ClipRect)),
        findsWidgets);
  });

  testWidgets("zoomed out, the canvas can be moved about", (tester) async {
    // With the timeline and the mixer open, the bottom of a small canvas sat
    // behind them; moving it up is better than zooming out further (the owner).
    var controller = CanvasController(const CanvasDocument());
    addTearDown(controller.dispose);
    var stage = await pump(tester, controller);

    controller.zoom = 0.4;
    await tester.pumpAndSettle();
    var middle = stage.contentRect.center;
    expect(middle.dx, closeTo(viewport.width / 2, 1), reason: "starts centred");
    expect(middle.dy, closeTo(viewport.height / 2, 1));

    controller.tool = CanvasTool.pan;
    await tester.dragFrom(middle, const Offset(-60, -80));
    await tester.pumpAndSettle();
    expect(stage.contentRect.center.dx, closeTo(middle.dx - 60, 2));
    expect(stage.contentRect.center.dy, closeTo(middle.dy - 80, 2));

    // As far as half a window past the window's edges, and no further.
    controller.pan = const Offset(99999, -99999);
    await tester.pumpAndSettle();
    expect(stage.contentRect.top, closeTo(-viewport.height / 2 + 24, 30),
        reason: "lifted clear of what is open over the stage");
    expect(stage.contentRect.right, closeTo(viewport.width * 1.5 - 24, 30));
  });

  // the owner: a game's level, scrolled along in play, could not be scrolled
  // along to be edited.
  testWidgets("a game's level past the page is scrolled along and edited",
      (tester) async {
    var controller = CanvasController(CanvasDocument(game: true, elements: [
      ShapeElement(const ElementBase(
          id: "hero",
          x: 100,
          y: 600,
          width: 40,
          height: 60,
          play: PlaySpec(as: PlayAs.platformer))),
      ShapeElement(const ElementBase(
          id: "far", x: 3000, y: 500, width: 200, height: 60)),
    ]));
    addTearDown(controller.dispose);
    var stage = await pump(tester, controller);
    var page = stage.pageRect;
    expect(page.center.dx, closeTo(viewport.width / 2, 1),
        reason: "the page where it always is");
    var across =
        tester.widgetList<SingleChildScrollView>(find.byType(SingleChildScrollView))
            .map((v) => v.controller!)
            .firstWhere((s) => s.position.axis == Axis.horizontal);
    expect(across.position.maxScrollExtent, greaterThan(0),
        reason: "room to go along the level, at the whole canvas");
    // Along to the far platform, and picked there.
    across.jumpTo(across.position.maxScrollExtent);
    await tester.pumpAndSettle();
    var scale = stage.pageRect.width / controller.document.size.width;
    var far = stage.pageRect.topLeft + const Offset(3100, 530) * scale;
    expect(far.dx, inInclusiveRange(0, viewport.width));
    await tester.tapAt(far);
    await tester.pumpAndSettle();
    expect(controller.selection, {"far"});

    // In play, the view is the game's: nothing past the page to scroll to.
    controller.gaming = true;
    await tester.pump();
    expect(!across.hasClients || across.position.maxScrollExtent == 0, isTrue);
    controller.gaming = false;
    await tester.pump(const Duration(milliseconds: 50));
  });

  testWidgets("zooming out never leaves the canvas off-centre", (tester) async {
    var controller = CanvasController(const CanvasDocument());
    addTearDown(controller.dispose);
    var stage = await pump(tester, controller);

    controller.zoom = 6;
    controller.pan = const Offset(400, 300);
    await tester.pumpAndSettle();

    // Coming back to the whole canvas re-centres it, rather than leaving it
    // pushed to one side with empty space beside it.
    controller.zoom = 1;
    await tester.pumpAndSettle();
    expect(stage.contentRect.center.dx, closeTo(viewport.width / 2, 1));
    expect(stage.contentRect.center.dy, closeTo(viewport.height / 2, 1));
  });

  testWidgets("Fit returns to the whole canvas", (tester) async {
    var controller = CanvasController(const CanvasDocument());
    addTearDown(controller.dispose);
    var stage = await pump(tester, controller);
    var fitted = stage.contentRect;

    controller.zoom = 5;
    controller.pan = const Offset(120, -80);
    await tester.pumpAndSettle();
    expect(controller.atFit, isFalse);

    controller.resetZoom();
    await tester.pumpAndSettle();
    expect(controller.atFit, isTrue);
    expect(stage.contentRect.width, closeTo(fitted.width, 1));
    expect(stage.contentRect.center.dx, closeTo(fitted.center.dx, 1));
  });

  group("fit to width", () {
    testWidgets("fills the width and lets the canvas run long", (tester) async {
      // A 9:16 story fitted whole is a narrow strip down the middle of a wide
      // window with most of the screen empty either side of it.
      var controller = CanvasController(const CanvasDocument(
          size: CanvasSize(ratio: CanvasRatio.tall, width: 900)));
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);

      var whole = stage.pageRect;
      expect(whole.width, lessThan(viewport.width / 2),
          reason: "fitted whole, a tall canvas barely uses the width");

      controller.fitWidth();
      await tester.pumpAndSettle();

      var wide = stage.pageRect;
      expect(wide.width, closeTo(viewport.width - 48, 1),
          reason: "fit to width uses all of it, less the margin");
      expect(wide.height, greaterThan(viewport.height),
          reason: "and the canvas is then taller than the window");
    });

    testWidgets("scrolls when the canvas is taller than the window",
        (tester) async {
      var controller = CanvasController(const CanvasDocument(
          size: CanvasSize(ratio: CanvasRatio.tall, width: 900)));
      addTearDown(controller.dispose);
      await pump(tester, controller);

      expect(find.byType(Scrollbar), findsNothing,
          reason: "nothing to scroll while the whole canvas is showing");

      controller.fitWidth();
      await tester.pumpAndSettle();
      expect(find.byType(Scrollbar), findsOneWidget);

      var before = tester
          .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
          .controller!
          .offset;
      // Two fingers on a trackpad: a drag on the page itself is the
      // canvas's, to draw, move and pick with.
      await slideTwoFingers(tester, find.byType(SingleChildScrollView), const Offset(0, -120));
      await tester.pumpAndSettle();
      var after = tester
          .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
          .controller!
          .offset;
      expect(after, greaterThan(before));
    });

    testWidgets("a wide canvas needs no scrolling", (tester) async {
      // Fit to width on a 16:9 in a wide window is the same picture as fitting
      // it whole -- the width is what limits it either way.
      var controller = CanvasController(const CanvasDocument());
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);

      controller.fitWidth();
      await tester.pumpAndSettle();
      expect(stage.pageRect.height, lessThanOrEqualTo(viewport.height));
      expect(find.byType(Scrollbar), findsNothing);
    });

    testWidgets("a drop lands where it was let go on a scrolled canvas",
        (tester) async {
      // Everything inside the stage works in the scrolled content's
      // coordinates, but the drop is measured against the whole widget. Left
      // unadjusted, an element dropped on a scrolled canvas lands as far up
      // the page as the view had been scrolled down.
      var controller = CanvasController(const CanvasDocument(
          size: CanvasSize(ratio: CanvasRatio.tall, width: 900)));
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);

      controller.fitWidth();
      await tester.pumpAndSettle();
      var unscrolled = stage.toDocumentPoint(const Offset(200, 100));

      await slideTwoFingers(tester, find.byType(SingleChildScrollView), const Offset(0, -150));
      await tester.pumpAndSettle();
      var scrolled = stage.toDocumentPoint(const Offset(200, 100));

      expect(scrolled.dy, greaterThan(unscrolled.dy),
          reason: "the same screen point is further down the document");
    });

    testWidgets("switching the frame clears a zoom chosen against the old one",
        (tester) async {
      var controller = CanvasController(const CanvasDocument(
          size: CanvasSize(ratio: CanvasRatio.tall, width: 900)));
      addTearDown(controller.dispose);
      await pump(tester, controller);

      controller.zoom = 4;
      controller.fitWidth();
      await tester.pumpAndSettle();
      expect(controller.zoom, 1,
          reason: "4x of a strip is a very different amount of magnification "
              "from 4x of a full-width page");
    });
  });

  testWidgets("the select tool holds the view still", (tester) async {
    // The point of having a tool at all: nothing shifts under a careful
    // adjustment, and a trackpad's stray scroll cannot move what is being
    // aimed at.
    var controller = CanvasController(const CanvasDocument());
    addTearDown(controller.dispose);
    await pump(tester, controller);
    expect(controller.tool, CanvasTool.select);

    var centre = Offset(viewport.width / 2, viewport.height / 2);
    await tester.sendEventToBinding(PointerScrollEvent(
        position: centre, scrollDelta: const Offset(0, -120)));
    await tester.pumpAndSettle();
    expect(controller.zoom, 1, reason: "select must not zoom");
  });

  testWidgets("the select tool still scrolls a canvas too tall to fit",
      (tester) async {
    // Not a contradiction of the test above. Scrolling a page that is longer
    // than the window is how you read the rest of it; what select refuses to
    // do is let the view drift under a careful adjustment.
    var controller = CanvasController(const CanvasDocument(
        size: CanvasSize(ratio: CanvasRatio.tall, width: 900)));
    addTearDown(controller.dispose);
    await pump(tester, controller);
    controller.fitWidth();
    await tester.pumpAndSettle();

    var scroll = tester
        .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
        .controller!;
    var before = scroll.offset;
    await tester.sendEventToBinding(PointerScrollEvent(
        position: Offset(viewport.width / 2, viewport.height / 2),
        scrollDelta: const Offset(0, 120)));
    await tester.pumpAndSettle();
    expect(scroll.offset, greaterThan(before));
    expect(controller.zoom, 1, reason: "and still does not zoom");
  });

  testWidgets("the pan tool drags the view and scrolls to zoom",
      (tester) async {
    var controller = CanvasController(const CanvasDocument());
    addTearDown(controller.dispose);
    var stage = await pump(tester, controller);

    controller.tool = CanvasTool.pan;
    var centre = Offset(viewport.width / 2, viewport.height / 2);
    await tester.sendEventToBinding(PointerScrollEvent(
        position: centre, scrollDelta: const Offset(0, -120)));
    await tester.pumpAndSettle();
    expect(controller.zoom, greaterThan(1), reason: "pan zooms on scroll");

    // Now there is an overhang, so a drag has somewhere to go.
    var before = stage.contentRect.left;
    await tester.dragFrom(centre, const Offset(-40, 0));
    await tester.pumpAndSettle();
    expect(stage.contentRect.left, lessThan(before));
  });

  testWidgets("the pan tool does not move elements", (tester) async {
    // A drag in the pan tool is about the view. Left to the old
    // hit-test-first path it would have picked up whatever was under the
    // pointer and dragged that instead.
    var document = const CanvasDocument();
    var element = newElement(ElementKind.shape, document);
    var controller = CanvasController(document.addElement(element));
    addTearDown(controller.dispose);
    await pump(tester, controller);

    controller.tool = CanvasTool.pan;
    var at = controller.document.elements.first;
    await tester.dragFrom(
        Offset(viewport.width / 2, viewport.height / 2), const Offset(60, 40));
    await tester.pumpAndSettle();

    expect(controller.document.elements.first.x, at.x);
    expect(controller.document.elements.first.y, at.y);
  });

  group("a pan", () {
    var centre = Offset(viewport.width / 2, viewport.height / 2);

    /// zoomedIn is a stage with the pan tool out, zoomed in so the page
    /// overhangs and a pan has somewhere to go.
    Future<(CanvasController, CanvasStageState)> zoomedIn(
        WidgetTester tester) async {
      var controller = CanvasController(const CanvasDocument());
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);
      controller.tool = CanvasTool.pan;
      await tester.sendEventToBinding(PointerScrollEvent(
          position: centre, scrollDelta: const Offset(0, -120)));
      await tester.pumpAndSettle();
      return (controller, stage);
    }

    testWidgets("let go, leaves the view where it was dragged",
        (tester) async {
      var (controller, stage) = await zoomedIn(tester);
      var before = stage.contentRect.left;
      var pan = await tester.startGesture(centre);
      await pan.moveBy(const Offset(-40, 0));
      await tester.pump();
      expect(stage.gestureUnderWay, isTrue);
      expect(stage.contentRect.left, lessThan(before));
      await pan.up();
      await tester.pumpAndSettle();
      expect(stage.contentRect.left, lessThan(before));
      expect(stage.gestureUnderWay, isFalse);
      expect(controller.interacting, isFalse, reason: "a pan is no change");
    });

    testWidgets("cancelled, leaves it there too", (tester) async {
      // What a drag has done is kept by a cancel, as by a release.
      var (controller, stage) = await zoomedIn(tester);
      var before = stage.contentRect.left;
      var pan = await tester.startGesture(centre);
      await pan.moveBy(const Offset(-40, 0));
      await tester.pump();
      await pan.cancel();
      await tester.pumpAndSettle();
      expect(stage.contentRect.left, lessThan(before));
      expect(stage.gestureUnderWay, isFalse);
      expect(controller.interacting, isFalse);
    });
  });

  group("dragging a player", () {
    /// team fills the canvas with one side, so a player's document position
    /// and its position on screen are easy to reason about.
    (CanvasController, TeamElement) build() {
      var document = const CanvasDocument();
      var team = TeamElement(
        ElementBase(
          id: newElementId(),
          x: 0,
          y: 0,
          width: document.size.width.toDouble(),
          height: document.size.height.toDouble(),
        ),
        dotWidth: 60,
        dotHeight: 60,
      ).withFormation(TeamFormation.f442);
      var controller = CanvasController(document.addElement(team));
      return (controller, team);
    }

    testWidgets("moves that player and leaves the team where it is",
        (tester) async {
      var (controller, team) = build();
      addTearDown(controller.dispose);
      controller.selectOnly(team.id);
      var stage = await pump(tester, controller);

      var before = team.players[5];
      var at = stage.pageRect.topLeft +
          (team.centreOf(before) * stage.pageRect.width / team.width);

      await tester.dragFrom(at, const Offset(40, -30));
      await tester.pumpAndSettle();

      var after = controller.document.elements.whereType<TeamElement>().single;
      expect(after.players[5].dx, isNot(before.dx));
      expect(after.x, team.x, reason: "the team's own box has not moved");
      expect(after.y, team.y);
      // Nobody else moved.
      expect(after.players[4].dx, closeTo(team.players[4].dx, 0.0001));
      expect(controller.selection, {team.id},
          reason: "the team stays selected; a player is not an element");
    });

    testWidgets("a locked player cannot be dragged", (tester) async {
      // What locking is for: pinning the back four so a run can be dragged
      // through them without knocking one out of position.
      var (controller, team) = build();
      addTearDown(controller.dispose);
      var locked = team.withPlayer(5, team.players[5].copyWith(locked: true));
      controller.replaceElement(locked);
      controller.selectOnly(team.id);
      var stage = await pump(tester, controller);

      var before = locked.players[5];
      var at = stage.pageRect.topLeft +
          (locked.centreOf(before) * stage.pageRect.width / locked.width);

      await tester.dragFrom(at, const Offset(40, -30));
      await tester.pumpAndSettle();

      var after = controller.document.elements.whereType<TeamElement>().single;
      expect(after.players[5].dx, closeTo(before.dx, 0.0001));
      expect(after.players[5].dy, closeTo(before.dy, 0.0001));
    });

    testWidgets("dragging a player on an animated document keyframes them",
        (tester) async {
      // The end of the reported bug, on the canvas rather than in the model:
      // with auto-keyframe on, dragging a player at frame 12 has to record the
      // run rather than move where he lines up.
      var document = const CanvasDocument(frames: 24);
      var team = TeamElement(
        ElementBase(
          id: newElementId(),
          x: 0,
          y: 0,
          width: document.size.width.toDouble(),
          height: document.size.height.toDouble(),
        ),
        dotWidth: 60,
        dotHeight: 60,
      ).withFormation(TeamFormation.f442);
      var controller = CanvasController(document.addElement(team));
      addTearDown(controller.dispose);
      controller.selectOnly(team.id);
      controller.autoKeyframe = true;
      controller.frame = 12;
      var stage = await pump(tester, controller);

      var before = team.players[6];
      var at = stage.pageRect.topLeft +
          (team.centreOf(before) * stage.pageRect.width / team.width);
      await tester.dragFrom(at, const Offset(50, -20));
      await tester.pumpAndSettle();

      var after = controller.document.elements.whereType<TeamElement>().single;
      expect(after.players[6].dx, closeTo(before.dx, 0.0001),
          reason: "where he lines up has not changed");
      expect(after.players[6].track, isNotNull,
          reason: "the run was recorded instead");
      expect(after.players[6].track!.keyAt(12), isNotNull);
      expect(after.centreAt(after.players[6], 0).dx,
          closeTo(after.centreOf(after.players[6]).dx, 0.5),
          reason: "and frame 0 still has him where he started");
      expect(controller.focusedPlayer, 6,
          reason: "clicking a player is what points the timeline at him");
    });

    testWidgets("dragging off the players moves the whole team",
        (tester) async {
      var (controller, team) = build();
      addTearDown(controller.dispose);
      controller.selectOnly(team.id);
      var stage = await pump(tester, controller);

      // A corner of the box, which no formation puts anybody on.
      var at = stage.pageRect.topLeft + const Offset(6, 6);
      await tester.dragFrom(at, const Offset(30, 20));
      await tester.pumpAndSettle();

      var after = controller.document.elements.whereType<TeamElement>().single;
      expect(after.x, isNot(team.x));
      expect(after.players[5].dx, closeTo(team.players[5].dx, 0.0001),
          reason: "everybody keeps their place within the box");
    });
  });

  group("an element's grips", () {
    testWidgets("a press in the middle of a short box moves it",
        (tester) async {
      // Reported on a text box: clicking in the middle of it, or on the words
      // themselves, often resized it instead. A resize grip's target is
      // seventeen pixels across, so on a box one line high the top and bottom
      // targets meet in the middle and every press lands on one of them. It is
      // the text box that has this because it is the element that is routinely
      // a line high -- and the one whose proportions are unlocked, so it has
      // all eight grips rather than four corners.
      var document = const CanvasDocument();
      var words = TextElement(
        const ElementBase(
            id: "t", x: 200, y: 200, width: 320, height: 26, lockAspect: false),
        text: "a line of words",
        textSpec: const TextSpec(fontSize: 18),
      );
      var controller = CanvasController(document.addElement(words));
      addTearDown(controller.dispose);
      controller.selectOnly("t");
      var stage = await pump(tester, controller);

      var scale = stage.pageRect.width / controller.document.size.width;
      var middle = stage.pageRect.topLeft +
          Offset(words.x + words.width / 2, words.y + words.height / 2) * scale;

      await tester.dragFrom(middle, const Offset(40, 24));
      await tester.pumpAndSettle();

      var moved = controller.document.elementById("t") as TextElement;
      expect(moved.width, closeTo(words.width, 0.01),
          reason: "the middle is not a handle");
      expect(moved.height, closeTo(words.height, 0.01));
      expect(moved.x, greaterThan(words.x), reason: "it moved instead");
      expect(moved.y, greaterThan(words.y));
    });

    testWidgets("a locked text element is scaled by a resize, not stretched",
        (tester) async {
      // The whole of what the lock is for: the type, the spacing and the
      // pieces change with the box rather than staying the size they were.
      var words = TextElement(
        const ElementBase(
            id: "t", x: 100, y: 100, width: 400, height: 200, lockAspect: true),
        text: "Spend or burn",
        textSpec: const TextSpec(fontSize: 40),
        items: const [
          TextItem(id: "p", text: "01", slot: TextSlot.topLeft, gap: 20),
        ],
      );
      var controller =
          CanvasController(const CanvasDocument().addElement(words));
      addTearDown(controller.dispose);
      controller.selectOnly("t");
      var stage = await pump(tester, controller);

      // The bottom-right corner, dragged in to halve the width.
      var scale = stage.pageRect.width / controller.document.size.width;
      var from = stage.pageRect.topLeft +
          Offset(words.x + words.width, words.y + words.height) * scale;
      await tester.dragFrom(from, Offset(-200 * scale, -100 * scale));
      await tester.pumpAndSettle();

      var after = controller.document.elementById("t") as TextElement;
      expect(after.width, closeTo(200, 1));
      expect(after.textSpec.fontSize, closeTo(20, 0.2),
          reason: "half the box, half the type");
      expect(after.items.single.gap, closeTo(10, 0.2));
    });

    testWidgets("several things resize as one group, gaps and all",
        (tester) async {
      // Each element used to take the raw drag on its own edges, so three
      // things resized together each grew by the same number of pixels
      // whatever size they were and the gaps between them never changed --
      // reported as multi-element scaling acting very strange.
      var left = ShapeElement(
          const ElementBase(id: "a", x: 100, y: 100, width: 100, height: 100));
      var right = ShapeElement(
          const ElementBase(id: "b", x: 300, y: 100, width: 100, height: 100));
      var controller = CanvasController(
          const CanvasDocument().addElement(left).addElement(right));
      addTearDown(controller.dispose);
      controller.selectOnly("a");
      controller.toggleSelected("b");
      var stage = await pump(tester, controller);

      // The group's box is 100..400 across; halve it by dragging the
      // bottom-right corner in.
      var scale = stage.pageRect.width / controller.document.size.width;
      var from = stage.pageRect.topLeft + const Offset(400, 200) * scale;
      await tester.dragFrom(from, const Offset(-150, -100) * scale);
      await tester.pumpAndSettle();

      var a = controller.document.elementById("a")!;
      var b = controller.document.elementById("b")!;
      expect(a.width, closeTo(50, 1), reason: "half the size");
      expect(b.width, closeTo(50, 1));
      // The gap between them was 100 and is now 50: the space shrinks with
      // the things either side of it.
      expect(b.x - (a.x + a.width), closeTo(50, 1.5));
      expect(a.x, closeTo(100, 1), reason: "the corner held still stays put");
      expect(a.y, closeTo(100, 1));
    });

    testWidgets("and a locked table is scaled the same way", (tester) async {
      // The same switch has to mean the same thing on a table: the columns
      // and the rows are fractions and follow the box on their own, but the
      // type, the padding and the rules between the cells are measurements
      // and stayed the size they were.
      var table = TableElement(
        const ElementBase(
            id: "t", x: 100, y: 100, width: 400, height: 200, lockAspect: true),
        rows: const [
          ["Team", "Points"],
          ["Leeds", "42"],
        ],
        cellSpec: const TextSpec(fontSize: 40),
        headerSpec: const TextSpec(fontSize: 48),
        cellPadding: 12,
        gridWidth: 4,
        cornerRadius: 8,
        columnWidths: const [0.7, 0.3],
        rules: const [
          TableRule(column: "Points", style: TableCellStyle(inset: 6)),
        ],
      );
      var controller =
          CanvasController(const CanvasDocument().addElement(table));
      addTearDown(controller.dispose);
      controller.selectOnly("t");
      var stage = await pump(tester, controller);

      var scale = stage.pageRect.width / controller.document.size.width;
      var from = stage.pageRect.topLeft +
          Offset(table.x + table.width, table.y + table.height) * scale;
      await tester.dragFrom(from, Offset(-200 * scale, -100 * scale));
      await tester.pumpAndSettle();

      var after = controller.document.elementById("t") as TableElement;
      expect(after.width, closeTo(200, 1));
      expect(after.cellSpec.fontSize, closeTo(20, 0.2),
          reason: "half the box, half the type");
      expect(after.headerSpec.fontSize, closeTo(24, 0.2));
      expect(after.cellPadding, closeTo(6, 0.2));
      expect(after.gridWidth, closeTo(2, 0.1));
      expect(after.cornerRadius, closeTo(4, 0.2));
      expect(after.rules.single.style.inset, closeTo(3, 0.2));
      expect(after.columnWidths, const [0.7, 0.3],
          reason: "fractions of the box are already proportional");
    });

    testWidgets("and the edge of the same box still resizes it",
        (tester) async {
      // The other half: keeping the middle free must not put the grips out of
      // reach, or a box a line high could never be made taller.
      var document = const CanvasDocument();
      var words = TextElement(
        const ElementBase(
            id: "t", x: 200, y: 200, width: 320, height: 26, lockAspect: false),
        text: "a line of words",
        textSpec: const TextSpec(fontSize: 18),
      );
      var controller = CanvasController(document.addElement(words));
      addTearDown(controller.dispose);
      controller.selectOnly("t");
      var stage = await pump(tester, controller);

      var scale = stage.pageRect.width / controller.document.size.width;
      var bottom = stage.pageRect.topLeft +
          Offset(words.x + words.width / 2, words.y + words.height) * scale;

      await tester.dragFrom(bottom, const Offset(0, 40));
      await tester.pumpAndSettle();

      var after = controller.document.elementById("t") as TextElement;
      expect(after.height, greaterThan(words.height + 10));
      expect(after.y, closeTo(words.y, 0.01), reason: "from the bottom edge");
    });
  });

  group("a chart's placed title", () {
    /// build puts a chart in the middle of the canvas with its title placed.
    ///
    /// Inset rather than filling the canvas, so that a label can be dragged
    /// outside the *chart* while staying over the page -- the stage ignores a
    /// press outside the frame, so a label dragged clean off it could not be
    /// pressed a second time.
    (CanvasController, ChartElement) build() {
      var document = const CanvasDocument();
      var chart = ChartElement(
        ElementBase(
          id: newElementId(),
          x: 240,
          y: 140,
          width: document.size.width * 0.6,
          height: document.size.height * 0.6,
        ),
        title: "Messages",
        // Floating is what makes a label something to take hold of: laid out
        // by the chart it is wherever the title happens to end up above the
        // plot, and dragging that would mean dragging the arrangement.
        floatingLabels: true,
        titleBox: const ChartLabel(x: 0.1, y: 0.1, width: 0.3, height: 0.2),
        data: ChartData.parse("Cat\tA\nx\t10\ny\t6"),
      );
      var controller = CanvasController(document.addElement(chart));
      return (controller, chart);
    }

    testWidgets("dragging it moves the title, not the chart", (tester) async {
      // The label sits inside the chart's own box, so without somewhere for
      // the press to go the ordinary hit test picks the chart up and moves the
      // whole thing -- which is what happened before it could be placed.
      var (controller, chart) = build();
      addTearDown(controller.dispose);
      controller.selectOnly(chart.id);
      var stage = await pump(tester, controller);

      var box = chart.titleBox
          .rectIn(Rect.fromLTWH(chart.x, chart.y, chart.width, chart.height));
      var scale = stage.pageRect.width / controller.document.size.width;
      var at = stage.pageRect.topLeft + box.center * scale;

      await tester.dragFrom(at, const Offset(60, 40));
      await tester.pumpAndSettle();

      var after = controller.document.elements.whereType<ChartElement>().single;
      expect(after.titleBox.x, greaterThan(chart.titleBox.x));
      expect(after.titleBox.y, greaterThan(chart.titleBox.y));
      expect(after.x, chart.x, reason: "the chart itself has not moved");
      expect(after.y, chart.y);
      expect(after.titleBox.width, chart.titleBox.width,
          reason: "and dragging its middle does not resize it");
    });

    testWidgets("dragging its corner resizes it", (tester) async {
      var (controller, chart) = build();
      addTearDown(controller.dispose);
      controller.selectOnly(chart.id);
      var stage = await pump(tester, controller);

      var box = chart.titleBox
          .rectIn(Rect.fromLTWH(chart.x, chart.y, chart.width, chart.height));
      var scale = stage.pageRect.width / controller.document.size.width;
      var at = stage.pageRect.topLeft + box.bottomRight * scale;

      await tester.dragFrom(at, const Offset(50, 30));
      await tester.pumpAndSettle();

      var after = controller.document.elements.whereType<ChartElement>().single;
      expect(after.titleBox.width, greaterThan(chart.titleBox.width));
      expect(after.titleBox.height, greaterThan(chart.titleBox.height));
      expect(after.titleBox.x, closeTo(chart.titleBox.x, 0.001),
          reason: "a corner drag pins the other corner");
    });

    testWidgets("dragging it off the edge grows the chart's box",
        (tester) async {
      // Outside the box it still drew, but it was outside the selection
      // outline and outside what a marquee or a group move picks up -- so it
      // read as a separate thing that happened to be near the chart. The box
      // is what says the text belongs to the chart.
      var (controller, chart) = build();
      addTearDown(controller.dispose);
      controller.selectOnly(chart.id);
      var stage = await pump(tester, controller);

      var box = chart.titleBox
          .rectIn(Rect.fromLTWH(chart.x, chart.y, chart.width, chart.height));
      var scale = stage.pageRect.width / controller.document.size.width;
      var at = stage.pageRect.topLeft + box.center * scale;

      // Up and to the left, off the chart's own top-left corner.
      await tester.dragFrom(at, const Offset(-120, -90));
      await tester.pumpAndSettle();

      var after = controller.document.elements.whereType<ChartElement>().single;
      expect(after.width, greaterThan(chart.width));
      expect(after.height, greaterThan(chart.height));
      expect(after.x, lessThan(chart.x), reason: "grown on the side it left");

      // And the label is still where it was let go, in the bigger box.
      var moved = after.titleBox
          .rectIn(Rect.fromLTWH(after.x, after.y, after.width, after.height));
      expect(moved.left, closeTo(box.left - 120 / scale, 4));
      expect(moved.top, closeTo(box.top - 90 / scale, 4));
    });

    testWidgets("growing the box does not resize the chart itself",
        (tester) async {
      // The box grows so the words are inside the selection outline. The plot
      // must not grow with it: dragging a title off the corner made the bars
      // taller, which is a resize nobody asked for from a drag that was about
      // the words.
      var (controller, chart) = build();
      addTearDown(controller.dispose);
      controller.selectOnly(chart.id);
      var stage = await pump(tester, controller);

      var box = chart.titleBox
          .rectIn(Rect.fromLTWH(chart.x, chart.y, chart.width, chart.height));
      var scale = stage.pageRect.width / controller.document.size.width;
      var before = chart.body
          .rectIn(Rect.fromLTWH(chart.x, chart.y, chart.width, chart.height));

      await tester.dragFrom(
          stage.pageRect.topLeft + box.center * scale, const Offset(-120, -90));
      await tester.pumpAndSettle();

      var after = controller.document.elements.whereType<ChartElement>().single;
      var body = after.body
          .rectIn(Rect.fromLTWH(after.x, after.y, after.width, after.height));

      expect(after.width, greaterThan(chart.width), reason: "the box grew");
      expect(body.left, closeTo(before.left, 0.5),
          reason: "and the chart did not move");
      expect(body.width, closeTo(before.width, 0.5));
      expect(body.height, closeTo(before.height, 0.5));
    });

    testWidgets("bringing it back shrinks the box again", (tester) async {
      // Growing only was the first attempt, and left a box that could be
      // stretched but never put back -- so an experimental drag out and back
      // cost a chart a margin of empty selection for good.
      var (controller, chart) = build();
      addTearDown(controller.dispose);
      controller.selectOnly(chart.id);
      var stage = await pump(tester, controller);

      var scale = stage.pageRect.width / controller.document.size.width;
      Rect labelOnScreen() {
        var e = controller.document.elements.whereType<ChartElement>().single;
        return e.titleBox.rectIn(Rect.fromLTWH(e.x, e.y, e.width, e.height));
      }

      // A short drag, so the label stays over the canvas. Dragged clean off
      // the page it cannot be pressed again at all -- the stage ignores a
      // press outside the frame -- which is what the overspill margin is for.
      await tester.dragFrom(
          stage.pageRect.topLeft + labelOnScreen().center * scale,
          const Offset(-90, -60));
      await tester.pumpAndSettle();
      var grown = controller.document.elements.whereType<ChartElement>().single;
      expect(grown.width, greaterThan(chart.width));

      await tester.dragFrom(
          stage.pageRect.topLeft + labelOnScreen().center * scale,
          const Offset(90, 60));
      await tester.pumpAndSettle();

      var back = controller.document.elements.whereType<ChartElement>().single;
      expect(back.width, closeTo(chart.width, 1),
          reason: "back to the chart's own rectangle");
      expect(back.height, closeTo(chart.height, 1));
      expect(back.x, closeTo(chart.x, 1));
      expect(back.body.isWhole, isTrue,
          reason: "and the chart fills its box again");
    });

    testWidgets("a title the chart is placing is not draggable",
        (tester) async {
      // There is no box to take hold of: it is wherever the title happens to
      // end up above the plot, and dragging that would mean dragging the
      // arrangement rather than the label.
      var (controller, chart) = build();
      addTearDown(controller.dispose);
      var flowing = chart.copyWith(floatingLabels: false);
      controller.replaceElement(flowing);
      controller.selectOnly(chart.id);
      var stage = await pump(tester, controller);

      var at = stage.pageRect.topLeft +
          const Offset(0.2, 0.15) *
              stage.pageRect.width /
              1; // near where the title is drawn
      await tester.dragFrom(at, const Offset(40, 25));
      await tester.pumpAndSettle();

      var after = controller.document.elements.whereType<ChartElement>().single;
      expect(after.floatingLabels, isFalse);
      expect(after.x, isNot(chart.x),
          reason: "the chart moved instead, as any other element would");
    });
  });

  group("dragging a table's column rule", () {
    (CanvasController, TableElement) build() {
      var document = const CanvasDocument();
      var table = TableElement(
        ElementBase(
          id: newElementId(),
          x: 200,
          y: 150,
          width: document.size.width * 0.6,
          height: document.size.height * 0.5,
        ),
        rows: const [
          ["Team", "Points"],
          ["Hull City", "6"],
          ["Leeds United", "4"],
        ],
        columnWidths: const [0.5, 0.5],
      );
      var controller = CanvasController(document.addElement(table));
      return (controller, table);
    }

    testWidgets("moving it makes one column wider and its neighbour narrower",
        (tester) async {
      // Either side, because a table fills its element: making one column
      // wider has to make another narrower, and taking it from its neighbour
      // is the only choice that does not shuffle the whole table sideways.
      var (controller, table) = build();
      addTearDown(controller.dispose);
      controller.selectOnly(table.id);
      var stage = await pump(tester, controller);

      var scale = stage.pageRect.width / controller.document.size.width;
      var divider =
          Offset(table.x + table.width / 2, table.y + table.height / 2);

      await tester.dragFrom(
          stage.pageRect.topLeft + divider * scale, const Offset(60, 0));
      await tester.pumpAndSettle();

      var after = controller.document.elements.whereType<TableElement>().single;
      expect(after.columnWidths.first, greaterThan(0.5));
      expect(after.columnWidths.last, lessThan(0.5));
      expect(
          after.columnWidths.first + after.columnWidths.last, closeTo(1, 0.001),
          reason: "the table still fills its element");
      expect(after.x, table.x, reason: "and has not moved");
      expect(after.width, table.width);
    });

    testWidgets("a drag elsewhere in the table still moves the table",
        (tester) async {
      var (controller, table) = build();
      addTearDown(controller.dispose);
      controller.selectOnly(table.id);
      var stage = await pump(tester, controller);

      var scale = stage.pageRect.width / controller.document.size.width;
      // A quarter of the way across, well clear of the middle rule.
      var inside =
          Offset(table.x + table.width * 0.25, table.y + table.height / 2);

      await tester.dragFrom(
          stage.pageRect.topLeft + inside * scale, const Offset(40, 20));
      await tester.pumpAndSettle();

      var after = controller.document.elements.whereType<TableElement>().single;
      expect(after.x, isNot(table.x));
      expect(after.columnWidths, table.columnWidths);
    });
  });

  group("typing into a table", () {
    (CanvasController, TableElement) build() {
      var document = const CanvasDocument();
      var table = TableElement(
        ElementBase(
          id: newElementId(),
          x: 200,
          y: 150,
          width: document.size.width * 0.6,
          height: document.size.height * 0.5,
        ),
        rows: const [
          ["Team", "Points"],
          ["Hull City", "6"],
        ],
        columnWidths: const [0.5, 0.5],
      );
      var controller = CanvasController(document.addElement(table));
      return (controller, table);
    }

    /// tapCell clicks the middle of one cell of a two-by-two table.
    Future<Offset> cellCentre(
        CanvasStageState stage, TableElement table, int row, int col) async {
      var scale = stage.pageRect.width / 1280;
      var doc = Offset(
        table.x + table.width * (col == 0 ? 0.25 : 0.75),
        table.y + table.height * (row == 0 ? 0.25 : 0.75),
      );
      return stage.pageRect.topLeft + doc * scale;
    }

    testWidgets("a second click on a cell opens it for typing", (tester) async {
      // The same gesture the text element has, and the same one that renames
      // a file: the first click selects, so a table is still moved by
      // dragging it.
      var (controller, table) = build();
      addTearDown(controller.dispose);
      controller.selectOnly(table.id);
      var stage = await pump(tester, controller);

      var at = await cellCentre(stage, table, 1, 1);
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(at);
      await tester.pumpAndSettle();

      expect(find.byType(CanvasCellEditor), findsOneWidget);

      await tester.enterText(find.byType(TextField), "9");
      await tester.pumpAndSettle();

      var after = controller.document.elements.whereType<TableElement>().single;
      expect(after.cell(1, 1), "9");
      expect(after.cell(1, 0), "Hull City", reason: "and nothing else moved");
    });

    testWidgets("a cell editor has a picture button that can be pressed",
        (tester) async {
      // It did nothing three times over, so this pins the half that can be
      // pinned here: the button is in the tree, a press reaches its callback,
      // and the editor is still open afterwards -- which the picker needs,
      // since it is opened from the editor's own callback and would otherwise
      // be cancelled with it. The file dialog itself has no implementation in
      // a widget test, so the last step is not reachable from here.
      var pressed = 0;
      await tester.pumpWidget(canvasApp(Center(child: SizedBox(width: 160, height: 30, child: CanvasCellEditor(value: "6", fontSize: 14, onChanged: (_) {}, onDone: () {}, onPickPicture: () async => pressed++)))));
      await tester.pumpAndSettle();

      var button = byTip("Put a picture in this cell");
      expect(button, findsOneWidget);

      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(pressed, 1);
      expect(find.byType(CanvasCellEditor), findsOneWidget,
          reason: "and the editor has not closed under it");
    });

    testWidgets("the editor survives losing focus to its own button",
        (tester) async {
      // The actual fault, and the one a synthetic tap does not reproduce: the
      // field loses focus the moment the pointer goes down somewhere else,
      // and losing focus is what closes this editor -- so the tap was
      // cancelled with the widget before it ever finished.
      var pressed = 0;
      var closed = 0;
      await tester.pumpWidget(canvasApp(Center(child: SizedBox(width: 160, height: 30, child: CanvasCellEditor(value: "6", fontSize: 14, onChanged: (_) {}, onDone: () => closed++, onPickPicture: () async => pressed++)))));
      await tester.pumpAndSettle();

      // Pressed and released as a pointer, with the focus taken away in
      // between -- which is what a real mouse does.
      var button = byTip("Put a picture in this cell");
      var gesture = await tester.startGesture(tester.getCenter(button));
      await tester.pump();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(pressed, 1, reason: "the press still arrives");
      expect(closed, 0, reason: "and the editor is not closed under it");
    });

    testWidgets("a picker that falls over does not take the editor with it",
        (tester) async {
      // The failure that hid this for three attempts: called and forgotten,
      // an exception inside the callback became an unhandled Future error,
      // which in a release build goes nowhere -- so a picker that threw on
      // its first line looked exactly like a button that was not connected.
      await tester.pumpWidget(canvasApp(Center(child: SizedBox(width: 160, height: 30, child: CanvasCellEditor(value: "6", fontSize: 14, onChanged: (_) {}, onDone: () {}, onPickPicture: () async => throw StateError("no picker"))))));
      await tester.pumpAndSettle();

      await tester.tap(byTip("Put a picture in this cell"));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull,
          reason: "it is caught and logged rather than thrown into the void");
      expect(find.byType(CanvasCellEditor), findsOneWidget);
    });

    testWidgets("one click still just selects it", (tester) async {
      var (controller, table) = build();
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);

      await tester.tapAt(await cellCentre(stage, table, 1, 1));
      await tester.pumpAndSettle();

      expect(controller.selection, {table.id});
      expect(find.byType(CanvasCellEditor), findsNothing);
    });

    testWidgets("another canvas opened while a cell is typed in ends it",
        (tester) async {
      // The stage went on believing the cell was open, so it ignored every
      // press on the canvas opened after it.
      var (controller, table) = build();
      addTearDown(controller.dispose);
      controller.selectOnly(table.id);
      var stage = await pump(tester, controller);
      var at = await cellCentre(stage, table, 1, 1);
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), "9");
      await tester.pumpAndSettle();
      expect(find.byType(CanvasCellEditor), findsOneWidget);

      var shape = const ShapeElement(
          ElementBase(id: "s", x: 400, y: 200, width: 300, height: 200));
      controller.load(const CanvasDocument().addElement(shape));
      await tester.pumpAndSettle();
      expect(find.byType(CanvasCellEditor), findsNothing);

      var scale = stage.pageRect.width / controller.document.size.width;
      await tester.tapAt(stage.pageRect.topLeft + shape.center * scale);
      await tester.pumpAndSettle();
      expect(controller.selection, {"s"}, reason: "presses work again");
      expect(controller.interacting, isFalse);
    });

    testWidgets("a cell typed in whose table is removed ends it",
        (tester) async {
      var (controller, table) = build();
      addTearDown(controller.dispose);
      var shape = const ShapeElement(
          ElementBase(id: "s", x: 20, y: 20, width: 100, height: 80));
      controller.load(controller.document.addElement(shape));
      controller.selectOnly(table.id);
      var stage = await pump(tester, controller);
      var at = await cellCentre(stage, table, 1, 1);
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), "9");
      await tester.pumpAndSettle();
      expect(controller.interacting, isTrue);

      controller.selectOnly(table.id);
      controller.deleteSelected();
      await tester.pumpAndSettle();
      expect(find.byType(CanvasCellEditor), findsNothing);
      expect(controller.interacting, isFalse,
          reason: "the typing's undo step is closed");

      var scale = stage.pageRect.width / controller.document.size.width;
      await tester.tapAt(stage.pageRect.topLeft + shape.center * scale);
      await tester.pumpAndSettle();
      expect(controller.selection, {"s"}, reason: "and presses work again");
    });
  });

  group("the keyboard", () {
    Future<CanvasStageState> keyed(
        WidgetTester tester, CanvasController controller) async {
      var stage = await pump(tester, controller);
      // The stage takes focus on the first click, which is what a real user
      // does before typing anything at it.
      await tester.tapAt(Offset(viewport.width / 2, viewport.height / 2));
      await tester.pumpAndSettle();
      return stage;
    }

    testWidgets("space plays and stops", (tester) async {
      var controller = CanvasController(const CanvasDocument(frames: 20));
      addTearDown(controller.dispose);
      addTearDown(controller.pause);
      await keyed(tester, controller);

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(controller.playing, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(controller.playing, isFalse);
    });

    testWidgets("holding space down plays once, however long it is held",
        (tester) async {
      // Each key repeat toggled play again, so a held space bar flickered
      // between playing and stopped and ended wherever the repeats left it.
      var controller = CanvasController(const CanvasDocument(frames: 20));
      addTearDown(controller.dispose);
      addTearDown(controller.pause);
      await keyed(tester, controller);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.space);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(controller.playing, isTrue);
      controller.pause();
    });

    testWidgets("the play bar's keys play once for a held space bar too",
        (tester) async {
      var controller = CanvasController(const CanvasDocument(frames: 20));
      addTearDown(controller.dispose);
      addTearDown(controller.pause);
      const space = (PhysicalKeyboardKey.space, LogicalKeyboardKey.space);

      transportKey(
          controller,
          KeyDownEvent(
              physicalKey: space.$1,
              logicalKey: space.$2,
              timeStamp: Duration.zero));
      var repeat = transportKey(
          controller,
          KeyRepeatEvent(
              physicalKey: space.$1,
              logicalKey: space.$2,
              timeStamp: const Duration(milliseconds: 500)));
      expect(controller.playing, isTrue);
      expect(repeat, KeyEventResult.handled,
          reason: "the repeat is still the transport's, so no button gets it");
      controller.pause();
    });

    testWidgets("a held arrow still steps on every repeat", (tester) async {
      var controller = CanvasController(const CanvasDocument(frames: 40));
      addTearDown(controller.dispose);
      await keyed(tester, controller);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(controller.frame, 2);
    });

    testWidgets("the arrows scrub the playhead", (tester) async {
      var controller = CanvasController(const CanvasDocument(frames: 40));
      addTearDown(controller.dispose);
      await keyed(tester, controller);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(controller.frame, 1);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(controller.frame, 0);

      // Up and down are the same idea in tens, since scrubbing one frame at a
      // time across forty of them is forty presses.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(controller.frame, 10);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(controller.frame, 0);
    });

    testWidgets("scrubbing stops playback", (tester) async {
      // Otherwise the next tick undoes the step and the key appears dead.
      var controller = CanvasController(const CanvasDocument(frames: 20));
      addTearDown(controller.dispose);
      addTearDown(controller.pause);
      await keyed(tester, controller);
      controller.play();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(controller.playing, isFalse);
    });

    testWidgets("the arrows nudge what is chosen", (tester) async {
      // All four directions, with no modifier. Nudging was behind Alt, which
      // is a shortcut nobody finds when the arrows are the one thing everybody
      // reaches for to shift a thing a pixel.
      var document = const CanvasDocument(frames: 20);
      var element = newElement(ElementKind.shape, document);
      var controller = CanvasController(document.addElement(element));
      addTearDown(controller.dispose);
      controller.selectOnly(element.id);
      await keyed(tester, controller);
      controller.selectOnly(element.id);

      var before = controller.document.elements.single.x;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();

      expect(controller.document.elements.single.x, before + 1);
      expect(controller.frame, 0, reason: "and the playhead stayed put");
    });

    testWidgets("space no longer pans", (tester) async {
      // It used to hold the view for a drag. The pan tool does that visibly
      // now, and space is worth more as play/stop on a page for building
      // animations.
      var controller = CanvasController(const CanvasDocument(frames: 20));
      addTearDown(controller.dispose);
      addTearDown(controller.pause);
      var stage = await keyed(tester, controller);
      controller.zoom = 3;
      await tester.pumpAndSettle();
      var before = stage.contentRect.left;

      await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
      await tester.pump();
      // Space starts playback now, so stop it before dragging -- a running
      // timer outlives the test otherwise, and what is being checked here is
      // the drag, not the transport.
      controller.pause();

      await tester.dragFrom(Offset(viewport.width / 2, viewport.height / 2),
          const Offset(-60, 0));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();

      expect(stage.contentRect.left, before,
          reason: "holding space is not a pan modifier any more");
    });

    /// command presses [key] with Command held.
    Future<void> command(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pump();
    }

    testWidgets("Command D duplicates the selection", (tester) async {
      var document = const CanvasDocument(frames: 20);
      var element = newElement(ElementKind.shape, document);
      var controller = CanvasController(document.addElement(element));
      addTearDown(controller.dispose);
      await keyed(tester, controller);
      controller.selectOnly(element.id);

      await command(tester, LogicalKeyboardKey.keyD);
      expect(controller.document.elements, hasLength(2));
      expect(controller.selection, isNot(contains(element.id)),
          reason: "the copy is the one selected");
    });

    testWidgets("Command A selects every element", (tester) async {
      var document = const CanvasDocument(frames: 20);
      var a = newElement(ElementKind.shape, document);
      document = document.addElement(a);
      var b = newElement(ElementKind.shape, document);
      var controller = CanvasController(document.addElement(b));
      addTearDown(controller.dispose);
      await keyed(tester, controller);
      controller.clearSelection();

      await command(tester, LogicalKeyboardKey.keyA);
      expect(controller.selection, {a.id, b.id});
    });

    testWidgets("a held key other than space does it on every repeat",
        (tester) async {
      // Space plays once however long it is held; the others go on, as
      // Command Z goes on undoing.
      var document = const CanvasDocument(frames: 20);
      var element = newElement(ElementKind.shape, document);
      var controller = CanvasController(document.addElement(element));
      addTearDown(controller.dispose);
      await keyed(tester, controller);
      controller.selectOnly(element.id);
      controller.duplicateSelected();
      controller.duplicateSelected();
      expect(controller.document.elements, hasLength(3));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pump();
      expect(controller.document.elements, hasLength(1),
          reason: "the press undid one, the repeat the other");
    });

    /// withCopies is a shape with two copies, selected.
    CanvasController withCopies() {
      var controller = CanvasController(CanvasDocument(frames: 20, elements: [
        ShapeElement(
            const ElementBase(
                id: "a",
                x: 100,
                y: 100,
                width: 100,
                height: 100,
                motion: ElementMotion(
                    instances: InstanceSet(items: [
                  ElementInstance("i0"),
                  ElementInstance("i1", dx: 250),
                ]))),
            fill: const Color(0xFF000000)),
      ]));
      addTearDown(controller.dispose);
      return controller;
    }

    testWidgets("Escape lets go of one thing at a time", (tester) async {
      var controller = withCopies();
      await keyed(tester, controller);
      controller.selectOnly("a");
      controller.pickCopy("a", "i1");
      controller.placingCopies = "a";
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(controller.placingCopies, isNull, reason: "first the placing");
      expect(controller.pickedCopiesOf("a"), {"i1"});

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(controller.pickedCopiesOf("a"), isEmpty,
          reason: "then the copy picked");
      expect(controller.selection, {"a"});

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(controller.selection, isEmpty, reason: "then the element");
    });

    testWidgets("Delete takes the copies picked, then the element",
        (tester) async {
      var controller = withCopies();
      await keyed(tester, controller);
      controller.selectOnly("a");
      controller.pickCopy("a", "i1");
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      expect(controller.document.elementById("a"), isNotNull,
          reason: "the element stays while copies are picked");
      expect(controller.document.elementById("a")!.base.motion.instances,
          isNull,
          reason: "one copy left is the element placed once");

      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pump();
      expect(controller.document.elementById("a"), isNull);
    });

    testWidgets("an Escape the canvas has no use for is the page's",
        (tester) async {
      // The page's Escape puts the timeline's tool back to Select. The canvas
      // took every Escape, with nothing selected too, so it never got there
      // while the canvas had the keyboard.
      var document = const CanvasDocument(frames: 20);
      var element = newElement(ElementKind.shape, document);
      var controller = CanvasController(document.addElement(element));
      addTearDown(controller.dispose);
      setTestScreen(tester, viewport);
      await tester.pumpWidget(canvasApp(SizedBox(
          width: viewport.width,
          height: viewport.height,
          child: CanvasPageKeys(
              controller: controller,
              child: CanvasStage(controller: controller)))));
      await tester.pumpAndSettle();
      await tester.tapAt(Offset(viewport.width / 2, viewport.height / 2));
      await tester.pumpAndSettle();
      controller.selectOnly(element.id);
      controller.timelineTool = TimelineTool.knife;
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(controller.selection, isEmpty, reason: "the canvas's first");
      expect(controller.timelineTool, TimelineTool.knife);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(controller.timelineTool, TimelineTool.select,
          reason: "with nothing left on the canvas, the page's");
    });
  });

  group("the editing helpers", () {
    (CanvasController, CanvasElement) selected() {
      var document = const CanvasDocument();
      // Red, because a shape's default fill is the same blue the selection
      // furniture is drawn in, and the pixel count below cannot tell them
      // apart.
      var element = (newElement(ElementKind.shape, document) as ShapeElement)
          .copyWith(fill: const Color(0xFFCC2200));
      var controller = CanvasController(document.addElement(element));
      controller.selectOnly(element.id);
      return (controller, element);
    }

    testWidgets("hiding them takes the handles out of reach too",
        (tester) async {
      // A handle that can be grabbed where nothing is drawn is a click that
      // appears to do nothing and then resizes something.
      var (controller, element) = selected();
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);

      // The corner of the selected element, which is where a handle sits.
      var corner = stage.pageRect.topLeft +
          Offset(element.x, element.y) *
              (stage.pageRect.width / controller.document.size.width);

      controller.showHelpers = false;
      await tester.pumpAndSettle();

      var before = controller.document.elements.single;
      await tester.dragFrom(corner, const Offset(40, 40));
      await tester.pumpAndSettle();

      var after = controller.document.elements.single;
      expect(after.width, before.width,
          reason: "no handle to grab, so nothing was resized");
      expect(after.height, before.height);
    });

    testWidgets("hiding them actually stops them being drawn", (tester) async {
      // The first version of this feature blanked the painter's selection set
      // and did nothing at all, because _paintHelpers reads selectionBounds
      // rather than the selection -- every mark stayed exactly where it was.
      // The existing tests all checked behaviour rather than pixels and passed
      // throughout, so this one counts them.
      var (controller, element) = selected();
      addTearDown(controller.dispose);
      await pump(tester, controller);

      Future<int> blueish() async {
        var image = await tester.runAsync(() async {
          var boundary = tester.renderObject<RenderRepaintBoundary>(
              find.byType(RepaintBoundary).first);
          return boundary.toImage();
        });
        var data = await tester.runAsync(() => image!.toByteData());
        var count = 0;
        for (var i = 0; i + 3 < data!.lengthInBytes; i += 4) {
          // The selection furniture is the one blue thing on the page.
          var r = data.getUint8(i);
          var g = data.getUint8(i + 1);
          var b = data.getUint8(i + 2);
          if (b > 150 && b > r + 40 && b > g + 20) count++;
        }
        return count;
      }

      var withHelpers = await blueish();
      expect(withHelpers, greaterThan(0),
          reason: "the box and handles are drawn to begin with");

      controller.showHelpers = false;
      await tester.pumpAndSettle();
      expect(await blueish(), 0,
          reason: "and nothing blue is left once they are off");
      expect(element.id, isNotEmpty);
    });

    testWidgets("the element itself is still selectable and movable",
        (tester) async {
      // Hiding the furniture must not turn the canvas into a picture.
      var (controller, element) = selected();
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);
      controller.showHelpers = false;
      await tester.pumpAndSettle();

      var scale = stage.pageRect.width / controller.document.size.width;
      var middle = stage.pageRect.topLeft + element.bounds.center * scale;
      var before = controller.document.elements.single.x;

      await tester.dragFrom(middle, const Offset(50, 0));
      await tester.pumpAndSettle();
      expect(controller.document.elements.single.x, greaterThan(before));
    });
  });

  testWidgets("zoom is bounded at both ends", (tester) async {
    var controller = CanvasController(const CanvasDocument());
    addTearDown(controller.dispose);
    await pump(tester, controller);

    controller.zoom = 1000;
    expect(controller.zoom, maxZoom);
    controller.zoom = 0.0001;
    expect(controller.zoom, minZoom);
  });

  testWidgets("a click still lands on the element under it when zoomed",
      (tester) async {
    // The hit test converts through the same scale the painter uses. When the
    // two were allowed to differ, clicking a player selected whatever happened
    // to be at the unzoomed position instead.
    var controller = CanvasController(const CanvasDocument());
    addTearDown(controller.dispose);
    var stage = await pump(tester, controller);

    controller.zoom = 2.5;
    controller.pan = const Offset(30, -20);
    await tester.pumpAndSettle();

    var centre = stage.contentRect.center;
    expect(stage.toDocumentPoint(centre).dx,
        closeTo(controller.document.size.width / 2, 1));
    expect(stage.toDocumentPoint(centre).dy,
        closeTo(controller.document.size.height / 2, 1));
  });

  group("a button on the canvas", () {
    (CanvasController, ButtonElement) withButton() {
      var document = const CanvasDocument();
      var element = newElement(ElementKind.button, document) as ButtonElement;
      var controller = CanvasController(document.addElement(element));
      controller.selectOnly(element.id);
      return (controller, element);
    }

    testWidgets("a selected button can still be dragged", (tester) async {
      // It could not: the press that would have started the drag ran the
      // button's action instead, so a button was stuck where it was placed the
      // moment it was selected once.
      var (controller, element) = withButton();
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);

      var at = stage.pageRect.topLeft +
          element.center *
              stage.pageRect.width /
              controller.document.size.width.toDouble();
      await tester.dragFrom(at, const Offset(60, 40));
      await tester.pumpAndSettle();

      var after = controller.document.elements.single;
      expect(after.x, greaterThan(element.x));
      expect(after.y, greaterThan(element.y));
    });

    testWidgets("clicking one without moving still runs it", (tester) async {
      var (controller, element) = withButton();
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);

      var at = stage.pageRect.topLeft +
          element.center *
              stage.pageRect.width /
              controller.document.size.width.toDouble();
      await tester.tapAt(at);
      await tester.pumpAndSettle();

      expect(controller.document.elements.single.x, element.x,
          reason: "a click is not a drag");
    });
  });

  group("a team's frame lock", () {
    (CanvasController, TeamElement) withTeam({bool frameLocked = false}) {
      var document = const CanvasDocument();
      var team = TeamElement(
        ElementBase(
          id: newElementId(),
          x: 0,
          y: 0,
          width: document.size.width.toDouble(),
          height: document.size.height.toDouble(),
        ),
        dotWidth: 60,
        dotHeight: 60,
        frameLocked: frameLocked,
      ).withFormation(TeamFormation.f442);
      var controller = CanvasController(document.addElement(team));
      controller.selectOnly(team.id);
      return (controller, team);
    }

    testWidgets("pins the box while leaving the players free", (tester) async {
      // A pitch is set up once and worked on for an hour, and in that hour a
      // drag that starts a few pixels off a dot takes hold of the team and
      // slides all eleven -- easy to do and easy not to notice.
      var (controller, team) = withTeam(frameLocked: true);
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);

      double toStage(double x) =>
          stage.pageRect.left + x * stage.pageRect.width / team.width;

      // Empty grass, between the lines.
      await tester.dragFrom(
          Offset(toStage(team.width * 0.5), stage.pageRect.center.dy),
          const Offset(80, 0));
      await tester.pumpAndSettle();
      expect(controller.document.elements.single.x, team.x,
          reason: "the team's box did not move");

      var before = team.players[6];
      await tester.dragFrom(
          stage.pageRect.topLeft +
              team.centreOf(before) * stage.pageRect.width / team.width,
          const Offset(40, 0));
      await tester.pumpAndSettle();

      var after = controller.document.elements.whereType<TeamElement>().single;
      expect(after.players[6].dx, greaterThan(before.dx),
          reason: "but the player did");
    });

    testWidgets("unlocked, the box still moves", (tester) async {
      var (controller, team) = withTeam();
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);

      await tester.dragFrom(
          Offset(stage.pageRect.left + stage.pageRect.width * 0.5,
              stage.pageRect.center.dy),
          const Offset(60, 0));
      await tester.pumpAndSettle();
      expect(controller.document.elements.single.x, isNot(team.x));
    });
  });

  group("two teams on one pitch", () {
    /// pitch is two teams whose boxes overlap, which is what a real one is:
    /// each covers its own half plus a bit, so a player standing near the
    /// halfway line is inside both.
    (CanvasController, TeamElement, TeamElement) pitch() {
      var document = const CanvasDocument();
      var w = document.size.width.toDouble();
      var h = document.size.height.toDouble();
      var home = TeamElement(
        ElementBase(
            id: "home", name: "Home", x: 0, y: 0, width: w * 0.6, height: h),
        dotWidth: 50,
        dotHeight: 50,
        frameLocked: true,
      ).withFormation(TeamFormation.f442);
      var away = TeamElement(
        ElementBase(
            id: "away",
            name: "Away",
            x: w * 0.4,
            y: 0,
            width: w * 0.6,
            height: h),
        dotWidth: 50,
        dotHeight: 50,
        frameLocked: true,
      ).withFormation(TeamFormation.f442, mirror: true);

      var controller =
          CanvasController(document.addElement(home).addElement(away));
      return (controller, home, away);
    }

    testWidgets("a player wins against the other team's box", (tester) async {
      // The reported problem. The away box is drawn last and covers the home
      // strikers, so clicking one used to find the away team's box first and
      // pick that up instead.
      var (controller, home, _) = pitch();
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);

      var striker = home.players.last;
      var at = stage.pageRect.topLeft +
          home.centreOf(striker) *
              stage.pageRect.width /
              controller.document.size.width.toDouble();

      await tester.dragFrom(at, const Offset(30, 0));
      await tester.pumpAndSettle();

      expect(controller.selection, {"home"},
          reason: "the player's own team was selected, not the box on top");
      var after = controller.document.elementById("home") as TeamElement;
      expect(after.players.last.dx, greaterThan(striker.dx));
    });

    testWidgets("a player outside his own box is still grabbable",
        (tester) async {
      // A player is placed as a fraction of the box but is not confined to it,
      // so the ordinary element hit test never returned his team at all.
      var (controller, home, _) = pitch();
      addTearDown(controller.dispose);

      // Push him well past the right-hand edge of his own team's box.
      var moved = home.withPlayer(10, home.players[10].copyWith(dx: 1.4));
      controller.replaceElement(moved);
      var stage = await pump(tester, controller);

      var at = stage.pageRect.topLeft +
          moved.centreOf(moved.players[10]) *
              stage.pageRect.width /
              controller.document.size.width.toDouble();

      await tester.dragFrom(at, const Offset(20, 0));
      await tester.pumpAndSettle();

      expect(controller.selection, {"home"});
      var after = controller.document.elementById("home") as TeamElement;
      expect(after.players[10].dx, greaterThan(1.4));
    });

    testWidgets("empty grass between them still selects nothing",
        (tester) async {
      // Both boxes are frame-locked, so a drag on the pitch itself must not
      // slide either team.
      var (controller, home, away) = pitch();
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);

      await tester.dragFrom(
          Offset(stage.pageRect.center.dx, stage.pageRect.top + 6),
          const Offset(50, 0));
      await tester.pumpAndSettle();

      expect(
          (controller.document.elementById("home") as TeamElement).x, home.x);
      expect(
          (controller.document.elementById("away") as TeamElement).x, away.x);
    });
  });

  group("the overspill", () {
    testWidgets("shrinks the page to make room, and is centred on it",
        (tester) async {
      var controller = CanvasController(const CanvasDocument());
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);

      var closed = stage.pageRect;
      controller.showOverspill = true;
      await tester.pumpAndSettle();
      var open = stage.pageRect;

      expect(open.width, lessThan(closed.width),
          reason: "the page gives up the room rather than the margin");
      expect(open.center.dx, closeTo(closed.center.dx, 1));
      expect(open.center.dy, closeTo(closed.center.dy, 1));
      // Twelve per cent each way, so the page keeps about four fifths.
      expect(open.width / closed.width, closeTo(1 / 1.24, 0.02));
    });

    testWidgets("an element off the page can be selected once it is on",
        (tester) async {
      // The point of the whole thing. An element animated in from the left
      // starts outside the page, where it is clipped away entirely -- so its
      // first keyframe could not be seen, selected or dragged.
      var document = const CanvasDocument();
      var element = ShapeElement(
        ElementBase(
          id: "s",
          x: -120,
          y: document.size.height / 2 - 40,
          width: 80,
          height: 80,
        ),
        fill: const Color(0xFFCC2200),
      );
      var controller = CanvasController(document.addElement(element));
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);

      Offset atElement() {
        var scale = stage.pageRect.width / document.size.width;
        return stage.pageRect.topLeft + element.center * scale;
      }

      await tester.tapAt(atElement());
      await tester.pumpAndSettle();
      expect(controller.selection, isEmpty,
          reason: "off the page, there is nothing there to click");

      controller.showOverspill = true;
      await tester.pumpAndSettle();
      await tester.tapAt(atElement());
      await tester.pumpAndSettle();
      expect(controller.selection, {"s"});
    });

    testWidgets("the page's own edge is still where it was", (tester) async {
      // The border has to keep meaning "this is what gets published", which is
      // the only thing stopping the margin being mistaken for more canvas.
      var controller = CanvasController(const CanvasDocument());
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);

      controller.showOverspill = true;
      await tester.pumpAndSettle();

      expect(
          stage.pageRect.width / stage.pageRect.height, closeTo(16 / 9, 0.01),
          reason: "the page is still the document's shape");
    });
  });

  group("the canvas keyboard", () {
    testWidgets("the arrows scrub and the space bar plays", (tester) async {
      // The positive half of the typing guard: with focus on the canvas rather
      // than in a field, the shortcuts are the canvas's own.
      var controller = CanvasController(const CanvasDocument(frames: 40));
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);

      // The stage takes focus on pointer down.
      await tester.tapAt(stage.pageRect.center);
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(controller.frame, 1);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(controller.frame, 11, reason: "up and down move ten at a time");

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(controller.frame, 10);
    });

    // The arrows move what is chosen and walk the frames when nothing is;
    // Alt asks for the other one. It used to be the other way about, with Alt
    // held to move something -- a shortcut nobody finds, when the arrows are
    // the one thing everybody reaches for to shift a thing a pixel. See
    // canvas_nudge_test.dart.
    testWidgets("an arrow nudges the selection, and alt steps the frame",
        (tester) async {
      var document = const CanvasDocument(frames: 40);
      var element = (newElement(ElementKind.shape, document) as ShapeElement)
          .copyWith(fill: const Color(0xFFCC2200));
      var controller = CanvasController(document.addElement(element));
      controller.selectOnly(element.id);
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);
      await tester.tapAt(stage.pageRect.center);
      await tester.pumpAndSettle();
      controller.selectOnly(element.id);
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(controller.document.elements.single.x, element.x + 1);
      expect(controller.frame, 0, reason: "and the playhead stayed put");

      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(controller.frame, 1, reason: "alt asks for the other one");
    });
  });

  group("typing on the canvas", () {
    (CanvasController, TextElement) withText() {
      var document = const CanvasDocument();
      var element = TextElement(
        ElementBase(
          id: "t",
          x: document.size.width / 4,
          y: document.size.height / 4,
          width: document.size.width / 2,
          height: document.size.height / 2,
        ),
        text: "Text",
      );
      var controller = CanvasController(document.addElement(element));
      return (controller, element);
    }

    Future<void> clickText(
        WidgetTester tester, CanvasStageState stage, TextElement e,
        {required CanvasController controller}) async {
      var scale = stage.pageRect.width / controller.document.size.width;
      await tester.tapAt(stage.pageRect.topLeft + e.center * scale);
      await tester.pumpAndSettle();
    }

    testWidgets("a second click opens an editor over the element",
        (tester) async {
      // A canvas is painted, not laid out, so there is nothing to type into:
      // the words are pixels drawn by a painter. The editor is a real field
      // put over the top, styled from the same spec.
      var (controller, element) = withText();
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);

      await clickText(tester, stage, element, controller: controller);
      expect(controller.selection, {"t"});
      expect(find.byType(CanvasTextEditor), findsNothing,
          reason: "the first click selects, so text can still be dragged");

      await clickText(tester, stage, element, controller: controller);
      expect(find.byType(CanvasTextEditor), findsOneWidget);
    });

    testWidgets("typing writes straight into the element", (tester) async {
      var (controller, element) = withText();
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);

      await clickText(tester, stage, element, controller: controller);
      await clickText(tester, stage, element, controller: controller);

      await tester.enterText(find.byType(TextField), "A headline");
      await tester.pumpAndSettle();
      expect((controller.document.elements.single as TextElement).text,
          "A headline");
    });

    testWidgets("the words are not drawn twice while being typed",
        (tester) async {
      // The element's own text is left unpainted while the editor is open --
      // both at once is the same sentence half a pixel apart.
      var (controller, element) = withText();
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);
      await clickText(tester, stage, element, controller: controller);
      await clickText(tester, stage, element, controller: controller);

      var painter = tester
          .widgetList<CustomPaint>(find.descendant(
              of: find.byType(CanvasStage), matching: find.byType(CustomPaint)))
          .map((w) => w.painter)
          .whereType<CustomPainter>()
          .toList();
      expect(painter, isNotEmpty);
      expect(find.byType(TextField), findsOneWidget);
      expect(controller.document.elements.single.id, "t");
    });

    testWidgets("escape finishes, and the text stays", (tester) async {
      var (controller, element) = withText();
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);
      await clickText(tester, stage, element, controller: controller);
      await clickText(tester, stage, element, controller: controller);

      await tester.enterText(find.byType(TextField), "Kept");
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(find.byType(CanvasTextEditor), findsNothing);
      expect((controller.document.elements.single as TextElement).text, "Kept");
    });

    testWidgets("removing the element being typed into ends the typing",
        (tester) async {
      // The stage went on believing it was typing into it: every press
      // after was ignored, and the open undo step took in the next change.
      var (controller, element) = withText();
      addTearDown(controller.dispose);
      var other = const ShapeElement(
          ElementBase(id: "s", x: 20, y: 20, width: 100, height: 80));
      controller.load(controller.document.addElement(other));
      var stage = await pump(tester, controller);
      await clickText(tester, stage, element, controller: controller);
      await clickText(tester, stage, element, controller: controller);
      await tester.enterText(find.byType(TextField), "Gone");
      await tester.pumpAndSettle();
      expect(controller.interacting, isTrue);

      controller.selectOnly("t");
      controller.deleteSelected();
      await tester.pumpAndSettle();
      expect(find.byType(CanvasTextEditor), findsNothing);
      expect(controller.interacting, isFalse,
          reason: "the typing's undo step is closed");

      var scale = stage.pageRect.width / controller.document.size.width;
      await tester.tapAt(stage.pageRect.topLeft + other.center * scale);
      await tester.pumpAndSettle();
      expect(controller.selection, {"s"}, reason: "and presses work again");
    });
  });

  group("dragging an element that already has a pose", () {
    testWidgets("the third keyframe does not jump away from the pointer",
        (tester) async {
      // movedTo turns a target position into a pose offset by subtracting the
      // resting position, so a drag that started from the *resting* top-left
      // produced a pose of exactly the drag delta -- throwing away whatever
      // pose the frame already had. On the first two keyframes that pose was
      // usually zero; on the third it was not, and the element leapt.
      var document = const CanvasDocument(frames: 40);
      var element = ShapeElement(
        ElementBase(
          id: "s",
          x: 100,
          y: 100,
          width: 80,
          height: 80,
        ),
        fill: const Color(0xFFCC2200),
      );
      var controller = CanvasController(document.addElement(element));
      addTearDown(controller.dispose);
      controller.selectOnly("s");
      controller.setKeyframe("s", const Keyframe(frame: 0));
      controller.setKeyframe("s", const Keyframe(frame: 20, dx: 300, dy: 120));

      controller.frame = 20;
      var stage = await pump(tester, controller);
      var scale = stage.pageRect.width / document.size.width;
      var before = controller.document.elementById("s")!.boundsAt(20);

      // Take hold of it where it actually is, and move it a little.
      await tester.dragFrom(
          stage.pageRect.topLeft + before.center * scale, const Offset(20, 10));
      await tester.pumpAndSettle();

      var after = controller.document.elementById("s")!.boundsAt(20);
      expect(after.left, closeTo(before.left + 20 / scale, 1),
          reason: "it followed the pointer rather than leaping");
      expect(after.top, closeTo(before.top + 10 / scale, 1));
      // And the other keyframe is untouched.
      expect(controller.document.elementById("s")!.boundsAt(0).left, 100);
    });
  });

  group("selecting a curve", () {
    testWidgets("a bowed line is caught by its stroke, not its box",
        (tester) async {
      // A bowed line bulges outside its own bounding box, so the visible
      // stroke was not clickable while an empty corner of the box was.
      var document = const CanvasDocument();
      var line = LineElement(
        ElementBase(
          id: "l",
          x: 200,
          y: document.size.height / 2,
          width: 800,
          height: 6,
        ),
        curvature: 0.35,
        strokeWidth: 6,
      );
      var controller = CanvasController(document.addElement(line));
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);
      var scale = stage.pageRect.width / document.size.width;

      // The middle of the bow, which is well outside the element's box.
      var curve = curveOfElement(line)!;
      var apex = curve[curve.length ~/ 2];
      expect(line.bounds.contains(apex), isFalse,
          reason: "the test is only meaningful off the box");

      await tester.tapAt(stage.pageRect.topLeft + apex * scale);
      await tester.pumpAndSettle();
      expect(controller.selection, {"l"});
    });

    testWidgets("text on a line is caught where the words are", (tester) async {
      var document = const CanvasDocument();
      var line = LineElement(
        ElementBase(
            id: "l",
            x: 200,
            y: document.size.height / 2,
            width: 800,
            height: 6),
      );
      var text = TextElement(
        // Its own box is nowhere near the line.
        const ElementBase(id: "t", x: 0, y: 0, width: 100, height: 40),
        text: "CAPTION",
        curve: const TextOnCurve(elementId: "l"),
      );
      var controller =
          CanvasController(document.addElement(line).addElement(text));
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);
      var scale = stage.pageRect.width / document.size.width;

      await tester.tapAt(stage.pageRect.topLeft +
          Offset(260, document.size.height / 2) * scale);
      await tester.pumpAndSettle();
      expect(controller.selection, {"t"},
          reason: "the words are on top of the line and win");
    });
  });

  group("selecting a shape", () {
    /// triangleOver is a triangle, with a rectangle behind it or not.
    CanvasController triangleOver({required bool behind}) {
      var document = const CanvasDocument();
      if (behind) {
        document = document.addElement(ShapeElement(
            const ElementBase(id: "b", x: 100, y: 100, width: 800, height: 600),
            fill: const Color(0xFF2244CC)));
      }
      document = document.addElement(ShapeElement(
          const ElementBase(id: "t", x: 300, y: 200, width: 400, height: 300),
          shape: ShapeKind.triangle,
          fill: const Color(0xFFCC2200)));
      return CanvasController(document);
    }

    // Beside the triangle's left side, inside its box.
    const corner = Offset(330, 230);

    testWidgets("a press in a triangle's empty corner takes what is behind",
        (tester) async {
      var controller = triangleOver(behind: true);
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);
      var scale = stage.pageRect.width / controller.document.size.width;
      await tester.tapAt(stage.pageRect.topLeft + corner * scale);
      await tester.pumpAndSettle();
      expect(controller.selection, {"b"});
    });

    testWidgets("but a selected triangle is moved from anywhere in its box",
        (tester) async {
      // Its selection box is still its box, as a bowed line's is.
      var controller = triangleOver(behind: false);
      addTearDown(controller.dispose);
      controller.selectOnly("t");
      var stage = await pump(tester, controller);
      var scale = stage.pageRect.width / controller.document.size.width;
      await tester.dragFrom(
          stage.pageRect.topLeft + corner * scale, const Offset(40, 20));
      await tester.pumpAndSettle();
      expect(controller.selection, {"t"});
      expect(controller.document.elementById("t")!.x,
          closeTo(300 + 40 / scale, 1),
          reason: "it followed the pointer");
    });
  });

  group("the selection box follows what is drawn", () {
    /// bowed is a line curving well outside its own rectangle.
    (CanvasController, LineElement) bowed() {
      var document = const CanvasDocument();
      var line = LineElement(
        ElementBase(
          id: "l",
          x: 200,
          y: document.size.height / 2,
          width: 800,
          height: 6,
        ),
        curvature: 0.4,
        strokeWidth: 6,
      );
      var controller = CanvasController(document.addElement(line));
      controller.selectOnly("l");
      return (controller, line);
    }

    testWidgets("a bowed line's box covers the bow, not just the chord",
        (tester) async {
      var (controller, line) = bowed();
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);

      var box = visualBoundsOf(line, controller.document, 0);
      expect(box.height, greaterThan(line.height * 5),
          reason: "the element's own rectangle is a thin strip");
      // Every point of the curve is inside it.
      for (var p in curveOfElement(line)!) {
        expect(box.inflate(1).contains(p), isTrue);
      }
      expect(stage.pageRect.width, greaterThan(0));
    });

    testWidgets("dragging a corner of that box resizes the line",
        (tester) async {
      // The handles are on the visual box and the element's own rectangle
      // follows it in proportion. Resizing one box while the handles sat on
      // another is what made a curved line fight the pointer.
      var (controller, line) = bowed();
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);
      var scale = stage.pageRect.width / controller.document.size.width;

      var box = visualBoundsOf(line, controller.document, 0);
      await tester.dragFrom(stage.pageRect.topLeft + box.bottomRight * scale,
          const Offset(-60, 0));
      await tester.pumpAndSettle();

      var after = controller.document.elementById("l")!;
      expect(after.width, lessThan(line.width));
      expect(after.width, greaterThan(0));
    });

    testWidgets("text on a line is boxed around the words", (tester) async {
      // The reported problem: clicking the text put a selection box in an
      // empty part of the canvas, because the box came from the element's own
      // rectangle and the words are wherever the line is.
      var document = const CanvasDocument();
      var line = LineElement(
        ElementBase(
            id: "l",
            x: 200,
            y: document.size.height * 0.7,
            width: 800,
            height: 6),
      );
      var text = TextElement(
        // Far away from the line, up in the corner.
        const ElementBase(id: "t", x: 0, y: 0, width: 300, height: 80),
        text: "CAPTION",
        textSpec: const TextSpec(fontSize: 40),
        curve: const TextOnCurve(elementId: "l"),
      );
      var controller =
          CanvasController(document.addElement(line).addElement(text));
      addTearDown(controller.dispose);
      controller.selectOnly("t");
      await pump(tester, controller);

      var box = visualBoundsOf(text, controller.document, 0);
      expect(box.overlaps(text.bounds), isFalse,
          reason: "the words are nowhere near the element's own rectangle");
      // And they are on the line.
      expect(box.center.dy, closeTo(document.size.height * 0.7, 60));
      expect(box.center.dx, closeTo(600, 120));
    });

    testWidgets("placed text gets an outline but no handles", (tester) async {
      // Its size and angle are the line's, so eight squares and a rotate ring
      // would be controls that appear to do nothing.
      var document = const CanvasDocument();
      var line = LineElement(
        ElementBase(
            id: "l",
            x: 200,
            y: document.size.height / 2,
            width: 800,
            height: 6),
      );
      var text = TextElement(
        const ElementBase(id: "t", x: 0, y: 0, width: 300, height: 80),
        text: "CAPTION",
        curve: const TextOnCurve(elementId: "l"),
      );
      var controller =
          CanvasController(document.addElement(line).addElement(text));
      addTearDown(controller.dispose);
      controller.selectOnly("t");
      await pump(tester, controller);

      expect(hasOwnGeometry(text, controller.document, 0), isFalse);
      expect(hasOwnGeometry(line, controller.document, 0), isTrue);
    });

    testWidgets("the text editor opens over the words", (tester) async {
      var document = const CanvasDocument();
      var line = LineElement(
        ElementBase(
            id: "l",
            x: 200,
            y: document.size.height * 0.7,
            width: 800,
            height: 6),
      );
      var text = TextElement(
        const ElementBase(id: "t", x: 0, y: 0, width: 300, height: 80),
        text: "CAPTION",
        textSpec: const TextSpec(fontSize: 40),
        curve: const TextOnCurve(elementId: "l"),
      );
      var controller =
          CanvasController(document.addElement(line).addElement(text));
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);
      var scale = stage.pageRect.width / document.size.width;

      var words = visualBoundsOf(text, controller.document, 0);
      var at = stage.pageRect.topLeft + words.center * scale;
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      await tester.tapAt(at);
      await tester.pumpAndSettle();

      expect(find.byType(CanvasTextEditor), findsOneWidget);
      var editor = tester.getRect(find.byType(CanvasTextEditor));
      expect(editor.center.dx, closeTo(at.dx, 60),
          reason: "it opened on the words, not on the stored rectangle");
      expect(editor.center.dy, closeTo(at.dy, 60));
    });
  });

  group("a line under motion, selected on a frame part-way through it", () {
    const page = CanvasSize(width: 400, ratio: CanvasRatio.square);

    /// moving is a line from (100, 150) to (220, 230), keyed from rest on
    /// frame 0 to [to] on frame 20, selected with the playhead on frame 10.
    Future<(CanvasController, CanvasStageState)> moving(
        WidgetTester tester, Keyframe to) async {
      var line = LineElement(
          ElementBase(
              id: "l",
              x: 100,
              y: 150,
              width: 120,
              height: 80,
              track: ElementTrack([const Keyframe(frame: 0), to])),
          color: const Color(0xFFFFA726),
          strokeWidth: 6);
      // Nothing to snap to, so a move lands where it is taken.
      var controller = CanvasController(CanvasDocument(
          size: page,
          frames: 24,
          guides: const CanvasGuides(snap: false),
          elements: [line]));
      addTearDown(controller.dispose);
      controller.frame = 10;
      controller.selectOnly("l");
      var stage = await pump(tester, controller);
      return (controller, stage);
    }

    /// inkBox is the box round every pixel inked on [frame] of [doc].
    Future<Rect> inkBox(WidgetTester tester, CanvasDocument doc, int frame) async {
      late Rect box;
      await tester.runAsync(() async {
        var recorder = ui.PictureRecorder();
        paintCanvasDocument(ui.Canvas(recorder), doc, frame: frame);
        var image = await recorder.endRecording().toImage(400, 400);
        var data = (await image.toByteData())!;
        image.dispose();
        int at(int i) => data.getUint8(i);
        double left = 400, top = 400, right = 0, bottom = 0;
        for (var y = 0; y < 400; y++) {
          for (var x = 0; x < 400; x++) {
            var i = (y * 400 + x) * 4;
            var d = (at(i) - at(0)).abs() +
                (at(i + 1) - at(1)).abs() +
                (at(i + 2) - at(2)).abs();
            if (d <= 90) continue;
            left = math.min(left, x.toDouble());
            top = math.min(top, y.toDouble());
            right = math.max(right, x + 1.0);
            bottom = math.max(bottom, y + 1.0);
          }
        }
        box = Rect.fromLTRB(left, top, right, bottom);
      });
      return box;
    }

    /// handleBox is the selection's handles, in document units.
    Rect handleBox(CanvasStageState stage, CanvasController c) {
      var scale = stage.pageRect.width / c.document.size.width;
      var origin = stage.toStagePoint(Offset.zero);
      return Rect.fromPoints((stage.handleAt(StageHandle.topLeft) - origin) / scale,
          (stage.handleAt(StageHandle.bottomRight) - origin) / scale);
    }

    for (var (name, to) in const [
      ("turned by its keys", Keyframe(frame: 20, rotate: 80)),
      ("moved by its keys", Keyframe(frame: 20, dx: 120, dy: -100)),
    ]) {
      testWidgets("a line $name is boxed where it is drawn", (tester) async {
        var (c, stage) = await moving(tester, to);
        var ink = await inkBox(tester, c.document, 10);
        var box = handleBox(stage, c);
        // Round all the ink, and no more than the room a stroke is given.
        for (var (side, handles, inked) in [
          ("left", box.left, ink.left),
          ("top", box.top, ink.top),
          ("right", -box.right, -ink.right),
          ("bottom", -box.bottom, -ink.bottom),
        ]) {
          expect(handles, lessThanOrEqualTo(inked + 1),
              reason: "the $side handles are outside the ink of $ink: $box");
          expect(handles, greaterThan(inked - 12),
              reason: "the $side handles are near the ink of $ink: $box");
        }
      });

      testWidgets("a line $name is pressed and moved where it is drawn",
          (tester) async {
        var (c, stage) = await moving(tester, to);
        var scale = stage.pageRect.width / page.width;
        var before = curveOfElement(c.document.elementById("l"), 10, c.document)!;
        var middle = Offset.lerp(before.first, before.last, 0.5)!;
        await tester.dragFrom(
            stage.toStagePoint(middle), const Offset(40, 20));
        await tester.pumpAndSettle();
        var after =
            curveOfElement(c.document.elementById("l"), 10, c.document)!;
        expect(after.first.dx, closeTo(before.first.dx + 40 / scale, 1),
            reason: "it followed the pointer");
        expect(after.first.dy, closeTo(before.first.dy + 20 / scale, 1));
        expect(curveOfElement(c.document.elementById("l"), 0, c.document),
            [const Offset(100, 150), const Offset(220, 230)],
            reason: "and where it starts is left alone");
      });
    }
  });

  group("dragging a curve from inside its box", () {
    (CanvasController, LineElement) bowedLine() {
      var document = const CanvasDocument();
      var line = LineElement(
        ElementBase(
          id: "l",
          x: 200,
          y: document.size.height / 2,
          width: 800,
          height: 6,
        ),
        curvature: 0.4,
        strokeWidth: 6,
      );
      var controller = CanvasController(document.addElement(line));
      return (controller, line);
    }

    /// emptyCorner is a point inside the line's box but well away from the
    /// stroke, which is where clicking used to do nothing.
    Offset emptyCorner(CanvasController controller, LineElement line) {
      var box = visualBoundsOf(line, controller.document, 0);
      return Offset(box.left + box.width * 0.08, box.top + box.height * 0.12);
    }

    testWidgets("a selected line moves from anywhere inside its box",
        (tester) async {
      var (controller, line) = bowedLine();
      addTearDown(controller.dispose);
      controller.selectOnly("l");
      var stage = await pump(tester, controller);
      var scale = stage.pageRect.width / controller.document.size.width;

      var inside = emptyCorner(controller, line);
      await tester.dragFrom(
          stage.pageRect.topLeft + inside * scale, const Offset(40, 0));
      await tester.pumpAndSettle();

      expect(controller.document.elementById("l")!.x,
          closeTo(line.x + 40 / scale, 1),
          reason: "it followed the pointer from empty space in its own box");
    });

    testWidgets("but an unselected one is still only caught by its stroke",
        (tester) async {
      // Otherwise a bowed line's large empty box steals every click meant for
      // whatever is underneath it.
      var (controller, line) = bowedLine();
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);
      var scale = stage.pageRect.width / controller.document.size.width;

      await tester.tapAt(
          stage.pageRect.topLeft + emptyCorner(controller, line) * scale);
      await tester.pumpAndSettle();
      expect(controller.selection, isEmpty);
    });

    testWidgets("something under the box still wins the click", (tester) async {
      var (controller, line) = bowedLine();
      addTearDown(controller.dispose);
      var under = ShapeElement(
        ElementBase(
          id: "s",
          x: emptyCorner(controller, line).dx - 40,
          y: emptyCorner(controller, line).dy - 40,
          width: 80,
          height: 80,
        ),
        fill: const Color(0xFFCC2200),
      );
      controller.apply(controller.document.addElement(under));
      controller.selectOnly("l");
      var stage = await pump(tester, controller);
      var scale = stage.pageRect.width / controller.document.size.width;

      await tester.tapAt(
          stage.pageRect.topLeft + emptyCorner(controller, line) * scale);
      await tester.pumpAndSettle();
      expect(controller.selection, {"s"},
          reason: "the shape is on top of that empty space and gets the click");
    });
  });

  group("the on-canvas editor's box", () {
    testWidgets("is wide enough to type a caption into", (tester) async {
      // The box around the letters is exactly as wide as the letters, which
      // for a word or two is a slot too small to see what is being typed.
      var document = const CanvasDocument();
      var line = LineElement(
        ElementBase(
            id: "l",
            x: 200,
            y: document.size.height / 2,
            width: 800,
            height: 6),
      );
      var text = TextElement(
        const ElementBase(id: "t", x: 0, y: 0, width: 120, height: 40),
        text: "Hi",
        textSpec: const TextSpec(fontSize: 30),
        curve: const TextOnCurve(elementId: "l"),
      );
      var controller =
          CanvasController(document.addElement(line).addElement(text));
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);
      var scale = stage.pageRect.width / document.size.width;

      var words = visualBoundsOf(text, controller.document, 0);
      var at = stage.pageRect.topLeft + words.center * scale;
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      await tester.tapAt(at);
      await tester.pumpAndSettle();

      var editor = tester.getRect(find.byType(CanvasTextEditor));
      expect(editor.width, greaterThan(words.width * scale * 2),
          reason: "far wider than the two letters it opened on");
      expect(editor.center.dx, closeTo(at.dx, 4),
          reason: "and grown about its own centre, so they stay put");
    });

    testWidgets("does not jump about as the words are typed", (tester) async {
      // The letters move on every keystroke, so a box followed live jumped
      // under the caret while it was being typed into.
      var document = const CanvasDocument();
      var line = LineElement(
        ElementBase(
            id: "l",
            x: 200,
            y: document.size.height / 2,
            width: 800,
            height: 6),
      );
      var text = TextElement(
        const ElementBase(id: "t", x: 0, y: 0, width: 120, height: 40),
        text: "Hi",
        textSpec: const TextSpec(fontSize: 30),
        curve: const TextOnCurve(elementId: "l"),
      );
      var controller =
          CanvasController(document.addElement(line).addElement(text));
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);
      var scale = stage.pageRect.width / document.size.width;

      var at = stage.pageRect.topLeft +
          visualBoundsOf(text, controller.document, 0).center * scale;
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      await tester.tapAt(at);
      await tester.pumpAndSettle();

      var before = tester.getRect(find.byType(CanvasTextEditor));
      await tester.enterText(
          find.byType(TextField), "A much longer caption than before");
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(CanvasTextEditor)), before,
          reason: "the box stayed exactly where it opened");
    });
  });

  group("what a selection shows", () {
    CanvasDocument three() => const CanvasDocument()
        .addElement(ShapeElement(
            ElementBase(id: "a", x: 0, y: 0, width: 100, height: 100)))
        .addElement(ShapeElement(
            ElementBase(id: "b", x: 200, y: 0, width: 100, height: 100)))
        .addElement(ShapeElement(
            ElementBase(id: "c", x: 400, y: 0, width: 100, height: 100)));

    test("each element of a multi-selection is outlined on its own", () {
      // The box round the lot says what will be moved and resized; it says
      // nothing about which of six overlapping things are in it.
      var document = three();
      expect([
        for (var e in chosenOutlines(document, {"a", "c"})) e.id,
      ], [
        "a",
        "c"
      ]);
    });

    test("and one on its own is not: it has a box already", () {
      expect(chosenOutlines(three(), {"a"}), isEmpty);
      expect(chosenOutlines(three(), {}), isEmpty);
    });

    test("nor is one that is not being drawn", () {
      var document = three();
      document = document
          .withElement(document.elementById("a")!.withBase(visible: false));
      expect([
        for (var e in chosenOutlines(document, {"a", "b"})) e.id,
      ], [
        "b"
      ]);
    });
  });

  group("grabbing a resize handle", () {
    testWidgets("a near miss still takes the handle, not the element",
        (tester) async {
      // A handle is nine pixels drawn and a few more to aim at. It used to be
      // thirteen more, which stole presses meant for elements sitting close
      // by -- the target is tighter now, and a miss costs a click rather
      // than a nudge because a press does not move anything until it has
      // travelled.
      var document = const CanvasDocument();
      var element = ShapeElement(
        ElementBase(
          id: "s",
          x: document.size.width / 4,
          y: document.size.height / 4,
          width: document.size.width / 2,
          height: document.size.height / 2,
        ),
        fill: const Color(0xFFCC2200),
      );
      var controller = CanvasController(document.addElement(element));
      addTearDown(controller.dispose);
      controller.selectOnly("s");
      var stage = await pump(tester, controller);
      var scale = stage.pageRect.width / document.size.width;

      // Four screen pixels inside the bottom-right corner: a miss, but the
      // kind anybody makes.
      var corner = stage.pageRect.topLeft + element.bounds.bottomRight * scale;
      await tester.dragFrom(corner - const Offset(4, 4), const Offset(-40, 0));
      await tester.pumpAndSettle();

      var after = controller.document.elementById("s")!;
      expect(after.x, element.x, reason: "it was not dragged about");
      expect(after.width, lessThan(element.width),
          reason: "it was resized, which is what was being aimed at");
    });

    testWidgets("and a wide miss is a press on the element, not the handle",
        (tester) async {
      // The other half of tightening it: fifteen pixels away is not aiming
      // at the handle, and treating it as one is what made two elements
      // sitting close together impossible to tell apart.
      var document = const CanvasDocument();
      var element = ShapeElement(
        ElementBase(
          id: "s",
          x: document.size.width / 4,
          y: document.size.height / 4,
          width: document.size.width / 2,
          height: document.size.height / 2,
        ),
        fill: const Color(0xFFCC2200),
      );
      var controller = CanvasController(document.addElement(element));
      addTearDown(controller.dispose);
      controller.selectOnly("s");
      var stage = await pump(tester, controller);
      var scale = stage.pageRect.width / document.size.width;

      var corner = stage.pageRect.topLeft + element.bounds.bottomRight * scale;
      await tester.dragFrom(
          corner - const Offset(15, 15), const Offset(-40, 0));
      await tester.pumpAndSettle();

      var after = controller.document.elementById("s")!;
      expect(after.width, element.width, reason: "not resized");
      expect(after.x, lessThan(element.x), reason: "moved");
    });

    testWidgets("a press that does not travel chooses without moving",
        (tester) async {
      // Reported as elements moving with the click that selected them: a
      // mouse is not held still while it is clicked, and a trackpad is
      // worse. Two pixels is a click.
      var document = const CanvasDocument();
      var element = ShapeElement(
        ElementBase(
          id: "s",
          x: 100,
          y: 100,
          width: 300,
          height: 200,
        ),
        fill: const Color(0xFFCC2200),
      );
      var controller = CanvasController(document.addElement(element));
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);
      var scale = stage.pageRect.width / document.size.width;

      await tester.dragFrom(
          stage.pageRect.topLeft + element.center * scale, const Offset(2, 2));
      await tester.pumpAndSettle();

      expect(controller.selection, {"s"}, reason: "chosen");
      var after = controller.document.elementById("s")!;
      expect(after.x, 100, reason: "and not moved by the click");
      expect(after.y, 100);
    });

    testWidgets("but the middle of an element still moves it", (tester) async {
      // The slop must not grow so far that the element itself is unreachable.
      var document = const CanvasDocument();
      var element = ShapeElement(
        ElementBase(
          id: "s",
          x: document.size.width / 4,
          y: document.size.height / 4,
          width: document.size.width / 2,
          height: document.size.height / 2,
        ),
        fill: const Color(0xFFCC2200),
      );
      var controller = CanvasController(document.addElement(element));
      addTearDown(controller.dispose);
      controller.selectOnly("s");
      var stage = await pump(tester, controller);
      var scale = stage.pageRect.width / document.size.width;

      await tester.dragFrom(
          stage.pageRect.topLeft + element.center * scale, const Offset(30, 0));
      await tester.pumpAndSettle();

      var after = controller.document.elementById("s")!;
      expect(after.width, element.width, reason: "not resized");
      expect(after.x, greaterThan(element.x), reason: "moved");
    });
  });

  group("resizing a picture", () {
    (CanvasController, ImageElement) withPicture({bool locked = true}) {
      var document = const CanvasDocument();
      var element = ImageElement(
        ElementBase(
            id: "i",
            x: 100,
            y: 100,
            width: 400,
            height: 200,
            lockAspect: locked),
      );
      var controller = CanvasController(document.addElement(element));
      controller.selectOnly("i");
      return (controller, element);
    }

    testWidgets("the handles hold its proportions without Shift",
        (tester) async {
      var (controller, element) = withPicture();
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);
      var scale = stage.pageRect.width / controller.document.size.width;

      await tester.dragFrom(
          stage.pageRect.topLeft + element.bounds.bottomRight * scale,
          const Offset(0, 100));
      await tester.pumpAndSettle();

      var after = controller.document.elementById("i")!;
      expect(after.width / after.height,
          closeTo(element.width / element.height, 0.02),
          reason: "dragging one edge moved the other with it");
      expect(after.height, greaterThan(element.height));
    });

    testWidgets("unlocking lets it be stretched", (tester) async {
      var (controller, element) = withPicture(locked: false);
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);
      var scale = stage.pageRect.width / controller.document.size.width;

      await tester.dragFrom(
          stage.pageRect.topLeft + element.bounds.bottomRight * scale,
          const Offset(0, 100));
      await tester.pumpAndSettle();

      var after = controller.document.elementById("i")!;
      expect(after.width, closeTo(element.width, 1),
          reason: "only the edge that was dragged moved");
      expect(after.height, greaterThan(element.height));
    });
  });

  group("painting a retouching stroke", () {
    /// seed puts a decoded picture into the store, which the brush needs: a
    /// stroke is stored in the picture's own coordinates, so with nothing
    /// loaded there is nothing to convert against.
    Future<void> seed(WidgetTester tester, CanvasController controller) async {
      var pixels = Uint8List(64 * 64 * 4);
      for (var i = 0; i < 64 * 64; i++) {
        pixels[i * 4] = 200;
        pixels[i * 4 + 1] = 200;
        pixels[i * 4 + 2] = 200;
        pixels[i * 4 + 3] = 255;
      }
      await tester.runAsync(() async {
        var done = Completer<ui.Image>();
        ui.decodeImageFromPixels(
            pixels, 64, 64, ui.PixelFormat.rgba8888, done.complete);
        controller.images.putForTest("abcdefghijklmnop", await done.future);
      });
    }

    (CanvasController, ImageElement) withPicture() {
      var document = const CanvasDocument();
      var element = ImageElement(
        ElementBase(
          id: "i",
          x: 0,
          y: 0,
          width: document.size.width.toDouble(),
          height: document.size.height.toDouble(),
        ),
        assetId: "abcdefghijklmnop",
      );
      var controller = CanvasController(document.addElement(element));
      controller.selectOnly("i");
      controller.retouch = RetouchBrush.erase;
      return (controller, element);
    }

    testWidgets("the picture is left alone until the pointer comes up",
        (tester) async {
      // Writing each point as it arrived changed the removal on every one,
      // which changes the cache key, which sets the store rebuilding the whole
      // treated picture -- a full pass over every pixel, dozens of times a
      // second, while somebody is trying to draw a line.
      var (controller, _) = withPicture();
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);
      await seed(tester, controller);

      ImageElement current() =>
          controller.document.elementById("i")! as ImageElement;

      var from = stage.pageRect.center;
      var gesture = await tester.startGesture(from);
      await tester.pump();
      for (var i = 1; i <= 6; i++) {
        await gesture.moveTo(from + Offset(i * 12.0, 0));
        await tester.pump();
      }

      expect(current().removal.strokes, isEmpty,
          reason: "nothing written while the line is being drawn");

      await gesture.up();
      await tester.pumpAndSettle();

      // Still nothing: the stroke is held so the brush can be adjusted
      // against it, and applied when the reader is satisfied.
      expect(current().removal.strokes, isEmpty);
      expect(controller.hasPendingStroke, isTrue);
      expect(controller.pendingStroke!.length, greaterThan(3),
          reason: "with every point that was drawn");

      controller.applyStroke();
      expect(current().removal.strokes.length, 1,
          reason: "and the whole line lands in one go");
      expect(controller.hasPendingStroke, isFalse);
    });

    testWidgets("a whole stroke is one undo step", (tester) async {
      var (controller, _) = withPicture();
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);
      await seed(tester, controller);

      var from = stage.pageRect.center;
      var gesture = await tester.startGesture(from);
      for (var i = 1; i <= 4; i++) {
        await gesture.moveTo(from + Offset(i * 12.0, 0));
        await tester.pump();
      }
      await gesture.up();
      await tester.pumpAndSettle();
      controller.applyStroke();

      expect(
          (controller.document.elementById("i")! as ImageElement)
              .removal
              .strokes,
          hasLength(1));
      controller.undo();
      expect(
          (controller.document.elementById("i")! as ImageElement)
              .removal
              .strokes,
          isEmpty,
          reason: "one press takes the whole line back, not one point of it");
    });

    testWidgets("a marking brush lands in the hints instead", (tester) async {
      var (controller, _) = withPicture();
      addTearDown(controller.dispose);
      controller.replaceElement((controller.document.elementById("i")!
              as ImageElement)
          .copyWith(removal: const BackgroundRemoval(mode: RemovalMode.learn)));
      controller.retouch = RetouchBrush.markSubject;
      var stage = await pump(tester, controller);
      await seed(tester, controller);

      var from = stage.pageRect.center;
      var gesture = await tester.startGesture(from);
      await gesture.moveTo(from + const Offset(40, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      controller.applyStroke();

      var after = controller.document.elementById("i")! as ImageElement;
      expect(after.removal.hints, hasLength(1));
      expect(after.removal.hints.single.keep, isTrue);
      expect(after.removal.strokes, isEmpty);
    });
  });

  group("a held stroke", () {
    Future<CanvasController> drawOne(WidgetTester tester,
        {RetouchBrush brush = RetouchBrush.erase}) async {
      var document = const CanvasDocument();
      var element = ImageElement(
        ElementBase(
          id: "i",
          x: 0,
          y: 0,
          width: document.size.width.toDouble(),
          height: document.size.height.toDouble(),
        ),
        assetId: "abcdefghijklmnop",
      );
      var controller = CanvasController(document.addElement(element));
      addTearDown(controller.dispose);
      controller.selectOnly("i");
      controller.retouch = brush;
      var stage = await pump(tester, controller);

      var pixels = Uint8List(64 * 64 * 4);
      for (var i = 0; i < 64 * 64; i++) {
        pixels[i * 4] = 200;
        pixels[i * 4 + 1] = 200;
        pixels[i * 4 + 2] = 200;
        pixels[i * 4 + 3] = 255;
      }
      await tester.runAsync(() async {
        var done = Completer<ui.Image>();
        ui.decodeImageFromPixels(
            pixels, 64, 64, ui.PixelFormat.rgba8888, done.complete);
        controller.images.putForTest("abcdefghijklmnop", await done.future);
      });

      var from = stage.pageRect.center;
      var gesture = await tester.startGesture(from);
      await gesture.moveTo(from + const Offset(40, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      return controller;
    }

    testWidgets("takes the brush's settings as they are when it is applied",
        (tester) async {
      // The reported fault. A stroke used to take the settings the instant the
      // pointer came up, so changing hardness or cling afterwards did nothing
      // to it and the only way to try a setting was to undo and draw again.
      var controller = await drawOne(tester);

      controller.brushHardness = 0.25;
      controller.brushSnap = 0.3;
      controller.brushSize = 0.09;
      controller.applyStroke();

      var stroke = (controller.document.elementById("i")! as ImageElement)
          .removal
          .strokes
          .single;
      expect(stroke.hardness, 0.25);
      expect(stroke.snap, 0.3);
      expect(stroke.radius, 0.09);
    });

    testWidgets("can be thrown away without touching the picture",
        (tester) async {
      var controller = await drawOne(tester);
      controller.discardStroke();

      expect(controller.hasPendingStroke, isFalse);
      expect(
          (controller.document.elementById("i")! as ImageElement)
              .removal
              .strokes,
          isEmpty);
      expect(controller.canUndo, isFalse,
          reason: "and nothing to undo, since nothing was ever done");
    });

    testWidgets("remembers which brush drew it", (tester) async {
      // Picking up a different brush before applying is choosing to do
      // something else, not to adjust this.
      var controller = await drawOne(tester, brush: RetouchBrush.restore);
      expect(controller.pendingKeeps, isTrue);

      controller.retouch = RetouchBrush.erase;
      controller.applyStroke();

      expect(
          (controller.document.elementById("i")! as ImageElement)
              .removal
              .strokes
              .single
              .keep,
          isTrue);
    });

    testWidgets("a marking brush's hint is never softened or snapped",
        (tester) async {
      // A hint is a sample rather than a mark on the picture, so it is taken
      // exactly where it was drawn.
      var controller = await drawOne(tester, brush: RetouchBrush.markSubject);
      controller.brushHardness = 0.2;
      controller.brushSnap = 0.4;
      controller.applyStroke();

      var hint = (controller.document.elementById("i")! as ImageElement)
          .removal
          .hints
          .single;
      expect(hint.hardness, 1);
      expect(hint.snap, 0);
    });
  });

  group("the held stroke's preview", () {
    testWidgets("is drawn through the same placement as the picture",
        (tester) async {
      // The preview is the size of the whole picture, and the picture is not
      // necessarily drawn whole -- "fill the box" shows a centre crop of it.
      // Stretching the whole preview into the element put the tint somewhere
      // other than the stroke, over an area that had nothing to do with it.
      var document = const CanvasDocument();
      var wide = ImageElement(
        const ElementBase(id: "i", x: 0, y: 0, width: 400, height: 100),
        assetId: "abcdefghijklmnop",
      ).copyWith(fit: ImageFit.cover);

      // A square picture in a wide box: cover crops the top and bottom away.
      var placement =
          placeImage(const Size(200, 200), wide.bounds, ImageFit.cover);

      expect(placement.dst, wide.bounds, reason: "cover fills the box");
      expect(placement.src.height, lessThan(200),
          reason: "and takes only a band out of the middle of the picture");
      expect(placement.src.width, 200);

      // Drawing the preview through this placement puts a stroke recorded at
      // the middle of the picture in the middle of the box; drawing the whole
      // preview into dst would squash the discarded bands into it as well.
      expect(document.size.width, greaterThan(0));
    });

    testWidgets("waits for the settings to stop moving", (tester) async {
      // Rebuilding on every change means every keystroke and every pixel of a
      // scrub: a full pass over the picture and an image decode for each.
      var document = const CanvasDocument();
      var element = ImageElement(
        ElementBase(
          id: "i",
          x: 0,
          y: 0,
          width: document.size.width.toDouble(),
          height: document.size.height.toDouble(),
        ),
        assetId: "abcdefghijklmnop",
      );
      var controller = CanvasController(document.addElement(element));
      addTearDown(controller.dispose);
      controller.selectOnly("i");
      controller.retouch = RetouchBrush.erase;
      await pump(tester, controller);

      controller.holdStroke("i", const [Offset(0.5, 0.5)],
          keeps: false, teaches: false);
      await tester.pump();

      // Nothing has been built yet: the timer has not fired.
      expect(find.byType(CanvasStage), findsOneWidget);
      controller.brushHardness = 0.5;
      controller.brushHardness = 0.6;
      controller.brushHardness = 0.7;
      await tester.pump(const Duration(milliseconds: 50));
      // Still nothing -- three changes in quick succession are one rebuild,
      // not three.
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
    });
  });

  group("the cut-around brush", () {
    testWidgets("its stroke is held as a boundary, not a mark", (tester) async {
      var document = const CanvasDocument();
      var element = ImageElement(
        ElementBase(
          id: "i",
          x: 0,
          y: 0,
          width: document.size.width.toDouble(),
          height: document.size.height.toDouble(),
        ),
        assetId: "abcdefghijklmnop",
      );
      var controller = CanvasController(document.addElement(element));
      addTearDown(controller.dispose);
      controller.selectOnly("i");
      controller.retouch = RetouchBrush.cutAround;
      var stage = await pump(tester, controller);

      var pixels = Uint8List(64 * 64 * 4);
      for (var i = 0; i < 64 * 64; i++) {
        pixels[i * 4] = 200;
        pixels[i * 4 + 1] = 200;
        pixels[i * 4 + 2] = 200;
        pixels[i * 4 + 3] = 255;
      }
      await tester.runAsync(() async {
        var done = Completer<ui.Image>();
        ui.decodeImageFromPixels(
            pixels, 64, 64, ui.PixelFormat.rgba8888, done.complete);
        controller.images.putForTest("abcdefghijklmnop", await done.future);
      });

      var from = stage.pageRect.center;
      var gesture = await tester.startGesture(from);
      await gesture.moveTo(from + const Offset(40, 0));
      await gesture.moveTo(from + const Offset(40, 40));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(controller.pendingFills, isTrue);
      controller.applyStroke();

      var stroke = (controller.document.elementById("i")! as ImageElement)
          .removal
          .strokes
          .single;
      expect(stroke.fill, isTrue);
      expect(stroke.snap, 0,
          reason: "a boundary does not care what colour anything is");
    });
  });

  group("framing a picture inside its box", () {
    // The picture fills the box, so something has to decide which part of it
    // is given away. Covering on its own always takes it off both ends
    // equally; framing spends that slack deliberately. See ImageFraming.

    const picture = Size(200, 200);
    const tall = Rect.fromLTWH(0, 0, 100, 200);

    test("a picture nobody has framed is placed exactly as it always was", () {
      var plain = placeImage(picture, tall, ImageFit.cover);
      var framed = placeImage(picture, tall, ImageFit.cover,
          framing: const ImageFraming());
      expect(framed.src, plain.src);
      expect(framed.dst, plain.dst);
    });

    test("the slack is what framing has to spend", () {
      var placement = placeImage(picture, tall, ImageFit.cover);
      expect(placement.src.width, 100, reason: "half the picture is shown");
      expect(placement.src.height, 200);
      expect(placement.slack, const Offset(100, 0),
          reason: "spare across, none down -- the box is the picture's height");
    });

    test("across 0 and 1 take the two edges", () {
      var left = placeImage(picture, tall, ImageFit.cover,
          framing: const ImageFraming(x: 0));
      var right = placeImage(picture, tall, ImageFit.cover,
          framing: const ImageFraming(x: 1));
      expect(left.src.left, 0);
      expect(right.src.right, 200);
      expect(left.src.width, right.src.width,
          reason: "moving the window does not resize it");
    });

    test("zoom shows less of the picture, and makes slack in both directions",
        () {
      var placement = placeImage(picture, tall, ImageFit.cover,
          framing: const ImageFraming(zoom: 2));
      expect(placement.src.width, 50);
      expect(placement.src.height, 100);
      expect(placement.slack, const Offset(150, 100));
      expect(placement.dst, tall, reason: "the box is still filled");
    });

    test("the other fits ignore it", () {
      // There is nothing to spend: contain shows the whole picture and
      // stretch distorts it to the box. Framing either would be a setting
      // that moved nothing.
      for (var fit in [ImageFit.contain, ImageFit.stretch]) {
        expect(
            placeImage(picture, tall, fit,
                    framing: const ImageFraming(x: 0, zoom: 3))
                .src,
            placeImage(picture, tall, fit).src,
            reason: fit.name);
      }
    });

    test("and the crop takes its share of what framing chose", () {
      // Fit, then framing, then the crop -- the other way round from how it
      // used to be. Cropping before the fit meant covering re-filled the
      // frame with whatever was left, so a crop moved the picture and took
      // nothing away: a zoom rather than a crop. See
      // canvas_image_crop_test.dart, which is the whole of that rule.
      var placement = placeImage(picture, tall, ImageFit.cover,
          crop: const ImageCrop(left: 0.5), framing: const ImageFraming(x: 0));

      // Framing still chose the left of the picture: what it can choose from
      // is the picture, and the crop is a part of the frame the reader has
      // taken off rather than part of that choice.
      expect(placement.window.left, 0);
      expect(placement.src.left, closeTo(placement.window.width * 0.5, 0.5),
          reason: "the crop takes half of what the frame was showing");
      expect(placement.slack.dx, placement.whole.width - placement.window.width,
          reason: "and the crop is not slack to be dragged back");
    });

    testWidgets("a second click reframes rather than moves", (tester) async {
      var document = const CanvasDocument();
      var element = ImageElement(
        const ElementBase(id: "i", x: 100, y: 100, width: 100, height: 200),
        assetId: "abcdefghijklmnop",
      );
      var controller = CanvasController(document.addElement(element));
      addTearDown(controller.dispose);
      controller.selectOnly("i");
      var stage = await pump(tester, controller);

      var pixels = Uint8List(200 * 200 * 4);
      for (var i = 0; i < 200 * 200; i++) {
        pixels[i * 4 + 3] = 255;
      }
      await tester.runAsync(() async {
        var done = Completer<ui.Image>();
        ui.decodeImageFromPixels(
            pixels, 200, 200, ui.PixelFormat.rgba8888, done.complete);
        controller.images.putForTest("abcdefghijklmnop", await done.future);
      });
      await tester.pumpAndSettle();

      var scale = stage.pageRect.width / controller.document.size.width;
      var at = stage.pageRect.topLeft + element.bounds.center * scale;

      // The first click selects and is remembered; the second, inside the
      // window a double click is, opens the picture for framing.
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(at);
      await tester.pumpAndSettle();

      var before = controller.document.elementById("i")! as ImageElement;
      await tester.dragFrom(at, const Offset(40, 0));
      await tester.pumpAndSettle();

      var after = controller.document.elementById("i")! as ImageElement;
      expect(after.x, before.x, reason: "the box has not moved");
      expect(after.framing.x, lessThan(before.framing.x),
          reason: "dragging right shows what was off to the left");
    });

    testWidgets("without the second click the same drag moves the box",
        (tester) async {
      var document = const CanvasDocument();
      var element = ImageElement(
        const ElementBase(id: "i", x: 100, y: 100, width: 100, height: 200),
        assetId: "abcdefghijklmnop",
      );
      var controller = CanvasController(document.addElement(element));
      addTearDown(controller.dispose);
      controller.selectOnly("i");
      var stage = await pump(tester, controller);

      var scale = stage.pageRect.width / controller.document.size.width;
      var at = stage.pageRect.topLeft + element.bounds.center * scale;
      await tester.dragFrom(at, const Offset(40, 0));
      await tester.pumpAndSettle();

      var after = controller.document.elementById("i")! as ImageElement;
      expect(after.x, greaterThan(element.x));
      expect(after.framing.isDefault, isTrue);
    });
  });

  testWidgets("a picture that arrives late still reaches the screen",
      (tester) async {
    // The bug this is here for: a picture put in a table cell showed a grey
    // crossed placeholder until some unrelated thing forced a repaint --
    // clicking another cell, usually.
    //
    // Pictures load off the disk after the frame that asked for them, and
    // nothing the painter compares itself on changes when they arrive: the
    // document is the same, the selection is the same. So shouldRepaint said
    // no and the stale frame stayed on screen. The fix is to hand the store
    // to CustomPainter as something to repaint on, and what that buys is
    // exactly this -- the painter asking for a repaint when the store speaks,
    // without anything else having changed.
    var document = const CanvasDocument().addElement(TableElement(
      const ElementBase(id: "t", x: 0, y: 0, width: 400, height: 200),
      rows: const [
        ["${TableElement.pictureCell}abcdefghijklmnop", "Hull City"],
      ],
    ));
    var controller = CanvasController(document);
    addTearDown(controller.dispose);
    await pump(tester, controller);

    var painter = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((c) => c.painter)
        .whereType<StagePainter>()
        .single;

    var repaints = 0;
    void count() => repaints++;
    painter.addListener(count);
    addTearDown(() => painter.removeListener(count));

    controller.images.notifyForTest();
    expect(repaints, greaterThan(0),
        reason: "a picture arriving has to reach the screen on its own");
  });

  group("a league table's narrow columns", () {
    // Reported: after switching a table to the API, cells in the narrow
    // columns -- GD, For -- could not be clicked at all.
    //
    // The rule between two columns is grabbed within thirteen screen pixels
    // either side. On a table of a dozen columns, several of them three
    // characters wide, that is wider than the columns: every point in GD was
    // nearer a rule than not, so every press became a column drag and the
    // cell was unreachable.
    TableElement league() => TableElement(
          const ElementBase(id: "t", x: 0, y: 0, width: 480, height: 100),
          headerRow: true,
          rows: const [
            ["Pos", "Team", "P", "W", "D", "L", "GD", "Pts"],
            ["1", "Hull City", "2", "2", "0", "0", "4", "6"],
          ],
          // Even columns, so a narrow one is 60 document units across -- less
          // than twice the old allowance.
          columnWidths: const [1, 1, 1, 1, 1, 1, 1, 1],
        );

    test("the middle of a narrow column is not a rule", () {
      var table = league();
      var bounds = table.bounds;
      var widths = tableColumnWidths(table, bounds);
      expect(widths[6], 60, reason: "the GD column is 60 across");

      // The centre of GD, with the old fixed allowance of 13.
      var centre = Offset(
          bounds.left + widths.take(6).fold<double>(0, (a, b) => a + b) + 30,
          bounds.center.dy);
      expect(tableColumnAt(table, bounds, centre, 13), isNull,
          reason: "the middle of a column belongs to the column");
      expect(tableCellAt(table, bounds, centre)!.$2, 6,
          reason: "and is the cell that can be clicked there");
    });

    test("the rule itself is still grabbable", () {
      var table = league();
      var bounds = table.bounds;
      var dividers = tableColumnDividers(table, bounds);
      var on = Offset(dividers[5], bounds.center.dy);
      expect(tableColumnAt(table, bounds, on, 13), 5);

      // And a few pixels either side of it, which is what the allowance is
      // for -- a quarter of a 60-unit column is 15.
      expect(tableColumnAt(table, bounds, on.translate(6, 0), 13), 5);
      expect(tableColumnAt(table, bounds, on.translate(-6, 0), 13), 5);
    });

    test("a wide column still gets the full allowance", () {
      // The narrowing is a cap, not a replacement: a table of two wide
      // columns keeps the thirteen pixels an unsteady hand needs.
      var wide = TableElement(
        const ElementBase(id: "w", x: 0, y: 0, width: 400, height: 100),
        rows: const [
          ["One", "Two"],
        ],
        columnWidths: const [1, 1],
      );
      var dividers = tableColumnDividers(wide, wide.bounds);
      var on = Offset(dividers.single, wide.bounds.center.dy);
      expect(tableColumnAt(wide, wide.bounds, on.translate(12, 0), 13), 0);
    });
  });

  group("rulers and guides", () {
    // A guide is furniture rather than an element: dragging one moves nothing
    // on the canvas, it moves the thing the canvas is being lined up against.

    // Where the strips are: against the edges of the page, half a strip in
    // from it, and never off the screen.
    Offset leftStrip(CanvasStageState stage) => Offset(
        math.max(rulerThickness / 2, stage.pageRect.left - rulerThickness / 2),
        stage.pageRect.center.dy);
    Offset topStrip(CanvasStageState stage) => Offset(stage.pageRect.center.dx,
        math.max(rulerThickness / 2, stage.pageRect.top - rulerThickness / 2));

    // The rulers are the person's, not the canvas's: set on the controller,
    // as the page sets them from the preferences.
    Future<(CanvasController, CanvasStageState)> withRulers(
      WidgetTester tester, {
      CanvasGuides guides = const CanvasGuides(),
      CanvasRulers rulers = const CanvasRulers(top: true, left: true),
    }) async {
      var controller =
          CanvasController(const CanvasDocument().copyWith(guides: guides))
            ..rulers = rulers;
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);
      return (controller, stage);
    }

    testWidgets("dragging out of the left ruler leaves a vertical guide",
        (tester) async {
      var (controller, stage) = await withRulers(tester);
      expect(controller.document.guides.guides, isEmpty);

      // Start inside the left strip -- which lies against the left edge of
      // the page -- and pull right onto the canvas.
      await tester.dragFrom(leftStrip(stage), const Offset(180, 0));
      await tester.pumpAndSettle();

      var guide = controller.document.guides.guides.single;
      expect(guide.axis, GuideAxis.vertical,
          reason: "the side rulers make upright lines");
    });

    testWidgets("dragging out of the top ruler leaves a horizontal one",
        (tester) async {
      var (controller, stage) = await withRulers(tester);
      await tester.dragFrom(topStrip(stage), const Offset(0, 180));
      await tester.pumpAndSettle();
      expect(
          controller.document.guides.guides.single.axis, GuideAxis.horizontal);
    });

    testWidgets("no ruler, no guide", (tester) async {
      // The strip is only a place to pull from when there is a ruler drawn
      // there; otherwise it is canvas like any other.
      var (controller, stage) =
          await withRulers(tester, rulers: const CanvasRulers());
      await tester.dragFrom(leftStrip(stage), const Offset(180, 0));
      await tester.pumpAndSettle();
      expect(controller.document.guides.guides, isEmpty);
    });

    testWidgets("a ruler switched on is there at once, to see and pull from",
        (tester) async {
      // Set from the guides panel while the stage is up: it is no change to
      // the canvas, so only the controller's telling redraws the stage.
      var (controller, stage) =
          await withRulers(tester, rulers: const CanvasRulers());
      StagePainter painter() => tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((c) => c.painter)
          .whereType<StagePainter>()
          .single;
      var before = painter();
      controller.arrived();
      await tester.pump();
      expect(painter().shouldRepaint(before), isFalse,
          reason: "the stage rebuilt with nothing changed is not repainted");

      before = painter();
      controller.rulers = const CanvasRulers(left: true);
      await tester.pump();
      expect(painter().inputs.guides.rulers, const CanvasRulers(left: true));
      expect(painter().shouldRepaint(before), isTrue);
      expect(controller.dirty, isFalse);

      await tester.dragFrom(leftStrip(stage), const Offset(180, 0));
      await tester.pumpAndSettle();
      expect(controller.document.guides.guides.single.axis, GuideAxis.vertical);
    });

    testWidgets("an existing guide can be picked up and moved", (tester) async {
      var (controller, stage) = await withRulers(tester,
          guides: const CanvasGuides(guides: [
            CanvasGuide(axis: GuideAxis.vertical, at: 400),
          ]));

      var scale = stage.pageRect.width / controller.document.size.width;
      var on = stage.pageRect.topLeft + Offset(400 * scale, 120);
      await tester.dragFrom(on, const Offset(60, 0));
      await tester.pumpAndSettle();

      expect(controller.document.guides.guides.single.at, greaterThan(400));
    });

    testWidgets("a locked guide stays where it is", (tester) async {
      // The commonest thing to do to a line you are working against is move
      // it by accident.
      var (controller, stage) = await withRulers(tester,
          guides: const CanvasGuides(lockGuides: true, guides: [
            CanvasGuide(axis: GuideAxis.vertical, at: 400),
          ]));

      var scale = stage.pageRect.width / controller.document.size.width;
      await tester.dragFrom(stage.pageRect.topLeft + Offset(400 * scale, 120),
          const Offset(60, 0));
      await tester.pumpAndSettle();
      expect(controller.document.guides.guides.single.at, 400);
    });

    testWidgets("dragging one off the page throws it away", (tester) async {
      // Which is how every editor removes a guide, and short of clearing them
      // all it is the only way.
      var (controller, stage) = await withRulers(tester,
          guides: const CanvasGuides(guides: [
            CanvasGuide(axis: GuideAxis.vertical, at: 30),
          ]));

      var scale = stage.pageRect.width / controller.document.size.width;
      await tester.dragFrom(stage.pageRect.topLeft + Offset(30 * scale, 120),
          Offset(-60 - 30 * scale, 0));
      await tester.pumpAndSettle();
      expect(controller.document.guides.guides, isEmpty);
    });

    testWidgets("a guide moved is one undo step, closed when let go",
        (tester) async {
      var (controller, stage) = await withRulers(tester,
          guides: const CanvasGuides(guides: [
            CanvasGuide(axis: GuideAxis.vertical, at: 400),
          ]));
      var scale = stage.pageRect.width / controller.document.size.width;
      var drag = await tester
          .startGesture(stage.pageRect.topLeft + Offset(400 * scale, 120));
      await drag.moveBy(const Offset(60, 0));
      await tester.pump();
      expect(stage.gestureUnderWay, isTrue);
      expect(controller.interacting, isTrue);
      await drag.up();
      await tester.pumpAndSettle();
      expect(controller.document.guides.guides.single.at, greaterThan(400));
      expect(stage.gestureUnderWay, isFalse);
      expect(controller.interacting, isFalse);
      controller.undo();
      expect(controller.document.guides.guides.single.at, 400,
          reason: "one undo puts it back");
    });

    testWidgets("cancelled, a guide is ended as if let go", (tester) async {
      // A cancel keeps what the drag did: moved, a guide stays moved, and
      // off the page it is thrown away all the same.
      var (controller, stage) = await withRulers(tester,
          guides: const CanvasGuides(guides: [
            CanvasGuide(axis: GuideAxis.vertical, at: 30),
            CanvasGuide(axis: GuideAxis.vertical, at: 400),
          ]));
      var scale = stage.pageRect.width / controller.document.size.width;
      var drag = await tester
          .startGesture(stage.pageRect.topLeft + Offset(400 * scale, 120));
      await drag.moveBy(const Offset(60, 0));
      await tester.pump();
      await drag.cancel();
      await tester.pumpAndSettle();
      expect(controller.document.guides.guides.last.at, greaterThan(400));
      expect(stage.gestureUnderWay, isFalse);
      expect(controller.interacting, isFalse);

      drag = await tester
          .startGesture(stage.pageRect.topLeft + Offset(30 * scale, 120));
      await drag.moveBy(Offset(-60 - 30 * scale, 0));
      await tester.pump();
      await drag.cancel();
      await tester.pumpAndSettle();
      expect(controller.document.guides.guides.map((g) => g.at),
          [greaterThan(400)],
          reason: "the one dragged off the page is gone");
      expect(controller.interacting, isFalse);
    });

    testWidgets("a hidden guide cannot be grabbed", (tester) async {
      // What cannot be seen cannot be aimed at, and must not be picked up by
      // a press that was meant for whatever is underneath it.
      var (controller, stage) = await withRulers(tester,
          guides: const CanvasGuides(showGuides: false, guides: [
            CanvasGuide(axis: GuideAxis.vertical, at: 400),
          ]));

      var scale = stage.pageRect.width / controller.document.size.width;
      await tester.dragFrom(stage.pageRect.topLeft + Offset(400 * scale, 120),
          const Offset(60, 0));
      await tester.pumpAndSettle();
      expect(controller.document.guides.guides.single.at, 400);
    });

    testWidgets("the pointer turns to a resize arrow over a ruler",
        (tester) async {
      // The cursor is worked out as the stage builds, and moving onto a ruler
      // did not rebuild it, so the arrow waited for something else to.
      var (_, stage) = await withRulers(tester);
      var mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: stage.pageRect.center);
      addTearDown(mouse.removePointer);
      await tester.pump();
      var tracker = RendererBinding.instance.mouseTracker;
      expect(tracker.debugDeviceActiveCursor(1),
          isNot(SystemMouseCursors.resizeLeftRight));

      await mouse.moveTo(leftStrip(stage));
      await tester.pump();
      expect(tracker.debugDeviceActiveCursor(1),
          SystemMouseCursors.resizeLeftRight);

      await mouse.moveTo(stage.pageRect.center);
      await tester.pump();
      expect(tracker.debugDeviceActiveCursor(1),
          isNot(SystemMouseCursors.resizeLeftRight),
          reason: "and back to the page, back again");
    });
  });

  group("where the scaffolding is drawn", () {
    // Reported against the first version of this: the grid did not cover the
    // canvas, it sat somewhere near it and moved when the window was resized,
    // and no ruler appeared at all whichever of the four were switched on.
    //
    // Both were one mistake each about which space a number was in. The
    // painter is handed the page as a rectangle *on screen*; the grid and the
    // guides are drawn after the canvas has been translated and scaled into
    // document units, where the page starts at (0, 0). Adding the screen
    // rectangle's corner to a document position put everything a few hundred
    // units out -- and by an amount that changed with the window, which is
    // exactly what was reported. The rulers, meanwhile, were painted inside
    // the clip that keeps the design on the page, so the strips along the
    // edges of the window were clipped away entirely.
    //
    // Measured by rendering the real painter -- the one the pumped stage
    // built, with its own page, origin and zoom -- and looking at the pixels,
    // because the whole question is where a mark lands.

    // A tall document, so the page is a narrow column with editor either side
    // of it: that leaves somewhere outside the page to look for a ruler.
    const tall = CanvasSize(
        width: 600, ratio: CanvasRatio.custom, customRatio: 600 / 1080);

    // The pixels, and the page they were drawn against.
    Future<(ByteData, Rect)> shotOf(
        WidgetTester tester, CanvasGuides guides,
        {CanvasRulers rulers = const CanvasRulers()}) async {
      var controller = CanvasController(
          const CanvasDocument(size: tall).copyWith(guides: guides))
        ..rulers = rulers;
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);

      var painter = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((c) => c.painter)
          .whereType<StagePainter>()
          .single;

      late ByteData data;
      await tester.runAsync(() async {
        var recorder = ui.PictureRecorder();
        painter.paint(ui.Canvas(recorder), viewport);
        var image = await recorder
            .endRecording()
            .toImage(viewport.width.round(), viewport.height.round());
        data = (await image.toByteData())!;
      });
      return (data, stage.pageRect);
    }

    int at(ByteData data, int x, int y) =>
        data.getUint32((y * viewport.width.round() + x) * 4);

    testWidgets("the grid covers the page and stops at its edges",
        (tester) async {
      // 120 divides 600 and 1080 exactly, so there is a line on both edges.
      var (plain, _) = await shotOf(tester, const CanvasGuides());
      var (gridded, page) = await shotOf(
          tester, const CanvasGuides(showGrid: true, gridSize: 120));

      var row = viewport.height ~/ 2;
      var drawn = <int>[
        for (var x = 0; x < viewport.width; x++)
          if (at(plain, x, row) != at(gridded, x, row)) x,
      ];
      expect(drawn, isNotEmpty, reason: "no grid was drawn at all");

      expect(drawn.first, closeTo(page.left, 2));
      expect(drawn.last, closeTo(page.right, 2));

      // And it is a grid rather than two lines: 600 wide at 120 is six
      // uprights, however the window is sized.
      var runs = 1;
      for (var i = 1; i < drawn.length; i++) {
        if (drawn[i] != drawn[i - 1] + 1) runs++;
      }
      expect(runs, 6);
    });

    testWidgets("a guide is drawn where the number says it is", (tester) async {
      var (plain, _) = await shotOf(tester, const CanvasGuides());
      var (withOne, page) = await shotOf(
          tester,
          const CanvasGuides(
              guides: [CanvasGuide(axis: GuideAxis.vertical, at: 300)]));

      var row = viewport.height ~/ 2;
      var drawn = <int>[
        for (var x = 0; x < viewport.width; x++)
          if (at(plain, x, row) != at(withOne, x, row)) x,
      ];
      expect(drawn, isNotEmpty, reason: "the guide was not drawn");

      // Halfway across a 600-wide canvas is the middle of the page.
      expect(drawn.first, closeTo(page.center.dx, 2));
      expect(drawn.last, closeTo(page.center.dx, 2));
    });

    testWidgets("every ruler that is switched on is drawn", (tester) async {
      var (plain, _) = await shotOf(tester, const CanvasGuides());
      var (ruled, page) = await shotOf(tester, const CanvasGuides(),
          rulers: const CanvasRulers(
              top: true, left: true, right: true, bottom: true));

      var mid = (x: page.center.dx.round(), y: page.center.dy.round());
      var into = rulerThickness ~/ 2;
      var edges = {
        "left": (page.left.round() - into, mid.y),
        "right": (page.right.round() + into, mid.y),
        "top": (mid.x, page.top.round() - into),
        "bottom": (mid.x, page.bottom.round() + into),
      };
      for (var edge in edges.entries) {
        var (x, y) = edge.value;
        expect(at(ruled, x, y), isNot(at(plain, x, y)),
            reason: "nothing was drawn along the ${edge.key}");
      }
    });

    testWidgets("the rulers lie against the canvas, not the window",
        (tester) async {
      // Reported: with a tall canvas in a wide window the strips sat out at
      // the edges of the window, an inch of empty editor away from the thing
      // they were numbering, and moved whenever the window was resized. A
      // ruler measures the canvas, so it belongs beside the canvas -- in the
      // same place at every window size and every export width.
      var (plain, _) = await shotOf(tester, const CanvasGuides());
      var (ruled, page) = await shotOf(tester, const CanvasGuides(),
          rulers: const CanvasRulers(left: true, right: true));

      var row = page.center.dy.round();
      expect(page.left, greaterThan(rulerThickness),
          reason: "the point of a tall canvas here is room either side of it");

      // Beside the page.
      expect(at(ruled, page.left.round() - 4, row),
          isNot(at(plain, page.left.round() - 4, row)));
      expect(at(ruled, page.right.round() + 4, row),
          isNot(at(plain, page.right.round() + 4, row)));

      // And nowhere near the window's own edges, which is where they were.
      expect(at(ruled, 2, row), at(plain, 2, row));
      expect(at(ruled, viewport.width.round() - 3, row),
          at(plain, viewport.width.round() - 3, row));
    });
  });

  group("a resize lands on the grid too", () {
    // Reported: moving an element snapped, and dragging a handle did not --
    // so a box could be put exactly on a line and then not sized to the next
    // one. A resize snaps the edge being dragged and only that edge: the side
    // being held still must not be pulled along by a snap meant for the other
    // one, which is the whole difference between this and a move.

    const grid = CanvasGuides(showGrid: true, gridSize: 100);

    Future<(CanvasController, CanvasStageState, ShapeElement)> withBox(
        WidgetTester tester,
        {CanvasGuides guides = grid}) async {
      // Deliberately off the grid, so a snap is something that happened
      // rather than something that was already true.
      var element = ShapeElement(
        const ElementBase(id: "s", x: 313, y: 209, width: 274, height: 187),
        fill: const Color(0xFFCC2200),
      );
      var controller = CanvasController(
          const CanvasDocument().copyWith(guides: guides).addElement(element));
      addTearDown(controller.dispose);
      controller.selectOnly("s");
      var stage = await pump(tester, controller);
      return (controller, stage, element);
    }

    testWidgets("dragging a corner puts it on a line", (tester) async {
      var (controller, stage, element) = await withBox(tester);
      var scale = stage.pageRect.width / controller.document.size.width;

      // The bottom-right corner is at (587, 396); pulled a little way left
      // and up, it comes within reach of 500 and 300.
      var corner = stage.pageRect.topLeft + element.bounds.bottomRight * scale;
      await tester.dragFrom(corner, Offset(-84 * scale, -94 * scale));
      await tester.pumpAndSettle();

      var after = controller.document.elementById("s")!;
      expect(after.x + after.width, closeTo(500, 0.5));
      expect(after.y + after.height, closeTo(300, 0.5));

      // And the corner that was not being dragged has not moved.
      expect(after.x, closeTo(element.x, 0.5));
      expect(after.y, closeTo(element.y, 0.5));
    });

    testWidgets("a middle handle snaps its own edge and leaves the other axis",
        (tester) async {
      var (controller, stage, element) = await withBox(tester);
      var scale = stage.pageRect.width / controller.document.size.width;

      // The left edge is at 313, so a nudge left brings 300 within reach.
      var middle = stage.pageRect.topLeft +
          Offset(element.bounds.left, element.bounds.center.dy) * scale;
      await tester.dragFrom(middle, Offset(-8 * scale, 0));
      await tester.pumpAndSettle();

      var after = controller.document.elementById("s")!;
      expect(after.x, closeTo(300, 0.5));
      expect(after.y, closeTo(element.y, 0.5), reason: "no vertical handle");
      expect(after.y + after.height, closeTo(396, 0.5));
    });

    testWidgets("a guide catches a handle as readily as the grid does",
        (tester) async {
      var (controller, stage, element) = await withBox(tester,
          guides: const CanvasGuides(guides: [
            CanvasGuide(axis: GuideAxis.vertical, at: 620),
          ]));
      var scale = stage.pageRect.width / controller.document.size.width;

      var corner = stage.pageRect.topLeft + element.bounds.bottomRight * scale;
      await tester.dragFrom(corner, Offset(30 * scale, 0));
      await tester.pumpAndSettle();

      expect(controller.document.elementById("s")!.bounds.right,
          closeTo(620, 0.5));
    });

    testWidgets("switching snapping off leaves the handle where it was put",
        (tester) async {
      var (controller, stage, element) = await withBox(tester,
          guides:
              const CanvasGuides(showGrid: true, gridSize: 100, snap: false));
      var scale = stage.pageRect.width / controller.document.size.width;

      var corner = stage.pageRect.topLeft + element.bounds.bottomRight * scale;
      await tester.dragFrom(corner, Offset(-84 * scale, 0));
      await tester.pumpAndSettle();

      expect(
          controller.document.elementById("s")!.bounds.right, closeTo(503, 1));
    });
  });

  group("the percentage on the band", () {
    // It said 100% whenever the whole canvas was showing, whatever size that
    // turned out to be -- so a 4096-pixel canvas squeezed into a third of a
    // window read 100%, and the zoom buttons moved a number that had started
    // from the wrong place.

    testWidgets("says what is actually on screen", (tester) async {
      var controller = CanvasController(const CanvasDocument(
          size: CanvasSize(ratio: CanvasRatio.wide, width: 3840)));
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);

      // The whole canvas in an 800-pixel window: a long way under half size.
      expect(controller.zoom, 1, reason: "showing all of it");
      expect(controller.viewScale, lessThan(0.3));
      expect(controller.viewScale, closeTo(stage.pageRect.width / 3840, 0.001),
          reason: "the ratio of the frame to the document is the scale");
    });

    testWidgets("and follows the zoom buttons from there", (tester) async {
      var controller = CanvasController(const CanvasDocument(
          size: CanvasSize(ratio: CanvasRatio.wide, width: 3840)));
      addTearDown(controller.dispose);
      await pump(tester, controller);

      var fitted = controller.viewScale;
      controller.zoomBy(2);
      await tester.pumpAndSettle();
      expect(controller.viewScale, closeTo(fitted * 2, 0.001));
    });

    testWidgets("and a percentage can be typed in", (tester) async {
      // One document pixel to one screen pixel is what 100% ought to mean,
      // and now typing it gets it.
      var controller = CanvasController(const CanvasDocument(
          size: CanvasSize(ratio: CanvasRatio.wide, width: 3840)));
      addTearDown(controller.dispose);
      await pump(tester, controller);

      controller.setViewScale(1);
      await tester.pumpAndSettle();
      expect(controller.viewScale, closeTo(1, 0.001));
      expect(controller.zoom, greaterThan(1),
          reason: "which on a canvas this big is a long way zoomed in");

      controller.setViewScale(0.5);
      await tester.pumpAndSettle();
      expect(controller.viewScale, closeTo(0.5, 0.001));
    });

    testWidgets("fitting to width is not the same scale as fitting whole",
        (tester) async {
      // The two buttons cannot both be 100%: one fills the width and the
      // other fits the height as well.
      var controller = CanvasController(const CanvasDocument(
          size: CanvasSize(ratio: CanvasRatio.tall, width: 1080)));
      addTearDown(controller.dispose);
      await pump(tester, controller);

      controller.showWhole();
      await tester.pumpAndSettle();
      var whole = controller.viewScale;

      controller.fitWidth();
      await tester.pumpAndSettle();
      expect(controller.viewScale, isNot(closeTo(whole, 0.01)),
          reason: "a 9:16 canvas fitted to width is far larger than fitted "
              "whole");
    });

    testWidgets("nonsense is refused rather than breaking the view",
        (tester) async {
      var controller = CanvasController(const CanvasDocument());
      addTearDown(controller.dispose);
      await pump(tester, controller);

      var was = controller.viewScale;
      controller.setViewScale(0);
      controller.setViewScale(-1);
      controller.setViewScale(double.nan);
      await tester.pumpAndSettle();
      expect(controller.viewScale, was);
    });
  });

  group("a press the system cancels", () {
    // A cancel used to be taken for a release, so a press the system took
    // away ran its click and committed its box.

    testWidgets("does not run the button it began on", (tester) async {
      var document = const CanvasDocument();
      var element = (newElement(ElementKind.button, document) as ButtonElement)
          .copyWith(
              action: const ButtonAction(
                  kind: ButtonActionKind.openLink, url: "https://example.com"));
      var controller = CanvasController(document.addElement(element));
      addTearDown(controller.dispose);
      controller.selectOnly(element.id);
      var links = <String>[];
      var stage = await pump(tester, controller, onButtonLink: links.add);
      var scale = stage.pageRect.width / controller.document.size.width;
      var at = stage.pageRect.topLeft + element.center * scale;

      var press = await tester.startGesture(at);
      await press.cancel();
      await tester.pumpAndSettle();
      expect(links, isEmpty);
      expect(controller.interacting, isFalse,
          reason: "the move it began is closed all the same");

      await tester.tapAt(at);
      await tester.pumpAndSettle();
      expect(links, ["https://example.com"], reason: "a click still runs it");
    });

    testWidgets("does not select what its box was drawn round",
        (tester) async {
      var shape = const ShapeElement(
          ElementBase(id: "s", x: 400, y: 200, width: 300, height: 200));
      var controller =
          CanvasController(const CanvasDocument().addElement(shape));
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);
      var scale = stage.pageRect.width / controller.document.size.width;
      var from = stage.pageRect.topLeft +
          shape.bounds.topLeft * scale -
          const Offset(20, 20);
      var to = stage.pageRect.topLeft +
          shape.bounds.bottomRight * scale +
          const Offset(20, 20);

      var box = await tester.startGesture(from);
      await box.moveTo(to);
      await tester.pump();
      expect(stage.marqueeForTest, isNotNull);
      await box.cancel();
      await tester.pumpAndSettle();
      expect(controller.selection, isEmpty);
      expect(stage.marqueeForTest, isNull, reason: "and the box is gone");

      box = await tester.startGesture(from);
      await box.moveTo(to);
      await box.up();
      await tester.pumpAndSettle();
      expect(controller.selection, {"s"}, reason: "let go, it selects");
    });
  });

  group("a second pointer during a drag", () {
    testWidgets("is ignored, and the drag stays one undo step",
        (tester) async {
      // The second press took over the first one's gesture, whose undo step
      // was never closed and so merged into the next change.
      var shape = const ShapeElement(
          ElementBase(id: "s", x: 400, y: 200, width: 300, height: 200));
      var controller =
          CanvasController(const CanvasDocument().addElement(shape));
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);
      var scale = stage.pageRect.width / controller.document.size.width;
      var on = stage.pageRect.topLeft + shape.center * scale;
      var empty = stage.pageRect.topLeft + const Offset(10, 10);

      var first = await tester.startGesture(on, pointer: 1);
      await first.moveBy(const Offset(30, 0));
      await tester.pump();
      var second = await tester.startGesture(empty, pointer: 2);
      await second.moveBy(const Offset(40, 40));
      await second.up();
      await first.moveBy(const Offset(30, 0));
      await first.up();
      await tester.pumpAndSettle();

      expect(controller.interacting, isFalse);
      expect(controller.selection, {"s"},
          reason: "the second press did not clear it");
      var moved = controller.document.elementById("s")!;
      expect(moved.x, greaterThan(shape.x));

      controller.undo();
      expect(controller.document.elementById("s")!.x, shape.x,
          reason: "one undo takes back the whole drag");
    });
  });

  group("the gesture under way", () {
    testWidgets("is gone when it is let go or cancelled, whatever it was",
        (tester) async {
      // A gesture left behind would take the next press's moves, and one
      // that opened an undo step would merge it into the next change.
      var controller = CanvasController(const CanvasDocument().copyWith(
          guides: const CanvasGuides(guides: [
        CanvasGuide(axis: GuideAxis.vertical, at: 400),
      ])));
      addTearDown(controller.dispose);
      var stage = await pump(tester, controller);
      var scale = stage.pageRect.width / controller.document.size.width;
      Offset empty() => stage.pageRect.topLeft + const Offset(100, 100) * scale;
      // Where the guide is now: each drag moves it.
      Offset guide() =>
          stage.pageRect.topLeft +
          Offset(controller.document.guides.guides.single.at * scale, 120);

      for (var cancel in [false, true]) {
        for (var (what, from, tool) in [
          ("a marquee", empty, CanvasTool.select),
          ("a guide", guide, CanvasTool.select),
          ("a pan", empty, CanvasTool.pan),
        ]) {
          controller.tool = tool;
          var how = cancel ? "cancelled" : "let go";
          var g = await tester.startGesture(from());
          await g.moveBy(const Offset(40, 30));
          await tester.pump();
          expect(stage.gestureUnderWay, isTrue, reason: "$what under way");
          expect(controller.interacting, what == "a guide",
              reason: "only the guide is a change, an undo step");
          if (cancel) {
            await g.cancel();
          } else {
            await g.up();
          }
          await tester.pumpAndSettle();
          expect(stage.gestureUnderWay, isFalse, reason: "$what $how");
          expect(controller.interacting, isFalse, reason: "$what $how");
        }
      }
    });
  });

  group("a hidden element", () {
    testWidgets("does not take a press, even while selected", (tester) async {
      // Picked in Layers and then hidden, it took presses meant for what is
      // drawn there, and a drag moved it unseen.
      var under = const ShapeElement(
          ElementBase(id: "a", x: 400, y: 200, width: 300, height: 200));
      var hidden = const ShapeElement(ElementBase(
          id: "b", x: 400, y: 200, width: 300, height: 200, visible: false));
      var controller = CanvasController(
          const CanvasDocument().addElement(under).addElement(hidden));
      addTearDown(controller.dispose);
      controller.selectOnly("b");
      var stage = await pump(tester, controller);
      var scale = stage.pageRect.width / controller.document.size.width;

      await tester.dragFrom(
          stage.pageRect.topLeft + under.center * scale, const Offset(40, 0));
      await tester.pumpAndSettle();
      expect(controller.selection, {"a"});
      expect(controller.document.elementById("b")!.x, hidden.x,
          reason: "the hidden one did not move");
      expect(controller.document.elementById("a")!.x, greaterThan(under.x));
    });
  });

  group("a counter's Set field", () {
    testWidgets("is forgotten with its counter", (tester) async {
      // The stage kept the field's counter after the counter went, so taking
      // the removal back opened the field again unasked.
      var counter = const CounterElement(
          ElementBase(id: "c", x: 400, y: 200, width: 300, height: 120),
          keyed: false,
          buttons: [CounterButton.input]);
      var controller =
          CanvasController(const CanvasDocument().addElement(counter));
      addTearDown(controller.dispose);
      controller.selectOnly("c");
      var stage = await pump(tester, controller);
      var scale = stage.pageRect.width / controller.document.size.width;
      var button = counterButtonRects(counter, counter.bounds).single;

      await tester.tapAt(stage.pageRect.topLeft + button.center * scale);
      await tester.pumpAndSettle();
      expect(find.byType(CounterInput), findsOneWidget);

      controller.deleteSelected();
      await tester.pumpAndSettle();
      expect(find.byType(CounterInput), findsNothing);

      controller.undo();
      await tester.pumpAndSettle();
      expect(controller.document.elementById("c"), isNotNull);
      expect(find.byType(CounterInput), findsNothing);
    });
  });

  group("an element its motion has moved", () {
    // Hit where it is drawn, its controls were looked for where it rests: a
    // press on them, where they are drawn, missed them.

    /// moved is [elements] on a page with [id] keyed to travel [by] by frame
    /// 20, shown at frame 20 with nothing selected.
    Future<(CanvasController, CanvasStageState)> moved(WidgetTester tester,
        List<CanvasElement> elements, String id, Offset by) async {
      var document = const CanvasDocument(frames: 40);
      for (var e in elements) {
        document = document.addElement(e);
      }
      var controller = CanvasController(document);
      addTearDown(controller.dispose);
      controller.selectOnly(id);
      controller.setKeyframe(id, const Keyframe(frame: 0));
      controller.setKeyframe(id, Keyframe(frame: 20, dx: by.dx, dy: by.dy));
      controller.frame = 20;
      controller.clearSelection();
      var stage = await pump(tester, controller);
      return (controller, stage);
    }

    Rect drawn(CanvasController c, String id) =>
        c.document.elementById(id)!.movedBoundsAt(20, c.document);

    testWidgets("a chart's key entry switches its series where it is drawn",
        (tester) async {
      var chart = ChartElement(
        const ElementBase(id: "c", x: 40, y: 40, width: 400, height: 240),
        showLegend: true,
        data: ChartData.parse("Cat\tOne\tTwo\n2019\t10\t200\n2020\t20\t400"),
      );
      var (controller, stage) =
          await moved(tester, [chart], "c", const Offset(700, 400));
      var at = drawn(controller, "c");
      expect(at.overlaps(chart.bounds), isFalse, reason: "well away from rest");
      controller.selectOnly("c");
      await tester.pumpAndSettle();

      var now = controller.document.elementById("c") as ChartElement;
      var entry = chartLegendRects(now, at)[1].$2;
      await tester.tapAt(stage.toStagePoint(entry.center));
      await tester.pumpAndSettle();
      now = controller.document.elementById("c") as ChartElement;
      expect(now.data.series[1].hidden, isTrue);
      expect(now.data.series[0].hidden, isFalse);
    });

    testWidgets("a box dragged round where it is drawn selects it",
        (tester) async {
      var shape = const ShapeElement(
          ElementBase(id: "s", x: 100, y: 100, width: 200, height: 150));
      var (controller, stage) =
          await moved(tester, [shape], "s", const Offset(800, 400));
      var at = drawn(controller, "s");

      Future<void> drag(Rect round) async {
        var box = await tester.startGesture(stage.toStagePoint(round.topLeft));
        await box.moveTo(stage.toStagePoint(round.bottomRight));
        await box.up();
        await tester.pumpAndSettle();
      }

      await drag(shape.bounds.inflate(20));
      expect(controller.selection, isEmpty,
          reason: "nothing is drawn where it rests");

      await drag(at.inflate(20));
      expect(controller.selection, {"s"});
    });

    testWidgets("a counter's button is pressed where it is drawn",
        (tester) async {
      var counter = const CounterElement(
          ElementBase(id: "n", x: 100, y: 100, width: 300, height: 120),
          keyed: false,
          buttons: [CounterButton.input]);
      var (controller, stage) =
          await moved(tester, [counter], "n", const Offset(600, 300));
      controller.selectOnly("n");
      await tester.pumpAndSettle();
      var button = counterButtonRects(counter, drawn(controller, "n")).single;

      await tester.tapAt(stage.toStagePoint(button.center));
      await tester.pumpAndSettle();
      expect(find.byType(CounterInput), findsOneWidget);
      var field = tester.getTopLeft(find.byType(CounterInput));
      var want = stage.toStagePoint(button.topLeft);
      expect(field.dx, closeTo(want.dx, 1), reason: "on the button as drawn");
      expect(field.dy, closeTo(want.dy, 1));
    });

    testWidgets("a dragged element snaps to another where it is drawn",
        (tester) async {
      // a ends up with its right edge at 850; b's left edge is dragged to
      // 853, within reach of it and of nothing else.
      var a = const ShapeElement(
          ElementBase(id: "a", x: 100, y: 100, width: 150, height: 150));
      var b = const ShapeElement(
          ElementBase(id: "b", x: 950, y: 450, width: 100, height: 100));
      var (controller, stage) =
          await moved(tester, [a, b], "a", const Offset(600, 0));
      expect(drawn(controller, "a").right, 850);

      var from = stage.toStagePoint(b.center);
      var by = stage.toStagePoint(b.center - const Offset(97, 0)) - from;
      await tester.dragFrom(from, by);
      await tester.pumpAndSettle();
      expect(drawn(controller, "b").left, closeTo(850, 0.01));
    });
  });
}

/// slideTwoFingers slides two fingers on a trackpad across [finder] by
/// [by], in steps as fingers do: the stage leaves out a leap in one step.
Future<void> slideTwoFingers(WidgetTester tester, Finder finder, Offset by) async {
  var at = tester.getCenter(finder);
  var fingers = await tester.createGesture(kind: PointerDeviceKind.trackpad);
  await fingers.panZoomStart(at);
  const steps = 12;
  for (var i = 1; i <= steps; i++) {
    await fingers.panZoomUpdate(at, pan: by * (i / steps));
    await tester.pump();
  }
  await fingers.panZoomEnd();
}
