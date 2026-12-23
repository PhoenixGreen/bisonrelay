part of 'generators.dart';

// tech.dart is the Grids & tech family: dots, ruled lines, a honeycomb, a
// circuit board and falling symbols (Blockchain is in blockchain.dart).

/// _dot draws one dot of radius [r] at [p] in [shape]; a diamond is made in
/// [path], which the caller keeps for all its dots.
void _dot(ui.Canvas canvas, Path path, Offset p, double r, DotShape shape,
    Paint paint) {
  switch (shape) {
    case DotShape.square:
      canvas.drawRect(
          Rect.fromCenter(center: p, width: r * 1.8, height: r * 1.8), paint);
    case DotShape.diamond:
      canvas.drawPath(
          path
            ..reset()
            ..moveTo(p.dx, p.dy - r * 1.25)
            ..lineTo(p.dx + r * 1.25, p.dy)
            ..lineTo(p.dx, p.dy + r * 1.25)
            ..lineTo(p.dx - r * 1.25, p.dy)
            ..close(),
          paint);
    case DotShape.cross:
      var arm = r * 1.3, thick = r * 0.55;
      canvas.drawRect(
          Rect.fromCenter(center: p, width: arm * 2, height: thick), paint);
      canvas.drawRect(
          Rect.fromCenter(center: p, width: thick, height: arm * 2), paint);
    case DotShape.circle:
      canvas.drawCircle(p, r, paint);
  }
}

/// _shade is how lit a dot at [p] is, nought to one: in drifting patches,
/// evenly, a ripple out from the middle, or a band sweeping across.
double _shade(DotShading how, ValueNoise noise, double ix, double iy, Offset p,
    Rect rect, double unit, double t) {
  switch (how) {
    case DotShading.even:
      return 0.75;
    case DotShading.ripple:
      var d = (p - rect.center).distance / unit;
      return 0.5 + 0.5 * math.sin(d * 0.55 - t * 3);
    case DotShading.sweep:
      var x = (p.dx - rect.left) / rect.width;
      return math
          .pow(0.5 + 0.5 * math.sin(x * math.pi * 2 - t * 2), 2)
          .toDouble();
    case DotShading.drifts:
      return noise.fbm(ix * 0.15 + t * 0.2, iy * 0.15, octaves: 3);
  }
}

/// _dotGrid is an even field of dots, jittered and lit by a field so it does
/// not read as graph paper -- or, as an LED wall, cells lit in clusters.
void _dotGrid(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  if (spec.choiceOf(DotKind.values, "dotKind") == DotKind.ledWall) {
    return _ledGrid(canvas, rect, spec, t);
  }
  var step = _unit(rect, spec) * 2;
  var noise = ValueNoise(spec.seed);
  var paint = Paint();
  var diamond = Path();
  var cols = (rect.width / step).ceil() + 2;
  var rows = (rect.height / step).ceil() + 1;
  var shape = spec.choiceOf(DotShape.values, "dotShape");
  var size = spec.p("dotSize");
  var staggered =
      spec.choiceOf(DotLayout.values, "layout") == DotLayout.staggered;
  var shading = spec.choiceOf(DotShading.values, "shading");

  for (var iy = 0; iy < rows; iy++) {
    for (var ix = 0; ix < cols; ix++) {
      var h = hash(spec.seed, ix, iy);
      if (h > spec.density) continue;

      var jx = (hash(spec.seed + 7, ix, iy) - 0.5) * step * spec.variation;
      var jy = (hash(spec.seed + 13, ix, iy) - 0.5) * step * spec.variation;
      var p = Offset(
          rect.left + ix * step + jx - (staggered && iy.isOdd ? step / 2 : 0),
          rect.top + iy * step + jy);

      // The field decides brightness rather than the per-dot hash, so the
      // dots cluster into drifts of light instead of being uniform static.
      var f = _shade(
          shading, noise, ix.toDouble(), iy.toDouble(), p, rect, step, t);
      var alpha = (f * spec.intensity).clamp(0.0, 1.0);
      paint.color =
          faded(h < spec.density * 0.15 ? spec.accent : spec.foreground, alpha);
      _dot(canvas, diamond, p, step * size * (0.5 + f), shape, paint);
    }
  }
}

/// _ledGrid is a dot-matrix wall, cells lit in clusters: a noise field sets
/// each region's brightness and the per-cell hash only decides whether a
/// cell reaches it, so lit cells form blocks and runs.
void _ledGrid(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  var cell = _unit(rect, spec);
  var cols = (rect.width / cell).ceil() + 1;
  var rows = (rect.height / cell).ceil() + 1;
  var noise = ValueNoise(spec.seed);
  var dot = cell * 0.34;
  var unlit = spec.on("unlit");
  var off = Paint()..color = faded(spec.foreground, 0.07);
  // One paint and one path for every cell: thousands a frame at the
  // smallest Size.
  var paint = Paint()..blendMode = BlendMode.plus;
  var diamondPath = Path();

  canvas.saveLayer(rect, Paint());
  for (var iy = 0; iy < rows; iy++) {
    for (var ix = 0; ix < cols; ix++) {
      var p =
          Offset(rect.left + (ix + 0.5) * cell, rect.top + (iy + 0.5) * cell);
      var region = noise.fbm(ix * 0.08, iy * 0.08 + t * 0.25, octaves: 3);
      var h = hash(spec.seed, ix, iy);
      var lit = h < region * spec.density * 1.8;
      if (!lit) {
        // The dark cells, which make it read as a panel rather than dots.
        if (unlit) canvas.drawCircle(p, dot, off);
        continue;
      }

      var hot = hash(spec.seed + 91, ix, iy);
      var color = hot > 0.86 ? spec.accent : spec.foreground;
      var alpha = spec.intensity * (0.25 + region * 0.75);

      // A diamond for a share of the cells, to break the grid up.
      var diamond = hash(spec.seed + 41, ix, iy) < spec.variation * 0.45;
      paint.color = faded(color, alpha);
      if (diamond) {
        canvas.drawPath(
            diamondPath
              ..reset()
              ..moveTo(p.dx, p.dy - dot)
              ..lineTo(p.dx + dot, p.dy)
              ..lineTo(p.dx, p.dy + dot)
              ..lineTo(p.dx - dot, p.dy)
              ..close(),
            paint);
      } else {
        canvas.drawCircle(p, dot, paint);
      }

      if (hot > 0.97) {
        canvas.drawCircle(
            p,
            dot * 3.2,
            Paint()
              ..blendMode = BlendMode.plus
              ..shader = ui.Gradient.radial(p, dot * 3.2, [
                faded(spec.accent, alpha * 0.5),
                faded(spec.accent, 0),
              ]));
      }
    }
  }
  canvas.restore();
}

/// _major is whether line [i] is one of the heavier ones, every [every].
bool _major(int i, int every) =>
    every > 0 && ((i % every) + every) % every == 0;

/// _lineGrid is ruled lines -- square, isometric, or a floor running away to
/// a horizon -- with every few of them heavier.
void _lineGrid(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  var step = _unit(rect, spec) * 2;
  var weight = spec.p("weight");
  var every = spec.p("major").round();
  var thin = Paint()
    ..color = faded(spec.foreground, spec.intensity * 0.35)
    ..strokeWidth = math.max(0.5, step * 0.012) * weight;
  var thick = Paint()
    ..color = faded(spec.accent, spec.intensity * 0.6)
    ..strokeWidth = math.max(1, step * 0.03) * weight;

  switch (spec.choiceOf(GridLayout.values, "gridLayout")) {
    case GridLayout.perspective:
      return _floorGrid(canvas, rect, spec, t, step, every, thin, thick);
    case GridLayout.isometric:
      // Three sets of lines at sixty degrees: a grid of triangles, as on
      // isometric paper.
      var gap = step * math.sqrt(3) / 2;
      var reach = rect.width + rect.height;
      var drift = spec.animated ? t * gap * 0.3 : 0.0;
      for (var a in [0.0, 60.0, 120.0]) {
        var r = a * math.pi / 180;
        var along = Offset(math.cos(r), math.sin(r));
        var across = Offset(-along.dy, along.dx);
        var n = (reach / gap).ceil();
        var shift = drift % gap;
        var first = (drift / gap).floor();
        for (var k = -n; k <= n; k++) {
          var c = rect.center + across * (k * gap + shift);
          canvas.drawLine(c - along * reach, c + along * reach,
              _major(k - first, every) ? thick : thin);
        }
      }
      return;
    default:
      // When animated, drifts slowly (a cell every few seconds): alive
      // rather than going somewhere.
      var drift = spec.animated ? t * step * 0.25 : 0.0;
      var first = (drift / step).floor();
      var shift = drift - first * step;
      var cols = (rect.width / step).ceil() + 1;
      for (var i = -1; i <= cols; i++) {
        var x = rect.left + i * step - shift;
        canvas.drawLine(Offset(x, rect.top), Offset(x, rect.bottom),
            _major(i + first, every) ? thick : thin);
      }
      var rows = (rect.height / step).ceil() + 1;
      for (var i = -1; i <= rows; i++) {
        var y = rect.top + i * step - shift;
        canvas.drawLine(Offset(rect.left, y), Offset(rect.right, y),
            _major(i + first, every) ? thick : thin);
      }
  }
}

/// _floorGrid is the grid laid flat and seen from just above: lines running
/// to a point on the horizon, lines across crowding together further off,
/// and, where asked, a sun setting behind it.
void _floorGrid(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t,
    double step, int every, Paint thin, Paint thick) {
  var horizon = rect.top + rect.height * spec.p("horizon");
  var depth = rect.bottom - horizon;
  var vanish = Offset(rect.center.dx, horizon);

  if (spec.on("sun")) _sun(canvas, rect, spec, horizon);

  // Faded towards the horizon, where the lines are packed too close to be
  // lines and would otherwise be a solid bar.
  Paint faded(Paint p) => Paint()
    ..strokeWidth = p.strokeWidth
    ..shader = ui.Gradient.linear(Offset(0, horizon), Offset(0, rect.bottom),
        [p.color.withValues(alpha: 0), p.color, p.color], [0, 0.45, 1]);

  canvas.save();
  canvas.clipRect(Rect.fromLTRB(rect.left, horizon, rect.right, rect.bottom));
  var fThin = faded(thin), fThick = faded(thick);

  // Running away: spaced a cell apart along the bottom edge, and far enough
  // either side that the ones leaving at a slant reach the corners.
  var spread = step * 1.6;
  var n = (rect.width * 3 / spread).ceil();
  for (var i = -n; i <= n; i++) {
    var foot = Offset(rect.center.dx + i * spread, rect.bottom);
    canvas.drawLine(vanish, foot, _major(i, every) ? fThick : fThin);
  }

  // Across: equally spaced on the floor, which on the page is one over the
  // distance. Coming forwards, where it moves.
  var travel = spec.animated ? t * 0.8 : 0.0;
  var near = (travel).floor();
  var frac = travel - near;
  for (var k = 1; k < 400; k++) {
    var z = k - frac;
    if (z <= 0.05) continue;
    var y = horizon + depth * 0.9 / z;
    if (y > rect.bottom + 2) continue;
    if (y - horizon < 0.8) break;
    canvas.drawLine(Offset(rect.left, y), Offset(rect.right, y),
        _major(k + near, every) ? fThick : fThin);
  }
  canvas.restore();
}

/// _sun is the striped sun of a retro horizon: a disc fading from the accent
/// down to the main colour, with slots cut out of its lower half that widen
/// towards the horizon.
void _sun(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double horizon) {
  var r = math.min(rect.width * 0.17, (horizon - rect.top) * 0.62);
  if (r <= 2) return;
  var c = Offset(rect.center.dx, horizon - r * 0.55);
  var box = Rect.fromCircle(center: c, radius: r);
  canvas.saveLayer(box, Paint());
  canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = ui.Gradient.linear(box.topCenter, box.bottomCenter, [
          faded(spec.accent, spec.intensity),
          faded(spec.foreground, spec.intensity),
        ]));
  var cut = Paint()..blendMode = BlendMode.clear;
  for (var k = 0; k < 7; k++) {
    var y = c.dy + r * (0.05 + k * 0.15);
    var h = r * (0.02 + k * 0.016);
    canvas.drawRect(Rect.fromLTWH(box.left, y, box.width, h), cut);
  }
  canvas.restore();
  canvas.drawCircle(
      c,
      r * 1.8,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(c, r * 1.8, [
          faded(spec.accent, spec.intensity * 0.35),
          faded(spec.accent, 0),
        ], [
          0.5,
          1
        ]));
}

/// _hexGrid is a honeycomb: outlined cells, tiles, or raised tiles lit from
/// above, with some of them lit up.
void _hexGrid(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  var r = _unit(rect, spec) * 1.5;
  var w = r * math.sqrt(3);
  var h = r * 1.5;
  var style = spec.choiceOf(HexCells.values, "hexStyle");
  var inner = r * (1 - spec.p("gap"));
  var weight = spec.p("weight");
  var shading = spec.choiceOf(HexShading.values, "shading");
  var noise = ValueNoise(spec.seed);
  var stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = math.max(0.5, r * 0.04) * weight
    ..color = faded(spec.foreground, spec.intensity * 0.5);

  // The same for every cell, so made once: the corners' reach from the
  // middle, one path, and the paints, as there are thousands of cells a
  // frame at the smallest Size.
  var reachX = [
    for (var k = 0; k < 6; k++) math.cos(math.pi / 180 * (60 * k - 90)) * inner
  ];
  var reachY = [
    for (var k = 0; k < 6; k++) math.sin(math.pi / 180 * (60 * k - 90)) * inner
  ];
  var path = Path();
  var fill = Paint();
  var bevel = math.max(0.8, inner * 0.09) * weight;
  var light = Paint()
    ..strokeWidth = bevel
    ..strokeCap = StrokeCap.round
    ..color = faded(const Color(0xFFFFFFFF), 0.22 * spec.intensity);
  var dark = Paint()
    ..strokeWidth = bevel
    ..strokeCap = StrokeCap.round
    ..color = const Color(0x66000000);

  var rows = (rect.height / h).ceil() + 2;
  var cols = (rect.width / w).ceil() + 2;
  for (var iy = -1; iy < rows; iy++) {
    for (var ix = -1; ix < cols; ix++) {
      var cx = rect.left + ix * w + (iy.isOdd ? w / 2 : 0);
      var cy = rect.top + iy * h;
      var corners = [
        for (var k = 0; k < 6; k++) Offset(cx + reachX[k], cy + reachY[k]),
      ];
      path
        ..reset()
        ..addPolygon(corners, true);

      var lit = _hexLit(spec, shading, noise, rect, r, ix, iy, cx, cy, t);

      if (style != HexCells.outline) {
        // A tile under every cell, so the honeycomb is a surface.
        canvas.drawPath(
            path,
            fill
              ..color = faded(
                  spec.foreground,
                  spec.intensity *
                      ((style == HexCells.raised ? 0.2 : 0.1) +
                          0.08 * hash(spec.seed + 9, ix, iy))));
      }
      if (lit > 0) {
        canvas.drawPath(
            path,
            fill
              ..color = faded(
                  spec.accent,
                  (spec.intensity *
                          lit *
                          (style == HexCells.outline ? 0.5 : 0.8))
                      .clamp(0.0, 1.0)));
      }
      if (style == HexCells.raised) {
        _hexBevel(canvas, corners, light, dark);
      } else if (style == HexCells.outline) {
        canvas.drawPath(path, stroke);
      }
    }
  }
}

/// _hexLit is how lit the cell at [ix], [iy] (its middle [cx], [cy]) is
/// at [t], by [shading]: nought is not lit at all.
double _hexLit(ProceduralSpec spec, HexShading shading, ValueNoise noise,
    Rect rect, double r, int ix, int iy, double cx, double cy, double t) {
  switch (shading) {
    case HexShading.drifts:
      var f = noise.fbm(ix * 0.12 + t * 0.15, iy * 0.12, octaves: 3);
      return ((f - (1 - spec.density * 0.8)) * 3).clamp(0.0, 1.0);
    case HexShading.ripple:
      var d = (Offset(cx, cy) - rect.center).distance / r;
      var wave = 0.5 + 0.5 * math.sin(d * 0.6 - t * 2.5);
      return math.pow(wave, 4) * spec.density * 1.6;
    case HexShading.scattered:
      return hash(spec.seed, ix, iy) < spec.density * 0.4
          ? hash(spec.seed + 3, ix, iy) *
              (spec.animated
                  ? 0.5 +
                      0.5 *
                          math.sin(t * 1.5 + hash(spec.seed + 5, ix, iy) * 6.3)
                  : 1)
          : 0;
  }
}

/// _hexBevel edges a raised cell: the edges facing up catch the light and
/// the ones facing down are in shadow.
void _hexBevel(
    ui.Canvas canvas, List<Offset> corners, Paint light, Paint dark) {
  for (var k = 0; k < 6; k++) {
    var a = corners[k], b = corners[(k + 1) % 6];
    // Corner nought is the top; the three edges after it face right and
    // down, the three before it left and up.
    var down = k >= 1 && k <= 3;
    canvas.drawLine(a, b, down ? dark : light);
  }
}

/// _along is the point [d] along the polyline [pts].
Offset _along(List<Offset> pts, double d) {
  for (var i = 0; i + 1 < pts.length; i++) {
    var seg = (pts[i + 1] - pts[i]).distance;
    if (d <= seg) {
      return seg == 0 ? pts[i] : Offset.lerp(pts[i], pts[i + 1], d / seg)!;
    }
    d -= seg;
  }
  return pts.last;
}

/// _circuit is right-angled traces with pads where they turn -- or, angled,
/// traces cut across their corners the way a board is routed -- with chips
/// sitting over them and data running along them.
void _circuit(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  var cell = _unit(rect, spec) * 1.6;
  var cols = math.max(2, (rect.width / cell).ceil());
  var rows = math.max(2, (rect.height / cell).ceil());
  var rnd = SeededRandom(spec.seed);
  var traces = 4 + (spec.density * 60).round();
  var stroke = math.max(0.8, cell * 0.06) * spec.p("weight");
  var angled =
      spec.choiceOf(CircuitCorners.values, "corners") == CircuitCorners.angled;
  var pads = spec.choiceOf(CircuitPads.values, "pads");
  var pulses = spec.p("pulses");

  var glow = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = stroke
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;

  for (var i = 0; i < traces; i++) {
    var pts = _circuitWalk(rnd, rect, cell, cols, rows, spec.variation);

    // A slow pulse when animated, so the board looks powered; each trace has
    // its own phase so they do not breathe together.
    var phase = rnd.next() * math.pi * 2;
    var pulse = spec.animated ? 0.55 + 0.45 * math.sin(t * 1.6 + phase) : 1.0;

    var route = angled && pts.length > 2 ? _cutCorners(pts, cell * 0.45) : pts;
    var path = Path()..addPolygon(route, false);
    glow.color = faded(spec.foreground, spec.intensity * 0.45 * pulse);
    canvas.drawPath(path, glow);

    if (pads != CircuitPads.none) {
      // Square corners have a pad on every turn; routed traces only end in
      // one -- a via -- since a cut corner has nothing to land a pad on.
      _circuitPads(canvas, angled ? [pts.first, pts.last] : pts.skip(1), pads,
          stroke, faded(spec.accent, spec.intensity * 0.7 * pulse));
    }

    if (pulses > 0 && hash(spec.seed + 61, i, 0) < pulses) {
      _circuitPulse(canvas, spec, route, i, stroke, t);
    }
  }

  _circuitChips(canvas, rect, spec, cell, cols, rows, stroke);
}

/// _circuitWalk is one trace's corners: from a random point of the [cols]
/// by [rows] grid of [cell]s, runs turning a right angle each time, more of
/// them the more [variation].
List<Offset> _circuitWalk(SeededRandom rnd, Rect rect, double cell, int cols,
    int rows, double variation) {
  var x = rnd.intRange(0, cols);
  var y = rnd.intRange(0, rows);
  var len = 3 + rnd.intRange(0, 6 + (variation * 14).round());
  var pts = <Offset>[Offset(rect.left + x * cell, rect.top + y * cell)];

  var horizontal = rnd.next() < 0.5;
  for (var s = 0; s < len; s++) {
    var run = 1 + rnd.intRange(0, 4);
    if (horizontal) {
      x += rnd.next() < 0.5 ? run : -run;
    } else {
      y += rnd.next() < 0.5 ? run : -run;
    }
    x = x.clamp(0, cols);
    y = y.clamp(0, rows);
    pts.add(Offset(rect.left + x * cell, rect.top + y * cell));
    horizontal = !horizontal;
  }
  return pts;
}

/// _cutCorners is [pts] with each corner cut across at forty-five degrees,
/// up to [cut] each way, as a board is routed.
List<Offset> _cutCorners(List<Offset> pts, double cut) {
  var route = [pts.first];
  for (var k = 1; k + 1 < pts.length; k++) {
    var p = pts[k], a = pts[k - 1], b = pts[k + 1];
    var toA = a - p, toB = b - p;
    if (toA.distance < 1e-6 || toB.distance < 1e-6) continue;
    var c = math.min(cut, math.min(toA.distance, toB.distance) / 2);
    route.add(p + toA / toA.distance * c);
    route.add(p + toB / toB.distance * c);
  }
  route.add(pts.last);
  return route;
}

/// _circuitPads draws a pad, filled or a ring, at each of [at].
void _circuitPads(ui.Canvas canvas, Iterable<Offset> at, CircuitPads pads,
    double stroke, Color colour) {
  var padPaint = Paint()..color = colour;
  var ring = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = stroke * 0.9
    ..color = padPaint.color;
  for (var p in at) {
    if (pads == CircuitPads.rings) {
      canvas.drawCircle(p, stroke * 2.2, ring);
    } else {
      canvas.drawCircle(p, stroke * 1.8, padPaint);
    }
  }
}

/// _circuitPulse draws trace [i]'s data pulse, where it has run to along
/// [route] at [t].
void _circuitPulse(ui.Canvas canvas, ProceduralSpec spec, List<Offset> route,
    int i, double stroke, double t) {
  var total = 0.0;
  for (var k = 0; k + 1 < route.length; k++) {
    total += (route[k + 1] - route[k]).distance;
  }
  if (total <= 0) return;
  var speed = 0.15 + hash(spec.seed + 67, i, 1) * 0.25;
  var f = t * speed + hash(spec.seed + 71, i, 2);
  f -= f.floorToDouble();
  pulseDot(canvas, _along(route, f * total), stroke * 1.3,
      faded(spec.accent, spec.intensity));
}

/// _circuitChips draws chips over the traces, as if the traces ran
/// underneath to their pins.
void _circuitChips(ui.Canvas canvas, Rect rect, ProceduralSpec spec,
    double cell, int cols, int rows, double stroke) {
  var chips =
      (spec.p("chips") * rect.width * rect.height / (cell * cell * 40)).round();
  for (var i = 0; i < chips; i++) {
    var wide = 3 + (hash(spec.seed + 81, i, 0) * 5).floor();
    var tall = 2 + (hash(spec.seed + 83, i, 1) * 3).floor();
    var cx = (hash(spec.seed + 87, i, 2) * cols).floor();
    var cy = (hash(spec.seed + 89, i, 3) * rows).floor();
    var body = Rect.fromLTWH(
        rect.left + cx * cell + cell * 0.15,
        rect.top + cy * cell + cell * 0.15,
        wide * cell - cell * 0.3,
        tall * cell - cell * 0.3);
    var pin = Paint()
      ..strokeWidth = math.max(0.8, stroke * 0.8)
      ..color = faded(spec.foreground, spec.intensity * 0.7);
    var pitch = cell * 0.35;
    for (var x = body.left + pitch / 2; x < body.right; x += pitch) {
      canvas.drawLine(
          Offset(x, body.top - cell * 0.18), Offset(x, body.top), pin);
      canvas.drawLine(
          Offset(x, body.bottom), Offset(x, body.bottom + cell * 0.18), pin);
    }
    canvas.drawRRect(
        RRect.fromRectAndRadius(body, Radius.circular(cell * 0.06)),
        Paint()
          ..color =
              Color.lerp(spec.background, const Color(0xFF000000), 0.35)!);
    canvas.drawRRect(
        RRect.fromRectAndRadius(body, Radius.circular(cell * 0.06)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.8, stroke * 0.7)
          ..color = faded(spec.foreground, spec.intensity * 0.6));
    // The dot that says which way round it goes.
    canvas.drawCircle(
        body.topLeft + Offset(cell * 0.2, cell * 0.2),
        cell * 0.06,
        Paint()..color = faded(spec.foreground, spec.intensity * 0.5));
  }
}

/// _drawGlyph draws one character centred on [at]. A dense rain draws
/// thousands a frame, so each is laid out once (laidOutText), its alpha in
/// sixteen steps so that fading tails reuse painters.
void _drawGlyph(
    ui.Canvas canvas, String glyph, Offset at, double size, Color color,
    {String? family}) {
  if (color.a <= 0.004 || size < 1) return;
  var painter = laidOutText(glyph,
      size: size, color: color, family: family, alphaSteps: 15);
  painter.paint(canvas, at - Offset(painter.width / 2, painter.height / 2));
}

/// _rain is columns of falling glyphs, brightest at the head of each column
/// -- or, as a field, glyphs scattered at varying size and angle.
void _rain(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  if (spec.choiceOf(RainKind.values, "mode") == RainKind.field) {
    return _symbolField(canvas, rect, spec, t);
  }
  var glyphs = _characters(spec);
  var size = _unit(rect, spec);
  var colWidth = size * 0.9 * spec.p("spacing");
  var cols = (rect.width / colWidth).ceil() + 1;
  var rowsOnScreen = (rect.height / size).ceil() + 2;
  var trail = spec.p("trail");
  var up = spec.choiceOf(RainFalls.values, "direction") == RainFalls.up;
  var heads = spec.on("headGlow");
  var font = _glyphFont(spec);

  for (var ix = 0; ix < cols; ix++) {
    if (hash(spec.seed + 5, ix, 0) > spec.density * 1.4) continue;

    var speed =
        0.4 + hash(spec.seed + 11, ix, 1) * (0.6 + spec.variation * 2.5);
    var tail = (4 +
            (hash(spec.seed + 17, ix, 2) * (6 + spec.variation * 26)).round()) *
        trail;
    var tailLen = math.max(1, tail.round());
    // The head is in rows and advances with time. Offset by the column's
    // hash so the columns do not start level, the most obvious giveaway.
    var head = (hash(spec.seed + 23, ix, 3) * rowsOnScreen * 3) +
        (spec.animated ? t * speed * 6 : 0);

    var x = rect.left + ix * colWidth;
    for (var k = 0; k < tailLen; k++) {
      var row = (head - k) % (rowsOnScreen + tailLen);
      var y = up ? rect.bottom - row * size : rect.top + row * size;
      if (y < rect.top - size || y > rect.bottom + size) continue;

      // The glyph is chosen by cell, not place in the tail, so a column's
      // characters stay put while the light runs down them: falling light
      // rather than scrolling text.
      var cellRow = row.floor();
      var gi = (hash(spec.seed + 31, ix,
                  cellRow + (spec.animated ? (t * speed).floor() : 0)) *
              glyphs.length)
          .floor()
          .clamp(0, glyphs.length - 1);

      var fade = k == 0 ? 1.0 : (1 - k / tailLen);
      var color = k == 0 ? spec.accent : spec.foreground;
      if (k == 0 && heads) {
        canvas.drawCircle(
            Offset(x, y),
            size * 1.1,
            Paint()
              ..blendMode = BlendMode.plus
              ..shader = ui.Gradient.radial(Offset(x, y), size * 1.1, [
                faded(spec.accent, spec.intensity * 0.5),
                faded(spec.accent, 0),
              ]));
      }
      _drawGlyph(canvas, glyphs[gi], Offset(x, y), size,
          faded(color, spec.intensity * fade * fade),
          family: font);
    }
  }
}

/// _characters is [spec]'s glyphs as whole characters, a pair of UTF-16
/// halves being one, so a character outside the basic plane is drawn and
/// not its halves. The last set split is kept: every frame asks again.
List<String> _characters(ProceduralSpec spec) {
  var glyphs = spec.glyphs.isEmpty ? defaultGlyphs : spec.glyphs;
  if (glyphs != _splitGlyphs.$1) {
    _splitGlyphs =
        (glyphs, [for (var rune in glyphs.runes) String.fromCharCode(rune)]);
  }
  return _splitGlyphs.$2;
}

(String, List<String>) _splitGlyphs = ("", const []);

/// _glyphFont is the face the symbols are drawn in: the system's own, which
/// has the most characters, or one of the app's.
String? _glyphFont(ProceduralSpec spec) =>
    switch (spec.choiceOf(GlyphFont.values, "glyphFont")) {
      GlyphFont.system => null,
      GlyphFont.mono => "RobotoMono",
      GlyphFont.serif => "PTSerif",
    };

void _symbolField(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  var glyphs = _characters(spec);
  var rnd = SeededRandom(spec.seed);
  var base = _unit(rect, spec);
  var count = 10 + (spec.density * 400).round();
  var font = _glyphFont(spec);

  for (var i = 0; i < count; i++) {
    var px = rnd.next(), py = rnd.next();
    var sizeF = rnd.range(0.4, 1 + spec.variation * 2.5);
    var angle = rnd.range(-1, 1) * spec.variation * math.pi;
    var gi = rnd.intRange(0, glyphs.length);
    var pick = rnd.next();
    var bob = rnd.range(0.3, 1.6);

    var p = Offset(
      rect.left + rect.width * px,
      rect.top +
          rect.height * py +
          (spec.animated ? math.sin(t * bob + i) * base * 0.4 : 0),
    );
    canvas.save();
    canvas.translate(p.dx, p.dy);
    canvas.rotate(angle);
    _drawGlyph(
        canvas,
        glyphs[gi],
        Offset.zero,
        base * sizeF,
        faded(pick < 0.2 ? spec.accent : spec.foreground,
            spec.intensity * rnd.range(0.15, 0.9)),
        family: font);
    canvas.restore();
  }
}
