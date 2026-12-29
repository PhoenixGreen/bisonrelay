import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_layers.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controller/image_tools.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';

import 'support/element_samples.dart';
import 'support/panel_keys_keep.dart';

// canvas_picture_panel_keys_test.dart is what the full picture's settings
// show (element_samples.dart's fullPicture) with each of its layers picked
// and with each of its tools in hand, kept and compared in the PANEL_KEYS
// folder as canvas_panel_keys_test.dart keeps every other kind's: a file of
// its own so neither runs long.
//
// The states are only registered when keeping: in an ordinary run each
// would only build a state the picture's sweeps
// (support/image_sections_sweep.dart) put up in every run, checking it
// throws nothing and pressing each of its controls.

const _doc = CanvasDocument(frames: 96, frameRate: 24);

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

void main() {
  // Each state from a panel as a new run has it, so that what the one
  // before opened does not show in the next, whichever runs alone.
  setUp(() {
    forgetPanelsForTest();
    forgetSectionsForTest();
    CanvasSection.openAll = true;
  });
  tearDownAll(() => CanvasSection.openAll = false);

  test("every state has a name of its own", () {
    var names = [for (var s in _pictureStates()) s.name];
    expect(names.toSet().length, names.length);
  });
  if ((Platform.environment["PANEL_KEYS"] ?? "").isEmpty) return;
  for (var state in _pictureStates()) {
    testWidgets("${state.name}: what its settings show",
        semanticsEnabled: false, (tester) async {
      var e = fullPicture(_doc);
      await keepPanelKeys(tester, state.name, _doc.addElement(e), e.id,
          then: state.then);
    });
  }
}
