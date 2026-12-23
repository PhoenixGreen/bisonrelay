part of 'generators.dart';

// graphic.dart is the Graphic & comic family: the halftone screen and its
// dots, speed lines, hatching, and every kind of splatter (drips, spray,
// splashes, watercolour).

/// _halftone is the comic-book dot screen: dots sized by ink, the grid tilted
/// at least fifteen degrees so the eye sees tone rather than a grid.
void _halftone(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  var step = math.max(3.0, _unit(rect, spec) * 1.2);
  var noise = ValueNoise(spec.seed);
  var paint = Paint();
  // One path, cleared for each dot: tens of thousands a frame at the
  // smallest Size.
  var dot = Path();

  var angle = (15 + spec.variation * 30) * math.pi / 180;
  var cos = math.cos(angle), sin = math.sin(angle);

  var reach = (rect.width + rect.height);
  var cols = (reach / step).ceil();
  var rows = (reach / step).ceil();
  var centre = rect.center;
  var shape = spec.choiceOf(HalftoneDot.values, "dotShape");
  var inkKind = spec.choiceOf(HalftoneInk.values, "ink");
  var far = math.sqrt(rect.width * rect.width + rect.height * rect.height) / 2;

  var near = rect.inflate(step);

  for (var iy = -rows; iy <= rows; iy++) {
    var gy = iy * step;
    // Only the run of this row's cells that can land near the page: the
    // whole square of cells, most of it off the page, cost millions of steps
    // a frame at the smallest Size.
    var (from, to) = _within(
        step * cos, centre.dx - gy * sin, near.left, near.right, -cols, cols);
    var (fromY, toY) = _within(
        step * sin, centre.dy + gy * cos, near.top, near.bottom, from, to);
    for (var ix = fromY; ix <= toY; ix++) {
      var gx = ix * step;
      var p = Offset(
        centre.dx + gx * cos - gy * sin,
        centre.dy + gx * sin + gy * cos,
      );
      if (!near.contains(p)) continue;

      // Ink: by default a smooth field, so dots swell in drifts rather than
      // an even stipple; otherwise a fade across or from the centre.
      var ink = switch (inkKind) {
        HalftoneInk.across => ((p.dx - rect.left) / rect.width * 0.95 +
                (noise.fbm(p.dx / rect.width * 4, p.dy / rect.height * 4,
                            octaves: 2) -
                        0.5) *
                    0.15 *
                    spec.variation)
            .clamp(0.0, 1.0),
        HalftoneInk.fromMiddle =>
          (1 - (p - rect.center).distance / far).clamp(0.0, 1.0),
        HalftoneInk.drifts => noise.fbm(
            (p.dx / rect.width) * 3 + t * 0.15, (p.dy / rect.height) * 3,
            octaves: 3),
      };
      var size = step * 0.62 * ink * (0.35 + spec.density * 1.3);
      if (size <= 0.15) continue;

      // Accent where drifted ink is heaviest; never on fades (a hard blob).
      paint.color = faded(
          inkKind == HalftoneInk.drifts && ink > 0.72
              ? spec.accent
              : spec.foreground,
          spec.intensity.clamp(0.0, 1.0));
      if (shape == HalftoneDot.circle) {
        canvas.drawCircle(p, size, paint);
      } else {
        _screenDot(canvas, dot, p, size, step, shape, cos, sin, paint);
      }
    }
  }
}

/// _within is the run of whole steps i, from [from] to [to], for which
/// `i * per + at` may fall between [low] and [high], a step wider either
/// side so the caller's own test decides each edge.
(int, int) _within(
    double per, double at, double low, double high, int from, int to) {
  if (per == 0) return low <= at && at < high ? (from, to) : (1, 0);
  var a = (low - at) / per, b = (high - at) / per;
  if (per < 0) (a, b) = (b, a);
  if (!a.isFinite || !b.isFinite) return (from, to);
  return (math.max(from, a.floor() - 1), math.min(to, b.ceil() + 1));
}

/// _screenDot is one non-round halftone dot turned to the screen: a square,
/// a diamond, or for lines a bar the width of its cell (side by side, a
/// line screen).
void _screenDot(ui.Canvas canvas, Path dot, Offset p, double size, double step,
    HalftoneDot shape, double cos, double sin, Paint paint) {
  Offset turned(double x, double y) =>
      Offset(p.dx + x * cos - y * sin, p.dy + x * sin + y * cos);
  List<Offset> corners;
  switch (shape) {
    case HalftoneDot.square:
      var h = size * 0.9;
      corners = [turned(-h, -h), turned(h, -h), turned(h, h), turned(-h, h)];
    case HalftoneDot.diamond:
      var h = size * 1.2;
      corners = [turned(0, -h), turned(h, 0), turned(0, h), turned(-h, 0)];
    case HalftoneDot.lines || HalftoneDot.circle:
      var w = step / 2 + 0.5, h = size * 0.8;
      corners = [turned(-w, -h), turned(w, -h), turned(w, h), turned(-w, h)];
  }
  canvas.drawPath(
      dot
        ..reset()
        ..addPolygon(corners, true),
      paint);
}

/// _speedLines is the ray burst: wedges thrown out from a point, thick at
/// the frame edge and coming to nothing at the middle, as inked lines do.
void _speedLines(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  if (spec.choiceOf(BurstKind.values, "burstKind") == BurstKind.parallel) {
    return _parallelLines(canvas, rect, spec, t);
  }
  // By default the point wanders with the seed but stays near the middle (a
  // burst on a corner is a fan); "aim" can centre it or place it.
  var from = switch (spec.choiceOf(BurstAim.values, "aim")) {
    BurstAim.middle => rect.center,
    BurstAim.placed => Offset(rect.left + rect.width * spec.p("aimX"),
        rect.top + rect.height * spec.p("aimY")),
    BurstAim.shuffled => Offset(
        rect.center.dx + (hash(spec.seed, 3, 1) - 0.5) * rect.width * 0.4,
        rect.center.dy + (hash(spec.seed, 5, 2) - 0.5) * rect.height * 0.4,
      ),
  };
  var reach = (rect.width + rect.height) * 0.9;
  var count = (12 + spec.density * 90).round();
  var paint = Paint();

  for (var i = 0; i < count; i++) {
    // Spread unevenly, or the rays comb into a moiré where they meet.
    var about = (i / count) * 2 * math.pi +
        (hash(spec.seed + 11, i, 0) - 0.5) * spec.variation * 0.7 +
        t * 0.05;
    var width =
        (0.004 + hash(spec.seed + 17, i, 1) * 0.03 * (0.4 + spec.variation)) *
            2 *
            math.pi;
    // A gap in the middle, so the burst has an eye to it.
    var near =
        reach * (0.03 + hash(spec.seed + 23, i, 2) * 0.35 * spec.variation);
    var far = reach * (0.7 + hash(spec.seed + 29, i, 3) * 0.5);

    Offset at(double a, double d) =>
        Offset(from.dx + math.cos(a) * d, from.dy + math.sin(a) * d);

    var path = ui.Path()
      ..moveTo(at(about, near).dx, at(about, near).dy)
      ..lineTo(at(about - width, far).dx, at(about - width, far).dy)
      ..lineTo(at(about + width, far).dx, at(about + width, far).dy)
      ..close();

    paint.color = faded(
        i % 7 == 0 ? spec.accent : spec.foreground,
        (spec.intensity * (0.55 + hash(spec.seed + 31, i, 4) * 0.45))
            .clamp(0.0, 1.0));
    canvas.drawPath(path, paint);
  }
}

/// _parallelLines is speed lines that all run one way, rather than a burst
/// out of a point.
void _parallelLines(
    ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  var count = (12 + spec.density * 90).round();
  var paint = Paint();
  // Horizontal here; the pattern's own rotation turns them.
  for (var i = 0; i < count; i++) {
    var y = rect.top + hash(spec.seed + 3, i, 0) * rect.height;
    var thick = rect.height *
        (0.002 + hash(spec.seed + 5, i, 1) * 0.012 * (0.4 + spec.variation));
    var len = rect.width * (0.25 + hash(spec.seed + 7, i, 2) * 0.6);
    // Each streak at its own pace, wrapping once off the far side.
    var speed = 0.2 + hash(spec.seed + 9, i, 3) * 0.6;
    var x0 = hash(spec.seed + 11, i, 4) + (spec.animated ? t * speed : 0);
    x0 = (x0 - x0.floorToDouble()) * (rect.width + len) - len;
    var a = Offset(rect.left + x0, y), b = Offset(rect.left + x0 + len, y);
    paint.shader = ui.Gradient.linear(a, b, [
      faded(i % 7 == 0 ? spec.accent : spec.foreground, 0),
      faded(i % 7 == 0 ? spec.accent : spec.foreground, spec.intensity),
    ]);
    // Tapered: thick at the leading end and nothing at the tail.
    canvas.drawPath(
        Path()
          ..moveTo(a.dx, a.dy)
          ..lineTo(b.dx, b.dy - thick)
          ..lineTo(b.dx, b.dy + thick)
          ..close(),
        paint);
  }
}

/// _crosshatch is inked hatching: one to three crossed passes, by density.
void _crosshatch(ui.Canvas canvas, Rect rect, ProceduralSpec spec) {
  var step = math.max(2.0, _unit(rect, spec) * 0.9);
  var shaded = spec.choiceOf(HatchTone.values, "tone") == HatchTone.shaded;
  var wobble = spec.p("wobble");
  var noise = ValueNoise(spec.seed + 3);
  var reach = rect.width + rect.height;
  var passes = spec.density > 0.66 ? 3 : (spec.density > 0.33 ? 2 : 1);

  for (var pass = 0; pass < passes; pass++) {
    var angle = (30 + pass * 55 + spec.variation * 25) * math.pi / 180;
    var paint = Paint()
      ..color = faded(pass == 2 ? spec.accent : spec.foreground,
          (spec.intensity * (0.75 - pass * 0.18)).clamp(0.0, 1.0))
      ..strokeWidth = math.max(0.6, step * 0.1 * (1 + spec.density))
      ..strokeCap = StrokeCap.round;

    var across = Offset(math.cos(angle), math.sin(angle));
    var along = Offset(-across.dy, across.dx);
    var lines = (reach / step).ceil();
    for (var i = -lines; i <= lines; i++) {
      // Hand-inked: unevenly spaced, uneven lengths.
      var off =
          i * step + hashRange(spec.seed + pass, i, 0, -1, 1) * step * 0.3;
      var mid = rect.center + along * off;
      var half = reach /
          2 *
          (0.75 +
              hash(spec.seed + pass * 7, i, 3) * 0.5 * (0.3 + spec.variation));
      if (!shaded && wobble <= 0) {
        canvas.drawLine(mid - across * half, mid + across * half, paint);
      } else {
        _hatchLine(canvas, rect, noise, paint,
            mid: mid,
            across: across,
            along: along,
            half: half,
            step: step,
            pass: pass,
            line: i,
            shaded: shaded,
            wobble: wobble);
      }
    }
  }
}

/// _hatchLine is one hand-drawn stroke of hatching, wavering by [wobble]
/// and, when [shaded], laid only where the tone is dark enough for [pass].
void _hatchLine(ui.Canvas canvas, Rect rect, ValueNoise noise, Paint paint,
    {required Offset mid,
    required Offset across,
    required Offset along,
    required double half,
    required double step,
    required int pass,
    required int line,
    required bool shaded,
    required double wobble}) {
  var pieces = math.max(4, (half * 2 / (step * 1.5)).ceil());
  // Each later pass needs a darker tone, so the third pass lands only in
  // the deepest shadow: that is how hatching makes a tone.
  var threshold = 0.35 + pass * 0.15;
  var inRun = false;
  var path = Path();
  for (var k = 0; k <= pieces; k++) {
    var f = k / pieces;
    var p = mid + across * (half * (f * 2 - 1));
    if (wobble > 0) {
      var w = (noise.fbm(p.dx / step * 0.15, p.dy / step * 0.15 + line,
                  octaves: 2) -
              0.5) *
          step *
          wobble *
          1.6;
      p += along * w;
    }
    var dark = !shaded ||
        noise.fbm((p.dx - rect.left) / rect.width * 3,
                (p.dy - rect.top) / rect.height * 3,
                octaves: 3) >
            threshold;
    if (dark) {
      if (!inRun) {
        path.moveTo(p.dx, p.dy);
        inRun = true;
      } else {
        path.lineTo(p.dx, p.dy);
      }
    } else {
      inRun = false;
    }
  }
  canvas.drawPath(
      path,
      Paint()
        ..color = paint.color
        ..strokeWidth = paint.strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke);
}

/// _splatter is thrown ink: blobs, satellite droplets round them, and drips
/// off some; each other splatKind is drawn by its own function below.
void _splatter(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  switch (spec.choiceOf(SplatKind.values, "splatKind")) {
    case SplatKind.blobs:
      break;
    case SplatKind.drips:
      return _drips(canvas, rect, spec, t);
    case SplatKind.spray:
      return _spray(canvas, rect, spec);
    case SplatKind.splash:
      return _splash(canvas, rect, spec);
    case SplatKind.watercolour:
      return _watercolour(canvas, rect, spec);
  }
  var unit = _unit(rect, spec);
  var blobs = (2 + spec.density * 22).round();
  var paint = Paint();

  for (var i = 0; i < blobs; i++) {
    var at = Offset(
      rect.left + hash(spec.seed + 3, i, 0) * rect.width,
      rect.top + hash(spec.seed + 5, i, 1) * rect.height,
    );
    var size = unit * (0.6 + hash(spec.seed + 7, i, 2) * 2.4);
    paint.color = faded(i % 5 == 0 ? spec.accent : spec.foreground,
        spec.intensity.clamp(0.0, 1.0));

    // The blob: a wobbling closed curve, not a circle.
    var path = ui.Path();
    const steps = 18;
    for (var s = 0; s <= steps; s++) {
      var a = s / steps * 2 * math.pi;
      var r = size *
          (0.6 +
              0.55 *
                  hash(spec.seed + 11, i, s % steps) *
                  (0.5 + spec.variation) +
              0.12 * math.sin(a * 3 + t));
      var p = Offset(at.dx + math.cos(a) * r, at.dy + math.sin(a) * r);
      s == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path..close(), paint);

    // Satellites, which are most of what makes it read as a splash.
    var drops = (3 + spec.variation * 14).round();
    for (var d = 0; d < drops; d++) {
      var away = size * (1.3 + hash(spec.seed + 13, i, d) * 4);
      var about = hash(spec.seed + 17, i, d + 40) * 2 * math.pi;
      var r = size * 0.08 * (0.4 + hash(spec.seed + 19, i, d + 80) * 1.8);
      canvas.drawCircle(
          Offset(
              at.dx + math.cos(about) * away, at.dy + math.sin(about) * away),
          r,
          paint);
    }

    if (hash(spec.seed + 23, i, 9) < 0.4) {
      var run = size * (1 + hash(spec.seed + 29, i, 10) * 3);
      var wide = size * 0.22;
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(at.dx - wide / 2, at.dy, wide, run),
              Radius.circular(wide / 2)),
          paint);
      canvas.drawCircle(Offset(at.dx, at.dy + run), wide * 0.8, paint);
    }
  }
}

/// _drips is paint running down from the top edge: a wet band, and runs of
/// different lengths hanging from it, each ending in a drop.
void _drips(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  var unit = _unit(rect, spec);
  var runs = (6 + spec.density * 40).round();
  var band = rect.height * (0.04 + spec.density * 0.08);
  for (var layer = 0; layer < 2; layer++) {
    var colour = layer == 0 ? spec.foreground : spec.accent;
    var paint = Paint()..color = faded(colour, spec.intensity.clamp(0.0, 1.0));
    var seed = spec.seed + layer * 101;
    var top = rect.top + (layer == 0 ? 0 : band * 0.4);
    var depth = layer == 0 ? band : band * 0.55;
    var edge = Path()..moveTo(rect.left, top);
    var steps = 40;
    for (var k = 0; k <= steps; k++) {
      var x = rect.left + rect.width * k / steps;
      edge.lineTo(x, top + depth * (0.7 + 0.3 * hash(seed, k, 0)));
    }
    edge
      ..lineTo(rect.right, top)
      ..close();
    canvas.drawPath(edge, paint);
    var many = layer == 0 ? runs : runs ~/ 3;
    for (var i = 0; i < many; i++) {
      var x = rect.left + hash(seed, i, 1) * rect.width;
      var w = unit * (0.25 + hash(seed, i, 2) * 0.9 * (0.4 + spec.variation));
      var full = rect.height * (0.08 + hash(seed, i, 3) * 0.7);
      // Animated, each run creeps down to its full length and stays there.
      var grown = spec.animated
          ? (t * (0.15 + hash(seed, i, 4) * 0.3)).clamp(0.0, 1.0)
          : 1.0;
      var len = full * (1 - math.pow(1 - grown, 2));
      var y0 = top + depth * 0.5;
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(x - w / 2, y0, w, len), Radius.circular(w / 2)),
          paint);
      canvas.drawCircle(Offset(x, y0 + len), w * 0.75, paint);
    }
  }
}

/// _spray is airbrushed paint: clouds of fine specks, thick in the middle
/// and thinning out.
void _spray(ui.Canvas canvas, Rect rect, ProceduralSpec spec) {
  var unit = _unit(rect, spec);
  var clouds = (2 + spec.density * 10).round();
  var rnd = SeededRandom(spec.seed);
  for (var c = 0; c < clouds; c++) {
    var centre = Offset(rect.left + rnd.next() * rect.width,
        rect.top + rnd.next() * rect.height);
    var r = unit * (3 + rnd.next() * 8);
    var colour = c % 3 == 2 ? spec.accent : spec.foreground;
    var specks = (r * r / (unit * unit) * 45).round().clamp(80, 12000);
    var points = Float32List(specks * 2);
    for (var k = 0; k < specks; k++) {
      // Gathered towards the middle: a power above 1 of a random number is
      // small more often than large.
      var d = r * math.pow(rnd.next(), 1.6 - spec.variation * 0.6);
      var a = rnd.next() * math.pi * 2;
      points[k * 2] = centre.dx + math.cos(a) * d;
      points[k * 2 + 1] = centre.dy + math.sin(a) * d;
    }
    canvas.drawRawPoints(
        ui.PointMode.points,
        points,
        Paint()
          ..strokeWidth = math.max(1.0, unit * 0.09)
          ..strokeCap = StrokeCap.round
          ..color = faded(colour, spec.intensity * 0.9));
  }
}

/// _smoothClosed is a closed Catmull-Rom curve through [pts], as cubics.
/// Fewer than three points gives an empty path.
Path _smoothClosed(List<Offset> pts) {
  var path = Path();
  var n = pts.length;
  if (n < 3) return path;
  path.moveTo(pts[0].dx, pts[0].dy);
  for (var i = 0; i < n; i++) {
    var p0 = pts[(i - 1 + n) % n], p1 = pts[i];
    var p2 = pts[(i + 1) % n], p3 = pts[(i + 2) % n];
    var c1 = p1 + (p2 - p0) / 6, c2 = p2 - (p3 - p1) / 6;
    path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
  }
  return path..close();
}

/// _splash is paint thrown at a wall: a smooth body, spikes with drops off
/// their tips, teardrops flung further, and a fine mist.
void _splash(ui.Canvas canvas, Rect rect, ProceduralSpec spec) {
  var unit = _unit(rect, spec);
  var splats = (1 + spec.density * 9).round();
  var short = math.min(rect.width, rect.height);
  for (var k = 0; k < splats; k++) {
    var seed = spec.seed * 31 + k * 977;
    var c = Offset(rect.left + hash(seed, 1, 0) * rect.width,
        rect.top + hash(seed, 2, 0) * rect.height);
    var r = short * (0.04 + hash(seed, 3, 0) * 0.08) * (unit / (short * 0.05));
    var colour = hash(seed, 4, 0) < 0.25 ? spec.accent : spec.foreground;
    var paint = Paint()
      ..color = faded(colour, spec.intensity.clamp(0.0, 1.0))
      ..isAntiAlias = true;
    var wild = 0.4 + spec.variation;

    _splashBody(canvas, seed, c, r, wild, paint);
    _splashSpikes(canvas, seed, c, r, wild, paint);
    _splashDrops(canvas, seed, c, r, wild, paint);
    _splashMist(canvas, seed, c, r, wild, paint.color);
  }
}

/// _splashBody is a splash's smooth body: a lumpy round of radius [r] about
/// [c], lumpier the [wild]er.
void _splashBody(
    ui.Canvas canvas, int seed, Offset c, double r, double wild, Paint paint) {
  const around = 28;
  var body = [
    for (var i = 0; i < around; i++)
      (() {
        var a = i / around * math.pi * 2;
        var lump = 0.78 +
            0.3 * hash(seed, i, 5) * wild +
            0.12 * math.sin(a * 3 + hash(seed, 6, 0) * 6);
        return c + Offset(math.cos(a), math.sin(a)) * r * lump;
      })(),
  ];
  canvas.drawPath(_smoothClosed(body), paint);
}

/// _splashSpikes is a splash's spikes out of its body, some with a drop off
/// the tip.
void _splashSpikes(
    ui.Canvas canvas, int seed, Offset c, double r, double wild, Paint paint) {
  var spikes = (6 + wild * 12).round();
  for (var i = 0; i < spikes; i++) {
    var a = hash(seed, i, 7) * math.pi * 2;
    var dir = Offset(math.cos(a), math.sin(a));
    var side = Offset(-dir.dy, dir.dx);
    var len = r * (0.5 + hash(seed, i, 8) * 1.4 * wild);
    var w = r * (0.08 + hash(seed, i, 9) * 0.14);
    var base = c + dir * r * 0.7;
    var tip = base + dir * (r * 0.3 + len);
    var path = Path()
      ..moveTo((base + side * w).dx, (base + side * w).dy)
      ..quadraticBezierTo((base + dir * len * 0.5 + side * w * 0.35).dx,
          (base + dir * len * 0.5 + side * w * 0.35).dy, tip.dx, tip.dy)
      ..quadraticBezierTo(
          (base + dir * len * 0.5 - side * w * 0.35).dx,
          (base + dir * len * 0.5 - side * w * 0.35).dy,
          (base - side * w).dx,
          (base - side * w).dy)
      ..close();
    canvas.drawPath(path, paint);
    if (hash(seed, i, 10) < 0.55) {
      var drop = tip + dir * w * (1.2 + hash(seed, i, 11) * 2);
      canvas.drawCircle(drop, w * (0.5 + hash(seed, i, 12) * 0.6), paint);
    }
  }
}

/// _splashDrops is a splash's teardrops flung further, each pointing back
/// the way it came.
void _splashDrops(
    ui.Canvas canvas, int seed, Offset c, double r, double wild, Paint paint) {
  var drops = (8 + wild * 22).round();
  for (var i = 0; i < drops; i++) {
    var a = hash(seed, i, 13) * math.pi * 2;
    var dir = Offset(math.cos(a), math.sin(a));
    var far = r * (1.5 + math.pow(hash(seed, i, 14), 1.5) * 3.5 * wild);
    var size = r *
        0.12 *
        (1.2 - far / (r * 5.5)).clamp(0.15, 1.0) *
        (0.5 + hash(seed, i, 15));
    var at = c + dir * far;
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.rotate(a);
    canvas.drawPath(
        Path()
          ..addOval(Rect.fromCenter(
              center: Offset.zero, width: size * 2.6, height: size * 1.6))
          ..moveTo(-size * 1.1, -size * 0.45)
          ..quadraticBezierTo(-size * 2.8, 0, -size * 1.1, size * 0.45)
          ..close(),
        paint);
    canvas.restore();
  }
}

/// _splashMist is a splash's fine mist of points round it.
void _splashMist(
    ui.Canvas canvas, int seed, Offset c, double r, double wild, Color colour) {
  var mist = (40 + wild * 160).round();
  var points = Float32List(mist * 2);
  for (var i = 0; i < mist; i++) {
    var a = hash(seed, i, 16) * math.pi * 2;
    var d = r * (1.1 + math.pow(hash(seed, i, 17), 0.7) * 3.2);
    points[i * 2] = c.dx + math.cos(a) * d;
    points[i * 2 + 1] = c.dy + math.sin(a) * d;
  }
  canvas.drawRawPoints(
      ui.PointMode.points,
      points,
      Paint()
        ..color = colour
        ..strokeWidth = math.max(1.0, r * 0.03)
        ..strokeCap = StrokeCap.round);
}

/// _watercolour is washes on paper: each four thin layers slightly out of
/// line, darker at the edges where the pigment gathered.
void _watercolour(ui.Canvas canvas, Rect rect, ProceduralSpec spec) {
  var unit = _unit(rect, spec);
  var short = math.min(rect.width, rect.height);
  var washes = (2 + spec.density * 9).round();
  var noise = ValueNoise(spec.seed + 3);
  for (var k = 0; k < washes; k++) {
    var seed = spec.seed * 17 + k * 613;
    var c = Offset(rect.left + hash(seed, 1, 0) * rect.width,
        rect.top + hash(seed, 2, 0) * rect.height);
    var r = short * (0.12 + hash(seed, 3, 0) * 0.2) * (unit / (short * 0.05));
    // Mostly one colour with at most a quarter of the other: half and half
    // is mud.
    var pick = hash(seed, 4, 0);
    var colour = pick < 0.55
        ? Color.lerp(spec.foreground, spec.accent, pick * 0.25)!
        : Color.lerp(spec.accent, spec.foreground, (1 - pick) * 0.25)!;
    for (var layer = 0; layer < 4; layer++) {
      const around = 56;
      var pts = [
        for (var i = 0; i < around; i++)
          (() {
            var a = i / around * math.pi * 2;
            var n = noise.fbm(math.cos(a) * 1.8 + k * 7 + layer * 0.9,
                math.sin(a) * 1.8 + layer * 1.7,
                octaves: 5);
            var fine = (hash(seed + layer, i, 9) - 0.5) * 0.06;
            var reach = r * (0.3 + (n + fine) * 1.4 * (0.5 + spec.variation));
            return c +
                Offset(layer * r * 0.09, -layer * r * 0.06) +
                Offset(math.cos(a), math.sin(a)) * reach;
          })(),
      ];
      var path = _smoothClosed(pts);
      var a = spec.intensity * 0.14;
      var tint = colour;
      canvas.drawPath(path, Paint()..color = faded(tint, a));
      canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(1.0, r * 0.018)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.01)
            ..color = faded(tint, a * 2.2));
      // Pigment grain, on the first layer only.
      if (layer == 0) {
        canvas.save();
        canvas.clipPath(path);
        var box = path.getBounds();
        var specks =
            (box.width * box.height / (r * r) * 260).round().clamp(50, 9000);
        var dots = Float32List(specks * 2);
        for (var i = 0; i < specks; i++) {
          dots[i * 2] = box.left + hash(seed, i, 21) * box.width;
          dots[i * 2 + 1] = box.top + hash(seed, i, 22) * box.height;
        }
        canvas.drawRawPoints(
            ui.PointMode.points,
            dots,
            Paint()
              ..strokeWidth = math.max(1.0, r * 0.008)
              ..strokeCap = StrokeCap.round
              ..color = faded(tint, a * 1.2));
        canvas.restore();
      }
    }
  }
}
