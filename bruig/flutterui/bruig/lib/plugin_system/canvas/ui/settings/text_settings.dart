import 'package:bruig/plugin_system/canvas/model/elements/text_parts.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_animation.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_item.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/text_flow.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/model/text_document.dart';
import 'package:bruig/plugin_system/canvas/ui/document_picking.dart';
import 'package:bruig/plugin_system/canvas/ui/text_documents.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/image_picking.dart';
import 'package:bruig/plugin_system/canvas/ui/recent_pictures.dart';
import 'package:flutter/material.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart' show MotionKind;
import 'package:bruig/plugin_system/canvas/model/motion_devices.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:bruig/plugin_system/canvas/ui/preset_pair.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_parts.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/presets_section.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/stage_spot_settings.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/text_layers.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/type_parts.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/element_sections.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/settings_shared.dart';

// text_settings.dart is a text element's settings.

/// textPanel is a text element's settings, as every element's are since
/// the panel was rebuilt round tasks (the owner, 2026-11-11): its layers, the few
/// settings it is changed by most, then what it says, how it looks, where it
/// is, how it moves, and the rest. Picked in the layers, a piece of writing
/// or a picture has the same five, its own.
Widget textPanel(
    BuildContext context,
    CanvasController controller,
    TextElement e,
    SettingsWrite write,
    VoidCallback begin,
    VoidCallback commit) {
  void now(TextElement next) {
    begin();
    write(next);
    commit();
  }

  var layer = controller.textLayer(e);
  var at = layer == null ? -1 : e.items.indexOf(layer);
  // At the prototype's measure: see CanvasDense.
  return CanvasDense(
      child: CanvasSections(
    key: const ValueKey("elementSections"),
    parts: TextLayersList(
        key: const ValueKey("textLayersList"),
        controller: controller,
        element: e,
        onChanged: now),
    quick: layer == null
        ? _bodyQuick(controller, e, write, begin, commit)
        : _pieceQuick(context, controller, e, at, layer, write, begin, commit),
    children: layer == null
        ? _bodySections(context, controller, e, write, begin, commit)
        : _pieceSections(
            context, controller, e, at, layer, write, begin, commit),
  ));
}

/// _bodyEdit is how the element's own words' type is changed: a size typed
/// while it is fitted to its box is a size wanted, so the fitting goes, or
/// the size would do nothing.
TypeEdit _bodyEdit(TextElement e, SettingsWrite write, VoidCallback begin,
        VoidCallback commit) =>
    TypeEdit(
        e.textSpec,
        (spec) => write(e.copyWith(
            textSpec: spec,
            autoSize: e.autoSize && spec.fontSize == e.textSpec.fontSize)),
        begin,
        commit);

/// _bodyQuick is the element's own words' face, size, colour, alignment
/// and style: what a text is changed by most.
Widget _bodyQuick(CanvasController controller, TextElement e,
    SettingsWrite write, VoidCallback begin, VoidCallback commit) {
  var t = _bodyEdit(e, write, begin, commit);
  var styles = controller.textStyles;
  // Laid out as the prototype's: the face and its size, then its colour
  // and how it lines up, then its style.
  return CanvasQuickStrip(key: const ValueKey("quickStrip"), children: [
    panelRow([
      cell(typeFont(t), flex: 3, min: 120),
      cell(typeSize(t, fitted: e.autoSize), width: 132),
    ]),
    const SizedBox(height: 8),
    panelRow([
      cell(typeColour(t), width: 104),
      cell(typeAlign(t), width: 116),
      cell(CanvasDropdown<String>(
        key: const ValueKey("quickStyle"),
        label: "Style",
        value: styles.any((s) => s.name == e.style) ? e.style : "",
        width: 80,
        options: [
          ("", "Its own"),
          for (var s in styles) (s.name, s.name),
        ],
        onChanged: (v) => controller.useTextStyle(e.id, v),
      )),
    ]),
    const SizedBox(height: 8),
    if (e.autoSize)
      CanvasStateNote(
          "Its size follows the box. Set a size and the fitting "
          "turns off.",
          action: "Stop fitting", onAction: () {
        begin();
        write(e.copyWith(autoSize: false));
        commit();
      }),
  ]);
}

/// _looksSaid is the looks on [layers] of [e] switched on, by name.
String _looksSaid(TextElement e, Set<String> layers) {
  var names = [
    for (var d in e.base.motion.devices)
      if (d.on && d.side == MotionDeviceSide.look && layers.contains(d.layer))
        d.kind.label
  ];
  return names.isEmpty ? "" : names.join(", ");
}

/// _motionSaid is how [e] moves, in a few words, for the Motion heading.
String _motionSaid(TextElement e) {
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

List<Widget> _bodySections(
    BuildContext context,
    CanvasController controller,
    TextElement e,
    SettingsWrite write,
    VoidCallback begin,
    VoidCallback commit) {
  void now(TextElement next) {
    begin();
    write(next);
    commit();
  }

  var t = _bodyEdit(e, write, begin, commit);
  var spec = e.textSpec;
  var words = e.displayText.replaceAll("\n", " ");
  return [
    section(e, "content",
        glyph: SectionGlyph.content,
        icon: Icons.notes,
        title: "Content",
        summary: [
          "\u201c${words.length > 28 ? "${words.substring(0, 28)}…" : words}\u201d",
          if (e.autoSize) "fitted to the box",
        ].join(" · "),
        children: [
          CanvasControlGroup(
              key: const ValueKey("textWordsTyped"),
              label: "Words",
              hideCaption: true,
              rule: false,
              children: [
                // Typed here as well as on the canvas, where the words are
                // the element's own; a document's are read, not typed.
                if (!e.document.on)
                  CanvasTextField(
                    key: const ValueKey("textWordsField"),
                    label: "Words",
                    value: e.text,
                    maxLines: 3,
                    width: 200,
                    onChanged: (v) {
                      begin();
                      write(e.copyWith(text: v));
                    },
                    onCommit: commit,
                  ),
                CanvasSegmented<TextCase>(
                  key: const ValueKey("textCase"),
                  label: "Case",
                  value: spec.textCase,
                  options: const [
                    (TextCase.none, "As typed"),
                    (TextCase.upper, "UPPER"),
                    (TextCase.lower, "lower"),
                    (TextCase.title, "Title"),
                  ],
                  keyOf: (c) => "textCase-${c.name}",
                  onChanged: (v) => t.now(spec.copyWith(textCase: v)),
                ),
              ]),
          textWordsCard(context, controller, e, write, begin, commit),
          CanvasControlGroup(
              key: const ValueKey("textWhere"),
              label: "In the box",
              rule: false,
              children: [
                CanvasDropdown<String>(
                  key: const ValueKey("textBodySlot"),
                  label: "Where",
                  value: e.slot?.name ?? "",
                  width: 116,
                  options: [
                    ("", "Fills the box"),
                    for (var s in TextSlot.values) (s.name, s.label),
                  ],
                  onChanged: (v) => now(v.isEmpty
                      ? e.copyWith(clearSlot: true)
                      : e.copyWith(slot: TextSlot.fromName(v))),
                ),
                if (e.slot != null &&
                    (!e.columns.isSingle || e.flowTo.isNotEmpty))
                  const CanvasHint(
                      "Columns and a chain of boxes are arrangements of the whole "
                      "box, so the words fill it while either is on and the slot "
                      "waits."),
                if (e.slot?.down == VerticalAlignSpec.middle) _middleSlotHint,
                // How the lines sit in the box: up and down, and justified
                // across it (Align, in the strip above, is the rest).
                panelRow([
                  cell(CanvasDropdown<VerticalAlignSpec>(
                    key: const ValueKey("typeVertical"),
                    label: "Up and down",
                    value: spec.verticalAlign,
                    width: 80,
                    options: [
                      for (var a in VerticalAlignSpec.values) (a, a.label)
                    ],
                    onChanged: (v) => t.now(spec.copyWith(verticalAlign: v)),
                  )),
                ]),
                CanvasToggle(
                  key: const ValueKey("typeJustify"),
                  label: "Justified",
                  value: spec.align == TextAlignSpec.justify,
                  onChanged: (v) => t.now(spec.copyWith(
                      align: v ? TextAlignSpec.justify : TextAlignSpec.left)),
                ),
              ]),
        ]),
    section(e, "look",
        glyph: SectionGlyph.look,
        icon: Icons.palette_outlined,
        title: "Look",
        summary: [
          typeSummary(spec),
          if (_looksSaid(e, {"", MotionDevice.bodyLayer}) case var l
              when l.isNotEmpty)
            l,
        ].join(" · "),
        initiallyOpen: true,
        children: [
          CanvasControlGroup(
              key: const ValueKey("textLetters"),
              label: "Letters",
              rule: false,
              children: [
                ...typeLetters(t,
                    underline: false,
                    vertical: false,
                    justify: false,
                    textCase: false),
                const CanvasLineBreak(),
                // What the letters are painted with: their colour (in the
                // strip above), a picture or a pattern.
                CanvasDropdown<TextFillKind>(
                  key: const ValueKey("textFillKind"),
                  label: "Painted with",
                  value: spec.fill.kind,
                  width: 118,
                  options: [for (var k in TextFillKind.values) (k, k.label)],
                  onChanged: (v) =>
                      t.now(spec.copyWith(fill: spec.fill.copyWith(kind: v))),
                ),
                if (spec.fill.kind != TextFillKind.color)
                  ...fillBits(
                      context,
                      spec.fill,
                      (f) => t.onChanged(spec.copyWith(fill: f)),
                      begin,
                      commit),
              ]),
          CanvasControlGroup(
              key: const ValueKey("textMarks"),
              label: "Marks",
              rule: false,
              children: [
                ..._markBits(
                  highlight: e.highlight,
                  underline: e.underline,
                  textColor: e.textSpec.color,
                  keyPrefix: "text",
                  setHighlight: (h) => now(h == null
                      ? e.copyWith(clearHighlight: true)
                      : e.copyWith(highlight: h)),
                  setUnderline: (u) => now(u == null
                      ? e.copyWith(clearUnderline: true)
                      : e.copyWith(underline: u)),
                  liveHighlight: (h) {
                    begin();
                    write(e.copyWith(highlight: h));
                  },
                  liveUnderline: (u) {
                    begin();
                    write(e.copyWith(underline: u));
                  },
                  done: commit,
                ),
              ]),
          boxGroup(e.box, (box) => write(e.copyWith(box: box)), begin, commit,
              label: "Box behind the words",
              remember: "text",
              rule: false,
              fill: true,
              context: context,
              compact: true),
          LooksGroup(
              key: const ValueKey("textLooksAll"),
              controller: controller,
              element: e,
              title: "Looks on the whole text"),
          LooksGroup(
              key: const ValueKey("textLooksWords"),
              controller: controller,
              element: e,
              layer: MotionDevice.bodyLayer,
              title: "Looks on the words"),
        ]),
    section(e, "layout",
        glyph: SectionGlyph.layout,
        icon: Icons.open_with,
        title: "Layout",
        summary: [
          positionSummary(e),
          if (e.columns.count > 1) "${e.columns.count} columns",
          if (e.curve != null) "on a line",
        ].join(" · "),
        children: [
          positionGroup(controller, e, write, begin, commit, compact: true),
          CanvasControlGroup(label: "Columns", rule: false, children: [
            CanvasNumberField(
              key: const ValueKey("textColumns"),
              // "Count", not "Columns": the caption over the line already says it.
              label: "Count",
              value: e.columns.count.toDouble(),
              min: 1,
              max: 12,
              width: 54,
              onChanged: (v) {
                begin();
                write(
                    e.copyWith(columns: e.columns.copyWith(count: v.round())));
              },
              onCommit: commit,
            ),
            // The gap between two paragraphs is a line like any other, so whatever
            // starts on one (a column, or the next box in a chain) starts with an
            // empty row. Offered with or without columns, since a chain of boxes
            // asks the same, and only on the box the words belong to: the rest of
            // a chain follows it.
            if (flowSourceOf(e, controller.document) == null)
              CanvasToggle(
                key: const ValueKey("textColumnsNoBlankStart"),
                label: "No blank first line",
                value: e.columns.noBlankStart,
                onChanged: (v) => now(
                    e.copyWith(columns: e.columns.copyWith(noBlankStart: v))),
              ),
            // The rest only means something once there is a gutter to put it in.
            if (!e.columns.isSingle) ...[
              CanvasNumberField(
                label: "Gap",
                value: e.columns.gap,
                min: 0,
                max: 400,
                width: 54,
                onChanged: (v) {
                  begin();
                  write(e.copyWith(columns: e.columns.copyWith(gap: v)));
                },
                onCommit: commit,
              ),
              CanvasDropdown<ColumnRuleStyle>(
                label: "Rule",
                value: e.columns.ruleStyle,
                width: 92,
                options: [for (var v in ColumnRuleStyle.values) (v, v.label)],
                onChanged: (v) =>
                    now(e.copyWith(columns: e.columns.copyWith(ruleStyle: v))),
              ),
              if (e.columns.ruleStyle != ColumnRuleStyle.none) ...[
                CanvasNumberField(
                  label: "Width",
                  value: e.columns.ruleWidth,
                  min: 0,
                  max: 40,
                  decimals: 1,
                  width: 54,
                  onChanged: (v) {
                    begin();
                    write(
                        e.copyWith(columns: e.columns.copyWith(ruleWidth: v)));
                  },
                  onCommit: commit,
                ),
                CanvasColorButton(
                  label: "Colour",
                  color: e.columns.ruleColor,
                  onChanged: (c) => now(
                      e.copyWith(columns: e.columns.copyWith(ruleColor: c))),
                ),
              ],
            ],
          ]),
          CanvasMoreGroup(
            label: "On a line",
            rule: false,
            remember: "textOnALineMore",
            tooltip: "Which side of the line, and what is cut off",
            row: [
              CanvasDropdown<String>(
                label: "Follow",
                value: e.curve?.elementId ?? "",
                width: 156,
                options: curveOptions(controller),
                onChanged: (v) => now(v.isEmpty
                    ? e.copyWith(clearCurve: true)
                    : e.copyWith(
                        curve: (e.curve ?? const TextOnCurve(elementId: ""))
                            .copyWith(elementId: v))),
              ),
              if (e.curve != null) ...[
                CanvasNumberField(
                  label: "Slide",
                  decimals: 2,
                  width: 62,
                  value: controller.valueAt(
                      e, KeyframeChannel.slide, e.curve!.offset),
                  // Far enough either way to carry the words off the end of the
                  // line and back on, as a caption sliding in and out of a shot does.
                  min: -2,
                  max: 2,
                  onChanged: (v) {
                    begin();
                    // Written as a keyframe once this frame has one, so dragging the
                    // slider while animating retimes the travel rather than moving it all.
                    if (controller.hasValueKey(e, KeyframeChannel.slide)) {
                      controller.setValueKey(e, KeyframeChannel.slide, v);
                      return;
                    }
                    write(e.copyWith(curve: e.curve!.copyWith(offset: v)));
                  },
                  onCommit: commit,
                ),
                CanvasNumberField(
                  label: "Spacing",
                  value: e.curve!.spacing,
                  min: -20,
                  max: 60,
                  decimals: 1,
                  width: 58,
                  onChanged: (v) {
                    begin();
                    write(e.copyWith(curve: e.curve!.copyWith(spacing: v)));
                  },
                  onCommit: commit,
                ),
              ],
            ],
            more: [
              if (e.curve != null) ...[
                CanvasToggle(
                  label: "Below",
                  value: e.curve!.away,
                  onChanged: (v) =>
                      now(e.copyWith(curve: e.curve!.copyWith(away: v))),
                ),
                CanvasToggle(
                  key: const ValueKey("textCurveMask"),
                  label: "Mask",
                  value: e.curve!.mask,
                  onChanged: (v) =>
                      now(e.copyWith(curve: e.curve!.copyWith(mask: v))),
                ),
                CanvasToggle(
                  // Not the line element's own Hide: a hidden element is skipped
                  // everywhere, this one included, so the text would go with it.
                  label: "Hide line",
                  value: e.curve!.hideHost,
                  onChanged: (v) =>
                      now(e.copyWith(curve: e.curve!.copyWith(hideHost: v))),
                ),
                const CanvasHint(
                    "Slide carries the words along the line, and past either "
                    "end of it — far enough to take them right off and back on "
                    "again. Mask makes the line a window: whatever has slid off "
                    "an end is cut off there rather than carrying on across the "
                    "canvas."),
              ],
            ],
          ),
        ]),
    ...stageSpotSettings(context, controller, e, write, begin, commit),
    section(e, "motion",
        glyph: SectionGlyph.motion,
        icon: Icons.animation,
        title: "Motion",
        summary: _motionSaid(e),
        children: [
          MotionSummary(controller: controller, element: e),
          // How it comes in and goes, chosen here as in its Chain: its own
          // arrival and way out (see OwnStyle).
          CanvasControlGroup(
              key: const ValueKey("textMotionPick"),
              label: "Arrival and leaving",
              hideCaption: true,
              rule: false,
              children: [
                // Each in two, as in the Chain: its family, then which
                // (the owner, 2026-11-12).
                panelRow([
                  for (var w in canvasPresetPair<TextAnimationPreset>(
                      key: "textArrival",
                      familyLabel: "Arrival",
                      pair: PresetPair(textPresetOptions(), e.animation.preset,
                          TextAnimationPreset.none),
                      onChanged: (v) => controller.applyTextAnimation(e, v)))
                    cell(w),
                ]),
                panelRow([
                  for (var w in canvasPresetPair<TextAnimationPreset>(
                      key: "textLeaving",
                      familyLabel: "Leaving",
                      pair: PresetPair(textPresetOptions(), e.animation.exit,
                          TextAnimationPreset.none),
                      onChanged: (v) => controller.applyTextExit(e, v)))
                    cell(w),
                ]),
              ]),
          if (controller.cues.isNotEmpty) elementCueCard(controller, e),
        ]),
    section(e, "more",
        glyph: SectionGlyph.more,
        icon: Icons.more_horiz,
        title: "More",
        summary: [
          if (e.document.on && e.document.markdown) "Markdown",
          e.parts.isEmpty
              ? "Parts of the text"
              : "${e.parts.length} part${e.parts.length == 1 ? "" : "s"}",
          "presets",
          "styles",
        ].join(", "),
        children: [
          if (e.document.on && e.document.markdown)
            _markdownSection(controller, e, write, begin, commit),
          _partsSection(e, write, begin, commit),
          CanvasControlGroup(
              key: const ValueKey("textPresets"),
              label: "Presets",
              rule: false,
              children: [presetsSection(context, controller, e)]),
          textStyleCard(controller, e),
        ]),
  ];
}

/// _pieceEdit is how piece [at]'s type is changed.
TypeEdit _pieceEdit(TextElement e, int at, TextItem item, SettingsWrite write,
        VoidCallback begin, VoidCallback commit) =>
    TypeEdit(
        item.spec,
        (spec) => write(e.copyWith(items: [
              for (var (i, it) in e.items.indexed)
                i == at ? item.copyWith(spec: spec) : it,
            ])),
        begin,
        commit);

/// _pieceQuick is a piece's face, size and colour, and where it sits in
/// the box -- which decides how it lines up, so there is no Align.
Widget _pieceQuick(
    BuildContext context,
    CanvasController controller,
    TextElement e,
    int at,
    TextItem item,
    SettingsWrite write,
    VoidCallback begin,
    VoidCallback commit) {
  void put(TextItem next) {
    begin();
    write(e.copyWith(items: [
      for (var (i, it) in e.items.indexed) i == at ? next : it,
    ]));
    commit();
  }

  var t = _pieceEdit(e, at, item, write, begin, commit);
  var slot = CanvasSlotPicker(
      key: const ValueKey("quickSlot"),
      value: item.slot,
      onChanged: (s) => put(item.copyWith(slot: s)));
  return CanvasQuickStrip(key: const ValueKey("quickStrip"), children: [
    if (!item.isIcon) ...[
      panelRow([
        cell(typeFont(t), flex: 3, min: 120),
        cell(typeSize(t), width: 132),
      ]),
      const SizedBox(height: 8),
    ],
    panelRow([
      if (!item.isIcon) cell(typeColour(t), width: 104),
      cell(slot, width: 86),
      // A named style's type laid on the piece: the piece keeps it as its
      // own, not linked (a piece has no style of its own to follow).
      if (!item.isIcon)
        cell(CanvasDropdown<String>(
          key: const ValueKey("quickPieceStyle"),
          label: "Style",
          value: "",
          width: 80,
          options: [
            ("", "Its own"),
            for (var s in controller.textStyles) (s.name, s.name),
          ],
          onChanged: (v) {
            var style =
                controller.textStyles.where((s) => s.name == v).firstOrNull;
            if (style == null) return;
            put(item.copyWith(spec: style.spec));
          },
        ))
      else
        cell(const SizedBox.shrink()),
    ]),
    const SizedBox(height: 8),
    CanvasStateNote("Its place in the box decides how it lines up."),
  ]);
}

List<Widget> _pieceSections(
    BuildContext context,
    CanvasController controller,
    TextElement e,
    int at,
    TextItem item,
    SettingsWrite write,
    VoidCallback begin,
    VoidCallback commit) {
  var t = _pieceEdit(e, at, item, write, begin, commit);
  var whole = _looksSaid(e, {""});
  void put(TextItem next, {bool live = false}) {
    begin();
    write(e.copyWith(items: [
      for (var (i, it) in e.items.indexed) i == at ? next : it,
    ]));
    if (!live) commit();
  }

  return [
    section(e, "content",
        glyph: SectionGlyph.content,
        icon: item.isIcon ? Icons.image_outlined : Icons.notes,
        title: "Content",
        summary: item.isIcon
            ? (item.icon!.on ? item.says : "No picture chosen")
            : "\u201c${item.text}\u201d",
        initiallyOpen: item.isIcon,
        children: [
          CanvasControlGroup(
              key: const ValueKey("pieceWords"),
              label: "Words",
              hideCaption: true,
              rule: false,
              children: [
                // What to call it in the layers; otherwise what it says,
                // which names every picture "Picture".
                CanvasTextField(
                  key: ValueKey("textItemName$at"),
                  label: "Called",
                  value: item.name,
                  hint: item.isIcon ? "Picture" : "the words",
                  width: 200,
                  onChanged: (v) => put(item.copyWith(name: v), live: true),
                  onCommit: commit,
                ),
                if (!item.isIcon) ...[
                  CanvasTextField(
                    key: ValueKey("textItemWords$at"),
                    label: "Words",
                    value: item.text,
                    maxLines: 3,
                    width: 200,
                    onChanged: (v) => put(item.copyWith(text: v), live: true),
                    onCommit: commit,
                  ),
                  CanvasSegmented<TextCase>(
                    key: const ValueKey("pieceCase"),
                    label: "Case",
                    value: item.spec.textCase,
                    options: const [
                      (TextCase.none, "As typed"),
                      (TextCase.upper, "UPPER"),
                      (TextCase.lower, "lower"),
                      (TextCase.title, "Title"),
                    ],
                    onChanged: (v) => t.now(item.spec.copyWith(textCase: v)),
                  ),
                ],
              ]),
          if (item.isIcon)
            _pictureRow(context, e, at, item, write, begin, commit),
        ]),
    section(e, "look",
        glyph: SectionGlyph.look,
        icon: Icons.palette_outlined,
        title: "Look",
        summary: [
          if (!item.isIcon) typeSummary(item.spec),
          if (_looksSaid(e, {item.id}) case var l when l.isNotEmpty) l,
        ].join(" · "),
        initiallyOpen: true,
        children: [
          if (!item.isIcon)
            CanvasControlGroup(
                key: const ValueKey("pieceLetters"),
                label: "Letters",
                rule: false,
                children: typeLetters(t,
                    vertical: false, justify: false, textCase: false)),
          CanvasControlGroup(
              key: const ValueKey("pieceBox"),
              label: "Box behind it",
              rule: false,
              children: _pieceBoxBits(e, at, item, write, begin, commit)),
          LooksGroup(
              key: const ValueKey("textLooksPiece"),
              controller: controller,
              element: e,
              layer: item.id,
              title: "Looks on this piece"),
          if (whole.isNotEmpty)
            CanvasStateNote(
                "The whole text also has $whole, over this piece "
                "too.",
                action: "On its words",
                onAction: () => controller.pickTextLayer(e.id, null)),
        ]),
    section(e, "layout",
        glyph: SectionGlyph.layout,
        icon: Icons.open_with,
        title: "Layout",
        summary: "${item.slot.label} · gap ${item.gap.round()}",
        children: [
          CanvasControlGroup(
              key: const ValueKey("piecePlace"),
              label: "Where",
              hideCaption: true,
              rule: false,
              children: [
                panelRow([
                  cell(
                      CanvasSlotPicker(
                          key: ValueKey("textItemSlot$at"),
                          value: item.slot,
                          onChanged: (s) => put(item.copyWith(slot: s))),
                      width: 86),
                  cell(Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(item.slot.label,
                        style: const TextStyle(fontSize: 12)),
                  )),
                ]),
                panelRow([
                  cell(CanvasNumberField(
                    key: ValueKey("textItemGap$at"),
                    label: "Gap",
                    value: item.gap,
                    min: -400,
                    max: 400,
                    width: 56,
                    onChanged: (v) => put(item.copyWith(gap: v), live: true),
                    onCommit: commit,
                  )),
                  cell(CanvasNumberField(
                    key: ValueKey("textItemSide$at"),
                    // Both ways round from one number: away from the edge
                    // its place holds it to, or back past it.
                    label: "Left/right",
                    value: item.side,
                    min: -2000,
                    max: 2000,
                    width: 56,
                    onChanged: (v) => put(item.copyWith(side: v), live: true),
                    onCommit: commit,
                  )),
                ]),
                const CanvasHint("Gap is the room from the box edge its place "
                    "holds it to, or from the piece before it there. Below "
                    "nought it sits outside the box."),
                if (!item.isIcon && item.slot.down == VerticalAlignSpec.middle)
                  _middleSlotHint,
              ]),
        ]),
    section(e, "motion",
        glyph: SectionGlyph.motion,
        icon: Icons.animation,
        title: "Motion",
        summary: "With the whole text",
        children: [
          MotionSummary(
              controller: controller,
              element: e,
              note: "A piece comes and goes with the whole text. To move it "
                  "on its own, animate its looks in the Chain, or make it an "
                  "element of its own."),
        ]),
    section(e, "more",
        glyph: SectionGlyph.more,
        icon: Icons.more_horiz,
        title: "More",
        summary: "Remove",
        children: [
          CanvasControlGroup(
              key: const ValueKey("pieceMore"),
              label: "More",
              hideCaption: true,
              rule: false,
              children: [
                CanvasTextButton(
                  key: const ValueKey("pieceRemove"),
                  label: "Remove this piece",
                  grow: false,
                  onPressed: item.locked
                      ? null
                      : () {
                          begin();
                          write(e.copyWith(items: [
                            for (var (i, it) in e.items.indexed)
                              if (i != at) it,
                          ]));
                          commit();
                          controller.pickTextLayer(e.id, null);
                        },
                ),
              ]),
        ]),
  ];
}

/// textWordsCard is where a text element's words come from and how they sit
/// in its box -- sized to fit it, read from a document, set around what
/// overlaps it -- at the foot of its Position section.
Widget textWordsCard(
    BuildContext context,
    CanvasController controller,
    TextElement e,
    SettingsWrite write,
    VoidCallback begin,
    VoidCallback commit) {
  void now(TextElement next) {
    begin();
    write(next);
    commit();
  }

  // Where the words come from and how they are set: three switches, with
  // whatever each needs underneath. No Content field: the words are typed
  // on the canvas, in their box, at their size and face (see
  // CanvasTextEditor).
  return CanvasControlGroup(
      key: const ValueKey("textWords"),
      label: "Words",
      help: "Where the words come from and how they sit in the box: sized "
          "to fill it, read from a document in the library, or set around "
          "whatever overlaps it.",
      rule: false,
      children: [
        CanvasToggle(
          label: "Fit to box",
          value: e.autoSize,
          onChanged: (v) => now(e.copyWith(autoSize: v)),
        ),
        // Words of this shape's own, for a document laid out for several:
        // scaling cannot do it, since a headline of two lines across a banner
        // takes four down a feed, and the answer is fewer words. Off, the
        // element says the same everywhere and a typo is fixed once.
        if (controller.document.targets.length > 1)
          CanvasToggle(
            key: const ValueKey("textOwnWordsHere"),
            label: "Own words here",
            value: e.base.ownText,
            onChanged: (v) => now(e.withBase(ownText: v) as TextElement),
          ),
        // Words from the Writing library rather than typed on the canvas,
        // beside Fit to box: both are where the words and their size come
        // from. Not on a box being flowed into: its words belong to the box in
        // front of it, so a document chosen here would never be seen.
        if (flowSourceOf(e, controller.document) == null)
          CanvasToggle(
            key: const ValueKey("textFromDocument"),
            label: "From document",
            value: e.document.on,
            onChanged: (v) async {
              if (!v) {
                // Back to what was typed here before the document took the words
                // over; otherwise the switch would be off and the document's words
                // still showing, with no way back.
                now(e.copyWith(
                    text: e.document.wasText.isEmpty
                        ? e.text
                        : e.document.wasText,
                    document: const TextDocumentRef(),
                    documentParts: const []));
                return;
              }
              var picked = await pickLibraryDocument(context);
              var fresh = freshOf(controller, e);
              if (picked == null || fresh == null) return;
              now(fresh.copyWith(
                  document: picked.copyWith(wasText: fresh.text),
                  documentParts: const []));
              await refreshTextDocuments(controller);
            },
          ),
        if (e.document.on) ...[
          CanvasIconButton(
            key: const ValueKey("textDocumentPick"),
            icon: Icons.description_outlined,
            tooltip: "Choose another document",
            onPressed: () async {
              var picked = await pickLibraryDocument(context);
              var fresh = freshOf(controller, e);
              if (picked == null || fresh == null) return;
              // The remembered words are the element's own, not the last
              // document's, so changing the document leaves them alone.
              now(fresh.copyWith(
                  document: fresh.document
                      .copyWith(folder: picked.folder, name: picked.name),
                  documentParts: const []));
              await refreshTextDocuments(controller);
            },
          ),
          CanvasReadout(label: "Document", value: e.document.says),
          CanvasToggle(
            key: const ValueKey("textDocumentMarkdown"),
            label: "Markdown",
            value: e.document.markdown,
            onChanged: (v) async {
              now(e.copyWith(document: e.document.copyWith(markdown: v)));
              await refreshTextDocuments(controller);
            },
          ),
          const CanvasHint(
              "The words come from the library and are read again every "
              "few seconds, so editing the document changes the canvas. "
              "With Markdown off they arrive as plain text — every mark "
              "stripped, all of the styling from the settings here. With "
              "it on, only the pieces switched on are honoured; the rest "
              "are still stripped, because a headline reading \"## Title\" "
              "is not markdown being ignored, it is markdown showing."),
        ],
        // Words set around whatever overlaps the box: the same kind of
        // question as the other two, how these words are laid out.
        CanvasToggle(
          key: const ValueKey("textWrap"),
          label: "Wrap text",
          value: e.wrap.on,
          onChanged: (v) => now(e.copyWith(wrap: e.wrap.copyWith(on: v))),
        ),
        if (e.wrap.on) ...[
          const CanvasLineBreak(),
          CanvasNumberField(
            label: "Space",
            value: e.wrap.gap,
            min: 0,
            max: 400,
            decimals: 0,
            width: 62,
            onChanged: (v) {
              begin();
              write(e.copyWith(wrap: e.wrap.copyWith(gap: v)));
            },
            onCommit: commit,
          ),
          CanvasDropdown<WrapSide>(
            key: const ValueKey("textWrapSide"),
            label: "Words go",
            value: e.wrap.side,
            width: 132,
            options: [for (var s in WrapSide.values) (s, s.label)],
            onChanged: (v) => now(e.copyWith(wrap: e.wrap.copyWith(side: v))),
          ),
          const CanvasHint(
              "The words are set line by line around every visible "
              "element that overlaps this box, leaving Space between "
              "them. Both sides fills the room either side of something "
              "narrow; Left or Right keeps the words in one block beside "
              "it. Anything that covers the box from top to bottom is "
              "left out — that is a background, and a paragraph cannot go "
              "around it."),
        ],
      ]);
}

/// textStyleCard is the document's named text styles, for [e]: set it in
/// one, make its type one, or change the one it is in. Under its Presets,
/// being the other way a text's look is kept to use again.
Widget textStyleCard(CanvasController controller, TextElement e) {
  var styles = controller.textStyles;
  var styled = styles.any((t) => t.name == e.style);
  return CanvasControlGroup(
    key: const ValueKey("textStyle"),
    label: "Text style",
    help: "The document's named styles. Set this text in one, make "
        "its type a new one, or change the one it is in -- which "
        "changes every text set in it.",
    rule: false,
    children: [
      if (styles.isNotEmpty)
        CanvasDropdown<String>(
          key: const ValueKey("textStylePick"),
          label: "Style",
          value: styled ? e.style : "",
          width: 120,
          options: [
            ("", "Its own"),
            for (var t in styles) (t.name, t.name),
          ],
          onChanged: (v) => controller.useTextStyle(e.id, v),
        ),
      // In words: under the presets, an icon alone reads as a second way of
      // saving a preset.
      CanvasTextButton(
        key: const ValueKey("textStyleSave"),
        icon: Icons.bookmark_add_outlined,
        label: "Make this text's type a style",
        onPressed: () => controller.saveTextStyle(e),
      ),
      if (styled) ...[
        CanvasIconButton(
          key: const ValueKey("textStyleUpdate"),
          icon: Icons.sync,
          tooltip: "Change the style to this text's type -- every text in "
              "\"${e.style}\" changes with it",
          onPressed: () => controller.updateTextStyle(e.style, e.textSpec),
        ),
        CanvasTextField(
          key: const ValueKey("textStyleName"),
          label: "Name",
          value: e.style,
          width: 96,
          onChanged: (v) {
            controller.beginInteraction();
            controller.renameTextStyle(e.style, v, transient: true);
          },
          onCommit: controller.endInteraction,
        ),
        CanvasIconButton(
          key: const ValueKey("textStyleRemove"),
          icon: Icons.bookmark_remove_outlined,
          tooltip: "Forget the style; its texts keep their type",
          onPressed: () => controller.removeTextStyle(e.style),
        ),
      ],
    ],
  );
}

/// _markdownSection is how each piece of a document's markdown is drawn:
/// a look per piece, not a switch, since a poster's heading and a report's
/// differ in size, weight, face and colour. Everything is an override:
/// left alone, a piece follows the element's own type settings.
Widget _markdownSection(CanvasController controller, TextElement e,
    SettingsWrite write, VoidCallback begin, VoidCallback commit) {
  var allow = e.document.allow;

  Future<void> set(MarkdownKind kind, MarkdownLook look) async {
    begin();
    write(e.copyWith(
        document: e.document.copyWith(allow: allow.withLook(kind, look))));
    commit();
    // The document is read again, because what the marks mean has changed.
    await refreshTextDocuments(controller);
  }

  var on = [
    for (var k in MarkdownKind.values)
      if (allow.allows(k)) k.label
  ];

  return CanvasExpander(
    label: "Markdown",
    remember: "textMarkdown",
    trailing: on.isEmpty ? "None" : "${on.length}",
    children: [
      const CanvasHint(
          "Each piece of markdown the document uses, and how it is drawn "
          "here. Switched on and left alone, a piece follows the type "
          "settings above — so changing the face or the colour of the "
          "element changes its headings with it. Anything switched off is "
          "stripped rather than shown: a headline reading \"## Title\" is not "
          "markdown being ignored, it is markdown showing."),
      for (var kind in MarkdownKind.values)
        CanvasControlGroup(label: kind.label, children: [
          CanvasToggle(
            key: ValueKey("markdown${kind.name}"),
            label: "Honour it",
            value: allow.allows(kind),
            onChanged: (v) => set(kind, allow.lookFor(kind).copyWith(on: v)),
          ),
          if (allow.allows(kind)) ...[
            CanvasNumberField(
              label: "Size",
              value: allow.lookFor(kind).scale ?? kind.scale,
              min: 0.1,
              max: 8,
              decimals: 2,
              width: 62,
              onChanged: (v) {
                begin();
                write(e.copyWith(
                    document: e.document.copyWith(
                        allow: allow.withLook(
                            kind, allow.lookFor(kind).copyWith(scale: v)))));
              },
              onCommit: () {
                commit();
                refreshTextDocuments(controller);
              },
            ),
            CanvasColorButton(
              label: "Colour",
              color:
                  allow.lookFor(kind).color ?? kind.color ?? e.textSpec.color,
              onChanged: (c) =>
                  set(kind, allow.lookFor(kind).copyWith(color: c)),
            ),
            CanvasNumberField(
              label: "Weight",
              value: (allow.lookFor(kind).weight ??
                      kind.weight ??
                      e.textSpec.weight)
                  .toDouble(),
              min: 100,
              max: 900,
              decimals: 0,
              width: 62,
              onChanged: (v) {
                begin();
                write(e.copyWith(
                    document: e.document.copyWith(
                        allow: allow.withLook(
                            kind,
                            allow
                                .lookFor(kind)
                                .copyWith(weight: (v / 100).round() * 100)))));
              },
              onCommit: () {
                commit();
                refreshTextDocuments(controller);
              },
            ),
            CanvasToggle(
              label: "Italic",
              value: allow.lookFor(kind).italic ?? kind.slanted,
              onChanged: (v) =>
                  set(kind, allow.lookFor(kind).copyWith(italic: v)),
            ),
            CanvasToggle(
              label: "Underline",
              value: allow.lookFor(kind).underline ?? kind.underlined,
              onChanged: (v) =>
                  set(kind, allow.lookFor(kind).copyWith(underline: v)),
            ),
            CanvasDropdown<String>(
              label: "Face",
              value: allow.lookFor(kind).family ?? "",
              width: 132,
              options: [
                ("", "Same as the text"),
                for (var f in canvasFonts) (f, f),
              ],
              onChanged: (v) => set(
                  kind,
                  v.isEmpty
                      ? allow.lookFor(kind).copyWith(clearFamily: true)
                      : allow.lookFor(kind).copyWith(family: v)),
            ),
          ],
        ]),
    ],
  );
}

/// _partsSection is "these words, not the others": a list of ranges, each
/// with what is different about it. Its own section because it is neither
/// animation nor type but a fact about some words, and the same ranges are
/// what an echo or an animation is pointed at.
Widget _partsSection(TextElement e, SettingsWrite write, VoidCallback begin,
    VoidCallback commit) {
  void set(List<TextPart> parts) {
    begin();
    write(e.copyWith(parts: parts));
    commit();
  }

  // The row is there before anything has been added, in its own default
  // state, and setting anything on it adds it: no plus to press first.
  var shown = e.parts.isEmpty ? const [TextPart()] : e.parts;

  List<TextPart> replacing(int index, TextPart part) => [
        for (var i = 0; i < shown.length; i++) i == index ? part : shown[i],
      ];

  return CanvasExpander(
    label: "Parts of the text",
    remember: "textParts",
    trailing: e.parts.isEmpty ? null : "${e.parts.length}",
    children: [
      const CanvasHint(
          "A part is some of the words — the sixth one, the first five, the "
          "tenth to the end — and what is different about them. Counted from "
          "one, and \"to\" left at nothing means to the end, so a part still "
          "means what it said after the words are edited."),
      for (var (i, part) in shown.indexed)
        CanvasControlGroup(label: part.says, children: [
          CanvasDropdown<TextUnit>(
            label: "Counting",
            value: part.unit,
            width: 118,
            options: [for (var u in TextUnit.values) (u, u.label)],
            onChanged: (v) => set(replacing(i, part.copyWith(unit: v))),
          ),
          CanvasNumberField(
            label: "From",
            value: part.from.toDouble(),
            min: 1,
            max: 9999,
            decimals: 0,
            width: 56,
            onChanged: (v) {
              begin();
              write(e.copyWith(
                  parts: replacing(i, part.copyWith(from: v.round()))));
            },
            onCommit: commit,
          ),
          CanvasNumberField(
            label: "To",
            value: part.to.toDouble(),
            min: 0,
            max: 9999,
            decimals: 0,
            width: 56,
            onChanged: (v) {
              begin();
              write(e.copyWith(
                  parts: replacing(i, part.copyWith(to: v.round()))));
            },
            onCommit: commit,
          ),
          CanvasColorButton(
            label: "Colour",
            color: part.color ?? e.textSpec.color,
            onChanged: (c) => set(replacing(i, part.copyWith(color: c))),
          ),
          // Icons, not switches with words: five words in a row is a column.
          // The words are on the tooltips.
          CanvasIconButton(
            key: ValueKey("partBold$i"),
            icon: Icons.format_bold,
            tooltip: "Bold",
            active: (part.weight ?? e.textSpec.weight) >= 600,
            onPressed: () => set(replacing(
                i,
                part.copyWith(
                    weight: (part.weight ?? e.textSpec.weight) >= 600
                        ? 400
                        : 700))),
          ),
          CanvasIconButton(
            key: ValueKey("partItalic$i"),
            icon: Icons.format_italic,
            tooltip: "Italic",
            active: part.italic ?? e.textSpec.italic,
            onPressed: () => set(replacing(
                i, part.copyWith(italic: !(part.italic ?? e.textSpec.italic)))),
          ),
          // An outline on these words alone: heavier, another colour or, at
          // nothing, none inside a headline that otherwise has one.
          CanvasIconButton(
            key: ValueKey("partOutline$i"),
            icon: Icons.font_download_outlined,
            tooltip: "Outline these words",
            active: part.outlineWidth != null,
            onPressed: () => set(replacing(
                i,
                part.outlineWidth == null
                    ? part.copyWith(
                        outlineWidth: e.textSpec.outlineWidth > 0
                            ? e.textSpec.outlineWidth
                            : 2)
                    : part.copyWith(clearOutline: true))),
          ),
          if (part.outlineWidth != null) ...[
            CanvasNumberField(
              label: "Amount",
              value: part.outlineWidth!,
              min: 0,
              max: 40,
              decimals: 1,
              width: 58,
              onChanged: (v) {
                begin();
                write(e.copyWith(
                    parts: replacing(i, part.copyWith(outlineWidth: v))));
              },
              onCommit: commit,
            ),
            CanvasColorButton(
              label: "Outline colour",
              color: part.outlineColor ?? e.textSpec.outlineColor,
              onChanged: (c) =>
                  set(replacing(i, part.copyWith(outlineColor: c))),
            ),
          ],
          // The two marks, which a part has and the element has as well --
          // written once, in _markBits, so they cannot drift apart.
          ..._markBits(
            highlight: part.highlight,
            underline: part.underline,
            textColor: part.color ?? e.textSpec.color,
            keyPrefix: "part$i",
            icons: true,
            setHighlight: (h) => set(replacing(
                i,
                h == null
                    ? part.copyWith(clearHighlight: true)
                    : part.copyWith(highlight: h))),
            setUnderline: (u) => set(replacing(
                i,
                u == null
                    ? part.copyWith(clearUnderline: true)
                    : part.copyWith(underline: u))),
            liveHighlight: (h) {
              begin();
              write(
                  e.copyWith(parts: replacing(i, part.copyWith(highlight: h))));
            },
            liveUnderline: (u) {
              begin();
              write(
                  e.copyWith(parts: replacing(i, part.copyWith(underline: u))));
            },
            done: commit,
          ),
          // This part's own arrival, at its own moment, not the element's
          // animation pointed here: one word animated lands after its line.
          const CanvasLineBreak(),
          CanvasDropdown<TextAnimationFamily?>(
            key: ValueKey("partAnimationFamily$i"),
            label: "Arrives",
            value: part.animation.on ? part.animation.preset.family : null,
            width: 128,
            options: [
              (null, "With the rest"),
              for (var family in TextAnimationFamily.values)
                (family, family.label),
            ],
            onChanged: (family) => set(replacing(
                i,
                part.copyWith(
                    animation: _partPreset(
                        part.animation,
                        family == null
                            ? TextAnimationPreset.none
                            : TextAnimationPreset.inFamily(family).first)))),
          ),
          if (part.animation.on) ...[
            CanvasDropdown<TextAnimationPreset>(
              key: ValueKey("partAnimationPreset$i"),
              label: "Which",
              value: part.animation.preset,
              width: 168,
              options: [
                for (var preset in TextAnimationPreset.inFamily(
                    part.animation.preset.family))
                  (preset, preset.label),
              ],
              onChanged: (v) => set(replacing(
                  i, part.copyWith(animation: _partPreset(part.animation, v)))),
            ),
            CanvasNumberField(
              label: "Offset",
              value: part.animation.offset.toDouble(),
              min: -600,
              max: 600,
              decimals: 0,
              width: 62,
              onChanged: (v) {
                begin();
                write(e.copyWith(
                    parts: replacing(
                        i,
                        part.copyWith(
                            animation:
                                part.animation.copyWith(offset: v.round())))));
              },
              onCommit: commit,
            ),
            CanvasNumberField(
              label: "Length",
              value: part.animation.length.toDouble(),
              min: 0,
              max: 3600,
              decimals: 0,
              width: 62,
              onChanged: (v) {
                begin();
                write(e.copyWith(
                    parts: replacing(
                        i,
                        part.copyWith(
                            animation:
                                part.animation.copyWith(length: v.round())))));
              },
              onCommit: commit,
            ),
            const CanvasHint(
                "Offset is how many frames after the element's own arrival "
                "this one starts — nothing lands them together, a few frames "
                "makes the word land after the line it is in, and a negative "
                "number brings it forward. Length is how long it takes; "
                "nothing means as long as the arrival."),
          ],
          // The mark's own timing, on a line of its own: it is a second
          // arrival (the word lands, then is underlined).
          if (part.highlight != null || part.underline != null) ...[
            const CanvasLineBreak(),
            CanvasNumberField(
              label: "Mark offset",
              value: part.animation.markOffset.toDouble(),
              min: -600,
              max: 600,
              decimals: 0,
              width: 62,
              onChanged: (v) {
                begin();
                write(e.copyWith(
                    parts: replacing(
                        i,
                        part.copyWith(
                            animation: part.animation
                                .copyWith(markOffset: v.round())))));
              },
              onCommit: commit,
            ),
            CanvasNumberField(
              label: "Mark length",
              value: part.animation.markLength.toDouble(),
              min: 0,
              max: 3600,
              decimals: 0,
              width: 62,
              onChanged: (v) {
                begin();
                write(e.copyWith(
                    parts: replacing(
                        i,
                        part.copyWith(
                            animation: part.animation
                                .copyWith(markLength: v.round())))));
              },
              onCommit: commit,
            ),
            // After the two numbers it turns on, so it does not move between one
            // state and the other, and last, as the switch on the end of the row.
            CanvasToggle(
              label: "Draw the mark on",
              value: part.animation.marks,
              onChanged: (v) => set(replacing(i,
                  part.copyWith(animation: part.animation.copyWith(marks: v)))),
            ),
            const CanvasHint(
                "Off, the highlight or underline is simply there. On, it is "
                "drawn across the words — after them by whatever the mark's "
                "own offset says, since the usual thing is a word that "
                "arrives and then gets underlined."),
          ],
          // The rest of the paragraph's own animation settings (an echo's
          // copies, a drawn mark's look, the timing): all of them, not a few.
          if (part.animation.on)
            ..._animationBits(
              part.animation.asAnimation,
              textColor: part.color ?? e.textSpec.color,
              live: (next) {
                begin();
                write(e.copyWith(
                    parts: replacing(
                        i,
                        part.copyWith(
                            animation: part.animation.fromAnimation(next)))));
              },
              done: commit,
            ),
          const CanvasLineBreak(),
          if (e.parts.isNotEmpty)
            CanvasIconButton(
              icon: Icons.delete_outline,
              tooltip: "Remove this part",
              onPressed: () => set([
                for (var j = 0; j < e.parts.length; j++)
                  if (j != i) e.parts[j],
              ]),
            ),
        ]),
      CanvasControlGroup(label: "Add", hideCaption: true, children: [
        CanvasIconButton(
          key: const ValueKey("addTextPart"),
          icon: Icons.add,
          tooltip: "Pick out some of the words",
          onPressed: () => set([...e.parts, const TextPart()]),
        ),
      ]),
    ],
  );
}

/// _partPreset chooses a preset for a part, and the curve it was designed
/// around with it. See TextAnimationPreset.wants: a bounce played with the
/// ordinary ease-out is a slide with a misleading name.
TextPartAnimation _partPreset(
        TextPartAnimation animation, TextAnimationPreset preset) =>
    animation.copyWith(preset: preset, ease: preset.wants);

/// _animationBits are the settings that depend on which preset was chosen:
/// what a drawn mark looks like, how an echo's copies are arranged, and the
/// timing. Shared by the element's own arrival and every part with its own.
/// [live] is handed the edited animation and writes it wherever it belongs;
/// [done] commits, so a number field drags as one undo step.
List<Widget> _animationBits(
  TextAnimation a, {
  required Color textColor,
  required void Function(TextAnimation) live,
  required VoidCallback done,
  List<Widget> timingFirst = const [],
  List<Widget> timingLast = const [],
  String timingLabel = "Timing",
  bool timing = true,
}) {
  void now(TextAnimation next) {
    live(next);
    done();
  }

  return [
    // A destruction is an exit, said here as in a shape's panel: somebody
    // looking for one looks in the arrival list.
    if (a.cuts)
      ...effectBits(a.effect, a.scatters,
          (next) => now(a.copyWith(effect: next)), done, done,
          live: (next) => live(a.copyWith(effect: next))),
    // Draw the outline writes what is on the page and makes nothing up:
    // a stroke where the type has one, and the words where it has not.
    // Without this the preset looks broken on type with no outline.
    if (a.preset == TextAnimationPreset.strokeOn ||
        a.exit == TextAnimationPreset.strokeOn)
      // What a drawn mark looks like: an underline's line, a highlight's
      // band; only where something is drawn.
      if (a.draws)
        CanvasControlGroup(label: "The mark", children: [
          CanvasColorButton(
            label: "Colour",
            color: a.draw.color ?? textColor,
            onChanged: (c) => now(a.copyWith(draw: a.draw.copyWith(color: c))),
          ),
          CanvasDropdown<TextDrawStart>(
            key: const ValueKey("textDrawStart"),
            label: "The words are",
            value: a.draw.start,
            width: 148,
            options: [for (var s in TextDrawStart.values) (s, s.label)],
            onChanged: (v) => now(a.copyWith(draw: a.draw.copyWith(start: v))),
          ),
          const CanvasLineBreak(),
          // The room round the words is a band's and a line's; a stroke follows
          // the letterform and has nowhere to put it.
          if (a.preset != TextAnimationPreset.strokeOn) ...[
            // One field for all four sides, and the four on their own under it:
            // a little air round the letters reads as a highlighter.
            CanvasNumberField(
              label: "Padding",
              value: a.draw.evenPad ?? 0,
              min: 0,
              max: 200,
              decimals: 0,
              width: 62,
              onChanged: (v) {
                live(a.copyWith(draw: a.draw.withEvenPad(v)));
              },
              onCommit: done,
            ),
            for (var (name, at, set)
                in <(String, double, TextDrawSpec Function(double))>[
              ("Left", a.draw.padLeft, (v) => a.draw.copyWith(padLeft: v)),
              ("Top", a.draw.padTop, (v) => a.draw.copyWith(padTop: v)),
              ("Right", a.draw.padRight, (v) => a.draw.copyWith(padRight: v)),
              (
                "Bottom",
                a.draw.padBottom,
                (v) => a.draw.copyWith(padBottom: v)
              ),
            ])
              CanvasNumberField(
                label: name,
                value: at,
                min: 0,
                max: 200,
                decimals: 0,
                width: 56,
                onChanged: (v) {
                  live(a.copyWith(draw: set(v)));
                },
                onCommit: done,
              ),
            // A band's corners, the same setting a part's own highlight has, so
            // the two are the same mark.
            if (a.preset == TextAnimationPreset.highlight)
              CanvasNumberField(
                key: const ValueKey("textMarkRadius"),
                label: "Corners",
                value: a.draw.radius,
                min: 0,
                max: 200,
                decimals: 0,
                width: 62,
                onChanged: (v) {
                  live(a.copyWith(draw: a.draw.copyWith(radius: v)));
                },
                onCommit: done,
              ),
          ],
        ]),
    // How the copies of an echo are arranged: how many, how far apart, how
    // much quieter each one is, and whether they shrink away.
    if (a.echoes)
      CanvasControlGroup(label: "The copies", children: [
        CanvasNumberField(
          label: "How many",
          value: a.echo.copies.toDouble(),
          min: 1,
          max: 24,
          decimals: 0,
          width: 56,
          onChanged: (v) {
            live(a.copyWith(echo: a.echo.copyWith(copies: v.round())));
          },
          onCommit: done,
        ),
        CanvasNumberField(
          label: "Apart",
          value: a.echo.spacing,
          min: 0.05,
          max: 8,
          decimals: 2,
          width: 62,
          onChanged: (v) {
            live(a.copyWith(echo: a.echo.copyWith(spacing: v)));
          },
          onCommit: done,
        ),
        CanvasNumberField(
          label: "Fade",
          value: a.echo.fade,
          min: 0.05,
          max: 1,
          decimals: 2,
          width: 62,
          onChanged: (v) {
            live(a.copyWith(echo: a.echo.copyWith(fade: v)));
          },
          onCommit: done,
        ),
        CanvasNumberField(
          label: "Shrink",
          value: a.echo.shrink,
          min: 0.2,
          max: 1,
          decimals: 2,
          width: 62,
          onChanged: (v) {
            live(a.copyWith(echo: a.echo.copyWith(shrink: v)));
          },
          onCommit: done,
        ),
        CanvasToggle(
          label: "Resolves",
          value: a.echo.resolve,
          onChanged: (v) => now(a.copyWith(echo: a.echo.copyWith(resolve: v))),
        ),
      ]),
    if (timing && (a.on || a.closes || timingLast.isNotEmpty))
      CanvasControlGroup(label: timingLabel, children: [
        if (a.on || a.closes) ...[
          // Whatever the caller wants first: the element's own Length, which a
          // part does not use, having an offset and a length of its own.
          ...timingFirst,
          if (a.preset.staggers || a.exit.staggers)
            CanvasNumberField(
              label: "Gap",
              min: 0,
              max: 4,
              decimals: 2,
              width: 62,
              value: a.gap,
              onChanged: (v) {
                live(a.copyWith(gap: v));
              },
              onCommit: done,
            ),
          // Where a scaling preset starts from, as in _animationCards.
          if (a.scales)
            CanvasNumberField(
              label: "From size",
              min: 0,
              max: 8,
              decimals: 2,
              width: 66,
              value: a.scale > 0 ? a.scale : a.preset.from,
              onChanged: (v) {
                live(a.copyWith(scale: v));
              },
              onCommit: done,
            ),
          easeDropdown<ChartEase>(
            label: "End curve",
            value: a.ease,
            values: ChartEase.values,
            name: (c) => c.label,
            curve: (c) => c.apply,
            onChanged: (v) {
              now(a.copyWith(ease: v));
            },
          ),
        ],
        if (timingLast.isNotEmpty) ...[
          if (a.on || a.closes) const CanvasLineBreak(),
          ...timingLast,
        ],
      ]),
  ];
}

/// _markBits are a highlight and an underline: the two marks simply there
/// on some words, as opposed to one an animation draws. Written once, shown
/// for the element (every word) and for a part (a few).
List<Widget> _markBits({
  required PartHighlight? highlight,
  required PartUnderline? underline,
  required Color textColor,
  required String keyPrefix,
  required void Function(PartHighlight?) setHighlight,
  required void Function(PartUnderline?) setUnderline,
  required void Function(PartHighlight) liveHighlight,
  required void Function(PartUnderline) liveUnderline,
  required VoidCallback done,

  /// icons draws the two switches as buttons rather than as words, for a
  /// part's row, which carries five of them.
  bool icons = false,
}) {
  return [
    // A mark simply there, not drawn on by an animation. Off until asked
    // for: most parts are a colour and nothing else.
    if (icons)
      CanvasIconButton(
        key: ValueKey("${keyPrefix}HighlightOn"),
        icon: Icons.format_color_fill,
        tooltip: "Highlight these words",
        active: highlight != null,
        onPressed: () =>
            setHighlight(highlight == null ? const PartHighlight() : null),
      )
    else
      CanvasToggle(
        label: "Highlight",
        value: highlight != null,
        onChanged: (v) => setHighlight(v ? const PartHighlight() : null),
      ),
    if (icons)
      CanvasIconButton(
        key: ValueKey("${keyPrefix}UnderlineOn"),
        icon: Icons.format_underlined,
        tooltip: "Underline these words",
        active: underline != null,
        onPressed: () =>
            setUnderline(underline == null ? const PartUnderline() : null),
      )
    else
      CanvasToggle(
        label: "Underline",
        value: underline != null,
        onChanged: (v) => setUnderline(v ? const PartUnderline() : null),
      ),
    if (highlight != null) ...[
      const CanvasLineBreak(),
      CanvasColorButton(
        label: "Highlight",
        color: highlight.color,
        gradient: highlight.fade,
        onChanged: (c) => setHighlight(highlight.copyWith(color: c)),
        onGradientChanged: (g) => setHighlight(g == null
            ? highlight.copyWith(flat: true)
            : highlight.copyWith(fade: g)),
      ),
      // One field for all four sides, and the four on their own under
      // it, as the drawn mark's padding is.
      CanvasNumberField(
        label: "Padding",
        value: highlight.evenPad ?? 0,
        min: 0,
        max: 200,
        decimals: 0,
        width: 62,
        onChanged: (v) {
          liveHighlight(highlight.withEvenPad(v));
        },
        onCommit: done,
      ),
      for (var (name, at, make)
          in <(String, double, PartHighlight Function(double))>[
        ("Left", highlight.padLeft, (v) => highlight.copyWith(padLeft: v)),
        ("Top", highlight.padTop, (v) => highlight.copyWith(padTop: v)),
        ("Right", highlight.padRight, (v) => highlight.copyWith(padRight: v)),
        (
          "Bottom",
          highlight.padBottom,
          (v) => highlight.copyWith(padBottom: v)
        ),
      ])
        CanvasNumberField(
          label: name,
          value: at,
          min: 0,
          max: 200,
          decimals: 0,
          width: 56,
          onChanged: (v) {
            liveHighlight(make(v));
          },
          onCommit: done,
        ),
      CanvasNumberField(
        label: "Corners",
        value: highlight.radius,
        min: 0,
        max: 200,
        decimals: 0,
        width: 62,
        onChanged: (v) {
          liveHighlight(highlight.copyWith(radius: v));
        },
        onCommit: done,
      ),
    ],
    if (underline != null) ...[
      const CanvasLineBreak(),
      CanvasDropdown<PartLineStyle>(
        key: ValueKey("${keyPrefix}UnderlineStyle"),
        label: "Line",
        value: underline.style,
        width: 130,
        options: [for (var v in PartLineStyle.values) (v, v.label)],
        onChanged: (v) => setUnderline(underline.copyWith(style: v)),
      ),
      CanvasColorButton(
        label: "Line colour",
        color: underline.color ?? textColor,
        gradient: underline.fade,
        onChanged: (c) => setUnderline(underline.copyWith(color: c)),
        onGradientChanged: (g) => setUnderline(g == null
            ? underline.copyWith(flat: true)
            : underline.copyWith(fade: g)),
      ),
      CanvasNumberField(
        label: "Width",
        value: underline.width,
        min: 0.5,
        max: 60,
        decimals: 1,
        width: 58,
        onChanged: (v) {
          liveUnderline(underline.copyWith(width: v));
        },
        onCommit: done,
      ),
      CanvasNumberField(
        label: "Away",
        value: underline.away,
        min: -40,
        max: 120,
        decimals: 0,
        width: 58,
        onChanged: (v) {
          liveUnderline(underline.copyWith(away: v));
        },
        onCommit: done,
      ),
      const CanvasHint(
          "The last four line styles are drawn rather than ruled: they "
          "wander, lean and overshoot the last letter the way a line "
          "drawn by hand does. Marker is a brush — thick in the middle "
          "and tapered at both ends. Width sets how heavy the line is, "
          "and Away how far under the letters it sits."),
    ],
  ];
}

/// _middleSlotHint is why a block in a middle slot seems to move as its
/// words change: a middle slot centres the stack, so half of what the
/// words lose is given back at the top. A slot shared with the words above
/// holds the block under them.
const _middleSlotHint = CanvasHint(
    "A middle slot keeps this block centred, and the gap moves the whole "
    "stack from there — so taking words out lets it settle back down, which "
    "reads as the gap growing. For a fixed distance under the words above "
    "it, give it the same slot as them: blocks in one slot stack, each held "
    "its own gap below the one before.");

/// _placeBits are the controls every piece has behind its button, words or
/// a picture: where it sits, and how much room it keeps.
List<Widget> _placeBits(TextElement e, int at, TextItem item,
    SettingsWrite write, VoidCallback begin, VoidCallback commit,
    {bool place = true, bool box = true}) {
  void put(TextItem next, {bool live = false}) {
    begin();
    write(e.copyWith(items: [
      for (var (i, it) in e.items.indexed) i == at ? next : it,
    ]));
    if (!live) commit();
  }

  return [
    if (place) ...[
      // What to call this row; otherwise the caption is what the piece says,
      // which names every picture "Picture".
      CanvasTextField(
        key: ValueKey("textItemName$at"),
        label: "Called",
        value: item.name,
        hint: item.isIcon ? "Picture" : "the words",
        width: 96,
        onChanged: (v) => put(item.copyWith(name: v), live: true),
        onCommit: commit,
      ),
      CanvasDropdown<TextSlot>(
        key: ValueKey("textItemSlot$at"),
        label: "Where",
        value: item.slot,
        width: 104,
        options: [for (var s in TextSlot.values) (s, s.label)],
        onChanged: (v) => put(item.copyWith(slot: v)),
      ),
      CanvasNumberField(
        key: ValueKey("textItemGap$at"),
        label: "Gap",
        value: item.gap,
        min: -400,
        max: 400,
        width: 56,
        onChanged: (v) => put(item.copyWith(gap: v), live: true),
        onCommit: commit,
      ),
      CanvasNumberField(
        key: ValueKey("textItemSide$at"),
        // Both ways round from one number: away from the edge the slot holds
        // it to, or back past it. See TextItem.side.
        label: "Left/right",
        value: item.side,
        min: -2000,
        max: 2000,
        width: 66,
        onChanged: (v) => put(item.copyWith(side: v), live: true),
        onCommit: commit,
      ),
      if (!item.isIcon && item.slot.down == VerticalAlignSpec.middle)
        _middleSlotHint,
    ],
    if (place && box) const CanvasLineBreak(),
    if (box) ...[
      // What is behind the piece. The colour is the switch: with nothing
      // painted there is no shape to round and no room to keep inside it.
      CanvasColorButton(
        key: ValueKey("textItemFill$at"),
        label: "Background",
        color: item.box.fill,
        gradient: item.box.fillFade,
        onChanged: (c) => put(item.copyWith(box: item.box.copyWith(fill: c))),
        onGradientChanged: (g) => put(item.copyWith(
            box: g == null
                ? item.box.copyWith(flatFill: true)
                : item.box.copyWith(fillFade: g))),
      ),
      if (item.box.fill.a > 0) ...[
        // The same corner and room fields every other box gets (see
        // cornerFields): the two even numbers beside the colour, the four
        // corners and four sides on lines of their own under it.
        ...cornerFields(
            item.box.corners,
            (c) => put(item.copyWith(box: item.box.withCorners(c)), live: true),
            commit,
            label: "Round",
            prefix: "textItem$at",
            part: SidePart.all),
        ...roomFields(
            item.box.pad,
            (r) => put(item.copyWith(box: item.box.withRoom(r)), live: true),
            commit,
            label: "Inside",
            prefix: "textItem$at",
            part: SidePart.all),
        const CanvasLineBreak(),
        ...cornerFields(
            item.box.corners,
            (c) => put(item.copyWith(box: item.box.withCorners(c)), live: true),
            commit,
            prefix: "textItem$at",
            part: SidePart.sides),
        const CanvasLineBreak(),
        ...roomFields(
            item.box.pad,
            (r) => put(item.copyWith(box: item.box.withRoom(r)), live: true),
            commit,
            prefix: "textItem$at",
            part: SidePart.sides),
      ],
    ],
  ];
}

/// _pieceBoxBits is what is behind piece [at].
List<Widget> _pieceBoxBits(TextElement e, int at, TextItem item,
        SettingsWrite write, VoidCallback begin, VoidCallback commit) =>
    _placeBits(e, at, item, write, begin, commit, place: false);

/// _pictureRow is a picture piece's row, shaped as a words piece's is:
/// what it is on the line, everything else behind the button.
Widget _pictureRow(BuildContext context, TextElement e, int at, TextItem item,
    SettingsWrite write, VoidCallback begin, VoidCallback commit) {
  var icon = item.icon ?? const TextIcon();

  void put(TextItem next) {
    begin();
    write(e.copyWith(items: [
      for (var (i, it) in e.items.indexed) i == at ? next : it,
    ]));
    commit();
  }

  void live(TextIcon next) {
    begin();
    write(e.copyWith(items: [
      for (var (i, it) in e.items.indexed)
        i == at ? item.copyWith(icon: next) : it,
    ]));
  }

  void now(TextIcon next) => put(item.copyWith(icon: next));

  return CanvasMoreGroup(
    label: item.says,
    onRename: (v) => put(item.copyWith(name: v)),
    rule: false,
    remember: "textItem${item.id}",
    tooltip: "Where it sits, its colour, its box and its line",
    row: [
      CanvasIconButton(
        key: ValueKey("textItemPicture$at"),
        icon: icon.on ? Icons.image_outlined : Icons.add_photo_alternate,
        tooltip: icon.on ? "Replace this picture" : "Choose a picture",
        onPressed: () async {
          var id = await pickCanvasImage(context);
          if (id != null) now(icon.copyWith(assetId: id));
        },
      ),
      // The pictures already in the store, to reuse one without finding the
      // file again.
      CanvasIconButton(
        key: ValueKey("textItemLibrary$at"),
        icon: Icons.photo_library_outlined,
        tooltip: "Use a picture you have already added",
        onPressed: () async {
          var id = await showRecentPictures(context);
          if (id != null) now(icon.copyWith(assetId: id));
        },
      ),
      CanvasNumberField(
        key: ValueKey("textItemSize$at"),
        label: "Size",
        value: icon.size,
        min: 1,
        max: 2000,
        width: 56,
        onChanged: (v) => live(icon.copyWith(size: v)),
        onCommit: commit,
      ),
      CanvasColorButton(
        label: "Tint",
        color: icon.color ?? e.textSpec.color,
        onChanged: (c) => now(icon.copyWith(color: c)),
      ),
      if (icon.color != null)
        CanvasIconButton(
          icon: Icons.format_color_reset_outlined,
          tooltip: "Draw it in its own colours",
          onPressed: () => now(icon.copyWith(clearColor: true)),
        ),
    ],
    // Where it sits and what is behind it are in Layout and Look, as a
    // piece of writing's are.
    more: [
      CanvasNumberField(
        label: "Outline",
        value: icon.outlineWidth,
        min: 0,
        max: 60,
        decimals: 1,
        width: 54,
        onChanged: (v) => live(icon.copyWith(outlineWidth: v)),
        onCommit: commit,
      ),
      if (icon.outlineWidth > 0)
        CanvasColorButton(
          label: "Line",
          color: icon.outlineColor,
          onChanged: (c) => now(icon.copyWith(outlineColor: c)),
        ),
      const CanvasLineBreak(),
      CanvasColorButton(
        label: "Fill",
        color: icon.box.fill,
        onChanged: (c) => now(icon.copyWith(box: icon.box.copyWith(fill: c))),
      ),
      CanvasColorButton(
        label: "Border",
        color: icon.box.borderColor,
        onChanged: (c) =>
            now(icon.copyWith(box: icon.box.copyWith(borderColor: c))),
      ),
      CanvasNumberField(
        label: "Width",
        value: icon.box.borderWidth,
        min: 0,
        max: 40,
        decimals: 1,
        width: 54,
        onChanged: (v) =>
            live(icon.copyWith(box: icon.box.copyWith(borderWidth: v))),
        onCommit: commit,
      ),
      CanvasNumberField(
        label: "Round",
        value: icon.box.borderRadius,
        min: 0,
        max: 400,
        width: 54,
        onChanged: (v) =>
            live(icon.copyWith(box: icon.box.copyWith(borderRadius: v))),
        onCommit: commit,
      ),
      CanvasNumberField(
        label: "Inside",
        value: icon.box.padding,
        min: 0,
        max: 400,
        width: 54,
        onChanged: (v) =>
            live(icon.copyWith(box: icon.box.copyWith(padding: v))),
        onCommit: commit,
      ),
      const CanvasLineBreak(),
      CanvasToggle(
        label: "Underline",
        value: icon.underline != null,
        onChanged: (v) => now(v
            ? icon.copyWith(underline: const PartUnderline())
            : icon.copyWith(clearUnderline: true)),
      ),
      if (icon.underline != null) ...[
        CanvasDropdown<PartLineStyle>(
          label: "Line",
          value: icon.underline!.style,
          width: 118,
          options: [for (var v in PartLineStyle.values) (v, v.label)],
          onChanged: (v) =>
              now(icon.copyWith(underline: icon.underline!.copyWith(style: v))),
        ),
        CanvasColorButton(
          label: "Colour",
          color: icon.underline!.color ?? icon.color ?? e.textSpec.color,
          onChanged: (c) =>
              now(icon.copyWith(underline: icon.underline!.copyWith(color: c))),
        ),
        CanvasNumberField(
          label: "Width",
          value: icon.underline!.width,
          min: 0.5,
          max: 60,
          decimals: 1,
          width: 54,
          onChanged: (v) => live(
              icon.copyWith(underline: icon.underline!.copyWith(width: v))),
          onCommit: commit,
        ),
        CanvasNumberField(
          label: "Away",
          value: icon.underline!.away,
          min: -40,
          max: 120,
          width: 54,
          onChanged: (v) =>
              live(icon.copyWith(underline: icon.underline!.copyWith(away: v))),
          onCommit: commit,
        ),
      ],
    ],
  );
}
