part of 'data_charts_design.dart';

// Checks: what makes a chart hard to read, each with a fix. Part of
// ChartsDesignState: its fields, lifecycle and build are in
// data_charts_design.dart.

/// _ChartCheck is one thing that makes a chart hard to read, and its fixes,
/// each a name and what it does.
typedef _ChartCheck = (String, List<(String, VoidCallback)>);

extension _ChartsChecks on ChartsDesignState {
  /// _checks is what might make the chart hard to read, with fixes.
  List<_ChartCheck> _checks() {
    var s = _sheet;
    if (s == null) return const [];
    return [
      ..._sliceChecks(),
      ..._repeatChecks(s),
      ..._lineChecks(s),
      ..._colourChecks(),
    ];
  }

  /// _sliceChecks is a pie or donut with more slices than can be told apart.
  List<_ChartCheck> _sliceChecks() {
    var l = _link, n = e.data.categories.length;
    return [
      if ((e.type == ChartType.pie || e.type == ChartType.donut) && n > 8)
        (
          "$n slices are hard to read.",
          [
            (
              "Ranked bars",
              () => _setLinkAndType(l.copyWith(sortBy: l.series.firstOrNull),
                  ChartType.horizontalBar)
            ),
            (
              "The biggest eight",
              () => _setLink(l.copyWith(sortBy: l.series.firstOrNull, top: 8))
            ),
          ]
        ),
    ];
  }

  /// _repeatChecks is labels repeated with nothing gathering them, so only
  /// each one's last row shows.
  List<_ChartCheck> _repeatChecks(DataSheet s) {
    var l = _link, n = e.data.categories.length;
    if (l.group != null || l.through != null || (l.colourBy != null && n > 0)) {
      return const [];
    }
    var g = l.range;
    // Read once a sheet and range, not on every rebuild of the tab.
    var twice = keptBy(s, "chartsTwice${l.labels}", g, () {
      var seen = <String>{};
      for (var r = g.r0 + 1; r <= g.r1; r++) {
        if (!seen.add(sheetShown(s, r, g.c0 + l.labels))) return true;
      }
      return false;
    });
    if (!twice) return const [];
    var date = _readKinds.indexOf(ColumnKind.dates);
    return [
      (
        "Each ${_columnName(l.labels)} has several rows; only the last is shown.",
        [
          if (date >= 0 && date != l.labels)
            (
              "Play through ${_columnName(date)}",
              () => _setLink(l.copyWith(through: date))
            ),
          (
            "Total for each",
            () => _setLink(l.copyWith(group: Aggregate.total))
          ),
        ]
      ),
    ];
  }

  /// _lineChecks is more lines than can be followed, none picked out.
  List<_ChartCheck> _lineChecks(DataSheet s) => [
        if ((e.type == ChartType.line || e.type == ChartType.area) &&
            e.data.series.length > 8 &&
            !e.highlights.any((h) => !h.off) &&
            s.spotlight.isEmpty)
          (
            "${e.data.series.length} lines are hard to follow.",
            [
              (
                "Light up the top 3",
                () => _write.set(e.copyWith(highlights: [
                      ...e.highlights,
                      const ChartHighlight(
                          reach: ChartReach.top, n: 3, colour: StudioInk.mint),
                    ]))
              ),
            ]
          ),
      ];

  /// _colourChecks is a highlight drawn in the colour of the rest, so it
  /// picks nothing out.
  List<_ChartCheck> _colourChecks() {
    var base = e.data.series.isEmpty ? null : e.data.series.first.color;
    return [
      for (var (i, h) in e.highlights.indexed)
        if (!h.off && base != null && h.colour == base)
          (
            "“${_highlightName(h)}” is the same colour as the rest.",
            [
              (
                "Make it gold",
                () {
                  var all = [...e.highlights];
                  all[i] = h.copyWith(colour: StudioInk.amber);
                  _write.set(e.copyWith(highlights: all));
                }
              ),
            ]
          ),
    ];
  }

  void _setLinkAndType(SheetLink link, ChartType type) =>
      _write.set(e.withType(type).withLink(link));

  /// _checkRows is the checks shown over the stage, each with its fixes; none
  /// when nothing is wrong.
  List<Widget> _checkRows(BuildContext context) {
    var checks = _checks();
    if (checks.isEmpty) return const [];
    return [
      Container(
        key: const ValueKey("chartsChecks"),
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
        child: Column(children: [
          for (var (i, (say, fixes)) in checks.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(children: [
                Expanded(
                  child: Text(say,
                      style: const TextStyle(
                          fontSize: 12.5, color: StudioInk.amber)),
                ),
                for (var (j, (label, fix)) in fixes.indexed)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: StudioPill(
                        key: ValueKey("chartsFix-$i-$j"),
                        label: label,
                        onTap: fix),
                  ),
              ]),
            ),
        ]),
      ),
    ];
  }
}
