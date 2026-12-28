import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/audio_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_animation.dart';
import 'package:bruig/plugin_system/canvas/model/instrument.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_library.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_storage.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/element_factory.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';

import 'canvas_app.dart';
import 'element_samples.dart';

// panel_sweep.dart is what the panel sweeps share
// (canvas_panel_sweep_test.dart, every element's settings;
// canvas_panel_sweep_chain_test.dart, the Chains, the rest of the Design
// sidebar and a picture's layers): the elements swept, and how one is put
// up with its panel.

/// setUpPanelSweep gives each test a library of its own on the disk, and
/// opens every section.
void setUpPanelSweep() {
  late Directory root;
  setUp(() {
    root = Directory.systemTemp.createTempSync("panel_sweep");
    CanvasStorage.rootOverride = root.path;
    CanvasLibrary.resetForTest();
  });
  tearDown(() {
    CanvasStorage.rootOverride = null;
    root.deleteSync(recursive: true);
  });
  setUpAll(() => CanvasSection.openAll = true);
  tearDownAll(() => CanvasSection.openAll = false);
}

const _doc = CanvasDocument(frames: 96, frameRate: 24);

/// sweptKinds is one of every kind as it is first added.
List<(String, CanvasElement)> sweptKinds() => [
      for (var kind in ElementKind.values)
        // A 3D character's panel waits on its 3D scene, which a test cannot
        // build.
        if (kind != ElementKind.character3d)
          (kind.label, newElement(kind, _doc)),
    ];

/// sweptElements is one of every kind as it is first added, an instrument,
/// each synth module and infographic chart, and the samples as used.
List<(String, CanvasElement)> sweptElements() => [
      ...sweptKinds(),
      (
        "Instrument",
        const AudioElement(ElementBase(id: "inst", width: 240, height: 80),
            instrument: InstrumentPart())
      ),
      // Each synth module's own panel: its knobs and choices differ by kind.
      for (var (name, e) in elementSamples())
        if (name.startsWith("Synth module: ")) (name, e),
      // As used, not as added: a dozen long-named players, columns, series
      // and files, where a row per item is what overruns.
      ...filledSamples(),
      // Each infographic chart, whose settings have controls of their own:
      // a pictogram's icons, a gauge's middle, a hint.
      for (var t
          in ChartType.values.where((t) => t.family == ChartFamily.infographic))
        (
          "Chart: ${t.label}",
          (newElement(ElementKind.chart, _doc) as ChartElement)
              .copyWith(type: t)
        ),
    ];

/// chainSwept is whether the Chain of the element swept as [name] is
/// swept: the Chain shows an element's motion, its sound and its parts, not
/// its settings, so it is swept for each kind as first added, for the
/// instrument, and for each sample with every part used.
bool chainSwept(String name) =>
    name == "Instrument" ||
    name.contains("every part used") ||
    sweptKinds().any((k) => k.$1 == name);

/// pumpSwept puts [e] up selected, with an arrival and a leaving where it
/// can have them, in [body] on a screen of [size]: with [layer], that layer
/// of a picture picked; without [actions], the picture's Actions shut
/// before they are painted, since each of their tiles draws the whole
/// picture.
Future<CanvasController> pumpSwept(WidgetTester tester, CanvasElement e,
    Widget Function(CanvasController) body,
    {required Size size, String? layer, bool actions = true}) async {
  SharedPreferences.setMockInitialValues({});
  setTestScreen(tester, size);
  var c = CanvasController(_doc.addElement(e));
  addTearDown(c.dispose);
  c.selectOnly(e.id);
  if (CanvasController.animates(e)) {
    c.applyElementAnimation(e, ElementAnimationPreset.fadeUp);
    c.applyElementExit(
        c.document.elementById(e.id)!, ElementAnimationPreset.fadeUp);
  }
  if (layer != null) c.editImage(e.id, layer: layer);
  if (actions) {
    await tester.pumpWidget(canvasApp(body(c)));
    return c;
  }
  // Laid out but not yet painted, the picture's Actions shut.
  await tester.pumpWidget(canvasApp(body(c)), phase: EnginePhase.layout);
  tester
      .widget<InkWell>(find.byKey(const ValueKey("section-image.actions")))
      .onTap!();
  await tester.pump();
  expect(find.byKey(const ValueKey("sectionBody-image.actions")), findsNothing);
  return c;
}
