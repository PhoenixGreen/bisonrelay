import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/devices.dart';
import 'package:bruig/plugin_system/canvas/model/elements/counter_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_adjustment.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_effects.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_mask.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_strokes.dart';
import 'package:bruig/plugin_system/canvas/model/elements/parallax_element.dart';
import 'package:bruig/plugin_system/canvas/model/mix.dart';
import 'package:flutter_test/flutter_test.dart';

// A canvas received from somebody else is read within limits: what it asks
// for is held to what the editor could have made, and a wrong type in one
// place costs that one setting, not the whole canvas.

/// _failingYet are the tests here that the code does not pass yet, each with
/// why: skipped until it does.
const _failingYet = {
  "a picture's removal strokes and hints are only so many":
      "BackgroundRemoval.fromJson reads every stroke and hint sent",
  "a removal stroke's brush is held to what the panel can set":
      "RemovalStroke.fromJson keeps any radius, hardness and snap",
  "a removal's edge is held to what the panel can set":
      "BackgroundRemoval.fromJson keeps any edge",
  "a mask's marks are only so many, and a mark's pressures no more than "
      "its points": "ImageMask.fromJson reads every mark, and MaskMark and "
      "StrokeMark every pressure",
  "a received picture's layers are only so many":
      "ImageElement.fromJson reads every layer; each adjustment layer is a "
          "level of recursion in the painter",
  "an adjustment's, an effect's and a texture's numbers are held to their "
          "ranges":
      "their fromJson keep any number under any name; only withValue clamps",
};

void main() {
  test("a chain of devices is read only so long", () {
    var many = [
      for (var i = 0; i < 5000; i++) {"kind": DeviceKind.reverb.name},
    ];
    expect(
        ChannelMix.fromJson({"devices": many}).devices.length, maxChainDevices);
    expect(ReturnChannel.fromJson({"id": "r", "devices": many})!.devices.length,
        maxChainDevices);
  });

  test("a scenery layer is no smaller than the editor makes one", () {
    var layer = ParallaxLayer.fromJson({"size": 0.002});
    expect(layer.size, greaterThanOrEqualTo(0.1));
  });

  test("a curve's points: on the square, in order, and only so many", () {
    var flat = <num>[];
    for (var i = 0; i < 10000; i++) {
      flat
        ..add(i.isEven ? 5 : -3)
        ..add(i / 10000);
    }
    var a = ImageAdjustment.fromJson({
      "curves": {
        CurveChannel.rgb.name: [0.9, 0.1, 0.1, 0.9, ...flat],
      }
    });
    var points = a.curves[CurveChannel.rgb]!;
    expect(points.length, lessThanOrEqualTo(64));
    expect(
        points.every((p) => p.dx >= 0 && p.dx <= 1 && p.dy >= 0 && p.dy <= 1),
        isTrue);
    for (var i = 1; i < points.length; i++) {
      expect(points[i].dx, greaterThanOrEqualTo(points[i - 1].dx));
    }
  });

  test("a painted stroke is cut off past a long way, and strokes are counted",
      () {
    // Back and forth across the frame, far further than any hand would go.
    var zigzag = <num>[];
    for (var i = 0; i < 20000; i++) {
      zigzag
        ..add(i.isEven ? 0.0 : 1.0)
        ..add(0.5);
    }
    var stroke = StrokeMark.fromJson({"p": zigzag});
    var gone = 0.0;
    for (var i = 1; i < stroke.points.length; i++) {
      gone += (stroke.points[i] - stroke.points[i - 1]).distance;
    }
    expect(gone, lessThanOrEqualTo(201));
    var strokes = strokesFromJson([
      for (var i = 0; i < maxStrokes + 50; i++)
        <String, dynamic>{
          "p": [0, 0]
        },
    ]);
    expect(strokes.length, maxStrokes);
  });

  test("a button's name that is not text is skipped, not the whole canvas", () {
    var counter = elementFromJson({
      "kind": "counter",
      "id": "n",
      "buttons": [1, null, "reset"],
    });
    expect(counter, isA<CounterElement>());
  });

  group("a picture", () {
    // Each of these is drawn, worked out or rasterised for every stroke,
    // mark or layer: a received canvas holding millions of them, or a brush
    // as wide as a field, would freeze the app as it loads.
    test("a picture's removal strokes and hints are only so many", () {
      var many = [
        for (var i = 0; i < maxStrokes * 5; i++)
          <String, dynamic>{
            "p": [0.5, 0.5],
            "r": 0.05
          },
      ];
      var removal = BackgroundRemoval.fromJson(
          {"mode": "learn", "strokes": many, "hints": many});
      expect(removal.strokes.length, lessThanOrEqualTo(maxStrokes));
      expect(removal.hints.length, lessThanOrEqualTo(maxStrokes));
    },
        skip: _failingYet[
            "a picture's removal strokes and hints are only so many"]);

    test("a removal stroke's brush is held to what the panel can set", () {
      var wide = RemovalStroke.fromJson({
        "p": [0.5, 0.5],
        "r": 1e6,
        "hard": 40,
        "snap": 1e9,
      });
      expect(wide.radius, inInclusiveRange(0.0005, 1));
      expect(wide.hardness, inInclusiveRange(0, 1));
      expect(wide.snap, inInclusiveRange(0, 1));
      var none = RemovalStroke.fromJson({
        "p": [0.5, 0.5],
        "r": -3,
        "hard": -1,
        "snap": -1,
      });
      expect(none.radius, greaterThan(0));
      expect(none.hardness, greaterThanOrEqualTo(0));
      expect(none.snap, greaterThanOrEqualTo(0));
    },
        skip: _failingYet[
            "a removal stroke's brush is held to what the panel can set"]);

    test("a removal's edge is held to what the panel can set", () {
      expect(BackgroundRemoval.fromJson({"edge": 1e9}).edge,
          inInclusiveRange(0, 1));
      expect(BackgroundRemoval.fromJson({"edge": -5}).edge,
          inInclusiveRange(0, 1));
    }, skip: _failingYet["a removal's edge is held to what the panel can set"]);

    test(
        "a mask's marks are only so many, and a mark's pressures no more than "
        "its points", () {
      var mark = <String, dynamic>{
        "k": "brush",
        "p": [0.1, 0.1, 0.2, 0.2],
        "pr": List<double>.filled(5000, 0.5),
      };
      var mask = ImageMask.fromJson({
        "marks": List.filled(maxStrokes + 10, <String, dynamic>{
          "k": "brush",
          "p": [0.1, 0.1, 0.2, 0.2],
        }),
      });
      expect(mask.marks.length, lessThanOrEqualTo(maxStrokes));
      var pressed = ImageMask.fromJson({
        "marks": [mark],
      }).marks.first;
      expect(pressed.pressure.length, lessThanOrEqualTo(pressed.points.length));
      var stroke = StrokeMark.fromJson(mark);
      expect(stroke.pressure.length, lessThanOrEqualTo(stroke.points.length));
    },
        skip: _failingYet[
            "a mask's marks are only so many, and a mark's pressures no more "
                "than its points"]);

    test("a received picture's layers are only so many", () {
      // An action brings at most 48, "since each layer is drawn again for
      // every one over it"; the picture's own layers should be no more.
      var picture = elementFromJson({
        "kind": "image",
        "id": "i",
        "asset": "a",
        "layers": [
          {"id": "base", "k": "base"},
          for (var i = 0; i < 5000; i++)
            {
              "id": "adjust$i",
              "k": "adjustment",
              "adjust": {"k": "invert"}
            },
        ],
      }) as ImageElement;
      expect(picture.stack.length, lessThanOrEqualTo(48));
    }, skip: _failingYet["a received picture's layers are only so many"]);

    test(
        "an adjustment's, an effect's and a texture's numbers are held to "
        "their ranges", () {
      var adjust = ImageAdjustment.fromJson({
        "k": "sharpen",
        "v": {"amount": 1e9, "radius": -50, "nonsense": 4},
      });
      expect(adjust.value("amount"), inInclusiveRange(0, 3));
      expect(adjust.value("radius"), inInclusiveRange(0.5, 20));
      expect(adjust.values.containsKey("nonsense"), isFalse);
      var effect = LayerEffect.fromJson({
        "k": "motionBlur",
        "v": {"distance": 1e7, "nonsense": 4},
      });
      expect(effect.value("distance"), inInclusiveRange(0, 400));
      expect(effect.values.containsKey("nonsense"), isFalse);
      var texture = TextureSpec.fromJson({
        "k": "paper",
        "v": {"scale": 1e9},
      });
      expect(texture.value("scale"), inInclusiveRange(5, 400));
    },
        skip: _failingYet[
            "an adjustment's, an effect's and a texture's numbers are held "
                "to their ranges"]);
  });
}
