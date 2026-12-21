import 'dart:async';
import 'support/canvas_app.dart';
import 'support/canvas_sidebar_host.dart';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:bruig/components/paint_spec.dart';
import 'package:bruig/plugin_system/canvas/export/canvas_export.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_geometry.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_animation.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_adjustment.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_effects.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_layers.dart';
import 'package:bruig/plugin_system/canvas/model/elements/look_actions.dart';
import 'package:bruig/plugin_system/canvas/model/elements/layer_timing.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart'
    show VectorCue;
import 'package:bruig/plugin_system/canvas/render/image_silhouette.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_storage.dart';
import 'package:bruig/plugin_system/canvas/storage/saved_preset_store.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart';
import 'package:bruig/plugin_system/canvas/model/own_motion.dart';
import 'package:flutter/material.dart';
import 'package:bruig/plugin_system/canvas/presets/image_looks.dart';
import 'package:bruig/plugin_system/canvas/model/saved_preset.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:bruig/plugin_system/canvas/ui/timeline/image_timeline.dart';
import 'package:bruig/plugin_system/canvas/ui/timeline/timeline_view.dart';
import 'package:bruig/plugin_system/canvas/ui/timeline/vector_timeline.dart'
    show VectorLanes;

import 'support/canvas_panel_helpers.dart';

// canvas_image_cues_test.dart is a picture built up a layer at a time as it
// arrives, and a look kept and put on another picture; and its layers on
// the timeline.

class _Pictures implements CanvasImageSource {
  final Map<String, ui.Image> images;
  _Pictures(this.images);
  @override
  bool get loading => false;
  @override
  ui.Image? resolve(String assetId, BackgroundRemoval removal) =>
      images[assetId];
  @override
  CanvasVector? resolveVector(String assetId) => null;
  @override
  ImageSilhouette? resolveOutline(String assetId, BackgroundRemoval removal) =>
      null;
}

Future<ui.Image> _solid(List<int> c) {
  var pixels = Uint8List(8 * 8 * 4);
  for (var i = 0; i < 64; i++) {
    for (var k = 0; k < 4; k++) {
      pixels[i * 4 + k] = c[k];
    }
  }
  var done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
      pixels, 8, 8, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

ImageLayer _picture(String asset) =>
    ImageLayer.picture(asset, const Rect.fromLTWH(0, 0, 1000, 1000));

void main() {
  group("timing", () {
    test("together, every layer takes the whole arrival", () {
      var stack = [ImageLayer.base, _picture("a"), _picture("b")];
      expect(layerTimes(stack, 30), [(0.0, 30.0), (0.0, 30.0), (0.0, 30.0)]);
      expect(layersSequenced(stack), isFalse);
    });

    test("one after another, they share it out in turn", () {
      var stack = [
        ImageLayer.base,
        _picture("a").copyWith(cue: VectorCue.after),
        _picture("b").copyWith(cue: VectorCue.after),
      ];
      var times = layerTimes(stack, 30);
      expect(times[0], (0.0, 10.0));
      expect(times[1], (10.0, 10.0));
      expect(times[2], (20.0, 10.0));
      expect(layersSequenced(stack), isTrue);
    });

    test("staggered, each overlaps the one before by a third", () {
      var e = withLayersStaggered(
          ImageElement(const ElementBase(id: "i"),
              layers: [ImageLayer.base, _picture("a"), _picture("b")]),
          30);
      expect(e.stack[0].cue, VectorCue.together);
      expect(e.stack[1].cue, VectorCue.gap);
      expect(e.stack[1].cueGap, -10);
      var times = layerTimes(e.stack, 30);
      expect(times.last.$1 + times.last.$2, closeTo(30, 1e-9),
          reason: "the last finishes as the arrival does");
      expect(times[1].$1, lessThan(times[0].$2), reason: "overlapping");
      expect(
          withLayersTogether(e).stack.any((l) => l.cue != VectorCue.together),
          isFalse);
    });

    test("cues come back as they were saved", () {
      var layer =
          _picture("a").copyWith(cue: VectorCue.gap, cueGap: -4, cueLength: 12);
      var back = ImageLayer.fromJson(layer.toJson())!;
      expect(back.cue, VectorCue.gap);
      expect(back.cueGap, -4);
      expect(back.cueLength, 12);
      expect(ImageLayer.base.copyWith(cue: VectorCue.after).plain, isFalse);
    });
  });

  group("arriving", () {
    late _Pictures images;
    setUpAll(() async {
      images = _Pictures({
        "red": await _solid([255, 0, 0, 255]),
        "blue": await _solid([0, 0, 255, 255]),
      });
    });

    Future<List<int>> pixelAt(ImageElement e, int frame) async {
      var document = CanvasDocument(
          size: const CanvasSize(width: 100, ratio: CanvasRatio.square),
          elements: [e]).copyWith(frames: 40);
      var image = await renderFrame(document, images: images, frame: frame);
      try {
        var raw =
            await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
        var p = raw!.buffer.asUint8List();
        var i = (50 * 100 + 50) * 4;
        return [p[i], p[i + 1], p[i + 2]];
      } finally {
        image.dispose();
      }
    }

    /// arriving comes in over the first 30 frames, by its own arrival clip.
    ImageElement arriving(VectorCue cue) => withOwnSpan(
        ImageElement(
          const ElementBase(id: "i", x: 0, y: 0, width: 100, height: 100),
          assetId: "red",
          fit: ImageFit.stretch,
          animation:
              const ElementAnimation(preset: ElementAnimationPreset.fadeIn),
          layers: [
            ImageLayer.base,
            _picture("blue").copyWith(cue: cue),
          ],
        ),
        MotionKind.arrive,
        0,
        30,
        defaultFrameRate) as ImageElement;

    test("the layer over comes in after the one under it", () async {
      var e = arriving(VectorCue.after);
      var early = await pixelAt(e, 12);
      expect(early[0], greaterThan(150), reason: "the red in: $early");
      expect(early[2], lessThan(40), reason: "the blue not yet");
      var late = await pixelAt(e, 30);
      expect(late[2], greaterThan(220), reason: "and then the blue: $late");
    });

    test("together, the picture arrives as one", () async {
      var e = arriving(VectorCue.together);
      var half = await pixelAt(e, 15);
      var whole = await pixelAt(e, 30);
      // The whole picture part way in -- the blue over the dark page, the
      // red under it never seen on its own.
      expect(half[0], lessThan(40));
      expect(half[2], lessThan(whole[2]));
      expect(half[2], greaterThan(40));
    });
  });

  group("looks", () {
    var graded =
        ImageElement(const ElementBase(id: "g"), assetId: "red", layers: [
      ImageLayer.solid(const PaintSpec(ui.Color(0xFF101010))),
      ImageLayer.base.copyWith(
          opacity: 0.8,
          effects: [const LayerEffect(kind: EffectKind.dropShadow)]),
      _picture("blue"),
      ImageLayer.adjusting(AdjustKind.keepColour),
      ImageLayer.texturing(TextureKind.grain),
    ]);

    test("a look keeps the grade and none of the pictures", () {
      var data = LookAction.of(graded).toJson();
      var kinds = [
        for (var l in data["layers"] as List) (l as Map)["k"],
      ];
      expect(kinds, ["fill", "adjustment", "texture"]);
      expect((data["layers"] as List).first["under"], isTrue);
      expect(data.toString(), isNot(contains("blue")));
    });

    test("worn, it replaces the grade and keeps the pictures", () {
      var target =
          ImageElement(const ElementBase(id: "t"), assetId: "photo", layers: [
        ImageLayer.base,
        _picture("player"),
        ImageLayer.adjusting(AdjustKind.invert),
      ]);
      var worn = withLookApplied(target, LookAction.of(graded));
      var stack = worn.stack;
      expect([
        for (var l in stack) l.kind
      ], [
        LayerKind.fill,
        LayerKind.base,
        LayerKind.picture,
        LayerKind.adjustment,
        LayerKind.texture,
      ]);
      expect(stack[2].look!.assetId, "player", reason: "its own picture");
      expect(stack[3].adjust.kind, AdjustKind.keepColour,
          reason: "its invert gone, the look's adjustment instead");
      expect(worn.assetId, "photo");
      expect(stack[1].opacity, 0.8);
      expect(stack[1].effects.single.kind, EffectKind.dropShadow);
      expect(stack[3].id, isNot(graded.stack[3].id), reason: "fresh layers");
    });
  });

  group("in the panel", () {
    Future<CanvasController> pumpPanel(
        WidgetTester tester, ImageElement e) async {
      SharedPreferences.setMockInitialValues({});
      var c = CanvasController(const CanvasDocument().addElement(e));
      addTearDown(c.dispose);
      c.selectOnly(e.id);
      setTestScreen(tester, const Size(900, 4000));
      await tester
          .pumpWidget(canvasApp(SizedBox(width: 420, child: designSidebar(c))));
      await tester.pumpAndSettle();
      return c;
    }

    Future<void> tapKey(WidgetTester tester, String key) async {
      var found = find.byKey(ValueKey(key));
      await tester.ensureVisible(found);
      await tester.tap(found);
      await tester.pumpAndSettle();
    }

    Future<void> idle(WidgetTester tester) async {
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 4)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    test("the actions that come with the app are whole, and never pictures",
        () {
      expect(builtInLooks, isNotEmpty);
      expect(
          {for (var l in builtInLooks) l.id}, hasLength(builtInLooks.length));
      for (var look in builtInLooks) {
        expect(look.id, startsWith(builtInLookPrefix));
        expect(look.kind, SavedPresetKind.look);
        var worn = withLookApplied(
            const ImageElement(ElementBase(id: "p"), assetId: "photo"),
            look.action);
        expect(worn.assetId, "photo", reason: look.name);
        expect(worn.stack.where((l) => l.isBase), hasLength(1));
        expect(worn.stack.length, greaterThan(1), reason: look.name);
        var stack = worn.stack;
        for (var (i, l) in stack.indexed) {
          if (l.isBase) continue;
          expect(inLook(worn, l), isTrue, reason: look.name);
          // Over everything under them, so each works on the one before --
          // unless clipped to a copy of the picture, to work on it alone.
          if (l.clip) {
            var under = stack.sublist(0, i).lastWhere((u) => !u.clip);
            expect(isPictureCopy(worn, under), isTrue, reason: look.name);
          }
        }
        // Worn twice, it is the same look again, not twice the layers.
        expect(
            withLookApplied(worn, look.action).stack.length, worn.stack.length);
      }
    });

    testWidgets("with none kept yet, the app's own looks are offered",
        semanticsEnabled: false, (tester) async {
      var root = Directory.systemTemp.createTempSync("looks");
      addTearDown(() => root.deleteSync(recursive: true));
      CanvasStorage.rootOverride = root.path;
      addTearDown(() => CanvasStorage.rootOverride = null);
      SavedPresetStore.looks.forget();

      var c = await pumpPanel(
          tester,
          const ImageElement(
              ElementBase(id: "g", x: 0, y: 0, width: 100, height: 100),
              assetId: "red"));
      await idle(tester);
      await openSection(tester, "image.actions");
      expect(SavedPresetStore.looks.presets, isEmpty);
      await tapKey(tester, "imageAction-${builtInLookPrefix}flat-portrait");
      var g = c.document.elementById("g")! as ImageElement;
      expect([
        for (var l in g.stack)
          if (l.kind == LayerKind.adjustment) l.adjust.kind
      ], [
        AdjustKind.blackWhite,
        AdjustKind.brightness,
        AdjustKind.posterise,
        AdjustKind.gradientMap
      ]);
      expect(g.stack.first.effects.single.kind, EffectKind.blur);
      // One of the app's own is not there to be deleted.
      expect(find.byKey(const ValueKey("imageActionDelete")), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets("a look is kept, and worn by another picture",
        semanticsEnabled: false, (tester) async {
      var root = Directory.systemTemp.createTempSync("looks");
      addTearDown(() => root.deleteSync(recursive: true));
      CanvasStorage.rootOverride = root.path;
      addTearDown(() => CanvasStorage.rootOverride = null);
      SavedPresetStore.looks.forget();

      var c = await pumpPanel(
          tester,
          ImageElement(
              const ElementBase(id: "g", x: 0, y: 0, width: 100, height: 100),
              assetId: "red",
              layers: [
                ImageLayer.base,
                ImageLayer.adjusting(AdjustKind.keepColour),
              ]));
      await idle(tester);
      // Kept from Actions, every step chosen.
      await openSection(tester, "image.actions");
      await tapKey(tester, "imageActionSave");
      await tapKey(tester, "imageActionSaveConfirm");
      await pumpUntil(tester, () => SavedPresetStore.looks.presets.length == 1);
      await tester.pumpAndSettle();
      expect(SavedPresetStore.looks.presets, hasLength(1));

      // Another picture, with nothing on it.
      c.addElement(const ImageElement(
          ElementBase(id: "t", x: 0, y: 0, width: 100, height: 100),
          assetId: "photo"));
      await tester.pumpAndSettle();
      await openSection(tester, "image.actions");
      // Done by clicking its tile, a picture of this picture wearing it.
      await tapKey(
          tester, "imageAction-${SavedPresetStore.looks.presets.single.id}");
      var t = c.document.elementById("t")! as ImageElement;
      expect(t.stack.last.adjust.kind, AdjustKind.keepColour);
      expect(t.assetId, "photo");
      expect(tester.takeException(), isNull);
    });
  });
  _lanes();
}

// A picture's layers on the timeline: a lane each, picked by a click and
// retimed by a drag.

final _lanesTop =
    ImageLayer.picture("blue", const Rect.fromLTWH(0, 0, 500, 500));

/// _lanesPicture arrives over its first ten frames, by its own arrival clip.
ImageElement _lanesPicture() => withOwnSpan(
    ImageElement(
      const ElementBase(id: "i", x: 0, y: 0, width: 100, height: 100),
      assetId: "red",
      animation: const ElementAnimation(preset: ElementAnimationPreset.fadeIn),
      layers: [ImageLayer.base, _lanesTop],
    ),
    MotionKind.arrive,
    0,
    10,
    defaultFrameRate) as ImageElement;

void _lanes() {
  group("timing by frames", () {
    test("a start is said as the cue that puts it there", () {
      var e = _lanesPicture();
      expect(withLayerStartAt(e, 1, 0, 10).stack[1].cue, VectorCue.together);
      expect(withLayerStartAt(e, 1, 10, 10).stack[1].cue, VectorCue.after);
      var gap = withLayerStartAt(e, 1, 14, 10).stack[1];
      expect(gap.cue, VectorCue.gap);
      expect(gap.cueGap, 4);
    });

    test("the arrival is fitted round the layers again", () {
      var e =
          withLayerSpanFitted(withLayerStartAt(_lanesPicture(), 1, 10, 10), 24);
      expect(imageArrivalSpan(e, 24), (0, 20),
          reason: "ten for the base, then ten for the layer");
    });
  });

  testWidgets("a lane each: picked by a click, retimed by a drag",
      semanticsEnabled: false, (tester) async {
    var c = CanvasController(const CanvasDocument()
        .copyWith(frames: 100)
        .addElement(_lanesPicture()));
    addTearDown(c.dispose);
    c.selectOnly("i");
    expect(imageLanesFor(c), isNotNull,
        reason: "offered before anything is staggered");
    expect(imageLanesShown(c, imageLanesFor(c)!), isEmpty);
    c.vectorLanes = VectorLanes.all;
    expect(imageLanesShown(c, imageLanesFor(c)!), [0, 1]);
    expect(imageLanesLabel(VectorLanes.picked), "Layer picked");

    setTestScreen(tester, const Size(1200, 300));
    const view = TimelineView(0, 100);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ListenableBuilder(
                listenable: c,
                builder: (context, _) =>
                    ImageLayerLanes(controller: c, view: view)))));
    ImageElement now() => c.document.elementById("i")! as ImageElement;
    var lanes = find.byKey(const ValueKey("imageLayerLanes"));
    var origin = tester.getTopLeft(lanes) + Offset(c.headerWidth, 0);
    var width = 1200 - c.headerWidth;
    Offset at(int frame, int lane) =>
        origin +
        Offset(view.centreOf(frame, width),
            lane * imageLaneHeight + imageLaneHeight / 2);

    // A click on the second lane picks the layer over the base.
    await tester.tapAt(at(5, 1));
    await tester.pump();
    expect(c.imageEditing, "i");
    expect(c.imageLayer, _lanesTop.id);

    // Its end dragged from frame 10 to 4: it takes four frames.
    await tester.dragFrom(at(10, 1), at(4, 1) - at(10, 1));
    await tester.pumpAndSettle();
    expect(now().layerById(_lanesTop.id)!.cueLength, 4);

    // Its bar dragged on to where the base ends: after it.
    await tester.dragFrom(at(2, 1), at(12, 1) - at(2, 1));
    await tester.pumpAndSettle();
    expect(now().layerById(_lanesTop.id)!.cue, VectorCue.after);
    expect(imageArrivalSpan(now(), 24), (0, 14),
        reason: "the arrival fitted round both: ten, then four");
    c.undo();
    expect(now().layerById(_lanesTop.id)!.cue, VectorCue.together,
        reason: "a drag is one undo step");
    expect(tester.takeException(), isNull);
  });
}
