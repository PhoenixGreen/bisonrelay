import 'dart:math' as math;

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/edge_mask.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_parts.dart';
import 'package:flutter/material.dart';

// element_sections.dart is the sections every element's panel has: place,
// arrival and saved designs, each remembered open or shut per kind
// ("shape.position").

/// elementKindKey is how [e]'s kind names its sections' remembered state.
String elementKindKey(CanvasElement e) => e.kind.name;

/// positionSummary is where [e] is and how big, in a line.
String positionSummary(CanvasElement e) => "${e.x.round()}, ${e.y.round()} · "
    "${e.width.round()} × ${e.height.round()}"
    "${e.base.rotation != 0 ? " · ${e.base.rotation.round()}°" : ""}";

/// elementCueCard is which cue [e] arrives on.
Widget elementCueCard(CanvasController controller, CanvasElement e) =>
    CanvasControlGroup(
        key: const ValueKey("elementCue"),
        label: "Word cue",
        help: "Tied to a word cue, it arrives when the word cue does, wherever it "
            "is moved to on the timeline.",
        rule: false,
        children: [
          CanvasDropdown<String>(
            label: "Arrives on word cue",
            value: controller.cues.any((c) => c.id == e.base.cue)
                ? e.base.cue
                : "",
            width: 150,
            options: [
              ("", "None"),
              for (var c in controller.cues) (c.id, c.name),
            ],
            onChanged: (v) => controller.cueTo(e.id, v.isEmpty ? null : v),
          ),
          // Or straight onto a word the voice has been heard saying: a cue
          // is made there, named by it.
          if (controller.words.isNotEmpty) ...[
            const CanvasLineBreak(),
            CanvasTextField(
              key: const ValueKey("elementCueWord"),
              label: "On a word",
              hint: "\$300, hardware…",
              value: controller.wordQuery,
              width: 150,
              onChanged: (v) => controller.wordQuery = v,
            ),
            for (var w in controller.wordsMatching(controller.wordQuery))
              CanvasTextButton(
                key: ValueKey("elementCueWord-${w.frame}"),
                label: "${controller.wordInContext(w)} · "
                    "${(w.frame / math.max(1, controller.document.frameRate)).toStringAsFixed(1)}s",
                tooltip: "Arrive as \"${w.text}\" is said",
                grow: false,
                onPressed: () {
                  controller.cueOnWord(e.id, w);
                  controller.wordQuery = "";
                },
              ),
          ],
        ]);

/// section is one of an element's sections: [icon], [title], a summary
/// line, remembered as "kind.name".
Widget section(CanvasElement e, String name,
        {required IconData icon,
        required String title,
        String summary = "",
        int changes = 0,
        VoidCallback? onReset,
        bool initiallyOpen = false,
        bool forceOpen = false,
        SectionGlyph? glyph,
        required List<Widget> children}) =>
    kindSection(elementKindKey(e), name,
        icon: icon,
        title: title,
        summary: summary,
        changes: changes,
        onReset: onReset,
        initiallyOpen: initiallyOpen,
        forceOpen: forceOpen,
        glyph: glyph,
        children: children);

/// kindSection is [section] for settings remembered under [kind] that are
/// not an element's own: a stage's, which a background carries, so its
/// sections stay open or shut as a person left them in saved preferences.
Widget kindSection(String kind, String name,
        {required IconData icon,
        required String title,
        String summary = "",
        int changes = 0,
        VoidCallback? onReset,
        bool initiallyOpen = false,
        bool forceOpen = false,
        SectionGlyph? glyph,
        required List<Widget> children}) =>
    CanvasSection(
      key: ValueKey("elementSection-$name"),
      icon: icon,
      glyph: glyph,
      title: title,
      summary: summary,
      changes: changes,
      onReset: onReset,
      remember: "$kind.$name",
      initiallyOpen: initiallyOpen,
      forceOpen: forceOpen,
      // Where the element is, on the page or on a stage: built on each step
      // of a drag on the canvas.
      followsStage: name == "layout" || name == "stageSpot",
      children: children,
    );

/// boxSummary is how a box round words is drawn, in a line.
String boxSummary(BoxSpec b) {
  var filled = b.painted.kind != TextFillKind.color || b.fill.a > 0;
  return [
    filled ? "Filled" : "No fill",
    b.borderWidth > 0 ? "border ${shortNumber(b.borderWidth)}" : "no border",
    if (b.borderRadius > 0) "corners ${shortNumber(b.borderRadius)}",
  ].join(" · ");
}

/// typeSummary is how words are set, in a line.
String typeSummary(TextSpec t) =>
    "${t.fontFamily} · ${shortNumber(t.fontSize)}";

/// expanderAsSection is expanderSection for a panel part that is not an
/// element's (the canvas's background).
Widget expanderAsSection(IconData icon, Widget expander) {
  var x = expander as CanvasExpander;
  var name = x.remember ?? x.label;
  return CanvasSection(
      // The expander's own key where it has one, so finders still find this
      // part of the panel.
      key: x.key ?? ValueKey("elementSection-$name"),
      icon: icon,
      title: x.label,
      summary: x.trailing ?? "",
      remember: name,
      initiallyOpen: x.initiallyOpen,
      action: x.action,
      children: x.children);
}

/// edgeMaskSection is [mask], [e]'s box edges softened and faded: for a
/// video or a pattern, whose hard rectangle often needs taking away.
Widget edgeMaskSection(CanvasElement e, EdgeMask mask,
    ValueChanged<EdgeMask> write, VoidCallback begin, VoidCallback commit) {
  void now(EdgeMask next) {
    begin();
    write(next);
    commit();
  }

  return section(e, "mask",
      icon: Icons.blur_on,
      title: "Mask",
      summary: !mask.on
          ? "Hard edges"
          : [
              if (mask.feather > 0) "soft ${(mask.feather * 100).round()}%",
              if (mask.fade != EdgeFade.none) mask.fade.label.toLowerCase(),
            ].join(" · "),
      changes: mask.on ? 1 : 0,
      onReset: () => now(const EdgeMask()),
      children: [
        CanvasControlGroup(
            key: const ValueKey("edgeMask"),
            label: "Edges",
            help: "Soft edges fade the whole box out round its rim. A fade "
                "takes it away from one side, from two, or from the rim in "
                "-- whole in the middle. Reach is how far in the fade runs.",
            rule: false,
            children: [
              CanvasNumberField(
                key: const ValueKey("edgeMaskFeather"),
                label: "Soft",
                value: mask.feather * 100,
                min: 0,
                max: 50,
                decimals: 0,
                suffix: "%",
                width: 52,
                onChanged: (v) {
                  begin();
                  write(mask.copyWith(feather: v / 100));
                },
                onCommit: commit,
              ),
              CanvasDropdown<EdgeFade>(
                key: const ValueKey("edgeMaskFade"),
                label: "Fade",
                value: mask.fade,
                width: 140,
                options: [for (var f in EdgeFade.values) (f, f.label)],
                onChanged: (v) => now(mask.copyWith(fade: v)),
              ),
              if (mask.fade != EdgeFade.none)
                CanvasNumberField(
                  key: const ValueKey("edgeMaskReach"),
                  label: "Reach",
                  value: mask.reach * 100,
                  min: 1,
                  max: 100,
                  decimals: 0,
                  suffix: "%",
                  width: 52,
                  onChanged: (v) {
                    begin();
                    write(mask.copyWith(reach: v / 100));
                  },
                  onCommit: commit,
                ),
            ]),
      ]);
}
