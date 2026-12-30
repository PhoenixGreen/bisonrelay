part of 'data_charts_design.dart';

// The panel: the Studio's sidebar, the part picked in its header, and the
// chart's own settings. Part of ChartsDesignState: its fields, lifecycle and
// build are in data_charts_design.dart.

extension _ChartsPanel on ChartsDesignState {
  /// _pickName is what [p] is called: as a crumb on the way to it, or as
  /// its panel's [title], which says more of the chart, a mark, a note and a
  /// highlight.
  String _pickName(_ChartPick p, {bool title = false}) {
    var data = e.data;
    return switch (p) {
      _ChartWhole() when title => e.name.isEmpty ? "The whole chart" : e.name,
      _ChartWhole() => "Chart",
      _ChartPartPick(part: ChartPartKind.title) => "Title",
      _ChartPartPick(part: ChartPartKind.description) => "Description",
      _ChartPartPick(part: ChartPartKind.legend) => "Key",
      _ChartPartPick(part: ChartPartKind.plot) => "Plot",
      _ChartPartPick(part: ChartPartKind.xLabels) => "Labels along",
      _ChartPartPick(part: ChartPartKind.yLabels) => "Numbers up",
      // Picked as their own kinds, never as parts.
      _ChartPartPick(part: ChartPartKind.mark) => "Mark",
      _ChartPartPick(part: ChartPartKind.note) => "Note",
      _SeriesPick(:var series) => series >= 0 && series < data.series.length
          ? data.series[series].name
          : "Series",
      _MarkPick(:var index) when title && e.reading.panels.isEmpty =>
        index < data.categories.length ? data.categories[index] : "Mark",
      _MarkPick(:var index) => _markLabel(index),
      _HighlightPick(:var index) when title =>
        _highlightName(e.highlights[index]),
      _HighlightPick() => "Highlight",
      _NotePick(:var index) when title => switch (e.notes[index].kind) {
          ChartNoteKind.line => "Line",
          ChartNoteKind.band => "Band",
          ChartNoteKind.label => "Label",
          ChartNoteKind.callout => "Callout",
          ChartNoteKind.arrow => "Arrow",
          ChartNoteKind.bracket => "Bracket",
        },
      _NotePick() => "Note",
    };
  }

  /// _panel is the side panel for what is picked, with the trail back up to the
  /// whole chart.
  Widget _panel(BuildContext context) {
    var p = _picked;
    // Chart › Pts › Arsenal: a mark is reached through its series.
    var trail = <_ChartPick>[
      const _ChartWhole(),
      if (p case _MarkPick(:var series)) _SeriesPick(series),
      if (p is! _ChartWhole) p,
    ];
    var (quick, body) = switch (p) {
      _ChartWhole() => _wholeChartPanel(context),
      _ChartPartPick(part: ChartPartKind.title) => _titlePanel(context),
      _ChartPartPick(part: ChartPartKind.description) =>
        _descriptionPanel(context),
      _ChartPartPick(part: ChartPartKind.legend) => _legendPanel(context),
      _ChartPartPick(part: ChartPartKind.plot) => _plotPanel(context),
      _ChartPartPick(part: ChartPartKind.xLabels) =>
        _axisPanel(context, x: true),
      _ChartPartPick(part: ChartPartKind.yLabels) =>
        _axisPanel(context, x: false),
      _ChartPartPick(part: ChartPartKind.mark || ChartPartKind.note) => (
          const <Widget>[],
          const <Widget>[]
        ),
      _SeriesPick(:var series) => _seriesPanel(context, series),
      _MarkPick(:var series, :var index) => _markPanel(context, series, index),
      _HighlightPick(:var index) => _highlightPanel(context, index),
      _NotePick(:var index) => _notePanel(context, index),
    };
    return StudioSide(
      header: StudioSideHeader(
        icon: switch (p) {
          _HighlightPick() => Icons.star_outline,
          _NotePick() => Icons.push_pin_outlined,
          _ChartPartPick(
            part: ChartPartKind.title || ChartPartKind.description
          ) =>
            Icons.title,
          _ => Icons.bar_chart,
        },
        crumbs: [
          for (var (i, step) in trail.indexed)
            (
              _pickName(step),
              i == trail.length - 1 ? null : () => _pick(step),
            ),
        ],
        crumbKey: "chartsCrumb",
        title: _pickName(p, title: true),
        titleKey: const ValueKey("chartsTitle"),
        onUp: switch (p.up) {
          var up? => () => _pick(up),
          null => null,
        },
      ),
      scrollKey: ValueKey("chartsPanel-${p.key}"),
      quick: quick,
      body: body,
    );
  }

  /// _markLabel is mark [i]'s category, or on a split chart, its panel.
  String _markLabel(int i) {
    var data = e.data, panels = e.reading.panels;
    if (panels.isNotEmpty) {
      return i >= 0 && i < panels.length ? panels[i].name : "";
    }
    return i >= 0 && i < data.categories.length ? data.categories[i] : "";
  }

  /// _styleColours are the colours of the chart's style, offered first.
  List<Color> get _styleColours {
    var s = dataStyleNamed(e.style);
    if (s == null) {
      return [for (var x in e.data.series.take(6)) x.color];
    }
    return [s.ink, s.dim, s.accent, s.grid, ...s.palette.take(6)];
  }

  Widget _swatches(
          String id, String label, Color value, ValueChanged<Color> set) =>
      StudioColourField(
          id: id,
          label: label,
          value: value,
          styleColours: _styleColours,
          palette: _palette,
          asMade: false,
          onPick: (v) {
            if (v.a > 0) set(v);
          });

  Widget _slider(String label, double value, SetRange range, double rest,
          void Function(double) live,
          {int decimals = 0, double? step, bool percent = false}) =>
      studioStepper(
          key: ValueKey("chartsSlider-$label"),
          label: label,
          value: value.clamp(range.min, range.max).toDouble(),
          min: range.min,
          max: range.max,
          rest: rest,
          decimals: decimals,
          step: step,
          percent: percent,
          onChanged: live,
          onCommit: _write.end);

  Widget _field(Widget f) => SizedBox(width: double.infinity, child: f);

  /// _menu is a choice among many, as the kit's dropdown.
  Widget _menu<T>(Key key, String label, T value, List<(T, String)> options,
          ValueChanged<T> onChanged) =>
      studioDrop<T>(
          key: key,
          label: label,
          value: options.any((o) => o.$1 == value)
              ? value
              : (options.isEmpty ? value : options.first.$1),
          options: options,
          onChanged: onChanged);

  /// _wholeChartPanel is the panel for the chart as a whole: its quick strip,
  /// then style, highlights, notes and parts.
  (List<Widget>, List<Widget>) _wholeChartPanel(BuildContext context) {
    var st = dataStyleNamed(e.style);
    var kind = _kindParts(context);

    return (
      _wholeChartQuick(),
      [
        studioStyleSection(
            id: "charts",
            e: e,
            style: st,
            summary: [
              st?.name ?? "Its own",
              e.ground.a > 0 ? "its own ground" : "the canvas behind it",
            ].join(" · "),
            onPick: (s) => _write.set(
                chartInStyle(e, s, ground: e.ground.a > 0 || e.style.isEmpty)),
            controller: c,
            write: _write,
            help: "A style sets its colours, typefaces and corners; the data "
                "and your words stay. Its own ground keeps a dark style "
                "readable on a light page."),
        _highlightsSection(),
        _notesSection(),
        // Every part by name, found without hunting on the chart.
        _partsSection(),
        if (kind.isNotEmpty)
          studioSection(
              remember: "charts.shape",
              icon: Icons.donut_large,
              title: "Its shape",
              summary: e.type.label,
              open: true,
              children: kind),
        // Sharp at any size, its words still words.
        studioSaveSection(context,
            id: "charts",
            e: e,
            controller: c,
            what: (f) => "This chart as it stands, as an $f: shapes and words, "
                "not pixels",
            help: "Drawn as it finally stands. Its words stay words and its "
                "shapes stay shapes, so it prints sharp and can be edited in "
                "a drawing program. A gradient, a blur or a picture in it "
                "goes in as a picture."),
        studioSection(
            remember: "charts.motion",
            icon: Icons.animation,
            title: "Motion",
            summary: _playable
                ? (e.play <= 0
                    ? "Still"
                    : "${e.play.toStringAsFixed(1)}s a ${e.steps.length > 1 ? "step" : "date"}")
                : e.steps.length > 1
                    ? "${e.steps.length} steps"
                    : "Arrives, then still",
            children: _motionParts(context)),
      ]
    );
  }

  /// _namedParts is each part the Parts section names: its kind, its name
  /// and what it says now.
  List<(ChartPartKind, String, String)> get _namedParts => [
        (
          ChartPartKind.title,
          "Title",
          e.title.trim().isEmpty ? "none" : "shown"
        ),
        (
          ChartPartKind.description,
          "Description",
          e.description.trim().isEmpty ? "none" : "shown"
        ),
        (ChartPartKind.legend, "Key", e.showLegend ? "shown" : "hidden"),
        (ChartPartKind.plot, "Grid and axes", e.showGrid ? "grid" : "no grid"),
        (
          ChartPartKind.xLabels,
          "Labels along",
          e.showXLabels ? "shown" : "hidden"
        ),
        (
          ChartPartKind.yLabels,
          "Numbers up",
          e.showYLabels ? "shown" : "hidden"
        ),
      ];

  /// _wholeChartQuick is the whole chart's strip: style, ground, the way it
  /// is drawn, a timeline's spacing, and a note when it is read as only a
  /// chart can.
  List<Widget> _wholeChartQuick() {
    var l = _link;
    var st = dataStyleNamed(e.style);
    var way = e.way;
    return [
      studioRow([
        _menu<String>(
            const ValueKey("chartsQuickStyle"), "Style", st?.name ?? "", [
          if (st == null) ("", "Its own"),
          for (var s in dataStyles) (s.name, s.name),
        ], (name) {
          if (dataStyleNamed(name) case var s?) {
            _write.set(
                chartInStyle(e, s, ground: e.ground.a > 0 || e.style.isEmpty));
          }
        }),
        studioSeg<bool>(
            id: "chartsGround",
            label: "Ground",
            value: e.ground.a > 0,
            options: const [(true, "Its own"), (false, "Canvas")],
            onChanged: (v) => _write.set(e.copyWith(
                ground: v
                    ? (dataStyleNamed(e.style)?.ground ??
                        const Color(0xFFFFFFFF))
                    : const Color(0x00000000)))),
      ]),
      if (way != null) ...[
        const SizedBox(height: 8),
        studioRow([
          _menu<String>(
              const ValueKey("chartsMode"),
              "Drawn as",
              way.saved,
              [for (var w in e.type.ways) (w.saved, w.words)],
              (m) =>
                  _write.set(e.copyWith(design: e.design.copyWith(mode: m)))),
        ]),
      ],
      // A timeline's events by their dates, or evenly in order with the
      // time between them written in the gaps.
      if (e.type == ChartType.timeline) ...[
        const SizedBox(height: 4),
        StudioSwitchRow(
            key: const ValueKey("chartsEven"),
            label: "Evenly spaced",
            note: "the time between written in",
            value: e.design.even,
            onChanged: (v) =>
                _write.set(e.copyWith(design: e.design.copyWith(even: v)))),
      ],
      if (l.charted) ...[
        const SizedBox(height: 8),
        const StudioNote(
            "Read as only a chart can (grouped, by places, one date at a "
            "time): its numbers are worked out from the sheet and not "
            "written back to it."),
      ],
    ];
  }

  /// _highlightsSection is Highlights: each one, and the three ways to add
  /// one.
  Widget _highlightsSection() => studioSection(
          remember: "charts.highlights",
          icon: Icons.star_outline,
          title: "Highlights",
          count: e.highlights.length,
          summary: e.highlights.isEmpty
              ? "None"
              : [for (var h in e.highlights) _highlightName(h)].join(", "),
          open: true,
          children: [
            studioGroup(
                "",
                [
                  for (var (i, h) in e.highlights.indexed)
                    StudioItem(
                      key: ValueKey("chartsHighlight-$i"),
                      mark: studioDot(h.colour),
                      title: _highlightName(h),
                      subtitle:
                          h.fade ? "the rest faded" : "the rest as they are",
                      off: h.off,
                      lit: _hoverHighlight == i,
                      onHover: (on) =>
                          setState(() => _hoverHighlight = on ? i : null),
                      eyeKey: ValueKey("chartsHighlightEye-$i"),
                      onEye: () {
                        var all = [...e.highlights];
                        all[i] = h.copyWith(off: !h.off);
                        _write.set(e.copyWith(highlights: all));
                      },
                      onTap: () => _pick(_HighlightPick(i)),
                    ),
                  studioChips([
                    (
                      "+ The top 3",
                      const ValueKey("chartsAddHighlight"),
                      () => _addHighlight(const ChartHighlight(
                          reach: ChartReach.top, n: 3, fade: true))
                    ),
                    (
                      "+ One of them",
                      const ValueKey("chartsAddHighlightOne"),
                      () => _addHighlight(
                          ChartHighlight(who: _ranked(0), fade: true))
                    ),
                    (
                      "+ Above a number",
                      const ValueKey("chartsAddHighlightRule"),
                      () => _addHighlight(ChartHighlight(
                          reach: ChartReach.when, value: _middle(), fade: true))
                    ),
                  ]),
                ],
                help: "A highlight follows the numbers: “top 3” lights "
                    "whoever is in the top three after a refresh."),
          ]);

  /// _notesSection is Notes: each one, and the five kinds to add.
  Widget _notesSection() => studioSection(
          remember: "charts.notes",
          icon: Icons.push_pin_outlined,
          title: "Notes",
          count: e.notes.length,
          summary: e.notes.isEmpty
              ? "None"
              : [for (var n in e.notes) ChartsDesignState._noteName(n)]
                  .join(", "),
          children: [
            studioGroup("", [
              for (var (i, n) in e.notes.indexed)
                StudioItem(
                  key: ValueKey("chartsNote-$i"),
                  mark: studioDot(n.colour),
                  title: ChartsDesignState._noteName(n),
                  off: n.off,
                  eyeKey: ValueKey("chartsNoteEye-$i"),
                  onEye: () {
                    var all = [...e.notes];
                    all[i] = n.copyWith(off: !n.off);
                    _write.set(e.copyWith(notes: all));
                  },
                  onTap: () => _pick(_NotePick(i)),
                ),
              studioChips([
                (
                  "+ Average line",
                  const ValueKey("chartsAddAverage"),
                  () => _addNote(const ChartNote(text: "Average"))
                ),
                (
                  "+ Band",
                  const ValueKey("chartsAddBand"),
                  () => _addNote(ChartNote(
                      kind: ChartNoteKind.band,
                      from: 1,
                      to: math.min(3, math.max(1, e.data.categories.length)),
                      text: "Top",
                      colour: StudioInk.mint))
                ),
                // Bound by name: on the largest, or between the two
                // largest.
                (
                  "+ Callout",
                  const ValueKey("chartsAddCallout"),
                  () => _addNote(ChartNote(
                      kind: ChartNoteKind.callout, who: _ranked(0), text: ""))
                ),
                (
                  "+ Arrow",
                  const ValueKey("chartsAddArrow"),
                  () => _addNote(ChartNote(
                      kind: ChartNoteKind.arrow,
                      who: _ranked(0),
                      colour: StudioInk.coral))
                ),
                (
                  "+ Bracket",
                  const ValueKey("chartsAddBracket"),
                  () => _addNote(ChartNote(
                      kind: ChartNoteKind.bracket,
                      who: _ranked(1),
                      whom: _ranked(0),
                      colour: StudioInk.blue))
                ),
              ]),
            ]),
          ]);

  /// _partsSection is the Parts section: each named part, a click away from its
  /// own panel.
  Widget _partsSection() => studioSection(
          remember: "charts.parts",
          icon: Icons.widgets_outlined,
          title: "Parts",
          summary: "Title, key, grid, labels, numbers, "
              "${e.data.series.length == 1 ? e.data.series.first.name : "series"}",
          open: true,
          children: [
            studioGroup("", [
              studioParts([
                for (var (k, name, says) in _namedParts)
                  StudioPartButton(
                      key: ValueKey("chartsPart-${k.name}"),
                      label: name,
                      says: says,
                      onTap: () => _pick(_ChartPartPick(k))),
                for (var (s, series) in e.data.series.indexed)
                  StudioPartButton(
                      key: ValueKey("chartsPart-series-$s"),
                      label: series.name,
                      says: "its marks",
                      onTap: () => _pick(_SeriesPick(s))),
              ]),
              const StudioNote("Or click the part on the chart."),
            ]),
          ]);
}
