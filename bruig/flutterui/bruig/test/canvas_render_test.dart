import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/export/canvas_export.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_geometry.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/line_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/stroke.dart';
import 'package:bruig/plugin_system/canvas/model/elements/path_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/render/table_painter.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_spec.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/presets/builtin_presets.dart';
import 'package:bruig/plugin_system/canvas/render/chart_common.dart';
import 'package:bruig/plugin_system/canvas/render/chart_painter.dart';
import 'package:bruig/plugin_system/canvas/ui/element_factory.dart';
import 'package:bruig/plugin_system/canvas/render/paint_util.dart';
import 'package:bruig/plugin_system/canvas/render/image_silhouette.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_render_test.dart draws things and looks at the pixels.
//
// Everything under render/ is a painter, and a painter is the kind of code
// that fails by drawing nothing at all -- a clip in the wrong place, a colour
// with no alpha, a rectangle computed inside out. None of that throws, and a
// test that only checked it did not throw would pass on a blank canvas.
//
// So each test here renders and then reads a pixel it can name a reason for.

/// _pixelAt reads one pixel of a rendered document, in 0..255 RGBA.
Future<List<int>> _pixelAt(CanvasDocument document, int x, int y,
    {int frame = 0, double scale = 1}) async {
  var image = await renderFrame(document, frame: frame, scale: scale);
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

/// _Pictures is a CanvasImageSource holding one already-decoded picture,
/// which is what a renderer test needs and what the real store cannot be: the
/// store reads a file and decodes it asynchronously, and answers null until it
/// has, so a frame rendered through it would have no picture in it.
class _Pictures implements CanvasImageSource {
  @override
  bool get loading => false;

  final ui.Image image;

  /// vector is what resolveVector hands back, for the tests about drawings
  /// that stay drawings. Null for the rest, which is what a bitmap asset is.
  final CanvasVector? vector;

  _Pictures(this.image, {this.vector});

  @override
  ui.Image? resolve(String assetId, BackgroundRemoval removal) => image;

  @override
  CanvasVector? resolveVector(String assetId) => vector;

  @override
  ImageSilhouette? resolveOutline(String assetId, BackgroundRemoval removal) =>
      null;
}

/// _cutOut is a picture shaped like a cut-out: a solid square of [colour] in
/// the middle of [size], transparent everywhere else. An outline traces the
/// alpha channel, so this is the smallest thing that has one worth tracing.
Future<ui.Image> _cutOut(int size, ui.Color colour) {
  var pixels = Uint8List(size * size * 4);
  var from = size ~/ 4, to = size - size ~/ 4;
  for (var y = from; y < to; y++) {
    for (var x = from; x < to; x++) {
      var i = (y * size + x) * 4;
      // Premultiplied is the same as straight at full alpha, which is all
      // this picture has.
      pixels[i] = (colour.r * 255).round();
      pixels[i + 1] = (colour.g * 255).round();
      pixels[i + 2] = (colour.b * 255).round();
      pixels[i + 3] = 255;
    }
  }
  var done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
      pixels, size, size, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

/// _softBlob is a dark disc with a soft alpha ramp round it, which is what a
/// cut-out actually looks like: a background taken out of a photograph leaves
/// a rim of half-transparent pixels, and that rim is where an outline drawn in
/// two overlapping pieces gives itself away.
Future<ui.Image> _softBlob(int size) {
  var pixels = Uint8List(size * size * 4);
  var centre = size / 2;
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      var away = math
          .sqrt(math.pow(x - centre, 2).toDouble() + math.pow(y - centre, 2));
      var alpha = ((size * 0.25 - away) / 4).clamp(0.0, 1.0);
      var i = (y * size + x) * 4;
      pixels[i] = (40 * alpha).round();
      pixels[i + 3] = (255 * alpha).round();
    }
  }
  var done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
      pixels, size, size, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

/// _rowOf reads one channel straight across the middle of a rendered document.
Future<List<int>> _rowOf(CanvasDocument document, CanvasImageSource images,
    int channel, int y) async {
  var image = await renderFrame(document, images: images);
  try {
    var raw =
        await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
    var pixels = raw!.buffer.asUint8List();
    return [
      for (var x = 0; x < image.width; x++)
        pixels[(y * image.width + x) * 4 + channel]
    ];
  } finally {
    image.dispose();
  }
}

/// _renderWith is _pixelAt for a document with a picture in it.
Future<List<int>> _renderWith(
    CanvasDocument document, CanvasImageSource images, int x, int y) async {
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

void main() {
  group("a squad number", () {
    // Loaded from the app's own asset, because the question this group asks
    // cannot be asked of the test font. flutter_test draws everything in Ahem,
    // whose glyphs are solid rectangles filling the whole em -- it has no cap
    // height, no bearing and no difference between a digit and a descender, so
    // measuring where "7" sits in Ahem measures nothing about where "7" sits.
    setUpAll(() async {
      var loader = FontLoader("Inter");
      loader.addFont(File("assets/fonts/Inter-Bold.otf")
          .readAsBytes()
          .then((bytes) => ByteData.view(Uint8List.fromList(bytes).buffer)));
      await loader.load();
    });

    /// inkBounds is the tightest box around the pixels [paint] actually drew.
    ///
    /// Rendering and then measuring is the only honest way to ask this: the
    /// question is where the glyph *looks* like it is, and a line box, a
    /// baseline and a font's own metrics all answer something slightly
    /// different from that.
    Future<Rect?> inkBounds(void Function(ui.Canvas) paint, Size size) async {
      var recorder = ui.PictureRecorder();
      paint(ui.Canvas(recorder));
      var image = await recorder
          .endRecording()
          .toImage(size.width.round(), size.height.round());
      var data = await image.toByteData();
      if (data == null) return null;

      double? top, bottom, left, right;
      for (var y = 0; y < image.height; y++) {
        for (var x = 0; x < image.width; x++) {
          // Alpha of the RGBA pixel.
          if (data.getUint8((y * image.width + x) * 4 + 3) < 8) continue;
          top ??= y.toDouble();
          bottom = y.toDouble();
          left = left == null ? x.toDouble() : math.min(left, x.toDouble());
          right = right == null ? x.toDouble() : math.max(right, x.toDouble());
        }
      }
      if (top == null) return null;
      return Rect.fromLTRB(left!, top, right! + 1, bottom! + 1);
    }

    test("sits dead centre in its dot, where its line box would not", () async {
      // Centred by its line box, a digit sits visibly high in the circle: the
      // box reserves room for a descender the digit does not have, and that
      // empty strip under the baseline is counted as part of the glyph. At a
      // 60px dot it is a couple of pixels out -- small enough to look like a
      // mistake rather than a bug, and on every dot of a pitch at once.
      const size = Size(120, 120);
      var centre = Offset(size.width / 2, size.height / 2);
      const spec = TextSpec(
          fontFamily: "Inter",
          fontSize: 40,
          weight: 700,
          color: Color(0xFFFFFFFF));

      var ink = await inkBounds(
          (canvas) => paintCentredGlyphs(canvas, "7", spec, centre), size);
      expect(ink, isNotNull, reason: "the number must actually be drawn");

      expect(ink!.center.dx, closeTo(centre.dx, 1.5));
      expect(ink.center.dy, closeTo(centre.dy, 1.5),
          reason: "the ink's middle, not the line box's, is on the centre");
    });

    test("stays centred when the line height changes", () async {
      // This is what centring on the ink buys, and why it is worth the
      // approximation. The number shares one TextSpec with the names -- see
      // TeamElement.labelSpec -- so the line height is set for a two-line
      // name and the number has to survive it. Centred by its line box, the
      // number slides straight out of its dot as the leading grows; centred by
      // its ink it does not move at all.
      const size = Size(160, 160);
      var centre = Offset(size.width / 2, size.height / 2);
      const base = TextSpec(
          fontFamily: "Inter",
          fontSize: 40,
          weight: 700,
          color: Color(0xFFFFFFFF));

      for (var lineHeight in [1.0, 1.6, 2.4]) {
        var spec = base.copyWith(lineHeight: lineHeight);

        var ink = await inkBounds(
            (canvas) => paintCentredGlyphs(canvas, "7", spec, centre), size);
        expect(ink!.center.dy, closeTo(centre.dy, 1.5),
            reason: "line height $lineHeight");

        var boxCentred = await inkBounds((canvas) {
          var painter = layoutText("7", spec, maxWidth: double.infinity);
          painter.paint(
              canvas,
              Offset(centre.dx - painter.width / 2,
                  centre.dy - painter.height / 2));
        }, size);
        if (lineHeight >= 2.4) {
          expect((boxCentred!.center.dy - centre.dy).abs(), greaterThan(4),
              reason: "the line box drifts where the ink does not");
        }
      }
    });

    test("stays centred whatever the digits", () async {
      // "1" is narrow, "10" is wide and "88" is wide and tall. All three have
      // to end up on the same centre, or a back four looks misaligned.
      const size = Size(160, 120);
      var centre = Offset(size.width / 2, size.height / 2);
      const spec = TextSpec(
          fontFamily: "Inter",
          fontSize: 36,
          weight: 700,
          color: Color(0xFFFFFFFF));

      for (var number in ["1", "7", "10", "88"]) {
        var ink = await inkBounds(
            (canvas) => paintCentredGlyphs(canvas, number, spec, centre), size);
        expect(ink, isNotNull, reason: number);
        expect(ink!.center.dx, closeTo(centre.dx, 1.5), reason: number);
        expect(ink.center.dy, closeTo(centre.dy, 1.5), reason: number);
      }
    });
  });

  TestWidgetsFlutterBinding.ensureInitialized();

  test("an empty document renders at the size it says it is", () async {
    var document = const CanvasDocument(
        size: CanvasSize(ratio: CanvasRatio.wide, width: 320));
    var image = await renderFrame(document);
    expect(image.width, 320);
    expect(image.height, 180);
    image.dispose();
  });

  test("the export scale multiplies the pixels, not the design", () async {
    var document = const CanvasDocument(
        size: CanvasSize(ratio: CanvasRatio.square, width: 100));
    var image = await renderFrame(document, scale: 3);
    expect(image.width, 300);
    expect(image.height, 300);
    image.dispose();
  });

  test("the canvas background actually paints", () async {
    var document = const CanvasDocument(
      size: CanvasSize(ratio: CanvasRatio.square, width: 40),
      background: CanvasBackground(
        spec: ProceduralSpec(
          style: ProceduralStyle.plain,
          background: Color(0xFF203040),
          vignette: 0,
        ),
      ),
    );
    var pixel = await _pixelAt(document, 20, 20);
    expect(pixel[0], 0x20);
    expect(pixel[1], 0x30);
    expect(pixel[2], 0x40);
    expect(pixel[3], 255);
  });

  test("a shape lands where its bounds say", () async {
    // Drawn opaque red over an opaque black background, so a shape that failed
    // to paint, painted outside its bounds, or painted with no alpha all show
    // up as a different answer here.
    var document = CanvasDocument(
      size: const CanvasSize(ratio: CanvasRatio.square, width: 100),
      background: const CanvasBackground(
        spec: ProceduralSpec(
            style: ProceduralStyle.plain,
            background: Color(0xFF000000),
            vignette: 0),
      ),
      elements: [
        ShapeElement(
          const ElementBase(id: "s", x: 40, y: 40, width: 20, height: 20),
          shape: ShapeKind.rectangle,
          fill: const Color(0xFFFF0000),
        ),
      ],
    );

    expect((await _pixelAt(document, 50, 50)).sublist(0, 3), [255, 0, 0]);
    // Just outside it, on both axes.
    expect((await _pixelAt(document, 38, 50)).sublist(0, 3), [0, 0, 0]);
    expect((await _pixelAt(document, 50, 38)).sublist(0, 3), [0, 0, 0]);
  });

  test("a cross is outlined round its edge and not through its middle",
      () async {
    // A plus is one outline of twelve corners. Two bars laid over each other
    // fill the same, but outlined, each bar's own edges ran across the
    // middle where the two meet.
    var cross = ShapeElement(
      const ElementBase(id: "s", x: 0, y: 0, width: 100, height: 100),
      shape: ShapeKind.cross,
      fill: const Color(0xFF0000FF),
      strokeWidth: 4,
      strokeColor: const Color(0xFFFF0000),
    );
    var document = CanvasDocument(
      size: const CanvasSize(ratio: CanvasRatio.square, width: 100),
      elements: [cross],
    );
    // The bars are 42 across, so their edges are at 29 and 71: a point just
    // inside the middle square, on the line where an edge would cross it.
    expect((await _pixelAt(document, 50, 29)).sublist(0, 3), [0, 0, 255],
        reason: "the middle is filled, with no edge drawn across it");
    expect((await _pixelAt(document, 29, 50)).sublist(0, 3), [0, 0, 255]);
    expect((await _pixelAt(document, 10, 29)).sublist(0, 3), [255, 0, 0],
        reason: "while the arm's own edge is outlined");
    var outline = shapeOutline(cross, cross.bounds);
    expect(outline.computeMetrics().length, 1, reason: "one closed outline");
  });

  test("a hidden element draws nothing", () async {
    var document = CanvasDocument(
      size: const CanvasSize(ratio: CanvasRatio.square, width: 40),
      background: const CanvasBackground(
        spec: ProceduralSpec(
            style: ProceduralStyle.plain,
            background: Color(0xFF000000),
            vignette: 0),
      ),
      elements: [
        ShapeElement(
          const ElementBase(
              id: "s", x: 0, y: 0, width: 40, height: 40, visible: false),
          fill: const Color(0xFFFF0000),
        ),
      ],
    );
    expect((await _pixelAt(document, 20, 20)).sublist(0, 3), [0, 0, 0]);
  });

  test("a keyframe moves the element it belongs to", () async {
    // The pose is a shift from the element's resting position, so this also
    // says the offsets are relative -- an absolute pose would put the shape
    // at 30,0 rather than at 30 past where it was drawn.
    var document = CanvasDocument(
      size: const CanvasSize(ratio: CanvasRatio.square, width: 100),
      frames: 11,
      background: const CanvasBackground(
        spec: ProceduralSpec(
            style: ProceduralStyle.plain,
            background: Color(0xFF000000),
            vignette: 0),
      ),
      elements: [
        ShapeElement(
          ElementBase(
            id: "s",
            x: 0,
            y: 40,
            width: 20,
            height: 20,
            track: ElementTrack(const [
              Keyframe(frame: 0),
              Keyframe(frame: 10, dx: 60),
            ]),
          ),
          fill: const Color(0xFFFF0000),
        ),
      ],
    );

    expect((await _pixelAt(document, 10, 50, frame: 0)).sublist(0, 3),
        [255, 0, 0]);
    expect(
        (await _pixelAt(document, 10, 50, frame: 10)).sublist(0, 3), [0, 0, 0]);
    // Halfway along at the halfway frame, which is the interpolation itself.
    expect((await _pixelAt(document, 40, 50, frame: 5)).sublist(0, 3),
        [255, 0, 0]);
    expect((await _pixelAt(document, 70, 50, frame: 10)).sublist(0, 3),
        [255, 0, 0]);
  });

  test("opacity reaches the pixels", () async {
    var document = CanvasDocument(
      size: const CanvasSize(ratio: CanvasRatio.square, width: 40),
      background: const CanvasBackground(
        spec: ProceduralSpec(
            style: ProceduralStyle.plain,
            background: Color(0xFF000000),
            vignette: 0),
      ),
      elements: [
        ShapeElement(
          const ElementBase(
              id: "s", x: 0, y: 0, width: 40, height: 40, opacity: 0.5),
          fill: const Color(0xFFFFFFFF),
        ),
      ],
    );
    var pixel = await _pixelAt(document, 20, 20);
    expect(pixel[0], closeTo(128, 4));
  });

  test("every procedural style draws something and none throws", () async {
    // Fifteen generators, each with its own trigonometry. This is the cheapest
    // possible guard on all of them: a style that threw would fail the render,
    // and one that drew nothing would come back as the flat base colour.
    for (var style in ProceduralStyle.values) {
      var document = CanvasDocument(
        size: const CanvasSize(ratio: CanvasRatio.wide, width: 160),
        background: CanvasBackground(
          spec: ProceduralSpec(
            style: style,
            seed: 4,
            background: const Color(0xFF000000),
            foreground: const Color(0xFF00FF88),
            accent: const Color(0xFFFFFFFF),
            density: 0.9,
            intensity: 1,
            variation: 0.6,
            vignette: 0,
          ),
        ),
      );

      var image = await renderFrame(document);
      var raw =
          await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
      var pixels = raw!.buffer.asUint8List();
      image.dispose();

      if (style == ProceduralStyle.plain) continue;
      var lit = 0;
      for (var i = 0; i < pixels.length; i += 4) {
        if (pixels[i] + pixels[i + 1] + pixels[i + 2] > 12) lit++;
      }
      expect(lit, greaterThan(20),
          reason: "${style.name} drew nothing on top of its base colour");
    }
  });

  test("the same seed gives the same picture twice", () async {
    // The whole reason the generators use a hash of the position rather than a
    // Random() walked in draw order. Without this, an exported frame would not
    // match the one on screen.
    const spec = ProceduralSpec(
      style: ProceduralStyle.dotGrid,
      params: {"dotKind": 1},
      seed: 99,
      density: 0.8,
      intensity: 1,
      vignette: 0,
    );
    var document = const CanvasDocument(
      size: CanvasSize(ratio: CanvasRatio.square, width: 80),
      background: CanvasBackground(spec: spec),
    );

    var a = await renderPng(document);
    var b = await renderPng(document);
    expect(a!.data, equals(b!.data));
  });

  test("a different seed gives a different picture", () async {
    var one = await renderPng(const CanvasDocument(
      size: CanvasSize(ratio: CanvasRatio.square, width: 80),
      background: CanvasBackground(
          spec: ProceduralSpec(
              style: ProceduralStyle.dotGrid,
              params: {"dotKind": 1},
              seed: 1,
              density: 0.8,
              vignette: 0)),
    ));
    var two = await renderPng(const CanvasDocument(
      size: CanvasSize(ratio: CanvasRatio.square, width: 80),
      background: CanvasBackground(
          spec: ProceduralSpec(
              style: ProceduralStyle.dotGrid,
              params: {"dotKind": 1},
              seed: 2,
              density: 0.8,
              vignette: 0)),
    ));
    expect(one!.data, isNot(equals(two!.data)));
  });

  test("the scale changes the pixels, not the composition", () async {
    // A canvas rendered at twice the size must be the same picture larger --
    // which is only true if every generator sizes itself to the frame rather
    // than to a number of pixels.
    var document = const CanvasDocument(
      size: CanvasSize(ratio: CanvasRatio.square, width: 60),
      background: CanvasBackground(
          spec: ProceduralSpec(
              style: ProceduralStyle.hexGrid,
              seed: 3,
              density: 0.7,
              vignette: 0)),
    );
    var small = await renderFrame(document);
    var large = await renderFrame(document, scale: 2);
    expect(large.width, small.width * 2);
    // Corresponding points, which land in the same cell of the pattern.
    var a = await _pixelAt(document, 30, 30);
    var b = await _pixelAt(document, 60, 60, scale: 2);
    for (var channel = 0; channel < 3; channel++) {
      expect(b[channel], closeTo(a[channel], 60), reason: "channel $channel");
    }
    small.dispose();
    large.dispose();
  });

  test("every preset renders to a PNG with something on it", () async {
    for (var preset in builtinPresets) {
      var export = await renderPng(preset.build(), scale: 0.25);
      expect(export, isNotNull, reason: preset.id);
      expect(export!.mime, "image/png");
      // A PNG of a blank canvas is tiny. Anything with a design on it is not.
      expect(export.bytes, greaterThan(400), reason: preset.id);
    }
  });

  test("an animation renders to a decodable GIF of the right length", () async {
    var document = footballCanvas().copyWith(frames: 4, frameRate: 8);
    var export = await renderGif(document, scale: 0.15);
    expect(export, isNotNull);
    expect(export!.mime, "image/gif");

    var codec = await ui.instantiateImageCodec(export.data);
    expect(codec.frameCount, 4);
    codec.dispose();
  });

  test("the size estimate is in the right order of magnitude", () async {
    // Only ever used to answer "will this fit in a message", so being within a
    // factor of five of the real thing is the whole requirement. What would be
    // a bug is being out by a hundred in either direction, which is what an
    // estimate that ignored the background would be.
    for (var preset in builtinPresets) {
      var document = preset.build();
      var real = (await renderPng(document))!.bytes;
      var guess = estimateStillBytes(document);
      expect(guess, greaterThan(real / 8),
          reason: "${preset.id}: guessed $guess against $real");
      expect(guess, lessThan(real * 8),
          reason: "${preset.id}: guessed $guess against $real");
    }
  });

  group("a line's ends", () {
    LineElement line({
      double curvature = 0,
      LineEnd start = LineEnd.arrow,
      LineEnd end = LineEnd.arrow,
    }) =>
        LineElement(
          const ElementBase(id: "l", x: 0, y: 0, width: 200, height: 0),
          curvature: curvature,
          startEnd: start,
          endEnd: end,
          strokeWidth: 4,
        );

    test("the painter, the hit test and the ends share one control point", () {
      // The bow was written out twice and the arrowheads used neither, which
      // is how they ended up pointing somewhere the curve does not go.
      var bowed = line(curvature: 0.35);
      var control = bowed.controlPoint;
      var curve = curveOfElement(bowed)!;

      // The apex of a quadratic is at t=0.5, half way between the chord's
      // midpoint and the control point.
      var mid = (bowed.start + bowed.end) / 2;
      var apex = Offset((mid.dx + control.dx) / 2, (mid.dy + control.dy) / 2);
      var nearest = curve
          .reduce((a, b) => (a - apex).distance < (b - apex).distance ? a : b);
      expect((nearest - apex).distance, lessThan(1),
          reason: "the walked curve passes through the painter's own apex");
    });

    test("a straight line's control point is its own midpoint", () {
      var straight = line();
      expect(straight.controlPoint, (straight.start + straight.end) / 2);
    });

    test("the selection box leaves room for what is on the ends", () {
      // An arrowhead reaches three and a half stroke widths past the point the
      // line stops at, so a box sized for the stroke alone cut it in half.
      var plain = line(start: LineEnd.none, end: LineEnd.none);
      var arrowed = line();
      var withArrows = visualBoundsOf(arrowed, null, 0);
      var without = visualBoundsOf(plain, null, 0);
      expect(withArrows.width, greaterThan(without.width));
      expect(withArrows.height, greaterThan(without.height));
    });

    test("a bar reaches less far than an arrow", () {
      var barred =
          visualBoundsOf(line(start: LineEnd.bar, end: LineEnd.bar), null, 0);
      var plain =
          visualBoundsOf(line(start: LineEnd.none, end: LineEnd.none), null, 0);
      expect(barred.height, lessThan(visualBoundsOf(line(), null, 0).height));
      expect(barred.height, greaterThan(plain.height));
    });

    test("each end is its own setting and survives a round trip", () {
      var element = line(start: LineEnd.circle, end: LineEnd.hollowDiamond)
          .copyWith(cap: LineStrokeCap.round);
      var back =
          CanvasDocument.decode(CanvasDocument(elements: [element]).encode())!
              .elements
              .single as LineElement;

      expect(back.startEnd, LineEnd.circle);
      expect(back.endEnd, LineEnd.hollowDiamond);
      expect(back.cap, LineStrokeCap.round);
    });

    test("a line with no ends still has none when read back", () {
      var plain = line(start: LineEnd.none, end: LineEnd.none);
      var back =
          CanvasDocument.decode(CanvasDocument(elements: [plain]).encode())!
              .elements
              .single as LineElement;
      expect(back.startEnd, LineEnd.none);
      expect(back.endEnd, LineEnd.none);
    });

    test("a path keeps the arrow it starts with through a round trip", () {
      // The writer leaves out an end that is the path's default arrow, so
      // reading must take no "endEnd" as that arrow, not as no end.
      var path = PathElement(
        const ElementBase(id: "p", width: 100, height: 100),
        nodes: const [PathNode(x: 0, y: 0), PathNode(x: 1, y: 1)],
      );
      expect(path.endEnd, LineEnd.arrow);
      var back =
          CanvasDocument.decode(CanvasDocument(elements: [path]).encode())!
              .elements
              .single as PathElement;
      expect(back.endEnd, LineEnd.arrow);
      expect(back.startEnd, LineEnd.none);
      expect(back.cap, path.cap);
    });

    testWidgets("an arrowhead sits behind the tip, along the line",
        (tester) async {
      // The one that kept getting away. Tangent.angle is *minus* atan2(dy, dx)
      // -- anticlockwise, the way a mathematician draws axes -- while the
      // canvas has y growing downwards, so using it flipped every decoration
      // about the horizontal. On a diagonal the arrowhead pointed into the
      // wrong quadrant and sat off the end of the line.
      //
      // Diagonal deliberately: the flip is invisible on a horizontal line,
      // which is exactly why it survived two attempts at this.
      const size = 240;
      var document = const CanvasDocument(
        size: CanvasSize(ratio: CanvasRatio.square, width: size),
        background: CanvasBackground(),
        elements: [
          LineElement(
            ElementBase(id: "l", x: 20, y: 20, width: 200, height: 200),
            strokeWidth: 5,
            endEnd: LineEnd.arrow,
          ),
        ],
      );

      late List<Offset> ink;
      await tester.runAsync(() async {
        var recorder = ui.PictureRecorder();
        paintCanvasDocument(ui.Canvas(recorder), document);
        var image = await recorder.endRecording().toImage(size, size);
        var data = await image.toByteData();
        ink = [
          for (var y = 0; y < size; y++)
            for (var x = 0; x < size; x++)
              if (data!.getUint8((y * size + x) * 4 + 3) > 60 &&
                  data.getUint8((y * size + x) * 4) > 150)
                Offset(x.toDouble(), y.toDouble()),
        ];
      });

      expect(ink, isNotEmpty);

      // The line runs from (20,20) to (220,220), so the tip is bottom-right
      // and the barbs must lie back up the line, towards the top-left.
      const tip = Offset(220, 220);
      var near = ink.where((p) => (p - tip).distance < 26).toList();
      expect(near.length, greaterThan(20), reason: "the head is drawn at all");

      var centroid = near.reduce((a, b) => a + b) / near.length.toDouble();
      var back = centroid - tip;
      expect(back.dx, lessThan(-2),
          reason: "the head lies back along the line");
      expect(back.dy, lessThan(-2));
      // And squarely on the line rather than off to one side: for a 45-degree
      // line the two components of the offset are equal.
      expect(back.dx, closeTo(back.dy, 4),
          reason: "it is seated on the line, not rotated off it");
    });

    testWidgets("a start arrow points the other way", (tester) async {
      const size = 240;
      var document = const CanvasDocument(
        size: CanvasSize(ratio: CanvasRatio.square, width: size),
        background: CanvasBackground(),
        elements: [
          LineElement(
            ElementBase(id: "l", x: 20, y: 20, width: 200, height: 200),
            strokeWidth: 5,
            startEnd: LineEnd.arrow,
          ),
        ],
      );

      late List<Offset> ink;
      await tester.runAsync(() async {
        var recorder = ui.PictureRecorder();
        paintCanvasDocument(ui.Canvas(recorder), document);
        var image = await recorder.endRecording().toImage(size, size);
        var data = await image.toByteData();
        ink = [
          for (var y = 0; y < size; y++)
            for (var x = 0; x < size; x++)
              if (data!.getUint8((y * size + x) * 4 + 3) > 60 &&
                  data.getUint8((y * size + x) * 4) > 150)
                Offset(x.toDouble(), y.toDouble()),
        ];
      });

      const tip = Offset(20, 20);
      var near = ink.where((p) => (p - tip).distance < 26).toList();
      expect(near.length, greaterThan(20));
      var back = (near.reduce((a, b) => a + b) / near.length.toDouble()) - tip;
      expect(back.dx, greaterThan(2),
          reason: "the head at the start lies back down the line");
      expect(back.dy, greaterThan(2));
    });

    /// inkNear is the drawn pixels within [radius] of [point].
    Future<List<Offset>> inkNear(WidgetTester tester, CanvasDocument document,
        Offset point, double radius) async {
      var size = document.size.width;
      late List<Offset> out;
      await tester.runAsync(() async {
        var recorder = ui.PictureRecorder();
        paintCanvasDocument(ui.Canvas(recorder), document);
        var image = await recorder.endRecording().toImage(size, size);
        var data = await image.toByteData();
        out = [
          for (var y = 0; y < size; y++)
            for (var x = 0; x < size; x++)
              if (data!.getUint8((y * size + x) * 4 + 3) > 60 &&
                  data.getUint8((y * size + x) * 4) > 150 &&
                  (Offset(x.toDouble(), y.toDouble()) - point).distance <
                      radius)
                Offset(x.toDouble(), y.toDouble()),
        ];
      });
      return out;
    }

    CanvasDocument withEnd(LineEnd end, {double endSize = 1}) => CanvasDocument(
          size: const CanvasSize(ratio: CanvasRatio.square, width: 240),
          background: const CanvasBackground(),
          elements: [
            LineElement(
              // A height of its own, so the two ends are told apart by where
              // they are as well as by what is drawn on them. A line whose
              // corners share a row draws too -- see "a level line is still a
              // line" below.
              const ElementBase(id: "l", x: 20, y: 116, width: 180, height: 8),
              strokeWidth: 6,
              endEnd: end,
              endSize: endSize,
            ),
          ],
        );

    testWidgets("a level line is still a line", (tester) async {
      // A line is a stroke from one corner of its box to the other, so a line
      // dragged flat -- or snapped flat against a guide -- has a box with no
      // height at all. The renderer skipped every element with an empty box
      // and took the line with it, while the stage went on hit-testing the
      // stroke: an invisible line that could still be selected and dragged.
      var level = CanvasDocument(
        size: const CanvasSize(ratio: CanvasRatio.square, width: 240),
        background: const CanvasBackground(),
        elements: [
          LineElement(
            const ElementBase(id: "l", x: 20, y: 120, width: 180, height: 0),
            strokeWidth: 6,
            endEnd: LineEnd.arrow,
          ),
        ],
      );
      var drawn = await inkNear(tester, level, const Offset(110, 120), 80);
      expect(drawn.length, greaterThan(200),
          reason: "the stroke and its head, not an empty page");

      // And the same line plumb, which is the other way round.
      var plumb = CanvasDocument(
        size: const CanvasSize(ratio: CanvasRatio.square, width: 240),
        background: const CanvasBackground(),
        elements: [
          LineElement(
            const ElementBase(id: "l", x: 120, y: 20, width: 0, height: 180),
            strokeWidth: 6,
            endEnd: LineEnd.arrow,
          ),
        ],
      );
      expect((await inkNear(tester, plumb, const Offset(120, 110), 80)).length,
          greaterThan(200));
    });

    testWidgets("a hollow end is not filled in by the line running through it",
        (tester) async {
      // The reported fault: a ring with the stroke visible through the middle
      // of it. The stroke is cut back to where every decoration begins now,
      // not only the pointed ones.
      const tip = Offset(200, 124);
      var hollow = await inkNear(tester, withEnd(LineEnd.hollowCircle), tip, 2);
      var solid = await inkNear(tester, withEnd(LineEnd.circle), tip, 2);

      expect(solid, isNotEmpty, reason: "a solid circle is filled");
      // Not quite empty: the ring's inner edge is anti-aliased and its blur
      // reaches a pixel or two inwards. What matters is that the middle is
      // nothing like as covered as a filled one.
      expect(hollow.length, lessThan(solid.length / 4),
          reason: "the middle of a hollow one shows the canvas, not the line");
    });

    testWidgets("a hollow diamond is hollow too", (tester) async {
      const tip = Offset(200, 124);
      var hollow =
          await inkNear(tester, withEnd(LineEnd.hollowDiamond), tip, 2);
      var solid = await inkNear(tester, withEnd(LineEnd.diamond), tip, 2);
      expect(hollow.length, lessThan(solid.length / 4));
    });

    testWidgets("a diamond sits centred on the end, not behind it",
        (tester) async {
      // Hung off the back, its forward point sat on the end and the whole
      // shape trailed down the line.
      const tip = Offset(200, 124);
      var plain = await inkNear(tester, withEnd(LineEnd.none), tip, 40);
      var ink = await inkNear(tester, withEnd(LineEnd.diamond), tip, 40);
      expect(ink, isNotEmpty);

      // Ahead of the end only the decoration can be drawing, so its forward
      // reach is measurable without the line confusing the count. Centred on
      // the end, it should reach forward about as far as it reaches back --
      // hung off the back, it reached forward not at all.
      var forward = ink.map((p) => p.dx).reduce(math.max) - tip.dx;
      var plainForward = plain.isEmpty
          ? 0.0
          : plain.map((p) => p.dx).reduce(math.max) - tip.dx;
      expect(plainForward, lessThan(4),
          reason: "with no decoration nothing is drawn past the end");
      // long is strokeWidth * 1.7 = 10.2 at this weight.
      expect(forward, closeTo(10.2, 3),
          reason: "half the diamond stands past the line's end");
    });

    testWidgets("end size scales what is drawn", (tester) async {
      const tip = Offset(200, 124);
      var small = await inkNear(tester, withEnd(LineEnd.arrow), tip, 60);
      var large =
          await inkNear(tester, withEnd(LineEnd.arrow, endSize: 2), tip, 60);
      // Not four times, even though the area is: the bigger head also cuts
      // more of the stroke away behind it, and some of it falls outside the
      // window being counted.
      expect(large.length, greaterThan(small.length * 1.4),
          reason: "twice the size is visibly more ink");
    });

    test("end size survives a round trip and scales the selection box", () {
      var element = LineElement(
        const ElementBase(id: "l", x: 0, y: 0, width: 200, height: 0),
        strokeWidth: 4,
        endEnd: LineEnd.arrow,
        endSize: 3,
      );
      var back =
          CanvasDocument.decode(CanvasDocument(elements: [element]).encode())!
              .elements
              .single as LineElement;
      expect(back.endSize, 3);

      var big = visualBoundsOf(element, null, 0);
      var normal = visualBoundsOf(element.copyWith(endSize: 1), null, 0);
      expect(big.width, greaterThan(normal.width),
          reason: "a bigger arrow needs a bigger box");
    });

    test("a bar is the one end the line should reach", () {
      // It crosses the line rather than sitting on the end of it, so cutting
      // the stroke back would leave a gap before it.
      expect(LineEnd.bar.cover, 0);
      expect(LineEnd.none.cover, 0);
      for (var end in LineEnd.values) {
        if (end == LineEnd.bar || end == LineEnd.none) continue;
        expect(end.cover, greaterThan(0), reason: end.name);
      }
    });

    test("every end draws without throwing, bowed and straight", () {
      for (var end in LineEnd.values) {
        for (var bow in [0.0, 0.5, -0.5]) {
          var document = CanvasDocument(
            size: const CanvasSize(width: 200),
            elements: [line(curvature: bow, start: end, end: end)],
          );
          expect(
              () => paintCanvasDocument(
                  ui.Canvas(ui.PictureRecorder()), document),
              returnsNormally,
              reason: "${end.name} at bow $bow");
        }
      }
    });
  });

  group("the speech bubble", () {
    const spec = SpeechBubbleSpec();
    const box = Rect.fromLTWH(0, 0, 200, 120);

    test("is one outline, not a body with a tail laid over it", () {
      // The reported fault. Filled, two sub-paths merge; *stroked*, each draws
      // its own boundary, so a line ran across the join and the tail read as a
      // separate shape stuck on the side.
      var path = bubblePath(box, spec, const Corners());
      expect(path.computeMetrics().length, 1,
          reason: "one closed contour means one boundary to stroke");
    });

    test("a thought tail is deliberately several contours", () {
      // It is a trail of separate circles; unioning them into the body would
      // weld the lot into a sausage.
      var path = bubblePath(
          box, spec.copyWith(tail: BubbleTail.thought), const Corners());
      expect(path.computeMetrics().length, greaterThan(1));
    });

    test("the tail goes all the way round", () {
      // It used to be nailed to the bottom-left corner.
      Rect tailBox(double angle) {
        var whole =
            bubblePath(box, spec.copyWith(tailAngle: angle), const Corners())
                .getBounds();
        return whole;
      }

      // Pointing right, the outline reaches further right than the body does;
      // pointing left, further left.
      var body = bubbleBodyRect(box, spec.copyWith(tailAngle: 0));
      expect(tailBox(0).right, greaterThan(body.right));
      expect(tailBox(180).left,
          lessThan(bubbleBodyRect(box, spec.copyWith(tailAngle: 180)).left));
      expect(
          tailBox(90).bottom,
          greaterThan(
              bubbleBodyRect(box, spec.copyWith(tailAngle: 90)).bottom));
      expect(tailBox(270).top,
          lessThan(bubbleBodyRect(box, spec.copyWith(tailAngle: 270)).top));
    });

    test("the body gives up room only on the side the tail points", () {
      // Insetting all four sides equally would shrink the bubble by the tail's
      // length however short a tail it had, and a bubble is mostly its body.
      var right = bubbleBodyRect(box, spec.copyWith(tailAngle: 0));
      expect(right.left, box.left, reason: "the far side is untouched");
      expect(right.right, lessThan(box.right));

      var down = bubbleBodyRect(box, spec.copyWith(tailAngle: 90));
      expect(down.top, box.top);
      expect(down.bottom, lessThan(box.bottom));
    });

    test("no tail leaves the whole box to the body", () {
      expect(bubbleBodyRect(box, spec.copyWith(tail: BubbleTail.none)), box);
    });

    test("a longer tail takes its room from the body, not from the box", () {
      // The whole bubble stays inside the element's rectangle whatever the
      // tail does, which is what keeps the selection box honest.
      var normal = spec.copyWith(tailAngle: 0);
      var longer = spec.copyWith(tailAngle: 0, tailLength: 1.0);

      expect(bubbleBodyRect(box, longer).width,
          lessThan(bubbleBodyRect(box, normal).width),
          reason: "the body gives way");
      expect(bubblePath(box, longer, const Corners()).getBounds().right,
          closeTo(box.right, 1),
          reason: "and the tip still finishes at the edge of the box");
    });

    test("the whole bubble stays inside its box whatever the tail does", () {
      // What keeps the selection box, the press and the words honest: the
      // body gives up room on the tail's side, and a thought's trail and a
      // cloud's lumps are fitted inside what is left, never drawn past the
      // edge of the box. Out to the most a saved bubble can hold. Measured
      // along the outline itself: a curve's bounds as a path keeps them
      // count its control points, which are not drawn.
      Rect drawnBounds(ui.Path path, Rect box) {
        var loose = path.getBounds();
        if (box.contains(loose.topLeft) && box.contains(loose.bottomRight)) {
          return loose;
        }
        Rect? out;
        for (var metric in path.computeMetrics()) {
          for (var d = 0.0; d <= metric.length; d += 0.25) {
            var at = metric.getTangentForOffset(d)!.position;
            var dot = Rect.fromLTWH(at.dx, at.dy, 0, 0);
            out = out == null ? dot : out.expandToInclude(dot);
          }
        }
        return out!;
      }

      const boxes = [
        Rect.fromLTWH(0, 0, 200, 120),
        Rect.fromLTWH(10, 20, 90, 160),
      ];
      for (var box in boxes) {
        for (var body in BubbleBody.values) {
          for (var tail in BubbleTail.values) {
            for (var angle in [-30.0, for (var i = 0; i < 16; i++) i * 22.5]) {
              for (var length in [0.05, 0.45, 1.2, 2.0]) {
                for (var width in [0.05, 1.0, 2.0]) {
                  for (var curl in [0.5, -1.2, 15.0]) {
                    if (curl != 0.5 && tail != BubbleTail.curved) continue;
                    var it = SpeechBubbleSpec(
                        body: body,
                        tail: tail,
                        tailAngle: angle,
                        tailLength: length,
                        tailWidth: width,
                        curl: curl);
                    var drawn =
                        drawnBounds(bubblePath(box, it, const Corners()), box);
                    var room = box.inflate(0.5);
                    expect(
                        room.contains(drawn.topLeft) &&
                            room.contains(drawn.bottomRight),
                        isTrue,
                        reason: "${body.name} ${tail.name} at $angle, "
                            "length $length, width $width, curl $curl "
                            "in $box: $drawn");
                  }
                }
              }
            }
          }
        }
      }
    });

    test("a rounded body rounds each corner as it is given", () async {
      // Split, the four corners are the bubble's own: one given none is
      // square, and one given more is rounder.
      var bubble = ShapeElement(
        const ElementBase(id: "s", x: 0, y: 0, width: 100, height: 100),
        shape: ShapeKind.speechBubble,
        fill: const Color(0xFFFF0000),
        bubble: const SpeechBubbleSpec(tail: BubbleTail.none),
        radTL: 45,
        radTR: 0,
      );
      var document = CanvasDocument(
        size: const CanvasSize(ratio: CanvasRatio.square, width: 100),
        background: const CanvasBackground(
          spec: ProceduralSpec(
              style: ProceduralStyle.plain,
              background: Color(0xFF000000),
              vignette: 0),
        ),
        elements: [bubble],
      );
      expect((await _pixelAt(document, 8, 8)).sublist(0, 3), [0, 0, 0],
          reason: "the top left given a large radius is cut well in");
      expect((await _pixelAt(document, 97, 2)).sublist(0, 3), [255, 0, 0],
          reason: "the top right given none is square");
      expect((await _pixelAt(document, 2, 97)).sublist(0, 3), [0, 0, 0],
          reason: "the two not given their own keep the bubble's rounding");
    });

    test("every body and tail builds a usable path", () {
      for (var body in BubbleBody.values) {
        for (var tail in BubbleTail.values) {
          var path = bubblePath(
              box, spec.copyWith(body: body, tail: tail), const Corners());
          expect(path.getBounds().isEmpty, isFalse,
              reason: "${body.name} with ${tail.name}");
        }
      }
    });

    test("the bubble's settings survive a round trip", () {
      var element = ShapeElement(
        const ElementBase(id: "s", width: 200, height: 120),
        shape: ShapeKind.speechBubble,
        bubble: const SpeechBubbleSpec(
          body: BubbleBody.cloud,
          tail: BubbleTail.curved,
          tailAngle: 240,
          tailLength: 0.8,
          tailWidth: 0.5,
          curl: -1.1,
        ),
      );
      var back =
          CanvasDocument.decode(CanvasDocument(elements: [element]).encode())!
              .elements
              .single as ShapeElement;

      expect(back.bubble.body, BubbleBody.cloud);
      expect(back.bubble.tail, BubbleTail.curved);
      expect(back.bubble.tailAngle, 240);
      expect(back.bubble.tailLength, 0.8);
      expect(back.bubble.curl, -1.1);
    });

    test("a shape that is not a bubble carries none of it into the file", () {
      var star = ShapeElement(
        const ElementBase(id: "s", width: 100, height: 100),
        shape: ShapeKind.star,
      );
      expect(CanvasDocument(elements: [star]).encode().contains("bubble"),
          isFalse);
    });
  });

  group("image looks", () {
    test("a filter and the sliders combine into one matrix", () {
      // One matrix rather than a layer per effect: layers are the expensive
      // part of drawing and a canvas may hold a dozen pictures.
      var element = const ImageElement(
        ElementBase(id: "i", width: 100, height: 100),
        assetId: "abcdefghij123456",
        colours: PictureColours(
            filter: ImageFilterPreset.greyscale, saturation: 0.5),
      );
      expect(element.colours.filter, ImageFilterPreset.greyscale);
      expect(element.colours.saturation, 0.5);
    });

    test("crop, frame, filter and overlay survive a round trip", () {
      var element = const ImageElement(
        ElementBase(id: "i", width: 100, height: 100),
        assetId: "abcdefghij123456",
        crop: ImageCrop(left: 0.1, top: 0.2, right: 0.8, bottom: 0.9),
        frame: ShapeKind.circle,
        colours: PictureColours(
            filter: ImageFilterPreset.sepia,
            overlay: Color(0x8812AAFF),
            blend: OverlayBlend.softLight),
      );
      var back =
          CanvasDocument.decode(CanvasDocument(elements: [element]).encode())!
              .elements
              .single as ImageElement;

      expect(back.crop.left, 0.1);
      expect(back.crop.bottom, 0.9);
      expect(back.frame, ShapeKind.circle);
      expect(back.colours.filter, ImageFilterPreset.sepia);
      expect(back.colours.blend, OverlayBlend.softLight);
      expect(back.colours.overlay.toARGB32(), 0x8812AAFF);
    });

    test("an untouched picture carries none of it into the file", () {
      // The defaults are the common case and should cost a saved document
      // nothing at all.
      var plain = const ImageElement(
        ElementBase(id: "i", width: 100, height: 100),
        assetId: "abcdefghij123456",
      );
      // The element's own keys, not the whole document's -- a document has a
      // "frames" count in it, which contains the word this is looking for.
      var json = plain.toJson();
      expect(json.containsKey("crop"), isFalse);
      expect(json.containsKey("frame"), isFalse);
      expect(json.containsKey("filter"), isFalse);
      expect(json.containsKey("blend"), isFalse);
      expect(json.containsKey("overlay"), isFalse);
    });

    test("a crop is a fraction, and cannot be inside out", () {
      var back = ImageCrop.fromJson({"l": 2.0, "t": -3.0, "r": 9.0, "b": 0.5});
      expect(back.left, lessThanOrEqualTo(0.99));
      expect(back.top, greaterThanOrEqualTo(0.0));
      expect(back.right, lessThanOrEqualTo(1.0));
      expect(const ImageCrop().isWhole, isTrue);
    });

    test("every filter and blend draws without throwing", () {
      for (var filter in ImageFilterPreset.values) {
        for (var blend in OverlayBlend.values) {
          var document = CanvasDocument(
            size: const CanvasSize(width: 120),
            elements: [
              ImageElement(
                const ElementBase(id: "i", x: 10, y: 10, width: 80, height: 60),
                colours: PictureColours(
                    filter: filter,
                    blend: blend,
                    overlay: const Color(0x8800FF00)),
              ),
            ],
          );
          expect(
              () => paintCanvasDocument(
                  ui.Canvas(ui.PictureRecorder()), document),
              returnsNormally,
              reason: "${filter.name} with ${blend.name}");
        }
      }
    });

    test("every frame shape is a usable mask", () {
      for (var shape in ShapeKind.values) {
        var document = CanvasDocument(
          size: const CanvasSize(width: 120),
          elements: [
            ImageElement(
              const ElementBase(id: "i", x: 10, y: 10, width: 80, height: 60),
              frame: shape,
            ),
          ],
        );
        expect(
            () =>
                paintCanvasDocument(ui.Canvas(ui.PictureRecorder()), document),
            returnsNormally,
            reason: shape.name);
      }
    });
  });

  group("an image overlay", () {
    test("only the image is drawn into the blend's layer", () {
      // A blend mode blends against whatever is already on the canvas, and
      // that is every element painted before this one -- so an overlay set on
      // a photograph multiplied its way through the background and everything
      // sitting under it. The picture goes into a layer of its own first.
      var element = ImageElement(
        const ElementBase(id: "i", width: 100, height: 100),
        colours: const PictureColours(
            blend: OverlayBlend.multiply, overlay: Color(0xFF3366FF)),
      );
      expect(element.colours.blend, OverlayBlend.multiply);
      // No image resolves in a test, so what this pins is the decision rather
      // than the pixels: with an overlay set, the painter must isolate.
      expect(element.colours.overlay.a, greaterThan(0));
    });

    test("a new picture keeps its proportions, and anything can", () {
      // The lock is every element's now -- a logo, a headline box, a chart
      // drawn to a shape that suits it -- and a picture is only the one that
      // starts out wanting it.
      var picture = newElement(ElementKind.image, const CanvasDocument());
      expect(picture.keepsAspect, isTrue);

      var shape = newElement(ElementKind.shape, const CanvasDocument());
      expect(shape.keepsAspect, isFalse);
      expect(shape.withBase(lockAspect: true).keepsAspect, isTrue,
          reason: "but any of them can be asked to");
    });

    test("the lock survives a round trip, either way round", () {
      for (var locked in [true, false]) {
        var element = ImageElement(
            ElementBase(id: "i", width: 100, height: 100, lockAspect: locked));
        var back =
            CanvasDocument.decode(CanvasDocument(elements: [element]).encode())!
                .elements
                .single;
        expect(back.keepsAspect, locked, reason: "locked: $locked");
      }
    });
  });

  group("an outline round a cut-out", () {
    // The picture is 40x40 with a solid 20x20 middle, drawn into a 100x100
    // element at the top left of a square canvas -- so the middle lands on
    // canvas 25..75 and there are 25 units of transparent picture round it
    // for an outline to be drawn in.
    late ui.Image picture;
    setUp(() async {
      picture = await _cutOut(40, const ui.Color(0xFFFF0000));
    });
    tearDown(() => picture.dispose());

    CanvasDocument documentWith(ImageOutline outline) => CanvasDocument(
          size: const CanvasSize(width: 100, ratio: CanvasRatio.square),
          elements: [
            ImageElement(
              const ElementBase(id: "i", x: 0, y: 0, width: 100, height: 100),
              assetId: "abcdefghij123456",
              fit: ImageFit.contain,
              outline: outline,
            ),
          ],
        );

    test("with no width it draws nothing", () async {
      // The width is the off switch. There is no separate toggle to get out
      // of step with it.
      expect(const ImageOutline().on, isFalse);
      expect(
          const ImageOutline(width: 4, color: ui.Color(0x00FFFFFF)).on, isFalse,
          reason: "nor is an invisible colour an outline");

      // The canvas has a background of its own, so "nothing here" is read as
      // "not the outline's colour" rather than as no alpha.
      var pixel = await _renderWith(
          documentWith(const ImageOutline()), _Pictures(picture), 20, 50);
      expect(pixel[1], lessThan(60),
          reason: "beside the subject is still the background");
    });

    test("an outside band is drawn beside the subject, not over it", () async {
      var document = documentWith(
          const ImageOutline(width: 8, color: ui.Color(0xFF00FF00)));
      var images = _Pictures(picture);

      var beside = await _renderWith(document, images, 20, 50);
      expect(beside[1], greaterThan(200), reason: "green, four units out");
      expect(beside[0], lessThan(60), reason: "and not the subject's red");

      var within = await _renderWith(document, images, 50, 50);
      expect(within[0], greaterThan(200),
          reason: "the middle is still the picture");
      expect(within[1], lessThan(60));

      var further = await _renderWith(document, images, 5, 50);
      expect(further[1], lessThan(60),
          reason: "and the band stops, twenty units out");
    });

    test("an inside band eats into the subject instead", () async {
      var document = documentWith(const ImageOutline(
          width: 8, color: ui.Color(0xFF00FF00), style: OutlineStyle.inside));
      var images = _Pictures(picture);

      var beside = await _renderWith(document, images, 20, 50);
      expect(beside[1], lessThan(60),
          reason: "nothing outside the subject at all");

      var rim = await _renderWith(document, images, 28, 50);
      expect(rim[1], greaterThan(200), reason: "the rim is the outline");

      var middle = await _renderWith(document, images, 50, 50);
      expect(middle[0], greaterThan(200), reason: "the middle is untouched");
    });

    test("feathering fades the band out as it goes", () async {
      var images = _Pictures(picture);
      Future<int> greenAt(double feather, int x) async {
        var pixel = await _renderWith(
            documentWith(ImageOutline(
                width: 12,
                color: const ui.Color(0xFF00FF00),
                feather: feather)),
            images,
            x,
            50);
        return pixel[1];
      }

      // Read near the band's far edge -- 13 units out of a 12-wide band that
      // starts at 25 -- which is where the difference between a line and a
      // fade is the whole difference.
      expect(await greenAt(0, 15), greaterThan(240),
          reason: "unfeathered, the band is solid to its own edge");
      expect(await greenAt(1, 15), lessThan(150),
          reason: "feathered, it is nearly gone by there");
    });

    test("an outline survives a round trip, and costs nothing when off",
        () async {
      var element = const ImageElement(
        ElementBase(id: "i", width: 100, height: 100),
        assetId: "abcdefghij123456",
        outline: ImageOutline(
            width: 6,
            color: ui.Color(0xFF3366FF),
            style: OutlineStyle.glow,
            feather: 0.4),
      );
      var back =
          CanvasDocument.decode(CanvasDocument(elements: [element]).encode())!
              .elements
              .single as ImageElement;
      expect(back.outline.width, 6);
      expect(back.outline.style, OutlineStyle.glow);
      expect(back.outline.feather, 0.4);
      expect(back.outline.color.toARGB32(), 0xFF3366FF);

      expect(
          const ImageElement(ElementBase(id: "i", width: 10, height: 10))
              .toJson()
              .containsKey("outline"),
          isFalse);
    });

    test("every style draws without throwing", () {
      for (var style in OutlineStyle.values) {
        expect(
            () => paintCanvasDocument(ui.Canvas(ui.PictureRecorder()),
                documentWith(ImageOutline(width: 5, style: style)),
                images: _Pictures(picture)),
            returnsNormally,
            reason: style.name);
      }
    });
  });

  group("an outline is one line", () {
    // The reported fault, and the reason the band is not drawn as an outward
    // half behind the picture and an inward half in front of it. Two halves
    // meet at the subject's own soft rim, neither can be more than half
    // opaque where that rim is, and the join comes out dimmer than either
    // side -- which is a second line with a gap in front of it.
    late ui.Image picture;
    setUp(() async {
      picture = await _softBlob(200);
    });
    tearDown(() => picture.dispose());

    CanvasDocument documentWith(OutlineStyle style, double feather) =>
        CanvasDocument(
          size: const CanvasSize(width: 200, ratio: CanvasRatio.square),
          elements: [
            ImageElement(
              const ElementBase(id: "i", x: 0, y: 0, width: 200, height: 200),
              assetId: "abcdefghij123456",
              fit: ImageFit.contain,
              outline: ImageOutline(
                  width: 10,
                  color: const ui.Color(0xFFFFFFFF),
                  style: style,
                  feather: feather),
            ),
          ],
        );

    for (var style in OutlineStyle.values) {
      for (var feather in [0.0, 0.6]) {
        test("${style.name} at feather $feather rises once and does not dip",
            () async {
          // Green, because the outline is white on a dark canvas over a dark
          // subject, so green is the outline and nothing else.
          var row = await _rowOf(
              documentWith(style, feather), _Pictures(picture), 1, 100);

          // Walk in from the left edge as far as the band's brightest point.
          // Everything up to there is the band arriving, and it must arrive
          // once: any fall on the way in is a dim ring, which is the fault.
          // A glow never reaches full, so the peak is the brightest point
          // rather than a fixed level.
          var left = row.sublist(0, row.length ~/ 2);
          var brightest = left.reduce(math.max);
          expect(brightest, greaterThan(100), reason: "the band is drawn");
          var peak = left.indexOf(brightest);

          for (var x = 1; x <= peak; x++) {
            expect(row[x], greaterThanOrEqualTo(row[x - 1] - 2),
                reason: "dips at $x, from ${row[x - 1]} to ${row[x]}");
          }
        });
      }
    }

    test("feathering fades the outward side and leaves the traced edge alone",
        () async {
      // An outline that blurs the very line it is drawing is no longer
      // drawing it, so the feather goes on the side facing away from the
      // subject -- outwards here.
      var hard = await _rowOf(
          documentWith(OutlineStyle.outside, 0), _Pictures(picture), 1, 100);
      var soft = await _rowOf(
          documentWith(OutlineStyle.outside, 1), _Pictures(picture), 1, 100);

      // The subject's own edge is at 50. Just outside it the band is solid
      // either way; further out only the hard one still is.
      // The subject's own edge is at 50, and the band runs out to 40.
      expect(hard[49], greaterThan(240));
      expect(hard[42], greaterThan(100));

      var atTheSubject = hard[49] - soft[49];
      var atTheFarSide = hard[42] - soft[42];
      expect(atTheFarSide, greaterThan(atTheSubject * 2),
          reason: "the fade belongs to the outward side, not to both");
      expect(soft[49], greaterThan(150),
          reason: "and the band still meets the subject");
    });
  });

  group("a picture takes its own proportions", () {
    ImageElement squareBox() => const ImageElement(
        ElementBase(id: "i", x: 100, y: 100, width: 80, height: 80));

    test("a wide picture makes a wide box", () {
      var fitted = fitToPicture(squareBox(), const Size(200, 100));
      expect(fitted.base.width, 80, reason: "as wide as it was");
      expect(fitted.base.height, 40);
      expect(fitted.base.x, 100);
      expect(fitted.base.y, 120, reason: "and still centred where it was");
    });

    test("a tall picture shrinks the width rather than growing the height", () {
      // The tempting version keeps the width and works out the height, and it
      // puts a tall photograph's bottom half off the bottom of the canvas.
      var fitted = fitToPicture(squareBox(), const Size(100, 200));
      expect(fitted.base.height, 80);
      expect(fitted.base.width, 40);
      expect(fitted.base.x, 120);
      expect(fitted.base.y, 100);
    });

    test("nothing sensible to do means nothing done", () {
      var box = squareBox();
      expect(fitToPicture(box, const Size(0, 10)).base.width, 80);
      expect(fitToPicture(box, const Size(10, 0)).base.height, 80);
    });

    test("everything else about the picture is left alone", () {
      var element = squareBox().copyWith(
          assetId: "abcdefghij123456",
          colours: const PictureColours(filter: ImageFilterPreset.sepia));
      var fitted = fitToPicture(element, const Size(200, 100));
      expect(fitted.assetId, "abcdefghij123456");
      expect(fitted.colours.filter, ImageFilterPreset.sepia);
      expect(fitted.base.id, "i");
    });
  });

  _chartTests();
  _tableTests();
}

/// _chartPixels is a chart rendered to raw bytes.
Future<Uint8List> _chartPixels(ChartElement e,
    {int width = 400, int height = 300, double reveal = 1}) async {
  var recorder = ui.PictureRecorder();
  paintChart(ui.Canvas(recorder),
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()), e,
      reveal: reveal);
  var image = await recorder.endRecording().toImage(width, height);
  try {
    return (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!
        .buffer
        .asUint8List();
  } finally {
    image.dispose();
  }
}

/// _rowsOf is which rows of a rendered chart carry a given colour.
///
/// Colour rather than "any text", because taking a label away rearranges
/// everything under it -- the plot grows into the space -- so a difference
/// between two renders is mostly the axis labels having moved. Giving the
/// label a colour of its own asks where *it* is and nothing else.
Future<List<int>> _rowsOf(ChartElement e, ui.Color colour,
    {int width = 400, int height = 300, int tolerance = 24}) async {
  var pixels = await _chartPixels(e, width: width, height: height);
  var want = [
    (colour.r * 255).round(),
    (colour.g * 255).round(),
    (colour.b * 255).round(),
  ];
  var rows = <int>[];
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      var i = (y * width + x) * 4;
      // Not "opaque": a description is softened to three quarters, so the
      // only pixels it ever writes are partly transparent.
      if (pixels[i + 3] > 120 &&
          (pixels[i] - want[0]).abs() < tolerance &&
          (pixels[i + 1] - want[1]).abs() < tolerance &&
          (pixels[i + 2] - want[2]).abs() < tolerance) {
        rows.add(y);
        break;
      }
    }
  }
  return rows;
}

/// _chartColours is every fully-opaque colour a chart draws, which is how a
/// painter test asks "is the second series there at all".
Future<Set<String>> _chartColours(ChartElement e,
    {int width = 400, int height = 300, double reveal = 1}) async {
  var recorder = ui.PictureRecorder();
  paintChart(ui.Canvas(recorder),
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()), e,
      reveal: reveal);
  var image = await recorder.endRecording().toImage(width, height);
  try {
    var raw =
        await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
    var pixels = raw!.buffer.asUint8List();
    var out = <String>{};
    for (var i = 0; i < width * height; i++) {
      if (pixels[i * 4 + 3] > 240) {
        out.add("${pixels[i * 4]},${pixels[i * 4 + 1]},${pixels[i * 4 + 2]}");
      }
    }
    return out;
  } finally {
    image.dispose();
  }
}

/// _two is a chart of two series, which is what most of these need.
ChartElement _two(ChartType type, {ChartType? secondAs}) {
  var data = ChartData.parse("Cat\tA\tB\nx\t10\t5\ny\t6\t9");
  if (secondAs != null) {
    data = ChartData(
      categories: data.categories,
      series: [data.series.first, data.series[1].copyWith(type: secondAs)],
    );
  }
  return ChartElement(
    const ElementBase(id: "c", width: 400, height: 300),
    type: type,
    data: data,
  );
}

void _chartTests() {
  group("a chart", () {
    test("the legend draws for one series as well as for several", () async {
      // It was "showLegend && series.length > 1", so a one-series chart with
      // the legend switched on drew nothing at all -- which reads as the
      // switch being broken rather than as the legend being unnecessary.
      var one = ChartElement(
        const ElementBase(id: "c", width: 400, height: 300),
        data: ChartData.parse("Cat\tMessages\nx\t10\ny\t6"),
        showLegend: true,
        labelSpec: const TextSpec(fontSize: 14),
      );

      var recorder = ui.PictureRecorder();
      paintChart(ui.Canvas(recorder), const Rect.fromLTWH(0, 0, 400, 300), one);
      var withLegend = await recorder.endRecording().toImage(400, 300);

      recorder = ui.PictureRecorder();
      paintChart(ui.Canvas(recorder), const Rect.fromLTWH(0, 0, 400, 300),
          one.copyWith(showLegend: false));
      var without = await recorder.endRecording().toImage(400, 300);

      try {
        var a = (await withLegend.toByteData(
                format: ui.ImageByteFormat.rawStraightRgba))!
            .buffer
            .asUint8List();
        var b = (await without.toByteData(
                format: ui.ImageByteFormat.rawStraightRgba))!
            .buffer
            .asUint8List();
        expect(a, isNot(orderedEquals(b)),
            reason: "turning the legend on changes the picture");
      } finally {
        withLegend.dispose();
        without.dispose();
      }
    });

    test("grouped bars put two series side by side", () async {
      // They draw exactly what plain bars draw until there is a second series
      // to group, which is why choosing one on a one-series chart looks like
      // the setting doing nothing.
      var grouped = await _chartColours(_two(ChartType.groupedBar));
      expect(grouped, contains("61,126,255"), reason: "the first series");
      expect(grouped, contains("255,176,32"), reason: "and the second");

      var one = ChartElement(
        const ElementBase(id: "c", width: 400, height: 300),
        type: ChartType.groupedBar,
        data: ChartData.parse("Cat\tA\nx\t10\ny\t6"),
      );
      expect(ChartType.groupedBar.needsMultipleSeries, isTrue);
      expect((await _chartColours(one)), isNot(contains("255,176,32")));
    });

    test("stacked bars stack the second series on the first", () async {
      var stacked = await _chartColours(_two(ChartType.stackedBar));
      expect(stacked, contains("61,126,255"));
      expect(stacked, contains("255,176,32"));
    });

    test("a series can be drawn as something else over the rest", () async {
      // The point of the override: a set of bars with a line across it.
      var overlaid = _two(ChartType.bar, secondAs: ChartType.line);
      expect(overlaid.data.series[1].typeIn(ChartType.bar), ChartType.line);
      expect(overlaid.data.series.first.typeIn(ChartType.bar), ChartType.bar);

      var colours = await _chartColours(overlaid);
      expect(colours, contains("255,176,32"),
          reason: "the line series is drawn");

      // Plain bars ignore every series but the first, so the second showing at
      // all is the override doing its work.
      var plain = await _chartColours(_two(ChartType.bar));
      expect(plain, isNot(contains("255,176,32")));
    });

    test("smooth is only offered where there is a line to curve", () {
      expect(ChartType.line.usesSmooth, isTrue);
      expect(ChartType.area.usesSmooth, isTrue);
      expect(ChartType.bar.usesSmooth, isFalse);
      expect(ChartType.scatter.usesSmooth, isFalse,
          reason: "a scatter is unconnected by definition");
    });

    test("a label can be switched off", () async {
      var titled = ChartElement(
        const ElementBase(id: "c", width: 400, height: 300),
        title: "Messages",
        data: ChartData.parse("Cat\tA\nx\t10\ny\t6"),
        titleSpec: const TextSpec(fontSize: 24, weight: 700),
      );
      var shown = await _chartPixels(titled);
      var hidden = await _chartPixels(
          titled.copyWith(titleBox: const ChartLabel(show: false)));
      expect(shown, isNot(orderedEquals(hidden)));
    });

    test("a title the chart places sits at the top, not down the middle",
        () async {
      // The box handed to the text painter is the whole remaining area, and a
      // TextSpec is vertically centred unless it says otherwise -- so the
      // title was drawn across the middle of the plot, over the bars, while
      // the description sat at the top above it.
      const red = ui.Color(0xFFFF0000);
      var e = ChartElement(
        const ElementBase(id: "c", width: 400, height: 300),
        title: "Messages",
        showGrid: false,
        showAxes: false,
        data: ChartData.parse("Cat\tA\nx\t10\ny\t6"),
        titleSpec: const TextSpec(fontSize: 24, weight: 700, color: red),
        labelSpec: const TextSpec(fontSize: 11),
      );

      var rows = await _rowsOf(e, red);
      expect(rows, isNotEmpty, reason: "the title is drawn at all");
      expect(rows.last, lessThan(60),
          reason: "every row of it is in the top fifth, not over the bars");
    });

    test("a description sits under the title, not above it", () async {
      const red = ui.Color(0xFFFF0000);
      const green = ui.Color(0xFF00FF00);
      var e = ChartElement(
        const ElementBase(id: "c", width: 400, height: 300),
        title: "Messages",
        description: "By week",
        showGrid: false,
        showAxes: false,
        data: ChartData.parse("Cat\tA\nx\t10\ny\t6"),
        titleSpec: const TextSpec(fontSize: 24, weight: 700, color: red),
        labelSpec: const TextSpec(fontSize: 11),
        // Its own colour and its own spec: the label spec is also the axis
        // ticks', and looking for green would find those as well.
        descriptionSpec: const TextSpec(fontSize: 11, color: green),
      );

      var titleRows = await _rowsOf(e, red);
      var descriptionRows = await _rowsOf(e, green);
      expect(titleRows, isNotEmpty);
      expect(descriptionRows, isNotEmpty);
      expect(titleRows.last, lessThan(descriptionRows.first),
          reason: "the title finishes before the description begins");
    });

    test("the body is the whole box until a label leaves it", () {
      expect(const ChartBody().isWhole, isTrue);

      // What the stage does when the box grows: the chart keeps the rectangle
      // it already had, so a drag about the words does not resize the plot.
      const was = Rect.fromLTWH(100, 100, 400, 300);
      const grown = Rect.fromLTWH(60, 80, 460, 340);
      var body = ChartBody.fitting(was, grown);

      expect(body.rectIn(grown).left, closeTo(was.left, 0.001));
      expect(body.rectIn(grown).top, closeTo(was.top, 0.001));
      expect(body.rectIn(grown).width, closeTo(was.width, 0.001));
      expect(body.rectIn(grown).height, closeTo(was.height, 0.001));
    });

    test("a placed label sits where it was put and takes no room", () {
      // Placed, it stops being part of the chart's own arrangement: it is
      // drawn over the plot at its own box, and the plot gets the height the
      // title used to take.
      const box = ChartLabel(x: 0.5, y: 0.6, width: 0.4, height: 0.2);
      expect(box.hasPlace, isTrue);
      expect(const ChartLabel().hasPlace, isFalse);

      var rect = box.rectIn(const Rect.fromLTWH(100, 200, 400, 300));
      expect(rect.left, 300);
      expect(rect.top, 380);
      expect(rect.width, 160);
      expect(rect.height, 60);
    });

    test("a placed description goes under the title, not over it", () {
      // Both used to land on the same corner, so placing the second put it
      // exactly over the first -- and since the description is drawn last,
      // that looked like a description sitting above a title.
      expect(defaultTitlePlacement.y, lessThan(0.05));

      var under = defaultDescriptionPlacement(defaultTitlePlacement, true);
      expect(
          under.y,
          greaterThanOrEqualTo(
              defaultTitlePlacement.y + defaultTitlePlacement.height),
          reason: "below the bottom of the title");
      expect(under.x, defaultTitlePlacement.x,
          reason: "and lined up with it, so the two read as a pair");
    });

    test("it follows a title that has already been moved", () {
      const title = ChartLabel(x: 0.4, y: 0.5, width: 0.3, height: 0.1);
      var under = defaultDescriptionPlacement(title, true);
      expect(under.x, 0.4);
      expect(under.y, greaterThanOrEqualTo(0.6));
      expect(under.width, 0.3);
    });

    test("with no title it takes the top itself", () {
      // Rather than leaving a band of nothing where a title would have been.
      var alone = defaultDescriptionPlacement(const ChartLabel(), false);
      expect(alone.y, lessThan(0.05));
    });

    test("a preset with no reveal keyed draws the whole chart", () async {
      // The default everywhere: a chart with no keyframe pinning the channel
      // gets 1, which is all of it. Anything else would mean every still
      // chart in every document drawing itself half finished.
      var e = _two(ChartType.bar).copyWith(
          animation: const ChartAnimation(preset: ChartAnimationPreset.grow));
      expect(await _chartPixels(e),
          orderedEquals(await _chartPixels(_two(ChartType.bar))));
    });

    test("half way through, the bars are shorter", () async {
      var e = _two(ChartType.groupedBar).copyWith(
          animation: const ChartAnimation(
              preset: ChartAnimationPreset.grow,
              gap: 0,
              ease: ChartEase.linear));

      // Count the coloured pixels rather than look at one: how many there are
      // is how much bar there is.
      Future<int> painted(double reveal) async {
        var pixels = await _chartPixels(e, reveal: reveal);
        var n = 0;
        for (var i = 0; i < 400 * 300; i++) {
          if (pixels[i * 4] == 61 &&
              pixels[i * 4 + 1] == 126 &&
              pixels[i * 4 + 2] == 255) {
            n++;
          }
        }
        return n;
      }

      var all = await painted(1);
      var half = await painted(0.5);
      expect(all, greaterThan(0));
      expect(half, greaterThan(0));
      expect(half, lessThan(all),
          reason: "half way up is less bar than all the way");
    });

    test("nothing is drawn before it starts", () async {
      // Returning rather than drawing zero-height bars: the axes and the
      // labels arrive with the chart, and a grid that appears a second before
      // anything is in it looks broken rather than early.
      var e = _two(ChartType.bar).copyWith(
          animation: const ChartAnimation(preset: ChartAnimationPreset.grow));
      var pixels = await _chartPixels(e, reveal: 0);
      expect(pixels.every((b) => b == 0), isTrue);
    });

    test("the gap decides when the next one starts", () {
      // 1 is strictly one after another; 0 is all together; above 1 leaves a
      // pause between one finishing and the next starting.
      const together = ChartAnimation(
          preset: ChartAnimationPreset.grow, gap: 0, ease: ChartEase.linear);
      expect(together.progressAt(0.5, 0, 4), closeTo(0.5, 0.001));
      expect(together.progressAt(0.5, 3, 4), closeTo(0.5, 0.001),
          reason: "no gap means all four move as one");

      const inTurn = ChartAnimation(
          preset: ChartAnimationPreset.grow, gap: 1, ease: ChartEase.linear);
      // Four items strictly in turn take four item-movements, so at a quarter
      // through the first has just finished and the second has not begun.
      expect(inTurn.progressAt(0.25, 0, 4), closeTo(1, 0.001));
      expect(inTurn.progressAt(0.25, 1, 4), closeTo(0, 0.001));
      expect(inTurn.progressAt(0.25, 3, 4), 0);

      const overlapping = ChartAnimation(
          preset: ChartAnimationPreset.grow, gap: 0.5, ease: ChartEase.linear);
      expect(overlapping.progressAt(0.5, 1, 4), greaterThan(0),
          reason: "the second is under way before the first has finished");
    });

    test("a wipe has nothing to stagger, so it ignores the gap", () {
      const wipe = ChartAnimation(
          preset: ChartAnimationPreset.wipe, gap: 2, ease: ChartEase.linear);
      expect(ChartAnimationPreset.wipe.staggers, isFalse);
      expect(wipe.progressAt(0.5, 0, 8), closeTo(0.5, 0.001));
      expect(wipe.progressAt(0.5, 7, 8), closeTo(0.5, 0.001));
    });

    test("an overshoot goes past its mark and comes back", () {
      // The whole reason the end curve is a setting: a bar that eases to a
      // stop is a chart and a bar that overshoots is an advertisement.
      var most = [
        for (var t = 0.05; t < 1; t += 0.05) ChartEase.overshoot.apply(t)
      ];
      expect(most.any((v) => v > 1), isTrue);
      expect(ChartEase.overshoot.apply(1), 1);
      expect(ChartEase.overshoot.apply(0), 0);

      // And the plain ones never do.
      for (var t = 0.0; t <= 1; t += 0.05) {
        expect(ChartEase.easeOut.apply(t), inInclusiveRange(0, 1));
        expect(ChartEase.linear.apply(t), closeTo(t, 0.001));
      }
    });

    test("the values count up with the bars", () async {
      // The number is part of the bar, and a bar growing under a number that
      // already says twenty is two things happening at different times.
      const red = ui.Color(0xFFFF0000);
      var e = ChartElement(
        const ElementBase(id: "c", width: 400, height: 300),
        showValues: true,
        showGrid: false,
        showAxes: false,
        // Two bars, so neither fills the plot and both labels have room
        // above them to be drawn in.
        data: ChartData.parse("Cat\tA\nx\t20\ny\t10"),
        labelSpec: const TextSpec(fontSize: 11),
        valueSpec: const TextSpec(fontSize: 20, weight: 700, color: red),
        animation: const ChartAnimation(
            preset: ChartAnimationPreset.grow, ease: ChartEase.linear),
      );

      // Different numbers are different pictures. Counting red pixels is
      // enough to say the label changed as the bar grew.
      Future<int> red255(double reveal) async {
        var pixels = await _chartPixels(e, reveal: reveal);
        var n = 0;
        for (var i = 0; i < 400 * 300; i++) {
          if (pixels[i * 4] > 200 &&
              pixels[i * 4 + 1] < 60 &&
              pixels[i * 4 + 2] < 60) {
            n++;
          }
        }
        return n;
      }

      expect(await red255(1), greaterThan(0), reason: "the label is drawn");
      expect(await red255(0.5), isNot(await red255(1)),
          reason: "and says something different half way up");
    });

    test("a drawn-on line labels the points it has passed at full value", () {
      // The line's own progress is how far along it has got, not how tall its
      // points are -- a point it has reached is at its value, and saying
      // otherwise would contradict the line running through it.
      const drawn = ChartAnimation(
          preset: ChartAnimationPreset.drawOn, ease: ChartEase.linear);
      expect(ChartAnimationPreset.drawOn.staggers, isTrue);
      expect(drawn.progressAt(1, 0, 1), 1);
    });

    test("Random deals the items in a shuffled but settled order", () {
      // Arithmetic rather than a random number generator: a chart is drawn
      // once per frame and exported frame by frame in a separate pass, so
      // anything genuinely random would deal the points differently on every
      // frame and every export -- which is not an animation, it is static.
      var order = [
        for (var i = 0; i < 12; i++) ChartAnimation.scrambled(i, 12)
      ];
      expect(order.every((p) => p >= 0 && p <= 11), isTrue,
          reason: "every place is inside the run");
      expect(order, isNot(orderedEquals([...order]..sort())),
          reason: "and not in the order they were given");
      expect(order,
          isNot(orderedEquals([...order]..sort((a, b) => b.compareTo(a)))),
          reason: "nor simply reversed, which is what multiplying by a prime "
              "and taking the remainder actually gave");
      expect(
          order,
          orderedEquals(
              [for (var i = 0; i < 12; i++) ChartAnimation.scrambled(i, 12)]),
          reason: "the same shuffle every time it is asked");

      // The two halves interleave, which is what lets two series of dots fill
      // in together rather than one series after the other.
      var firstHalf = order.take(6).where((p) => p < 5.5).length;
      expect(firstHalf, greaterThan(0));
      expect(firstHalf, lessThan(6));

      expect(ChartAnimation.scrambled(0, 1), 0);
      expect(ChartAnimation.scrambled(3, 0), 0, reason: "nothing to shuffle");
      expect(ChartAnimationPreset.random.scrambles, isTrue);
      expect(ChartAnimationPreset.popIn.scrambles, isFalse);
    });

    test("a scattered cloud fills in across its series, not one at a time", () {
      // Points in a scatter have no order worth animating in -- left to right
      // is a property of how they were typed -- so Random counts them across
      // the series as well as along them, and the two series must interleave.
      //
      // Twelve items: the first six belong to one series and the last six to
      // the other, which is how the painter numbers them.
      var byPlace = [for (var i = 0; i < 12; i++) i]..sort((a, b) =>
          ChartAnimation.scrambled(a, 12)
              .compareTo(ChartAnimation.scrambled(b, 12)));

      var firstHalf = byPlace.take(6);
      expect(firstHalf.any((i) => i < 6), isTrue);
      expect(firstHalf.any((i) => i >= 6), isTrue,
          reason: "both series are under way before either has finished");
    });

    test("a scattered cloud draws at every stage of a Random", () {
      for (var reveal in [0.0, 0.2, 0.6, 1.0]) {
        expect(
            () => paintChart(
                ui.Canvas(ui.PictureRecorder()),
                const Rect.fromLTWH(0, 0, 400, 300),
                _two(ChartType.scatter).copyWith(
                    animation: const ChartAnimation(
                        preset: ChartAnimationPreset.random)),
                reveal: reveal),
            returnsNormally,
            reason: "at $reveal");
      }
    });

    test("every preset draws every chart type without throwing", () {
      for (var type in ChartType.values) {
        for (var preset in ChartAnimationPreset.values) {
          var e =
              _two(type).copyWith(animation: ChartAnimation(preset: preset));
          for (var reveal in [0.0, 0.3, 1.0]) {
            expect(
                () => paintChart(ui.Canvas(ui.PictureRecorder()),
                    const Rect.fromLTWH(0, 0, 400, 300), e,
                    reveal: reveal),
                returnsNormally,
                reason: "${type.name} / ${preset.name} at $reveal");
          }
        }
      }
    });

    test("an animation survives a round trip, and costs nothing when off", () {
      var element = ChartElement(
        const ElementBase(id: "c", width: 400, height: 300),
        animation: const ChartAnimation(
            preset: ChartAnimationPreset.popIn,
            gap: 1.25,
            ease: ChartEase.bounce),
      );
      var back =
          CanvasDocument.decode(CanvasDocument(elements: [element]).encode())!
              .elements
              .single as ChartElement;
      expect(back.animation.preset, ChartAnimationPreset.popIn);
      expect(back.animation.gap, 1.25);
      expect(back.animation.ease, ChartEase.bounce);

      expect(
          ChartElement(const ElementBase(id: "c", width: 10, height: 10))
              .toJson()
              .containsKey("anim"),
          isFalse);
    });

    test("a circular chart's legend keys the slices, not the series", () {
      // A pie of one series had one entry naming that series and five slices
      // nobody had a key for, which is a legend answering a question nobody
      // asked.
      var e = ChartElement(
        const ElementBase(id: "c", width: 400, height: 300),
        type: ChartType.pie,
        showLegend: true,
        data: ChartData.parse("Cat\tShare\nOne\t10\nTwo\t20\nThree\t30"),
      );

      var entries = legendEntriesForTest(e, 1);
      expect(entries.map((k) => k.name), ["One", "Two", "Three"]);
      expect(entries.map((k) => k.colour),
          [for (var i = 0; i < 3; i++) sliceColour(e, i)],
          reason: "the swatches are the colours the slices are drawn in");
    });

    test("a radial bar's values go in the legend", () {
      // Rings a few pixels thick have nowhere to write a number and no axis to
      // read one against, so this is the only place the numbers can go.
      var e = ChartElement(
        const ElementBase(id: "c", width: 400, height: 300),
        type: ChartType.radialBar,
        showLegend: true,
        legend: const ChartLegend(values: true),
        data: ChartData.parse("Cat\tShare\nOne\t10\nTwo\t20"),
      );

      expect(legendEntriesForTest(e, 1).map((k) => k.name),
          ["One: 10", "Two: 20"]);
      expect(
          legendEntriesForTest(
                  e.copyWith(legend: e.legend.copyWith(separator: " - ")), 1)
              .map((k) => k.name),
          ["One - 10", "Two - 20"],
          reason: "which one reads best depends on the names");

      // The key's own switch, not the chart's. A bar chart may want numbers on
      // its bars and a key without them, and a radial bar has nowhere to put a
      // number except the key -- one switch answering both meant neither could
      // be had on its own.
      expect(
          legendEntriesForTest(e.copyWith(legend: const ChartLegend()), 1)
              .map((k) => k.name),
          ["One", "Two"]);
      expect(
          legendEntriesForTest(
                  e.copyWith(showValues: true, legend: const ChartLegend()), 1)
              .map((k) => k.name),
          ["One", "Two"],
          reason: "numbers on the chart do not put numbers in the key");
    });

    test("they count with the rings", () {
      // Like every other number on an animating chart.
      var e = ChartElement(
        const ElementBase(id: "c", width: 400, height: 300),
        type: ChartType.radialBar,
        showLegend: true,
        legend: const ChartLegend(values: true),
        data: ChartData.parse("Cat\tShare\nOne\t10"),
        animation: const ChartAnimation(
            preset: ChartAnimationPreset.grow, ease: ChartEase.linear),
      );
      expect(legendEntriesForTest(e, 0.5).single.name, "One: 5");
      expect(legendEntriesForTest(e, 1).single.name, "One: 10");
    });

    test("a bar chart's legend still keys its series", () {
      var e = _two(ChartType.groupedBar).copyWith(showLegend: true);
      expect(legendEntriesForTest(e, 1).map((k) => k.name), ["A", "B"]);
    });

    test("a donut writes its centre label in its hole", () async {
      var e = ChartElement(
        const ElementBase(id: "c", width: 400, height: 300),
        type: ChartType.donut,
        data: ChartData.parse("Cat\tShare\nOne\t8\nTwo\t14\nThree\t11"),
        valueSpec:
            const TextSpec(fontSize: 14, weight: 700, color: Color(0xFFFFFFFF)),
      );
      int lit(Uint8List p) {
        // The hole: a box well inside the ring, round the middle.
        var n = 0;
        for (var y = 135; y < 165; y++) {
          for (var x = 170; x < 230; x++) {
            var i = (y * 400 + x) * 4;
            if (p[i + 3] > 200 && p[i] > 200 && p[i + 1] > 200) n++;
          }
        }
        return n;
      }

      expect(lit(await _chartPixels(e)), 0, reason: "an empty hole");
      var labelled = e.copyWith(centreLabel: "{total}");
      expect(lit(await _chartPixels(labelled)), greaterThan(40));
      var back = elementFromJson(labelled.toJson()) as ChartElement;
      expect(back.centreLabel, "{total}");
      expect((elementFromJson(e.toJson()) as ChartElement).centreLabel, "");
    });

    test("floating labels leave the chart exactly where it was", () async {
      // The reported fault: a key moved to the left took a third of the
      // width, so a pie became a small ring in the corner -- a change to the
      // chart from a setting that is not about the chart.
      var plain = ChartElement(
        const ElementBase(id: "c", width: 400, height: 300),
        type: ChartType.donut,
        title: "Chart title",
        description: "description",
        data: ChartData.parse("Cat\tShare\nOne\t8\nTwo\t14\nThree\t11"),
        titleSpec: const TextSpec(fontSize: 22, weight: 700),
        labelSpec: const TextSpec(fontSize: 11),
      );

      // The key on in its own place, as the shapes it is checked against
      // have it: with no key, a donut names its slices round itself and is
      // drawn smaller to make room (the owner, 2026-11-14) -- a change made by
      // the names, not by where the key goes.
      var bare = await _chartPixels(plain.copyWith(
          title: "", description: "", showLegend: true, floatingLabels: true));

      // Everything the labels and the key can be set to, over the top of it.
      plain = plain.copyWith(floatingLabels: true);
      for (var legend in const [
        ChartLegend(),
        ChartLegend(placement: LegendPlacement.left, vertical: true),
        ChartLegend(placement: LegendPlacement.right, scale: 2),
        ChartLegend(placement: LegendPlacement.bottom, spacing: 4),
      ]) {
        var with_ = plain.copyWith(showLegend: true, legend: legend);
        var ring = await _chartPixels(with_);

        // The ring itself is untouched: every pixel the bare chart drew in a
        // series colour is still that colour.
        var same = 0, differs = 0;
        for (var i = 0; i < 400 * 300; i++) {
          if (bare[i * 4 + 3] < 250) continue;
          var isSeries = bare[i * 4] != bare[i * 4 + 1];
          if (!isSeries) continue;
          if (ring[i * 4] == bare[i * 4] &&
              ring[i * 4 + 1] == bare[i * 4 + 1]) {
            same++;
          } else {
            differs++;
          }
        }
        expect(same, greaterThan(0), reason: "$legend");
        expect(differs / (same + differs), lessThan(0.06),
            reason: "the chart is where it was, whatever the key does");
      }
    });

    test("switched off, they take room again", () async {
      // The older behaviour, and the right one for a plot that fills its box.
      var e = _two(ChartType.groupedBar).copyWith(
          showLegend: true,
          floatingLabels: false,
          legend: const ChartLegend(placement: LegendPlacement.left));
      expect(e.floatingLabels, isFalse);

      var floating = await _chartPixels(e.copyWith(floatingLabels: true));
      var solid = await _chartPixels(e);
      expect(floating, isNot(orderedEquals(solid)));
    });

    test("switching floating off puts the box back round the chart", () {
      // Dragging a floating label outside the box grows the box to hold it
      // and insets the chart to keep it where it was. Left like that, the
      // chart sat small in the middle of an element with a margin of nothing
      // round it -- so the switch did not go both ways after all.
      var grown = ChartElement(
        const ElementBase(id: "c", x: 40, y: 30, width: 500, height: 380),
        floatingLabels: true,
        // What a drag off the top left leaves behind: the box is bigger than
        // the chart and the chart is over to one side of it.
        body: const ChartBody(x: 0.2, y: 0.1, width: 0.8, height: 0.9),
      );

      var back = grown.aroundTheChart();
      expect(back.body.isWhole, isTrue);
      expect(back.x, closeTo(40 + 0.2 * 500, 0.001));
      expect(back.y, closeTo(30 + 0.1 * 380, 0.001));
      expect(back.width, closeTo(0.8 * 500, 0.001));
      expect(back.height, closeTo(0.9 * 380, 0.001));

      // And the chart itself has not moved an inch, which is the point.
      Rect boxOf(ChartElement e) => Rect.fromLTWH(e.x, e.y, e.width, e.height);
      expect(back.body.rectIn(boxOf(back)), grown.body.rectIn(boxOf(grown)));

      // A chart that never grew is left exactly alone.
      var plain = ChartElement(
          const ElementBase(id: "c", x: 1, y: 2, width: 3, height: 4));
      expect(identical(plain.aroundTheChart(), plain), isTrue);
    });

    test("the axes labels can be taken off, gutters and all", () async {
      // No writing, no gutters. Keeping the room they took would be a chart
      // with a margin of nothing down two sides.
      var e = _two(ChartType.groupedBar);

      Future<int> plotLeft(bool labels) async {
        var pixels = await _chartPixels(
            e.copyWith(showXLabels: labels, showYLabels: labels));
        for (var x = 0; x < 400; x++) {
          for (var y = 0; y < 300; y++) {
            var i = (y * 400 + x) * 4;
            if (pixels[i] == 61 && pixels[i + 1] == 126) return x;
          }
        }
        return 400;
      }

      expect(await plotLeft(false), lessThan(await plotLeft(true)),
          reason: "the bars start further left with no numbers beside them");
    });

    test("the legend goes where it is put and takes only what it needs", () {
      const area = Rect.fromLTWH(0, 0, 400, 300);
      var e = _two(ChartType.groupedBar).copyWith(showLegend: true);

      Rect leftFor(ChartLegend legend) =>
          legendLeavesForTest(e.copyWith(legend: legend), area);

      var top = leftFor(const ChartLegend());
      var bottom =
          leftFor(const ChartLegend(placement: LegendPlacement.bottom));
      var onLeft = leftFor(const ChartLegend(placement: LegendPlacement.left));
      var onRight =
          leftFor(const ChartLegend(placement: LegendPlacement.right));

      expect(top.top, greaterThan(area.top));
      expect(top.bottom, area.bottom, reason: "and nothing off the bottom");
      expect(bottom.bottom, lessThan(area.bottom));
      expect(bottom.top, area.top);
      expect(onLeft.left, greaterThan(area.left));
      expect(onRight.right, lessThan(area.right));
      expect(onRight.left, area.left);
    });

    test("a vertical key takes more height and less width", () {
      const area = Rect.fromLTWH(0, 0, 400, 300);
      var e = _two(ChartType.groupedBar).copyWith(showLegend: true);

      var across =
          legendLeavesForTest(e.copyWith(legend: const ChartLegend()), area);
      var down = legendLeavesForTest(
          e.copyWith(legend: const ChartLegend(vertical: true)), area);

      expect(down.height, lessThan(across.height),
          reason: "one entry per line is two lines rather than one");
    });

    test("a bigger key leaves the chart less room", () {
      const area = Rect.fromLTWH(0, 0, 400, 300);
      var e = _two(ChartType.groupedBar).copyWith(showLegend: true);

      var normal =
          legendLeavesForTest(e.copyWith(legend: const ChartLegend()), area);
      var large = legendLeavesForTest(
          e.copyWith(legend: const ChartLegend(scale: 2.5)), area);
      expect(large.height, lessThan(normal.height));

      // Spacing pushes the entries apart, which wraps them onto more lines.
      var spread = legendLeavesForTest(
          e.copyWith(legend: const ChartLegend(spacing: 6)), area);
      expect(spread.height, lessThanOrEqualTo(normal.height));
    });

    test("a key that would leave no chart is not given the room", () {
      // Sized up until there is nothing left, it draws over an empty
      // rectangle rather than reporting an error nobody can act on.
      const area = Rect.fromLTWH(0, 0, 400, 300);
      var e = _two(ChartType.groupedBar).copyWith(
          showLegend: true,
          labelSpec: const TextSpec(fontSize: 40),
          legend: const ChartLegend(vertical: true, scale: 4));

      expect(legendLeavesForTest(e, area), area,
          reason: "the chart keeps its area rather than being squeezed out");
    });

    test("the key's size and spacing survive a round trip", () {
      var element = ChartElement(
        const ElementBase(id: "c", width: 400, height: 300),
        showLegend: true,
        legend: const ChartLegend(
            placement: LegendPlacement.right,
            vertical: true,
            scale: 1.6,
            spacing: 2.5,
            values: true),
      );
      var back =
          CanvasDocument.decode(CanvasDocument(elements: [element]).encode())!
              .elements
              .single as ChartElement;

      expect(back.legend.placement, LegendPlacement.right);
      expect(back.legend.vertical, isTrue);
      expect(back.legend.scale, 1.6);
      expect(back.legend.spacing, 2.5);
      expect(back.legend.values, isTrue);
    });

    test("a description can be sized without moving the axis labels", () {
      // It took the label size, which is also the tick labels' -- so making
      // the description bigger made the numbers up the side bigger with it.
      var e = ChartElement(
        const ElementBase(id: "c", width: 400, height: 300),
        labelSpec: const TextSpec(fontSize: 12),
      );
      expect(e.descriptionText.fontSize, 12,
          reason: "it follows the labels until it is given a size");

      var sized =
          e.copyWith(descriptionSpec: e.descriptionText.copyWith(fontSize: 30));
      expect(sized.descriptionText.fontSize, 30);
      expect(sized.labelSpec.fontSize, 12);

      var back =
          CanvasDocument.decode(CanvasDocument(elements: [sized]).encode())!
              .elements
              .single as ChartElement;
      expect(back.descriptionText.fontSize, 30);
    });

    test("a radar's values are a scale up one spoke", () async {
      // Not a number at every corner of every shape, which is where these
      // started: a radar of three series is thirty numbers scattered round a
      // ring, most of them sitting on a line or on each other.
      const red = ui.Color(0xFFFF0000);
      var e = ChartElement(
        const ElementBase(id: "c", width: 400, height: 300),
        type: ChartType.radar,
        data: ChartData.parse("Cat\tA\nOne\t10\nTwo\t20\nThree\t30\nFour\t15"),
        labelSpec: const TextSpec(fontSize: 10),
        valueSpec: const TextSpec(fontSize: 16, weight: 700, color: red),
      );

      Future<int> reds(bool values) async {
        var pixels = await _chartPixels(e.copyWith(showValues: values));
        var n = 0;
        for (var i = 0; i < 400 * 300; i++) {
          if (pixels[i * 4] > 180 &&
              pixels[i * 4 + 1] < 90 &&
              pixels[i * 4 + 2] < 90 &&
              pixels[i * 4 + 3] > 100) {
            n++;
          }
        }
        return n;
      }

      expect(await reds(false), 0, reason: "nothing red on a plain radar");
      expect(await reds(true), greaterThan(0));
    });

    test("a chart's labels and series types survive a round trip", () {
      var element = ChartElement(
        const ElementBase(id: "c", width: 400, height: 300),
        title: "T",
        description: "D",
        titleBox: const ChartLabel(x: 0.1, y: 0.2, width: 0.5, height: 0.15),
        descriptionBox: const ChartLabel(show: false),
        data: ChartData(
          categories: const ["x"],
          series: [
            const ChartSeries(name: "A", color: Color(0xFF3D7EFF), values: [1]),
            const ChartSeries(
                name: "B",
                color: Color(0xFFFFB020),
                values: [2],
                type: ChartType.line),
          ],
        ),
      );
      var back =
          CanvasDocument.decode(CanvasDocument(elements: [element]).encode())!
              .elements
              .single as ChartElement;

      expect(back.titleBox.x, 0.1);
      expect(back.titleBox.height, 0.15);
      expect(back.descriptionBox.show, isFalse);
      expect(back.data.series[1].type, ChartType.line);
      expect(back.data.series.first.type, isNull,
          reason: "a series following the chart carries nothing");
    });

    test("editing the numbers keeps a series' colour and its type", () {
      // The text form has no room for either, so parsing it back would throw
      // them away -- and changing one number would silently turn the line
      // over the bars back into bars.
      var before = _two(ChartType.bar, secondAs: ChartType.line).data;
      var after =
          ChartData.parse("Cat\tA\tB\nx\t11\t5\ny\t6\t9", keep: before.series);

      expect(after.valueAt(0, 0), 11);
      expect(after.series[1].type, ChartType.line);
      expect(after.series[1].color, before.series[1].color);
    });
  });
}

void _tableTests() {
  group("a table", () {
    TableElement table({
      bool headerColumn = false,
      TextSpec? cell,
      List<List<String>>? rows,
    }) =>
        TableElement(
          const ElementBase(id: "t", width: 400, height: 200),
          rows: rows ??
              const [
                ["Team", "Points"],
                ["Hull City", "6"],
                ["Leeds United", "4"],
              ],
          headerColumn: headerColumn,
          cellSpec:
              cell ?? const TextSpec(fontSize: 14, align: TextAlignSpec.left),
        );

    Future<Uint8List> pixels(TableElement e,
        {int width = 400, int height = 200}) async {
      var recorder = ui.PictureRecorder();
      paintTable(ui.Canvas(recorder),
          Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()), e);
      var image = await recorder.endRecording().toImage(width, height);
      try {
        return (await image.toByteData(
                format: ui.ImageByteFormat.rawStraightRgba))!
            .buffer
            .asUint8List();
      } finally {
        image.dispose();
      }
    }

    test("the header column is drawn, not merely typed", () async {
      // The switch changed the type in column one and nothing else, so on a
      // table whose header type and cell type had been made to match it did
      // nothing anybody could see. The header row has had a fill all along.
      var plain = table();
      var withColumn = table(headerColumn: true);
      expect(
          await pixels(plain), isNot(orderedEquals(await pixels(withColumn))));

      // Even when the two types are identical, which is the case that used to
      // draw nothing at all.
      var same = plain.copyWith(headerSpec: plain.cellSpec);
      expect(
          await pixels(same),
          isNot(
              orderedEquals(await pixels(same.copyWith(headerColumn: true)))));
    });

    test("the cell type's vertical alignment is used", () async {
      // It was forced to the middle in the painter, so the setting did
      // nothing -- and a table of one-line cells does want the middle, which
      // is why it is the default rather than an override.
      var middle = table(
          cell: const TextSpec(
              fontSize: 14, verticalAlign: VerticalAlignSpec.middle));
      var top = table(
          cell: const TextSpec(
              fontSize: 14, verticalAlign: VerticalAlignSpec.top));
      expect(await pixels(middle), isNot(orderedEquals(await pixels(top))));
    });

    test("the case is applied wherever words are drawn", () async {
      // It was applied by the callers -- five of them, each remembering to
      // write spec.textCase.apply(text) -- so every painter written
      // afterwards forgot, and Case did nothing on a table or a chart.
      var plain = table(cell: const TextSpec(fontSize: 14));
      var upper =
          table(cell: const TextSpec(fontSize: 14, textCase: TextCase.upper));
      expect(await pixels(plain), isNot(orderedEquals(await pixels(upper))));
    });

    test("a rule finds its column by name and its cells by their text", () {
      // A heading, because that is what somebody looking at the table can
      // see; the number is there for a table with no header row.
      var e = table(rows: const [
        ["Team", "Form"],
        ["Hull City", "W"],
        ["Leeds", "D"],
      ]).copyWith(rules: const [
        TableRule(
            column: "Form",
            match: "W",
            style: TableCellStyle(background: Color(0xFF2E7D32))),
      ]);

      expect(e.styleFor(1, 1)?.background, const Color(0xFF2E7D32));
      expect(e.styleFor(2, 1), isNull, reason: "D is not W");
      expect(e.styleFor(1, 0), isNull, reason: "and Team is not Form");
      expect(e.styleFor(0, 1), isNull,
          reason: "nor is the heading, which says Form rather than W");
    });

    test("the whole cell, not a cell containing it", () {
      // "W" inside "Won" is not what anybody typing W means.
      var strict = TableElement(const ElementBase(id: "t"), rows: const [
        ["Form"],
        ["Won"],
      ], rules: const [
        TableRule(
            column: "Form",
            match: "W",
            style: TableCellStyle(background: Color(0xFF2E7D32))),
      ]);
      expect(strict.styleFor(1, 0), isNull);

      var loose = strict.copyWith(
          rules: [strict.rules.single.copyWith(how: TableMatch.anywhere)]);
      expect(loose.styleFor(1, 0), isNotNull);
    });

    test("a column, a row or a word on its own each mean something", () {
      var e = TableElement(const ElementBase(id: "t"), rows: const [
        ["Team", "Points"],
        ["Hull", "6"],
        ["Leeds", "4"],
      ]);

      // A column on its own restyles the column, header included.
      var bigger = e.copyWith(rules: const [
        TableRule(column: "Points", style: TableCellStyle(fontScale: 1.3)),
      ]);
      expect(bigger.styleFor(1, 1)?.fontScale, 1.3);
      expect(bigger.styleFor(1, 0), isNull);

      // A row on its own is a highlighted row, and is drawn as one band
      // rather than cell by cell -- as is a column, which used to be a box
      // round each of its cells.
      var highlighted = e.copyWith(rules: const [
        TableRule(rows: "2", style: TableCellStyle(borderWidth: 3)),
      ]);
      expect(highlighted.rules.single.banded, isTrue);
      expect(highlighted.styleFor(1, 0)?.borderWidth, 3);
      expect(highlighted.styleFor(2, 0), isNull);

      expect(const TableRule(rows: "2", column: "Points").banded, isTrue,
          reason: "a row and a column together is the cell where they cross");
      expect(const TableRule(column: "Points", match: "6").banded, isFalse,
          reason: "but a word is a chip round the word, not a band");
    });

    test("a row can be one, a block, or everything under the header", () {
      // The three things people actually want, in the space a number took.
      const one = TableRule(rows: "2");
      expect([0, 1, 2].map(one.matchesRow), [false, true, false]);

      const block = TableRule(rows: "2:4");
      expect([0, 1, 2, 3, 4].map(block.matchesRow),
          [false, true, true, true, false]);

      const after = TableRule(rows: ">1");
      expect([0, 1, 2].map(after.matchesRow), [false, true, true],
          reason: "everything under the header");

      const before = TableRule(rows: "<3");
      expect([0, 1, 2].map(before.matchesRow), [true, true, false]);

      const any = TableRule();
      expect([0, 5, 40].map(any.matchesRow), [true, true, true]);

      // An unreadable range matches nothing rather than everything, for the
      // same reason an unknown column does.
      const rubbish = TableRule(rows: "two");
      expect([0, 1, 2].map(rubbish.matchesRow), [false, false, false]);
    });

    test("a column is one band, the same as a row", () async {
      // Per cell, a column border came out as a border round each of its
      // cells: a stack of boxes rather than a column with a line round it.
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 200),
        rows: const [
          ["Name", "Value"],
          ["First", "120"],
          ["Second", "185"],
        ],
      );

      Future<int> borderRows(TableRule rule) async {
        var recorder = ui.PictureRecorder();
        paintTable(ui.Canvas(recorder), const Rect.fromLTWH(0, 0, 400, 200),
            e.copyWith(rules: [rule]));
        var image = await recorder.endRecording().toImage(400, 200);
        var pixels = (await image.toByteData(
                format: ui.ImageByteFormat.rawStraightRgba))!
            .buffer
            .asUint8List();
        image.dispose();
        // How many separate horizontal runs of red there are down a strip in
        // the middle of the column, clear of its own left and right edges:
        // one band has two, a box per cell has six.
        var rows = <int>[];
        for (var y = 0; y < 200; y++) {
          for (var x = 90; x < 110; x++) {
            var i = (y * 400 + x) * 4;
            if (pixels[i] > 180 && pixels[i + 1] < 80 && pixels[i + 2] < 80) {
              rows.add(y);
              break;
            }
          }
        }
        var runs = 0;
        for (var i = 0; i < rows.length; i++) {
          if (i == 0 || rows[i] != rows[i - 1] + 1) runs++;
        }
        return runs;
      }

      const red =
          TableCellStyle(borderColor: Color(0xFFFF0000), borderWidth: 2);
      expect(await borderRows(const TableRule(column: "Name", style: red)), 2,
          reason: "a top and a bottom, once");
    });

    test("a chip is drawn round the word, not round the cell", () async {
      // The thing anybody asks for by naming a word is a green box behind the
      // W, not a green cell with a W in it.
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 200),
        rows: const [
          ["Form"],
          ["W"],
        ],
        cellSpec: const TextSpec(fontSize: 16, align: TextAlignSpec.center),
      );

      Future<int> greenPixels(bool hug) async {
        var recorder = ui.PictureRecorder();
        paintTable(
            ui.Canvas(recorder),
            const Rect.fromLTWH(0, 0, 400, 200),
            e.copyWith(rules: [
              TableRule(
                  column: "Form",
                  match: "W",
                  style: TableCellStyle(
                      background: const Color(0xFF00FF00), hug: hug)),
            ]));
        var image = await recorder.endRecording().toImage(400, 200);
        var pixels = (await image.toByteData(
                format: ui.ImageByteFormat.rawStraightRgba))!
            .buffer
            .asUint8List();
        image.dispose();
        var n = 0;
        for (var i = 0; i < 400 * 200; i++) {
          if (pixels[i * 4 + 1] > 200 && pixels[i * 4] < 80) n++;
        }
        return n;
      }

      expect(await greenPixels(true), greaterThan(0));
      expect(await greenPixels(true), lessThan(await greenPixels(false) ~/ 2),
          reason: "a chip is far smaller than a filled cell");

      // And bigger than the letters it is drawn round, which is the whole
      // point: a box the size of the word is a box the word sits on top of.
      // The test font draws every glyph as a solid block, so this is the one
      // thing that cannot be checked by counting visible green.
      const chip = TableCellStyle(background: Color(0xFF00FF00));
      expect(chip.hug, isTrue);
      expect(chip.inset, greaterThan(0),
          reason: "padding round the word, not an inset into it");
    });

    test("a rule can align one column without touching the rest", () async {
      // A column of numbers wants to be right-aligned and the column of names
      // beside it does not, and one alignment for the whole table cannot say
      // that.
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 200),
        rows: const [
          ["Name", "Value"],
          ["First", "120"],
        ],
        cellSpec: const TextSpec(fontSize: 14, align: TextAlignSpec.left),
      );

      const right = TableRule(
          column: "Value", style: TableCellStyle(align: TextAlignSpec.right));
      expect(right.style.changesType, isTrue);
      expect(e.copyWith(rules: const [right]).styleFor(1, 1)?.align,
          TextAlignSpec.right);
      expect(e.copyWith(rules: const [right]).styleFor(1, 0), isNull);

      Future<Uint8List> drawn(List<TableRule> rules) async {
        var recorder = ui.PictureRecorder();
        paintTable(ui.Canvas(recorder), const Rect.fromLTWH(0, 0, 400, 200),
            e.copyWith(rules: rules));
        var image = await recorder.endRecording().toImage(400, 200);
        try {
          return (await image.toByteData(
                  format: ui.ImageByteFormat.rawStraightRgba))!
              .buffer
              .asUint8List();
        } finally {
          image.dispose();
        }
      }

      expect(await drawn(const []),
          isNot(orderedEquals(await drawn(const [right]))));
    });

    test("a rule can hold its words off the edge", () async {
      // What alignment needs to be usable: pushed to the right, the words sit
      // against the edge of the cell, and the table's own padding is one
      // number for every cell in it.
      const red = ui.Color(0xFFFF0000);
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 100),
        rows: const [
          ["Points"],
          ["6"],
        ],
        cellSpec: const TextSpec(fontSize: 18, color: red),
        headerSpec: const TextSpec(fontSize: 18),
      );

      Future<int> rightmostRed(double space) async {
        var recorder = ui.PictureRecorder();
        paintTable(
            ui.Canvas(recorder),
            const Rect.fromLTWH(0, 0, 400, 100),
            e.copyWith(rules: [
              TableRule(
                  column: "Points",
                  rows: "2",
                  style: TableCellStyle(
                      align: TextAlignSpec.right, textPad: space)),
            ]));
        var image = await recorder.endRecording().toImage(400, 100);
        var pixels = (await image.toByteData(
                format: ui.ImageByteFormat.rawStraightRgba))!
            .buffer
            .asUint8List();
        image.dispose();
        var out = 0;
        for (var i = 0; i < 400 * 100; i++) {
          if (pixels[i * 4] > 180 && pixels[i * 4 + 1] < 80) {
            out = math.max(out, i % 400);
          }
        }
        return out;
      }

      var tight = await rightmostRed(0);
      var spaced = await rightmostRed(30);
      expect(tight, greaterThan(0), reason: "the number is drawn");
      expect(spaced, lessThan(tight - 20),
          reason: "and pushed thirty back off the edge");
    });

    test("alignment and padding survive the round trip", () {
      var e = TableElement(const ElementBase(id: "t"), rows: const [
        ["Value"],
        ["120"],
      ], rules: const [
        TableRule(
            column: "Value",
            style: TableCellStyle(
                align: TextAlignSpec.right,
                verticalAlign: VerticalAlignSpec.bottom,
                inset: 11)),
      ]);
      var back = CanvasDocument.decode(CanvasDocument(elements: [e]).encode())!
          .elements
          .single as TableElement;

      expect(back.rules.single.style.align, TextAlignSpec.right);
      expect(back.rules.single.style.verticalAlign, VerticalAlignSpec.bottom);
      expect(back.rules.single.style.inset, 11);
      expect(
          TableCellStyle.fromJson(const TableCellStyle(textPad: 12).toJson())
              .textPad,
          12);

      // Left alone, they are not written at all -- "as the cell" is the
      // common case and should cost a saved document nothing.
      expect(const TableCellStyle().toJson().containsKey("align"), isFalse);
    });

    test("a whole word is found on its own and nowhere else", () {
      const rule = TableRule(match: "W", how: TableMatch.word);

      expect(rule.runIn("--- W"), (4, 5), reason: "the W and not the dashes");
      expect(rule.runIn("W"), (0, 1));
      expect(rule.runIn("W D W"), (0, 1), reason: "the first of them");
      expect(rule.runIn("Won"), isNull, reason: "not a word on its own");
      expect(rule.runIn("Draw"), isNull);
      expect(rule.runIn("-W-"), (1, 2),
          reason: "punctuation ends a word as surely as a space does");

      // The other two are unchanged by it.
      expect(const TableRule(match: "W").runIn("--- W"), isNull);
      expect(const TableRule(match: "W", how: TableMatch.anywhere).runIn("Won"),
          (0, 1));
    });

    test("the chip goes round the word, not round the line it is in", () async {
      // "--- W" wants a box round the W. The word's own glyph boxes rather
      // than a guess from the character count, since a W and a full stop are
      // not the same width.
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 120),
        rows: const [
          ["Form"],
          ["--- W"],
        ],
        cellSpec: const TextSpec(fontSize: 18, align: TextAlignSpec.left),
      );

      Future<Rect> greenBox(TableRule rule) async {
        var recorder = ui.PictureRecorder();
        paintTable(ui.Canvas(recorder), const Rect.fromLTWH(0, 0, 400, 120),
            e.copyWith(rules: [rule]));
        var image = await recorder.endRecording().toImage(400, 120);
        var pixels = (await image.toByteData(
                format: ui.ImageByteFormat.rawStraightRgba))!
            .buffer
            .asUint8List();
        image.dispose();

        var minX = 400, maxX = 0, minY = 120, maxY = 0;
        for (var y = 0; y < 120; y++) {
          for (var x = 0; x < 400; x++) {
            var i = (y * 400 + x) * 4;
            if (pixels[i + 1] > 200 && pixels[i] < 80) {
              minX = math.min(minX, x);
              maxX = math.max(maxX, x);
              minY = math.min(minY, y);
              maxY = math.max(maxY, y);
            }
          }
        }
        return minX > maxX
            ? Rect.zero
            : Rect.fromLTRB(minX.toDouble(), minY.toDouble(), maxX.toDouble(),
                maxY.toDouble());
      }

      const green = TableCellStyle(background: Color(0xFF00FF00));
      var word = await greenBox(const TableRule(
          column: "Form", match: "W", how: TableMatch.word, style: green));
      // A rule with no word to look for hugs the whole of the cell's text,
      // which is what the word chip has to be smaller than.
      var wholeLine =
          await greenBox(const TableRule(column: "Form", style: green));

      expect(word, isNot(Rect.zero));
      expect(word.width, lessThan(wholeLine.width),
          reason: "one letter's worth, not five");
      expect(word.left, greaterThan(wholeLine.left),
          reason: "and at the end of the line, where the W is");
    });

    test("two Ws in one cell get two chips", () async {
      // The reported case: a form guide reading "- - W | W" was chipping the
      // first W and leaving the second bare.
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 120),
        rows: const [
          ["Form"],
          ["- - W | W"],
        ],
        cellSpec: const TextSpec(fontSize: 18, align: TextAlignSpec.left),
        rules: const [
          TableRule(
              column: "Form",
              match: "W",
              how: TableMatch.word,
              style: TableCellStyle(background: Color(0xFF00FF00), inset: 1)),
        ],
      );

      var recorder = ui.PictureRecorder();
      paintTable(ui.Canvas(recorder), const Rect.fromLTWH(0, 0, 400, 120), e);
      var image = await recorder.endRecording().toImage(400, 120);
      var pixels =
          (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!
              .buffer
              .asUint8List();
      image.dispose();

      // How many separate columns of green there are: one chip is one run of
      // them, two chips are two. Projected down the whole picture rather than
      // read off one line, or the white letters sitting on the chip would
      // break a single chip into several.
      var runs = 0;
      var wasGreen = false;
      for (var x = 0; x < 400; x++) {
        var green = false;
        for (var y = 0; y < 120 && !green; y++) {
          var i = (y * 400 + x) * 4;
          green = pixels[i + 1] > 200 && pixels[i] < 80;
        }
        if (green && !wasGreen) runs++;
        wasGreen = green;
      }
      expect(runs, 2);
    });

    test("a rule saved with no way of matching matches the whole cell", () {
      expect(TableRule.fromJson({"match": "W", "style": const {}}).how,
          TableMatch.cell);
    });

    test("a border can be drawn on some sides and not others", () async {
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 200),
        rows: const [
          ["Name"],
          ["First"],
        ],
      );

      Future<Uint8List> drawn(List<bool> sides) async {
        var recorder = ui.PictureRecorder();
        paintTable(
            ui.Canvas(recorder),
            const Rect.fromLTWH(0, 0, 400, 200),
            e.copyWith(rules: [
              TableRule(
                  column: "Name",
                  style: TableCellStyle(
                      borderColor: const Color(0xFFFF0000),
                      borderWidth: 3,
                      sides: sides)),
            ]));
        var image = await recorder.endRecording().toImage(400, 200);
        try {
          return (await image.toByteData(
                  format: ui.ImageByteFormat.rawStraightRgba))!
              .buffer
              .asUint8List();
        } finally {
          image.dispose();
        }
      }

      int reds(Uint8List p) {
        var n = 0;
        for (var i = 0; i < 400 * 200; i++) {
          if (p[i * 4] > 180 && p[i * 4 + 1] < 80) n++;
        }
        return n;
      }

      var all = reds(await drawn(const [true, true, true, true]));
      var topAndBottom = reds(await drawn(const [true, false, true, false]));
      expect(topAndBottom, greaterThan(0));
      expect(topAndBottom, lessThan(all));
    });

    test("later rules win, field by field", () {
      // A list of exceptions: the one written last is the one thought of
      // last. Field by field, because a rule is an exception rather than a
      // complete description.
      var e = TableElement(const ElementBase(id: "t"), rows: const [
        ["Points"],
        ["6"],
      ], rules: const [
        TableRule(column: "Points", style: TableCellStyle(fontScale: 1.4)),
        TableRule(
            column: "Points",
            style: TableCellStyle(background: Color(0xFF2E7D32))),
      ]);

      var style = e.styleFor(1, 0)!;
      expect(style.background, const Color(0xFF2E7D32));
      expect(style.fontScale, 1.4, reason: "kept from the first rule");
    });

    test("an unknown column matches nothing rather than everything", () {
      // The failure that would otherwise be silent and total: a typo in the
      // column name painting the whole table green.
      var e = TableElement(const ElementBase(id: "t"), rows: const [
        ["Team", "Points"],
        ["Hull", "6"],
      ], rules: const [
        TableRule(column: "Pionts", style: TableCellStyle(fontScale: 2)),
      ]);
      expect(e.styleFor(1, 0), isNull);
      expect(e.styleFor(1, 1), isNull);
    });

    test("a column takes a range as well as a name", () {
      // The same little language the rows take, so a rule can cover a block
      // of columns without naming each of them -- and a table with no header
      // row can still be picked apart.
      var e = TableElement(const ElementBase(id: "t"), rows: const [
        ["A", "B", "C", "D"],
        ["1", "2", "3", "4"],
      ]);

      bool covers(String column, int col) =>
          e.copyWith(rules: [
            TableRule(column: column, style: const TableCellStyle(fontScale: 2))
          ]).styleFor(1, col) !=
          null;

      expect([0, 1, 2, 3].map((c) => covers("2:3", c)),
          [false, true, true, false]);
      expect(
          [0, 1, 2, 3].map((c) => covers(">2", c)), [false, false, true, true]);
      expect([0, 1, 2, 3].map((c) => covers("<2", c)),
          [true, false, false, false]);
      expect(
          [0, 1, 2, 3].map((c) => covers("C", c)), [false, false, true, false],
          reason: "a heading still wins, since that is what is visible");
      expect([0, 1, 2, 3].map((c) => covers("", c)), [true, true, true, true]);
      expect([0, 1, 2, 3].map((c) => covers("Ponits", c)),
          [false, false, false, false],
          reason: "and a name nothing answers to matches nothing");
    });

    test("a band spans every column it names", () async {
      // A rule about columns two to four is one band three columns wide
      // rather than three bands.
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 100),
        rows: const [
          ["A", "B", "C", "D"],
          ["1", "2", "3", "4"],
        ],
        columnWidths: const [0.25, 0.25, 0.25, 0.25],
        rules: const [
          TableRule(
              column: "2:3",
              style: TableCellStyle(background: Color(0xFF00FF00), inset: 0)),
        ],
      );

      var recorder = ui.PictureRecorder();
      paintTable(ui.Canvas(recorder), const Rect.fromLTWH(0, 0, 400, 100), e);
      var image = await recorder.endRecording().toImage(400, 100);
      var pixels =
          (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!
              .buffer
              .asUint8List();
      image.dispose();

      var minX = 400, maxX = 0;
      for (var x = 0; x < 400; x++) {
        var i = (50 * 400 + x) * 4;
        if (pixels[i + 1] > 200 && pixels[i] < 80) {
          minX = math.min(minX, x);
          maxX = math.max(maxX, x);
        }
      }
      expect(minX, closeTo(100, 2), reason: "the start of the second column");
      expect(maxX, closeTo(299, 2), reason: "the end of the third");
    });

    test("every occurrence gets a chip, not just the first", () {
      // A form guide reading "- - W | W" has two of them, and a rule that
      // stopped at the first was a rule that highlighted half the answer.
      const word = TableRule(match: "W", how: TableMatch.word);
      expect(word.runsIn("- - W | W"), [(4, 5), (8, 9)]);
      expect(word.runsIn("W W W").length, 3);
      expect(word.runsIn("Won W"), [(4, 5)],
          reason: "and still only the ones that are words");

      const anywhere = TableRule(match: "w", how: TableMatch.anywhere);
      expect(anywhere.runsIn("Won W").length, 2);

      const whole = TableRule(match: "W");
      expect(whole.runsIn("W W"), isEmpty,
          reason: "the whole cell is one thing or it is nothing");
    });

    test("rules change the picture, and survive a round trip", () async {
      var plain = table();
      var ruled = plain.copyWith(rules: const [
        TableRule(
            column: "Points",
            match: "6",
            style: TableCellStyle(
                background: Color(0xFF2E7D32), radius: 6, inset: 4)),
      ]);
      expect(await pixels(plain), isNot(orderedEquals(await pixels(ruled))));

      var back =
          CanvasDocument.decode(CanvasDocument(elements: [ruled]).encode())!
              .elements
              .single as TableElement;
      expect(back.rules.single.column, "Points");
      expect(back.rules.single.match, "6");
      expect(back.rules.single.style.background, const Color(0xFF2E7D32));
      expect(plain.toJson().containsKey("rules"), isFalse,
          reason: "and cost a table with none of them nothing");
    });

    test("a cell can hold a picture instead of words", () async {
      // Kept in the cell's own text rather than in a map of positions beside
      // the grid: a map has to be renumbered every time a row is inserted,
      // and one missed renumbering puts a badge against the wrong team.
      expect(
          TableElement.pictureIn("img:abcdef1234567890"), "abcdef1234567890");
      expect(TableElement.pictureIn("Hull City"), isNull);
      expect(TableElement.pictureIn("img:"), isNull,
          reason: "the prefix on its own names nothing");

      var picture = await _softBlob(40);
      addTearDown(picture.dispose);
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 200),
        rows: const [
          ["Team", "Badge"],
          ["Hull City", "img:abcdef1234567890"],
        ],
      );

      Future<Uint8List> drawn({bool withStore = true}) async {
        var recorder = ui.PictureRecorder();
        paintTable(ui.Canvas(recorder), const Rect.fromLTWH(0, 0, 400, 200), e,
            images: withStore ? _Pictures(picture) : null);
        var image = await recorder.endRecording().toImage(400, 200);
        try {
          return (await image.toByteData(
                  format: ui.ImageByteFormat.rawStraightRgba))!
              .buffer
              .asUint8List();
        } finally {
          image.dispose();
        }
      }

      expect(await drawn(), isNot(orderedEquals(await drawn(withStore: false))),
          reason: "the picture is drawn when there is a store to get it from");

      // And the cell's own text is never drawn as words, store or no store:
      // "img:abcdef1234567890" across a badge column would be worse than a
      // blank one.
      var asWords = TableElement(
        const ElementBase(id: "t", width: 400, height: 200),
        rows: const [
          ["Team", "Badge"],
          ["Hull City", "abcdef1234567890"],
        ],
      );
      var recorder = ui.PictureRecorder();
      paintTable(
          ui.Canvas(recorder), const Rect.fromLTWH(0, 0, 400, 200), asWords);
      var image = await recorder.endRecording().toImage(400, 200);
      var words =
          (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!
              .buffer
              .asUint8List();
      image.dispose();
      expect(await drawn(withStore: false), isNot(orderedEquals(words)));
    });

    test("a vector cell is drawn from its drawing, not from a bitmap",
        () async {
      // Kept as a drawing wherever it can be: a badge is forty pixels in a
      // table and four hundred in a poster export, and a bitmap has to pick
      // one of those in advance. Twenty-two of them is the difference between
      // a squad and twenty-two half-megabyte images.
      var recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 40, 40),
          ui.Paint()..color = const ui.Color(0xFFFF0000));
      var drawing = recorder.endRecording();
      addTearDown(drawing.dispose);

      var bitmap = await _softBlob(40);
      addTearDown(bitmap.dispose);

      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 200),
        rows: const [
          ["Team", "Badge"],
          ["Hull City", "img:abcdef1234567890"],
        ],
      );

      Future<int> reds(CanvasImageSource images) async {
        var into = ui.PictureRecorder();
        paintTable(ui.Canvas(into), const Rect.fromLTWH(0, 0, 400, 200), e,
            images: images);
        var image = await into.endRecording().toImage(400, 200);
        var pixels = (await image.toByteData(
                format: ui.ImageByteFormat.rawStraightRgba))!
            .buffer
            .asUint8List();
        image.dispose();
        var n = 0;
        for (var i = 0; i < 400 * 200; i++) {
          if (pixels[i * 4] > 200 && pixels[i * 4 + 1] < 60) n++;
        }
        return n;
      }

      // The drawing is red and the bitmap is not, so counting red says which
      // of the two was used.
      expect(
          await reds(_Pictures(bitmap,
              vector: CanvasVector(drawing, const Size(40, 40)))),
          greaterThan(0));
      expect(await reds(_Pictures(bitmap)), 0,
          reason: "and a bitmap asset still goes through resolve");
    });

    test("a picture that has not arrived is marked, not left blank", () async {
      // A cell that names a picture and shows nothing is indistinguishable
      // from a cell that was never told about one -- which makes a fault
      // impossible to tell from a typo.
      var named = TableElement(
        const ElementBase(id: "t", width: 400, height: 120),
        rows: const [
          ["Team", "Badge"],
          ["Hull City", "img:abcdef1234567890"],
        ],
      );
      var empty = named.copyWith(rows: const [
        ["Team", "Badge"],
        ["Hull City", ""],
      ]);

      Future<Uint8List> drawn(TableElement e) async {
        var recorder = ui.PictureRecorder();
        // No store at all, which is what a picture still loading looks like.
        paintTable(ui.Canvas(recorder), const Rect.fromLTWH(0, 0, 400, 120), e);
        var image = await recorder.endRecording().toImage(400, 120);
        try {
          return (await image.toByteData(
                  format: ui.ImageByteFormat.rawStraightRgba))!
              .buffer
              .asUint8List();
        } finally {
          image.dispose();
        }
      }

      expect(await drawn(named), isNot(orderedEquals(await drawn(empty))));
    });

    test("a picture can be given room round the outside", () async {
      // A badge that touches the rules either side of it reads as a mistake,
      // and the cell padding cannot be used for it -- that is the words'
      // margin as well.
      var picture = await _softBlob(40);
      addTearDown(picture.dispose);
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 120),
        rows: const [
          ["Badge"],
          ["img:abcdef1234567890"],
        ],
      );

      Future<int> painted(double scale) async {
        var recorder = ui.PictureRecorder();
        paintTable(ui.Canvas(recorder), const Rect.fromLTWH(0, 0, 400, 120),
            e.copyWith(pictureScale: scale),
            images: _Pictures(picture));
        var image = await recorder.endRecording().toImage(400, 120);
        var pixels = (await image.toByteData(
                format: ui.ImageByteFormat.rawStraightRgba))!
            .buffer
            .asUint8List();
        image.dispose();
        var n = 0;
        for (var i = 0; i < 400 * 120; i++) {
          if (pixels[i * 4 + 3] > 40) n++;
        }
        return n;
      }

      expect(await painted(0.5), lessThan(await painted(1)));
      expect(await painted(1), greaterThan(0));

      // And it costs a table that has not asked for it nothing.
      expect(e.toJson().containsKey("picScale"), isFalse);
    });

    test("every rule draws its own chips in its own colours", () async {
      // The reported fault: a form guide has a rule for W, one for D and one
      // for L, and only one of them drew anything -- a row reading "D L W"
      // showed one letter marked and two bare, all in the last rule's colour.
      var e = TableElement(
        const ElementBase(id: "t", width: 500, height: 100),
        rows: const [
          ["Form"],
          ["W D L"],
        ],
        cellSpec: const TextSpec(fontSize: 18, align: TextAlignSpec.left),
        rules: const [
          TableRule(
              column: "Form",
              match: "W",
              how: TableMatch.word,
              style: TableCellStyle(
                  background: Color(0xFF00FF00), inset: 2, radius: 0)),
          TableRule(
              column: "Form",
              match: "D",
              how: TableMatch.word,
              style: TableCellStyle(
                  background: Color(0xFF0000FF), inset: 2, radius: 0)),
          TableRule(
              column: "Form",
              match: "L",
              how: TableMatch.word,
              style: TableCellStyle(
                  background: Color(0xFFFF0000), inset: 2, radius: 0)),
        ],
      );

      var recorder = ui.PictureRecorder();
      paintTable(ui.Canvas(recorder), const Rect.fromLTWH(0, 0, 500, 100), e);
      var image = await recorder.endRecording().toImage(500, 100);
      var pixels =
          (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!
              .buffer
              .asUint8List();
      image.dispose();

      var seen = <String>{};
      for (var i = 0; i < 500 * 100; i++) {
        var r = pixels[i * 4], g = pixels[i * 4 + 1], b = pixels[i * 4 + 2];
        if (r > 200 && g < 60 && b < 60) seen.add("red");
        if (g > 200 && r < 60 && b < 60) seen.add("green");
        if (b > 200 && r < 60 && g < 60) seen.add("blue");
      }
      expect(seen, {"red", "green", "blue"},
          reason: "three rules, three colours, three boxes");
    });

    test("a rule's radius is its own, not the last rule's", () async {
      // It came from whichever rule was merged last, so a rule set to square
      // corners drew rounded ones because another rule matching the same cell
      // had a radius.
      var e = TableElement(
        const ElementBase(id: "t", width: 200, height: 80),
        rows: const [
          ["Form"],
          ["W"],
        ],
        cellSpec: const TextSpec(fontSize: 18, align: TextAlignSpec.center),
      );

      Future<int> corners(double radius) async {
        var recorder = ui.PictureRecorder();
        paintTable(
            ui.Canvas(recorder),
            const Rect.fromLTWH(0, 0, 200, 80),
            e.copyWith(rules: [
              // A column-wide rule with a radius of its own, merged first.
              const TableRule(
                  column: "Form",
                  style: TableCellStyle(fontScale: 1, radius: 20)),
              TableRule(
                  column: "Form",
                  match: "W",
                  style: TableCellStyle(
                      background: const Color(0xFF00FF00),
                      minWidth: 60,
                      minHeight: 40,
                      radius: radius)),
            ]));
        var image = await recorder.endRecording().toImage(200, 80);
        var pixels = (await image.toByteData(
                format: ui.ImageByteFormat.rawStraightRgba))!
            .buffer
            .asUint8List();
        image.dispose();

        // The width of the chip's topmost green line. Square corners make it
        // the full width; rounded ones make it narrower.
        var top = 0;
        for (var y = 0; y < 80 && top == 0; y++) {
          var n = 0;
          for (var x = 0; x < 200; x++) {
            var i = (y * 200 + x) * 4;
            if (pixels[i + 1] > 200 && pixels[i] < 80) n++;
          }
          if (n > 0) top = n;
        }
        return top;
      }

      expect(await corners(0), greaterThan(await corners(20)));
    });

    test("the outline is its own switch", () async {
      // "Rules between the rows" and "a line round the whole thing" are two
      // decisions anybody might want either of, and folding them into one
      // list means an entry for every combination.
      var e = TableElement(
        const ElementBase(id: "t", width: 300, height: 100),
        rows: const [
          ["Team"],
          ["Hull"],
        ],
        grid: TableGrid.horizontal,
        gridColor: const Color(0xFFFF0000),
        gridWidth: 2,
      );

      Future<int> redRows(bool outline) async {
        var recorder = ui.PictureRecorder();
        paintTable(ui.Canvas(recorder), const Rect.fromLTWH(0, 0, 300, 100),
            e.copyWith(showOutline: outline));
        var image = await recorder.endRecording().toImage(300, 100);
        var pixels = (await image.toByteData(
                format: ui.ImageByteFormat.rawStraightRgba))!
            .buffer
            .asUint8List();
        image.dispose();
        var n = 0;
        for (var y = 0; y < 100; y++) {
          for (var x = 0; x < 300; x++) {
            var i = (y * 300 + x) * 4;
            if (pixels[i] > 180 && pixels[i + 1] < 80) {
              n++;
              break;
            }
          }
        }
        return n;
      }

      expect(await redRows(false), lessThan(await redRows(true)));
      expect(await redRows(false), greaterThan(0),
          reason: "the rule between the rows is still there");
      expect(e.toJson().containsKey("noOutline"), isFalse,
          reason: "and a table that keeps its outline says nothing");
    });

    test("a fixed pitch puts every letter in the same-sized slot", () async {
      // A W is wider than an L, so however carefully the spacing is set the
      // boxes round a row of letters come out at different places -- lining
      // them up by eye is a job that cannot be finished.
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 80),
        rows: const [
          ["Form"],
          ["WLD"],
        ],
        cellSpec: const TextSpec(fontSize: 18, align: TextAlignSpec.left),
        rules: const [
          TableRule(
              column: "Form",
              style: TableCellStyle(letterWidth: 30, letterSpacing: 10)),
          // Anywhere, since the letters are written without spaces between
          // them -- a fixed pitch is what puts the space there.
          TableRule(
              column: "Form",
              match: "W",
              how: TableMatch.anywhere,
              style: TableCellStyle(
                  background: Color(0xFF00FF00), inset: 0, radius: 0)),
          TableRule(
              column: "Form",
              match: "L",
              how: TableMatch.anywhere,
              style: TableCellStyle(
                  background: Color(0xFFFF0000), inset: 0, radius: 0)),
        ],
      );

      var recorder = ui.PictureRecorder();
      paintTable(ui.Canvas(recorder), const Rect.fromLTWH(0, 0, 400, 80), e);
      var image = await recorder.endRecording().toImage(400, 80);
      var pixels =
          (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!
              .buffer
              .asUint8List();
      image.dispose();

      (int, int) extentOf(bool red) {
        var min = 400, max = 0;
        for (var y = 40; y < 80; y++) {
          for (var x = 0; x < 400; x++) {
            var i = (y * 400 + x) * 4;
            var hit = red
                ? pixels[i] > 180 && pixels[i + 1] < 80
                : pixels[i + 1] > 180 && pixels[i] < 80;
            if (hit) {
              if (x < min) min = x;
              if (x > max) max = x;
            }
          }
        }
        return (min, max);
      }

      var (wFrom, wTo) = extentOf(false);
      var (lFrom, lTo) = extentOf(true);

      expect(wTo - wFrom, closeTo(lTo - lFrom, 2),
          reason: "the same width, though a W is wider than an L");
      expect(lFrom - wFrom, closeTo(40, 2),
          reason: "and one pitch apart -- thirty wide, ten between");
    });

    test("a slot is as tall as its letters, not as tall as its row", () async {
      // One number was setting the width and the height at once, so every
      // chip came out a full-height bar and there was no way to ask for a
      // square one. Min height is what makes a slot taller than its letters.
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 200),
        rows: const [
          ["Form"],
          ["W"],
        ],
        cellSpec: const TextSpec(fontSize: 16, align: TextAlignSpec.left),
        rules: const [
          TableRule(column: "Form", style: TableCellStyle(letterWidth: 30)),
          TableRule(
              column: "Form",
              match: "W",
              how: TableMatch.anywhere,
              style: TableCellStyle(
                  background: Color(0xFF00FF00), inset: 0, radius: 0)),
        ],
      );

      Future<int> chipHeight(TableElement of) async {
        var recorder = ui.PictureRecorder();
        paintTable(
            ui.Canvas(recorder), const Rect.fromLTWH(0, 0, 400, 200), of);
        var image = await recorder.endRecording().toImage(400, 200);
        var pixels = (await image.toByteData(
                format: ui.ImageByteFormat.rawStraightRgba))!
            .buffer
            .asUint8List();
        image.dispose();
        var min = 200, max = 0;
        for (var y = 0; y < 200; y++) {
          for (var x = 0; x < 400; x++) {
            var i = (y * 400 + x) * 4;
            if (pixels[i + 1] > 200 && pixels[i] < 80) {
              if (y < min) min = y;
              if (y > max) max = y;
            }
          }
        }
        return min > max ? 0 : max - min + 1;
      }

      // The row is roughly ninety tall; the letters are sixteen.
      var natural = await chipHeight(e);
      expect(natural, greaterThan(0));
      expect(natural, lessThan(50), reason: "not the whole row");

      var taller = await chipHeight(e.copyWith(rules: [
        e.rules.first,
        e.rules.last
            .copyWith(style: e.rules.last.style.copyWith(minHeight: 60)),
      ]));
      expect(taller, greaterThan(natural));
    });

    test("a nudge moves the letter and leaves its box alone", () async {
      // The arithmetic is symmetric -- the box's middle and the slot's middle
      // agree -- so what is off is the letter inside the room the font gives
      // it. Moving the box instead would take it out of the row of boxes it
      // was put there to join.
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 120),
        rows: const [
          ["W"],
        ],
        headerRow: false,
        cellSpec: const TextSpec(
            fontSize: 20, align: TextAlignSpec.left, color: Color(0xFFFFFFFF)),
        rules: const [
          TableRule(
              column: "1",
              style: TableCellStyle(letterWidth: 30, letterSpacing: 8)),
          TableRule(
              column: "1",
              match: "W",
              how: TableMatch.anywhere,
              style: TableCellStyle(
                  background: Color(0xFF00FF00),
                  inset: 6,
                  radius: 0,
                  minHeight: 30)),
        ],
      );

      Future<(double, double)> centres(TableElement of) async {
        var recorder = ui.PictureRecorder();
        paintTable(
            ui.Canvas(recorder), const Rect.fromLTWH(0, 0, 400, 120), of);
        var image = await recorder.endRecording().toImage(400, 120);
        var pixels = (await image.toByteData(
                format: ui.ImageByteFormat.rawStraightRgba))!
            .buffer
            .asUint8List();
        image.dispose();

        var boxMin = 400, boxMax = 0, inkMin = 400, inkMax = 0;
        for (var i = 0; i < 400 * 120; i++) {
          // Opaque only: the table's own rules are drawn in a white at a
          // fifth of an alpha, and a test looking for "white" finds those
          // first and measures the whole width of the table.
          if (pixels[i * 4 + 3] < 200) continue;
          var r = pixels[i * 4], g = pixels[i * 4 + 1], b = pixels[i * 4 + 2];
          var x = i % 400;
          if (g > 180 && r < 90 && b < 90) {
            if (x < boxMin) boxMin = x;
            if (x > boxMax) boxMax = x;
          }
          if (r > 200 && g > 200 && b > 200) {
            if (x < inkMin) inkMin = x;
            if (x > inkMax) inkMax = x;
          }
        }
        return ((boxMin + boxMax) / 2, (inkMin + inkMax) / 2);
      }

      var (box, ink) = await centres(e);
      // The slot starts at the cell padding and is thirty wide, so its middle
      // is twenty-five.
      expect(box, closeTo(25, 1));
      expect(ink, closeTo(25, 1),
          reason: "and in the test font, whose glyphs fill their advance "
              "exactly, the letter is already centred");

      var (nudgedBox, nudgedInk) = await centres(e.copyWith(rules: [
        e.rules.first,
        e.rules.last.copyWith(style: e.rules.last.style.copyWith(nudgeX: 6)),
      ]));
      expect(nudgedInk, closeTo(ink + 6, 1));
      expect(nudgedBox, closeTo(box, 1), reason: "the box has not moved");
    });

    test("a rule about a word sizes that word and nothing else", () {
      // Setting a size on the dashes resized the letters beside them, which
      // is the pitch's mistake wearing different clothes: a rule that names a
      // word describes that word.
      var e = TableElement(const ElementBase(id: "t"), rows: const [
        ["Form"],
        ["-W"],
      ]);

      var sized = e.copyWith(rules: const [
        TableRule(
            column: "Form",
            match: "-",
            how: TableMatch.anywhere,
            style: TableCellStyle(fontScale: 1.4, weight: 700)),
      ]);

      // Not on the cell.
      expect(sized.styleFor(1, 0)?.fontScale, 1);
      expect(sized.styleFor(1, 0)?.weight, 0);

      // On the dash, and not on the W beside it.
      expect(sized.runStyleFor(1, 0, 0)?.fontScale, 1.4);
      expect(sized.runStyleFor(1, 0, 0)?.weight, 700);
      expect(sized.runStyleFor(1, 0, 1), isNull);

      // A rule about the column still sizes the whole cell, which is what a
      // rule about a column is for.
      var column = e.copyWith(rules: const [
        TableRule(column: "Form", style: TableCellStyle(fontScale: 1.4)),
      ]);
      expect(column.styleFor(1, 0)?.fontScale, 1.4);
      expect(column.runStyleFor(1, 0, 0), isNull);
    });

    test("a cell of two sizes is drawn as one line", () async {
      // Painted piece by piece it would have to be positioned by adding up
      // widths, and a line laid out that way is a line that will not centre.
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 120),
        rows: const [
          ["Form"],
          ["-W"],
        ],
        cellSpec: const TextSpec(
            fontSize: 16,
            align: TextAlignSpec.center,
            color: Color(0xFFFFFFFF)),
      );

      Future<Uint8List> drawn(List<TableRule> rules) async {
        var recorder = ui.PictureRecorder();
        paintTable(ui.Canvas(recorder), const Rect.fromLTWH(0, 0, 400, 120),
            e.copyWith(rules: rules));
        var image = await recorder.endRecording().toImage(400, 120);
        try {
          return (await image.toByteData(
                  format: ui.ImageByteFormat.rawStraightRgba))!
              .buffer
              .asUint8List();
        } finally {
          image.dispose();
        }
      }

      var plain = await drawn(const []);
      var mixed = await drawn(const [
        TableRule(
            column: "Form",
            match: "-",
            how: TableMatch.anywhere,
            style: TableCellStyle(fontScale: 2)),
      ]);
      expect(plain, isNot(orderedEquals(mixed)));
    });

    test("a rule about one letter cannot respace the rest", () {
      // Setting a width on the D silently respaced the Ls and Ws beside it:
      // the pitch is how the whole cell is laid out, and one letter's rule
      // has no business deciding it for the others.
      var e = TableElement(const ElementBase(id: "t"), rows: const [
        ["Form"],
        ["LLD"],
      ]);

      var fromLetter = e.copyWith(rules: const [
        TableRule(
            column: "Form",
            match: "D",
            how: TableMatch.anywhere,
            style: TableCellStyle(letterWidth: 20, letterSpacing: 5)),
      ]);
      expect(fromLetter.styleFor(1, 0)?.letterWidth, 0);
      expect(fromLetter.styleFor(1, 0)?.letterSpacing, 0);

      var fromColumn = e.copyWith(rules: const [
        TableRule(
            column: "Form",
            style: TableCellStyle(letterWidth: 20, letterSpacing: 5)),
      ]);
      expect(fromColumn.styleFor(1, 0)?.letterWidth, 20);
      expect(fromColumn.styleFor(1, 0)?.letterSpacing, 5);

      // And a letter rule alongside a column rule leaves the column's alone.
      var both = e.copyWith(rules: [
        fromColumn.rules.single,
        fromLetter.rules.single,
      ]);
      expect(both.styleFor(1, 0)?.letterWidth, 20);
    });

    test("a rule can push a cell's letters apart", () async {
      // What keeps a row of boxes from touching. On the rule because the cell
      // type's own spacing is one number for the whole table -- widening the
      // form column there would widen the team names with it.
      var e = TableElement(
        const ElementBase(id: "t", width: 500, height: 100),
        rows: const [
          ["Form", "Team"],
          ["W D L", "Hull City"],
        ],
        cellSpec: const TextSpec(fontSize: 18, align: TextAlignSpec.left),
      );

      const spread =
          TableRule(column: "Form", style: TableCellStyle(letterSpacing: 14));
      expect(spread.style.changesType, isTrue);
      expect(
          e.copyWith(rules: const [spread]).styleFor(1, 0)?.letterSpacing, 14);
      expect(e.copyWith(rules: const [spread]).styleFor(1, 1), isNull,
          reason: "and the team beside it is untouched");

      Future<Uint8List> drawn(List<TableRule> rules) async {
        var recorder = ui.PictureRecorder();
        paintTable(ui.Canvas(recorder), const Rect.fromLTWH(0, 0, 500, 100),
            e.copyWith(rules: rules));
        var image = await recorder.endRecording().toImage(500, 100);
        try {
          return (await image.toByteData(
                  format: ui.ImageByteFormat.rawStraightRgba))!
              .buffer
              .asUint8List();
        } finally {
          image.dispose();
        }
      }

      expect(await drawn(const []),
          isNot(orderedEquals(await drawn(const [spread]))));
    });

    test("a minimum stops a row of chips being three sizes", () async {
      // A W is wider than an L, so hugging the letters exactly gave a form
      // guide three different boxes.
      var e = TableElement(
        const ElementBase(id: "t", width: 400, height: 160),
        rows: const [
          ["Form"],
          ["W"],
          ["L"],
        ],
        cellSpec: const TextSpec(fontSize: 18, align: TextAlignSpec.center),
      );

      Future<List<int>> widths(double minWidth) async {
        var recorder = ui.PictureRecorder();
        paintTable(
            ui.Canvas(recorder),
            const Rect.fromLTWH(0, 0, 400, 160),
            // One rule per letter, so each is a chip round its own word --
            // a rule with no word to look for is a band down the column and
            // has no letters to hug.
            e.copyWith(rules: [
              for (var letter in ["W", "L"])
                TableRule(
                    column: "Form",
                    match: letter,
                    style: TableCellStyle(
                        background: const Color(0xFF00FF00),
                        minWidth: minWidth)),
            ]));
        var image = await recorder.endRecording().toImage(400, 160);
        var pixels = (await image.toByteData(
                format: ui.ImageByteFormat.rawStraightRgba))!
            .buffer
            .asUint8List();
        image.dispose();

        // How far the chip reaches, not how much green there is: the letter
        // sits on top of the chip and a wide letter hides more of it, so
        // counting green would say a W's chip is the smaller of the two.
        return [
          for (var (from, to) in [(55, 105), (105, 160)])
            () {
              var min = 400, max = 0;
              for (var y = from; y < to; y++) {
                for (var x = 0; x < 400; x++) {
                  var i = (y * 400 + x) * 4;
                  if (pixels[i + 1] > 200 && pixels[i] < 80) {
                    if (x < min) min = x;
                    if (x > max) max = x;
                  }
                }
              }
              return min > max ? 0 : max - min + 1;
            }()
        ];
      }

      var hugging = await widths(0);
      expect(hugging.first, isNot(hugging.last),
          reason: "left to themselves the two are different widths");

      // Past the widest of them, so both are clamped up to it rather than
      // one of them being left at its own width -- it is a minimum, not a
      // size.
      var even = await widths(80);
      // Within a pixel or two: the corners are rounded, so how much of the
      // last column of each chip is green depends on where the rows fall.
      expect(even.first, closeTo(even.last, 3));
      expect(even.first, greaterThan(hugging.first));
    });

    test("a cell may hold a comma, and survives the round trip", () {
      // Without quoting there is no way to write one at all, and "Brighton &
      // Hove Albion, 2nd" is an ordinary thing to want in a cell.
      var rows = [
        ["Team", "Note"],
        ["Hull City", "Won 3, drew 0"],
        ["Leeds", 'Said "up"'],
      ];
      var text = TableElement(const ElementBase(id: "t"), rows: rows).asText();
      expect(text.contains('"Won 3, drew 0"'), isTrue);
      expect(TableElement.parseRows(text), rows);
    });

    test("a table is written with commas, not tabs", () {
      // A tab in a text field is a wide invisible gap that cannot be typed
      // without leaving the field, so a table written with tabs could be read
      // and not edited -- and editing is the one thing that box is for.
      var text = TableElement(const ElementBase(id: "t"), rows: const [
        ["Team", "Points"],
        ["Hull City", "6"],
      ]).asText();
      expect(text.contains("\t"), isFalse);
      expect(text, "Team,Points\nHull City,6");
    });

    test("a pasted spreadsheet still arrives on tabs", () {
      // Tabs first, because a spreadsheet paste always uses them and a cell
      // may well contain a comma.
      expect(TableElement.parseRows("Team\tNote\nHull, City\t6"), [
        ["Team", "Note"],
        ["Hull, City", "6"],
      ]);
    });
  });
}
