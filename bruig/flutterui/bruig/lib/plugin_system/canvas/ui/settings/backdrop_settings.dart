import 'package:bruig/plugin_system/canvas/model/backdrop.dart';
import 'package:bruig/plugin_system/canvas/model/elements/parallax_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/stage_element.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_spec.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/procedural_settings.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/parallax_settings.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/stage_settings.dart';
import 'package:flutter/material.dart';

// backdrop_settings.dart is a background's first choice (a pattern, a 3D
// stage or parallax scenery) and the settings of whichever it is, for the
// canvas's background and a Background element alike.

/// backdropSettings is a background's sections under the choice of what it
/// draws: its pattern, its stage or its scenery, whichever [kind] is. What
/// differs between the canvas's background and a Background element is
/// passed in: how a new choice is written ([pick]: each gives a new stage or
/// scenery its own id), where each edit goes, and the canvas's own extras
/// for its pattern ([canvasFrames], [onReset]). [stage] and [scenery] are
/// asked for only when shown.
List<Widget> backdropSettings(
  BuildContext context,
  CanvasController controller, {
  required BackdropKind kind,
  required void Function(BackdropKind) pick,
  required StageElement Function() stage,
  required ParallaxElement Function() scenery,
  required ProceduralSpec spec,
  required void Function(StageElement) writeStage,
  required void Function(ParallaxElement) writeScenery,
  required void Function(ProceduralSpec) writeSpec,
  required VoidCallback begin,
  required VoidCallback commit,
  required String rememberAs,
  required Key sceneryKey,
  int? canvasFrames,
  VoidCallback? onReset,
}) {
  var picker = _backdropKindPicker(kind, (next) {
    begin();
    pick(next);
    commit();
  });
  return switch (kind) {
    BackdropKind.stage => _stageBackdropSettings(context, controller, stage(),
        picker: picker,
        write: writeStage,
        begin: begin,
        commit: commit,
        rememberAs: rememberAs),
    BackdropKind.parallax => [
        ParallaxSettings(
          key: sceneryKey,
          controller: controller,
          scenery: scenery(),
          picker: picker,
          write: writeScenery,
          begin: begin,
          commit: commit,
          rememberAs: rememberAs,
        ),
      ],
    BackdropKind.flat => [
        ProceduralSettings(
          kindPicker: picker,
          sections: true,
          rememberAs: rememberAs,
          canvasFrames: canvasFrames,
          spec: spec,
          onBegin: begin,
          onCommit: commit,
          onReset: onReset,
          onChanged: writeSpec,
        ),
      ],
  };
}

/// backdropTopSection is the first section of a background's panel: the
/// choice of what it draws and what that is made of ([children]). Keyed and
/// remembered alike whatever [kind] is, so it stays open or shut as it was
/// across a change of kind, and titled by what it holds. Where nothing is
/// remembered, a pattern's starts shut and a stage's or scenery's open.
Widget backdropTopSection(BackdropKind kind, String rememberAs,
        {required String summary, required List<Widget> children}) =>
    CanvasSection(
      key: const ValueKey("backgroundSection-layers"),
      icon: Icons.layers_outlined,
      title: switch (kind) {
        BackdropKind.flat => "Pattern layers",
        BackdropKind.stage => "3D stage",
        BackdropKind.parallax => "Scenery layers",
      },
      summary: summary,
      remember: "$rememberAs.layers",
      initiallyOpen: kind != BackdropKind.flat,
      children: children,
    );

/// _backdropKindPicker chooses what a background draws.
Widget _backdropKindPicker(
        BackdropKind kind, ValueChanged<BackdropKind> onPick) =>
    CanvasControlGroup(
      label: "Background",
      help: "A 2D background is a generated pattern, with layers laid over "
          "it. A 3D stage is a floor and a wall seen through a camera, that "
          "characters stand on: the camera places them, sizes them for how "
          "far away they are, and turns them as it swings round. Parallax "
          "scenery is layers of sky, hills and ground, each moving its own "
          "share of the camera's pan. Each keeps its own settings, so trying "
          "another loses nothing.",
      children: [
        CanvasSegmented<BackdropKind>(
          key: const ValueKey("backdropKind"),
          options: [for (var k in BackdropKind.values) (k, k.label)],
          value: kind,
          keyOf: (k) => "backdropKind-${k.name}",
          onChanged: onPick,
        ),
      ],
    );

/// _stageBackdropSettings is a stage background's settings: the kind picker,
/// then camera, set and light. [write] puts back the edited stage.
List<Widget> _stageBackdropSettings(
  BuildContext context,
  CanvasController controller,
  StageElement stage, {
  required Widget picker,
  required void Function(StageElement) write,
  required VoidCallback begin,
  required VoidCallback commit,
  required String rememberAs,
}) =>
    [
      backdropTopSection(BackdropKind.stage, rememberAs,
          summary: BackdropKind.stage.label, children: [picker]),
      ...stageSettings(context, controller, stage,
          (next) => write(next as StageElement), begin, commit),
    ];
