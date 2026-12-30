import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/data_sync.dart';
import 'package:bruig/plugin_system/canvas/model/decimal_dates.dart';
import 'package:bruig/plugin_system/canvas/model/design_use.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/tile_maps.dart';
import 'package:bruig/plugin_system/canvas/model/world_map.dart';

// chart_presets.dart is the Charts tab's gallery: every kind of chart,
// grouped by the question it answers, with its starting designs
// (sub-presets). A sub-preset sets layout, labels, emphasis, notes, grid
// and motion, never the data, colours or words, so a style (see
// data_styles.dart) and a preset mix freely. Each kind says how it would
// read the columns ticked on the left, or what it needs instead, and how
// well it suits them (its fit, kindFit).

/// ChartQuestion is what a chart answers, after the FT's Visual
/// Vocabulary; a kind can answer several.
enum ChartQuestion {
  magnitude("Compare sizes"),
  time("Change over time"),
  ranking("Rank"),
  part("Part of a whole"),
  distribution("Spread"),
  correlation("Relationship"),
  deviation("Up or down"),
  flow("Flow"),
  spatial("Places"),
  single("One number");

  final String label;
  const ChartQuestion(this.label);
}

/// Picks is the ticked columns, sorted by what they hold. Each column is
/// read from the sheet once, the first time a kind asks: the gallery asks
/// every kind of the same columns.
class Picks {
  final DataSheet sheet;
  final CellRange _range;
  final List<int> numbers, dates, _names;
  Picks(this.sheet, this._range,
      {this.numbers = const [],
      this.dates = const [],
      List<int> names = const []})
      : _names = names;

  final _shown = <int, List<String>>{};
  final _values = <int, List<double>>{};

  /// _shownIn is column [col]'s cells as shown, below the headings.
  List<String> _shownIn(int col) => _shown[col] ??= [
        for (var r = _range.r0 + 1; r <= _range.r1; r++)
          sheetShown(sheet, r, _range.c0 + col)
      ];

  /// _numbersIn is column [col]'s numbers, below the headings, leaving out
  /// the cells that hold none.
  List<double> _numbersIn(int col) => _values[col] ??= [
        for (var r = _range.r0 + 1; r <= _range.r1; r++)
          if (sheetValue(sheet, r, _range.c0 + col) case double v) v
      ];

  /// _labels is the column a chart is labelled by: a date for time, else a
  /// name, else the range's first column.
  int get _labels => _names.isNotEmpty
      ? _names.first
      : dates.isNotEmpty
          ? dates.first
          : 0;

  SheetLink _link(int labels, List<int> series) =>
      SheetLink(sheet.id, _range, labels: labels, series: series);

  /// _flows is whether a name column holds "From > To" labels.
  bool get _flows => _names
      .any((n) => _shownIn(n).any((v) => v.contains(">") || v.contains("→")));
}

/// ChartPreset is one starting design for a kind.
class ChartPreset {
  final String name, says;
  final List<DesignUse> uses;

  /// plays is whether it moves on its own (a race, steps): its card plays.
  final bool plays;

  /// needs, when set, is what it needs that the ticked columns lack
  /// ("a date column"); the card says so and can't be started.
  final String? Function(Picks)? needs;

  /// apply is the design on [e], which already reads the ticked columns.
  final ChartElement Function(ChartElement e, Picks p) apply;
  const ChartPreset(this.name, this.says, this.uses, this.apply,
      {this.plays = false, this.needs});
}

/// ChartKind is a card in the gallery: a type of chart (named by its
/// label), what it answers, how it reads the ticked columns and its
/// starting designs.
class ChartKind {
  final ChartType type;
  final String use;
  final List<ChartQuestion> questions;
  final String caveat;

  /// newBadge is whether its gallery card carries a "New" badge.
  final bool newBadge;

  /// reads is how it would draw the ticked columns, or null when it can't.
  final SheetLink? Function(Picks) reads;

  /// columnsWanted says the columns it reads, for a kind that can't read
  /// those ticked: "a column of numbers".
  final String columnsWanted;

  /// presets are its starting designs, in the gallery's order: some draw
  /// it in another of its ways (ChartDesign.mode).
  final List<ChartPreset> presets;

  /// _fit is how well it suits the ticked columns it can read, and why not
  /// (see kindFit); most kinds suit any.
  final KindFit Function(Ticked t) _fit;
  const ChartKind(
      {required this.type,
      required this.use,
      required this.questions,
      required this.reads,
      required this.columnsWanted,
      required this.presets,
      KindFit Function(Ticked t) fit = _suitsAny,
      this.caveat = "",
      this.newBadge = false})
      : _fit = fit;
}

const _i = DesignUse.infographic, _v = DesignUse.video, _a = DesignUse.analysis;

// ---- Small helpers the presets share.

/// _leader is the label of the largest mark of [e]'s first series.
String _leader(ChartElement e) {
  var d = e.data;
  if (d.series.isEmpty || d.categories.isEmpty) return "";
  var best = 0;
  for (var i = 0; i < d.categories.length; i++) {
    if (d.valueAt(0, i) > d.valueAt(0, best)) best = i;
  }
  return d.categories[best];
}

double _average(ChartElement e) {
  var d = e.data;
  if (d.series.isEmpty) return 0;
  var vs = [
    for (var i = 0; i < d.categories.length; i++)
      if (!d.valueAt(0, i).isNaN) d.valueAt(0, i)
  ];
  return vs.isEmpty ? 0 : vs.reduce((a, b) => a + b) / vs.length;
}

ChartElement _relink(ChartElement e, SheetLink Function(SheetLink) f) {
  var l = e.sheet;
  return l == null ? e : e.copyWith(sheet: f(l));
}

/// _top lights the [n] largest in the highlight colour, the rest faded.
ChartHighlight _top(int n) =>
    ChartHighlight(reach: ChartReach.top, n: n, fade: true);

/// _arrive is how a design arrives: a line drawn at a steady rate, since
/// easing bends the sense of time; bars and slices easing out, staggered a
/// little, never overshooting a value the data doesn't have; dots popping
/// in close together; a whole-plot wipe or sweep steady.
ChartAnimation _arrive(ChartAnimationPreset p, {bool inTurn = false}) =>
    ChartAnimation(
        preset: p,
        seriesInTurn: inTurn,
        ease: switch (p) {
          ChartAnimationPreset.drawOn ||
          ChartAnimationPreset.wipe ||
          ChartAnimationPreset.sweep =>
            ChartEase.linear,
          _ => ChartEase.easeOut,
        },
        gap: switch (p) {
          ChartAnimationPreset.grow => 0.3,
          ChartAnimationPreset.popIn || ChartAnimationPreset.random => 0.15,
          ChartAnimationPreset.fadeIn => 0.25,
          ChartAnimationPreset.morph => 0,
          _ => 0.55,
        });

String? _needsDates(Picks p) => p.dates.isEmpty ? "a date column" : null;

/// _averageLine is a dashed line at the first series' average.
const _averageLine = ChartNote(kind: ChartNoteKind.line, text: "Average");

/// _smallCharts is [e] as a small chart for each of the first ticked
/// column of names, on one scale, each in the series' own colour.
ChartElement _smallCharts(ChartElement e, Picks p) =>
    _relink(e, (l) => l.copyWith(split: p._names.first, colourBy: null));

// ---- How each kind reads the ticked columns.

SheetLink? _oneNumber(Picks p) =>
    p.numbers.isEmpty ? null : p._link(p._labels, [p.numbers.first]);

/// _whenReads is a timeline's: its events named, placed by a column of
/// numbers -- or by the years they happened, which read as dates.
SheetLink? _whenReads(Picks p) {
  // Its dates first: a number ticked beside them is what happened then (a
  // price, a count), for the ways that size or plot by it.
  if (p.dates.isEmpty) return p.numbers.isEmpty ? null : _oneNumber(p);
  var named = p._names.isNotEmpty ? p._names.first : p.dates.first;
  return p._link(named, [p.dates.first]);
}

/// _wordsOf is the average length of name column [col]'s words, and how
/// many different ones it has.
(double, int) _wordsOf(Picks p, int col) {
  var words = [
    for (var w in p._shownIn(col))
      if (w.trim() case var t when t.isNotEmpty) t
  ];
  if (words.isEmpty) return (0, 0);
  return (
    words.map((w) => w.length).reduce((a, b) => a + b) / words.length,
    words.toSet().length
  );
}

/// _aboutOf is the ticked column of words saying more about each event --
/// the longest, beyond the names -- or null.
int? _aboutOf(Picks p) {
  int? best;
  var longest = 18.0;
  for (var col in p._names.skip(1)) {
    var (mean, _) = _wordsOf(p, col);
    if (mean > longest) {
      longest = mean;
      best = col;
    }
  }
  return best;
}

/// _groupOf is the ticked column of words sorting the events into groups --
/// a few words, each on several rows -- or null.
int? _groupOf(Picks p) {
  var about = _aboutOf(p);
  var rows = p._range.r1 - p._range.r0;
  int? best;
  var fewest = rows;
  for (var col in p._names.skip(1)) {
    if (col == about) continue;
    var (_, distinct) = _wordsOf(p, col);
    if (distinct >= 1 && distinct < fewest) {
      fewest = distinct;
      best = col;
    }
  }
  return best;
}

/// _timelineWay is [e] drawn timeline [way]: its start, and an end where
/// [ends] or a number where [number], coloured by groups where [grouped].
ChartElement _timelineWay(ChartElement e, Picks p, ChartWay way,
    {bool ends = false, bool number = false, bool grouped = false}) {
  var out = _relink(
      _way(e, way),
      (l) => l.copyWith(series: [
            l.series.first,
            if (ends && p.dates.length > 1) p.dates[1],
            if (number && p.numbers.isNotEmpty) p.numbers.first,
          ], colourBy: grouped ? _groupOf(p) : null, pointNames: _aboutOf(p)));
  return out;
}

ChartElement _evenly(ChartElement e) =>
    e.copyWith(design: e.design.copyWith(even: true));

String? _needsEnds(Picks p) =>
    p.dates.length < 2 ? "a second column of dates: when each ends" : null;
String? _needsNumber(Picks p) =>
    p.numbers.isEmpty ? "a column of numbers beside the dates" : null;

SheetLink? _ranked(Picks p) => p.numbers.isEmpty
    ? null
    : p._link(p._labels, [p.numbers.first]).copyWith(sortBy: p.numbers.first);
SheetLink? _several(Picks p) => p.numbers.length < 2
    ? null
    : p._link(p._labels, p.numbers.take(6).toList());
SheetLink? _overTime(Picks p) {
  if (p.numbers.isEmpty || p.dates.isEmpty) return null;
  // A long sheet: one number, a line for each name. A wide one: a line
  // for each column of numbers, not the first column's alone.
  if (p._names.isNotEmpty) {
    return p._link(p.dates.first, [p.numbers.first]).copyWith(
        colourBy: p._names.first);
  }
  return p._link(p.dates.first, p.numbers.take(6).toList());
}

SheetLink? _pair(Picks p) => p.numbers.length < 2
    ? null
    : p._link(p.numbers.first, [p.numbers[1]]).copyWith(
        // The points named by the names ticked, not by their numbers.
        pointNames: p._names.firstOrNull);

final chartKinds = <ChartKind>[
  ChartKind(
      type: ChartType.bar,
      fit: _fitColumns,
      use: "Compare a few amounts, or show a total each period.",
      questions: [ChartQuestion.magnitude, ChartQuestion.time],
      reads: _oneNumber,
      columnsWanted: "a column of numbers",
      presets: [
        const ChartPreset(
            "Clean columns",
            "A hairline grid with the numbers on it, a dark baseline, no value labels.",
            [_a],
            _cleanColumns),
        const ChartPreset(
            "Labelled, no axis",
            "A bold value above every column; no axis or grid.",
            [_i, _v],
            _labelledColumns),
        const ChartPreset(
            "One-column story",
            "Every column grey but the largest, which carries its value and a label.",
            [_a, _v],
            _oneStory),
        const ChartPreset(
            "Above and below average",
            "A dashed average line; columns above it lit, the rest faded.",
            [_a],
            _aboveAverage),
        const ChartPreset(
            "Poster columns",
            "Thick round-topped columns on pale tracks, the values printed inside.",
            [_i],
            _posterColumns),
        ChartPreset(
            "Histogram",
            "How the numbers spread: counted into eight ranges, columns touching.",
            [_a],
            (e, p) => _relink(_cleanColumns(e, p), (l) => l.copyWith(bins: 8))
                .copyWith(barGap: 0.04, showValues: true)),
      ]),
  const ChartKind(
      type: ChartType.horizontalBar,
      use: "Rank things, especially with long names.",
      questions: [ChartQuestion.magnitude, ChartQuestion.ranking],
      reads: _ranked,
      columnsWanted: "a column of numbers",
      presets: [
        ChartPreset(
            "Ranked list",
            "Sorted, each name on its own line above a thin bar, the value at the end.",
            [_a, _i],
            _rankedList),
        ChartPreset("Highlight one", "Every bar grey but the leader.", [_a, _v],
            _barsOneLit),
        ChartPreset(
            "Labels inside",
            "Thick rounded bars with their values written inside.",
            [_i, _v],
            _thickBars),
        ChartPreset(
            "Track bars",
            "A pale full-length track behind each bar, so it reads as filled up.",
            [_i],
            _trackBars),
        ChartPreset("Scale and grid", "Hairlines and a scale; no value labels.",
            [_a], _barsScale),
        ChartPreset(
            "Top five and the rest",
            "The first five, then everyone else added up as one grey bar.",
            [_a, _i],
            _topFive),
        ChartPreset(
            "Bar race",
            "Plays through the dates: bars swap places, the date large behind.",
            [_v],
            _barRace,
            plays: true,
            needs: _needsDates),
      ]),
  const ChartKind(
      type: ChartType.groupedBar,
      use: "Compare two series side by side within each group.",
      questions: [ChartQuestion.magnitude, ChartQuestion.time],
      reads: _several,
      columnsWanted: "two columns of numbers",
      presets: [
        ChartPreset("Pairs with values", "Pairs of columns, values on top.",
            [_a], _pairsValues),
        ChartPreset("Pairs, no axis", "No grid or axis; a key at the top.",
            [_i, _v], _pairsClean),
        ChartPreset(
            "Small charts",
            "A small chart for each, its pair side by side, on one scale.",
            [_a],
            _pairsSplit),
      ]),
  const ChartKind(
      type: ChartType.stackedBar,
      use: "Show totals and what they're made of.",
      questions: [ChartQuestion.part, ChartQuestion.magnitude],
      reads: _several,
      columnsWanted: "two columns of numbers",
      presets: [
        ChartPreset("Stacked, keyed", "The parts stacked, a key beside.", [_a],
            _stackKeyed),
        ChartPreset("Labelled blocks", "Every part with its value printed.",
            [_i], _stackLabelled),
        ChartPreset(
            "Built layer by layer",
            "Each layer arrives across every column in turn.",
            [_v],
            _stackLayers),
      ]),
  const ChartKind(
      type: ChartType.line,
      fit: _fitLine,
      use: "Show change over time; compare a few trends.",
      questions: [ChartQuestion.time],
      reads: _overTime,
      columnsWanted: "a date column and numbers",
      presets: [
        ChartPreset(
            "Editorial lines",
            "Names at the line ends, no key, hairline grid.",
            [_a],
            _editorialLines),
        ChartPreset("Top three lit",
            "Every line grey but the top three, named.", [_a, _v], _linesLit),
        ChartPreset(
            "Hero line",
            "One thick curved line with its points, no grid.",
            [_i, _v],
            _heroLine),
        ChartPreset("Log scale", "Each step up ten times the last.", [_a, _v],
            _logLines),
        ChartPreset("Small charts",
            "A small chart for each thing, on one scale.", [_a], _splitLines,
            needs: _needsName),
        ChartPreset("Steps", "Flat then straight up: for values that jump.",
            [_a], _stepLines),
        ChartPreset("Drawn on", "The lines trace themselves along the dates.",
            [_v], _drawnLines,
            plays: true),
      ]),
  ChartKind(
      type: ChartType.area,
      fit: _fitLine,
      use: "A total over time, or how its parts change.",
      questions: [ChartQuestion.time, ChartQuestion.part],
      reads: _overTime,
      columnsWanted: "a date column and numbers",
      presets: [
        const ChartPreset(
            "Filled area", "A filled area from zero.", [_a, _i], _area),
        const ChartPreset(
            "Curved, no grid", "Soft curves, no grid.", [_i, _v], _areaSoft),
        ChartPreset(
            "Shares of the whole",
            "Each band its share, stacked to a hundred: how the mix changes.",
            [_a],
            (e, p) => _way(_plain(e), ChartWay.areaShare).copyWith(
                showLegend: true,
                animation: _arrive(ChartAnimationPreset.wipe)),
            needs: _needsTwoNumbers),
      ]),
  ChartKind(
      type: ChartType.scatter,
      fit: _fitScatter,
      use: "Show how two numbers relate across many things.",
      questions: [ChartQuestion.correlation],
      reads: _pair,
      columnsWanted: "two columns of numbers",
      presets: [
        const ChartPreset(
            "Labelled points", "Every point named.", [_a], _scatterNamed),
        const ChartPreset("Top three lit", "Everything grey but the top three.",
            [_a, _v], _scatterLit),
        const ChartPreset("Popping in", "Points appear in no particular order.",
            [_v], _scatterPop,
            plays: true),
        const ChartPreset(
            "Quadrants",
            "Dashed lines at the averages split it in four.",
            [_i, _a],
            _scatterQuadrants),
        const ChartPreset("With a trend",
            "A straight trend line through the points.", [_a], _scatterTrend),
        const ChartPreset(
            "Joined",
            "The points joined in the order of the rows.",
            [_a],
            _scatterJoined),
        ChartPreset(
            "Sized by a third number",
            "A bubble each, as big as its third number: spend, points and crowd.",
            [_a, _i],
            (e, p) => _relink(_way(_scatterNamed(e, p), ChartWay.scatterSized),
                (l) => l.copyWith(series: [p.numbers[1], p.numbers[2]])),
            needs: (p) =>
                p.numbers.length < 3 ? "a third column of numbers" : null),
        ChartPreset(
            "Over time, joined",
            "The points joined in date order, each named by its date.",
            [_a, _v],
            (e, p) => _relink(
                _scatterNamed(e, p).copyWith(
                    design: const ChartDesign(connect: true),
                    animation: _arrive(ChartAnimationPreset.drawOn)),
                (l) => l.copyWith(pointNames: p.dates.first)),
            needs: _needsDates),
      ]),
  ChartKind(
      type: ChartType.candlestick,
      use: "Open, high, low and close for each period (prices).",
      questions: [ChartQuestion.time],
      reads: _candles,
      columnsWanted: "four columns of numbers: open, high, low, close",
      presets: [
        const ChartPreset("Classic", "Up and down candles with a grid.", [_a],
            _candleClassic),
        const ChartPreset(
            "Clean", "No grid; thick candles.", [_i, _v], _candleClean),
        ChartPreset(
            "Print mono",
            "Up candles hollow, down solid, in one ink.",
            [_a],
            (e, p) => _way(_candleClassic(e, p), ChartWay.candlestickMono)),
        ChartPreset("Price bars", "A tick each side for open and close.", [_a],
            (e, p) => _way(_candleClassic(e, p), ChartWay.candlestickBars)),
        ChartPreset(
            "Simple range",
            "High to low as a bar, the close as a dot.",
            [_v, _i],
            (e, p) => _way(_candleClean(e, p), ChartWay.candlestickRange)),
      ]),
  const ChartKind(
      type: ChartType.pie,
      fit: _fitShares,
      use: "Two or three shares of one whole.",
      questions: [ChartQuestion.part],
      reads: _oneNumber,
      columnsWanted: "a column of numbers",
      presets: [
        ChartPreset(
            "Largest slice lit",
            "The biggest slice in the accent, the rest faded.",
            [_i, _v],
            _pieOne),
        ChartPreset(
            "Labelled", "Each slice with its share.", [_a], _pieLabelled),
        ChartPreset(
            "Swept round", "The slices sweep in from the top.", [_v], _pieSweep,
            plays: true),
      ],
      caveat:
          "Hard to compare more than a few slices: Bars or a Share bar read better."),
  const ChartKind(
      type: ChartType.donut,
      fit: _fitShares,
      use: "Shares of a whole with a number in the middle.",
      questions: [ChartQuestion.part, ChartQuestion.single],
      reads: _oneNumber,
      columnsWanted: "a column of numbers",
      presets: [
        ChartPreset("Total in the middle",
            "A ring with the total in the middle.", [_i, _v, _a], _donutTotal),
        ChartPreset(
            "Leader in the middle",
            "The largest share named in the middle, lit.",
            [_i, _v],
            _donutLeader),
        ChartPreset("Thin ring", "A thin ring with a key.", [_a], _donutThin),
        ChartPreset(
            "Half doughnut",
            "An arch with the total in its opening: shares of seats.",
            [_i, _a],
            _donutHalf),
        ChartPreset("Gapped", "Gaps between the parts: friendlier.", [_i],
            _donutGapped),
      ]),
  ChartKind(
      type: ChartType.waffle,
      fit: _fitPicture,
      use: "A share as so many in a hundred.",
      questions: [ChartQuestion.part, ChartQuestion.single],
      reads: _oneNumber,
      columnsWanted: "a column of numbers",
      presets: [
        const ChartPreset(
            "Squares", "A hundred squares shared out.", [_i, _v], _waffle),
        const ChartPreset(
            "Filling in", "The squares fill one by one.", [_v], _waffleFill,
            plays: true),
        ChartPreset("Dots", "Circles instead of squares, for a rounded look.",
            [_i], (e, p) => _way(_waffle(e, p), ChartWay.waffleDots)),
        ChartPreset("Rising", "Filling from the bottom up, like a column.",
            [_i, _v], (e, p) => _way(_waffleFill(e, p), ChartWay.waffleRising)),
      ]),
  ChartKind(
      type: ChartType.radialBar,
      use: "A few values as rings round a circle.",
      questions: [ChartQuestion.magnitude, ChartQuestion.single],
      reads: _oneNumber,
      columnsWanted: "a column of numbers",
      presets: [
        const ChartPreset(
            "Rings", "Rings, largest outside.", [_i, _v], _radial),
        const ChartPreset(
            "Swept round", "The rings sweep round in turn.", [_v], _radialSweep,
            plays: true),
        ChartPreset(
            "Rings on tracks",
            "Full rings on pale tracks, each a share of the largest.",
            [_i, _v],
            (e, p) => _way(_radialSweep(e, p), ChartWay.radialBarRings)),
        ChartPreset(
            "Bars round a circle",
            "Bars standing out from a centre circle.",
            [_i, _v],
            (e, p) => _way(_radial(e, p), ChartWay.radialBarBars)),
        ChartPreset("Rose", "A wedge each, its area matching its value.",
            [_a, _i], (e, p) => _way(_radial(e, p), ChartWay.radialBarRose)),
      ]),
  ChartKind(
      type: ChartType.radar,
      fit: _fitRadar,
      use: "A profile across five or six measures.",
      questions: [ChartQuestion.magnitude],
      reads: _radarReads,
      columnsWanted: "three or more columns of numbers",
      presets: [
        const ChartPreset(
            "Profile", "Filled shapes with a polygon grid.", [_i, _a], _radar),
        const ChartPreset("Leader against the rest",
            "The leader lit, the others faded.", [_a, _v], _radarLit),
        ChartPreset(
            "Dots on spokes",
            "Values as dots, no filled area to mislead.",
            [_a],
            (e, p) => _way(_radar(e, p), ChartWay.radarDots)),
        ChartPreset(
            "Against another",
            "The first filled, the others as grey outlines behind it.",
            [_a, _v],
            (e, p) => _way(_radar(e, p), ChartWay.radarCompare)),
      ],
      caveat:
          "The shape depends on the axis order: Radial bars or small charts are often clearer."),
  ChartKind(
      type: ChartType.gauge,
      fit: _fitGauge,
      use: "One value against its range or target.",
      questions: [ChartQuestion.single],
      reads: _oneNumber,
      columnsWanted: "a column of numbers",
      presets: [
        const ChartPreset(
            "Dial", "The first value on a dial.", [_i, _a], _gauge),
        const ChartPreset(
            "Sweeping", "The dial sweeps up to the value.", [_v], _gaugeSweep,
            plays: true),
        ChartPreset("Needle over bands", "A needle over three graduated bands.",
            [_i], (e, p) => _way(_gaugeSweep(e, p), ChartWay.gaugeBands)),
        ChartPreset(
            "Speedometer",
            "Open at the bottom with ticks, like a car's.",
            [_i, _v],
            (e, p) => _way(_gaugeSweep(e, p), ChartWay.gaugeDial)),
      ],
      caveat: "Shows little for its size: a Bullet says more."),
  ChartKind(
      type: ChartType.pictogram,
      fit: _fitPicture,
      use: "Counts as rows of icons: people, coins, tickets.",
      questions: [
        ChartQuestion.part,
        ChartQuestion.single,
        ChartQuestion.magnitude
      ],
      reads: _oneNumber,
      columnsWanted: "a column of numbers",
      presets: [
        const ChartPreset("People", "A row of people, coloured by the shares.",
            [_i, _v], _pictoPeople),
        const ChartPreset("Coins", "Coins, popping in.", [_i, _v], _pictoCoins,
            plays: true),
        ChartPreset(
            "A row each",
            "Icons in a row per category, compared like bars.",
            [_a, _i],
            (e, p) => _way(_pictoPeople(e, p), ChartWay.pictogramRows)),
        ChartPreset(
            "One big icon",
            "A large figure filling up to the first share.",
            [_i, _v],
            (e, p) => _way(_pictoPeople(e, p), ChartWay.pictogramBig)),
      ]),
  ChartKind(
      type: ChartType.sankey,
      use: "Amounts flowing from sources into uses.",
      questions: [ChartQuestion.flow],
      reads: _flowReads,
      columnsWanted: "labels like “Tickets > Revenue” and an amount",
      presets: [
        const ChartPreset("Left to right",
            "Flows coloured by where they start.", [_a, _i], _sankey),
        const ChartPreset(
            "Growing", "The flows grow across in turn.", [_v], _sankeyGrow,
            plays: true),
        ChartPreset("Follow the largest", "Every flow faded but the largest.",
            [_a, _v], (e, p) => _sankey(e, p).copyWith(highlights: [_top(1)])),
        ChartPreset(
            "Where the money goes",
            "What comes in one colour, what goes out another, profit in the accent.",
            [_i, _a],
            (e, p) => _way(_sankey(e, p), ChartWay.sankeyMoney)),
      ]),
  ChartKind(
      type: ChartType.treemap,
      fit: _fitTreemap,
      use: "Many parts of a whole as rectangles.",
      questions: [ChartQuestion.part],
      reads: _ranked,
      columnsWanted: "a column of numbers",
      presets: [
        const ChartPreset("Tiles", "Largest first, names and values inside.",
            [_a, _i], _treemap),
        const ChartPreset("Leader lit", "Every tile grey but the largest.",
            [_a, _v], _treemapLit),
        ChartPreset(
            "Up and down",
            "Sized by the first number, coloured by whether the second is up or down.",
            [_a],
            // The second number read too: the change it is coloured by.
            (e, p) => _relink(_way(_treemap(e, p), ChartWay.treemapMarket),
                (l) => l.copyWith(series: p.numbers.take(2).toList())),
            needs: (p) =>
                p.numbers.length < 2 ? "a second column: the change" : null),
      ]),
  ChartKind(
      type: ChartType.timeline,
      fit: _fitTimeline,
      use: "Events along a line.",
      questions: [ChartQuestion.time],
      reads: _whenReads,
      columnsWanted: "a column of numbers (dates or years)",
      presets: [
        const ChartPreset(
            "Along a line", "Events placed along a line.", [_i, _a], _timeline),
        const ChartPreset(
            "One at a time", "Each event arrives in turn.", [_v], _timelineTurn,
            plays: true),
        ChartPreset(
            "Down the page",
            "Events down a line at the left, for long stories.",
            [_i, _v],
            (e, p) => _way(_timelineTurn(e, p), ChartWay.timelineDown)),
        // Timeline designs.
        ChartPreset(
            "Spans",
            "Each from its start to its end, packed into rows, like a Gantt chart.",
            [_i, _a],
            (e, p) => _timelineWay(
                _timelineGrow(e, p), p, ChartWay.timelineSpans,
                ends: true, grouped: true),
            needs: _needsEnds),
        ChartPreset(
            "Swimlanes",
            "A lane for each group, its events in it.",
            [_i, _a],
            (e, p) => _timelineWay(
                _timelineGrow(e, p), p, ChartWay.timelineLanes,
                ends: true, grouped: true),
            needs: (p) => _groupOf(p) == null
                ? "a column of groups to make lanes"
                : null),
        ChartPreset(
            "Era bands",
            "Periods as bands behind, the events in front.",
            [_i, _a],
            (e, p) => _timelineWay(
                _timelineGrow(e, p), p, ChartWay.timelineEras,
                ends: true),
            needs: _needsEnds),
        ChartPreset(
            "On a value line",
            "A line of numbers over time, the events numbered on it with a key.",
            [_a, _i],
            (e, p) => _timelineWay(
                _timelineDraw(e, p), p, ChartWay.timelineValue,
                number: true),
            needs: _needsNumber),
        ChartPreset(
            "Cards",
            "A card for each event either side of a spine, with a line about it.",
            [_i, _v],
            (e, p) =>
                _timelineWay(_timelineTurn(e, p), p, ChartWay.timelineCards),
            plays: true),
        ChartPreset(
            "Bubbles in lanes",
            "Circles sized by a number at their dates, a lane for each group.",
            [_i, _a],
            (e, p) => _timelineWay(
                _timelineTurn(e, p), p, ChartWay.timelineBubbles,
                number: true, grouped: true),
            needs: _needsNumber),
        ChartPreset(
            "Serpentine",
            "The line folded down the page, drawing on as it plays.",
            [_v, _i],
            (e, p) => _timelineWay(
                _timelineDraw(e, p), p, ChartWay.timelineSerpentine),
            plays: true),
        ChartPreset(
            "We are here",
            "Solid up to today, dashed after it: a roadmap.",
            [_i, _a],
            (e, p) =>
                _timelineWay(_timeline(e, p), p, ChartWay.timelineProgress)),
        // More timeline designs.
        ChartPreset(
            "Evenly spaced",
            "In order, evenly apart, the years between them written in the gaps.",
            [_i, _v],
            (e, p) => _evenly(_timelineTurn(e, p))),
        ChartPreset(
            "A stretch zoomed in",
            "The whole story along the top, its busiest years drawn large.",
            [_i, _a],
            (e, p) =>
                _timelineWay(_timelineTurn(e, p), p, ChartWay.timelineZoom)),
        ChartPreset(
            "Spiral",
            "Time wound outwards from the middle.",
            [_i, _v],
            (e, p) =>
                _timelineWay(_timelineDraw(e, p), p, ChartWay.timelineSpiral),
            plays: true),
        ChartPreset(
            "Then and now",
            "The first and the last side by side, the time and change between.",
            [_i, _v],
            (e, p) => _timelineWay(
                _timelineTurn(e, p), p, ChartWay.timelineThenNow,
                number: true)),
        ChartPreset(
            "Event strip",
            "A tick for every event, how crowded each stretch is as a hill.",
            [_a, _i],
            (e, p) => _timelineWay(
                _timelineDraw(e, p), p, ChartWay.timelineStrip,
                number: true)),
        ChartPreset(
            "From the same start",
            "Each group measured from its own first event: how long, not when.",
            [_a, _i],
            (e, p) => _timelineWay(
                _timelineGrow(e, p), p, ChartWay.timelineAligned,
                ends: true, grouped: true),
            needs: (p) =>
                _groupOf(p) == null ? "a column of groups to line up" : null),
      ]),
  ChartKind(
      type: ChartType.funnel,
      fit: _fitFunnel,
      use: "Stages narrowing as people drop out.",
      questions: [ChartQuestion.flow],
      reads: _oneNumber,
      columnsWanted: "a column of numbers",
      presets: [
        const ChartPreset(
            "Stages", "Stages with their values.", [_i, _a], _sortedValues),
        const ChartPreset("Dropping in", "The stages drop in one at a time.",
            [_v], _funnelTurn,
            plays: true),
        ChartPreset(
            "Bars from one edge",
            "Stages as bars on one baseline, so lengths compare; the share kept beside.",
            [_a],
            (e, p) => _way(_sortedValues(e, p), ChartWay.funnelBars)),
        ChartPreset(
            "What was lost",
            "Each stage over a pale ghost of the one before.",
            [_a, _v],
            (e, p) => _way(_funnelTurn(e, p), ChartWay.funnelGhost)),
      ]),
  ChartKind(
      type: ChartType.bubbles,
      fit: _fitBubbles,
      use: "Sizes as circles packed together.",
      questions: [ChartQuestion.magnitude, ChartQuestion.part],
      reads: _oneNumber,
      columnsWanted: "a column of numbers",
      presets: [
        const ChartPreset("Packed", "Circles sized by area, names inside.",
            [_i, _v], _bubbles),
        const ChartPreset("Leader lit", "Every bubble grey but the largest.",
            [_a, _v], _bubblesLit),
        ChartPreset(
            "In a row",
            "Circles side by side on one floor, so sizes compare.",
            [_i, _a],
            (e, p) => _way(_bubbles(e, p), ChartWay.bubblesRow)),
        ChartPreset(
            "In groups",
            "A named cluster per group, from a second column of names.",
            [_a, _i],
            (e, p) => _way(
                p._names.length > 1
                    ? _relink(_bubbles(e, p),
                        (l) => l.copyWith(colourBy: p._names[1]))
                    : _relink(_bubbles(e, p),
                        (l) => l.copyWith(series: p.numbers.take(4).toList())),
                ChartWay.bubblesClusters),
            needs: (p) => p._names.length < 2 && p.numbers.length < 2
                ? "a second column of names to group by"
                : null),
      ]),
  const ChartKind(
      type: ChartType.bullet,
      use: "A value against its target and bands.",
      questions: [ChartQuestion.single, ChartQuestion.deviation],
      reads: _bulletReads,
      columnsWanted: "a column of numbers (and one of targets)",
      presets: [
        ChartPreset(
            "Against target", "A bar against its target tick.", [_a], _bullet),
        ChartPreset(
            "Growing", "The bars grow to their values.", [_v, _i], _bulletGrow,
            plays: true),
      ]),
  ChartKind(
      type: ChartType.slope,
      fit: _fitFirstTwo,
      use: "Each thing from one value to the next.",
      questions: [ChartQuestion.time, ChartQuestion.ranking],
      reads: _several,
      columnsWanted: "two columns of numbers",
      presets: [
        const ChartPreset(
            "Two columns", "Names and values at both ends.", [_a, _i], _slope),
        const ChartPreset("Top three lit", "Every line grey but the top three.",
            [_a, _v], _slopeLit),
        ChartPreset(
            "Rank to rank",
            "Places rather than values: who went up the table.",
            [_a, _v],
            (e, p) => _way(_slope(e, p), ChartWay.slopeRank)),
      ]),
  ChartKind(
      type: ChartType.shareBar,
      fit: _fitShares,
      use: "One bar split into its shares.",
      questions: [ChartQuestion.part],
      reads: _oneNumber,
      columnsWanted: "a column of numbers",
      presets: [
        const ChartPreset("Named shares", "One bar, the shares written inside.",
            [_i, _a], _sortedValues),
        const ChartPreset("Wiped across", "The shares wipe in left to right.",
            [_v], _shareWipe,
            plays: true),
        ChartPreset(
            "From the middle",
            "Two sides growing out from a centre line.",
            [_a, _v],
            (e, p) => _way(_shareWipe(e, p), ChartWay.shareBarMiddle)),
        ChartPreset(
            "With the halfway mark",
            "A line at the halfway mark and how many make a majority.",
            [_a, _v],
            (e, p) => _way(_sortedValues(e, p), ChartWay.shareBarMajority)),
      ]),
  ChartKind(
      type: ChartType.lollipop,
      use: "Ranked values with the end point in focus.",
      questions: [
        ChartQuestion.magnitude,
        ChartQuestion.ranking,
        ChartQuestion.deviation
      ],
      reads: _ranked,
      columnsWanted: "a column of numbers",
      presets: [
        const ChartPreset("Ranked", "Thin stems, round ends, values beside.",
            [_a, _i], _lollipop),
        const ChartPreset("Leader lit", "Grey stems, the leader in the accent.",
            [_a, _v], _lollipopLit),
        ChartPreset(
            "From the average",
            "Stems out from an average line, above and below in two colours.",
            [_a],
            (e, p) => _way(_lollipop(e, p), ChartWay.lollipopAverage)),
        ChartPreset("Value in the dot", "Large dots with the value inside.",
            [_i, _v], (e, p) => _way(_lollipop(e, p), ChartWay.lollipopBig)),
      ]),
  // ---- Kinds whose cards are badged New (newBadge).
  const ChartKind(
      type: ChartType.diverging,
      fit: _fitDiverging,
      use: "Winners and losers either side of zero; survey answers.",
      questions: [ChartQuestion.deviation, ChartQuestion.ranking],
      reads: _ranked,
      columnsWanted: "a column of numbers (up and down)",
      presets: [
        ChartPreset(
            "Gains and losses",
            "Sorted, up one colour, down another, names on the far side of zero.",
            [_a, _i, _v],
            _divBars),
        ChartPreset("Agree or disagree",
            "Survey answers centred on the middle one.", [_a], _divLikert,
            needs: _needsThree),
        ChartPreset("Change columns", "Columns up and down from zero.",
            [_a, _v], _divColumns),
      ],
      newBadge: true),
  ChartKind(
      type: ChartType.dumbbell,
      fit: _fitFirstTwo,
      use: "The gap between two values for each thing.",
      questions: [ChartQuestion.deviation, ChartQuestion.time],
      reads: _twoNumbers,
      columnsWanted: "two columns of numbers",
      presets: [
        ChartPreset("The gap", "Two dots joined, named once at the top.",
            [_a, _i], (e, p) => _mode(e, ChartWay.dumbbellGap)),
        ChartPreset(
            "Arrows",
            "From before to after, coloured by the way it went.",
            [_a, _v],
            (e, p) => _mode(e, ChartWay.dumbbellArrows)),
        ChartPreset(
            "Range",
            "A pale bar from one to the other, a tick at the second.",
            [_a, _i],
            (e, p) => _mode(e, ChartWay.dumbbellRange)),
      ],
      newBadge: true),
  ChartKind(
      type: ChartType.waterfall,
      use: "How a start figure becomes an end figure, step by step.",
      questions: [ChartQuestion.part, ChartQuestion.flow],
      reads: _oneNumber,
      columnsWanted: "a column of numbers: a start, then the changes",
      presets: [
        ChartPreset(
            "Bridge",
            "Totals grey, rises and falls coloured, joined by thin lines.",
            [_a, _v],
            (e, p) =>
                _mode(e, ChartWay.waterfallBridge, values: true, grow: true)),
        ChartPreset(
            "Down the page",
            "Steps running down, for long names.",
            [_a],
            (e, p) =>
                _mode(e, ChartWay.waterfallDown, values: true, grow: true)),
      ],
      newBadge: true),
  ChartKind(
      type: ChartType.heatmap,
      fit: _fitHeatmap,
      use: "A value across two dimensions as shades.",
      questions: [
        ChartQuestion.time,
        ChartQuestion.correlation,
        ChartQuestion.distribution
      ],
      reads: _allNumbers,
      columnsWanted: "columns of numbers",
      presets: [
        ChartPreset(
            "Grid with values",
            "A shade per value, each number printed.",
            [_a],
            (e, p) => _mode(e, ChartWay.heatmapGrid, values: true),
            needs: _needsTwoNumbers),
        ChartPreset("Calendar", "Weeks across, days down.", [_a, _i],
            (e, p) => _first(_mode(e, ChartWay.heatmapCalendar)),
            // A day a row: by month it is a grid of empty squares.
            needs: (p) =>
                p.dates.isEmpty ? "a column of dates, a day a row" : null),
        ChartPreset(
            "Stripes",
            "One stripe per row, cool to warm: the poster form.",
            [_i, _v],
            (e, p) => _first(_mode(e, ChartWay.heatmapStripes))),
      ],
      newBadge: true),
  ChartKind(
      type: ChartType.bigNumber,
      fit: _fitBigNumber,
      use: "One headline figure with its context.",
      questions: [ChartQuestion.single],
      reads: _oneNumber,
      columnsWanted: "a column of numbers",
      presets: [
        ChartPreset(
            "Hero number",
            "The latest figure, huge, its name under it.",
            [_v, _i],
            (e, p) => _mode(e, ChartWay.bigNumberHero, grow: true)),
        ChartPreset(
            "With the change",
            "And how it moved since the one before.",
            [_v, _i, _a],
            (e, p) => _mode(e, ChartWay.bigNumberDelta, grow: true)),
        ChartPreset("With a sparkline", "Over a small line of its history.",
            [_a, _v], (e, p) => _mode(e, ChartWay.bigNumberSpark, grow: true)),
        ChartPreset("Four tiles", "The first four, side by side.", [_a, _i],
            (e, p) => _mode(e, ChartWay.bigNumberTiles, grow: true)),
      ],
      newBadge: true),
  ChartKind(
      type: ChartType.beeswarm,
      fit: _fitBeeswarm,
      use: "Every value as a dot, to show how they spread.",
      questions: [ChartQuestion.distribution],
      reads: _allNumbers,
      columnsWanted: "a column of numbers",
      presets: [
        ChartPreset("Beeswarm", "Dots pushed apart so none overlap.", [_a, _v],
            (e, p) => _mode(e, ChartWay.beeswarmSwarm, pop: true)),
        ChartPreset("Strip", "Soft dots along a line.", [_a],
            (e, p) => _mode(e, ChartWay.beeswarmStrip, pop: true)),
        ChartPreset("Barcode", "A thin tick per value.", [_a],
            (e, p) => _mode(e, ChartWay.beeswarmBarcode)),
      ],
      newBadge: true),
  ChartKind(
      type: ChartType.parliament,
      fit: _fitShares,
      use: "Seats by party in a half circle.",
      questions: [ChartQuestion.part],
      reads: _oneNumber,
      columnsWanted: "a column of numbers (seats)",
      presets: [
        ChartPreset(
            "Seats in rows",
            "A dot a seat, the majority marked.",
            [_a, _i, _v],
            (e, p) =>
                _mode(e, ChartWay.parliamentRows, values: true, pop: true)),
        ChartPreset(
            "Wedges",
            "Each party a solid wedge.",
            [_i],
            (e, p) =>
                _mode(e, ChartWay.parliamentWedges, values: true, grow: true)),
      ],
      newBadge: true),
  ChartKind(
      type: ChartType.tileMap,
      fit: _fitTileMap,
      use: "A value per place, every place the same size.",
      questions: [ChartQuestion.spatial],
      reads: _oneNumber,
      columnsWanted: "a column of numbers, named by place",
      presets: [
        ChartPreset(
            "Squares",
            "A shaded square per place, its code inside.",
            [_a, _i, _v],
            (e, p) =>
                _mode(e, ChartWay.tileMapSquares, values: true, pop: true)),
        ChartPreset("Hexagons", "Hexagon tiles.", [_i],
            (e, p) => _mode(e, ChartWay.tileMapHex, values: true, pop: true)),
        ChartPreset("Sized circles", "A circle per place, sized by its value.",
            [_a], (e, p) => _mode(e, ChartWay.tileMapCircles, pop: true)),
        ChartPreset(
            "Drawn map",
            "Countries drawn and shaded by value, framed on those named.",
            [_a, _i, _v],
            (e, p) => _mode(e, ChartWay.tileMapDrawn, values: true)),
      ],
      caveat:
          "Places named by US state codes (TX), European country codes (FR) or UK regions (London) sit on the map; others in a grid.",
      newBadge: true),
  ChartKind(
      type: ChartType.pyramid,
      fit: _fitFirstTwo,
      use: "Two sides mirrored band by band: age, home and away.",
      questions: [ChartQuestion.distribution, ChartQuestion.magnitude],
      reads: _twoNumbers,
      columnsWanted: "two columns of numbers",
      presets: [
        ChartPreset("Pyramid", "Bands with no gaps, a colour each side.",
            [_a, _i], (e, p) => _mode(e, ChartWay.pyramidPyramid, grow: true)),
        ChartPreset(
            "Butterfly",
            "Names down the middle, values at the ends.",
            [_a, _i, _v],
            (e, p) =>
                _mode(e, ChartWay.pyramidButterfly, values: true, grow: true)),
      ],
      newBadge: true),
  // The kinds analysis needs: chart_analysis.dart.
  ChartKind(
      type: ChartType.boxPlot,
      use:
          "How each column's numbers spread: middle, middle half, the odd ones.",
      questions: [ChartQuestion.distribution],
      reads: _allNumbers,
      columnsWanted: "a column of numbers for each group",
      presets: [
        ChartPreset(
            "Box and whiskers",
            "The middle half as a box, its median marked, odd ones as dots.",
            [_a],
            (e, p) => _mode(e, ChartWay.boxPlotBox, values: true, grow: true)),
        ChartPreset("Violin", "The spread's shape, mirrored.", [_a, _i],
            (e, p) => _mode(e, ChartWay.boxPlotViolin, grow: true)),
        ChartPreset("Every value", "Each value a dot over a faint box.",
            [_a, _i], (e, p) => _mode(e, ChartWay.boxPlotDots, pop: true)),
      ],
      newBadge: true),
  ChartKind(
      type: ChartType.bump,
      use: "Who is where, period after period: places, not values.",
      questions: [ChartQuestion.ranking, ChartQuestion.time],
      reads: _bumpReads,
      columnsWanted: "a date column and a column of numbers for each one",
      presets: [
        ChartPreset(
            "Ranked by value",
            "Each period's largest at the top, a line each through its places.",
            [_a, _i],
            (e, p) => _mode(e, ChartWay.bumpValues)),
        ChartPreset(
            "Places as given",
            "The numbers are already places, 1 the top.",
            [_a],
            (e, p) => _mode(e, ChartWay.bumpPlaces)),
        ChartPreset(
            "Drawn on",
            "The lines trace along the periods.",
            [_v],
            (e, p) => _mode(e, ChartWay.bumpValues)
                .copyWith(animation: _arrive(ChartAnimationPreset.drawOn)),
            plays: true),
      ],
      newBadge: true),
  ChartKind(
      type: ChartType.marimekko,
      use: "Each row's parts, each row as wide as its total.",
      questions: [ChartQuestion.part, ChartQuestion.magnitude],
      reads: _allNumbers,
      columnsWanted: "two or more columns of numbers",
      presets: [
        ChartPreset(
            "Shares by size",
            "Widths by total, heights by share, % inside.",
            [_a, _i],
            (e, p) => _mode(e, null, values: true, grow: true),
            needs: _needsTwoNumbers),
        ChartPreset("With a key", "The parts named in a key above.", [_a],
            (e, p) => _mode(e, null, grow: true).copyWith(showLegend: true),
            needs: _needsTwoNumbers),
      ],
      newBadge: true),
];

/// _bumpReads is a bump chart's: the periods down a date column, a column
/// of numbers for each one ranked.
SheetLink? _bumpReads(Picks p) => p.dates.isEmpty || p.numbers.length < 2
    ? null
    : p._link(p.dates.first, p.numbers.take(10).toList());

SheetLink? _twoNumbers(Picks p) => p.numbers.length < 2
    ? null
    : p._link(p._labels, p.numbers.take(2).toList());
SheetLink? _allNumbers(Picks p) =>
    p.numbers.isEmpty ? null : p._link(p._labels, p.numbers.take(8).toList());
String? _needsThree(Picks p) =>
    p.numbers.length < 3 ? "three or more columns of answers" : null;
String? _needsTwoNumbers(Picks p) =>
    p.numbers.length < 2 ? "two or more columns of numbers" : null;

/// _mode is [e] plain, drawn its kind's way [m] (none for its only way).
ChartElement _mode(ChartElement e, ChartWay? m,
        {bool values = false, bool grow = false, bool pop = false}) =>
    _plain(e).copyWith(
        design: ChartDesign(mode: m?.saved ?? ""),
        showValues: values || e.type == ChartType.bigNumber,
        animation: _arrive(grow
            ? ChartAnimationPreset.grow
            : pop
                ? ChartAnimationPreset.popIn
                : ChartAnimationPreset.fadeIn));

/// _first is [e] reading only its first column of numbers.
ChartElement _first(ChartElement e) => _relink(e,
    (l) => l.copyWith(series: l.series.isEmpty ? l.series : [l.series.first]));

ChartElement _divBars(ChartElement e, Picks p) =>
    _mode(e, ChartWay.divergingBars, values: true, grow: true);
ChartElement _divColumns(ChartElement e, Picks p) => _relink(
    _mode(e, ChartWay.divergingColumns, values: true, grow: true),
    (l) => l.copyWith(sortBy: null));
ChartElement _divLikert(ChartElement e, Picks p) => _relink(
    _mode(e, ChartWay.divergingLikert, values: true, grow: true),
    (l) => l.copyWith(series: p.numbers.take(7).toList(), sortBy: null));

String? _needsName(Picks p) =>
    p._names.isEmpty ? "a column of names to split by" : null;

SheetLink? _candles(Picks p) => p.numbers.length < 4
    ? null
    : p._link(p._labels, p.numbers.take(4).toList());
SheetLink? _radarReads(Picks p) => p.numbers.length < 3
    ? null
    : p._link(p._labels, p.numbers.take(6).toList());
SheetLink? _flowReads(Picks p) => !p._flows || p.numbers.isEmpty
    ? null
    : p._link(p._names.first, [p.numbers.first]);
SheetLink? _bulletReads(Picks p) =>
    p.numbers.isEmpty ? null : p._link(p._labels, p.numbers.take(2).toList());

// ---- The presets: the chart's own fields, then what they lack.

ChartElement _plain(ChartElement e) => e.copyWith(
    highlights: const [],
    notes: const [],
    showLegend: false,
    design: const ChartDesign());

ChartElement _cleanColumns(ChartElement e, Picks p) => _plain(e).copyWith(
    showGrid: true,
    showAxes: true,
    showYLabels: true,
    showValues: false,
    barRadius: 0,
    animation: _arrive(ChartAnimationPreset.grow));
ChartElement _labelledColumns(ChartElement e, Picks p) => _plain(e).copyWith(
    showGrid: false,
    showYLabels: false,
    showValues: true,
    barRadius: 4,
    animation: _arrive(ChartAnimationPreset.grow));
ChartElement _oneStory(ChartElement e, Picks p) => _plain(e).copyWith(
    showGrid: false,
    showYLabels: false,
    showValues: false,
    highlights: [_top(1)],
    notes: [
      ChartNote(
          kind: ChartNoteKind.label,
          who: _leader(e),
          colour: const Color(0xFFFFFFFF))
    ],
    animation: _arrive(ChartAnimationPreset.grow));
ChartElement _aboveAverage(ChartElement e, Picks p) => _plain(e).copyWith(
    showGrid: true,
    showValues: false,
    highlights: [
      ChartHighlight(reach: ChartReach.when, value: _average(e), fade: true),
    ],
    notes: const [_averageLine],
    animation: _arrive(ChartAnimationPreset.grow));
ChartElement _posterColumns(ChartElement e, Picks p) => _plain(e).copyWith(
    showGrid: false,
    showYLabels: false,
    showAxes: false,
    showValues: true,
    barRadius: 40,
    barGap: 0.18,
    design: const ChartDesign(track: true, valuesInside: true),
    animation: _arrive(ChartAnimationPreset.popIn));

ChartElement _rankedList(ChartElement e, Picks p) => _plain(e).copyWith(
    showGrid: false,
    showAxes: false,
    showXLabels: false,
    showValues: true,
    barRadius: 2,
    barGap: 0.3,
    design: const ChartDesign(labelsAbove: true),
    animation: _arrive(ChartAnimationPreset.grow));
ChartElement _barsOneLit(ChartElement e, Picks p) =>
    _rankedList(e, p).copyWith(highlights: [_top(1)]);
ChartElement _thickBars(ChartElement e, Picks p) => _plain(e).copyWith(
    showGrid: false,
    showAxes: false,
    showXLabels: false,
    showValues: true,
    barRadius: 40,
    barGap: 0.14,
    design: const ChartDesign(valuesInside: true),
    animation: _arrive(ChartAnimationPreset.grow));
ChartElement _trackBars(ChartElement e, Picks p) => _plain(e).copyWith(
    showGrid: false,
    showAxes: false,
    showXLabels: false,
    showValues: true,
    barRadius: 40,
    barGap: 0.5,
    design: const ChartDesign(track: true),
    animation: _arrive(ChartAnimationPreset.grow));
ChartElement _barsScale(ChartElement e, Picks p) => _plain(e).copyWith(
    showGrid: true,
    showAxes: true,
    showValues: false,
    barRadius: 0,
    animation: _arrive(ChartAnimationPreset.wipe));
ChartElement _topFive(ChartElement e, Picks p) {
  var made =
      _relink(_rankedList(e, p), (l) => l.copyWith(top: 5, others: true));
  // The rest in grey: a rule picking out just that one bar.
  return made.copyWith(highlights: [
    const ChartHighlight(
        reach: ChartReach.one, who: "All others", colour: Color(0xFFB0B0B0)),
  ]);
}

ChartElement _barRace(ChartElement e, Picks p) => _relink(
    _rankedList(e, p),
    (l) => l.copyWith(
        labels: p._names.isNotEmpty ? p._names.first : l.labels,
        through: p.dates.first,
        sortBy: p.numbers.first,
        top: math.min(10, math.max(0, l.top)))).copyWith(play: 1.0);

ChartElement _pairsValues(ChartElement e, Picks p) => _plain(e).copyWith(
    showGrid: true,
    showValues: true,
    showLegend: true,
    animation: _arrive(ChartAnimationPreset.grow));
ChartElement _pairsClean(ChartElement e, Picks p) => _plain(e).copyWith(
    showGrid: false,
    showYLabels: false,
    showAxes: false,
    showValues: true,
    showLegend: true,
    legend: e.legend.copyWith(placement: LegendPlacement.top),
    animation: _arrive(ChartAnimationPreset.grow, inTurn: true));
ChartElement _pairsSplit(ChartElement e, Picks p) =>
    _relink(_plain(e), (l) => l.copyWith(split: p._names.firstOrNull));

ChartElement _stackKeyed(ChartElement e, Picks p) => _plain(e).copyWith(
    showLegend: true,
    showGrid: true,
    animation: _arrive(ChartAnimationPreset.grow));
ChartElement _stackLabelled(ChartElement e, Picks p) => _plain(e).copyWith(
    showLegend: true,
    showValues: true,
    showGrid: false,
    showYLabels: false,
    barGap: 0.2,
    animation: _arrive(ChartAnimationPreset.popIn));
ChartElement _stackLayers(ChartElement e, Picks p) => _plain(e).copyWith(
    showLegend: true,
    animation: _arrive(ChartAnimationPreset.grow, inTurn: true));

ChartElement _editorialLines(ChartElement e, Picks p) => _plain(e).copyWith(
    showGrid: true,
    showPoints: false,
    strokeWidth: 2.2,
    smooth: false,
    animation: _arrive(ChartAnimationPreset.drawOn));
ChartElement _linesLit(ChartElement e, Picks p) =>
    _editorialLines(e, p).copyWith(highlights: [_top(3)]);
ChartElement _heroLine(ChartElement e, Picks p) => _plain(e).copyWith(
    showGrid: false,
    showPoints: true,
    pointSize: 5,
    strokeWidth: 4.5,
    smooth: true,
    animation: _arrive(ChartAnimationPreset.drawOn));
ChartElement _logLines(ChartElement e, Picks p) =>
    _editorialLines(e, p).copyWith(logScale: true);
ChartElement _splitLines(ChartElement e, Picks p) =>
    _smallCharts(_editorialLines(e, p), p);
ChartElement _stepLines(ChartElement e, Picks p) =>
    _editorialLines(e, p).copyWith(design: const ChartDesign(step: true));
ChartElement _drawnLines(ChartElement e, Picks p) => _editorialLines(e, p)
    .copyWith(animation: _arrive(ChartAnimationPreset.drawOn, inTurn: true));

ChartElement _area(ChartElement e, Picks p) => _plain(e).copyWith(
    showGrid: true,
    smooth: false,
    animation: _arrive(ChartAnimationPreset.wipe));
ChartElement _areaSoft(ChartElement e, Picks p) => _plain(e).copyWith(
    showGrid: false,
    smooth: true,
    animation: _arrive(ChartAnimationPreset.wipe));

ChartElement _scatterNamed(ChartElement e, Picks p) => _plain(e).copyWith(
    showGrid: true,
    showValues: true,
    pointSize: 6,
    animation: _arrive(ChartAnimationPreset.popIn));
ChartElement _scatterLit(ChartElement e, Picks p) =>
    _scatterNamed(e, p).copyWith(highlights: [_top(3)], showValues: false);
ChartElement _scatterPop(ChartElement e, Picks p) =>
    _scatterNamed(e, p).copyWith(
        showValues: false, animation: _arrive(ChartAnimationPreset.random));

ChartElement _scatterQuadrants(ChartElement e, Picks p) => _scatterNamed(e, p)
    .copyWith(showGrid: false, design: const ChartDesign(quadrants: true));
ChartElement _scatterTrend(ChartElement e, Picks p) => _scatterNamed(e, p)
    .copyWith(showValues: false, design: const ChartDesign(trend: true));
ChartElement _scatterJoined(ChartElement e, Picks p) =>
    _scatterNamed(e, p).copyWith(
        design: const ChartDesign(connect: true),
        animation: _arrive(ChartAnimationPreset.drawOn));

ChartElement _candleClassic(ChartElement e, Picks p) => _plain(e)
    .copyWith(showGrid: true, animation: _arrive(ChartAnimationPreset.wipe));
ChartElement _candleClean(ChartElement e, Picks p) => _plain(e).copyWith(
    showGrid: false,
    barGap: 0.25,
    animation: _arrive(ChartAnimationPreset.grow));

ChartElement _pieOne(ChartElement e, Picks p) => _plain(e).copyWith(
    highlights: [_top(1)],
    showValues: true,
    animation: _arrive(ChartAnimationPreset.sweep));
ChartElement _pieLabelled(ChartElement e, Picks p) => _plain(e).copyWith(
    showValues: true,
    showLegend: true,
    animation: _arrive(ChartAnimationPreset.grow));
ChartElement _pieSweep(ChartElement e, Picks p) => _plain(e)
    .copyWith(showValues: true, animation: _arrive(ChartAnimationPreset.sweep));

ChartElement _donutTotal(ChartElement e, Picks p) => _plain(e).copyWith(
    innerRadius: 0.62,
    centreLabel: "{total}",
    showLegend: true,
    animation: _arrive(ChartAnimationPreset.sweep));
ChartElement _donutLeader(ChartElement e, Picks p) => _plain(e).copyWith(
    innerRadius: 0.62,
    centreLabel: "{leader by ${_seriesName(e)}}",
    highlights: [_top(1)],
    animation: _arrive(ChartAnimationPreset.sweep));
ChartElement _donutThin(ChartElement e, Picks p) => _plain(e).copyWith(
    innerRadius: 0.82,
    centreLabel: "",
    showLegend: true,
    animation: _arrive(ChartAnimationPreset.sweep));
ChartElement _donutHalf(ChartElement e, Picks p) => _plain(e).copyWith(
    innerRadius: 0.58,
    centreLabel: "{total}",
    showLegend: true,
    design: const ChartDesign(half: true),
    animation: _arrive(ChartAnimationPreset.sweep));
ChartElement _donutGapped(ChartElement e, Picks p) => _plain(e).copyWith(
    innerRadius: 0.62,
    centreLabel: "{total}",
    showLegend: true,
    design: const ChartDesign(gaps: true),
    animation: _arrive(ChartAnimationPreset.grow));
String _seriesName(ChartElement e) =>
    e.data.series.isEmpty ? "" : e.data.series.first.name;

ChartElement _waffle(ChartElement e, Picks p) => _plain(e).copyWith(
    showLegend: true, animation: _arrive(ChartAnimationPreset.fadeIn));
ChartElement _waffleFill(ChartElement e, Picks p) => _plain(e)
    .copyWith(showLegend: true, animation: _arrive(ChartAnimationPreset.popIn));

ChartElement _radial(ChartElement e, Picks p) => _relink(
    _plain(e).copyWith(
        showValues: true, animation: _arrive(ChartAnimationPreset.grow)),
    (l) => l.copyWith(sortBy: p.numbers.first));
ChartElement _radialSweep(ChartElement e, Picks p) =>
    _radial(e, p).copyWith(animation: _arrive(ChartAnimationPreset.sweep));

ChartElement _radar(ChartElement e, Picks p) => _plain(e).copyWith(
    showLegend: true,
    showGrid: true,
    animation: _arrive(ChartAnimationPreset.grow));
ChartElement _radarLit(ChartElement e, Picks p) =>
    _radar(e, p).copyWith(highlights: [_top(1)]);

ChartElement _gauge(ChartElement e, Picks p) => _plain(e)
    .copyWith(showValues: true, animation: _arrive(ChartAnimationPreset.none));
ChartElement _gaugeSweep(ChartElement e, Picks p) => _plain(e)
    .copyWith(showValues: true, animation: _arrive(ChartAnimationPreset.sweep));

ChartElement _pictoPeople(ChartElement e, Picks p) => _plain(e).copyWith(
    pictoShape: PictoShape.person,
    pictoCount: 20,
    showLegend: true,
    animation: _arrive(ChartAnimationPreset.fadeIn));
ChartElement _pictoCoins(ChartElement e, Picks p) => _plain(e).copyWith(
    pictoShape: PictoShape.coin,
    pictoCount: 30,
    showLegend: true,
    animation: _arrive(ChartAnimationPreset.popIn));

ChartElement _sankey(ChartElement e, Picks p) => _plain(e)
    .copyWith(showValues: true, animation: _arrive(ChartAnimationPreset.none));
ChartElement _sankeyGrow(ChartElement e, Picks p) => _plain(e)
    .copyWith(showValues: true, animation: _arrive(ChartAnimationPreset.wipe));

ChartElement _treemap(ChartElement e, Picks p) => _plain(e)
    .copyWith(showValues: true, animation: _arrive(ChartAnimationPreset.popIn));
ChartElement _treemapLit(ChartElement e, Picks p) =>
    _treemap(e, p).copyWith(highlights: [_top(1)]);

ChartElement _timeline(ChartElement e, Picks p) => _plain(e)
    .copyWith(showValues: true, animation: _arrive(ChartAnimationPreset.none));
ChartElement _timelineTurn(ChartElement e, Picks p) => _plain(e)
    .copyWith(showValues: true, animation: _arrive(ChartAnimationPreset.popIn));
ChartElement _timelineGrow(ChartElement e, Picks p) => _plain(e)
    .copyWith(showValues: true, animation: _arrive(ChartAnimationPreset.grow));
ChartElement _timelineDraw(ChartElement e, Picks p) => _plain(e).copyWith(
    showValues: true, animation: _arrive(ChartAnimationPreset.drawOn));

/// _sortedValues is the plain look with its values written, rows sorted by
/// the first number picked: a funnel's stages, a share's parts.
ChartElement _sortedValues(ChartElement e, Picks p) => _relink(
    _plain(e).copyWith(
        showValues: true, animation: _arrive(ChartAnimationPreset.none)),
    (l) => l.copyWith(sortBy: p.numbers.first));
ChartElement _funnelTurn(ChartElement e, Picks p) => _sortedValues(e, p)
    .copyWith(animation: _arrive(ChartAnimationPreset.popIn));

ChartElement _bubbles(ChartElement e, Picks p) => _plain(e)
    .copyWith(showValues: true, animation: _arrive(ChartAnimationPreset.popIn));
ChartElement _bubblesLit(ChartElement e, Picks p) =>
    _bubbles(e, p).copyWith(highlights: [_top(1)]);

ChartElement _bullet(ChartElement e, Picks p) => _plain(e)
    .copyWith(showValues: true, animation: _arrive(ChartAnimationPreset.none));
ChartElement _bulletGrow(ChartElement e, Picks p) => _plain(e)
    .copyWith(showValues: true, animation: _arrive(ChartAnimationPreset.grow));

ChartElement _slope(ChartElement e, Picks p) => _plain(e).copyWith(
    showValues: true, animation: _arrive(ChartAnimationPreset.drawOn));
ChartElement _slopeLit(ChartElement e, Picks p) =>
    _slope(e, p).copyWith(highlights: [_top(3)]);

ChartElement _shareWipe(ChartElement e, Picks p) =>
    _sortedValues(e, p).copyWith(animation: _arrive(ChartAnimationPreset.wipe));

ChartElement _lollipop(ChartElement e, Picks p) => _plain(e)
    .copyWith(showValues: true, animation: _arrive(ChartAnimationPreset.grow));
ChartElement _lollipopLit(ChartElement e, Picks p) =>
    _lollipop(e, p).copyWith(highlights: [_top(1)]);

// ---- Modifiers: chips under the presets rather than more cards.

enum ChartModifier {
  highlight("Highlight", "Pick out the top one; fade the rest"),
  average("Average line", "A dashed line at the average"),
  split("Small charts", "One per thing, on one scale"),
  play("Play through", "Through the date column"),
  log("Log scale", "Each step ten times the last");

  final String label, says;
  const ChartModifier(this.label, this.says);

  /// fits is whether it means something for [type] with [p].
  bool fits(ChartType type, Picks p) => switch (this) {
        highlight => true,
        average => type.hasAxes,
        split => p._names.isNotEmpty && (type.isLinear || type.isBar),
        play => p.dates.isNotEmpty &&
            type != ChartType.line &&
            type != ChartType.area,
        log => type.hasAxes && !type.isBar,
      };

  ChartElement _apply(ChartElement e, Picks p) => switch (this) {
        highlight => e.copyWith(highlights: [...e.highlights, _top(1)]),
        average => e.copyWith(notes: [...e.notes, _averageLine]),
        split => _smallCharts(e, p),
        play => _relink(e, (l) => l.copyWith(through: p.dates.first))
            .copyWith(play: 1),
        log => e.copyWith(logScale: true),
      };
}

/// picksOf sorts ticked [picks] of [range] by what they hold, each kind's
/// columns given. The app reads the kinds from the sheet (picksFrom); a
/// test names them outright, to judge the kinds on columns whose reading
/// is not what it tests.
@visibleForTesting
Picks picksOf(DataSheet sheet, CellRange range, List<int> picks,
    List<int> numbers, List<int> dates, List<int> names) {
  return Picks(sheet, range, numbers: [
    for (var p in picks)
      if (numbers.contains(p)) p
  ], dates: [
    for (var p in picks)
      if (dates.contains(p)) p
  ], names: [
    for (var p in picks)
      if (names.contains(p)) p
  ]);
}

/// picksFrom is [ticked] columns of [range] sorted by what each holds:
/// [kindOf] a column counted from the range's first, read from the sheet
/// (sheetColumnKinds) where it is not given.
Picks picksFrom(DataSheet sheet, CellRange range, List<int> ticked,
    {ColumnKind Function(int column)? kindOf}) {
  var kinds = kindOf == null ? sheetColumnKinds(sheet, range) : null;
  ColumnKind kind(int c) =>
      kindOf?.call(c) ??
      (c >= 0 && c < kinds!.length ? kinds[c] : ColumnKind.empty);
  List<int> of(ColumnKind k) => [
        for (var c in ticked)
          if (kind(c) == k) c
      ];
  return picksOf(sheet, range, ticked, of(ColumnKind.numbers),
      of(ColumnKind.dates), of(ColumnKind.names));
}

/// bestKind is the kind the gallery marks as the best fit for [p]'s ticked
/// columns: ranked bars racing through the dates for dates with names,
/// totals each date for dates alone, ranked bars for one number and a
/// scatter for two; none without a number.
ChartType? bestKind(Picks p) {
  if (p.numbers.isEmpty) return null;
  if (p.dates.isNotEmpty) {
    return p._names.isNotEmpty ? ChartType.horizontalBar : ChartType.bar;
  }
  return p.numbers.length == 1 ? ChartType.horizontalBar : ChartType.scatter;
}

/// KindFit is how well a kind suits the ticked columns: [score] 1 for
/// well, less where it reads badly, and [why] says so in plain words (a
/// gauge of eight clubs or a pie of twenty reads badly).
class KindFit {
  final double score;
  final String? why;
  const KindFit(this.score, [this.why]);
  static const good = KindFit(1);
  bool get poor => score < 0.6;
}

/// Ticked is what a kind's fit is judged on: the ticked columns [p], how
/// many [rows] a chart of the kind would draw, and the first column of
/// numbers' values ([first]) and whether any is [below] zero.
typedef Ticked = ({Picks p, int rows, List<double> first, bool below});

/// kindFit is how well [k] suits [p]'s ticked columns (see KindFit). Only
/// for a kind that can read them.
KindFit kindFit(ChartKind k, Picks p) {
  var rows = p._range.rows - 1;
  // A long sheet (dates and names ticked) is read at its latest date: as
  // many rows as names.
  if (p.dates.isNotEmpty &&
      p._names.isNotEmpty &&
      !k.questions.contains(ChartQuestion.time)) {
    rows = p._shownIn(p._names.first).toSet().length;
  }
  var first =
      p.numbers.isEmpty ? const <double>[] : p._numbersIn(p.numbers.first);
  return k
      ._fit((p: p, rows: rows, first: first, below: first.any((v) => v < 0)));
}

// ---- How well each kind suits the ticked columns: a kind's fit.

KindFit _suitsAny(Ticked t) => KindFit.good;

KindFit _fitShares(Ticked t) => t.below
    ? const KindFit(0.2, "Shares can't be below zero.")
    : t.rows > 6
        ? KindFit(
            0.3,
            "${t.rows} parts: past six they are hard to tell "
            "apart. Bars read better.")
        : KindFit.good;

KindFit _fitPicture(Ticked t) => t.below
    ? const KindFit(0.2, "Shares can't be below zero.")
    : t.rows > 4
        ? KindFit(
            0.4,
            "${t.rows} parts in one picture: best with two to "
            "four.")
        : KindFit.good;

KindFit _fitGauge(Ticked t) => t.rows > 1
    ? KindFit(0.4, "Shows one number: the first of ${t.rows}.")
    : KindFit.good;

KindFit _fitBigNumber(Ticked t) => t.rows > 1 && t.p.dates.isEmpty
    ? KindFit(0.5, "Shows one number, the last of ${t.rows}.")
    : KindFit.good;

KindFit _fitRadar(Ticked t) => t.rows < 3
    ? const KindFit(0.2, "Needs three or more spokes.")
    : t.rows > 10
        ? KindFit(0.4, "${t.rows} spokes are hard to read.")
        : KindFit.good;

KindFit _fitLine(Ticked t) =>
    t.rows < 3 ? KindFit(0.4, "Only ${t.rows} dates to join.") : KindFit.good;

KindFit _fitColumns(Ticked t) => t.rows > 15
    ? KindFit(0.6, "${t.rows} columns: Bars fit long lists better.")
    : KindFit.good;

KindFit _fitBubbles(Ticked t) => t.below
    ? const KindFit(0.2, "Sizes can't be below zero.")
    : t.rows > 25
        ? KindFit(0.5, "${t.rows} circles: hard to compare.")
        : KindFit.good;

KindFit _fitTreemap(Ticked t) => t.below
    ? const KindFit(0.2, "Sizes can't be below zero.")
    : t.rows < 3
        ? const KindFit(0.5, "Few parts for a treemap.")
        : KindFit.good;

KindFit _fitFunnel(Ticked t) {
  var first = t.first, falls = 0;
  for (var i = 1; i < first.length; i++) {
    if (first[i] <= first[i - 1]) falls++;
  }
  return first.length > 1 && falls * 2 < first.length - 1
      ? const KindFit(0.4, "Its numbers don't fall stage by stage.")
      : KindFit.good;
}

KindFit _fitTimeline(Ticked t) {
  var years = t.first.isNotEmpty && t.first.every(isYear);
  return !years && t.p.dates.isEmpty
      ? const KindFit(0.4, "Its numbers aren't years or dates.")
      : KindFit.good;
}

KindFit _fitTileMap(Ticked t) {
  var p = t.p;
  var named = p._names.isNotEmpty ? p._names.first : p._labels;
  var codes = [for (var c in p._shownIn(named)) c.trim().toUpperCase()];
  var countries = codes.where((c) => countryFor(c) != null).length;
  return tileMapOf(codes) == null && countries * 2 < codes.length
      ? const KindFit(0.5,
          "Not places on a map (countries, US states, UK regions): drawn as a grid.")
      : KindFit.good;
}

KindFit _fitFirstTwo(Ticked t) => t.p.numbers.length > 2
    ? KindFit(
        0.8,
        "Uses the first two of ${t.p.numbers.length} "
        "columns.")
    : KindFit.good;

KindFit _fitHeatmap(Ticked t) => t.p.numbers.length < 3
    ? const KindFit(0.5, "Best with three or more columns.")
    : KindFit.good;

KindFit _fitBeeswarm(Ticked t) =>
    t.rows < 8 ? const KindFit(0.5, "Few values to spread.") : KindFit.good;

KindFit _fitScatter(Ticked t) =>
    t.rows < 5 ? const KindFit(0.6, "Few points to relate.") : KindFit.good;

KindFit _fitDiverging(Ticked t) => !t.below
    ? const KindFit(0.5, "Nothing below zero to diverge.")
    : KindFit.good;

/// presetChart is [kind]'s [preset] (and [mods]) made from [p]: a new chart
/// of [like]'s size, reading the ticked columns, its data read. Null when
/// the kind can't read them, or the preset needs what they lack.
ChartElement? presetChart(
    ChartKind kind, ChartPreset preset, Picks p, ChartElement like,
    {Set<ChartModifier> mods = const {}}) {
  var link = kind.reads(p);
  if (link == null || preset.needs?.call(p) != null) return null;
  // A long sheet (a row a club a week) ranked or shared out: each club
  // once, as at the latest date, not a mark for every week's row.
  if (!kind.questions.contains(ChartQuestion.time) &&
      p._names.isNotEmpty &&
      p.dates.isNotEmpty) {
    link = link.copyWith(
        labels: p.dates.contains(link.labels) ? p._names.first : link.labels,
        through: p.dates.first);
  }
  ChartElement read(ChartElement c) =>
      c.withShown(chartDataOf(p.sheet, c.sheet!, const ChartData(),
          type: c.type, highlights: chartLights(c.highlights, p.sheet)));
  var chart = read(ChartElement(
      ElementBase(id: like.id, width: like.width, height: like.height),
      type: kind.type,
      sheet: link,
      title: like.title));
  chart = preset.apply(chart, p);
  for (var m in mods) {
    if (m.fits(chart.type, p)) chart = m._apply(chart, p);
  }
  return read(chart);
}

/// reread is [c] with its data read again from [sheet] -- after a style has
/// recoloured its series, so its faded marks are tints of the new colours.
ChartElement reread(ChartElement c, DataSheet sheet) {
  var link = c.sheet;
  if (link == null) return c;
  return c.withShown(chartDataOf(sheet, link, c.data,
      type: c.type, highlights: chartLights(c.highlights, sheet)));
}

/// _way is [e] drawn another of its kind's ways.
ChartElement _way(ChartElement e, ChartWay m) =>
    e.copyWith(design: e.design.copyWith(mode: m.saved));
