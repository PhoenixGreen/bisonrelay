part of 'data_table_design.dart';

// The panel for the table as a whole: its look, data, rows and columns. Part of
// _TableDesignState: its fields, lifecycle and build are in
// data_table_design.dart.

extension _TableWholePanel on _TableDesignState {
  /// _wholeTablePanel is the panel for the table as a whole: its quick strip,
  /// then style, data, header words, cells, lines, layout and rows.
  (List<Widget>, List<Widget>) _wholeTablePanel(BuildContext context) {
    var st = dataStyleNamed(t.dataStyle);
    var link = linkOf(t);
    var linked = link != null && c.sheetById(link.sheet) != null;
    return (
      _wholeTableQuick(),
      [
        studioStyleSection(
            id: "table",
            e: t,
            style: st,
            summary: st?.name ?? "Its own",
            onPick: (s) => _write.set(tableInStyle(t, s)),
            controller: c,
            write: _write,
            help: "Its colours, typefaces, rules and corners at once; the "
                "cells and their styles stay."),
        if (linked) _rowsShown(context, link),
        _stylesOnItSection(),
        // The cells' face, size and colour are in the strip at the top; the
        // header row's here, beside them.
        _headerWordsSection(),
        _cellsSection(),
        _linesSection(),
        _layoutSection(),
        // Sharp at any size, its words still words.
        studioSaveSection(context,
            id: "table",
            e: t,
            controller: c,
            images: c.images,
            what: (f) => "This table as an $f: lines and words, not pixels",
            help: "Its words stay words and its lines stay lines, so it "
                "prints sharp and can be edited in a drawing program. "
                "Pictures in its cells go in as pictures."),
        studioSection(
            remember: "table.motion",
            icon: Icons.animation,
            title: "Motion",
            summary: t.turn.label,
            children: [
              studioGroup(
                  "",
                  [
                    studioSeg<TableTurn>(
                        id: "tableTurn",
                        label: "Arrives",
                        value: t.turn,
                        options: [for (var v in TableTurn.values) (v, v.label)],
                        onChanged: (v) => _write.set(t.copyWith(turn: v))),
                  ],
                  help: "Whole, or a row or a column at a time, as it "
                      "arrives on the canvas."),
            ]),
      ]
    );
  }

  /// _cellsSection is Cells: fill, stripes and padding.
  Widget _cellsSection() {
    var padSaid = t.evenPadding
        ? "padding ${t.cellPadding.round()}"
        : "padding each side";
    return studioSection(
        remember: "table.cells",
        icon: Icons.grid_on,
        title: "Cells",
        summary: [
          t.cellFill.a > 0 ? "Filled" : "No fill",
          t.zebra ? "striped" : "plain",
          padSaid,
        ].join(" · "),
        children: [
          studioGroup("", [
            studioRow([
              _swatches("tableCellFill", "Fill", t.cellFill,
                  (v) => _write.set(t.copyWith(cellFill: v))),
              if (t.zebra)
                _swatches(
                    "tableZebraFill",
                    "Stripe",
                    t.zebraFill,
                    (v) => _write
                        .set(t.copyWith(zebraFill: v.withValues(alpha: 0.1))))
              else
                const SizedBox.shrink(),
            ]),
            StudioSwitchRow(
                key: const ValueKey("tableZebra"),
                label: "Stripes",
                note: "every other row",
                value: t.zebra,
                onChanged: (v) => _write.set(t.copyWith(zebra: v))),
          ]),
          _paddingGroup(),
        ]);
  }

  /// _wholeTableQuick is the whole table's strip: style, canvas colours,
  /// and the cells' typeface, size and colour.
  List<Widget> _wholeTableQuick() {
    var st = dataStyleNamed(t.dataStyle);
    return [
      studioRow([
        studioDrop<String>(
            key: const ValueKey("tableQuickStyle"),
            label: "Style",
            value: st?.name ?? "",
            options: [
              if (st == null) ("", "Its own"),
              for (var s in dataStyles) (s.name, s.name),
            ],
            onChanged: (name) {
              if (dataStyleNamed(name) case var s?) {
                _write.set(tableInStyle(t, s));
              }
            }),
        studioButton("Canvas colours",
            key: const ValueKey("tableDesignMatchCanvas"),
            icon: Icons.format_paint_outlined,
            tooltip:
                "Colours taken from the canvas's background and what is on it",
            onPressed: () {
          _write.set(
              tableInColours(t, canvasColoursOf(c.document, except: t.id)));
        }),
      ], flex: [
        3,
        2
      ]),
      const SizedBox(height: 8),
      studioRow([
        _typeface("tableCellFont", t.cellSpec,
            (spec) => _write.set(t.copyWith(cellSpec: spec))),
        _slider(
            "Size",
            t.cellSpec.fontSize,
            TableRange.typeSize,
            20,
            (v) => _write
                .live(t.copyWith(cellSpec: t.cellSpec.copyWith(fontSize: v)))),
        _swatches(
            "tableCellInk",
            "Words",
            t.cellSpec.color,
            (v) =>
                _write.set(t.copyWith(cellSpec: t.cellSpec.copyWith(color: v))),
            none: false),
      ], flex: [
        3,
        2,
        2
      ]),
    ];
  }

  /// _stylesOnItSection is the styles on the table, each lit on the stage when
  /// hovered.
  Widget _stylesOnItSection() => studioSection(
          remember: "table.styles",
          icon: Icons.auto_fix_high,
          title: "Styles on it",
          count: t.rules.length,
          summary: t.rules.isEmpty
              ? "None yet"
              : "${t.rules.where((r) => !r.off).length} on · hover one to see what it reaches",
          open: true,
          children: [
            for (var (name, indices) in ruleGroups(t))
              studioGroup(
                  "$name · ${indices.length}", _styleList(context, indices)),
            studioGroup("", [
              if (t.rules.isEmpty)
                const StudioNote(
                    "None yet. Click a column, row or cell and add one there."),
              studioChips([
                (
                  "+ New style",
                  const ValueKey("tableDesignNewStyle"),
                  () => setState(() {
                        _pointing = true;
                        _options = null;
                      })
                ),
              ]),
            ]),
          ]);

  Widget _headerWordsSection() => studioSection(
          remember: "table.words",
          icon: Icons.title,
          title: "Header words",
          summary: [
            t.headerSpec.fontFamily,
            "${t.headerSpec.fontSize.round()}px",
            fontWeightName(t.headerSpec.weight).toLowerCase(),
          ].join(" · "),
          children: [
            studioGroup("", [
              ..._headerWords(),
              studioButton("All of the header row",
                  key: const ValueKey("tableToHeader"),
                  icon: Icons.chevron_right,
                  onPressed: () => _pick(TablePart.header)),
            ]),
          ]);

  /// _paddingGroup is the cells' padding: one figure, or each side.
  Widget _paddingGroup() => studioGroup("Padding", [
        // One figure until somebody wants four: a title row often wants
        // more above and below.
        studioSeg<bool>(
            id: "tablePadSides",
            value: t.evenPadding,
            options: const [(true, "All the same"), (false, "Each side")],
            onChanged: (even) => _write.set(even
                ? t.copyWith(evenPadding: true)
                : t.copyWith(
                    padTop: t.topPad,
                    padRight: t.rightPad,
                    padBottom: t.bottomPad,
                    padLeft: t.leftPad))),
        if (t.evenPadding)
          studioRow([
            _slider("Padding", t.cellPadding, TableRange.padding, 10,
                (v) => _write.live(t.copyWith(cellPadding: v))),
            _slider("Pictures", t.pictureScale, TableRange.pictureScale, 1,
                (v) => _write.live(t.copyWith(pictureScale: v)),
                percent: true, step: 0.05),
          ])
        else ...[
          studioRow([
            _slider("Top", t.topPad, TableRange.padding, t.cellPadding,
                (v) => _write.live(t.copyWith(padTop: v))),
            _slider("Bottom", t.bottomPad, TableRange.padding, t.cellPadding,
                (v) => _write.live(t.copyWith(padBottom: v))),
          ]),
          studioRow([
            _slider("Left", t.leftPad, TableRange.padding, t.cellPadding,
                (v) => _write.live(t.copyWith(padLeft: v))),
            _slider("Right", t.rightPad, TableRange.padding, t.cellPadding,
                (v) => _write.live(t.copyWith(padRight: v))),
          ]),
          studioRow([
            _slider("Pictures", t.pictureScale, TableRange.pictureScale, 1,
                (v) => _write.live(t.copyWith(pictureScale: v)),
                percent: true, step: 0.05),
            const SizedBox.shrink(),
          ]),
        ],
      ]);

  /// _linesSection is Lines and corners: the rules, their colour and
  /// thickness, the outline and the corners.
  Widget _linesSection() => studioSection(
          remember: "table.lines",
          icon: Icons.border_all,
          title: "Lines and corners",
          summary: [
            t.grid == TableGrid.none
                ? "No lines"
                : "${t.grid.label} · ${t.gridWidth.toStringAsFixed(t.gridWidth % 1 == 0 ? 0 : 1)}px",
            "corners ${t.cornerRadius.round()}",
          ].join(" · "),
          children: [
            studioGroup("", [
              studioSeg<TableGrid>(
                  id: "tableGrid",
                  label: "Lines",
                  value: t.grid,
                  options: [
                    for (var g in TableGrid.values)
                      (g, g.label.replaceAll(" only", ""))
                  ],
                  onChanged: (v) => _write.set(t.copyWith(grid: v))),
              if (t.grid != TableGrid.none)
                studioRow([
                  _swatches("tableGridColour", "Colour", t.gridColor,
                      (v) => _write.set(t.copyWith(gridColor: v)),
                      none: false),
                  _slider("Thickness", t.gridWidth, (min: 0, max: 6), 1,
                      (v) => _write.live(t.copyWith(gridWidth: v)),
                      decimals: 1, step: 0.5),
                ]),
              studioRow([
                _slider("Corners", t.cornerRadius, TableRange.corner, 6,
                    (v) => _write.live(t.copyWith(cornerRadius: v))),
                const SizedBox.shrink(),
              ]),
              StudioSwitchRow(
                  key: const ValueKey("tableOutline"),
                  label: "Outline round it",
                  value: t.showOutline,
                  onChanged: (v) => _write.set(t.copyWith(showOutline: v))),
            ]),
          ]);

  /// _layoutSection is Layout: header row and column, column sizing, and
  /// rows drawn as cards apart.
  Widget _layoutSection() => studioSection(
          remember: "table.layout",
          icon: Icons.view_quilt_outlined,
          title: "Layout",
          summary: [
            t.headerRow ? "Header row" : "No header row",
            if (t.headerColumn) "header column",
            switch (t.columnSizing) {
              ColumnSizing.fit => "fit to contents",
              ColumnSizing.even => "even columns",
              ColumnSizing.dragged => "columns as dragged",
            },
            if (t.cards) "cards apart",
          ].join(" · "),
          children: [
            studioGroup("", [
              StudioSwitchRow(
                  key: const ValueKey("tableHeaderRow"),
                  label: "Header row",
                  value: t.headerRow,
                  onChanged: (v) => _write.set(t.copyWith(headerRow: v))),
              StudioSwitchRow(
                  key: const ValueKey("tableHeaderColumn"),
                  label: "Header column",
                  note: "the first",
                  value: t.headerColumn,
                  onChanged: (v) => _write.set(t.copyWith(headerColumn: v))),
              studioSeg<ColumnSizing>(
                  id: "tableColumns",
                  label: "Column widths",
                  value: t.columnSizing,
                  options: [for (var s in t.sizingsOffered) (s, s.label)],
                  onChanged: (v) => _write.set(t.withColumnSizing(v))),
              studioSeg<bool>(
                  id: "tableGroupRows",
                  label: "Rows with only a first cell",
                  value: t.groupRows,
                  options: const [
                    (false, "Like the rest"),
                    (true, "Headings across")
                  ],
                  onChanged: (v) => _write.set(t.copyWith(groupRows: v))),
              studioSeg<bool>(
                  id: "tableCards",
                  label: "Columns after the first",
                  value: t.cards,
                  options: const [(false, "One table"), (true, "Cards apart")],
                  onChanged: (v) => _write.set(t.copyWith(cards: v))),
              if (t.cards && t.columnCount > 1)
                studioRow([
                  studioDrop<int?>(
                      key: const ValueKey("tablePicked"),
                      label: "Raised card",
                      value: (t.picked ?? 0) < t.columnCount ? t.picked : null,
                      options: [
                        (null, "None"),
                        for (var col = 1; col < t.columnCount; col++)
                          (
                            col,
                            t.cell(0, col).trim().isEmpty
                                ? "Column ${col + 1}"
                                : t.cell(0, col).trim()
                          ),
                      ],
                      onChanged: (v) => _write
                          .set(t.copyWith(picked: v, noPicked: v == null))),
                  if (t.picked != null)
                    studioText(
                        key: const ValueKey("tableRibbon"),
                        label: "Its ribbon",
                        value: t.ribbon,
                        hint: "Most popular",
                        onChanged: (v) => _write.live(t.copyWith(ribbon: v)))
                  else
                    const SizedBox.shrink(),
                ]),
            ]),
          ]);

  /// _rowsShown is which of its sheet's rows the table shows, and in what
  /// order: its own, the sheet left as it is.
  Widget _rowsShown(BuildContext context, SheetLink link) {
    var sheet = c.sheetById(link.sheet)!;

    var columns = [
      for (var col = 0; col < link.range.cols; col++)
        (col, sheetColumnName(sheet, link, col)),
    ];
    String name(int col) =>
        columns.firstWhere((x) => x.$1 == col, orElse: () => (col, "?")).$2;
    var sorted = link.sortBy != null;
    return studioSection(
        remember: "table.rows",
        icon: Icons.format_list_numbered,
        title: "Rows",
        summary: [
          link.top <= 0
              ? "Every row"
              : "${sorted ? "Top" : "First"} ${link.top}",
          sorted
              ? "by ${name(link.sortBy!)}, ${link.descending ? "largest" : "smallest"} first"
              : "the sheet's order",
          if (link.whereColumn case var w? when link.where.trim().isNotEmpty)
            "${name(w)} ${link.where.trim()}",
        ].join(" · "),
        children: [
          studioGroup(
              "",
              [
                studioRow([
                  studioSeg<int>(
                      id: "tableRowsTop",
                      label: "Show",
                      value: link.top > 0 ? (link.top) : 0,
                      options: [
                        (0, "Every row"),
                        (link.top > 0 ? link.top : 5, sorted ? "Top" : "First"),
                      ],
                      onChanged: (n) => _setRowsLink(link.copyWith(top: n))),
                  if (link.top > 0)
                    studioStepper(
                        key: const ValueKey("tableRowsHowMany"),
                        label: "How many",
                        value: link.top.toDouble(),
                        min: 1,
                        max: SheetLink.topMost.toDouble(),
                        onChanged: (v) =>
                            _setRowsLink(link.copyWith(top: v.round())))
                  else
                    const SizedBox.shrink(),
                ], flex: [
                  3,
                  2
                ]),
              ],
              help: "Which of the sheet's rows this table shows, and in what "
                  "order. The sheet isn't changed: a table can show every "
                  "club while a chart of the same sheet shows the top five."),
          _rowsOrderGroup(link, columns),
          _rowsWhereGroup(link, columns),
        ]);
  }

  /// _setRowsLink ends any live edit and writes [next] as the table's link.
  void _setRowsLink(SheetLink next) {
    _write.end();
    c.setLink(t, next);
  }

  /// _rowsOrderGroup is In order of: the sheet's own order or a column,
  /// either way, and whether the first column keeps its place.
  Widget _rowsOrderGroup(SheetLink link, List<(int, String)> columns) {
    var sorted = link.sortBy != null;
    return studioGroup("In order of", [
      studioRow([
        studioDrop<int?>(
            key: const ValueKey("tableRowsSort"),
            value: link.columnIn(link.sortBy),
            options: [(null, "The sheet's own order"), ...columns],
            onChanged: (v) => _setRowsLink(link.copyWith(sortBy: v))),
        if (sorted)
          studioSeg<bool>(
              id: "tableRowsOrder",
              value: link.descending,
              options: const [(true, "Largest"), (false, "Smallest")],
              onChanged: (v) => _setRowsLink(link.copyWith(descending: v)))
        else
          const SizedBox.shrink(),
      ]),
      // A league's positions stay 1, 2, 3 while the clubs move.
      if (sorted)
        studioSeg<bool>(
            id: "tableRowsNumbering",
            label: "First column",
            value: link.numbering,
            options: const [
              (true, "Keeps its place"),
              (false, "Moves with its row")
            ],
            onChanged: (v) => _setRowsLink(link.copyWith(numbering: v))),
    ]);
  }

  /// _rowsWhereGroup is Only where: a column and what it must be.
  Widget _rowsWhereGroup(SheetLink link, List<(int, String)> columns) =>
      studioGroup("Only where", [
        studioRow([
          studioDrop<int?>(
              key: const ValueKey("tableRowsWhere"),
              value: link.columnIn(link.whereColumn),
              options: [(null, "Every row"), ...columns],
              onChanged: (v) => _setRowsLink(link.copyWith(whereColumn: v))),
          if (link.whereColumn != null)
            studioText(
                key: const ValueKey("tableRowsIs"),
                value: link.where,
                hint: "is: >5, Arsenal, <>0",
                onChanged: (v) => _write
                    .live(withLink(t, link.copyWith(where: v)) as TableElement))
          else
            const SizedBox.shrink(),
        ]),
      ]);
}
