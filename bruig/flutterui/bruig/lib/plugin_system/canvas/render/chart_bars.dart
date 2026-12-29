part of 'chart_cartesian.dart';

// chart_bars.dart draws the bars on axes (upright, grouped, stacked and
// across) and the candlestick's candles, bars and ranges: each mark's
// geometry, its arrival, and its value written by it.

/// _candles draws each period's open, high, low and close as one mark: a
/// wick from low to high and a body from open to close, coloured by whether
/// it closed up or down. The numbers come from four series (see
/// ChartData.ohlcAt). A body of no height is drawn as a line, not nothing.
void _candles(ui.Canvas canvas, Rect plot, _ValueRange range, ChartElement e,
    double reveal) {
  var slots = e.data.categories.length;
  if (slots == 0 || e.data.series.length < 4) return;

  var slotSize = plot.width / slots;
  var bodyWidth = math.max(1.0, slotSize * e.barShare);
  // A fraction of the body, so hundreds of candles do not merge into wicks.
  var wickWidth = math.max(1.0, math.min(bodyWidth * 0.18, e.strokeWidth));
  // Its way: candles; print mono (up hollow, down solid, one ink); price
  // bars (a tick each side for open and close); or a range, high to low
  // with a dot at the close.
  var way = e.way, mono = way == ChartWay.candlestickMono;

  double y(double v) => plot.bottom - plot.height * range.fraction(v);

  for (var i = 0; i < slots; i++) {
    var ohlc = e.data.ohlcAt(i);
    // A period with an empty cell is a gap, as a bar's is.
    if (ohlc == null ||
        [ohlc.open, ohlc.high, ohlc.low, ohlc.close].any((v) => v.isNaN)) {
      continue;
    }
    // Grown about its middle: from the axis it would cross prices never
    // traded.
    var slice = sliceProgress(e, reveal, i, slots);
    if (slice.gone) continue;
    var paint = Paint()
      ..color = slice.tint(ohlc.rose ? e.riseColor : e.fallColor);
    if (mono) {
      paint.color = e.labelSpec.color.withValues(alpha: paint.color.a);
    }
    var c = _Candle(
        plot.left + slotSize * (i + 0.5),
        bodyWidth,
        wickWidth,
        slice.size.clamp(0.0, 1.0),
        y(ohlc.high),
        y(ohlc.low),
        y(ohlc.top),
        y(ohlc.bottom),
        paint);
    notePart(
        ChartPartKind.mark,
        Rect.fromLTRB(c.centre - bodyWidth / 2, c.wickTop,
            c.centre + bodyWidth / 2, c.wickBottom),
        series: 0,
        index: i);
    if (way == ChartWay.candlestickRange) {
      c.range(canvas, e, y(ohlc.close));
    } else if (way == ChartWay.candlestickBars) {
      c.priceBar(canvas, y(ohlc.open), y(ohlc.close));
    } else {
      c.candle(canvas, e, hollow: mono && ohlc.rose);
    }

    if (e.showValues) {
      // Only the close is written.
      paintTextInBox(
          canvas,
          formatSeries(e, 0, ohlc.close),
          e.valueSpec.copyWith(
              align: TextAlignSpec.center,
              verticalAlign: VerticalAlignSpec.bottom),
          Rect.fromLTWH(
              c.centre - slotSize / 2,
              c.wickTop - e.valueSpec.fontSize * 1.5,
              slotSize,
              e.valueSpec.fontSize * 1.4));
    }
  }
}

/// _Candle is one period's mark as far as it has arrived: its wick, high to
/// low, and its body, open to close, each grown about its own middle.
class _Candle {
  final double centre, bodyWidth, wickWidth;
  final double wickTop, wickBottom, top, bottom, middle, arrived;
  final Paint paint;

  _Candle._(
      this.centre,
      this.bodyWidth,
      this.wickWidth,
      this.arrived,
      this.wickTop,
      this.wickBottom,
      this.top,
      this.bottom,
      this.middle,
      this.paint);

  factory _Candle(
      double centre,
      double bodyWidth,
      double wickWidth,
      double arrived,
      double wickTop,
      double wickBottom,
      double top,
      double bottom,
      Paint paint) {
    var middle = (top + bottom) / 2;
    if (arrived < 1) {
      var wickMiddle = (wickTop + wickBottom) / 2;
      wickTop = wickMiddle + (wickTop - wickMiddle) * arrived;
      wickBottom = wickMiddle + (wickBottom - wickMiddle) * arrived;
      top = middle + (top - middle) * arrived;
      bottom = middle + (bottom - middle) * arrived;
    }
    return _Candle._(centre, bodyWidth, wickWidth, arrived, wickTop, wickBottom,
        top, bottom, middle, paint);
  }

  /// _towards is the price at [y] as far as the mark has arrived.
  double _towards(double y) => middle + (y - middle) * arrived;

  void _wick(ui.Canvas canvas) => canvas.drawRect(
      Rect.fromLTRB(
          centre - wickWidth / 2, wickTop, centre + wickWidth / 2, wickBottom),
      paint);

  /// range is high to low as a pale bar, a dot at the close.
  void range(ui.Canvas canvas, ChartElement e, double close) {
    var thick = math.max(2.0, bodyWidth * 0.5);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTRB(
                centre - thick / 2, wickTop, centre + thick / 2, wickBottom),
            Radius.circular(thick / 2)),
        Paint()..color = e.labelSpec.color.withValues(alpha: 0.25));
    canvas.drawCircle(
        Offset(centre, _towards(close)), math.max(2.5, thick * 0.6), paint);
  }

  /// priceBar is the wick with a tick left for the open and right for the
  /// close.
  void priceBar(ui.Canvas canvas, double open, double close) {
    _wick(canvas);
    var tick = Paint()
      ..color = paint.color
      ..strokeWidth = wickWidth * 1.4;
    canvas.drawLine(Offset(centre - bodyWidth / 2, _towards(open)),
        Offset(centre, _towards(open)), tick);
    canvas.drawLine(Offset(centre, _towards(close)),
        Offset(centre + bodyWidth / 2, _towards(close)), tick);
  }

  /// candle is the wick and the body over it; [hollow] (a print's up
  /// candle) an outline on the ground.
  void candle(ui.Canvas canvas, ChartElement e, {required bool hollow}) {
    _wick(canvas);
    var body = Rect.fromLTRB(centre - bodyWidth / 2, top,
        centre + bodyWidth / 2, math.max(bottom, top + wickWidth));
    var r = math.min(e.barRadius, math.min(body.width, body.height) / 2);
    if (!hollow) {
      canvas.drawRRect(
          RRect.fromRectAndRadius(body, Radius.circular(math.max(0, r))),
          paint);
      return;
    }
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            body.deflate(wickWidth / 2), Radius.circular(math.max(0, r))),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = wickWidth
          ..color = paint.color);
  }
}

/// _bars draws the bar types for the bar series in [which]. Two or more
/// share a slot side by side, unless the chart is stacked.
void _bars(ui.Canvas canvas, Rect plot, _ValueRange range, ChartElement e,
    bool horizontal, List<int> which, double reveal,
    [List<double>? seriesReveal]) {
  var data = e.data;
  var slots = data.categories.length;
  if (slots == 0 || which.isEmpty) return;

  var stacked = e.type.isStacked && which.length > 1;
  var lay = _BarSlots(e, plot, horizontal, which.length, stacked);
  var zero = range.fraction(0).clamp(0.0, 1.0);

  // Every backdrop first, so one wider than its bar sits under its
  // neighbour. Backdrops are drawn whole; only the bars animate.
  _barBackdrops(canvas, e, lay, which);
  // A name over each sideways bar: the bar takes the lower part of its slot
  // and its name the line above (ChartDesign.labelsAbove).
  if (lay.namesAbove) _barNamesAbove(canvas, e, lay);
  if (e.design.track && !stacked) _barTracks(canvas, e, lay, which);

  // Values written after every bar, so a stack's next part does not cover.
  var labels = <(String, Rect, TextAlignSpec, Color?)>[];
  var fs = e.valueSpec.fontSize;
  for (var i = 0; i < slots; i++) {
    var stackPos = 0.0, stackNeg = 0.0;
    // The stack's ends as drawn, for its totals.
    Rect? posEnd, negEnd;
    var posTotal = 0.0, negTotal = 0.0, stackArrived = 1.0;
    for (var at = 0; at < which.length; at++) {
      var s = which[at];
      var series = data.series[s];
      var v = data.valueAt(s, i);
      // No bar where there is no reading: an empty cell is not a zero.
      if (v.isNaN) continue;

      double from, to;
      if (stacked) {
        var base = v >= 0 ? stackPos : stackNeg;
        from = range.fraction(base);
        to = range.fraction(base + v);
        v >= 0 ? stackPos += v : stackNeg += v;
      } else {
        from = zero;
        to = range.fraction(v);
      }
      var bar = lay.bar(i, at, from, to);

      // A highlight's or colour-by's colour first (its reading's
      // categoryColours). A bar with its own colour is flat: the series'
      // gradient is its colour's.
      var mark = e.reading.colourAt(i);
      var ownColour =
          mark != null || (barsTakeColours(e) && i < e.sliceColors.length);
      var colour = mark ?? (ownColour ? barColour(e, i) : series.color);
      var arrived = 1.0;
      if (e.animation.on && (reveal < 1 || seriesReveal != null)) {
        // Staggered by category, so grouped bars arrive together; the
        // series' reveal allows for ChartSeries.delay.
        var p = e.animation
            .progressAt(_revealOf(seriesReveal, s, reveal), i, slots);
        if (p <= 0) continue;
        (bar, colour, arrived) =
            _barArriving(e, bar, colour, p, horizontal, to < from);
      }
      if (data.isEstimated(i)) {
        colour = colour.withValues(alpha: colour.a * _estimatedFade);
      }
      _drawBar(canvas, e, series, bar, colour, ownColour);
      notePart(ChartPartKind.mark, bar, series: s, index: i);

      if (!e.showValues || v == 0) continue;
      // Counts up with the bar, clamped so an overshoot never overstates.
      var label = formatSeries(e, s, v * arrived.clamp(0.0, 1.0));
      if (!stacked) {
        labels.add(_barValue(e, label, bar, horizontal, v < 0, colour));
        continue;
      }
      // Inside its own part where it fits, in an ink that reads on it;
      // the stack's total goes past its end (below).
      var room = horizontal ? bar.width : bar.height;
      var need = horizontal ? fs * (label.length * 0.62 + 0.6) : fs * 1.25;
      if (room >= need) {
        labels.add((label, bar, TextAlignSpec.center, inkOn(colour)));
      }
      if (v >= 0) {
        posEnd = bar;
        posTotal += v;
      } else {
        negEnd = bar;
        negTotal += v;
      }
      stackArrived = arrived.clamp(0.0, 1.0);
    }
    if (stacked && e.showValues) {
      for (var (end, total) in [(posEnd, posTotal), (negEnd, negTotal)]) {
        if (end == null || total == 0) continue;
        // One part alone already says it.
        labels.add((
          formatSeries(e, -1, total * stackArrived),
          _pastEnd(end, horizontal, total < 0, fs),
          _alongEnd(horizontal, total < 0),
          null
        ));
      }
    }
  }
  for (var (text, box, align, ink) in labels) {
    paintTextInBox(
        canvas,
        text,
        e.valueSpec.copyWith(
            align: align,
            verticalAlign: VerticalAlignSpec.middle,
            color: ink ?? e.valueSpec.color),
        box);
  }
}

/// _BarSlots is where bars go across their axis: a slot a category, the
/// bar's share of it, and in a group a share of that a series.
class _BarSlots {
  final ChartElement e;
  final Rect plot;
  final bool horizontal, grouped;

  /// namesAbove is a sideways bar's name on the line over it
  /// (ChartDesign.labelsAbove), the bar in the lower part of its slot.
  final bool namesAbove;
  final int slots;
  final double slotSize, barSpan, barSize;

  _BarSlots._(this.e, this.plot, this.horizontal, this.grouped, this.slots,
      this.slotSize, this.barSpan, this.barSize)
      : namesAbove = horizontal && e.design.labelsAbove;

  factory _BarSlots(
      ChartElement e, Rect plot, bool horizontal, int series, bool stacked) {
    var grouped = !stacked && series > 1;
    var slots = e.data.categories.length;
    var slotSize = (horizontal ? plot.height : plot.width) / slots;
    var barSpan = slotSize * e.barShare;
    return _BarSlots._(e, plot, horizontal, grouped, slots, slotSize, barSpan,
        barSpan / (grouped ? series : 1));
  }

  /// thick is a bar's size across its axis.
  double get thick => grouped ? barSize : barSpan;

  /// length is the plot along the bars.
  double get length => horizontal ? plot.width : plot.height;

  /// start is where series [at]'s bar in category [i] begins across.
  double start(int i, int at) =>
      (horizontal ? plot.top : plot.left) +
      slotSize * e.reading.slotAt(i) +
      (slotSize - barSpan) / 2 +
      (grouped ? barSize * at : 0);

  /// inSlot is [bar] in the lower part of its slot where its name is over it.
  Rect inSlot(Rect bar) => namesAbove
      ? Rect.fromLTWH(
          bar.left, bar.top + bar.height * 0.42, bar.width, bar.height * 0.58)
      : bar;

  /// bar is series [at]'s bar in category [i] from [from] to [to] along the
  /// value axis (0..1). barFloor gives a zero reading a visible mark, unlike
  /// an empty cell; it grows the way the bar would, so negatives push down.
  Rect bar(int i, int at, double from, double to) {
    var lo = math.min(from, to), hi = math.max(from, to);
    if (e.barFloor > 0) {
      var least = length <= 0 ? 0.0 : e.barFloor / length;
      if (hi - lo < least) {
        if (to < from) {
          lo = hi - least;
        } else {
          hi = lo + least;
        }
      }
    }
    var at0 = start(i, at);
    return horizontal
        ? inSlot(Rect.fromLTWH(
            plot.left + plot.width * lo, at0, plot.width * (hi - lo), thick))
        : Rect.fromLTWH(at0, plot.bottom - plot.height * hi, thick,
            plot.height * (hi - lo));
  }
}

/// _barBackdrops draws each series' backdrop behind its bars, whole: a
/// panel a bar, sized and placed by ChartBackdrop.
void _barBackdrops(
    ui.Canvas canvas, ChartElement e, _BarSlots lay, List<int> which) {
  var plot = lay.plot, horizontal = lay.horizontal;
  for (var at = 0; at < which.length; at++) {
    var back = e.data.series[which[at]].backdrop;
    if (back == null || !back.on) continue;
    var thick = lay.thick;
    var across = thick * back.width;
    var lead = switch (back.grow) {
      ChartBackdropGrow.left => 0.0,
      ChartBackdropGrow.right => thick - across,
      _ => (thick - across) / 2,
    };
    // Along the bars, from the axis, far edge or middle, as a share of length.
    var length = lay.length;
    var long = length * back.height;
    var from = switch (back.grow) {
      ChartBackdropGrow.top => length - long,
      ChartBackdropGrow.centre => (length - long) / 2,
      _ => 0.0,
    };
    var fill = Paint()..color = back.fill;
    var edge = back.borderWidth > 0 && back.border.a > 0
        ? (Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = back.borderWidth
          ..color = back.border)
        : null;
    for (var i = 0; i < lay.slots; i++) {
      var start = lay.start(i, at) + lead;
      var panel = horizontal
          ? Rect.fromLTWH(plot.left + from, start, long, across)
          : Rect.fromLTWH(start, plot.bottom - from - long, across, long);
      var r = math.min(back.radius, math.min(panel.width, panel.height) / 2);
      var shape =
          RRect.fromRectAndRadius(panel, Radius.circular(math.max(0, r)));
      canvas.drawRRect(shape, fill);
      if (edge != null) {
        // Inside the panel, so a thick border does not make it bigger.
        var inner = shape.deflate(back.borderWidth / 2);
        if (inner.width > 0 && inner.height > 0) canvas.drawRRect(inner, edge);
      }
    }
  }
}

/// _barNamesAbove writes each sideways bar's name on the line over it.
void _barNamesAbove(ui.Canvas canvas, ChartElement e, _BarSlots lay) {
  var plot = lay.plot;
  for (var i = 0; i < lay.slots; i++) {
    var top = plot.top + lay.slotSize * e.reading.slotAt(i);
    paintTextInBox(
        canvas,
        e.data.categories[i],
        e.yLabels.copyWith(
            align: TextAlignSpec.left, verticalAlign: VerticalAlignSpec.bottom),
        Rect.fromLTWH(plot.left, top, plot.width, lay.slotSize * 0.46));
  }
}

/// _barTracks draws a pale full-length track behind each bar
/// (ChartDesign.track): the whole it is a share of. From the labels' ink,
/// so it shows on a dark ground as on a light one.
void _barTracks(
    ui.Canvas canvas, ChartElement e, _BarSlots lay, List<int> which) {
  var plot = lay.plot;
  var track = Paint()..color = e.labelSpec.color.withValues(alpha: 0.16);
  for (var i = 0; i < lay.slots; i++) {
    for (var at = 0; at < which.length; at++) {
      var start = lay.start(i, at);
      var rect = lay.inSlot(lay.horizontal
          ? Rect.fromLTWH(plot.left, start, plot.width, lay.thick)
          : Rect.fromLTWH(start, plot.top, lay.thick, plot.height));
      var r = math.min(e.barRadius, math.min(rect.width, rect.height) / 2);
      canvas.drawRRect(
          RRect.fromRectAndRadius(rect, Radius.circular(math.max(0, r))),
          track);
    }
  }
}

/// _barArriving is [bar] in [colour] [p] of the way in by the chart's
/// preset, and how far it has arrived. A bar that grows comes out of its
/// own base ([down] for a negative bar, its far edge), and an overshooting
/// ease passes the true length.
(Rect, Color, double) _barArriving(ChartElement e, Rect bar, Color colour,
    double p, bool horizontal, bool down) {
  switch (e.animation.preset) {
    case ChartAnimationPreset.fadeIn || ChartAnimationPreset.morph:
      return (bar, colour.withValues(alpha: colour.a * p.clamp(0.0, 1.0)), 1);
    case ChartAnimationPreset.popIn:
    case ChartAnimationPreset.random:
      // About its own centre, not from the axis.
      return (
        Rect.fromCenter(
            center: bar.center, width: bar.width * p, height: bar.height * p),
        colour,
        p
      );
    case ChartAnimationPreset.grow:
    case ChartAnimationPreset.drawOn:
      var grown = horizontal
          ? (down
              ? Rect.fromLTWH(
                  bar.right - bar.width * p, bar.top, bar.width * p, bar.height)
              : Rect.fromLTWH(bar.left, bar.top, bar.width * p, bar.height))
          : (down
              ? Rect.fromLTWH(bar.left, bar.top, bar.width, bar.height * p)
              : Rect.fromLTWH(bar.left, bar.bottom - bar.height * p, bar.width,
                  bar.height * p));
      return (grown, colour, p);
    case ChartAnimationPreset.none:
    case ChartAnimationPreset.wipe:
    case ChartAnimationPreset.sweep:
      return (bar, colour, 1);
  }
}

/// _drawBar fills [bar] in [colour] with the series' corners. The series
/// gradient runs across each bar, not across the plot; a bar in a colour of
/// its own is flat.
void _drawBar(ui.Canvas canvas, ChartElement e, ChartSeries series, Rect bar,
    Color colour, bool ownColour) {
  var r = math.min(
      series.cornerOn(e.barRadius), math.min(bar.width, bar.height) / 2);
  var barShader = ownColour
      ? null
      : seriesShader(series, bar,
          alpha: series.color.a == 0 ? 1 : colour.a / series.color.a);
  canvas.drawRRect(
      RRect.fromRectAndRadius(bar, Radius.circular(math.max(0, r))),
      Paint()
        // See underShader: the ramp already carries the fade.
        ..color = underShader(colour, barShader)
        ..shader = barShader);
}

/// _barValue is where an unstacked bar's [label] is written: inside its
/// end where ChartDesign.valuesInside asks and it fits both ways (a narrow
/// column would write a digit a line), in an ink that reads on [colour];
/// else past the end it grows to.
(String, Rect, TextAlignSpec, Color?) _barValue(ChartElement e, String label,
    Rect bar, bool horizontal, bool negative, Color colour) {
  var fs = e.valueSpec.fontSize;
  var fits = e.design.valuesInside &&
      (horizontal ? bar.width : bar.height) >=
          (horizontal ? fs * (label.length * 0.62 + 1.2) : fs * 1.8) &&
      (horizontal ||
          bar.width >=
              layoutText(label, e.valueSpec, maxWidth: double.infinity).width +
                  fs * 0.3);
  if (!fits) {
    return (
      label,
      _pastEnd(bar, horizontal, negative, fs),
      _alongEnd(horizontal, negative),
      null
    );
  }
  var pad = fs * 0.45;
  var box = horizontal
      ? Rect.fromLTWH(bar.left + pad, bar.top, bar.width - pad * 2, bar.height)
      : Rect.fromLTWH(bar.left, bar.top + pad, bar.width, fs * 1.3);
  return (
    label,
    box,
    horizontal
        ? (negative ? TextAlignSpec.left : TextAlignSpec.right)
        : TextAlignSpec.center,
    inkOn(colour)
  );
}

/// _pastEnd is where a bar's value goes: past the end it grows to.
Rect _pastEnd(Rect bar, bool horizontal, bool negative, double fs) => horizontal
    ? (negative
        ? Rect.fromLTWH(
            bar.left - fs * 0.3 - fs * 5, bar.center.dy - fs, fs * 5, fs * 2)
        : Rect.fromLTWH(
            bar.right + fs * 0.3, bar.center.dy - fs, fs * 5, fs * 2))
    // Centred over a column, at least wide enough for a number: a column
    // still narrow as it arrives would write it a digit a line.
    : (negative
        ? Rect.fromCenter(
            center: Offset(bar.center.dx, bar.bottom + fs * 0.8),
            width: math.max(bar.width, fs * 4),
            height: fs * 1.4)
        : Rect.fromCenter(
            center: Offset(bar.center.dx, bar.top - fs * 0.8),
            width: math.max(bar.width, fs * 4),
            height: fs * 1.4));

/// _alongEnd is how a value past a bar's end is set: away from the bar.
TextAlignSpec _alongEnd(bool horizontal, bool negative) => horizontal
    ? (negative ? TextAlignSpec.right : TextAlignSpec.left)
    : TextAlignSpec.center;
