part of 'generators.dart';

// surfaces.dart is the Surface style: paper, concrete, wood, marble, carbon
// fibre, fabric and leather. Built like the metal (see _metalColours): a
// height and a colour at every lattice point, lit across the heights; the
// light on the slopes is what makes a weave look woven. Every relief is
// asked for as the slope it should reach, not a depth, since fine detail
// given a depth comes out as corrugated iron.

/// _surfaceColours is the Surface style's colour at every lattice point:
/// each point's height and colour from its kind (see [_SurfaceGround]), lit
/// through [_shadeLattice].
Int32List _surfaceColours(Rect rect, ProceduralSpec spec, int cols, int rows) {
  var lattice = _latticeScale(rect, spec, cols, rows);
  var (:short, :stepX, :stepY, size: _, ceiling: _, carried: _, depthFor: _) =
      lattice;
  var ground = _SurfaceGround(spec, lattice);

  var bR = spec.background.r, bG = spec.background.g, bB = spec.background.b;
  var mR = spec.foreground.r, mG = spec.foreground.g, mB = spec.foreground.b;
  var aR = spec.accent.r, aG = spec.accent.g, aB = spec.accent.b;

  var count = (cols + 1) * (rows + 1);
  var height = Float64List(count);
  var red = Float64List(count), green = Float64List(count);
  var blue = Float64List(count);
  var gloss = Float64List(count);

  for (var iy = 0; iy <= rows; iy++) {
    for (var ix = 0; ix <= cols; ix++) {
      var i = iy * (cols + 1) + ix;
      ground.point(ix * stepX / short, iy * stepY / short);
      var out = ground.out;
      height[i] = out.h;
      gloss[i] = out.shine;
      // The point's colour as a mix of the three: how much of the main
      // colour over the base, and then how much of the accent over that.
      var main = out.main.clamp(0.0, 1.0);
      var accent = out.accent.clamp(0.0, 1.0);
      var r = bR + (mR - bR) * main, g = bG + (mG - bG) * main;
      var b = bB + (mB - bB) * main;
      red[i] = r + (aR - r) * accent;
      green[i] = g + (aG - g) * accent;
      blue[i] = b + (aB - b) * accent;
    }
  }

  return _shadeLattice(
      lattice, spec, cols, rows, height, red, green, blue, gloss);
}

/// _SurfacePoint is one lattice point of a surface: its height [h], how much
/// of the main colour over the base ([main]) and of the accent over that
/// ([accent]), and its gloss ([shine]). A kind fills in the one its ground
/// holds and the lattice reads it straight after: a record returned per
/// point costs about a tenth of the lattice's time.
final class _SurfacePoint {
  double h = 0, main = 0, accent = 0, shine = 0;
}

/// _SurfaceGround is what every Surface kind reads at a point: the design,
/// its noises and how its features are sized. Each kind is a method from a
/// place (in units of the shorter side), filling in [out].
class _SurfaceGround {
  _SurfaceGround(this.spec, _LatticeScale lattice)
      : size = lattice.size,
        carried = lattice.carried,
        depthFor = lattice.depthFor,
        relief = spec.p("relief"),
        polish = spec.p("polish"),
        n1 = ValueNoise(spec.seed),
        n2 = ValueNoise(spec.seed + 4099),
        n3 = ValueNoise(spec.seed + 7717),
        kind = spec.choiceOf(SurfaceKind.values, "surfaceKind");

  final ProceduralSpec spec;
  final double size, relief, polish;
  final double Function(double frequency) carried;
  final double Function(double slope, double frequency) depthFor;
  final ValueNoise n1, n2, n3;
  final SurfaceKind kind;
  final out = _SurfacePoint();

  void _put(double h, double main, double accent, double shine) => out
    ..h = h
    ..main = main
    ..accent = accent
    ..shine = shine;

  /// point fills in [out] with the surface at [u], [v].
  void point(double u, double v) => switch (kind) {
        SurfaceKind.paper => paper(u, v),
        SurfaceKind.concrete => concrete(u, v),
        SurfaceKind.wood => wood(u, v),
        SurfaceKind.marble => marble(u, v),
        SurfaceKind.carbonFibre => carbonFibre(u, v),
        SurfaceKind.fabric => fabric(u, v),
        SurfaceKind.leather => leather(u, v),
      };

  void concrete(double u, double v) {
    var h = 0.0;
    double main = 0, accent = 0;
    // Cloudy: big soft patches of a different shade, then the grit.
    var cloud = n1.fbm(u * 1.6 / size, v * 1.6 / size, octaves: 4);
    main = (cloud - 0.35) * (0.6 + spec.variation * 0.8);
    var gf = carried(70 / size);
    h += (n2.at(u * gf, v * gf) - 0.5) * depthFor(0.5 * relief, gf);
    // Pores: small round pits, some of them, where air was trapped.
    var pf = carried(28 / size);
    var (d, which) = worley(spec.seed + 31, u * pf, v * pf);
    if (which < 0.15 + spec.density * 0.4) {
      var r = 0.12 + which * 0.25;
      var pit = (1 - math.sqrt(d) / r).clamp(0.0, 1.0);
      h -= pit * pit * depthFor(1.2 * relief, pf);
      main += pit * 0.5;
    }
    // Aggregate: specks of stone in the mix.
    var sf = carried(55 / size);
    var (sd, sid) = worley(spec.seed + 77, u * sf, v * sf);
    if (sid < 0.25 && sd < 0.04) accent = 0.35;
    if (spec.on("panels")) {
      // Formwork: the seams between the boards the concrete was poured
      // against, and the holes the ties left.
      var pw = 1.6 * size, ph = 0.8 * size;
      var px = u / pw, py = v / ph;
      var fx = px - px.floorToDouble(), fy = py - py.floorToDouble();
      var seam = math.min(math.min(fx, 1 - fx) * pw, math.min(fy, 1 - fy) * ph);
      var groove = (1 - seam / (0.006 * size)).clamp(0.0, 1.0);
      h -= groove * depthFor(0.6 * relief, 40);
      main += groove * 0.4;
      for (var (tx, ty) in [
        (0.15, 0.25),
        (0.85, 0.25),
        (0.15, 0.75),
        (0.85, 0.75)
      ]) {
        var dx = (fx - tx) * pw, dy = (fy - ty) * ph;
        var r = math.sqrt(dx * dx + dy * dy) / (0.025 * size);
        if (r < 1) {
          h -= (1 - r * r) * depthFor(1.5 * relief, 30);
          main += (1 - r) * 0.8;
        }
      }
    }
    _put(h, main, accent, polish * 0.4);
  }

  void wood(double u, double v) {
    var h = 0.0;
    var x = u, y = v;
    var plank = 0;
    var seamShade = 0.0;
    if (spec.on("planks")) {
      // Boards laid along the grain, each its own piece of tree, ending at
      // its own place.
      var ph = 0.32 * size;
      plank = (y / ph).floor();
      var fy = y / ph - plank;
      var offset = hash(spec.seed + 3, plank, 0) * 4;
      var len = 2.2 * size;
      var along = (x + offset) / len;
      var end = along - along.floorToDouble();
      var butt = math.min(end, 1 - end) * len;
      var edge = math.min(fy, 1 - fy) * ph;
      var gap = math.min(edge, butt);
      seamShade = (1 - gap / (0.006 * size)).clamp(0.0, 1.0);
      x += offset * 7 + along.floorToDouble() * 3.7;
      y = fy * ph + plank * 11.3;
    }
    // Rings: lines of equal age through the trunk, bent by how the tree
    // grew, and seen cut lengthways -- long arcs along the board.
    var warp = n1.fbm(x * 0.5 / size, y * 2.2 / size, octaves: 3);
    var rings = (y * (14 + spec.variation * 30) / size) + warp * 6;
    // Knots: where a branch left the trunk, the rings bend round it.
    var kf = 1.4 / size;
    var (kd, kid) = worley(spec.seed + 51 + plank, x * kf, y * kf * 2);
    var knot = 0.0;
    if (kid < spec.density * 0.35) {
      knot = (1 - math.sqrt(kd) / 0.35).clamp(0.0, 1.0);
      rings += knot * knot * 2.5;
    }
    var ring = rings - rings.floorToDouble();
    // Latewood: the dark, dense part at the end of each year's growth.
    var late = smoothstep(0.7, 0.93, ring) * (1 - smoothstep(0.93, 1, ring));
    var gf = carried(110 / size);
    var streak = n2.at(x * 1.2 / size, y * gf);
    // The fine pores along the grain, most of what makes a board read as
    // wood close up.
    var pore = math.pow(n3.at(x * 0.9 / size, y * gf * 1.7), 3).toDouble();
    double main = late * 0.55 +
        (streak - 0.5) * 0.45 +
        pore * 0.35 +
        knot * 0.6 +
        (n3.fbm(x * 0.6 / size, y * 0.6 / size, octaves: 2) - 0.5) * 0.25;
    h += (streak - 0.5) * depthFor(0.45 * relief, gf);
    h -= late * depthFor(0.12 * relief, 30 / size);
    h -= seamShade * depthFor(1.5 * relief, 40);
    main += seamShade * 0.9;
    _put(h, main, knot * 0.25, polish);
  }

  void marble(double u, double v) {
    var h = 0.0;
    // Veins: the creases of a turbulent field, thin and sharp, running
    // diagonally through clouded stone.
    var turb = n1.fbm(u * 1.8 / size, v * 1.8 / size, octaves: 5);
    // Mostly the diagonal, bent by the turbulence rather than made of it:
    // bent too far, the veins follow the field's contours and the stone
    // reads as a map.
    var x = (u * 0.8 + v * 0.6) * (1.2 + spec.density * 2.5) / size +
        (turb - 0.5) * (1.2 + spec.variation * 2.4) +
        (n2.fbm(u * 6 / size, v * 6 / size, octaves: 3) - 0.5) * 0.35;
    // Sharper in places, with a soft haze round it, as a vein that has bled
    // into the stone: one width all along reads as a drawn line.
    var near = 1 - (math.sin(x * math.pi)).abs();
    var sharp = 5 + n3.at(u * 2.2 / size, v * 2.2 / size) * 28;
    var vein = math.pow(near, sharp).toDouble() * 0.85 +
        math.pow(near, 2.2).toDouble() * 0.12;
    // Fainter veins crossing the main ones, and a few of the accent (gold,
    // in a Calacatta) coming and going. Sines rather than the creases of a
    // field: value-noise creases line up with its lattice and come out as
    // little crosses.
    var y2 = (v * 0.9 - u * 0.45) * (2.2 + spec.density * 3) / size +
        (turb - 0.5) * 2.2;
    var fine = math.pow(1 - math.sin(y2 * math.pi).abs(), 30).toDouble() *
        (0.3 + n2.at(u * 1.5 / size, v * 1.5 / size) * 0.7);
    var main = vein + (turb - 0.5) * 0.35 + fine * 0.3;
    var y3 = (u * 0.35 + v * 0.95) * 1.4 / size + (turb - 0.5) * 3;
    var gold = math.pow(1 - math.sin(y3 * math.pi).abs(), 40).toDouble() *
        smoothstep(0.45, 0.7, n3.at(u * 1.2 / size + 4, v * 1.2 / size));
    h += (turb - 0.5) * depthFor(0.05 * relief, 3);
    _put(h, main, gold * 0.9, polish);
  }

  void carbonFibre(double u, double v) {
    var h = 0.0;
    // A two-by-two twill: each tow passes over two and under two, the next
    // one along a step later, which is what draws the diagonal.
    var c = 0.06 * size;
    var i = (u / c).floor(), j = (v / c).floor();
    var fx = u / c - i, fy = v / c - j;
    var across = ((i - j) % 4 + 4) % 4 < 2;
    // A tow is rounded across its width, and made of fibres along it.
    var w = across ? fy : fx;
    var l = across ? u : v;
    var profile = math.sin(w * math.pi);
    var fibre = n2.at(l * carried(220 / size), (across ? j : i) * 3.1 + w * 6);
    h += profile * depthFor(1.2 * relief, 1 / c) +
        (fibre - 0.5) * depthFor(0.3 * relief, 220 / size);
    // The tows running across catch the light and the ones running down do
    // not: a checker of light and dark that steps diagonally.
    var main = (across ? 0.55 : 0.12) + profile * 0.2 + (fibre - 0.5) * 0.15;
    _put(h, main, 0.0, polish);
  }

  void fabric(double u, double v) {
    var h = 0.0;
    // Threads: up and down in the main colour, across in the accent, each
    // passing over and under the other in turn -- or, as twill, over three
    // and under one, which is denim.
    var p = 0.022 * size;
    var i = (u / p).floor(), j = (v / p).floor();
    var fx = u / p - i, fy = v / p - j;
    var twill = spec.choiceOf(Weave.values, "weave") == Weave.twill;
    var warpUp = twill ? ((i + j) % 4 + 4) % 4 != 0 : (i + j).isEven;
    var w = warpUp ? fx : fy;
    var along = warpUp ? fy : fx;
    var profile = math.sin(w * math.pi);
    var hump = 0.55 + 0.45 * math.sin(along * math.pi);
    var fuzz = n2.at(u * carried(160 / size), v * carried(160 / size));
    h += profile * hump * depthFor(1.1 * relief, 1 / p) +
        (fuzz - 0.5) * depthFor(0.2 * relief, 160 / size);
    var thread = hash(spec.seed + 9, warpUp ? i : j, warpUp ? 1 : 2);
    var shade =
        0.75 + profile * 0.25 + (thread - 0.5) * 0.2 * (0.4 + spec.variation);
    double main = warpUp ? shade : 0;
    double accent = warpUp ? 0 : shade;
    // The gap between threads, where the base shows through.
    if (profile < 0.2) {
      main *= profile / 0.2;
      accent *= profile / 0.2;
    }
    _put(h, main, accent, polish);
  }

  void leather(double u, double v) {
    var h = 0.0;
    // Pebbled: little domes, with creases along the walls between them, and
    // long folds across the hide.
    var pf = carried(32 / size);
    var (f1, f2, id) = worleyPair(spec.seed + 11, u * pf, v * pf);
    var wall = (f2 - f1);
    var dome = smoothstep(0, 0.35, wall);
    var fold = ridged(n1, u * 2 / size, v * 2 / size, octaves: 2);
    var crease = smoothstep(0.9, 0.99, fold) * (0.2 + spec.density * 0.5);
    h += dome * depthFor(0.9 * relief, pf) - crease * depthFor(0.8 * relief, 8);
    var main = (1 - dome) * 0.5 +
        crease * 0.3 +
        (n2.fbm(u * 1.2 / size, v * 1.2 / size, octaves: 3) - 0.5) *
            0.4 *
            spec.variation +
        (id - 0.5) * 0.08;
    _put(h, main, 0.0, polish);
  }

  void paper(double u, double v) {
    var h = 0.0;
    double accent = 0;
    // Paper: fibres lying every which way, the tooth of the surface, and the
    // odd fleck.
    var ff = carried(60 / size);
    var fib = n1.at(u * ff, v * ff * 0.18) + n2.at(u * ff * 0.18, v * ff);
    h += (fib - 1) * depthFor(0.35 * relief, ff);
    var tf = carried(140 / size);
    h += (n3.at(u * tf, v * tf) - 0.5) * depthFor(0.45 * relief, tf);
    var main = (n1.fbm(u * 2.5 / size, v * 2.5 / size, octaves: 3) - 0.5) *
            0.25 *
            (0.3 + spec.variation) +
        (fib - 1) * 0.12;
    if (spec.on("laid")) {
      // Laid paper: the fine lines of the wires it was made on, and the
      // wider-spaced chain lines across them.
      var lf = 90 / size;
      h += math.sin(v * lf * math.pi * 2) * depthFor(0.25 * relief, lf);
      var chain = (u / (0.25 * size));
      var cd = (chain - chain.roundToDouble()).abs() * 0.25 * size;
      main += (1 - cd / 0.004).clamp(0.0, 1.0) * 0.15;
    }
    var kf = carried(40 / size);
    var (d, which) = worley(spec.seed + 61, u * kf, v * kf);
    if (which < spec.density * 0.12 && d < 0.02) accent = 0.7;
    _put(h, main, accent, polish * 0.3);
  }
}
