import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_geometry.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_scene.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_element.dart';
import 'package:bruig/plugin_system/canvas/model/morph_pairs.dart';
import 'package:bruig/plugin_system/canvas/render/scene_sequence.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_morph_test.dart is a Morph between two scenes
// (SceneTransitionKind.morph): what is in both -- a Cast member's copies,
// or the same name on the same kind -- glides from where it was to where
// it is next, sized and turned between, while the rest cross fades. Item 11
// of the owner's video report, 2026-12-09: "morph across a cut".

ShapeElement _box(String id, double x,
        {String cast = "", String name = "", double size = 40}) =>
    ShapeElement(
        ElementBase(
            id: id,
            x: x,
            y: 40,
            width: size,
            height: size,
            cast: cast,
            name: name),
        fill: const Color(0xFFFF0000));

void main() {
  group("what is carried across", () {
    test("a Cast member's copies, then the same name on the same kind", () {
      var pairs = morphPairs([
        _box("a1", 0, cast: "coin"),
        _box("a2", 0, name: "Title"),
        _box("a3", 0),
      ], [
        _box("b3", 0),
        _box("b2", 0, name: "Title"),
        _box("b1", 0, cast: "coin"),
      ]);
      expect(pairs, [("a1", "b1"), ("a2", "b2")]);
    });

    test("not an unnamed one, nor a name on another kind, nor twice", () {
      expect(morphPairs([_box("a", 0)], [_box("b", 0)]), isEmpty,
          reason: "both called by their kind alone");
      expect(
          morphPairs([
            _box("a", 0, name: "Title")
          ], [
            const TextElement(ElementBase(id: "t", name: "Title"), text: "x")
          ]),
          isEmpty);
      expect(
          morphPairs([_box("a1", 0, cast: "c"), _box("a2", 0, cast: "c")],
              [_box("b", 0, cast: "c")]),
          [("a1", "b")]);
    });
  });

  group("drawn", () {
    CanvasDocument two(SceneTransitionKind kind) => CanvasDocument(
          size: const CanvasSize(width: 200, ratio: CanvasRatio.wide),
          background: const CanvasBackground(),
        ).withScenes([
          CanvasScene(
              id: "a",
              frames: 10,
              transition: SceneTransition(kind: kind, frames: 10, overlap: 0),
              elements: [_box("s1", 10, cast: "c")]),
          CanvasScene(
              id: "b", frames: 10, elements: [_box("s2", 150, cast: "c")]),
        ]);

    /// redXs are the columns where the frame [at] is plainly red.
    Future<List<int>> redXs(CanvasDocument d, int at) async {
      var rec = ui.PictureRecorder();
      var canvas = ui.Canvas(rec);
      canvas.drawRect(const Rect.fromLTWH(0, 0, 200, 112),
          Paint()..color = const Color(0xFF000000));
      paintSequenceFrame(canvas, d, at);
      var image = await rec.endRecording().toImage(200, 112);
      var bytes = (await image.toByteData())!;
      image.dispose();
      return [
        for (var x = 0; x < 200; x++)
          if (bytes.getUint8((60 * 200 + x) * 4) > 200 &&
              bytes.getUint8((60 * 200 + x) * 4 + 2) < 60)
            x
      ];
    }

    test("the same box glides between its places, whole", () async {
      var d = two(SceneTransitionKind.morph);
      // Half way through the transition, the frames after the first scene.
      var at = 10;
      while (placeInSequence(d, at).through < 0.5) {
        at++;
      }
      var place = placeInSequence(d, at);
      var t = d.transitionAfter(0).ease.apply(place.through);
      var red = await redXs(d, at);
      expect(red, isNotEmpty);
      var centre = (red.first + red.last + 1) / 2;
      expect(centre, closeTo(30 + (170 - 30) * t, 3),
          reason: "between x 30 and x 170");
      expect(red.length, closeTo(40, 3), reason: "one box, not two");
    });

    test("a cross fade shows it at both ends instead", () async {
      var d = two(SceneTransitionKind.fade);
      var at = 10;
      while (placeInSequence(d, at).through < 0.5) {
        at++;
      }
      var red = await redXs(d, at);
      // Half seen at each place: neither plainly red in the middle.
      expect(red.where((x) => x > 60 && x < 140), isEmpty);
    });
  });
}
