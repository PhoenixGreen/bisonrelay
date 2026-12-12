import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/render/paint_util.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/render/image_mask_painter.dart';
import 'package:bruig/plugin_system/canvas/render/image_placement.dart';
import 'package:bruig/plugin_system/canvas/imaging/matting.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

// edge_cleaning.dart is a picture with the background's colour taken out of
// the edge its mask leaves (see MaskRefine.decontaminate and matting.dart).
// Pixel work, so it runs off the main thread once per picture and mask and
// is kept; the painter draws the picture uncleaned until it arrives.

/// CleansEdges is a picture source that can hand back a picture with its
/// edge colours cleaned, apart from CanvasImageSource for those that can't.
abstract class CleansEdges {
  /// cleaned is [picture] ([look]'s picture as decoded) with its edge
  /// cleaned as [look]'s mask says, or null while that is being worked out.
  /// [owner] names the picture drawn (an element, or its layer): two of one
  /// file with different masks are cleaned apart, each on its own wait.
  ui.Image? cleaned(PictureLook look, ui.Image picture, {String? owner});
}

final Expando<String> _maskKeys = Expando("maskKey");

/// _keyOf names everything about [look] that its cleaned picture depends on.
String _keyOf(PictureLook look) {
  var mask = look.mask;
  var key =
      _maskKeys[mask] ??= jsonEncode(mask.toJson()).hashCode.toRadixString(36);
  return "${look.assetId}|${look.removal.cacheKey(look.assetId)}|$key";
}

/// _side is the longest side a cleaned picture is made at.
const int _side = 2000;

/// _lastMost is how many pictures' latest cleanings are kept to draw while
/// a newer one is made, the least recently asked for let go of past it.
const int _lastMost = 16;

class EdgeCleaner {
  /// subjectOf is how the store hands over a decoded subject mask.
  final ui.Image? Function(String id) subjectOf;

  final VoidCallback onReady;

  EdgeCleaner({required this.subjectOf, required this.onReady});

  final Map<String, ui.Image> _made = {};
  final List<String> _order = [];

  /// _last is each picture's most recent cleaning, by the picture drawn
  /// (see [CleansEdges.cleaned]) and its file, drawn while a newer one is
  /// made, so a stroke on the mask does not make the edge flash back. Least
  /// recently asked for first.
  final LinkedHashMap<String, ui.Image> _last = LinkedHashMap();

  /// _waiting is each picture's wait before its cleaning is made, and
  /// _waitingFor what it waits to make, by the picture drawn.
  final Map<String, Timer> _waiting = {};
  final Map<String, String> _waitingFor = {};
  final Set<String> _working = {};

  /// _round counts the times everything was let go of ([clear]): a
  /// cleaning begun before is not kept when it comes.
  int _round = 0;
  bool _disposed = false;

  bool get busy => _waiting.isNotEmpty || _working.isNotEmpty;

  ui.Image? cleaned(PictureLook look, ui.Image picture, {String? owner}) {
    var amount = look.mask.refine.decontaminate;
    if (amount <= 0 || !look.mask.active) return null;
    var key = _keyOf(look);
    var made = _made[key];
    if (made != null) return made;
    // The picture drawn and its file: an element of another canvas by the
    // same id, or given another file, has none of this one's cleanings.
    var who = "${owner ?? ""}|${look.assetId}";
    // Debounced, so a slider drag asks once at the end. The wait restarts
    // only when the key changes: the painter asks every frame.
    if (!_working.contains(key) && _waitingFor[who] != key) {
      _waiting.remove(who)?.cancel();
      _waitingFor[who] = key;
      _waiting[who] = Timer(const Duration(milliseconds: 180), () {
        _waiting.remove(who);
        _waitingFor.remove(who);
        unawaited(_make(key, who, look, picture));
      });
    }
    var last = _last.remove(who);
    if (last != null) _last[who] = last;
    return last;
  }

  Future<void> _make(
      String key, String who, PictureLook look, ui.Image picture) async {
    var round = _round;
    var mask = look.mask;
    var subject = mask.subject.isEmpty ? null : subjectOf(mask.subject);
    if (mask.subject.isNotEmpty && subject == null) return;
    _working.add(key);
    try {
      var size = Size(picture.width.toDouble(), picture.height.toDouble());
      var k = math.min(1.0, _side / math.max(size.width, size.height));
      var w = math.max(1, (size.width * k).round());
      var h = math.max(1, (size.height * k).round());
      var into = Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
      var rgba = await drawnPixels(w, h, (canvas) {
        canvas.drawImageRect(picture, Offset.zero & size, into,
            Paint()..filterQuality = FilterQuality.medium);
      }, straight: true);
      var shown = await drawnPixels(w, h, (canvas) {
        paintMaskLayer(canvas, mask, size, subject,
            placeImage(size, into, ImageFit.stretch),
            blend: BlendMode.srcOver);
      });
      var alpha = Uint8List(w * h);
      for (var i = 0; i < alpha.length; i++) {
        alpha[i] = shown[i * 4 + 3];
      }
      var out = await compute(
          decontaminate,
          DeconJob(rgba, alpha, w, h, mask.refine.decontaminate,
              math.max(2, (math.max(w, h) * 0.012).round())));
      var done = Completer<ui.Image>();
      ui.decodeImageFromPixels(
          out, w, h, ui.PixelFormat.rgba8888, done.complete);
      var image = await done.future;
      if (_disposed || round != _round) {
        image.dispose();
        return;
      }
      _made[key] = image;
      _order.add(key);
      // Dispose the cleaning it replaces, unless still cached.
      var was = _last.remove(who);
      _last[who] = image;
      if (was != null && !_made.values.contains(was)) was.dispose();
      while (_last.length > _lastMost) {
        var gone = _last.remove(_last.keys.first)!;
        if (!_made.values.contains(gone)) gone.dispose();
      }
      // A few kept, so returning a slider to a past value is instant.
      while (_order.length > 6) {
        var old = _order.removeAt(0);
        var gone = _made.remove(old);
        if (gone != null && !_last.values.contains(gone)) gone.dispose();
      }
      onReady();
    } catch (_) {
      // The picture stays uncleaned.
    } finally {
      _working.remove(key);
    }
  }

  /// clear lets go of every cleaning made and waited for, staying usable:
  /// for the page left. One being made is dropped when it comes.
  void clear() {
    _round++;
    for (var t in _waiting.values) {
      t.cancel();
    }
    _waiting.clear();
    _waitingFor.clear();
    var all = {..._made.values, ..._last.values};
    for (var image in all) {
      image.dispose();
    }
    _made.clear();
    _order.clear();
    _last.clear();
  }

  void dispose() {
    _disposed = true;
    clear();
  }
}

/// cleanedFor is [picture] cleaned as [look]'s mask asks, where [images]
/// can clean and has it ready; [picture] itself otherwise. [owner] is the
/// picture drawn (see [CleansEdges.cleaned]).
ui.Image cleanedFor(Object? images, PictureLook look, ui.Image picture,
    {String? owner}) {
  if (look.mask.refine.decontaminate <= 0 || images is! CleansEdges) {
    return picture;
  }
  return images.cleaned(look, picture, owner: owner) ?? picture;
}
