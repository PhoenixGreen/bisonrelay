import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_geometry.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_guides.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/layout_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/image_silhouette.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/render/text_flow.dart';
import 'package:bruig/plugin_system/canvas/render/text_wrap.dart';

// canvas_wrap_on_page_test.dart is words wrapped beside something drawn away
// from where it rests: turned as it rests, turned by its keys about a
// corner, moved by a clip, or docked in a layout its keys turn. Whatever its
// kind (a shape, a picture, a table, a chart, a text box, a drawing), the
// words go round it where it is drawn: no line of them is set over a pixel
// of its ink, read from the page as the painter draws it. Upright and at
// rest, each sets its lines as it always has.

const _page = 300;
const _orange = Color(0xFFFFA726);

/// _midway is the frame each is drawn on: half-way through its keys and its
/// clip.
const _midway = 12;

final _words = List.filled(60, "word wrap round").join(" ");

/// _text is the words, over the whole page, wrapped round what is in their
/// way.
final _text = TextElement(
  const ElementBase(id: "t", x: 0, y: 0, width: 300, height: 300),
  text: _words,
  box: const BoxSpec(padding: 0),
  textSpec: const TextSpec(
      fontSize: 10, align: TextAlignSpec.left, color: Color(0xFF000000)),
  wrap: const TextWrap(on: true, gap: 4),
);

const _base = ElementBase(id: "e", x: 110, y: 110, width: 80, height: 60);

/// _keyed is [base] with a key at rest on frame 0 and [to] on frame 24.
ElementBase _keyed(ElementBase base, Keyframe to) => base.copyWith(
    track: ElementTrack([const Keyframe(frame: 0), to.copyWith(frame: 24)]));

/// _clip carries an element [x] across and [y] down in two seconds.
ElementMotion _clip(double x, double y) => ElementMotion(clips: [
      MotionClip(id: "go", kind: MotionKind.action, length: 2, keys: {
        MotionProp.x: [
          const MotionKey(0, MotionNumber(0)),
          MotionKey(2, MotionNumber(x))
        ],
        MotionProp.y: [
          const MotionKey(0, MotionNumber(0)),
          MotionKey(2, MotionNumber(y))
        ],
      }),
    ], placed: const [
      ClipPlacement(id: "p", clip: "go", length: 2)
    ]);

/// _layout is what an element is docked in, turned by its keys about its
/// corner, its cells drawn with nothing.
final _layout = LayoutElement(
    _keyed(
        const ElementBase(
            id: "L",
            x: 90,
            y: 90,
            width: 140,
            height: 100,
            anchorX: 0,
            anchorY: 0),
        const Keyframe(frame: 0, rotate: 40)),
    cellStyle: const BoxSpec());

/// _Motion is one way the obstacle is laid out on [_midway]: its name, what
/// it does to its base, and whether it is docked in [_layout].
typedef _Motion = (String, ElementBase Function(ElementBase), bool);

final List<_Motion> _motions = [
  ("upright at rest", (b) => b, false),
  ("turned as it rests", (b) => b.copyWith(rotation: 30), false),
  (
    "turned by its keys about its corner",
    (b) => _keyed(b.copyWith(anchorX: 0, anchorY: 0),
        const Keyframe(frame: 0, rotate: 60)),
    false
  ),
  ("moved by a clip", (b) => b.copyWith(motion: _clip(60, 40)), false),
  ("docked in a layout its keys turn", (b) => b.copyWith(dock: "L:c1"), true),
];

final List<(String, CanvasElement Function(ElementBase))> _kinds = [
  ("a shape", (b) => ShapeElement(b, fill: _orange)),
  (
    "a picture",
    (b) => ImageElement(b, assetId: "solid", fit: ImageFit.stretch)
  ),
  (
    "a table",
    (b) => TableElement(b, rows: const [
          ["Team", "Won"],
          ["Hull", "3"],
          ["Leeds", "2"],
        ])
  ),
  (
    "a chart",
    (b) => ChartElement(b,
        data: ChartData.parse("Cat\tOne\n2019\t10\n2020\t20\n2021\t15"))
  ),
  (
    "a text box",
    (b) => TextElement(b,
        text: "Box",
        textSpec: const TextSpec(fontSize: 12, color: Color(0xFF000000)),
        box: const BoxSpec(fill: _orange))
  ),
  (
    "a drawing",
    (b) => VectorElement(b,
            viewBox: const Rect.fromLTWH(0, 0, 80, 60),
            shapes: const [
              VectorShape(paths: [
                VectorPath([
                  VectorNode(0, 0),
                  VectorNode(80, 0),
                  VectorNode(80, 60),
                  VectorNode(0, 60),
                ], closed: true)
              ], fill: _orange),
            ])
  ),
];

/// _Pictures hands the painter one picture, whatever is asked for.
class _Pictures implements CanvasImageSource {
  final ui.Image image;
  _Pictures(this.image);

  @override
  bool get loading => false;

  @override
  ui.Image? resolve(String assetId, BackgroundRemoval removal) =>
      assetId.isEmpty ? null : image;

  @override
  CanvasVector? resolveVector(String assetId) => null;

  @override
  ImageSilhouette? resolveOutline(String assetId, BackgroundRemoval removal) =>
      null;
}

Future<ui.Image> _solidPicture() {
  var recorder = ui.PictureRecorder();
  ui.Canvas(recorder)
      .drawRect(const Rect.fromLTWH(0, 0, 16, 16), Paint()..color = _orange);
  return recorder.endRecording().toImage(16, 16);
}

CanvasDocument _pageOf(List<CanvasElement> elements) => CanvasDocument(
    size: const CanvasSize(width: _page, ratio: CanvasRatio.square),
    elements: elements,
    frames: 48,
    frameRate: 12,
    guides: const CanvasGuides(snap: false));

/// _inked is every pixel of [doc] drawn on [_midway] that is not the page.
Future<List<Offset>> _inked(
    CanvasDocument doc, CanvasImageSource images) async {
  var recorder = ui.PictureRecorder();
  paintCanvasDocument(ui.Canvas(recorder), doc, frame: _midway, images: images);
  var image = await recorder.endRecording().toImage(_page, _page);
  var data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  image.dispose();
  var rgba = data!.buffer.asUint8List();
  bool at(int i) {
    var d = 0;
    for (var c = 0; c < 3; c++) {
      d += (rgba[i * 4 + c] - rgba[c]).abs();
    }
    return d > 60;
  }

  return [
    for (var i = 0; i < _page * _page; i++)
      if (at(i)) Offset(i % _page + 0.5, i ~/ _page + 0.5),
  ];
}

/// _lines is how the painter sets [_text]'s words on [_midway] of [doc].
List<WrappedLine> _lines(CanvasDocument doc, CanvasImageSource images) {
  var text = doc.elementById("t") as TextElement;
  var inner = text.bounds;
  var flow =
      flowFor(text, doc, inner, text.textSpec, frame: _midway, images: images);
  return layoutWrapped(flow.text, text.textSpec, inner, flow.blocked, text.wrap,
      parts: const []).lines;
}

/// _hash is a hash of [s] that is the same on every run.
int _hash(String s) {
  var h = 0x811c9dc5;
  for (var c in s.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  return h;
}

String _digest(List<WrappedLine> lines) => [
      for (var l in lines)
        "${l.from}-${l.to} ${l.box.left.toStringAsFixed(2)},"
            "${l.box.top.toStringAsFixed(2)},"
            "${l.box.width.toStringAsFixed(2)}"
    ].join(";");

/// _restLines is each kind's lines upright at rest, as they were set before
/// anything else was gone round as drawn: the hash of their digest.
const Map<String, int> _restLines = {
  "a shape": 458562114,
  "a picture": 458562114,
  "a table": 458562114,
  "a chart": 458562114,
  "a text box": 458562114,
  "a drawing": 458562114,
};

void main() {
  late ui.Image picture;
  late _Pictures images;
  setUpAll(() async {
    picture = await _solidPicture();
    images = _Pictures(picture);
  });
  tearDownAll(() => picture.dispose());

  for (var (motion, moved, docked) in _motions) {
    for (var (kind, make) in _kinds) {
      var e = make(moved(_base));
      var obstacle = _pageOf([if (docked) _layout, e]);
      var doc = _pageOf([if (docked) _layout, e, _text]);

      test("beside $kind $motion, no line is set over its ink", () async {
        var ink = await _inked(obstacle, images);
        expect(ink, isNotEmpty, reason: "it is drawn");
        var lines = _lines(doc, images);
        expect(lines, isNotEmpty, reason: "the words are set");
        var top = ink.map((p) => p.dy).reduce((a, b) => a < b ? a : b);
        var bottom = ink.map((p) => p.dy).reduce((a, b) => a > b ? a : b);
        expect(
            lines.any((l) => l.box.bottom > top && l.box.top < bottom), isTrue,
            reason: "some words are set beside it");
        var over = <String>[];
        for (var l in lines) {
          var box = l.box.deflate(0.5);
          var on = ink.where(box.contains).length;
          if (on > 0) over.add("${l.box} over $on pixels");
        }
        expect(over, isEmpty,
            reason: "${over.length} lines over its ink: ${over.take(3)}");
      });

      if (motion == "upright at rest") {
        test("beside $kind upright at rest, the lines are set as always", () {
          var digest = _digest(_lines(doc, images));
          expect(_hash(digest), _restLines[kind]);
        });
      }
    }
  }
}
