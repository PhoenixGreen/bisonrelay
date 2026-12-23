import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_spec.dart';
import 'package:bruig/plugin_system/canvas/render/procedural/generators.dart';
import 'package:flutter/foundation.dart';

// procedural_cache.dart keeps generated backgrounds as pictures, so the
// editor draws each once rather than every frame: they are the most
// expensive thing on a canvas, and the editor repaints on every pointer
// move. An export keeps its own (ProceduralCache.export): its still
// Background elements, each made once at the export's pixels before the
// first frame, rather than generated again on every frame.
//
// A raster is made at the pixels it is shown at (the zoom, times the
// screen's pixels to a logical one), so a page zoomed in stays sharp; a
// zoom that is still changing is shown the raster it had, stretched, and
// a new one is made once it settles.

/// ProceduralCache is a few backgrounds, rasterised, oldest out first.
/// Several canvases can draw at once (facing pages, both scenes of a
/// transition, a page turn's four leaves plus the next spread's two warmed
/// ahead); too small a cache makes them evict each other every frame, which
/// flickers. Each is megabytes, so no more than that.
class ProceduralCache extends ChangeNotifier {
  /// _keep is how many are held: six, for a page turn.
  static const int _keep = 6;

  /// _mostPixels is the most pixels one raster holds: a 4K screen's, about
  /// 33 MB. Zoomed in far, a page asks for many times that, of which the
  /// screen shows only a part; past this it is drawn a little soft rather
  /// than held at any size.
  static const int _mostPixels = 3840 * 2160;

  /// _settle is how long the zoom must hold before a raster is made at its
  /// new scale: one a tick would be made and thrown away all through a zoom.
  static const Duration _settle = Duration(milliseconds: 200);

  /// pixelRatio is the screen's pixels to a logical pixel, set by the
  /// stage: a page at zoom one on a 2x screen is two pixels to a unit.
  double pixelRatio = 1;

  /// _images is the rasters, least recently asked for first: a Dart map
  /// keeps insertion order, so re-inserting a key moves it to the end.
  final Map<String, ui.Image> _images = {};

  /// _making is the keys being rasterised, so a slow generator is not
  /// started again every frame while it runs.
  final Set<String> _making = {};

  /// _settling is the raster waiting for the zoom to settle, and its key.
  Timer? _settling;
  String? _settlingKey;

  bool _disposed = false;

  /// _exportScale is an export's pixels to a design unit, and _detail how
  /// finely it works out the lit surfaces; both null in the editor.
  final double? _exportScale;
  final ProceduralDetail? _detail;

  ProceduralCache()
      : _exportScale = null,
        _detail = null;

  /// ProceduralCache.export keeps an export's still backgrounds, at
  /// [scale] pixels to a unit and worked out at [detail]: each made ahead
  /// ([prepare]), none made while drawing, none stood in for another, and
  /// none let go before the export ends. Anything not prepared is drawn as
  /// it goes.
  ProceduralCache.export(double scale, ProceduralDetail detail)
      : _exportScale = scale,
        _detail = detail;

  /// keyFor is what makes two requests the same, at any scale: the design,
  /// the size, and which of its pictures have arrived -- an icon arrives
  /// late, and without it in the key the icon-less raster would be kept for
  /// ever. No moment: only a still background is kept, the same at any.
  @visibleForTesting
  static String keyFor(ProceduralSpec spec, ui.Size size,
          [CanvasImageSource? images]) =>
      "${spec.identity}|${size.width.round()}x${size.height.round()}"
      "|${_ready(spec, images)}";

  /// _ready is which of a design's pictures can be drawn right now.
  static String _ready(ProceduralSpec spec, CanvasImageSource? images) {
    if (images == null) return "";
    // The background's own rings, and any laid over it as a layer, each
    // picture once however many icons draw it.
    var assets = {
      for (var s in [spec, for (var l in spec.layers) l.spec])
        for (var icon in s.rings.icons) ...[
          icon.asset,
          for (var pick in icon.also) pick.asset,
        ],
    };
    if (assets.isEmpty) return "";
    return [
      for (var asset in assets)
        images.resolveVector(asset) != null ||
                images.resolve(asset, const BackgroundRemoval()) != null
            ? "1"
            : "0",
    ].join();
  }

  /// _scaleOn is the pixels to a unit a raster of [size] is made at to be
  /// drawn on [canvas]: never under one (zoomed out, the page's own size),
  /// in steps of half a power of two upwards so that a zoom passes through
  /// few of them, and no more than [_mostPixels] in all.
  double _scaleOn(ui.Canvas? canvas, ui.Size size) {
    if (_exportScale case var scale?) return scale;
    if (canvas == null) return 1;
    var m = canvas.getTransform();
    // The longer stretch of the two axes, so a turned page counts whole.
    var pixels = math.max(math.sqrt(m[0] * m[0] + m[1] * m[1]),
            math.sqrt(m[4] * m[4] + m[5] * m[5])) *
        pixelRatio;
    if (!(pixels > 1)) return 1;
    var step = math.pow(2, (math.log(pixels) / math.ln2 * 2 - 1e-6).ceil() / 2);
    var most = math.sqrt(_mostPixels / (size.width * size.height));
    return math.max(1.0, math.min(step.toDouble(), most));
  }

  /// _pixels is a raster's width and height for [size] at [scale].
  static (int, int) _pixels(ui.Size size, double scale) => (
        (size.width * scale).round().clamp(1, 8192),
        (size.height * scale).round().clamp(1, 8192),
      );

  /// _held is the raster under [key], moved to the back of the queue.
  ui.Image? _held(String key) {
    var held = _images.remove(key);
    if (held != null) _images[key] = held;
    return held;
  }

  /// _atAnotherScale is the key of a raster of the design keyed [base] at
  /// another scale than [key]'s, the newest, or null.
  String? _atAnotherScale(String base, String key) {
    for (var other in _images.keys.toList().reversed) {
      if (other != key && other.startsWith("$base@")) return other;
    }
    return null;
  }

  /// imageFor is the picture to draw, or null when there is not one yet,
  /// made for drawing on [on] (at its zoom) where given.
  /// Asking for one not ready starts it ([make]) and, when [standIn], hands
  /// back the latest raster of the same pixel size meanwhile: a raster one
  /// frame stale is invisible, whereas generating it every frame until it
  /// lands stalls a drag (the Metal texture shades every pixel). Never
  /// another size's raster, which would show stretched; but the same design
  /// at another zoom is shown stretched until the zoom settles.
  ui.Image? imageFor(ProceduralSpec spec, ui.Size size,
      {CanvasImageSource? images,
      bool make = true,
      bool standIn = true,
      ui.Canvas? on}) {
    // A moving background is a new picture every frame; caching would only
    // add a raster to the drawing.
    if (spec.isMoving) return null;
    if (size.width < 1 || size.height < 1) return null;

    var base = keyFor(spec, size, images);
    var scale = _scaleOn(on, size);
    var key = "$base@$scale";
    if (_held(key) case var held?) return held;
    if (_exportScale != null) return null;
    if (_atAnotherScale(base, key) case var other?) {
      if (make) {
        _afterSettling(key, () => _make(spec, size, scale, key, base, images));
      }
      return _held(other);
    }
    if (make && !_making.contains(key)) {
      _make(spec, size, scale, key, base, images);
    }

    // A stand-in of the same size while this one is made. Not for an
    // element: two panels the same size would each flash the other's pattern.
    if (!standIn) return null;
    var (wide, high) = _pixels(size, scale);
    for (var last in _images.values.toList().reversed) {
      if (last.width == wide && last.height == high) return last;
    }
    return null;
  }

  /// _afterSettling runs [make] once no other scale has been asked for in
  /// [_settle]; asking again for the same one does not put it off.
  void _afterSettling(String key, void Function() make) {
    if (_settlingKey == key) return;
    _settling?.cancel();
    _settlingKey = key;
    _settling = Timer(_settle, () {
      _settlingKey = null;
      if (!_disposed && !_images.containsKey(key) && !_making.contains(key)) {
        make();
      }
    });
  }

  Future<void> _make(ProceduralSpec spec, ui.Size size, double scale,
      String key, String base, CanvasImageSource? images) async {
    _making.add(key);
    try {
      var recorder = ui.PictureRecorder();
      var canvas = ui.Canvas(recorder)..scale(scale);
      paintProcedural(canvas, ui.Offset.zero & size, spec,
          images: images, detail: _detail);
      var picture = recorder.endRecording();
      ui.Image image;
      try {
        var (wide, high) = _pixels(size, scale);
        image = await picture.toImage(wide, high);
      } finally {
        picture.dispose();
      }

      if (_disposed) {
        image.dispose();
        return;
      }
      // The same design at other scales is a zoom left behind.
      for (var other in _images.keys.toList()) {
        if (other == key || other.startsWith("$base@")) {
          _images.remove(other)?.dispose();
        }
      }
      _images[key] = image;
      while (_exportScale == null && _images.length > _keep) {
        var oldest = _images.keys.first;
        _images.remove(oldest)?.dispose();
      }
      notifyListeners();
    } finally {
      _making.remove(key);
    }
  }

  /// latestFor is the most recent picture made of [spec] at any size, for
  /// a gesture to stretch while it resizes one rather than generating the
  /// pattern at every size it passes through.
  ui.Image? latestFor(ProceduralSpec spec) {
    if (spec.isMoving) return null;
    var prefix = "${spec.identity}|";
    for (var key in _images.keys.toList().reversed) {
      if (key.startsWith(prefix)) return _images[key];
    }
    return null;
  }

  /// warm starts [spec] rasterising at [size], for drawing on [on], if it
  /// is not held, for a backdrop about to be needed; otherwise its first
  /// frame shows [imageFor]'s stand-in, flashing the previous page's colour
  /// in playback.
  void warm(ProceduralSpec spec, ui.Size size,
      {CanvasImageSource? images, ui.Canvas? on}) {
    if (_exportScale != null) return;
    if (spec.isMoving || size.width < 1 || size.height < 1) return;
    var base = keyFor(spec, size, images);
    var scale = _scaleOn(on, size);
    var key = "$base@$scale";
    if (_held(key) != null || _making.contains(key)) return;
    _make(spec, size, scale, key, base, images);
  }

  /// held is how many backgrounds are kept.
  int get held => _images.length;

  /// prepare makes [spec] at [size] for an export, once its pictures have
  /// arrived (they are part of it); a moving one is drawn as it goes.
  Future<void> prepare(ProceduralSpec spec, ui.Size size,
      {CanvasImageSource? images}) async {
    if (spec.isMoving || size.width < 1 || size.height < 1) return;
    if (_ready(spec, images).isNotEmpty) {
      await drawWhenLoaded(
          images,
          (canvas) => paintProcedural(canvas, ui.Offset.zero & size, spec,
              images: images, detail: _detail));
    }
    var base = keyFor(spec, size, images);
    var scale = _scaleOn(null, size);
    var key = "$base@$scale";
    if (_held(key) != null || _making.contains(key)) return;
    await _make(spec, size, scale, key, base, images);
  }

  @override
  void dispose() {
    _disposed = true;
    _settling?.cancel();
    for (var image in _images.values) {
      image.dispose();
    }
    _images.clear();
    super.dispose();
  }
}
