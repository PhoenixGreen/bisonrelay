part of 'generators.dart';

// metals.dart is the lit surfaces' lattice (worked out once per design and
// size, shaded from one light), which Surface shares, and every finish of
// the Metal style: brushed (_metalColours) and the others
// (_metalFinishColours), each a height-and-colour lattice with a mirror
// term (see _shadeLattice). Rust and damage apply to every finish.

/// _lattices is the lit surfaces' colour grids (Metal and Surface), newest
/// last. Working one out is most of a still frame's cost (about 60 ms at
/// 1080p) and depends only on the design and the size, so a still export,
/// a thumbnail or a stage without a raster cache works it out once. One is
/// up to 800 KB in the editor (448 points a side), but an export's is at
/// its own pixels, up to 4096 a side: 33 MB at 4K. So only a few are kept,
/// and they go with the renderer's other caches (clearLattices).
final _lattices = <_LatticeKey, Int32List>{};

const _latticeKeep = 4;

/// clearLattices lets go of every colour grid kept.
void clearLattices() => _lattices.clear();

/// latticesHeld is how many colour grids [_lattices] keeps, for a test that
/// they are let go of with the renderer's other caches.
@visibleForTesting
int get latticesHeld => _lattices.length;

/// _LatticeKey is the design written out, the exact colours (written out,
/// they are rounded to bytes) and the lattice's size.
typedef _LatticeKey = ({
  String design,
  (double, double, double) background,
  (double, double, double) foreground,
  (double, double, double) accent,
  double width,
  double height,
  (int, int) points,
});

/// _lattice draws [spec]'s lit surface over [rect], its colours from [make]
/// or from the last time the same design was drawn at the same size.
void _lattice(
    ui.Canvas canvas,
    Rect rect,
    ProceduralSpec spec,
    ProceduralDetail detail,
    Int32List Function(Rect, ProceduralSpec, int cols, int rows) make) {
  if (math.min(rect.width, rect.height) <= 0) return;
  var (cols, rows) = detail.latticeSize(rect);
  (double, double, double) rgb(Color c) => (c.r, c.g, c.b);
  _LatticeKey key = (
    design: spec.identity,
    background: rgb(spec.background),
    foreground: rgb(spec.foreground),
    accent: rgb(spec.accent),
    width: rect.width,
    height: rect.height,
    points: (cols, rows),
  );
  var colours = _lattices.remove(key) ?? make(rect, spec, cols, rows);
  _lattices[key] = colours;
  if (_lattices.length > _latticeKeep) _lattices.remove(_lattices.keys.first);
  _drawGrid(canvas, rect, cols, rows, colours);
}

/// _LatticeScale is what a lit surface's features are sized by: the
/// shorter side and the step between lattice points, [size] (the
/// relativeScale, held to a floor) and [ceiling], the finest frequency the
/// lattice can carry.
typedef _LatticeScale = ({
  double short,
  double stepX,
  double stepY,
  double size,
  double ceiling,
  double Function(double frequency) carried,
  double Function(double slope, double frequency) depthFor,
});

/// _latticeScale is [rect]'s lattice of [cols] by [rows] for [spec], its
/// size no less than [floor].
_LatticeScale _latticeScale(Rect rect, ProceduralSpec spec, int cols, int rows,
    {double floor = 0.08}) {
  // No frequency may exceed about two lattice cells a feature, or it aliases
  // into pebbles; every frequency goes through carried().
  var ceiling = math.min(cols, rows) / 2.2;
  return (
    short: math.min(rect.width, rect.height),
    stepX: rect.width / cols,
    stepY: rect.height / rows,
    // In units of the shorter side, so a surface is the same at any size.
    size: math.max(floor, spec.relativeScale),
    ceiling: ceiling,
    carried: (frequency) => math.min(frequency, ceiling),
    // Relief is given as the slope it reaches, not a depth: the light sees
    // only slope, and a fixed depth at fine frequencies corrugates a sheet.
    depthFor: (slope, frequency) => slope / math.max(1.0, frequency),
  );
}

/// The light every lit surface is shaded by: from the upper left, as
/// everywhere in the app (a turned background turns it too; see
/// _drawTurnedFaded), and the half vector between it and the eye, for the
/// highlight.
const _lightX = -0.42, _lightY = -0.58, _lightZ = 0.70;

final (double, double, double) _half = () {
  var hx = _lightX, hy = _lightY, hz = _lightZ + 1;
  var length = math.sqrt(hx * hx + hy * hy + hz * hz);
  return (hx / length, hy / length, hz / length);
}();

/// _Shade is one lattice point's colour (0xAARRGGBB) from its index [at],
/// its place [u], [v] (nought to one across and down), its surface normal's
/// [nx] and [ny], how squarely it faces the light ([lit], the normal on the
/// light) and the eye ([toEye], on the half vector, nought to one).
typedef _Shade = int Function(
    int at, double u, double v, double nx, double ny, double lit, double toEye);

/// _shadeEach is every lattice point's colour from [shade], the surface's
/// normals worked out from [height]: tilted by [gain], divided by the
/// lattice spacing so that any lattice agrees.
Int32List _shadeEach(_LatticeScale lattice, int cols, int rows,
    Float64List height, double gain, _Shade shade) {
  var (:short, :stepX, :stepY, size: _, ceiling: _, carried: _, depthFor: _) =
      lattice;
  var slopeX = gain / math.max(0.0001, 2 * stepX / short);
  var slopeY = gain / math.max(0.0001, 2 * stepY / short);
  var (hx, hy, hz) = _half;
  var colours = Int32List((cols + 1) * (rows + 1));
  for (var iy = 0; iy <= rows; iy++) {
    for (var ix = 0; ix <= cols; ix++) {
      var at = iy * (cols + 1) + ix;
      var left = height[iy * (cols + 1) + math.max(0, ix - 1)];
      var right = height[iy * (cols + 1) + math.min(cols, ix + 1)];
      var up = height[math.max(0, iy - 1) * (cols + 1) + ix];
      var down = height[math.min(rows, iy + 1) * (cols + 1) + ix];
      // The surface normal, from the height differences.
      var nx = -(right - left) * slopeX;
      var ny = -(down - up) * slopeY;
      var len = math.sqrt(nx * nx + ny * ny + 1);
      nx /= len;
      ny /= len;
      var nz = 1 / len;
      colours[at] = shade(
          at,
          ix / cols,
          iy / rows,
          nx,
          ny,
          nx * _lightX + ny * _lightY + nz * _lightZ,
          (nx * hx + ny * hy + nz * hz).clamp(0.0, 1.0));
    }
  }
  return colours;
}

/// _shadeLattice lights a lattice of heights and colours into a colour per
/// point, for the surfaces and the metal finishes other than brushed: a
/// diffuse light lifted so the far side is shaded rather than black, and a
/// highlight as tight as each point's gloss. [metal] is how much each point
/// mirrors its surroundings rather than scattering; a tinted reflection,
/// more than any highlight, is what reads as metal.
Int32List _shadeLattice(
    _LatticeScale lattice,
    ProceduralSpec spec,
    int cols,
    int rows,
    Float64List height,
    Float64List red,
    Float64List green,
    Float64List blue,
    Float64List gloss,
    {Float64List? metal,
    double gain = 0}) {
  var bright = 0.55 + spec.intensity * 0.6;

  // The highlight's curve, tabled once per gloss: a fractional power at
  // every point is the most expensive thing in the lattice.
  const steps = 1024;
  var curves = <double, Float64List>{};
  Float64List curveFor(double g) => curves.putIfAbsent(g, () {
        var c = Float64List(steps + 1);
        for (var i = 0; i <= steps; i++) {
          c[i] = math.pow(i / steps, 6 + g * g * 120).toDouble() * g * 0.9;
        }
        return c;
      });

  return _shadeEach(
      lattice, cols, rows, height, gain > 0 ? gain : 0.6 + spec.density * 0.2,
      (at, fu, fv, nx, ny, lit, toEye) {
    var diffuse = 0.45 + 0.55 * lit / 0.70;
    var g = gloss[at];
    // Rounded to one of 64 glosses, so gloss that varies across a surface
    // (dulled by rust, say) builds at most 64 tables, not one per point.
    var specular =
        g <= 0 ? 0.0 : curveFor((g * 64).round() / 64)[(toEye * steps).round()];
    var m = metal == null ? 0.0 : metal[at];
    var env = 0.0;
    if (m > 0) {
      // What the surface sees, reflected: a bright sky above a dark
      // horizon, swept down the sheet and bent by every slope in it.
      var t = fv * 0.9 + fu * 0.15 + ny * 2.2 + nx * 0.6;
      env = 0.62 +
          0.38 * math.cos(t * math.pi * 1.4) -
          0.55 * math.exp(-math.pow((t - 0.52) / 0.07, 2));
    }
    double ch(double c) {
      var scattered = c * diffuse * bright;
      var mirrored = c * env * bright * 1.15;
      return scattered * (1 - m) + mirrored * m + specular;
    }

    return packArgb(1, ch(red[at]), ch(green[at]), ch(blue[at]));
  });
}

/// _metalColours is a brushed metal sheet as a height field lit from one side:
/// scratches are low places seen where the surface tilts, and highlights
/// land on slopes, never on matt rust. Brushing is stretched smooth noise,
/// dents [worley], scratches [ridged]. Size is feature size, Brightness the
/// light, Variation the brushing's stretch, Density how far relief tilts.
Int32List _metalColours(Rect rect, ProceduralSpec spec, int cols, int rows) {
  // The low floor reaches a blasted, granular finish.
  var lattice = _latticeScale(rect, spec, cols, rows, floor: 0.06);
  var (:short, :stepX, :stepY, size: _, ceiling: _, carried: _, depthFor: _) =
      lattice;
  var sheet = _BrushedSheet(spec, lattice);

  var count = (cols + 1) * (rows + 1);
  var height = Float64List(count);
  var rusted = Float64List(count);
  var shine = Float64List(count);
  for (var iy = 0; iy <= rows; iy++) {
    for (var ix = 0; ix <= cols; ix++) {
      var at = iy * (cols + 1) + ix;
      var u = (ix * stepX) / short;
      var v = (iy * stepY) / short;
      var h = sheet.heightAt(u, v);
      var rust = sheet.rustAt(u, v);
      if (rust > 0) h += sheet.crustAt(u, v, rust, sheet.crustAcross);
      height[at] = h;
      rusted[at] = rust;
      // How polished the sheet is here: wear varies slowly, so one octave.
      shine[at] = 0.5 + sheet.sheen.at(u * 1.1, v * 1.1);
    }
  }
  return _brushedShade(lattice, spec, cols, rows, height, rusted, shine);
}

/// _MetalGround is what every metal finish reads at a point: the design, its
/// noises and how its features are sized, and the rust, which every finish
/// takes the same way.
class _MetalGround {
  _MetalGround(this.spec, _LatticeScale lattice)
      : m = spec.metal,
        size = lattice.size,
        ceiling = lattice.ceiling,
        carried = lattice.carried,
        depthFor = lattice.depthFor,
        rustLevel = 0.72 - spec.metal.rust * 0.38,
        n1 = ValueNoise(spec.seed),
        n2 = ValueNoise(spec.seed + 4099),
        crust = ValueNoise(spec.seed + 7717),
        patch = ValueNoise(spec.seed + 1229);

  final ProceduralSpec spec;
  final MetalSpec m;
  final double size, ceiling;
  final double Function(double frequency) carried;
  final double Function(double slope, double frequency) depthFor;

  /// The rust threshold. Smooth noise clusters round its middle, so these
  /// are levels the field actually crosses, not a fraction of 0..1.
  final double rustLevel;
  final ValueNoise n1, n2, crust, patch;

  /// rustAt is how rusted the sheet is at [u], [v], nought to one: a
  /// threshold on a smooth field, ragged at the edge, deep inside.
  double rustAt(double u, double v) {
    if (m.rust <= 0) return 0.0;
    var n = patch.fbm(u * 4.2, v * 4.2, octaves: 3);
    if (n <= rustLevel) return 0.0;
    return ((n - rustLevel) / math.max(0.0001, 0.85 - rustLevel))
        .clamp(0.0, 1.0);
  }

  /// crustAt is the height rust's crust adds at [u], [v], [rust] deep: it
  /// stands proud and is rough at its own scale, [frequency].
  double crustAt(double u, double v, double rust, double frequency) =>
      (crust.fbm(u * frequency, v * frequency, octaves: 2) - 0.4) *
      depthFor(0.9, frequency) *
      rust;
}

/// _BrushedSheet is the brushed finish's heights: the brushing, the swell
/// under it, dents, scratches and rust.
class _BrushedSheet extends _MetalGround {
  _BrushedSheet(super.spec, super.lattice)
      : sheen = ValueNoise(spec.seed + 3313);

  final ValueNoise sheen;
  // Brushing frequency across the sheet, broad to fine with roughness; its
  // stretch along is 1 for a blasted finish, more for a long hairline drag.
  late final across = carried(math.max(3.0, (10 + m.roughness * 110) / size));
  late final along = math.max(0.6, across / (1 + spec.variation * 26));
  late final grainDepth = depthFor(0.2 + m.roughness * 1.0, across);
  // The slow unevenness of the sheet under the brushing. Its depth must use
  // its real frequency or it drowns the grain at small Size.
  late final swellAlong = carried(1.7 / size);
  late final swellAcross = carried(2.3 / size);
  late final swellDepth = depthFor(0.18, math.max(swellAlong, swellAcross));
  late final dentSize = carried(13 / size);
  late final dentDepth = depthFor(0.16 * m.damage, dentSize);
  // Scratches long and thin: nearer isotropic, the creases join into a web
  // that looks like cracked paint.
  late final scratchAcross = carried(150 / size);
  late final scratchAlong = 0.5 / size;
  late final scratchDepth = depthFor(0.5 + m.damage * 0.8, scratchAcross);
  late final crustAcross = carried(across * 1.6);

  /// heightAt is the sheet's height at [u], [v] before rust.
  double heightAt(double u, double v) {
    // Brushing: one octave; lower ones add a swell that reads as water.
    var h = (n1.at(u * along, v * across) - 0.5) * grainDepth;
    // The swell under it: without it the sheet reads as printed paper.
    h += (n1.at(u * swellAlong, v * swellAcross) - 0.5) * swellDepth;

    if (m.damage > 0) {
      // Dents: only the cells the damage keeps (all of them is a golf ball),
      // each a different size (all one size is perforations).
      var (distance, which) =
          worley(spec.seed + 31, u * dentSize, v * dentSize);
      var keep = m.damage * 0.22;
      if (which < keep) {
        var spread = which / math.max(0.0001, keep);
        // A radius inside the cell, so each dent has flat metal round it;
        // dents meeting at cell walls look like flaking paint.
        var radius = 0.3 + spread * 0.45;
        // Smoothstep: a cube's point and rim crease light up as arrowheads.
        h -= smoothstep(0, 1, 1 - distance / radius) *
            dentDepth *
            (0.45 + spread);
      }
      // Scratches: one octave, as a second breaks the long ones into dashes.
      var creased = ridged(n2, u * scratchAlong, v * scratchAcross, octaves: 1);
      // A high, narrow threshold keeps only the sharpest creases.
      var cut = ((creased - (0.93 - m.damage * 0.10)) / 0.05).clamp(0.0, 1.0);
      h -= cut * scratchDepth;
    }

    return h;
  }
}

/// _brushedShade lights the brushed sheet's [height]s: a two-lobed highlight
/// as tight and bright as the Shine, dulled by grain and gone on [rusted]
/// patches, over the metal colour darkened towards the accent where rusted.
Int32List _brushedShade(_LatticeScale lattice, ProceduralSpec spec, int cols,
    int rows, Float64List height, Float64List rusted, Float64List shine) {
  var m = spec.metal;
  // Power makes the highlight small, force makes it bright: high Shine is
  // both, a mirror; low is broad and weak, bead-blasted.
  var power = 4 + m.shine * m.shine * 70;
  var force = 0.10 + m.shine * 0.95;

  // Plain numbers, so the loop does not allocate Colors per point.
  var mr = spec.background.r, mg = spec.background.g, mb = spec.background.b;
  var lr = spec.foreground.r, lg = spec.foreground.g, lb = spec.foreground.b;
  var or_ = spec.accent.r, og = spec.accent.g, ob = spec.accent.b;
  var bright = 0.6 + spec.intensity * 0.6;

  // The highlight curve as a lookup table: math.pow per point is too slow.
  const steps = 1024;
  var curve = Float64List(steps + 1);
  for (var i = 0; i <= steps; i++) {
    var t = i / steps;
    // Two lobes, a tight glint over a broad sheen: a tight lobe alone is so
    // small the lattice misses it, and high Shine reads duller.
    curve[i] = 0.72 * math.pow(t, power).toDouble() +
        0.28 * math.pow(t, power * 0.18).toDouble();
  }

  return _shadeEach(lattice, cols, rows, height, 0.35 + spec.density * 1.1,
      (at, u, v, nx, ny, lit, toEye) {
    var diffuse = lit.clamp(0.0, 1.0);
    var slot = toEye * steps;
    // One short of the end so low + 1 is in the table: toEye is exactly
    // one wherever the surface is flat.
    var low = slot.floor().clamp(0, steps - 1);
    var lift = slot - low;
    var highlight =
        (curve[low] + (curve[low + 1] - curve[low]) * lift) * force * shine[at];

    var r = rusted[at];
    // Rust is matt: the highlight fades out across a patch.
    highlight *= 1 - r * 0.95;
    // Rough grain dulls it too.
    highlight *= 1 - m.roughness * 0.3;

    // Rust is the accent colour darkened towards a patch's middle, never
    // mixed towards brown, so a grey accent stays grey.
    var dark = 1 - r * 0.5;
    var sr = mr + (or_ * dark - mr) * r;
    var sg = mg + (og * dark - mg) * r;
    var sb = mb + (ob * dark - mb) * r;
    // Well off black: metal in shadow is still metal.
    var shade = (0.52 + diffuse * 0.62) * bright;

    var red = sr * shade + lr * highlight;
    var green = sg * shade + lg * highlight;
    var blue = sb * shade + lb * highlight;

    return packArgb(1, red, green, blue);
  });
}

/// _metalFinishColours is every Metal finish but brushed: each finish's
/// heights, sheen and mirror (see [_FinishSheet]), then scratches and rust
/// over any of them, lit through [_shadeLattice].
Int32List _metalFinishColours(
    Rect rect, ProceduralSpec spec, int cols, int rows) {
  var m = spec.metal;
  var lattice = _latticeScale(rect, spec, cols, rows);
  var (:short, :stepX, :stepY, size: _, ceiling: _, carried: _, depthFor: _) =
      lattice;
  var sheet = _FinishSheet(spec, lattice);

  var bR = spec.background.r, bG = spec.background.g, bB = spec.background.b;
  var sR = spec.foreground.r, sG = spec.foreground.g, sB = spec.foreground.b;
  var rR = spec.accent.r, rG = spec.accent.g, rB = spec.accent.b;

  var count = (cols + 1) * (rows + 1);
  var height = Float64List(count);
  var red = Float64List(count), green = Float64List(count);
  var blue = Float64List(count);
  var gloss = Float64List(count);
  var mirror = Float64List(count);
  var shine = m.shine;

  for (var iy = 0; iy <= rows; iy++) {
    for (var ix = 0; ix <= cols; ix++) {
      var i = iy * (cols + 1) + ix;
      var u = ix * stepX / short, v = iy * stepY / short;
      sheet.point(u, v);
      var out = sheet.out;
      var h = sheet.scratched(u, v, out.h);
      var dark = out.dark;
      var rust = sheet.rustAt(u, v);
      if (rust > 0) h += sheet.crustAt(u, v, rust, sheet.crustFrequency);

      var s = out.sheen.clamp(-1.0, 1.0);
      double mixC(double b, double sh, double r) {
        var c = s >= 0 ? b + (sh - b) * s : b * (1 + s);
        return (c + (r - c) * rust) * dark;
      }

      red[i] = mixC(bR, sR, rR);
      green[i] = mixC(bG, sG, rG);
      blue[i] = mixC(bB, sB, rB);
      gloss[i] = (shine * (1 - rust)).clamp(0.0, 1.0);
      mirror[i] = out.mirror * (1 - rust) * (dark < 0.5 ? 0 : 1);
      height[i] = h;
    }
  }
  return _shadeLattice(
      lattice, spec, cols, rows, height, red, green, blue, gloss,
      metal: mirror, gain: 0.35 + spec.density * 1.1);
}

/// _FinishPoint is one lattice point of a metal finish: its height [h], how
/// much of the sheen colour over the metal ([sheen], below nought darker),
/// how dark ([dark]: a hole or a seam is nearly nought) and how much it
/// mirrors its surroundings ([mirror]). Filled in, not returned, for the
/// reason [_SurfacePoint] gives.
final class _FinishPoint {
  double h = 0, sheen = 0, dark = 1, mirror = 0;
}

/// _FinishSheet is each metal finish but brushed as a method from a place
/// that fills in [out], and the scratches any finish takes.
class _FinishSheet extends _MetalGround {
  _FinishSheet(super.spec, super.lattice)
      : finish = spec.choiceOf(MetalFinish.values, "finish") {
    // How mirror-like the bare metal is: a brushed sheet scatters most of
    // what it reflects, chrome hardly any.
    bare = switch (finish) {
      MetalFinish.polished => 0.85 + m.shine * 0.15,
      MetalFinish.fineBrushed => 0.2 + m.shine * 0.35,
      _ => 0.3 + m.shine * 0.5,
    };
  }

  final MetalFinish finish;
  late final double bare;
  late final double crustFrequency = carried(90 / size);
  final out = _FinishPoint();

  void _put(double h, double sheen, double dark, double mirror) => out
    ..h = h
    ..sheen = sheen
    ..dark = dark
    ..mirror = mirror;

  /// point fills in [out] with the finish at [u], [v], before scratches
  /// and rust.
  void point(double u, double v) => switch (finish) {
        MetalFinish.polished => polished(u, v),
        MetalFinish.diamondPlate => diamondPlate(u, v),
        MetalFinish.hammered => hammered(u, v),
        MetalFinish.corrugated => corrugated(u, v),
        MetalFinish.perforated => perforated(u, v),
        MetalFinish.rivetedPanels => rivetedPanels(u, v),
        MetalFinish.fineBrushed || MetalFinish.brushed => fineBrushed(u, v),
      };

  void polished(double u, double v) {
    var h = 0.0;
    // Very nearly flat: what little unevenness there is shows only in the
    // reflection, which it bends.
    h += (n1.fbm(u * 0.8 / size, v * 0.8 / size, octaves: 2) - 0.5) *
        depthFor(0.04, 2);
    _put(h, 0.0, 1.0, bare);
  }

  void diamondPlate(double u, double v) {
    var h = 0.0;
    // Tread plate: raised lens-shaped bars, alternately turned one way and
    // the other, on a lightly brushed sheet.
    var c = 0.14 * size;
    var i = (u / c).floor(), j = (v / c).floor();
    var fx = u / c - i - 0.5, fy = v / c - j - 0.5;
    var turn = (i + j).isEven ? 1.0 : -1.0;
    var a = (fx + turn * fy) * 0.7071, b = (fx - turn * fy) * 0.7071;
    var lens = 1 - (a * a) / 0.16 - (b * b) / 0.0081;
    var bump = lens > 0 ? math.sqrt(lens) : 0.0;
    h += bump * depthFor(1.6, 1 / c);
    var bf = carried(160 / size);
    h += (n1.at(u * bf * 0.05, v * bf) - 0.5) * depthFor(0.05, bf);
    _put(h, bump * 0.25, 1.0, bare);
  }

  void hammered(double u, double v) {
    var h = 0.0;
    // Overlapping shallow dishes: the depth is the distance to the nearest
    // blow.
    var f = carried(18 / size);
    var (d, id) = worley(spec.seed + 13, u * f, v * f);
    h += math.sqrt(d) * (0.8 + id * 0.4) * depthFor(1.6, f);
    _put(h, 0.0, 1.0, bare);
  }

  void corrugated(double u, double v) {
    var h = 0.0;
    var f = 7 / size;
    h += math.sin(v * f * math.pi * 2) * depthFor(2.2, f);
    var bf = carried(140 / size);
    h += (n1.at(u * bf * 0.06, v * bf) - 0.5) * depthFor(0.1, bf);
    _put(h, 0.0, 1.0, bare);
  }

  void perforated(double u, double v) {
    var h = 0.0;
    var dark = 1.0, mir = bare;
    // Round holes on a staggered grid, each with a lip.
    var c = 0.06 * size;
    var j = (v / c).floor();
    var shift = j.isOdd ? 0.5 : 0.0;
    var fx = u / c + shift, fy = v / c;
    var dx = fx - fx.floorToDouble() - 0.5, dy = fy - fy.floorToDouble() - 0.5;
    var r = math.sqrt(dx * dx + dy * dy);
    if (r < 0.28) {
      dark = 0.08;
      mir = 0;
    } else if (r < 0.34) {
      h -= (0.34 - r) / 0.06 * depthFor(0.8, 1 / c);
    }
    var bf = carried(160 / size);
    h += (n1.at(u * bf * 0.05, v * bf) - 0.5) * depthFor(0.1, bf);
    _put(h, 0.0, dark, mir);
  }

  void rivetedPanels(double u, double v) {
    var h = 0.0;
    var dark = 1.0;
    // Seams between plates, and a row of rivets along each.
    var pw = 0.55 * size, ph = 0.38 * size;
    var px = u / pw, py = v / ph;
    var fx = px - px.floorToDouble(), fy = py - py.floorToDouble();
    var ex = math.min(fx, 1 - fx) * pw, ey = math.min(fy, 1 - fy) * ph;
    var seam = math.min(ex, ey);
    if (seam < 0.0025 * size) {
      dark = 0.45;
      h -= depthFor(0.6, 60);
    }
    var pitch = 0.05 * size, inset = 0.022 * size;
    double rivet(double along, double off) {
      var k = along / pitch;
      var d = math.sqrt(math.pow((k - k.roundToDouble()) * pitch, 2) +
          math.pow(off - inset, 2));
      var r = 0.0085 * size;
      return d < r ? math.sqrt(1 - (d / r) * (d / r)) : 0.0;
    }

    var dome = math.max(math.max(rivet(u, ey), rivet(u, ph - ey)),
        math.max(rivet(v, ex), rivet(v, pw - ex)));
    h += dome * depthFor(1.2, 1 / (0.0085 * size));
    var plate = hash(spec.seed, px.floor(), py.floor());
    var sheen = (plate - 0.5) * 0.25 + dome * 0.2;
    var bf = carried(150 / size);
    h += (n1.at(u * bf * 0.05, v * bf) - 0.5) *
        depthFor(0.15, bf) *
        (0.5 + plate);
    _put(h, sheen, dark, bare);
  }

  void fineBrushed(double u, double v) {
    var h = 0.0;
    // Fine brushing: hairlines as fine as the lattice can carry, long along
    // the sheet and hardly any across it, under a broad, soft sheen that
    // follows the grain.
    var across = carried(ceiling * (0.6 + m.roughness * 0.4));
    var along = across / (40 + spec.variation * 120);
    h += (n1.at(u * along, v * across) - 0.5) * depthFor(0.14, across);
    h += (n2.at(u * along * 2.3, v * across * 0.55) - 0.5) *
        depthFor(0.07, across * 0.55);
    var sheen = (n2.fbm(u * 0.6 / size, v * 3 / size, octaves: 2) - 0.5) * 0.4;
    _put(h, sheen, 1.0, bare);
  }

  /// scratched is [h] with scratches cut at a slant: only the sharpest few
  /// ridges, so the sheet is scratched in places rather than hatched all
  /// over.
  double scratched(double u, double v, double h) {
    if (m.damage <= 0.2) return h;
    var a = (u + v) * 0.7071, b = (v - u) * 0.7071;
    var creased = ridged(n2, a * 0.6 / size, b * 90 / size, octaves: 1);
    var cut = ((creased - (0.995 - m.damage * 0.04)) / 0.006).clamp(0.0, 1.0);
    return h - cut * depthFor(0.4 + m.damage, 90 / size);
  }
}
