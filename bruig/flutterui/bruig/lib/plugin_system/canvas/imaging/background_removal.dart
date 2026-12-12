import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset;

import 'package:bruig/plugin_system/canvas/model/elements/image_removal.dart';

// background_removal.dart takes a picture's background out: every mode of
// BackgroundRemoval and the removal brush, its preview and its cling, worked
// on raw RGBA bytes. Pure work on plain values (bytes, sizes, the removal),
// so it runs on another isolate through compute: on a large picture it is
// seconds of loops, and on the UI isolate the app froze until they ended.
// The jobs and the functions compute runs are at the top; the passes they
// are made of below.

/// RemovalJob is one picture's pixels to take [removal]'s background out
/// of: [pixels] premultiplied RGBA, [width] by [height].
class RemovalJob {
  final Uint8List pixels;
  final int width;
  final int height;
  final BackgroundRemoval removal;
  const RemovalJob(this.pixels, this.width, this.height, this.removal);
}

/// removeBackgroundOf is [job]'s pixels with its removal applied (see
/// [applyRemoval]), for compute.
Uint8List removeBackgroundOf(RemovalJob job) {
  applyRemoval(job.pixels, job.width, job.height, job.removal);
  return job.pixels;
}

/// StrokeJob is a removal brush stroke over a picture's pixels, as
/// [RemovalJob] is a whole removal.
class StrokeJob {
  final Uint8List pixels;
  final int width;
  final int height;
  final RemovalStroke stroke;
  const StrokeJob(this.pixels, this.width, this.height, this.stroke);
}

/// snapOf is how far [job]'s stroke should cling (see [suggestSnap]), for
/// compute.
double? snapOf(StrokeJob job) =>
    suggestSnap(job.pixels, job.width, job.height, job.stroke);

/// strokePreviewOf is a picture of what [job]'s stroke would do, before it
/// applies: premultiplied RGBA the size of its pixels, clear where the
/// stroke does not reach. It runs the brush ([_strokeEffect]) rather than
/// drawing a shape, since cling and fill depend on the picture, so preview
/// and result agree. For compute; [job]'s pixels are only read.
Uint8List strokePreviewOf(StrokeJob job) {
  var width = job.width, height = job.height, stroke = job.stroke;
  var cover = _strokeEffect(job.pixels, width, height, stroke);

  var out = Uint8List(width * height * 4);
  for (var i = 0; i < cover.length; i++) {
    var strength = cover[i];
    if (strength == 0) continue;

    // Coloured by strength rather than tinted flat, so the falloff can be
    // judged: blue fully taken (the hard core), yellow barely (the outer
    // rim). The yellow band's width is the softness.
    var t = strength / 255;
    var r = ((1 - t) * 255).round();
    var g = ((1 - t) * 210 + t * 90).round();
    var b = (t * 255).round();

    // Three-quarter alpha, so the picture underneath stays visible.
    var alpha = (strength * 0.75).round().clamp(0, 255);
    var scale = alpha / 255;
    out[i * 4] = (r * scale).round();
    out[i * 4 + 1] = (g * scale).round();
    out[i * 4 + 2] = (b * scale).round();
    out[i * 4 + 3] = alpha;
  }

  if (stroke.snap > 0) _markClingEdge(out, cover, width, height);
  return out;
}

/// _rgbDiagonal is the distance between black and white in RGB, the
/// furthest two colours can be apart: what colour distances are measured
/// against, so a tolerance means the same wherever a colour sits.
const double _rgbDiagonal = 441.6729559300637;

/// _alphaFor turns a distance and the tolerance into an alpha: fully removed
/// inside it, fading back over [softness], so a cut-out has no jagged edge.
int _alphaFor(double distance, double tolerance, double softness, int current) {
  if (distance <= tolerance) return 0;
  if (softness <= 0 || distance >= tolerance + softness) return current;
  var t = (distance - tolerance) / softness;
  return (current * t).round().clamp(0, 255);
}

/// _premultiply scales the colours to match their new alpha. Pixels either
/// side of this file are premultiplied, but the removal passes write only
/// alpha. Unscaled, a removed pixel keeps its colour at zero alpha, which
/// Skia may draw, and feathered edges glow. [was] is the alpha before.
void _premultiply(Uint8List pixels, Uint8List was) {
  for (var i = 0; i < was.length; i++) {
    var before = was[i];
    if (before == 0) continue;
    var now = pixels[i * 4 + 3];
    if (now == before) continue;
    var scale = now / before;
    var p = i * 4;
    pixels[p] = (pixels[p] * scale).round().clamp(0, 255);
    pixels[p + 1] = (pixels[p + 1] * scale).round().clamp(0, 255);
    pixels[p + 2] = (pixels[p + 2] * scale).round().clamp(0, 255);
  }
}

/// applyRemoval runs [removal] over raw premultiplied RGBA pixels in place:
/// the whole work, without the decoding either side of it. Public for
/// tests, which run it without another isolate.
void applyRemoval(
    Uint8List pixels, int width, int height, BackgroundRemoval removal) {
  // The alpha before anything was taken out, for [_premultiply]. Kept in
  // here rather than around the call so no caller can forget it.
  var was = Uint8List(width * height);
  for (var i = 0; i < was.length; i++) {
    was[i] = pixels[i * 4 + 3];
  }

  switch (removal.mode) {
    case RemovalMode.none:
      // Not a return: the brush still runs, since painting the background
      // out by hand with no method chosen is a legitimate use.
      break;
    case RemovalMode.chromaKey:
      _chromaKey(pixels, removal);
    case RemovalMode.luminance:
      _luminance(pixels, removal);
    case RemovalMode.cornerFlood:
      _cornerFlood(pixels, width, height, removal);
    case RemovalMode.learn:
      _learn(pixels, width, height, removal);
  }

  // Last, so a stroke always has the final word over the automatic pass.
  _paintStrokes(pixels, width, height, removal.strokes);

  _premultiply(pixels, was);
}

/// workingSize is the largest a picture is worked on at, along its longer
/// side. Removal is several passes over every pixel, repeated by the brush
/// preview on every adjustment, and the result is drawn into a few hundred
/// pixels, so the work is done on a copy no bigger than this.
const int workingSize = 1600;

/// scaleForWork is how much a picture shrinks to be worked on, or 1.
double scaleForWork(int width, int height) {
  var longest = math.max(width, height);
  return longest <= workingSize ? 1 : workingSize / longest;
}

/// _markClingEdge draws a dashed green line round what the stroke reaches,
/// so where cling stopped it can be told from the brush's own rim.
void _markClingEdge(Uint8List out, Uint8List cover, int width, int height) {
  for (var y = 1; y < height - 1; y++) {
    for (var x = 1; x < width - 1; x++) {
      var i = y * width + x;
      if (cover[i] == 0) continue;
      // On the boundary of what the stroke reaches.
      var edge = cover[i - 1] == 0 ||
          cover[i + 1] == 0 ||
          cover[i - width] == 0 ||
          cover[i + width] == 0;
      if (!edge) continue;
      // Dashed, so it reads as a guide rather than as part of the picture.
      if (((x + y) ~/ 4) % 2 == 0) continue;
      out[i * 4] = 0;
      out[i * 4 + 1] = 220;
      out[i * 4 + 2] = 90;
      out[i * 4 + 3] = 220;
      // Premultiplied, like everything else that goes into a Flutter image.
      var scale = 220 / 255;
      out[i * 4 + 1] = (220 * scale).round();
      out[i * 4 + 2] = (90 * scale).round();
    }
  }
}

/// suggestSnap works out how far a stroke should cling, from the picture
/// under it. The pixels under the stroke are histogrammed by distance from
/// the colour it started on, and Otsu's method finds the gap between the two
/// clusters. Null when there is no gap: a stroke wholly on the background
/// has one cluster, and a split in it would cut the background.
double? suggestSnap(
    Uint8List pixels, int width, int height, RemovalStroke stroke) {
  if (stroke.points.isEmpty) return null;

  var shorter = math.min(width, height);
  var radius = math.max(1.0, stroke.radius * shorter);
  var reference = _averageAround(
      pixels,
      width,
      height,
      (stroke.points.first.dx * width).round(),
      (stroke.points.first.dy * height).round(),
      math.max(1, radius ~/ 3));

  // How many pixels sit at each distance from that colour, in 256 steps up
  // to the RGB diagonal.
  var counts = List<int>.filled(256, 0);
  var total = 0;

  for (var at in _alongPath([
    for (var point in stroke.points)
      Offset(point.dx * width, point.dy * height),
  ], math.max(1.0, radius / 3))) {
    var left = math.max(0, (at.dx - radius).floor());
    var right = math.min(width - 1, (at.dx + radius).ceil());
    var top = math.max(0, (at.dy - radius).floor());
    var bottom = math.min(height - 1, (at.dy + radius).ceil());

    // Every third pixel: enough for a histogram, and the user is waiting.
    for (var y = top; y <= bottom; y += 3) {
      for (var x = left; x <= right; x += 3) {
        var dx = x - at.dx, dy = y - at.dy;
        if (dx * dx + dy * dy > radius * radius) continue;
        var p = (y * width + x) * 4;
        var away = _distance([
          pixels[p].toDouble(),
          pixels[p + 1].toDouble(),
          pixels[p + 2].toDouble()
        ], reference);
        var bin = (away / _rgbDiagonal * 255).round().clamp(0, 255);
        counts[bin]++;
        total++;
      }
    }
  }
  if (total < 32) return null;

  var split = _otsu(counts, total);
  if (split == null) return null;

  // A little past the split, so the blend along an outline falls inside the
  // fading part of the tolerance rather than outside it.
  return ((split + 1.5) / 255).clamp(0.01, 0.6);
}

/// _otsu is the threshold leaving the least variation within each of its
/// two groups, or null when one would be empty.
int? _otsu(List<int> counts, int total) {
  var sum = 0.0;
  for (var i = 0; i < counts.length; i++) {
    sum += i * counts[i];
  }

  var belowWeight = 0, best = -1.0;
  var belowSum = 0.0;
  // With two flat colours every threshold between is as good, and the first
  // sits on the background, so the middle of the best run is used.
  int? first, last;

  for (var i = 0; i < counts.length; i++) {
    belowWeight += counts[i];
    if (belowWeight == 0) continue;
    var aboveWeight = total - belowWeight;
    if (aboveWeight == 0) break;

    belowSum += i * counts[i];
    var belowMean = belowSum / belowWeight;
    var aboveMean = (sum - belowSum) / aboveWeight;
    var between = belowWeight *
        aboveWeight *
        (belowMean - aboveMean) *
        (belowMean - aboveMean);
    if (between > best) {
      best = between;
      first = i;
      last = i;
    } else if (between == best) {
      last = i;
    }
  }

  // One cluster (a stroke drawn wholly on one thing) has no useful split.
  if (first == null || last == null || best <= 0) return null;
  return (first + last) ~/ 2;
}

/// _strokeCoverage is how strongly a stroke touches each pixel, 0 to 255: the
/// most any dab reaches it, not the sum, since blending dab by dab drives
/// overlaps to the target and collapses the feathered rim.
Uint8List _strokeCoverage(
    Uint8List pixels, int width, int height, RemovalStroke stroke) {
  var cover = Uint8List(width * height);
  if (stroke.points.isEmpty) return cover;

  var shorter = math.min(width, height);
  var radius = math.max(1.0, stroke.radius * shorter);

  // What the stroke is clinging *to*, sampled once where it began: sampled
  // per dab it would re-learn the subject as soon as it crossed onto it.
  var reference = stroke.snap > 0
      ? _averageAround(
          pixels,
          width,
          height,
          (stroke.points.first.dx * width).round(),
          (stroke.points.first.dy * height).round(),
          math.max(1, radius ~/ 3))
      : null;
  var tolerance = stroke.snap * _rgbDiagonal;

  // A dab every third of a radius travelled, not one per reported point:
  // a drag reports hundreds, and each dab floods its own square.
  var spacing = math.max(1.0, radius / 3);
  var path = [
    for (var point in stroke.points)
      Offset(point.dx * width, point.dy * height),
  ];

  for (var at in _alongPath(path, spacing)) {
    // The reference drifts with the background (a sky shading across), but
    // only towards colours within tolerance, never onto the subject.
    if (reference != null) {
      var here = _averageAround(pixels, width, height, at.dx.round(),
          at.dy.round(), math.max(1, radius ~/ 6));
      if (_distance(here, reference) <= tolerance) {
        reference = [
          reference[0] * 0.85 + here[0] * 0.15,
          reference[1] * 0.85 + here[1] * 0.15,
          reference[2] * 0.85 + here[2] * 0.15,
        ];
      }
    }

    _dab(cover, pixels, width, height, at, radius, stroke, reference);
  }
  return cover;
}

/// _strokeEffect is everything a stroke reaches, 0 to 255, for preview and
/// picture: [_strokeCoverage], plus, for a fill, what the border can reach.
Uint8List _strokeEffect(
    Uint8List pixels, int width, int height, RemovalStroke stroke) {
  var cover = _strokeCoverage(pixels, width, height, stroke);
  if (!stroke.fill) return cover;

  // A boundary is all or nothing, however soft the brush, or half-removed
  // pixels stay inside the line; softness goes on the finished cut below.
  for (var i = 0; i < cover.length; i++) {
    if (cover[i] != 0) cover[i] = 255;
  }

  // Everything reachable from the border without crossing the line. A line
  // that does not quite close leaks visibly, which can be seen and undone.
  var reached = Uint8List(width * height);
  var stack = <int>[];

  void seed(int index) {
    if (index < 0 || index >= reached.length) return;
    if (reached[index] != 0 || cover[index] != 0) return;
    stack.add(index);
  }

  for (var x = 0; x < width; x++) {
    seed(x);
    seed((height - 1) * width + x);
  }
  for (var y = 0; y < height; y++) {
    seed(y * width);
    seed(y * width + width - 1);
  }

  while (stack.isNotEmpty) {
    var index = stack.removeLast();
    if (index < 0 || index >= reached.length) continue;
    if (reached[index] != 0 || cover[index] != 0) continue;
    reached[index] = 255;

    var x = index % width, y = index ~/ width;
    if (x > 0) stack.add(index - 1);
    if (x < width - 1) stack.add(index + 1);
    if (y > 0) stack.add(index - width);
    if (y < height - 1) stack.add(index + width);
  }

  // Inside out for fillInside: the hole is all the outside could not reach.
  if (stroke.fillInside) {
    for (var i = 0; i < reached.length; i++) {
      reached[i] = reached[i] == 0 ? 255 : 0;
    }
  }

  // The line goes with the side being taken, so the cut lands on it.
  for (var i = 0; i < reached.length; i++) {
    if (cover[i] > reached[i]) reached[i] = cover[i];
  }

  // Softened by hardness, independent of the brush's size: the boundary's
  // thickness and the cut's softness are separate.
  var feather = ((1 - stroke.hardness.clamp(0.0, 1.0)) * _cutFeather).round();
  return feather <= 0 ? reached : _blur(reached, width, height, feather);
}

/// _cutFeather is how far the softest cut edge reaches, in working-size
/// pixels, counting both sides of the line.
const int _cutFeather = 12;

/// _blur is a box blur of running sums run twice, close to a smooth
/// falloff. Each pass is half of [reach], so the two together reach it.
Uint8List _blur(Uint8List mask, int width, int height, int reach) {
  var radius = (reach ~/ 2).clamp(1, reach);
  var out = mask;
  for (var pass = 0; pass < 2; pass++) {
    out = _blurAxis(out, width, height, radius, true);
    out = _blurAxis(out, width, height, radius, false);
  }
  return out;
}

Uint8List _blurAxis(
    Uint8List mask, int width, int height, int radius, bool horizontal) {
  var out = Uint8List(mask.length);
  var span = radius * 2 + 1;
  var outer = horizontal ? height : width;
  var inner = horizontal ? width : height;

  for (var o = 0; o < outer; o++) {
    int at(int i) => horizontal ? o * width + i : i * width + o;

    var sum = 0;
    // Off the edge counts as the edge pixel, so a border mask is not dimmed.
    for (var i = -radius; i <= radius; i++) {
      sum += mask[at(i.clamp(0, inner - 1))];
    }
    for (var i = 0; i < inner; i++) {
      out[at(i)] = sum ~/ span;
      sum -= mask[at((i - radius).clamp(0, inner - 1))];
      sum += mask[at((i + radius + 1).clamp(0, inner - 1))];
    }
  }
  return out;
}

/// _paintStrokes rubs the brush's marks into the alpha channel.
void _paintStrokes(
    Uint8List pixels, int width, int height, List<RemovalStroke> strokes) {
  for (var stroke in strokes) {
    var effect = _strokeEffect(pixels, width, height, stroke);
    var target = stroke.keep ? 255.0 : 0.0;
    for (var i = 0; i < effect.length; i++) {
      var strength = effect[i];
      if (strength == 0) continue;
      var p = i * 4 + 3;
      var now = pixels[p].toDouble();
      pixels[p] =
          (now + (target - now) * (strength / 255)).round().clamp(0, 255);
    }
  }
}

/// _alongPath is a point every [spacing] of distance travelled, starting at
/// the beginning and always including the end.
List<Offset> _alongPath(List<Offset> path, double spacing) {
  if (path.isEmpty) return const [];
  if (path.length == 1) return [path.first];

  var out = <Offset>[path.first];

  // How far to the next dab, carried across segment joins: a drag is many
  // tiny segments, and spacing each alone would dab every point.
  var until = spacing;

  for (var i = 1; i < path.length; i++) {
    var from = path[i - 1], to = path[i];
    var span = (to - from).distance;
    if (span <= 0) continue;

    var walked = 0.0;
    while (walked + until <= span) {
      walked += until;
      out.add(Offset.lerp(from, to, walked / span)!);
      until = spacing;
    }
    until -= span - walked;
  }

  // Always the end, so a stroke finishes where the pointer finished.
  if (out.last != path.last) out.add(path.last);
  return out;
}

/// _averageAround is a small patch's mean colour, steadier against noise.
List<double> _averageAround(
    Uint8List pixels, int width, int height, int cx, int cy, int radius) {
  var r = 0.0, g = 0.0, b = 0.0, seen = 0;
  for (var y = math.max(0, cy - radius);
      y <= math.min(height - 1, cy + radius);
      y++) {
    for (var x = math.max(0, cx - radius);
        x <= math.min(width - 1, cx + radius);
        x++) {
      var p = (y * width + x) * 4;
      r += pixels[p];
      g += pixels[p + 1];
      b += pixels[p + 2];
      seen++;
    }
  }
  if (seen == 0) return [0, 0, 0];
  return [r / seen, g / seen, b / seen];
}

double _distance(List<double> a, List<double> b) {
  var dr = a[0] - b[0], dg = a[1] - b[1], db = a[2] - b[2];
  return math.sqrt(dr * dr + dg * dg + db * db);
}

/// _reachable is how strongly each pixel of a dab's disc belongs to what
/// the stroke clings to, 0 to 255. A strength, not yes or no: outline pixels
/// blend subject and background, so all-or-nothing leaves a fringe. The
/// flood stays inside the disc, so it costs what the brush costs.
Uint8List _reachable(
    Uint8List pixels,
    int width,
    int left,
    int right,
    int top,
    int bottom,
    int centreX,
    int centreY,
    double snap,
    double radius,
    List<double> reference) {
  var boxWidth = right - left + 1;
  var boxHeight = bottom - top + 1;
  var out = Uint8List(boxWidth * boxHeight);
  var seen = Uint8List(boxWidth * boxHeight);
  var tolerance = snap * _rgbDiagonal;
  // Within this is wholly background; between here and the tolerance it fades.
  var solid = tolerance * 0.6;
  var fade = math.max(0.001, tolerance - solid);

  var stack = <int>[(centreY - top) * boxWidth + (centreX - left)];

  while (stack.isNotEmpty) {
    var local = stack.removeLast();
    if (local < 0 || local >= out.length || seen[local] != 0) continue;
    var lx = local % boxWidth, ly = local ~/ boxWidth;
    var x = left + lx, y = top + ly;

    var dx = x - centreX, dy = y - centreY;
    if (math.sqrt(dx * dx + dy * dy) > radius) continue;

    // Against what the stroke set out to remove (see [_strokeCoverage]).
    var p = (y * width + x) * 4;
    var dr = pixels[p] - reference[0];
    var dg = pixels[p + 1] - reference[1];
    var db = pixels[p + 2] - reference[2];
    var away = math.sqrt(dr * dr + dg * dg + db * db);
    if (away > tolerance) continue;

    seen[local] = 1;
    out[local] = (away <= solid ? 255 : (255 * (tolerance - away) / fade))
        .round()
        .clamp(0, 255);

    if (lx > 0) stack.add(local - 1);
    if (lx < boxWidth - 1) stack.add(local + 1);
    if (ly > 0) stack.add(local - boxWidth);
    if (ly < boxHeight - 1) stack.add(local + boxWidth);
  }
  return out;
}

/// _dab is one press of the brush, recorded into [cover] rather than
/// applied. It fades towards its rim by [RemovalStroke.hardness], and with
/// [RemovalStroke.snap] spreads only through pixels like [reference], so
/// brushing along a shoulder takes the sky and stops at the coat.
void _dab(Uint8List cover, Uint8List pixels, int width, int height, Offset at,
    double radius, RemovalStroke stroke, List<double>? reference) {
  var left = math.max(0, (at.dx - radius).floor());
  var right = math.min(width - 1, (at.dx + radius).ceil());
  var top = math.max(0, (at.dy - radius).floor());
  var bottom = math.min(height - 1, (at.dy + radius).ceil());
  if (right < left || bottom < top) return;

  var centreX = at.dx.round().clamp(0, width - 1);
  var centreY = at.dy.round().clamp(0, height - 1);
  var reachable = stroke.snap > 0 && reference != null
      ? _reachable(pixels, width, left, right, top, bottom, centreX, centreY,
          stroke.snap, radius, reference)
      : null;

  // Everything within this is fully affected; beyond it the dab fades out.
  var solid = radius * stroke.hardness.clamp(0.0, 1.0);
  var fade = math.max(0.001, radius - solid);

  for (var y = top; y <= bottom; y++) {
    for (var x = left; x <= right; x++) {
      var dx = x - at.dx, dy = y - at.dy;
      var distance = math.sqrt(dx * dx + dy * dy);
      if (distance > radius) continue;

      var index = y * width + x;
      var cling = 1.0;
      if (reachable != null) {
        cling = reachable[(y - top) * (right - left + 1) + (x - left)] / 255;
        if (cling <= 0) continue;
      }

      var strength =
          (distance <= solid ? 1.0 : (radius - distance) / fade) * cling;
      if (strength <= 0) continue;

      var value = (strength * 255).round().clamp(0, 255);
      if (value > cover[index]) cover[index] = value;
    }
  }
}

void _chromaKey(Uint8List pixels, BackgroundRemoval removal) {
  var kr = removal.keyColor.r * 255;
  var kg = removal.keyColor.g * 255;
  var kb = removal.keyColor.b * 255;

  for (var i = 0; i < pixels.length; i += 4) {
    var dr = pixels[i] - kr;
    var dg = pixels[i + 1] - kg;
    var db = pixels[i + 2] - kb;
    var d = math.sqrt(dr * dr + dg * dg + db * db) / _rgbDiagonal;
    var alpha =
        _alphaFor(d, removal.tolerance, removal.softness, pixels[i + 3]);
    pixels[i + 3] = removal.invert ? pixels[i + 3] - alpha : alpha;
  }
}

/// _luminance removes all brighter (or, inverted, darker) than a threshold.
void _luminance(Uint8List pixels, BackgroundRemoval removal) {
  for (var i = 0; i < pixels.length; i += 4) {
    var l =
        (pixels[i] * 0.2126 + pixels[i + 1] * 0.7152 + pixels[i + 2] * 0.0722) /
            255;
    // How far past the threshold, positive when it should go, negated into
    // a distance for the same [_alphaFor] ramp as a colour key.
    var over = removal.invert ? removal.threshold - l : l - removal.threshold;
    pixels[i + 3] = _alphaFor(-over, 0, removal.softness, pixels[i + 3]);
  }
}

/// _cornerFlood removes the connected region touching the picture's edges,
/// walking in from the border and stopping where the picture changes
/// suddenly, not where colour stops matching one reference: a background is
/// usually smooth, a subject crisp, and bokeh to near-black matches no one
/// colour. [BackgroundRemoval.edge] is the step allowed between neighbours;
/// [BackgroundRemoval.tolerance] a drift budget from the seed, so a gradual
/// ramp cannot creep through. A stack, since recursion would overflow.
void _cornerFlood(
    Uint8List pixels, int width, int height, BackgroundRemoval removal) {
  var count = width * height;
  var seen = Uint8List(count);
  var removed = Uint8List(count);
  var step = math.max(removal.edge, 0.002) * _rgbDiagonal;
  var budget = math.max(removal.tolerance, removal.edge) * _rgbDiagonal;

  double distance(int a, int b) {
    var p = a * 4, q = b * 4;
    var dr = pixels[p] - pixels[q];
    var dg = pixels[p + 1] - pixels[q + 1];
    var db = pixels[p + 2] - pixels[q + 2];
    return math.sqrt(dr * dr + dg * dg + db * db);
  }

  // Each entry is three ints: the pixel, the pixel it was reached from (for
  // the local step) and the chain's seed (for the drift budget).
  var stack = <int>[];
  void push(int index, int from, int seed) {
    stack
      ..add(index)
      ..add(from)
      ..add(seed);
  }

  // Seeded from every edge pixel, not the four corners, so a subject
  // touching one corner does not hide the rest of the background.
  for (var x = 0; x < width; x++) {
    push(x, x, x);
    var bottom = (height - 1) * width + x;
    push(bottom, bottom, bottom);
  }
  for (var y = 0; y < height; y++) {
    push(y * width, y * width, y * width);
    var right = y * width + width - 1;
    push(right, right, right);
  }

  while (stack.isNotEmpty) {
    var seed = stack.removeLast();
    var from = stack.removeLast();
    var index = stack.removeLast();
    if (index < 0 || index >= count || seen[index] != 0) continue;

    // A big step from the pixel this was reached through is an edge.
    if (index != from && distance(index, from) > step) continue;
    // And no further from where this chain started than the budget allows.
    if (distance(index, seed) > budget) continue;

    // Marked only once accepted: a pixel rejected from one neighbour may still
    // be reached from another; marking on sight leaves a halo when inverted.
    seen[index] = 1;
    removed[index] = 1;
    pixels[index * 4 + 3] = 0;

    var x = index % width, y = index ~/ width;
    if (x > 0) push(index - 1, index, seed);
    if (x < width - 1) push(index + 1, index, seed);
    if (y > 0) push(index - width, index, seed);
    if (y < height - 1) push(index + width, index, seed);
  }

  if (removal.invert) {
    for (var i = 0; i < count; i++) {
      pixels[i * 4 + 3] = removed[i] != 0 ? 255 : 0;
    }
  }

  if (removal.softness > 0) _featherAlpha(pixels, width, height, removal);
}

/// _learn removes the background by comparing it with the subject, from marks
/// drawn on each, for photographs no threshold separates. It collects the
/// colours under each set of marks at five bits a channel, classifies each of
/// the 32768 colours once ([_classify]), then floods from the background marks
/// and the border through pixels the table calls background. So a subject
/// colour also in the background is removed only where background-looking
/// pixels connect to it, and a subject mark blocks the way.
void _learn(
    Uint8List pixels, int width, int height, BackgroundRemoval removal) {
  var background = _paletteOf(pixels, width, height, removal.backgroundHints);
  var subject = _paletteOf(pixels, width, height, removal.subjectHints);
  // Nothing to compare until both kinds of mark exist; a guess would remove
  // something arbitrary the moment the mode was chosen.
  if (background.isEmpty || subject.isEmpty) return;

  var table = _classify(background, subject, removal.tolerance);

  var count = width * height;
  var seen = Uint8List(count);
  var removed = Uint8List(count);
  var stack = <int>[];

  // A subject mark is a barrier: whatever is under it is kept, and the flood
  // cannot pass through it to reach what is behind.
  var blocked = Uint8List(count);
  _markPixels(blocked, width, height, removal.subjectHints, 1);

  void seed(int index) {
    if (index < 0 || index >= count || blocked[index] != 0) return;
    stack.add(index);
  }

  // From the marks themselves, which are background by definition...
  var marked = Uint8List(count);
  _markPixels(marked, width, height, removal.backgroundHints, 1);
  for (var i = 0; i < count; i++) {
    if (marked[i] != 0) seed(i);
  }
  // ...and from the border, so the user need not trace all four sides.
  for (var x = 0; x < width; x++) {
    seed(x);
    seed((height - 1) * width + x);
  }
  for (var y = 0; y < height; y++) {
    seed(y * width);
    seed(y * width + width - 1);
  }

  while (stack.isNotEmpty) {
    var index = stack.removeLast();
    if (index < 0 || index >= count || seen[index] != 0) continue;
    if (blocked[index] != 0) continue;
    seen[index] = 1;

    // A background mark is taken on trust; others must look it to the table.
    if (marked[index] == 0 && table[_bin(pixels, index)] == 0) continue;

    removed[index] = 1;
    pixels[index * 4 + 3] = 0;

    var x = index % width, y = index ~/ width;
    if (x > 0) stack.add(index - 1);
    if (x < width - 1) stack.add(index + 1);
    if (y > 0) stack.add(index - width);
    if (y < height - 1) stack.add(index + width);
  }

  if (removal.invert) {
    for (var i = 0; i < count; i++) {
      pixels[i * 4 + 3] = removed[i] != 0 ? 255 : 0;
    }
  }

  if (removal.softness > 0) _featherAlpha(pixels, width, height, removal);
}

/// _bin is a pixel's colour reduced to five bits a channel.
int _bin(Uint8List pixels, int index) {
  var p = index * 4;
  return ((pixels[p] >> 3) << 10) |
      ((pixels[p + 1] >> 3) << 5) |
      (pixels[p + 2] >> 3);
}

/// _paletteOf is the set of coarse colours found under [marks].
Set<int> _paletteOf(
    Uint8List pixels, int width, int height, Iterable<RemovalStroke> marks) {
  var found = Uint8List(32768);
  var canvas = Uint8List(width * height);
  _markPixels(canvas, width, height, marks, 1);
  for (var i = 0; i < canvas.length; i++) {
    if (canvas[i] != 0) found[_bin(pixels, i)] = 1;
  }
  var out = <int>{};
  for (var i = 0; i < found.length; i++) {
    if (found[i] != 0) out.add(i);
  }
  return out;
}

/// _classify decides for every colour whether it is background or subject: once
/// per colour, not per pixel, so the cost does not grow with the picture.
/// [bias] shifts the boundary: a half is even, higher takes more as background.
Uint8List _classify(Set<int> background, Set<int> subject, double bias) {
  var table = Uint8List(32768);
  var backgroundList = background.toList();
  var subjectList = subject.toList();
  var lean = 0.5 + bias.clamp(0.0, 1.0);

  double nearest(List<int> palette, int r, int g, int b) {
    var best = double.infinity;
    for (var colour in palette) {
      var dr = r - ((colour >> 10) & 31);
      var dg = g - ((colour >> 5) & 31);
      var db = b - (colour & 31);
      var d = (dr * dr + dg * dg + db * db).toDouble();
      if (d < best) best = d;
    }
    return math.sqrt(best);
  }

  for (var i = 0; i < table.length; i++) {
    var r = (i >> 10) & 31, g = (i >> 5) & 31, b = i & 31;
    var toBackground = nearest(backgroundList, r, g, b);
    var toSubject = nearest(subjectList, r, g, b);
    table[i] = toBackground < toSubject * lean ? 1 : 0;
  }
  return table;
}

/// _markPixels rasterises brush marks into a per-pixel flag.
void _markPixels(Uint8List into, int width, int height,
    Iterable<RemovalStroke> marks, int value) {
  var shorter = math.min(width, height);
  for (var mark in marks) {
    var radius = math.max(1.0, mark.radius * shorter);
    for (var i = 0; i < mark.points.length; i++) {
      var from = Offset(mark.points[i].dx * width, mark.points[i].dy * height);
      var to = i + 1 < mark.points.length
          ? Offset(
              mark.points[i + 1].dx * width, mark.points[i + 1].dy * height)
          : from;
      var span = (to - from).distance;
      var steps = math.max(1, (span / (radius / 2)).ceil());
      for (var step = 0; step <= steps; step++) {
        var at = Offset.lerp(from, to, step / steps)!;
        var left = math.max(0, (at.dx - radius).floor());
        var right = math.min(width - 1, (at.dx + radius).ceil());
        var top = math.max(0, (at.dy - radius).floor());
        var bottom = math.min(height - 1, (at.dy + radius).ceil());
        var squared = radius * radius;
        for (var y = top; y <= bottom; y++) {
          for (var x = left; x <= right; x++) {
            var dx = x - at.dx, dy = y - at.dy;
            if (dx * dx + dy * dy > squared) continue;
            into[y * width + x] = value;
          }
        }
      }
    }
  }
}

/// _featherAlpha softens the edge a flood left, a staircase on hair: alpha
/// averaged over a small neighbourhood only where neighbours disagree, so
/// the inside of the subject and of the hole are left alone.
void _featherAlpha(
    Uint8List pixels, int width, int height, BackgroundRemoval removal) {
  var radius = (removal.softness * 3).round().clamp(1, 6);
  var count = width * height;
  var alpha = Uint8List(count);
  for (var i = 0; i < count; i++) {
    alpha[i] = pixels[i * 4 + 3];
  }

  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      var index = y * width + x;
      var here = alpha[index];

      var total = 0;
      var seen = 0;
      var mixed = false;
      for (var dy = -radius; dy <= radius; dy++) {
        var ny = y + dy;
        if (ny < 0 || ny >= height) continue;
        for (var dx = -radius; dx <= radius; dx++) {
          var nx = x + dx;
          if (nx < 0 || nx >= width) continue;
          var value = alpha[ny * width + nx];
          if (value != here) mixed = true;
          total += value;
          seen++;
        }
      }
      // Nothing to soften: every neighbour agrees.
      if (!mixed || seen == 0) continue;
      pixels[index * 4 + 3] = (total / seen).round().clamp(0, 255);
    }
  }
}
