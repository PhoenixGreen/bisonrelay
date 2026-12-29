import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/model/chart_words.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/chart_common.dart';
import 'package:bruig/plugin_system/canvas/render/chart_notes.dart';
import 'package:bruig/plugin_system/canvas/render/label_placer.dart';
import 'package:flutter/foundation.dart';
import 'package:bruig/plugin_system/canvas/render/paint_util.dart';
import 'package:flutter/painting.dart';

part 'chart_bars.dart';
part 'chart_lines.dart';

// chart_cartesian.dart draws every chart with an x and a y axis: bars,
// grouped, stacked and horizontal bars, lines, areas, scatter and candles.
// Here are the value range, the room the labels take, the grid, the axes'
// labels and the notes; the bars and candles are drawn in its part
// chart_bars.dart, the lines, areas and scatter in chart_lines.dart. The
// value axis ends on round numbers (_niceRange). The plot is what is left
// once titles, ticks and names take the room they measure, never a guessed
// margin.

/// _ValueRange is the axis and its ticks, worked out together.
class _ValueRange {
  final double min;
  final double max;
  final List<double> ticks;

  /// log is whether the axis is spaced by decades. See [_logRange].
  final bool log;

  const _ValueRange(this.min, this.max, this.ticks, {this.log = false});

  /// fraction is where [v] sits along the axis, 0 at the bottom. On a log
  /// axis zero and below sit at the bottom, not at minus infinity: a bar's
  /// base is asked for as fraction(0) whatever the data.
  double fraction(double v) {
    if (!log) return max == min ? v - min : chartAlong(v, min, max);
    if (v <= 0 || min <= 0 || max <= min) return 0;
    return (math.log(v) - math.log(min)) / (math.log(max) - math.log(min));
  }
}

/// _acrossRangeOf is a scatter's numbers across, where every category is a
/// number: a true x-y plot, its points placed on an axis of their own. Null
/// for any other chart, or where a category is not a number.
_ValueRange? _acrossRangeOf(ChartElement e) {
  if (e.type != ChartType.scatter) return null;
  var xs = _acrossValuesOf(e);
  if (xs == null) return null;
  var lo = xs.reduce(math.min), hi = xs.reduce(math.max);
  if (hi <= lo) return null;
  var step = _stepFor(lo, hi, 6);
  var start = (lo / step).floor() * step, end = (hi / step).ceil() * step;
  var ticks = chartSteps(start, end + step * 1e-6, step);
  return _ValueRange(start, end, [
    for (var t in ticks.isEmpty ? [start, end] : ticks)
      double.parse(t.toStringAsFixed(10)),
  ]);
}

/// _acrossValuesOf is each category as a number; null if any is not, or < 2.
List<double>? _acrossValuesOf(ChartElement e) {
  var cats = e.data.categories;
  if (cats.length < 2) return null;
  var out = <double>[];
  for (var c in cats) {
    var v = double.tryParse(c.replaceAll(",", "").trim());
    if (v == null || !v.isFinite) return null;
    out.add(v);
  }
  return out;
}

/// _plain writes a number across as briefly as it reads: 5, not 5.0.
String _plain(double v) {
  if (v == v.roundToDouble()) return v.round().toString();
  return v.toStringAsFixed(2).replaceFirst(RegExp(r"\.?0+$"), "");
}

/// _stepFor is the roundest step that rules [lo]..[hi] into about [want]
/// lines: every round step near the right size is tried and the closest to
/// the count kept, since rounding to 1, 2, 2.5 or 5 ignores the count.
double _stepFor(double lo, double hi, int want) {
  var span = hi - lo;
  if (span <= 0 || !span.isFinite) return 1;
  var lines = want.clamp(2, 40);
  var mag =
      math.pow(10, (math.log(span / lines) / math.ln10).floor()).toDouble();

  // More multiples than _niceRange's walk: 3, 4 and 6 read well too, and
  // without them there is nothing between 2.5 and 5.
  const nice = [1.0, 1.25, 1.5, 2.0, 2.5, 3.0, 4.0, 5.0, 6.0, 8.0, 10.0];
  double? best;
  var bestScore = double.infinity;
  for (var scale in [mag / 10, mag, mag * 10]) {
    for (var m in nice) {
      var step = m * scale;
      if (step <= 0 || !step.isFinite) continue;
      var min = (lo / step).floor() * step;
      var max = (hi / step).ceil() * step;
      var count = ((max - min) / step).round() + 1;
      if (count < 2 || count > 200) continue;
      // A big step can hit a small count by running the axis far past the
      // data, so the wasted room is weighted to beat nearness to the count.
      var waste = (max - min) / span - 1;
      var score = (count - lines).abs() + math.max(0.0, waste) * 6;
      // A tie goes to the finer step: one line too many beats one too few.
      if (score < bestScore ||
          (score == bestScore && step < (best ?? double.infinity))) {
        best = step;
        bestScore = score;
      }
    }
  }
  return best ?? span / lines;
}

/// _logRange picks an axis by decades: 1, 10, 100, 1000, the ends pushed out
/// to whole powers of ten. Two decades or fewer are also ruled at 2 and 5.
_ValueRange _logRange(double lo, double hi, {int want = 0}) {
  if (!lo.isFinite || !hi.isFinite || lo <= 0 || hi <= 0) {
    return _niceRange(lo, hi);
  }
  var low = math.pow(10, (math.log(lo) / math.ln10).floor()).toDouble();
  var high = math.pow(10, (math.log(hi) / math.ln10).ceil()).toDouble();
  if (high <= low) high = low * 10;

  var decades = (math.log(high / low) / math.ln10).round();
  var ticks = <double>[];
  // Every decade up to six, then every second, then every fifth. Asked for
  // [want] divisions, every so many decades is the nearest a log axis gets.
  var every = want > 0
      ? math.max(1, (decades / math.max(1, want)).round())
      : (decades <= 6 ? 1 : (decades <= 12 ? 2 : 5));
  for (var i = 0; i <= decades; i++) {
    if (i % every != 0 && i != decades) continue;
    var at = low * math.pow(10, i);
    if (decades <= 2) {
      // Without these a single decade has a line at each end and none between.
      for (var m in const [1, 2, 5]) {
        var v = at * m;
        if (v <= high) ticks.add(v.toDouble());
      }
    } else {
      ticks.add(at.toDouble());
    }
  }
  if (!ticks.contains(high)) ticks.add(high);
  return _ValueRange(low, high, ticks, log: true);
}

/// axisTicksForTest is the numbers a chart's value-axis gridlines are drawn
/// at. A test seam, like legendEntriesForTest.
@visibleForTesting
List<double> axisTicksForTest(double lo, double hi,
        {int want = 0, bool log = false}) =>
    (log ? _logRange(lo, hi, want: want) : _niceRange(lo, hi, want: want))
        .ticks;

/// _niceRange picks an axis that ends on round numbers: the rough step
/// rounded up to 1, 2, 2.5 or 5 times a power of ten, the ends pushed out to
/// multiples of it. [fromZero] is for types read as lengths (bars); candles
/// are read as positions and must not be dragged down to zero.
_ValueRange _niceRange(double lo, double hi,
    {int target = 5, int want = 0, bool fromZero = true}) {
  if (!lo.isFinite || !hi.isFinite || lo == hi) {
    var base = lo.isFinite ? lo : 0.0;
    lo = fromZero ? math.min(0, base) : base * 0.9;
    hi = base == 0 ? 1 : base * 1.2;
  }
  // Ends either side of the largest numbers, too far apart to step
  // between: the axis is its ends.
  if (!(hi - lo).isFinite) return _ValueRange(lo, hi, [lo, hi]);
  if (fromZero) {
    if (lo > 0) lo = 0; // Bars must start from zero or they lie about ratios.
    if (hi < 0) hi = 0;
  } else if (hi > lo) {
    // A tenth of the range as air beyond the highest and lowest wicks.
    var air = (hi - lo) * 0.1;
    lo -= air;
    hi += air;
  }

  var rough = (hi - lo) / target;
  var mag = math.pow(10, (math.log(rough) / math.ln10).floor()).toDouble();
  var norm = rough / mag;
  var step = (norm <= 1
          ? 1
          : norm <= 2
              ? 2
              : norm <= 2.5
                  ? 2.5
                  : norm <= 5
                      ? 5
                      : 10) *
      mag;

  // The walk is too coarse to hit a requested count (over 0..100, five to
  // nine lines all come out as six), so a request searches. See _stepFor.
  if (want > 0) step = _stepFor(lo, hi, want);

  var min = (lo / step).floor() * step;
  var max = (hi / step).ceil() * step;
  // Counted, not stepped: a step too small to change a large value never ends.
  var count = (max - min) / step;
  if (!count.isFinite || count > 1000) return _ValueRange(lo, hi, [lo, hi]);
  var ticks = <double>[];
  for (var i = 0; i <= count.round(); i++) {
    var v = min + i * step;
    ticks.add(v.abs() < step * 1e-9 ? 0 : v);
  }
  return _ValueRange(min, max, ticks);
}

/// _ticksWithin is the lines of an axis set to run [lo] to [hi]: at a
/// round step, about [want] of them (five when unset), none outside it.
List<double> _ticksWithin(double lo, double hi, int want) {
  if (!(hi > lo) || !lo.isFinite || !hi.isFinite) return [lo];
  var step = _stepFor(lo, hi, want > 0 ? want : 5);
  var first = (lo / step - 1e-9).ceil();
  var last = (hi / step + 1e-9).floor();
  if (last - first > 200) return [lo, hi];
  return [
    for (var i = first; i <= last; i++)
      (i * step).abs() < step * 1e-9 ? 0.0 : i * step,
  ];
}

/// ticksWithinForTest exposes [_ticksWithin] to the tests.
@visibleForTesting
List<double> ticksWithinForTest(double lo, double hi, int want) =>
    _ticksWithin(lo, hi, want);

/// paintCartesian draws a chart on axes in [area]: its value range, the
/// gutters its labels measure, the grid, then its bars, candles and lines
/// and the notes over them. [seriesReveal] is each series' own arrival.
void paintCartesian(ui.Canvas canvas, Rect area, ChartElement e, double reveal,
    [List<double>? seriesReveal]) {
  var horizontal = e.type == ChartType.horizontalBar;
  var range = _valueRangeOf(e);
  var room = _AxesRoom(area, e, range, horizontal);
  var plot = room.plot;
  if (plot.width <= 4 || plot.height <= 4) return;
  notePart(ChartPartKind.plot, plot);
  notePart(ChartPartKind.xLabels,
      Rect.fromLTRB(plot.left, plot.bottom, plot.right, area.bottom));
  notePart(ChartPartKind.yLabels,
      Rect.fromLTRB(area.left, plot.top, plot.left, plot.bottom));

  _grid(canvas, plot, range, e, horizontal);
  _playingDate(canvas, plot, e);
  if (e.showAxisLabels) {
    _axisLabels(canvas, area, plot, range,
        room.namesAbove ? e.copyWith(showYLabels: false) : e, horizontal, room);
  }
  // Bands go behind the marks; lines and words over them (_notes).
  _notes(canvas, plot, range, e, horizontal, behind: true);

  // Bars, then candles, then lines, so lines are never hidden under them.
  var (bars, lines) = _seriesByLook(e);
  if (bars.isNotEmpty) {
    _bars(canvas, plot, range, e, horizontal, bars, reveal, seriesReveal);
  }
  if (e.type.isCandles) _candles(canvas, plot, range, e, reveal);
  if (lines.isNotEmpty) {
    _lines(canvas, plot, range, e, lines, reveal, seriesReveal);
  }
  _lineNames(canvas, plot, range, e);
  // Notes bound to the data draw on once the data has arrived.
  _notes(canvas, plot, range, e, horizontal,
      behind: false, arrived: notesArrived(e, reveal));
}

/// _valueRangeOf is [e]'s value axis. It covers every visible series, or
/// their running totals when stacked. Seeded with zero only for types read
/// as lengths; candles and log axes take their bottom from the data. A set
/// minimum or maximum wins, with the ticks inside it.
_ValueRange _valueRangeOf(ChartElement e) {
  var data = e.data;
  var fromZero = e.type.startsAtZero && !e.logs;
  var lo = fromZero ? 0.0 : double.infinity;
  var hi = fromZero ? 0.0 : double.negativeInfinity;
  if (e.type.isStacked) {
    for (var i = 0; i < data.categories.length; i++) {
      var pos = 0.0, neg = 0.0;
      for (var s = 0; s < data.series.length; s++) {
        if (data.series[s].hidden) continue;
        var v = data.valueAt(s, i);
        if (v.isNaN) continue; // A gap adds nothing.
        v >= 0 ? pos += v : neg += v;
      }
      hi = math.max(hi, pos);
      lo = math.min(lo, neg);
    }
  } else {
    for (var s in data.series) {
      // A hidden series does not size the axis, so hiding a large one helps.
      if (s.hidden) continue;
      for (var v in s.values) {
        // A zero would make _logRange fall back to linear. Zeros are still
        // drawn, on the floor (see _ValueRange.fraction).
        if (e.logs && v <= 0) continue;
        if (v.isNaN) continue; // An empty cell.
        lo = math.min(lo, v);
        hi = math.max(hi, v);
      }
    }
  }
  if (!e.yMin.isNaN) lo = e.yMin;
  if (!e.yMax.isNaN) hi = e.yMax;
  var range = e.logs
      ? _logRange(lo, hi, want: e.axisSteps)
      : _niceRange(lo, hi, fromZero: fromZero, want: e.axisSteps);
  if (e.yMin.isNaN && e.yMax.isNaN) return range;
  var min = e.yMin.isNaN ? range.min : e.yMin;
  var max = e.yMax.isNaN ? range.max : e.yMax;
  // The lines and numbers within the range set, not the one worked out: an
  // area chart's own starts from zero, so set to 50..70 it would keep lines
  // at 0, 40 and 80, the 80 drawn over the chart above.
  return _ValueRange(
      min,
      max,
      range.log
          ? [
              for (var t in range.ticks)
                if (t >= min - 1e-9 && t <= max + 1e-9) t
            ]
          : _ticksWithin(min, max, e.axisSteps),
      log: range.log);
}

/// _AxesRoom is the room a chart on axes gives its labels, and the plot
/// left inside them. On horizontal bars the categories run up the side and
/// the values along the bottom. Label switches belong to the axis, so "X
/// labels" means whatever is written along the bottom either way.
class _AxesRoom {
  late final Rect plot;

  /// namesAbove is names over sideways bars, which take no gutter: each
  /// sits above its bar (ChartDesign.labelsAbove), written by _bars.
  final bool namesAbove;
  double valueGutter = 0, axisTitleGutter = 0;

  _AxesRoom(Rect area, ChartElement e, _ValueRange range, bool horizontal)
      : namesAbove = horizontal && e.design.labelsAbove {
    var data = e.data;
    var sideSpec = e.yLabels, bottomSpec = e.xLabels;
    var sideOn = e.showYLabels && !namesAbove, bottomOn = e.showXLabels;

    // The value labels' gutter is as wide as the widest of them.
    var valueSide = horizontal ? bottomOn : sideOn;
    var valueSpec = horizontal ? bottomSpec : sideSpec;
    if (valueSide && !horizontal) {
      for (var t in range.ticks) {
        var p =
            layoutText(formatAxis(e, t), valueSpec, maxWidth: area.width / 3);
        valueGutter = math.max(valueGutter, p.width);
      }
      valueGutter =
          math.max(0, valueGutter + valueSpec.fontSize * 0.5 + e.yLabelGap);
    }

    // No labels, no gutter: room kept for switched-off labels pushes the
    // chart off centre. The label gaps widen or narrow each gutter, never
    // below 0.
    var categoryGutter =
        bottomOn ? math.max(0.0, bottomSpec.fontSize * 1.6 + e.xLabelGap) : 0.0;
    // An axis title sits 1.5 times its height from the plot, plus axisGap.
    axisTitleGutter = e.axisText.fontSize * 1.5 + math.max(0, e.axisGap);

    var left = area.left +
        (horizontal
            ? (sideOn
                ? math.max(
                    0.0,
                    _widestCategory(data.categories, sideSpec, area) +
                        e.yLabelGap)
                : 0.0)
            : valueGutter) +
        (e.showsYTitle ? axisTitleGutter : 0);
    // Room follows the title's switch, not whether a title has been typed.
    var bottom =
        area.bottom - categoryGutter - (e.showsXTitle ? axisTitleGutter : 0);

    // Air over the top label and past the last, so the edge does not cut
    // them, only while that axis has labels: otherwise the chart fills its
    // box.
    var topAir = sideOn ? sideSpec.fontSize : 0.0;
    var rightAir = bottomOn ? bottomSpec.fontSize : 0.0;
    // Room on the right for the names written at the ends of lines.
    var nameRoom = 0.0;
    for (var i in e.reading.named) {
      if (i < 0 || i >= data.series.length) continue;
      nameRoom = math.max(nameRoom,
          ChartWords.width(data.series[i].name, _lineNameSpec(e)) + 12);
    }
    nameRoom = math.min(nameRoom, area.width * 0.3);
    plot = Rect.fromLTRB(left, area.top + topAir * 0.6,
        area.right - rightAir * 0.5 - nameRoom, bottom);
  }
}

/// _playingDate is the date a chart playing through dates shows, large and
/// faint behind it.
void _playingDate(ui.Canvas canvas, Rect plot, ChartElement e) {
  if (e.reading.at.isEmpty) return;
  var tp = ChartText(
      e.reading.at,
      e.titleSpec.copyWith(
          fontSize: math.min(plot.height * 0.16, 80),
          weight: 800,
          color: e.titleSpec.color.withValues(alpha: 0.16)),
      maxWidth: plot.width);
  tp.paint(
      canvas, Offset(plot.right - tp.width - 8, plot.bottom - tp.height - 4));
}

/// _seriesByLook is [e]'s shown series split by how each is drawn, bars and
/// lines, so bars can have a line over them. A series with no type of its
/// own is drawn as the chart's type; a hidden one keeps its key entry, so
/// it can be shown again.
(List<int>, List<int>) _seriesByLook(ChartElement e) {
  var bars = <int>[];
  var lines = <int>[];
  var plainBarTaken = false;
  for (var (i, series) in e.data.series.indexed) {
    if (series.hidden) continue;
    var kind = series.typeIn(e.type);
    if (kind.isBar) {
      // "Bars" draws one bar per category (the first untyped series), which
      // separates it from "Grouped bars". A typed series is always drawn.
      if (e.type == ChartType.bar && series.type == null) {
        if (plainBarTaken) continue;
        plainBarTaken = true;
      }
      bars.add(i);
    } else if (kind.isLinear) {
      lines.add(i);
    }
  }
  return (bars, lines);
}

/// _lineNames writes the named lines' names (ChartReading.named) past each
/// end, in its colour, nudged apart where two end close together.
void _lineNames(
    ui.Canvas canvas, Rect plot, _ValueRange range, ChartElement e) {
  var data = e.data;
  var n = data.categories.length;
  if (e.reading.named.isEmpty || n == 0) return;
  var placed = <(double, ChartText)>[];
  for (var s in e.reading.named) {
    if (s < 0 || s >= data.series.length) continue;
    var series = data.series[s];
    if (series.hidden || !series.typeIn(e.type).isLinear) continue;
    var at = -1;
    for (var i = series.values.length - 1; i >= 0; i--) {
      if (!series.values[i].isNaN) {
        at = i;
        break;
      }
    }
    if (at < 0) continue;
    var y = plot.bottom -
        plot.height * range.fraction(series.values[at]).clamp(0.0, 1.0);
    var tp =
        ChartText(series.name, _lineNameSpec(e).copyWith(color: series.color));
    placed.add((y - tp.height / 2, tp));
  }
  placed.sort((a, b) => a.$1.compareTo(b.$1));
  var last = double.negativeInfinity;
  for (var (y, tp) in placed) {
    var top = math.max(y, last);
    tp.paint(canvas, Offset(plot.right + 6, top));
    last = top + tp.height;
  }
}

/// _lineNameSpec is the type a line's name is written in at its end.
TextSpec _lineNameSpec(ChartElement e) =>
    e.labelSpec.copyWith(fontSize: e.labelSpec.fontSize * 0.9, weight: 700);

/// _notes draws a chart's notes (ChartNote): with [behind], its bands as a
/// wash; otherwise its lines across the plot and its words over a mark.
void _notes(ui.Canvas canvas, Rect plot, _ValueRange range, ChartElement e,
    bool horizontal,
    {required bool behind, double arrived = 1}) {
  if (e.data.categories.isEmpty || e.notes.isEmpty) return;
  var on = _AxesNotes(canvas, plot, range, e, horizontal, behind: behind);
  for (var (k, note) in e.notes.indexed) {
    if (note.off) continue;
    switch (note.kind) {
      case ChartNoteKind.band:
        if (behind) on.band(note, k);
      case ChartNoteKind.line:
        if (!behind) on.line(note, k);
      case ChartNoteKind.label:
        if (!behind) on.label(note, k);
      case ChartNoteKind.callout || ChartNoteKind.arrow:
        if (!behind && arrived > 0) on.callout(note, k, arrived);
      case ChartNoteKind.bracket:
        if (!behind && arrived > 0) on.bracket(note, k, arrived);
    }
  }
}

/// _AxesNotes is where a chart on axes draws its notes: the plot, each
/// category's slot, and where each named mark is, found by name so a note
/// follows it through a re-sort. Each kind of note is drawn by its method.
class _AxesNotes {
  final ui.Canvas canvas;
  final Rect plot;
  final _ValueRange range;
  final ChartElement e;
  final bool horizontal;
  final double slot, size;

  /// first is each name's first place, found once rather than searched for
  /// per name.
  final Map<String, int> first = {};

  /// placer keeps notes bound to the data apart and off the marks (the
  /// shared rule): each bar, or each point.
  late final LabelPlacer placer;

  _AxesNotes(this.canvas, this.plot, this.range, this.e, this.horizontal,
      {required bool behind})
      : slot =
            (horizontal ? plot.height : plot.width) / e.data.categories.length,
        size = math.max(9.0, e.labelSpec.fontSize * 0.85) {
    for (var (i, c) in e.data.categories.indexed) {
      first.putIfAbsent(c, () => i);
    }
    var bars = e.type.isBar;
    placer = LabelPlacer(plot.inflate(size * 2), keepClear: [
      if (!behind)
        for (var c in e.data.categories)
          if (anchorOf(c) case var at?)
            bars
                ? (horizontal
                    ? Rect.fromLTRB(plot.left, at.dy - slot * 0.32, at.dx,
                        at.dy + slot * 0.32)
                    : Rect.fromLTRB(at.dx - slot * 0.32, at.dy,
                        at.dx + slot * 0.32, plot.bottom))
                : Rect.fromCircle(center: at, radius: 5),
    ]);
  }

  ChartText words(String text, Color colour) =>
      chartNoteWords(e, size, text, colour);

  String number(double v) =>
      v == v.roundToDouble() ? "${v.round()}" : v.toStringAsFixed(1);

  /// anchorOf is where the mark named [who] is, wherever a re-sort has it;
  /// null where it has no reading.
  Offset? anchorOf(String who) {
    var data = e.data;
    var i = first[who] ?? -1;
    if (i < 0 || data.series.isEmpty || !data.hasValueAt(0, i)) return null;
    var f = range.fraction(data.valueAt(0, i)).clamp(0.0, 1.0);
    var mid = slot * (e.reading.slotAt(i) + 0.5);
    return horizontal
        ? Offset(plot.left + plot.width * f, plot.top + mid)
        : Offset(plot.left + mid, plot.bottom - plot.height * f);
  }

  /// band is a wash over the categories from note.from to note.to, its
  /// words at its top.
  void band(ChartNote note, int k) {
    var n = e.data.categories.length;
    var a = note.from.clamp(1, n) - 1;
    var b = math.max(a + 1, note.to.clamp(1, n));
    var r = horizontal
        ? Rect.fromLTRB(
            plot.left, plot.top + slot * a, plot.right, plot.top + slot * b)
        : Rect.fromLTRB(
            plot.left + slot * a, plot.top, plot.left + slot * b, plot.bottom);
    canvas.drawRect(r, Paint()..color = note.colour.withValues(alpha: 0.18));
    if (note.text.isNotEmpty) {
      var tp = words(liveWords(e.shown, note.text), note.colour);
      tp.paint(
          canvas,
          horizontal
              ? Offset(r.right - tp.width - 4, r.top + 2)
              : Offset(r.center.dx - tp.width / 2, r.top + 3));
    }
    notePart(ChartPartKind.note, r, index: k);
  }

  /// line is a dashed line across the plot at note.value (the first
  /// series' average where it has none), its words and value at its end.
  void line(ChartNote note, int k) {
    var data = e.data;
    var v = note.value;
    if (v.isNaN) {
      var values = [
        if (data.series.isNotEmpty)
          for (var x in data.series.first.values)
            if (!x.isNaN) x
      ];
      if (values.isEmpty) return;
      v = values.fold(0.0, (a, b) => a + b) / values.length;
    }
    var f = range.fraction(v).clamp(0.0, 1.0);
    var paint = Paint()
      ..color = note.colour
      ..strokeWidth = 2;
    Rect hit;
    if (horizontal) {
      var x = plot.left + plot.width * f;
      for (var y = plot.top; y < plot.bottom; y += 10) {
        canvas.drawLine(
            Offset(x, y), Offset(x, math.min(plot.bottom, y + 6)), paint);
      }
      hit = Rect.fromLTRB(x - 5, plot.top, x + 5, plot.bottom);
    } else {
      var y = plot.bottom - plot.height * f;
      for (var x = plot.left; x < plot.right; x += 10) {
        canvas.drawLine(
            Offset(x, y), Offset(math.min(plot.right, x + 6), y), paint);
      }
      hit = Rect.fromLTRB(plot.left, y - 5, plot.right, y + 5);
    }
    var said = note.text.isEmpty
        ? number(v)
        : "${liveWords(e.shown, note.text)} ${number(v)}";
    var tp = words(said, note.colour);
    tp.paint(
        canvas,
        horizontal
            ? Offset(hit.center.dx + 4, plot.top)
            : Offset(plot.right - tp.width - 2, hit.center.dy - tp.height - 3));
    notePart(ChartPartKind.note, hit, index: k);
  }

  /// label is a pill over its mark, wherever a re-sort has it.
  void label(ChartNote note, int k) {
    var to = anchorOf(note.who);
    if (to == null) return;
    var tp = words(note.text.isEmpty ? note.who : liveWords(e.shown, note.text),
        chartDarkInk);
    var at = horizontal
        ? Offset(to.dx + 8, to.dy - tp.height / 2)
        : Offset(to.dx - tp.width / 2, to.dy - tp.height - 12);
    var pill =
        Rect.fromLTWH(at.dx - 6, at.dy - 3, tp.width + 12, tp.height + 6);
    canvas.drawRRect(RRect.fromRectAndRadius(pill, const Radius.circular(5)),
        Paint()..color = note.colour);
    tp.paint(canvas, at);
    notePart(ChartPartKind.note, pill, index: k);
  }

  /// callout is words in a pill on a line (or an arrow) to their mark, in
  /// the first clear place round it; the line first, then the words, drawn
  /// on as the chart arrives.
  void callout(ChartNote note, int k, double arrived) {
    var to = anchorOf(note.who);
    if (to == null) return;
    var tp = words(note.text.isEmpty ? note.who : liveWords(e.shown, note.text),
        inkOver(note.colour) ?? chartDarkInk);
    var box = Size(tp.width + 14, tp.height + 8);
    var arrow = note.kind == ChartNoteKind.arrow;
    // A callout close by; an arrow's words further off, room for the arrow.
    var reach = arrow ? size * 4 : size * 1.6;
    // Past a sideways bar's end first; over an upright one's top.
    var places = LabelPlacer.around(to, box, reach);
    if (horizontal) {
      places = [places[1], ...places.where((r) => r != places[1])];
    }
    var at = placer.place(places) ??
        Rect.fromCenter(
            center: to.translate(0, -reach - box.height / 2),
            width: box.width,
            height: box.height);
    var line = (arrived / 0.6).clamp(0.0, 1.0);
    var shown = ((arrived - 0.4) / 0.6).clamp(0.0, 1.0);
    paintNoteLine(canvas, at, to, note.colour,
        arrow: arrow, line: line, size: size, short: 4);
    paintNotePill(canvas, tp, at, note.colour, shown);
    notePart(ChartPartKind.note, at, index: k);
  }

  /// bracket spans two marks' values beside the later of them, with the
  /// gap between them written; grown from its middle as the chart arrives.
  void bracket(ChartNote note, int k, double arrived) {
    var data = e.data;
    var a = anchorOf(note.who), b = anchorOf(note.whom);
    if (a == null || b == null) return;
    var ia = data.categories.indexOf(note.who);
    var ib = data.categories.indexOf(note.whom);
    var gap = data.valueAt(0, ib) - data.valueAt(0, ia);
    var said = note.text.isEmpty
        ? "${gap > 0 ? "+" : ""}${number(gap)}"
        : liveWords(e.shown, note.text);
    var stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = note.colour;
    var grow = (arrived / 0.7).clamp(0.0, 1.0);
    Rect hit;
    if (horizontal) {
      var y = math.max(a.dy, b.dy) + slot * 0.42;
      var x0 = math.min(a.dx, b.dx), x1 = math.max(a.dx, b.dx);
      var mid = (x0 + x1) / 2, half = (x1 - x0) / 2 * grow;
      var path = Path()
        ..moveTo(mid - half, y - 5)
        ..lineTo(mid - half, y)
        ..lineTo(mid + half, y)
        ..lineTo(mid + half, y - 5);
      canvas.drawPath(path, stroke);
      hit = Rect.fromLTRB(x0, y - 6, x1, y + size * 1.4);
      if (grow >= 1) {
        var tp = words(said, note.colour);
        tp.paint(canvas, Offset(mid - tp.width / 2, y + 2));
      }
    } else {
      var x = math.max(a.dx, b.dx) + slot * 0.42;
      var y0 = math.min(a.dy, b.dy), y1 = math.max(a.dy, b.dy);
      var mid = (y0 + y1) / 2, half = (y1 - y0) / 2 * grow;
      var path = Path()
        ..moveTo(x - 5, mid - half)
        ..lineTo(x, mid - half)
        ..lineTo(x, mid + half)
        ..lineTo(x - 5, mid + half);
      canvas.drawPath(path, stroke);
      var tp = words(said, note.colour);
      hit = Rect.fromLTWH(x - 6, y0, tp.width + 12, y1 - y0);
      if (grow >= 1) {
        tp.paint(canvas, Offset(x + 4, mid - tp.height / 2));
      }
    }
    notePart(ChartPartKind.note, hit, index: k);
  }
}

/// _rowNames is how names beside bars [slot] tall are written: smaller
/// where a row is short for them, then every second or third row's.
AxisNames _rowNames(TextSpec spec, double slot) {
  var need = spec.fontSize * 1.25;
  if (need <= slot) return const AxisNames(1, 1);
  var scale = slot / need;
  if (scale >= 0.75) return AxisNames(scale, 1);
  return AxisNames(0.75, math.max(2, (need * 0.75 / slot).ceil()));
}

double _widestCategory(List<String> categories, TextSpec spec, Rect area) {
  var w = 0.0;
  for (var c in categories) {
    w = math.max(w, layoutText(c, spec, maxWidth: area.width / 3).width);
  }
  return w + spec.fontSize * 0.5;
}

/// _grid is the ruled matrix behind the plot, plus the two axis lines.
void _grid(ui.Canvas canvas, Rect plot, _ValueRange range, ChartElement e,
    bool horizontal) {
  if (e.showGrid) {
    var paint = Paint()
      ..color = e.gridColor
      ..strokeWidth = 1;
    for (var t in range.ticks) {
      var f = range.fraction(t);
      if (horizontal) {
        var x = plot.left + plot.width * f;
        canvas.drawLine(Offset(x, plot.top), Offset(x, plot.bottom), paint);
      } else {
        var y = plot.bottom - plot.height * f;
        canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), paint);
      }
    }
    // A scatter by numbers has lines across too.
    if (_acrossRangeOf(e) case var across? when !horizontal) {
      for (var t in across.ticks) {
        var x = plot.left + plot.width * across.fraction(t);
        canvas.drawLine(Offset(x, plot.top), Offset(x, plot.bottom), paint);
      }
    }
  }
  if (e.showAxes) {
    var paint = Paint()
      ..color = e.axisColor
      ..strokeWidth = math.max(1, e.strokeWidth * 0.4);
    canvas.drawLine(plot.bottomLeft, plot.bottomRight, paint);
    canvas.drawLine(plot.topLeft, plot.bottomLeft, paint);
  }
}

/// _axisLabels writes the tick values, category names and axis titles.
/// Ticks go on the value axis and names on the other, each in its axis'
/// type.
void _axisLabels(ui.Canvas canvas, Rect area, Rect plot, _ValueRange range,
    ChartElement e, bool horizontal, _AxesRoom room) {
  if (horizontal ? e.showXLabels : e.showYLabels) {
    _tickLabels(canvas, plot, range, e, horizontal, room.valueGutter);
  }
  if (horizontal ? e.showYLabels : e.showXLabels) {
    // A scatter by numbers: its across axis's own marks, not a name a slot.
    var across = horizontal ? null : _acrossRangeOf(e);
    if (across != null) {
      _acrossLabels(canvas, plot, across, e);
    } else {
      _categoryNames(canvas, area, plot, e, horizontal);
    }
  }
  _axisTitles(canvas, area, plot, e, room.axisTitleGutter);
}

/// _tickLabels writes the value axis' numbers. One that would run into the
/// one before is left out: a log axis's decades crowd together where the
/// plot is short. By its letters' rough width across, its line's height up.
void _tickLabels(ui.Canvas canvas, Rect plot, _ValueRange range, ChartElement e,
    bool horizontal, double valueGutter) {
  var spec = horizontal ? e.xLabels : e.yLabels;
  // The axis' labels in one type, made once rather than copied for every
  // label: a fresh copy is hashed and compared in full to find its layout.
  var tickType = horizontal
      ? spec.copyWith(
          align: TextAlignSpec.center, verticalAlign: VerticalAlignSpec.top)
      : spec.copyWith(
          align: TextAlignSpec.right, verticalAlign: VerticalAlignSpec.middle);
  var lastEnd = double.negativeInfinity;
  for (var t in range.ticks) {
    var f = range.fraction(t);
    var text = formatAxis(e, t);
    var at = horizontal
        ? plot.left + plot.width * f
        : -(plot.bottom - plot.height * f);
    var half = horizontal
        ? (text.length * 0.58 + 0.6) * spec.fontSize / 2
        : spec.fontSize * 0.6;
    if (at - half < lastEnd) continue;
    lastEnd = at + half;
    if (horizontal) {
      var x = plot.left + plot.width * f;
      paintTextInBox(
          canvas,
          text,
          tickType,
          Rect.fromLTWH(
              x - spec.fontSize * 2,
              plot.bottom + spec.fontSize * 0.3 + e.xLabelGap,
              spec.fontSize * 4,
              spec.fontSize * 1.6));
    } else {
      var y = plot.bottom - plot.height * f;
      paintTextInBox(
          canvas,
          text,
          tickType,
          Rect.fromLTRB(
              plot.left - valueGutter,
              y - spec.fontSize,
              plot.left - spec.fontSize * 0.4 - e.yLabelGap,
              y + spec.fontSize));
    }
  }
}

/// _acrossLabels writes a scatter by numbers' marks along the bottom.
void _acrossLabels(
    ui.Canvas canvas, Rect plot, _ValueRange across, ChartElement e) {
  var spec = e.xLabels;
  var acrossType = spec.copyWith(
      align: TextAlignSpec.center, verticalAlign: VerticalAlignSpec.top);
  for (var t in across.ticks) {
    var x = plot.left + plot.width * across.fraction(t);
    paintTextInBox(
        canvas,
        _plain(t),
        acrossType,
        Rect.fromLTWH(
            x - spec.fontSize * 3,
            plot.bottom + spec.fontSize * 0.35 + e.xLabelGap,
            spec.fontSize * 6,
            spec.fontSize * 1.6));
  }
}

/// _categoryNames writes a name a slot on the category axis, part-way to
/// a new place while the chart plays (ChartReading.slots). Too many to
/// write in full: smaller, then every second or third, rather than each
/// cut to a few letters (the shared label rule, label_placer).
void _categoryNames(
    ui.Canvas canvas, Rect area, Rect plot, ChartElement e, bool horizontal) {
  var spec = horizontal ? e.yLabels : e.xLabels;
  var categories = e.data.categories;
  var slots = categories.length;
  if (slots == 0) return;
  var names = horizontal
      ? _rowNames(spec, plot.height / slots)
      : AxisNames.of(categories, spec, plot.width / slots);
  var scaled = names.scale < 1
      ? spec.copyWith(fontSize: spec.fontSize * names.scale)
      : spec;
  var nameType = horizontal
      ? scaled.copyWith(
          align: TextAlignSpec.right, verticalAlign: VerticalAlignSpec.middle)
      : scaled.copyWith(
          align: TextAlignSpec.center, verticalAlign: VerticalAlignSpec.top);
  for (var i = 0; i < slots; i++) {
    if (!names.shows(i, slots)) continue;
    if (horizontal) {
      var slot = plot.height / slots;
      var y = plot.top + slot * e.reading.slotAt(i);
      var tall = slot * names.every;
      paintTextInBox(
          canvas,
          categories[i],
          nameType,
          Rect.fromLTRB(
              area.left,
              y + slot / 2 - tall / 2,
              plot.left - spec.fontSize * 0.4 - e.yLabelGap,
              y + slot / 2 + tall / 2),
          clip: true);
    } else {
      var slot = plot.width / slots;
      var x = plot.left + slot * e.reading.slotAt(i);
      var wide = slot * names.every;
      paintTextInBox(
          canvas,
          categories[i],
          nameType,
          Rect.fromLTWH(
              x + slot / 2 - wide / 2,
              plot.bottom + spec.fontSize * 0.35 + e.xLabelGap,
              wide,
              spec.fontSize * 1.6),
          clip: true);
    }
  }
}

/// _axisTitles writes the axes' own titles: along the bottom, and turned up
/// the side.
void _axisTitles(ui.Canvas canvas, Rect area, Rect plot, ChartElement e,
    double axisTitleGutter) {
  var titleSpec = e.axisText;
  if (e.showsXTitle) {
    paintTextInBox(
        canvas,
        e.xAxisLabel,
        titleSpec.copyWith(
            align: TextAlignSpec.center,
            verticalAlign: VerticalAlignSpec.bottom,
            weight: 600),
        Rect.fromLTRB(
            plot.left, area.bottom - axisTitleGutter, plot.right, area.bottom));
  }
  if (e.showsYTitle) {
    canvas.save();
    canvas.translate(area.left + axisTitleGutter * 0.5, plot.center.dy);
    canvas.rotate(-math.pi / 2);
    paintTextInBox(
        canvas,
        e.yAxisLabel,
        titleSpec.copyWith(
            align: TextAlignSpec.center,
            verticalAlign: VerticalAlignSpec.middle,
            weight: 600),
        Rect.fromCenter(
            center: Offset.zero, width: plot.height, height: axisTitleGutter));
    canvas.restore();
  }
}
