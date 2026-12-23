part of 'generators.dart';

// organic.dart is the Organic family: contour lines and the relief map
// between them, flames, soft fire and embers.

/// _contours draws iso-lines through a noise field by marching squares: one
/// sample per cell corner, and segments that stay crisp at any export size.
void _contours(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  var noise = ValueNoise(spec.seed);
  var cell = math.max(4.0, _unit(rect, spec) * 0.6);
  var cols = (rect.width / cell).ceil();
  var rows = (rect.height / cell).ceil();
  if (cols <= 0 || rows <= 0) return;

  var levels = 3 + (spec.density * 14).round();
  var freq = 0.06 * (1 + spec.variation * 2);

  // Sampled once; every level walks the same grid.
  var field = List.generate(
    rows + 1,
    (iy) => List.generate(
        cols + 1,
        (ix) =>
            noise.fbm(ix * cell * freq / 10 + t * 0.3, iy * cell * freq / 10)),
    growable: false,
  );

  // Terrain fills the bands between the lines. See _terrain.
  if (spec.choiceOf(ContourKind.values, "contourKind") == ContourKind.terrain) {
    _terrain(canvas, rect, spec, field, cols, rows, cell, levels);
  }
  var weight = spec.p("weight");
  var every = spec.p("major").round();

  for (var l = 1; l < levels; l++) {
    var level = l / levels;
    var path = Path();
    for (var iy = 0; iy < rows; iy++) {
      for (var ix = 0; ix < cols; ix++) {
        _marchCell(path, field, ix, iy, level, cell, rect.left, rect.top);
      }
    }
    var mid = (l - levels / 2).abs() / (levels / 2);
    canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.6, cell * 0.05) *
              weight *
              (every > 0 && l % every == 0 ? 2 : 1)
          ..color = faded(
              every > 0
                  ? (l % every == 0 ? spec.accent : spec.foreground)
                  : (l.isEven ? spec.foreground : spec.accent),
              spec.intensity * (1 - mid * 0.6)));
  }
}

/// _marchCell adds the segment (or two) crossing one cell at [level]: the
/// sixteen cases folded by symmetry, interpolated along each edge. Called
/// for every cell at every level, millions of times a frame at the smallest
/// Size, so it makes nothing for a cell no line crosses.
void _marchCell(Path path, List<List<double>> f, int ix, int iy, double level,
    double cell, double left, double top) {
  var tl = f[iy][ix], tr = f[iy][ix + 1];
  var br = f[iy + 1][ix + 1], bl = f[iy + 1][ix];

  var code = (tl > level ? 8 : 0) |
      (tr > level ? 4 : 0) |
      (br > level ? 2 : 0) |
      (bl > level ? 1 : 0);
  if (code == 0 || code == 15) return;
  _crossCell(path, code, left + ix * cell, top + iy * cell, cell, level, tl, tr,
      br, bl);
}

/// _crossCell draws the segments of a cell [code] says a line crosses, the
/// cell's top left at [x0], [y0] and its corners' values [tl] to [bl].
void _crossCell(Path path, int code, double x0, double y0, double cell,
    double level, double tl, double tr, double br, double bl) {
  Offset top() => Offset(x0 + cell * _mix(tl, tr, level), y0);
  Offset right() => Offset(x0 + cell, y0 + cell * _mix(tr, br, level));
  Offset bottom() => Offset(x0 + cell * _mix(bl, br, level), y0 + cell);
  Offset left() => Offset(x0, y0 + cell * _mix(tl, bl, level));

  void seg(Offset a, Offset b) {
    path.moveTo(a.dx, a.dy);
    path.lineTo(b.dx, b.dy);
  }

  switch (code) {
    case 1:
    case 14:
      seg(left(), bottom());
    case 2:
    case 13:
      seg(bottom(), right());
    case 3:
    case 12:
      seg(left(), right());
    case 4:
    case 11:
      seg(top(), right());
    case 6:
    case 9:
      seg(top(), bottom());
    case 7:
    case 8:
      seg(left(), top());
    // The two ambiguous saddles: both segments drawn, so no contour is open.
    case 5:
      seg(left(), top());
      seg(bottom(), right());
    case 10:
      seg(top(), right());
      seg(left(), bottom());
  }
}

double _mix(double a, double b, double level) =>
    (b - a).abs() < 1e-9 ? 0.5 : ((level - a) / (b - a)).clamp(0.0, 1.0);

/// _terrain fills the bands between contour lines like a relief map:
/// background at the lowest, through foreground, to accent at the peaks.
void _terrain(ui.Canvas canvas, Rect rect, ProceduralSpec spec,
    List<List<double>> field, int cols, int rows, double cell, int levels) {
  // The field's own grid, so each corner samples an existing value.
  var area = Rect.fromLTWH(rect.left, rect.top, cols * cell, rows * cell);
  _colourGrid(canvas, area, cols, rows, (u, v) {
    var f = field[(v * rows).round()][(u * cols).round()];
    // Stepped, so each band is one colour.
    var band = (f * levels).floor() / levels;
    var c = band < 0.5
        ? Color.lerp(spec.background, spec.foreground, band * 2)!
        : Color.lerp(spec.foreground, spec.accent, (band - 0.5) * 2)!;
    return argbOf(c, spec.intensity.clamp(0.0, 1.0) * 0.85);
  });
}

/// _flames is fire: tongues rising from the bottom edge, each bent by a slow
/// field so it licks rather than points.
void _flames(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  if (spec.p("embers") > 0) _embers(canvas, rect, spec, t);
  if (spec.choiceOf(FlameKind.values, "flameKind") == FlameKind.softFire) {
    return _softFire(canvas, rect, spec, t);
  }
  var noise = ValueNoise(spec.seed);
  var tall = spec.p("height");
  var tongues = (3 + spec.density * 26).round();

  for (var i = 0; i < tongues; i++) {
    var x = rect.left +
        (i + 0.5) / tongues * rect.width +
        hashRange(spec.seed + 3, i, 0, -1, 1) * rect.width / tongues * 0.4;
    var height = rect.height *
        (0.25 + hash(spec.seed + 5, i, 1) * 0.85 * (0.4 + spec.density)) *
        tall;
    var wide = rect.width / tongues * (0.45 + hash(spec.seed + 7, i, 2) * 0.7);

    // Both edges bent by one field, so they lean together rather than cross.
    var left = ui.Path();
    var right = <Offset>[];
    const steps = 14;
    for (var s = 0; s <= steps; s++) {
      var up = s / steps;
      // Narrowing to nothing at the tip, fattest below the middle.
      var w = wide * math.sin((1 - up) * math.pi * 0.85) * (1 - up * 0.15);
      var sway = noise.fbm(i * 1.7 + up * 2.2, t * 0.6 + up * 1.1, octaves: 2);
      var lean = (sway - 0.5) * wide * 2.4 * (0.3 + spec.variation) * up;
      var y = rect.bottom - height * up;
      var cx = x + lean;
      var p = Offset(cx - w / 2, y);
      s == 0 ? left.moveTo(p.dx, p.dy) : left.lineTo(p.dx, p.dy);
      right.add(Offset(cx + w / 2, y));
    }
    for (var p in right.reversed) {
      left.lineTo(p.dx, p.dy);
    }
    left.close();

    // The body, and an accent heart inside it.
    canvas.drawPath(
        left,
        Paint()
          ..color =
              faded(spec.foreground, (spec.intensity * 0.85).clamp(0.0, 1.0)));
    canvas.save();
    canvas.translate(x, rect.bottom);
    canvas.scale(0.5, 0.55);
    canvas.translate(-x, -rect.bottom);
    canvas.drawPath(left,
        Paint()..color = faded(spec.accent, spec.intensity.clamp(0.0, 1.0)));
    canvas.restore();
  }
}

/// _softFire is fire as light rather than shapes: tongues graded from an
/// accent core through foreground to nothing at the tips, added together
/// and blurred.
void _softFire(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  var noise = ValueNoise(spec.seed);
  var tongues = (6 + spec.density * 30).round();
  var tall = spec.p("height");
  canvas.saveLayer(
      rect,
      Paint()
        ..imageFilter = ui.ImageFilter.blur(
            sigmaX: rect.width * 0.004, sigmaY: rect.width * 0.004));
  for (var i = 0; i < tongues; i++) {
    var x = rect.left +
        (i + 0.5) / tongues * rect.width +
        hashRange(spec.seed + 3, i, 0, -1, 1) * rect.width / tongues;
    var flicker =
        0.8 + 0.2 * math.sin(t * (3 + hash(spec.seed + 4, i, 0) * 4) + i * 1.3);
    var height = rect.height *
        (0.3 + hash(spec.seed + 5, i, 1) * 0.7) *
        (0.4 + spec.density * 0.6) *
        tall *
        (spec.animated ? flicker : 1);
    var wide = rect.width / tongues * (1.2 + hash(spec.seed + 7, i, 2) * 1.4);
    var left = <Offset>[], right = <Offset>[];
    const steps = 18;
    for (var s = 0; s <= steps; s++) {
      var up = s / steps;
      var w =
          wide * math.pow(1 - up, 0.8) * (0.6 + 0.4 * math.sin((1 - up) * 2.6));
      var sway = noise.fbm(i * 1.7 + up * 2.2, t * 0.9 - up * 1.4, octaves: 3);
      var lean = (sway - 0.5) * wide * 2.6 * (0.3 + spec.variation) * up;
      var y = rect.bottom - height * up;
      left.add(Offset(x + lean - w / 2, y));
      right.add(Offset(x + lean + w / 2, y));
    }
    var path = Path()..addPolygon([...left, ...right.reversed], true);
    canvas.drawPath(
        path,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.linear(
              Offset(x, rect.bottom), Offset(x, rect.bottom - height), [
            faded(spec.accent, spec.intensity * 0.9),
            faded(spec.foreground, spec.intensity * 0.7),
            faded(spec.foreground, 0),
          ], [
            0,
            0.35,
            1
          ]));
  }
  canvas.restore();
}

/// _embers is sparks rising and drifting, fading out before the top.
void _embers(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  var many = (spec.p("embers") * 80).round();
  var unit = _unit(rect, spec);
  for (var i = 0; i < many; i++) {
    var speed = 0.08 + hash(spec.seed + 13, i, 0) * 0.15;
    var life = hash(spec.seed + 14, i, 1) + t * speed;
    life -= life.floorToDouble();
    var x = rect.left +
        hash(spec.seed + 15, i, 2) * rect.width +
        math.sin(life * 9 + i) * unit * 0.8;
    var y = rect.bottom - life * rect.height * 0.9;
    var a = spec.intensity *
        math.sin(life * math.pi) *
        (0.5 + hash(spec.seed + 16, i, 3) * 0.5);
    var r = math.max(0.8, unit * 0.06 * (0.6 + hash(spec.seed + 17, i, 4)));
    canvas.drawCircle(
        Offset(x, y),
        r * 3,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(Offset(x, y), r * 3, [
            faded(spec.accent, a * 0.8),
            faded(spec.accent, 0),
          ]));
    canvas.drawCircle(Offset(x, y), r, Paint()..color = faded(spec.accent, a));
  }
}
