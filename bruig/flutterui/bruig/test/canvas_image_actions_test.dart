import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bruig/components/paint_spec.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_loop.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_adjustment.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_effects.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_layers.dart';
import 'package:bruig/plugin_system/canvas/model/elements/look_actions.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart'
    show VectorCue;
import 'package:bruig/plugin_system/canvas/model/image_action_file.dart';
import 'package:bruig/plugin_system/canvas/model/lightroom_preset.dart';
import 'package:bruig/plugin_system/canvas/presets/image_looks.dart';
import 'package:bruig/plugin_system/canvas/render/picture_shaders.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_storage.dart';
import 'package:bruig/plugin_system/canvas/storage/saved_preset_store.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/image_actions.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:flutter/material.dart';
import 'package:bruig/plugin_system/canvas/ui/sidebar/canvas_sidebar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/canvas_app.dart';
import 'support/canvas_sidebar_host.dart';
import 'support/canvas_panel_helpers.dart';

// canvas_image_actions_test.dart covers a picture's actions: steps kept from
// one picture -- copies of it included -- and done to another, added to its
// look or in place of it; and an action as a file, read back through the
// app's own parser so nothing but settings survives.

/// _failingYet are the tests here of what the app does not do yet, each
/// with why, skipped until it does.
const _failingYet = <String, String>{};

ImageElement _photo(String id, String asset, [List<ImageLayer>? layers]) =>
    ImageElement(ElementBase(id: id, x: 0, y: 0, width: 200, height: 100),
        assetId: asset, layers: layers ?? const []);

/// _colours is a picture of colours across and light down, for an action to
/// show on.
Future<ui.Image> _colours() {
  const w = 48, h = 24;
  var pixels = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var i = (y * w + x) * 4;
      pixels[i] = x * 5;
      pixels[i + 1] = 255 - x * 5;
      pixels[i + 2] = y * 10;
      pixels[i + 3] = 255;
    }
  }
  var done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
      pixels, w, h, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

/// _picturesMade counts the pictures made while [run] runs: each action
/// tile drawn is one.
Future<int> _picturesMade(Future<void> Function() run) async {
  var n = 0;
  var made = ui.Image.onCreate;
  ui.Image.onCreate = (_) => n++;
  try {
    await run();
  } finally {
    ui.Image.onCreate = made;
  }
  return n;
}

/// _glow is a picture with an Orton glow: a blurred copy of itself, screened
/// over, nudged right, and an adjustment on top.
ImageElement _glow() {
  var e = _photo("g", "sunset");
  var copy = pictureCopy(e).copyWith(
      blend: LayerBlend.screen,
      opacity: 0.6,
      effects: [
        const LayerEffect(kind: EffectKind.blur).withValue("amount", 20)
      ]);
  copy = copy.placed(copy.place.translate(100, 0));
  return e.withLayers([
    ImageLayer.base,
    copy,
    ImageLayer.adjusting(AdjustKind.vibrance),
  ]);
}

void main() {
  group("steps", () {
    test("a copy's overlay saved in an older action comes back", () {
      // Older actions kept a copy's overlay blend as "blend".
      var data = {
        "base": <String, dynamic>{},
        "layers": [
          {
            "k": "picture",
            "copy": {"overlay": 0x80FF0000, "blend": "screen"},
            "shift": [0, 0, 1, 1],
          },
        ],
      };
      var done =
          withLookApplied(_photo("o", "harbour"), LookAction.fromJson(data));
      var copy = done.stack.firstWhere((l) => l.kind == LayerKind.picture);
      expect(copy.look!.colours.blend, OverlayBlend.screen);
      var again = withLookApplied(_photo("p", "harbour"), LookAction.of(done));
      expect(
          again.stack
              .firstWhere((l) => l.kind == LayerKind.picture)
              .look!
              .colours
              .blend,
          OverlayBlend.screen,
          reason: "and goes on in a new one");
    });

    test("a copy of the picture is kept as a copy, never as that picture", () {
      var e = _glow();
      expect(isPictureCopy(e, e.stack[1]), isTrue);
      var data = LookAction.of(e);
      expect(jsonEncode(data.toJson()), isNot(contains("sunset")));
      expect(data.steps, 2);

      var other = _photo("o", "harbour");
      var done = withLookApplied(other, data, replace: false);
      var copy = done.stack[1];
      expect(copy.kind, LayerKind.picture);
      expect(copy.look!.assetId, "harbour", reason: "its own picture copied");
      expect(copy.blend, LayerBlend.screen);
      expect(copy.opacity, closeTo(0.6, 1e-9));
      expect(copy.effects.single.value("amount"), 20);
      expect(copy.place.left, closeTo(100, 1e-6), reason: "nudged as it was");
      expect(copy.look!.toJson()["id"], isEmpty,
          reason: "never the element's own id");
      expect(done.stack.last.adjust.kind, AdjustKind.vibrance);
    });

    test(
        "a copy of the picture comes with its loop, lock and timing, as "
        "every other step does", () {
      var e = _glow();
      e = e.withLayer(
          e.stack[1].id,
          (l) => l.copyWith(
              locked: true,
              loop: const ElementLoop(preset: LoopPreset.float, cycle: 24),
              cue: VectorCue.gap,
              cueGap: 3,
              cueLength: 9));
      e = e.withLayer(
          e.stack[2].id,
          (l) => l.copyWith(
              loop: const ElementLoop(preset: LoopPreset.pulse),
              cue: VectorCue.after));
      var done = withLookApplied(_photo("o", "harbour"), LookAction.of(e));
      var copy = done.stack[1], vibrance = done.stack[2];
      expect(vibrance.loop.preset, LoopPreset.pulse);
      expect(vibrance.cue, VectorCue.after);
      expect(copy.locked, isTrue);
      expect(copy.loop.preset, LoopPreset.float);
      expect(copy.loop.cycle, 24);
      expect(copy.cue, VectorCue.gap);
      expect(copy.cueGap, 3);
      expect(copy.cueLength, 9);
    });

    test("added, an action goes on top; replacing, it takes the look's place",
        () {
      var target = _photo("t", "photo", [
        ImageLayer.base.copyWith(effects: [
          const LayerEffect(kind: EffectKind.dropShadow),
        ]),
        ImageLayer.adjusting(AdjustKind.invert),
      ]);
      var data = LookAction.of(_glow());

      var added = withLookApplied(target, data, replace: false);
      expect([
        for (var l in added.stack) l.kind
      ], [
        LayerKind.base,
        LayerKind.adjustment,
        LayerKind.picture,
        LayerKind.adjustment,
      ]);
      expect(added.stack[1].adjust.kind, AdjustKind.invert, reason: "kept");
      expect(added.stack.first.effects.single.kind, EffectKind.dropShadow);

      var replaced = withLookApplied(added, data);
      expect(replaced.stack.length, 3, reason: "the copy and invert gone");
      expect(replaced.stack.first.effects, isEmpty,
          reason: "the base as the action has it");
    });

    test("only the chosen steps are kept", () {
      var e = _glow();
      var data = LookAction.of(e, only: {e.stack[2].id});
      expect(data.steps, 1);
      var done = withLookApplied(_photo("o", "x"), data);
      expect(done.stack.last.adjust.kind, AdjustKind.vibrance);
      expect(done.stack.where((l) => l.kind == LayerKind.picture), isEmpty);
    });

    test("a picture without a picture takes no copies", () {
      var done = withLookApplied(
          const ImageElement(ElementBase(id: "blank")), LookAction.of(_glow()));
      expect(done.stack.where((l) => l.kind == LayerKind.picture), isEmpty);
    });
  });

  group("as a file", () {
    test("written and read back, it is the same action", () {
      var data = LookAction.of(_glow());
      var (action, problem) =
          readImageAction(packImageAction("Orton glow", data));
      expect(problem, isNull);
      expect(action!.name, "Orton glow");
      expect(action.steps, 2);
      var a = withLookApplied(_photo("o", "x"), data);
      var b = withLookApplied(_photo("o", "x"), action.action);
      expect(b.stack.length, a.stack.length);
      expect(b.stack[1].blend, a.stack[1].blend);
    });

    test("what is not an action is turned away", () {
      for (var bytes in [
        Uint8List.fromList([1, 2, 3]),
        utf8.encode(jsonEncode({"format": "something else", "data": {}})),
        utf8.encode(jsonEncode({
          "format": "bruig-image-action",
          "name": "Empty",
          "data": {"layers": []}
        })),
        Uint8List(maxImageActionBytes + 1),
      ]) {
        var (action, problem) = readImageAction(bytes);
        expect(action, isNull);
        expect(problem, isNotNull);
      }
    });

    test("only settings survive, each within its range", () {
      var raw = {
        "format": "bruig-image-action",
        "name": "x" * 200,
        "data": {
          "base": {"op": 9, "script": "no"},
          "layers": [
            // A picture that is not a copy: never let in.
            {
              "k": "picture",
              "look": {"asset": "somebody-elses.png"},
            },
            {"k": "paint", "strokes": []},
            {
              "k": "adjustment",
              "op": 7,
              "adjust": {"k": "invert"}
            },
            for (var i = 0; i < 100; i++)
              {
                "k": "texture",
                "texture": {"k": "grain"}
              },
          ],
        },
      };
      var (action, _) = readImageAction(utf8.encode(jsonEncode(raw)));
      expect(action!.name.length, 80);
      var data = action.action.toJson();
      var text = jsonEncode(data);
      expect(text, isNot(contains("somebody-elses")));
      expect(text, isNot(contains("script")));
      var layers = data["layers"] as List;
      expect(layers.length, 46,
          reason: "48 read; the picture and the paint not let in");
      expect(layers.first["k"], "adjustment");
      expect(layers.first.containsKey("op"), isFalse, reason: "clamped to 1");
      expect(data["base"]["op"], isNull);
    });
  });

  group("Lightroom presets", () {
    const preset = """<x:xmpmeta xmlns:x="adobe:ns:meta/">
 <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
  <rdf:Description rdf:about=""
    xmlns:crs="http://ns.adobe.com/camera-raw-settings/1.0/"
   crs:PresetType="Normal"
   crs:Exposure2012="+0.50"
   crs:Contrast2012="+20"
   crs:Highlights2012="-60"
   crs:Shadows2012="+40"
   crs:Blacks2012="+15"
   crs:Clarity2012="+25"
   crs:Vibrance="+30"
   crs:IncrementalTemperature="+12"
   crs:HueAdjustmentOrange="-10"
   crs:SaturationAdjustmentBlue="-50"
   crs:SplitToningShadowHue="200"
   crs:SplitToningShadowSaturation="25"
   crs:GrainAmount="30"
   crs:PostCropVignetteAmount="-25"
   crs:LensProfileEnable="1">
   <crs:Name><rdf:Alt><rdf:li xml:lang="x-default">Moody Teal</rdf:li></rdf:Alt></crs:Name>
   <crs:Dehaze>+10</crs:Dehaze>
   <crs:ToneCurvePV2012Red>
    <rdf:Seq><rdf:li>0, 20</rdf:li><rdf:li>255, 255</rdf:li></rdf:Seq>
   </crs:ToneCurvePV2012Red>
  </rdf:Description>
 </rdf:RDF>
</x:xmpmeta>""";

    test("each setting goes onto the adjustment that does the same", () {
      var (read, problem) = readLightroomPreset(preset, "file name");
      expect(problem, isNull);
      expect(read!.name, "Moody Teal");
      var done = withLookApplied(_photo("o", "x"), read.action);
      AdjustKind? kindOf(ImageLayer l) =>
          l.kind == LayerKind.adjustment ? l.adjust.kind : null;
      var kinds = [for (var l in done.stack) kindOf(l)];
      expect(
          kinds,
          containsAll([
            AdjustKind.temperature,
            AdjustKind.exposure,
            AdjustKind.brightness,
            AdjustKind.shadowsHighlights,
            AdjustKind.curves,
            AdjustKind.clarity,
            AdjustKind.vibrance,
            AdjustKind.colourMixer,
            AdjustKind.colourBalance,
          ]));
      ImageAdjustment of(AdjustKind k) =>
          done.stack.firstWhere((l) => kindOf(l) == k).adjust;
      expect(of(AdjustKind.exposure).value("stops"), 0.5);
      expect(of(AdjustKind.shadowsHighlights).value("shadows"), 0.4);
      expect(of(AdjustKind.shadowsHighlights).value("highlights"), 0.6);
      expect(of(AdjustKind.clarity).value("dehaze"), closeTo(0.1, 1e-9),
          reason: "read from a child element, not only attributes");
      expect(of(AdjustKind.colourMixer).value("blueSat"), -0.5);
      expect(of(AdjustKind.colourMixer).value("orangeHue"), -0.1);
      // A teal push in the shadows: blue and green up, red down.
      var balance = of(AdjustKind.colourBalance);
      expect(balance.value("shadowsRed"), lessThan(0));
      expect(balance.value("shadowsBlue"), greaterThan(0));
      // The red channel's own curve, lifting its blacks.
      var redCurve = done.stack
          .where((l) => kindOf(l) == AdjustKind.curves)
          .map((l) => l.adjust)
          .firstWhere((a) => a.curves.containsKey(CurveChannel.red));
      expect(
          redCurve.curve(CurveChannel.red).first.dy, closeTo(20 / 255, 1e-6));
      expect(
          done.stack
              .where((l) => l.kind == LayerKind.texture)
              .map((l) => l.texture.kind),
          [TextureKind.grain, TextureKind.vignette]);
      expect(read.left, ["lens profile enable"]);
    });

    test("a curve point that is not a number is skipped, not the whole preset",
        () {
      var (read, problem) = readLightroomPreset(
          '<x crs:Exposure2012="+1.0"><crs:ToneCurvePV2012><rdf:Seq>'
              '<rdf:li>1.2.3, 4</rdf:li><rdf:li>0, 20</rdf:li>'
              '<rdf:li>255, 255</rdf:li></rdf:Seq></crs:ToneCurvePV2012></x>',
          "x");
      expect(problem, isNull);
      expect(read, isNotNull);
    });

    test(
        "what is read is never named as left out, and what is not read always is",
        () {
      var (read, _) = readLightroomPreset(
          '<x crs:Exposure2012="+1.0" crs:ColorGradeShadowHue="200" '
              'crs:ColorGradeShadowSat="40" crs:ColorGradeHighlightHue="40" '
              'crs:ColorGradeHighlightSat="30" crs:ColorGradeGlobalSat="30" '
              'crs:ColorGradeBlending="60" crs:ColorGradeShadowLum="10"/>',
          "x");
      expect(read!.left, isNot(contains("color grade shadow hue")));
      expect(read.left, isNot(contains("color grade highlight sat")));
      expect(read.left, contains("color grade global sat"));
      expect(read.left, contains("color grade blending"));
      expect(read.left, contains("color grade shadow lum"));
    });

    test("what is not a preset, or has nothing to do, is turned away", () {
      expect(readLightroomPreset("<html></html>", "x").$1, isNull);
      expect(readLightroomPreset('<x crs:LensProfileEnable="1"/>', "x").$1,
          isNull);
    });
  });

  group("in the panel", () {
    late Directory root;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      root = Directory.systemTemp.createTempSync("image_actions");
      CanvasStorage.rootOverride = root.path;
      SavedPresetStore.looks.forget();
    });

    tearDown(() {
      CanvasStorage.rootOverride = null;
      SavedPresetStore.looks.forget();
      root.deleteSync(recursive: true);
    });

    Future<CanvasController> pumpPanel(
        WidgetTester tester, ImageElement e) async {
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

    testWidgets("saved with the steps chosen, then done to another picture",
        semanticsEnabled: false, (tester) async {
      var e = _glow();
      var c = await pumpPanel(tester, e);
      await idle(tester);
      await openSection(tester, "image.actions");
      await tapKey(tester, "imageActionSave");
      // The copy left out: only the vibrance is kept.
      await tapKey(tester, "imageActionStep-${e.stack[1].id}");
      await tester.enterText(
          find.byKey(const ValueKey("imageActionName")), "Lively");
      await tapKey(tester, "imageActionSaveConfirm");
      await pumpUntil(tester, () => SavedPresetStore.looks.presets.isNotEmpty);
      await tester.pumpAndSettle();
      var kept = SavedPresetStore.looks.presets.single;
      expect(kept.name, "Lively");
      expect(kept.action.steps, 1);
      // Kept, it can be sent, saved as a file or deleted.
      expect(find.byKey(const ValueKey("imageActionSend")), findsOneWidget);
      expect(find.byKey(const ValueKey("imageActionDelete")), findsOneWidget);

      c.addElement(_photo("t", "harbour"));
      await tester.pumpAndSettle();
      await openSection(tester, "image.actions");
      await tapKey(tester, "imageAction-${kept.id}");
      var t = c.document.elementById("t")! as ImageElement;
      expect(t.stack.last.adjust.kind, AdjustKind.vibrance);
      // One step to undo the whole action.
      c.undo();
      t = c.document.elementById("t")! as ImageElement;
      expect(t.stack, hasLength(1));
      expect(tester.takeException(), isNull);
    });

    // Added to the picture, an action's preview shows the layers it is
    // added to: a layer more is a preview to draw again.
    var name = "the action previews are drawn again when a layer is added";
    testWidgets(name, semanticsEnabled: false, (tester) async {
      var e = _photo("p", "sunset");
      var c = await pumpPanel(tester, e);
      await idle(tester);
      await openSection(tester, "image.actions");
      tester
          .widget<CanvasSegmented<bool>>(
              find.byKey(const ValueKey("imageActionReplace")))
          .onChanged(false);
      await tester.pumpAndSettle();
      List<Object?> drawnFrom() => [
            for (var t in tester
                .widget<CanvasTiles<String>>(
                    find.byKey(const ValueKey("imageActionTiles")))
                .tiles)
              t.drawnFrom
          ];
      var before = drawnFrom();
      expect(before, isNotEmpty);
      c.replaceElement(e.withLayers(
          [ImageLayer.base, ImageLayer.adjusting(AdjustKind.vibrance)]));
      await tester.pumpAndSettle();
      var after = drawnFrom();
      for (var i = 0; i < before.length; i++) {
        expect(after[i], isNot(before[i]), reason: "tile $i");
      }
    }, skip: _failingYet.containsKey(name));

    /// actionsOf is [e]'s panel, its Actions open and its file decoded.
    Future<CanvasController> actionsOf(
        WidgetTester tester, ImageElement e) async {
      SharedPreferences.setMockInitialValues({});
      var c = CanvasController(const CanvasDocument().addElement(e));
      addTearDown(c.dispose);
      await tester.runAsync(
          () async => c.images.putForTest(e.assetId, await _colours()));
      c.selectOnly(e.id);
      keepSection("image.actions", true);
      addTearDown(() => keepSection("image.actions", false));
      setTestScreen(tester, const Size(900, 4000));
      await tester
          .pumpWidget(canvasApp(SizedBox(width: 420, child: designSidebar(c))));
      await tester.pump();
      return c;
    }

    /// tilePixels is what the action [id]'s tile shows.
    Future<List<int>> tilePixels(WidgetTester tester, String id) async {
      var paint = find
          .descendant(
              of: find.descendant(
                  of: find.byKey(ValueKey("imageAction-$id")),
                  matching: find.byType(TileSnapshot)),
              matching: find.byType(CustomPaint))
          .first;
      var size = tester.getSize(paint);
      var recorder = ui.PictureRecorder();
      tester.widget<CustomPaint>(paint).painter!.paint(Canvas(recorder), size);
      var picture = recorder.endRecording();
      var image = picture.toImageSync(size.width.ceil(), size.height.ceil());
      picture.dispose();
      var data = await tester.runAsync(() => image.toByteData());
      image.dispose();
      return data!.buffer.asUint8List();
    }

    testWidgets(
        "an action's preview is drawn once, and kept while what it shows is",
        semanticsEnabled: false, (tester) async {
      var c = await actionsOf(tester, _photo("p", "sunset"));
      ImageElement now() => c.document.elementById("p")! as ImageElement;
      expect(
          await _picturesMade(() async {
            await tester.pumpWidget(const SizedBox());
            await tester.pumpWidget(
                canvasApp(SizedBox(width: 420, child: designSidebar(c))));
            await tester.pump();
          }),
          0,
          reason: "the panel built again");
      expect(
          await _picturesMade(() async {
            c.replaceElement(now().withBase(x: 40));
            await tester.pump();
          }),
          0,
          reason: "moved, the picture looks the same");
      var coloured = await _picturesMade(() async {
        c.replaceElement(
            now().copyWith(colours: now().colours.copyWith(saturation: 2)));
        await tester.pump();
      });
      expect(coloured, greaterThan(0), reason: "its colours are in each");
      // A control dragged: the previews wait for the drag to end.
      expect(
          await _picturesMade(() async {
            c.beginInteraction();
            for (var s in [1.6, 1.2, 0.8]) {
              c.replaceElement(
                  now()
                      .copyWith(colours: now().colours.copyWith(saturation: s)),
                  transient: true);
              await tester.pump();
            }
          }),
          0,
          reason: "none drawn during the drag");
      var ended = await _picturesMade(() async {
        c.endInteraction();
        await tester.pump();
        await tester.pump();
      });
      expect(ended, inInclusiveRange(1, coloured),
          reason: "each drawn once as it ends");
    });

    // A preview drawn while the shaders an adjustment is drawn with are on
    // their way shows the picture without it: it is drawn again once they
    // come, not kept as if it were finished.
    testWidgets(
        "an action's preview drawn before the shaders came is drawn again "
        "with them",
        semanticsEnabled: false, (tester) async {
      for (var s in pictureShaders) {
        s.forgetForTest();
      }
      var c = await actionsOf(tester, _photo("p", "sunset"));
      const id = "${builtInLookPrefix}two-tone";
      var before = await tilePixels(tester, id);
      await tester.runAsync(() async {
        for (var s in pictureShaders) {
          await s.load();
        }
      });
      // Moved, it is built again showing what it showed.
      c.replaceElement(
          (c.document.elementById("p")! as ImageElement).withBase(x: 40));
      await tester.pump();
      var after = await tilePixels(tester, id);
      expect(after, isNot(equals(before)), reason: "now in two tones");
      await tester.pumpWidget(const SizedBox());
      await tester
          .pumpWidget(canvasApp(SizedBox(width: 420, child: designSidebar(c))));
      await tester.pump();
      expect(await tilePixels(tester, id), equals(after),
          reason: "and so it stays");
    });

    testWidgets("a .cube file comes in as an action of one step",
        semanticsEnabled: false, (tester) async {
      var file = File("${root.path}/Teal.cube");
      var text = StringBuffer("LUT_3D_SIZE 2\n");
      for (var i = 0; i < 8; i++) {
        text.writeln("${i % 2 * 0.5} ${i ~/ 2 % 2} ${i ~/ 4}");
      }
      file.writeAsStringSync(text.toString());
      await pumpPanel(tester, _photo("p", "photo"));
      await idle(tester);
      var context = tester.element(find.byType(CanvasSidebar));
      unawaited(importImageActionFile(context, file.path));
      await idle(tester);
      expect(find.textContaining("1 step: Teal"), findsOneWidget);
      await tapKey(tester, "imageActionImportConfirm");
      await pumpUntil(tester, () => SavedPresetStore.looks.presets.isNotEmpty);
      var kept = SavedPresetStore.looks.presets.single;
      expect(kept.name, "Teal");
      var done = withLookApplied(_photo("o", "x"), kept.action);
      var table = done.stack.last.adjust;
      expect(table.kind, AdjustKind.colourTable);
      expect(table.cube!.n, 2);
      expect(tester.takeException(), isNull);
    });

    testWidgets("an action file is shown, then kept", semanticsEnabled: false,
        (tester) async {
      var file = File("${root.path}/glow$imageActionExtension");
      file.writeAsBytesSync(packImageAction("Glow", LookAction.of(_glow())));
      await pumpPanel(tester, _photo("p", "photo"));
      await idle(tester);
      var context = tester.element(find.byType(CanvasSidebar));
      unawaited(importImageActionFile(context, file.path));
      await idle(tester);
      expect(find.textContaining("Copy of the picture"), findsOneWidget);
      await tapKey(tester, "imageActionImportConfirm");
      await pumpUntil(tester, () => SavedPresetStore.looks.presets.isNotEmpty);
      expect(SavedPresetStore.looks.presets.single.name, "Glow");
      expect(tester.takeException(), isNull);
    });
  });

  test("a fill keeps its colour through a file", () {
    var e = _photo("f", "x", [
      ImageLayer.solid(const PaintSpec(ui.Color(0xFF123456))),
      ImageLayer.base,
    ]);
    var (action, _) =
        readImageAction(packImageAction("Fill", LookAction.of(e)));
    var done = withLookApplied(_photo("o", "y"), action!.action);
    expect(done.stack.first.fill.color, const ui.Color(0xFF123456));
  });
}
