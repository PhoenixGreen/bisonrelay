part of 'data_charts_design.dart';

// The gallery: every kind of chart, built from the ticked columns. Part of
// ChartsDesignState: its fields, lifecycle and build are in
// data_charts_design.dart.

extension _ChartsGallery on ChartsDesignState {
  /// _picks is the ticked columns sorted by what they hold: made once a
  /// sheet, range and ticking, and shared by every card, which read their
  /// columns through it once between them.
  Picks? get _picks {
    var s = _sheet, g = _gallery?.columns;
    if (s == null || g == null) return null;
    var range = _link.range;
    return keptBy(s, "chartsPicks", (range, g),
        () => picksFrom(s, range, g, kindOf: _kindOf));
  }

  /// _g is the gallery open: what the gallery's own parts read.
  _ChartGallery get _g => _gallery!;

  DataStyle? get _gStyle => dataStyleNamed(_g.style);

  /// _galleryChart is [kind]'s [preset] made from the ticked columns, in
  /// the gallery's style; null when it can't be.
  ChartElement? _galleryChart(ChartKind kind, ChartPreset preset,
      {Set<ChartModifier> mods = const {}}) {
    var p = _picks;
    if (p == null) return null;
    var made = presetChart(kind, preset, p, e.copyWith(title: ""), mods: mods);
    if (made == null) return null;
    var st = _gStyle;
    return st == null ? made : reread(chartInStyle(made, st), p.sheet);
  }

  Color get _galleryGround =>
      _gStyle?.ground ?? c.document.background.spec.background;

  bool _kindShown(ChartKind k) {
    if (_g.question != null && !k.questions.contains(_g.question)) {
      return false;
    }
    if (_g.use != null && !k.presets.any((pr) => pr.uses.contains(_g.use))) {
      return false;
    }
    var q = _g.query.trim().toLowerCase();
    if (q.isEmpty) return true;
    var text =
        "${k.type.label} ${k.use} ${k.presets.map((pr) => pr.name).join(" ")}"
            .toLowerCase();
    if (text.contains(q)) return true;
    return ChartsDesignState._synonyms.entries
        .any((en) => en.key.startsWith(q) && en.value.contains(k.type));
  }

  /// _galleryView is the gallery in the middle: the kinds that fit the ticked
  /// columns, or the designs of the kind opened.
  Widget _galleryView(BuildContext context) {
    final colors = ThemeNotifier.of(context).colors;
    var p = _picks;
    if (p == null || p.numbers.isEmpty) {
      return Center(
          child: Text("Tick at least one column of numbers on the left.",
              style: TextStyle(color: colors.onSurfaceVariant)));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
        child: Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 190,
                child: studioText(
                    key: const ValueKey("chartsGallerySearch"),
                    value: _g.query,
                    hint: "Search: race, spider, share…",
                    onChanged: (v) => setState(() {
                          _g.query = v;
                          _g.kind = null;
                          _g.preset = null;
                        })),
              ),
              ...studioUsePills(
                  "chartsGallery", _g.use, (u) => setState(() => _g.use = u)),
              SizedBox(
                width: 170,
                child: studioDrop<String>(
                    key: const ValueKey("chartsGalleryStyle"),
                    value: _g.style,
                    options: [
                      ("", "Style: as it is"),
                      for (var st in dataStyles) (st.name, "Style: ${st.name}"),
                    ],
                    onChanged: (v) => setState(() => _g.style = v)),
              ),
            ]),
      ),
      if (_g.kind == null)
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 6),
          child: Wrap(spacing: 4, runSpacing: 4, children: [
            for (var (q, name) in [
              (null, "All charts"),
              for (var x in ChartQuestion.values) (x, x.label),
            ])
              StudioPill(
                  key: ValueKey("chartsGalleryAsk-${q?.name ?? "all"}"),
                  label: name,
                  selected: _g.question == q,
                  onTap: () => setState(() => _g.question = q)),
          ]),
        ),
      Expanded(
          child: _g.kind == null
              ? _kindGrid(context, p)
              : _presetGrid(context, p)),
    ]);
  }

  /// _kindGrid is a card for every kind of chart, the ones that can show the
  /// ticked columns first and the best one marked.
  Widget _kindGrid(BuildContext context, Picks p) {
    final colors = ThemeNotifier.of(context).colors;
    var best = bestKind(p);
    var shown = chartKinds.where(_kindShown).toList();
    var fit = [
      for (var k in shown)
        if (k.reads(p) != null) k
    ];
    var unfit = [
      for (var k in shown)
        if (k.reads(p) == null) k
    ];
    // The best fit for the ticked columns first; then by how well each
    // suits them (kindFit), a poor one saying why.
    var suits = {for (var k in fit) k.type: kindFit(k, p)};
    var order = {for (var (i, k) in fit.indexed) k.type: i};
    fit.sort((a, b) {
      var first = (a.type == best ? 0 : 1).compareTo(b.type == best ? 0 : 1);
      if (first != 0) return first;
      var bySuit = suits[b.type]!.score.compareTo(suits[a.type]!.score);
      return bySuit != 0 ? bySuit : order[a.type]!.compareTo(order[b.type]!);
    });

    // Every card built (a few dozen thumbnails), so none waits for a scroll.
    return SingleChildScrollView(
        key: const ValueKey("chartsGallery"),
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 20),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (shown.isEmpty)
            Text("Nothing matches “$_g.query”.",
                style: TextStyle(color: colors.onSurfaceVariant)),
          studioCardGrid(
              [for (var k in fit) _kindCard(context, k, true, best, suits)]),
          if (unfit.isNotEmpty) ...[
            const StudioLabel("Need other columns"),
            Text("Tick columns like these on the left to use them.",
                style:
                    TextStyle(fontSize: 11.5, color: colors.onSurfaceVariant)),
            const SizedBox(height: 8),
            studioCardGrid([
              for (var k in unfit) _kindCard(context, k, false, best, suits)
            ]),
          ],
        ]));
  }

  /// _galleryCard is one card of the gallery: a thumbnail of [chart] (or
  /// [empty] on a blank where it cannot be drawn), then [words] under it.
  Widget _galleryCard(BuildContext context,
      {required Key key,
      required double opacity,
      required Color edge,
      double edgeWidth = 1.0,
      VoidCallback? onTap,
      ChartElement? chart,
      Widget? empty,
      required List<Widget> words}) {
    final colors = ThemeNotifier.of(context).colors;
    return Opacity(
      opacity: opacity,
      child: Material(
        color: colors.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: edge, width: edgeWidth)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: key,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(7),
                  child: chart == null
                      ? ColoredBox(
                          color: colors.surfaceContainerHighest, child: empty)
                      : CustomPaint(
                          size: Size.infinite,
                          painter: FittedElementPainter(
                              _firstRows(chart), _galleryGround)),
                ),
              ),
              const SizedBox(height: 6),
              ...words,
            ]),
          ),
        ),
      ),
    );
  }

  /// _kindCard is a kind of chart drawn with the ticked columns, or faded
  /// with what it needs where they do not suit it.
  Widget _kindCard(BuildContext context, ChartKind k, bool fits,
      ChartType? best, Map<ChartType, KindFit> suits) {
    final colors = ThemeNotifier.of(context).colors;
    var preset = k.presets.firstWhere(
        (pr) => _g.use == null || pr.uses.contains(_g.use),
        orElse: () => k.presets.first);
    var chart = fits ? _galleryChart(k, preset) : null;
    var suit = suits[k.type] ?? KindFit.good;
    return _galleryCard(context,
        key: ValueKey("chartsKind-${k.type.name}"),
        opacity: !fits
            ? 0.45
            : suit.poor
                ? 0.7
                : 1,
        edge: k.type == best && fits ? colors.primary : colors.outlineVariant,
        onTap: fits
            ? () => setState(() {
                  _g.kind = k.type;
                  _g.preset = null;
                  _g.mods = {};
                })
            : null,
        chart: chart,
        empty: Center(
            child: Text(k.type.label,
                style: TextStyle(color: colors.onSurfaceVariant))),
        words: [
          Row(children: [
            Expanded(
              child: Text(
                  "${k.type.label}${k.type == best && fits ? " · best fit" : ""}",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: colors.onSurface)),
            ),
            if (k.newBadge) _badge(context, "New", StudioInk.coral),
          ]),
          Text(!fits ? "Needs ${k.columnsWanted}" : suit.why ?? k.use,
              key: ValueKey("chartsKindSays-${k.type.name}"),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              // A warning in amber: the theme's tertiary is a panel
              // fill, and words in it vanish.
              style: TextStyle(
                  fontSize: 11.5,
                  color: fits && suit.why == null
                      ? colors.onSurfaceVariant
                      : const Color(0xFFD99A3E))),
        ]);
  }

  Widget _badge(BuildContext context, String text, Color colour) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
            color: colour.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(4)),
        child: Text(text.toUpperCase(),
            style: TextStyle(
                fontSize: 9.5,
                letterSpacing: 0.5,
                fontWeight: FontWeight.w800,
                color: colour)),
      );

  ChartKind get _kind => chartKinds.firstWhere((k) => k.type == _g.kind);

  /// _presetGrid is the designs of the kind opened, filtered to the use picked.
  Widget _presetGrid(BuildContext context, Picks p) {
    final colors = ThemeNotifier.of(context).colors;
    var kind = _kind;

    var presets = [
      for (var (i, pr) in kind.presets.indexed)
        if (_g.use == null || pr.uses.contains(_g.use)) (i, pr)
    ];
    if (presets.isEmpty) presets = [...kind.presets.indexed];
    // Every card built (a few dozen thumbnails), so none waits for a scroll.
    return SingleChildScrollView(
        key: const ValueKey("chartsGalleryPresets"),
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            StudioPill(
                key: const ValueKey("chartsGalleryBack"),
                label: "All charts",
                icon: Icons.arrow_back,
                onTap: () => setState(() {
                      _g.kind = null;
                      _g.preset = null;
                    })),
            const SizedBox(width: 10),
            Expanded(
              child: Text(kind.type.label,
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: colors.onSurface)),
            ),
          ]),
          CanvasHint(
              "${kind.use} Pick a starting design; every part can still be changed afterwards."),
          if (kind.caveat.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(kind.caveat,
                  style: const TextStyle(fontSize: 12, color: StudioInk.amber)),
            ),
          const SizedBox(height: 10),
          studioCardGrid([
            for (var (i, pr) in presets) _presetCard(context, kind, p, i, pr)
          ]),
        ]));
  }

  /// _presetCard is one of a kind's starting designs, faded with what it
  /// needs where the ticked columns cannot draw it.
  Widget _presetCard(
      BuildContext context, ChartKind kind, Picks p, int i, ChartPreset pr) {
    final colors = ThemeNotifier.of(context).colors;
    var needs = pr.needs?.call(p);
    return _galleryCard(context,
        key: ValueKey("chartsPreset-$i"),
        opacity: needs == null ? 1 : 0.45,
        edge: _g.preset == i ? colors.primary : colors.outlineVariant,
        edgeWidth: _g.preset == i ? 2 : 1,
        onTap: needs != null
            ? null
            : () {
                setState(() {
                  _g.preset = i;
                  _g.mods = {};
                });
                _galleryPlay.forward(from: 0);
              },
        chart: needs == null ? _galleryChart(kind, pr) : null,
        words: [
          Row(children: [
            Expanded(
              child: Text(pr.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: colors.onSurface)),
            ),
            if (pr.plays) _badge(context, "Plays", StudioInk.amber),
          ]),
          Text(needs == null ? pr.says : "Needs $needs",
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: colors.onSurfaceVariant)),
          const SizedBox(height: 4),
          Wrap(spacing: 4, children: [
            for (var u in pr.uses)
              _badge(context, u.label, ChartsDesignState._useColours[u]!),
          ]),
        ]);
  }

  /// _galleryPanel is the side panel while the gallery is open: the picked
  /// design's preview and the way to add it.
  Widget _galleryPanel(BuildContext context) {
    var p = _picks;
    var preset =
        _g.kind != null && _g.preset != null ? _kind.presets[_g.preset!] : null;
    var chart =
        preset == null ? null : _galleryChart(_kind, preset, mods: _g.mods);
    void cancel() => setState(() => _gallery = null);
    var mods = p == null || chart == null
        ? const <ChartModifier>[]
        : [
            for (var m in ChartModifier.values)
              if (m.fits(_kind.type, p)) m
          ];
    return StudioSide(
      header: StudioSideHeader(
        icon: Icons.add_chart,
        crumbs: [("Chart", cancel), ("New chart", null)],
        crumbKey: "chartsGalleryCrumb",
        title: preset == null
            ? "New chart"
            : "${_kind.type.label} · ${preset.name}",
        titleKey: const ValueKey("chartsTitle"),
        onUp: cancel,
      ),
      quick: _galleryQuick(chart, preset, p, cancel),
      body: [
        if (chart != null && mods.isNotEmpty) _galleryAddSection(mods),
      ],
    );
  }

  /// _galleryQuick is the picked design's preview, playing its arrival, with
  /// Start with this and Cancel; a note until columns are ticked.
  List<Widget> _galleryQuick(ChartElement? chart, ChartPreset? preset, Picks? p,
          VoidCallback cancel) =>
      [
        if (chart == null || p == null)
          const StudioNote(
              "Tick the columns to show on the left. Every kind of chart is "
              "drawn with them; the best fit first. Open one to see its "
              "starting designs.")
        else ...[
          AspectRatio(
            aspectRatio: 1.45,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: AnimatedBuilder(
                animation: _galleryPlay,
                builder: (context, _) => CustomPaint(
                    key: const ValueKey("chartsGalleryPreview"),
                    size: Size.infinite,
                    painter: FittedElementPainter(chart, _galleryGround,
                        reveal: _galleryPlay.value, sheet: _sheet)),
              ),
            ),
          ),
          const SizedBox(height: 8),
          StudioNote(preset!.says),
          const SizedBox(height: 8),
          studioButtons([
            studioButton("Play its arrival",
                key: const ValueKey("chartsGalleryReplay"),
                icon: Icons.play_arrow,
                onPressed: () => _galleryPlay.forward(from: 0)),
          ]),
        ],
        const SizedBox(height: 10),
        studioButtons([
          if (chart != null)
            studioButton("Start with this",
                key: const ValueKey("chartsGalleryStart"),
                primary: true,
                onPressed: () => _makePreset(chart)),
          studioButton("Cancel",
              key: const ValueKey("chartsGalleryCancel"), onPressed: cancel),
        ]),
      ];

  /// _galleryAddSection is Add to it: the modifiers that fit the kind, each a
  /// button that adds or takes it away.
  Widget _galleryAddSection(List<ChartModifier> mods) => studioSection(
          remember: "charts.galleryAdd",
          icon: Icons.add_circle_outline,
          title: "Add to it",
          summary: _g.mods.isEmpty
              ? "Nothing yet"
              : [for (var m in _g.mods) m.label].join(", "),
          open: true,
          children: [
            studioGroup(
                "",
                [
                  studioButtons([
                    for (var m in mods)
                      studioButton(m.label,
                          key: ValueKey("chartsGalleryMod-${m.name}"),
                          icon: _g.mods.contains(m) ? Icons.check : Icons.add,
                          primary: _g.mods.contains(m),
                          tooltip: m.says,
                          onPressed: () => setState(() => _g.mods.contains(m)
                              ? _g.mods.remove(m)
                              : _g.mods.add(m))),
                  ]),
                ],
                help: "It sets the layout, labels, what's picked out, "
                    "notes, grid and how it arrives. It keeps your data "
                    "and words; the style sets the colours and "
                    "typefaces."),
          ]);

  /// _makePreset puts [chart], made from the ticked columns, on the canvas
  /// as one of this sheet's charts, one undo step, and opens it.
  void _makePreset(ChartElement chart) {
    var s = _sheet;
    if (s == null) return;
    _write.end();
    c.beginInteraction();
    String id;
    if (_g.replacing && c.document.elementById(e.id) != null) {
      c.replaceElement(chart.rebase(e.base));
      id = e.id;
    } else {
      var made = c.addDataView(ElementKind.chart, s.id, _link.range);
      c.replaceElement(chart.rebase(made.base));
      id = made.id;
    }
    // Its arrival laid on the timeline, or a preset draws no different.
    if (chart.animation.on) {
      if (c.document.elementById(id) case ChartElement now) {
        c.applyChartAnimation(now, chart.animation.preset);
      }
    }
    c.endInteraction();
    setState(() => _gallery = null);
    widget.onPickChart(id);
  }
}
