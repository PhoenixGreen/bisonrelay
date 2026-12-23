import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/export/canvas_export.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_geometry.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_scene.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/background_element.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_spec.dart';
import 'package:bruig/plugin_system/canvas/presets/builtin_presets.dart';
import 'package:bruig/plugin_system/canvas/render/procedural/generators.dart'
    show proceduralPaints;
import 'package:bruig/plugin_system/canvas/render/procedural_cache.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_background_cache_test.dart is why a canvas with a generated
// background is not slow to touch.
//
// The editor repaints for everything -- a pointer moving over the stage, a
// dropdown opening, a settings panel rebuilding -- and a generated background
// is the most expensive thing on a canvas by a wide margin. Every one of those
// repaints was generating it again to produce exactly the pixels it produced
// last time. Measured on the Banner preset, which is the one somebody
// reported: the best part of a second a frame.
//
// An export draws the background once for a whole run of frames, too, not
// once a frame: an export of a thirty-second animation would otherwise make
// the same still picture seven hundred and fifty times. What has to stay
// true is that the picture is the same one: an export that is fast and wrong
// is worse than a slow one.

CanvasDocument _document({
  ProceduralStyle style = ProceduralStyle.metal,
  bool animated = false,
  int frames = 6,
}) =>
    CanvasDocument(
      size: const CanvasSize(width: 200, ratio: CanvasRatio.square),
      frames: frames,
      background: CanvasBackground(
          spec: ProceduralSpec(
        style: style,
        animated: animated,
        background: const Color(0xFF101820),
        foreground: const Color(0xFFDDE6F0),
      )),
    );

Future<List<int>> _pixels(ui.Image image) async {
  var bytes = (await image.toByteData())!;
  return [for (var i = 0; i < bytes.lengthInBytes; i += 4) bytes.getUint32(i)];
}

/// _zoomed is [document] painted four times over, from [backgrounds] where
/// given: the page zoomed in, as the stage draws it.
Future<List<int>> _zoomed(CanvasDocument document,
    {ProceduralCache? backgrounds}) async {
  var side = document.size.width * 4;
  var recorder = ui.PictureRecorder();
  var canvas = ui.Canvas(recorder)..scale(4);
  paintCanvasDocument(canvas, document, backgrounds: backgrounds);
  var picture = recorder.endRecording();
  var image = await picture.toImage(side.round(), side.round());
  picture.dispose();
  var out = await _pixels(image);
  image.dispose();
  return out;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// settle turns the real event loop, because the raster happens on it while
  /// a widget test runs in a fake one.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)));
    }
  }

  group("the background is generated once", () {
    testWidgets("and drawn from a picture after that", semanticsEnabled: false,
        (tester) async {
      var cache = ProceduralCache();
      addTearDown(cache.dispose);
      var banner = bannerCanvas();
      var size = banner.size.size;

      // Nothing yet: the first frame draws it the slow way, which is the
      // right way round -- a frame that is late is worse than a frame that
      // cost what it used to cost.
      expect(cache.imageFor(banner.background.spec, size), isNull);

      await settle(tester);
      var ready = cache.imageFor(banner.background.spec, size);
      expect(ready, isNotNull, reason: "the raster should have finished");
      expect(ready!.width, size.width.round());
      expect(ready.height, size.height.round());

      // And it is the same picture, not a new one each time.
      expect(identical(cache.imageFor(banner.background.spec, size), ready),
          isTrue);
    });

    testWidgets("a different design is a different picture",
        semanticsEnabled: false, (tester) async {
      var cache = ProceduralCache();
      addTearDown(cache.dispose);
      var spec = bannerCanvas().background.spec;
      const size = Size(400, 225);

      cache.imageFor(spec, size);
      await settle(tester);
      var first = cache.imageFor(spec, size);
      expect(first, isNotNull);

      // Changed, so what is held is a picture of a design nobody is looking
      // at any more -- but it is still handed back until the new one has been
      // made. That is what keeps a canvas moving while somebody drags a
      // slider: the alternative is the caller generating the new design
      // itself on every frame of the drag, and the dearest generator in the
      // list shades a point per pixel.
      var edited = spec.copyWith(seed: spec.seed + 1);
      expect(cache.imageFor(edited, size), same(first),
          reason: "a raster behind, which is not something anybody can see");

      await settle(tester);
      var next = cache.imageFor(edited, size);
      expect(next, isNotNull);
      expect(next, isNot(same(first)), reason: "and then it is the new one");

      // And the one before it is still held. A few are kept rather than one,
      // because there is no longer a single canvas open at a time: facing
      // pages draw two side by side, and a transition draws the scene leaving
      // and the scene arriving together for its whole length. Going back to a
      // design that is still in the cache costs nothing.
      expect(cache.imageFor(spec, size), same(first),
          reason: "the design before it was kept, not thrown away");
    });

    testWidgets("but only a few, oldest out first", semanticsEnabled: false,
        (tester) async {
      // Six: a page turn has four leaves on screen, and the next spread's two
      // are made ahead of it. Through three, one leaf of a turn was thrown
      // out every frame and its paper flickered. These are megabytes each,
      // so there is no sense keeping designs nobody is looking at.
      var cache = ProceduralCache();
      addTearDown(cache.dispose);
      var spec = bannerCanvas().background.spec;
      const size = Size(400, 225);

      var specs = [for (var i = 0; i < 7; i++) spec.copyWith(seed: 100 + i)];
      for (var one in specs) {
        cache.imageFor(one, size);
        await settle(tester);
      }

      // The last six are held and answer at once.
      var held = [for (var one in specs.skip(1)) cache.imageFor(one, size)];
      expect(held.every((i) => i != null), isTrue);
      expect(held.toSet().length, 6, reason: "six different pictures");

      // The first is gone. Asking for it hands back the newest picture as a
      // stand-in of the right size -- which is how a cache miss looks from
      // outside -- and the real one arrives a raster later.
      expect(cache.imageFor(specs.first, size), same(held.last));
      await settle(tester);
      var again = cache.imageFor(specs.first, size);
      expect(again, isNot(same(held.last)));
      expect(again, isNotNull);
    });

    testWidgets("and so is a different size", semanticsEnabled: false,
        (tester) async {
      var cache = ProceduralCache();
      addTearDown(cache.dispose);
      var spec = bannerCanvas().background.spec;

      cache.imageFor(spec, const Size(400, 225));
      await settle(tester);
      expect(cache.imageFor(spec, const Size(400, 225)), isNotNull);
      expect(cache.imageFor(spec, const Size(800, 450)), isNull);
    });

    testWidgets("a background that moves is not kept at all",
        semanticsEnabled: false, (tester) async {
      // It is a different picture every frame, so caching it would be a
      // raster per frame *and* the drawing -- worse than drawing it.
      var cache = ProceduralCache();
      addTearDown(cache.dispose);
      var moving =
          bannerCanvas().background.spec.copyWith(animated: true, speed: 1);

      expect(cache.imageFor(moving, const Size(400, 225)), isNull);
      await settle(tester);
      expect(cache.imageFor(moving, const Size(400, 225)), isNull);
    });
  });

  group("what the renderer does with it", () {
    /// lit is how many pixels are not the flat background colour, which is a
    /// rough measure of "the background got drawn".
    Future<int> lit(CanvasDocument document, {ProceduralCache? cache}) async {
      var size = document.size.size;
      var recorder = ui.PictureRecorder();
      paintCanvasDocument(ui.Canvas(recorder), document.copyWith(elements: []),
          backgrounds: cache);
      var picture = recorder.endRecording();
      var image =
          await picture.toImage(size.width.round(), size.height.round());
      var bytes = (await image.toByteData())!;
      var flat = 0;
      for (var i = 0; i < bytes.lengthInBytes; i += 4) {
        if (bytes.getUint32(i) == 0x060A10FF) flat++;
      }
      var total = bytes.lengthInBytes ~/ 4;
      image.dispose();
      picture.dispose();
      return total - flat;
    }

    testWidgets("the cached picture is the same picture",
        semanticsEnabled: false, (tester) async {
      // Which is the whole claim: it is faster and it is not different.
      var banner = bannerCanvas();
      var cache = ProceduralCache();
      addTearDown(cache.dispose);

      late int direct;
      late int cached;
      await tester.runAsync(() async {
        direct = await lit(banner);
        // Warm it, then draw again from the picture.
        await lit(banner, cache: cache);
      });
      await settle(tester);
      await tester.runAsync(() async {
        cached = await lit(banner, cache: cache);
      });

      expect(direct, greaterThan(1000),
          reason: "the generator should draw something");
      expect(cached, closeTo(direct, direct * 0.02));
    });
  });

  group("the generated background itself", () {
    testWidgets("flowWaves still draws its ribbons", semanticsEnabled: false,
        (tester) async {
      // It was made cheaper by blurring each band once rather than each
      // strand -- a hundred and forty blurs became eight -- and what has to
      // survive that is the picture.
      var banner = bannerCanvas().copyWith(elements: const []);
      late int drawn;
      await tester.runAsync(() async {
        var size = banner.size.size;
        var recorder = ui.PictureRecorder();
        paintCanvasDocument(ui.Canvas(recorder), banner);
        var picture = recorder.endRecording();
        var image =
            await picture.toImage(size.width.round(), size.height.round());
        var bytes = (await image.toByteData())!;
        var count = 0;
        for (var i = 0; i < bytes.lengthInBytes; i += 4) {
          if (bytes.getUint32(i) != 0x060A10FF) count++;
        }
        image.dispose();
        picture.dispose();
        drawn = count;
      });

      var pixels = banner.size.width * banner.size.height;
      // Ribbons over a dark field: a good part of the frame is lit, and a
      // good part is not. Blank or saturated both mean the generator broke.
      expect(drawn / pixels, greaterThan(0.05));
      expect(drawn / pixels, lessThan(0.95));
    });
  });

  // An export's backdrop.
  const sharp = "a kept background zoomed in is as sharp as one drawn there";
  testWidgets(sharp, semanticsEnabled: false, (tester) async {
    // Fine lines, where softness shows: a hundred units across, seen at four
    // pixels to the unit.
    var document = CanvasDocument(
      size: const CanvasSize(width: 100, ratio: CanvasRatio.square),
      background: const CanvasBackground(
          spec: ProceduralSpec(
              style: ProceduralStyle.lineGrid,
              background: Color(0xFF000000),
              foreground: Color(0xFFFFFFFF),
              scale: 0.1,
              intensity: 1,
              vignette: 0)),
    );
    var cache = ProceduralCache();
    addTearDown(cache.dispose);
    late List<int> drawn, kept;
    await tester.runAsync(() async {
      drawn = await _zoomed(document);
      // The first asks for it to be kept; the second draws what was.
      await _zoomed(document, backgrounds: cache);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      kept = await _zoomed(document, backgrounds: cache);
    });
    var apart = 0;
    for (var i = 0; i < drawn.length; i++) {
      for (var shift in const [24, 16, 8]) {
        if (((drawn[i] >> shift & 0xFF) - (kept[i] >> shift & 0xFF)).abs() >
            32) {
          apart++;
          break;
        }
      }
    }
    expect(apart, lessThan(drawn.length ~/ 100),
        reason: "$apart of ${drawn.length} pixels differ");
  });

  testWidgets("a still background is kept and drawn again",
      semanticsEnabled: false, (tester) async {
    late List<int> slow, quick;
    await tester.runAsync(() async {
      var document = _document();
      var backdrop = await ExportBackdrop.prepare(document);
      expect(backdrop, isNotNull, reason: "there is something to keep");

      var a = await renderFrame(document, frame: 2);
      var b = await renderFrame(document, frame: 2, backdrop: backdrop);
      slow = await _pixels(a);
      quick = await _pixels(b);
      a.dispose();
      b.dispose();
      backdrop!.dispose();
    });
    expect(quick, slow, reason: "the same picture, drawn the quick way");
  });

  testWidgets("a background that moves is not kept at all",
      semanticsEnabled: false, (tester) async {
    // It is a different picture every frame, so there is nothing to keep --
    // and keeping the first one would freeze a background that is supposed to
    // be running.
    await tester.runAsync(() async {
      var backdrop = await ExportBackdrop.prepare(
          _document(style: ProceduralStyle.rain, animated: true));
      expect(backdrop, isNull);
    });
  });

  testWidgets("scenes that share one background share one backdrop",
      semanticsEnabled: false, (tester) async {
    // A video made on one backdrop, scene after scene: the same still
    // picture under every frame, so it is drawn once -- and the frames
    // drawn from it are the frames drawn the slow way.
    late List<int> slow, quick;
    await tester.runAsync(() async {
      var document = _document().copyWith(scenes: [
        const CanvasScene(id: "a", name: "One", elements: [], frames: 3),
        const CanvasScene(id: "b", name: "Two", elements: [], frames: 3),
      ]);
      var backdrop = await ExportBackdrop.prepare(document);
      expect(backdrop, isNotNull);
      var a = await renderFrame(document, frame: 4);
      var b = await renderFrame(document, frame: 4, backdrop: backdrop);
      slow = await _pixels(a);
      quick = await _pixels(b);
      a.dispose();
      b.dispose();
      backdrop!.dispose();
    });
    expect(quick, slow);
  });

  // A video whose acts each have a background of their own: with no
  // backdrop for each, a Metal background is a new mesh every frame, and an
  // export of it runs to tens of gigabytes.
  testWidgets("scenes with backgrounds of their own each keep theirs",
      semanticsEnabled: false, (tester) async {
    late List<int> slowA, quickA, slowB, quickB;
    late bool moving;
    await tester.runAsync(() async {
      var rust = CanvasBackground(
          spec: ProceduralSpec(
              style: ProceduralStyle.metal,
              background: const Color(0xFF402010),
              foreground: const Color(0xFFDDE6F0)));
      var stars = CanvasBackground(
          spec: ProceduralSpec(
              style: ProceduralStyle.rain,
              animated: true,
              background: const Color(0xFF000000),
              foreground: const Color(0xFFFFFFFF)));
      var document = _document().copyWith(scenes: [
        const CanvasScene(id: "a", name: "One", elements: [], frames: 3),
        CanvasScene(
            id: "b",
            name: "Two",
            elements: const [],
            frames: 3,
            background: rust),
        CanvasScene(
            id: "c",
            name: "Three",
            elements: const [],
            frames: 3,
            background: stars),
      ]);
      var backdrop = await ExportBackdrop.prepare(document);
      expect(backdrop, isNotNull);
      expect(backdrop!.image, isNull, reason: "not one shared");
      expect(backdrop.forScene(0), isNotNull);
      expect(backdrop.forScene(1), isNotNull);
      expect(identical(backdrop.forScene(0), backdrop.forScene(1)), isFalse);
      moving = backdrop.forScene(2) == null;
      Future<(List<int>, List<int>)> both(int frame) async {
        var a = await renderFrame(document, frame: frame);
        var b = await renderFrame(document, frame: frame, backdrop: backdrop);
        var out = (await _pixels(a), await _pixels(b));
        a.dispose();
        b.dispose();
        return out;
      }

      (slowA, quickA) = await both(1);
      (slowB, quickB) = await both(4);
      backdrop.dispose();
    });
    expect(moving, isTrue, reason: "a moving one is drawn as it goes");
    expect(quickA, slowA, reason: "the first scene's, the quick way");
    expect(quickB, slowB, reason: "the second's own, the quick way");
  });

  testWidgets("and a scene's camera gets one drawn large enough for it",
      semanticsEnabled: false, (tester) async {
    // Zoomed in by a fifth, the backdrop is blown up by a fifth; drawn at
    // the export's size it would be soft by that much.
    await tester.runAsync(() async {
      var plain = _document().copyWith(scenes: [
        const CanvasScene(id: "a", name: "One", elements: []),
        const CanvasScene(id: "b", name: "Two", elements: []),
      ]);
      var zoomed = plain.copyWith(scenes: [
        const CanvasScene(
            id: "a",
            name: "One",
            elements: [],
            camera: SceneCamera(toZoom: 1.2)),
        const CanvasScene(id: "b", name: "Two", elements: []),
      ]);
      var one = await ExportBackdrop.prepare(plain);
      var big = await ExportBackdrop.prepare(zoomed);
      expect(big!.image!.width, (one!.image!.width * 1.2).round());
      one.dispose();
      big.dispose();
    });
  });

  testWidgets("it is rasterised at the size the export is written at",
      semanticsEnabled: false, (tester) async {
    // At the document's own size and then blown up, a background exported at
    // four times the width would be a blurred background -- and the whole
    // reason an export names a width is that somebody wants the pixels.
    await tester.runAsync(() async {
      var document = _document();
      var one = await ExportBackdrop.prepare(document);
      var four = await ExportBackdrop.prepare(document, scale: 4);
      expect(four!.image!.width, one!.image!.width * 4);
      one.dispose();
      four.dispose();
    });
  });

  testWidgets(
      "a still Background element is generated once for a whole export, "
      "and one that moves on every frame",
      semanticsEnabled: false, (tester) async {
    late int bare, still, moving;
    late List<int> slow, quick;
    await tester.runAsync(() async {
      var document = _document(frames: 4);
      CanvasDocument withElement(bool animated) =>
          document.addElement(BackgroundElement(
              const ElementBase(id: "bg", x: 20, y: 30, width: 120, height: 80),
              spec: ProceduralSpec(
                  style: ProceduralStyle.dotGrid,
                  animated: animated,
                  background: const Color(0xFF203040),
                  foreground: const Color(0xFFFFC040))));
      Future<int> generated(CanvasDocument document) async {
        var before = proceduralPaints;
        expect(await renderGif(document), isNotNull);
        return proceduralPaints - before;
      }

      bare = await generated(document);
      still = await generated(withElement(false));
      moving = await generated(withElement(true));

      // Drawn from the kept one, it is the picture drawn as it goes, to
      // within the one level a channel rounds to when laid on the page.
      var shown = withElement(false);
      var backdrop = await ExportBackdrop.prepare(shown);
      var a = await renderFrame(shown, frame: 2);
      var b = await renderFrame(shown, frame: 2, backdrop: backdrop);
      slow = await _pixels(a);
      quick = await _pixels(b);
      a.dispose();
      b.dispose();
      backdrop!.dispose();
    });
    expect(still - bare, 1);
    expect(moving - bare, 4);
    var most = 0;
    for (var i = 0; i < slow.length; i++) {
      for (var shift in const [24, 16, 8, 0]) {
        most = math.max(most,
            ((slow[i] >> shift & 0xFF) - (quick[i] >> shift & 0xFF)).abs());
      }
    }
    expect(most, lessThanOrEqualTo(1));
  });
}
