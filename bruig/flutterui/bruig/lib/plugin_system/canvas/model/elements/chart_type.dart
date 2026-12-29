// chart_type.dart is what each kind of chart is: its name, its family
// (whether it has axes, and which painters draw it), its ways and the
// colours each way draws. A new type or way is added here; the compiler
// then asks for its family and its painter (render/chart_ways.dart), and
// the tests for its gallery kind.

/// ChartFamily is which painters draw a type, and so whether it has axes.
enum ChartFamily {
  /// axes is drawn on x and y axes (chart_cartesian.dart): bars, lines,
  /// points, candles.
  axes,

  /// round is drawn whole, out of the values' shares, with no axes
  /// (chart_circular.dart, its other ways chart_variants.dart): a pie, a
  /// doughnut, a waffle, radial bars, radar.
  round,

  /// infographic is drawn with no axes by chart_infographic.dart,
  /// chart_variants.dart, chart_timelines.dart, chart_extra.dart and
  /// chart_analysis.dart, as the table of ways (chart_ways.dart) says.
  infographic,
}

/// ChartColourKind is a set of a chart's own colours that a way may draw:
/// the series' colours, the colours by category (ChartElement.sliceColors)
/// and the up and down colours (riseColor, fallColor).
enum ChartColourKind { series, slices, riseFall }

/// ChartKeyShows is what a chart's key lists: its categories in their
/// colours (a pie's slices), its series in theirs, what up and down mean,
/// or nothing, for a way drawn in no colours of its own.
enum ChartKeyShows { categories, series, riseFall, none }

const _series = ChartColourKind.series;
const _slices = ChartColourKind.slices;
const _riseFall = ChartColourKind.riseFall;

/// ChartType is which drawing the numbers get. Its name is saved; its label
/// is the one word for it everywhere it is shown, the gallery included.
enum ChartType {
  bar("Columns", ChartFamily.axes, drawn: {_series, _slices}),
  groupedBar("Paired columns", ChartFamily.axes, drawn: {_series}),
  stackedBar("Stacked columns", ChartFamily.axes, drawn: {_series}),
  horizontalBar("Bars", ChartFamily.axes, drawn: {_series, _slices}),
  line("Line", ChartFamily.axes, drawn: {_series}),
  area("Area", ChartFamily.axes),
  scatter("Scatter", ChartFamily.axes),
  candlestick("Candles", ChartFamily.axes),
  pie("Pie", ChartFamily.round, drawn: {_slices}),
  donut("Doughnut", ChartFamily.round, drawn: {_slices}),
  // A hundred squares shared out: a share as so many in a hundred.
  waffle("Waffle", ChartFamily.round),
  radialBar("Radial bars", ChartFamily.round),
  radar("Radar", ChartFamily.round),
  gauge("Gauge", ChartFamily.infographic),
  pictogram("Pictogram", ChartFamily.infographic),
  sankey("Flow", ChartFamily.infographic),
  treemap("Treemap", ChartFamily.infographic),
  timeline("Timeline", ChartFamily.infographic),
  funnel("Funnel", ChartFamily.infographic),
  bubbles("Bubbles", ChartFamily.infographic),
  bullet("Bullet", ChartFamily.infographic, drawn: {_slices}),
  slope("Slope", ChartFamily.infographic),
  shareBar("Share bar", ChartFamily.infographic),
  lollipop("Lollipop", ChartFamily.infographic),
  // Drawn in chart_extra.dart.
  diverging("Diverging bars", ChartFamily.infographic),
  dumbbell("Dumbbell", ChartFamily.infographic),
  waterfall("Waterfall", ChartFamily.infographic),
  heatmap("Heatmap", ChartFamily.infographic),
  bigNumber("Big number", ChartFamily.infographic),
  beeswarm("Dot spread", ChartFamily.infographic),
  parliament("Parliament", ChartFamily.infographic),
  tileMap("Tile map", ChartFamily.infographic),
  pyramid("Pyramid", ChartFamily.infographic),
  // The kinds analysis needs, drawn in chart_analysis.dart.
  boxPlot("Box plot", ChartFamily.infographic),
  bump("Bump chart", ChartFamily.infographic),
  marimekko("Marimekko", ChartFamily.infographic, drawn: {_series});

  final String label;
  final ChartFamily family;

  /// _drawn is the colours a type with no ways draws; a type with ways says
  /// it on each way.
  final Set<ChartColourKind> _drawn;
  const ChartType(this.label, this.family,
      {Set<ChartColourKind> drawn = const {}})
      : _drawn = drawn;

  /// hasAxes is whether it is drawn on x and y axes, so the settings offer
  /// axis labels, a log scale and an average line only where they mean
  /// something.
  bool get hasAxes => family == ChartFamily.axes;

  /// ways is its ways (ChartDesign.mode), the first its own; empty for a
  /// type drawn one way.
  List<ChartWay> get ways => ChartWay._byType[this] ?? const [];

  /// coloursDrawn is which of its own colours a chart of this type, drawn
  /// [way], paints in its marks (the key aside): what the colour panel
  /// offers, and what a colour count treats as seen.
  Set<ChartColourKind> coloursDrawn(ChartWay? way) => way?._drawn ?? _drawn;

  /// keyShows is what the key of a chart of this type, drawn [way], lists:
  /// only colours its marks draw (coloursDrawn), so the key never names a
  /// colour the picture lacks. Categories where they are coloured apart,
  /// but on axes, where they are named along the axis and a bar's own
  /// colour is beside it; else the series; else up and down.
  ChartKeyShows keyShows(ChartWay? way) {
    var drawn = coloursDrawn(way);
    if (drawn.contains(_slices) && !hasAxes) return ChartKeyShows.categories;
    if (drawn.contains(_series)) return ChartKeyShows.series;
    if (drawn.contains(_riseFall)) return ChartKeyShows.riseFall;
    return ChartKeyShows.none;
  }

  /// isCandles is the one type that reads four series as a single mark.
  bool get isCandles => this == candlestick;

  /// startsAtZero is whether the value axis must include zero: bars are
  /// lengths; a candle is a position, and zero would squash it flat.
  bool get startsAtZero => !isCandles;

  /// isStacked is whether values accumulate, changing the axis maximum.
  bool get isStacked => this == stackedBar;

  /// needsFourSeries is a candle chart's requirement, so the settings say
  /// so rather than draw nothing.
  bool get needsFourSeries => isCandles;

  /// needsMultipleSeries is whether the type only differs from plain bars
  /// once there are two series to group or stack.
  bool get needsMultipleSeries => this == groupedBar || this == stackedBar;

  /// usesSmooth is whether curving between the points means anything.
  bool get usesSmooth => this == line || this == area || this == radar;

  /// isBar and isLinear split the axes types by how they are drawn, for
  /// an overlay of two kinds on one pair of axes.
  bool get isBar =>
      this == bar ||
      this == groupedBar ||
      this == stackedBar ||
      this == horizontalBar;
  bool get isLinear => this == line || this == area || this == scatter;
}

/// ChartWay is one of the ways a type can be drawn (a dumbbell's two dots
/// joined, or its arrows): [saved] is what ChartDesign.mode holds, [words]
/// what the panel says, and the colours it draws. A type's first way is the
/// one an empty or unknown mode means.
enum ChartWay {
  areaFilled(ChartType.area, "filled", "Filled", {_series}),
  areaShare(ChartType.area, "share", "Shares of the whole", {_series}),
  scatterDots(ChartType.scatter, "dots", "Dots", {_series}),
  scatterSized(
      ChartType.scatter, "sized", "Sized by a third number", {_series}),
  candlestickCandles(ChartType.candlestick, "candles", "Candles", {_riseFall}),
  candlestickMono(ChartType.candlestick, "mono", "Print mono", {}),
  candlestickBars(ChartType.candlestick, "bars", "Price bars", {_riseFall}),
  candlestickRange(ChartType.candlestick, "range", "Simple range", {_riseFall}),
  waffleSquares(ChartType.waffle, "squares", "Squares", {_slices}),
  waffleDots(ChartType.waffle, "dots", "Dots", {_slices}),
  waffleRising(ChartType.waffle, "rising", "Rising", {_slices}),
  radialBarArcs(ChartType.radialBar, "arcs", "Arcs", {_slices}),
  radialBarRings(ChartType.radialBar, "rings", "Rings", {_slices}),
  radialBarBars(ChartType.radialBar, "bars", "Bars round a circle", {_slices}),
  radialBarRose(ChartType.radialBar, "rose", "Rose", {_series}),
  radarFilled(ChartType.radar, "filled", "Filled", {_series}),
  radarDots(ChartType.radar, "dots", "Dots on spokes", {_series}),
  radarCompare(ChartType.radar, "compare", "Against another", {_series}),
  gaugeArc(ChartType.gauge, "arc", "Arc", {_slices}),
  gaugeBands(ChartType.gauge, "bands", "Needle over bands", {_slices}),
  gaugeDial(ChartType.gauge, "dial", "Dial", {_slices}),
  pictogramIcons(ChartType.pictogram, "icons", "Icons", {_slices}),
  pictogramRows(ChartType.pictogram, "rows", "A row each", {_slices}),
  pictogramBig(ChartType.pictogram, "big", "One big icon", {_slices}),
  sankeyFlows(ChartType.sankey, "flows", "A colour each", {_slices}),
  sankeyMoney(ChartType.sankey, "money", "Where the money goes", {_slices}),
  treemapTiles(ChartType.treemap, "tiles", "Tiles", {_slices}),
  treemapMarket(ChartType.treemap, "market", "Up and down", {_riseFall}),
  timelineLine(ChartType.timeline, "line", "Along a line", {_slices}),
  timelineDown(ChartType.timeline, "down", "Down the page", {_slices}),
  timelineSpans(ChartType.timeline, "spans", "Spans", {_slices}),
  timelineLanes(ChartType.timeline, "lanes", "Swimlanes", {_slices}),
  timelineEras(ChartType.timeline, "eras", "Era bands", {_slices}),
  timelineValue(
      ChartType.timeline, "value", "On a value line", {_slices, _series}),
  timelineCards(ChartType.timeline, "cards", "Cards", {_slices}),
  timelineBubbles(ChartType.timeline, "bubbles", "Bubbles in lanes", {_slices}),
  timelineSerpentine(ChartType.timeline, "serpentine", "Serpentine", {_slices}),
  timelineProgress(
      ChartType.timeline, "progress", "We are here", {_slices, _series}),
  timelineZoom(
      ChartType.timeline, "zoom", "A stretch zoomed in", {_slices, _series}),
  timelineSpiral(ChartType.timeline, "spiral", "Spiral", {_slices}),
  timelineThenNow(ChartType.timeline, "thenNow", "Then and now", {_slices}),
  timelineStrip(ChartType.timeline, "strip", "Event strip", {_slices, _series}),
  timelineAligned(
      ChartType.timeline, "aligned", "From the same start", {_slices}),
  funnelTapered(ChartType.funnel, "tapered", "Tapered", {_slices}),
  funnelBars(ChartType.funnel, "bars", "Bars from one edge", {_slices}),
  funnelGhost(ChartType.funnel, "ghost", "What was lost", {_slices}),
  bubblesPacked(ChartType.bubbles, "packed", "Packed", {_slices}),
  bubblesRow(ChartType.bubbles, "row", "In a row", {_slices}),
  bubblesClusters(
      ChartType.bubbles, "clusters", "In groups", {_slices, _series}),
  slopeValues(ChartType.slope, "values", "Values", {_slices}),
  slopeRank(ChartType.slope, "rank", "Rank to rank", {_riseFall}),
  shareBarBar(ChartType.shareBar, "bar", "One bar", {_slices}),
  shareBarMiddle(ChartType.shareBar, "middle", "From the middle", {_slices}),
  shareBarMajority(
      ChartType.shareBar, "majority", "With the halfway mark", {_slices}),
  lollipopRanked(ChartType.lollipop, "ranked", "Ranked", {_slices}),
  lollipopAverage(
      ChartType.lollipop, "average", "From the average", {_riseFall}),
  lollipopBig(ChartType.lollipop, "big", "Value in the dot", {_series}),
  divergingBars(ChartType.diverging, "bars", "Bars either side", {_riseFall}),
  divergingLikert(
      ChartType.diverging, "likert", "Agree or disagree", {_riseFall}),
  divergingColumns(
      ChartType.diverging, "columns", "Columns up and down", {_riseFall}),
  dumbbellGap(ChartType.dumbbell, "gap", "Two dots joined", {_series}),
  dumbbellArrows(ChartType.dumbbell, "arrows", "Arrows", {_series, _riseFall}),
  dumbbellRange(ChartType.dumbbell, "range", "A range", {_series}),
  waterfallBridge(ChartType.waterfall, "bridge", "Bridge", {_riseFall}),
  waterfallDown(ChartType.waterfall, "down", "Down the page", {_riseFall}),
  heatmapGrid(ChartType.heatmap, "grid", "Grid", {_series}),
  heatmapCalendar(ChartType.heatmap, "calendar", "Calendar", {_series}),
  heatmapStripes(ChartType.heatmap, "stripes", "Stripes", {}),
  bigNumberHero(ChartType.bigNumber, "hero", "The number", {}),
  bigNumberDelta(ChartType.bigNumber, "delta", "With the change", {_riseFall}),
  bigNumberSpark(ChartType.bigNumber, "spark", "With a sparkline", {_series}),
  bigNumberTiles(ChartType.bigNumber, "tiles", "Four tiles", {_riseFall}),
  beeswarmSwarm(ChartType.beeswarm, "swarm", "Beeswarm", {_series}),
  beeswarmStrip(ChartType.beeswarm, "strip", "A strip", {_series}),
  beeswarmBarcode(ChartType.beeswarm, "barcode", "Barcode", {_series}),
  parliamentRows(ChartType.parliament, "rows", "Seats in rows", {_slices}),
  parliamentWedges(ChartType.parliament, "wedges", "Wedges", {_slices}),
  tileMapSquares(ChartType.tileMap, "squares", "Squares", {_series}),
  tileMapHex(ChartType.tileMap, "hex", "Hexagons", {_series}),
  tileMapCircles(ChartType.tileMap, "circles", "Sized circles", {_series}),
  tileMapDrawn(ChartType.tileMap, "drawn", "A drawn map", {_series}),
  pyramidPyramid(ChartType.pyramid, "pyramid", "Pyramid", {_series}),
  pyramidButterfly(ChartType.pyramid, "butterfly", "Butterfly", {_series}),
  boxPlotBox(ChartType.boxPlot, "box", "Box and whiskers", {_series}),
  boxPlotViolin(ChartType.boxPlot, "violin", "Violin", {_series}),
  boxPlotDots(ChartType.boxPlot, "dots", "Every value", {_series}),
  bumpValues(ChartType.bump, "values", "Ranked by value", {_series}),
  bumpPlaces(ChartType.bump, "places", "Places as given", {_series});

  final ChartType _type;
  final String saved, words;
  final Set<ChartColourKind> _drawn;
  const ChartWay(this._type, this.saved, this.words, this._drawn);

  static final Map<ChartType, List<ChartWay>> _byType = {
    for (var t in ChartType.values)
      if (values.where((w) => w._type == t).toList() case var ways
          when ways.isNotEmpty)
        t: ways,
  };

  /// of is [type]'s way saved as [mode]: its first when [mode] is empty or
  /// none of its own, and null for a type drawn one way.
  static ChartWay? of(ChartType type, String mode) {
    var ways = type.ways;
    if (ways.isEmpty) return null;
    for (var w in ways) {
      if (w.saved == mode) return w;
    }
    return ways.first;
  }
}
