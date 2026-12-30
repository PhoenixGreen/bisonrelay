import 'package:flutter/material.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_limits.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_palette.dart';
import 'package:bruig/plugin_system/canvas/model/data_styles.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/model/presets/data_presets.dart';
import 'package:bruig/plugin_system/canvas/model/table_design.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/table_painter.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_row_names.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/data/table_data_editor.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/data_source_settings.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/data_view_settings.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/element_panel.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_parts.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/type_parts.dart';

// table_settings.dart is a table's sections in the element panel (cells,
// source, rules, arrival, look), built by _TableBits with a function per
// section; and each rule's own fold (_TableRuleBits): which cells it takes,
// then its look.

/// tablePanel is [e]'s panel (see element_panel.dart): quick strip, Content
/// (cells, source, order, special cells) and Look.
Widget tablePanel(
    BuildContext context,
    CanvasController controller,
    TableElement e,
    SettingsWrite write,
    VoidCallback begin,
    VoidCallback commit) {
  var bits = _TableBits(context, controller, e, write, begin, commit);
  var now = bits.now;

  return elementPanel(context, controller, e, write, begin, commit,
      quick: CanvasQuickStrip(key: const ValueKey("quickStrip"), children: [
        // Table or chart, and of which sheet: one Data element either way.
        dataViewStrip(controller, e),
        const SizedBox(height: 6),
        dataStudioButton(controller, e),
        const SizedBox(height: 8),
        panelRow([
          cell(
              CanvasColorButton(
                key: const ValueKey("quickTableHeader"),
                label: "Header",
                color: e.headerFill,
                onChanged: (c) => now(e.copyWith(headerFill: c)),
              ),
              width: 104),
          cell(
              CanvasColorButton(
                key: const ValueKey("quickTableCells"),
                label: "Cells",
                color: e.cellFill,
                onChanged: (c) => now(e.copyWith(cellFill: c)),
              ),
              width: 104),
        ]),
        const SizedBox(height: 8),
        panelRow([
          cell(
              CanvasDropdown<TableGrid>(
                key: const ValueKey("quickTableRules"),
                label: "Rules",
                value: e.grid,
                options: [for (var g in TableGrid.values) (g, g.label)],
                onChanged: (v) => now(e.copyWith(grid: v)),
              ),
              flex: 2,
              min: 110),
          cell(
              CanvasSwitch(
                key: const ValueKey("quickTableZebra"),
                value: e.zebra,
                onChanged: (v) => now(e.copyWith(zebra: v)),
              ),
              width: 52),
        ]),
      ]),
      // Its cells are why its settings are opened: not folded away.
      contentOpen: true,
      bits: bits.all);
}

/// _TableBits is what of a table goes in which of its panel's sections, one
/// function per section, named after its heading.
class _TableBits {
  _TableBits(this.context, this.controller, this.e, this.write, this.begin,
      this.commit);

  final BuildContext context;
  final CanvasController controller;
  final TableElement e;
  final SettingsWrite write;
  final VoidCallback begin;
  final VoidCallback commit;

  /// now writes [next] as one undo step.
  void now(TableElement next) {
    begin();
    write(next);
    commit();
  }

  late final source = viewSource(controller, e);

  /// all is the panel's sections in the order they are shown.
  List<PanelBit> get all => [
        // Which rows of its sheet it shows, and how ordered (Data element).
        PanelBit(PanelSection.content,
            children: [dataRowsGroup(controller, e)]),
        _cellsBit(),
        // Where its sheet's cells come from, with Refresh on the heading; a
        // typed sheet is connected in the Data Studio. With no sheet yet, a
        // source chosen here makes it one.
        if (source.on || e.sheet == null)
          _sourceBit()
        else
          PanelBit(PanelSection.content, children: [
            _sheetSource(context, controller, e),
          ]),
        _rulesBit(),
        _arrivesBit(),
        _lookBit(),
      ];

  /// _cellsBit is the Table fold: the cells to edit, and the sheet they come
  /// from.
  ///
  /// Its own section, as long cells would push the rest down. Each fold
  /// is keyed: Order comes and goes with the sheet, and an unkeyed fold
  /// after it would take its neighbour's state.
  PanelBit _cellsBit() => PanelBit(PanelSection.content, children: [
        CanvasExpander(
          key: const ValueKey("fold-tableCells"),
          label: "Table",
          remember: "tableCells",
          trailing: "${e.rows.length} rows, ${e.columnCount} columns",
          // The Data section's Refresh, also here where someone looking at
          // the cells wants the numbers again.
          action: sourceRefreshButton(controller, e),
          initiallyOpen: true,
          children: [
            if (tableRowsDrawn(e) case var drawn when drawn < e.rows.length)
              CanvasStateNote(
                  "Only the first $drawn of ${e.rows.length} rows are drawn: "
                  "a table draws at most $maxDrawnCells cells.",
                  key: const ValueKey("tableRowsDrawn")),
            TableDataEditor(
              rows: e.rows,
              elementId: e.base.id,
              // What the source has, where its rows are what it is asked:
              // typing a coin offers the coins. See DataPreset.rowNames.
              names: source.fromRows
                  ? CanvasRowNames.suggestionsFor(presetById(source.preset))
                  : const [],
              namesColumn: source.namingColumn,
              onOpenStudio: studioOpener(controller, e),
              onChanged: (rows) {
                begin();
                write(e.copyWith(rows: rows));
              },
              onCommit: commit,
            ),
          ],
        )
      ]);

  PanelBit _sourceBit() =>
      PanelBit(PanelSection.content, summary: source.kind.label, children: [
        CanvasExpander(
          key: const ValueKey("fold-tableSource"),
          label: "Data source",
          remember: "tableSource",
          trailing: source.kind.label,
          action: sourceRefreshButton(controller, e, whenOff: true),
          children: [
            tableSourceSection(controller, e, write, begin, commit),
          ],
        ),
      ]);

  /// _rulesBit is the Special cells fold: each rule's own fold, and the way to
  /// add one.
  ///
  /// One mechanism for three asks: a chip where a column says W, a
  /// highlighted row, a larger points column.
  PanelBit _rulesBit() => PanelBit(PanelSection.content, children: [
        CanvasExpander(
          key: const ValueKey("fold-tableRules"),
          label: "Special cells",
          remember: "tableRules",
          trailing: e.rules.isEmpty ? null : "${e.rules.length}",
          children: [
            for (var i = 0; i < e.rules.length; i++)
              _TableRuleBits(e, i, write, begin, commit).fold(),
            CanvasControlGroup(label: "Add", hideCaption: true, children: [
              CanvasIconButton(
                icon: Icons.add_box_outlined,
                tooltip: "Add a rule",
                onPressed: () {
                  begin();
                  write(e.copyWith(rules: [
                    ...e.rules,
                    const TableRule(
                        look: TableCellStyle(background: Color(0xFF2E7D32))),
                  ]));
                  commit();
                },
              ),
              const CanvasHint(
                  "A rule says which cells look different and how. Leave the "
                  "column, the row or the text blank to mean any of them -- "
                  "so a column and a word is a chip wherever that word "
                  "appears, a row on its own is a highlighted row, and a "
                  "column on its own restyles the whole column."),
            ]),
          ],
        )
      ]);

  /// _arrivesBit is how the table arrives: all together, or by row or column.
  ///
  /// How its arrival brings it in: whole, or a row or column at a time
  /// (for rows read in turn).
  PanelBit _arrivesBit() => PanelBit(PanelSection.motion,
          summary: e.turn == TableTurn.together ? "" : e.turn.label,
          children: [
            CanvasControlGroup(
                key: const ValueKey("tableTurnGroup"),
                label: "Arrives",
                hideCaption: true,
                rule: false,
                children: [
                  panelRow([
                    cell(CanvasDropdown<TableTurn>(
                      key: const ValueKey("tableTurn"),
                      label: "Arrives",
                      value: e.turn,
                      options: [for (var t in TableTurn.values) (t, t.label)],
                      onChanged: (v) {
                        begin();
                        write(e.copyWith(turn: v));
                        commit();
                      },
                    )),
                  ]),
                ]),
          ]);

  // Everything about the look, below the content: setting a table up
  // starts with the data and the order.
  PanelBit _lookBit() => PanelBit(PanelSection.look, children: [
        _headersGroup(),
        _lookGroup(),
        _typeFold("Header type", e.headerSpec,
            (spec) => write(e.copyWith(headerSpec: spec)), "tableHeader"),
        _typeFold("Cell type", e.cellSpec,
            (spec) => write(e.copyWith(cellSpec: spec)), "tableCell"),
      ]);

  /// _headersGroup is the header row and header column switches.
  Widget _headersGroup() => CanvasControlGroup(label: "Headers", children: [
        CanvasToggle(
          label: "Header row",
          value: e.headerRow,
          onChanged: (v) {
            begin();
            write(e.copyWith(headerRow: v));
            commit();
          },
        ),
        CanvasToggle(
          label: "Header column",
          value: e.headerColumn,
          onChanged: (v) {
            begin();
            write(e.copyWith(headerColumn: v));
            commit();
          },
        ),
        for (var c = 0; c < e.columnCount; c++)
          CanvasToggle(
            label: e.columnName(c),
            value: !e.hiddenHeaders.contains(c),
            onChanged: (v) {
              begin();
              write(e.copyWith(hiddenHeaders: [
                for (var i = 0; i < e.columnCount; i++)
                  if (i == c ? !v : e.hiddenHeaders.contains(i)) i,
              ]));
              commit();
            },
          ),
        const CanvasHint(
            "Switch a heading off to keep its name without showing it. "
            "A column of badges wants a name so the data mapping and "
            "the order can refer to it, and wants nothing written over "
            "the badges — the name is still there in the Table section "
            "above, it is simply not drawn or measured."),
      ]);

  /// _lookGroup is the table's colours, rules, padding, column sizing,
  /// corners and picture size.
  Widget _lookGroup() => CanvasControlGroup(label: "Look", children: [
        ..._colourControls(),
        ..._paddingControls(),
        ..._sizeControls(),
      ]);

  /// _colourControls is the look's colours, rules, outline and zebra.
  List<Widget> _colourControls() => [
        CanvasTextButton(
          key: const ValueKey("tableMatchCanvas"),
          icon: Icons.format_paint_outlined,
          label: "Match the canvas",
          onPressed: () {
            begin();
            write(tableInColours(
                e, canvasColoursOf(controller.document, except: e.id)));
            commit();
          },
        ),
        CanvasDropdown<TableGrid>(
          label: "Rules",
          value: e.grid,
          width: 108,
          options: [for (var g in TableGrid.values) (g, g.label)],
          onChanged: (v) {
            begin();
            write(e.copyWith(grid: v));
            commit();
          },
        ),
        CanvasColorButton(
          label: "Rules",
          color: e.gridColor,
          onChanged: (c) {
            begin();
            write(e.copyWith(gridColor: c));
            commit();
          },
        ),
        CanvasColorButton(
          label: "Header",
          color: e.headerFill,
          gradient: e.headerFade,
          onChanged: (c) {
            begin();
            write(e.copyWith(headerFill: c));
            commit();
          },
          onGradientChanged: (g) {
            begin();
            write(g == null
                ? e.copyWith(flatHeader: true)
                : e.copyWith(headerFade: g));
            commit();
          },
        ),
        CanvasColorButton(
          label: "Cells",
          color: e.cellFill,
          gradient: e.cellFade,
          onChanged: (c) {
            begin();
            write(e.copyWith(cellFill: c));
            commit();
          },
          onGradientChanged: (g) {
            begin();
            write(g == null
                ? e.copyWith(flatCells: true)
                : e.copyWith(cellFade: g));
            commit();
          },
        ),
        ..._outlineAndZebra(),
      ];

  /// _outlineAndZebra is the outline switch and the zebra stripes.
  List<Widget> _outlineAndZebra() => [
        CanvasToggle(
          label: "Outline",
          value: e.showOutline,
          onChanged: (v) {
            begin();
            write(e.copyWith(showOutline: v));
            commit();
          },
        ),
        CanvasToggle(
          label: "Zebra",
          value: e.zebra,
          onChanged: (v) {
            begin();
            write(e.copyWith(zebra: v));
            commit();
          },
        ),
        CanvasColorButton(
          label: "Zebra",
          color: e.zebraFill,
          onChanged: (c) {
            begin();
            write(e.copyWith(zebraFill: c));
            commit();
          },
        ),
      ];

  /// _paddingControls is the cell padding: one figure, or four once Sides is
  /// on.
  List<Widget> _paddingControls() => [
        CanvasNumberField(
          key: const ValueKey("tablePadding"),
          label: "Padding",
          value: e.cellPadding,
          min: TableRange.padding.min,
          max: TableRange.padding.max,
          width: 54,
          onChanged: (v) => write(e.copyWith(cellPadding: v)),
          onCommit: commit,
        ),
        // One figure until four are wanted: most tables want equal room
        // all round, but a title row often wants more above and below.
        CanvasToggle(
          key: const ValueKey("tableSidedPadding"),
          label: "Sides",
          value: !e.evenPadding,
          onChanged: (v) {
            begin();
            // On: each side starts at the one figure, changing nothing. Off:
            // back to one figure, the four forgotten, not hidden.
            write(v
                ? e.copyWith(
                    padTop: e.topPad,
                    padRight: e.rightPad,
                    padBottom: e.bottomPad,
                    padLeft: e.leftPad)
                : e.copyWith(evenPadding: true));
            commit();
          },
        ),
        if (!e.evenPadding)
          for (var (side, value, apply) in [
            ("Top", e.topPad, (double v) => e.copyWith(padTop: v)),
            ("Right", e.rightPad, (double v) => e.copyWith(padRight: v)),
            ("Bottom", e.bottomPad, (double v) => e.copyWith(padBottom: v)),
            ("Left", e.leftPad, (double v) => e.copyWith(padLeft: v)),
          ])
            CanvasNumberField(
              key: ValueKey("tablePad$side"),
              label: side,
              value: value,
              min: TableRange.padding.min,
              max: TableRange.padding.max,
              width: 50,
              onChanged: (v) => write(apply(v)),
              onCommit: commit,
            ),
      ];

  /// _sizeControls is how columns are sized, the corner radius and how much
  /// of its cell a picture fills.
  List<Widget> _sizeControls() => [
        // Column sizing as a state: dragging an edge writes every width,
        // and this is the way back. Content-sized differs from even, which
        // a button would hide.
        CanvasDropdown<ColumnSizing>(
          key: const ValueKey("tableColumnSizing"),
          label: "Columns",
          value: e.columnSizing,
          width: 128,
          options: [for (var s in e.sizingsOffered) (s, s.label)],
          onChanged: (v) {
            begin();
            write(e.withColumnSizing(v));
            commit();
          },
        ),
        CanvasNumberField(
          label: "Radius",
          value: e.cornerRadius,
          min: TableRange.corner.min,
          max: TableRange.corner.max,
          width: 54,
          onChanged: (v) => write(e.copyWith(cornerRadius: v)),
          onCommit: commit,
        ),
        CanvasNumberField(
          label: "Picture size",
          value: e.pictureScale,
          min: TableRange.pictureScale.min,
          max: TableRange.pictureScale.max,
          decimals: 2,
          width: 62,
          onChanged: (v) => write(e.copyWith(pictureScale: v)),
          onCommit: commit,
        ),
        const CanvasHint(
            "Picture size is how much of its cell a picture fills, on top of "
            "the cell padding. Less than one leaves room round the outside, "
            "which the padding cannot do on its own -- that is the words' "
            "margin as well."),
      ];

  /// _typeFold is a boxed fold holding one of the table's two type kits.
  Widget _typeFold(String label, TextSpec spec, void Function(TextSpec) apply,
          String remember) =>
      boxed(
        context,
        CanvasExpander(
          label: label,
          remember: "${remember}Type",
          trailing: "${spec.fontSize.round()}",
          children: [
            labelType(TypeEdit(spec, apply, begin, commit),
                label: label, remember: remember),
          ],
        ),
      );
}

/// _TableRuleBits is one rule's fold in the Special cells section: which
/// cells it reaches, and what they look like.
class _TableRuleBits {
  _TableRuleBits(this.e, this.index, this.write, this.begin, this.commit);

  final TableElement e;
  final int index;
  final SettingsWrite write;
  final VoidCallback begin;
  final VoidCallback commit;

  TableRule get rule => e.rules[index];
  TableCellStyle get style => rule.look;

  /// put writes [next] as this rule, live, for a commit to end.
  void put(TableRule next) {
    begin();
    var out = [...e.rules];
    out[index] = next;
    write(e.copyWith(rules: out));
  }

  /// now writes [next] as this rule in one undo step.
  void now(TableRule next) {
    put(next);
    commit();
  }

  void styled(TableCellStyle next) => now(rule.copyWith(look: next));

  /// fold is the rule's fold: Which cells, then Look.
  Widget fold() => CanvasExpander(
        // Named for what it does, not "Rule 3", so the list reads unopened.
        label: ruleName(e, index),
        // Remembered like every section, so a rule being worked on stays open
        // when the element is reselected.
        remember: "tableRule$index",
        children: [
          _whichCells(),
          _look(),
        ],
      );

  /// _whichCells is which cells the rule takes: its column, its rows, and the
  /// text they match.
  Widget _whichCells() => CanvasControlGroup(label: "Which cells", children: [
        CanvasTextField(
          label: "Column",
          value: rule.column,
          hint: "any",
          width: 96,
          onChanged: (v) => put(rule.copyWith(column: v)),
          onCommit: commit,
        ),
        CanvasTextField(
          label: "Rows",
          value: rule.rows,
          hint: "any",
          width: 78,
          onChanged: (v) => put(rule.copyWith(rows: v)),
          onCommit: commit,
        ),
        CanvasTextField(
          label: "Text",
          value: rule.match,
          hint: "any",
          width: 96,
          onChanged: (v) => put(rule.copyWith(match: v)),
          onCommit: commit,
        ),
        CanvasDropdown<TableMatch>(
          label: "Matching",
          value: rule.how,
          width: 116,
          // Whole cell by default: "W" inside "Won" is not what typing W
          // means.
          options: [for (var m in TableMatch.values) (m, m.label)],
          onChanged: (v) => now(rule.copyWith(how: v)),
        ),
        const CanvasHint(
            "A whole word finds it on its own -- W in \"--- W\" but not in "
            "\"Won\" -- and draws its box round that word rather than round "
            "the cell.\n\n"
            "Column takes a heading -- Points -- or the same ranges the rows "
            "take. Rows counts from one and includes the header: 2 is one "
            "row, 2:4 a block of them, >1 everything under the header. Left "
            "blank either means any, which is what a rule about the other one "
            "wants."),
      ]);

  /// _lookField is one of the look's number fields, written as typed.
  Widget _lookField(String label, double value, SetRange range, double width,
          TableCellStyle Function(double) apply,
          {int decimals = 1}) =>
      CanvasNumberField(
        label: label,
        value: value,
        min: range.min,
        max: range.max,
        decimals: decimals,
        width: width,
        onChanged: (v) => put(rule.copyWith(look: apply(v))),
        onCommit: commit,
      );

  /// _look is what the cells it reaches look like, a row at a time: colours,
  /// type, room, edges, alignment.
  Widget _look() => CanvasControlGroup(label: "Look", children: [
        ..._colourRow(),
        const CanvasLineBreak(),
        ..._typeRow(),
        const CanvasLineBreak(),
        ..._roomRow(),
        const CanvasLineBreak(),
        ..._edgesRow(),
        const CanvasLineBreak(),
        ..._alignRow(),
      ]);

  List<Widget> _colourRow() => [
        CanvasColorButton(
          label: "Background",
          color: style.background,
          onChanged: (c) => styled(style.copyWith(background: c)),
        ),
        // Beside the colour it rounds, not three rows below.
        _lookField("Radius", style.radius, TableRange.lookRadius, 54,
            (v) => style.copyWith(radius: v)),
        CanvasColorButton(
          label: "Text",
          color: style.textColor,
          onChanged: (c) => styled(style.copyWith(textColor: c)),
        ),
        CanvasColorButton(
          label: "Border",
          color: style.borderColor,
          onChanged: (c) => styled(style.copyWith(borderColor: c)),
        ),
      ];

  List<Widget> _typeRow() => [
        _lookField("Size", style.fontScale, TableRange.lookSize, 54,
            (v) => style.copyWith(fontScale: v),
            decimals: 2),

        // A list, not a number: weight has nine values, and a scrubbed field
        // would move through nine hundred doing nothing between them.
        CanvasDropdown<int>(
          label: "Weight",
          value: style.weight,
          width: 98,
          options: const [
            (0, "As the cell"),
            ...fontWeights,
          ],
          onChanged: (v) => styled(style.copyWith(weight: v)),
        ),
        _lookField("Border w", style.borderWidth, TableRange.lookBorder, 58,
            (v) => style.copyWith(borderWidth: v)),
      ];

  /// _roomRow is the room the rule's cells take: least width and height, letter
  /// width and spacing, nudges and padding.
  List<Widget> _roomRow() => [
        _lookField("Min width", style.minWidth, TableRange.lookLeast, 62,
            (v) => style.copyWith(minWidth: v)),
        _lookField("Min height", style.minHeight, TableRange.lookLeast, 66,
            (v) => style.copyWith(minHeight: v)),
        // Only on a whole-cell rule: the pitch lays out the whole cell, so a
        // one-letter rule would respace the others.
        if (rule.match.isEmpty) ...[
          _lookField("Letter width", style.letterWidth, TableRange.letterWidth,
              66, (v) => style.copyWith(letterWidth: v)),
          _lookField(
              "Letter space",
              style.letterSpacing,
              TableRange.letterSpacing,
              66,
              (v) => style.copyWith(letterSpacing: v)),
        ],
        _lookField("Nudge X", style.nudgeX, TableRange.nudge, 58,
            (v) => style.copyWith(nudgeX: v)),
        _lookField("Nudge Y", style.nudgeY, TableRange.nudge, 58,
            (v) => style.copyWith(nudgeY: v)),
        _lookField("Text space", style.textPad, TableRange.textPad, 62,
            (v) => style.copyWith(textPad: v)),
        _lookField("Padding", style.inset, TableRange.inset, 54,
            (v) => style.copyWith(inset: v)),
      ];

  /// _edgesRow is which edges of the rule's cells get a border, whether its
  /// look fills the cell, and redaction.
  List<Widget> _edgesRow() => [
        // Which edges get the border: four buttons, as top and bottom are two
        // decisions, not a named style.
        for (var (at, icon, name) in const [
          (0, Icons.border_top, "Top"),
          (1, Icons.border_right, "Right"),
          (2, Icons.border_bottom, "Bottom"),
          (3, Icons.border_left, "Left"),
        ])
          CanvasIconButton(
            icon: icon,
            tooltip: "$name border",
            active: style.sides[at],
            onPressed: () {
              var sides = [...style.sides];
              sides[at] = !sides[at];
              styled(style.copyWith(sides: sides));
            },
          ),
        CanvasToggle(
          label: "Fill the cell",
          value: !style.hug,
          onChanged: (v) => styled(style.copyWith(hug: !v)),
        ),
        // Only on a whole-cell rule: a word rule draws its own chip, and a
        // bar over one word belongs in its own cell.
        if (rule.match.isEmpty)
          CanvasToggle(
            key: ValueKey("tableRedact$index"),
            label: "Redact",
            value: style.redact,
            onChanged: (v) => styled(style.copyWith(redact: v)),
          ),
      ];

  /// _alignRow is how the rule's cells line up across and down, and the way to
  /// remove the rule.
  List<Widget> _alignRow() => [
        // On the rule, not only the table's type: a numbers column wants
        // right alignment and the names beside it do not.
        CanvasDropdown<String>(
          label: "Align",
          value: style.align?.name ?? "",
          width: 96,
          options: [
            ("", "As the cell"),
            for (var a in TextAlignSpec.values) (a.name, a.label),
          ],
          onChanged: (v) => styled(v.isEmpty
              ? style.copyWith(clearAlign: true)
              : style.copyWith(align: TextAlignSpec.fromName(v))),
        ),
        CanvasDropdown<String>(
          label: "Vertical",
          value: style.verticalAlign?.name ?? "",
          width: 96,
          options: [
            ("", "As the cell"),
            for (var a in VerticalAlignSpec.values) (a.name, a.label),
          ],
          onChanged: (v) => styled(v.isEmpty
              ? style.copyWith(clearVerticalAlign: true)
              : style.copyWith(verticalAlign: VerticalAlignSpec.fromName(v))),
        ),
        // At the foot of the rule it removes, not one per rule beside Add.
        CanvasIconButton(
          icon: Icons.delete_outline,
          tooltip: "Remove this rule",
          onPressed: () {
            begin();
            write(e.copyWith(rules: [...e.rules]..removeAt(index)));
            commit();
          },
        ),
        const CanvasHint(
            "Size multiplies the cell's own font size and weight overrides "
            "it, so a column can be made bigger or bolder without giving it "
            "a font of its own. A rule that names a word draws its box round "
            "the word; one that names a row or a column draws a single box "
            "round all of it, and Fill the cell takes the whole cell instead. "
            "Padding is the room round the word, or the amount taken off the "
            "inside of a band. Text space is room either side of the words "
            "themselves, which is what alignment needs to be usable -- pushed "
            "left or right they otherwise sit against the edge of the cell.\n\n"
            "Min width and min height stop a box shrinking to its letters, "
            "which is what makes a row of chips one size rather than three -- "
            "a W is wider than an L. The same number in both makes them "
            "square.\n\n"
            "Letter width gives every character in the cell a slot of the "
            "same width, and letter space is the gap between the slots. That "
            "is what lines a row of boxes up: a W is wider than an L, so "
            "without it no amount of spacing puts them in the same places. "
            "Set them on a rule with no text -- one about the column -- since "
            "the pitch is how the whole cell is laid out. Then a rule that "
            "names a letter draws its box on those slots, and min height "
            "makes the box taller than the letters.\n\n"
            "Nudge moves the letter inside its box, for the letters whose "
            "ink does not sit in the middle of the room the font gives them "
            "-- a W often does not. The box stays where it is, since the "
            "boxes being in line is the point of a letter width."),
      ];
}

/// _sheetSource is where a table's numbers come from while its sheet is
/// typed in, with the way to connect it.
Widget _sheetSource(
    BuildContext context, CanvasController controller, TableElement e) {
  var sheet = controller.sheetById(e.sheet?.sheet ?? "");
  return CanvasExpander(
    key: const ValueKey("tableSheetSource"),
    label: "Data source",
    remember: "tableSource",
    trailing: "Typed in",
    children: [
      Text(
          "Typed into its sheet “${sheet?.name ?? ""}”. Connect it to a web "
          "address or a file in the Data Studio.",
          style: const TextStyle(fontSize: 12)),
      const SizedBox(height: 6),
      dataStudioButton(controller, e),
    ],
  );
}
