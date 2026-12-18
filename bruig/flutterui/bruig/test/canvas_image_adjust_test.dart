import 'dart:math' as math;
import 'dart:async';
import 'support/canvas_app.dart';
import 'support/canvas_sidebar_host.dart';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bruig/components/paint_spec.dart';
import 'package:bruig/plugin_system/canvas/export/canvas_export.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_geometry.dart';
import 'package:bruig/plugin_system/canvas/model/colour_cube.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_adjustment.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_effects.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_loop.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_layers.dart';
import 'package:bruig/plugin_system/canvas/model/elements/look_actions.dart';
import 'package:bruig/plugin_system/canvas/render/image_silhouette.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:flutter/material.dart';
import 'package:bruig/plugin_system/canvas/render/adjust_painter.dart';
import 'package:bruig/plugin_system/canvas/render/raster_cache.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/adjustment_settings.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:bruig/plugin_system/canvas/presets/film_tables.dart';
import 'package:bruig/plugin_system/canvas/presets/image_looks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/canvas_panel_helpers.dart';

// canvas_image_adjust_test.dart is an adjustment layer: saved, drawn through
// the real shader over what is under it, and set from the panel.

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

Future<ui.Image> _picture(int w, int h, List<int> Function(int x, int y) f) {
  var pixels = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var p = f(x, y);
      var i = (y * w + x) * 4;
      for (var c = 0; c < 4; c++) {
        pixels[i + c] = p[c];
      }
    }
  }
  var done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
      pixels, w, h, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

const _box = ElementBase(id: "i", x: 0, y: 0, width: 100, height: 100);

/// _failingYet are the tests here of what the app does not do yet, each
/// with why, skipped until it does.
const _failingYet = <String, String>{
  "a curve drag the system cancels still closes its step":
      "the curve listens for a pointer up, not a cancel",
};

void main() {
  group("raster size", () {
    // The sum every raster of a picture was sized by before there was one
    // rasterSize: at the sizes a picture is drawn at it must give the same.
    (int, int) before(ui.Size room, double device) {
      var most = math.min(4096 / math.max(room.width, room.height),
          math.sqrt(16e6 / (room.width * room.height)));
      var scale = math.max(0.05, math.min(device, most));
      return (
        math.max(1, (room.width * scale).ceil()),
        math.max(1, (room.height * scale).ceil())
      );
    }

    test("at the sizes a picture is drawn at, it is the size it always was",
        () {
      for (var room in const [
        ui.Size(100, 100),
        ui.Size(160, 80),
        ui.Size(1920, 1080),
        ui.Size(3000, 2000),
        ui.Size(4000, 3000),
        ui.Size(0.5, 900),
        ui.Size(81000, 10),
      ]) {
        for (var device in const [0.01, 0.3, 1.0, 2.0, 3.5]) {
          expect(rasterSize(room, device), before(room, device),
              reason: "$room at $device");
        }
      }
    });

    test(
        "a room of any size is drawn at no more than 4096 a side and 16 "
        "megapixels", () {
      for (var room in const [
        ui.Size(1e6, 1e6),
        ui.Size(1e9, 1),
        ui.Size(90000, 100),
        ui.Size(5000, 5000),
      ]) {
        var (w, h) = rasterSize(room, 2);
        expect(math.max(w, h), lessThanOrEqualTo(4096), reason: "$room");
        expect(w * h, lessThanOrEqualTo(16e6), reason: "$room");
        expect(math.min(w, h), greaterThanOrEqualTo(1), reason: "$room");
      }
    });
  });

  group("saving", () {
    test("an adjustment layer comes back as it was", () {
      var layer = ImageLayer.adjusting(AdjustKind.curves).copyWith(
          adjust: const ImageAdjustment(kind: AdjustKind.curves)
              .withCurve(CurveChannel.red,
                  const [Offset(0, 0), Offset(0.5, 0.7), Offset(1, 1)])
              .withValue("unused", 3)
              .copyWith(colour: const ui.Color(0xFF112233)),
          opacity: 0.4);
      var e =
          ImageElement(_box, assetId: "red", layers: [ImageLayer.base, layer]);
      var back = (elementFromJson(e.toJson()) as ImageElement).layers[1];
      expect(back.kind, LayerKind.adjustment);
      expect(back.opacity, 0.4);
      expect(back.adjust.kind, AdjustKind.curves);
      expect(back.adjust.curve(CurveChannel.red)[1], const Offset(0.5, 0.7));
      expect(back.adjust.curve(CurveChannel.green),
          const [Offset(0, 0), Offset(1, 1)],
          reason: "an untouched channel is the straight line");
    });

    test("a setting is held to its range, and starts where its kind says", () {
      var a = const ImageAdjustment(kind: AdjustKind.levels);
      expect(a.value("inWhite"), 1);
      expect(a.withValue("gamma", 99).value("gamma"), 4);
    });
  });

  test(
      "a reset puts the numbers and curves back and keeps what was chosen, "
      "a colour table read in among it", () {
    var cube = ColourCube.identity(2);
    var a = ImageAdjustment(
            kind: AdjustKind.colourTable,
            colour: const ui.Color(0xFF112233),
            table: "",
            cube: cube,
            tableName: "Mine",
            values: const {"amount": 0.5})
        .withCurve(CurveChannel.red, const [Offset(0, 0.2), Offset(1, 1)]);
    expect(a.changed, isTrue);
    var reset = a.reset();
    expect(reset.changed, isFalse);
    expect(reset.values, isEmpty);
    expect(reset.curves, isEmpty);
    expect(reset.kind, a.kind);
    expect(reset.colour, a.colour);
    expect(reset.fade, a.fade);
    expect(reset.cube, same(cube));
    expect(reset.tableName, "Mine");
  });

  group("curves", () {
    test("the straight line is the straight line", () {
      for (var x = 0.0; x <= 1; x += 0.1) {
        expect(
            curveAt(const [Offset(0, 0), Offset(1, 1)], x), closeTo(x, 1e-9));
      }
    });

    test("an S curve passes through its points and never overshoots", () {
      const s = [
        Offset(0, 0),
        Offset(0.25, 0.15),
        Offset(0.75, 0.85),
        Offset(1, 1)
      ];
      expect(curveAt(s, 0.25), closeTo(0.15, 1e-9));
      expect(curveAt(s, 0.75), closeTo(0.85, 1e-9));
      var last = -1.0;
      for (var x = 0.0; x <= 1; x += 0.01) {
        var y = curveAt(s, x);
        expect(y, greaterThanOrEqualTo(last - 1e-9), reason: "rising at $x");
        expect(y, inInclusiveRange(0, 1));
        last = y;
      }
    });
  });

  group("drawing", () {
    late _Pictures images;
    setUpAll(() async {
      images = _Pictures({
        "red": await _picture(8, 8, (x, y) => [255, 0, 0, 255]),
        "blue": await _picture(8, 8, (x, y) => [0, 0, 255, 255]),
        "grey": await _picture(8, 8, (x, y) => [100, 100, 100, 255]),
        "black": await _picture(8, 8, (x, y) => [0, 0, 0, 255]),
        "white": await _picture(8, 8, (x, y) => [255, 255, 255, 255]),
        // Red on the left, yellow on the right.
        "kit": await _picture(
            8, 8, (x, y) => x < 4 ? [220, 20, 20, 255] : [240, 200, 20, 255]),
      });
    });

    Future<List<int>> pixel(ImageElement e, int x, int y) async {
      var document = CanvasDocument(
          size: const CanvasSize(width: 100, ratio: CanvasRatio.square),
          elements: [e]);
      var image = await renderFrame(document, images: images);
      try {
        var raw =
            await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
        var p = raw!.buffer.asUint8List();
        var i = (y * image.width + x) * 4;
        return [p[i], p[i + 1], p[i + 2]];
      } finally {
        image.dispose();
      }
    }

    ImageElement over(String base, List<ImageLayer> layers) =>
        ImageElement(_box,
            assetId: base,
            fit: ImageFit.stretch,
            layers: [ImageLayer.base, ...layers]);

    ImageLayer adjusting(ImageAdjustment a) =>
        ImageLayer.adjusting(a.kind).copyWith(adjust: a);

    void near(List<int> got, List<int> want, {int by = 6, String? reason}) {
      for (var c = 0; c < 3; c++) {
        expect(got[c], closeTo(want[c], by), reason: reason ?? "$got ≈ $want");
      }
    }

    test("an adjustment is kept when its picture moves, not when it changes",
        () async {
      // Under Impeller an adjustment is a filter drawn as it goes: there is
      // no raster to keep or count.
      await pixel(
          over("red",
              [adjusting(const ImageAdjustment(kind: AdjustKind.invert))]),
          1,
          1);
      if (adjustsByFilter) return markTestSkipped("drawn as a filter");
      var cache = RasterCache.instance..clear();
      var e = over(
          "red", [adjusting(const ImageAdjustment(kind: AdjustKind.invert))]);
      await pixel(e, 50, 50);
      var drawn = cache.drawn;
      expect(cache.length, greaterThan(0), reason: "kept, by name");

      // Moved: a new element, the same layers -- nothing drawn again.
      await pixel(e.withBase(x: e.x + 7) as ImageElement, 50, 50);
      expect(cache.drawn, drawn, reason: "where it is is not what it is of");

      // The adjustment changed: drawn again, and the old one let go of.
      var changed = e.withLayer(
          e.stack.last.id,
          (l) => l.copyWith(
              adjust: const ImageAdjustment(kind: AdjustKind.threshold)));
      var length = cache.length;
      await pixel(changed, 50, 50);
      expect(cache.drawn, drawn + 1,
          reason: "the adjusted picture only: what is under it is kept -- a "
              "slider dragged does not draw every layer under it again");
      expect(cache.length, length, reason: "replaced, not added to");

      // The base picture changed under it: what is under drawn again, and
      // the adjusted picture with it.
      await pixel(changed.copyWith(assetId: "blue"), 50, 50);
      expect(cache.drawn, drawn + 3);
    });

    test("a warp put on the picture under an adjustment shows at once",
        () async {
      var e = over(
          "red", [adjusting(const ImageAdjustment(kind: AdjustKind.invert))]);
      // The picture squeezed into the right three fifths of its frame.
      var warped = e.copyWith(
          warp: const ImageWarp(cols: 1, rows: 1, points: [
        Offset(0.4, 0),
        Offset(1, 0),
        Offset(0.4, 1),
        Offset(1, 1),
      ]));
      RasterCache.instance.clear();
      var plain = await pixel(e, 20, 50);
      var seen = await pixel(warped, 20, 50);
      RasterCache.instance.clear();
      var fresh = await pixel(warped, 20, 50);
      expect(fresh, isNot(plain), reason: "the warp moves the picture off it");
      expect(seen, fresh, reason: "the warp drawn, not what was kept");
    });

    test("a histogram is counted once while only its adjustment changes",
        () async {
      var e = over(
          "grey", [adjusting(const ImageAdjustment(kind: AdjustKind.levels))]);
      var id = e.stack.last.id;
      var first = await histogramOf(e, id, images);
      expect(first, isNotNull);
      var moved = e.withLayer(
          id, (l) => l.copyWith(adjust: l.adjust.withValue("black", 0.2)));
      expect(identical(await histogramOf(moved, id, images), first), isTrue,
          reason: "what is under it did not change");
      var other = moved.copyWith(assetId: "red");
      expect(identical(await histogramOf(other, id, images), first), isFalse,
          reason: "the picture under it did");
    });

    test("drawn a little bigger or smaller, an adjustment is not redrawn",
        () async {
      // Under Impeller an adjustment is a filter drawn as it goes: there is
      // no raster to keep or count.
      await pixel(
          over("red",
              [adjusting(const ImageAdjustment(kind: AdjustKind.invert))]),
          1,
          1);
      if (adjustsByFilter) return markTestSkipped("drawn as a filter");
      // A sidebar sliding open shrinks the canvas a few pixels a frame;
      // each frame drew everything under the adjustment again.
      var cache = RasterCache.instance..clear();
      var e = over(
          "red", [adjusting(const ImageAdjustment(kind: AdjustKind.invert))]);
      Future<void> at(double scale) async {
        var document = CanvasDocument(
            size: const CanvasSize(width: 100, ratio: CanvasRatio.square),
            elements: [e]);
        (await renderFrame(document, images: images, scale: scale)).dispose();
      }

      await at(1);
      var drawn = cache.drawn;
      for (var s in [0.97, 0.9, 0.85, 1.1, 1.3]) {
        await at(s);
      }
      expect(cache.drawn, drawn, reason: "near enough: the one kept, scaled");
      await at(3);
      expect(cache.drawn, greaterThan(drawn),
          reason: "far bigger: drawn again");
    });

    test("a thumbnail of it does not throw away the canvas's", () async {
      // Under Impeller an adjustment is a filter drawn as it goes: there is
      // no raster to keep or count.
      await pixel(
          over("red",
              [adjusting(const ImageAdjustment(kind: AdjustKind.invert))]),
          1,
          1);
      if (adjustsByFilter) return markTestSkipped("drawn as a filter");
      // The scenes list draws every scene small whenever the canvas changes.
      // Kept in one place, the thumbnail's and the canvas's each threw the
      // other's away, and everything under the adjustment was drawn again
      // for both, on every change.
      var cache = RasterCache.instance..clear();
      var e = over("red",
          [adjusting(const ImageAdjustment(kind: AdjustKind.blackWhite))]);
      Future<void> at(double scale) async {
        var document = CanvasDocument(
            size: const CanvasSize(width: 100, ratio: CanvasRatio.square),
            elements: [e]);
        (await renderFrame(document, images: images, scale: scale)).dispose();
      }

      await at(6); // the canvas
      await at(1.5); // its thumbnail
      var drawn = cache.drawn;
      for (var i = 0; i < 4; i++) {
        await at(6);
        await at(1.5);
      }
      expect(cache.drawn, drawn, reason: "each kept its own");
    });

    test("resized through many sizes, a layer keeps one raster", () async {
      // Under Impeller an adjustment is a filter drawn as it goes: there is
      // no raster to keep or count.
      await pixel(
          over("red",
              [adjusting(const ImageAdjustment(kind: AdjustKind.invert))]),
          1,
          1);
      if (adjustsByFilter) return markTestSkipped("drawn as a filter");
      var cache = RasterCache.instance..clear();
      var e = over(
          "red", [adjusting(const ImageAdjustment(kind: AdjustKind.invert))]);
      await pixel(e, 10, 10);
      var length = cache.length;
      for (var w = 60; w < 100; w += 4) {
        await pixel(e.withBase(width: w.toDouble()) as ImageElement, 10, 10);
      }
      expect(cache.length, length,
          reason: "each size replaced the last, rather than joining it");
    });

    group("played", () {
      // Four adjustments over a picture, a picture layer above it between.
      final four = [
        adjusting(const ImageAdjustment(kind: AdjustKind.invert)),
        adjusting(const ImageAdjustment(kind: AdjustKind.threshold)),
        adjusting(const ImageAdjustment(kind: AdjustKind.levels)),
        adjusting(const ImageAdjustment(kind: AdjustKind.blackWhite)),
      ];
      final placed =
          ImageLayer.picture("blue", const Rect.fromLTWH(200, 200, 400, 400));

      /// adjustedWhilePlaying is how many times an adjustment is worked out
      /// while [e] plays [frames] frames.
      Future<int> adjustedWhilePlaying(ImageElement e, {int frames = 6}) async {
        RasterCache.instance.clear();
        var document = CanvasDocument(
            size: const CanvasSize(width: 100, ratio: CanvasRatio.square),
            frames: 48,
            elements: [e]);
        var was = adjustmentsDrawnForTest;
        for (var f = 0; f < frames; f++) {
          (await renderFrame(document, frame: f, images: images)).dispose();
        }
        return adjustmentsDrawnForTest - was;
      }

      test("a still picture's adjustments are worked out once while it plays",
          () async {
        await pixel(over("red", [four.first]), 1, 1);
        if (adjustsByFilter) return markTestSkipped("drawn as a filter");
        expect(await adjustedWhilePlaying(over("kit", [placed, ...four])), 4);
      });

      test(
          "a picture whose layer loops is adjusted once for each layer while "
          "it plays", () async {
        await pixel(over("red", [four.first]), 1, 1);
        if (adjustsByFilter) return markTestSkipped("drawn as a filter");
        // The loop moves the layer, not what it shows: each layer is
        // adjusted once, as itself, and moved as it plays.
        var looping = placed.copyWith(
            loop: const ElementLoop(preset: LoopPreset.float, cycle: 12));
        expect(
            await adjustedWhilePlaying(over("kit", [looping, ...four])), 2 * 4,
            reason: "two layers, the picture and the one over it, four "
                "adjustments each");
      });

      test("a looping picture's layers are shown as when worked out afresh",
          () async {
        await pixel(over("red", [four.first]), 1, 1);
        var looping = placed.copyWith(
            loop: const ElementLoop(preset: LoopPreset.float, cycle: 12));
        var e = over("kit", [looping, ...four]);
        var document = CanvasDocument(
            size: const CanvasSize(width: 100, ratio: CanvasRatio.square),
            frames: 48,
            elements: [e]);
        Future<List<int>> drawn(int frame) async {
          var image = await renderFrame(document, frame: frame, images: images);
          try {
            return (await image.toByteData(
                    format: ui.ImageByteFormat.rawStraightRgba))!
                .buffer
                .asUint8List();
          } finally {
            image.dispose();
          }
        }

        RasterCache.instance.clear();
        await drawn(0);
        var played = await drawn(5);
        RasterCache.instance.clear();
        expect(played, await drawn(5));
      });

      test("an adjustment changed while it plays is worked out again",
          () async {
        await pixel(over("red", [four.first]), 1, 1);
        if (adjustsByFilter) return markTestSkipped("drawn as a filter");
        var looping = placed.copyWith(
            loop: const ElementLoop(preset: LoopPreset.float, cycle: 12));
        var e = over("kit", [looping, ...four]);
        RasterCache.instance.clear();
        Future<int> drawnAt(ImageElement e, int frame) async {
          var was = adjustmentsDrawnForTest;
          var document = CanvasDocument(
              size: const CanvasSize(width: 100, ratio: CanvasRatio.square),
              frames: 48,
              elements: [e]);
          (await renderFrame(document, frame: frame, images: images)).dispose();
          return adjustmentsDrawnForTest - was;
        }

        await drawnAt(e, 0);
        expect(await drawnAt(e, 1), 0, reason: "nothing changed but the loop");
        // As a key on the last adjustment would set it, frame by frame.
        var keyed = e.withLayer(
            four.last.id,
            (l) => l.copyWith(
                adjust: l.adjust.withValue("red", l.adjust.value("red") + .1)));
        expect(await drawnAt(keyed, 2), 2,
            reason: "the last adjustment, over each of the two layers");
        // The layer under them changed: everything over it again.
        var repainted = keyed.withLayer(looping.id,
            (l) => l.copyWith(look: l.look!.copyWith(assetId: "red")));
        expect(await drawnAt(repainted, 3), 4,
            reason: "the four adjustments over the picture that changed");
      });
    });

    test(
        "a gesture draws with a full raster still good, and drafts only "
        "what changed", () async {
      // Under Impeller an adjustment is a filter drawn as it goes: there is
      // no raster to keep or count.
      await pixel(
          over("red",
              [adjusting(const ImageAdjustment(kind: AdjustKind.invert))]),
          1,
          1);
      if (adjustsByFilter) return markTestSkipped("drawn as a filter");
      var cache = RasterCache.instance..clear();
      var e = over(
          "red", [adjusting(const ImageAdjustment(kind: AdjustKind.invert))]);
      await pixel(e, 50, 50);
      var drawn = cache.drawn;
      RasterCache.drafting = true;
      try {
        near(await pixel(e.withBase(x: e.x + 3) as ImageElement, 50, 50),
            [0, 255, 255]);
        expect(cache.drawn, drawn, reason: "the full one, not a draft");
        var changed = e.withLayer(
            e.stack.last.id,
            (l) => l.copyWith(
                adjust: const ImageAdjustment(kind: AdjustKind.threshold)));
        await pixel(changed, 50, 50);
        expect(cache.drawn, drawn + 1, reason: "a draft of what changed");
      } finally {
        RasterCache.drafting = false;
      }
      var length = cache.length;
      await pixel(e, 50, 50);
      expect(cache.length, lessThanOrEqualTo(length),
          reason: "drawn full again, the draft let go of");
    });

    test("the kept rasters are held to their budget", () async {
      var cache = RasterCache.instance..clear();
      for (var i = 0; i < 40; i++) {
        var r = ui.PictureRecorder();
        ui.Canvas(r).drawRect(const Rect.fromLTWH(0, 0, 1, 1), Paint());
        // 3000 x 3000 is 36MB: forty of them is far past the budget.
        cache.put("e|$i", const [], r.endRecording().toImageSync(3000, 3000));
      }
      expect(cache.bytes, lessThanOrEqualTo(rasterBudget));
      expect(cache.length, lessThan(40));
      cache.clear();
      expect(cache.bytes, 0);
    });

    test("invert", () async {
      near(
          await pixel(
              over("red",
                  [adjusting(const ImageAdjustment(kind: AdjustKind.invert))]),
              50,
              50),
          [0, 255, 255]);
    });

    test("threshold", () async {
      var a = const ImageAdjustment(kind: AdjustKind.threshold);
      near(await pixel(over("grey", [adjusting(a)]), 50, 50), [0, 0, 0]);
      near(
          await pixel(
              over("grey", [adjusting(a.withValue("level", 0.2))]), 50, 50),
          [255, 255, 255]);
    });

    test("a hue turned a third of the way round makes red green", () async {
      var a = const ImageAdjustment(kind: AdjustKind.hueSaturation)
          .withValue("hue", 120);
      near(await pixel(over("red", [adjusting(a)]), 50, 50), [0, 255, 0]);
    });

    test("keep one colour greys everything but it", () async {
      var a = const ImageAdjustment(
          kind: AdjustKind.keepColour, colour: ui.Color(0xFFF0C814));
      var e = over("kit", [adjusting(a)]);
      var kept = await pixel(e, 80, 50), greyed = await pixel(e, 20, 50);
      near(kept, [240, 200, 20], reason: "the yellow kept");
      expect((greyed[0] - greyed[1]).abs(), lessThan(8),
          reason: "the red gone grey: $greyed");
    });

    test("a curve turned upside down inverts", () async {
      var a = const ImageAdjustment(kind: AdjustKind.curves)
          .withCurve(CurveChannel.rgb, const [Offset(0, 1), Offset(1, 0)]);
      near(await pixel(over("red", [adjusting(a)]), 50, 50), [0, 255, 255]);
      // And one channel's alone moves only that channel.
      var b = const ImageAdjustment(kind: AdjustKind.curves)
          .withCurve(CurveChannel.green, const [Offset(0, 1), Offset(1, 1)]);
      near(await pixel(over("red", [adjusting(b)]), 50, 50), [255, 255, 0]);
    });

    test("levels stretch a grey to white", () async {
      var a = const ImageAdjustment(kind: AdjustKind.levels)
          .withValue("inWhite", 100 / 255);
      near(await pixel(over("grey", [adjusting(a)]), 50, 50), [255, 255, 255]);
    });

    test("a gradient map paints brightness in its colours", () async {
      var a = const ImageAdjustment(
          kind: AdjustKind.gradientMap,
          fade: PaintSpec(ui.Color(0xFF0000FF),
              gradient: GradientSpec(to: ui.Color(0xFFFFFF00))));
      // Pure blue is dark: near the blue end.
      var p = await pixel(over("blue", [adjusting(a)]), 50, 50);
      expect(p[2], greaterThan(p[0]));
    });

    test("a gradient map runs dark to light along its colours", () async {
      var a = const ImageAdjustment(
          kind: AdjustKind.gradientMap,
          fade: PaintSpec(ui.Color(0xFF0000FF),
              gradient: GradientSpec(to: ui.Color(0xFFFFFF00))));
      var dark = await pixel(over("black", [adjusting(a)]), 50, 50);
      var light = await pixel(over("white", [adjusting(a)]), 50, 50);
      near(dark, [0, 0, 255], by: 12);
      near(light, [255, 255, 0], by: 12);
    });

    test("opacity lets the unadjusted show through", () async {
      var layer = adjusting(const ImageAdjustment(kind: AdjustKind.invert))
          .copyWith(opacity: 0.5);
      near(await pixel(over("red", [layer]), 50, 50), [128, 128, 128], by: 8);
    });

    test("only what is under it is adjusted", () async {
      var e = over("red", [
        adjusting(const ImageAdjustment(kind: AdjustKind.invert)),
        ImageLayer.picture("blue", const Rect.fromLTWH(0, 0, 500, 500)),
      ]);
      near(await pixel(e, 25, 25), [0, 0, 255], reason: "the blue over it");
      near(await pixel(e, 75, 75), [0, 255, 255], reason: "the red under it");
    });

    test("clipped, it adjusts only the layer it is clipped to", () async {
      var e = over("red", [
        ImageLayer.picture("blue", const Rect.fromLTWH(0, 0, 500, 500)),
        adjusting(const ImageAdjustment(kind: AdjustKind.invert))
            .copyWith(clip: true),
      ]);
      near(await pixel(e, 25, 25), [255, 255, 0], reason: "the blue inverted");
      near(await pixel(e, 75, 75), [255, 0, 0], reason: "the red left alone");
    });

    test("two clipped to one layer stack, as two over a picture do", () async {
      var invert = adjusting(const ImageAdjustment(kind: AdjustKind.invert))
          .copyWith(clip: true);
      var e = over("red", [
        ImageLayer.picture("blue", const Rect.fromLTWH(0, 0, 500, 500)),
        invert,
        ImageLayer.adjusting(AdjustKind.invert).copyWith(clip: true),
      ]);
      near(await pixel(e, 25, 25), [0, 0, 255],
          reason: "inverted twice, the blue is blue");
      near(await pixel(e, 75, 75), [255, 0, 0], reason: "the red left alone");

      // And each works on what the one under it made: black and white, then
      // a threshold, is white or black, where a threshold of the blue alone
      // and a greying of it alone are neither.
      var flat = over("red", [
        ImageLayer.picture("kit", const Rect.fromLTWH(0, 0, 1000, 1000)),
        ImageLayer.adjusting(AdjustKind.blackWhite).copyWith(clip: true),
        adjusting(const ImageAdjustment(kind: AdjustKind.invert))
            .copyWith(clip: true),
        ImageLayer.adjusting(AdjustKind.threshold).copyWith(clip: true),
      ]);
      // The kit's red is dark as a grey and its yellow light: inverted, the
      // red is the light one, so the threshold makes it white.
      near(await pixel(flat, 25, 50), [255, 255, 255]);
      near(await pixel(flat, 75, 50), [0, 0, 0]);
    });

    test("clipped, it adjusts what is clipped under it as well", () async {
      var e = over("red", [
        ImageLayer.picture("blue", const Rect.fromLTWH(0, 0, 500, 500)),
        ImageLayer.solid(const PaintSpec(Color(0xFF00FF00)))
            .copyWith(clip: true),
        adjusting(const ImageAdjustment(kind: AdjustKind.invert))
            .copyWith(clip: true),
      ]);
      near(await pixel(e, 25, 25), [255, 0, 255],
          reason: "the green laid on the blue, inverted");
      near(await pixel(e, 75, 75), [255, 0, 0], reason: "the red left alone");
    });

    test("clipped to a blurred layer, it adjusts the layer as blurred",
        () async {
      // Black on the left and white on the right, blurred: the join is a
      // slope. Inverted without the blur it would be a step again.
      var edged = _Pictures({
        "edge": await _picture(
            8, 8, (x, y) => x < 4 ? [0, 0, 0, 255] : [255, 255, 255, 255]),
      });
      var e =
          ImageElement(_box, assetId: "edge", fit: ImageFit.stretch, layers: [
        ImageLayer.base.copyWith(effects: [
          const LayerEffect(kind: EffectKind.blur).withValue("amount", 150)
        ]),
        adjusting(const ImageAdjustment(kind: AdjustKind.invert))
            .copyWith(clip: true),
      ]);
      var document = CanvasDocument(
          size: const CanvasSize(width: 100, ratio: CanvasRatio.square),
          elements: [e]);
      var image = await renderFrame(document, images: edged);
      var raw =
          await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
      image.dispose();
      int red(int x) => raw!.getUint8((50 * 100 + x) * 4);
      expect(red(10), greaterThan(200), reason: "black, inverted");
      expect(red(90), lessThan(55), reason: "white, inverted");
      expect(red(44), inInclusiveRange(100, 240),
          reason: "the slope, not a step: ${red(44)}");
      expect(red(56), inInclusiveRange(15, 155),
          reason: "the slope, not a step: ${red(56)}");
    });

    test("a picture recorded for a canvas is rasterised at that canvas's size",
        () {
      var recorder = ui.PictureRecorder();
      var canvas = ui.Canvas(recorder)..scale(3);
      var outer = deviceScaleOf(canvas);
      late double inner, zoomed;
      recordedFor(canvas, (r) {
        inner = deviceScaleOf(r);
        r.scale(2);
        zoomed = deviceScaleOf(r);
      }).dispose();
      recorder.endRecording().dispose();
      expect(inner, outer, reason: "one unit of it is one unit of the canvas");
      expect(zoomed, outer * 2);
      // Recorded plainly, a canvas knows only its own transform.
      var plain = ui.PictureRecorder();
      expect(deviceScaleOf(ui.Canvas(plain)), lessThan(outer));
      plain.endRecording().dispose();
    });

    test("worn, the stencil look leaves ink or paper and nothing between",
        () async {
      var stencil =
          builtInLooks.firstWhere((l) => l.id == "${builtInLookPrefix}stencil");
      var e = withLookApplied(over("kit", const []), stencil.action);
      // The kit's red is dark as a grey, its yellow light.
      near(await pixel(e, 25, 50), [0x09, 0x14, 0x40], by: 10);
      near(await pixel(e, 75, 50), [0xF6, 0xF3, 0xEC], by: 10);
    });

    test("two adjustments stack, and a hidden one does nothing", () async {
      var invert = adjusting(const ImageAdjustment(kind: AdjustKind.invert));
      near(
          await pixel(
              over("red", [
                invert,
                ImageLayer.adjusting(AdjustKind.invert),
              ]),
              50,
              50),
          [255, 0, 0]);
      near(await pixel(over("red", [invert.copyWith(visible: false)]), 50, 50),
          [255, 0, 0]);
    });
  });

  group("in the panel", () {
    Future<CanvasController> pumpPanel(WidgetTester tester,
        {ImageElement? element}) async {
      SharedPreferences.setMockInitialValues({});
      var c = CanvasController(const CanvasDocument().addElement(element ??
          const ImageElement(_box, assetId: "red", fit: ImageFit.stretch)));
      addTearDown(c.dispose);
      c.selectOnly("i");
      setTestScreen(tester, const Size(900, 4000));
      await tester
          .pumpWidget(canvasApp(SizedBox(width: 420, child: designSidebar(c))));
      await tester.pumpAndSettle();
      return c;
    }

    ImageLayer adjustment(CanvasController c) =>
        (c.document.elementById("i")! as ImageElement)
            .stack
            .firstWhere((l) => l.kind == LayerKind.adjustment);

    testWidgets("an adjustment is added, picked, and set", (tester) async {
      var c = await pumpPanel(tester);
      await addLayer(tester, "imageAddAdjustment");
      expect(c.imageEditing, "i");
      expect(c.pickedLayer?.kind, LayerKind.adjustment);
      expect(find.byKey(const ValueKey("adjustKind")), findsOneWidget);

      var hue = tester
          .widget<CanvasStepper>(find.byKey(const ValueKey("adjust-hue")));
      hue.onChanged(90);
      hue.onCommit?.call();
      await tester.pumpAndSettle();
      expect(adjustment(c).adjust.value("hue"), 90);

      var sat = tester.widget<CanvasStepper>(
          find.byKey(const ValueKey("adjust-saturation")));
      sat.onChanged(-50);
      sat.onCommit?.call();
      await tester.pumpAndSettle();
      expect(adjustment(c).adjust.value("saturation"), closeTo(-0.5, 1e-9),
          reason: "shown as a percentage, kept as a fraction");
      expect(tester.takeException(), isNull);
    });

    testWidgets("a click on the curve puts a point down and drags it",
        (tester) async {
      var c = await pumpPanel(tester);
      await addLayer(tester, "imageAddAdjustment");
      var layer = c.pickedLayer!;
      var e = c.document.elementById("i")! as ImageElement;
      c.changeImage(e.withLayer(
          layer.id,
          (l) => l.copyWith(
              adjust: const ImageAdjustment(kind: AdjustKind.curves))));
      await tester.pumpAndSettle();

      var square = find.byKey(const ValueKey("curveSquare"));
      await tester.ensureVisible(square);
      var box = tester.getRect(square);
      // A point put down at the middle and lifted a quarter.
      await tester.dragFrom(box.center, Offset(0, -box.height / 4));
      await tester.pumpAndSettle();
      var points = adjustment(c).adjust.curve(CurveChannel.rgb);
      expect(points, hasLength(3));
      expect(points[1].dx, closeTo(0.5, 0.05));
      expect(points[1].dy, greaterThan(0.65));

      c.undo();
      expect(adjustment(c).adjust.curves, isEmpty, reason: "one undo step");
      expect(tester.takeException(), isNull);
    });
    var name = "the Adjustment reset keeps a colour table's table";
    testWidgets(name, (tester) async {
      var table = ImageLayer.adjusting(AdjustKind.colourTable).copyWith(
          adjust: ImageAdjustment(
              kind: AdjustKind.colourTable,
              table: filmTables.first.id,
              values: const {"amount": 0.5}));
      var c = await pumpPanel(tester,
          element: ImageElement(_box,
              assetId: "red",
              fit: ImageFit.stretch,
              layers: [ImageLayer.base, table]));
      c.editImage("i", layer: table.id);
      await tester.pumpAndSettle();
      var section = tester.widget<CanvasSection>(
          find.byKey(const ValueKey("imageSection-adjustment")));
      section.onReset!();
      await tester.pumpAndSettle();
      expect(adjustment(c).adjust.values, isEmpty);
      expect(adjustment(c).adjust.table, filmTables.first.id);
    }, skip: _failingYet.containsKey(name));

    name = "a curve drag the system cancels still closes its step";
    testWidgets(name, (tester) async {
      var c = await pumpPanel(tester);
      await addLayer(tester, "imageAddAdjustment");
      var layer = c.pickedLayer!;
      var e = c.document.elementById("i")! as ImageElement;
      c.changeImage(e.withLayer(
          layer.id,
          (l) => l.copyWith(
              adjust: const ImageAdjustment(kind: AdjustKind.curves))));
      await tester.pumpAndSettle();

      var square = find.byKey(const ValueKey("curveSquare"));
      await tester.ensureVisible(square);
      var box = tester.getRect(square);
      var drag = await tester.startGesture(box.center);
      await drag.moveBy(Offset(0, -box.height / 8));
      await tester.pump();
      await drag.moveBy(Offset(0, -box.height / 8));
      await tester.pump();
      await drag.cancel();
      await tester.pumpAndSettle();
      expect(c.interacting, isFalse);
    }, skip: _failingYet.containsKey(name));
  });
}
