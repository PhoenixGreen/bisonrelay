import 'dart:math' as math;

import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/data_sync.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';

// chart_play.dart is a chart in motion: once arrived it plays through its
// dates (a race, bars overtaking) or its steps, ChartElement.play seconds
// each. Part-way, the chart blends two readings of its sheet: each number
// between its two values, each bar between its two places. Highlights rank
// the blended numbers and live words read them.

/// easeBetween is [t] eased in and out, held to 0..1: how a chart eases
/// from one reading to the next, in play and in a glide.
double easeBetween(double t) {
  var x = t.clamp(0.0, 1.0);
  return x < .5 ? 2 * x * x : 1 - math.pow(-2 * x + 2, 2) / 2;
}

/// chartBlend is the chart part-way, [f] from 0 to 1, from [a] to [b]:
/// [b]'s categories, each worth between its value in [a] (nothing if
/// absent) and in [b], drawn between its places in each. Whole numbers are
/// kept whole for the words from [a].
ChartShown chartBlend(ChartShown a, ChartShown b, double f) {
  if (f <= 0) return a;
  if (f >= 1) return b;
  var (data: x, reading: xr) = a;
  var (data: y, reading: yr) = b;
  var from = {for (var (i, c) in x.categories.indexed) c: i};
  var series = [
    for (var (s, ys) in y.series.indexed)
      ys.copyWith(values: [
        for (var (i, c) in y.categories.indexed)
          () {
            var to = i < ys.values.length ? ys.values[i] : double.nan;
            var at = from[c];
            var was = at != null &&
                    s < x.series.length &&
                    at < x.series[s].values.length
                ? x.series[s].values[at]
                : double.nan;
            if (to.isNaN) return was.isNaN ? double.nan : was * (1 - f);
            if (was.isNaN) return to * f;
            return was + (to - was) * f;
          }(),
      ]),
  ];
  return (
    data: y.copyWith(series: series),
    // The colours are [b]'s, in [b]'s order, as the categories are.
    reading: yr.copyWith(
      slots: [
        for (var (i, c) in y.categories.indexed)
          from[c] == null ? i.toDouble() : from[c]! + (i - from[c]!) * f,
      ],
      at: f < 0.5 ? xr.at : yr.at,
      whole: [
        for (var s in x.series)
          s.values.every((v) => v.isNaN || v == v.roundToDouble())
      ],
    ),
  );
}

/// _throughDates is the dates a chart plays through, each once, in order.
List<String> _throughDates(DataSheet sheet, SheetLink link) {
  if (link.through < 0 || link.through >= link.range.cols) return const [];
  var g = link.range, out = <String>[];
  for (var r = g.r0 + 1; r <= g.r1; r++) {
    var v = sheetShown(sheet, r, g.c0 + link.through);
    if (!out.contains(v)) out.add(v);
  }
  return out;
}

/// stepOf is step [k] of [e] as it stands: the one being worked on is the
/// chart's own fields, the others as kept.
ChartStep stepOf(ChartElement e, int k) =>
    k == e.stepAt ? e.asStep(name: e.steps[k].name) : e.steps[k];

/// _chartWithStep is [e] showing step [k]. Its data is not read again: see
/// [chartPlaying].
ChartElement _chartWithStep(ChartElement e, int k) =>
    e.showingStep(stepOf(e, k));

/// chartPlaying is [e] as it is [seconds] after it arrived, read from
/// [sheet]: through its steps, each held then eased into the next; or
/// through its dates, without a stop. [e] itself when it does not play.
ChartElement chartPlaying(ChartElement e, DataSheet sheet, double seconds) {
  var link = e.sheet;
  if (e.play <= 0 || link == null) return e;
  ChartShown read(ChartElement c) => chartDataOf(sheet, c.sheet!, c.data,
      type: c.type, highlights: chartLights(c.highlights, sheet));

  // Steps that follow the marks or the scenes are not paced here: see
  // chartAtStep, and the renderer.
  if (e.steps.length > 1 && e.follow != ChartStepsFollow.time) return e;
  if (e.steps.length > 1) {
    var n = e.steps.length;
    var pos = (math.max(0.0, seconds) / e.play).clamp(0.0, n - 1.0);
    var k = pos.floor().clamp(0, n - 1);
    // Held for most of its time, then eased into the next.
    var f = k >= n - 1 ? 0.0 : easeBetween(((pos - k) - 0.6) / 0.4);
    var here = _chartWithStep(e, k);
    if (f <= 0) return here.withShown(read(here));
    var next = _chartWithStep(e, k + 1);
    var blended = chartBlend(read(here), read(next), f);
    return (f < 0.5 ? here : next).withShown(blended);
  }

  var dates = _throughDates(sheet, link);
  if (dates.length < 2) return e;
  var pos = (math.max(0.0, seconds) / e.play).clamp(0.0, dates.length - 1.0);
  var k = pos.floor().clamp(0, dates.length - 1);
  var f = easeBetween(pos - k);
  var a = e.copyWith(sheet: link.copyWith(at: dates[k]));
  if (k >= dates.length - 1 || f <= 0) return a.withShown(read(a));
  var b = e.copyWith(sheet: link.copyWith(at: dates[k + 1]));
  return a.withShown(chartBlend(read(a), read(b), f));
}

/// playLength is [e]'s seconds of play after arriving, a stretch per step.
double playLength(ChartElement e, DataSheet sheet) {
  var link = e.sheet;
  if (e.play <= 0 || link == null) return 0;
  var n =
      e.steps.length > 1 ? e.steps.length : _throughDates(sheet, link).length;
  return math.max(0, n - 1) * e.play;
}

// ---- Steps that follow the timeline's marks, or the scenes.

/// _stepGlide is the seconds a chart eases into a step a mark moves it to.
const double _stepGlide = 0.6;

/// chartAtStep is [e] on step [k], eased in from step [k] - 1 for the first
/// [_stepGlide] seconds after [since] seconds into it.
ChartElement chartAtStep(ChartElement e, DataSheet sheet, int k, double since) {
  if (e.steps.isEmpty || e.sheet == null) return e;
  k = k.clamp(0, e.steps.length - 1);
  ChartShown read(ChartElement c) => chartDataOf(sheet, c.sheet!, c.data,
      type: c.type, highlights: chartLights(c.highlights, sheet));
  var here = _chartWithStep(e, k);
  var f = easeBetween(since / _stepGlide);
  if (k == 0 || f >= 1) return here.withShown(read(here));
  var was = _chartWithStep(e, k - 1);
  return (f < 0.5 ? was : here).withShown(chartBlend(read(was), read(here), f));
}

/// stepByMarks is which step a chart following the timeline's marks is on
/// at [frame] of a document with marks at [marks], and how many seconds it
/// has been on it: a step from each mark on, the first before any.
(int, double) stepByMarks(List<int> marks, int steps, double frame, int rate) {
  var at = [...marks]..sort();
  var k = 0;
  var from = double.negativeInfinity;
  for (var m in at) {
    if (m > frame) break;
    k++;
    from = m.toDouble();
  }
  k = k.clamp(0, math.max(0, steps - 1));
  var since = from.isInfinite ? double.infinity : (frame - from) / rate;
  return (k, since);
}

/// stepByScenes is which step a chart following the scenes is on: the place
/// of [at], the scene shown, among [inScenes] (the scenes holding it or a
/// linked copy).
int stepByScenes(List<int> inScenes, int at) {
  var k = inScenes.indexOf(at);
  return k < 0 ? 0 : k;
}
