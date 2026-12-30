import 'package:flutter/material.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/data_sync.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/data/data_studio_side.dart'
    show FindingMenu, menuMost;
import 'package:bruig/plugin_system/canvas/ui/settings/panel_parts.dart'
    show panelRow, cell;

// data_view_settings.dart is the top of a Data element's quick settings:
// table or chart, and which canvas sheet.

/// dataViewStrip is [e]'s View and Sheet.
Widget dataViewStrip(CanvasController controller, CanvasElement e) {
  var sheets = controller.document.sheets;
  return panelRow([
    cell(
        CanvasSegmented<ElementKind>(
          key: const ValueKey("dataView"),
          value: e.kind,
          options: const [
            (ElementKind.table, "Table"),
            (ElementKind.chart, "Chart"),
          ],
          keyOf: (k) => "dataView-${k.name}",
          onChanged: (k) => controller.showDataAs(e, k),
        ),
        flex: 3,
        min: 120),
    if (sheets.isNotEmpty) cell(_sheetMenu(controller, e), flex: 3, min: 120),
  ]);
}

/// _sheetMenu is which sheet [e] shows; past menuMost sheets, found by
/// typing (FindingMenu).
Widget _sheetMenu(CanvasController controller, CanvasElement e) {
  var link = linkOf(e);
  var sheets = controller.document.sheets;
  var value = sheets.any((s) => s.id == link?.sheet) ? link!.sheet : "";
  var options = [
    if (value.isEmpty) ("", "—"),
    for (var s in sheets) (s.id, s.name),
  ];
  Widget menu(List<(String, String)> listed) => CanvasDropdown<String>(
        key: const ValueKey("dataSheet"),
        label: "Sheet",
        value: value,
        options: listed,
        onChanged: (id) {
          if (id.isNotEmpty) controller.showSheet(e, id);
        },
      );
  if (options.length <= menuMost) return menu(options);
  return FindingMenu<String>(
      options: options,
      value: value,
      findKey: const ValueKey("dataSheetFind"),
      menu: menu);
}

/// dataStudioButton opens the Data Studio on [e]'s sheet, [e] picked.
Widget dataStudioButton(CanvasController controller, CanvasElement e) {
  var link = linkOf(e);
  return CanvasTextButton(
    key: const ValueKey("dataOpenStudio"),
    label: "Data Studio",
    icon: Icons.table_view_outlined,
    onPressed: link == null
        ? null
        : () => controller.openDataStudio(link.sheet, view: e.id),
  );
}

/// studioOpener opens the Data Studio on the sheet [e] views, [e] picked:
/// one made from its own data if it views none (see sheetFor). Null where
/// it views none and the canvas has no room for another (sheetsFull), so
/// nothing offers what cannot be done.
VoidCallback? studioOpener(CanvasController controller, CanvasElement e) {
  var link = linkOf(e);
  if ((link == null || controller.sheetById(link.sheet) == null) &&
      controller.sheetsFull) {
    return null;
  }
  return () {
    var id = controller.sheetFor(e.id);
    if (id != null) controller.openDataStudio(id, view: e.id);
  };
}

/// _thenBy is [levels] with level [i] set to [level], or with it and the
/// levels after it taken off where [level] is null.
List<SortLevel> _thenBy(List<SortLevel> levels, int i, SortLevel? level) => [
      for (var (j, l) in levels.indexed)
        if (j < i) l,
      if (level != null) level,
      for (var (j, l) in levels.indexed)
        if (j > i && level != null) l,
    ];

/// dataRowsGroup is which rows of its range [e] shows, in its own order,
/// the sheet untouched (a table of 20 clubs, a chart of the top 5).
Widget dataRowsGroup(CanvasController controller, CanvasElement e) {
  var link = linkOf(e);
  var sheet = link == null ? null : controller.sheetById(link.sheet);
  if (link == null || sheet == null) return const SizedBox.shrink();
  void set(SheetLink next) => controller.setLink(e, next);
  var columns = [
    for (var c = 0; c < link.range.cols; c++)
      (c, sheetColumnName(sheet, link, c)),
  ];
  return CanvasControlGroup(
    key: const ValueKey("dataRows"),
    label: "Rows shown",
    help: "Which of its rows this one shows, and in what order. The sheet "
        "isn't changed: a table can show every club while a chart of the "
        "same sheet shows the top five.",
    children: [
      _sortRow(link, columns, set),
      // Each decides only the rows the one before left equal: a league's
      // goal difference, then goals scored.
      if (link.sortBy != null)
        for (var i = 0; i < SheetLink.maxThenBy && i <= link.thenBy.length; i++)
          _thenByRow(link, i, columns, set),
      // A table's positions stay 1, 2, 3 while its rows are sorted.
      if (e is TableElement && link.sortBy != null)
        CanvasToggle(
          key: const ValueKey("dataRowsNumbering"),
          label: "First column keeps its place",
          value: link.numbering,
          onChanged: (v) => set(link.copyWith(numbering: v)),
        ),
      CanvasDropdown<int>(
        key: const ValueKey("dataRowsTop"),
        label: "Show",
        value: link.top,
        options: [
          (0, "Every row"),
          for (var n in link.topsOffered)
            (n, link.sortBy != null ? "The top $n" : "The first $n"),
        ],
        onChanged: (n) => set(link.copyWith(top: n)),
      ),
      _whereRow(controller, e, link, columns, set),
    ],
  );
}

/// _sortRow is the column [link]'s rows are sorted by, and which way.
Widget _sortRow(SheetLink link, List<(int, String)> columns,
        void Function(SheetLink next) set) =>
    panelRow([
      cell(
          CanvasDropdown<int?>(
            key: const ValueKey("dataRowsSort"),
            label: "Sort by",
            value: link.columnIn(link.sortBy),
            options: [(null, "The sheet's order"), ...columns],
            onChanged: (c) => set(link.copyWith(sortBy: c)),
          ),
          flex: 3),
      if (link.sortBy != null)
        cell(
            CanvasSegmented<bool>(
              key: const ValueKey("dataRowsOrder"),
              value: link.descending,
              options: const [(true, "Largest"), (false, "Smallest")],
              keyOf: (d) => "dataRowsOrder-$d",
              onChanged: (d) => set(link.copyWith(descending: d)),
            ),
            flex: 3),
    ]);

/// _thenByRow is [link]'s sort level [i] after the first: its column, and
/// which way where it has one.
Widget _thenByRow(SheetLink link, int i, List<(int, String)> columns,
        void Function(SheetLink next) set) =>
    panelRow([
      cell(
          CanvasDropdown<int?>(
            key: ValueKey("dataRowsThen-$i"),
            label: "Then by",
            value: i < link.thenBy.length
                ? link.columnIn(link.thenBy[i].column)
                : null,
            options: [(null, "—"), ...columns],
            onChanged: (c) => set(link.copyWith(
                thenBy: _thenBy(link.thenBy, i,
                    c == null ? null : (column: c, descending: true)))),
          ),
          flex: 3),
      if (i < link.thenBy.length)
        cell(
            CanvasSegmented<bool>(
              key: ValueKey("dataRowsThenOrder-$i"),
              value: link.thenBy[i].descending,
              options: const [(true, "Largest"), (false, "Smallest")],
              keyOf: (d) => "dataRowsThenOrder-$i-$d",
              onChanged: (d) => set(link.copyWith(
                  thenBy: _thenBy(link.thenBy, i,
                      (column: link.thenBy[i].column, descending: d)))),
            ),
            flex: 3),
    ]);

/// _whereRow is the column [e]'s rows are filtered on, and what it is to
/// hold.
Widget _whereRow(CanvasController controller, CanvasElement e, SheetLink link,
        List<(int, String)> columns, void Function(SheetLink next) set) =>
    panelRow([
      cell(
          CanvasDropdown<int?>(
            key: const ValueKey("dataRowsWhere"),
            label: "Only where",
            value: link.columnIn(link.whereColumn),
            options: [(null, "—"), ...columns],
            onChanged: (c) => set(link.copyWith(whereColumn: c)),
          ),
          flex: 3),
      if (link.whereColumn != null)
        cell(
            CanvasTextField(
              key: const ValueKey("dataRowsIs"),
              label: "is",
              value: link.where,
              hint: ">5, Arsenal, <>0",
              // A typed word is one undo step, not one per key.
              onChanged: (v) {
                controller.beginInteraction();
                controller.setLink(e, link.copyWith(where: v), transient: true);
              },
              onCommit: controller.endInteraction,
            ),
            flex: 2),
    ]);
