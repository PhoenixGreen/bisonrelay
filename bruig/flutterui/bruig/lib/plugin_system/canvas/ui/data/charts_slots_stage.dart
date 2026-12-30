part of 'data_charts_design.dart';

// The slots the columns are put in, and the stage the chart is drawn on. Part
// of ChartsDesignState: its fields, lifecycle and build are in
// data_charts_design.dart.

extension _ChartsSlotsStage on ChartsDesignState {
  /// _shelf is the row of slots along the top: labels, values, colour by, small
  /// charts by, play through, rows, order and kind.
  Widget _shelf(BuildContext context) {
    var l = _link;

    var numberColumns = [
      for (var col in _read)
        if (_numbers(col)) col
    ];
    var wordColumns = [
      for (var col in _read)
        if (!_numbers(col)) col
    ];
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _slot(context, "Labels", [
              studioDrop<int>(
                  key: const ValueKey("chartsLabels"),
                  width: 140,
                  value: l.labels,
                  options: [for (var col in _columns) (col, _columnName(col))],
                  onChanged: (v) => _setLink(l.copyWith(labels: v))),
              studioDrop<Aggregate?>(
                  key: const ValueKey("chartsGroup"),
                  width: 104,
                  value: l.group,
                  options: _groups,
                  onChanged: (v) =>
                      _setLink(l.copyWith(group: v, ungrouped: v == null))),
            ]),
            _valuesSlot(context, l, numberColumns),
            _slot(context, "Colour by", [
              studioDrop<int?>(
                  key: const ValueKey("chartsColourBy"),
                  width: 130,
                  value: l.colourBy,
                  options: [
                    (null, "Nothing"),
                    for (var col in _columns) (col, _columnName(col)),
                  ],
                  onChanged: (v) => _setLink(l.copyWith(colourBy: v))),
            ]),
            _slot(context, "Small charts by", [
              studioDrop<int?>(
                  key: const ValueKey("chartsSplit"),
                  width: 130,
                  value: l.split,
                  options: [
                    (null, "One chart"),
                    for (var col in wordColumns)
                      if (col != l.labels) (col, _columnName(col)),
                  ],
                  onChanged: (v) => _setLink(l.copyWith(split: v))),
            ]),
            _playThroughSlot(context, l, wordColumns),
            // Which rows, in what order: beside the rest it reads.
            _rowsSlot(context, l),
            _orderSlot(context, l, numberColumns),
            _slot(context, "Kind", [
              studioDrop<ChartType>(
                  key: const ValueKey("chartsType"),
                  width: 150,
                  value: e.type,
                  options: [
                    for (var t in _commonTypes) (t, t.label),
                    for (var t in ChartType.values)
                      if (!_commonTypes.contains(t)) (t, t.label),
                  ],
                  onChanged: (v) => _write.set(e.withType(v))),
            ]),
          ]),
    );
  }

  /// _slot is one of the shelf's labelled boxes holding its controls.
  Widget _slot(BuildContext context, String name, List<Widget> children) {
    final colors = ThemeNotifier.of(context).colors;
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 2, 4, 2),
      decoration: BoxDecoration(
          border: Border.all(color: colors.outlineVariant),
          borderRadius: BorderRadius.circular(9)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(name.toUpperCase(),
            style: TextStyle(
                fontSize: 10,
                letterSpacing: 0.8,
                fontWeight: FontWeight.w700,
                color: colors.onSurfaceVariant)),
        const SizedBox(width: 6),
        ...children,
      ]),
    );
  }

  /// _valuesSlot is the columns drawn, each a chip, and + to add a number
  /// column.
  Widget _valuesSlot(
          BuildContext context, SheetLink l, List<int> numberColumns) =>
      _slot(context, "Values", [
        for (var col in l.series)
          _SlotChip(
              key: ValueKey("chartsValue-$col"),
              label: _columnName(col),
              onRemove: l.series.length < 2
                  ? null
                  : () =>
                      _setLink(l.copyWith(series: [...l.series]..remove(col)))),
        studioDrop<int?>(
            key: const ValueKey("chartsAddValue"),
            width: 64,
            value: null,
            options: [
              (null, "+"),
              for (var col in numberColumns)
                if (!l.series.contains(col)) (col, _columnName(col)),
            ],
            onChanged: (v) {
              if (v != null) {
                _setLink(l.copyWith(series: [...l.series, v]));
              }
            }),
      ]);

  /// _playThroughSlot is the column a chart plays through, one date at a
  /// time, and which date it stands at.
  Widget _playThroughSlot(
      BuildContext context, SheetLink l, List<int> wordColumns) {
    var dates = switch (l.through) {
      var t? => _dates(t),
      null => const <String>[],
    };
    return _slot(context, "Play through", [
      studioDrop<int?>(
          key: const ValueKey("chartsThrough"),
          width: 130,
          value: l.through,
          options: [
            (null, "Nothing"),
            for (var col in wordColumns)
              if (col != l.labels) (col, _columnName(col)),
          ],
          onChanged: (v) => _setLink(l.copyWith(through: v, at: ""))),
      if (dates.isNotEmpty)
        studioDrop<String>(
            key: const ValueKey("chartsAt"),
            width: 110,
            value: dates.contains(l.at) ? l.at : "",
            options: [
              ("", "the last"),
              for (var d in dates) (d, d),
            ],
            onChanged: (v) => _setLink(l.copyWith(at: v))),
    ]);
  }

  /// _rowsSlot is which rows are drawn: every one, the top or bottom few, or
  /// places by number.
  Widget _rowsSlot(BuildContext context, SheetLink l) {
    var rows = l.places.trim().isNotEmpty
        ? "places"
        : l.top > 0
            ? (l.bottom ? "bottom" : "top")
            : "all";
    return _slot(context, "Rows", [
      studioDrop<String>(
          key: const ValueKey("chartsRows"),
          width: 104,
          value: rows,
          options: const [
            ("all", "Every one"),
            ("top", "Top"),
            ("bottom", "Bottom"),
            ("places", "Places"),
          ],
          onChanged: (v) => _setLink(switch (v) {
                "top" => l.copyWith(
                    top: l.top > 0 ? l.top : 5, bottom: false, places: ""),
                "bottom" => l.copyWith(
                    top: l.top > 0 ? l.top : 5, bottom: true, places: ""),
                "places" => l.copyWith(top: 0, bottom: false, places: "1-3"),
                _ => l.copyWith(top: 0, bottom: false, places: ""),
              })),
      if (rows == "top" || rows == "bottom")
        studioDrop<int>(
            key: const ValueKey("chartsTopN"),
            width: 64,
            value: l.top,
            options: [for (var n in l.topsOffered) (n, "$n")],
            onChanged: (n) => _setLink(l.copyWith(top: n))),
      if (rows == "places") ...[
        SizedBox(
          width: 96,
          child: studioText(
              key: const ValueKey("chartsPlaces"),
              value: l.places,
              hint: "1-3, 16-19",
              onChanged: (v) => _write.live(e.withLink(l.copyWith(places: v)))),
        ),
        studioDrop<bool>(
            key: const ValueKey("chartsGap"),
            width: 104,
            value: l.gap,
            options: const [(true, "A gap (…)"), (false, "Close up")],
            onChanged: (v) => _setLink(l.copyWith(gap: v))),
      ],
    ]);
  }

  /// _orderSlot is In order of: the sheet's own, or a number column either
  /// way.
  Widget _orderSlot(
          BuildContext context, SheetLink l, List<int> numberColumns) =>
      _slot(context, "In order of", [
        studioDrop<int?>(
            key: const ValueKey("chartsSort"),
            width: 150,
            value: l.sortBy,
            options: [
              (null, "The sheet's own"),
              for (var col in numberColumns) (col, _columnName(col)),
            ],
            onChanged: (v) => _setLink(l.copyWith(sortBy: v))),
        if (l.sortBy != null)
          studioDrop<bool>(
              key: const ValueKey("chartsDescending"),
              width: 118,
              value: l.descending,
              options: const [
                (true, "Largest first"),
                (false, "Smallest first")
              ],
              onChanged: (v) => _setLink(l.copyWith(descending: v))),
      ]);

  /// _stage is the chart drawn as the canvas draws it, fitted to the room,
  /// where a click picks a part.
  Widget _stage(BuildContext context) {
    final colors = ThemeNotifier.of(context).colors;
    return LayoutBuilder(builder: (context, box) {
      var w = math.max(1.0, e.width), h = math.max(1.0, e.height);
      var k = math
          .min((box.maxWidth - 40) / w, (box.maxHeight - 40) / h)
          .clamp(0.1, 2.5)
          .toDouble();
      var o = Offset((box.maxWidth - w * k) / 2, (box.maxHeight - h * k) / 2);
      _k = k;
      _o = o;

      return Container(
        color: colors.surfaceContainerLowest,
        child: MouseRegion(
          onHover: (ev) {
            var p = _pickAt(ev.localPosition, o, k);
            // Over a mark, its series lights until one of them is picked.
            if (p case _MarkPick(:var series)
                when _picked is! _SeriesPick && _picked is! _MarkPick) {
              p = _SeriesPick(series);
            }
            if (p != _hover) setState(() => _hover = p);
          },
          onExit: (_) => setState(() => _hover = null),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) {
              _focus.requestFocus();
              var p = _pickAt(d.localPosition, o, k);
              if (p == null) return _pick(const _ChartWhole());
              if (p case _MarkPick(:var series)) {
                // A mark: first its series, then that mark alone.
                var again =
                    _picked == _SeriesPick(series) || _picked is _MarkPick;
                return _pick(again ? p : _SeriesPick(series));
              }
              _pick(p);
            },
            // Drawn again on its own as the preview plays or numbers
            // glide: the rest of the tab stays as it is.
            child: AnimatedBuilder(
              animation: _stageMoves,
              builder: (context, _) => CustomPaint(
                key: const ValueKey("chartsStage"),
                size: Size(box.maxWidth, box.maxHeight),
                painter: _ChartStage(
                  e: _shown(),
                  k: k,
                  o: o,
                  ground: c.document.background.spec.background,
                  picked: _picked,
                  hover: _hover,
                  accent: colors.primary,
                  onParts: (p) => parts = p,
                ),
              ),
            ),
          ),
        ),
      );
    });
  }

  /// _pickAt is the part under [p] on a stage drawn at [o], scaled [k]: a
  /// mark over the plot it sits in, writing over everything.
  _ChartPick? _pickAt(Offset p, Offset o, double k) {
    var at = (p - o) / k;
    ChartPart? best;
    for (var part in parts) {
      if (!part.contains(at)) continue;
      // A mark over the plot it sits in; writing over everything.
      if (best == null ||
          ChartsDesignState._rank(part.kind) >
              ChartsDesignState._rank(best.kind)) {
        best = part;
      }
    }
    if (best == null) return null;
    return switch (best.kind) {
      ChartPartKind.mark => _MarkPick(best.series, best.index),
      ChartPartKind.note => _NotePick(best.index),
      var part => _ChartPartPick(part),
    };
  }
}
