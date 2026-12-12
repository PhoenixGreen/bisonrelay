import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_geometry.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_effects.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_layers.dart';
import 'package:bruig/plugin_system/canvas/model/elements/layer_space.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_strokes.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/export/canvas_export.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/stage_hit_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_image_frame_test.dart is a picture's frame as an artboard: sized,
// it is sized round its layers rather than stretching them -- unless it is
// told to scale its content -- and the base picture has a place of its own
// in it.

final _layer =
    ImageLayer.picture("aaaaaaaaaaaaaaa1", const Rect.fromLTWH(0, 0, 500, 500));

ImageElement _element({bool scale = false}) => ImageElement(
      const ElementBase(id: "i", x: 100, y: 100, width: 200, height: 200),
      assetId: "basebasebasebase",
      layers: [ImageLayer.base, _layer],
      scaleContent: scale,
    );

/// onPage is where a layer of [e] is on the page.
Rect onPage(ImageElement e, String id) =>
    layerRect(e.box.inner(e.bounds), e.layerById(id)!.place);

class _Pictures extends CanvasImageSource {
  final Map<String, ui.Image> images;
  _Pictures(this.images);
  @override
  ui.Image? resolve(String assetId, BackgroundRemoval removal) =>
      images[assetId];
}

void main() {
  group("resizing the frame", () {
    test("keeps every layer its size, where it is on the page", () {
      var e = _element();
      var picture = onPage(e, _layer.id), base = onPage(e, baseLayerId);
      var wider = e.withBase(width: 400) as ImageElement;
      expect(onPage(wider, _layer.id), picture);
      expect(onPage(wider, baseLayerId), base,
          reason: "the base picture too: the frame grew round it");
    });

    test("from the left edge as well as the right", () {
      var e = _element();
      var picture = onPage(e, _layer.id);
      var grown = e.withBase(x: 50, width: 250) as ImageElement;
      var at = onPage(grown, _layer.id);
      expect(at.left, closeTo(picture.left, 1e-9));
      expect(at.width, closeTo(picture.width, 1e-9));
    });

    test("scales everything with it when told to", () {
      var e = _element(scale: true);
      var wider = e.withBase(width: 400) as ImageElement;
      expect(wider.layerById(_layer.id)!.place, _layer.place,
          reason: "the same share of a bigger frame");
      expect(onPage(wider, _layer.id).width, 200);
    });

    test("moved without a change of size, the layers go with it", () {
      var e = _element();
      var moved = e.withBase(x: 160) as ImageElement;
      expect(moved.layerById(_layer.id)!.place, _layer.place);
      expect(onPage(moved, _layer.id).left, 160);
    });

    test("a picture with no layers is its picture, filling its frame", () {
      var plain = const ImageElement(
          ElementBase(id: "p", x: 0, y: 0, width: 200, height: 200),
          assetId: "basebasebasebase");
      var wider = plain.withBase(width: 400) as ImageElement;
      expect(wider.layered, isFalse);
      expect(onPage(wider, baseLayerId).width, 400);
    });

    test("paint stays where it was painted", () {
      var e = _element().withLayers([
        ImageLayer.base,
        ImageLayer(id: "paint", kind: LayerKind.paint, strokes: const [
          StrokeMark(
              kind: StrokeKind.paint, points: [Offset(0.5, 0.5)], radius: 0.05),
        ]),
      ]);
      var wider = e.withBase(width: 400) as ImageElement;
      var s = wider.layerById("paint")!.strokes.single;
      // The middle of the old frame, 200 across from its left, is a quarter
      // of the way across the new one.
      expect(s.points.single.dx, closeTo(0.25, 1e-9));
      expect(s.points.single.dy, closeTo(0.5, 1e-9));
      expect(s.radius, closeTo(0.05, 1e-9),
          reason: "the shorter side did not change");
    });
  });

  group("the base picture's own place", () {
    test("comes back as it was saved", () {
      var e = _element().withLayer(baseLayerId,
          (l) => l.copyWith(basePlace: const Rect.fromLTWH(0, 0, 500, 1000)));
      var back = elementFromJson(e.toJson()) as ImageElement;
      expect(back.layerById(baseLayerId)!.place,
          const Rect.fromLTWH(0, 0, 500, 1000));
    });

    test("a new picture in the base fills its frame again", () {
      var e = _element().withLayer(baseLayerId,
          (l) => l.copyWith(basePlace: const Rect.fromLTWH(0, 0, 500, 1000)));
      var fitted = fitToPicture(e, const Size(400, 200));
      expect(fitted.layerById(baseLayerId)!.place,
          const Rect.fromLTWH(0, 0, layerUnits, layerUnits));
    });

    test("is where it is drawn", () async {
      Future<ui.Image> solid(List<int> rgba) async {
        var pixels = Uint8List(4 * 4 * 4);
        for (var i = 0; i < 16; i++) {
          pixels.setRange(i * 4, i * 4 + 4, rgba);
        }
        var done = ui.ImmutableBuffer.fromUint8List(pixels);
        var desc = ui.ImageDescriptor.raw(await done,
            width: 4, height: 4, pixelFormat: ui.PixelFormat.rgba8888);
        var codec = await desc.instantiateCodec();
        return (await codec.getNextFrame()).image;
      }

      var images = _Pictures({
        "red": await solid([255, 0, 0, 255]),
        "blue": await solid([0, 0, 255, 255]),
      });
      // A blue layer over the right half, and the red base in the left
      // half only: nothing at all under the frame's top right.
      var e = ImageElement(
          const ElementBase(id: "i", x: 0, y: 0, width: 100, height: 100),
          assetId: "red",
          fit: ImageFit.stretch,
          layers: [
            ImageLayer(
                id: baseLayerId,
                kind: LayerKind.base,
                basePlace: const Rect.fromLTWH(0, 0, 500, 1000)),
            ImageLayer.picture("blue", const Rect.fromLTWH(500, 500, 500, 500))
                .copyWith(
                    look: const PictureLook(
                        place: Rect.fromLTWH(500, 500, 500, 500),
                        assetId: "blue",
                        fit: ImageFit.stretch)),
          ]);
      var document = CanvasDocument(
          size: const CanvasSize(width: 100, ratio: CanvasRatio.square),
          elements: [e]);
      var image = await renderFrame(document, images: images);
      var raw =
          (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!
              .buffer
              .asUint8List();
      List<int> at(int x, int y) {
        var i = (y * image.width + x) * 4;
        return [raw[i], raw[i + 1], raw[i + 2]];
      }

      expect(at(25, 50), [255, 0, 0], reason: "the base, in its half");
      expect(at(75, 75), [0, 0, 255], reason: "the layer");
      expect(at(75, 25), isNot([255, 0, 0]),
          reason: "the base does not reach past its place");
      image.dispose();
    });
  });

  test(
      "an oblong picture cut to a circle is a circle, and to a square a square, "
      "as a shape is", () async {
    var pixels = Uint8List(4 * 4 * 4);
    for (var i = 0; i < 16; i++) {
      pixels.setRange(i * 4, i * 4 + 4, [255, 0, 0, 255]);
    }
    var desc = ui.ImageDescriptor.raw(
        await ui.ImmutableBuffer.fromUint8List(pixels),
        width: 4,
        height: 4,
        pixelFormat: ui.PixelFormat.rgba8888);
    var red = (await (await desc.instantiateCodec()).getNextFrame()).image;
    addTearDown(red.dispose);
    Future<List<int>> at(ShapeKind frame, int x, int y) async {
      var e = ImageElement(
          const ElementBase(id: "i", x: 0, y: 0, width: 200, height: 100),
          assetId: "red",
          fit: ImageFit.stretch,
          frame: frame);
      var document = CanvasDocument(
          size: const CanvasSize(
              width: 200, ratio: CanvasRatio.custom, customRatio: 2),
          elements: [e]);
      var image = await renderFrame(document, images: _Pictures({"red": red}));
      try {
        var raw = (await image.toByteData(
                format: ui.ImageByteFormat.rawStraightRgba))!
            .buffer
            .asUint8List();
        var i = (y * image.width + x) * 4;
        return [raw[i], raw[i + 1], raw[i + 2]];
      } finally {
        image.dispose();
      }
    }

    // A point of the oblong inside its ellipse but outside the circle (and
    // the square) a shape that size is cut to, centred in its box.
    expect(await at(ShapeKind.circle, 100, 50), [255, 0, 0],
        reason: "the middle is drawn");
    expect(await at(ShapeKind.circle, 30, 50), isNot([255, 0, 0]));
    expect(await at(ShapeKind.square, 30, 50), isNot([255, 0, 0]));
  });

  group("cut to a shape", () {
    ImageElement cut(ShapeKind frame,
            {BoxSpec box = const BoxSpec(padding: 0)}) =>
        ImageElement(
            const ElementBase(id: "i", x: 100, y: 100, width: 200, height: 100),
            assetId: "red",
            fit: ImageFit.stretch,
            frame: frame,
            box: box);
    bool pressed(ImageElement e, Offset at) => StageHitTest(
            document: CanvasDocument(elements: [e]), frame: 0, scale: 1)
        .contains(e, at);

    test("it is pressed inside the shape it is drawn as, not its box's corners",
        () {
      // A circle 100 across in the middle of the oblong, about (200, 150).
      expect(pressed(cut(ShapeKind.circle), const Offset(200, 150)), isTrue);
      expect(pressed(cut(ShapeKind.circle), const Offset(160, 150)), isTrue);
      expect(pressed(cut(ShapeKind.circle), const Offset(120, 150)), isFalse,
          reason: "beside the circle, inside the box");
      expect(pressed(cut(ShapeKind.square), const Offset(120, 150)), isFalse);
      expect(pressed(cut(ShapeKind.ellipse), const Offset(120, 150)), isTrue,
          reason: "an ellipse fills the oblong");
      expect(pressed(cut(ShapeKind.ellipse), const Offset(104, 104)), isFalse,
          reason: "but not its corners");
    });

    test("a box that shows round it is pressed all over", () {
      var filled = cut(ShapeKind.circle,
          box: const BoxSpec(padding: 0, fill: Color(0xFF203040)));
      expect(pressed(filled, const Offset(120, 150)), isTrue);
    });

    test("a picture of layers that does not clip is pressed in its box", () {
      var e = cut(ShapeKind.circle)
          .copyWith(layers: [ImageLayer.base, _layer], clip: false);
      expect(pressed(e, const Offset(120, 150)), isTrue,
          reason: "nothing is cut, so the shape is not drawn");
    });
  });

  group("taking a file's shape", () {
    const box = Rect.fromLTWH(100, 100, 80, 80);

    test("inside the box, it never grows", () {
      expect(fittedToPicture(box, const Size(200, 100), BoxHolds.inside),
          const Rect.fromLTWH(100, 120, 80, 40));
      expect(fittedToPicture(box, const Size(100, 200), BoxHolds.inside),
          const Rect.fromLTWH(120, 100, 40, 80));
    });

    test("holding the width, the height follows", () {
      expect(fittedToPicture(box, const Size(100, 200), BoxHolds.width),
          const Rect.fromLTWH(100, 60, 80, 160));
    });

    test("holding the longest side, it lies along the picture's longer side",
        () {
      const wide = Rect.fromLTWH(0, 0, 120, 60);
      expect(fittedToPicture(wide, const Size(100, 200), BoxHolds.longest),
          const Rect.fromLTWH(30, -30, 60, 120));
      expect(fittedToPicture(wide, const Size(300, 100), BoxHolds.longest),
          const Rect.fromLTWH(0, 10, 120, 40));
    });

    test("a picture of no size leaves the box as it is", () {
      for (var holds in BoxHolds.values) {
        expect(fittedToPicture(box, const Size(0, 10), holds), box);
      }
    });
  });

  group("saved", () {
    test("whether it clips is written every time, on or off", () {
      var plain = cut0();
      expect(plain.toJson()["clip"], false);
      expect(plain.copyWith(clip: true).toJson()["clip"], true);
      expect(
          (elementFromJson(plain.copyWith(frame: ShapeKind.star).toJson())
                  as ImageElement)
              .clip,
          false,
          reason: "a framed picture saved unclipped comes back unclipped");
    });

    test("a save from before reads as it did: cut to a shape, it clips", () {
      var json = cut0().copyWith(frame: ShapeKind.star).toJson()
        ..remove("clip");
      expect((elementFromJson(json) as ImageElement).clip, isTrue);
      var rounded = cut0()
          .copyWith(box: const BoxSpec(padding: 0, borderRadius: 8))
          .toJson()
        ..remove("clip");
      expect((elementFromJson(rounded) as ImageElement).clip, isTrue);
      var plain = cut0().toJson()..remove("clip");
      expect((elementFromJson(plain) as ImageElement).clip, isFalse);
    });
  });

  test("its handles stay on its box, however far its outline reaches", () {
    // A resize is measured against this box (visualBoundsOf): grown by the
    // outline, a handle would come away from the pointer.
    var e = cut0().copyWith(outline: const ImageOutline(width: 30), layers: [
      ImageLayer.base.copyWith(effects: [
        const LayerEffect(kind: EffectKind.dropShadow)
            .withValue("distance", 200),
      ]),
    ]);
    expect(visualBoundsOf(e, CanvasDocument(elements: [e]), 0), e.bounds);
  });
}

/// cut0 is a plain picture, 200 by 100.
ImageElement cut0() => const ImageElement(
    ElementBase(id: "i", x: 100, y: 100, width: 200, height: 100),
    assetId: "red",
    fit: ImageFit.stretch);
