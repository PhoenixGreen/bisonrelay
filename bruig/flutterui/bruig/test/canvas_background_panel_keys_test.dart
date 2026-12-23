import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/background_element.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_spec.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';

import 'support/background_panel_sweep.dart';
import 'support/element_samples.dart';
import 'support/panel_keys_keep.dart';

// canvas_background_panel_keys_test.dart is what a Background element's
// settings show in each style, opened as its sweep opens it (movement,
// effects and light on: backgroundPanelSpec,
// support/background_panel_sweep.dart), and the filled background
// (element_samples' fullBackground) with each of its layers picked, kept and
// compared in the PANEL_KEYS folder as canvas_panel_keys_test.dart keeps
// every other kind's (and the filled background as it opens, being one of
// filledSamples): a file of its own so neither runs long.

const _doc = CanvasDocument(frames: 96, frameRate: 24);

void main() {
  // Each state from a panel as a new run has it, so that what the one
  // before opened does not show in the next, whichever runs alone.
  setUp(() {
    forgetPanelsForTest();
    forgetSectionsForTest();
    CanvasSection.openAll = true;
  });
  tearDownAll(() => CanvasSection.openAll = false);

  for (var style in ProceduralStyle.values) {
    var name = "Background, ${style.label}";
    testWidgets("$name: what its settings show", semanticsEnabled: false,
        (tester) async {
      var e = BackgroundElement(
          const ElementBase(id: "bg", x: 40, y: 40, width: 600, height: 340),
          spec: backgroundPanelSpec(style));
      await keepPanelKeys(tester, name, _doc.addElement(e), e.id);
    });
  }

  var full = fullBackground(_doc);
  for (var layer = 1; layer <= full.spec.layers.length; layer++) {
    var name = "Background, every part used, layer $layer picked";
    testWidgets("$name: what its settings show", semanticsEnabled: false,
        (tester) async {
      await keepPanelKeys(tester, name, _doc.addElement(full), full.id,
          pressed: (tester) => tester
              .widget<InkWell>(find
                  .descendant(
                      of: find.byKey(ValueKey("layerRow-$layer"),
                          skipOffstage: false),
                      matching: find.byType(InkWell, skipOffstage: false))
                  .first)
              .onTap!());
    });
  }
}
