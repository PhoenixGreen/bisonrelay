import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/motion/animation_panel.dart';

import 'support/canvas_app.dart';
import 'support/canvas_sidebar_host.dart';
import 'support/element_samples.dart';
import 'support/panel_sweep.dart';

// canvas_panel_sweep_chain_test.dart is what canvas_panel_sweep_test.dart
// does for every element's settings, done for the elements' Chains (each
// kind as first added, the instrument and each sample with every part used:
// see chainSwept), for the Design sidebar's other panels, and for a
// picture's settings with each of its layers picked: nothing overruns,
// nothing throws, narrow to wide, at both text sizes.

void main() {
  setUpPanelSweep();

  for (var (name, e) in sweptElements()) {
    if (!chainSwept(name)) continue;
    testWidgets("$name's Chain, narrow to wide, both text sizes",
        semanticsEnabled: false, (tester) async {
      await pumpSwept(
          tester, e, (c) => AnimationPanel(controller: c, height: 420),
          size: const Size(900, 600));
      await sweepSizes(tester, sizes: const [Size(900, 600), Size(1600, 600)]);
    });
  }

  // The Design sidebar's other panels, Add, Scenes, Layers and Colour, with
  // a row in the layers for every element, the first picked.
  testWidgets(
      "the Design sidebar, every element on the canvas, narrow to wide, "
      "both text sizes",
      semanticsEnabled: false, (tester) async {
    SharedPreferences.setMockInitialValues({});
    setTestScreen(tester, const Size(300, 9000));
    var doc = const CanvasDocument(frames: 96, frameRate: 24);
    for (var (i, (_, e)) in sweptElements().indexed) {
      doc = doc.addElement(e.rebase(e.base.copyWith(id: "e$i")));
    }
    var c = CanvasController(doc);
    addTearDown(c.dispose);
    c.selectOnly("e0");
    await tester.pumpWidget(canvasApp(designSidebar(c)));
    await sweepSizes(tester, sizes: const [Size(300, 9000), Size(420, 9000)]);
  });

  // A picture's panel shows each kind of layer's own sections when it is
  // picked: each layer of the full picture, picked in turn. Its Actions are
  // the whole picture's, the same whichever layer is picked, and each of
  // their tiles draws the whole picture: they are swept with the base
  // picked, in canvas_panel_sweep_test.dart, and shut here.
  var picture = fullPicture(const CanvasDocument(frames: 96, frameRate: 24));
  for (var layer in picture.stack.where((l) => !l.isBase)) {
    testWidgets(
        "Image, every part used, its ${layer.id} layer picked: its settings, "
        "narrow to wide, both text sizes",
        semanticsEnabled: false, (tester) async {
      await pumpSwept(tester, picture, (c) => settingsSidebar(c),
          size: const Size(300, 9000), layer: layer.id, actions: false);
      await sweepSizes(tester, sizes: const [Size(300, 9000), Size(420, 9000)]);
    });
  }
}
