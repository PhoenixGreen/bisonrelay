export 'package:bruig/plugin_system/canvas/model/tile_maps.dart';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/chart_analysis.dart';
import 'package:bruig/plugin_system/canvas/render/chart_common.dart';
import 'package:bruig/plugin_system/canvas/render/chart_notes.dart';
import 'package:bruig/plugin_system/canvas/model/tile_maps.dart';
import 'package:bruig/plugin_system/canvas/model/world_map.dart';
import 'package:bruig/plugin_system/canvas/render/label_placer.dart';
import 'package:bruig/plugin_system/canvas/render/paint_util.dart';
import 'package:flutter/painting.dart';

// chart_extra.dart draws diverging bars, dumbbell, waterfall, heatmap, big
// number, dot spread, parliament, tile map and pyramid. Like the infographic
// kinds they have no axes, arrive an item at a time (sliceProgress), take a
// highlight's colour, and note their marks. Each way is a ChartWay.

void paintExtra(ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  if (e.data.series.isEmpty || e.data.categories.isEmpty) return;
  var way = e.way;
  switch (e.type) {
    case ChartType.diverging:
      _diverging(canvas, area, e, reveal, way!);
    case ChartType.dumbbell:
      _dumbbell(canvas, area, e, reveal, way!);
    case ChartType.waterfall:
      _waterfall(canvas, area, e, reveal, way!);
    case ChartType.heatmap:
      _heatmap(canvas, area, e, reveal, way!);
    case ChartType.bigNumber:
      _bigNumber(canvas, area, e, reveal, way!);
    case ChartType.beeswarm:
      _beeswarm(canvas, area, e, reveal, way!);
    case ChartType.parliament:
      _parliament(canvas, area, e, reveal, way!);
    case ChartType.tileMap:
      _tileMap(canvas, area, e, reveal, way!);
    case ChartType.pyramid:
      _pyramid(canvas, area, e, reveal, way!);
    default:
      paintAnalysis(canvas, area, e, reveal);
  }
}

// ------------------------------------------------------------ shared bits

/// _col is item [i]'s highlight or colour-by colour if it has one, else [or].
Color _col(ChartElement e, int i, Color or) => e.reading.colourAt(i) ?? or;

TextSpec _lab(ChartElement e, TextAlignSpec align, [double? size]) =>
    e.labelSpec.copyWith(
        align: align,
        verticalAlign: VerticalAlignSpec.middle,
        fontSize: size ?? e.labelSpec.fontSize);

TextSpec _fig(ChartElement e, TextAlignSpec align, [double? size]) =>
    e.valueSpec.copyWith(
        align: align,
        verticalAlign: VerticalAlignSpec.middle,
        fontSize: size ?? e.valueSpec.fontSize);

void _say(ui.Canvas canvas, String s, TextSpec spec, Rect box) {
  if (s.isEmpty || box.width <= 1 || box.height <= 1) return;
  paintTextInBox(canvas, s, spec, box);
}

double _width(String s, TextSpec spec) =>
    s.isEmpty ? 0 : layoutText(s, spec, maxWidth: double.infinity).width;

String _num(ChartElement e, double v, [int s = 0]) => formatSeries(e, s, v);

Color _ink(Color fill) => fill.computeLuminance() > 0.45
    ? const Color(0xFF1B1B1B)
    : const Color(0xFFFFFFFF);

/// _quiet is a muted ink for connectors and tracks, from the labels'.
Color _quiet(ChartElement e, [double a = 0.3]) =>
    e.labelSpec.color.withValues(alpha: a);

Color _shade(Color lo, Color hi, double f) =>
    Color.lerp(lo, hi, f.clamp(0.0, 1.0)) ?? hi;

/// _nameRoom is how wide the widest of [names] is written, capped.
double _nameRoom(ChartElement e, Iterable<String> names, double cap) {
  if (!e.showXLabels) return 0;
  var spec = _lab(e, TextAlignSpec.right);
  var w = 0.0;
  for (var n in names) {
    w = math.max(w, _width(n, spec));
  }
  return math.min(cap, w + spec.fontSize * 0.6);
}

// ------------------------------------------------------------ diverging

void _diverging(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, ChartWay way) {
  var d = e.data, n = d.categories.length;
  if (way == ChartWay.divergingLikert && d.series.length >= 2) {
    _likert(canvas, area, e, reveal);
    return;
  }
  var values = [for (var i = 0; i < n; i++) chartValue(e, 0, i)];
  var most = values.fold(0.0, (m, v) => v.isNaN ? m : math.max(m, v.abs()));
  if (most <= 0) return;
  var fs = e.valueSpec.fontSize;
  if (way == ChartWay.divergingColumns) {
    var labelH = e.showXLabels ? e.labelSpec.fontSize * 1.8 : 0.0;
    var plot = Rect.fromLTRB(
        area.left, area.top + fs * 1.4, area.right, area.bottom - labelH);
    var mid = plot.center.dy, half = plot.height / 2 - fs * 1.2;
    var slot = plot.width / n, bw = slot * (1 - e.barGap.clamp(0.0, 0.9));
    for (var i = 0; i < n; i++) {
      var v = values[i];
      if (v.isNaN) continue;
      var p = sliceProgress(e, reveal, i, n);
      if (p.gone) continue;
      var h = v / most * half * p.size;
      var r = Rect.fromLTWH(plot.left + slot * i + (slot - bw) / 2,
          math.min(mid, mid - h), bw, h.abs());
      var c = p.tint(_col(e, i, v >= 0 ? e.riseColor : e.fallColor));
      notePart(ChartPartKind.mark, r, series: 0, index: i);
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              r, Radius.circular(math.min(e.barRadius, bw / 2))),
          Paint()..color = c);
      if (e.showValues && p.size > 0.9) {
        _say(
            canvas,
            "${v > 0 ? "+" : ""}${_num(e, v)}",
            _fig(e, TextAlignSpec.center),
            Rect.fromCenter(
                center: Offset(r.center.dx,
                    v >= 0 ? r.top - fs * 0.7 : r.bottom + fs * 0.7),
                width: slot,
                height: fs * 1.4));
      }
      if (e.showXLabels && (n <= 16 || i % (n ~/ 8) == 0)) {
        _say(
            canvas,
            d.categories[i],
            _lab(e, TextAlignSpec.center),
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
    return;
  }
  // Bars either side of a line at zero; each name on the far side of it.
  var rowH = area.height / n;
  var bh = rowH * (1 - e.barGap.clamp(0.0, 0.9));
  var nameW = _nameRoom(e, d.categories, area.width * 0.3);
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
    var c = p.tint(_col(e, i, v >= 0 ? e.riseColor : e.fallColor));
    notePart(ChartPartKind.mark, r, series: 0, index: i);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            r, Radius.circular(math.min(e.barRadius, bh / 2))),
        Paint()..color = c);
    if (e.showXLabels) {
      var box = v >= 0
          ? Rect.fromLTRB(area.left, y, zero - 6, y + bh)
          : Rect.fromLTRB(zero + 6, y, area.right, y + bh);
      _say(canvas, d.categories[i],
          _lab(e, v >= 0 ? TextAlignSpec.right : TextAlignSpec.left), box);
    }
    if (e.showValues && p.size > 0.9) {
      var box = v >= 0
          ? Rect.fromLTWH(r.right + 4, y, valueW, bh)
          : Rect.fromLTWH(r.left - 4 - valueW, y, valueW, bh);
      _say(canvas, "${v > 0 ? "+" : ""}${_num(e, v)}",
          _fig(e, v >= 0 ? TextAlignSpec.left : TextAlignSpec.right), box);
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
  var nameW = _nameRoom(e, d.categories, area.width * 0.35);
  var plot =
      Rect.fromLTRB(area.left + nameW, area.top, area.right, area.bottom);
  var rowH = plot.height / n, bh = rowH * 0.66;
  var centre = plot.center.dx;
  // Disagree is the fall colour, agree the rise, the middle a quiet grey.
  Color answer(int s) {
    if (k.isOdd && s == k ~/ 2) return _quiet(e, 0.35);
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
        _say(
            canvas,
            _num(e, vals[s], s),
            _fig(e, TextAlignSpec.center)
                .copyWith(color: _ink(c.withValues(alpha: 1))),
            r);
      }
      x += w;
    }
    if (e.showXLabels) {
      _say(canvas, d.categories[i], _lab(e, TextAlignSpec.right),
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

void _dumbbell(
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
  var nameW = _nameRoom(e, d.categories, area.width * 0.3);
  var plot = Rect.fromLTRB(
      area.left + nameW, area.top + head, area.right - 6, area.bottom);
  double x(double v) => plot.left + chartAlong(v, lo, hi) * plot.width;
  var rowH = plot.height / n;
  var dot = math.min(rowH * 0.22, 9.0);
  var a = d.series[0].color, b = d.series[1].color;
  // The key, once, over the first row at its two dots, kept apart where the
  // dots are close (the shared label rule).
  if (n > 0 && !chartValue(e, 0, 0).isNaN && !chartValue(e, 1, 0).isNaN) {
    var placer = LabelPlacer(
        Rect.fromLTWH(area.left, area.top, area.width, head),
        gap: fs * 0.6);
    for (var (k, colour) in [(0, a), (1, b)]) {
      var spec = _lab(e, TextAlignSpec.center).copyWith(color: colour);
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
      if (at != null) _say(canvas, d.series[k].name, spec, at.inflate(1));
    }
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
      _say(canvas, d.categories[i], _lab(e, TextAlignSpec.right),
          Rect.fromLTRB(area.left, y - rowH / 2, plot.left - 6, y + rowH / 2));
    }
    switch (way) {
      case ChartWay.dumbbellArrows:
        var c = p.tint(lit ?? (v1 >= v0 ? e.riseColor : e.fallColor));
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
      case ChartWay.dumbbellRange:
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
      default:
        canvas.drawLine(
            Offset(x0, y),
            Offset(x1, y),
            Paint()
              ..color = p.tint(_quiet(e, 0.35))
              ..strokeWidth = math.max(2, dot * 0.5)
              ..strokeCap = StrokeCap.round);
        canvas.drawCircle(Offset(x0, y), dot,
            Paint()..color = p.tint(lit?.withValues(alpha: 0.5) ?? a));
        canvas.drawCircle(
            Offset(x1, y), dot, Paint()..color = p.tint(lit ?? b));
    }
    if (e.showValues && p.size > 0.9) {
      var right = x1 >= x0;
      _say(
          canvas,
          _num(e, v1, 1),
          _fig(e, right ? TextAlignSpec.left : TextAlignSpec.right),
          right
              ? Rect.fromLTWH(
                  x1 + dot + 3, y - rowH / 2, e.valueSpec.fontSize * 4, rowH)
              : Rect.fromLTWH(x1 - dot - 3 - e.valueSpec.fontSize * 4,
                  y - rowH / 2, e.valueSpec.fontSize * 4, rowH));
    }
  }
}

// ------------------------------------------------------------ waterfall

/// _isTotal is whether step [name] is a running total ("Total", "End").
bool _isTotal(String name) =>
    RegExp(r"total|^end$|^start$|balance", caseSensitive: false)
        .hasMatch(name.trim());

void _waterfall(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, ChartWay way) {
  var d = e.data;
  // The steps: the first is where it starts, a total-named one is the
  // running total, and the end is added when it isn't there.
  var steps = <(String, double, double, bool)>[]; // name, from, to, total
  var acc = 0.0;
  for (var i = 0; i < d.categories.length; i++) {
    var v = chartValue(e, 0, i);
    if (v.isNaN) continue;
    var name = d.categories[i];
    if (steps.isEmpty) {
      steps.add((name, 0, v, true));
      acc = v;
    } else if (_isTotal(name)) {
      steps.add((name, 0, acc, true));
    } else {
      steps.add((name, acc, acc + v, false));
      acc += v;
    }
  }
  if (steps.isEmpty) return;
  if (!steps.last.$4) steps.add(("End", 0, acc, true));
  var lo = 0.0, hi = 0.0;
  for (var s in steps) {
    lo = math.min(lo, math.min(s.$2, s.$3));
    hi = math.max(hi, math.max(s.$2, s.$3));
  }
  if (hi - lo <= 0) return;
  var n = steps.length, fs = e.valueSpec.fontSize;
  var totalColour = _quiet(e, 0.55);
  Color colourOf(int i) {
    var s = steps[i];
    var c = s.$4 ? totalColour : (s.$3 >= s.$2 ? e.riseColor : e.fallColor);
    return i < d.categories.length ? _col(e, i, c) : c;
  }

  String says(int i) {
    var s = steps[i];
    if (s.$4) return _num(e, s.$3);
    var ch = s.$3 - s.$2;
    return "${ch >= 0 ? "+" : "−"}${_num(e, ch.abs())}";
  }

  if (way == ChartWay.waterfallDown) {
    var nameW = _nameRoom(e, steps.map((s) => s.$1), area.width * 0.3);
    var plot = Rect.fromLTRB(
        area.left + nameW, area.top, area.right - fs * 3.5, area.bottom);
    double x(double v) => plot.left + (v - lo) / (hi - lo) * plot.width;
    var rowH = plot.height / n, bh = rowH * (1 - e.barGap.clamp(0.0, 0.9));
    for (var i = 0; i < n; i++) {
      var p = sliceProgress(e, reveal, i, n);
      if (p.gone) continue;
      var s = steps[i];
      var y = plot.top + rowH * i + (rowH - bh) / 2;
      var a = x(math.min(s.$2, s.$3)), b = x(math.max(s.$2, s.$3));
      var r = Rect.fromLTWH(a, y, (b - a) * p.size, bh);
      notePart(ChartPartKind.mark, r, series: 0, index: i);
      canvas.drawRect(r, Paint()..color = p.tint(colourOf(i)));
      if (e.showXLabels) {
        _say(canvas, s.$1, _lab(e, TextAlignSpec.right),
            Rect.fromLTRB(area.left, y, plot.left - 6, y + bh));
      }
      if (e.showValues && p.size > 0.9) {
        _say(canvas, says(i), _fig(e, TextAlignSpec.left),
            Rect.fromLTWH(r.right + 4, y, fs * 3.4, bh));
      }
    }
    return;
  }
  var labelH = e.showXLabels ? e.labelSpec.fontSize * 1.8 : 0.0;
  var plot = Rect.fromLTRB(
      area.left, area.top + fs * 1.5, area.right, area.bottom - labelH);
  double y(double v) => plot.bottom - (v - lo) / (hi - lo) * plot.height;
  var slot = plot.width / n, bw = slot * (1 - e.barGap.clamp(0.0, 0.9));
  var connector = Paint()
    ..color = _quiet(e, 0.45)
    ..strokeWidth = 1;
  for (var i = 0; i < n; i++) {
    var p = sliceProgress(e, reveal, i, n);
    if (p.gone) continue;
    var s = steps[i];
    var x = plot.left + slot * i + (slot - bw) / 2;
    var top = y(math.max(s.$2, s.$3)), bottom = y(math.min(s.$2, s.$3));
    var grow = (bottom - top) * p.size;
    // Down steps hang from their top; the rest stand on their bottom.
    var r = s.$3 >= s.$2 || s.$4
        ? Rect.fromLTRB(x, bottom - grow, x + bw, bottom)
        : Rect.fromLTRB(x, top, x + bw, top + grow);
    notePart(ChartPartKind.mark, r, series: 0, index: i);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            r, Radius.circular(math.min(e.barRadius, bw / 4))),
        Paint()..color = p.tint(colourOf(i)));
    if (p.size > 0.95 && i < n - 1) {
      var level = y(s.$3);
      canvas.drawLine(
          Offset(x + bw, level), Offset(x + slot, level), connector);
    }
    if (e.showValues && p.size > 0.9) {
      _say(
          canvas,
          says(i),
          _fig(e, TextAlignSpec.center),
          Rect.fromCenter(
              center: Offset(x + bw / 2, top - fs * 0.8),
              width: slot * 1.2,
              height: fs * 1.4));
    }
    if (e.showXLabels) {
      _say(canvas, s.$1, _lab(e, TextAlignSpec.center),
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

// ------------------------------------------------------------ heatmap

void _heatmap(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, ChartWay way) {
  var d = e.data, n = d.categories.length, k = d.series.length;
  var hiC = d.series.first.color;
  var loC = Color.lerp(
      e.ground.a > 0 ? e.ground : const Color(0xFFF4F4F4), hiC, 0.08)!;
  if (way == ChartWay.heatmapStripes) {
    var vals = [for (var i = 0; i < n; i++) chartValue(e, 0, i)];
    var ok = vals.where((v) => !v.isNaN).toList();
    if (ok.isEmpty) return;
    var mean = ok.reduce((a, b) => a + b) / ok.length;
    var spread = ok.fold(0.0, (m, v) => math.max(m, (v - mean).abs()));
    var labelH = e.showXLabels ? e.labelSpec.fontSize * 1.8 : 0.0;
    var w = area.width / n;
    for (var i = 0; i < n; i++) {
      var v = vals[i];
      if (v.isNaN) continue;
      var p = sliceProgress(e, reveal, i, n);
      if (p.gone) continue;
      var f = spread <= 0 ? 0.0 : (v - mean) / spread;
      // Cool below the average, warm above (the warming stripes).
      var c = f >= 0
          ? _shade(const Color(0xFFFBE7DE), const Color(0xFFB2182B), f)
          : _shade(const Color(0xFFDDEBF6), const Color(0xFF2166AC), -f);
      var r = Rect.fromLTWH(area.left + w * i, area.top, w + 0.6,
          (area.height - labelH) * p.size);
      notePart(ChartPartKind.mark, r, series: 0, index: i);
      canvas.drawRect(r, Paint()..color = _col(e, i, c));
    }
    if (e.showXLabels) {
      _say(
          canvas,
          d.categories.first,
          _lab(e, TextAlignSpec.left),
          Rect.fromLTWH(
              area.left, area.bottom - labelH, area.width / 2, labelH));
      _say(
          canvas,
          d.categories.last,
          _lab(e, TextAlignSpec.right),
          Rect.fromLTWH(
              area.center.dx, area.bottom - labelH, area.width / 2, labelH));
    }
    return;
  }
  var all = [
    for (var s = 0; s < k; s++)
      for (var i = 0; i < n; i++) chartValue(e, s, i)
  ].where((v) => !v.isNaN).toList();
  if (all.isEmpty) return;
  var lo = all.reduce(math.min), hi = all.reduce(math.max);
  double f(double v) => hi - lo <= 0 ? 1 : (v - lo) / (hi - lo);
  if (way == ChartWay.heatmapCalendar) {
    var rows = 7, cols = (n / rows).ceil();
    var cell = math.min(area.width / cols, area.height / rows);
    var gap = math.max(1.0, cell * 0.12);
    var left = area.left + (area.width - cell * cols) / 2;
    for (var i = 0; i < n; i++) {
      var v = chartValue(e, 0, i);
      var p = sliceProgress(e, reveal, i, n);
      if (p.gone) continue;
      var r = Rect.fromLTWH(left + (i ~/ rows) * cell,
          area.top + (i % rows) * cell, cell - gap, cell - gap);
      r = Rect.fromCenter(
          center: r.center,
          width: r.width * p.size.clamp(0.0, 1.0),
          height: r.height * p.size.clamp(0.0, 1.0));
      var c = v.isNaN ? _quiet(e, 0.08) : _shade(loC, hiC, f(v));
      notePart(ChartPartKind.mark, r, series: 0, index: i);
      canvas.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(cell * 0.18)),
          Paint()..color = p.tint(_col(e, i, c)));
    }
    return;
  }
  // A grid: a row per category, a column per series.
  var headH = e.showXLabels ? e.labelSpec.fontSize * 1.8 : 0.0;
  var nameW = _nameRoom(e, d.categories, area.width * 0.3);
  var grid = Rect.fromLTRB(
      area.left + nameW, area.top + headH, area.right, area.bottom);
  var cw = grid.width / k, ch = grid.height / n;
  var gap = math.max(1.0, math.min(cw, ch) * 0.06);
  for (var s = 0; s < k; s++) {
    if (e.showXLabels) {
      _say(canvas, d.series[s].name, _lab(e, TextAlignSpec.center),
          Rect.fromLTWH(grid.left + cw * s, area.top, cw, headH));
    }
  }
  for (var i = 0; i < n; i++) {
    var p = sliceProgress(e, reveal, i, n);
    if (p.gone) continue;
    if (e.showXLabels) {
      _say(
          canvas,
          d.categories[i],
          _lab(e, TextAlignSpec.right),
          Rect.fromLTRB(area.left, grid.top + ch * i, grid.left - 6,
              grid.top + ch * (i + 1)));
    }
    for (var s = 0; s < k; s++) {
      var v = chartValue(e, s, i);
      var r = Rect.fromLTWH(grid.left + cw * s + gap / 2,
          grid.top + ch * i + gap / 2, cw - gap, ch - gap);
      // Each cell grows in from its middle as its row arrives.
      var grown = p.size.clamp(0.0, 1.0);
      r = Rect.fromCenter(
          center: r.center, width: r.width * grown, height: r.height * grown);
      var c = v.isNaN ? _quiet(e, 0.06) : _shade(loC, hiC, f(v));
      c = p.tint(i < d.categories.length && e.reading.colourAt(i) != null
          ? e.reading.colourAt(i)!
          : c);
      notePart(ChartPartKind.mark, r, series: s, index: i);
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              r, Radius.circular(math.min(e.barRadius, ch / 3))),
          Paint()..color = c);
      if (e.showValues &&
          !v.isNaN &&
          p.size > 0.9 &&
          ch > e.valueSpec.fontSize * 1.2) {
        _say(canvas, _num(e, v, s),
            _fig(e, TextAlignSpec.center).copyWith(color: _ink(c)), r);
      }
    }
  }
}

// ------------------------------------------------------------ big number

void _bigNumber(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, ChartWay way) {
  var d = e.data, n = d.categories.length;
  var head = e.titleSpec;
  var arrived = e.animation.on ? reveal.clamp(0.0, 1.0) : 1.0;
  if (way == ChartWay.bigNumberTiles) {
    var tiles = math.min(4, n);
    var cols = tiles <= 2 ? tiles : 2, rows = (tiles / cols).ceil();
    var tw = area.width / cols, th = area.height / rows;
    for (var i = 0; i < tiles; i++) {
      var p = sliceProgress(e, reveal, i, tiles);
      if (p.gone) continue;
      var r = Rect.fromLTWH(
              area.left + tw * (i % cols), area.top + th * (i ~/ cols), tw, th)
          .deflate(4);
      notePart(ChartPartKind.mark, r, series: 0, index: i);
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              r, Radius.circular(math.min(12, e.barRadius + 4))),
          Paint()..color = p.tint(_quiet(e, 0.08)));
      var v = chartValue(e, 0, i);
      _say(canvas, d.categories[i], _lab(e, TextAlignSpec.left),
          Rect.fromLTWH(r.left + 10, r.top + 6, r.width - 20, r.height * 0.3));
      _say(
          canvas,
          v.isNaN ? "–" : _num(e, v * p.size.clamp(0.0, 1.0)),
          head.copyWith(
              align: TextAlignSpec.left,
              verticalAlign: VerticalAlignSpec.middle,
              fontSize: math.min(r.height * 0.38, r.width / 4),
              color: _col(e, i, head.color)),
          Rect.fromLTWH(r.left + 10, r.top + r.height * 0.32, r.width - 20,
              r.height * 0.5));
      if (d.series.length > 1 && !chartValue(e, 1, i).isNaN) {
        var ch = chartValue(e, 1, i);
        _say(
            canvas,
            "${ch >= 0 ? "▲" : "▼"} ${_num(e, ch.abs(), 1)}",
            _fig(e, TextAlignSpec.right)
                .copyWith(color: ch >= 0 ? e.riseColor : e.fallColor),
            Rect.fromLTWH(r.left + 10, r.bottom - r.height * 0.28, r.width - 20,
                r.height * 0.24));
      }
    }
    return;
  }
  // The latest figure, large; what it is under it.
  var last = n - 1;
  while (last > 0 && chartValue(e, 0, last).isNaN) {
    last--;
  }
  var v = chartValue(e, 0, last);
  if (v.isNaN) return;
  var spark = way == ChartWay.bigNumberSpark && n > 1;
  var delta = way == ChartWay.bigNumberDelta && n > 1;
  var numberH = area.height *
      (spark
          ? 0.42
          : delta
              ? 0.5
              : 0.62);
  var numberBox = Rect.fromLTWH(area.left, area.top, area.width, numberH);
  // It grows as it counts up, arriving.
  var size = math.min(
          numberH * 0.9, area.width / math.max(3, _num(e, v).length * 0.62)) *
      (0.5 + 0.5 * arrived);
  notePart(ChartPartKind.mark, numberBox, series: 0, index: last);
  _say(
      canvas,
      _num(e, v * arrived),
      head.copyWith(
          align: TextAlignSpec.center,
          verticalAlign: VerticalAlignSpec.middle,
          fontSize: size,
          weight: 800,
          color: _col(e, last, head.color)),
      numberBox);
  var caption =
      d.series.first.name.isNotEmpty ? d.series.first.name : d.categories[last];
  var capH = e.labelSpec.fontSize * 2;
  var y = numberBox.bottom;
  if (e.showXLabels) {
    _say(
        canvas,
        caption,
        _lab(e, TextAlignSpec.center, e.labelSpec.fontSize * 1.15),
        Rect.fromLTWH(area.left, y, area.width, capH));
    y += capH;
  }
  if (delta) {
    var prev = chartValue(e, 0, last - 1);
    if (!prev.isNaN && prev != 0) {
      var ch = v - prev, pct = ch / prev.abs() * 100;
      _say(
          canvas,
          "${ch >= 0 ? "▲" : "▼"} ${pct.abs().toStringAsFixed(1)}% on ${d.categories[last - 1]}",
          _fig(e, TextAlignSpec.center, e.valueSpec.fontSize * 1.2).copyWith(
              color: ch >= 0 ? e.riseColor : e.fallColor, weight: 700),
          Rect.fromLTWH(area.left, y, area.width, capH * 1.1));
    }
  }
  if (spark) {
    var vals = [for (var i = 0; i < n; i++) chartValue(e, 0, i)];
    var ok = vals.where((x) => !x.isNaN).toList();
    var lo = ok.reduce(math.min), hi = ok.reduce(math.max);
    var box = Rect.fromLTRB(area.left + area.width * 0.18, y + 4,
        area.right - area.width * 0.18, area.bottom - 4);
    if (box.height < 8) return;
    var pts = <Offset>[
      for (var i = 0; i < n; i++)
        if (!vals[i].isNaN)
          Offset(
              box.left + box.width * i / (n - 1),
              box.bottom -
                  (hi - lo <= 0 ? 0.5 : (vals[i] - lo) / (hi - lo)) *
                      box.height)
    ];
    // At least a line's two ends, of as many points as there are.
    var shown =
        math.min(pts.length, math.max(2, (pts.length * arrived).ceil()));
    var path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var p in pts.take(shown).skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.6, e.strokeWidth * 0.8)
          ..color = d.series.first.color);
    canvas.drawCircle(pts[shown - 1], math.max(3, e.strokeWidth * 1.2),
        Paint()..color = d.series.first.color);
  }
}

// ------------------------------------------------------------ dot spread

void _beeswarm(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, ChartWay way) {
  var d = e.data, n = d.categories.length, k = d.series.length;
  var all = [
    for (var s = 0; s < k; s++)
      for (var i = 0; i < n; i++) chartValue(e, s, i)
  ].where((v) => !v.isNaN).toList();
  if (all.isEmpty) return;
  var lo = all.reduce(math.min), hi = all.reduce(math.max);
  if (hi - lo <= 0) {
    lo -= 1;
    hi += 1;
  }
  var nameW = k > 1
      ? _nameRoom(e, d.series.map((s) => s.name), area.width * 0.25)
      : 0.0;
  var axisH = e.showYLabels ? e.labelSpec.fontSize * 1.8 : 0.0;
  // In from both edges by about a dot, so the end ones aren't cut.
  var plot = Rect.fromLTRB(
      area.left + nameW + 7, area.top, area.right - 7, area.bottom - axisH);
  double x(double v) => plot.left + chartAlong(v, lo, hi) * plot.width;
  var rowH = plot.height / k;
  var r = math.max(2.0, math.min(rowH / 9, plot.width / (n * 1.4 + 4)));
  // Small enough that the tallest pile of dots fits its row.
  for (var pass = 0; pass < 3; pass++) {
    var tallest = 1;
    for (var s = 0; s < k; s++) {
      var piles = <int, int>{};
      for (var i = 0; i < n; i++) {
        var v = chartValue(e, s, i);
        if (v.isNaN) continue;
        var b = (x(v) / (r * 2)).round();
        piles[b] = (piles[b] ?? 0) + 1;
      }
      for (var c in piles.values) {
        tallest = math.max(tallest, c);
      }
    }
    var fits = rowH / (tallest * 1.95 + 1);
    if (fits >= r) break;
    r = math.max(1.5, fits);
  }
  for (var s = 0; s < k; s++) {
    var cy = plot.top + rowH * (s + 0.5);
    if (k > 1 && e.showXLabels) {
      _say(
          canvas,
          d.series[s].name,
          _lab(e, TextAlignSpec.right),
          Rect.fromLTRB(
              area.left, cy - rowH / 2, plot.left - 6, cy + rowH / 2));
    }
    // Where each dot of a swarm sits up or down: kept by the data while
    // the row is the same, not worked out every frame.
    var swarm = way == ChartWay.beeswarmSwarm
        ? keptBy(
            d,
            "beeswarm $s",
            (plot, r, cy, n),
            () => _swarm(
                [for (var i = 0; i < n; i++) chartValue(e, s, i)], x, cy, r))
        : const <double>[];
    for (var i = 0; i < n; i++) {
      var v = chartValue(e, s, i);
      if (v.isNaN) continue;
      var p = sliceProgress(e, reveal, i, n);
      if (p.gone) continue;
      var c = p.tint(_col(
          e,
          i,
          d.series[s].color
              .withValues(alpha: way == ChartWay.beeswarmStrip ? 0.6 : 0.9)));
      var px = x(v);
      if (way == ChartWay.beeswarmBarcode) {
        var tick = Rect.fromLTWH(px - 1, cy - rowH * 0.32, 2, rowH * 0.64);
        notePart(ChartPartKind.mark, tick, series: s, index: i);
        canvas.drawRect(tick, Paint()..color = c);
        continue;
      }
      var py = way != ChartWay.beeswarmStrip
          ? swarm[i]
          : cy + math.sin(i * 7.31) * rowH * 0.18;
      var at = Offset(px, py - (1 - p.size.clamp(0.0, 1.0)) * rowH * 0.5);
      notePart(ChartPartKind.mark, Rect.fromCircle(center: at, radius: r),
          series: s, index: i);
      canvas.drawCircle(at, r, Paint()..color = c);
    }
  }
  if (e.showYLabels) {
    var spec = _lab(e, TextAlignSpec.center);
    // The ends kept inside the box: the first written rightward, the last left.
    var y0 = area.bottom - axisH;
    _say(canvas, _num(e, lo), spec.copyWith(align: TextAlignSpec.left),
        Rect.fromLTWH(plot.left, y0, 80, axisH));
    _say(
        canvas,
        _num(e, (lo + hi) / 2),
        spec,
        Rect.fromCenter(
            center: Offset(x((lo + hi) / 2), y0 + axisH / 2),
            width: 80,
            height: axisH));
    _say(canvas, _num(e, hi), spec.copyWith(align: TextAlignSpec.right),
        Rect.fromLTWH(plot.right - 80, y0, 80, axisH));
    canvas.drawLine(
        Offset(plot.left, plot.bottom),
        Offset(plot.right, plot.bottom),
        Paint()
          ..color = e.axisColor
          ..strokeWidth = 1);
  }
}

/// _swarm is how far up or down each of [values] sits, across at [x] of
/// it, on a row through [cy]: pushed up and down from the middle until it
/// overlaps no dot of radius [r] before it. A dot need only look at those
/// in the squares about it, of a grid as wide as a dot.
List<double> _swarm(
    List<double> values, double Function(double) x, double cy, double r) {
  var out = List.filled(values.length, cy);
  var cell = r * 2;
  var grid = <(int, int), List<Offset>>{};
  (int, int) square(Offset p) => ((p.dx / cell).floor(), (p.dy / cell).floor());
  bool clear(Offset at) {
    var (gx, gy) = square(at);
    for (var sx = gx - 1; sx <= gx + 1; sx++) {
      for (var sy = gy - 1; sy <= gy + 1; sy++) {
        for (var q in grid[(sx, sy)] ?? const <Offset>[]) {
          if (!((q - at).distance >= r * 2)) return false;
        }
      }
    }
    return true;
  }

  for (var (i, v) in values.indexed) {
    if (v.isNaN) continue;
    var px = x(v);
    for (var step = 0; step < 60; step++) {
      var off = (step.isOdd ? 1 : -1) * ((step + 1) ~/ 2) * r * 1.9;
      if (clear(Offset(px, cy + off))) {
        out[i] = cy + off;
        break;
      }
    }
    var at = Offset(px, out[i]);
    (grid[square(at)] ??= []).add(at);
  }
  return out;
}

// ------------------------------------------------------------ parliament

/// _parliamentSeats is each party's seats: its value rounded, an empty cell
/// none, and the shares scaled to [mostSeats] where they come to more.
List<int> _parliamentSeats(ChartElement e) {
  var asked = [
    for (var i = 0; i < e.data.categories.length; i++)
      switch (chartValue(e, 0, i)) {
        var v when v > 0 && v.isFinite => v.roundToDouble(),
        _ => 0.0,
      }
  ];
  if (asked.fold(0.0, (a, b) => a + b) <= mostSeats) {
    return [for (var v in asked) v.toInt()];
  }
  return waffleCells(asked, cells: mostSeats);
}

void _parliament(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, ChartWay way) {
  var d = e.data, n = d.categories.length;
  var seats = _parliamentSeats(e);
  var total = seats.fold(0, (a, b) => a + b);
  if (total <= 0) return;
  var keyH = e.showLegend ? 0.0 : e.labelSpec.fontSize * 2.2;
  var outer = math.min(area.width / 2, (area.height - keyH) * 0.92);
  var centre =
      Offset(area.center.dx, area.top + (area.height - keyH + outer) / 2);
  var inner = outer * 0.38;
  if (way == ChartWay.parliamentWedges) {
    var a = math.pi;
    for (var i = 0; i < n; i++) {
      var sweep = math.pi * seats[i] / total;
      var p = sliceProgress(e, reveal, i, n);
      if (!p.gone && sweep > 0) {
        var path = Path()
          ..arcTo(Rect.fromCircle(center: centre, radius: outer), a,
              sweep * p.size, true)
          ..arcTo(Rect.fromCircle(center: centre, radius: inner),
              a + sweep * p.size, -sweep * p.size, false)
          ..close();
        notePart(ChartPartKind.mark, path.getBounds(),
            series: 0, index: i, path: path);
        canvas.drawPath(path, Paint()..color = p.tint(sliceColour(e, i)));
      }
      a += sweep;
    }
  } else {
    // Rows of seats, each row's share of the seats by its length.
    var rows = math.max(2, math.min(14, (math.sqrt(total / 2.6)).round()));
    var radii = [
      for (var r = 0; r < rows; r++) inner + (outer - inner) * (r + 0.5) / rows
    ];
    var lengths = radii.fold(0.0, (a, b) => a + b);
    var perRow = [for (var r in radii) (total * r / lengths).floor()];
    var short = total - perRow.fold(0, (a, b) => a + b);
    for (var r = rows - 1; short > 0; r = (r - 1 + rows) % rows, short--) {
      perRow[r]++;
    }
    // Where each seat sits, left to right round the arch: kept by the data
    // while the seats and the box are the same, not worked out each frame.
    var spots =
        keptBy(d, "parliament seats", (total, centre, inner, outer), () {
      var spots = <(double, Offset)>[];
      for (var r = 0; r < rows; r++) {
        var m = perRow[r];
        for (var j = 0; j < m; j++) {
          var a = math.pi + math.pi * (m == 1 ? 0.5 : j / (m - 1));
          spots.add((a, centre + Offset(math.cos(a), math.sin(a)) * radii[r]));
        }
      }
      return spots..sort((a, b) => a.$1.compareTo(b.$1));
    });
    var dot = (outer - inner) / rows * 0.4;
    var at = 0;
    for (var i = 0; i < n; i++) {
      var p = sliceProgress(e, reveal, i, n);
      var c = p.tint(sliceColour(e, i));
      var first = at;
      for (var j = 0; j < seats[i] && at < spots.length; j++, at++) {
        if (!p.gone) {
          canvas.drawCircle(
              spots[at].$2, dot * p.size.clamp(0.0, 1.0), Paint()..color = c);
        }
      }
      if (at > first) {
        var pts = spots.sublist(first, at).map((s) => s.$2);
        var box = pts.fold<Rect?>(
            null,
            (b, q) => b == null
                ? Rect.fromCircle(center: q, radius: dot)
                : b.expandToInclude(Rect.fromCircle(center: q, radius: dot)));
        if (box != null) notePart(ChartPartKind.mark, box, series: 0, index: i);
      }
    }
  }
  var need = total ~/ 2 + 1;
  canvas.drawLine(
      centre - Offset(0, outer + 4),
      centre - Offset(0, inner - 4),
      Paint()
        ..color = e.axisColor
        ..strokeWidth = 1.4);
  _say(
      canvas,
      "$total",
      e.titleSpec.copyWith(
          align: TextAlignSpec.center,
          verticalAlign: VerticalAlignSpec.bottom,
          fontSize: inner * 0.5,
          weight: 800),
      Rect.fromCenter(
          center: centre - Offset(0, inner * 0.52),
          width: inner * 1.8,
          height: inner * 0.56));
  if (e.showValues) {
    // Under the total, inside the arch, clear of a title above.
    _say(
        canvas,
        "$need for a majority",
        _lab(e, TextAlignSpec.center,
            math.min(e.labelSpec.fontSize, inner * 0.2)),
        Rect.fromCenter(
            center: centre - Offset(0, inner * 0.06),
            width: inner * 1.9,
            height: e.labelSpec.fontSize * 1.6));
  }
  if (!e.showLegend && e.showXLabels) {
    // A key underneath: each party and its seats.
    var spec = _lab(e, TextAlignSpec.left);
    var x = area.left, y = area.bottom - keyH * 0.6;
    for (var i = 0; i < n; i++) {
      var text = "${d.categories[i]} ${seats[i]}";
      var w = _width(text, spec) + spec.fontSize * 1.8;
      if (x + w > area.right) break;
      canvas.drawCircle(Offset(x + spec.fontSize * 0.45, y),
          spec.fontSize * 0.4, Paint()..color = sliceColour(e, i));
      _say(
          canvas,
          text,
          spec,
          Rect.fromLTWH(x + spec.fontSize * 1.1, y - spec.fontSize, w,
              spec.fontSize * 2));
      x += w;
    }
  }
}

// ------------------------------------------------------------ tile map

void _tileMap(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, ChartWay way) {
  if (way == ChartWay.tileMapDrawn) {
    _drawnMap(canvas, area, e, reveal);
    return;
  }
  var d = e.data, n = d.categories.length;
  var codes = [for (var c in d.categories) c.trim().toUpperCase()];
  // On a map (the US, Europe, the UK) when most are its places; else a grid.
  var map = tileMapOf(codes);
  var places = <(int, int)>[];
  if (map case (var tiles, var named)) {
    var spare = tiles.values.fold(0, (m, p) => math.max(m, p.$1)) + 1;
    for (var c in named) {
      places.add(tiles[c] ?? (spare, 0));
    }
  } else {
    var cols = math.max(
        1, math.sqrt(n * area.width / math.max(1, area.height)).ceil());
    for (var i = 0; i < n; i++) {
      places.add((i % cols, i ~/ cols));
    }
  }
  // On a map, the whole of it; else the places.
  var spread = [...places, ...?map?.$1.values];
  var cols = spread.fold(0, (m, p) => math.max(m, p.$1)) + 1;
  var rows = spread.fold(0, (m, p) => math.max(m, p.$2)) + 1;
  var cell = math.min(
      area.width / (cols + (way == ChartWay.tileMapHex ? 0.5 : 0)),
      area.height / rows);
  var left = area.left + (area.width - cell * cols) / 2,
      top = area.top + (area.height - cell * rows) / 2;
  var vals = [for (var i = 0; i < n; i++) chartValue(e, 0, i)];
  var ok = vals.where((v) => !v.isNaN).toList();
  if (ok.isEmpty) return;
  var lo = ok.reduce(math.min), hi = ok.reduce(math.max);
  var hiC = d.series.first.color;
  var loC = Color.lerp(
      e.ground.a > 0 ? e.ground : const Color(0xFFF4F4F4), hiC, 0.1)!;
  // The rest of the map, faint, so its shape reads.
  if (map case (var tiles, _)) {
    var taken = places.toSet();
    for (var t in tiles.values.toSet()) {
      if (taken.contains(t)) continue;
      var x = left +
          t.$1 * cell +
          (way == ChartWay.tileMapHex && t.$2.isOdd ? cell / 2 : 0);
      var r =
          Rect.fromLTWH(x, top + t.$2 * cell, cell, cell).deflate(cell * 0.05);
      canvas.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(cell * 0.12)),
          Paint()..color = Color.lerp(loC, hiC, 0.04)!.withValues(alpha: 0.7));
    }
  }
  for (var i = 0; i < n; i++) {
    var p = sliceProgress(e, reveal, i, n);
    if (p.gone) continue;
    var v = vals[i];
    var f = v.isNaN || hi - lo <= 0 ? 0.5 : (v - lo) / (hi - lo);
    var (cx, cy) = places[i];
    var x = left +
        cx * cell +
        (way == ChartWay.tileMapHex && cy.isOdd ? cell / 2 : 0);
    var r = Rect.fromLTWH(x, top + cy * cell, cell, cell).deflate(cell * 0.05);
    var c = p.tint(_col(e, i, v.isNaN ? _quiet(e, 0.1) : _shade(loC, hiC, f)));
    notePart(ChartPartKind.mark, r, series: 0, index: i);
    switch (way) {
      case ChartWay.tileMapHex:
        var path = Path();
        for (var k = 0; k < 6; k++) {
          var a = math.pi / 6 + k * math.pi / 3;
          var q = r.center +
              Offset(math.cos(a), math.sin(a)) * r.width * 0.56 * p.size;
          k == 0 ? path.moveTo(q.dx, q.dy) : path.lineTo(q.dx, q.dy);
        }
        canvas.drawPath(path..close(), Paint()..color = c);
      case ChartWay.tileMapCircles:
        canvas.drawRRect(
            RRect.fromRectAndRadius(r, Radius.circular(cell * 0.12)),
            Paint()..color = _quiet(e, 0.08));
        canvas.drawCircle(
            r.center,
            r.width * 0.48 * math.sqrt(f.clamp(0.05, 1)) * p.size,
            Paint()..color = _col(e, i, hiC));
      default:
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(
                    center: r.center,
                    width: r.width * p.size,
                    height: r.height * p.size),
                Radius.circular(math.min(e.barRadius + 2, cell * 0.2))),
            Paint()..color = c);
    }
    var ink = way == ChartWay.tileMapCircles ? e.labelSpec.color : _ink(c);
    if (e.showXLabels) {
      _say(
          canvas,
          d.categories[i],
          _lab(e, TextAlignSpec.center,
                  math.min(e.labelSpec.fontSize, cell * 0.3))
              .copyWith(color: ink, weight: 700),
          Rect.fromLTWH(r.left, r.top + r.height * (e.showValues ? 0.12 : 0.25),
              r.width, r.height * 0.45));
    }
    if (e.showValues && !v.isNaN && way != ChartWay.tileMapCircles) {
      _say(
          canvas,
          _num(e, v),
          _fig(e, TextAlignSpec.center,
                  math.min(e.valueSpec.fontSize, cell * 0.24))
              .copyWith(color: ink),
          Rect.fromLTWH(
              r.left, r.top + r.height * 0.52, r.width, r.height * 0.36));
    }
  }
}

/// _drawnMap is a choropleth: the world's countries (world_map.dart), framed
/// on those the sheet names and shaded by their values, the rest faint.
void _drawnMap(ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var d = e.data, n = d.categories.length;
  var found = [for (var c in d.categories) countryFor(c)];
  var view = mapView(found.whereType<WorldCountry>());
  // Longitude narrowed by the cosine of the view's middle latitude: shapes
  // near their true proportions at that latitude.
  var k = math.cos(view.center.dy * math.pi / 180).clamp(0.2, 1.0);
  var w = view.width * k, h = view.height;
  var scale = math.min(area.width / w, area.height / h);
  var left = area.left + (area.width - w * scale) / 2;
  var top = area.top + (area.height - h * scale) / 2;
  Offset at(Offset lonLat) => Offset(left + (lonLat.dx - view.left) * k * scale,
      top + (view.bottom - lonLat.dy) * scale);
  Path pathOf(WorldCountry c) {
    var path = Path();
    for (var ring in c.rings) {
      var p0 = at(ring.first);
      path.moveTo(p0.dx, p0.dy);
      for (var (j, q) in ring.indexed) {
        if (j == 0) continue;
        var p = at(q);
        // Across the 180th meridian: broken, not a line across the world.
        if ((q.dx - ring[j - 1].dx).abs() > 180) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      path.close();
    }
    return path;
  }

  var vals = [for (var i = 0; i < n; i++) chartValue(e, 0, i)];
  var ok = vals.where((v) => !v.isNaN).toList();
  var lo = ok.isEmpty ? 0.0 : ok.reduce(math.min);
  var hi = ok.isEmpty ? 1.0 : ok.reduce(math.max);
  var hiC = d.series.first.color;
  var ground = e.ground.a > 0 ? e.ground : const Color(0xFFF4F4F4);
  var loC = Color.lerp(ground, hiC, 0.12)!;
  var edge = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = math.max(0.5, scale * 0.04)
    ..color = ground.withValues(alpha: 0.9);
  canvas.save();
  canvas.clipRect(area);
  // The rest of the world in view, faint.
  var named = found.whereType<WorldCountry>().toSet();
  for (var c in worldCountries) {
    if (named.contains(c) || !c.bounds.overlaps(view)) continue;
    var path = pathOf(c);
    canvas.drawPath(path,
        Paint()..color = Color.lerp(ground, hiC, 0.05)!.withValues(alpha: 0.8));
    canvas.drawPath(path, edge);
  }
  for (var i = 0; i < n; i++) {
    var c = found[i];
    if (c == null) continue;
    var p = sliceProgress(e, reveal, i, n);
    if (p.gone) continue;
    var v = vals[i];
    var f = v.isNaN || hi - lo <= 0 ? 0.5 : (v - lo) / (hi - lo);
    var fill = p.tint(_col(e, i, _shade(loC, hiC, f)));
    var path = pathOf(c);
    canvas.drawPath(
        path,
        Paint()
          ..color = fill.withValues(alpha: fill.a * p.size.clamp(0.0, 1.0)));
    canvas.drawPath(path, edge);
    var box = path.getBounds();
    notePart(ChartPartKind.mark, box, series: 0, index: i);
    // Its words over its main land.
    var land = c.main;
    box = Rect.fromPoints(at(land.topLeft), at(land.bottomRight));
    // Its code or value where it is big enough to hold it.
    if (p.size >= 1 && (e.showXLabels || e.showValues)) {
      var words = [
        if (e.showXLabels) c.a2,
        if (e.showValues && !v.isNaN) _num(e, v),
      ].join(" ");
      var spec = _lab(e, TextAlignSpec.center, e.labelSpec.fontSize * 0.75)
          .copyWith(color: _ink(fill), weight: 700);
      if (_width(words, spec) < box.width * 0.9 &&
          box.height > spec.fontSize * 1.4) {
        _say(canvas, words, spec, box);
      }
    }
  }
  canvas.restore();
}

// ------------------------------------------------------------ pyramid

void _pyramid(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, ChartWay way) {
  var d = e.data, n = d.categories.length;
  if (d.series.length < 2) return;
  var butterfly = way == ChartWay.pyramidButterfly;
  var fs = e.labelSpec.fontSize;
  var headH = fs * 1.8;
  var mid = e.showXLabels
      ? _nameRoom(e, d.categories, area.width * 0.3) + fs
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
  var bh = butterfly ? rowH * (1 - e.barGap.clamp(0.0, 0.9)) : rowH * 0.96;
  for (var s = 0; s < 2; s++) {
    _say(
        canvas,
        d.series[s].name,
        _lab(e, s == 0 ? TextAlignSpec.right : TextAlignSpec.left)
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
          Paint()..color = p.tint(_col(e, i, d.series[s].color)));
      if (butterfly && e.showValues && p.size > 0.9) {
        _say(
            canvas,
            _num(e, v, s),
            _fig(e, s == 0 ? TextAlignSpec.right : TextAlignSpec.left),
            s == 0
                ? Rect.fromLTWH(r.left - valueW - 3, y, valueW, bh)
                : Rect.fromLTWH(r.right + 3, y, valueW, bh));
      }
    }
    if (e.showXLabels) {
      _say(canvas, d.categories[i], _lab(e, TextAlignSpec.center),
          Rect.fromLTWH(cx - mid / 2, y, mid, bh));
    }
  }
}
