import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/canvas_background_settings.dart';
import 'package:bruig/plugin_system/canvas/ui/element_settings.dart';
import 'package:bruig/plugin_system/canvas/ui/sidebar/stagger_section.dart';
import 'package:bruig/plugin_system/canvas/model/elements/audio_element.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/audio_settings.dart';
import 'package:flutter/material.dart';

// element_settings_pane.dart is what the Settings panel shows for the
// selection: one element's settings, several elements', a clip's, or the
// background's. The panel that holds it is settings_panel.dart.

/// elementSettingsBody is the settings for the selection: one element,
/// several, or none, when it shows the background, so it is never empty. No
/// hover text: a tooltip shown while scrolling is left lying over other
/// sections, and what a control is for is said behind its "?".
Widget elementSettingsBody(BuildContext context, CanvasController controller) =>
    // The tooltips are kept (they name the buttons for a screen reader) but
    // never shown, on a hover or a long press.
    TooltipTheme(
        data: TooltipTheme.of(context).copyWith(
            waitDuration: const Duration(days: 1),
            triggerMode: TooltipTriggerMode.manual),
        // Not shown here, so not built: a control's hover text is only its
        // name for a screen reader (CanvasTip).
        child: TooltipVisibility(
            visible: false, child: _elementSettingsBody(context, controller)));

Widget _elementSettingsBody(BuildContext context, CanvasController controller) {
  var selected = controller.selected;

  if (controller.selection.length > 1) {
    return CanvasStaggerSection(controller: controller);
  }

  // A clip picked on the timeline from another canvas (the master's music seen
  // from a scene) is edited here too, written back wherever it lives.
  if (selected == null && controller.pickedClip is AudioElement) {
    var clip = controller.pickedClip as AudioElement;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: audioSettings(
        context,
        controller,
        clip,
        (next) {
          controller.beginInteraction();
          controller.replaceAnywhere(next, transient: true);
        },
        controller.beginInteraction,
        controller.endInteraction,
        background: true,
      ),
    );
  }

  if (selected == null) return canvasBackgroundSettings(context, controller);

  // No heading naming the element: the panel's header already does.
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: elementSettings(context, controller, selected),
  );
}

/// elementSettingsTitle is the panel's name, following the selection
/// ("Image settings"), since the settings do not name what is edited.
String elementSettingsTitle(CanvasController controller) {
  if (controller.selection.length > 1) return "Element settings";
  var selected = controller.selected;
  // A sound picked on the timeline from another canvas: elementSettingsBody.
  if (selected == null && controller.pickedClip is AudioElement) {
    return "Audio settings";
  }
  if (selected == null) return "Background settings";
  return "${selected.kind.label} settings";
}

/// elementSettingsHint is this section's one sentence, for its "?".
const String elementSettingsHint =
    "The settings of whatever is selected. With nothing selected these are "
    "the canvas's own background, which is what the whole page is drawn on.";
