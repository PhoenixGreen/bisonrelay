import 'dart:async';
import 'support/canvas_app.dart';
import 'support/canvas_sidebar_host.dart';
import 'dart:ui' as ui;

import 'package:bruig/components/paint_spec.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_layers.dart';
import 'package:bruig/plugin_system/canvas/model/elements/layer_space.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/image_editing.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/image_tool_hint.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/canvas_stage.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/stage_geometry.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/canvas_panel_helpers.dart';

// canvas_image_layers_editing_test.dart is a picture's layers worked on the
// way they are worked on: opened with a double click, dragged about on the
// stage, and changed from the panel.

const _viewport = Size(800, 600);

/// _failingYet are the tests here of what the app does not do yet, each
/// with why, skipped until it does.
const _failingYet = <String, String>{
  "Backspace in the layer list keeps a locked layer":
      "the list's keys and removeImageLayer do not look at the lock",
  "a locked layer's own bin is shown off":
      "the row's bin looks only at whether it is the base",
  "dragging a warp grid's columns is one undo step":
      "the grid steppers write each value as its own step",
};

/// _wide is a picture twice as wide as it is high.
const _wide = "widewidewidewide";

/// _picture is the layer over the top-left quarter of the picture.
final _layer =
    ImageLayer.picture("toptoptoptoptop1", const Rect.fromLTWH(0, 0, 500, 500));

ImageElement _element() => ImageElement(
      const ElementBase(id: "i", x: 100, y: 100, width: 200, height: 200),
      assetId: "basebasebasebase",
      layers: [ImageLayer.base, _layer],
    );

Future<void> _seed(WidgetTester tester, CanvasController c) async {
  await tester.runAsync(() async {
    for (var id in ["basebasebasebase", "toptoptoptoptop1"]) {
      var pixels = Uint8List(16 * 16 * 4);
      for (var i = 0; i < 16 * 16; i++) {
        pixels[i * 4 + 3] = 255;
      }
      var done = Completer<ui.Image>();
      ui.decodeImageFromPixels(
          pixels, 16, 16, ui.PixelFormat.rgba8888, done.complete);
      c.images.putForTest(id, await done.future);
    }
    var pixels = Uint8List(32 * 16 * 4);
    for (var i = 0; i < 32 * 16; i++) {
      pixels[i * 4 + 3] = 255;
    }
    var done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
        pixels, 32, 16, ui.PixelFormat.rgba8888, done.complete);
    c.images.putForTest(_wide, await done.future);
  });
}

void main() {
  group("on the stage", () {
    Future<CanvasStageState> pump(
        WidgetTester tester, CanvasController controller) async {
      var key = GlobalKey<CanvasStageState>();
      setTestScreen(tester, _viewport);
      await tester.pumpWidget(canvasApp(SizedBox(
          width: _viewport.width,
          height: _viewport.height,
          child: CanvasStage(key: key, controller: controller))));
      await _seed(tester, controller);
      await tester.pumpAndSettle();
      return key.currentState!;
    }

    /// open double-clicks the picture at [doc] and returns how to turn
    /// document points into the screen's.
    Future<Offset Function(Offset)> open(WidgetTester tester,
        CanvasController c, CanvasStageState stage, Offset doc) async {
      var scale = stage.pageRect.width / c.document.size.width;
      Offset screen(Offset p) => stage.pageRect.topLeft + p * scale;
      await tester.tapAt(screen(doc));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(screen(doc));
      await tester.pumpAndSettle();
      return screen;
    }

    ImageElement now(CanvasController c) =>
        c.document.elementById("i")! as ImageElement;

    testWidgets("a double click opens the layers on the one under it",
        semanticsEnabled: false, (tester) async {
      var c = CanvasController(const CanvasDocument().addElement(_element()));
      addTearDown(c.dispose);
      c.selectOnly("i");
      var stage = await pump(tester, c);

      await open(tester, c, stage, const Offset(150, 150));
      expect(c.imageEditing, "i");
      expect(c.imageLayer, _layer.id);

      // And on the bottom-right quarter, where only the base picture is.
      c.editImage(null);
      await tester.pumpAndSettle();
      await open(tester, c, stage, const Offset(250, 250));
      expect(c.imageEditing, "i");
      expect(c.imageLayer, baseLayerId);
    });

    testWidgets("dragging a layer moves the layer, not the picture",
        semanticsEnabled: false, (tester) async {
      var c = CanvasController(const CanvasDocument().addElement(_element()));
      addTearDown(c.dispose);
      c.selectOnly("i");
      var stage = await pump(tester, c);
      var screen = await open(tester, c, stage, const Offset(150, 150));

      var scale = stage.pageRect.width / c.document.size.width;
      await tester.dragFrom(
          screen(const Offset(150, 150)), Offset(50 * scale, 20 * scale));
      await tester.pumpAndSettle();

      var e = now(c);
      expect(e.bounds, _element().bounds, reason: "the picture stayed put");
      var place = e.layerById(_layer.id)!.place;
      // Fifty canvas units across a frame two hundred wide is 250 layer
      // units; the drag's first few pixels go to telling it from a click.
      expect(place.left, closeTo(250, 15));
      expect(place.top, closeTo(100, 15));
      expect(place.size, _layer.place.size);

      c.undo();
      expect(now(c).layerById(_layer.id)!.place, _layer.place,
          reason: "one undo step");
    });

    testWidgets("a corner handle resizes it in proportion, from the far corner",
        semanticsEnabled: false, (tester) async {
      var c = CanvasController(const CanvasDocument().addElement(_element()));
      addTearDown(c.dispose);
      c.selectOnly("i");
      var stage = await pump(tester, c);
      var screen = await open(tester, c, stage, const Offset(150, 150));

      // The bottom-right corner of the layer is the middle of the picture.
      await tester.dragFrom(
          screen(const Offset(200, 200)), const Offset(60, 20));
      await tester.pumpAndSettle();

      var place = now(c).layerById(_layer.id)!.place;
      expect(place.topLeft, const Offset(0, 0), reason: "the far corner held");
      expect(place.width, greaterThan(500));
      expect(place.width, closeTo(place.height, 1e-6),
          reason: "a corner keeps the proportions");
    });

    testWidgets("the knob turns it", semanticsEnabled: false, (tester) async {
      var c = CanvasController(const CanvasDocument().addElement(_element()));
      addTearDown(c.dispose);
      c.selectOnly("i");
      var stage = await pump(tester, c);
      var screen = await open(tester, c, stage, const Offset(150, 150));

      // Above the middle of the layer's top, as far as the knob stands.
      var knob =
          screen(const Offset(150, 100)) - const Offset(0, shapeTurnReach);
      // Round to level with the layer's middle, on its right.
      var to = screen(const Offset(260, 150));
      await tester.dragFrom(knob, to - knob);
      await tester.pumpAndSettle();
      expect(now(c).layerById(_layer.id)!.turn, closeTo(90, 3));
    });

    testWidgets("Delete takes the layer; Escape closes the layers",
        semanticsEnabled: false, (tester) async {
      var c = CanvasController(const CanvasDocument().addElement(_element()));
      addTearDown(c.dispose);
      c.selectOnly("i");
      var stage = await pump(tester, c);
      await open(tester, c, stage, const Offset(150, 150));

      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pumpAndSettle();
      expect(c.document.elementById("i"), isNotNull, reason: "not the picture");
      expect(now(c).layerById(_layer.id), isNull);
      expect(c.imageLayer, baseLayerId);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(c.imageEditing, isNull);
      expect(c.selection, {"i"}, reason: "still selected");
    });

    testWidgets("Escape steps out of a picture one thing at a time",
        semanticsEnabled: false, (tester) async {
      var c = CanvasController(const CanvasDocument().addElement(_element()));
      addTearDown(c.dispose);
      c.selectOnly("i");
      var stage = await pump(tester, c);
      await open(tester, c, stage, const Offset(150, 150));
      Future<void> escape() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }

      c.editWarp("i", _layer.id);
      c.warpPicks = {0};
      await tester.pump();
      await escape();
      expect(c.warpPicks, isEmpty, reason: "first the warp points picked");
      expect(c.warpLayer, _layer.id);
      await escape();
      expect(c.warpLayer, isNull, reason: "then the warp grid");
      expect(c.imageEditing, "i");

      c.imageTool = ImageTool.clone;
      c.cloneFrom = const Offset(10, 10);
      await escape();
      expect(c.cloneFrom, isNull, reason: "then where Clone copies from");
      expect(c.imageTool, ImageTool.clone);
      await escape();
      expect(c.imageTool, ImageTool.move, reason: "then the tool");
      await escape();
      expect(c.imageEditing, isNull, reason: "then the picture");
    });

    testWidgets("each picture tool's letter takes it up",
        semanticsEnabled: false, (tester) async {
      var c = CanvasController(const CanvasDocument().addElement(_element()));
      addTearDown(c.dispose);
      c.selectOnly("i");
      var stage = await pump(tester, c);
      await open(tester, c, stage, const Offset(150, 150));

      // From the end, so that the first letter is not the tool already up.
      for (var tool in ImageTool.values.reversed) {
        var key = tool.key.toLowerCase().codeUnitAt(0);
        await tester.sendKeyEvent(LogicalKeyboardKey.findKeyByKeyId(key)!);
        await tester.pump();
        expect(c.imageTool, tool, reason: "${tool.key} is ${tool.label}");
      }
      expect(c.imageEditing, "i", reason: "and the picture is still open");
    });

    testWidgets("picking something else closes the layers",
        semanticsEnabled: false, (tester) async {
      var c = CanvasController(const CanvasDocument().addElement(_element()));
      addTearDown(c.dispose);
      c.selectOnly("i");
      c.editImage("i", layer: _layer.id);
      c.clearSelection();
      expect(c.imageEditing, isNull);
      expect(c.imageLayer, baseLayerId);
    });
  });

  group("in the panel", () {
    Widget panel(CanvasController c) =>
        canvasApp(SizedBox(width: 420, child: designSidebar(c)));

    Future<CanvasController> pumpPanel(WidgetTester tester,
        {ImageElement? element}) async {
      SharedPreferences.setMockInitialValues({});
      // Nothing here looks at the Actions, whose tiles each draw the whole
      // picture again on every change.
      keepSection("image.actions", false);
      var c = CanvasController(
          const CanvasDocument().addElement(element ?? _element()));
      addTearDown(c.dispose);
      c.selectOnly("i");
      setTestScreen(tester, const Size(900, 4000));
      await tester.pumpWidget(panel(c));
      await _seed(tester, c);
      await tester.pumpAndSettle();
      return c;
    }

    ImageElement now(CanvasController c) =>
        c.document.elementById("i")! as ImageElement;

    Future<void> tapKey(WidgetTester tester, String key) async {
      var found = find.byKey(ValueKey(key));
      await tester.ensureVisible(found);
      await tester.tap(found);
      await tester.pumpAndSettle();
    }

    testWidgets("the layers are always listed; picking one opens them",
        semanticsEnabled: false, (tester) async {
      var c = await pumpPanel(tester);
      expect(c.imageEditing, isNull);
      // Shut, a strip with what is in front first.
      var top =
          tester.getTopLeft(find.byKey(ValueKey("imageLayer-${_layer.id}")));
      var base =
          tester.getTopLeft(find.byKey(const ValueKey("imageLayer-base")));
      expect(top.dx, lessThan(base.dx), reason: "what is in front is first");

      // Opened, a list with what is in front on top.
      await openLayerList(tester);
      top = tester.getTopLeft(find.byKey(ValueKey("imageLayer-${_layer.id}")));
      base = tester.getTopLeft(find.byKey(const ValueKey("imageLayer-base")));
      expect(top.dy, lessThan(base.dy), reason: "what is in front is on top");

      await tapKey(tester, "imageLayer-${_layer.id}");
      expect(c.imageEditing, "i");
      expect(c.imageLayer, _layer.id);
      await openSection(tester, "image.picture.mask");
      expect(find.byKey(const ValueKey("imageTool-subject")), findsOneWidget);
      await tapKey(tester, "imageLayersAdd");
      expect(find.byKey(const ValueKey("imageAddRecent")), findsOneWidget,
          reason: "a layer can come from the pictures already added");
      expect(tester.takeException(), isNull);
    });

    testWidgets("a picture layer's place is in its Position",
        semanticsEnabled: false, (tester) async {
      var c = await pumpPanel(tester);
      await tapKey(tester, "imageLayer-${_layer.id}");
      // In Layout, since batch 4 of the rebuild.
      await openSection(tester, "image.picture.position");
      expect(find.byKey(const ValueKey("elementX")), findsNothing);
      var x =
          tester.widget<CanvasStepper>(find.byKey(const ValueKey("layerX")));
      var w =
          tester.widget<CanvasStepper>(find.byKey(const ValueKey("layerW")));
      // The top-left quarter of a picture at (100, 100), 200 across.
      expect(x.value, 100);
      expect(w.value, 100);
      x.onChanged(130);
      x.onCommit?.call();
      await tester.pumpAndSettle();
      expect(now(c).layerById(_layer.id)!.place.left, closeTo(150, 1e-9));

      // Proportions held: a new width brings the height with it.
      w = tester.widget<CanvasStepper>(find.byKey(const ValueKey("layerW")));
      w.onChanged(150);
      w.onCommit?.call();
      await tester.pumpAndSettle();
      expect(now(c).layerById(_layer.id)!.place.height, closeTo(750, 1e-9));

      // The base picked, the place is the base picture's own in the frame;
      // the frame's -- the element's -- is in the Frame section.
      await tapKey(tester, "imageLayer-base");
      expect(find.byKey(const ValueKey("layerX")), findsOneWidget);
      expect(find.byKey(const ValueKey("elementX")), findsNothing);
      await openSection(tester, "image.frame");
      // Frame's Image tool, open from the start.
      expect(find.byKey(const ValueKey("elementX")), findsOneWidget);
      expect(find.byKey(const ValueKey("imageScaleContent")), findsNothing);
      await tapKey(tester, "frameTool-content");
      expect(find.byKey(const ValueKey("imageScaleContent")), findsOneWidget);
      expect(find.byKey(const ValueKey("elementX")), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets("a blend mode is clicked, never tried on a hover",
        semanticsEnabled: false, (tester) async {
      var c = await pumpPanel(tester);
      await tapKey(tester, "imageLayer-${_layer.id}");
      await openSection(tester, "image.picture.colour");
      await openTiles(tester, "image.tiles.blend");

      var screen = find.byKey(const ValueKey("imageLayerBlend-screen"));
      await tester.ensureVisible(screen);
      await tester.pumpAndSettle();
      var gesture =
          await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
      addTearDown(gesture.removePointer);
      await gesture.addPointer(location: Offset.zero);
      await gesture.moveTo(tester.getCenter(screen));
      await tester.pumpAndSettle();
      // Tried on a hover, the panel took the tile tried for the one chosen:
      // its highlight followed the pointer about.
      expect(now(c).layerById(_layer.id)!.blend, LayerBlend.normal);
      expect(c.trying, isFalse);

      // Chosen: kept, as one undo step.
      var multiply = find.byKey(const ValueKey("imageLayerBlend-multiply"));
      await tester.ensureVisible(multiply);
      await tester.pumpAndSettle();
      await gesture.moveTo(tester.getCenter(multiply));
      await tester.pumpAndSettle();
      await tester.tap(multiply);
      await tester.pumpAndSettle();
      expect(now(c).layerById(_layer.id)!.blend, LayerBlend.multiply);
      expect(c.trying, isFalse);
      c.undo();
      expect(now(c).layerById(_layer.id)!.blend, LayerBlend.normal);
      expect(tester.takeException(), isNull);
    });

    testWidgets("a colour layer is added above the one picked, and picked",
        semanticsEnabled: false, (tester) async {
      var c = await pumpPanel(tester);
      await tapKey(tester, "imageLayer-base");
      expect(c.imageLayer, baseLayerId);

      await addLayer(tester, "imageAddFill");
      var stack = now(c).stack;
      expect(stack.length, 3);
      expect(stack[1].kind, LayerKind.fill, reason: "just above the base");
      expect(c.imageLayer, stack[1].id);
      // Its own settings, not a picture's.
      expect(find.byKey(const ValueKey("imageLayerColour")), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets("rows hide, reorder and delete their layers",
        semanticsEnabled: false, (tester) async {
      var c = await pumpPanel(tester);
      await openLayerList(tester);

      await tapKey(tester, "imageLayerShow-${_layer.id}");
      expect(now(c).layerById(_layer.id)!.visible, isFalse);

      // The picked row has the arrows.
      await tapKey(tester, "imageLayer-${_layer.id}");
      await tapKey(tester, "imageLayerDown-${_layer.id}");
      expect(now(c).stack.first.id, _layer.id, reason: "now at the back");
      await tapKey(tester, "imageLayerUp-${_layer.id}");
      expect(now(c).stack.last.id, _layer.id, reason: "and back in front");

      await tapKey(tester, "imageLayer-${_layer.id}");
      await tapKey(tester, "imageLayerDuplicate");
      expect(now(c).stack.length, 3);
      await tapKey(tester, "imageLayerDelete");
      expect(now(c).stack.length, 2);
      // The base cannot be deleted.
      await tapKey(tester, "imageLayer-base");
      expect(
          tester
              .widget<InkWell>(find.byKey(const ValueKey("imageLayerDelete")))
              .onTap,
          isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets("the picked layer's clipping and placement change it",
        semanticsEnabled: false, (tester) async {
      var c = await pumpPanel(tester);
      await tapKey(tester, "imageLayer-${_layer.id}");
      await openSection(tester, "image.picture.colour");

      await tapKey(tester, "imageLayerClip");
      expect(now(c).layerById(_layer.id)!.clip, isTrue);

      // Each from its tool on the Position shelf.
      await openSection(tester, "image.picture.position");
      await tapKey(tester, "positionTool-flip");
      await tapKey(tester, "imageLayerFlipX");
      expect(now(c).layerById(_layer.id)!.flipX, isTrue);

      await tapKey(tester, "positionTool-fit");
      await tapKey(tester, "imageLayerFill");
      var place = now(c).layerById(_layer.id)!.place;
      expect(place, const Rect.fromLTWH(0, 0, layerUnits, layerUnits),
          reason: "a square picture filling a square frame");

      // Its own place, and none of the brushes that paint on the base.
      await tapKey(tester, "positionTool-place");
      expect(find.byKey(const ValueKey("layerX")), findsOneWidget);
      expect(find.byIcon(Icons.auto_fix_high), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets("a picture with no layers keeps its panel as it was",
        semanticsEnabled: false, (tester) async {
      SharedPreferences.setMockInitialValues({});
      var c = CanvasController(const CanvasDocument().addElement(
          const ImageElement(
              ElementBase(id: "i", x: 0, y: 0, width: 100, height: 100),
              assetId: "basebasebasebase")));
      addTearDown(c.dispose);
      c.selectOnly("i");
      setTestScreen(tester, const Size(900, 4000));
      await tester.pumpWidget(panel(c));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey("imageLayers")), findsOneWidget);
      // The old removal brushes are gone: the mask tools do their work.
      expect(find.byIcon(Icons.auto_fix_high), findsNothing);
      expect(tester.takeException(), isNull);

      // A colour layer added straight from Add opens the layers.
      await addLayer(tester, "imageAddFill");
      expect(c.imageEditing, "i");
      expect(now(c).stack.length, 2);
      expect(now(c).stack.last.fill, const PaintSpec(ui.Color(0xFF1E2A38)));
    });
    // The colours: the tint is one of them, for the reset, the dot and Hold
    // to compare as much as the rest.
    const red = ui.Color(0x80FF0000), clear = ui.Color(0x00000000);

    ImageElement tinted({ImageFilterPreset filter = ImageFilterPreset.none}) =>
        _element().copyWith(colours: PictureColours(tint: red, filter: filter));

    var name = "Hold to compare shows the picture without its tint";
    test(name, () {
      expect(original(tinted()).colours.tint, clear);
    }, skip: _failingYet.containsKey(name));

    CanvasSection colour(WidgetTester tester) => tester.widget<CanvasSection>(
        find.byKey(const ValueKey("imageSection-colour")));

    name = "the Colour reset clears the tint";
    testWidgets(name, semanticsEnabled: false, (tester) async {
      var c = await pumpPanel(tester,
          element: tinted(filter: ImageFilterPreset.cool));
      expect(colour(tester).onReset, isNotNull);
      colour(tester).onReset!();
      await tester.pumpAndSettle();
      expect(now(c).colours.filter, ImageFilterPreset.none);
      expect(now(c).colours.tint, clear);
    }, skip: _failingYet.containsKey(name));

    name = "the Colour section counts a tint as a change";
    testWidgets(name, semanticsEnabled: false, (tester) async {
      await pumpPanel(tester, element: tinted());
      expect(colour(tester).changes, 1);
    }, skip: _failingYet.containsKey(name));

    // A locked layer is held while the others are worked on: nothing in the
    // list takes it away.
    ImageElement lockedTop() =>
        _element().withLayer(_layer.id, (l) => l.copyWith(locked: true));

    name = "Backspace in the layer list keeps a locked layer";
    testWidgets(name, semanticsEnabled: false, (tester) async {
      var c = await pumpPanel(tester, element: lockedTop());
      c.editImage("i", layer: _layer.id);
      await tester.pumpAndSettle();
      await openLayerList(tester);
      var rows = find.byKey(const ValueKey("imageLayersRows"));
      Focus.of(tester.element(rows)).requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pumpAndSettle();
      expect(now(c).layerById(_layer.id), isNotNull);
    }, skip: _failingYet.containsKey(name));

    name = "a locked layer's own bin is shown off";
    testWidgets(name, semanticsEnabled: false, (tester) async {
      var c = await pumpPanel(tester, element: lockedTop());
      c.editImage("i", layer: _layer.id);
      await tester.pumpAndSettle();
      await openLayerList(tester);
      expect(
          tester
              .widget<InkWell>(find.byKey(const ValueKey("imageLayerDelete")))
              .onTap,
          isNull);
    }, skip: _failingYet.containsKey(name));

    name = "dragging a warp grid's columns is one undo step";
    testWidgets(name, semanticsEnabled: false, (tester) async {
      var c = await pumpPanel(tester);
      c.editWarp("i", baseLayerId);
      await tester.pumpAndSettle();
      await openSection(tester, "image.picture.position");
      var cols = find.byKey(const ValueKey("imageWarpCols-number"));
      await tester.ensureVisible(cols);
      await tester.pumpAndSettle();
      var was = c.warpOf(now(c), baseLayerId).cols;
      var drag = await tester.startGesture(tester.getCenter(cols));
      for (var i = 0; i < 3; i++) {
        await drag.moveBy(const Offset(4, 0));
        await tester.pump();
      }
      await drag.up();
      await tester.pumpAndSettle();
      expect(c.warpOf(now(c), baseLayerId).cols, isNot(was));
      c.undo();
      expect(c.warpOf(now(c), baseLayerId).cols, was);
      expect(c.canUndo, isFalse, reason: "the drag was one step");
    }, skip: _failingYet.containsKey(name));

    // A picture twice as wide as high with its right half cropped off is
    // square: what is kept to its proportions is kept square.
    for (var (key, said) in const [
      ("imageLayerFill", "Cover frame"),
      ("imageLayerFit", "Inside frame"),
      ("imageLayerProportions", "Own shape"),
    ]) {
      name = "$said keeps a cropped picture layer to the crop's proportions";
      testWidgets(name, semanticsEnabled: false, (tester) async {
        var layer = _layer.copyWith(
            look: _layer.look!.copyWith(
                assetId: _wide,
                crop: const ImageCrop(right: 0.5),
                place: const Rect.fromLTWH(100, 100, 600, 200)));
        var c = await pumpPanel(tester,
            element: _element().withLayer(_layer.id, (_) => layer));
        c.editImage("i", layer: _layer.id);
        c.positionTool = PositionTool.fit;
        await tester.pumpAndSettle();
        await openSection(tester, "image.picture.position");
        await tapKey(tester, key);
        // Where it is drawn, as the frame may have grown round it.
        var e = now(c);
        var drawn =
            layerRect(e.box.inner(e.bounds), e.layerById(_layer.id)!.place);
        expect(drawn.width, closeTo(drawn.height, 0.5), reason: "$drawn");
      }, skip: _failingYet.containsKey(name));
    }

    // In a frame twice as wide as high, a square picture covering it is as
    // wide as the frame and twice as high, where the whole file's
    // proportions would fill the frame exactly.
    name = "Cover frame in a wide frame keeps a cropped picture layer square";
    testWidgets(name, semanticsEnabled: false, (tester) async {
      var layer = _layer.copyWith(
          look: _layer.look!.copyWith(
              assetId: _wide,
              crop: const ImageCrop(right: 0.5),
              place: const Rect.fromLTWH(100, 100, 600, 200)));
      var wide = ImageElement(
        const ElementBase(id: "i", x: 100, y: 100, width: 400, height: 200),
        assetId: "basebasebasebase",
        layers: [ImageLayer.base, layer],
      );
      var c = await pumpPanel(tester, element: wide);
      c.editImage("i", layer: _layer.id);
      c.positionTool = PositionTool.fit;
      await tester.pumpAndSettle();
      await openSection(tester, "image.picture.position");
      await tapKey(tester, "imageLayerFill");
      var e = now(c);
      var drawn =
          layerRect(e.box.inner(e.bounds), e.layerById(_layer.id)!.place);
      expect(drawn.width, closeTo(400, 1), reason: "$drawn");
      expect(drawn.height, closeTo(400, 1), reason: "$drawn");
    }, skip: _failingYet.containsKey(name));
  });
}
