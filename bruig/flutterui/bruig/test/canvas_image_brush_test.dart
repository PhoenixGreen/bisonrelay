import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bruig/plugin_system/canvas/export/canvas_export.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_geometry.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_animation.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_loop.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_layers.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_strokes.dart';
import 'package:bruig/plugin_system/canvas/render/image_silhouette.dart';
import 'package:bruig/plugin_system/canvas/render/raster_cache.dart';
import 'package:bruig/plugin_system/canvas/render/render_caches.dart';
import 'package:bruig/plugin_system/canvas/render/retouch_painter.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_storage.dart';
import 'package:bruig/plugin_system/canvas/storage/saved_preset_store.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controller/image_tools.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/canvas_stage.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/canvas_stage_painter.dart';

import 'support/canvas_app.dart';
import 'support/canvas_panel_helpers.dart';
import 'support/canvas_sidebar_host.dart';

// canvas_image_brush_test.dart is brushwork: paint on a paint layer, and the
// retouching done to a picture -- drawn, and drawn with on the stage.

/// _failingYet are the tests here of what the app does not do yet, each
/// with why, skipped until it does.
const _failingYet = <String, String>{};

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

StrokeMark _across(StrokeKind kind,
        {double y = 0.5,
        double strength = 1,
        ui.Color colour = const ui.Color(0xFFFF0000),
        Offset source = Offset.zero}) =>
    StrokeMark(
        kind: kind,
        points: [Offset(0.1, y), Offset(0.9, y)],
        radius: 0.1,
        hardness: 1,
        strength: strength,
        colour: colour,
        source: source);

void main() {
  test("strokes come back as they were saved", () {
    var paint = ImageLayer.painting().copyWith(strokes: [
      const StrokeMark(
          kind: StrokeKind.paint,
          points: [Offset(0.1, 0.2), Offset(0.3, 0.4)],
          pressure: [0.5, 1],
          colour: ui.Color(0xFF00FF00),
          strength: 0.5),
    ]);
    var e = ImageElement(_box, assetId: "white", retouch: [
      const StrokeMark(
          kind: StrokeKind.clone,
          points: [Offset(0.5, 0.5)],
          source: Offset(-0.25, 0.1)),
    ], layers: [
      ImageLayer.base,
      paint
    ]);
    var back = elementFromJson(e.toJson()) as ImageElement;
    var s = back.layers[1].strokes.single;
    expect(back.layers[1].kind, LayerKind.paint);
    expect(s.points, paint.strokes.single.points);
    expect(s.pressure, [0.5, 1]);
    expect(s.colour, const ui.Color(0xFF00FF00));
    expect(s.strength, 0.5);
    expect(back.retouch.single.kind, StrokeKind.clone);
    expect(back.retouch.single.source, const Offset(-0.25, 0.1));
  });

  group("drawing", () {
    late _Pictures images;
    setUpAll(() async {
      images = _Pictures({
        "white": await _picture(10, 10, (x, y) => [255, 255, 255, 255]),
        "grey": await _picture(20, 20, (x, y) => [100, 100, 100, 255]),
        "halves": await _picture(
            20, 20, (x, y) => x < 10 ? [255, 0, 0, 255] : [0, 0, 255, 255]),
        "ramp": await _picture(40, 40, (x, y) {
          // Dark grey to light over four pixels: an edge, a little soft.
          var v = (60 + (x - 18) / 4 * 140).clamp(60, 200).round();
          return [v, v, v, 255];
        }),
        // Grey with a wide black square in the middle: wider than a brush.
        "patch": await _picture(40, 40, (x, y) {
          var inside = x >= 12 && x < 28 && y >= 12 && y < 28;
          return inside ? [0, 0, 0, 255] : [120, 120, 120, 255];
        }),
        // Stripes two pixels wide, with a black spot in the middle.
        "stripes": await _picture(40, 40, (x, y) {
          var d = (Offset(x + 0.5, y + 0.5) - const Offset(20, 20)).distance;
          if (d < 3) return [0, 0, 0, 255];
          var v = x % 4 < 2 ? 70 : 170;
          return [v, v, v, 255];
        }),
        "spot": await _picture(40, 40, (x, y) {
          var d = (Offset(x + 0.5, y + 0.5) - const Offset(20, 20)).distance;
          return d < 3 ? [0, 0, 0, 255] : [100, 160, 100, 255];
        }),
      });
    });

    Future<Uint8List> render(ImageElement e) async {
      var document = CanvasDocument(
          size: const CanvasSize(width: 100, ratio: CanvasRatio.square),
          elements: [e]);
      var image = await renderFrame(document, images: images);
      try {
        var raw =
            await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
        return raw!.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    }

    List<int> at(Uint8List p, int x, int y) {
      var i = (y * 100 + x) * 4;
      return [p[i], p[i + 1], p[i + 2]];
    }

    ImageElement painted(List<StrokeMark> strokes, {String id = "i"}) =>
        ImageElement(ElementBase(id: id, x: 0, y: 0, width: 100, height: 100),
            assetId: "white",
            fit: ImageFit.stretch,
            layers: [
              ImageLayer.base,
              ImageLayer(id: "paint", kind: LayerKind.paint, strokes: strokes),
            ]);

    test("a brush's tip and the pen's lean come back as they were saved", () {
      const tip = BrushTip(
          roundness: 0.2,
          angle: 30,
          followTilt: true,
          spacing: 0.1,
          scatter: 0.4,
          grain: 0.5,
          pressureSize: 0.3,
          pressureOpacity: 0.6,
          pressureCurve: 1.5,
          tiltSize: 1);
      var s = const StrokeMark(
          kind: StrokeKind.paint,
          points: [Offset(0.1, 0.2), Offset(0.3, 0.4)],
          tip: tip,
          tilt: [Offset(0.5, -0.25), Offset(0.25, 0)]);
      var back = StrokeMark.fromJson(s.toJson());
      expect(back.tip, tip);
      expect(back.tilt, s.tilt);
      // And a stroke from before there were tips is the round brush.
      expect(StrokeMark.fromJson(_across(StrokeKind.paint).toJson()).tip,
          const BrushTip());
    });

    // Ten pixels either side of the line at y = 50 for a round brush; how far
    // the paint reaches up from it tells a round tip from a flat one.
    int reachUp(Uint8List p) {
      var up = 0;
      for (var y = 50; y >= 30; y--) {
        if (at(p, 50, y)[1] < 128) up = 50 - y;
      }
      return up;
    }

    StrokeMark tipped(BrushTip tip,
            {List<Offset> tilt = const [], List<double> pressure = const []}) =>
        StrokeMark(
            kind: StrokeKind.paint,
            points: const [Offset(0.1, 0.5), Offset(0.9, 0.5)],
            pressure: pressure,
            radius: 0.1,
            hardness: 1,
            colour: const ui.Color(0xFFFF0000),
            tip: tip,
            tilt: tilt);

    test("a flat nib lying along the line is thin across it", () async {
      var round = reachUp(await render(painted([tipped(const BrushTip())])));
      var flat = reachUp(await render(
          painted([tipped(const BrushTip(roundness: 0.2, spacing: 0.1))])));
      expect(round, greaterThanOrEqualTo(8));
      expect(flat, lessThanOrEqualTo(3), reason: "a fifth as tall: $flat");
    });

    test("a nib that follows the pen turns as the pen leans", () async {
      const nib = BrushTip(roundness: 0.2, spacing: 0.1, followTilt: true);
      // Leaning across: the nib stands upright, broad across the line.
      var leaning = reachUp(await render(painted([
        tipped(nib, tilt: const [Offset(1, 0), Offset(1, 0)])
      ])));
      // Upright, with no lean to follow, it lies at its own angle.
      var upright = reachUp(await render(painted([tipped(nib)])));
      expect(leaning, greaterThanOrEqualTo(8));
      expect(upright, lessThanOrEqualTo(3));
    });

    test("grain leaves gaps in the paint", () async {
      int red(Uint8List p) {
        var n = 0;
        for (var x = 15; x < 85; x++) {
          for (var y = 42; y < 58; y++) {
            if (at(p, x, y)[1] < 128) n++;
          }
        }
        return n;
      }

      var solid = red(await render(painted([tipped(const BrushTip())])));
      var grainy = red(await render(
          painted([tipped(const BrushTip(grain: 0.9, spacing: 0.6))])));
      expect(grainy, lessThan(solid * 0.9), reason: "$grainy of $solid");
    });

    test("a light touch fades the paint where the brush says so", () async {
      var firm = await render(painted([
        tipped(const BrushTip(pressureSize: 0, pressureOpacity: 1),
            pressure: const [1, 1])
      ]));
      var light = await render(painted([
        tipped(const BrushTip(pressureSize: 0, pressureOpacity: 1),
            pressure: const [0.3, 0.3])
      ]));
      expect(at(firm, 50, 50), [255, 0, 0]);
      expect(at(light, 50, 50)[1], greaterThan(60),
          reason: "lighter, the white showing through");
    });

    test("paint lies where it was painted", () async {
      var p = await render(painted([_across(StrokeKind.paint)]));
      expect(at(p, 50, 50), [255, 0, 0]);
      expect(at(p, 50, 20), [255, 255, 255]);
    });

    test("the eraser takes paint off, and nothing under it", () async {
      var p = await render(painted([
        _across(StrokeKind.paint),
        const StrokeMark(
            kind: StrokeKind.erase,
            points: [Offset(0.5, 0.3), Offset(0.5, 0.7)],
            radius: 0.1,
            hardness: 1),
      ]));
      expect(at(p, 50, 50), [255, 255, 255], reason: "the picture shows");
      expect(at(p, 20, 50), [255, 0, 0], reason: "and the rest of the paint");
    });

    test("strength is how much one stroke lays down", () async {
      var p = await render(painted([_across(StrokeKind.paint, strength: 0.5)]));
      expect(at(p, 50, 50)[1], closeTo(128, 4));
    });

    test("strokes drawn on to a long list draw what a fresh one would",
        () async {
      // The strokes before the last are kept flattened from frame to frame;
      // a pile grown one at a time must come out as the whole pile does.
      var strokes = [
        for (var i = 0; i < 30; i++)
          _across(StrokeKind.paint,
              y: 0.05 + i * 0.03,
              colour: ui.Color.fromARGB(255, i * 8, 255 - i * 8, 100))
      ];
      for (var n = 1; n <= strokes.length; n++) {
        await render(painted(strokes.sublist(0, n)));
      }
      var grown = await render(painted(strokes));
      var fresh = await render(painted(strokes, id: "fresh"));
      // Flattened, the older strokes are drawn from pixels a little finer
      // than the canvas: an edge may differ by a few levels, nothing more.
      var worst = 0;
      for (var i = 0; i < grown.length; i++) {
        var d = (grown[i] - fresh[i]).abs();
        if (d > worst) worst = d;
      }
      expect(worst, lessThan(48));
      var off = 0;
      for (var i = 0; i < grown.length; i++) {
        if ((grown[i] - fresh[i]).abs() > 6) off++;
      }
      expect(off / grown.length, lessThan(0.01));
    });

    ImageElement retouched(String asset, List<StrokeMark> marks) =>
        ImageElement(_box,
            assetId: asset, fit: ImageFit.stretch, retouch: marks);

    test("clone copies from where its source is", () async {
      // Over the blue right half, copying from half the picture to the left.
      var p = await render(retouched("halves", [
        const StrokeMark(
            kind: StrokeKind.clone,
            points: [Offset(0.75, 0.3), Offset(0.75, 0.7)],
            radius: 0.1,
            hardness: 1,
            source: Offset(-0.5, 0)),
      ]));
      expect(at(p, 75, 50), [255, 0, 0]);
      expect(at(p, 90, 50), [0, 0, 255], reason: "only where it went");
    });

    test("retouching on a paint layer works on every layer under it", () async {
      // Green painted on the left, on a layer of its own over the picture;
      // a clone on a second paint layer copies it to the right.
      var e =
          ImageElement(_box, assetId: "white", fit: ImageFit.stretch, layers: [
        ImageLayer.base,
        ImageLayer(id: "paint", kind: LayerKind.paint, strokes: [
          StrokeMark(
              kind: StrokeKind.paint,
              points: const [Offset(0.1, 0.3), Offset(0.4, 0.3)],
              radius: 0.08,
              hardness: 1,
              colour: const ui.Color(0xFF00FF00)),
        ]),
        ImageLayer(id: "retouch", kind: LayerKind.paint, strokes: [
          const StrokeMark(
              kind: StrokeKind.clone,
              points: [Offset(0.6, 0.3), Offset(0.9, 0.3)],
              radius: 0.08,
              hardness: 1,
              source: Offset(-0.5, 0)),
        ]),
      ]);
      var p = await render(e);
      expect(at(p, 25, 30), [0, 255, 0]);
      expect(at(p, 75, 30), [0, 255, 0], reason: "copied from the layer under");
      expect(at(p, 75, 70), [255, 255, 255], reason: "only where it went");
    });

    test("a drift loop pans across the picture the length of the scene",
        () async {
      // Red on the left half, blue on the right, held twice as close: the
      // middle of the frame is red at the start and blue by the end.
      var e = ImageElement(_box,
          assetId: "halves",
          fit: ImageFit.cover,
          animation: ElementAnimation(
              loop: ElementLoop(
                  preset: LoopPreset.driftRight,
                  strength: 1 / driftPerStrength)));
      Future<List<int>> middleAt(int frame) async {
        var document = CanvasDocument(
            size: const CanvasSize(width: 100, ratio: CanvasRatio.square),
            frames: 11,
            elements: [e]);
        var image = await renderFrame(document, images: images, frame: frame);
        try {
          var raw = await image.toByteData(
              format: ui.ImageByteFormat.rawStraightRgba);
          return at(raw!.buffer.asUint8List(), 50, 50);
        } finally {
          image.dispose();
        }
      }

      expect(await middleAt(0), [255, 0, 0]);
      expect(await middleAt(10), [0, 0, 255]);
      var back = elementFromJson(e.toJson()) as ImageElement;
      expect(back.animation.loop.preset, LoopPreset.driftRight);
    });

    test("a drift goes once across its span, and holds at the end", () {
      const loop = ElementLoop(preset: LoopPreset.driftIn, from: 10, to: 20);
      expect(loop.driftAt(0, last: 99), 0);
      expect(loop.driftAt(15, last: 99), closeTo(0.5, 1e-9));
      expect(loop.driftAt(60, last: 99), 1);
      expect(loop.phaseAt(15, last: 99), isNull,
          reason: "it does not go round");
    });

    test("a spot retouched away stays away when gone over again", () async {
      // Grey, with a dark band across the middle: the thing taken out.
      var picture = await _picture(40, 40,
          (x, y) => y >= 18 && y < 22 ? [0, 0, 0, 255] : [100, 100, 100, 255]);
      const size = Size(40, 40);
      // Cloned over from below, then blurred: the blur works on the grey the
      // clone left, not on the band that was there before it.
      var cover = _across(StrokeKind.clone, source: const Offset(0, 0.3));
      var blur = _across(StrokeKind.blur);
      var elsewhere = _across(StrokeKind.blur, y: 0.05);
      for (var marks in [
        [cover, blur],
        [cover, blur, elsewhere],
      ]) {
        var recorder = ui.PictureRecorder();
        var canvas = Canvas(recorder);
        canvas.drawImage(picture, Offset.zero, Paint());
        paintRetouchKept(canvas, picture, size, marks, null);
        var image = await recorder.endRecording().toImage(40, 40);
        var raw = (await image.toByteData(
                format: ui.ImageByteFormat.rawStraightRgba))!
            .buffer
            .asUint8List();
        image.dispose();
        for (var y = 18; y < 22; y++) {
          expect(raw[(y * 40 + 20) * 4], greaterThan(90),
              reason: "row $y, ${marks.length} strokes: the band came back");
        }
      }
      picture.dispose();
    });

    test("strokes kept as pixels draw what drawing them all afresh does",
        () async {
      var picture = images.images["halves"]!;
      const size = Size(20, 20);
      var marks = [
        _across(StrokeKind.blur, y: 0.2),
        _across(StrokeKind.dodge, y: 0.45),
        _across(StrokeKind.clone, y: 0.7, source: const Offset(0.3, 0)),
        _across(StrokeKind.blur, y: 0.85),
      ];
      Future<Uint8List> draw(void Function(Canvas) paint) async {
        var recorder = ui.PictureRecorder();
        var canvas = Canvas(recorder);
        canvas.drawImage(picture, Offset.zero, Paint());
        paint(canvas);
        var image = await recorder.endRecording().toImage(20, 20);
        try {
          return (await image.toByteData(
                  format: ui.ImageByteFormat.rawStraightRgba))!
              .buffer
              .asUint8List();
        } finally {
          image.dispose();
        }
      }

      // Each stroke worked on what the strokes before it left.
      var all = retouchedPicture(picture, marks);
      var fresh = await draw((c) => c.drawImage(all, Offset.zero, Paint()));
      all.dispose();
      var drawn = RasterCache.instance.drawn;
      var kept =
          await draw((c) => paintRetouchKept(c, picture, size, marks, null));
      expect(RasterCache.instance.drawn, drawn + 1);
      var worst = 0;
      for (var i = 0; i < fresh.length; i++) {
        worst = math.max(worst, (fresh[i] - kept[i]).abs());
      }
      expect(worst, lessThan(6));

      // The next stroke grows: the ones before it are not drawn again.
      var grown = [
        ...marks.sublist(0, 3),
        marks.last.copyWith(points: [
          ...marks.last.points,
          const Offset(0.95, 0.9),
        ])
      ];
      await draw((c) => paintRetouchKept(c, picture, size, grown, null));
      expect(RasterCache.instance.drawn, drawn + 1);
    });

    test("the base picture flipped is drawn mirrored", () async {
      ImageElement halves({bool flip = false}) => ImageElement(_box,
          assetId: "halves",
          fit: ImageFit.stretch,
          layers: [ImageLayer.base.copyWith(flipX: flip)]);
      var plain = await render(halves());
      expect(at(plain, 20, 50), [255, 0, 0]);
      var flipped = await render(halves(flip: true));
      expect(at(flipped, 20, 50), [0, 0, 255], reason: "blue on the left now");
      expect(at(flipped, 80, 50), [255, 0, 0]);
    });

    test("a picture with layers is cropped, not zoomed", () async {
      // Red on the left half, blue on the right, under an empty paint layer.
      ImageElement halves({bool flip = false}) =>
          ImageElement(_box, assetId: "halves", fit: ImageFit.stretch, layers: [
            ImageLayer.base.copyWith(flipX: flip),
            ImageLayer(id: "paint", kind: LayerKind.paint),
          ]);
      bool red(List<int> p) => p[0] > 200 && p[2] < 60;
      bool blue(List<int> p) => p[2] > 200 && p[0] < 60;

      // The left half of the picture cropped off: the blue stays where it
      // was, and the red is gone -- not the blue blown up to fill the frame.
      var cropped = halves().croppedTo(const ImageCrop(left: 0.5, right: 1));
      expect(cropped.bounds, halves().bounds, reason: "the frame stays");
      var p = await render(cropped);
      expect(blue(at(p, 75, 50)), isTrue);
      expect(blue(at(p, 25, 50)) || red(at(p, 25, 50)), isFalse,
          reason: "nothing where the red was: ${at(p, 25, 50)}");

      // Flipped, the picture's left -- the red -- is on the right.
      var flipped = await render(
          halves(flip: true).croppedTo(const ImageCrop(left: 0.5, right: 1)));
      expect(blue(at(flipped, 25, 50)), isTrue);
      expect(blue(at(flipped, 75, 50)) || red(at(flipped, 75, 50)), isFalse);
    });

    test("spot heal fills the spot with what is round it", () async {
      var plain = await render(retouched("spot", const []));
      expect(at(plain, 50, 50)[1], lessThan(30));
      var p = await render(retouched("spot", [
        const StrokeMark(
            kind: StrokeKind.heal,
            points: [Offset(0.5, 0.5)],
            radius: 0.12,
            hardness: 0.8),
      ]));
      var healed = at(p, 50, 50);
      expect(healed[1], closeTo(160, 25), reason: "$healed");
      expect(healed[0], closeTo(100, 25));
    });

    test("a heal brings back the texture round the spot, not a smudge",
        () async {
      ImageElement healed({required bool texture}) => retouched("stripes", [
            StrokeMark(
                kind: StrokeKind.heal,
                points: const [Offset(0.5, 0.5)],
                radius: 0.12,
                hardness: 0.8,
                source: texture
                    ? healSource(
                        const Offset(0.5, 0.5), 0.12, const Size(40, 40))
                    : Offset.zero),
          ]);
      // Across the middle row, where the spot was.
      Future<List<int>> row(ImageElement e) async {
        var p = await render(e);
        return [for (var x = 44; x <= 56; x++) at(p, x, 50)[0]];
      }

      double spread(List<int> v) =>
          (v.reduce(math.max) - v.reduce(math.min)).toDouble();
      double mean(List<int> v) => v.reduce((a, b) => a + b) / v.length;

      var smudge = await row(healed(texture: false));
      expect(spread(smudge), lessThan(40), reason: "the old heal: flat");
      var textured = await row(healed(texture: true));
      expect(spread(textured), greaterThan(60),
          reason: "the stripes carried in: $textured");
      expect(mean(textured), closeTo(120, 30),
          reason: "at the light of what is round it: $textured");
      expect(textured.reduce(math.min), greaterThan(30),
          reason: "no black spot left: $textured");
    });

    test("a heal across a wide area leaves no hole in the middle", () async {
      // A narrow brush scribbled back and forth over the whole square.
      var points = [
        for (var row = 0; row <= 10; row++) ...[
          Offset(0.28, 0.28 + row * 0.044),
          Offset(0.72, 0.28 + row * 0.044),
        ]
      ];
      for (var texture in [false, true]) {
        var p = await render(retouched("patch", [
          StrokeMark(
              kind: StrokeKind.heal,
              points: points,
              radius: 0.05,
              hardness: 0.9,
              source: texture
                  ? healSource(const Offset(0.5, 0.5), 0.05, const Size(40, 40))
                  : Offset.zero),
        ]));
        var middle = at(p, 50, 50);
        expect(middle[0], greaterThan(80),
            reason: "filled from round it, not black: $middle "
                "(${texture ? "textured" : "plain"})");
      }
    });

    test("dodge lightens and burn darkens", () async {
      var light = await render(retouched("grey", [_across(StrokeKind.dodge)]));
      var dark = await render(retouched("grey", [_across(StrokeKind.burn)]));
      expect(at(light, 50, 50)[0], greaterThan(150));
      expect(at(dark, 50, 50)[0], lessThan(70));
      expect(at(light, 50, 15)[0], closeTo(100, 3), reason: "only on the way");
    });

    test("sharpening pushes an edge apart, and leaves flat alone", () async {
      // A ramp from dark grey to light: an unsharp mask works at its bends,
      // darkening the foot and lightening the shoulder.
      var p = await render(retouched("ramp", [
        const StrokeMark(
            kind: StrokeKind.sharpen,
            points: [Offset(0.5, 0.1), Offset(0.5, 0.9)],
            radius: 0.45,
            hardness: 1),
      ]));
      var plain = await render(retouched("ramp", const []));
      expect(at(p, 44, 50)[0], lessThan(at(plain, 44, 50)[0] - 3),
          reason: "the foot darker");
      expect(at(p, 56, 50)[0], greaterThan(at(plain, 56, 50)[0] + 3),
          reason: "the shoulder lighter");
      var flat = await render(retouched("grey", [
        const StrokeMark(
            kind: StrokeKind.sharpen,
            points: [Offset(0.5, 0.5)],
            radius: 0.3,
            hardness: 1),
      ]));
      expect(at(flat, 50, 50)[0], closeTo(100, 3));
    });

    test(
        "the blurs sharpening is worked from are let go of with the other "
        "caches", () async {
      await render(retouched("ramp", [
        const StrokeMark(
            kind: StrokeKind.sharpen,
            points: [Offset(0.5, 0.1), Offset(0.5, 0.9)],
            radius: 0.45,
            hardness: 1),
      ]));
      expect(blursKeptForTest, greaterThan(0), reason: "one was made");
      clearRenderCaches();
      expect(blursKeptForTest, 0);
    });

    test("smudging carries a colour along the stroke", () async {
      // Dragged from the red half into the blue.
      var p = await render(retouched("halves", [
        const StrokeMark(
            kind: StrokeKind.smudge,
            points: [Offset(0.3, 0.5), Offset(0.7, 0.5)],
            radius: 0.12,
            hardness: 0.6),
      ]));
      var carried = at(p, 62, 50);
      expect(carried[0], greaterThan(60), reason: "red in the blue: $carried");
      expect(at(p, 62, 15)[0], lessThan(10), reason: "only where it went");
    });

    test("the blur brush softens an edge", () async {
      var p = await render(retouched("halves", [
        const StrokeMark(
            kind: StrokeKind.blur,
            points: [Offset(0.5, 0.2), Offset(0.5, 0.8)],
            radius: 0.15,
            hardness: 1),
      ]));
      var edge = at(p, 48, 50);
      expect(edge[0], lessThan(240));
      expect(edge[2], greaterThan(15));
    });
  });

  group("on the stage", () {
    Future<(CanvasController, Offset Function(Offset))> open(
        WidgetTester tester, ImageTool tool,
        {String asset = "white"}) async {
      var key = GlobalKey<CanvasStageState>();
      var c = CanvasController(const CanvasDocument().addElement(ImageElement(
          const ElementBase(id: "i", x: 100, y: 100, width: 200, height: 200),
          assetId: asset,
          fit: ImageFit.stretch)));
      addTearDown(c.dispose);
      setTestScreen(tester, const Size(800, 600));
      await tester.pumpWidget(canvasApp(SizedBox(
          width: 800,
          height: 600,
          child: CanvasStage(key: key, controller: c))));
      await tester.runAsync(() async {
        c.images.putForTest(
            asset, await _picture(40, 40, (x, y) => [200, 200, 200, 255]));
      });
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      c.selectOnly("i");
      c.editImage("i");
      c.imageTool = tool;
      await tester.pumpAndSettle();
      var stage = key.currentState!;
      var scale = stage.pageRect.width / c.document.size.width;
      return (c, (Offset p) => stage.pageRect.topLeft + p * scale);
    }

    ImageElement now(CanvasController c) =>
        c.document.elementById("i")! as ImageElement;

    testWidgets("painting on a picture makes a paint layer for it",
        semanticsEnabled: false, (tester) async {
      var (c, screen) = await open(tester, ImageTool.paint);
      await tester.dragFrom(
          screen(const Offset(150, 200)), const Offset(60, 0));
      await tester.pumpAndSettle();
      var paint = now(c).stack.last;
      expect(paint.kind, LayerKind.paint);
      expect(c.imageLayer, paint.id);
      expect(paint.strokes.single.kind, StrokeKind.paint);
      expect(paint.strokes.single.points.first.dx, closeTo(0.25, 0.02));
      expect(paint.strokes.single.colour, c.paintColour);

      c.undo();
      expect(now(c).stack, hasLength(1),
          reason: "the layer and the stroke are one step");
    });

    testWidgets("Option paints with the eraser", semanticsEnabled: false,
        (tester) async {
      var (c, screen) = await open(tester, ImageTool.paint);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.dragFrom(
          screen(const Offset(150, 200)), const Offset(60, 0));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(now(c).stack.last.strokes.single.kind, StrokeKind.erase);
    });

    testWidgets("clone wants a source, then keeps its distance from it",
        semanticsEnabled: false, (tester) async {
      var (c, screen) = await open(tester, ImageTool.clone);
      await tester.dragFrom(
          screen(const Offset(250, 200)), const Offset(20, 0));
      await tester.pumpAndSettle();
      expect(now(c).retouch, isEmpty);
      expect(c.maskNote, contains("Option-click"));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.tapAt(screen(const Offset(150, 200)));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(c.cloneFrom!.dx, closeTo(0.25, 0.02));

      await tester.dragFrom(
          screen(const Offset(250, 200)), const Offset(20, 0));
      await tester.pumpAndSettle();
      await tester.dragFrom(
          screen(const Offset(250, 250)), const Offset(20, 0));
      await tester.pumpAndSettle();
      var marks = now(c).retouch;
      expect(marks, hasLength(2));
      expect(marks[0].source.dx, closeTo(-0.5, 0.03));
      expect(marks[1].source, marks[0].source, reason: "aligned");

      // Escape deselects the point, then puts the tool down, and only then
      // closes the picture.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(c.cloneFrom, isNull);
      expect(c.imageEditing, "i");
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(c.imageTool, ImageTool.move);
      expect(c.imageEditing, "i");
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      expect(c.imageEditing, isNull);
    });

    testWidgets("cloning every layer goes on a Retouch layer of the frame",
        semanticsEnabled: false, (tester) async {
      var (c, screen) = await open(tester, ImageTool.clone);
      c.retouchWholeFrame = true;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.tapAt(screen(const Offset(150, 200)));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(c.cloneFrom!.dx, closeTo(0.25, 0.02));

      await tester.dragFrom(
          screen(const Offset(250, 200)), const Offset(20, 0));
      await tester.pumpAndSettle();
      var layer = now(c).stack.last;
      expect(layer.kind, LayerKind.paint);
      expect(layer.isRetouchLayer, isTrue);
      expect(layer.name, "Retouch");
      expect(c.imageLayer, layer.id);
      expect(layer.strokes.single.kind, StrokeKind.clone);
      expect(layer.strokes.single.points.first.dx, closeTo(0.75, 0.02));
      expect(layer.strokes.single.source.dx, closeTo(-0.5, 0.03));
      expect(now(c).retouch, isEmpty, reason: "not the picture's own");

      // The next stroke goes on the same layer.
      await tester.dragFrom(
          screen(const Offset(250, 250)), const Offset(20, 0));
      await tester.pumpAndSettle();
      expect(now(c).stack, hasLength(2));
      expect(now(c).stack.last.strokes, hasLength(2));

      c.undo();
      c.undo();
      expect(now(c).stack, hasLength(1),
          reason: "the layer and its first stroke are one step");
    });

    testWidgets("the brush's ring stays under the pointer through a stroke",
        semanticsEnabled: false, (tester) async {
      var (c, screen) = await open(tester, ImageTool.brush);
      Offset? ring() {
        for (var w
            in tester.widgetList<CustomPaint>(find.byType(CustomPaint))) {
          if (w.painter case StagePainter p) {
            if (p.inputs.tools.layers?.ring case (var at, _)) return at;
          }
        }
        return null;
      }

      var g = await tester.startGesture(screen(const Offset(150, 200)));
      await tester.pump();
      await g.moveTo(screen(const Offset(200, 220)));
      await tester.pump();
      await g.moveTo(screen(const Offset(240, 240)));
      await tester.pump();
      var at = ring();
      expect(at, isNotNull);
      expect((at! - const Offset(240, 240)).distance, lessThan(1),
          reason: "where the pointer is, not where the stroke began");
      await g.up();
      await tester.pumpAndSettle();
    });

    testWidgets("a lasso shows its outline as it is drawn",
        semanticsEnabled: false, (tester) async {
      var (c, screen) = await open(tester, ImageTool.lasso);
      List<Offset>? outline() {
        for (var w
            in tester.widgetList<CustomPaint>(find.byType(CustomPaint))) {
          if (w.painter case StagePainter p) {
            if (p.inputs.tools.layers?.lasso case var l?) return l;
          }
        }
        return null;
      }

      var g = await tester.startGesture(screen(const Offset(150, 150)));
      await tester.pump();
      for (var p in const [Offset(250, 150), Offset(250, 250)]) {
        await g.moveTo(screen(p));
        await tester.pump();
      }
      var drawn = outline();
      expect(drawn, isNotNull, reason: "shown while it is drawn");
      expect(drawn!.length, greaterThanOrEqualTo(3));
      expect((drawn.last - const Offset(250, 250)).distance, lessThan(2),
          reason: "running to the pointer");
      await g.up();
      await tester.pumpAndSettle();
      expect(outline(), isNull, reason: "gone once it is closed");
    });

    testWidgets("Option turns dodging into burning", semanticsEnabled: false,
        (tester) async {
      var (c, screen) = await open(tester, ImageTool.dodge);
      await tester.dragFrom(
          screen(const Offset(150, 200)), const Offset(30, 0));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.dragFrom(
          screen(const Offset(150, 250)), const Offset(30, 0));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect([for (var m in now(c).retouch) m.kind],
          [StrokeKind.dodge, StrokeKind.burn]);
    });

    testWidgets("the tools' keys", semanticsEnabled: false, (tester) async {
      var (c, _) = await open(tester, ImageTool.move);
      for (var (key, tool) in const [
        (LogicalKeyboardKey.keyP, ImageTool.paint),
        (LogicalKeyboardKey.keyE, ImageTool.erase),
        (LogicalKeyboardKey.keyS, ImageTool.clone),
        (LogicalKeyboardKey.keyJ, ImageTool.heal),
        (LogicalKeyboardKey.keyO, ImageTool.dodge),
        (LogicalKeyboardKey.keyU, ImageTool.soften),
        (LogicalKeyboardKey.keyY, ImageTool.sharpen),
        (LogicalKeyboardKey.keyM, ImageTool.smudge),
      ]) {
        await tester.sendKeyEvent(key);
        expect(c.imageTool, tool);
      }
      var size = c.paintSize;
      await tester.sendKeyEvent(LogicalKeyboardKey.bracketRight);
      expect(c.paintSize, greaterThan(size));
    });
  });

  testWidgets("a paint layer's strokes are taken back from the panel",
      semanticsEnabled: false, (tester) async {
    SharedPreferences.setMockInitialValues({});
    var layer = ImageLayer(id: "paint", kind: LayerKind.paint, strokes: [
      _across(StrokeKind.paint),
      _across(StrokeKind.paint, y: 0.2)
    ]);
    var c = CanvasController(const CanvasDocument().addElement(ImageElement(
        _box,
        assetId: "white",
        layers: [ImageLayer.base, layer])));
    addTearDown(c.dispose);
    c.selectOnly("i");
    c.editImage("i", layer: "paint");
    setTestScreen(tester, const Size(900, 4000));
    await tester
        .pumpWidget(canvasApp(SizedBox(width: 420, child: designSidebar(c))));
    await tester.pumpAndSettle();
    var undo = find.byKey(const ValueKey("strokesUndo-Paint"));
    await tester.ensureVisible(undo);
    await tester.tap(undo);
    await tester.pumpAndSettle();
    ImageLayer paint() => (c.document.elementById("i")! as ImageElement)
        .stack
        .firstWhere((l) => l.id == "paint");
    expect(paint().strokes, hasLength(1));
    await tester.tap(find.byKey(const ValueKey("strokesClear-Paint")));
    await tester.pumpAndSettle();
    expect(paint().strokes, isEmpty);
    expect(tester.takeException(), isNull);
  });
  var name = "a fresh canvas's brush is the Round brush at its own size";
  test(name, () {
    var c = CanvasController(const CanvasDocument());
    addTearDown(c.dispose);
    var round = brushPresets.first;
    expect(c.paintBrush, round.id);
    expect(c.paintSize, round.size);
    expect(c.paintHardness, round.hardness);
  }, skip: _failingYet[name] ?? false);

  test("retouching every layer goes on the Retouch layer, not one named so",
      () {
    var mine = ImageLayer(id: "mine", kind: LayerKind.paint, name: "Retouch");
    var c = CanvasController(const CanvasDocument().addElement(
        ImageElement(_box, assetId: "white", layers: [ImageLayer.base, mine])));
    addTearDown(c.dispose);
    ImageElement now() => c.document.elementById("i")! as ImageElement;
    c.editImage("i");
    c.retouchLayerForFrame();
    expect(now().stack, hasLength(3),
        reason: "a paint layer a person names Retouch is theirs");
    var made = now().stack.last;
    expect(made.isRetouchLayer, isTrue);
    expect(c.imageLayer, made.id);

    // Renamed, it is still the one used.
    c.replaceElement(
        now().withLayer(made.id, (l) => l.copyWith(name: "Fixes")));
    c.pickImageLayer(baseLayerId);
    c.retouchLayerForFrame();
    expect(now().stack, hasLength(3));
    expect(c.imageLayer, made.id);
  });

  name = "keeping a brush under a name it already has replaces it";
  testWidgets(name, semanticsEnabled: false, (tester) async {
    var root = Directory.systemTemp.createTempSync("brushes");
    addTearDown(() => root.deleteSync(recursive: true));
    CanvasStorage.rootOverride = root.path;
    addTearDown(() => CanvasStorage.rootOverride = null);
    SavedPresetStore.paintBrushes.forget();
    addTearDown(SavedPresetStore.paintBrushes.forget);
    // Real file I/O: given time until [done], up to two seconds.
    Future<void> idle({bool Function()? done}) async {
      for (var i = 0; i < (done == null ? 40 : 500); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 4)));
        await tester.pump();
        if (i >= 40 && (done?.call() ?? true)) break;
      }
      await tester.pumpAndSettle();
    }

    SharedPreferences.setMockInitialValues({});
    var c = CanvasController(const CanvasDocument()
        .addElement(ImageElement(_box, assetId: "white", layers: [
      ImageLayer.base,
      ImageLayer(id: "paint", kind: LayerKind.paint),
    ])));
    addTearDown(c.dispose);
    c.selectOnly("i");
    c.editImage("i", layer: "paint");
    c.imageTool = ImageTool.paint;
    setTestScreen(tester, const Size(900, 4000));
    await tester
        .pumpWidget(canvasApp(SizedBox(width: 420, child: designSidebar(c))));
    await idle();
    await openTiles(tester, "image.tiles.brush");
    var store = SavedPresetStore.paintBrushes;
    var kept = <String>[];
    for (var i = 0; i < 2; i++) {
      var field = find.byKey(const ValueKey("paintBrushName"));
      await tester.ensureVisible(field);
      tester.widget<CanvasTextField>(field).onChanged("Mine ");
      await tester.pumpAndSettle();
      var save = find.byKey(const ValueKey("paintBrushSave"));
      await tester.ensureVisible(save);
      var before = store.presets.length;
      await tester.tap(save);
      await idle(done: () => store.presets.length > before || i > 0);
      kept.add(store.presets.last.id);
    }
    await idle();
    expect([for (var p in store.presets) p.name], ["Mine"]);
    expect(store.presets.single.id, kept.last);
    expect(kept.first, isNot(kept.last), reason: "kept again, not kept once");
  }, skip: _failingYet.containsKey(name));
}
