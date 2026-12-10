import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/export/canvas_export.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_geometry.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_scene.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_spec.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_export_backdrop_test.dart is the background being drawn once for a
// whole run of frames rather than once per frame.
//
// Generating a background is the most expensive thing on a canvas, and an
// export of a thirty-second animation generated the same still picture seven
// hundred and fifty times. What has to stay true is that the picture is the
// same one: an export that is fast and wrong is worse than a slow one.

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

void main() {
  testWidgets("a still background is kept and drawn again", (tester) async {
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

  testWidgets("a background that moves is not kept at all", (tester) async {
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
      (tester) async {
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

  // the owner, 2026-12-10: the crypto video, each act on a background of its own,
  // climbed past 30 GB exporting -- with no shared backdrop, Metal was a new
  // mesh every frame. Each still background is now drawn once for the run.
  testWidgets("scenes with backgrounds of their own each keep theirs",
      (tester) async {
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
      (tester) async {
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
      (tester) async {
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
}
