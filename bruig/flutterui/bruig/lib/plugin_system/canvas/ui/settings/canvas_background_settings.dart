import 'package:flutter/material.dart';

import 'package:bruig/components/text.dart';
import 'package:bruig/plugin_system/canvas/model/backdrop.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/parallax_element.dart';
import 'package:bruig/plugin_system/canvas/presets/parallax_looks.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/backdrop_settings.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/background_media_settings.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/presets_section.dart';
import 'package:bruig/theming_system/theme_manager.dart';

// canvas_background_settings.dart is what the Settings panel shows with
// nothing selected: the canvas's own background, its media and its presets.

/// canvasBackgroundSettings is the canvas's background's sections: its
/// pattern, stage or scenery (built as a Background element's are, by
/// backdropSettings), the picture, video and sound it carries, and its
/// presets.
Widget canvasBackgroundSettings(
    BuildContext context, CanvasController controller) {
  var showing = controller.document.editedBackground;
  var backdrop = _canvasBackdrop(context, controller);
  var pattern = showing.backdrop == BackdropKind.flat;

  // What the background carries over the pattern: picture, video, sound.
  var settings = CanvasSections(
    key: const ValueKey("backgroundSections"),
    children: [
      ...backdrop,
      ...backgroundMediaSettings(context, controller),
      // Saved background designs, last as on every element; patterns
      // only, so not while the background is a stage or scenery.
      if (pattern)
        CanvasSection(
          key: const ValueKey("elementSection-presets"),
          icon: Icons.bookmarks_outlined,
          title: "Presets",
          summary: "Backgrounds to start from",
          remember: "canvasBackground.presets",
          children: [
            backgroundPresetsSection(controller, showing.spec, onUse: (spec) {
              controller.beginInteraction();
              controller.setBackground(showing.copyWith(spec: spec));
              controller.endInteraction();
            }),
          ],
        ),
    ],
  );

  var document = controller.document;
  // A backdrop on the shared canvas is drawn in front of every scene's,
  // so these settings are the master's and change every scene: say so.
  if (!document.sharedBackdrop) return settings;
  return Column(
    key: const ValueKey("sharedBackdropNote"),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Padding(
        padding: EdgeInsets.only(bottom: 10),
        child: Txt.S(
          "This is the shared canvas's backdrop, so it is behind every "
          "scene and these settings change all of them.",
          color: TextColor.onSurfaceVariant,
        ),
      ),
      settings,
    ],
  );
}

/// _canvasBackdrop is the canvas background's pattern, stage or scenery
/// sections, each edit written to the backdrop on screen.
List<Widget> _canvasBackdrop(
    BuildContext context, CanvasController controller) {
  var document = controller.document;
  // The backdrop on screen (see CanvasDocument.editedBackground): read
  // from anything else, the panel shows a background nobody is looking at
  // and each edit is built from the wrong values.
  var showing = document.editedBackground;
  // Each edit is a step of its own until the control lets go: a transient
  // write needs an interaction open.
  void begun(void Function() write) {
    controller.beginInteraction();
    write();
  }

  return backdropSettings(context, controller,
      kind: showing.backdrop,
      // The canvas's own stage and scenery, under the ids characters and
      // camera keys name them by.
      pick: (kind) => controller.setBackground(showing.copyWith(
          backdrop: kind,
          stage: showing.stage ?? defaultBackgroundStage,
          parallax: kind == BackdropKind.parallax
              ? showing.parallax ??
                  parallaxLooks.first.scenery
                          .rebase(const ElementBase(id: backgroundParallaxId))
                      as ParallaxElement
              : null)),
      stage: () => showing.stageOn(document.size.rect),
      scenery: () => showing.parallaxOn(document.size.rect),
      spec: showing.spec,
      writeStage: (s) => begun(() => controller.putStage(s, transient: true)),
      writeScenery: (p) =>
          begun(() => controller.putBackdrop(p, transient: true)),
      writeSpec: (spec) => begun(() => controller
          .setBackground(showing.copyWith(spec: spec), transient: true)),
      begin: controller.beginInteraction,
      commit: controller.endInteraction,
      rememberAs: "canvasBackground",
      sceneryKey: const ValueKey("parallaxSettings-background"),
      // For the button that makes one run of a movement fit the canvas.
      canvasFrames: document.frames,
      // The pattern back to its start only, keeping music or a picture on it.
      onReset: () => controller.setBackground(CanvasBackground(
          picture: showing.picture,
          video: showing.video,
          sound: showing.sound,
          stage: showing.stage)));
}
