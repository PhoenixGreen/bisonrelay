import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/chart_common.dart';
import 'package:bruig/plugin_system/canvas/render/paint_util.dart';

// chart_bubbles.dart draws a bubble chart's ways: circles packed together,
// in a row, or packed in a cluster a group. Each circle's area is its value;
// _bubblePack places them.

/// _bubblePack packs one circle a value, radius its square root, the largest
/// in the middle and each next as near as it goes without overlapping:
/// centres (null for nothing) and radii, unscaled, about the origin. Each
/// tries 72 places round every circle already placed and takes the nearest
/// the middle that touches none. Those it might touch are looked for only
/// in the grid squares about it, and a circle whose places are all further
/// out than the nearest found is not tried. Past [_packedExactly] circles,
/// only the [_triedPast] reaching nearest the middle are tried, and one
/// with no room round it is not tried again: packing thousands would
/// otherwise take minutes.
(List<Offset?>, List<double>) _bubblePack(List<double> values) {
  var n = values.length;
  var order = [for (var i = 0; i < n; i++) i]
    ..sort((a, b) => values[b].compareTo(values[a]));
  var r = [for (var v in values) math.sqrt(math.max(0, v))];
  var placed = List<Offset?>.filled(n, null);
  if (n == 0 || !(r[order.first] > 0)) return (placed, r);
  var inTurn = <int>[];
  // A square as wide as the largest circle twice and more, so any circle a
  // place could touch has its centre in the nine squares round it.
  var cell = r[order.first] * 2 + 1;
  // The squares, side by side from -half to half each way; grown when a
  // circle lands outside them, to a limit past which it is listed as far.
  var half = 8;
  var far = <int>[];
  var grid = List<List<int>?>.filled((half * 2) * (half * 2), null);
  int? square(double x, double y) {
    var gx = (x / cell).floor() + half, gy = (y / cell).floor() + half;
    if (gx < 0 || gy < 0 || gx >= half * 2 || gy >= half * 2) return null;
    return gy * half * 2 + gx;
  }

  void file(int i) {
    var at = placed[i]!;
    while (square(at.dx, at.dy) == null) {
      if (half >= 1024) {
        far.add(i);
        return;
      }
      half *= 2;
      grid = List<List<int>?>.filled((half * 2) * (half * 2), null);
      for (var o in inTurn) {
        if (o == i || far.contains(o)) continue;
        var at = square(placed[o]!.dx, placed[o]!.dy);
        at == null ? far.add(o) : (grid[at] ??= []).add(o);
      }
      far = far.toSet().toList();
    }
    (grid[square(at.dx, at.dy)!] ??= []).add(i);
  }

  bool touches(int o, double px, double py, double ri) {
    var c = placed[o]!;
    var ox = c.dx - px, oy = c.dy - py;
    return !(math.sqrt(ox * ox + oy * oy) >= r[o] + ri + 0.01);
  }

  bool clear(double px, double py, double ri) {
    var gx = (px / cell).floor() + half, gy = (py / cell).floor() + half;
    var side = half * 2;
    for (var y = math.max(0, gy - 1); y <= gy + 1 && y < side; y++) {
      for (var x = math.max(0, gx - 1); x <= gx + 1 && x < side; x++) {
        for (var o in grid[y * side + x] ?? const <int>[]) {
          if (touches(o, px, py, ri)) return false;
        }
      }
    }
    return !far.any((o) => touches(o, px, py, ri));
  }

  // The 72 ways out from a circle, worked out once.
  var ways = [
    for (var a = 0; a < 72; a++)
      (math.cos(a * math.pi / 36), math.sin(a * math.pi / 36))
  ];
  // The circles placed, in turn; past the first few hundred, those that may
  // have room round them by how near the middle they reach.
  var front = <int>[];
  var reach0 = List<double>.filled(n, 0);
  var full = List<bool>.filled(n, false);
  var count = 0;
  for (var i in order) {
    if (r[i] <= 0) continue;
    var exact = count <= _packedExactly;
    double? bx, by, bd;
    var tried = 0;
    for (var j in exact ? inTurn : front) {
      if (full[j]) continue;
      // Past the first few hundred, the few that reach nearest the middle.
      if (!exact && ++tried > _triedPast && bd != null) break;
      var c = placed[j]!, reach = r[j] + r[i] + 0.5;
      var d = c.distance;
      // Every place round it further out than the nearest found already.
      if (bd != null && d - reach > bd + 1e-9 * (d + reach)) {
        if (exact) continue;
        break;
      }
      var room = false;
      for (var (wx, wy) in ways) {
        var px = c.dx + wx * reach, py = c.dy + wy * reach;
        var pd = math.sqrt(px * px + py * py);
        var nearer = bd == null || pd < bd;
        if ((nearer || !exact && !room) && clear(px, py, r[i])) {
          room = true;
          if (nearer) (bx, by, bd) = (px, py, pd);
        }
      }
      if (!exact && !room) full[j] = true;
    }
    var at = count == 0
        ? Offset.zero
        : bd == null
            ? Offset(count * r[i] * 2, 0)
            : Offset(bx!, by!);
    placed[i] = at;
    count++;
    inTurn.add(i);
    file(i);
    // Kept in order of how near the middle its places reach, full ones
    // dropped as it goes.
    reach0[i] = at.distance - r[i];
    if (front.length > 64 &&
        front.where((j) => full[j]).length > front.length ~/ 2) {
      front.removeWhere((j) => full[j]);
    }
    var lo = 0, hi = front.length;
    while (lo < hi) {
      var mid = (lo + hi) >> 1;
      if (reach0[front[mid]] <= reach0[i]) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    front.insert(lo, i);
  }
  return (placed, r);
}

/// _packedExactly is how many circles _bubblePack places trying every one,
/// and _triedPast how many it tries round past that.
const _packedExactly = 200, _triedPast = 24;

/// _bubbleBounds is the box round the circles placed.
Rect _bubbleBounds(List<Offset?> placed, List<double> r) =>
    [
      for (var i = 0; i < placed.length; i++)
        if (placed[i] != null) Rect.fromCircle(center: placed[i]!, radius: r[i])
    ].fold<Rect?>(null, (a, b) => a == null ? b : a.expandToInclude(b)) ??
    Rect.zero;

/// _bubbleCircles is [pack], _bubblePack's of [values], scaled into
/// [area]: centres and radii, in the values' order.
List<(Offset, double)> _bubbleCircles(
    List<double> values, Rect area, (List<Offset?>, List<double>) pack) {
  var (placed, r) = pack;
  if (placed.every((c) => c == null)) {
    return [for (var _ in values) (area.center, 0.0)];
  }
  var bounds = _bubbleBounds(placed, r);
  var k = math.min(area.width / bounds.width, area.height / bounds.height);
  return [
    for (var i = 0; i < values.length; i++)
      placed[i] == null
          ? (area.center, 0.0)
          : (
              area.center + (placed[i]! - bounds.center) * k,
              r[i] * k,
            ),
  ];
}

/// paintBubbles is the circles packed together, the largest in the middle,
/// each named inside where it fits, else on a line beside it.
void paintBubbles(ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var values = chartSizes(e);
  // Packed once a reading: a pack is sized by the data.
  var circles = _bubbleCircles(values, area,
      keptBy(e.data, "bubble pack", null, () => _bubblePack(values)));
  for (var (i, (c, r)) in circles.indexed) {
    if (r <= 0) continue;
    var slice = sliceProgress(e, reveal, i, circles.length);
    if (slice.gone) continue;
    canvas.drawCircle(
        c, r * slice.size, Paint()..color = slice.tint(itemColour(e, i)));
    notePart(ChartPartKind.mark, Rect.fromCircle(center: c, radius: r),
        series: 0, index: i);
    if (slice.size < 1) continue;
    var lines = [
      if (e.showXLabels) e.data.categories[i],
      if (e.showValues) e.words.format(values[i]),
    ].join("\n");
    if (lines.isEmpty) continue;
    // Too small for its words, they go beside it on a line: a name broken
    // mid-word reads worse than none. Smaller first, down to six tenths,
    // while they still go inside (the shared label rule).
    var inside = e.words.label();
    var widest = lines
        .split(RegExp(r"\s+"))
        .map((w) => ChartWords.width(w, inside))
        .fold(0.0, math.max);
    var rows = lines.split("\n").length;
    var k = math.min(
        1.0,
        math.min(r * 1.6 / math.max(1, widest),
            r * 1.2 / (rows * inside.fontSize * 1.25)));
    if (k < 0.6) {
      var away = c - area.center;
      var dir =
          away.distance < 1e-6 ? const Offset(1, 0) : away / away.distance;
      var right = dir.dx >= 0;
      var from = c + dir * r;
      var at = c + dir * (r + e.labelSpec.fontSize * 1.2);
      var spec =
          e.words.label(TextAlignSpec.center, e.labelSpec.fontSize * 0.9);
      var words = lines.replaceAll("\n", " ");
      var w = ChartWords.width(words, spec);
      // Kept inside the chart: turned the other way where it would leave.
      if (right && at.dx + w + 6 > area.right) right = false;
      if (!right && at.dx - w - 6 < area.left) right = true;
      chartCallout(
          canvas,
          e,
          from,
          Offset(
              at.dx,
              at.dy.clamp(
                  area.top + spec.fontSize, area.bottom - spec.fontSize)),
          words,
          spec,
          right: right);
      continue;
    }
    ChartWords.write(
        canvas,
        lines,
        inside.copyWith(
            fontSize: inside.fontSize * k,
            color: inkOver(slice.tint(itemColour(e, i)))),
        Rect.fromCenter(center: c, width: r * 1.6, height: r * 1.2));
  }
}

/// paintBubbleRow is the circles side by side on one floor, so sizes compare.
void paintBubbleRow(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var v = chartSizes(e), n = v.length;
  var most = v.fold(0.0, math.max);
  if (most <= 0) return;
  var labelH = e.showXLabels ? e.labelSpec.fontSize * 1.8 : 0.0;
  var radii = [for (var x in v) math.sqrt(x / most)];
  var sum = radii.fold(0.0, (a, b) => a + b) * 2;
  var k = math.min((area.width - (n - 1) * 6) / math.max(1e-9, sum),
      (area.height - labelH) / 2);
  var x = area.left + (area.width - (sum * k + (n - 1) * 6)) / 2;
  var floor = area.bottom - labelH;
  for (var i = 0; i < n; i++) {
    var r = radii[i] * k;
    var p = sliceProgress(e, reveal, i, n);
    var c = Offset(x + r, floor - r);
    if (!p.gone) {
      notePart(ChartPartKind.mark, Rect.fromCircle(center: c, radius: r),
          series: 0, index: i);
      canvas.drawCircle(c, r * p.size.clamp(0.0, 1.0),
          Paint()..color = p.tint(itemColour(e, i)));
      if (e.showValues && r > e.valueSpec.fontSize * 1.1 && p.size > 0.9) {
        ChartWords.write(
            canvas,
            e.words.format(v[i]),
            e.words
                .figure(TextAlignSpec.center)
                .copyWith(color: inkOn(itemColour(e, i))),
            Rect.fromCircle(center: c, radius: r));
      }
      if (e.showXLabels) {
        ChartWords.write(
            canvas,
            e.data.categories[i],
            e.words.label(TextAlignSpec.center),
            Rect.fromCenter(
                center: Offset(c.dx, floor + labelH / 2),
                width: math.max(r * 2, 40),
                height: labelH));
      }
    }
    x += r * 2 + 6;
  }
}

/// paintBubbleClusters is the circles packed in a cluster a group, each
/// named above it, all on one scale so sizes compare.
void paintBubbleClusters(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal) {
  var clusters = _clustersOf(e);
  if (clusters.isEmpty) return;
  // Packed once a reading: a pack is sized by the data.
  var packs = keptBy(
      e.data,
      "bubble clusters",
      e.reading.groups,
      () => [
            for (var c in clusters) _bubblePack([for (var m in c.$2) m.$3])
          ]);
  var bounds = [for (var p in packs) _bubbleBounds(p.$1, p.$2)];
  // Laid out in a row, or a grid past three; one scale for them all.
  var cols = clusters.length <= 3
      ? clusters.length
      : math.sqrt(clusters.length).ceil();
  var rows = (clusters.length / cols).ceil();
  var titleH =
      clusters.any((c) => c.$1.isNotEmpty) ? e.labelSpec.fontSize * 2 : 0.0;
  var gap = area.width * 0.03;
  var cellW = (area.width - gap * (cols - 1)) / cols;
  var cellH = area.height / rows;
  var k = double.infinity;
  for (var b in bounds) {
    if (b.width <= 0 || b.height <= 0) continue;
    k = math.min(k, math.min(cellW / b.width, (cellH - titleH) / b.height));
  }
  if (!k.isFinite || k <= 0) return;
  var total = clusters.fold(0, (a, c) => a + c.$2.length), at = 0;
  for (var (ci, c) in clusters.indexed) {
    var cell = Rect.fromLTWH(area.left + (ci % cols) * (cellW + gap),
        area.top + (ci ~/ cols) * cellH, cellW, cellH);
    var room =
        Rect.fromLTRB(cell.left, cell.top + titleH, cell.right, cell.bottom);
    var (placed, r) = packs[ci];
    var b = bounds[ci];
    if (c.$1.isNotEmpty && e.showXLabels) {
      ChartWords.write(
          canvas,
          c.$1,
          e.words.label(TextAlignSpec.center).copyWith(weight: 700),
          Rect.fromLTWH(cell.left, cell.top, cell.width, titleH));
    }
    for (var (j, (i, s, v)) in c.$2.indexed) {
      var p = sliceProgress(e, reveal, at++, total);
      if (p.gone || placed[j] == null) continue;
      var centre = room.center + (placed[j]! - b.center) * k;
      var rad = r[j] * k;
      var fill = _clusterFill(e, i, s, ci, clusters.length);
      notePart(ChartPartKind.mark, Rect.fromCircle(center: centre, radius: rad),
          series: s, index: i);
      canvas.drawCircle(
          centre, rad * p.size.clamp(0.0, 1.0), Paint()..color = p.tint(fill));
      if (p.size < 0.9 || rad < e.labelSpec.fontSize * 1.4) continue;
      _clusterWords(canvas, e, i, s, v, centre, rad, fill);
    }
  }
}

/// _clustersOf is [e]'s clusters: each its name and its members as
/// (category, series, value). A group is the word in the column the chart
/// is coloured by; with none, each series is a group; with neither, one.
/// A cluster with nothing above nought is left out.
List<(String, List<(int, int, double)>)> _clustersOf(ChartElement e) {
  var d = e.data, n = d.categories.length;
  var clusters = <(String, List<(int, int, double)>)>[];
  if (e.reading.groups.any((g) => g.isNotEmpty)) {
    var v = chartSizes(e);
    var names = <String>{for (var i = 0; i < n; i++) e.reading.groupAt(i)};
    for (var g in names) {
      clusters.add((
        g,
        [
          for (var i = 0; i < n; i++)
            if (e.reading.groupAt(i) == g && v[i] > 0) (i, 0, v[i])
        ]
      ));
    }
  } else if (d.series.length > 1) {
    for (var s = 0; s < d.series.length; s++) {
      var v = chartSizes(e, s);
      clusters.add((
        d.series[s].name,
        [
          for (var i = 0; i < n; i++)
            if (v[i] > 0) (i, s, v[i])
        ]
      ));
    }
  } else {
    var v = chartSizes(e);
    clusters.add((
      "",
      [
        for (var i = 0; i < n; i++)
          if (v[i] > 0) (i, 0, v[i])
      ]
    ));
  }
  clusters.removeWhere((c) => c.$2.isEmpty);
  return clusters;
}

/// _clusterFill is the colour of category [i] of series [s] in cluster
/// [ci]: a colour a group, the colour-by's own, else the series', else the
/// palette's in turn; alone, a colour each as packed bubbles.
Color _clusterFill(ChartElement e, int i, int s, int ci, int clusters) =>
    e.reading.colourAt(i) ??
    (e.data.series.length > 1
        ? e.data.series[s].color
        : clusters > 1
            ? (ci < e.sliceColors.length
                ? e.sliceColors[ci]
                : chartPalette[ci % chartPalette.length])
            : itemColour(e, i));

/// _clusterWords writes a bubble's name, where every word of it fits (a
/// name broken mid-word reads worse than none), and its value, inside it.
void _clusterWords(ui.Canvas canvas, ChartElement e, int i, int s, double v,
    Offset centre, double rad, Color fill) {
  var spec = e.words.label(TextAlignSpec.center);
  var name = e.data.categories[i];
  var fits = name.split(RegExp(r"\s+")).every(
      (w) => layoutText(w, spec, maxWidth: double.infinity).width <= rad * 1.6);
  var lines = [
    if (e.showXLabels && fits) name,
    if (e.showValues) e.words.format(v, s),
  ].join("\n");
  ChartWords.write(canvas, lines, spec.copyWith(color: inkOn(fill)),
      Rect.fromCenter(center: centre, width: rad * 1.6, height: rad * 1.2));
}
