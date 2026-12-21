import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_pages.dart';
import 'package:bruig/plugin_system/canvas/model/elements/camera_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/counter_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/line_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/metronome_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_element.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/element_factory.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';

import 'support/element_samples.dart';
import 'support/panel_keys_keep.dart';

// canvas_panel_keys_test.dart is what every kind's settings show, in the real
// sidebar at the width it opens at, with every section, card and "more"
// group open: every key in order and every piece of text in order, for each
// kind as first added and as filled (element_samples.dart), for a counter
// in a document of pages (where it can be the page number), for the few
// places that the place-and-size group shows something of its own (a
// Camera's depth, several page shapes, words on a line), and for a panel
// with two boxes. What a shape's, a line's and a path's panels show beyond
// the samples is canvas_stroke_panel_keys_test.dart's. The full picture's
// panel with each of its layers picked and each of its tools in hand is
// canvas_picture_panel_keys_test.dart's, the full drawing's states
// canvas_vector_panel_keys_test.dart's.
//
// It is how a change to how panels are built is shown to change nothing a
// person sees. Set PANEL_KEYS to a folder and run this file on the code as
// it is: each state's lists are written there. Make the change and run it
// again: a state whose lists differ fails, showing both where they part.
// Without PANEL_KEYS each state is still mounted and nothing is kept.
// A text's own states are canvas_text_panel_keys_test.dart's.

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
      await keepPanelKeys(tester, state.name, state.document, state.id);
    });
  }
}
