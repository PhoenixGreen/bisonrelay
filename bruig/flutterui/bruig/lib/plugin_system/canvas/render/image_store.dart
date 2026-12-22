import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/model/elements/object3d_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/character3d_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/stage_element.dart';
import 'package:bruig/plugin_system/canvas/render/edge_cleaning.dart';
import 'package:bruig/plugin_system/canvas/render/image_silhouette.dart';
import 'package:bruig/plugin_system/canvas/render/model3d/model_scene.dart';
import 'package:bruig/plugin_system/canvas/render/model3d/model3d_painter.dart';
import 'package:bruig/plugin_system/canvas/render/picture_removal.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/render/scene_store_3d.dart';
import 'package:bruig/plugin_system/canvas/render/stage/stage_scene.dart';
import 'package:bruig/plugin_system/canvas/render/vrm/character3d_painter.dart';
import 'package:bruig/plugin_system/canvas/render/vrm/vrm_character.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_assets.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_media.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_svg/flutter_svg.dart';

// image_store.dart decodes the pictures a canvas uses, with their
// backgrounds taken out (picture_removal.dart). The renderer is synchronous,
// so it asks for a decoded picture and draws a placeholder while the answer
// is null; the store loads it and notifies, so a late image never stalls a
// frame. Entries are keyed by the result, not the source: a picture with a
// colour key is a different entry, and elements sharing picture and
// settings share one decode. The 3D scenes painters ask it for are kept by
// SceneStore3d (scene_store_3d.dart), and pictures with their edges cleaned
// by EdgeCleaner (edge_cleaning.dart).

/// _budget bounds the cache, in bytes of decoded pixels (a 4000x3000 photo
/// is 48MB of RGBA). The least recently asked for is evicted past it, but
/// never one asked for within [_inUse]: a canvas showing more than the
/// budget costs memory rather than reloading pictures every frame.
const int _budget = 640 << 20;

/// _inUse is how recently a picture must be asked for to stay over budget.
const Duration _inUse = Duration(seconds: 4);

/// _longest is the most pixels a picture is decoded at along its longer
/// side: a canvas is exported at a few thousand at most.
const int _longest = 4096;

/// _thumbSide is how big a [CanvasImageStore.thumbnail] is along its longer
/// side: a tile's worth, at twice its size for a sharp screen.
const int _thumbSide = 192;

/// _mostVectors and _mostOutlines are how many drawings and ink outlines
/// are kept, the least recently asked for let go of past them: each canvas
/// opened adds its own, and nothing else would let them go before the page
/// is left. Far more than a page shows at once.
const int _mostVectors = 256, _mostOutlines = 512;

/// _What is what a load brings: a decoded picture (keyed as [_images] is,
/// by the picture and the removal of its background), a drawing (by its
/// asset), or where a picture's ink is (keyed as the picture is).
enum _What { picture, vector, outline }

/// _Load is one load, by what it brings and its key, as the store tells
/// one under way or given up on from another.
typedef _Load = (_What, String);

class CanvasImageStore extends ChangeNotifier
    implements
        CanvasImageSource,
        CleansEdges,
        TellsWhatIsComing,
        CanvasCharacterSource,
        CanvasModelSource,
        CanvasStageSource {
  /// _edges makes and keeps pictures with their edges cleaned.
  late final EdgeCleaner _edges = EdgeCleaner(
      subjectOf: (id) => resolve(id, const BackgroundRemoval()),
      onReady: _changed);

  /// _scenes keeps the 3D scenes drawn.
  late final SceneStore3d _scenes = SceneStore3d(onChange: _changed);

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  ui.Image? cleaned(PictureLook look, ui.Image picture, {String? owner}) =>
      _edges.cleaned(look, picture, owner: owner);

  final Map<String, ui.Image> _images = {};

  /// _order is the keys least recently used first; _asked when each was.
  final List<String> _order = [];
  final Map<String, DateTime> _asked = {};

  /// _bytes is how many bytes of pixels [_images] holds.
  int _bytes = 0;

  @visibleForTesting
  int get bytes => _bytes;

  int _sizeOf(ui.Image image) => image.width * image.height * 4;

  /// _pending is the loads in flight, so several elements asking for one
  /// picture in a frame start one decode. Non-empty means [loading].
  final Set<_Load> _pending = {};

  /// _failed is what could not load, so it is not asked for every frame.
  final Set<_Load> _failed = {};

  /// _vectors is the assets that are drawings, kept as drawings apart from
  /// [_images], so a table of badges rasterises none of them. Only a caller
  /// that needs pixels (the image element) makes a bitmap. Least recently
  /// asked for first.
  final LinkedHashMap<String, CanvasVector> _vectors = LinkedHashMap();

  /// _outlines is where each picture's ink is, least recently made first.
  final LinkedHashMap<String, ImageSilhouette> _outlines = LinkedHashMap();

  /// _removing is, for each picture, the removal of its background being
  /// worked out, and _next the one most recently asked for after it. One
  /// at a time for a picture: a slider dragged asks for a new removal every
  /// step, and each would be another large picture worked on at once. One
  /// asked for between those two is let go of, not worked out: whatever
  /// still draws it asks again.
  final Map<String, String> _removing = {};
  final Map<String, (String, BackgroundRemoval)> _next = {};

  /// _passed is the pictures one of whose removals was let go of while
  /// another was worked out: listeners are told when that one is done, so
  /// what still draws it asks again.
  final Set<String> _passed = {};

  /// _round counts the pages let go of ([release]): a load begun in an
  /// earlier round is for a page left, and what it brings is dropped.
  int _round = 0;

  bool _disposed = false;

  /// putForTest seeds the store with an already-decoded picture, for tests
  /// (the marking brush's among them) that have no file to load one from.
  @visibleForTesting
  void putForTest(String assetId, ui.Image image) {
    _images[assetId] = image;
    _bytes += _sizeOf(image);
  }

  /// hold keeps [image] as the picture [assetId] (one just made here, a
  /// painted sprite sheet) so it is drawn at once, not read back from file.
  void hold(String assetId, ui.Image image) {
    if (_disposed || _images.containsKey(assetId)) return;
    _images[assetId] = image;
    _bytes += _sizeOf(image);
    _touch(assetId);
    _evict();
    notifyListeners();
  }

  /// notifyForTest is the store saying a picture arrived, as a late load does.
  @visibleForTesting
  void notifyForTest() => notifyListeners();

  /// original is the picture as loaded, nothing taken out, for the brush:
  /// removal only rewrites alpha, so coordinates match, and [resolve] would
  /// be null until the treated copy is built, losing the first stroke.
  ui.Image? original(String assetId) {
    var image = _images[assetId];
    if (image != null) _touch(assetId);
    return image;
  }

  /// _thumbs is a small copy of each picture held, made the first time a
  /// tile asks for one and let go of with the picture.
  final Map<ui.Image, ui.Image> _thumbs = Map.identity();

  /// thumbnail is [image] (one this store handed out) small, so tiles do not
  /// draw the full decode every frame. Any other picture is returned as it
  /// is: nothing here would know when to let its copy go.
  ui.Image thumbnail(ui.Image image) {
    if (math.max(image.width, image.height) <= _thumbSide) return image;
    var kept = _thumbs[image];
    if (kept != null) return kept;
    if (!_images.values.any((i) => identical(i, image))) return image;
    var scale = _thumbSide / math.max(image.width, image.height);
    var w = math.max(1, (image.width * scale).round());
    var h = math.max(1, (image.height * scale).round());
    var recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawImageRect(
      image,
      ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
    var picture = recorder.endRecording();
    var thumb = picture.toImageSync(w, h);
    picture.dispose();
    return _thumbs[image] = thumb;
  }

  @override
  bool get loading => _pending.isNotEmpty || _edges.busy || _scenes.busy;

  @override
  ui.Image? resolve(String assetId, BackgroundRemoval removal) {
    if (assetId.isEmpty) return null;
    var key = removal.active ? removal.cacheKey(assetId) : assetId;

    var image = _images[key];
    if (image != null) {
      _touch(key);
      return image;
    }
    var load = (_What.picture, key);
    if (_pending.contains(load) || _failed.contains(load)) return null;
    _pending.add(load);
    if (removal.active && _removing.containsKey(assetId)) {
      // Waits for the one being worked out, in place of any waiting.
      var passed = _next[assetId];
      if (passed != null) {
        _pending.remove((_What.picture, passed.$1));
        _passed.add(assetId);
      }
      _next[assetId] = (key, removal);
      return null;
    }
    _load(assetId, removal, key);
    return null;
  }

  @override
  bool coming(String assetId, BackgroundRemoval removal) => _pending.contains(
      (_What.picture, removal.active ? removal.cacheKey(assetId) : assetId));

  @override
  CanvasVector? resolveVector(String assetId) {
    if (assetId.isEmpty) return null;
    var vector = _vectors.remove(assetId);
    // A drawing with an empty or infinite size (an .svg with no width,
    // height or viewBox) cannot be scaled to fit: refused, so callers fall
    // back to the rasterised copy instead of drawing nothing.
    if (vector != null) {
      _vectors[assetId] = vector;
      var size = vector.size;
      var usable = size.width.isFinite &&
          size.height.isFinite &&
          size.width > 0 &&
          size.height > 0;
      return usable ? vector : null;
    }
    var load = (_What.vector, assetId);
    if (!_pending.contains(load) && !_failed.contains(load)) {
      _pending.add(load);
      _loadVector(assetId, load);
    }
    return null;
  }

  @override
  bool get noCharacters3d => _scenes.noGpu;

  @override
  bool get noModels3d => _scenes.noGpu;

  @override
  StageScene? resolveStage(StageElement stage) => _scenes.stage(stage);

  @override
  ModelScene? resolveModel(Object3dElement e) => _scenes.model(e);

  @override
  CharacterScene? resolveCharacter3d(Character3dElement e) =>
      _scenes.character(e);

  @override
  ImageSilhouette? resolveOutline(String assetId, BackgroundRemoval removal) {
    if (assetId.isEmpty) return null;
    var key = removal.active ? removal.cacheKey(assetId) : assetId;
    var outline = _outlines[key];
    if (outline != null) return outline;

    // Asking starts the decode, needed before the alpha can be read; both
    // arrive by notification, the box first and the shape later.
    var image = resolve(assetId, removal);
    if (image == null) return null;

    var load = (_What.outline, key);
    if (!_pending.contains(load) && !_failed.contains(load)) {
      _pending.add(load);
      _loadOutline(image, key, load);
    }
    return null;
  }

  Future<void> _loadOutline(ui.Image image, String key, _Load load) async {
    var round = _round;
    try {
      var outline = await silhouetteOf(image);
      if (_disposed || round != _round) return _changed();
      if (outline == null) {
        _failed.add(load);
        return;
      }
      _outlines[key] = outline;
      while (_outlines.length > _mostOutlines) {
        _outlines.remove(_outlines.keys.first);
      }
      notifyListeners();
    } catch (exception) {
      debugPrint("Unable to read a canvas picture's outline: $exception");
      _failed.add(load);
    } finally {
      _pending.remove(load);
    }
  }

  Future<void> _loadVector(String assetId, _Load load) async {
    var round = _round;
    try {
      var bytes = await CanvasMedia.load(MediaKind.vector, assetId);
      if (bytes == null || !looksLikeSvg(bytes)) {
        _failed.add(load);
        return;
      }
      var info = await vg.loadPicture(
          SvgStringLoader(String.fromCharCodes(bytes)), null);
      if (_disposed || round != _round) {
        info.picture.dispose();
        _changed();
        return;
      }
      _vectors[assetId] = CanvasVector(info.picture, info.size);
      while (_vectors.length > _mostVectors) {
        _vectors.remove(_vectors.keys.first)!.picture.dispose();
      }
      notifyListeners();
    } catch (exception) {
      debugPrint("Unable to read the canvas vector $assetId: $exception");
      _failed.add(load);
    } finally {
      _pending.remove(load);
    }
  }

  void _touch(String key) {
    _order.remove(key);
    _order.add(key);
    _asked[key] = DateTime.now();
  }

  Future<void> _load(
      String assetId, BackgroundRemoval removal, String key) async {
    var round = _round;
    var load = (_What.picture, key);
    if (removal.active) _removing[assetId] = key;
    try {
      // A removal starts from the picture as decoded, where it is held:
      // read and decoded again it would be the same pixels, a second time.
      var image = removal.active ? _images[assetId]?.clone() : null;
      if (image == null) {
        // Falls back to the Vectors store for a drawing used as a picture.
        var bytes = await CanvasAssets.load(assetId) ??
            await CanvasMedia.load(MediaKind.vector, assetId);
        if (bytes == null) {
          _failed.add(load);
          return;
        }
        image = await _decode(Uint8List.fromList(bytes));
        if (image == null) {
          _failed.add(load);
          return;
        }
      }

      if (removal.active) {
        var cut = await removeBackground(image, removal);
        if (cut != null) {
          image.dispose();
          image = cut;
        }
      }

      // Left while it loaded: the page it was for is gone, and what draws
      // the one open now asks again.
      if (_disposed || round != _round) {
        image.dispose();
        _changed();
        return;
      }

      _drop(key);
      _images[key] = image;
      _bytes += _sizeOf(image);
      _touch(key);
      _evict();
      notifyListeners();
    } catch (exception) {
      debugPrint("Unable to load the canvas picture $assetId: $exception");
      _failed.add(load);
    } finally {
      _pending.remove(load);
      if (removal.active) _removed(assetId);
    }
  }

  /// _removed starts the removal waiting for [assetId], now the one before
  /// it is done.
  void _removed(String assetId) {
    _removing.remove(assetId);
    if (_passed.remove(assetId)) _changed();
    var next = _next.remove(assetId);
    if (next == null || _disposed) return;
    var (key, removal) = next;
    _load(assetId, removal, key);
  }

  void _evict() {
    var now = DateTime.now();
    var i = 0;
    while (_bytes > _budget && i < _order.length) {
      var key = _order[i];
      var asked = _asked[key];
      if (asked != null && now.difference(asked) < _inUse) {
        i++;
        continue;
      }
      _order.removeAt(i);
      _asked.remove(key);
      _drop(key);
    }
  }

  void _drop(String key) {
    var image = _images.remove(key);
    if (image == null) return;
    _bytes -= _sizeOf(image);
    _thumbs.remove(image)?.dispose();
    image.dispose();
  }

  /// release lets go of every picture, drawing, outline, cleaned edge and
  /// 3D scene held, staying usable: for the page left, whose store lives on
  /// with the session. What is still loading for it is dropped as it comes.
  void release() {
    _round++;
    _clear();
    _failed.clear();
    _outlines.clear();
    // What waited for a removal under way is let go of with the page.
    for (var (key, _) in _next.values) {
      _pending.remove((_What.picture, key));
    }
    _next.clear();
    _passed.clear();
    _edges.clear();
  }

  @override
  void dispose() {
    _disposed = true;
    _edges.dispose();
    _scenes.dispose();
    _clear();
    super.dispose();
  }

  void _clear() {
    _scenes.clear();
    for (var vector in _vectors.values) {
      vector.picture.dispose();
    }
    _vectors.clear();
    for (var thumb in _thumbs.values) {
      thumb.dispose();
    }
    _thumbs.clear();
    for (var image in _images.values) {
      image.dispose();
    }
    _images.clear();
    _order.clear();
    _asked.clear();
    _bytes = 0;
  }
}

/// _decode turns stored bytes into a picture, whatever kind. Vectors come
/// out as a bitmap, since everything downstream works on pixels, rasterised
/// once at [_vectorSize]: the drawn size changes per frame and per export
/// and would put a decode inside the paint loop.
Future<ui.Image?> _decode(Uint8List bytes) async {
  if (looksLikeSvg(bytes)) return _rasterise(bytes);
  try {
    // Measured before it is decoded, and decoded smaller where it is huge.
    var buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    var descriptor = await ui.ImageDescriptor.encoded(buffer);
    var w = descriptor.width, h = descriptor.height;
    var longer = w > h ? w : h;
    var codec = longer > _longest
        ? await descriptor.instantiateCodec(
            targetWidth: (w * _longest / longer).round(),
            targetHeight: (h * _longest / longer).round())
        : await descriptor.instantiateCodec();
    var frame = await codec.getNextFrame();
    codec.dispose();
    descriptor.dispose();
    buffer.dispose();
    return frame.image;
  } catch (exception) {
    debugPrint("Unable to decode a canvas picture: $exception");
    // The SVG sniff is a guess: anything the codec refuses is offered to
    // the vector loader before it is given up on.
    return _rasterise(bytes);
  }
}

/// _vectorSize is how large a vector is rasterised on its longest side.
const int _vectorSize = 512;

Future<ui.Image?> _rasterise(Uint8List bytes) async {
  try {
    var info = await vg.loadPicture(
        SvgStringLoader(String.fromCharCodes(bytes)), null);
    try {
      var size = info.size;
      if (size.isEmpty) return null;
      var scale = _vectorSize / math.max(size.width, size.height);
      var width = math.max(1, (size.width * scale).round());
      var height = math.max(1, (size.height * scale).round());

      var recorder = ui.PictureRecorder();
      var canvas = ui.Canvas(recorder);
      canvas.scale(scale);
      canvas.drawPicture(info.picture);
      var picture = recorder.endRecording();
      try {
        return await picture.toImage(width, height);
      } finally {
        picture.dispose();
      }
    } finally {
      info.picture.dispose();
    }
  } catch (exception) {
    debugPrint("Unable to draw a canvas vector: $exception");
    return null;
  }
}
