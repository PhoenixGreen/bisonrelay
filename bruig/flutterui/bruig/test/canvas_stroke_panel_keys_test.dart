import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/components/paint_spec.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/line_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/path_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/stroke.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_element.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_spec.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/element_factory.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';

import 'support/panel_keys_keep.dart';

// canvas_stroke_panel_keys_test.dart is what a shape's, a line's and a
// path's settings show beyond the samples (_strokeStates), kept and
// compared in the PANEL_KEYS folder as canvas_panel_keys_test.dart keeps
// every kind's: a file of its own so neither runs long.

/// _State is one element on the canvas it is on, selected.
typedef _State = ({String name, CanvasDocument document, String id});

const _doc = CanvasDocument(frames: 96, frameRate: 24);

/// _strokeStates are what a shape's, a line's and a path's panels can show
/// beyond the samples: a bubble of each body, a picture and a pattern
/// inside a shape, words on a plain one, a circle with and without the
/// person's hold, a turned line and a line whose bow
/// is keyed, a path with its follower on the canvas, a guide and a closed
/// one with no ends, and each of the three in a canvas laid out for two
/// page shapes.
List<_State> _strokeStates() {
  var shape = newElement(ElementKind.shape, _doc) as ShapeElement;
  var line = newElement(ElementKind.line, _doc) as LineElement;
  var path = newElement(ElementKind.path, _doc) as PathElement;
  var follower = newElement(ElementKind.text, _doc) as TextElement;
  _State alone(String name, CanvasElement e) =>
      (name: name, document: _doc.addElement(e), id: e.id);
  return [
    for (var (body, tail) in const [
      (BubbleBody.rounded, BubbleTail.pointer),
      (BubbleBody.oval, BubbleTail.thought),
      (BubbleBody.burst, BubbleTail.none),
    ])
      alone(
          "Shape, a ${body.name} bubble with a ${tail.name} tail",
          shape.copyWith(
              shape: ShapeKind.speechBubble,
              bubble: SpeechBubbleSpec(body: body, tail: tail))),
    alone("Shape, with words", shape.copyWith(text: "Words on it")),
    // Held square by its kind, and that with the person's hold saved too,
    // which scales its inside on a resize.
    alone("Shape, a circle", shape.withKind(ShapeKind.circle)),
    alone(
        "Shape, a circle the person holds",
        shape.withKind(ShapeKind.circle).withBase(lockAspect: true)
            as ShapeElement),
    alone(
        "Shape, painted with a picture",
        shape.copyWith(
            painted: const TextFill(
                kind: TextFillKind.image, assetId: "a-picture", tile: true))),
    alone(
        "Shape, painted with a pattern",
        shape.copyWith(
            painted: const TextFill(
                kind: TextFillKind.pattern,
                pattern: ProceduralSpec(style: ProceduralStyle.lineGrid)))),
    alone("Line, turned", line.withBase(rotation: 30) as LineElement),
    alone(
        "Line, with ends, a dash and a fade",
        line.copyWith(
            startEnd: LineEnd.circle,
            endEnd: LineEnd.arrow,
            endSize: 2,
            dash: 12,
            fade: const GradientSpec(to: Color(0xFF3D7EFF)))),
    alone(
        "Line, bowed with its bow keyed",
        line.copyWith(curvature: 0.2).withBase(
                track: ElementTrack(const [
              Keyframe(frame: 0, values: {KeyframeChannel.bow: 0.4}),
              Keyframe(frame: 40, values: {KeyframeChannel.bow: -0.3}),
            ])) as LineElement),
    (
      name: "Path, with its follower on the canvas",
      document: _doc.addElement(follower.withBase(name: "Runner")).addElement(
          path.copyWith(follow: PathFollow(elementId: follower.id))),
      id: path.id,
    ),
    alone("Path, a guide", path.copyWith(guide: true)),
    alone("Path, closed", path.copyWith(closed: true)),
    // What each does on the page shape shown, in a canvas laid out for two.
    for (var e in <CanvasElement>[shape, line, path])
      (
        name: "${e.kind.label}, on two page shapes",
        document:
            const CanvasDocument(targets: ["feedAd", "wide"]).addElement(e),
        id: e.id,
      ),
  ];
}

void main() {
  // Each state from a panel as a new run has it, so that what the one
  // before opened does not show in the next, whichever runs alone.
  setUp(() {
    forgetPanelsForTest();
    forgetSectionsForTest();
    CanvasSection.openAll = true;
  });
  tearDownAll(() => CanvasSection.openAll = false);

  for (var state in _strokeStates()) {
    testWidgets("${state.name}: what its settings show",
        semanticsEnabled: false, (tester) async {
      await keepPanelKeys(tester, state.name, state.document, state.id);
    });
  }
}
