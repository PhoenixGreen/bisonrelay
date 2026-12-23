import 'dart:math' as math;

// noise.dart is the randomness every generated background draws from.
// [hash] is white noise (neighbouring inputs unrelated): it scatters
// things. [ValueNoise] is smooth: it makes fields that flow. Everything is
// a pure function of a seed and a position, never Random(), so a
// background renders the same at any size, in any order, on any machine.

/// hash returns a deterministic value in 0..1 from three integers: a cheap
/// integer mix, not cryptographic, as it runs a few hundred thousand times
/// per frame of a dense background.
double hash(int seed, int x, int y) {
  var h = seed * 374761393 + x * 668265263 + y * 2147483647;
  h = (h ^ (h >> 13)) * 1274126177;
  h = h ^ (h >> 16);
  return (h & 0x7FFFFFFF) / 0x7FFFFFFF;
}

/// hashRange is [hash] mapped onto lo..hi.
double hashRange(int seed, int x, int y, double lo, double hi) =>
    lo + hash(seed, x, y) * (hi - lo);

/// SeededRandom is a stream of numbers from a seed, for generators that
/// scatter a fixed count of things. Not dart:math's Random: turning density
/// down from 200 discs to 40 must draw the same first 40, which needs a
/// sequence this file fixes rather than one the SDK could change.
class SeededRandom {
  int _state;

  SeededRandom(int seed) : _state = (seed * 2654435761) & 0x7FFFFFFF {
    if (_state == 0) _state = 1;
  }

  /// next is the next value in 0..1.
  double next() {
    _state ^= (_state << 13) & 0x7FFFFFFF;
    _state ^= _state >> 17;
    _state ^= (_state << 5) & 0x7FFFFFFF;
    return (_state & 0x7FFFFFFF) / 0x7FFFFFFF;
  }

  double range(double lo, double hi) => lo + next() * (hi - lo);
  int intRange(int lo, int hi) =>
      hi <= lo ? lo : lo + (next() * (hi - lo)).floor();
}

/// ValueNoise is smooth 2D noise: a lattice of random values, interpolated.
/// Value noise rather than Perlin or simplex: the difference does not show
/// in a background and it is much less code.
class ValueNoise {
  final int _seed;
  const ValueNoise(this._seed);

  /// at samples the field. [x] and [y] are in lattice cells, so the caller
  /// scales them to choose the feature size.
  double at(double x, double y) {
    var x0 = x.floor(), y0 = y.floor();
    var fx = _smooth(x - x0), fy = _smooth(y - y0);

    var a = hash(_seed, x0, y0);
    var b = hash(_seed, x0 + 1, y0);
    var c = hash(_seed, x0, y0 + 1);
    var d = hash(_seed, x0 + 1, y0 + 1);

    return _lerp(_lerp(a, b, fx), _lerp(c, d, fx), fy);
  }

  /// fbm sums [octaves] of [at], each half the amplitude and twice the
  /// frequency of the last, normalised to 0..1. One octave looks like a
  /// blurred grid; several look organic.
  double fbm(double x, double y, {int octaves = 4}) {
    var sum = 0.0, amp = 1.0, norm = 0.0, freq = 1.0;
    for (var i = 0; i < octaves; i++) {
      sum += at(x * freq, y * freq) * amp;
      norm += amp;
      amp *= 0.5;
      freq *= 2;
    }
    return norm == 0 ? 0 : sum / norm;
  }

  /// _smooth is smoothstep: linear interpolation leaves a visible grid,
  /// because the derivative jumps at every cell boundary.
  static double _smooth(double t) => t * t * (3 - 2 * t);

  static double _lerp(double a, double b, double t) => a + (b - a) * t;
}

/// angleNoise is a flow field: a smoothly varying angle in radians, spanning
/// [turns] full turns. Below about one turn the field never doubles back and
/// everything following it drifts the same way.
double angleNoise(ValueNoise noise, double x, double y, double turns) =>
    noise.fbm(x, y, octaves: 3) * turns * 2 * math.pi;

/// worley is cellular noise: the distance (capped at 1) from a point to the
/// nearest of a set of scattered feature points, and that feature's 0..1
/// id, so a caller can keep some features and drop the rest. It makes
/// rounded things at random intervals (a dent, a pit, a bubble). One
/// feature point per lattice cell, so the nearest is always in the nine
/// cells around the sample.
(double, double) worley(int seed, double x, double y) {
  var (nearest, _, id) = worleyPair(seed, x, y);
  return (math.min(1.0, nearest), id);
}

/// worleyPair is [worley] uncapped, with the distance to the second-nearest
/// point as well: the difference between the two is nought along the walls
/// between cells, which is where a crease in leather runs.
(double, double, double) worleyPair(int seed, double x, double y) {
  var cx = x.floor(), cy = y.floor();
  // Squared distances, rooted once at the end.
  var f1 = 8.0, f2 = 8.0, id = 0.0;
  for (var oy = -1; oy <= 1; oy++) {
    for (var ox = -1; ox <= 1; ox++) {
      var gx = cx + ox, gy = cy + oy;
      var fx = gx + hash(seed, gx, gy);
      var fy = gy + hash(seed + 9277, gx, gy);
      var dx = x - fx, dy = y - fy;
      var d = dx * dx + dy * dy;
      if (d < f1) {
        f2 = f1;
        f1 = d;
        id = hash(seed + 5501, gx, gy);
      } else if (d < f2) {
        f2 = d;
      }
    }
  }
  return (math.sqrt(f1), math.sqrt(f2), id);
}

/// ridged is noise folded at its middle so the peaks come to a crease: a
/// high threshold on it leaves long thin wandering lines -- a scratch, a
/// crack, a gouge.
double ridged(ValueNoise noise, double x, double y, {int octaves = 3}) {
  var sum = 0.0, amp = 1.0, norm = 0.0, freq = 1.0;
  for (var i = 0; i < octaves; i++) {
    var v = 1 - (noise.at(x * freq, y * freq) * 2 - 1).abs();
    sum += v * v * amp;
    norm += amp;
    amp *= 0.55;
    freq *= 2.1;
  }
  return norm == 0 ? 0 : sum / norm;
}
