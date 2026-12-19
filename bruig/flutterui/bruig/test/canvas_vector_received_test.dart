import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/element_reading.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/render/vector_painter.dart';

// canvas_vector_received_test.dart is a drawing that came from someone else:
// a file read from a share or a page, whose numbers the app did not choose.
// Whatever such a file holds, the drawing must paint in a moment and save
// again, since one bad drawing would otherwise freeze or lose the whole
// canvas it is in.

/// _failingYet are the tests here that fail on the app as it is, each with
/// the reason, skipped until what they ask of the app is true.
const _failingYet = <String, String>{
  "a received dash cuts a line into a bounded number of pieces":
      "a dash is read as any length above nothing, and the painter cuts the "
          "whole line at that length",
  "a received drawing with words and a point out of range saves again":
      "a coordinate read from 1e999 is infinite, and the words' signature "
          "rounds it, which throws as the drawing is saved",
};

String? _skip(String name) => _failingYet[name];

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

void main() {
  const hang = "a dash this fine keeps the test isolate busy for hours, and "
      "no timeout can stop a loop that never yields; the count below "
      "proves it instead";
  test("a received dash so fine it would take for ever paints in a moment",
      skip: hang, () {
    var e = elementFromJson(_line({
      "dash": [1e-12]
    })) as VectorElement;
    var recorder = ui.PictureRecorder();
    paintVector(
        ui.Canvas(recorder), const Rect.fromLTWH(0, 0, 100, 100), e, null);
    recorder.endRecording().dispose();
  });

  const pieces = "a received dash cuts a line into a bounded number of pieces";
  test(pieces, skip: _skip(pieces), () {
    var e = elementFromJson(_line({
      "dash": [1e-12]
    })) as VectorElement;
    var shape = e.shapes!.single;
    var dash = shape.dash ?? const <double>[];
    var cycle = dash.fold(0.0, (a, b) => a + b);
    var length = 0.0;
    for (var m in vectorShapePath(shape).computeMetrics()) {
      length += m.length;
    }
    expect(length, closeTo(100, 0.01));
    // The painter adds one piece for each "on" length along the line.
    var count = cycle <= 0 ? 1 : length / cycle * (dash.length / 2).ceil();
    expect(count, lessThanOrEqualTo(100000));
  });

  const saves =
      "a received drawing with words and a point out of range saves again";
  test(saves, skip: _skip(saves), () {
    var json = _line({
      "p": [
        {"n": "RAW"}
      ],
      "text": {"t": "Hi", "font": "Inter", "size": 24, "sig": 0},
    }, raw: "[[1e999,0],[1,1]]");
    expect(() => jsonEncode(elementFromJson(json).toJson()), returnsNormally);
  });
}
