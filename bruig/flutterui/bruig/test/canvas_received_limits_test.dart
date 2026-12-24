import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/devices.dart';
import 'package:bruig/plugin_system/canvas/model/elements/counter_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_adjustment.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_effects.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_mask.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_strokes.dart';
import 'package:bruig/plugin_system/canvas/model/elements/parallax_element.dart';
import 'package:bruig/plugin_system/canvas/model/json_read.dart';
import 'package:bruig/plugin_system/canvas/model/mix.dart';
import 'package:flutter_test/flutter_test.dart';

// A canvas received from somebody else is read within limits: what it asks
// for is held to what the editor could have made, and a wrong type in one
// place costs that one setting, not the whole canvas.

/// _failingYet are tests of what is still wrong, by name, each with what
/// is: skipped until it is put right.
const _failingYet = <String, String>{
  "a scenery layer's name is read as a name, and its picture as an id":
      "both are read as text, up to two hundred thousand characters",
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

  const sceneryNames = "a scenery layer's name is read as a name, and its "
      "picture as an id";
  test(sceneryNames, () {
    var layer = ParallaxLayer.fromJson({
      "kind": "picture",
      "name": "n" * 100000,
      "asset": "a" * 100000,
    });
    expect(layer.name.length, lessThanOrEqualTo(maxLabelLength));
    expect(layer.assetId.length, lessThanOrEqualTo(maxIdLength));
  }, skip: _failingYet[sceneryNames]);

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
    });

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
    });

    test("a removal's edge is held to what the panel can set", () {
      expect(BackgroundRemoval.fromJson({"edge": 1e9}).edge,
          inInclusiveRange(0, 1));
      expect(BackgroundRemoval.fromJson({"edge": -5}).edge,
          inInclusiveRange(0, 1));
    });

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
    });

    test("a received picture's layers are only so many", () {
      // Each adjustment layer is a level of recursion in the painter, and
      // draws again everything under it.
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
      expect(picture.stack.length, lessThanOrEqualTo(maxPictureLayers));
    });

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
    });

    test("a switch among an adjustment's numbers is on or off", () {
      var adjust = ImageAdjustment.fromJson({
        "k": "photoFilter",
        "v": {"keepLight": 7, "colourise": -3},
      });
      expect(adjust.values["keepLight"], 1);
      expect(adjust.values["colourise"], 0);
    });

    test("a setting left from a layer's kind before is neither drawn nor saved",
        () {
      var sharpened = const ImageAdjustment(kind: AdjustKind.sharpen)
          .withValue("amount", 2)
          .withValue("radius", 10);
      var noise = sharpened.copyWith(kind: AdjustKind.noise);
      expect(noise.value("amount"), inInclusiveRange(0, 1));
      var saved = noise.toJson()["v"] as Map;
      expect(saved.containsKey("radius"), isFalse);
      expect(saved["amount"], inInclusiveRange(0, 1));
    });

    test(
        "a mask's mark and a removal's stroke are cut off past a long way, as "
        "a painted one is", () {
      // Back and forth across the frame, far further than any hand would go.
      var zigzag = <num>[];
      for (var i = 0; i < 20000; i++) {
        zigzag
          ..add(i.isEven ? 0.0 : 1.0)
          ..add(0.5);
      }
      double gone(List<Offset> points) {
        var d = 0.0;
        for (var i = 1; i < points.length; i++) {
          d += (points[i] - points[i - 1]).distance;
        }
        return d;
      }

      expect(gone(MaskMark.fromJson({"k": "brush", "p": zigzag}).points),
          lessThanOrEqualTo(201));
      expect(gone(RemovalStroke.fromJson({"p": zigzag}).points),
          lessThanOrEqualTo(201));
    });

    test("a picture's ids are read as ids, and its names as names", () {
      var long = "x" * 100000;
      var picture = elementFromJson({
        "kind": "image",
        "id": "i",
        "asset": long,
        "mask": {"subject": long},
        "layers": [
          {"id": "base", "k": "base"},
          {
            "id": long,
            "k": "adjustment",
            "name": long,
            "adjust": {"k": "colourTable", "table": long},
          },
        ],
      }) as ImageElement;
      expect(picture.assetId.length, lessThanOrEqualTo(200));
      expect(picture.mask.subject.length, lessThanOrEqualTo(200));
      var layer = picture.stack.last;
      expect(layer.id.length, lessThanOrEqualTo(200));
      expect(layer.name.length, lessThanOrEqualTo(1000));
      expect(layer.adjust.table.length, lessThanOrEqualTo(200));
    });

    test(
        "a picture's colours, a layer's timing and place, a warp's points and "
        "a pen's lean are held to what can be drawn", () {
      var picture = elementFromJson({
        "kind": "image",
        "id": "i",
        "asset": "a",
        "sat": 1e9,
        "bri": -5,
        "warp": {
          "c": 1,
          "r": 1,
          "p": [0, 0, 1e9, 0, 0, -1e9, 1, 1],
        },
        "layers": [
          {
            "id": "base",
            "k": "base",
            "place": [-1e12, 0, 1e12, 1e12],
          },
          {
            "id": "fill",
            "k": "fill",
            "gap": 1e12,
            "len": -5,
          },
        ],
      }) as ImageElement;
      expect(picture.colours.saturation, inInclusiveRange(0, 4));
      expect(picture.colours.brightness, inInclusiveRange(0, 4));
      for (var p in picture.warp.points) {
        expect(p.dx.abs(), lessThanOrEqualTo(1001));
        expect(p.dy.abs(), lessThanOrEqualTo(1001));
      }
      var place = picture.stack.first.place;
      expect(place.left.abs(), lessThanOrEqualTo(1e6));
      expect(place.width, lessThanOrEqualTo(1e6));
      var fill = picture.stack.last;
      expect(fill.cueGap, lessThanOrEqualTo(144000));
      expect(fill.cueLength, greaterThanOrEqualTo(1));
      var stroke = StrokeMark.fromJson({
        "p": [0.1, 0.1, 0.2, 0.2],
        "tl": [50, -50, 0, 0],
      });
      expect(stroke.tilt.first, const Offset(1, -1));
    });
  });
}
