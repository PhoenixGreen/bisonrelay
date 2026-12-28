import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:bruig/plugin_system/canvas/render/canvas_perf.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_layers.dart';
import 'dart:math' as math;

// raster_cache.dart keeps the pictures a layered picture is drawn through
// (what an adjustment makes of the layers under it, a layer flattened for
// its effects) from one frame to the next. Rasters are kept by name
// (element id, layer id, size class), not by element object: every edit
// makes a new element and undo holds the old ones, so object keys miss on
// every drag frame and pin hundreds of megabytes. A raster is reused only
// while everything it was drawn from is equal; position is not among that,
// so moving a picture keeps them. Held to [rasterBudget], LRU.

/// rasterBudget is how many bytes of pixels the cache holds at most.
const int rasterBudget = 384 << 20;

class _Kept {
  final List<Object?> from;
  final ui.Image image;
  final int bytes;
  _Kept(this.from, this.image) : bytes = image.width * image.height * 4;
}

class RasterCache {
  RasterCache._();
  static final RasterCache instance = RasterCache._();

  /// drafting is set while the canvas is drawn during a gesture: what is
  /// rasterised is drawn no bigger than [_draftSide] across, so a picture
  /// resized from the settings follows the pointer, and drawn again at its
  /// full size the moment the gesture ends. See StageLive.drafting.
  static bool drafting = false;
  static const double _draftSide = 1024;

  final LinkedHashMap<String, _Kept> _kept = LinkedHashMap();
  int _bytes = 0;

  int get bytes => _bytes;
  int get length => _kept.length;

  /// _get is the raster kept as [key], if it was drawn from [from].
  ui.Image? _get(String key, List<Object?> from) {
    var kept = _kept.remove(key);
    if (kept == null) return null;
    if (!_same(kept.from, from)) {
      if (CanvasPerf.on) {
        // Which part of [from] changed, for the perf log.
        var at = -1;
        for (var i = 0; i < math.min(kept.from.length, from.length); i++) {
          if (!identical(kept.from[i], from[i]) && kept.from[i] != from[i]) {
            at = i;
            break;
          }
        }
        CanvasPerf.count("drop $key part $at "
            "${at < 0 ? "length" : from[at].runtimeType}");
      }
      _drop(kept);
      return null;
    }
    _kept[key] = kept;
    return kept.image;
  }

  /// sized is the raster kept for layer [key], drawn from [from], to draw at
  /// [w] by [h] pixels. Each size class keeps two at most: a full one and,
  /// during a gesture, a draft; keying by exact size filled the budget with
  /// sizes passed through in a resize or zoom. While drafting, a full one
  /// still good is used rather than drawing a draft. A full one [_nearEnough]
  /// the size is scaled rather than redrawn, so a sidebar sliding open does
  /// not redraw every adjusted layer each frame. Size classes keep the
  /// scenes-list thumbnail and the canvas raster from evicting each other.
  ui.Image? sized(String key, List<Object?> from, int w, int h) {
    key = "$key|${_sizeClass(w, h)}";
    var full = _get("$key|full", from);
    if (drafting) return full ?? _get("$key|draft", from);
    if (full != null &&
        _nearEnough(full.width, w) &&
        _nearEnough(full.height, h)) {
      return full;
    }
    return null;
  }

  /// _sizeClass is which size a raster [w] by [h] is kept as: one class to
  /// each four times larger -- 256 to 1023 across, 1024 to 4095 -- so a
  /// thumbnail and the canvas are kept apart, and a canvas drawn a little
  /// larger or smaller stays in its own.
  static String _sizeClass(int w, int h) =>
      "x${(math.log(math.max(1, math.max(w, h))) / math.ln2 / 2).floor()}";

  /// _nearEnough is whether a raster [had] pixels across will do for [want]:
  /// not so much smaller it is blurred, nor so much larger it is waste.
  static bool _nearEnough(int had, int want) =>
      had >= want * 0.75 - 1 && had <= want * 2 + 1;

  /// putSized keeps [image] as what [sized] finds for [key]: the draft while
  /// drafting, or the full one, with the draft let go of.
  void putSized(String key, List<Object?> from, ui.Image image) {
    key = "$key|${_sizeClass(image.width, image.height)}";
    if (!drafting) {
      var draft = _kept.remove("$key|draft");
      if (draft != null) _drop(draft);
    }
    put("$key|${drafting ? "draft" : "full"}", from, image);
  }

  /// drawn counts rasters put, for tests to tell a kept raster from a
  /// redrawn one.
  @visibleForTesting
  int drawn = 0;

  /// put keeps [image] as [key], drawn from [from]; the cache owns it.
  void put(String key, List<Object?> from, ui.Image image) {
    drawn++;
    CanvasPerf.count("rasterPut");
    var old = _kept.remove(key);
    if (old != null) _drop(old);
    var kept = _Kept(from, image);
    _kept[key] = kept;
    _bytes += kept.bytes;
    while (_bytes > rasterBudget && _kept.length > 1) {
      var first = _kept.keys.first;
      _drop(_kept.remove(first)!);
    }
  }

  void clear() {
    for (var kept in _kept.values) {
      kept.image.dispose();
    }
    _kept.clear();
    _bytes = 0;
  }

  void _drop(_Kept kept) {
    _bytes -= kept.bytes;
    kept.image.dispose();
  }

  static bool _same(List<Object?> a, List<Object?> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i]) && a[i] != b[i]) return false;
    }
    return true;
  }
}

/// unwarpedLook is a picture [look] as it is drawn before its warp bends
/// it, wherever it sits: what a warped picture's flat pixels are kept
/// against, so a grid point moved, or the picture moved, lays the same
/// pixels through a new mesh.
PictureLook unwarpedLook(PictureLook look) => look.copyWith(
    warp: const ImageWarp(),
    place: ui.Rect.zero,
    turn: 0,
    keepsProportions: false);

/// layersFrom is what [layers] of [e] are drawn from, the base picture's
/// whole look among it (its warp too) where the base is one of them: each
/// layer is a value that is replaced, not changed, so the same layer object
/// is the same layer.
List<Object?> layersFrom(ImageElement e, List<ImageLayer> layers) => [
      for (var l in layers) l,
      if (layers.any((l) => l.isBase)) ...[e.baseLook, e.box],
    ];

/// deviceScaleOf is how many device pixels one unit of [canvas] is drawn
/// across: what a raster of something drawn on it is made at. A canvas
/// recording a picture for another (recordedFor) answers for that other,
/// since its own transform says nothing of where its picture will be drawn.
double deviceScaleOf(ui.Canvas canvas) {
  var scale = canvasScaleOf(canvas);
  if (_recordedAt[canvas] case var outer?) return scale * outer;
  var dpr = ui.PlatformDispatcher.instance.implicitView?.devicePixelRatio ?? 1;
  return scale * math.max(1.0, dpr);
}

/// canvasScaleOf is how many units of [canvas]'s own picture one unit drawn
/// on it now covers, along its longer axis: its transform alone.
double canvasScaleOf(ui.Canvas canvas) {
  var m = canvas.getTransform();
  var sx = math.sqrt(m[0] * m[0] + m[1] * m[1]);
  var sy = math.sqrt(m[4] * m[4] + m[5] * m[5]);
  return math.max(sx, sy);
}

/// _maxRasterSide and _maxRasterPixels are the largest a picture is
/// rasterised at, a side and in all: what an engine's textures take
/// everywhere, and 64 megabytes at most.
const int _maxRasterSide = 4096, _maxRasterPixels = 16000000;

/// rasterSize is the pixels, across and down, that a [room] in canvas units
/// is rasterised at on a canvas drawn at [deviceScale] pixels a unit: at
/// that scale (no less than a twentieth of a pixel a unit, so a tiny
/// thumbnail keeps some detail), and no larger than [_maxRasterSide] a side
/// and [_maxRasterPixels] in all however large the room; while drafting, no
/// larger than [RasterCache._draftSide]. Every raster of a picture is sized
/// here, so the cap is the same everywhere one is made.
(int, int) rasterSize(ui.Size room, double deviceScale) {
  if (room.isEmpty) return (1, 1);
  var longest = math.max(room.width, room.height);
  var most = math.min(_maxRasterSide / longest,
      math.sqrt(_maxRasterPixels / (room.width * room.height)));
  if (RasterCache.drafting) {
    most = math.min(most, RasterCache._draftSide / longest);
  }
  var scale = math.min(most, math.max(0.05, deviceScale));
  var w = math.max(1, (room.width * scale).ceil());
  var h = math.max(1, (room.height * scale).ceil());
  if (w > _maxRasterSide || h > _maxRasterSide || w * h > _maxRasterPixels) {
    // Rounded up, a room at the cap can come out a pixel over it.
    w = (room.width * scale).floor().clamp(1, _maxRasterSide);
    h = (room.height * scale).floor().clamp(1, _maxRasterSide);
  }
  return (w, h);
}

/// _recordedAt is, for a canvas made by recordedFor, the device scale of the
/// canvas its picture is for.
final Expando<double> _recordedAt = Expando();

/// pixelCanvas is a canvas recording into [recorder] whose units are
/// device pixels, as one made into a picture of its own size in pixels is:
/// what is rasterised on it is made at the size it is drawn, not that again
/// times the screen's pixel ratio (see deviceScaleOf).
ui.Canvas pixelCanvas(ui.PictureRecorder recorder) {
  var canvas = ui.Canvas(recorder);
  _recordedAt[canvas] = 1;
  return canvas;
}

/// recordedFor is what [draw] draws, as a picture to be drawn on [on] in
/// [on]'s own units. Anything [draw] rasterises on the way (a blur, an
/// adjustment) is made at the size it will be seen at on [on]: recorded
/// plainly it would be made at one device pixel a unit, and go soft under
/// an adjustment whenever the canvas is zoomed in or exported larger.
ui.Picture recordedFor(ui.Canvas on, void Function(ui.Canvas) draw) {
  var recorder = ui.PictureRecorder();
  var canvas = ui.Canvas(recorder);
  _recordedAt[canvas] = deviceScaleOf(on);
  draw(canvas);
  return recorder.endRecording();
}
