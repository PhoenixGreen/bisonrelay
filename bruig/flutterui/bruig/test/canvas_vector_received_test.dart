import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/components/paint_spec.dart';
import 'package:bruig/plugin_system/canvas/model/bones.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_limits.dart';
import 'package:bruig/plugin_system/canvas/model/element_reading.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/vector_drawn.dart';
import 'package:bruig/plugin_system/canvas/render/vector_painter.dart';

// canvas_vector_received_test.dart is a drawing that came from someone else:
// a file read from a share or a page, whose numbers the app did not choose.
// Whatever such a file holds, the drawing must paint in a moment and save
// again, since one bad drawing would otherwise freeze or lose the whole
// canvas it is in. A drawing made here at the edge of what reading allows
// (the finest dash on the longest line, a point worked out as no number)
// must do the same.

/// _line is a 100-long straight line, as JSON, with [also] laid over its
/// shape; [raw] is spliced in as written, for numbers that JSON reads as
/// infinite.
Map<String, dynamic> _line(Map<String, dynamic> also, {String raw = ""}) {
  var e = VectorElement(const ElementBase(id: "v", width: 100, height: 100),
      viewBox: const Rect.fromLTWH(0, 0, 100, 100),
      shapes: const [
        VectorShape(paths: [
          VectorPath([VectorNode(0, 50), VectorNode(100, 50)])
        ], stroke: Color(0xFF000000), strokeWidth: 2),
      ]);
  var json = e.toJson();
  (json["shapes"] as List)[0] = {
    ...((json["shapes"] as List)[0] as Map<String, dynamic>),
    ...also,
  };
  var text = jsonEncode(json);
  if (raw.isNotEmpty) text = text.replaceFirst('"RAW"', raw);
  return jsonDecode(text) as Map<String, dynamic>;
}

/// _pieces is how many pieces [path] is cut into by the painter's dash.
int _pieces(Path path, List<double> dash) =>
    vectorDashed(path, dash).computeMetrics().length;

void main() {
  test("a received dash so fine it would take for ever paints in a moment", () {
    var e = elementFromJson(_line({
      "dash": [1e-12]
    })) as VectorElement;
    var recorder = ui.PictureRecorder();
    paintVector(
        ui.Canvas(recorder), const Rect.fromLTWH(0, 0, 100, 100), e, null);
    recorder.endRecording().dispose();
  });

  test("a received dash is cut into a bounded number of pieces", () {
    var e = elementFromJson(_line({
      "dash": [1e-12]
    })) as VectorElement;
    var shape = e.shapes!.single;
    expect(shape.dash, [minDashLength], reason: "read at the floor");
    expect(_pieces(vectorShapePath(shape), shape.dash!),
        lessThanOrEqualTo(maxDashPieces + 1));
  });

  test("a dash at the floor on the longest line paints in a moment", () {
    var line = Path()
      ..moveTo(-maxDrawingCoordinate, 0)
      ..lineTo(maxDrawingCoordinate, 0);
    var watch = Stopwatch()..start();
    expect(_pieces(line, const [minDashLength, minDashLength]),
        lessThanOrEqualTo(maxDashPieces + 1));
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
  });

  test("a dash cut short of its line's end draws the rest unbroken", () {
    var line = Path()
      ..moveTo(0, 0)
      ..lineTo(1000, 0);
    var dashed = vectorDashed(line, const [minDashLength, minDashLength]);
    var reach = 0.0;
    for (var m in dashed.computeMetrics()) {
      reach = math.max(reach, m.getTangentForOffset(m.length)!.position.dx);
    }
    expect(reach, closeTo(1000, 1e-6));
  });

  test("a dash a line holds fewer pieces of than the limit is drawn whole", () {
    var line = Path()
      ..moveTo(0, 0)
      ..lineTo(100, 0);
    expect(_pieces(line, const [6, 4]), 10);
  });

  test("a received drawing with words and a point out of range saves again",
      () {
    var json = _line({
      "p": [
        {"n": "RAW"}
      ],
      "text": {"t": "Hi", "font": "Inter", "size": 24, "sig": 0},
    }, raw: "[[1e999,0],[1,1]]");
    expect(() => jsonEncode(elementFromJson(json).toJson()), returnsNormally);
  });

  test("words whose points were worked out as no number still save", () {
    for (var bad in [double.infinity, double.nan, 1e307]) {
      var runs = [
        VectorPath([VectorNode(bad, 0), const VectorNode(1, 1)])
      ];
      var shape = VectorShape(
          paths: runs, text: VectorText(signature: pathSignature(runs)));
      expect(() => jsonEncode(shape.toJson()), returnsNormally, reason: "$bad");
    }
  });

  test("a tint or a bone worked out as no number still saves, as nought", () {
    for (var bad in [double.infinity, double.negativeInfinity, double.nan]) {
      var tint = VectorTint(
          points: [Offset(bad, 1), const Offset(2, 2)],
          paint: const PaintSpec(Color(0xFF000000)),
          width: bad);
      var back = VectorTint.fromJson(jsonDecode(jsonEncode(tint.toJson())))!;
      expect(back.points.first, const Offset(0, 1), reason: "$bad");
      expect(back.width, 0, reason: "$bad");
      var bone = VectorBone(
          id: "b", x: bad, y: 1, angle: bad, length: bad, minTurn: bad);
      var json = jsonDecode(jsonEncode(bone.toJson())) as Map<String, dynamic>;
      expect([
        json["x"],
        json["y"],
        json["a"],
        json["l"],
        json["min"]
      ], [
        0,
        1,
        0,
        0,
        0
      ], reason: "$bad");
    }
    // A number too big to round to hundredths is no number once rounded.
    var far = VectorBone(id: "b", x: 1e307, y: 0, angle: 0, length: 1);
    expect(jsonDecode(jsonEncode(far.toJson()))["x"], 1e307);
  });
}
