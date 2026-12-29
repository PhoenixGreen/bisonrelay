import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/backdrop.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/background_element.dart';
import 'package:bruig/plugin_system/canvas/model/stage_set.dart';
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
// filledSamples); a new 3D stage, the filled scenery with each of its
// layers picked, and a shape standing on the filled stage: a file of its
// own so neither runs long.
//
// Only the filled background's layers, scenery as first picked and the
// shape on the stage are registered in an ordinary run: each of the others
// is a state a background sweep (support/background_panel_sweep.dart) puts
// up in every run, building it, checking it throws nothing and pressing
// each of its controls, so here it would only be built again.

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

  if ((Platform.environment["PANEL_KEYS"] ?? "").isNotEmpty) _swept();

  // The filled background as a whole, its mask and corners as well as its
  // pattern: the sweep puts up its pattern alone.
  var full = fullBackground(_doc);
  for (var layer = 1; layer <= full.spec.layers.length; layer++) {
    var name = "Background, every part used, layer $layer picked";
    testWidgets("$name: what its settings show", semanticsEnabled: false,
        (tester) async {
      await keepPanelKeys(tester, name, _doc.addElement(full), full.id,
          pressed: (tester) => _pick(tester, "layerRow-$layer"));
    });
  }

  // Scenery as first picked, over the whole page, under the name its kept
  // panel keys are filed by.
  testWidgets("Parallax: what its settings show", semanticsEnabled: false,
      (tester) async {
    var e = BackgroundElement(ElementBase(
            id: newElementId(),
            name: "Parallax",
            width: _doc.size.rect.width,
            height: _doc.size.rect.height))
        .withBackdrop(BackdropKind.parallax);
    await keepPanelKeys(tester, "Parallax", _doc.addElement(e), e.id);
  });
  // Standing on a stage, an element's panel offers the stage's spot.
  testWidgets("Shape, standing on a 3D stage: what its settings show",
      semanticsEnabled: false, (tester) async {
    var stage = fullStage(_doc);
    var shape = fullSpot(_doc, stage);
    await keepPanelKeys(tester, "Shape, standing on a 3D stage, beside it",
        _doc.addElement(stage).addElement(shape), shape.id);
  });
}

/// _swept are the states the background sweeps put up as well.
void _swept() {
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

  // A stage as first picked, and the filled scenery with each layer
  // picked (the filled stage and scenery as they open are among
  // filledSamples, in canvas_panel_keys_test.dart).
  testWidgets("Background, a new 3D stage: what its settings show",
      semanticsEnabled: false, (tester) async {
    var e = BackgroundElement(
        const ElementBase(id: "bg", x: 40, y: 40, width: 600, height: 340),
        backdrop: BackdropKind.stage,
        stage: const StageSet());
    await keepPanelKeys(
        tester, "Background, a new 3D stage", _doc.addElement(e), e.id);
  });
  var scenery = fullScenery(_doc);
  for (var i = 0; i < scenery.parallax!.layers.length - 1; i++) {
    var name = "Background, scenery with every layer, layer ${i + 1} picked";
    testWidgets("$name: what its settings show", semanticsEnabled: false,
        (tester) async {
      await keepPanelKeys(tester, name, _doc.addElement(scenery), scenery.id,
          pressed: (tester) => _pick(tester, "parallaxLayer-$i"));
    });
  }
}

/// _pick taps the row keyed [key] to pick what it lists.
void _pick(WidgetTester tester, String key) => tester
    .widget<InkWell>(find
        .descendant(
            of: find.byKey(ValueKey(key), skipOffstage: false),
            matching: find.byType(InkWell, skipOffstage: false))
        .first)
    .onTap!();
