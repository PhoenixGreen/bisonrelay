import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/chart_common.dart';
import 'package:bruig/plugin_system/canvas/render/chart_notes.dart';
import 'package:bruig/plugin_system/canvas/render/label_placer.dart';

// chart_differences.dart draws differences as bars: either side of a middle
// (diverging bars, a likert scale, a pyramid or butterfly), between two
// values (a dumbbell), or step by step to a total (a waterfall).

// ----------------------------------------------------------- diverging

/// paintDiverging is each value a bar from a line at nought, up or right in
/// the rise colour and down or left in the fall's: rows across, columns up,
/// or (likert) survey answers centred on the middle answer.
void paintDiverging(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, ChartWay way) {
  var d = e.data, n = d.categories.length;
  if (way == ChartWay.divergingLikert && d.series.length >= 2) {
    _likert(canvas, area, e, reveal);
    return;
  }
  var values = [for (var i = 0; i < n; i++) chartValue(e, 0, i)];
  var most = values.fold(0.0, (m, v) => v.isNaN ? m : math.max(m, v.abs()));
  if (most <= 0) return;
  if (way == ChartWay.divergingColumns) {
    _divergingColumns(canvas, area, e, reveal, values, most);
  } else {
    _divergingRows(canvas, area, e, reveal, values, most);
  }
}

/// _divergingColumns is the values as columns up and down from a line
/// across the middle.
void _divergingColumns(ui.Canvas canvas, Rect area, ChartElement e,
    double reveal, List<double> values, double most) {
  var d = e.data, n = d.categories.length, fs = e.valueSpec.fontSize;
  var labelH = e.showXLabels ? e.labelSpec.fontSize * 1.8 : 0.0;
  var plot = Rect.fromLTRB(
      area.left, area.top + fs * 1.4, area.right, area.bottom - labelH);
  var mid = plot.center.dy, half = plot.height / 2 - fs * 1.2;
  var slot = plot.width / n, bw = slot * e.barShare;
  for (var i = 0; i < n; i++) {
    var v = values[i];
    if (v.isNaN) continue;
    var p = sliceProgress(e, reveal, i, n);
    if (p.gone) continue;
    var h = v / most * half * p.size;
    var r = Rect.fromLTWH(plot.left + slot * i + (slot - bw) / 2,
        math.min(mid, mid - h), bw, h.abs());
    var c = p.tint(itemColour(e, i, v >= 0 ? e.riseColor : e.fallColor));
    notePart(ChartPartKind.mark, r, series: 0, index: i);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            r, Radius.circular(math.min(e.barRadius, bw / 2))),
        Paint()..color = c);
    if (e.showValues && p.size > 0.9) {
      ChartWords.write(
          canvas,
          "${v > 0 ? "+" : ""}${e.words.format(v)}",
          e.words.figure(TextAlignSpec.center),
          Rect.fromCenter(
              center: Offset(
                  r.center.dx, v >= 0 ? r.top - fs * 0.7 : r.bottom + fs * 0.7),
              width: slot,
              height: fs * 1.4));
    }
    if (e.showXLabels && (n <= 16 || i % (n ~/ 8) == 0)) {
      ChartWords.write(
          canvas,
          d.categories[i],
          e.words.label(TextAlignSpec.center),
          Rect.fromLTWH(
              plot.left + slot * i - slot, plot.bottom, slot * 3, labelH));
    }
  }
  canvas.drawLine(
      Offset(plot.left, mid),
      Offset(plot.right, mid),
      Paint()
        ..color = e.axisColor
        ..strokeWidth = 1.2);
}

/// _divergingRows is the values as rows either side of a line at nought,
/// each name on the far side of it.
void _divergingRows(ui.Canvas canvas, Rect area, ChartElement e, double reveal,
    List<double> values, double most) {
  var d = e.data, n = d.categories.length, fs = e.valueSpec.fontSize;
  var rowH = area.height / n;
  var bh = rowH * e.barShare;
  var nameW = e.words.nameRoom(d.categories, area.width * 0.3);
  var valueW = e.showValues ? fs * 3.2 : 0.0;
  var zero = area.center.dx;
  var half = area.width / 2 - math.max(nameW, valueW) - 4;
  if (half < 10) half = area.width / 2 - 4;
  for (var i = 0; i < n; i++) {
    var v = values[i];
    if (v.isNaN) continue;
    var p = sliceProgress(e, reveal, i, n);
    if (p.gone) continue;
    var w = v / most * half * p.size;
    var y = area.top + rowH * i + (rowH - bh) / 2;
    var r = Rect.fromLTWH(math.min(zero, zero + w), y, w.abs(), bh);
    var c = p.tint(itemColour(e, i, v >= 0 ? e.riseColor : e.fallColor));
    notePart(ChartPartKind.mark, r, series: 0, index: i);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            r, Radius.circular(math.min(e.barRadius, bh / 2))),
        Paint()..color = c);
    if (e.showXLabels) {
      var box = v >= 0
          ? Rect.fromLTRB(area.left, y, zero - 6, y + bh)
          : Rect.fromLTRB(zero + 6, y, area.right, y + bh);
      ChartWords.write(
          canvas,
          d.categories[i],
          e.words.label(v >= 0 ? TextAlignSpec.right : TextAlignSpec.left),
          box);
    }
    if (e.showValues && p.size > 0.9) {
      var box = v >= 0
          ? Rect.fromLTWH(r.right + 4, y, valueW, bh)
          : Rect.fromLTWH(r.left - 4 - valueW, y, valueW, bh);
      ChartWords.write(
          canvas,
          "${v > 0 ? "+" : ""}${e.words.format(v)}",
          e.words.figure(v >= 0 ? TextAlignSpec.left : TextAlignSpec.right),
          box);
    }
  }
  canvas.drawLine(
      Offset(zero, area.top),
      Offset(zero, area.bottom),
      Paint()
        ..color = e.axisColor
        ..strokeWidth = 1.4);
}

/// _likert is survey answers (series, least to most agreeing), centred.
void _likert(ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var d = e.data, n = d.categories.length, k = d.series.length;
  var nameW = e.words.nameRoom(d.categories, area.width * 0.35);
  var plot =
      Rect.fromLTRB(area.left + nameW, area.top, area.right, area.bottom);
  var rowH = plot.height / n, bh = rowH * 0.66;
  var centre = plot.center.dx;
  // Disagree is the fall colour, agree the rise, the middle a quiet grey.
  Color answer(int s) {
    if (k.isOdd && s == k ~/ 2) return e.words.quiet(0.35);
    var f = s < k / 2 ? 1 - s / (k / 2) : (s - (k - 1) / 2) / (k / 2);
    var base = s < k / 2 ? e.fallColor : e.riseColor;
    return base.withValues(alpha: 0.45 + 0.55 * f.clamp(0.0, 1.0));
  }

  // Scaled so the longer side of any row fits its half.
  var widest = 0.0;
  for (var i = 0; i < n; i++) {
    var vals = [
      for (var s = 0; s < k; s++)
        chartValue(e, s, i).isNaN ? 0.0 : chartValue(e, s, i).abs()
    ];
    var left = 0.0, right = 0.0;
    for (var s = 0; s < k; s++) {
      var share = k.isOdd && s == k ~/ 2 ? vals[s] / 2 : vals[s];
      if (s < k / 2) left += share;
      if (s >= (k - 1) / 2) right += share;
    }
    widest = math.max(widest, math.max(left, right));
  }
  if (widest <= 0) return;
  var scale = (plot.width / 2 - 2) / widest;
  for (var i = 0; i < n; i++) {
    var p = sliceProgress(e, reveal, i, n);
    if (p.gone) continue;
    var vals = [
      for (var s = 0; s < k; s++)
        chartValue(e, s, i).isNaN ? 0.0 : chartValue(e, s, i).abs()
    ];
    var left = 0.0;
    for (var s = 0; s < k ~/ 2; s++) {
      left += vals[s];
    }
    if (k.isOdd) left += vals[k ~/ 2] / 2;
    var x = centre - left * scale * p.size;
    var y = plot.top + rowH * i + (rowH - bh) / 2;
    for (var s = 0; s < k; s++) {
      var w = vals[s] * scale * p.size;
      var r = Rect.fromLTWH(x, y, w, bh);
      var c = p.tint(answer(s));
      notePart(ChartPartKind.mark, r, series: s, index: i);
      canvas.drawRect(r, Paint()..color = c);
      if (e.showValues && w > e.valueSpec.fontSize * 2.4) {
        ChartWords.write(
            canvas,
            e.words.format(vals[s], s),
            e.words
                .figure(TextAlignSpec.center)
                .copyWith(color: inkOn(c.withValues(alpha: 1))),
            r);
      }
      x += w;
    }
    if (e.showXLabels) {
      ChartWords.write(
          canvas,
          d.categories[i],
          e.words.label(TextAlignSpec.right),
          Rect.fromLTRB(area.left, y, plot.left - 6, y + bh));
    }
  }
  canvas.drawLine(
      Offset(centre, plot.top),
      Offset(centre, plot.bottom),
      Paint()
        ..color = e.axisColor
        ..strokeWidth = 1);
}

// ------------------------------------------------------------ dumbbell

/// paintDumbbell is each row's two values joined on one scale: two dots on a
/// line (the gap), an arrow from the first to the second, or a range ending
/// in a tick; the series named once over the first row.
void paintDumbbell(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, ChartWay way) {
  var d = e.data, n = d.categories.length;
  if (d.series.length < 2) return;
  var all = [
    for (var i = 0; i < n; i++) ...[chartValue(e, 0, i), chartValue(e, 1, i)]
  ].where((v) => !v.isNaN).toList();
  if (all.isEmpty) return;
  var (lo, hi) =
      chartPadded(all.reduce(math.min), all.reduce(math.max), 0.08, plus: 1e-9);
  var fs = e.labelSpec.fontSize;
  var head = fs * 1.6;
  var nameW = e.words.nameRoom(d.categories, area.width * 0.3);
  var plot = Rect.fromLTRB(
      area.left + nameW, area.top + head, area.right - 6, area.bottom);
  double x(double v) => plot.left + chartAlong(v, lo, hi) * plot.width;
  var rowH = plot.height / n;
  var dot = math.min(rowH * 0.22, 9.0);
  if (n > 0 && !chartValue(e, 0, 0).isNaN && !chartValue(e, 1, 0).isNaN) {
    _dumbbellKey(canvas, area, e, x, head);
  }
  for (var i = 0; i < n; i++) {
    var v0 = chartValue(e, 0, i), v1 = chartValue(e, 1, i);
    if (v0.isNaN || v1.isNaN) continue;
    var p = sliceProgress(e, reveal, i, n);
    if (p.gone) continue;
    var y = plot.top + rowH * (i + 0.5);
    var x0 = x(v0), x1 = x0 + (x(v1) - x0) * p.size;
    var lit = e.reading.colourAt(i);
    notePart(
        ChartPartKind.mark,
        Rect.fromLTRB(
            math.min(x0, x1) - dot, y - dot, math.max(x0, x1) + dot, y + dot),
        series: 1,
        index: i);
    if (e.showXLabels) {
      ChartWords.write(
          canvas,
          d.categories[i],
          e.words.label(TextAlignSpec.right),
          Rect.fromLTRB(area.left, y - rowH / 2, plot.left - 6, y + rowH / 2));
    }
    _dumbbellMark(canvas, e, way, p, x0, x1, y, dot, lit, rising: v1 >= v0);
    if (e.showValues && p.size > 0.9) {
      var right = x1 >= x0;
      ChartWords.write(
          canvas,
          e.words.format(v1, 1),
          e.words.figure(right ? TextAlignSpec.left : TextAlignSpec.right),
          right
              ? Rect.fromLTWH(
                  x1 + dot + 3, y - rowH / 2, e.valueSpec.fontSize * 4, rowH)
              : Rect.fromLTWH(x1 - dot - 3 - e.valueSpec.fontSize * 4,
                  y - rowH / 2, e.valueSpec.fontSize * 4, rowH));
    }
  }
}

/// _dumbbellKey writes the two series' names once, over the first row at
/// its two dots, kept apart where the dots are close (the shared label
/// rule): over its dot, else the side away from the other's.
void _dumbbellKey(ui.Canvas canvas, Rect area, ChartElement e,
    double Function(double) x, double head) {
  var d = e.data, fs = e.labelSpec.fontSize;
  var a = d.series[0].color, b = d.series[1].color;
  var placer = LabelPlacer(Rect.fromLTWH(area.left, area.top, area.width, head),
      gap: fs * 0.6);
  for (var (k, colour) in [(0, a), (1, b)]) {
    var spec = e.words.label(TextAlignSpec.center).copyWith(color: colour);
    var size = labelSize(d.series[k].name, spec);
    var cx = x(chartValue(e, k, 0)), cy = area.top + head / 2;
    Rect box(double left) =>
        Rect.fromLTWH(left, cy - size.height / 2, size.width, size.height);
    // Over its dot; else the side away from the other's.
    var away = chartValue(e, k, 0) < chartValue(e, 1 - k, 0);
    var at = placer.place([
      box(cx - size.width / 2),
      box(away ? cx - size.width : cx),
      box(away ? cx : cx - size.width),
      box(away ? area.left : area.right - size.width),
    ]);
    if (at != null) {
      ChartWords.write(canvas, d.series[k].name, spec, at.inflate(1));
    }
  }
}

/// _dumbbellMark is one row's pair from [x0] to [x1] at [y]: an arrow from
/// the first to the second in the rise or fall colour, a pale range ending
/// in a tick, or (the gap) two dots on a quiet line. [lit] is a highlight's
/// colour; [rising] whether the second value is the larger.
void _dumbbellMark(ui.Canvas canvas, ChartElement e, ChartWay way,
    SliceProgress p, double x0, double x1, double y, double dot, Color? lit,
    {required bool rising}) {
  var a = e.data.series[0].color, b = e.data.series[1].color;
  if (way == ChartWay.dumbbellArrows) {
    var c = p.tint(lit ?? (rising ? e.riseColor : e.fallColor));
    var paint = Paint()
      ..color = c
      ..strokeWidth = math.max(2, dot * 0.45)
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(x0, y), Offset(x1, y), paint);
    var dir = x1 >= x0 ? 1.0 : -1.0;
    // A filled head reaching a little past the end, back to 1.4 dots
    // behind it and 0.8 either side.
    paintArrowHead(
        canvas,
        Offset(x1 + dir * dot * 0.4, y),
        dir > 0 ? math.pi : 0,
        dot * math.sqrt(1.4 * 1.4 + 0.8 * 0.8),
        math.atan2(0.8, 1.4),
        Paint()..color = c,
        filled: true);
    return;
  }
  if (way == ChartWay.dumbbellRange) {
    var r = Rect.fromLTRB(
        math.min(x0, x1), y - dot * 0.7, math.max(x0, x1), y + dot * 0.7);
    canvas.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(dot * 0.7)),
        Paint()..color = p.tint(lit ?? a.withValues(alpha: 0.35)));
    canvas.drawLine(
        Offset(x1, y - dot * 1.1),
        Offset(x1, y + dot * 1.1),
        Paint()
          ..color = p.tint(lit ?? b)
          ..strokeWidth = 2.5);
    return;
  }
  canvas.drawLine(
      Offset(x0, y),
      Offset(x1, y),
      Paint()
        ..color = p.tint(e.words.quiet(0.35))
        ..strokeWidth = math.max(2, dot * 0.5)
        ..strokeCap = StrokeCap.round);
  canvas.drawCircle(Offset(x0, y), dot,
      Paint()..color = p.tint(lit?.withValues(alpha: 0.5) ?? a));
  canvas.drawCircle(Offset(x1, y), dot, Paint()..color = p.tint(lit ?? b));
}

// ----------------------------------------------------------- waterfall

/// _isTotal is whether step [name] is a running total ("Total", "End").
bool _isTotal(String name) =>
    RegExp(r"total|^end$|^start$|balance", caseSensitive: false)
        .hasMatch(name.trim());

/// _Step is one step of a waterfall: its name, where it runs from and to,
/// whether it is a running total, and the category it stands for (-1 for
/// the end it adds), whose highlight and part it takes.
class _Step {
  final String name;
  final double from, to;
  final bool total;
  final int category;
  const _Step(this.name, this.from, this.to, this.total, this.category);
}

/// paintWaterfall is the steps from a start to a total: each change a bar
/// from the running total before it, up in the rise colour and down in the
/// fall's, the totals whole in a quiet ink; across the page as a bridge, or
/// down it.
void paintWaterfall(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, ChartWay way) {
  var w = _Waterfall.of(e);
  if (w == null) return;
  if (way == ChartWay.waterfallDown) {
    w.down(canvas, area, reveal);
  } else {
    w.bridge(canvas, area, reveal);
  }
}

/// _Waterfall is a waterfall's steps and the span of values they reach.
class _Waterfall {
  final ChartElement e;
  final List<_Step> steps;
  final double lo, hi;
  _Waterfall(this.e, this.steps, this.lo, this.hi);

  /// of is [e]'s steps: the first is where it starts, a total-named one is
  /// the running total, and the end is added when it isn't there. An empty
  /// row is no step. Null where there is nothing to draw.
  static _Waterfall? of(ChartElement e) {
    var d = e.data;
    var steps = <_Step>[];
    var acc = 0.0;
    for (var i = 0; i < d.categories.length; i++) {
      var v = chartValue(e, 0, i);
      if (v.isNaN) continue;
      var name = d.categories[i];
      if (steps.isEmpty) {
        steps.add(_Step(name, 0, v, true, i));
        acc = v;
      } else if (_isTotal(name)) {
        steps.add(_Step(name, 0, acc, true, i));
      } else {
        steps.add(_Step(name, acc, acc + v, false, i));
        acc += v;
      }
    }
    if (steps.isEmpty) return null;
    if (!steps.last.total) steps.add(_Step("End", 0, acc, true, -1));
    var lo = 0.0, hi = 0.0;
    for (var s in steps) {
      lo = math.min(lo, math.min(s.from, s.to));
      hi = math.max(hi, math.max(s.from, s.to));
    }
    if (hi - lo <= 0) return null;
    return _Waterfall(e, steps, lo, hi);
  }

  Color colourOf(_Step s) {
    var c = s.total
        ? e.words.quiet(0.55)
        : (s.to >= s.from ? e.riseColor : e.fallColor);
    return s.category >= 0 ? itemColour(e, s.category, c) : c;
  }

  /// says is what step [s] writes: a total's value, else its change.
  String says(_Step s) {
    if (s.total) return e.words.format(s.to);
    var ch = s.to - s.from;
    return "${ch >= 0 ? "+" : "−"}${e.words.format(ch.abs())}";
  }

  /// down is the steps as rows down the page, names at the left.
  void down(ui.Canvas canvas, Rect area, double reveal) {
    var n = steps.length, fs = e.valueSpec.fontSize;
    var nameW = e.words.nameRoom(steps.map((s) => s.name), area.width * 0.3);
    var plot = Rect.fromLTRB(
        area.left + nameW, area.top, area.right - fs * 3.5, area.bottom);
    double x(double v) => plot.left + (v - lo) / (hi - lo) * plot.width;
    var rowH = plot.height / n, bh = rowH * e.barShare;
    for (var i = 0; i < n; i++) {
      var p = sliceProgress(e, reveal, i, n);
      if (p.gone) continue;
      var s = steps[i];
      var y = plot.top + rowH * i + (rowH - bh) / 2;
      var a = x(math.min(s.from, s.to)), b = x(math.max(s.from, s.to));
      var r = Rect.fromLTWH(a, y, (b - a) * p.size, bh);
      notePart(ChartPartKind.mark, r, series: 0, index: s.category);
      canvas.drawRect(r, Paint()..color = p.tint(colourOf(s)));
      if (e.showXLabels) {
        ChartWords.write(canvas, s.name, e.words.label(TextAlignSpec.right),
            Rect.fromLTRB(area.left, y, plot.left - 6, y + bh));
      }
      if (e.showValues && p.size > 0.9) {
        ChartWords.write(canvas, says(s), e.words.figure(TextAlignSpec.left),
            Rect.fromLTWH(r.right + 4, y, fs * 3.4, bh));
      }
    }
  }

  /// bridge is the steps as columns across, each joined to the next at the
  /// level it ends: down steps hang from their top, the rest stand on their
  /// bottom.
  void bridge(ui.Canvas canvas, Rect area, double reveal) {
    var n = steps.length, fs = e.valueSpec.fontSize;
    var labelH = e.showXLabels ? e.labelSpec.fontSize * 1.8 : 0.0;
    var plot = Rect.fromLTRB(
        area.left, area.top + fs * 1.5, area.right, area.bottom - labelH);
    double y(double v) => plot.bottom - (v - lo) / (hi - lo) * plot.height;
    var slot = plot.width / n, bw = slot * e.barShare;
    var connector = Paint()
      ..color = e.words.quiet(0.45)
      ..strokeWidth = 1;
    for (var i = 0; i < n; i++) {
      var p = sliceProgress(e, reveal, i, n);
      if (p.gone) continue;
      var s = steps[i];
      var x = plot.left + slot * i + (slot - bw) / 2;
      var top = y(math.max(s.from, s.to)), bottom = y(math.min(s.from, s.to));
      var grow = (bottom - top) * p.size;
      var r = s.to >= s.from || s.total
          ? Rect.fromLTRB(x, bottom - grow, x + bw, bottom)
          : Rect.fromLTRB(x, top, x + bw, top + grow);
      notePart(ChartPartKind.mark, r, series: 0, index: s.category);
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              r, Radius.circular(math.min(e.barRadius, bw / 4))),
          Paint()..color = p.tint(colourOf(s)));
      if (p.size > 0.95 && i < n - 1) {
        var level = y(s.to);
        canvas.drawLine(
            Offset(x + bw, level), Offset(x + slot, level), connector);
      }
      if (e.showValues && p.size > 0.9) {
        ChartWords.write(
            canvas,
            says(s),
            e.words.figure(TextAlignSpec.center),
            Rect.fromCenter(
                center: Offset(x + bw / 2, top - fs * 0.8),
                width: slot * 1.2,
                height: fs * 1.4));
      }
      if (e.showXLabels) {
        ChartWords.write(canvas, s.name, e.words.label(TextAlignSpec.center),
            Rect.fromLTWH(x - (slot - bw) / 2, plot.bottom + 2, slot, labelH));
      }
    }
    canvas.drawLine(
        Offset(plot.left, y(0)),
        Offset(plot.right, y(0)),
        Paint()
          ..color = e.axisColor
          ..strokeWidth = 1);
  }
}

// ------------------------------------------------------------- pyramid

/// paintPyramid is two series either side of the names down the middle, a
/// row a category: touching bars (a population pyramid), or spaced bars with
/// their values (a butterfly).
void paintPyramid(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, ChartWay way) {
  var d = e.data, n = d.categories.length;
  if (d.series.length < 2) return;
  var butterfly = way == ChartWay.pyramidButterfly;
  var fs = e.labelSpec.fontSize;
  var headH = fs * 1.8;
  var mid = e.showXLabels
      ? e.words.nameRoom(d.categories, area.width * 0.3) + fs
      : fs * 0.6;
  var valueW = butterfly && e.showValues ? e.valueSpec.fontSize * 3 : 0.0;
  var most = 0.0;
  for (var i = 0; i < n; i++) {
    for (var s = 0; s < 2; s++) {
      var v = chartValue(e, s, i);
      if (!v.isNaN) most = math.max(most, v.abs());
    }
  }
  if (most <= 0) return;
  var plot =
      Rect.fromLTRB(area.left, area.top + headH, area.right, area.bottom);
  var half = (plot.width - mid) / 2 - valueW;
  var cx = plot.center.dx;
  var rowH = plot.height / n;
  var bh = butterfly ? rowH * e.barShare : rowH * 0.96;
  for (var s = 0; s < 2; s++) {
    ChartWords.write(
        canvas,
        d.series[s].name,
        e.words
            .label(s == 0 ? TextAlignSpec.right : TextAlignSpec.left)
            .copyWith(color: d.series[s].color, weight: 700),
        s == 0
            ? Rect.fromLTWH(
                area.left, area.top, cx - mid / 2 - area.left, headH)
            : Rect.fromLTWH(
                cx + mid / 2, area.top, area.right - cx - mid / 2, headH));
  }
  for (var i = 0; i < n; i++) {
    var p = sliceProgress(e, reveal, i, n);
    if (p.gone) continue;
    var y = plot.top + rowH * i + (rowH - bh) / 2;
    for (var s = 0; s < 2; s++) {
      var v = chartValue(e, s, i);
      if (v.isNaN) continue;
      var w = v.abs() / most * half * p.size;
      var r = s == 0
          ? Rect.fromLTWH(cx - mid / 2 - w, y, w, bh)
          : Rect.fromLTWH(cx + mid / 2, y, w, bh);
      notePart(ChartPartKind.mark, r, series: s, index: i);
      canvas.drawRRect(
          RRect.fromRectAndRadius(r,
              Radius.circular(butterfly ? math.min(e.barRadius, bh / 2) : 0)),
          Paint()..color = p.tint(itemColour(e, i, d.series[s].color)));
      if (butterfly && e.showValues && p.size > 0.9) {
        ChartWords.write(
            canvas,
            e.words.format(v, s),
            e.words.figure(s == 0 ? TextAlignSpec.right : TextAlignSpec.left),
            s == 0
                ? Rect.fromLTWH(r.left - valueW - 3, y, valueW, bh)
                : Rect.fromLTWH(r.right + 3, y, valueW, bh));
      }
    }
    if (e.showXLabels) {
      ChartWords.write(
          canvas,
          d.categories[i],
          e.words.label(TextAlignSpec.center),
          Rect.fromLTWH(cx - mid / 2, y, mid, bh));
    }
  }
}
