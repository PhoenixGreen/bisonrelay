import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bruig/components/paint_spec.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_pages.dart';
import 'package:bruig/plugin_system/canvas/model/elements/camera_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/counter_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_layers.dart';
import 'package:bruig/plugin_system/canvas/model/elements/line_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/metronome_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/stroke.dart';
import 'package:bruig/plugin_system/canvas/model/elements/path_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_element.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_spec.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/controller/image_tools.dart';
import 'package:bruig/plugin_system/canvas/ui/element_factory.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';

import 'support/canvas_app.dart';
import 'support/canvas_panel_helpers.dart';
import 'support/canvas_sidebar_host.dart';
import 'support/element_samples.dart';
import 'support/kept_lists.dart';

// canvas_panel_keys_test.dart is what every kind's settings show, in the real
// sidebar at the width it opens at, with every section, card and "more"
// group open: every key in order and every piece of text in order, for each
// kind as first added and as filled (element_samples.dart), for a counter
// in a document of pages (where it can be the page number), for the few
// places that the place-and-size group shows something of its own (a
// Camera's depth, several page shapes, words on a line), for a panel with
// two boxes, and for what a shape's, a line's and a path's panels show
// beyond the samples (_strokeStates), and the full picture's panel with each
// of its layers picked and with each of its tools in hand (_pictureStates).
//
// It is how a change to how panels are built is shown to change nothing a
// person sees. Set PANEL_KEYS to a folder and run this file on the code as
// it is: each state's lists are written there. Make the change and run it
// again: a state whose lists differ fails, showing both where they part.
// Without PANEL_KEYS each state is still mounted and nothing is kept.
// A text's own states are canvas_text_panel_keys_test.dart's.

const _screen = Size(300, 9000);

/// _State is one element on the canvas it is on, selected.
typedef _State = ({String name, CanvasDocument document, String id});

const _doc = CanvasDocument(frames: 96, frameRate: 24);

List<_State> _states() {
  _State alone(String name, CanvasElement e) =>
      (name: name, document: _doc.addElement(e), id: e.id);
  var counter = newElement(ElementKind.counter, _doc) as CounterElement;
  var text = newElement(ElementKind.text, _doc) as TextElement;
  const line = LineElement(
      ElementBase(id: "line", x: 100, y: 400, width: 600, height: 10));
  const camera = CameraElement(ElementBase(id: "camera"));
  return [
    for (var (name, e) in [...elementSamples(), ...filledSamples()])
      // A 3D character's panel waits on its 3D scene, which a test cannot
      // build.
      if (e.kind != ElementKind.character3d) alone(name, e),
    (
      name: "Counter, in a document of pages",
      document:
          const CanvasDocument(kind: CanvasKind.pages).addElement(counter),
      id: counter.id,
    ),
    (
      name: "Counter, the page number",
      document: const CanvasDocument(kind: CanvasKind.pages)
          .addElement(counter.copyWith(source: CounterSource.page)),
      id: counter.id,
    ),
    // Two boxes in one panel: its own and its buttons', which only a run
    // offers.
    alone("Counter, with buttons",
        counter.copyWith(keyed: false, buttons: CounterButton.values)),
    (
      name: "Text, with a Camera, on two page shapes",
      document: const CanvasDocument(targets: ["feedAd", "wide"])
          .addElement(camera)
          .addElement(text),
      id: text.id,
    ),
    (
      name: "Text, its own on this page shape",
      document: const CanvasDocument(targets: ["feedAd", "wide"])
          .addElement(text.withBase(ownDesign: true)),
      id: text.id,
    ),
    (
      name: "Text, on a line",
      document: _doc.addElement(line).addElement(
          text.copyWith(curve: const TextOnCurve(elementId: "line"))),
      id: text.id,
    ),
    ..._strokeStates(),
    ..._lensStates(),
  ];
}

/// _lensStates are what a Camera's and a metronome's panels show beyond the
/// samples: a Camera on the page aimed at a chart, its focus, blur, vignette
/// and how far it turns to its aim keyed (the sample stands on a 3D stage,
/// where none of that is shown), a Camera shown after the one that frames
/// its scene, and a metronome holding a number of beats its first dropdown
/// did not offer.
List<_State> _lensStates() {
  var chart = (newElement(ElementKind.chart, _doc) as ChartElement)
      .withBase(name: "League") as ChartElement;
  var camera = (newElement(ElementKind.camera, _doc) as CameraElement)
      .copyWith(aim: chart.id, aimAt: "leader", aimFill: 0.7)
      .withBase(
          track: ElementTrack(const [
        Keyframe(frame: 0, values: {
          KeyframeChannel.focus: 0.2,
          KeyframeChannel.blur: 8,
          KeyframeChannel.vignette: 0.3,
          KeyframeChannel.aimMix: 0,
        }),
        Keyframe(frame: 48, values: {
          KeyframeChannel.focus: -0.3,
          KeyframeChannel.blur: 20,
          KeyframeChannel.vignette: 0.6,
          KeyframeChannel.aimMix: 1,
        }),
      ]));
  var metronome = newElement(ElementKind.metronome, _doc) as MetronomeElement;
  var wide = newElement(ElementKind.camera, _doc).withBase(name: "Wide");
  var close = newElement(ElementKind.camera, _doc).withBase(name: "Close");
  return [
    (
      name: "Camera, aimed at a chart with its lens keyed, on the page",
      document: _doc.addElement(chart).addElement(camera),
      id: camera.id,
    ),
    (
      name: "Camera, shown after the one that frames the scene",
      document: _doc.addElement(wide).addElement(close),
      id: close.id,
    ),
    (
      name: "Metronome, five beats to a bar",
      document: _doc.addElement(metronome.copyWith(beats: 5)),
      id: metronome.id,
    ),
  ];
}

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

/// _steadyIds is [keys] with the ids made fresh each run (newElementId's:
/// the element's own, a Layout's cells) said the same way every run: the
/// element's as `<id>`, the others numbered in the order they are met.
List<String> _steadyIds(List<String> keys, String id) {
  var fresh =
      RegExp(r"(?<![A-Za-z0-9])e[0-9a-z]{1,4}_[0-9a-z]{1,4}(?![0-9a-z])");
  var named = <String, String>{id: "<id>"};
  return [
    for (var k in keys)
      k.replaceAllMapped(fresh, (m) {
        var seen = m[0]!;
        return named.putIfAbsent(seen, () => "<id${named.length}>");
      }),
  ];
}

/// _Picked is the full picture (element_samples.dart) with one of its
/// layers picked and, it may be, a tool in hand.
typedef _Picked = ({
  String name,
  void Function(CanvasController c, String id) then
});

/// _pictureStates are what a picture's panel shows beyond its first layer
/// with nothing in hand: each of its layers picked, and each tool taken up,
/// which shows that tool's own section.
List<_Picked> _pictureStates() {
  _Picked layer(String name, String layer) => (
        name: "Image, every part used, its $name layer picked",
        then: (c, id) => c.editImage(id, layer: layer),
      );
  _Picked tool(String layerName, String layer, String what,
          void Function(CanvasController c, String id) take) =>
      (
        name: "Image, every part used, $what on its $layerName layer",
        then: (c, id) {
          c.editImage(id, layer: layer);
          take(c, id);
        },
      );
  return [
    for (var (name, id) in const [
      ("picture", "picture"),
      ("fill", "fill"),
      ("paint", "paint"),
      ("curves", "curves"),
      ("colour mixer", "mixer"),
      ("gradient map", "gradient-map"),
      ("colour table", "table"),
      ("texture", "texture"),
      ("hidden paint", "retouch-under"),
    ])
      layer(name, id),
    for (var t in ImageTool.values)
      if (t != ImageTool.move && t != ImageTool.paint && t != ImageTool.erase)
        tool("base", baseLayerId, "the ${t.name} tool",
            (c, id) => c.imageTool = t),
    for (var t in [ImageTool.paint, ImageTool.erase])
      tool("paint", "paint", "the ${t.name} tool", (c, id) => c.imageTool = t),
    for (var t in PositionTool.values)
      if (t != PositionTool.place)
        tool("base", baseLayerId, "the ${t.name} position tool", (c, id) {
          if (t == PositionTool.warp) {
            c.editWarp(id, baseLayerId);
          } else {
            c.positionTool = t;
          }
        }),
    for (var t in FrameTool.values)
      if (t != FrameTool.image)
        tool("base", baseLayerId, "the ${t.name} frame tool",
            (c, id) => c.frameTool = t),
  ];
}

/// _settle lets what was opened lay out, its chevrons turn and anything read
/// from disk arrive, without waiting on a panel that never stops moving.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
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

  for (var state in _states()) {
    testWidgets("${state.name}: what its settings show",
        semanticsEnabled: false, (tester) async {
      await _keep(tester, state.name, state.document, state.id);
    });
  }
  for (var state in _pictureStates()) {
    testWidgets("${state.name}: what its settings show",
        semanticsEnabled: false, (tester) async {
      var e = fullPicture(_doc);
      await _keep(tester, state.name, _doc.addElement(e), e.id,
          then: state.then);
    });
  }
}

/// _keep keeps or compares what the settings of [id] in [document] show,
/// once [then] has picked what it picks.
Future<void> _keep(
    WidgetTester tester, String name, CanvasDocument document, String id,
    {void Function(CanvasController c, String id)? then}) async {
  SharedPreferences.setMockInitialValues({});
  setTestScreen(tester, _screen);
  var c = CanvasController(document);
  addTearDown(c.dispose);
  c.selectOnly(id);
  then?.call(c, id);
  // Built and laid out at its width but not painted: what is kept is the
  // tree, and painting a picture's Actions draws the whole picture once for
  // each tile. canvas_panel_sweep_test.dart and the picture's sweeps
  // (support/image_sections_sweep.dart) paint these panels.
  await tester.pumpWidget(canvasApp(Offstage(child: designSidebar(c))));
  await _settle(tester);
  var host = find.byType(CanvasSidebarHost, skipOffstage: false);
  await openEverything(tester, host, skipOffstage: false);

  var (shown, words) = shownUnder(tester, host);
  expect(shown, isNotEmpty, reason: name);
  var keys = _steadyIds(shown, id);
  keepOrCompareLines("PANEL_KEYS", name, "keys", keys);
  keepOrCompareLines("PANEL_KEYS", name, "words", words);
}
