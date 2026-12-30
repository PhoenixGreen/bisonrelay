part of 'data_table_design.dart';

// The panel for a style: what it applies to, its rules and its look. Part of
// _TableDesignState: its fields, lifecycle and build are in
// data_table_design.dart.

extension _TableStylePanel on _TableDesignState {
  /// _stylePanel is style [i]'s panel: its strip, then a section each for
  /// what it reaches, its look, its lines and fine placement.
  (List<Widget>, List<Widget>) _stylePanel(BuildContext context, int i) => (
        _styleQuick(context, i),
        [
          _styleReachSection(context, i),
          _styleLookSection(i),
          _styleLinesSection(i),
          _styleFineSection(i),
        ]
      );

  /// _styleQuick is a style's strip: step 2 of making one, what makes it do
  /// nothing, its name, and switch off, copy, paste, duplicate, move and
  /// delete.
  List<Widget> _styleQuick(BuildContext context, int i) {
    var rule = t.rules[i];
    var s = rule.look;
    var idle = ruleIdle(t, rule);
    return [
      if (_made) ...[
        _note(
            "Step 2 of 2: its look. It names itself from what it reaches "
            "and looks like, until you type a name.",
            color: ThemeNotifier.of(context).colors.primary),
        const SizedBox(height: 6),
        studioButtons([
          studioButton("Done",
              key: const ValueKey("tableNewDone"),
              primary: true,
              onPressed: () => _pick(TablePart.table)),
        ]),
        const SizedBox(height: 8),
      ],
      if (idle != null) ...[
        _note("Does nothing: $idle.", color: StudioInk.amber),
        const SizedBox(height: 6),
      ],
      studioRow([
        studioText(
          key: ValueKey("tableStyleName-$i"),
          label: "Name",
          value: rule.name,
          hint: ruleName(t.copyWith(rules: [rule.copyWith(name: "")]), 0),
          onChanged: (v) => _setRule(i, rule.copyWith(name: v), live: true),
        ),
      ]),
      const SizedBox(height: 8),
      studioButtons([
        studioButton(rule.off ? "Switch on" : "Switch off",
            key: const ValueKey("tableStyleOff"),
            icon: rule.off
                ? Icons.visibility_outlined
                : Icons.visibility_off_outlined,
            onPressed: () => _setRule(i, rule.copyWith(off: !rule.off))),
        studioButton("Copy look",
            key: const ValueKey("tableStyleCopy"),
            onPressed: () => setState(() => _copied = s)),
        studioButton("Paste look",
            key: const ValueKey("tableStylePaste"),
            onPressed: _copied == null ? null : () => _styleLook(i, _copied!)),
        studioButton("Duplicate", key: const ValueKey("tableStyleDuplicate"),
            onPressed: () {
          var rules = [...t.rules]..insert(
              i + 1,
              rule.copyWith(
                  name: rule.name.isEmpty ? "" : "${rule.name} (copy)"));
          _write.set(t.copyWith(rules: rules));
          _pick(TablePart.rule(i + 1));
        }),
        studioButton("Earlier",
            key: const ValueKey("tableStyleEarlier"),
            icon: Icons.arrow_upward,
            tooltip: "Applied before the one above it",
            onPressed: i == 0 ? null : () => _move(i, -1)),
        studioButton("Later",
            key: const ValueKey("tableStyleLater"),
            icon: Icons.arrow_downward,
            tooltip: "Applied after the one below it, so it wins",
            onPressed: i == t.rules.length - 1 ? null : () => _move(i, 1)),
        studioButton("Delete",
            key: const ValueKey("tableStyleDelete"),
            icon: Icons.delete_outline, onPressed: () {
          _write.set(t.copyWith(rules: [...t.rules]..removeAt(i)));
          _pick(TablePart.table);
        }),
      ]),
    ];
  }

  /// _styleReachSection is What it reaches: a column, rows, when, and only
  /// where it says.
  Widget _styleReachSection(BuildContext context, int i) {
    var rule = t.rules[i];
    var columns = <(String, String)>[
      ("", "Every column"),
      for (var col = 0; col < t.columnCount; col++)
        (columnKey(t, col), t.columnName(col)),
    ];
    var colValue = rule.column.trim();
    if (!columns.any((o) => o.$1.toLowerCase() == colValue.toLowerCase())) {
      columns.add((colValue, spanWords(colValue, "column")));
    } else {
      colValue = columns
          .firstWhere((o) => o.$1.toLowerCase() == colValue.toLowerCase())
          .$1;
    }
    var rowsKind = switch (rule.rows.trim()) {
      "" => "",
      "1" when t.headerRow => "1",
      ">1" when t.headerRow => ">1",
      _ => "some",
    };
    return studioSection(
        remember: "table.styleReach",
        icon: Icons.place_outlined,
        title: "What it reaches",
        summary: ruleReach(t, rule),
        open: true,
        children: [
          studioGroup("", [
            studioDrop<String>(
              key: ValueKey("tableStyleColumn-$i"),
              label: "Column",
              value: colValue,
              options: columns,
              onChanged: (v) => _setRule(i, rule.copyWith(column: v)),
            ),
            ..._styleRows(i, rule, rowsKind),
            if (rule.keys.isEmpty &&
                rowsKind == "some" &&
                keyColumnOf(t) >= 0 &&
                _followable(rule))
              studioButtons([
                studioButton("Follow who is there now",
                    key: const ValueKey("tableStyleFollow"),
                    onPressed: () => _setRule(i, _followed(rule))),
              ]),
          ]),
          ..._whenPart(context, i, rule),
          studioGroup("Only where it says", [
            studioText(
              key: ValueKey("tableStyleMatch-$i"),
              value: rule.match,
              hint: "Words to look for (empty: every cell)",
              onChanged: (v) =>
                  _setRule(i, rule.copyWith(match: v), live: true),
            ),
            if (rule.match.isNotEmpty)
              studioSeg<TableMatch>(
                  id: "tableStyleHow",
                  label: "Found as",
                  value: rule.how,
                  options: [for (var m in TableMatch.values) (m, m.label)],
                  onChanged: (v) => _setRule(i, rule.copyWith(how: v))),
          ]),
        ]);
  }

  /// _styleLookSection is Its look: fill, words, size, weight, alignment and
  /// the box round them.
  Widget _styleLookSection(int i) {
    var rule = t.rules[i];
    var s = rule.look;
    var lookSaid = [
      if (s.background.a > 0) "filled",
      if (s.textColor.a > 0) "coloured words",
      if (s.weight > 0) fontWeightName(s.weight).toLowerCase(),
      if ((s.fontScale - 1).abs() > 0.01) "${(s.fontScale * 100).round()}%",
      if (s.align case var a?) "lined up ${a.label.toLowerCase()}",
      if (s.verticalAlign case var a?) "at the ${a.label.toLowerCase()}",
    ];
    return studioSection(
        remember: "table.styleLook",
        icon: Icons.palette_outlined,
        title: "Its look",
        summary: lookSaid.isEmpty ? "As the table" : lookSaid.join(" · "),
        open: true,
        children: [
          studioGroup("", [
            studioRow([
              _swatches("tableStyleFill", "Fill", s.background,
                  (v) => _styleLook(i, s.copyWith(background: v))),
              _swatches("tableStyleInk", "Words", s.textColor,
                  (v) => _styleLook(i, s.copyWith(textColor: v))),
            ]),
            studioRow([
              _slider("Size", s.fontScale, TableRange.lookSize, 1,
                  (v) => _styleLook(i, s.copyWith(fontScale: v), live: true),
                  percent: true, step: 0.1),
              const SizedBox.shrink(),
            ]),
            studioSeg<int>(
                id: "tableStyleWeight",
                label: "Weight",
                value: s.weight,
                options: [(0, "Its own"), ...studioWeights(s.weight)],
                onChanged: (v) => _styleLook(i, s.copyWith(weight: v))),
            ..._styleAlign(i, s),
            if (rule.match.isNotEmpty || s.background.a > 0)
              studioSeg<bool>(
                  id: "tableStyleHug",
                  label: "Box",
                  value: s.hug,
                  options: const [
                    (true, "Round the words"),
                    (false, "Fills the cell")
                  ],
                  onChanged: (v) => _styleLook(i, s.copyWith(hug: v))),
            if (s.background.a > 0)
              studioRow([
                _slider("Corners", s.radius, TableRange.lookRadius, 4,
                    (v) => _styleLook(i, s.copyWith(radius: v), live: true)),
                _slider("Inset", s.inset, TableRange.inset, 6,
                    (v) => _styleLook(i, s.copyWith(inset: v), live: true)),
              ]),
          ]),
        ]);
  }

  /// _styleAlign is how a style lines its words up, across and down.
  List<Widget> _styleAlign(int i, TableCellStyle s) => [
        // Every way the element panel's rule lines words up, keyed
        // by name.
        studioSeg<String>(
            id: "tableStyleAlign",
            label: "Lined up",
            value: s.align?.name ?? "",
            options: [
              ("", "Its own"),
              for (var a in TextAlignSpec.values) (a.name, a.label),
            ],
            onChanged: (v) => _styleLook(
                i,
                v.isEmpty
                    ? s.copyWith(clearAlign: true)
                    : s.copyWith(align: TextAlignSpec.fromName(v)))),
        studioSeg<String>(
            id: "tableStyleVertical",
            label: "Vertical",
            value: s.verticalAlign?.name ?? "",
            options: [
              ("", "Its own"),
              for (var a in VerticalAlignSpec.values) (a.name, a.label),
            ],
            onChanged: (v) => _styleLook(
                i,
                v.isEmpty
                    ? s.copyWith(clearVerticalAlign: true)
                    : s.copyWith(
                        verticalAlign: VerticalAlignSpec.fromName(v)))),
      ];

  /// _styleLinesSection is Lines: colour, thickness and which sides.
  Widget _styleLinesSection(int i) {
    var s = t.rules[i].look;
    List<bool> sidesOf(String k) => switch (k) {
          "above" => const [true, false, false, false],
          "under" => const [false, false, true, false],
          "both" => const [true, false, true, false],
          "sides" => const [false, true, false, true],
          _ => const [true, true, true, true],
        };
    var sidesKey = s.allSides
        ? "all"
        : switch (s.sides) {
            [true, false, false, false] => "above",
            [false, false, true, false] => "under",
            [true, false, true, false] => "both",
            [false, true, false, true] => "sides",
            _ => "own",
          };
    return studioSection(
        remember: "table.styleLines",
        icon: Icons.border_style,
        title: "Lines",
        summary: s.borderColor.a > 0
            ? "${s.borderWidth.round()}px · $sidesKey"
            : "None",
        children: [
          studioGroup("", [
            studioRow([
              _swatches("tableStyleLine", "Colour", s.borderColor, (v) {
                _styleLook(
                    i,
                    s.copyWith(
                        borderColor: v,
                        borderWidth:
                            v.a > 0 && s.borderWidth == 0 ? 2 : s.borderWidth));
              }),
              if (s.borderColor.a > 0)
                _slider(
                    "Thickness",
                    s.borderWidth,
                    TableRange.lookBorder,
                    0,
                    (v) =>
                        _styleLook(i, s.copyWith(borderWidth: v), live: true))
              else
                const SizedBox.shrink(),
            ]),
            if (s.borderColor.a > 0)
              studioDrop<String>(
                  key: const ValueKey("tableStyleSides"),
                  label: "Where",
                  value: sidesKey,
                  options: [
                    ("all", "All round"),
                    ("above", "Above"),
                    ("under", "Under"),
                    ("both", "Above and under"),
                    ("sides", "Either side"),
                    if (sidesKey == "own") ("own", "Its own"),
                  ],
                  onChanged: (v) {
                    if (v != "own") {
                      _styleLook(i, s.copyWith(sides: sidesOf(v)));
                    }
                  }),
          ]),
        ]);
  }

  /// _styleFineSection is Fine placement, for boxes round single letters.
  Widget _styleFineSection(int i) {
    var s = t.rules[i].look;
    var fineSaid = [
      if (s.letterWidth > 0) "letters ${s.letterWidth.round()}",
      if (s.minWidth > 0 || s.minHeight > 0) "least size",
      if (s.nudgeX != 0 || s.nudgeY != 0) "nudged",
      if (s.redact) "words hidden",
    ];
    return studioSection(
        remember: "table.styleFine",
        icon: Icons.straighten,
        title: "Fine placement",
        summary: fineSaid.isEmpty ? "As made" : fineSaid.join(" · "),
        children: [
          studioGroup(
              "",
              [
                studioRow([
                  _slider(
                      "Letter width",
                      s.letterWidth,
                      TableRange.letterWidth,
                      0,
                      (v) => _styleLook(i, s.copyWith(letterWidth: v),
                          live: true)),
                  _slider(
                      "Letter gap",
                      s.letterSpacing,
                      TableRange.letterSpacing,
                      0,
                      (v) => _styleLook(i, s.copyWith(letterSpacing: v),
                          live: true)),
                ]),
                studioRow([
                  _slider("Margin", s.textPad, TableRange.textPad, 0,
                      (v) => _styleLook(i, s.copyWith(textPad: v), live: true)),
                  _slider(
                      "Least width",
                      s.minWidth,
                      TableRange.lookLeast,
                      0,
                      (v) =>
                          _styleLook(i, s.copyWith(minWidth: v), live: true)),
                ]),
                studioRow([
                  _slider(
                      "Least height",
                      s.minHeight,
                      TableRange.lookLeast,
                      0,
                      (v) =>
                          _styleLook(i, s.copyWith(minHeight: v), live: true)),
                  _slider("Nudge across", s.nudgeX, TableRange.nudge, 0,
                      (v) => _styleLook(i, s.copyWith(nudgeX: v), live: true)),
                ]),
                studioRow([
                  _slider("Nudge down", s.nudgeY, TableRange.nudge, 0,
                      (v) => _styleLook(i, s.copyWith(nudgeY: v), live: true)),
                  studioSeg<bool>(
                      id: "tableStyleRedact",
                      label: "Words",
                      value: s.redact,
                      options: const [(false, "Shown"), (true, "Hidden")],
                      onChanged: (v) => _styleLook(i, s.copyWith(redact: v))),
                ]),
              ],
              help: "For boxes round single letters, so a row of them "
                  "lines up: a fixed width per letter, the gap, a least "
                  "size, and nudges for a letter whose ink sits "
                  "off-centre."),
        ]);
  }

  /// _styleLook writes [next] as style [i]'s look, [live] while a slider
  /// moves.
  void _styleLook(int i, TableCellStyle next, {bool live = false}) =>
      _setRule(i, t.rules[i].copyWith(look: next), live: live);

  /// _styleRows is the rows a style reaches: the names it follows, or every
  /// row, the header, all but the header, or some rows by number.
  List<Widget> _styleRows(int i, TableRule rule, String rowsKind) => [
        if (rule.keys.isNotEmpty) ...[
          studioText(
            key: ValueKey("tableStyleKeys-$i"),
            label: "Follows",
            value: rule.keys.join(", "),
            hint: "Names, with commas between",
            onChanged: (v) => _setRule(
                i,
                rule.copyWith(keys: [
                  for (var k in v.split(","))
                    if (k.trim().isNotEmpty) k.trim()
                ]),
                live: true),
          ),
          _note("Found in the ${rule.keyColumn} column, wherever "
              "they are as the numbers change."),
          studioButtons([
            studioButton("Keep to their places now",
                key: const ValueKey("tableStyleKeep"),
                onPressed: () => _setRule(i, _kept(rule))),
          ]),
        ] else
          studioDrop<String>(
              key: const ValueKey("tableStyleRows"),
              label: "Rows",
              value: rowsKind,
              options: [
                ("", "Every row"),
                if (t.headerRow) ("1", "The header"),
                if (t.headerRow) (">1", "All but the header"),
                ("some", "Some rows"),
              ],
              onChanged: (v) => _setRule(
                  i,
                  rule.copyWith(
                      rows: v == "some" ? (t.headerRow ? "2" : "1") : v))),
        if (rowsKind == "some") ...[
          studioText(
            key: ValueKey("tableStyleRowsText-$i"),
            label: "Which rows",
            value: rule.rows,
            hint: "5, or 18:20, or >1",
            onChanged: (v) => _setRule(i, rule.copyWith(rows: v), live: true),
          ),
          _note(
              "${spanWords(rule.rows, "row", header: t.headerRow)}. Counting the header as 1: “18:20” is three rows, “>1” every row after the first."),
        ],
      ];

  /// _kept is [rule] keeping to where the teams it follows are now.
  TableRule _kept(TableRule rule) {
    var rows = [
      for (var r = 0; r < t.rows.length; r++)
        if (rule.reachesRow(t, r)) r + 1
    ];
    var spec = rows.isEmpty
        ? rule.rows
        : rows.length == 1
            ? "${rows.first}"
            : rows.last - rows.first + 1 == rows.length
                ? "${rows.first}:${rows.last}"
                : "${rows.first}";
    return rule.copyWith(rows: spec, keys: const []);
  }

  /// _followable is whether [rule]'s rows are body rows that can be named.
  bool _followable(TableRule rule) {
    var n = 0;
    for (var r = 0; r < t.rows.length; r++) {
      if (rule.matchesRow(r)) {
        if (t.isHeaderRow(r)) return false;
        n++;
      }
    }
    return n > 0 && n <= 8;
  }

  /// _followed is [rule] going with the teams in its rows now.
  TableRule _followed(TableRule rule) {
    var k = keyColumnOf(t);
    return rule.copyWith(rows: "", keyColumn: columnKey(t, k), keys: [
      for (var r = 0; r < t.rows.length; r++)
        if (rule.matchesRow(r)) t.cell(r, k).trim()
    ]);
  }

  /// _numericColumns is the columns holding only numbers, by key: read once
  /// for the table's rows, not again for every style listed.
  List<String> get _numericColumns => keptBy(
      t.rows,
      "tableNumeric",
      t.headerRow,
      () => [
            for (var col = 0; col < t.columnCount; col++)
              if (t.rows.length > 1 &&
                  [
                    for (var r = 0; r < t.rows.length; r++)
                      if (!t.isHeaderRow(r)) t.cell(r, col)
                  ]
                      .where((v) => v.trim().isNotEmpty)
                      .every((v) => cellNumber(v) != null))
                columnKey(t, col)
          ]);

  /// _whenPart is a style's number condition ("Points 9 or more"), or Add.
  List<Widget> _whenPart(BuildContext context, int i, TableRule rule) {
    var numeric = _numericColumns;
    var w = rule.when;
    if (w == null) {
      if (numeric.isEmpty) return const [];
      return [
        studioGroup("", [
          studioChips([
            (
              "+ Only where a number is…",
              const ValueKey("tableStyleWhenAdd"),
              () => _setRule(
                  i,
                  rule.copyWith(
                      when: TableWhen(numeric.last, CompareOp.atLeast, 0)))
            ),
          ]),
        ]),
      ];
    }
    return [
      studioGroup("Only where a number is", [
        studioRow([
          studioDrop<String>(
            key: ValueKey("tableStyleWhenColumn-$i"),
            value: numeric.contains(w.column)
                ? w.column
                : numeric.firstOrNull ?? w.column,
            options: [
              for (var n in {...numeric, w.column}) (n, n)
            ],
            onChanged: (v) =>
                _setRule(i, rule.copyWith(when: w.copyWith(column: v))),
          ),
          studioText(
            key: ValueKey("tableStyleWhenValue-$i"),
            value: w.value == w.value.roundToDouble()
                ? "${w.value.round()}"
                : "${w.value}",
            hint: "A number",
            onChanged: (v) {
              var n = double.tryParse(v.trim());
              if (n != null) {
                _setRule(i, rule.copyWith(when: w.copyWith(value: n)),
                    live: true);
              }
            },
          ),
        ]),
        // Keyed by symbol, so each choice's key is the sign it shows.
        studioSeg<String>(
            id: "tableStyleWhenOp",
            label: "Is",
            value: w.op.symbol,
            options: [for (var o in CompareOp.values) (o.symbol, o.shortWords)],
            onChanged: (v) => _setRule(i,
                rule.copyWith(when: w.copyWith(op: CompareOp.fromSymbol(v))))),
        _note("Changes as the numbers do: ${whenWords(w)}."),
        studioButtons([
          studioButton("No number condition",
              key: const ValueKey("tableStyleWhenRemove"),
              onPressed: () => _setRule(i, rule.copyWith(noWhen: true))),
        ]),
      ]),
    ];
  }

  void _move(int i, int by) {
    var rules = [...t.rules];
    var r = rules.removeAt(i);
    rules.insert(i + by, r);
    _write.set(t.copyWith(rules: rules));
    _pick(TablePart.rule(i + by));
  }
}
