import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'package:bruig/plugin_system/canvas/model/decimal_dates.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/chart_common.dart';
import 'package:bruig/plugin_system/canvas/render/label_placer.dart';

part 'chart_timeline_shapes.dart';

// chart_timeline.dart draws every way of the timeline: events along a line
// (each at its date, or evenly spaced), down the page, spans packed into
// rows, swimlanes, eras as bands, a value line, cards either side of a
// spine and bubbles; the ways that reshape the line are in its part
// chart_timeline_shapes.dart. The first series is when each event starts;
// a second, where a way has ends, is when it ends (blank for one date);
// the last, where a way has numbers, is its number. Groups are the column
// it is coloured by; a card's words its point name.

typedef _OverEvents = void Function(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, List<_Ev> evs);

/// _over draws [e] by [draw] over its events, where it has any.
void _over(_OverEvents draw, ui.Canvas canvas, Rect area, ChartElement e,
    double reveal) {
  var evs = _events(e);
  if (evs.isNotEmpty) draw(canvas, area, e, reveal, evs);
}

// Each timeline way here, as the table of ways (chart_ways.dart) draws it.
void paintTimelineSpans(
        ui.Canvas canvas, Rect area, ChartElement e, double reveal) =>
    _over(_spans, canvas, area, e, reveal);

void paintTimelineLanes(
        ui.Canvas canvas, Rect area, ChartElement e, double reveal) =>
    _over(_lanes, canvas, area, e, reveal);

void paintTimelineEras(
        ui.Canvas canvas, Rect area, ChartElement e, double reveal) =>
    _over(_eras, canvas, area, e, reveal);

void paintTimelineValueLine(
        ui.Canvas canvas, Rect area, ChartElement e, double reveal) =>
    _over(_valueLine, canvas, area, e, reveal);

void paintTimelineCards(
        ui.Canvas canvas, Rect area, ChartElement e, double reveal) =>
    _over(_cards, canvas, area, e, reveal);

void paintTimelineBubbles(
        ui.Canvas canvas, Rect area, ChartElement e, double reveal) =>
    _over(_bubbles, canvas, area, e, reveal);

void paintTimelineSerpentine(
        ui.Canvas canvas, Rect area, ChartElement e, double reveal) =>
    _over(_serpentine, canvas, area, e, reveal);

void paintTimelineProgress(
        ui.Canvas canvas, Rect area, ChartElement e, double reveal) =>
    _over(_progress, canvas, area, e, reveal);

void paintTimelineZoom(
        ui.Canvas canvas, Rect area, ChartElement e, double reveal) =>
    _over(_zoom, canvas, area, e, reveal);

void paintTimelineSpiral(
        ui.Canvas canvas, Rect area, ChartElement e, double reveal) =>
    _over(_spiral, canvas, area, e, reveal);

void paintTimelineThenNow(
        ui.Canvas canvas, Rect area, ChartElement e, double reveal) =>
    _over(_thenNow, canvas, area, e, reveal);

void paintTimelineStrip(
        ui.Canvas canvas, Rect area, ChartElement e, double reveal) =>
    _over(_strip, canvas, area, e, reveal);

void paintTimelineAligned(
        ui.Canvas canvas, Rect area, ChartElement e, double reveal) =>
    _over(_aligned, canvas, area, e, reveal);

// --------------------------------------------------------- shared bits

/// _Ev is one event: its row, its start, and its end (null for a single date).
class _Ev {
  final int i;
  final double start;
  final double? end;
  const _Ev(this.i, this.start, this.end);
  double get last => end ?? start;
}

/// _events is [e]'s events by start; those without a date left out. Kept
/// by the data: every date and gap written asks for them.
List<_Ev> _events(ChartElement e) =>
    keptBy(e.data, "timeline events", null, () => _eventsOf(e.data));

List<_Ev> _eventsOf(ChartData d) {
  var out = <_Ev>[];
  for (var i = 0; i < d.categories.length; i++) {
    if (d.series.isEmpty) break;
    var s = d.valueAt(0, i);
    if (s.isNaN) continue;
    double? end;
    if (d.series.length > 1) {
      var v = d.valueAt(1, i);
      if (!v.isNaN && v > s) end = v;
    }
    out.add(_Ev(i, s, end));
  }
  out.sort((a, b) => a.start.compareTo(b.start));
  return List.unmodifiable(out);
}

bool _years(List<_Ev> evs) => evs.every((v) => isYear(v.start));

/// _dated is whether [evs] are dates through the year (2026.45, from a
/// cell "2026-06-15"; see decimal_dates.dart), not whole years.
bool _dated(List<_Ev> evs) =>
    evs.isNotEmpty && !_years(evs) && evs.every((v) => inYears(v.start));

/// _datedOf is whether [e]'s events are dates through the year, kept by
/// the data.
bool _datedOf(ChartElement e) =>
    keptBy(e.data, "timeline dated", null, () => _dated(_events(e)));

/// _when writes a date: a year as itself (not "2,016"), a date through the
/// year as one ("15 Jun 2026", on a timeline of dates), else as its series.
String _when(ChartElement e, double v, [int s = 0]) {
  if (isYear(v)) return "${v.round()}";
  if (inYears(v) && _datedOf(e)) return writeDate(v);
  return formatSeries(e, s, v);
}

/// _Scale places dates across a span of the page.
class _Scale {
  final double lo, hi, left, right;
  _Scale(double lo, double hi, this.left, this.right)
      : lo = chartSpan(lo, hi).$1,
        hi = chartSpan(lo, hi).$2;
  double x(double v) => left + chartAlong(v, lo, hi) * (right - left);

  /// knots are the dates an even scale spaces evenly; empty for one by date.
  List<double> get knots => const [];
}

/// _EvenScale spaces [knots] (the events' dates, in order) evenly across, a
/// date between two of them part-way between: for events bunched in one
/// stretch and scattered in another. The time between neighbours is written
/// in the gaps instead of ticks (see _axis).
class _EvenScale extends _Scale {
  @override
  final List<double> knots;
  _EvenScale(this.knots, double left, double right)
      : super(knots.first, knots.last, left, right);

  double _at(int i) =>
      left + (right - left) * (i + 0.5) / math.max(1, knots.length);

  @override
  double x(double v) {
    var n = knots.length;
    if (n == 1) return _at(0);
    if (v <= knots.first) {
      var w = knots[1] - knots[0];
      return _at(0) - (knots.first - v) / (w <= 0 ? 1 : w) * (_at(1) - _at(0));
    }
    for (var i = 0; i < n - 1; i++) {
      if (v <= knots[i + 1]) {
        var w = knots[i + 1] - knots[i];
        var t = w <= 0 ? 0.0 : (v - knots[i]) / w;
        return _at(i) + t * (_at(i + 1) - _at(i));
      }
    }
    var w = knots[n - 1] - knots[n - 2];
    return _at(n - 1) +
        (v - knots.last) / (w <= 0 ? 1 : w) * (_at(n - 1) - _at(n - 2));
  }
}

/// _scaleOf is a scale over [evs] (and [also]), [left] to [right], with room.
_Scale _scaleOf(List<_Ev> evs, double left, double right,
    {double? also, ChartElement? e}) {
  if (e != null && e.design.even) {
    var knots = {
      for (var v in evs) v.start,
      for (var v in evs)
        if (v.end != null) v.end!,
      if (also != null) also,
    }.toList()
      ..sort();
    return _EvenScale(knots, left, right);
  }
  var lo = evs.map((v) => v.start).reduce(math.min);
  var hi = evs.map((v) => v.last).reduce(math.max);
  if (also != null) {
    lo = math.min(lo, also);
    hi = math.max(hi, also);
  }
  (lo, hi) = chartPadded(chartSpan(lo, hi).$1, chartSpan(lo, hi).$2, 0.04);
  return _Scale(lo, hi, left, right);
}

/// _step is a round gap between ticks, for at most [most] across [span].
double _step(double span, int most, {bool whole = false}) {
  var raw = span / math.max(1, most);
  // A span past counting has no round step: the ticks fall back on none.
  if (!(raw > 0) || !raw.isFinite) return double.infinity;
  var mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
  var step = 10 * mag;
  for (var m in const [1.0, 2.0, 2.5, 5.0, 10.0]) {
    if (m * mag >= raw) {
      step = m * mag;
      break;
    }
  }
  return whole ? math.max(1.0, step.roundToDouble()) : step;
}

double _axisHeight(ChartElement e) => e.labelSpec.fontSize * 1.9;

/// _axis draws dates along [y] across [sc], ticked at round dates, figured.
void _axis(ui.Canvas canvas, ChartElement e, _Scale sc, double y, bool years,
    double drawn) {
  var line = Paint()
    ..color = e.words.quiet(0.45)
    ..strokeWidth = 1.2;
  canvas.drawLine(Offset(sc.left, y),
      Offset(sc.left + (sc.right - sc.left) * drawn, y), line);
  var spec = e.words
      .label(TextAlignSpec.center, e.labelSpec.fontSize * 0.85)
      .copyWith(color: e.words.quiet(0.7));
  var room = e.labelSpec.fontSize * 4.5;
  // Evenly spaced: the time between neighbours, in the gaps.
  if (sc.knots.length > 1) {
    var k = sc.knots;
    for (var i = 0; i < k.length - 1; i++) {
      var a = sc.x(k[i]), b = sc.x(k[i + 1]);
      if (b > sc.left + (sc.right - sc.left) * drawn) break;
      canvas.drawLine(Offset(a, y), Offset(a, y + 5), line);
      ChartWords.write(
          canvas,
          _gapWords(k[i + 1] - k[i], years, e),
          spec.copyWith(italic: true),
          Rect.fromCenter(
              center: Offset((a + b) / 2, y + 5 + spec.fontSize * 0.75),
              width: b - a - 4,
              height: spec.fontSize * 1.5));
    }
    canvas.drawLine(Offset(sc.x(k.last), y), Offset(sc.x(k.last), y + 5), line);
    return;
  }
  // Dates within a few years: a tick a month (or every second, third or
  // sixth), the year written at January.
  if (sc.hi - sc.lo < 4 && _datedOf(e)) {
    var fits = ((sc.right - sc.left) / (e.labelSpec.fontSize * 3)).floor();
    var months = ((sc.hi - sc.lo) * 12).ceil();
    var every = const [1, 2, 3, 6, 12]
        .firstWhere((n) => months / n <= fits, orElse: () => 12);
    for (var v in monthStarts(sc.lo, sc.hi, every)) {
      var x = sc.x(v);
      if (x > sc.left + (sc.right - sc.left) * drawn) break;
      canvas.drawLine(Offset(x, y), Offset(x, y + 5), line);
      ChartWords.write(
          canvas,
          monthLabel(v),
          spec,
          Rect.fromCenter(
              center: Offset(x, y + 5 + spec.fontSize * 0.75),
              width: e.labelSpec.fontSize * 3,
              height: spec.fontSize * 1.5));
    }
    return;
  }
  var step = _step(
      sc.hi - sc.lo, ((sc.right - sc.left) / room).floor().clamp(2, 12),
      whole: years);
  for (var v in chartSteps(step.isFinite ? (sc.lo / step).ceil() * step : sc.lo,
      sc.hi + 1e-9, step)) {
    var x = sc.x(v);
    if (x > sc.left + (sc.right - sc.left) * drawn) break;
    canvas.drawLine(Offset(x, y), Offset(x, y + 5), line);
    ChartWords.write(
        canvas,
        _when(e, v),
        spec,
        Rect.fromCenter(
            center: Offset(x, y + 5 + spec.fontSize * 0.75),
            width: room,
            height: spec.fontSize * 1.5));
  }
}

/// _gapWords is the time between two neighbours: "12 yrs", or as written.
String _gapWords(double d, bool years, ChartElement e) {
  if (!years && _datedOf(e)) return gapWords(d);
  if (years) return yearsWords(d);
  return "+${formatSeries(e, 0, d)}";
}

/// _pack puts each of [spans] (left, right; by left) on the first row it
/// fits, [gap] clear: each one's row, and how many rows.
(List<int>, int) _pack(List<(double, double)> spans, double gap) {
  var ends = <double>[];
  var rows = <int>[];
  for (var (l, r) in spans) {
    var row = ends.indexWhere((end) => end + gap <= l);
    if (row < 0) {
      row = ends.length;
      ends.add(r);
    } else {
      ends[row] = r;
    }
    rows.add(row);
  }
  return (rows, ends.length);
}

/// _gutter is how wide group names are written at the left, capped.
double _gutter(ChartElement e, List<String> names, double cap) {
  var spec = e.words.label(TextAlignSpec.left);
  var w = e.words.widest(names, spec);
  return w <= 0 ? 0 : math.min(cap, w + spec.fontSize);
}

/// _groupsOf is [evs]' groups, in order of first appearance; [""] for none.
List<String> _groupsOf(ChartElement e, List<_Ev> evs) {
  var out = <String>[];
  for (var v in evs) {
    var g = e.reading.groupAt(v.i);
    if (!out.contains(g)) out.add(g);
  }
  return out.length == 1 && out.first.isEmpty ? const [""] : out;
}

// -------------------------------------------------------- along a line

/// paintTimelineLine is events along a line, each at its value (a year, a
/// date as a number), on a stem, above and below in turn.
void paintTimelineLine(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var values = [
    for (var i = 0; i < e.data.categories.length; i++) e.data.valueAt(0, i),
  ];
  // An undated row is left off the line, as the other ways leave it.
  var rows = [
    for (var i = 0; i < values.length; i++)
      if (!values[i].isNaN) i
  ];
  if (rows.isEmpty) return;
  var (lo, hi) = chartSpan(rows.map((i) => values[i]).reduce(math.min),
      rows.map((i) => values[i]).reduce(math.max));
  var pad = area.width * 0.08;
  // Evenly spaced (ChartDesign.even): the time between written in the gaps.
  var knots = ({for (var i in rows) values[i]}.toList()..sort());
  var knotAt = {for (var (k, v) in knots.indexed) v: k};
  double xOf(double v) {
    if (!e.design.even || knots.length < 2) {
      return area.left + pad + chartAlong(v, lo, hi) * (area.width - pad * 2);
    }
    var i = knotAt[v]!;
    return area.left + pad + (area.width - pad * 2) * i / (knots.length - 1);
  }

  var y = area.center.dy;
  var axis = Paint()
    ..color = e.axisColor
    ..strokeWidth = math.max(2, area.height * 0.012)
    ..strokeCap = StrokeCap.round;
  canvas.drawLine(Offset(area.left, y), Offset(area.right, y), axis);
  var order = [...rows]..sort((a, b) => values[a].compareTo(values[b]));
  var dot = math.max(5.0, area.height * 0.035);
  // Kept inside its box: the stem shortens first, then the words shrink.
  var labelH = e.labelSpec.fontSize * 2.4;
  var figureH = e.valueSpec.fontSize * 1.4;
  // Its dates are what place it: always written.
  var words = (e.showXLabels ? labelH : 0) + figureH;
  var half = area.height / 2 - dot;
  var fit = words <= 0 ? 1.0 : ((half - 4) / words).clamp(0.3, 1.0);
  labelH *= fit;
  figureH *= fit;
  var stem = (half - words * fit).clamp(4.0, area.height * 0.22);
  if (words * fit + stem > half) stem = math.max(0.0, half - words * fit);
  var labelSpec =
      e.words.label(TextAlignSpec.center, e.labelSpec.fontSize * fit);
  var figureSpec =
      e.words.figure(TextAlignSpec.center, e.valueSpec.fontSize * fit);
  var room = (area.width - pad * 2) / math.max(1, rows.length - 1) * 1.8;
  // Dates through the year (from a sheet's "2026-06-15"; decimal_dates
  // .dart) written as dates, a year alone as the year.
  var dated =
      knots.every(inYears) && !knots.every((v) => v == v.roundToDouble());
  String figure(double v) => dated ? writeDate(v) : e.words.format(v);
  if (e.design.even && knots.length > 1) {
    var years = knots.every(isYear);
    var gapSpec = e.words
        .label(TextAlignSpec.center, e.labelSpec.fontSize * 0.75)
        .copyWith(
            italic: true, color: e.labelSpec.color.withValues(alpha: 0.6));
    for (var i = 0; i < knots.length - 1; i++) {
      var a = xOf(knots[i]), b = xOf(knots[i + 1]);
      var d = knots[i + 1] - knots[i];
      var words = dated
          ? gapWords(d)
          : years
              ? yearsWords(d)
              : "+${e.words.format(d)}";
      ChartWords.write(canvas, words, gapSpec,
          Rect.fromLTWH(a, y + 3, b - a, gapSpec.fontSize * 1.4));
    }
  }
  for (var (k, i) in order.indexed) {
    var slice = sliceProgress(e, reveal, k, order.length);
    if (slice.gone) continue;
    var x = xOf(values[i]);
    var up = k.isEven;
    var end = y + (up ? -stem : stem) * slice.size;
    var colour = slice.tint(itemColour(e, i));
    canvas.drawLine(
        Offset(x, y),
        Offset(x, end),
        Paint()
          ..color = colour
          ..strokeWidth = math.max(1.5, dot * 0.35));
    canvas.drawCircle(Offset(x, y), dot, Paint()..color = colour);
    notePart(ChartPartKind.mark,
        Rect.fromCircle(center: Offset(x, y), radius: dot * 1.5),
        series: 0, index: i);
    if (slice.size < 1) continue;
    var top = up ? end - labelH - figureH : end;
    ChartWords.write(canvas, figure(values[i]), figureSpec,
        Rect.fromLTWH(x - room / 2, up ? top : end, room, figureH));
    top = up ? top + figureH : end + figureH;
    if (e.showXLabels) {
      ChartWords.write(canvas, e.data.categories[i], labelSpec,
          Rect.fromLTWH(x - room / 2, top, room, labelH));
    }
  }
}

// ------------------------------------------------------- down the page

/// paintTimelineDown is the events down the page, a dot each on a line at the
/// left and its words beside it: for a long story or portrait video.
void paintTimelineDown(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var d = e.data, n = d.categories.length;
  var line = area.left + area.width * 0.08;
  var rowH = area.height / n;
  var p0 = chartShowing(e, reveal);
  canvas.drawLine(
      Offset(line, area.top),
      Offset(line, area.top + area.height * p0),
      Paint()
        ..color = e.words.quiet(0.5)
        ..strokeWidth = 2);
  for (var i = 0; i < n; i++) {
    var p = sliceProgress(e, reveal, i, n);
    if (p.gone) continue;
    var y = area.top + rowH * (i + 0.5);
    var dot = math.min(rowH * 0.18, 8.0);
    canvas.drawCircle(Offset(line, y), dot * p.size.clamp(0.0, 1.0),
        Paint()..color = p.tint(itemColour(e, i)));
    var box = Rect.fromLTWH(
        line + dot * 2.5, y - rowH / 2, area.right - line - dot * 2.5, rowH);
    notePart(ChartPartKind.mark, box, series: 0, index: i);
    var v = chartValue(e, 0, i);
    var when = v.isNaN ? "" : e.words.format(v);
    ChartWords.write(
        canvas,
        when,
        e.words
            .figure(TextAlignSpec.left, e.valueSpec.fontSize * 1.2)
            .copyWith(weight: 800, color: p.tint(itemColour(e, i))),
        Rect.fromLTWH(box.left, box.top, box.width, rowH * 0.5));
    ChartWords.write(canvas, d.categories[i], e.words.label(TextAlignSpec.left),
        Rect.fromLTWH(box.left, box.top + rowH * 0.45, box.width, rowH * 0.45));
  }
}

// --------------------------------------------------------------- spans

/// _spans is each event a bar from its start to its end (a Gantt chart),
/// packed into as few rows as fit, its name inside it where it fits, else
/// just past it. One on a single date is a diamond.
void _spans(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, List<_Ev> evs) {
  var axisH = _axisHeight(e);
  var plot =
      Rect.fromLTRB(area.left, area.top, area.right, area.bottom - axisH);
  var sc = _scaleOf(evs, plot.left, plot.right, e: e);
  _spanRows(canvas, e, reveal, plot, sc, evs, 0, evs.length);
  _axis(canvas, e, sc, plot.bottom + 2, _years(evs), chartShowing(e, reveal));
}

/// _spanRows draws [evs] as bars packed into rows in [band]; [k0] of [n] on.
void _spanRows(ui.Canvas canvas, ChartElement e, double reveal, Rect band,
    _Scale sc, List<_Ev> evs, int k0, int n) {
  var fs = e.labelSpec.fontSize;
  var spec = e.words.label(TextAlignSpec.left);
  var pad = fs * 0.5;
  var dia = fs * 0.55;
  // Where each would reach with its name: inside it, past it, or before it
  // where there's no room past it (the last event, at the right edge).
  var reach = <(double, double)>[];
  var side = <int>[]; // 0 inside, 1 past, -1 before
  for (var v in evs) {
    var l = sc.x(v.start), r = sc.x(v.last);
    var w =
        e.showXLabels ? ChartWords.width(e.data.categories[v.i], spec) : 0.0;
    var fits = v.end != null && w + pad * 2 <= r - l;
    if (v.end == null) {
      l -= dia;
      r += dia;
    }
    var at = fits || w == 0
        ? 0
        : r + pad + w <= band.right || l - band.left < band.right - r
            ? 1
            : -1;
    side.add(at);
    reach.add(switch (at) {
      1 => (l, r + pad + w),
      -1 => (l - pad - w, r),
      _ => (l, r),
    });
  }
  var (rows, count) = _pack(reach, pad);
  var rowH = math.min(band.height / math.max(1, count), fs * 2.6);
  var barH = rowH * 0.72;
  // The rows together, in the middle of the band.
  var top0 = band.top + (band.height - rowH * count) / 2;
  for (var (k, v) in evs.indexed) {
    var p = sliceProgress(e, reveal, k0 + k, n);
    if (p.gone) continue;
    var colour = p.tint(itemColour(e, v.i));
    var y = top0 + rowH * rows[k] + (rowH - barH) / 2;
    var l = sc.x(v.start);
    Rect mark;
    if (v.end == null) {
      var c = Offset(l, y + barH / 2);
      var s = dia * p.size;
      canvas.drawPath(
          Path()
            ..moveTo(c.dx, c.dy - s)
            ..lineTo(c.dx + s, c.dy)
            ..lineTo(c.dx, c.dy + s)
            ..lineTo(c.dx - s, c.dy)
            ..close(),
          Paint()..color = colour);
      mark = Rect.fromCircle(center: c, radius: dia);
    } else {
      var w = (sc.x(v.end!) - l) * p.size;
      mark = Rect.fromLTWH(l, y, w, barH);
      canvas.drawRRect(
          RRect.fromRectAndRadius(mark, Radius.circular(barH * 0.2)),
          Paint()..color = colour);
    }
    notePart(ChartPartKind.mark, mark, series: 0, index: v.i);
    if (!e.showXLabels || p.size < 1) continue;
    var name = e.data.categories[v.i];
    var box = switch (side[k]) {
      0 => Rect.fromLTWH(mark.left + pad, y, mark.width - pad * 2, barH),
      1 => Rect.fromLTWH(mark.right + pad, y,
          math.max(0.0, band.right - mark.right - pad), barH),
      _ => Rect.fromLTRB(
          band.left, y, math.max(band.left, mark.left - pad), y + barH),
    };
    ChartWords.write(
        canvas,
        name,
        spec.copyWith(
            align: side[k] < 0 ? TextAlignSpec.right : TextAlignSpec.left,
            color: side[k] == 0 ? inkOn(colour) : e.labelSpec.color,
            fontSize: math.min(fs, barH * 0.7)),
        box);
  }
}

// ----------------------------------------------------------- swimlanes

/// _lanes is the spans in a lane a group (the column it is coloured by),
/// the lanes' names in a gutter at the left.
void _lanes(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, List<_Ev> evs) {
  var groups = _groupsOf(e, evs);
  var axisH = _axisHeight(e);
  var gutter = _gutter(e, groups, area.width * 0.28);
  var plot = Rect.fromLTRB(
      area.left + gutter, area.top, area.right, area.bottom - axisH);
  var sc = _scaleOf(evs, plot.left + 4, plot.right, e: e);
  var laneH = plot.height / groups.length;
  var spec = e.words.label(TextAlignSpec.left).copyWith(weight: 700);
  var k0 = 0;
  for (var (g, name) in groups.indexed) {
    var lane =
        Rect.fromLTWH(plot.left, plot.top + laneH * g, plot.width, laneH);
    if (g.isOdd) canvas.drawRect(lane, Paint()..color = e.words.quiet(0.06));
    canvas.drawLine(lane.bottomLeft, lane.bottomRight,
        Paint()..color = e.words.quiet(0.18));
    var mine = [
      for (var v in evs)
        if (groups.length == 1 || e.reading.groupAt(v.i) == name) v
    ];
    ChartWords.write(canvas, name, spec,
        Rect.fromLTWH(area.left, lane.top, gutter - 6, lane.height));
    _spanRows(canvas, e, reveal, lane.deflate(laneH * 0.08), sc, mine, k0,
        evs.length);
    k0 += mine.length;
  }
  _axis(canvas, e, sc, plot.bottom + 2, _years(evs), chartShowing(e, reveal));
}

// --------------------------------------------------------------- stems

/// _stemmed puts [evs] as dots on a line at [y] across [band], each label on a
/// stem at the first level, up or down, clear of those placed before it; one
/// with no room left gets its dot alone. [hollow] draws some as rings.
void _stemmed(ui.Canvas canvas, ChartElement e, double reveal, Rect band,
    double y, _Scale sc, List<_Ev> evs,
    {bool Function(_Ev)? hollow, int k0 = 0, int? n}) {
  var count = n ?? evs.length;
  var fs = e.labelSpec.fontSize, vs = e.valueSpec.fontSize;
  var dot = math.max(4.0, fs * 0.42);
  var half = math.min(y - band.top, band.bottom - y) - dot * 2;
  var h0 = (e.showXLabels ? fs * 1.3 : 0) + vs * 1.3;
  var fit = (half / (h0 + 4)).clamp(0.45, 1.0);
  var labSpec = e.words.label(TextAlignSpec.center, fs * fit);
  var figSpec =
      e.words.figure(TextAlignSpec.center, vs * fit).copyWith(weight: 800);
  var labH = e.showXLabels ? fs * 1.3 * fit : 0.0, figH = vs * 1.3 * fit;
  var h = labH + figH;
  var gap = 4.0;
  var placed = <Rect>[];
  for (var (k, v) in evs.indexed) {
    var p = sliceProgress(e, reveal, k0 + k, count);
    if (p.gone) continue;
    var x = sc.x(v.start);
    var colour = p.tint(itemColour(e, v.i));
    var name = e.data.categories[v.i];
    var w = math.min(
        math.max(e.showXLabels ? ChartWords.width(name, labSpec) : 0.0,
                ChartWords.width(_when(e, v.start), figSpec)) +
            8,
        band.width * 0.3);
    Rect? box;
    for (var level = 1; level <= 6 && box == null; level++) {
      for (var up in const [true, false]) {
        var off = dot * 2 + (level - 1) * (h + gap);
        var top = up ? y - off - h : y + off;
        var left = math.max(band.left, math.min(x - w / 2, band.right - w));
        var r = Rect.fromLTWH(left, top, w, h);
        if (r.top < band.top - 0.5 || r.bottom > band.bottom + 0.5) continue;
        if (placed.any((q) => q.overlaps(r.inflate(gap / 2)))) continue;
        box = r;
        break;
      }
    }
    var stemPaint = Paint()
      ..color = colour.withValues(alpha: colour.a * 0.7)
      ..strokeWidth = math.max(1.2, dot * 0.3);
    if (box != null && p.size >= 1) {
      placed.add(box);
      var up = box.bottom <= y;
      canvas.drawLine(
          Offset(x, y), Offset(x, up ? box.bottom : box.top), stemPaint);
      var top = box.top;
      ChartWords.write(
          canvas,
          _when(e, v.start),
          figSpec.copyWith(color: colour),
          Rect.fromLTWH(box.left, top, box.width, figH));
      if (e.showXLabels) {
        ChartWords.write(canvas, name, labSpec,
            Rect.fromLTWH(box.left, top + figH, box.width, labH));
      }
    }
    var ring = hollow?.call(v) ?? false;
    canvas.drawCircle(
        Offset(x, y),
        dot * p.size.clamp(0.0, 1.0),
        Paint()
          ..color = colour
          ..style = ring ? PaintingStyle.stroke : PaintingStyle.fill
          ..strokeWidth = math.max(1.5, dot * 0.4));
    notePart(ChartPartKind.mark,
        Rect.fromCircle(center: Offset(x, y), radius: dot * 1.5),
        series: 0, index: v.i);
  }
}

// ---------------------------------------------------------------- eras

/// _eras is events with an end as bands behind (periods, reigns), named
/// along the top, the rest as dots on a line in front.
void _eras(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, List<_Ev> evs) {
  var eras = [
    for (var v in evs)
      if (v.end != null) v
  ];
  var points = [
    for (var v in evs)
      if (v.end == null) v
  ];
  var fs = e.labelSpec.fontSize;
  var axisH = _axisHeight(e);
  var plot =
      Rect.fromLTRB(area.left, area.top, area.right, area.bottom - axisH);
  var sc = _scaleOf(evs, plot.left, plot.right, e: e);
  var spec = e.words.label(TextAlignSpec.left, fs * 0.9).copyWith(weight: 700);
  var nameH = fs * 1.5;
  var (rows, count) = _pack([
    for (var v in eras)
      (
        sc.x(v.start),
        math.max(sc.x(v.end!),
            sc.x(v.start) + ChartWords.width(e.data.categories[v.i], spec) + 8)
      )
  ], 4);
  var namesH = nameH * count;
  for (var (k, v) in eras.indexed) {
    var p = sliceProgress(e, reveal, k, evs.length);
    if (p.gone) continue;
    var colour = itemColour(e, v.i);
    var l = sc.x(v.start), r = sc.x(v.end!);
    var band = Rect.fromLTRB(
        l, plot.top + nameH * rows[k], l + (r - l) * p.size, plot.bottom);
    canvas.drawRect(
        band, Paint()..color = colour.withValues(alpha: 0.16 * p.alpha));
    canvas.drawRect(Rect.fromLTWH(band.left, band.top, band.width, 3),
        Paint()..color = p.tint(colour));
    notePart(ChartPartKind.mark, band, series: 0, index: v.i);
    if (e.showXLabels && p.size >= 1) {
      ChartWords.write(
          canvas,
          e.data.categories[v.i],
          spec.copyWith(color: p.tint(colour)),
          Rect.fromLTWH(l + 4, plot.top + nameH * rows[k] + 3,
              plot.right - l - 4, nameH));
    }
  }
  var below =
      Rect.fromLTRB(plot.left, plot.top + namesH, plot.right, plot.bottom);
  var y = below.center.dy;
  var drawn = chartShowing(e, reveal);
  canvas.drawLine(
      Offset(plot.left, y),
      Offset(plot.left + plot.width * drawn, y),
      Paint()
        ..color = e.axisColor
        ..strokeWidth = math.max(2, fs * 0.15));
  _stemmed(canvas, e, reveal, below, y, sc, points,
      k0: eras.length, n: evs.length);
  _axis(canvas, e, sc, plot.bottom + 2, _years(evs), drawn);
}

// ---------------------------------------------------------- value line

/// _valueLine is a line of the events' numbers over time, each event a
/// numbered marker on it and a key below saying what each number is.
void _valueLine(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, List<_Ev> evs) {
  var d = e.data;
  var s = d.series.length - 1;
  double value(_Ev v) =>
      s <= 0 || d.valueAt(s, v.i).isNaN ? 0 : d.valueAt(s, v.i);
  var fs = e.labelSpec.fontSize;
  // The key: as many columns as fit, a row of each.
  var keySpec = e.words.label(TextAlignSpec.left, fs * 0.85);
  var colW = math.max(fs * 11, area.width / 4);
  var cols = math.max(1, (area.width / colW).floor());
  var keyRows = (evs.length / cols).ceil();
  var rowH = keySpec.fontSize * 1.6;
  var keyH = math.min(keyRows * rowH, area.height * 0.4);
  rowH = keyH / keyRows;
  var axisH = _axisHeight(e);
  var gutter = fs * 3.5;
  var plot = Rect.fromLTRB(area.left + gutter, area.top + fs, area.right - fs,
      area.bottom - keyH - axisH - fs * 0.6);
  var sc = _scaleOf(evs, plot.left, plot.right, e: e);
  var vals = evs.map(value).toList();
  var (lo, hi) =
      chartSpan(math.min(0.0, vals.reduce(math.min)), vals.reduce(math.max));
  double yOf(double v) => plot.bottom - chartAlong(v, lo, hi) * plot.height;
  // Three guides, their figures at the left.
  var guide = Paint()
    ..color = e.words.quiet(0.14)
    ..strokeWidth = 1;
  var step = _step(hi - lo, 3);
  var figSpec = e.words
      .label(TextAlignSpec.right, fs * 0.8)
      .copyWith(color: e.words.quiet(0.65));
  for (var v in chartSteps(
      step.isFinite ? (lo / step).ceil() * step : lo, hi + 1e-9, step)) {
    var y = yOf(v);
    canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), guide);
    ChartWords.write(canvas, formatSeries(e, s < 0 ? 0 : s, v), figSpec,
        Rect.fromLTWH(area.left, y - fs, gutter - 6, fs * 2));
  }
  var pts = [for (var v in evs) Offset(sc.x(v.start), yOf(value(v)))];
  var line = Path();
  for (var (k, p) in pts.indexed) {
    k == 0 ? line.moveTo(p.dx, p.dy) : line.lineTo(p.dx, p.dy);
  }
  var drawn = chartShowing(e, reveal);
  var series = d.series.isEmpty ? null : d.series[math.max(0, s)];
  var lineColour = series?.color ?? e.axisColor;
  for (var m in line.computeMetrics()) {
    canvas.drawPath(
        m.extractPath(0, m.length * drawn),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(2, fs * 0.16)
          ..strokeJoin = StrokeJoin.round
          ..color = lineColour);
  }
  _axis(canvas, e, sc, plot.bottom + fs * 0.6, _years(evs), drawn);
  var r = math.max(7.0, fs * 0.72);
  var numSpec =
      e.words.figure(TextAlignSpec.center, r * 1.1).copyWith(weight: 800);
  var reached =
      pts.isEmpty ? 0.0 : pts.first.dx + (pts.last.dx - pts.first.dx) * drawn;
  for (var (k, v) in evs.indexed) {
    var p = sliceProgress(e, reveal, k, evs.length);
    if (p.gone || pts[k].dx > reached + 0.5) continue;
    var colour = p.tint(itemColour(e, v.i));
    var at = pts[k];
    canvas.drawCircle(at, r * p.size.clamp(0.0, 1.0) + 2,
        Paint()..color = e.ground.a > 0 ? e.ground : const Color(0x00000000));
    canvas.drawCircle(at, r * p.size.clamp(0.0, 1.0), Paint()..color = colour);
    notePart(ChartPartKind.mark, Rect.fromCircle(center: at, radius: r * 1.4),
        series: 0, index: v.i);
    if (p.size < 1) continue;
    ChartWords.write(canvas, "${k + 1}", numSpec.copyWith(color: inkOn(colour)),
        Rect.fromCircle(center: at, radius: r));
    var col = k ~/ keyRows, row = k % keyRows;
    var cell = Rect.fromLTWH(area.left + col * (area.width / cols),
        area.bottom - keyH + row * rowH, area.width / cols, rowH);
    var kr = math.min(r, rowH * 0.42);
    var c = Offset(cell.left + kr, cell.center.dy);
    canvas.drawCircle(c, kr, Paint()..color = colour);
    ChartWords.write(
        canvas,
        "${k + 1}",
        numSpec.copyWith(color: inkOn(colour), fontSize: kr * 1.1),
        Rect.fromCircle(center: c, radius: kr));
    var words = e.showXLabels
        ? "${d.categories[v.i]} · ${_when(e, v.start)}"
        : _when(e, v.start);
    if (s > 0 && e.showValues) words += " · ${formatSeries(e, s, value(v))}";
    ChartWords.write(canvas, words, keySpec,
        Rect.fromLTRB(c.dx + kr + 6, cell.top, cell.right - 6, cell.bottom));
  }
}

// --------------------------------------------------------------- cards

/// _cards is each event a card (its date large, its name, its point name)
/// either side of a spine down the middle, evenly spaced.
void _cards(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, List<_Ev> evs) {
  var n = evs.length;
  var spine = area.center.dx;
  var gapY = 8.0;
  // Cards alternate sides, so one only has to clear the one two on: at
  // most this tall, the first and last inside the box.
  var cardH = n <= 1
      ? area.height
      : math.max(4.0, (2 * area.height - gapY * (n - 1)) / (n + 1));
  cardH = math.min(cardH, area.height);
  var gap = math.max(14.0, area.width * 0.03);
  var cardW = area.width / 2 - gap;
  var fs = e.labelSpec.fontSize, vs = e.valueSpec.fontSize;
  var any = evs.any((v) => e.reading.pointNameAt(v.i).isNotEmpty);
  var need = vs * 1.6 + (e.showXLabels ? fs * 1.4 : 0) + (any ? fs * 2.5 : 0);
  var pad = math.min(fs * 0.6, cardH * 0.08);
  var fit = ((cardH - pad * 2) / need).clamp(0.4, 1.0);
  cardH = math.min(cardH, need * fit + pad * 2);
  var drawn = chartShowing(e, reveal);
  canvas.drawLine(
      Offset(spine, area.top),
      Offset(spine, area.top + area.height * drawn),
      Paint()
        ..color = e.words.quiet(0.35)
        ..strokeWidth = 2);
  var dot = math.max(4.0, fs * 0.4);
  for (var (k, v) in evs.indexed) {
    var p = sliceProgress(e, reveal, k, n);
    if (p.gone) continue;
    var colour = itemColour(e, v.i);
    var y = n <= 1
        ? area.center.dy
        : area.top + cardH / 2 + (area.height - cardH) * k / (n - 1);
    var left = k.isEven;
    // Sliding in from the spine as it arrives.
    var slide = (1 - p.size.clamp(0.0, 1.0)) * gap;
    var card = Rect.fromLTWH(
        left ? spine - gap - cardW + slide : spine + gap - slide,
        y - cardH / 2,
        cardW,
        cardH);
    canvas.drawCircle(Offset(spine, y), dot, Paint()..color = p.tint(colour));
    canvas.drawLine(
        Offset(spine, y),
        Offset(left ? card.right : card.left, y),
        Paint()
          ..color = p.tint(colour.withValues(alpha: 0.6))
          ..strokeWidth = 1.5);
    canvas.saveLayer(
        card.inflate(2),
        Paint()
          ..color = Color.fromRGBO(0, 0, 0, p.alpha * p.size.clamp(0.0, 1.0)));
    canvas.drawRRect(RRect.fromRectAndRadius(card, const Radius.circular(8)),
        Paint()..color = colour.withValues(alpha: 0.12));
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(
                left ? card.right - 4 : card.left, card.top, 4, card.height),
            const Radius.circular(2)),
        Paint()..color = colour);
    notePart(ChartPartKind.mark, card, series: 0, index: v.i);
    var align = left ? TextAlignSpec.right : TextAlignSpec.left;
    var inner = card.deflate(pad).translate(left ? -4 : 4, 0);
    var top = inner.top;
    var figH = vs * 1.6 * fit;
    ChartWords.write(
        canvas,
        _when(e, v.start) + (v.end == null ? "" : "–${_when(e, v.end!)}"),
        e.words
            .figure(align, vs * 1.25 * fit)
            .copyWith(color: colour, weight: 800),
        Rect.fromLTWH(inner.left, top, inner.width, figH));
    top += figH;
    if (e.showXLabels) {
      var h = fs * 1.4 * fit;
      ChartWords.write(
          canvas,
          e.data.categories[v.i],
          e.words.label(align, fs * fit).copyWith(weight: 700),
          Rect.fromLTWH(inner.left, top, inner.width, h));
      top += h;
    }
    var about = e.reading.pointNameAt(v.i);
    if (about.isNotEmpty && inner.bottom - top > fs * 0.8 * fit) {
      ChartWords.write(
          canvas,
          about,
          e.words
              .label(align, fs * 0.82 * fit)
              .copyWith(color: e.words.quiet(0.75))
              .copyWith(verticalAlign: VerticalAlignSpec.top),
          Rect.fromLTRB(inner.left, top, inner.right, inner.bottom));
    }
    canvas.restore();
  }
}

// ------------------------------------------------------------- bubbles

/// _bubbles is each event a circle at its date, its area by its number, a
/// lane a group; the largest named where there is room.
void _bubbles(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, List<_Ev> evs) {
  var d = e.data;
  var s = d.series.length - 1;
  double value(_Ev v) =>
      s <= 0 || d.valueAt(s, v.i).isNaN ? 1 : d.valueAt(s, v.i).abs();
  var groups = _groupsOf(e, evs);
  var axisH = _axisHeight(e);
  var gutter = groups.length > 1 ? _gutter(e, groups, area.width * 0.24) : 0.0;
  var plot = Rect.fromLTRB(
      area.left + gutter, area.top, area.right, area.bottom - axisH);
  var laneH = plot.height / groups.length;
  var most = evs.map(value).fold(0.0, math.max);
  if (most <= 0) most = 1;
  var maxR = math.min(laneH * 0.46, plot.width * 0.07);
  var sc = _scaleOf(evs, plot.left + maxR, plot.right - maxR, e: e);
  var fs = e.labelSpec.fontSize;
  var laneSpec = e.words.label(TextAlignSpec.left).copyWith(weight: 700);
  var marks = <(int, Offset, double)>[];
  for (var (g, name) in groups.indexed) {
    var y = plot.top + laneH * (g + 0.5);
    canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y),
        Paint()..color = e.words.quiet(0.18));
    if (gutter > 0) {
      ChartWords.write(canvas, name, laneSpec,
          Rect.fromLTWH(area.left, y - laneH / 2, gutter - 6, laneH));
    }
    for (var (k, v) in evs.indexed) {
      if (groups.length > 1 && e.reading.groupAt(v.i) != name) continue;
      var r = math.max(3.0, math.sqrt(value(v) / most) * maxR);
      marks.add((k, Offset(sc.x(v.start), y), r));
    }
  }
  // Largest at the back, so the small ones show.
  marks.sort((a, b) => b.$3.compareTo(a.$3));
  for (var (k, at, r) in marks) {
    var v = evs[k];
    var p = sliceProgress(e, reveal, k, evs.length);
    if (p.gone) continue;
    var colour = itemColour(e, v.i);
    var rr = r * p.size.clamp(0.0, 1.0);
    canvas.drawCircle(
        at, rr, Paint()..color = colour.withValues(alpha: 0.5 * p.alpha));
    canvas.drawCircle(
        at,
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = p.tint(colour));
    notePart(ChartPartKind.mark, Rect.fromCircle(center: at, radius: r),
        series: 0, index: v.i);
  }
  if (e.showXLabels) {
    var placer = LabelPlacer(area);
    var spec = e.words.label(TextAlignSpec.center, fs * 0.85);
    for (var (k, at, r) in marks) {
      if (sliceProgress(e, reveal, k, evs.length).size < 1) continue;
      var v = evs[k];
      var words = e.showValues && s > 0
          ? "${d.categories[v.i]} ${formatSeries(e, s, value(v))}"
          : d.categories[v.i];
      var size = labelSize(words, spec);
      var box = Size(size.width + 4, size.height);
      var got = placer.place(r > box.width * 0.55 && r * 2 > box.height * 1.2
          ? [Rect.fromCenter(center: at, width: box.width, height: box.height)]
          : LabelPlacer.around(at, box, r));
      if (got == null) continue;
      ChartWords.write(
          canvas,
          words,
          spec.copyWith(
              color: got.contains(at)
                  ? inkOn(itemColour(e, v.i).withValues(alpha: 1))
                  : e.labelSpec.color),
          got);
    }
  }
  _axis(canvas, e, sc, plot.bottom + 2, _years(evs), chartShowing(e, reveal));
}
