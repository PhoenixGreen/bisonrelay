import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_geometry.dart';
import 'package:bruig/plugin_system/canvas/model/elements/line_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/stroke.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart';
import 'package:bruig/plugin_system/canvas/render/paint_util.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';

// canvas_stroke_trim_test.dart is a stroke trimmed by a clip: trimPath keeps
// the share of a line between its start and end trims, shifted along (round
// a closed one), and a clip's Trim settings reach a line and a drawing as
// drawn, frame by frame.

const _page = 240;
const _orange = Color(0xFFFFA726);

double _length(Path p) =>
    p.computeMetrics().fold(0.0, (sum, m) => sum + m.length);

Path _level() => Path()
  ..moveTo(0, 0)
  ..lineTo(100, 0);

/// _clip is an action two seconds long whose inside runs [inside].
ElementMotion _drawOn(Map<String, dynamic> inside) => ElementMotion(clips: [
      MotionClip.ofKind("trim", MotionKind.action, length: 2)
          .copyWith(inside: inside)
    ], placed: const [
      ClipPlacement(id: "p", clip: "trim", length: 2)
    ]);

Future<Uint8List> _draw(CanvasElement e, int frame) async {
  var doc = CanvasDocument(
      frames: 96,
      frameRate: 24,
      size: const CanvasSize(width: _page, ratio: CanvasRatio.square),
      elements: [e]);
  var recorder = ui.PictureRecorder();
  paintCanvasDocument(ui.Canvas(recorder), doc, frame: frame);
  var image = await recorder.endRecording().toImage(_page, _page);
  var data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  image.dispose();
  return data!.buffer.asUint8List();
}

/// _inkedAlong is which of the columns 40..200 on row 120 are inked.
List<int> _inkedAlong(Uint8List rgba) => [
      for (var x = 40; x < 200; x++)
        if ((rgba[(120 * _page + x) * 4] - rgba[0]).abs() +
                (rgba[(120 * _page + x) * 4 + 1] - rgba[1]).abs() >
            90)
          x
    ];

void main() {
  group("trimPath", () {
    test("untrimmed is the same path", () {
      var p = _level();
      expect(identical(trimPath(p, untrimmed), p), isTrue);
    });

    test("keeps the share between start and end, shifted along", () {
      expect(_length(trimPath(_level(), (start: 0, end: 0.5, shift: 0))),
          closeTo(50, 0.5));
      var mid = trimPath(_level(), (start: 0.25, end: 0.75, shift: 0));
      expect(_length(mid), closeTo(50, 0.5));
      expect(mid.getBounds().left, closeTo(25, 0.5));
      // An open line's shifted part stops at its end.
      var shifted = trimPath(_level(), (start: 0, end: 0.5, shift: 0.75));
      expect(shifted.getBounds().left, closeTo(75, 0.5));
      expect(_length(shifted), closeTo(25, 0.5));
    });

    test("round a closed line, it wraps past the start", () {
      var box = Path()..addRect(const Rect.fromLTWH(0, 0, 100, 100));
      var t = trimPath(box, (start: 0, end: 0.5, shift: 0.75));
      expect(_length(t), closeTo(200, 1), reason: "half of 400, unbroken");
    });

    test("nothing left draws nothing", () {
      expect(_length(trimPath(_level(), (start: 0.5, end: 0.5, shift: 0))),
          closeTo(0, 0.01));
    });
  });

  test("a clip's Trim settings run from their start to their end", () {
    var c = _drawOn({
      "trimEnd": [0, 1]
    }).clips.single;
    expect(insideAt(c, 1)["trimEnd"], closeTo(0.5, 1e-9));
    expect(trimOf(insideAt(c, 1)).end, closeTo(0.5, 1e-9));
    expect(trimOf(const {}), untrimmed);
  });

  testWidgets("a line draws on as its clip runs", (tester) async {
    var line = (LineElement(ElementBase(
                id: "l",
                motion: _drawOn({
                  "trimEnd": [0, 1]
                })))
            .withEnds(const Offset(40.5, 120.5), const Offset(200.5, 120.5)))
        .withStroke(const StrokeSpec(
            color: _orange,
            strokeWidth: 6,
            cap: LineStrokeCap.flat,
            startEnd: LineEnd.none,
            endEnd: LineEnd.none,
            endSize: 1,
            dash: 0));
    await tester.runAsync(() async {
      var none = _inkedAlong(await _draw(line, 0));
      var half = _inkedAlong(await _draw(line, 24));
      var all = _inkedAlong(await _draw(line, 60));
      expect(none, isEmpty, reason: "nothing drawn at the start");
      expect(half, isNotEmpty);
      expect(half.last, closeTo(120, 3), reason: "half way along at 1 s");
      expect(all.length, greaterThan(150), reason: "all of it after");
    });
  });

  testWidgets("a drawing's lines draw on too", (tester) async {
    var drawing = VectorElement(
        ElementBase(
            id: "v",
            x: 40,
            y: 40,
            width: 160,
            height: 160,
            motion: _drawOn({
              "trimEnd": [0, 1]
            })),
        viewBox: const Rect.fromLTWH(0, 0, 160, 160),
        shapes: const [
          VectorShape(paths: [
            VectorPath([VectorNode(0, 80.5), VectorNode(160, 80.5)])
          ], stroke: _orange, strokeWidth: 6),
        ]);
    await tester.runAsync(() async {
      var half = _inkedAlong(await _draw(drawing, 24));
      var all = _inkedAlong(await _draw(drawing, 60));
      expect(half, isNotEmpty);
      expect(half.last, closeTo(120, 4), reason: "half way along at 1 s");
      expect(all.last, greaterThan(190));
    });
  });
}
