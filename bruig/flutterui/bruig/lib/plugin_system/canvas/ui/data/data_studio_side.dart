import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:bruig/components/color_picker.dart';
import 'package:bruig/plugin_system/canvas/export/vector_export.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/chart_play.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/data_styles.dart';
import 'package:bruig/plugin_system/canvas/model/design_use.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/chart_painter.dart';
import 'package:bruig/plugin_system/canvas/render/image_store.dart';
import 'package:bruig/plugin_system/canvas/render/table_painter.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/data/data_save_as.dart';
import 'package:bruig/plugin_system/canvas/ui/data/data_style_picker.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_parts.dart' as pp;
import 'package:bruig/plugin_system/canvas/ui/studio_controls.dart';
import 'package:bruig/theming_system/theme_manager.dart';

// data_studio_side.dart is the one shape of the Data Studio's sidebars: a
// header saying what is being changed, with the way back up; a strip of
// what is changed most; then folding sections, each saying while shut what
// is set in it. Built from the canvas panel's own kit inside CanvasDense, so
// the Studio and the element panel look alike. The tests' keys are kept: a
// choice is `studioPill-<id>-<value>`, a colour's swatches `<id>-<rrggbb>`.

/// StudioWriter writes a Studio tab's changes to the element: one change
/// is one undo step ([set]); a run of them, a slider dragged or words
/// typed, is kept open as one step ([live]) and closed when the run stops
/// for a moment or [end] is called. [controller] is read at each write, as
/// the tab's widget may be given another.
class StudioWriter {
  final CanvasController Function() controller;
  Timer? _ending;
  StudioWriter(this.controller);

  void set(CanvasElement next) {
    end();
    var c = controller();
    c.beginInteraction();
    c.replaceElement(next, transient: true);
    c.endInteraction();
  }

  void live(CanvasElement next) {
    var c = controller();
    c.beginInteraction();
    c.replaceElement(next, transient: true);
    _ending?.cancel();
    _ending = Timer(const Duration(milliseconds: 400), end);
  }

  void end() {
    _ending?.cancel();
    _ending = null;
    controller().endInteraction();
  }
}

/// FittedElementPainter draws a table or a chart fitted [margin] inside
/// its box, on [ground]: a board card, a gallery card, a style or the
/// gallery's preview. A chart is [reveal] of the way arrived; one that
/// plays (a race), given its [sheet], plays through its dates instead. A
/// table's pictures come from [images], which repaints it as they load.
class FittedElementPainter extends CustomPainter {
  final CanvasElement e;
  final Color ground;
  final double reveal;
  final DataSheet? sheet;
  final CanvasImageStore? images;
  final double margin;
  FittedElementPainter(this.e, this.ground,
      {this.reveal = 1, this.sheet, this.images, this.margin = 8})
      : super(repaint: images);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = ground);
    var w = math.max(1.0, e.width), h = math.max(1.0, e.height);
    var k = math.min((size.width - margin) / w, (size.height - margin) / h);
    canvas.save();
    canvas.translate((size.width - w * k) / 2, (size.height - h * k) / 2);
    canvas.scale(k);
    var rect = Rect.fromLTWH(0, 0, w, h);
    switch (e) {
      case TableElement t:
        paintTable(canvas, rect, t, images: images);
      case ChartElement c:
        var sh = sheet;
        var playing = c.play > 0 && sh != null;
        paintChart(canvas, rect,
            playing ? chartPlaying(c, sh, reveal * playLength(c, sh)) : c,
            reveal: playing ? 1 : reveal);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(FittedElementPainter old) =>
      !identical(old.e, e) ||
      old.ground != ground ||
      old.reveal != reveal ||
      !identical(old.sheet, sheet) ||
      old.margin != margin;
}

/// StudioSide is a sidebar: [header], then [quick] and [body], scrolled.
class StudioSide extends StatelessWidget {
  final Widget header;
  final List<Widget> quick;
  final List<Widget> body;

  /// scrollKey names the scroll by pick, so a new pick starts at the top.
  final Key? scrollKey;

  /// footer is pinned under the scroll: a run of steps' Back and Next.
  final Widget? footer;
  const StudioSide(
      {required this.header,
      this.quick = const [],
      required this.body,
      this.scrollKey,
      this.footer,
      super.key});

  @override
  Widget build(BuildContext context) {
    final colors = ThemeNotifier.of(context).colors;
    return Container(
      color: colors.surfaceContainerLow,
      child: CanvasDense(
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          header,
          Divider(height: 1, thickness: 1, color: colors.outlineVariant),
          Expanded(
            child: SingleChildScrollView(
              key: scrollKey,
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (quick.isNotEmpty) pp.CanvasQuickStrip(children: quick),
                  ...body,
                ],
              ),
            ),
          ),
          if (footer != null) ...[
            Divider(height: 1, thickness: 1, color: colors.outlineVariant),
            Padding(padding: const EdgeInsets.all(10), child: footer),
          ],
        ]),
      ),
    );
  }
}

/// StudioSideHeader says what is being changed: its kind's picture, the
/// way to it (Table › Column · Pts), its name, and a button up.
class StudioSideHeader extends StatelessWidget {
  final IconData icon;

  /// crumbs are the steps to the pick, the last it; one pressed goes back.
  final List<(String, VoidCallback?)> crumbs;
  final String title;
  final VoidCallback? onUp;

  final Key? titleKey;

  /// crumbKey names each step: `<crumbKey>-<i>`.
  final String crumbKey;
  const StudioSideHeader(
      {required this.icon,
      this.crumbKey = "studioCrumb",
      required this.crumbs,
      required this.title,
      this.onUp,
      this.titleKey,
      super.key});

  @override
  Widget build(BuildContext context) {
    final colors = ThemeNotifier.of(context).colors;
    var muted = colors.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      child: Row(children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            color: colors.surfaceContainerHighest,
            border: Border.all(color: colors.outlineVariant),
          ),
          child: Icon(icon, size: 18, color: muted),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                for (var (i, (name, go)) in crumbs.indexed) ...[
                  if (i > 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Text("›",
                          style: TextStyle(fontSize: 12, color: muted)),
                    ),
                  i == crumbs.length - 1 || go == null
                      ? Text(name,
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: i == crumbs.length - 1
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: i == crumbs.length - 1
                                  ? colors.onSurface
                                  : muted))
                      : InkWell(
                          key: ValueKey("$crumbKey-$i"),
                          borderRadius: BorderRadius.circular(5),
                          onTap: go,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 2, vertical: 1),
                            child: Text(name,
                                style: TextStyle(fontSize: 12, color: muted)),
                          ),
                        ),
                ],
              ]),
              const SizedBox(height: 1),
              Text(title,
                  key: titleKey,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurface)),
            ],
          ),
        ),
        if (onUp != null)
          Tooltip(
            message: "Up a level (Esc)",
            child: InkWell(
              key: const ValueKey("studioUp"),
              borderRadius: BorderRadius.circular(8),
              onTap: onUp,
              child: Container(
                width: 32,
                height: 30,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: colors.outlineVariant),
                ),
                child: Icon(Icons.arrow_upward, size: 16, color: muted),
              ),
            ),
          ),
      ]),
    );
  }
}

/// studioSection is a fold of the sidebar, remembered as `studio.<remember>`.
Widget studioSection(
        {required String remember,
        required IconData icon,
        required String title,
        String summary = "",
        bool open = false,
        int? count,
        required List<Widget> children}) =>
    CanvasSection(
        key: ValueKey("studioSection-$remember"),
        remember: "studio.$remember",
        icon: icon,
        title: count == null ? title : "$title · $count",
        summary: summary,
        initiallyOpen: open,
        children: _lifted(children));

/// _lifted moves an unnamed group's "?" up to the section's own: a lone
/// "?" under the controls reads as stray.
List<Widget> _lifted(List<Widget> children) {
  var out = <Widget>[];
  var helps = <String>[];
  for (var c in children) {
    if (c is CanvasControlGroup &&
        c.label.isEmpty &&
        (c.help ?? "").isNotEmpty) {
      helps.add(c.help!);
      out.add(CanvasControlGroup(
          key: c.key,
          label: c.label,
          hideCaption: c.hideCaption,
          rule: c.rule,
          below: c.below,
          children: c.children));
    } else {
      out.add(c);
    }
  }
  return [...out, for (var h in helps) CanvasHint(h)];
}

/// studioGroup is a few controls under one small-capital name (none for
/// [label] empty), [help] behind its "?".
Widget studioGroup(String label, List<Widget> children, {String? help}) =>
    CanvasControlGroup(
        label: label,
        hideCaption: label.isEmpty,
        rule: false,
        help: help,
        children: children);

/// studioRow is controls side by side across the line.
Widget studioRow(List<Widget> cells, {List<int>? flex}) => pp.panelRow([
      for (var (i, c) in cells.indexed)
        pp.cell(c, flex: flex == null ? 1 : flex[i], min: 96),
    ]);

/// StudioInk is the Studio's own colours, each named once, so a thing is
/// the same colour on every tab of it.
abstract final class StudioInk {
  /// chart and table are a chart's and a table's: their cells outlined on
  /// the sheet, and what the pointer is over on their tabs' stages.
  /// [tableRgb] is the table's without its alpha, for the grid's tints.
  static const chart = Color(0xFF9B7CF4);
  static const tableRgb = 0x2ED6A1;
  static const table = Color(0xFF000000 | tableRgb);

  /// amber is a warning: a style or check that does nothing, a chart that
  /// plays, a mark to look at.
  static const amber = Color(0xFFF2B33D);

  /// problem is what went wrong, said.
  static const problem = Color(0xFFE8645A);

  /// mint, coral and blue are what a new highlight or a badge is drawn in.
  static const mint = Color(0xFF2FE08A),
      coral = Color(0xFFFF7A59),
      blue = Color(0xFF6FA4F8);

  /// muted is a quiet grey: a heading on paper, a style with no colour.
  static const muted = Color(0xFF59606B);
}

/// studioWeights are the weights a Studio choice offers, one list for every
/// weight in the Studio: light, regular and bold, and [now] beside them
/// where it is another, as one the element panel set.
List<(int, String)> studioWeights(int now) =>
    fontWeightsAmong({300, 400, 700, now});

/// studioSeg is a choice among a few, side by side in one box; its options
/// keyed `studioPill-<id>-<value>` as the pills they replace were.
Widget studioSeg<T>(
        {required String id,
        String label = "",
        required T value,
        required List<(T, String)> options,
        required ValueChanged<T> onChanged}) =>
    SizedBox(
      width: double.infinity,
      child: CanvasSegmented<T>(
          key: ValueKey("studioSeg-$id"),
          label: label,
          value: value,
          options: options,
          keyOf: (v) => "studioPill-$id-$v",
          onChanged: onChanged),
    );

/// studioDrop is a choice among many, as a list that drops down: past
/// [menuMost] options, a FindingMenu.
/// [width] holds it to that width, as in a run of slots side by side.
Widget studioDrop<T>(
    {required Key key,
    String label = "",
    required T value,
    required List<(T, String)> options,
    required ValueChanged<T> onChanged,
    double? width}) {
  Widget menu(List<(T, String)> listed) {
    Widget drop = CanvasDropdown<T>(
        key: key,
        label: label,
        value: value,
        options: listed,
        width: width ?? 96,
        onChanged: onChanged);
    return width == null ? drop : SizedBox(width: width, child: drop);
  }

  // The dropdown itself where it can list them all, so a row of the kit
  // lays it out as it does any other.
  if (options.length <= menuMost) return menu(options);
  return FindingMenu<T>(
      options: options,
      value: value,
      width: width,
      findKey: _findKeyOf(key),
      menu: menu);
}

/// _findKeyOf is the key of a FindingMenu's box for a menu keyed [key]:
/// its name and "Find".
Key? _findKeyOf(Key? key) =>
    key is ValueKey<String> ? ValueKey("${key.value}Find") : null;

/// menuMost is the most options a menu lists. A received canvas may hold a
/// hundred thousand categories, and a menu builds and measures an item for
/// each of its options.
const menuMost = 200;

/// FindingMenu is [menu] given no more than [menuMost] of [options]: past
/// that, the first of them (and the one chosen), with a box under it that
/// finds the rest as their names are typed. [options] is read lazily, so
/// one worked out as it is read is worked out only as far as is listed.
class FindingMenu<T> extends StatefulWidget {
  final Iterable<(T, String)> options;
  final T value;
  final Widget Function(List<(T, String)> listed) menu;

  /// findKey keys the box; width is its width, the room's where null.
  final Key? findKey;
  final double? width;
  const FindingMenu(
      {required this.options,
      required this.value,
      required this.menu,
      this.findKey,
      this.width,
      super.key});

  @override
  State<FindingMenu<T>> createState() => _FindingMenuState<T>();
}

class _FindingMenuState<T> extends State<FindingMenu<T>> {
  final _find = TextEditingController();

  @override
  void dispose() {
    _find.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    var all = widget.options;
    var first = all.take(menuMost + 1).toList();
    if (first.length <= menuMost) return widget.menu(first);
    var q = _find.text.trim().toLowerCase();
    var listed = q.isEmpty
        ? first.take(menuMost).toList()
        : all
            .where((o) => o.$2.toLowerCase().contains(q))
            .take(menuMost)
            .toList();
    if (!listed.any((o) => o.$1 == widget.value)) {
      if (all.where((o) => o.$1 == widget.value).firstOrNull case var chosen?) {
        listed.insert(0, chosen);
      }
    }
    final colors = ThemeNotifier.of(context).colors;
    Widget box = TextField(
      key: widget.findKey,
      controller: _find,
      style: TextStyle(fontSize: 12, color: colors.onSurface),
      decoration: InputDecoration(
          isDense: true,
          hintText: "Type to find the rest",
          hintStyle: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 8, vertical: 7)),
      onChanged: (_) => setState(() {}),
    );
    var width = widget.width;
    return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: width == null
            ? CrossAxisAlignment.stretch
            : CrossAxisAlignment.start,
        children: [
          widget.menu(listed),
          const SizedBox(height: 4),
          if (width == null) box else SizedBox(width: width, child: box),
        ]);
  }
}

/// studioStepper is a number with an arrow either side ([percent] shows a
/// fraction as a percentage), set back to [rest] by its ↺.
Widget studioStepper(
    {required Key key,
    required String label,
    required double value,
    required double min,
    required double max,
    double? rest,
    int decimals = 0,
    double? step,
    String suffix = "",
    bool percent = false,
    required ValueChanged<double> onChanged,
    VoidCallback? onCommit}) {
  var k = percent ? 100.0 : 1.0;
  return CanvasStepper(
      key: key,
      label: label,
      value: value * k,
      min: min * k,
      max: max * k,
      decimals: decimals,
      step: step == null ? null : step * k,
      suffix: percent ? "%" : suffix,
      defaultValue: rest == null ? null : rest * k,
      width: 96,
      onChanged: (v) => onChanged(v / k),
      onCommit: onCommit);
}

/// studioText is words typed: told of each change ([onChanged]) or of
/// what was typed once it is left or Enter pressed ([onCommit]), with live
/// [words] a press puts in and what it [reads] now beside it.
Widget studioText(
        {required Key key,
        String label = "",
        required String value,
        String hint = "",
        ValueChanged<String>? onChanged,
        ValueChanged<String>? onCommit,
        List<(String, String)> words = const [],
        String Function(String)? reads}) =>
    StudioTextField(
        key: key,
        label: label,
        value: value,
        hint: hint,
        onChanged: onChanged,
        onCommit: onCommit,
        words: words,
        reads: reads);

/// StudioTextField is studioText's field, keeping its own words so a word
/// can be put in where the cursor is.
class StudioTextField extends StatefulWidget {
  final String label, value, hint;
  final ValueChanged<String>? onChanged, onCommit;

  /// words are live words a press puts in (chart_words.dart), as (button,
  /// inserted); [reads] what the field reads now.
  final List<(String, String)> words;
  final String Function(String)? reads;
  const StudioTextField(
      {required this.label,
      required this.value,
      required this.hint,
      this.onChanged,
      this.onCommit,
      this.words = const [],
      this.reads,
      super.key});

  @override
  State<StudioTextField> createState() => _StudioTextFieldState();
}

class _StudioTextFieldState extends State<StudioTextField> {
  late final TextEditingController _c =
      TextEditingController(text: widget.value);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _changed(String v) {
    widget.onChanged?.call(v);
    if (widget.reads != null) setState(() {});
  }

  /// _insert puts [word] where the cursor is (or at the end), as typed.
  void _insert(String word) {
    var sel = _c.selection;
    var at = sel.isValid ? sel.start : _c.text.length;
    var to = sel.isValid ? sel.end : _c.text.length;
    var text = _c.text.replaceRange(at, to, word);
    _c.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: at + word.length));
    _changed(text);
    widget.onCommit?.call(text);
  }

  @override
  Widget build(BuildContext context) {
    var commit = widget.onCommit;
    Widget field = CanvasTextField(
        label: widget.label,
        value: widget.value,
        hint: widget.hint,
        width: 120,
        controller: _c,
        onChanged: _changed,
        onCommit: commit == null
            ? null
            : () {
                if (_c.text != widget.value) commit(_c.text);
              });
    var reads = widget.reads;
    if (widget.words.isEmpty && reads == null) return field;
    final colors = ThemeNotifier.of(context).colors;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      field,
      if (widget.words.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Wrap(
              spacing: 4,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text("Insert",
                    style: TextStyle(
                        fontSize: 11.5, color: colors.onSurfaceVariant)),
                for (var (label, word) in widget.words)
                  StudioPill(
                      key: ValueKey("chartsWord-$label"),
                      label: label,
                      onTap: () => _insert(word)),
              ]),
        ),
      if (reads != null && _c.text.contains("{"))
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text("Reads now: ${reads(_c.text)}",
              key: const ValueKey("chartsReadsNow"),
              style: TextStyle(fontSize: 12, color: colors.onSurface)),
        ),
    ]);
  }
}

/// StudioSwitchRow is a setting that is on or off: its words, and a switch.
class StudioSwitchRow extends StatelessWidget {
  final String label;
  final String note;
  final bool value;
  final ValueChanged<bool> onChanged;
  const StudioSwitchRow(
      {required this.label,
      this.note = "",
      required this.value,
      required this.onChanged,
      super.key});

  @override
  Widget build(BuildContext context) {
    final colors = ThemeNotifier.of(context).colors;
    return SizedBox(
      width: double.infinity,
      height: 30,
      // The whole line is the switch: words are easier to hit.
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => onChanged(!value),
        child: Row(children: [
          Expanded(
            child: Text.rich(
                TextSpan(children: [
                  TextSpan(text: label),
                  if (note.isNotEmpty)
                    TextSpan(
                        text: " · $note",
                        style: TextStyle(color: colors.onSurfaceVariant)),
                ]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: colors.onSurface)),
          ),
          CanvasSwitch(value: value, onChanged: onChanged),
        ]),
      ),
    );
  }
}

/// StudioColourField is a colour as one row, the colour and its name, whose
/// palette drops down under it when pressed: the style's own colours
/// first, then the theme's, then any colour, and "as made" where it can
/// have none.
class StudioColourField extends StatefulWidget {
  /// id keys the field and each swatch: `<id>-<rrggbb>`, `<id>-made`.
  final String id;
  final String label;
  final Color value;

  /// styleColours are the colours the table's or chart's style is made of.
  final List<Color> styleColours;

  /// palette is the theme's colours, as 0xRRGGBB.
  final List<int> palette;

  /// asMade offers "as made": none of its own.
  final bool asMade;
  final ValueChanged<Color> onPick;
  const StudioColourField(
      {required this.id,
      required this.label,
      required this.value,
      this.styleColours = const [],
      required this.palette,
      this.asMade = true,
      required this.onPick,
      super.key});

  @override
  State<StudioColourField> createState() => _StudioColourFieldState();
}

String _hex(Color c) =>
    (c.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0');

class _StudioColourFieldState extends State<StudioColourField> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final colors = ThemeNotifier.of(context).colors;
    var none = widget.value.a == 0;
    Widget dot(Color c, String name) {
      var on = !none && _hex(c) == _hex(widget.value);
      return InkWell(
        key: ValueKey("${widget.id}-$name"),
        borderRadius: BorderRadius.circular(5),
        onTap: () {
          widget.onPick(c);
          setState(() => _open = false);
        },
        child: Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(5),
            color: c,
            border: Border.all(
                color: on ? colors.primary : colors.outlineVariant,
                width: on ? 2.5 : 1),
          ),
        ),
      );
    }

    Widget caption(String s) => Padding(
          padding: const EdgeInsets.only(bottom: 5),
          child: Text(s.toUpperCase(),
              style: TextStyle(
                  fontSize: 10,
                  letterSpacing: 0.8,
                  color: colors.onSurfaceVariant)),
        );
    var swatch = Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(5),
        color: none ? null : widget.value.withValues(alpha: 1),
        gradient: none
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                stops: [0.5, 0.5],
                colors: [Color(0xfff4f1ea), Color(0xff6b6f7a)])
            : null,
        border: Border.all(color: colors.outlineVariant),
      ),
    );
    return SizedBox(
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.label.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 11.5, color: colors.onSurfaceVariant)),
            ),
          Material(
            color: colors.surfaceContainerHighest.withValues(alpha: 0.5),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(7),
                side: BorderSide(
                    color: _open ? colors.primary : colors.outlineVariant)),
            child: InkWell(
              key: ValueKey(widget.id),
              borderRadius: BorderRadius.circular(7),
              onTap: () => setState(() => _open = !_open),
              child: SizedBox(
                height: 30,
                child: Row(children: [
                  const SizedBox(width: 4),
                  swatch,
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                        none
                            ? "As made"
                            : "#${_hex(widget.value).toUpperCase()}",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12,
                            fontFamily: "monospace",
                            color: colors.onSurfaceVariant)),
                  ),
                  Icon(_open ? Icons.expand_less : Icons.expand_more,
                      size: 16, color: colors.onSurfaceVariant),
                  const SizedBox(width: 4),
                ]),
              ),
            ),
          ),
          if (_open)
            Container(
              key: ValueKey("${widget.id}-palette"),
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(9),
                color: colors.surfaceContainerLowest,
                border: Border.all(color: colors.outlineVariant),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.styleColours.isNotEmpty) ...[
                    caption("This style"),
                    Wrap(spacing: 5, runSpacing: 5, children: [
                      for (var c in {
                        for (var s in widget.styleColours) _hex(s): s
                      }.entries)
                        dot(c.value.withValues(alpha: 1), "style-${c.key}"),
                    ]),
                    const SizedBox(height: 8),
                  ],
                  caption("Theme"),
                  Wrap(spacing: 5, runSpacing: 5, children: [
                    for (var c in widget.palette)
                      dot(Color(0xff000000 | c),
                          c.toRadixString(16).padLeft(6, '0')),
                  ]),
                  const SizedBox(height: 8),
                  // Wrapping: the field may be half a line wide.
                  Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        // A swatch's size whatever the width: the panel's
                        // colour button, filling a row's cell, wants more
                        // room than a third of a line leaves it.
                        Tooltip(
                          message: "Any colour",
                          child: InkWell(
                            key: ValueKey("${widget.id}-any"),
                            borderRadius: BorderRadius.circular(5),
                            onTap: () async {
                              var picked = await pickColor(context,
                                  initial: none
                                      ? const Color(0xffffffff)
                                      : widget.value,
                                  allowAlpha: false);
                              if (picked != null) widget.onPick(picked);
                            },
                            child: Container(
                              width: 22,
                              height: 22,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(5),
                                border:
                                    Border.all(color: colors.outlineVariant),
                              ),
                              child: Icon(Icons.palette_outlined,
                                  size: 15, color: colors.onSurfaceVariant),
                            ),
                          ),
                        ),
                        if (widget.asMade)
                          SizedBox(
                            width: 84,
                            child: CanvasTextButton(
                                key: ValueKey("${widget.id}-made"),
                                label: "As made",
                                grow: false,
                                onPressed: () {
                                  widget.onPick(const Color(0x00000000));
                                  setState(() => _open = false);
                                }),
                          ),
                      ]),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// StudioItem is one of a list (a style on a table, a highlight, a note, a
/// view of a sheet): its mark, its name and what it reaches, an eye to
/// switch it off, and a press to open it. Hovered, it says so, for the
/// stage to light what it reaches.
class StudioItem extends StatelessWidget {
  final Widget mark;
  final String title, subtitle;
  final bool off;

  /// tag is a warning beside it ("does nothing").
  final String? tag;
  final Key? tagKey;
  final VoidCallback? onTap;
  final VoidCallback? onEye;
  final Key? eyeKey;
  final bool lit;
  final ValueChanged<bool>? onHover;

  /// trailing goes before its chevron: a button of its own.
  final Widget? trailing;

  /// subtitleLines is how many lines its second line may take.
  final int subtitleLines;
  const StudioItem(
      {required this.mark,
      required this.title,
      this.subtitle = "",
      this.off = false,
      this.tag,
      this.tagKey,
      this.onTap,
      this.onEye,
      this.eyeKey,
      this.lit = false,
      this.onHover,
      this.trailing,
      this.subtitleLines = 1,
      super.key});

  @override
  Widget build(BuildContext context) {
    final colors = ThemeNotifier.of(context).colors;
    var muted = colors.onSurfaceVariant;
    var row = Material(
      color: colors.surfaceContainerHigh.withValues(alpha: 0.6),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(9),
          side:
              BorderSide(color: lit ? colors.primary : colors.outlineVariant)),
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 5, 4, 5),
          child: Row(children: [
            mark,
            const SizedBox(width: 8),
            Expanded(
              child: Opacity(
                opacity: off ? 0.45 : 1,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: colors.onSurface)),
                    if (subtitle.isNotEmpty)
                      Text(subtitle,
                          maxLines: subtitleLines,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: muted)),
                  ],
                ),
              ),
            ),
            if (tag != null)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Text(tag!,
                    key: tagKey,
                    style: const TextStyle(
                        fontSize: 10.5, color: StudioInk.amber)),
              ),
            if (trailing != null) trailing!,
            if (onEye != null)
              IconButton(
                key: eyeKey,
                visualDensity: VisualDensity.compact,
                iconSize: 16,
                tooltip: off ? "Switch on" : "Switch off",
                icon: Icon(
                    off
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    color: off ? muted : colors.primary),
                onPressed: onEye,
              ),
            if (onTap != null)
              Icon(Icons.chevron_right, size: 18, color: muted),
          ]),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: SizedBox(
        width: double.infinity,
        child: onHover == null
            ? row
            : MouseRegion(
                onEnter: (_) => onHover!(true),
                onExit: (_) => onHover!(false),
                child: row),
      ),
    );
  }
}

/// studioDot is an item's mark: a small square of its colour.
Widget studioDot(Color c) => Container(
      width: 12,
      height: 12,
      decoration:
          BoxDecoration(color: c, borderRadius: BorderRadius.circular(3)),
    );

/// studioChips is a line of dashed "+ something" chips: things to add.
Widget studioChips(List<(String, Key, VoidCallback)> chips) => SizedBox(
      width: double.infinity,
      child: Wrap(children: [
        for (var (label, key, go) in chips)
          pp.CanvasAddChip(label, key: key, onPressed: go),
      ]),
    );

/// studioButtons is a line of the kit's buttons, wrapping.
Widget studioButtons(List<Widget> buttons) => SizedBox(
      width: double.infinity,
      child: Wrap(spacing: 6, runSpacing: 6, children: buttons),
    );

/// studioButton is one of the kit's buttons, sized to its words.
Widget studioButton(String label,
        {required Key key,
        VoidCallback? onPressed,
        IconData? icon,
        bool primary = false,
        String tooltip = ""}) =>
    // As wide as its words at any text size: the kit guesses its width
    // from the number of letters, which cuts words short at a larger size.
    IntrinsicWidth(
      child: CanvasCellFill(
        child: CanvasTextButton(
            key: key,
            label: label,
            icon: icon,
            tooltip: tooltip,
            primary: primary,
            grow: false,
            onPressed: onPressed),
      ),
    );

/// studioNote is a line of plain words: what a list holds, where none.
class StudioNote extends StatelessWidget {
  final String text;
  final Color? colour;
  const StudioNote(this.text, {this.colour, super.key});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        child: Text(text,
            style: TextStyle(
                fontSize: 12,
                color: colour ??
                    ThemeNotifier.of(context).colors.onSurfaceVariant)),
      );
}

/// StudioPartButton goes to one of a chart's parts: its name and setting.
class StudioPartButton extends StatelessWidget {
  final String label, says;
  final VoidCallback onTap;
  const StudioPartButton(
      {required this.label,
      required this.says,
      required this.onTap,
      super.key});

  @override
  Widget build(BuildContext context) {
    final colors = ThemeNotifier.of(context).colors;
    return Material(
      color: colors.surfaceContainerHighest.withValues(alpha: 0.5),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: colors.outlineVariant)),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          // Its name over what it is set to: both whole at any width.
          child: Row(children: [
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: colors.onSurface)),
                    Text(says,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 11, color: colors.onSurfaceVariant)),
                  ]),
            ),
            Icon(Icons.chevron_right, size: 16, color: colors.onSurfaceVariant),
          ]),
        ),
      ),
    );
  }
}

/// studioParts is [parts] two to a line.
Widget studioParts(List<Widget> parts) => SizedBox(
      width: double.infinity,
      child: LayoutBuilder(builder: (context, room) {
        var w = (room.maxWidth - 4) / 2;
        return Wrap(spacing: 4, runSpacing: 4, children: [
          for (var p in parts) SizedBox(width: w, child: p),
        ]);
      }),
    );

/// StudioStepCard is one step of a run of them, drawn as an open section:
/// its picture and name over what it asks.
class StudioStepCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final List<Widget> children;
  const StudioStepCard(
      {required this.icon,
      required this.title,
      required this.children,
      super.key});

  @override
  Widget build(BuildContext context) {
    final colors = ThemeNotifier.of(context).colors;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: colors.surfaceContainerHighest.withValues(alpha: 0.25),
        border: Border.all(color: colors.outline.withValues(alpha: 0.5)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  color: colors.surfaceContainerHighest),
              child: Icon(icon, size: 16, color: colors.onSurfaceVariant),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(title,
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurface)),
            ),
          ]),
          const SizedBox(height: 4),
          ...children,
        ],
      ),
    );
  }
}

/// StudioSteps is where a run of steps has got to: each numbered and named,
/// those done ticked and pressable to go back to.
class StudioSteps extends StatelessWidget {
  final List<String> names;

  /// at is the step showing, counted from 1.
  final int at;
  final ValueChanged<int>? onBack;
  const StudioSteps(
      {required this.names, required this.at, this.onBack, super.key});

  @override
  Widget build(BuildContext context) {
    final colors = ThemeNotifier.of(context).colors;
    return Row(children: [
      for (var (i, name) in names.indexed) ...[
        if (i > 0)
          Expanded(
            flex: 1,
            child: Container(
                height: 1.5,
                color: i < at ? colors.primary : colors.outlineVariant),
          ),
        InkWell(
          key: ValueKey("studioStep-${i + 1}"),
          borderRadius: BorderRadius.circular(8),
          onTap: i + 1 < at && onBack != null ? () => onBack!(i + 1) : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i + 1 <= at ? colors.primary : null,
                  border: Border.all(
                      color:
                          i + 1 <= at ? colors.primary : colors.outlineVariant),
                ),
                child: i + 1 < at
                    ? Icon(Icons.check, size: 13, color: colors.onPrimary)
                    : Text("${i + 1}",
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: i + 1 == at
                                ? colors.onPrimary
                                : colors.onSurfaceVariant)),
              ),
              const SizedBox(height: 3),
              Text(name,
                  style: TextStyle(
                      fontSize: 10.5,
                      fontWeight:
                          i + 1 == at ? FontWeight.w700 : FontWeight.w400,
                      color: i + 1 == at
                          ? colors.onSurface
                          : colors.onSurfaceVariant)),
            ]),
          ),
        ),
      ],
    ]);
  }
}

/// studioCardGrid lays a gallery's [cards] out in as many columns as fit
/// [across] wide or more, each card [tall] times as tall as it is wide.
Widget studioCardGrid(List<Widget> cards,
        {double across = 250, double tall = 0.82}) =>
    LayoutBuilder(builder: (context, box) {
      var n = math.max(1, (box.maxWidth / across).floor());
      var w = (box.maxWidth - 12 * (n - 1)) / n;
      return Wrap(spacing: 12, runSpacing: 12, children: [
        for (var card in cards)
          SizedBox(width: w, height: w * tall, child: card),
      ]);
    });

/// studioUsePills are a gallery's filters by what a design is for, "All"
/// first: [use] lit, [onPick] given the one pressed. Keyed
/// `<id>Use-<use>`.
List<Widget> studioUsePills(
        String id, DesignUse? use, ValueChanged<DesignUse?> onPick) =>
    [
      for (var (u, name) in [
        (null, "All"),
        for (var x in DesignUse.values) (x, x.label),
      ])
        StudioPill(
            key: ValueKey("${id}Use-${u?.name ?? "all"}"),
            label: name,
            selected: use == u,
            onTap: () => onPick(u)),
    ];

/// studioStyleSection is a tab's Style section: the styles to draw [e] in,
/// and the whole page in [style] where [e] has one. [id] names the section
/// remembered open and starts its keys.
Widget studioStyleSection(
        {required String id,
        required CanvasElement e,
        required DataStyle? style,
        required String summary,
        required ValueChanged<DataStyle> onPick,
        required CanvasController controller,
        required StudioWriter write,
        required String help}) =>
    studioSection(
        remember: "$id.style",
        icon: Icons.palette_outlined,
        title: "Style",
        summary: summary,
        children: [
          studioGroup(
              "",
              [
                DataStylePicker(
                    key: ValueKey("${id}Styles"), element: e, onPick: onPick),
                // The page around it too: every chart, table and word on
                // it, and its ground (page_style.dart).
                if (style != null)
                  studioButton("The whole page in ${style.name}",
                      key: ValueKey("${id}StylePage"),
                      icon: Icons.auto_awesome,
                      tooltip: "Every chart, table and word on this page, "
                          "and its ground, as one step to undo", onPressed: () {
                    write.end();
                    controller.stylePage(style);
                  }),
              ],
              help: help),
        ]);

/// studioSaveSection is a tab's Save section: [e] saved as each vector
/// format, sharp at any size. [id] names the section remembered open and
/// starts its keys; [what] is each button's tooltip given the format's
/// name.
Widget studioSaveSection(BuildContext context,
        {required String id,
        required CanvasElement e,
        required CanvasController controller,
        required String Function(String format) what,
        required String help,
        CanvasImageStore? images}) =>
    studioSection(
        remember: "$id.save",
        icon: Icons.save_alt,
        title: "Save it",
        summary: "As SVG or PDF, sharp at any size",
        children: [
          studioGroup(
              "",
              [
                studioButtons([
                  for (var f in VectorFormat.values)
                    studioButton(f.label,
                        key: ValueKey("${id}Save-${f.extension}"),
                        icon: Icons.download_outlined,
                        tooltip: what(f.label),
                        onPressed: () => saveElementAs(context, e, f,
                            images: images,
                            ground: controller
                                .document.background.spec.background)),
                ]),
              ],
              help: help),
        ]);
