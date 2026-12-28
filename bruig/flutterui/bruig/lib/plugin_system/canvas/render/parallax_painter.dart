import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/parallax_scenery.dart';
import 'package:bruig/plugin_system/canvas/render/procedural/generators.dart';
import 'package:bruig/plugin_system/canvas/render/raster_cache.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:flutter/foundation.dart' show setEquals, visibleForTesting;
import 'package:flutter/painting.dart';

// parallax_painter.dart draws parallax scenery: each layer moved by the
// camera times its scroll scale plus its own drift, and tiled where it
// repeats. Drawn scenery has no seam: a ridge is a sum of sines with whole
// waves per tile, and trees, buildings and clouds are drawn again a tile
// along, so one over the edge is completed by the next tile's copy.

/// paintParallax draws [p] as it is on [frame] of its carrier's [track],
/// filling [box]. [loopFrames] (see parallaxLoopFrames) lets a layer's
/// drift loop with the timeline.
void paintParallax(ui.Canvas canvas, Rect box, ParallaxScenery p, int frame,
    {ElementTrack? track,
    double frameRate = 30,
    CanvasImageSource? images,
    int? loopFrames}) {
  if (box.isEmpty) return;
  var camera = p.cameraAt(track, frame);
  var time = frame / (frameRate <= 0 ? 1 : frameRate);
  var used = <_TileKey>{};
  canvas.save();
  canvas.clipRect(box);
  for (var layer in p.layers) {
    if (!layer.shown) continue;
    _paintLayer(
        canvas, box, layer, camera, time, frameRate, images, loopFrames, used);
  }
  canvas.restore();
  if (used.isNotEmpty) {
    _keepTiles(
        (box.width.round(), box.height.round(), Object.hashAll(p.layers)),
        used);
  }
}

/// parallaxLoopFrames is how many frames [doc]'s timeline goes round in:
/// from an endless Loop back's target to its frame, or else the whole
/// timeline.
int parallaxLoopFrames(CanvasDocument doc) {
  for (var a in doc.actions) {
    if (a.kind == TimelineActionKind.loop &&
        a.repeats == 0 &&
        a.frame > a.target) {
      return a.frame - a.target;
    }
  }
  return math.max(1, doc.frames);
}

/// loopedDrift is [speed] (design units a second) rounded to the nearest
/// whole number of [tile]s per [loopFrames] at [frameRate], and never to
/// none where it drifts at all. Public for its tests, as are layerShift,
/// layerZoom and ridge: the scenery's arithmetic, checked without drawing.
@visibleForTesting
double loopedDrift(
    double speed, double tile, int loopFrames, double frameRate) {
  if (speed == 0 || tile <= 0 || loopFrames <= 0 || frameRate <= 0) {
    return speed;
  }
  var seconds = loopFrames / frameRate;
  var k = (speed * seconds / tile).round();
  if (k == 0) k = speed > 0 ? 1 : -1;
  return k * tile / seconds;
}

/// layerShift is how far [layer] has moved from where it starts: the camera
/// times its scroll scale, against the camera, and its own drift (or
/// [drift], design units a second) by [time].
@visibleForTesting
Offset layerShift(ParallaxLayer layer, ParallaxCamera camera, double time,
    {Offset? drift}) {
  var (ax, ay) =
      drift == null ? (layer.autoX, layer.autoY) : (drift.dx, drift.dy);
  return Offset(-camera.x * layer.scrollX + ax * time + layer.offset.dx,
      -camera.y * layer.scrollY + ay * time + layer.offset.dy);
}

/// layerZoom is how much nearer [layer] looks for the camera's zoom: the
/// sky not at all, the ground by all of it.
@visibleForTesting
double layerZoom(ParallaxLayer layer, ParallaxCamera camera) => math.max(
    0.05,
    1 +
        (camera.zoom - 1) *
            math.max(layer.scrollX, layer.scrollY).clamp(0.0, 4.0));

/// _tileSize is one tile of [layer] in a page of [box]: a page across, by
/// its size; a picture as wide as its shape makes it.
Size _tileSize(ParallaxLayer layer, Rect box, ui.Image? picture) {
  var h = box.height * layer.size;
  if (picture != null && picture.height > 0) {
    return Size(h * picture.width / picture.height, h);
  }
  return Size(box.width * layer.size, h);
}

void _paintLayer(
    ui.Canvas canvas,
    Rect box,
    ParallaxLayer layer,
    ParallaxCamera camera,
    double time,
    double frameRate,
    CanvasImageSource? images,
    int? loopFrames,
    Set<_TileKey> used) {
  var picture = layer.kind == SceneryKind.picture && layer.assetId.isNotEmpty
      ? images?.resolve(layer.assetId, const BackgroundRemoval())
      : null;
  if (layer.kind == SceneryKind.picture && picture == null) return;
  var tile = _tileSize(layer, box, picture);
  if (tile.width < 1 || tile.height < 1) return;
  var drift = layer.loopDrift && loopFrames != null
      ? _loopedDrifts(layer, tile, loopFrames, frameRate)
      : null;
  var zoom = layerZoom(layer, camera);
  // Where its first tile is, before anything moves it.
  var top = switch (layer.anchor) {
    LayerAnchor.bottom => box.bottom - tile.height,
    LayerAnchor.top => box.top,
    LayerAnchor.fill => box.top,
  };
  var first =
      Offset(box.left, top) + layerShift(layer, camera, time, drift: drift) &
          tile;
  var tiles = _tileRange(layer, box, first, zoom);
  if (tiles == null) return;

  if (layer.opacity < 0.999) {
    canvas.saveLayer(
        box, Paint()..color = Color.fromRGBO(255, 255, 255, layer.opacity));
  } else {
    canvas.save();
  }
  var c = box.center;
  canvas.translate(c.dx, c.dy);
  canvas.scale(zoom);
  canvas.translate(-c.dx, -c.dy);
  switch (layer.kind) {
    case SceneryKind.picture:
      _drawTiled(canvas, picture!, first, tiles, FilterQuality.medium);
    case SceneryKind.pattern:
      _paintPattern(canvas, first, tiles, layer, time, frameRate, images, used);
    default:
      var drawn = _sceneryOf(layer, tile);
      for (var j = tiles.top; j <= tiles.bottom; j++) {
        for (var i = tiles.left; i <= tiles.right; i++) {
          _drawTile(canvas, drawn,
              first.topLeft + Offset(i * tile.width, j * tile.height));
        }
      }
  }
  canvas.restore();
}

/// _loopedDrifts is [layer]'s drift evened out to a whole number of tiles
/// per timeline loop, on the axes it repeats on: not held to a drift's
/// range, which a short loop of long tiles passes.
Offset _loopedDrifts(
        ParallaxLayer layer, Size tile, int loopFrames, double frameRate) =>
    Offset(
        layer.repeatX
            ? loopedDrift(layer.autoX, tile.width, loopFrames, frameRate)
            : layer.autoX,
        layer.repeatY
            ? loopedDrift(layer.autoY, tile.height, loopFrames, frameRate)
            : layer.autoY);

/// _Tiles are the first and last tile of a layer seen, across and down,
/// counted from its first.
typedef _Tiles = ({int left, int right, int top, int bottom});

/// _tileRange is which tiles of a layer whose first tile is [first] are
/// seen in [box] at [zoom]: null where a number has overflowed, which would
/// throw at the floor, or where they would be more than a few thousand
/// however small: the layer is then not drawn.
_Tiles? _tileRange(ParallaxLayer layer, Rect box, Rect first, double zoom) {
  // The part of the layer that is seen, which the zoom grows or shrinks.
  var seen = Rect.fromCenter(
      center: box.center, width: box.width / zoom, height: box.height / zoom);
  (int, int)? range(
      double from, double to, double start, double step, bool repeat) {
    if (!start.isFinite || !step.isFinite) return null;
    return repeat
        ? (((from - start) / step).floor() - 1, ((to - start) / step).ceil())
        : (0, 0);
  }

  var xs = range(seen.left, seen.right, first.left, first.width, layer.repeatX);
  var ys = range(seen.top, seen.bottom, first.top, first.height, layer.repeatY);
  if (xs == null || ys == null) return null;
  var ((x0, x1), (y0, y1)) = (xs, ys);
  if (x1 - x0 > 400 || y1 - y0 > 400 || (x1 - x0 + 1) * (y1 - y0 + 1) > 4096) {
    return null;
  }
  return (left: x0, right: x1, top: y0, bottom: y1);
}

/// _drawTile is a drawn scenery tile's paths laid down with its corner at
/// [at].
void _drawTile(ui.Canvas canvas, List<(Path, Paint)> drawn, Offset at) {
  canvas.save();
  canvas.translate(at.dx, at.dy);
  for (var (path, paint) in drawn) {
    canvas.drawPath(path, paint);
  }
  canvas.restore();
}

/// _drawTiled lays [image] over [tiles] of [first]'s size. Its edges are
/// not smoothed, so each tile covers the pixels whose middles it holds and
/// two meet with neither gap nor overlap: smoothed, two half-covered
/// pixels let the page show through between them, a seam wherever a
/// tile's edge falls off the pixel grid.
void _drawTiled(ui.Canvas canvas, ui.Image image, Rect first, _Tiles tiles,
    FilterQuality quality) {
  var src =
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
  var paint = Paint()
    ..filterQuality = quality
    ..isAntiAlias = false;
  for (var j = tiles.top; j <= tiles.bottom; j++) {
    for (var i = tiles.left; i <= tiles.right; i++) {
      canvas.drawImageRect(image, src,
          first.shift(Offset(i * first.width, j * first.height)), paint);
    }
  }
}

/// _TileKey is a still pattern tile: the pattern, its pixels across and
/// down, and the detail it was worked out at.
typedef _TileKey = (String, int, int, ProceduralDetail);

/// _patterns are still pattern tiles, made at the pixels they are seen at:
/// a generator is expensive and a repeating layer shows one tile many
/// times. Each page drawn lately ([_pages]) keeps the ones it used; the
/// rest are let go of.
final Map<_TileKey, ui.Image> _patterns = {};

/// _pages are the tiles each page drawn lately used, by its box and its
/// layers, the latest last: the canvas, and every layer's own picture in
/// the panel beside it, with a few to spare.
final Map<(int, int, int), Set<_TileKey>> _pages = {};
const _pagesKept = maxParallaxLayers + 4;

/// _keepTiles is [used] kept as what [page] draws, and any tile no page
/// kept draws let go of: least lately used pages first.
void _keepTiles((int, int, int) page, Set<_TileKey> used) {
  var was = _pages.remove(page);
  _pages[page] = used;
  if (was != null && setEquals(was, used)) return;
  while (_pages.length > _pagesKept) {
    _pages.remove(_pages.keys.first);
  }
  var wanted = {for (var tiles in _pages.values) ...tiles};
  _patterns.removeWhere((key, image) {
    if (wanted.contains(key)) return false;
    image.dispose();
    return true;
  });
}

/// clearParallaxPatterns lets go of the layers' pattern tiles and drawn
/// paths kept: see clearRenderCaches.
void clearParallaxPatterns() {
  for (var image in _patterns.values) {
    image.dispose();
  }
  _patterns.clear();
  _pages.clear();
  _drawn.clear();
}

/// _pixelsPerUnit is how many pixels a unit of [canvas] is seen across, up
/// to the next quarter of a doubling, so that a slow zoom makes a tile
/// again only now and then and never shows it softer than it is.
double _pixelsPerUnit(ui.Canvas canvas) {
  var exact = ProceduralDetail.drawn.exporting
      ? canvasScaleOf(canvas)
      : deviceScaleOf(canvas);
  if (!(exact > 0) || !exact.isFinite) return 1;
  return math
      .pow(2, (math.log(exact) / math.ln2 * 4 - 1e-9).ceil() / 4)
      .toDouble();
}

/// _paintPattern lays a pattern layer's tile over [tiles]. A still one is
/// made once at the pixels it is seen at and kept (see [_patterns]); a
/// moving one is made once a frame and let go of.
void _paintPattern(
    ui.Canvas canvas,
    Rect first,
    _Tiles tiles,
    ParallaxLayer layer,
    double time,
    double frameRate,
    CanvasImageSource? images,
    Set<_TileKey> used) {
  var (w, h) = rasterSize(first.size, _pixelsPerUnit(canvas));
  ui.Image make({double time = 0, double frameRate = 0}) {
    var rec = ui.PictureRecorder();
    paintProcedural(ui.Canvas(rec)..scale(w / first.width, h / first.height),
        Offset.zero & first.size, layer.spec,
        time: time, frameRate: frameRate, images: images);
    // The recording is let go of once the picture is made from it.
    var recorded = rec.endRecording();
    var image = recorded.toImageSync(w, h);
    recorded.dispose();
    return image;
  }

  if (layer.spec.isMoving) {
    var image = make(time: time, frameRate: frameRate);
    _drawTiled(canvas, image, first, tiles, FilterQuality.low);
    image.dispose();
    return;
  }
  var key = (layer.spec.identity, w, h, ProceduralDetail.drawn);
  used.add(key);
  _drawTiled(
      canvas, _patterns[key] ??= make(), first, tiles, FilterQuality.low);
}

/// _drawn are drawn scenery tiles, by layer and size; only the camera's
/// move changes from frame to frame, so the paths are kept.
final Map<(String, int, int), List<(Path, Paint)>> _drawn = {};

/// _shapeKeys is a layer's look written out once per look rather than for
/// every tile of every frame (looks are immutable).
final Expando<String> _shapeKeys = Expando();

List<(Path, Paint)> _sceneryOf(ParallaxLayer layer, Size tile) {
  var shape = _shapeKeys[layer] ??= layer
      .copyWith(
          scrollX: 0,
          scrollY: 0,
          autoX: 0,
          autoY: 0,
          offset: Offset.zero,
          opacity: 1)
      .identity;
  var key = (shape, tile.width.round(), tile.height.round());
  var hit = _drawn[key];
  if (hit != null) return hit;
  var made = _scenery(layer, tile);
  if (_drawn.length >= 48) _drawn.remove(_drawn.keys.first);
  return _drawn[key] = made;
}

/// _rand is a number in [0, 1) that is always the same for the same [seed]
/// and [i] -- never Random, which would redraw the hills on every frame.
double _rand(int seed, int i) {
  var h = (seed * 0x9E3779B1 + i * 0x85EBCA77) & 0xFFFFFFFF;
  h ^= h >> 15;
  h = (h * 0x2C1B3C6D) & 0xFFFFFFFF;
  h ^= h >> 12;
  h = (h * 0x297A2D39) & 0xFFFFFFFF;
  h ^= h >> 15;
  return (h & 0xFFFFFF) / 0x1000000;
}

/// ridge is a silhouette's height at [u] across one tile, from 0 to 1, for
/// [layer]: sharp peaks for mountains, rolls for hills. It comes back to
/// where it started at u = 1, which is what makes the tiles join.
@visibleForTesting
double ridge(ParallaxLayer layer, double u) {
  var sharp = layer.kind == SceneryKind.mountains;
  var waves = sharp ? 7 : 4;
  var rough = 0.35 + layer.amount * 0.9;
  var sum = 0.0, most = 0.0;
  for (var k = 1; k <= waves; k++) {
    var a = math.pow(rough / (sharp ? 1.6 : 2.2), k - 1).toDouble() *
        (0.6 + 0.8 * _rand(layer.seed, k));
    var phase = _rand(layer.seed, 100 + k) * math.pi * 2;
    // Upside-down |sin| for mountains: its cusps are the peaks.
    var s = sharp
        ? 1 - (math.sin(math.pi * k * u + phase / 2)).abs()
        : 0.5 + 0.5 * math.sin(2 * math.pi * k * u + phase);
    sum += a * s;
    most += a;
  }
  return most <= 0 ? 0 : sum / most;
}

/// _scenery is [layer] drawn into one tile of [tile] at the origin, as paths
/// with their paints, back to front.
List<(Path, Paint)> _scenery(ParallaxLayer layer, Size tile) =>
    switch (layer.kind) {
      SceneryKind.sky => _sky(layer, tile),
      SceneryKind.clouds => _clouds(layer, tile),
      SceneryKind.mountains || SceneryKind.hills => _ridgeLand(layer, tile),
      SceneryKind.trees => _trees(layer, tile),
      SceneryKind.city => _city(layer, tile),
      SceneryKind.ground => _ground(layer, tile),
      SceneryKind.picture || SceneryKind.pattern => const [],
    };

Paint _fill(Color c) => Paint()
  ..color = c
  ..isAntiAlias = true;

/// _sky is a gradient, with a sun or a moon as big as the amount says; none
/// at nought.
List<(Path, Paint)> _sky(ParallaxLayer layer, Size tile) {
  var w = tile.width, h = tile.height;
  var out = <(Path, Paint)>[
    (
      Path()..addRect(Offset.zero & tile),
      Paint()
        ..shader = ui.Gradient.linear(
            Offset.zero, Offset(0, h), [layer.color, layer.color2]),
    ),
  ];
  if (layer.amount > 0.05) {
    var r = h * 0.07 * layer.amount * 1.6;
    var at = Offset(w * (0.2 + 0.6 * _rand(layer.seed, 1)),
        h * (0.18 + 0.25 * _rand(layer.seed, 2)));
    var glow = Color.lerp(layer.color2, const Color(0xFFFFFFFF), 0.6)!;
    out.add((
      Path()..addOval(Rect.fromCircle(center: at, radius: r * 3)),
      Paint()
        ..shader = ui.Gradient.radial(at, r * 3,
            [glow.withValues(alpha: 0.45), glow.withValues(alpha: 0)]),
    ));
    out.add((
      Path()..addOval(Rect.fromCircle(center: at, radius: r)),
      _fill(glow),
    ));
  }
  return out;
}

List<(Path, Paint)> _clouds(ParallaxLayer layer, Size tile) {
  var w = tile.width, h = tile.height;
  var out = <(Path, Paint)>[];
  var n = 2 + (layer.amount * 9).round();
  for (var i = 0; i < n; i++) {
    var cx = w * (i + _rand(layer.seed, i * 7)) / n;
    var cy = h * (0.16 + 0.3 * _rand(layer.seed, i * 7 + 1));
    var size = h * (0.05 + 0.07 * _rand(layer.seed, i * 7 + 2));
    var puff = Path();
    var puffs = 4 + (_rand(layer.seed, i * 7 + 3) * 3).floor();
    for (var k = 0; k < puffs; k++) {
      var dx = (k - (puffs - 1) / 2) * size * 0.9;
      var r = size * (0.6 + 0.6 * math.sin(math.pi * (k + 0.5) / puffs));
      puff.addOval(
          Rect.fromCircle(center: Offset(cx + dx, cy - r * 0.35), radius: r));
    }
    puff.addRRect(RRect.fromRectAndRadius(
        Rect.fromLTWH(
            cx - size * puffs * 0.5, cy - size * 0.3, size * puffs, size * 0.6),
        Radius.circular(size * 0.3)));
    var b = puff.getBounds();
    out.add((
      puff,
      Paint()
        ..shader = ui.Gradient.linear(
            b.topCenter, b.bottomCenter, [layer.color, layer.color2]),
    ));
  }
  return out;
}

/// _ridgeLand is mountains or hills: normalised so the highest peak is at
/// the layer's Height and the lowest dip a fifth of the way up, whatever
/// the waves summed to.
List<(Path, Paint)> _ridgeLand(ParallaxLayer layer, Size tile) {
  var w = tile.width, h = tile.height;
  var band = h * layer.height;
  var base = h - band;
  const steps = 160;
  var r = [for (var s = 0; s <= steps; s++) ridge(layer, s / steps)];
  var lo = r.reduce(math.min), hi = r.reduce(math.max);
  var span = hi - lo < 1e-9 ? 1.0 : hi - lo;
  var path = Path()..moveTo(0, h);
  for (var s = 0; s <= steps; s++) {
    var t = 0.2 + 0.8 * (r[s] - lo) / span;
    path.lineTo(s / steps * w, base + band * (1 - t));
  }
  path
    ..lineTo(w, h)
    ..close();
  return [
    (
      path,
      Paint()
        ..shader = ui.Gradient.linear(Offset(0, base), Offset(0, h),
            [layer.color2, layer.color], [0, 0.45]),
    ),
  ];
}

/// _trees stand in a strip of ground, so a gap between them is not a hole
/// through to the layer behind.
List<(Path, Paint)> _trees(ParallaxLayer layer, Size tile) {
  var w = tile.width, h = tile.height;
  var band = h * layer.height;
  var foot = band * 0.14;
  var n = 5 + (layer.amount * 28).round();
  var trees = Path();
  for (var i = 0; i < n; i++) {
    var x = w * (i + 0.15 + 0.7 * _rand(layer.seed, i * 5)) / n;
    var tall = band * (0.55 + 0.45 * _rand(layer.seed, i * 5 + 1));
    var wide = tall * (0.32 + 0.12 * _rand(layer.seed, i * 5 + 2));
    var ground = h - foot * 0.5;
    trees.addRect(Rect.fromLTWH(
        x - wide * 0.06, ground - tall * 0.18, wide * 0.12, tall * 0.18));
    for (var tier = 0; tier < 3; tier++) {
      var t0 = ground - tall * (0.15 + tier * 0.25);
      var t1 = ground - tall * (0.55 + tier * 0.15 + (tier == 2 ? 0.15 : 0));
      var half = wide * (0.5 - tier * 0.12);
      trees.addPolygon(
          [Offset(x - half, t0), Offset(x, t1), Offset(x + half, t0)], true);
    }
  }
  return [
    (
      Path()..addRect(Rect.fromLTRB(-1, h - foot, w + 1, h)),
      _fill(layer.color)
    ),
    (trees, _fill(layer.color)),
  ];
}

/// _city is blocks across the tile, a roof that is not flat now and then,
/// and some windows lit.
List<(Path, Paint)> _city(ParallaxLayer layer, Size tile) {
  var w = tile.width, h = tile.height;
  var band = h * layer.height;
  var n = 4 + (layer.amount * 20).round();
  var weights = [for (var i = 0; i < n; i++) 0.5 + _rand(layer.seed, i * 3)];
  var total = weights.fold(0.0, (a, b) => a + b);
  var x = 0.0;
  var blocks = Path();
  var lit = Path();
  for (var i = 0; i < n; i++) {
    var bw = w * weights[i] / total;
    var bh = band * (0.3 + 0.7 * _rand(layer.seed, i * 3 + 1));
    blocks.addRect(Rect.fromLTWH(x, h - bh, bw + 0.5, bh));
    if (_rand(layer.seed, i * 3 + 2) > 0.75) {
      blocks.addRect(Rect.fromLTWH(
          x + bw * 0.4, h - bh - band * 0.06, bw * 0.2, band * 0.06));
    }
    var win = math.max(1.5, bw * 0.08);
    if (bw > win * 4) {
      var cols = ((bw - win) / (win * 2.2)).floor();
      var rows = ((bh - win * 2) / (win * 2.4)).floor();
      for (var cx = 0; cx < cols; cx++) {
        for (var ry = 0; ry < rows; ry++) {
          if (_rand(layer.seed + i, cx * 131 + ry) > 0.45) continue;
          lit.addRect(Rect.fromLTWH(x + win + cx * win * 2.2,
              h - bh + win * 1.5 + ry * win * 2.4, win, win * 1.2));
        }
      }
    }
    x += bw;
  }
  return [(blocks, _fill(layer.color)), (lit, _fill(layer.color2))];
}

List<(Path, Paint)> _ground(ParallaxLayer layer, Size tile) {
  var w = tile.width, h = tile.height;
  var band = h * layer.height;
  var base = h - band;
  var path = Path()..moveTo(0, h);
  const steps = 80;
  for (var s = 0; s <= steps; s++) {
    var u = s / steps;
    var wave = math.sin(2 * math.pi * 3 * u + layer.seed) * 0.5 +
        math.sin(2 * math.pi * 7 * u + layer.seed * 2) * 0.25;
    path.lineTo(u * w, base + band * 0.12 * layer.amount * wave);
  }
  path
    ..lineTo(w, h)
    ..close();
  return [
    (
      path,
      Paint()
        ..shader = ui.Gradient.linear(Offset(0, base), Offset(0, h),
            [layer.color2, layer.color], [0, 0.35]),
    ),
  ];
}
