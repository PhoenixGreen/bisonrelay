part of 'chart_timeline.dart';

// chart_timeline_shapes.dart is the timeline ways that reshape the line:
// folded down the page (serpentine), split at today (progress), its
// busiest stretch drawn large (zoom), wound outwards (spiral), its two
// ends side by side (then and now), crowding drawn as a hill (strip), and
// each group from its own start (aligned).

// ---------------------------------------------------------- serpentine

/// _serpentine is the line folded down the page, a row at a time with a
/// half circle at each turn, drawing on as it plays.
void _serpentine(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, List<_Ev> evs) {
  var n = evs.length;
  var fs = e.labelSpec.fontSize, vs = e.valueSpec.fontSize;
  var per = (area.width / (fs * 10)).round().clamp(2, 6);
  if (n <= per) per = n;
  var rows = (n / per).ceil();
  var rowH = area.height / rows;
  var r = rowH / 2;
  var left = area.left + (rows > 1 ? r : 0),
      right = area.right - (rows > 1 ? r : 0);
  double yOf(int row) => area.top + rowH * row + rowH * 0.28;
  // The path, and how far along it each event sits.
  var path = Path()..moveTo(left, yOf(0));
  var along = <double>[];
  var run = 0.0;
  var rowLen = right - left, turn = math.pi * r;
  for (var row = 0; row < rows; row++) {
    var forward = row.isEven;
    var y = yOf(row);
    for (var j = 0; j < per && row * per + j < n; j++) {
      along.add(run + rowLen * (j + 0.5) / per);
    }
    path.lineTo(forward ? right : left, y);
    run += rowLen;
    if (row < rows - 1) {
      var x = forward ? right : left;
      path.arcToPoint(Offset(x, yOf(row + 1)),
          radius: Radius.circular(r), clockwise: forward);
      run += turn;
    }
  }
  var drawn = chartShowing(e, reveal);
  var reach = run * drawn;
  var line = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = math.max(3, fs * 0.3)
    ..strokeCap = StrokeCap.round
    ..color = e.axisColor;
  var total = 0.0;
  for (var m in path.computeMetrics()) {
    var take = (reach - total).clamp(0.0, m.length);
    if (take > 0) canvas.drawPath(m.extractPath(0, take), line);
    total += m.length;
  }
  var dot = math.max(5.0, fs * 0.5);
  var cell = rowLen / per;
  var labH = rowH * 0.62 - dot * 2;
  var need = vs * 1.4 + (e.showXLabels ? fs * 2.6 : 0);
  var fit = (labH / need).clamp(0.4, 1.0);
  for (var (k, v) in evs.indexed) {
    if (along[k] > reach + 0.5) continue;
    var p = sliceProgress(e, reveal, k, n);
    if (p.gone) continue;
    var row = k ~/ per, j = k % per;
    var t = (j + 0.5) / per;
    var x = row.isEven ? left + rowLen * t : right - rowLen * t;
    var y = yOf(row);
    var colour = p.tint(itemColour(e, v.i));
    canvas.drawCircle(Offset(x, y), dot + 2, Paint()..color = e.axisColor);
    canvas.drawCircle(
        Offset(x, y), dot * p.size.clamp(0.0, 1.0), Paint()..color = colour);
    notePart(ChartPartKind.mark,
        Rect.fromCircle(center: Offset(x, y), radius: dot * 1.6),
        series: 0, index: v.i);
    if (p.size < 1) continue;
    var top = y + dot * 2;
    var figH = vs * 1.4 * fit;
    ChartWords.write(
        canvas,
        _when(e, v.start),
        e.words
            .figure(TextAlignSpec.center, vs * fit)
            .copyWith(weight: 800, color: colour),
        Rect.fromLTWH(x - cell * 0.46, top, cell * 0.92, figH));
    if (e.showXLabels) {
      ChartWords.write(
          canvas,
          e.data.categories[v.i],
          e.words
              .label(TextAlignSpec.center, fs * fit)
              .copyWith(verticalAlign: VerticalAlignSpec.top),
          Rect.fromLTWH(
              x - cell * 0.46, top + figH, cell * 0.92, fs * 2.6 * fit));
    }
  }
}

// ------------------------------------------------------------ progress

/// timelineNow is today as a timeline of years reads it: the year, and how
/// far through it. Tests set it for a picture that keeps still; a clock
/// passed in would go through every painter for this one way's today.
@visibleForTesting
double Function() timelineNow = () {
  var t = DateTime.now();
  var start = DateTime(t.year);
  var days = DateTime(t.year + 1).difference(start).inDays;
  return t.year + t.difference(start).inDays / days;
};

/// _progress is the line solid up to today and dashed after, today marked,
/// past events filled and future ones rings. Dates that aren't years have
/// no today; the latest event stands for it.
void _progress(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, List<_Ev> evs) {
  var years = _years(evs);
  var now = years ? timelineNow() : evs.last.start;
  var fs = e.labelSpec.fontSize;
  var axisH = _axisHeight(e);
  var pillH = fs * 1.6;
  var plot = Rect.fromLTRB(
      area.left, area.top + pillH + 4, area.right, area.bottom - axisH);
  var sc = _scaleOf(evs, plot.left, plot.right, also: now, e: e);
  var y = plot.center.dy;
  var drawn = chartShowing(e, reveal);
  var xNow = sc.x(now);
  var reach = plot.left + plot.width * drawn;
  var solid = Paint()
    ..color = e.axisColor
    ..strokeWidth = math.max(3, fs * 0.28)
    ..strokeCap = StrokeCap.round;
  canvas.drawLine(
      Offset(plot.left, y), Offset(math.min(xNow, reach), y), solid);
  // Ahead, dashed and fainter.
  var dash = fs * 0.6;
  var faint = Paint()
    ..color = e.axisColor.withValues(alpha: e.axisColor.a * 0.5)
    ..strokeWidth = math.max(2, fs * 0.2)
    ..strokeCap = StrokeCap.round;
  for (var x = xNow; x < math.min(plot.right, reach); x += dash * 2) {
    canvas.drawLine(Offset(x, y), Offset(math.min(x + dash, reach), y), faint);
  }
  _stemmed(canvas, e, reveal, plot, y, sc, evs, hollow: (v) => v.start > now);
  if (reach >= xNow) {
    var accent =
        e.data.series.isEmpty ? e.axisColor : e.data.series.first.color;
    canvas.drawLine(
        Offset(xNow, area.top + pillH),
        Offset(xNow, plot.bottom),
        Paint()
          ..color = accent
          ..strokeWidth = 2);
    var said = years ? "Today" : "Latest";
    var spec =
        e.words.label(TextAlignSpec.center, fs * 0.85).copyWith(weight: 800);
    var w = ChartWords.width(said, spec) + fs;
    var pill = Rect.fromLTWH(
        math.max(area.left, math.min(xNow - w / 2, area.right - w)),
        area.top,
        w,
        pillH);
    canvas.drawRRect(RRect.fromRectAndRadius(pill, Radius.circular(pillH / 2)),
        Paint()..color = accent);
    ChartWords.write(canvas, said, spec.copyWith(color: inkOn(accent)), pill);
  }
  _axis(canvas, e, sc, plot.bottom + 2, years, drawn);
}

// ---------------------------------------------------------------- zoom

/// _window is the busiest third of [evs]' span: the most events in it.
(double, double) _window(List<_Ev> evs) {
  var lo = evs.first.start, hi = evs.map((v) => v.last).reduce(math.max);
  var span = hi - lo;
  if (span <= 0) return chartSpan(lo - 1, hi + 1);
  var w = span / 3;
  var best = (lo, lo + w), most = -1;
  // The events are in order of start: those in each window run from the
  // first starting where it starts to the last starting by its end.
  var from = 0, to = 0;
  for (var v in evs) {
    var a = v.start, b = v.start + w;
    while (evs[from].start < a) {
      from++;
    }
    while (to < evs.length && evs[to].start <= b) {
      to++;
    }
    if (to - from > most) {
      most = to - from;
      best = (a, b);
    }
  }
  // A little room either side of what is in it, within the numbers there are.
  return (
    math.max(-double.maxFinite, best.$1 - w * 0.08),
    math.min(double.maxFinite, best.$2 + w * 0.08)
  );
}

/// _zoom is the whole story along a thin strip at the top, its busiest stretch
/// lit and drawn large under it with its events named: focus and context.
void _zoom(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, List<_Ev> evs) {
  var fs = e.labelSpec.fontSize;
  var stripH = math.max(fs * 3.2, area.height * 0.2);
  var strip = Rect.fromLTWH(area.left, area.top, area.width, stripH);
  var whole = _scaleOf(evs, strip.left + 6, strip.right - 6);
  var (w0, w1) = _window(evs);
  var y0 = strip.top + stripH * 0.42;
  var drawn = chartShowing(e, reveal);
  canvas.drawLine(
      Offset(whole.left, y0),
      Offset(whole.left + (whole.right - whole.left) * drawn, y0),
      Paint()
        ..color = e.words.quiet(0.5)
        ..strokeWidth = 1.5);
  var lit = Rect.fromLTRB(whole.x(w0), strip.top + 2, whole.x(w1), y0 + 8);
  var accent = e.data.series.isEmpty ? e.axisColor : e.data.series.first.color;
  canvas.drawRRect(RRect.fromRectAndRadius(lit, const Radius.circular(4)),
      Paint()..color = accent.withValues(alpha: 0.16));
  canvas.drawRRect(
      RRect.fromRectAndRadius(lit, const Radius.circular(4)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = accent.withValues(alpha: 0.7));
  for (var v in evs) {
    var x = whole.x(v.start);
    canvas.drawLine(
        Offset(x, y0 - 6),
        Offset(x, y0 + 6),
        Paint()
          ..color = itemColour(e, v.i)
          ..strokeWidth = 2);
  }
  var small = e.words
      .label(TextAlignSpec.center, fs * 0.75)
      .copyWith(color: e.words.quiet(0.7));
  ChartWords.write(canvas, _when(e, evs.first.start), small,
      Rect.fromLTWH(whole.left, y0 + 8, fs * 4, fs * 1.2));
  ChartWords.write(canvas, _when(e, evs.map((v) => v.last).reduce(math.max)),
      small, Rect.fromLTWH(whole.right - fs * 4, y0 + 8, fs * 4, fs * 1.2));
  var axisH = _axisHeight(e);
  var detail = Rect.fromLTRB(
      area.left, strip.bottom + fs * 1.6, area.right, area.bottom - axisH);
  var inside = [
    for (var v in evs)
      if (v.start >= w0 && v.start <= w1) v
  ];
  var sc = _Scale(w0, w1, detail.left + 6, detail.right - 6);
  // The lit stretch opening out onto it.
  canvas.drawPath(
      Path()
        ..moveTo(lit.left, lit.bottom)
        ..lineTo(detail.left, detail.top)
        ..lineTo(detail.right, detail.top)
        ..lineTo(lit.right, lit.bottom)
        ..close(),
      Paint()..color = accent.withValues(alpha: 0.06));
  var y = detail.center.dy;
  canvas.drawLine(
      Offset(detail.left, y),
      Offset(detail.left + detail.width * drawn, y),
      Paint()
        ..color = e.axisColor
        ..strokeWidth = math.max(2, fs * 0.15));
  _stemmed(canvas, e, reveal, detail, y, sc, inside);
  // Those outside it still noted, as marks the Charts tab can find.
  for (var v in evs) {
    if (v.start >= w0 && v.start <= w1) continue;
    notePart(ChartPartKind.mark,
        Rect.fromCircle(center: Offset(whole.x(v.start), y0), radius: 6),
        series: 0, index: v.i);
  }
  _axis(canvas, e, sc, detail.bottom + 2, _years(evs), drawn);
}

// -------------------------------------------------------------- spiral

/// _spiral is time wound outwards from the middle, a turn every so many
/// years: its rhythm is easier to see than its gaps. It bends lengths, so
/// it is for the look, not for comparing.
void _spiral(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, List<_Ev> evs) {
  var (lo, hi) =
      chartSpan(evs.first.start, evs.map((v) => v.last).reduce(math.max));
  var c = area.center;
  var fs = e.labelSpec.fontSize;
  var outer = area.shortestSide / 2 - fs * 2.2;
  var inner = outer * 0.16;
  var turns = (evs.length / 4).clamp(1.5, 3.0);
  Offset at(double u) {
    var a = -math.pi / 2 + u * turns * 2 * math.pi;
    var r = inner + (outer - inner) * u;
    return c + Offset(math.cos(a), math.sin(a)) * r;
  }

  double u(double v) => chartAlong(v, lo, hi).clamp(0.0, 1.0);
  var drawn = chartShowing(e, reveal);
  var path = Path();
  const steps = 240;
  for (var k = 0; k <= steps * drawn; k++) {
    var p = at(k / steps);
    k == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
  }
  canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(2, fs * 0.18)
        ..strokeCap = StrokeCap.round
        ..color = e.words.quiet(0.45));
  var dot = math.max(4.0, fs * 0.45);
  var placer = LabelPlacer(area, keepClear: [
    for (var v in evs) Rect.fromCircle(center: at(u(v.start)), radius: dot)
  ]);
  var labSpec = e.words.label(TextAlignSpec.center, fs * 0.85);
  var figSpec = e.words
      .figure(TextAlignSpec.center, e.valueSpec.fontSize * 0.85)
      .copyWith(weight: 800);
  for (var (k, v) in evs.indexed) {
    if (u(v.start) > drawn + 1e-6) continue;
    var p = sliceProgress(e, reveal, k, evs.length);
    if (p.gone) continue;
    var colour = p.tint(itemColour(e, v.i));
    var o = at(u(v.start));
    canvas.drawCircle(o, dot * p.size.clamp(0.0, 1.0), Paint()..color = colour);
    notePart(ChartPartKind.mark, Rect.fromCircle(center: o, radius: dot * 1.6),
        series: 0, index: v.i);
    if (p.size < 1) continue;
    var name = e.showXLabels ? e.data.categories[v.i] : "";
    var when = _when(e, v.start);
    var w = math.max(
            ChartWords.width(name, labSpec), ChartWords.width(when, figSpec)) +
        6;
    var h =
        (name.isEmpty ? 0 : labSpec.fontSize * 1.3) + figSpec.fontSize * 1.3;
    // Away from the middle first.
    var out = o - c;
    var d = out.distance < 1 ? const Offset(0, -1) : out / out.distance;
    var reach = dot + 4;
    var first = Rect.fromCenter(
        center: o + d * (reach + math.max(w, h) / 2), width: w, height: h);
    var got =
        placer.place([first, ...LabelPlacer.around(o, Size(w, h), reach)]);
    if (got == null) continue;
    ChartWords.write(canvas, when, figSpec.copyWith(color: colour),
        Rect.fromLTWH(got.left, got.top, got.width, figSpec.fontSize * 1.3));
    if (name.isNotEmpty) {
      ChartWords.write(
          canvas,
          name,
          labSpec,
          Rect.fromLTWH(got.left, got.top + figSpec.fontSize * 1.3, got.width,
              labSpec.fontSize * 1.3));
    }
  }
}

// -------------------------------------------------------- then and now

/// _thenNow is the first event and the last side by side, large, with the
/// time between and how much the number changed on the line joining them;
/// the events between as small marks on that line.
void _thenNow(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, List<_Ev> evs) {
  var d = e.data;
  var first = evs.first, last = evs.last;
  var s = d.series.length - 1;
  double? value(_Ev v) =>
      s <= 0 || d.valueAt(s, v.i).isNaN ? null : d.valueAt(s, v.i);
  var fs = e.labelSpec.fontSize, vs = e.valueSpec.fontSize;
  var cardW = area.width * 0.34;
  var left = Rect.fromLTWH(area.left, area.top, cardW, area.height);
  var right = Rect.fromLTWH(area.right - cardW, area.top, cardW, area.height);
  var p = chartShowing(e, reveal);
  _thenNowCard(canvas, e, reveal, left, first, "Then", 0);
  _thenNowCard(canvas, e, reveal, right, last, "Now", 1);
  // Between: the line, the events on it, the years and the change.
  var a = Offset(left.right + fs, area.center.dy),
      b = Offset(right.left - fs, area.center.dy);
  canvas.drawLine(
      a,
      Offset.lerp(a, b, p)!,
      Paint()
        ..color = e.words.quiet(0.5)
        ..strokeWidth = 2);
  var span = last.start - first.start;
  for (var v in evs.skip(1).take(math.max(0, evs.length - 2))) {
    var t = span <= 0 ? 0.5 : chartAlong(v.start, first.start, last.start);
    if (t > p) continue;
    var x = Offset.lerp(a, b, t)!;
    canvas.drawCircle(x, 3.5, Paint()..color = itemColour(e, v.i));
    notePart(ChartPartKind.mark, Rect.fromCircle(center: x, radius: 6),
        series: 0, index: v.i);
  }
  if (p < 1) return;
  var mid = Rect.fromCenter(
      center: (a + b) / 2 - Offset(0, fs * 1.4),
      width: (b - a).distance,
      height: fs * 1.6);
  ChartWords.write(
      canvas,
      _gapWords(span, _years(evs), e),
      e.words.label(TextAlignSpec.center, fs * 0.95).copyWith(weight: 700),
      mid);
  if (value(first) case var x0?) {
    if (value(last) case var x1?) {
      var change = x1 - x0;
      var by = x0 != 0 && x1 / x0 >= 2
          ? "×${(x1 / x0).toStringAsFixed(x1 / x0 >= 10 ? 0 : 1)}"
          : "${change >= 0 ? "+" : ""}${formatSeries(e, s, change)}";
      ChartWords.write(
          canvas,
          by,
          e.words.figure(TextAlignSpec.center, vs * 1.1).copyWith(weight: 800),
          mid.shift(Offset(0, fs * 2.8)));
    }
  }
}

/// _thenNowCard is one end's card: "Then" or "Now", its date large, its
/// name, its number and its point name, shrunk together to fit, fading in
/// as end [k] of two arrives.
void _thenNowCard(ui.Canvas canvas, ChartElement e, double reveal, Rect r,
    _Ev v, String said, int k) {
  var d = e.data;
  var s = d.series.length - 1;
  var fs = e.labelSpec.fontSize, vs = e.valueSpec.fontSize;
  var number = s <= 0 || d.valueAt(s, v.i).isNaN ? null : d.valueAt(s, v.i);
  var sp = sliceProgress(e, reveal, k, 2);
  if (sp.gone) return;
  var colour = itemColour(e, v.i);
  canvas.saveLayer(r.inflate(2),
      Paint()..color = Color.fromRGBO(0, 0, 0, sp.alpha * sp.size.clamp(0, 1)));
  canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(12)),
      Paint()..color = colour.withValues(alpha: 0.12));
  canvas.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromLTWH(r.left, r.top, r.width, 5), const Radius.circular(3)),
      Paint()..color = colour);
  notePart(ChartPartKind.mark, r, series: 0, index: v.i);
  var inner = r.deflate(math.min(fs, r.width * 0.08));
  var lines = <(String, TextSpec, double)>[
    (
      said,
      e.words
          .label(TextAlignSpec.center, fs * 0.8)
          .copyWith(color: e.words.quiet(0.7)),
      1.3
    ),
    (
      _when(e, v.start),
      e.words
          .figure(TextAlignSpec.center, vs * 2.4)
          .copyWith(weight: 800, color: colour),
      1.15
    ),
    if (e.showXLabels)
      (
        d.categories[v.i],
        e.words.label(TextAlignSpec.center, fs * 1.1).copyWith(weight: 700),
        1.4
      ),
    if (number case var x?)
      (
        formatSeries(e, s, x),
        e.words.figure(TextAlignSpec.center, vs * 1.3).copyWith(weight: 700),
        1.4
      ),
    if (e.reading.pointNameAt(v.i).isNotEmpty)
      (
        e.reading.pointNameAt(v.i),
        e.words
            .label(TextAlignSpec.center, fs * 0.85)
            .copyWith(color: e.words.quiet(0.75))
            .copyWith(verticalAlign: VerticalAlignSpec.top),
        3.6
      ),
  ];
  var need = lines.fold(0.0, (t, l) => t + l.$2.fontSize * l.$3);
  var fit = (inner.height / need).clamp(0.4, 1.0);
  var y = inner.top + (inner.height - need * fit) / 2;
  for (var (words, spec, h) in lines) {
    var hh = spec.fontSize * h * fit;
    ChartWords.write(
        canvas,
        words,
        spec.copyWith(fontSize: spec.fontSize * fit),
        Rect.fromLTWH(inner.left, y, inner.width, hh));
    y += hh;
  }
  canvas.restore();
}

// --------------------------------------------------------------- strip

/// _strip is every event a thin tick along one line, with how crowded each
/// stretch is drawn as a soft hill over it. Only the first, the last and
/// the largest are named, where there is room.
void _strip(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, List<_Ev> evs) {
  var d = e.data;
  var s = d.series.length - 1;
  double value(_Ev v) =>
      s <= 0 || d.valueAt(s, v.i).isNaN ? 0 : d.valueAt(s, v.i).abs();
  var fs = e.labelSpec.fontSize;
  var axisH = _axisHeight(e);
  var plot = Rect.fromLTRB(
      area.left, area.top + fs * 1.6, area.right, area.bottom - axisH);
  var sc = _scaleOf(evs, plot.left, plot.right, e: e);
  var base = plot.top + plot.height * 0.72;
  var tick = plot.height * 0.16;
  var drawn = chartShowing(e, reveal);
  var reach = plot.left + plot.width * drawn;
  // How crowded: a gentle hill from the events near each place.
  var accent = e.data.series.isEmpty ? e.axisColor : e.data.series.first.color;
  var bw = (sc.hi - sc.lo) / 14;
  double density(double v) {
    var t = 0.0;
    for (var x in evs) {
      var z = (v - x.start) / bw;
      t += math.exp(-z * z / 2);
    }
    return t;
  }

  var peak = 0.0;
  const steps = 120;
  var ds = [
    for (var k = 0; k <= steps; k++)
      density(sc.lo + (sc.hi - sc.lo) * k / steps)
  ];
  for (var v in ds) {
    peak = math.max(peak, v);
  }
  if (peak > 0) {
    var hillTop = plot.top + fs * 0.4;
    var hill = Path()..moveTo(sc.left, base - tick);
    for (var k = 0; k <= steps; k++) {
      var x = sc.left + (sc.right - sc.left) * k / steps;
      if (x > reach) break;
      hill.lineTo(x, base - tick - (base - tick - hillTop) * ds[k] / peak);
    }
    hill.lineTo(math.min(reach, sc.right), base - tick);
    hill.close();
    canvas.drawPath(hill, Paint()..color = accent.withValues(alpha: 0.14));
  }
  canvas.drawLine(
      Offset(plot.left, base),
      Offset(reach, base),
      Paint()
        ..color = e.words.quiet(0.5)
        ..strokeWidth = 1.2);
  for (var (k, v) in evs.indexed) {
    var x = sc.x(v.start);
    if (x > reach + 0.5) continue;
    var p = sliceProgress(e, reveal, k, evs.length);
    if (p.gone) continue;
    canvas.drawLine(
        Offset(x, base - tick * p.size.clamp(0.0, 1.0)),
        Offset(x, base),
        Paint()
          ..color = p.tint(itemColour(e, v.i)).withValues(alpha: 0.85)
          ..strokeWidth = math.max(1.5, fs * 0.14));
    notePart(ChartPartKind.mark, Rect.fromLTRB(x - 3, base - tick, x + 3, base),
        series: 0, index: v.i);
  }
  // A few named: the first, the last, then the largest.
  var named = <_Ev>[evs.first, if (evs.length > 1) evs.last];
  var byValue = [...evs]..sort((a, b) => value(b).compareTo(value(a)));
  for (var v in byValue) {
    if (named.length >= 5) break;
    if (!named.contains(v) && value(v) > 0) named.add(v);
  }
  var placer = LabelPlacer(plot);
  var spec = e.words.label(TextAlignSpec.center, fs * 0.85);
  if (drawn >= 1 && e.showXLabels) {
    for (var v in named) {
      var words = "${d.categories[v.i]} ${_when(e, v.start)}";
      var size = labelSize(words, spec);
      var x = sc.x(v.start);
      var got = placer.place([
        Rect.fromLTWH(x - size.width / 2, base + 4, size.width, size.height),
        Rect.fromLTWH(x + 4, base + 4, size.width, size.height),
        Rect.fromLTWH(x - size.width - 4, base + 4, size.width, size.height),
      ]);
      if (got == null) continue;
      ChartWords.write(canvas, words, spec, got);
    }
  }
  ChartWords.write(
      canvas,
      "${evs.length} events",
      e.words
          .label(TextAlignSpec.left, fs * 0.85)
          .copyWith(color: e.words.quiet(0.7)),
      Rect.fromLTWH(area.left, area.top, area.width / 2, fs * 1.4));
  _axis(canvas, e, sc, plot.bottom + 2, _years(evs), drawn);
}

// ------------------------------------------------------------- aligned

/// _aligned is each group's events from that group's first, a lane each,
/// all starting at nought: how long each took to reach each step.
void _aligned(
    ui.Canvas canvas, Rect area, ChartElement e, double reveal, List<_Ev> evs) {
  var groups = _groupsOf(e, evs);
  var starts = <String, double>{};
  for (var v in evs) {
    var g = groups.length == 1 ? "" : e.reading.groupAt(v.i);
    starts[g] = math.min(starts[g] ?? double.infinity, v.start);
  }
  double from(_Ev v) =>
      starts[groups.length == 1 ? "" : e.reading.groupAt(v.i)] ?? v.start;
  var moved = [
    for (var v in evs)
      _Ev(v.i, math.min(double.maxFinite, v.start - from(v)),
          v.end == null ? null : math.min(double.maxFinite, v.end! - from(v)))
  ];
  var axisH = _axisHeight(e);
  var gutter = groups.length > 1 ? _gutter(e, groups, area.width * 0.26) : 0.0;
  var plot = Rect.fromLTRB(
      area.left + gutter, area.top, area.right, area.bottom - axisH);
  var lo = 0.0, hi = moved.map((v) => v.last).reduce(math.max);
  if (hi <= 0) hi = 1;
  var sc = _Scale(lo - hi * 0.03, math.min(double.maxFinite, hi * 1.04),
      plot.left + 4, plot.right);
  var laneH = plot.height / groups.length;
  var spec = e.words.label(TextAlignSpec.left).copyWith(weight: 700);
  var zero = sc.x(0);
  canvas.drawLine(
      Offset(zero, plot.top),
      Offset(zero, plot.bottom),
      Paint()
        ..color = e.words.quiet(0.5)
        ..strokeWidth = 1.5);
  var k0 = 0;
  for (var (g, name) in groups.indexed) {
    var lane =
        Rect.fromLTWH(plot.left, plot.top + laneH * g, plot.width, laneH);
    if (g.isOdd) canvas.drawRect(lane, Paint()..color = e.words.quiet(0.06));
    var mine = [
      for (var v in moved)
        if (groups.length == 1 || e.reading.groupAt(v.i) == name) v
    ]..sort((a, b) => a.start.compareTo(b.start));
    if (gutter > 0) {
      ChartWords.write(canvas, name, spec,
          Rect.fromLTWH(area.left, lane.top, gutter - 6, lane.height));
    }
    _spanRows(canvas, e, reveal, lane.deflate(laneH * 0.08), sc, mine, k0,
        evs.length);
    k0 += mine.length;
  }
  // Its axis in time since the start: "+3 yrs".
  var y = plot.bottom + 2;
  var drawn = chartShowing(e, reveal);
  var line = Paint()
    ..color = e.words.quiet(0.45)
    ..strokeWidth = 1.2;
  canvas.drawLine(Offset(sc.left, y),
      Offset(sc.left + (sc.right - sc.left) * drawn, y), line);
  var small = e.words
      .label(TextAlignSpec.center, e.labelSpec.fontSize * 0.85)
      .copyWith(color: e.words.quiet(0.7));
  var room = e.labelSpec.fontSize * 4.5;
  var years = _years(evs);
  var step = _step(hi, ((sc.right - sc.left) / room).floor().clamp(2, 10),
      whole: years);
  for (var v in chartSteps(0, hi + 1e-9, step)) {
    var x = sc.x(v);
    canvas.drawLine(Offset(x, y), Offset(x, y + 5), line);
    ChartWords.write(
        canvas,
        v == 0 ? "start" : "+${_gapWords(v, years, e).replaceAll("+", "")}",
        small,
        Rect.fromCenter(
            center: Offset(x, y + 5 + small.fontSize * 0.75),
            width: room,
            height: small.fontSize * 1.5));
  }
}
