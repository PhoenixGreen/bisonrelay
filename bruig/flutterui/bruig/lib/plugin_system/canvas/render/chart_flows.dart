import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'package:bruig/plugin_system/canvas/model/data_styles.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/chart_common.dart';

// chart_flows.dart draws what passes from one stage to the next: a sankey's
// flows between named nodes (or where the money goes), and a funnel's
// stages, tapered or as bars.

// -------------------------------------------------------------- sankey

/// _Flow is one flow: a category "From > To" (or "From → To"); a
/// category with neither flows out of the series' name. [row] is the
/// category's place, the mark a click on its ribbon picks.
typedef _Flow = ({String from, String to, double value, int row});

List<_Flow> _flowsOf(ChartElement e) {
  var source = e.data.series.first.name.trim().isEmpty
      ? "Total"
      : e.data.series.first.name.trim();
  var values = chartSizes(e);
  return [
    for (var (i, c) in e.data.categories.indexed)
      if (values[i] > 0)
        switch (_flowArrow.firstMatch(c)) {
          var m? => (
              from: c.substring(0, m.start).trim(),
              to: c.substring(m.end).trim(),
              value: values[i],
              row: i
            ),
          null => (from: source, to: c.trim(), value: values[i], row: i),
        },
  ];
}

/// sankeyFlowsForTest is [_flowsOf]: what a sankey reads from its
/// categories' names, which no mark drawn can say.
@visibleForTesting
List<({String from, String to, double value})> sankeyFlowsForTest(
        ChartElement e) =>
    [for (var f in _flowsOf(e)) (from: f.from, to: f.to, value: f.value)];

final _flowArrow = RegExp(r"\s*(?:->|→|>)\s*");

/// _kept is whether a node's name says it is what is left over: a profit,
/// a surplus, savings (a sankey drawn as where the money goes).
final _kept = RegExp(r"profit|surplus|sav(ed|ings?)|left|net\b|kept|reserve",
    caseSensitive: false);

/// _SankeyNodes is a sankey's flows and its nodes worked out from them:
/// each node's name in order of first mention, its column, its size (the
/// more of what flows in and out), and whether nothing flows out of it.
/// Kept by the data, as it is sized by the flows.
class _SankeyNodes {
  final List<_Flow> flows;
  final List<String> names = [];
  final Map<String, int> index = {};
  late final List<int> column;
  late final List<double> size;
  late final List<bool> sink;
  late final int columns;

  _SankeyNodes(this.flows) {
    for (var f in flows) {
      for (var n in [f.from, f.to]) {
        index.putIfAbsent(n, () {
          names.add(n);
          return names.length - 1;
        });
      }
    }
    // Each node's column: one after the furthest that flows into it, a
    // pass at a time until none moves (at most a pass a node, round loops).
    column = List.filled(names.length, 0);
    for (var pass = 0, moved = true; moved && pass < names.length; pass++) {
      moved = false;
      for (var f in flows) {
        var a = index[f.from]!, b = index[f.to]!;
        if (column[b] <= column[a]) {
          column[b] = column[a] + 1;
          moved = true;
        }
      }
    }
    columns = column.fold<int>(0, math.max) + 1;
    var into = List.filled(names.length, 0.0);
    var out = List.filled(names.length, 0.0);
    for (var f in flows) {
      into[index[f.to]!] += f.value;
      out[index[f.from]!] += f.value;
    }
    size = [for (var k = 0; k < names.length; k++) math.max(into[k], out[k])];
    sink = List.filled(names.length, true);
    for (var f in flows) {
      sink[index[f.from]!] = false;
    }
  }

  /// inColumn is the nodes in column [col], in order.
  late final List<List<int>> inColumn = [
    for (var col = 0; col < columns; col++)
      [
        for (var k = 0; k < names.length; k++)
          if (column[k] == col) k
      ]
  ];
}

/// paintSankey is each flow a band from its source to its end, sized by its
/// value; with [money], where the money goes: what comes in one colour,
/// what goes out another, and what is left in the style's accent, rather
/// than a colour each node.
void paintSankey(ui.Canvas canvas, Rect area, ChartElement e, double reveal,
    {required bool money}) {
  var nodes = keptBy(e.data, "sankey", null, () => _SankeyNodes(_flowsOf(e)));
  if (nodes.flows.isEmpty) return;
  var ink = _MoneyInk(e, nodes);
  // Labels need room right of every column but the last, and left of that.
  var labelW = e.showXLabels ? area.width * 0.22 : 0.0;
  var nodeW = math.max(6.0, area.width * (money ? 0.04 : 0.025));
  var placed = _sankeyBoxes(area, nodes, labelW, nodeW);
  if (placed == null) return;
  var (box, scale) = placed;
  _ribbons(canvas, e, reveal, nodes, box, scale, money ? ink : null);
  for (var (i, n) in nodes.names.indexed) {
    var colour = money
        ? (nodes.column[i] == 0
            ? ink.pal(0)
            : nodes.sink[i]
                ? ink.of(n)
                : e.axisColor)
        : i == 0
            ? e.axisColor
            : itemColour(e, i - 1);
    canvas.drawRect(box[n]!, Paint()..color = colour);
  }
  if (e.showXLabels) {
    _sankeyNames(canvas, area, e, nodes, box, labelW, money ? ink : null);
  }
}

/// _MoneyInk is a sankey's colours where the money goes: what comes in the
/// palette's first, what goes out the first after it not near the accent
/// (Editorial's second is its red), and what is left (a sink named as
/// kept) the style's accent.
class _MoneyInk {
  final ChartElement e;
  final _SankeyNodes nodes;
  final Color accent;
  late final Color out;

  _MoneyInk(this.e, this.nodes)
      : accent = dataStyleNamed(e.style)?.accent ?? const Color(0xFFF2B33D) {
    var first = pal(1);
    for (var k = 1; k < chartPalette.length; k++) {
      var c = pal(k);
      var far = (c.r - accent.r).abs() +
          (c.g - accent.g).abs() +
          (c.b - accent.b).abs();
      if (far > 0.45) {
        first = c;
        break;
      }
    }
    out = first;
  }

  Color pal(int k) =>
      k < e.sliceColors.length ? e.sliceColors[k] : chartPalette[k];

  bool sink(String n) => nodes.sink[nodes.index[n]!];

  /// kept is whether node [n] is what is left over.
  bool kept(String n) => sink(n) && _kept.hasMatch(n);

  /// of is the colour of what flows into [to].
  Color of(String to) => kept(to)
      ? accent
      : sink(to)
          ? out
          : pal(0);
}

/// _sankeyBoxes is each node's box, a column of them evenly across [area]
/// and centred down it, and the scale from a flow's value to its height:
/// the one that fits the fullest column. Null where nothing has a size.
(Map<String, Rect>, double)? _sankeyBoxes(
    Rect area, _SankeyNodes nodes, double labelW, double nodeW) {
  var columns = nodes.columns, names = nodes.names;
  var span = area.width - labelW - nodeW;
  double xOf(int col) =>
      area.left + (columns == 1 ? 0 : span * col / (columns - 1));
  var gap = area.height * 0.04;
  var scale = double.infinity;
  for (var col = 0; col < columns; col++) {
    var inCol = nodes.inColumn[col];
    var total = inCol.fold<double>(0, (t, k) => t + nodes.size[k]);
    if (total > 0) {
      scale = math.min(
          scale, (area.height - gap * math.max(0, inCol.length - 1)) / total);
    }
  }
  if (!scale.isFinite) return null;
  var box = <String, Rect>{};
  for (var col = 0; col < columns; col++) {
    var inCol = nodes.inColumn[col];
    var height = inCol.fold<double>(0, (t, k) => t + nodes.size[k] * scale) +
        gap * math.max(0, inCol.length - 1);
    var y = area.top + (area.height - height) / 2;
    for (var k in inCol) {
      box[names[k]] = Rect.fromLTWH(xOf(col), y, nodeW, nodes.size[k] * scale);
      y += nodes.size[k] * scale + gap;
    }
  }
  return (box, scale);
}

/// _ribbons draws each flow as a ribbon from where the last left its node
/// to where the last arrived at the other, in their order, reaching across
/// as it arrives. [money] colours them where the money goes.
void _ribbons(ui.Canvas canvas, ChartElement e, double reveal,
    _SankeyNodes nodes, Map<String, Rect> box, double scale, _MoneyInk? money) {
  var flows = nodes.flows;
  var outAt = {for (var n in nodes.names) n: box[n]!.top};
  var inAt = {for (var n in nodes.names) n: box[n]!.top};
  for (var (i, f) in flows.indexed) {
    var slice = sliceProgress(e, reveal, i, flows.length);
    var t = f.value * scale;
    var a = box[f.from]!, b = box[f.to]!;
    var y0 = outAt[f.from]!, y1 = inAt[f.to]!;
    outAt[f.from] = y0 + t;
    inAt[f.to] = y1 + t;
    if (slice.gone) continue;
    var x0 = a.right, x1 = x0 + (b.left - x0) * slice.size.clamp(0.0, 1.0);
    var mid = (x0 + b.left) / 2;
    var path = Path()
      ..moveTo(x0, y0)
      ..cubicTo(mid, y0, mid, y1, x1, y1)
      ..lineTo(x1, y1 + t)
      ..cubicTo(mid, y1 + t, mid, y0 + t, x0, y0 + t)
      ..close();
    var colour =
        money?.of(f.to) ?? itemColour(e, math.max(0, nodes.index[f.to]! - 1));
    canvas.drawPath(path,
        Paint()..color = slice.tint(colour.withValues(alpha: colour.a * 0.55)));
    notePart(ChartPartKind.mark, path.getBounds(),
        series: 0, index: f.row, path: path);
  }
}

/// _sankeyNames writes each node's name beside it, a column's names spaced
/// so close nodes do not write over one another, kept inside the chart. A
/// middle column's names lie over its ribbons, so on a plate, to read.
void _sankeyNames(
    ui.Canvas canvas,
    Rect area,
    ChartElement e,
    _SankeyNodes nodes,
    Map<String, Rect> box,
    double labelW,
    _MoneyInk? money) {
  var lineH = e.labelSpec.fontSize * 2.4;
  var columns = nodes.columns;
  for (var col = 0; col < columns; col++) {
    var inCol = [for (var k in nodes.inColumn[col]) nodes.names[k]]
      ..sort((a, b) => box[a]!.center.dy.compareTo(box[b]!.center.dy));
    var tops = [for (var n in inCol) box[n]!.center.dy - lineH / 2];
    for (var k = 1; k < tops.length; k++) {
      tops[k] = math.max(tops[k], tops[k - 1] + lineH * 0.8);
    }
    // Pushed past the bottom: back up, each above the next.
    var overflow = tops.isEmpty ? 0.0 : tops.last + lineH - area.bottom;
    if (overflow > 0) {
      for (var k = 0; k < tops.length; k++) {
        tops[k] -= overflow;
      }
    }
    for (var (k, n) in inCol.indexed) {
      var r = box[n]!;
      var size = nodes.size[nodes.index[n]!];
      var words = e.showValues ? "$n  ${e.words.format(size)}" : n;
      var spec = e.words.label(TextAlignSpec.left);
      if (money != null && money.kept(n)) {
        spec = spec.copyWith(color: money.accent, weight: 800);
      }
      var at = Rect.fromLTWH(
          r.right + 6, math.max(area.top, tops[k]), labelW - 8, lineH);
      if (col > 0 && col < columns - 1) {
        var w = math.min(at.width, ChartWords.width(words, spec) + 10);
        var h = spec.fontSize * 1.5;
        _plate(canvas, Rect.fromLTWH(at.left - 4, at.center.dy - h / 2, w, h),
            spec.color);
      }
      ChartWords.write(canvas, words, spec, at);
    }
  }
}

/// _plate is a backing behind words laid over a picture, so they read: dark
/// under light letters, light under dark.
void _plate(ui.Canvas canvas, Rect r, Color ink) {
  var dark = ink.computeLuminance() > 0.5;
  canvas.drawRRect(
      RRect.fromRectAndRadius(r, Radius.circular(r.height * 0.25)),
      Paint()
        ..color = dark ? const Color(0xB0101318) : const Color(0xC0FFFFFF));
}

// -------------------------------------------------------------- funnel

/// paintFunnel is stages top to bottom, each as wide as its value, sloped
/// joins.
void paintFunnel(ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var values = chartSizes(e);
  var most = values.fold<double>(0, math.max);
  if (most <= 0) return;
  var n = values.length;
  var gap = area.height * 0.015;
  var h = (area.height - gap * (n - 1)) / n;
  var cx = area.center.dx;
  // Each as wide as its value, in true proportion (a floor would misstate
  // it), its words beside it where it is too narrow to hold them.
  double widthOf(int i) => math.max(2.0, area.width * values[i] / most);
  for (var i = 0; i < n; i++) {
    var slice = sliceProgress(e, reveal, i, n);
    if (slice.gone) continue;
    var top = area.top + i * (h + gap);
    var w0 = widthOf(i) * slice.size,
        w1 = (i + 1 < n ? widthOf(i + 1) : widthOf(i) * 0.8) * slice.size;
    var path = Path()
      ..moveTo(cx - w0 / 2, top)
      ..lineTo(cx + w0 / 2, top)
      ..lineTo(cx + w1 / 2, top + h)
      ..lineTo(cx - w1 / 2, top + h)
      ..close();
    var fill = slice.tint(itemColour(e, i));
    canvas.drawPath(path, Paint()..color = fill);
    notePart(ChartPartKind.mark, path.getBounds(), series: 0, index: i);
    var words = [
      if (e.showXLabels) e.data.categories[i],
      if (e.showValues) e.words.format(values[i]),
    ].join("   ");
    // Inside the stage, in an ink that reads on it.
    var spec = e.words.label().copyWith(color: inkOver(fill));
    if (ChartWords.width(words, spec) + 12 <= math.min(w0, w1)) {
      ChartWords.write(
          canvas, words, spec, Rect.fromLTWH(cx - w0 / 2, top, w0, h));
    } else if (words.isNotEmpty && slice.size >= 1) {
      var side = math.max(w0, w1) / 2;
      ChartWords.write(
          canvas,
          words,
          e.words.label(TextAlignSpec.left),
          Rect.fromLTWH(cx + side + 8, top,
              math.max(0.0, area.right - cx - side - 8), h));
    }
  }
}

/// paintFunnelBars is each stage a bar from one edge, so lengths compare; the
/// share kept from the stage before beside it, or (ghost) the stage before
/// as a pale bar behind, so what was lost shows.
void paintFunnelBars(ui.Canvas canvas, Rect area, ChartElement e, double reveal,
    {required bool ghost}) {
  var v = chartSizes(e), n = v.length;
  var most = v.fold(0.0, math.max);
  if (most <= 0) return;
  var nameW = e.words.nameRoom(e.data.categories, area.width * 0.32);
  var fs = e.valueSpec.fontSize;
  var tail = fs * 6;
  var plot = Rect.fromLTRB(
      area.left + nameW, area.top, area.right - tail, area.bottom);
  var rowH = plot.height / n, bh = rowH * 0.62;
  for (var i = 0; i < n; i++) {
    var p = sliceProgress(e, reveal, i, n);
    if (p.gone) continue;
    var y = plot.top + rowH * i + (rowH - bh) / 2;
    if (ghost && i > 0) {
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(plot.left, y, plot.width * v[i - 1] / most, bh),
              Radius.circular(math.min(e.barRadius, bh / 2))),
          Paint()..color = e.words.quiet(0.14));
    }
    var r = Rect.fromLTWH(plot.left, y, plot.width * v[i] / most * p.size, bh);
    notePart(ChartPartKind.mark, r, series: 0, index: i);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            r, Radius.circular(math.min(e.barRadius, bh / 2))),
        Paint()..color = p.tint(itemColour(e, i)));
    if (e.showXLabels) {
      ChartWords.write(
          canvas,
          e.data.categories[i],
          e.words.label(TextAlignSpec.right),
          Rect.fromLTRB(area.left, y, plot.left - 6, y + bh));
    }
    if (e.showValues && p.size > 0.9) {
      var kept =
          i > 0 && v[i - 1] > 0 ? " · ${(v[i] / v[i - 1] * 100).round()}%" : "";
      ChartWords.write(
          canvas,
          "${e.words.format(v[i])}$kept",
          e.words.figure(TextAlignSpec.left),
          Rect.fromLTWH(r.right + 5, y, tail + plot.right - r.right - 5, bh));
    }
  }
}
