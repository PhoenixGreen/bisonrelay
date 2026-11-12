import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_animation.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart' show MotionKind;
import 'package:bruig/plugin_system/canvas/model/motion_devices.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/own_style.dart' show OwnStyle;
import 'package:bruig/plugin_system/canvas/ui/preset_pair.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/element_sections.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_parts.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/presets_section.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/settings_shared.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/stage_spot_settings.dart';
import 'package:flutter/material.dart';

// element_panel.dart is the panel every rebuilt element's settings share
// (the owner, 2026-11-11: "all consistent"; the Text panel's prototype set it): a
// quick strip of what is changed most, then Content, Look, Layout, Motion
// and More, always in that order, an empty one left out -- drawn at the
// prototype's measure (CanvasDense). An element says what goes where with
// PanelBits; the panel adds what every element has: where it is (Layout),
// its looks (Look), how it arrives and leaves (Motion), and its presets
// (More).

/// PanelSection is one of a rebuilt panel's sections. Motion's bits go under
/// its arrival and leaving: what an element adds to how it comes in (a
/// table's rows in turn).
enum PanelSection { content, look, layout, motion, more }

/// PanelBit is what an element puts in one of its panel's sections: its
/// groups, and a word on them for the section's heading.
class PanelBit extends StatelessWidget {
  final PanelSection into;
  final String summary;
  final List<Widget> children;
  const PanelBit(this.into, {this.summary = "", required this.children})
      : super(key: null);

  @override
  Widget build(BuildContext context) =>
      Column(mainAxisSize: MainAxisSize.min, children: children);
}

/// sectionContents is what an older panel's section [w] holds, to lay its
/// settings straight into a rebuilt panel's section rather than as a fold
/// inside it (a sound's file and playback, in its Content).
List<Widget> sectionContents(Widget w) => w is CanvasSection ? w.children : [w];

/// looksSaid is [e]'s looks on all of it, by name, for a heading.
String looksSaid(CanvasElement e) => [
      for (var d in e.base.motion.devices)
        if (d.on && d.side == MotionDeviceSide.look && d.layer.isEmpty)
          d.kind.label
    ].join(", ");

/// motionSaid is how [e] moves, in a few words, for the Motion heading.
String motionSaid(CanvasElement e) {
  var kinds = {
    for (var p in e.base.motion.placed)
      if (e.base.motion.clip(p.clip) case var c?) c.kind
  };
  if (kinds.isEmpty) return "Still";
  return [
    if (kinds.contains(MotionKind.arrive)) "arrives",
    if (kinds.contains(MotionKind.loop)) "loops",
    if (kinds.contains(MotionKind.leave)) "leaves",
    if (kinds.any((k) =>
        k != MotionKind.arrive &&
        k != MotionKind.loop &&
        k != MotionKind.leave))
      "moves",
  ].join(", ").replaceFirstMapped(RegExp(r"^."), (m) => m[0]!.toUpperCase());
}

/// elementPanel is [e]'s settings as the Text panel's are laid out: [quick]
/// over its sections, each section the [bits] put into it with what every
/// element has besides. [contentOpen] starts Content open: an element's
/// Content that is why its settings are opened (a path's points). [parts]
/// goes over everything (a picture's layers); [position], where given,
/// is Layout's own place in the plain position group's (a picture's tools).
Widget elementPanel(
  BuildContext context,
  CanvasController controller,
  CanvasElement e,
  SettingsWrite write,
  VoidCallback begin,
  VoidCallback commit, {
  Widget? quick,
  List<PanelBit> bits = const [],
  bool contentOpen = false,
  Widget? parts,
  Widget? position,
}) {
  List<Widget> into(PanelSection s) => [
        for (var b in bits)
          if (b.into == s) ...b.children,
      ];
  String said(PanelSection s) => [
        for (var b in bits)
          if (b.into == s && b.summary.isNotEmpty) b.summary,
      ].join(" · ");
  var kind = elementKindKey(e);
  var content = into(PanelSection.content);
  var looks = looksSaid(e);
  var animates = CanvasController.animates(e);
  return CanvasDense(
    child: CanvasSections(
      key: const ValueKey("elementSections"),
      quick: quick,
      parts: parts,
      children: [
        if (content.isNotEmpty)
          section(e, "content",
              glyph: SectionGlyph.content,
              icon: Icons.notes,
              title: "Content",
              summary: said(PanelSection.content),
              initiallyOpen: contentOpen,
              children: content),
        section(e, "look",
            glyph: SectionGlyph.look,
            icon: Icons.palette_outlined,
            title: "Look",
            summary: [
              said(PanelSection.look),
              if (looks.isNotEmpty) looks,
            ].where((s) => s.isNotEmpty).join(" · "),
            initiallyOpen: true,
            children: [
              ...into(PanelSection.look),
              LooksGroup(
                  key: ValueKey("${kind}Looks"),
                  controller: controller,
                  element: e,
                  title: "Looks"),
            ]),
        section(e, "layout",
            glyph: SectionGlyph.layout,
            icon: Icons.open_with,
            title: "Layout",
            summary: [positionSummary(e), said(PanelSection.layout)]
                .where((s) => s.isNotEmpty)
                .join(" · "),
            children: [
              position ??
                  positionGroup(controller, e, write, begin, commit,
                      compact: true),
              ...into(PanelSection.layout),
            ]),
        ...stageSpotSettings(context, controller, e, write, begin, commit),
        section(e, "motion",
            glyph: SectionGlyph.motion,
            icon: Icons.animation,
            title: "Motion",
            summary: [motionSaid(e), said(PanelSection.motion)]
                .where((s) => s.isNotEmpty)
                .join(" · "),
            children: [
              MotionSummary(controller: controller, element: e),
              // How it comes in and goes, chosen here as in its Chain: its
              // own arrival and way out, each its family and which of them.
              if (animates)
                CanvasControlGroup(
                    key: ValueKey("${kind}MotionPick"),
                    label: "Arrival and leaving",
                    hideCaption: true,
                    rule: false,
                    children: [
                      panelRow([
                        for (var w in canvasPresetPair<ElementAnimationPreset>(
                            key: "${kind}Arrival",
                            familyLabel: "Arrival",
                            pair: PresetPair(
                                elementPresetOptions(),
                                CanvasController.elementAnimationOf(e).preset,
                                ElementAnimationPreset.none),
                            onChanged: (v) =>
                                controller.applyElementAnimation(e, v)))
                          cell(w),
                      ]),
                      panelRow([
                        for (var w in canvasPresetPair<ElementAnimationPreset>(
                            key: "${kind}Leaving",
                            familyLabel: "Leaving",
                            pair: PresetPair(
                                elementPresetOptions(),
                                CanvasController.elementAnimationOf(e).exit,
                                ElementAnimationPreset.none),
                            onChanged: (v) =>
                                controller.applyElementExit(e, v)))
                          cell(w),
                      ]),
                    ]),
              // A chart's are its own few, one list each (see OwnStyle).
              if (e is ChartElement)
                CanvasControlGroup(
                    key: const ValueKey("chartMotionPick"),
                    label: "Arrival and leaving",
                    hideCaption: true,
                    rule: false,
                    children: [
                      panelRow([
                        for (var (leaving, label) in const [
                          (false, "Arrival"),
                          (true, "Leaving"),
                        ])
                          cell(CanvasDropdown<ChartAnimationPreset>(
                            key: ValueKey(
                                leaving ? "chartLeaving" : "chartArrival"),
                            label: label,
                            value:
                                leaving ? e.animation.exit : e.animation.preset,
                            options: [
                              (ChartAnimationPreset.none, "None"),
                              for (var (name, label)
                                  in OwnStyle(e).presets(leaving: leaving))
                                (
                                  ChartAnimationPreset.values.byName(name),
                                  label
                                ),
                            ],
                            onChanged: (p) => leaving
                                ? controller.applyChartExit(e, p)
                                : controller.applyChartAnimation(e, p),
                          )),
                      ]),
                    ]),
              ...into(PanelSection.motion),
              if (controller.cues.isNotEmpty) elementCueCard(controller, e),
            ]),
        section(e, "more",
            glyph: SectionGlyph.more,
            icon: Icons.more_horiz,
            title: "More",
            summary: [said(PanelSection.more), "presets"]
                .where((s) => s.isNotEmpty)
                .join(", "),
            children: [
              ...into(PanelSection.more),
              CanvasControlGroup(
                  key: ValueKey("${kind}Presets"),
                  label: "Presets",
                  rule: false,
                  children: [presetsSection(context, controller, e)]),
            ]),
      ],
    ),
  );
}
