import 'package:bruig/plugin_system/canvas/model/elements/image_mask.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bruig/components/paint_spec.dart';
import 'package:bruig/plugin_system/canvas/export/canvas_export.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_geometry.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_loop.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_adjustment.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_effects.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_layers.dart';
import 'package:bruig/plugin_system/canvas/model/elements/look_actions.dart';
import 'package:bruig/plugin_system/canvas/model/image_action_file.dart';
import 'package:bruig/plugin_system/canvas/model/elements/layer_space.dart';
import 'package:bruig/plugin_system/canvas/model/elements/layer_stack.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/stage_hit_test.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_strokes.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart'
    show VectorCue;
import 'package:bruig/plugin_system/canvas/model/motion.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart' show BoxSpec;
import 'package:bruig/plugin_system/canvas/render/motion_document.dart'
    show placeOnPage;
import 'package:bruig/plugin_system/canvas/render/image_silhouette.dart';
import 'package:bruig/plugin_system/canvas/render/paint_util.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/ui/controller/image_tools.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/image_sections.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_editing.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_image_layers_test.dart is a picture made of layers: how the stack is
// saved, how it is composited, and where a layer is on the canvas when the
// element and the layer are both turned.

/// _Pictures hands back a decoded picture per asset id.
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

/// _picture is a [size] square made by [pixel], which gives each pixel's
/// straight RGBA.
Future<ui.Image> _picture(int size, List<int> Function(int x, int y) pixel) {
  var pixels = Uint8List(size * size * 4);
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      var p = pixel(x, y);
      var i = (y * size + x) * 4;
      var a = p[3] / 255;
      // Premultiplied, which is what decodeImageFromPixels expects.
      pixels[i] = (p[0] * a).round();
      pixels[i + 1] = (p[1] * a).round();
      pixels[i + 2] = (p[2] * a).round();
      pixels[i + 3] = p[3];
    }
  }
  var done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
      pixels, size, size, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

Future<List<int>> _pixel(
    ImageElement e, CanvasImageSource images, int x, int y) async {
  var document = CanvasDocument(
    size: const CanvasSize(width: 100, ratio: CanvasRatio.square),
    elements: [e],
  );
  var image = await renderFrame(document, images: images);
  try {
    var raw =
        await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
    var pixels = raw!.buffer.asUint8List();
    var i = (y * image.width + x) * 4;
    return [pixels[i], pixels[i + 1], pixels[i + 2], pixels[i + 3]];
  } finally {
    image.dispose();
  }
}

const _box = ElementBase(id: "i", x: 0, y: 0, width: 100, height: 100);

/// _failingYet are the tests here of what the app does not do yet, each
/// with why, skipped until it does.
const _failingYet = <String, String>{};

void main() {
  test("a layer's blend is read by its name, and an unknown one is normal", () {
    expect(LayerBlend.fromName("colorDodge"), LayerBlend.colorDodge);
    expect(LayerBlend.fromName("nonsense"), LayerBlend.normal);
  });

  test("a picture layer's mask, given to the layer, is its look's", () {
    // Its own mask field is for the other kinds of layer; a mask handed to a
    // picture layer went there and was never read.
    const mask = ImageMask(marks: [
      MaskMark(kind: MaskMarkKind.fade, points: [Offset(0, 0), Offset(1, 1)]),
    ]);
    var layer = ImageLayer.picture(
            "aaaaaaaaaaaaaaa1", const Rect.fromLTWH(0, 0, 500, 500))
        .copyWith(mask: mask);
    expect(layer.look!.mask.marks, hasLength(1));
    var fill = ImageLayer.solid(const PaintSpec(Color(0xFF000000)))
        .copyWith(mask: mask);
    expect(fill.mask.marks, hasLength(1),
        reason: "the other kinds keep theirs");
  });

  test("a flipped layer with an effect keeps both when it is saved", () {
    var l = ImageLayer.picture(
            "aaaaaaaaaaaaaaa1", const Rect.fromLTWH(0, 0, 500, 500))
        .copyWith(
            flipX: true,
            effects: const [LayerEffect(kind: EffectKind.dropShadow)]);
    var back = ImageLayer.fromJson(l.toJson())!;
    expect(back.flipX, isTrue);
    expect(back.effects.single.kind, EffectKind.dropShadow);
  });

  group("what a layer is", () {
    var picture = ImageLayer.picture("a", const Rect.fromLTWH(0, 0, 500, 500));
    var fill = ImageLayer.solid(const PaintSpec(Color(0xFF000000)));
    var fade = ImageLayer.solid(const PaintSpec(Color(0xFF000000),
        gradient: GradientSpec(to: Color(0xFFFFFFFF))));

    test("the base and a picture layer are pictures, and nothing else is", () {
      expect(ImageLayer.base.isPicture, isTrue);
      expect(picture.isPicture, isTrue);
      for (var l in [
        fill,
        ImageLayer.adjusting(AdjustKind.curves),
        ImageLayer.texturing(TextureKind.grain),
        ImageLayer.painting(),
      ]) {
        expect(l.isPicture, isFalse, reason: l.kind.name);
      }
    });

    test("the base has a place of its own only once there are layers", () {
      var plain = ImageElement(_box, assetId: "p");
      var layered = ImageElement(_box,
          assetId: "p", layers: [ImageLayer.base, picture, fill]);
      expect(ImageLayer.base.placedIn(plain), isFalse);
      expect(ImageLayer.base.placedIn(layered), isTrue);
      expect(picture.placedIn(plain), isTrue);
      expect(fill.placedIn(layered), isFalse);
    });

    test("a layer is named in its kind's words, and a fade as a fade", () {
      expect(layerName(ImageLayer.base, 0), LayerKind.base.label);
      expect(layerName(picture, 2), "${LayerKind.picture.label} 3");
      expect(layerName(picture), LayerKind.picture.label,
          reason: "with no place in a list, not numbered");
      expect(layerName(fill), LayerKind.fill.label);
      expect(layerName(fade), "Fade");
      expect(layerName(ImageLayer.adjusting(AdjustKind.curves)),
          AdjustKind.curves.label);
      expect(layerName(fill.copyWith(name: "Wash")), "Wash");
      var e = ImageElement(_box, assetId: "p", layers: [ImageLayer.base, fill]);
      expect(stepLabel(e, fill), layerName(fill),
          reason: "a step is named as its layer is");
    });

    test("each tool is on its section's shelf, and works as its section does",
        () {
      for (var t in ImageTool.values) {
        var shelves = [maskTools, retouchTools, paintTools]
            .where((shelf) => shelf.contains(t));
        expect(shelves.length, t.section == ToolSection.none ? 0 : 1,
            reason: t.name);
        expect(t.paints, retouchTools.contains(t) || paintTools.contains(t),
            reason: t.name);
        if (t.masks) expect(maskTools, contains(t));
        if (framedMaskTools.contains(t)) {
          expect(t.readsPixels, isFalse,
              reason: "${t.name}: a layer over the frame has no pixels");
        }
      }
      expect(ImageTool.crop.masks, isFalse, reason: "Crop is its settings");
    });
  });

  group("saving", () {
    test("the Retouch layer is known by its mark, its name only in old files",
        () {
      Map<String, dynamic> saved(ImageLayer l) => l.toJson();
      ImageLayer back(Map<String, dynamic> json) => ImageLayer.fromJson(json)!;

      var made = ImageLayer.retouching();
      expect(made.isRetouchLayer, isTrue);
      expect(saved(made).containsKey("retouch"), isFalse,
          reason: "saved as it always was: its name says it");
      expect(back(saved(made)).isRetouchLayer, isTrue);

      // A file with no mark knows it only by its name.
      expect(
          back({"id": "old", "k": "paint", "name": "Retouch"}).isRetouchLayer,
          isTrue);
      expect(back({"id": "old", "k": "paint", "name": "Ink"}).isRetouchLayer,
          isFalse);

      var renamed = made.copyWith(name: "Fixes");
      expect(back(saved(renamed)).isRetouchLayer, isTrue,
          reason: "renamed, it is still the Retouch layer");
      var mine = ImageLayer.painting().copyWith(name: "Retouch");
      expect(mine.isRetouchLayer, isFalse);
      expect(back(saved(mine)).isRetouchLayer, isFalse,
          reason: "a layer a person names Retouch stays theirs");
    });

    test(
        "an overlay's blend comes back as the overlay's, not the picture's own",
        () {
      var overlaid = ImageElement(_box,
          assetId: "red",
          colours: const PictureColours(
              overlay: Color(0x80FF0000), blend: OverlayBlend.softLight));
      var back = elementFromJson(overlaid.toJson()) as ImageElement;
      expect(back.colours.blend, OverlayBlend.softLight);
      expect(back.base.blend, LayerBlend.normal,
          reason: "the picture is laid over the page as it was");
      var blended = ImageElement(_box.copyWith(blend: LayerBlend.multiply),
          assetId: "red");
      back = elementFromJson(blended.toJson()) as ImageElement;
      expect(back.base.blend, LayerBlend.multiply);
      expect(back.colours.blend, OverlayBlend.none,
          reason: "no overlay made up");
    });

    test(
        "a picture saved with its overlay's blend under \"blend\" reads as "
        "it was drawn", () {
      // Saved so, the overlay's blend took the key over the element's own,
      // which was lost: the picture was laid on the page in Normal.
      var old = elementFromJson({
        "kind": "image",
        "id": "i",
        "w": 100,
        "h": 100,
        "asset": "red",
        "overlay": 0x80FF0000,
        "blend": "softLight",
      }) as ImageElement;
      expect(old.colours.blend, OverlayBlend.softLight);
      expect(old.base.blend, LayerBlend.normal);
      var plain = elementFromJson({
        "kind": "image",
        "id": "i",
        "w": 100,
        "h": 100,
        "asset": "red",
        "blend": "multiply",
      }) as ImageElement;
      expect(plain.base.blend, LayerBlend.multiply);
      expect(plain.colours.blend, OverlayBlend.none);
    });

    test(
        "a picture's colours, saved among its other settings, are read and "
        "written back as they were", () {
      // Each colour under its own key, where a picture has always put it:
      // the tint and fine-tuning before the crop, the filter after the
      // frame, the overlay after the outline.
      var saved = {
        "kind": "image",
        "id": "i",
        "name": "",
        "x": 0.0,
        "y": 0.0,
        "w": 100.0,
        "h": 100.0,
        "aspect": false,
        "asset": "red",
        "fit": "cover",
        "box": const BoxSpec(padding: 0).toJson(),
        "tint": 0x40FF0000,
        "sat": 1.3,
        "bri": 0.9,
        "crop": const ImageCrop(left: 0.1).toJson(),
        "frame": "star",
        "filter": "warm",
        "outline": const ImageOutline(width: 2).toJson(),
        "overlay": 0x803D7EFF,
        "overlayBlend": "softLight",
        "clip": true,
      };
      var e = elementFromJson(jsonDecode(jsonEncode(saved))) as ImageElement;
      expect(
          e.colours,
          const PictureColours(
              filter: ImageFilterPreset.warm,
              saturation: 1.3,
              brightness: 0.9,
              tint: Color(0x40FF0000),
              overlay: Color(0x803D7EFF),
              blend: OverlayBlend.softLight));
      expect(jsonEncode(e.toJson()), jsonEncode(saved));
    });

    test("a picture with no layers is written as it always was", () {
      var e = const ImageElement(_box, assetId: "red");
      expect(e.props().containsKey("layers"), isFalse);
      expect(e.layered, isFalse);
      expect(e.stack.single.isBase, isTrue);
    });

    test("an untouched base layer alone is not worth writing", () {
      var e =
          const ImageElement(_box, assetId: "red", layers: [ImageLayer.base]);
      expect(e.layered, isFalse);
      expect(e.props().containsKey("layers"), isFalse);
    });

    test("every layer comes back as it was saved", () {
      var picture =
          ImageLayer.picture("blue", const Rect.fromLTWH(100, 200, 300, 400))
              .placed(const Rect.fromLTWH(100, 200, 300, 400), turn: 30)
              .copyWith(
                  blend: LayerBlend.multiply,
                  opacity: 0.5,
                  clip: true,
                  flipX: true,
                  name: "Cannon");
      var fade = ImageLayer.solid(const PaintSpec(ui.Color(0xFF112233),
          gradient: GradientSpec(to: ui.Color(0xFF445566))));
      var e = ImageElement(_box, assetId: "red", layers: [
        ImageLayer.base.copyWith(opacity: 0.8),
        picture,
        fade,
      ]);
      var back = elementFromJson(e.toJson()) as ImageElement;

      expect(back.layers.length, 3);
      expect(back.layers[0].isBase, isTrue);
      expect(back.layers[0].opacity, 0.8);

      var p = back.layers[1];
      expect(p.kind, LayerKind.picture);
      expect(p.id, picture.id);
      expect(p.name, "Cannon");
      expect(p.look!.assetId, "blue");
      expect(p.place, const Rect.fromLTWH(100, 200, 300, 400));
      expect(p.turn, 30);
      expect(p.blend, LayerBlend.multiply);
      expect(p.opacity, 0.5);
      expect(p.clip, isTrue);
      expect(p.flipX, isTrue);
      expect(p.flipY, isFalse);

      expect(back.layers[2].kind, LayerKind.fill);
      expect(back.layers[2].fill.fades, isTrue);
      expect(back.layers[2].fill.color, const ui.Color(0xFF112233));
    });

    test("a stack that lost its base gets it back at the bottom", () {
      var e = ImageElement(_box, assetId: "red", layers: [
        ImageLayer.picture("blue", const Rect.fromLTWH(0, 0, 9, 9))
      ]);
      expect(e.stack.length, 2);
      expect(e.stack.first.isBase, isTrue);
    });

    test("the pictures in layers are the element's assets too", () {
      var e = ImageElement(_box, assetId: "red", layers: [
        ImageLayer.base,
        ImageLayer.picture("blue", const Rect.fromLTWH(0, 0, 9, 9)),
      ]);
      expect(e.assetIds, containsAll(["red", "blue"]));
    });
  });

  group("compositing", () {
    late ui.Image red, blue, halves, middle;
    late _Pictures images;
    setUpAll(() async {
      red = await _picture(8, (x, y) => [255, 0, 0, 255]);
      blue = await _picture(8, (x, y) => [0, 0, 255, 255]);
      // Red on the left half, green on the right.
      halves = await _picture(
          8, (x, y) => x < 4 ? [255, 0, 0, 255] : [0, 255, 0, 255]);
      // A white square in the middle and nothing round it: a cut-out.
      middle = await _picture(
          8,
          (x, y) => x >= 2 && x < 6 && y >= 2 && y < 6
              ? [255, 255, 255, 255]
              : [0, 0, 0, 0]);
      images = _Pictures(
          {"red": red, "blue": blue, "halves": halves, "middle": middle});
    });

    ImageElement over(ImageLayer layer, {String base = "red"}) =>
        ImageElement(_box,
            assetId: base,
            fit: ImageFit.stretch,
            layers: [ImageLayer.base, layer]);

    test("a picture layer is drawn in its place and nowhere else", () async {
      var e = over(
          ImageLayer.picture("blue", const Rect.fromLTWH(500, 500, 500, 500)));
      expect((await _pixel(e, images, 75, 75)).sublist(0, 3), [0, 0, 255]);
      expect((await _pixel(e, images, 25, 25)).sublist(0, 3), [255, 0, 0]);
      expect((await _pixel(e, images, 75, 25)).sublist(0, 3), [255, 0, 0]);
    });

    test("a hidden layer is not drawn", () async {
      var e = over(ImageLayer.picture(
              "blue", const Rect.fromLTWH(0, 0, layerUnits, layerUnits))
          .copyWith(visible: false));
      expect((await _pixel(e, images, 50, 50)).sublist(0, 3), [255, 0, 0]);
    });

    test("a blend mode blends with the layers below", () async {
      // Blue multiplied over red is black: neither has what the other has.
      var e = over(ImageLayer.solid(const PaintSpec(ui.Color(0xFF0000FF)))
          .copyWith(blend: LayerBlend.multiply));
      expect((await _pixel(e, images, 50, 50)).sublist(0, 3), [0, 0, 0]);

      // And screened, it is the two together.
      var screened = over(
          ImageLayer.solid(const PaintSpec(ui.Color(0xFF0000FF)))
              .copyWith(blend: LayerBlend.screen));
      expect((await _pixel(screened, images, 50, 50)).sublist(0, 3),
          [255, 0, 255]);
    });

    test("opacity lets the layer below through", () async {
      var e = over(ImageLayer.solid(const PaintSpec(ui.Color(0xFF0000FF)))
          .copyWith(opacity: 0.5));
      var p = await _pixel(e, images, 50, 50);
      expect(p[0], closeTo(128, 3));
      expect(p[2], closeTo(128, 3));
    });

    test("a clipped layer shows only where the layer under it does", () async {
      var e =
          ImageElement(_box, assetId: "middle", fit: ImageFit.stretch, layers: [
        ImageLayer.base,
        ImageLayer.solid(const PaintSpec(ui.Color(0xFF00FF00)))
            .copyWith(clip: true),
      ]);
      expect((await _pixel(e, images, 50, 50)).sublist(0, 3), [0, 255, 0],
          reason: "over the cut-out");
      var outside = await _pixel(e, images, 10, 10);
      expect(outside[1], lessThan(100),
          reason: "and not over the hole round it");
    });

    test("a clipped layer keeps its own blend mode", () async {
      // Red, multiplied, over the white middle: red there, and still
      // nothing round it.
      var e =
          ImageElement(_box, assetId: "middle", fit: ImageFit.stretch, layers: [
        ImageLayer.base,
        ImageLayer.solid(const PaintSpec(ui.Color(0xFFFF0000)))
            .copyWith(clip: true, blend: LayerBlend.multiply),
      ]);
      expect((await _pixel(e, images, 50, 50)).sublist(0, 3), [255, 0, 0]);
      expect((await _pixel(e, images, 10, 10))[0], lessThan(100));
    });

    test("a layer blends with its picture, not with the canvas", () async {
      // Round the cut-out there is nothing in the picture, and a multiply
      // over nothing is the colour itself -- as it is in any editor. Blended
      // with the canvas instead, it would multiply into the dark page under
      // the element and come out nearly black.
      var e =
          ImageElement(_box, assetId: "middle", fit: ImageFit.stretch, layers: [
        ImageLayer.base,
        ImageLayer.solid(const PaintSpec(ui.Color(0xFF00FF00)))
            .copyWith(blend: LayerBlend.multiply),
      ]);
      var bare = await _pixel(
          const ImageElement(_box, assetId: "middle", fit: ImageFit.stretch),
          images,
          10,
          10);
      expect(bare[1], lessThan(100), reason: "the page is dark there");
      expect((await _pixel(e, images, 10, 10)).sublist(0, 3), [0, 255, 0]);
    });

    test("a flipped layer is mirrored in its place", () async {
      var flat = over(ImageLayer.picture(
          "halves", const Rect.fromLTWH(0, 0, layerUnits, layerUnits)));
      expect((await _pixel(flat, images, 20, 50)).sublist(0, 3), [255, 0, 0]);
      var flipped = over(ImageLayer.picture(
              "halves", const Rect.fromLTWH(0, 0, layerUnits, layerUnits))
          .copyWith(flipX: true));
      expect(
          (await _pixel(flipped, images, 20, 50)).sublist(0, 3), [0, 255, 0]);
    });

    test("a turned layer turns about its own middle", () async {
      // A wide strip across the middle, turned a quarter, stands up.
      var e = over(ImageLayer.picture(
              "blue", const Rect.fromLTWH(0, 400, layerUnits, 200))
          .placed(const Rect.fromLTWH(0, 400, layerUnits, 200), turn: 90));
      expect((await _pixel(e, images, 50, 10)).sublist(0, 3), [0, 0, 255]);
      expect((await _pixel(e, images, 10, 50)).sublist(0, 3), [255, 0, 0]);
    });

    test("layers over an empty base still draw", () async {
      var e = ImageElement(_box, layers: [
        ImageLayer.base,
        ImageLayer.picture("blue", const Rect.fromLTWH(0, 0, 500, 500)),
      ]);
      expect((await _pixel(e, images, 25, 25)).sublist(0, 3), [0, 0, 255]);
    });
  });

  group("placing", () {
    test("frame and layer units are each other's inverse", () {
      const inner = Rect.fromLTWH(20, 40, 200, 100);
      const rect = Rect.fromLTWH(70, 65, 50, 25);
      var place = layerPlace(inner, rect);
      expect(place, const Rect.fromLTWH(250, 250, 250, 250));
      expect(layerRect(inner, place), rect);
    });

    test("a new picture arrives whole, in the middle, in its proportions", () {
      const inner = Rect.fromLTWH(0, 0, 300, 300);
      var place = placeFor(inner, const Size(400, 200));
      var rect = layerRect(inner, place);
      expect(rect.width / rect.height, closeTo(2, 1e-9));
      expect(rect.center, inner.center);
      expect(rect.width, closeTo(200, 1e-9));
    });

    test("the topmost shown picture under a point is the one picked", () {
      var low = ImageLayer.picture("a", const Rect.fromLTWH(0, 0, 600, 600));
      var high =
          ImageLayer.picture("b", const Rect.fromLTWH(400, 400, 600, 600));
      var e = ImageElement(_box, layers: [ImageLayer.base, low, high]);
      expect(layerAt(e, const Offset(50, 50)).id, high.id);
      expect(layerAt(e, const Offset(20, 20)).id, low.id);
      expect(layerAt(e, const Offset(90, 10)).isBase, isTrue);
      var hidden = e.withLayer(high.id, (l) => l.copyWith(visible: false));
      expect(layerAt(hidden, const Offset(50, 50)).id, low.id);
    });

    var name = "a layer cut to a circle is not picked in its empty corners";
    test(name, () {
      var round =
          ImageLayer.picture("a", const Rect.fromLTWH(0, 0, 1000, 1000));
      round =
          round.copyWith(look: round.look!.copyWith(frame: ShapeKind.circle));
      var e = ImageElement(_box, layers: [ImageLayer.base, round]);
      expect(layerAt(e, const Offset(50, 50)).id, round.id,
          reason: "its middle is on it");
      expect(layerAt(e, const Offset(3, 3)).isBase, isTrue,
          reason: "its corner is past the circle");
    }, skip: _failingYet[name] ?? false);

    test("a mirrored layer cut to a shape is pressed where its shape is drawn",
        () {
      const rect = Rect.fromLTWH(0, 0, 100, 100);
      var outline = frameOutline(ShapeKind.arrow, rect);
      Offset mirrored(Offset p) => Offset(100 - p.dx, p.dy);
      // A point on the arrow whose mirror image is off it.
      Offset? on;
      for (var x = 5.0; x < 100 && on == null; x += 5) {
        for (var y = 5.0; y < 100 && on == null; y += 5) {
          var p = Offset(x, y);
          if (outline.contains(p) && !outline.contains(mirrored(p))) on = p;
        }
      }
      var arrow =
          ImageLayer.picture("a", const Rect.fromLTWH(0, 0, 1000, 1000));
      arrow = arrow.copyWith(
          look: arrow.look!.copyWith(frame: ShapeKind.arrow), flipX: true);
      var e = ImageElement(_box, layers: [ImageLayer.base, arrow]);
      expect(layerAt(e, mirrored(on!)).id, arrow.id,
          reason: "the arrow is drawn mirrored");
      expect(layerAt(e, on).isBase, isTrue,
          reason: "where it would be unmirrored is past it");
    });

    test("resizing a turned layer in a turned element keeps the far corner",
        () {
      var layer =
          ImageLayer.picture("a", const Rect.fromLTWH(250, 250, 500, 500))
              .placed(const Rect.fromLTWH(250, 250, 500, 500), turn: 30);
      var e = ImageElement(
          const ElementBase(
              id: "i", x: 0, y: 0, width: 100, height: 100, rotation: 20),
          layers: [ImageLayer.base, layer]);
      var space = LayerSpace.atRest(e, layer);
      var far = space.corners[0];
      // The bottom-right corner, pulled out.
      var to = space.corners[2] + const Offset(10, 5);
      var rect = space.resized(to, 2, (r, h, p) => boxResized(r, h, p));
      var next = e.withLayer(layer.id,
          (l) => l.placed(layerPlace(space.inner, rect), turn: l.turn));
      var after = LayerSpace.atRest(next, next.layerById(layer.id)!);
      expect((after.corners[0] - far).distance, lessThan(1e-6));
      expect((after.corners[2] - to).distance, lessThan(1e-6));
    });

    test("a layer turned to a point faces it", () {
      var layer =
          ImageLayer.picture("a", const Rect.fromLTWH(0, 0, 1000, 1000));
      var e = ImageElement(_box, layers: [ImageLayer.base, layer]);
      var space = LayerSpace.atRest(e, layer);
      expect(space.turnTo(const Offset(50, 0)), closeTo(0, 1e-9));
      expect(space.turnTo(const Offset(100, 50)), closeTo(90, 1e-9));
    });
  });

  test(
      "on a frame where a clip moves the picture, its layer is pressed where "
      "it is drawn", () {
    // Carried 100 across in two seconds; a layer over the right half.
    var e = ImageElement(
        _box.copyWith(
            width: 200,
            motion: const ElementMotion(clips: [
              MotionClip(id: "go", kind: MotionKind.action, length: 2, keys: {
                MotionProp.x: [
                  MotionKey(0, MotionNumber(0)),
                  MotionKey(2, MotionNumber(100))
                ],
              }),
            ], placed: [
              ClipPlacement(id: "p", clip: "go", length: 2)
            ])),
        assetId: "red",
        layers: [
          ImageLayer.base,
          ImageLayer.picture("blue", const Rect.fromLTWH(500, 0, 500, 1000)),
        ]);
    var doc = CanvasDocument(elements: [e], frames: 96, frameRate: 24);
    var on = placeOnPage(e, 24, doc, null);
    var layer = e.stack.last;
    // Halfway, the layer is drawn from 150 to 250 across: at rest it was
    // from 100 to 200.
    expect(layerAt(e, const Offset(225, 50), place: on.place, box: on.box).id,
        layer.id);
    expect(
        layerAt(e, const Offset(125, 50), place: on.place, box: on.box).isBase,
        isTrue,
        reason: "where the base is drawn now");
    expect(LayerSpace(e, layer, on.place, on.box).corners.first,
        const Offset(150, 0));
  });

  group("what a layer holds", () {
    // Every setting one kind of layer or another saves, on one layer.
    const foreign = <String, dynamic>{
      "look": {"asset": "x", "fit": "stretch", "w": 300, "h": 200},
      "flipX": true,
      "fy": true,
      "place": [10, 20, 300, 400],
      "fill": 0xFF336699,
      "adjust": {"k": "invert"},
      "texture": {"k": "grain"},
      "strokes": [
        {
          "k": "paint",
          "p": [0.1, 0.1, 0.2, 0.2],
          "r": 0.03
        }
      ],
      "mask": {
        "marks": [
          {
            "k": "brush",
            "p": [0.1, 0.1]
          }
        ]
      },
    };
    const owns = {
      LayerKind.base: {"flipX", "fy", "place"},
      LayerKind.picture: {"look", "flipX", "fy"},
      LayerKind.fill: {"fill", "mask"},
      LayerKind.adjustment: {"adjust", "mask"},
      LayerKind.texture: {"texture", "mask"},
      LayerKind.paint: {"strokes", "mask"},
    };

    test("a received layer keeps only what its kind draws", () {
      for (var kind in LayerKind.values) {
        var layer =
            ImageLayer.fromJson({"id": "l", "k": kind.name, ...foreign})!;
        var kept = layer.toJson().keys.where(foreign.containsKey).toSet();
        expect(kept, owns[kind], reason: kind.name);
        expect(layer.strokes.isEmpty, kind != LayerKind.paint,
            reason: "${kind.name}: strokes are a paint layer's");
        expect(layer.look == null, kind != LayerKind.picture,
            reason: "${kind.name}: a look is a picture layer's");
      }
    });

    test("a layer made with another kind's settings holds only its own", () {
      var fill = ImageLayer(
          id: "f",
          kind: LayerKind.fill,
          strokes: const [
            StrokeMark(kind: StrokeKind.paint, points: [Offset(0.5, 0.5)])
          ],
          basePlace: const Rect.fromLTWH(0, 0, 9, 9),
          flipX: true);
      expect(fill.strokes, isEmpty);
      expect(fill.basePlace, isNull);
      expect(fill.flipX, isFalse);
      expect(fill.content, isA<FillContent>());
    });

    test("a picture layer's look keeps only what a picture draws", () {
      var layer = ImageLayer.fromJson({
        "id": "l",
        "k": "picture",
        "look": {
          "kind": "image",
          "id": "inner",
          "name": "Inner",
          "x": 10,
          "y": 20,
          "w": 300,
          "h": 200,
          "rot": 12,
          "skx": 5,
          "opacity": 0.5,
          "blend": "multiply",
          "aspect": true,
          "asset": "inside",
          "fit": "contain",
          "box": {"pad": 9},
          "anim": {"preset": "fadeUp"},
          "layers": [
            {"id": "base", "k": "base"},
            {"id": "q", "k": "fill"}
          ],
          "frame": "star",
          "overlay": 0xFFFF0000,
          "overlayBlend": "screen",
        },
      })!;
      var look = layer.toJson()["look"] as Map<String, dynamic>;
      for (var gone in ["skx", "opacity", "blend", "anim", "layers"]) {
        expect(look.containsKey(gone), isFalse, reason: gone);
      }
      expect(look["id"], "");
      expect(look["box"], const BoxSpec(padding: 0).toJson());
      expect(layer.place, const Rect.fromLTWH(10, 20, 300, 200));
      expect(layer.turn, 12);
      expect(layer.look!.keepsProportions, isTrue);
      expect(layer.look!.fit, ImageFit.contain);
      expect(layer.look!.frame, ShapeKind.star);
      expect(layer.look!.colours.blend, OverlayBlend.screen);
    });

    test("a picture layer's look is saved as a picture element always was", () {
      var layer = ImageLayer.picture("blue", const Rect.fromLTWH(1, 2, 3, 4));
      var look = layer.toJson()["look"] as Map<String, dynamic>;
      expect(look.keys.toList(), [
        "kind",
        "id",
        "name",
        "x",
        "y",
        "w",
        "h",
        "aspect",
        "asset",
        "fit",
        "box"
      ]);
      var whole = ImageElement(
          const ElementBase(
              id: "", x: 1, y: 2, width: 3, height: 4, lockAspect: true),
          assetId: "blue",
          fit: ImageFit.stretch);
      // All but whether it clips, which an element writes and a look,
      // inside a picture that clips or not, does not have.
      expect(jsonEncode(look), jsonEncode(whole.toJson()..remove("clip")));
    });

    test("a base layer with any setting of its own is saved", () {
      var all = ImageLayer.base.copyWith(
          name: "Mine",
          visible: false,
          locked: true,
          loop: const ElementLoop(preset: LoopPreset.float),
          opacity: 0.5,
          blend: LayerBlend.multiply,
          clip: true,
          effects: const [LayerEffect(kind: EffectKind.dropShadow)],
          cue: VectorCue.after,
          cueGap: 3,
          cueLength: 9,
          basePlace: const Rect.fromLTWH(10, 10, 900, 900),
          flipX: true,
          flipY: true);
      expect(ImageLayer.base.plain, isTrue);
      expect(all.plain, isFalse);
      var json = all.toJson();
      // Each of them alone, as a received file or the panel would set it.
      var settings = json.keys.where((k) => k != "id" && k != "k").toList();
      expect(settings, hasLength(14), reason: "every setting a base has");
      for (var key in settings) {
        var one =
            ImageLayer.fromJson({"id": "base", "k": "base", key: json[key]})!;
        expect(one.plain, isFalse, reason: key);
        var e = ImageElement(_box, assetId: "red", layers: [one]);
        var back = elementFromJson(e.toJson()) as ImageElement;
        expect(jsonEncode(back.stack.single.toJson()), jsonEncode(one.toJson()),
            reason: "$key comes back");
      }
    });

    test("a copy of the picture keeps its colours in an action", () {
      const colours = PictureColours(
          filter: ImageFilterPreset.sepia,
          saturation: 1.4,
          brightness: 0.8,
          tint: Color(0x55FF0000),
          overlay: Color(0xFF00FF00),
          blend: OverlayBlend.multiply);
      var e = ImageElement(_box, assetId: "red");
      var copy = pictureCopy(e);
      copy = copy.copyWith(look: copy.look!.copyWith(colours: colours));
      var data = LookAction.of(e.withLayers([ImageLayer.base, copy]));
      var other = ImageElement(_box.copyWith(id: "o"), assetId: "harbour");
      var done = withLookApplied(
          other, LookAction.fromJson(jsonDecode(jsonEncode(data.toJson()))));
      var back = done.stack.firstWhere((l) => l.kind == LayerKind.picture);
      expect(back.look!.colours, colours);
      expect(back.look!.assetId, "harbour");
      expect(e.copyWith(colours: colours).colours, colours,
          reason: "the element's own are the same value");
    });
  });

  group("kept as it was", () {
    test("an adjustment's settings are grouped as their keys grouped them", () {
      // The panel shows these kinds a group at a time. Each setting is in
      // the group its key begins with, as it always has been, and no other
      // kind's settings are grouped.
      Map<String, List<String>> groupsOf(AdjustKind k) {
        var out = <String, List<String>>{};
        for (var p in k.params) {
          if (p.group case var g?) (out[g] ??= []).add(p.key);
        }
        return out;
      }

      List<String> keys(String band) => [
            for (var end in ["Hue", "Sat", "Lum"]) "$band$end"
          ];
      expect(groupsOf(AdjustKind.colourMixer), {
        for (var b in [
          "red", "orange", "yellow", "green", "aqua", "blue", "purple", //
          "magenta",
        ])
          b: keys(b),
      });
      expect(groupsOf(AdjustKind.colourBalance), {
        for (var t in ["shadows", "mids", "highs"])
          t: ["${t}Red", "${t}Green", "${t}Blue"],
      });
      expect(groupsOf(AdjustKind.channelMixer), {
        "r": ["rr", "rg", "rb"],
        "g": ["gr", "gg", "gb"],
        "b": ["br", "bg", "bb"],
      });
      for (var k in AdjustKind.values) {
        if (k == AdjustKind.colourMixer ||
            k == AdjustKind.colourBalance ||
            k == AdjustKind.channelMixer) {
          expect(k.params.every((p) => p.group != null), isTrue,
              reason: "${k.name}: every setting in a group");
        } else {
          expect(groupsOf(k), isEmpty, reason: k.name);
        }
      }
    });

    test("a picture's panel remembers what is open by the names it always had",
        () {
      // A person's open and shut sections are found again by these.
      expect(
          ImageMemory.section("picture", "position"), "image.picture.position");
      expect(ImageMemory.section("adjustment", "own"), "image.adjustment.own");
      expect(ImageMemory.section("paint", "blend"), "image.paint.blend");
      for (var card in ["filter", "adjust", "texture", "brush", "blend"]) {
        expect(ImageMemory.tiles(card), "image.tiles.$card");
      }
      expect(ImageMemory.arrange, "image.arrange");
      expect(ImageMemory.actions, "image.actions");
      expect(ImageMemory.frame, "image.frame");
      expect(ImageMemory.box, "image");
      expect(ImageMemory.layersList, "imageLayersList");
    });

    test("a copied layer's id is made as every new layer's is", () {
      // Ids saved by an earlier scheme, "l" and a number, are read as they
      // are.
      var fill = ImageLayer.solid(const PaintSpec(Color(0xFF112233)));
      var old = ImageLayer.fromJson({...fill.toJson(), "id": "l3"})!;
      expect(old.id, "l3");
      var e =
          ImageElement(_box, assetId: "red", layers: [ImageLayer.base, old]);
      var copied = withLayerCopied(e, "l3")!;
      expect([for (var l in copied.element.stack) l.id],
          [baseLayerId, "l3", copied.id]);
      var scheme = RegExp(r"^e[0-9a-z]+_[0-9a-z]+$");
      expect(fill.id, matches(scheme), reason: "a new layer's");
      expect(copied.id, matches(scheme));
    });
  });
}
