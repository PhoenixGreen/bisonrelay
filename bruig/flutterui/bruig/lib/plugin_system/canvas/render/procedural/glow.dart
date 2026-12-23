part of 'generators.dart';

// glow.dart is the Gradient & light family: blended colour, waves of light,
// out-of-focus discs, and stars (Rings are in rings.dart). The light thrown
// over a finished background is lighting.dart's.

/// _colourGrid draws a [cols] by [rows] lattice over [rect], each corner's
/// colour from [at] (0xAARRGGBB), blended across each cell. A few hundred
/// corners stand in for a million pixels; the GPU blends between them.
void _colourGrid(ui.Canvas canvas, Rect rect, int cols, int rows,
        int Function(double u, double v) at) =>
    _drawGrid(canvas, rect, cols, rows, _gridColours(cols, rows, at));

/// _gridColours is each corner's colour from [at], row by row.
Int32List _gridColours(
    int cols, int rows, int Function(double u, double v) at) {
  var colours = Int32List((cols + 1) * (rows + 1));
  for (var iy = 0; iy <= rows; iy++) {
    for (var ix = 0; ix <= cols; ix++) {
      colours[iy * (cols + 1) + ix] = at(ix / cols, iy / rows);
    }
  }
  return colours;
}

/// _drawGrid draws [colours] (see _gridColours) over [rect], one triangle
/// strip per row rather than one huge Vertices for the sheet.
void _drawGrid(
    ui.Canvas canvas, Rect rect, int cols, int rows, Int32List colours) {
  var paint = Paint()..color = const Color(0xFFFFFFFF);
  var positions = Float32List((cols + 1) * 4);
  var strip = Int32List((cols + 1) * 2);
  var stepX = rect.width / cols, stepY = rect.height / rows;
  for (var iy = 0; iy < rows; iy++) {
    var top = rect.top + iy * stepY;
    for (var ix = 0; ix <= cols; ix++) {
      var x = rect.left + ix * stepX;
      positions[ix * 4] = x;
      positions[ix * 4 + 1] = top;
      positions[ix * 4 + 2] = x;
      positions[ix * 4 + 3] = top + stepY;
      strip[ix * 2] = colours[iy * (cols + 1) + ix];
      strip[ix * 2 + 1] = colours[(iy + 1) * (cols + 1) + ix];
    }
    var vertices = ui.Vertices.raw(
        ui.VertexMode.triangleStrip, Float32List.fromList(positions),
        colors: Int32List.fromList(strip));
    canvas.drawVertices(vertices, ui.BlendMode.modulate, paint);
    vertices.dispose();
  }
}

// --------------------------------------------------------------------------
// Gradient mesh
// --------------------------------------------------------------------------

/// _gradientMesh is colour blended across the frame: blooms, a mesh
/// gradient, or an aurora.
void _gradientMesh(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  return switch (spec.choiceOf(MeshKind.values, "meshKind")) {
    MeshKind.blooms => _blooms(canvas, rect, spec, t),
    MeshKind.mesh => _mesh(canvas, rect, spec, t),
    MeshKind.aurora => _aurora(canvas, rect, spec, t),
  };
}

/// _blooms is a handful of soft radial blooms, blended additively so
/// overlaps brighten and read as light, not stacked circles.
void _blooms(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  var rnd = SeededRandom(spec.seed);
  var count = 3 + (spec.density * 9).round();
  var maxR = math.max(rect.width, rect.height) * (0.3 + spec.scale * 4);

  canvas.saveLayer(rect, Paint());
  for (var i = 0; i < count; i++) {
    var px = rnd.next(), py = rnd.next(), pick = rnd.next();
    var drift = rnd.range(0.2, 1.0);
    var c = Offset(
      rect.left +
          rect.width * px +
          math.sin(t * drift + i) * rect.width * 0.05 * spec.variation,
      rect.top +
          rect.height * py +
          math.cos(t * drift * 0.8 + i) * rect.height * 0.05 * spec.variation,
    );
    var r = maxR * rnd.range(0.4, 1.0);
    var color = pick < 0.5 ? spec.foreground : spec.accent;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(c, r, [
          faded(color, spec.intensity * 0.7),
          faded(color, 0),
        ], [
          0.0,
          1.0
        ]),
    );
  }
  canvas.restore();
}

/// _mesh is a mesh gradient: points of colour scattered over the frame,
/// each place a blend of the nearest, the whole gently bent. Its colours
/// are the base, main, accent and blends of them.
void _mesh(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  var count = spec.p("points").round().clamp(2, 9);
  // A steeper fall-off makes patches of one colour; soft is shallow and
  // blends the whole way across.
  var soft = 0.8 + (1 - spec.p("softness")) * 2.5;
  var warp = spec.p("warp");
  var noise = ValueNoise(spec.seed + 5);
  var palette = [
    spec.foreground,
    spec.accent,
    spec.background,
    Color.lerp(spec.foreground, spec.accent, 0.5)!,
    Color.lerp(spec.background, spec.foreground, 0.5)!,
    Color.lerp(spec.background, spec.accent, 0.4)!,
  ];
  var aspect = rect.width / rect.height;
  var points = <(double, double, Color)>[];
  for (var i = 0; i < count; i++) {
    var x = hash(spec.seed, i, 1), y = hash(spec.seed, i, 2);
    var speed = 0.15 + hash(spec.seed, i, 3) * 0.2;
    x += math.sin(t * speed + i * 1.7) * 0.12 * spec.variation;
    y += math.cos(t * speed * 0.8 + i * 2.3) * 0.12 * spec.variation;
    points.add((x * aspect, y, palette[i % palette.length]));
  }
  var cols = (24 + rect.width / 24).round().clamp(16, 96);
  var rows = (cols / aspect).round().clamp(9, 96);
  var a = spec.intensity.clamp(0.0, 1.0);
  _colourGrid(canvas, rect, cols, rows, (u, v) {
    // Bent by a slow field before finding the nearest points: circles of
    // colour become folds.
    var bx = u * aspect, by = v;
    if (warp > 0) {
      bx += (noise.fbm(u * 2 + t * 0.05, v * 2, octaves: 2) - 0.5) * warp * 0.8;
      by += (noise.fbm(u * 2 + 9, v * 2 + t * 0.05, octaves: 2) - 0.5) *
          warp *
          0.8;
    }
    double r = 0, g = 0, b = 0, sum = 0;
    for (var (px, py, c) in points) {
      var d2 = (bx - px) * (bx - px) + (by - py) * (by - py);
      var w = 1 / math.pow(d2 + 0.002, soft);
      r += c.r * w;
      g += c.g * w;
      b += c.b * w;
      sum += w;
    }
    return argbOf(
        Color.from(alpha: 1, red: r / sum, green: g / sum, blue: b / sum), a);
  });
}

/// _aurora is curtains of light: bright along a wavering lower edge,
/// fading upward, folding as they go.
void _aurora(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  var noise = ValueNoise(spec.seed + 11);
  var curtains = 2 + (spec.density * 4).round();
  var steps = (rect.width / 6).round().clamp(24, 320);
  canvas.saveLayer(rect, Paint());
  for (var k = 0; k < curtains; k++) {
    var base = rect.top + rect.height * (0.45 + hash(spec.seed, k, 1) * 0.35);
    var tall = rect.height * (0.25 + hash(spec.seed, k, 2) * 0.45);
    var colour = k.isEven ? spec.foreground : spec.accent;
    var tip =
        Color.lerp(colour, k.isEven ? spec.accent : spec.foreground, 0.6)!;
    var wave = rect.height * 0.12 * (0.4 + spec.variation);
    var positions = <double>[];
    var colours = <int>[];
    // A short fade below the bright edge too: the glow does not stop at a
    // line.
    var below = <double>[];
    var belowColours = <int>[];
    for (var i = 0; i <= steps; i++) {
      var u = i / steps;
      var x = rect.left + rect.width * u;
      var n =
          noise.fbm(u * 3 + k * 7 + t * 0.06, k * 3.1 + t * 0.04, octaves: 3);
      var y = base + (n - 0.5) * wave * 2;
      // Brighter in folds, as a curtain is where it turns towards the eye.
      var fold = noise.fbm(u * 9 + k * 13 - t * 0.12, k + 0.5, octaves: 2);
      var a = spec.intensity * (0.25 + fold * 0.75);
      positions
        ..add(x)
        ..add(y)
        ..add(x)
        ..add(y - tall * (0.6 + fold * 0.6));
      colours
        ..add(argbOf(colour, a * 0.85))
        ..add(argbOf(tip, 0));
      below
        ..add(x)
        ..add(y)
        ..add(x)
        ..add(y + tall * 0.08);
      belowColours
        ..add(argbOf(colour, a * 0.85))
        ..add(argbOf(colour, 0));
    }
    for (var (pos, col) in [(below, belowColours)]) {
      var v = ui.Vertices.raw(
          ui.VertexMode.triangleStrip, Float32List.fromList(pos),
          colors: Int32List.fromList(col));
      canvas.drawVertices(
          v,
          ui.BlendMode.modulate,
          Paint()
            ..color = const Color(0xFFFFFFFF)
            ..blendMode = BlendMode.plus);
      v.dispose();
    }
    var vertices = ui.Vertices.raw(
        ui.VertexMode.triangleStrip, Float32List.fromList(positions),
        colors: Int32List.fromList(colours));
    canvas.drawVertices(
        vertices,
        ui.BlendMode.modulate,
        Paint()
          ..color = const Color(0xFFFFFFFF)
          ..blendMode = BlendMode.plus);
    vertices.dispose();
  }
  canvas.restore();
}

// --------------------------------------------------------------------------
// Flow waves
// --------------------------------------------------------------------------

/// _flowWaves is waves of light across the frame: bunched strands, wide
/// silk ribbons, or many fine lines.
void _flowWaves(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  return switch (spec.choiceOf(WaveKind.values, "waveKind")) {
    WaveKind.strands => _strands(canvas, rect, spec, t),
    WaveKind.silk => _silk(canvas, rect, spec, t),
    WaveKind.lines => _waveLines(canvas, rect, spec, t),
  };
}

/// _strands traces ribbons through a flow field, glowing where they bunch.
/// Drawn in bands of neighbouring start points, so a band reads as a ribbon
/// rather than unrelated strands.
void _strands(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  var noise = ValueNoise(spec.seed);
  var bands = 3 + (spec.density * 9).round();
  var perBand = 6 + (spec.density * 22).round();
  var stepLen = math.max(3.0, _unit(rect, spec) * 0.5);
  var steps = (rect.width / stepLen * 1.4).round().clamp(20, 900);
  var turns = 0.6 + spec.variation * 2.2;
  var freq = 0.0012 * (1 + spec.scale * 6);

  canvas.saveLayer(rect, Paint());
  var rnd = SeededRandom(spec.seed);
  for (var b = 0; b < bands; b++) {
    var bandY = rnd.next();
    var spread = rnd.range(0.02, 0.14);
    var color = rnd.next() < 0.35 ? spec.accent : spec.foreground;
    var width = math.max(0.7, _unit(rect, spec) * rnd.range(0.03, 0.12));

    // Built once, drawn twice: one blurred layer for every strand's glow
    // (one blur per band, not per strand), then the filaments on top.
    var strands = <Path>[];
    for (var s = 0; s < perBand; s++) {
      var frac = perBand == 1 ? 0.5 : s / (perBand - 1);
      var y = rect.top +
          rect.height * (bandY + (frac - 0.5) * spread).clamp(-0.2, 1.2);
      var p = Offset(rect.left - stepLen * 4, y);

      var path = Path()..moveTo(p.dx, p.dy);
      for (var i = 0; i < steps; i++) {
        var a = angleNoise(noise, p.dx * freq + t * 0.15, p.dy * freq, turns);
        // Biased right so strands cross the frame rather than curling up in
        // a corner.
        var dir = Offset(math.cos(a) * 0.45 + 0.9, math.sin(a) * 0.85);
        p = p + dir * stepLen;
        path.lineTo(p.dx, p.dy);
        if (p.dx > rect.right + stepLen * 4) break;
      }

      strands.add(path);
    }

    canvas.saveLayer(
        rect,
        Paint()
          ..blendMode = BlendMode.plus
          ..imageFilter = ui.ImageFilter.blur(
              sigmaX: width * 3, sigmaY: width * 3, tileMode: TileMode.decal));
    var glow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width * 5
      ..strokeCap = StrokeCap.round
      ..color = faded(color, spec.intensity * 0.10);
    for (var path in strands) {
      canvas.drawPath(path, glow);
    }
    canvas.restore();

    var filament = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..blendMode = BlendMode.plus
      ..color = faded(color, spec.intensity * 0.5);
    for (var path in strands) {
      canvas.drawPath(path, filament);
    }
  }
  canvas.restore();
}

/// _WaveShape is the wave settings every point reads, looked up once a
/// draw: each lookup searches the style's settings by name.
typedef _WaveShape = ({double amp, double twist, double spread});

_WaveShape _waveShape(ProceduralSpec spec) => (
      amp: spec.p("amplitude"),
      twist: spec.p("twist"),
      spread: spec.p("spread"),
    );

/// _waveY is wave [k] of [count]'s height at [u] across, as a fraction of
/// the frame: slow sines, shifted per wave so neighbours run together and
/// drift apart.
double _waveY(ProceduralSpec spec, _WaveShape shape, int k, int count, double u,
    double t, ValueNoise noise) {
  var (:amp, :twist, :spread) = shape;
  var f = k / math.max(1, count - 1);
  var phase = f * twist * math.pi * 2;
  var y = 0.5 +
      (f - 0.5) * spread +
      amp * 0.18 * math.sin(u * math.pi * 2 * 0.9 + phase + t * 0.25) +
      amp * 0.10 * math.sin(u * math.pi * 2 * 1.7 - phase * 0.6 - t * 0.18) +
      amp *
          0.12 *
          (noise.fbm(u * 2.5 + t * 0.05, f * 1.5, octaves: 2) - 0.5) *
          (0.5 + spec.variation);
  return y;
}

/// _silk is wide translucent ribbons over one another, brighter along their
/// edges, as light catches folds of cloth.
void _silk(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  var noise = ValueNoise(spec.seed);
  var count = spec.p("waves").round().clamp(1, 40);
  var thick = spec.p("thickness");
  var steps = (rect.width / 8).round().clamp(32, 260);
  var shape = _waveShape(spec);
  canvas.saveLayer(rect, Paint());
  for (var k = 0; k < count; k++) {
    var f = k / math.max(1, count - 1);
    var colour = Color.lerp(spec.foreground, spec.accent, f)!;
    var width = rect.height *
        (0.04 + thick * 0.22) *
        (0.6 + hash(spec.seed, k, 3) * 0.8);
    var top = <Offset>[], bottom = <Offset>[];
    for (var i = 0; i <= steps; i++) {
      var u = i / steps;
      var x = rect.left + rect.width * u;
      var y =
          rect.top + rect.height * _waveY(spec, shape, k, count, u, t, noise);
      // Narrower and wider along its length, as a ribbon turns.
      var w =
          width * (0.35 + 0.65 * (0.5 + 0.5 * math.sin(u * 5 + k + t * 0.3)));
      top.add(Offset(x, y - w / 2));
      bottom.add(Offset(x, y + w / 2));
    }
    var body = Path()..addPolygon([...top, ...bottom.reversed], true);
    var box = body.getBounds();
    canvas.drawPath(
        body,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.linear(box.topCenter, box.bottomCenter, [
            faded(colour, spec.intensity * 0.35),
            faded(colour, spec.intensity * 0.06),
            faded(colour, spec.intensity * 0.30),
          ], [
            0,
            0.5,
            1
          ]));
    var edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.8, rect.height * 0.003)
      ..blendMode = BlendMode.plus
      ..color = faded(colour, spec.intensity * 0.6);
    canvas.drawPath(Path()..addPolygon(top, false), edge);
    canvas.drawPath(Path()..addPolygon(bottom, false),
        edge..color = faded(colour, spec.intensity * 0.3));
  }
  canvas.restore();
}

/// _waveLines is many fine lines flowing together, each a little out of
/// step with the last.
void _waveLines(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  var noise = ValueNoise(spec.seed);
  var count = spec.p("waves").round().clamp(1, 40) * 3;
  var steps = (rect.width / 6).round().clamp(32, 320);
  var weight =
      math.max(0.6, rect.height * 0.002 * (0.5 + spec.p("thickness") * 3));
  var shape = _waveShape(spec);
  for (var k = 0; k < count; k++) {
    var f = k / math.max(1, count - 1);
    var colour = Color.lerp(spec.foreground, spec.accent, f)!;
    var pts = <Offset>[
      for (var i = 0; i <= steps; i++)
        Offset(
            rect.left + rect.width * i / steps,
            rect.top +
                rect.height *
                    _waveY(spec, shape, k, count, i / steps, t, noise)),
    ];
    // Brightest in the middle of the set, fading at its two edges.
    var edge = math.sin(f * math.pi);
    canvas.drawPath(
        Path()..addPolygon(pts, false),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = weight
          ..color = faded(colour, spec.intensity * (0.25 + 0.75 * edge)));
  }
}

// --------------------------------------------------------------------------
// Bokeh
// --------------------------------------------------------------------------

/// _aperture is an out-of-focus disc's outline: round, or a lens's blades.
Path _aperture(Offset c, double r, int sides, double turn) {
  if (sides < 3) return Path()..addOval(Rect.fromCircle(center: c, radius: r));
  return Path()
    ..addPolygon([
      for (var k = 0; k < sides; k++)
        c +
            Offset(math.cos(turn + k * 2 * math.pi / sides),
                    math.sin(turn + k * 2 * math.pi / sides)) *
                r,
    ], true);
}

/// _bokeh is out-of-focus discs of light, brighter at the rim than the
/// centre, as through a real lens.
void _bokeh(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  var rnd = SeededRandom(spec.seed);
  var count = 8 + (spec.density * 90).round();
  var base = _unit(rect, spec) * 3;
  var sides = switch (spec.choiceOf(Aperture.values, "aperture")) {
    Aperture.round => 0,
    Aperture.sixBlades => 6,
    Aperture.eightBlades => 8,
  };
  var rim = spec.p("rim");
  var depth = spec.on("depth");

  canvas.saveLayer(rect, Paint());
  for (var i = 0; i < count; i++) {
    var px = rnd.next(), py = rnd.next();
    var sizeF = rnd.range(0.25, 1.0 + spec.variation * 1.6);
    var pick = rnd.next();
    var drift = rnd.range(-1, 1);

    var r = base * sizeF;
    var c = Offset(
      rect.left +
          rect.width * px +
          math.sin(t * 0.4 + i) * r * 0.3 * spec.variation,
      rect.top + rect.height * py + drift * t * 6,
    );
    var color = pick < 0.3 ? spec.accent : spec.foreground;
    var alpha = spec.intensity * (0.10 + 0.35 * (1 - sizeF).abs());

    // Big discs further out of focus and dimmer, small ones sharper and
    // brighter, putting space between them.
    var far = depth && sizeF > 0.9;
    if (depth && !far) alpha *= 1.5;
    if (far) alpha *= 0.6;

    var paint = Paint()
      ..blendMode = BlendMode.plus
      ..shader = ui.Gradient.radial(c, r, [
        faded(color, alpha * (0.75 - rim * 0.4)),
        faded(color, alpha * 0.75),
        faded(color, 0),
      ], [
        0.0,
        0.82,
        1.0
      ]);
    if (far) paint.maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.25);
    if (sides == 0) {
      canvas.drawCircle(c, r, paint);
    } else {
      canvas.drawPath(_aperture(c, r, sides, 0.3), paint);
    }
  }
  canvas.restore();
}

// --------------------------------------------------------------------------
// Starfield
// --------------------------------------------------------------------------

/// _starfield is points of light, densest and brightest in the middle so
/// the frame has a focus, with nebula behind, warp streaks, and the odd
/// shooting star.
void _starfield(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  var nebula = spec.p("nebula");
  if (nebula > 0) _nebula(canvas, rect, spec, t, nebula);
  if (spec.on("warp")) return _warp(canvas, rect, spec, t);

  var rnd = SeededRandom(spec.seed);
  var count = 40 + (spec.density * 700).round();
  var unit = _unit(rect, spec);

  for (var i = 0; i < count; i++) {
    var px = rnd.next(), py = rnd.next();
    var mag = rnd.next();
    var twinkle = rnd.range(0.5, 3.0);
    var p = Offset(rect.left + rect.width * px, rect.top + rect.height * py);

    var d =
        (p - rect.center).distance / (math.max(rect.width, rect.height) * 0.7);
    var falloff = (1 - d * spec.variation).clamp(0.05, 1.0);
    var flicker =
        spec.animated ? 0.6 + 0.4 * math.sin(t * twinkle + i.toDouble()) : 1.0;
    var alpha = spec.intensity * falloff * flicker * (0.2 + mag * 0.8);
    var r = unit * 0.08 * (0.4 + mag * 1.6);

    canvas.drawCircle(
        p,
        r,
        Paint()
          ..color = faded(mag > 0.93 ? spec.accent : spec.foreground, alpha));
    // The brightest few get a cross of light, so the field reads as stars,
    // not noise.
    if (mag > 1 - spec.p("spikes")) {
      var arm = r * 6;
      var paint = Paint()
        ..strokeWidth = r * 0.5
        ..color = faded(spec.accent, alpha * 0.5);
      canvas.drawLine(p.translate(-arm, 0), p.translate(arm, 0), paint);
      canvas.drawLine(p.translate(0, -arm), p.translate(0, arm), paint);
    }
  }

  // Shooting stars: each crosses the frame in a moment, at its own time in
  // a cycle of a few seconds.
  var shooting = spec.p("shooting");
  if (shooting > 0 && spec.animated) {
    var many = (shooting * 6).ceil();
    for (var k = 0; k < many; k++) {
      var cycle = 3 + hash(spec.seed + 7, k, 0) * 5;
      var at = (t + hash(spec.seed + 7, k, 1) * cycle) / cycle;
      var round = at.floor();
      var f = (at - round) * cycle / 0.9;
      if (f > 1) continue;
      var from = Offset(rect.left + rect.width * hash(spec.seed + 8, k, round),
          rect.top + rect.height * hash(spec.seed + 9, k, round) * 0.6);
      var a = math.pi * (0.15 + hash(spec.seed + 10, k, round) * 0.25);
      var dir = Offset(math.cos(a), math.sin(a));
      var len = math.max(rect.width, rect.height) * 0.25;
      var head = from + dir * len * f * 1.6;
      var tail = head - dir * len * 0.5 * math.sin(f * math.pi);
      canvas.drawLine(
          tail,
          head,
          Paint()
            ..strokeWidth = math.max(1.0, unit * 0.06)
            ..strokeCap = StrokeCap.round
            ..shader = ui.Gradient.linear(tail, head, [
              faded(spec.accent, 0),
              faded(spec.accent, spec.intensity),
            ]));
    }
  }
}

/// _nebula is coloured gas behind the stars: a slow field in the main
/// colour, shot with the accent where thickest.
void _nebula(
    ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t, double amount) {
  var noise = ValueNoise(spec.seed + 31);
  var aspect = rect.width / rect.height;
  var cols = (rect.width / 10).round().clamp(24, 160);
  var rows = (cols / aspect).round().clamp(12, 120);
  canvas.saveLayer(rect, Paint()..blendMode = BlendMode.plus);
  _colourGrid(canvas, rect, cols, rows, (u, v) {
    var x = u * aspect * 2.2, y = v * 2.2;
    var f = noise.fbm(x + t * 0.02, y, octaves: 5);
    var g = noise.fbm(x * 1.7 + 5, y * 1.7 - t * 0.015, octaves: 4);
    var thick = ((f - 0.42) * 2.6).clamp(0.0, 1.0);
    var c = Color.lerp(
        spec.foreground, spec.accent, ((g - 0.35) * 2.2).clamp(0.0, 1.0))!;
    return argbOf(c, thick * thick * amount * spec.intensity);
  });
  canvas.restore();
}

/// _warp is stars streaming from the middle as if flying through them, each
/// streak lengthening toward the edge.
void _warp(ui.Canvas canvas, Rect rect, ProceduralSpec spec, double t) {
  var count = 60 + (spec.density * 500).round();
  var reach =
      math.sqrt(rect.width * rect.width + rect.height * rect.height) / 2;
  var unit = _unit(rect, spec);
  var speed = spec.animated ? 0.35 : 0.0;
  for (var i = 0; i < count; i++) {
    var a = hash(spec.seed, i, 1) * math.pi * 2;
    var dir = Offset(math.cos(a), math.sin(a));
    // How far out it is, wrapping: each star returns to the middle once it
    // leaves the frame.
    var z = hash(spec.seed, i, 2) + t * speed * (0.6 + hash(spec.seed, i, 3));
    z -= z.floorToDouble();
    var d = reach * z * z;
    var len = reach * 0.05 * (0.2 + z * 3) * (0.5 + spec.variation);
    var head = rect.center + dir * d;
    var tail = rect.center + dir * math.max(0, d - len);
    var colour = hash(spec.seed, i, 4) < 0.15 ? spec.accent : spec.foreground;
    canvas.drawLine(
        tail,
        head,
        Paint()
          ..strokeWidth = math.max(0.6, unit * 0.06 * (0.3 + z))
          ..strokeCap = StrokeCap.round
          ..shader = ui.Gradient.linear(tail, head, [
            faded(colour, 0),
            faded(colour, spec.intensity * (0.2 + z * 0.8)),
          ]));
  }
}
