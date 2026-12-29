part of 'chart_cartesian.dart';

// chart_lines.dart draws the lines on axes, with their areas, bands, dots
// and values, and the scatter's points: where each point sits, the runs
// a gap breaks, and the path each run is stroked along (smoothed, stepped,
// or dashed where it is an estimate).

/// _lines draws the line, area and scatter types for the series in [which],
/// each by its own type, so one can be an area and the next a scatter.
void _lines(ui.Canvas canvas, Rect plot, _ValueRange range, ChartElement e,
    List<int> which, double reveal,
    [List<double>? seriesReveal]) {
  var data = e.data;
  var n = data.categories.length;
  if (n == 0) return;

  // By its number for a scatter by numbers; else mid-slot, in line with bars.
  var across = _acrossRangeOf(e);
  var acrossAt = across == null ? null : _acrossValuesOf(e);
  double xAt(int i) => acrossAt != null
      ? plot.left + plot.width * across!.fraction(acrossAt[i])
      // Part-way to a new place while the chart plays (ChartReading.slots).
      : plot.left +
          plot.width * (n == 1 ? 0.5 : (e.reading.slotAt(i) + 0.5) / n);
  double yAt(double v) =>
      plot.bottom - plot.height * range.fraction(v).clamp(-0.2, 1.2);

  var animation = e.animation;
  // An offset series is still arriving after the chart's own reveal has
  // reached one, so the gate cannot be the chart's reveal alone.
  var animating = animation.on && (reveal < 1 || seriesReveal != null);

  for (var at = 0; at < which.length; at++) {
    var s = which[at];
    var series = data.series[s];
    var kind = series.typeIn(e.type);
    // An empty cell is a hole in the line. [points] stays full length so
    // indexes match the rows; [present] says which are real.
    var present = [for (var i = 0; i < n; i++) data.hasValueAt(s, i)];
    var points = [
      for (var i = 0; i < n; i++)
        Offset(xAt(i), yAt(present[i] ? data.valueAt(s, i) : 0)),
    ];
    if (points.isEmpty || !present.contains(true)) continue;

    // Lines are staggered by series, except a scatter under a scrambling
    // preset, where each dot is its own item across all series.
    var perPoint = animation.preset.scrambles && kind == ChartType.scatter;
    var mine = _revealOf(seriesReveal, s, reveal);
    var progress = animating && !perPoint
        ? animation.progressAt(mine, at, which.length)
        : 1.0;
    if (animating && !perPoint && progress <= 0) continue;

    var line = _SeriesLine(canvas, plot, e, s, at, which.length, kind, present,
        points, animating, perPoint, mine, progress);
    if (kind == ChartType.scatter) {
      line.scatterExtras();
    } else {
      line.stroke(xAt, yAt, (k) => _revealOf(seriesReveal, k, reveal), which);
    }
    line.noteMarks();
    if (kind == ChartType.scatter ||
        e.showValues ||
        series.pointsOn(e.showPoints)) {
      line.dots();
    }
  }
}

/// _SeriesLine is one series as _lines draws it: its points as they have
/// arrived, which of them read, its colour and weight. Each part of it is
/// drawn by its own method, in the order they stack.
class _SeriesLine {
  final ui.Canvas canvas;
  final Rect plot;
  final ChartElement e;
  final int s, at, count;
  final ChartType kind;
  final ChartSeries series;

  /// present is which points read: a gap, or (drawn on) one not reached
  /// yet, has no dot, value or part.
  final List<bool> present;

  /// seated is the settled points, before a preset lifts them: a band is
  /// drawn between two settled lines, since its other edge is never lifted.
  final List<Offset> seated;
  final bool animating, perPoint;
  final double mine, progress;
  late final List<Offset> points;
  late final double alpha;
  late final Color colour;
  late final double weight;

  _SeriesLine(
      this.canvas,
      this.plot,
      this.e,
      this.s,
      this.at,
      this.count,
      this.kind,
      this.present,
      this.seated,
      this.animating,
      this.perPoint,
      this.mine,
      this.progress)
      : series = e.data.series[s] {
    var lifted = seated, fade = 1.0;
    if (animating) {
      switch (e.animation.preset) {
        case ChartAnimationPreset.fadeIn || ChartAnimationPreset.morph:
          fade = progress.clamp(0.0, 1.0);
        case ChartAnimationPreset.grow:
        case ChartAnimationPreset.popIn:
        case ChartAnimationPreset.random:
          // Up out of the baseline, as bars; a per-point scatter dot by dot.
          lifted = [
            for (var point in seated)
              Offset(
                  point.dx, plot.bottom - (plot.bottom - point.dy) * progress),
          ];
        case ChartAnimationPreset.drawOn:
        case ChartAnimationPreset.none:
        case ChartAnimationPreset.wipe:
        case ChartAnimationPreset.sweep:
          break;
      }
    }
    points = lifted;
    alpha = fade;
    colour = alpha >= 1
        ? series.color
        : series.color.withValues(alpha: series.color.a * alpha);
    weight = series.widthOn(e.strokeWidth);
  }

  /// scatterExtras is what ChartDesign adds under a scatter's dots: its
  /// points joined in row order, a straight trend, and once, dashed lines
  /// at the averages.
  void scatterExtras() {
    var n = points.length;
    var dots = [
      for (var i = 0; i < n; i++)
        if (present[i]) points[i]
    ];
    var faint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1, weight * 0.6)
      ..color =
          colour.withValues(alpha: colour.a * 0.7 * progress.clamp(0.0, 1.0));
    if (e.design.connect && dots.length > 1) {
      canvas.drawPath(_linePath(dots, false), faint);
    }
    if (e.design.trend && dots.length > 1) {
      var mx = dots.fold(0.0, (a, p) => a + p.dx) / dots.length;
      var my = dots.fold(0.0, (a, p) => a + p.dy) / dots.length;
      var sxx = 0.0, sxy = 0.0;
      for (var p in dots) {
        sxx += (p.dx - mx) * (p.dx - mx);
        sxy += (p.dx - mx) * (p.dy - my);
      }
      if (sxx > 0) {
        var k = sxy / sxx;
        double yAt(double x) =>
            (my + k * (x - mx)).clamp(plot.top, plot.bottom);
        canvas.drawLine(
            Offset(plot.left, yAt(plot.left)),
            Offset(plot.right, yAt(plot.right)),
            faint..strokeWidth = math.max(1.2, weight * 0.7));
      }
    }
    if (e.design.quadrants && at == 0 && dots.isNotEmpty) {
      var mx = dots.fold(0.0, (a, p) => a + p.dx) / dots.length;
      var my = dots.fold(0.0, (a, p) => a + p.dy) / dots.length;
      var dash = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = e.axisColor.withValues(alpha: 0.7);
      canvas.drawPath(
          _dashed(
              Path()
                ..moveTo(mx, plot.top)
                ..lineTo(mx, plot.bottom),
              1.4),
          dash);
      canvas.drawPath(
          _dashed(
              Path()
                ..moveTo(plot.left, my)
                ..lineTo(plot.right, my),
              1.4),
          dash);
    }
  }

  /// stroke draws a line or area series: the band to the next line, the
  /// area's fill, then the line itself, solid and dashed where it touches an
  /// estimate. Drawn on, the points not reached yet stop being [present].
  /// [revealOf] is a series' own arrival, for the band's other edge.
  void stroke(double Function(int) xAt, double Function(double) yAt,
      double Function(int) revealOf, List<int> which) {
    var data = e.data, n = points.length;
    // Steps (ChartDesign.step): flat to the next point, then up or down.
    var stepped = e.design.step && kind == ChartType.line;
    var smooth = !stepped && series.smoothOn(e.smooth) && kind.usesSmooth;
    // path is the whole line: the area is closed from it and drawing-on
    // measures along it. The stroke is split into solid and dashed
    // stretches, dashed where it touches an estimate.
    var path = Path();
    var solid = Path();
    var dashed = Path();
    var marks = data.marksEstimates;
    for (var run in _runs()) {
      if (run.length < 2) continue;
      var pts = [for (var i in run) points[i]];
      path.addPath(
          _linePath(stepped ? _stepped(pts) : pts, smooth), Offset.zero);
      for (var k = 0; k < run.length - 1; k++) {
        var soft =
            marks && (data.isEstimated(run[k]) || data.isEstimated(run[k + 1]));
        (soft ? dashed : solid).addPath(
            stepped
                ? _linePath(_stepped([pts[k], pts[k + 1]]), false)
                : _segmentPath(pts, k, smooth),
            Offset.zero);
      }
    }
    // Which points have readings, before drawing-on hides the ones not
    // reached. The band is built from this, and fades in (see _bandFade).
    var whole = [...present];

    var drawnTo = double.infinity;
    if (animating &&
        e.animation.preset == ChartAnimationPreset.drawOn &&
        progress < 1) {
      // Drawn on from the start, the line cut at its tip; the styled
      // strokes, a path per stretch, are clipped at drawnTo below.
      path = _trimmed(path, progress);
      drawnTo = _lastX(path);
      for (var i = 0; i < n; i++) {
        if (points[i].dx > drawnTo) present[i] = false;
      }
    }
    var shader = seriesShader(series, plot, alpha: alpha);
    if (series.band) _band(whole, xAt, yAt, revealOf, which);
    if (kind == ChartType.area) _areaFill(path, shader);
    var paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = weight
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = underShader(colour, shader)
      // Across the plot, not per segment.
      ..shader = shader;
    // The series' own line style. A dashed or dotted series keeps its
    // pattern over an estimated stretch; faintness alone marks it.
    var pattern = series.lineStyle.pattern;
    if (!marks && pattern == null) {
      canvas.drawPath(path, paint);
      return;
    }
    var clipped = drawnTo.isFinite;
    if (clipped) {
      canvas.save();
      // Only the tip edge matters; the others are generous.
      canvas.clipRect(Rect.fromLTRB(plot.left - weight * 2,
          plot.top - plot.height, drawnTo, plot.bottom + plot.height));
    }
    canvas.drawPath(
        pattern == null ? solid : _dashed(solid, weight, pattern), paint);
    canvas.drawPath(
        _dashed(dashed, weight, pattern ?? _estimatedDash),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = weight
          // Round, or a dot (a near-zero dash) is invisible: see pattern.
          ..strokeCap = pattern == null ? StrokeCap.butt : StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = underShader(
              colour.withValues(alpha: colour.a * _estimatedFade * 2), shader)
          ..shader = shader);
    if (clipped) canvas.restore();
  }

  /// _runs is the reading points in runs, a path each, so no line crosses
  /// a gap; a run of one is a dot.
  List<List<int>> _runs() {
    var runs = <List<int>>[];
    for (var i = 0; i < points.length; i++) {
      if (!present[i]) continue;
      if (runs.isEmpty || i == 0 || !present[i - 1]) runs.add(<int>[]);
      runs.last.add(i);
    }
    return runs;
  }

  /// _band is the band between this line and the next drawn one, shaded
  /// from this series' colour to the next's, and drawn under both lines.
  /// [whole] is which points read, before drawing on hides any.
  void _band(
      List<bool> whole,
      double Function(int) xAt,
      double Function(double) yAt,
      double Function(int) revealOf,
      List<int> which) {
    var data = e.data;
    var next = _nextDrawn(data, s);
    var settled = !animating
        ? 1.0
        : _bandFade(
            revealOf(s), next < 0 ? 1.0 : revealOf(next), e, which, at, next);
    if (next < 0 || settled <= 0) return;
    var pair = _bandPath(
      data, next, seated, whole, points.length, xAt, yAt,
      // Each edge curved as its line is.
      series.smoothOn(e.smooth) && kind.usesSmooth,
      data.series[next].smoothOn(e.smooth) &&
          data.series[next].typeIn(e.type).usesSmooth,
    );
    if (pair == null) return;
    var wash = 0.30 * alpha * settled;
    canvas.drawPath(
        pair,
        Paint()
          ..shader =
              ui.Gradient.linear(Offset(0, plot.top), Offset(0, plot.bottom), [
            colour.withValues(alpha: colour.a * wash),
            data.series[next].color
                .withValues(alpha: data.series[next].color.a * wash),
          ]));
  }

  /// _areaFill is an area's fill under [path], closed at the line's tip,
  /// not its last point, so the fill keeps pace as it is drawn on.
  void _areaFill(Path path, Shader? shader) {
    var drawn = [
      for (var i = 0; i < points.length; i++)
        if (present[i]) points[i]
    ];
    if (drawn.isEmpty) drawn = [points.first];
    var tip = _pathEnd(path) ?? drawn.last;
    var fill = Path.from(path)
      ..lineTo(tip.dx, plot.bottom)
      ..lineTo(drawn.first.dx, plot.bottom)
      ..close();
    // Shares of the whole: solid bands, each over the next (chart_painter
    // stacks them); else the series' gradient, or a fade to nothing.
    if (e.way == ChartWay.areaShare) {
      canvas.drawPath(fill, Paint()..color = colour);
      return;
    }
    canvas.drawPath(
        fill,
        Paint()
          ..shader = shader ??
              ui.Gradient.linear(Offset(0, plot.top), Offset(0, plot.bottom), [
                colour.withValues(alpha: 0.45 * alpha),
                colour.withValues(alpha: 0.02 * alpha),
              ]));
  }

  /// noteMarks notes a part round each point that reads.
  void noteMarks() {
    if (!gatheringParts) return;
    for (var i = 0; i < points.length; i++) {
      if (present[i]) {
        notePart(
            ChartPartKind.mark, Rect.fromCircle(center: points[i], radius: 8),
            series: s, index: i);
      }
    }
  }

  /// dots draws a dot at each point that reads (a scatter's, a line's with
  /// points on, or one written beside), and its value or point name.
  void dots() {
    var animation = e.animation;
    var n = points.length;
    // A scatter's words kept apart and off the dots (the shared label
    // rule): each in the first clear place round its point, else none.
    LabelPlacer? placer;
    if (kind == ChartType.scatter && e.showValues) {
      var r0 = series.pointSizeOn(e.pointSize) > 0
          ? series.pointSizeOn(e.pointSize)
          : math.max(4.5, weight * 2.4);
      placer = LabelPlacer(plot.inflate(e.valueSpec.fontSize), keepClear: [
        for (var i = 0; i < n; i++)
          if (present[i]) Rect.fromCircle(center: points[i], radius: r0),
      ]);
    }
    for (var i = 0; i < n; i++) {
      if (!present[i]) continue;
      var dot = perPoint
          ? animation.progressAt(mine, at * n + i, count * n)
          : progress;
      if (animating && dot <= 0) continue;

      var swelling = animating &&
          (animation.preset == ChartAnimationPreset.popIn ||
              animation.preset == ChartAnimationPreset.random);
      var radius = _dotRadius(i);
      canvas.drawCircle(
          points[i],
          radius * (swelling ? dot.clamp(0.0, 1.4) : 1),
          Paint()..color = _dotColour(i, perPoint ? dot : 1));
      if (!e.showValues) continue;
      // Counts up while the point grows; drawn on, a passed point is full.
      var shown = swelling ||
              (animating &&
                  !perPoint &&
                  animation.preset == ChartAnimationPreset.grow)
          ? dot.clamp(0.0, 1.0)
          : 1.0;
      _writeValue(i, shown, radius, placer);
    }
  }

  /// _dotRadius is point [i]'s dot: the series' point size, else a
  /// scatter's bigger default than a line's; sized by a third number from
  /// a small dot to six times one.
  double _dotRadius(int i) {
    var size = series.pointSizeOn(e.pointSize);
    var radius = size > 0
        ? size
        : kind == ChartType.scatter
            ? math.max(4.5, weight * 2.4)
            : weight * 1.4;
    var sizes = e.reading.sizes;
    if (kind == ChartType.scatter && i < sizes.length) {
      radius = radius * (0.6 + 5.4 * sizes[i]);
    }
    return radius;
  }

  /// _dotColour is point [i]'s colour, or the series': either takes the
  /// line's arrival fade, so dot and line come on together, and a sized dot
  /// is a little see-through where it overlaps. [arrived] fades a scatter
  /// dot arriving on its own.
  Color _dotColour(int i, double arrived) {
    var dotPaint = e.reading.colourAt(i) ?? series.pointColorOn(e.pointColor);
    var dotColour = dotPaint.a > 0
        ? dotPaint.withValues(
            alpha: dotPaint.a *
                (colour.a / (series.color.a == 0 ? 1 : series.color.a)))
        : colour;
    if (kind == ChartType.scatter && i < e.reading.sizes.length) {
      dotColour = dotColour.withValues(alpha: dotColour.a * 0.75);
    }
    return arrived < 1
        ? dotColour.withValues(alpha: dotColour.a * arrived.clamp(0.0, 1.0))
        : dotColour;
  }

  /// _writeValue writes point [i]'s value, [shown] of it while it counts up
  /// (a scatter's point name where it has one): by [placer] where a
  /// scatter's words are kept apart, else above its dot.
  void _writeValue(int i, double shown, double radius, LabelPlacer? placer) {
    var name = kind == ChartType.scatter ? e.reading.pointNameAt(i) : "";
    var words = name.isNotEmpty
        ? name
        : formatSeries(e, s, e.data.valueAt(s, i) * shown);
    if (placer != null) {
      var spec = e.valueSpec.copyWith(
          align: TextAlignSpec.center, verticalAlign: VerticalAlignSpec.middle);
      var at = placer
          .place(LabelPlacer.around(points[i], labelSize(words, spec), radius));
      if (at != null) paintTextInBox(canvas, words, spec, at.inflate(1));
      return;
    }
    paintTextInBox(
        canvas,
        words,
        e.valueSpec.copyWith(
            align: TextAlignSpec.center,
            verticalAlign: VerticalAlignSpec.bottom),
        Rect.fromCenter(
            center: points[i].translate(0, -e.valueSpec.fontSize * 1.4),
            width: e.valueSpec.fontSize * (name.isNotEmpty ? 10 : 6),
            height: e.valueSpec.fontSize * 1.6));
  }
}

/// _estimatedFade is the share of its alpha a mark keeps where its figure is
/// estimated. See ChartData.isEstimated.
const double _estimatedFade = 0.34;

/// _estimatedDash is the on-off pattern an estimated stretch of line is drawn
/// with, in multiples of the line's own weight.
const List<double> _estimatedDash = [2.2, 1.8];

/// _nextDrawn is the first unhidden series after [s], or -1: a band's end.
int _nextDrawn(ChartData data, int s) {
  for (var i = s + 1; i < data.series.length; i++) {
    if (!data.series[i].hidden) return i;
  }
  return -1;
}

/// _bandFade is how much of the band between two lines is showing: nought
/// until both edges are three quarters on, then fading in over the rest of
/// the slower one. Faded, not drawn on, because the band is built from whole
/// readings and would step a category at a time.
double _bandFade(double mine, double other, ChartElement e, List<int> which,
    int at, int next) {
  var animation = e.animation;
  var here = animation.progressAt(mine, at, which.length);
  // The other edge may be bars, which are not in this stagger.
  var there = which.indexOf(next);
  var theirs =
      there < 0 ? 1.0 : animation.progressAt(other, there, which.length);
  const from = 0.75;
  var least = math.min(here, theirs);
  return least <= from ? 0 : ((least - from) / (1 - from)).clamp(0.0, 1.0);
}

/// _revealOf is how far through its own arrival series [s] is: its entry in
/// [seriesReveal] when there is one, else the chart's [reveal].
double _revealOf(List<double>? seriesReveal, int s, double reveal) =>
    seriesReveal != null && s < seriesReveal.length ? seriesReveal[s] : reveal;

/// _bandPath is the shape between one line and the next, where both read.
Path? _bandPath(
  ChartData data,
  int other,
  List<Offset> points,
  List<bool> present,
  int n,
  double Function(int) xAt,
  double Function(double) yAt,
  bool topSmooth,
  bool bottomSmooth,
) {
  var path = Path();
  var any = false;
  var run = <int>[];

  void close() {
    if (run.length < 2) {
      run = [];
      return;
    }
    // Both edges through _linePath, so the band follows the curves.
    // extendWithPath joins the top edge's end to the bottom's start.
    var top = _linePath([for (var i in run) points[i]], topSmooth);
    var bottom = _linePath([
      for (var i in run.reversed) Offset(xAt(i), yAt(data.valueAt(other, i)))
    ], bottomSmooth);
    top.extendWithPath(bottom, Offset.zero);
    top.close();
    path.addPath(top, Offset.zero);
    any = true;
    run = [];
  }

  for (var i = 0; i < n; i++) {
    // Both sides, and only as far as the drawing has got.
    if (present[i] && data.hasValueAt(other, i)) {
      run.add(i);
      continue;
    }
    close();
  }
  close();
  return any ? path : null;
}

/// _segmentPath is the stretch from `points[i]` to `points[i + 1]` with
/// [_linePath]'s control points, so splitting a smoothed line into solid
/// and dashed stretches does not change its shape.
Path _segmentPath(List<Offset> points, int i, bool smooth) {
  var p1 = points[i], p2 = points[i + 1];
  var path = Path()..moveTo(p1.dx, p1.dy);
  if (!smooth || points.length < 3) {
    path.lineTo(p2.dx, p2.dy);
    return path;
  }
  var p0 = i == 0 ? p1 : points[i - 1];
  var p3 = i + 2 < points.length ? points[i + 2] : p2;
  var c1 = p1 + (p2 - p0) / 6;
  var c2 = p2 - (p3 - p1) / 6;
  path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
  return path;
}

/// _dashed is [path] as dashes or dots, or itself where the weight is bad.
Path _dashed(Path path, double weight,
    [List<double> pattern = _estimatedDash]) {
  if (weight <= 0) return path;
  var on = pattern[0] * weight, off = pattern[1] * weight;
  if (on + off <= 0) return path;
  // A dash and its gap at least a pixel together, its share kept: a finer
  // one cuts a line into more pieces than a frame can draw.
  if (on + off < 1) (on, off) = (on / (on + off), off / (on + off));
  var out = Path();
  for (var metric in path.computeMetrics()) {
    var at = 0.0;
    while (at < metric.length) {
      out.addPath(metric.extractPath(at, math.min(at + on, metric.length)),
          Offset.zero);
      at += on + off;
    }
  }
  return out;
}

Path _trimmed(Path path, double fraction) {
  var out = Path();
  for (var metric in path.computeMetrics()) {
    var want = metric.length * fraction.clamp(0.0, 1.0);
    if (want <= 0) continue;
    out.addPath(metric.extractPath(0, want), Offset.zero);
  }
  return out;
}

/// _lastX is the drawn part's right edge, which decides what has arrived.
double _lastX(Path path) => path.getBounds().right;

/// _pathEnd is where a path stops, from its metrics: a smoothed line can
/// overshoot, so the bounding box is not the same.
Offset? _pathEnd(Path path) {
  Offset? out;
  for (var metric in path.computeMetrics()) {
    var tangent = metric.getTangentForOffset(metric.length);
    if (tangent != null) out = tangent.position;
  }
  return out;
}

/// _stepped is [points] with a corner before each: flat along to the next
/// point's place, then up or down to it.
List<Offset> _stepped(List<Offset> points) => [
      for (var i = 0; i < points.length; i++) ...[
        if (i > 0) Offset(points[i].dx, points[i - 1].dy),
        points[i],
      ],
    ];

/// _linePath joins the points, optionally through a Catmull-Rom style
/// smooth. Control points a sixth of the gap keep overshoot small.
Path _linePath(List<Offset> points, bool smooth) {
  var path = Path()..moveTo(points.first.dx, points.first.dy);
  if (!smooth || points.length < 3) {
    for (var i = 1; i < points.length; i++) {
      path.lineTo(points[i].dx, points[i].dy);
    }
    return path;
  }
  for (var i = 0; i < points.length - 1; i++) {
    var p0 = i == 0 ? points[i] : points[i - 1];
    var p1 = points[i];
    var p2 = points[i + 1];
    var p3 = i + 2 < points.length ? points[i + 2] : p2;
    var c1 = p1 + (p2 - p0) / 6;
    var c2 = p2 - (p3 - p1) / 6;
    path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
  }
  return path;
}
