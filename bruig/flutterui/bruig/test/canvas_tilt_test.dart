import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_tilt_test.dart is an element leant back or turned in depth
// (InsideChannel.tiltX, tiltY): drawn in perspective about its middle, its
// far edge smaller -- a chart laid back that rises to face the viewer (the
// crypto video's 3D tilt, the owner 2026-12-10).

/// _square is a white square 100 across in a 200 page, held at [inside]
/// (a clip's inside settings) the whole of its 2 s.
ShapeElement _square(Map<String, dynamic> inside) => ShapeElement(
    ElementBase(
        id: "s",
        x: 50,
        y: 50,
        width: 100,
        height: 100,
        motion: ElementMotion.none
            .withClip(MotionClip.ofKind("t", MotionKind.action, length: 2)
                .copyWith(inside: inside))
            .withPlacement(const ClipPlacement(id: "p", clip: "t", length: 2))),
    fill: const Color(0xFFFFFFFF));

/// _ink is how many pixels of each row, and of each column, are inked.
Future<(List<int>, List<int>)> _ink(ShapeElement e) async {
  var rec = ui.PictureRecorder();
  paintElement(ui.Canvas(rec), e, 24,
      frameRate: 24,
      document: CanvasDocument(frames: 96, frameRate: 24, elements: [e]));
  var img = await rec.endRecording().toImage(200, 200);
  var b = (await img.toByteData())!;
  img.dispose();
  bool on(int x, int y) => b.getUint8((y * 200 + x) * 4 + 3) > 128;
  var rows = [
    for (var y = 0; y < 200; y++)
      [
        for (var x = 0; x < 200; x++)
          if (on(x, y)) x
      ].length
  ];
  var cols = [
    for (var x = 0; x < 200; x++)
      [
        for (var y = 0; y < 200; y++)
          if (on(x, y)) y
      ].length
  ];
  return (rows, cols);
}

int _first(List<int> v) => v.indexWhere((n) => n > 0);
int _last(List<int> v) => v.lastIndexWhere((n) => n > 0);

void main() {
  test("untilted, it is drawn as it is", () async {
    var (rows, _) = await _ink(_square(const {}));
    expect(_first(rows), 50);
    expect(rows[60], 100);
  });

  test("leant back, its top is narrower than its bottom", () async {
    var (rows, _) = await _ink(_square(const {
      "tiltX": [40, 40]
    }));
    var top = rows[_first(rows) + 2], bottom = rows[_last(rows) - 2];
    expect(top, lessThan(bottom - 8), reason: "the far edge smaller");
    expect(_last(rows) - _first(rows), lessThan(95),
        reason: "foreshortened: less tall");
  });

  test("turned, its right side is shorter than its left", () async {
    var (_, cols) = await _ink(_square(const {
      "tiltY": [40, 40]
    }));
    var left = cols[_first(cols) + 2], right = cols[_last(cols) - 2];
    expect(right, lessThan(left - 8));
  });
}
