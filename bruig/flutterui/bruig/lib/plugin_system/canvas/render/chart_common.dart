import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'package:bruig/plugin_system/canvas/model/data_styles.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/paint_util.dart';

export 'package:bruig/plugin_system/canvas/model/data_styles.dart'
    show inkOn, darkInk;

// chart_common.dart is what every chart painter, the key and the Charts
// tab share, so they agree: how far an item has arrived, its colour and
// ink, how values and words are written, how numbers too large or too
// many are read, and where each part was drawn.

/// SliceProgress is how far one item of a chart without axes (a slice, a
/// tile, a bubble) has arrived: its size and solidity.
class SliceProgress {
  final double size;
  final double alpha;
  const SliceProgress(this.size, this.alpha);

  bool get gone => size <= 0 || alpha <= 0;

  Color tint(Color colour) =>
      alpha >= 1 ? colour : colour.withValues(alpha: colour.a * alpha);
}

/// sliceProgress is item [index] of [count]'s progress at [reveal], by the
/// chart's animation: grown, faded, or there.
SliceProgress sliceProgress(
    ChartElement e, double reveal, int index, int count) {
  if (!e.animation.on || reveal >= 1) return const SliceProgress(1, 1);
  var p = e.animation.progressAt(reveal, index, count);
  switch (e.animation.preset) {
    case ChartAnimationPreset.fadeIn || ChartAnimationPreset.morph:
      return SliceProgress(1, p.clamp(0.0, 1.0));
    case ChartAnimationPreset.grow:
    case ChartAnimationPreset.popIn:
    case ChartAnimationPreset.random:
    case ChartAnimationPreset.drawOn:
      return SliceProgress(p, 1);
    case ChartAnimationPreset.none:
    case ChartAnimationPreset.wipe:
    case ChartAnimationPreset.sweep:
      return const SliceProgress(1, 1);
  }
}

/// chartShowing is how much of [e] has arrived at [reveal]: all of it for
/// a chart with no animation.
double chartShowing(ChartElement e, double reveal) =>
    e.animation.on ? reveal.clamp(0.0, 1.0) : 1.0;

/// notesArrived is how far a chart's notes have come in at [reveal]: they
/// follow the marks, over the last two fifths of the arrival.
double notesArrived(ChartElement e, double reveal) =>
    e.animation.on ? ((reveal - 0.6) / 0.4).clamp(0.0, 1.0) : 1.0;

/// chartGrown is [r] grown from its centre to [size] of itself: an item
/// arriving (SliceProgress.size).
Rect chartGrown(Rect r, double size) => size >= 1
    ? r
    : Rect.fromCenter(
        center: r.center, width: r.width * size, height: r.height * size);

/// itemColour is what item [i] of [e] is drawn in, its marks, its key
/// swatch and its morph alike: a highlight's or a colour-by's colour first
/// (the reading's own), then [own] where the way colours by meaning (up or
/// down, a shade), then the chart's slice colours. Past those, by its way:
/// those in _firstSeriesWays take the first series' colour; a round chart
/// (but radial bars) and a parliament of several series take series [i]'s;
/// the rest the palette's in turn.
Color itemColour(ChartElement e, int i, [Color? own]) {
  if (e.reading.colourAt(i) case var mark?) return mark;
  if (own != null) return own;
  if (i >= 0 && i < e.sliceColors.length) return e.sliceColors[i];
  var series = e.data.series;
  if (series.isNotEmpty && _firstSeriesWays.contains(e.way)) {
    return series.first.color;
  }
  var bySeries = e.type == ChartType.parliament ||
      (e.type.family == ChartFamily.round && e.type != ChartType.radialBar);
  if (bySeries && series.length > 1 && i < series.length) {
    return series[i].color;
  }
  return chartPalette[i % chartPalette.length];
}

/// _firstSeriesWays are the ways whose items, past the slice colours, are
/// drawn in the first series' colour.
const _firstSeriesWays = {
  ChartWay.funnelBars,
  ChartWay.funnelGhost,
  ChartWay.bubblesRow,
  ChartWay.bubblesClusters,
  ChartWay.timelineDown,
  ChartWay.gaugeBands,
  ChartWay.gaugeDial,
  ChartWay.pictogramRows,
  ChartWay.pictogramBig,
  ChartWay.shareBarMiddle,
  ChartWay.shareBarMajority,
  ChartWay.radialBarRings,
  ChartWay.radialBarBars,
  ChartWay.radialBarRose,
  ChartWay.waffleDots,
  ChartWay.waffleRising,
};

/// inkOver is inkOn for words over a fill that may be see-through: null on
/// one too faint to carry them, which keeps the words' own colour, read
/// against what is behind.
Color? inkOver(Color fill) => fill.a < 0.6 ? null : inkOn(fill);

/// ChartWords is the writing [e]'s painters share: its label and value
/// types for each alignment and size, each made once and then the same
/// TextSpec, so the layout cache finds it at once rather than comparing a
/// fresh copy in full for every label of every frame. Kept by the element
/// (its words, ChartWriting).
class ChartWords {
  final ChartElement _e;
  final _specs = <(bool, TextAlignSpec, double), TextSpec>{};
  ChartWords._(this._e);

  /// label is the labels' type, aligned [align] across and centred down,
  /// at [size] (its own where null).
  TextSpec label([TextAlignSpec align = TextAlignSpec.center, double? size]) =>
      _spec(false, align, size);

  /// figure is label for the values' type.
  TextSpec figure([TextAlignSpec align = TextAlignSpec.center, double? size]) =>
      _spec(true, align, size);

  TextSpec _spec(bool figure, TextAlignSpec align, double? size) {
    var base = figure ? _e.valueSpec : _e.labelSpec;
    var key = (figure, align, size ?? base.fontSize);
    // Sizes fitted to a box come in many values: kept to a handful.
    if (_specs.length >= 64 && !_specs.containsKey(key)) _specs.clear();
    return _specs[key] ??= base.copyWith(
        align: align,
        verticalAlign: VerticalAlignSpec.middle,
        fontSize: key.$3);
  }

  /// write draws [s] in [spec] inside [box]; nothing where either is too
  /// small to read.
  static void write(ui.Canvas canvas, String s, TextSpec spec, Rect box) {
    if (s.isEmpty || box.width <= 1 || box.height <= 1) return;
    paintTextInBox(canvas, s, spec, box);
  }

  /// format writes [v] as series [s] writes its numbers.
  String format(double v, [int s = 0]) => formatSeries(_e, s, v);

  /// quiet is a muted ink for connectors and tracks, from the labels'.
  Color quiet([double alpha = 0.3]) =>
      _e.labelSpec.color.withValues(alpha: alpha);

  /// width is how wide [s] is written in [spec] on one line.
  static double width(String s, TextSpec spec) =>
      s.isEmpty ? 0 : layoutText(s, spec, maxWidth: double.infinity).width;

  /// widest is how wide the widest of [names] is written in [spec].
  double widest(Iterable<String> names, TextSpec spec) {
    var w = 0.0;
    for (var n in names) {
      w = math.max(w, width(n, spec));
    }
    return w;
  }

  /// nameRoom is the room kept beside the marks for [names] as labels,
  /// at most [cap]: none while the labels are off.
  double nameRoom(Iterable<String> names, double cap) {
    if (!_e.showXLabels) return 0;
    var spec = label(TextAlignSpec.right);
    return math.min(cap, widest(names, spec) + spec.fontSize * 0.6);
  }
}

/// ChartWriting gives a chart the writing its painters share.
extension ChartWriting on ChartElement {
  /// words is this chart's ChartWords, kept by it.
  ChartWords get words => keptBy(this, "words", null, () => ChartWords._(this));
}

/// barsTakeColours is whether [e] is bars of one series, which can take a
/// colour per bar from the slice colours.
bool barsTakeColours(ChartElement e) =>
    (e.type == ChartType.bar || e.type == ChartType.horizontalBar) &&
    e.data.series.length == 1;

/// barColour is what the bar for category [i] is drawn in, on a chart whose
/// bars take colours: its own where it has one, and the series' otherwise.
Color barColour(ChartElement e, int i) =>
    i >= 0 && i < e.sliceColors.length && barsTakeColours(e)
        ? e.sliceColors[i]
        : e.data.series.first.color;

/// withSliceColour is [e] with category [i] drawn in [colour] and every
/// other category kept in the colour it is drawn in now (its bar's, where
/// its bars take colours, else its item's): the chart panel's Slices and
/// the colour panel's write alike.
ChartElement withSliceColour(ChartElement e, int i, Color colour) =>
    e.copyWith(sliceColors: [
      for (var j = 0; j < e.data.categories.length; j++)
        j == i
            ? colour
            : e.type.hasAxes && barsTakeColours(e)
                ? barColour(e, j)
                : itemColour(e, j),
    ]);

/// seriesShader is the gradient a series is drawn with across [area], or
/// null where it is one colour; shared by bars, areas and lines so they
/// agree. [alpha] is the arrival's fade, applied to both ends.
ui.Shader? seriesShader(ChartSeries series, Rect area, {double alpha = 1}) =>
    series.paint.shaderFor(area, alpha: alpha);

/// underShader is the colour for a paint with [shader]: opaque, since alpha
/// multiplies the shader and would fade twice. Otherwise [flat].
ui.Color underShader(ui.Color flat, ui.Shader? shader) =>
    shader == null ? flat : const ui.Color(0xFF000000);

/// formatSeries prints a value of series [s], which may write its numbers
/// differently from the chart (ChartSeries.numbers); with [s] no series
/// (-1: a stack's total, of them all) as the chart writes its own.
String formatSeries(ChartElement e, int s, double v) {
  var series = s >= 0 && s < e.data.series.length ? e.data.series[s] : null;
  // Whole numbers stay whole part-way between two dates (ChartReading.whole),
  // and while counting up as it arrives, for a series of whole numbers.
  var whole = s >= 0 && s < e.reading.whole.length
      ? e.reading.whole[s]
      : series != null && _wholeNumbers(series);
  return (series?.numbers ?? e.numbers).format(whole ? v.roundToDouble() : v);
}

/// _wholeNumbers is whether [series] holds only whole numbers, kept by
/// the series: every value written asks.
bool _wholeNumbers(ChartSeries series) => keptBy(
    series,
    "whole",
    null,
    () =>
        series.values.isNotEmpty &&
        series.values.every((x) => x.isNaN || x == x.roundToDouble()));

/// formatAxis prints a value-axis figure, in ChartElement.axisFigures (the
/// chart's number style unless the axis has its own).
String formatAxis(ChartElement e, double v) => e.axisFigures.format(v);

/// chartValue is series [s]'s number at category [i]: NaN (an empty cell,
/// see missingValue) where there is none or no such series. The ways that
/// draw positions read it and leave a gap at NaN.
double chartValue(ChartElement e, int s, int i) =>
    s < e.data.series.length ? e.data.valueAt(s, i) : double.nan;

/// chartSizes is series [s]'s values as sizes, what shares, slices, tiles
/// and icons are drawn from: each value's magnitude, an empty cell 0 (a
/// share of nothing, drawn as nothing there). Numbers so large that a
/// total of them, or one times a page's width, would overflow are scaled
/// down alike by a power of two, so each keeps its share exactly.
List<double> chartSizes(ChartElement e, [int s = 0]) {
  var out = [
    for (var i = 0; i < e.data.categories.length; i++)
      switch (chartValue(e, s, i).abs()) {
        var v when v.isFinite => v,
        _ => 0.0,
      },
  ];
  var down = chartDown(out.fold<double>(0, math.max), out.length);
  return down == 1 ? out : [for (var v in out) v * down];
}

/// chartDown is what sizes up to [most], [count] of them, are multiplied
/// by so their total holds: 1 for any numbers a sheet holds, else a power
/// of two, which keeps every share to the bit.
double chartDown(double most, int count) {
  if (most * count <= _largestSize) return 1;
  return math
      .pow(
          2.0,
          -((math.log(most) + math.log(count) - math.log(_largestSize)) /
                  math.ln2)
              .ceil())
      .toDouble();
}

/// _largestSize is the most a total of sizes may come to: room left for
/// a page's width times it.
const _largestSize = 1e300;

/// chartSpan is [lo]..[hi] made a span a scale can divide by: where the
/// ends meet, [hi] one past [lo], or as little past as still moves a
/// number beyond where a double counts in ones.
(double, double) chartSpan(double lo, double hi) {
  if (hi > lo) return (lo, hi);
  var d = math.max(1.0, lo.abs() * 1e-15);
  var past = math.min(double.maxFinite, lo + d);
  return past > lo ? (lo, past) : (lo - d, lo);
}

/// chartPadded is [lo]..[hi] with [share] of its span, and [plus], added
/// either end, the ends kept to the largest numbers there are.
(double, double) chartPadded(double lo, double hi, double share,
    {double plus = 0}) {
  var pad = (hi / 2 - lo / 2) * (share * 2) + plus;
  return (
    math.max(-double.maxFinite, lo - pad),
    math.min(double.maxFinite, hi + pad)
  );
}

/// chartAlong is where [v] lies from [lo] (0) to [hi] (1). Worked in
/// halves, the same to the bit as (v - lo) / (hi - lo) but for ends either
/// side of the largest numbers, whose difference overflows.
double chartAlong(double v, double lo, double hi) =>
    (v / 2 - lo / 2) / (hi / 2 - lo / 2);

/// chartSteps is [first], then a [step] on, and so on to at most [last]:
/// the ticks of an axis. Counted, not stepped forever: empty where that is
/// more than two hundred, or the step is too small to move a number that
/// large, for the caller to fall back on its ends.
List<double> chartSteps(double first, double last, double step) {
  if (!first.isFinite || !(step > 0) || !step.isFinite) return const [];
  var out = <double>[];
  for (var v = first; v <= last; v += step) {
    if (out.length >= 200) return const [];
    out.add(v);
  }
  return out;
}

/// keptBy is [make]'s answer for [key], kept on [owner] (a chart's data or
/// reading) while [inputs] stay equal: a layout sized by the data is worked
/// out once a reading, not every frame. A new reading is a new owner.
T keptBy<T>(Object owner, String key, Object? inputs, T Function() make) {
  var kept = _keptBy[owner] ??= {};
  if (kept[key] case (var was, var made) when was == inputs) return made as T;
  var made = make();
  keptMadeForTest++;
  kept[key] = (inputs, made);
  return made;
}

/// keptMadeForTest counts the answers keptBy has worked out rather than
/// kept: a test sees a chart drawn again work nothing out again.
@visibleForTesting
int keptMadeForTest = 0;

final _keptBy = Expando<Map<String, (Object?, Object?)>>("chartKept");

/// mostSeats is the most seats a parliament draws: a sheet of votes rather
/// than seats is shared out among this many, as the chart's panel says.
const mostSeats = 2000;

/// waffleCells shares [cells] squares among [values] by their share of the
/// total, the largest remainders taking what rounding down leaves. An
/// empty cell or a number past counting is a share of nothing.
List<int> waffleCells(List<double> values, {int cells = 100}) {
  var sizes = [for (var v in values) v.isFinite ? v.abs() : 0.0];
  var total = sizes.fold<double>(0, (t, v) => t + v);
  if (!total.isFinite) {
    // Each taken as a share of the largest, so the total holds.
    var most = sizes.fold<double>(0, math.max);
    sizes = [for (var v in sizes) v / most];
    total = sizes.fold<double>(0, (t, v) => t + v);
  }
  if (total <= 0) return [for (var _ in values) 0];
  var exact = [for (var v in sizes) v / total * cells];
  var whole = [for (var x in exact) x.floor()];
  var left = cells - whole.fold<int>(0, (t, n) => t + n);
  var order = [for (var i = 0; i < values.length; i++) i]
    ..sort((a, b) => (exact[b] - whole[b]).compareTo(exact[a] - whole[a]));
  for (var i = 0; i < left && i < order.length; i++) {
    whole[order[i]]++;
  }
  return whole;
}

/// ChartPartKind is a part of a drawn chart, for the Data Studio's Charts
/// tab to point at: the writing over it, its plot, the labels along each
/// side, and each mark (a bar, a point, a slice).
enum ChartPartKind {
  title,
  description,
  legend,
  plot,
  xLabels,
  yLabels,
  mark,
  note
}

/// ChartPart is where one part was drawn, in the painter's own coordinates.
/// A mark has its series and category; a slice its outline.
class ChartPart {
  final ChartPartKind kind;
  final Rect rect;
  final int series, index;
  final Path? path;
  const ChartPart(this.kind, this.rect,
      {this.series = -1, this.index = -1, this.path});

  bool contains(Offset p) => path?.contains(p) ?? rect.contains(p);
}

/// _gathering is where notePart puts what is drawn while partsWhile runs a
/// paint; null otherwise, so the canvas pays nothing.
List<ChartPart>? _gathering;

/// gatheringParts is whether a paint is being watched for its parts: what
/// only the parts want (the key's block) is measured only then.
bool get gatheringParts => _gathering != null;

/// partsWhile is the parts [paint] notes, gathered round it alone. What
/// was gathering before goes on after, whether or not [paint] throws, so a
/// failed paint leaves no one collecting every later paint's parts.
List<ChartPart> partsWhile(void Function() paint) {
  var mine = <ChartPart>[];
  _gatherInto(mine, paint);
  return mine;
}

/// withoutParts runs [paint] noting nothing: a split chart's small charts,
/// whose parts are not the big one's.
void withoutParts(void Function() paint) => _gatherInto(null, paint);

void _gatherInto(List<ChartPart>? into, void Function() paint) {
  var was = _gathering;
  _gathering = into;
  try {
    paint();
  } finally {
    _gathering = was;
  }
}

/// notePart notes that a [kind] part was drawn at [rect] (of [series] and
/// category [index], outlined by [path] where it is not a box), for the
/// paint partsWhile is watching; nothing otherwise. Every painter notes its
/// marks: the Charts tab, bound notes, a morph and a camera's aim find
/// them here.
void notePart(ChartPartKind kind, Rect rect,
    {int series = -1, int index = -1, Path? path}) {
  _gathering
      ?.add(ChartPart(kind, rect, series: series, index: index, path: path));
}

/// arcBand is the outline of a stroke [thick] wide along the circle of
/// radius [r] round [centre], from angle [from] for [sweep]: an arc drawn
/// as a mark, for a click to find it on its own ring and not its
/// neighbour's.
Path arcBand(Offset centre, double r, double thick, double from, double sweep) {
  var outer = Rect.fromCircle(center: centre, radius: r + thick / 2);
  var inner =
      Rect.fromCircle(center: centre, radius: math.max(0, r - thick / 2));
  return Path()
    ..arcTo(outer, from, sweep, true)
    ..arcTo(inner, from + sweep, -sweep, false)
    ..close();
}

/// noteParts passes [parts] gathered on their own to any gathering going.
void noteParts(List<ChartPart> parts) => _gathering?.addAll(parts);

/// chartNoteWords is a note's [text] on [e], written bold at [size] in
/// [colour] in the labels' type: the bound notes and the notes on the axes
/// write alike.
ChartText chartNoteWords(
        ChartElement e, double size, String text, Color colour) =>
    ChartText(
        text, e.labelSpec.copyWith(fontSize: size, weight: 700, color: colour));

/// ChartText is words a chart places itself (a note, a line's name, a
/// split chart's panel names), measured before they are drawn. Laid out
/// through layoutText as every label is, so the type's spacing and case
/// apply, and drawn with its outline and shadow (paintTextInBox).
class ChartText {
  final String _text;
  final TextSpec _spec;
  final Size _size;
  const ChartText._(this._text, this._spec, this._size);

  /// ChartText lays [text] out in [spec], wrapped at [maxWidth], to be
  /// drawn from its top left.
  factory ChartText(String text, TextSpec spec,
      {double maxWidth = double.infinity}) {
    var at = spec.copyWith(
        align: TextAlignSpec.left, verticalAlign: VerticalAlignSpec.top);
    return ChartText._(text, at, layoutText(text, at, maxWidth: maxWidth).size);
  }

  double get width => _size.width;
  double get height => _size.height;

  /// paint draws the words with their top left at [at]. A pixel over their
  /// width, so laying them out again at it wraps them no differently.
  void paint(ui.Canvas canvas, Offset at) {
    paintTextInBox(canvas, _text, _spec,
        Rect.fromLTWH(at.dx, at.dy, _size.width + 1, _size.height));
  }
}

/// chartCallout writes [words] at [at] on a short line from [from], aligned
/// away from it: for an item too small to hold its own name.
void chartCallout(ui.Canvas canvas, ChartElement e, Offset from, Offset at,
    String words, TextSpec spec,
    {bool right = true}) {
  canvas.drawLine(
      from,
      at,
      Paint()
        ..strokeWidth = 1
        ..color = e.axisColor.withValues(alpha: 0.8));
  var w = ChartWords.width(words, spec) + 4;
  var h = spec.fontSize * 1.6;
  ChartWords.write(
      canvas,
      words,
      spec.copyWith(
          align: right ? TextAlignSpec.left : TextAlignSpec.right,
          verticalAlign: VerticalAlignSpec.middle),
      right
          ? Rect.fromLTWH(at.dx + 3, at.dy - h / 2, w, h)
          : Rect.fromLTWH(at.dx - 3 - w, at.dy - h / 2, w, h));
}
