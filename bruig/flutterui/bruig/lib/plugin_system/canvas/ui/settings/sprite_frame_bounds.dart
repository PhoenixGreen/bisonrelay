import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart' show BackgroundRemoval;
import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/render/sprite_painter.dart';
import 'package:bruig/storage_manager.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

// sprite_frame_bounds.dart finds where a sprite part's frames are drawn
// within their frame, so the panel's tiles can show what is drawn rather
// than the frame: a mouth drawn on a canvas as big as the whole character is
// a speck in its tile otherwise. One box for all of a part's frames, so its
// frames keep their sizes against each other (a shut mouth is still smaller
// than a wide one). Found once a part's pictures are in, by reading their
// pixels small, and kept.

/// spriteBoundsFound ticks when another part's box is found: tiles waiting
/// on one repaint.
final ValueNotifier<int> spriteBoundsFound = ValueNotifier(0);

final Map<String, Rect?> _found = {};
final Set<String> _finding = {};

/// _keyOf is what [e]'s frames are: the same frames, the same box.
String _keyOf(SpriteElement e) => e.drawsVectors
    ? "v:${e.vectorFrames.join(",")}"
    : "s:${e.sheet}:${e.sheetW}x${e.sheetH}:${e.columns}x${e.rows}:${e.margin}:${e.spacing}:"
        "${e.rects.map((r) => "${r.left},${r.top},${r.width},${r.height}").join(";")}";

/// spriteDrawnShare is where [e]'s frames are drawn, as shares of a frame
/// (0 to 1 across and down): null while it is being found, or when nothing
/// is drawn or the frames already fill themselves.
Rect? spriteDrawnShare(SpriteElement e, CanvasImageSource images) {
  if (!e.hasFrames) return null;
  var key = _keyOf(e);
  if (_found.containsKey(key)) return _found[key];
  if (_finding.add(key)) {
    _find(e, images).then((share) {
      _finding.remove(key);
      // Not every picture in yet: asked again when they are.
      if (share == _notYet) return;
      if (_found.length > 200) _found.clear();
      _found[key] = share;
      spriteBoundsFound.value++;
    });
  }
  return null;
}

const Rect _notYet = Rect.fromLTWH(-1, -1, 0, 0);

/// _side is how many pixels across a frame is read at.
const int _side = 96;

Future<Rect?> _find(SpriteElement e, CanvasImageSource images) async {
  Rect? union;
  void add(Rect? r) => union = r == null ? union : (union == null ? r : union!.expandToInclude(r));
  if (e.drawsVectors) {
    for (var id in {...e.vectorFrames}) {
      var drawing = images.resolveVector(id);
      if (drawing == null) return _notYet;
      var size = drawing.size;
      var k = _side / math.max(size.width, size.height);
      var w = math.max(1, (size.width * k).round()), h = math.max(1, (size.height * k).round());
      var r = ui.PictureRecorder();
      ui.Canvas(r)
        ..scale(w / size.width, h / size.height)
        ..drawPicture(drawing.picture);
      var img = await r.endRecording().toImage(w, h);
      add(await _inked(img, Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble())));
      img.dispose();
    }
  } else {
    var sheet = images.resolve(e.sheet, const BackgroundRemoval());
    if (sheet == null) return _notYet;
    var data = await sheet.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
    if (data == null) return null;
    for (var i = 0; i < math.min(e.frameCount, 256); i++) {
      add(_inkedIn(data, sheet.width, spriteSource(e, i, sheet)));
    }
  }
  var u = union;
  if (u == null || u.isEmpty) return null;
  // A little room round it; and none at all where it nearly fills its frame.
  var pad = 0.04;
  var share = Rect.fromLTRB(math.max(0.0, u.left - pad), math.max(0.0, u.top - pad), math.min(1.0, u.right + pad),
      math.min(1.0, u.bottom + pad));
  if (share.width * share.height > 0.8) return null;
  return share;
}

/// _inked is where [img] is drawn, as shares of [whole].
Future<Rect?> _inked(ui.Image img, Rect whole) async {
  var data = await img.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
  if (data == null) return null;
  return _inkedIn(data, img.width, whole);
}

/// _inkedIn is where the pixels of [data] ([width] across) inside [frame]
/// are drawn, as shares of [frame]; null where none are.
Rect? _inkedIn(ByteData data, int width, Rect frame) {
  var x0 = frame.left.floor(), y0 = frame.top.floor();
  var x1 = frame.right.ceil(), y1 = frame.bottom.ceil();
  var height = data.lengthInBytes ~/ (4 * width);
  x1 = math.min(x1, width);
  y1 = math.min(y1, height);
  // Read sparsely in a big frame: a step that keeps it to about 96 across.
  var step = math.max(1, ((x1 - x0) / _side).floor());
  int? l, t, r, b;
  for (var y = y0; y < y1; y += step) {
    for (var x = x0; x < x1; x += step) {
      if (data.getUint8((y * width + x) * 4 + 3) < 16) continue;
      l = l == null ? x : math.min(l, x);
      r = r == null ? x : math.max(r, x);
      t ??= y;
      b = y;
    }
  }
  if (l == null || frame.width <= 0 || frame.height <= 0) return null;
  return Rect.fromLTRB((l - frame.left) / frame.width, (t! - frame.top) / frame.height,
      (r! + step - frame.left) / frame.width, (b! + step - frame.top) / frame.height);
}

/// drawnBox is the box to draw a whole frame of [frame] size in, so that
/// [share] of it fills [tile]: drawn there, clipped to [tile].
Rect drawnBox(Size frame, Rect share, Rect tile) {
  var w = share.width * frame.width, h = share.height * frame.height;
  var k = math.min(tile.width / w, tile.height / h);
  var cx = (share.left + share.width / 2) * frame.width, cy = (share.top + share.height / 2) * frame.height;
  return Rect.fromLTWH(
      tile.center.dx - cx * k, tile.center.dy - cy * k, frame.width * k, frame.height * k);
}


/// ThumbBackdrop is what is behind a sprite's frames in the panel's tiles:
/// a drawing in a dark pencil needs a light one, a light drawing a dark one,
/// and the checks show what is see-through.
enum ThumbBackdrop {
  light("Light", Color(0xFFF3F0E8)),
  dark("Dark", Color(0xFF2B2D36)),
  checks("Checks", Color(0xFFE6E6E6));

  final String label;
  final Color colour;
  const ThumbBackdrop(this.label, this.colour);

  ThumbBackdrop get _next => values[(index + 1) % values.length];
}

/// spriteThumbBackdrop is the backdrop every frame tile shows, kept between
/// sittings; read once.
final ValueNotifier<ThumbBackdrop> spriteThumbBackdrop = () {
  var n = ValueNotifier(ThumbBackdrop.light);
  StorageManager.readData("canvasSpriteThumbBackdrop").then((v) {
    if (v is String) n.value = ThumbBackdrop.values.asNameMap()[v] ?? n.value;
  });
  return n;
}();

/// nextSpriteThumbBackdrop moves every frame tile on to the next backdrop.
void nextSpriteThumbBackdrop() {
  spriteThumbBackdrop.value = spriteThumbBackdrop.value._next;
  StorageManager.saveData("canvasSpriteThumbBackdrop", spriteThumbBackdrop.value.name);
}

/// _paintThumbBackdrop fills [box] with the backdrop chosen.
void _paintThumbBackdrop(ui.Canvas canvas, Rect box) {
  var b = spriteThumbBackdrop.value;
  canvas.drawRect(box, ui.Paint()..color = b.colour);
  if (b != ThumbBackdrop.checks) return;
  const cell = 6.0;
  var dark = ui.Paint()..color = const Color(0xFFC9C9C9);
  for (var y = box.top; y < box.bottom; y += cell) {
    for (var x = box.left + (((y - box.top) / cell).floor().isOdd ? cell : 0); x < box.right; x += cell * 2) {
      canvas.drawRect(Rect.fromLTWH(x, y, cell, cell).intersect(box), dark);
    }
  }
}

/// ThumbBackdropPainter is the backdrop behind a frame tile or a drawing's
/// layer: [backdrop], which it repaints for.
class ThumbBackdropPainter extends CustomPainter {
  final ThumbBackdrop backdrop;
  ThumbBackdropPainter(this.backdrop);

  @override
  void paint(ui.Canvas canvas, Size size) => _paintThumbBackdrop(canvas, Offset.zero & size);

  @override
  bool shouldRepaint(ThumbBackdropPainter old) => old.backdrop != backdrop;
}

/// ThumbOnBackdrop is [painter] drawn over the chosen backdrop, rounded,
/// [width] by [height]; redrawn when the backdrop changes.
class ThumbOnBackdrop extends StatelessWidget {
  final double width, height;
  final CustomPainter painter;
  const ThumbOnBackdrop({required this.width, required this.height, required this.painter, super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ThumbBackdrop>(
        valueListenable: spriteThumbBackdrop,
        builder: (context, backdrop, _) => SizedBox(
          width: width,
          height: height,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: CustomPaint(painter: ThumbBackdropPainter(backdrop), foregroundPainter: painter),
          ),
        ),
      );
}

/// thumbBackdropIcon is the icon of the button that moves the backdrop on.
IconData thumbBackdropIcon(ThumbBackdrop b) => switch (b) {
      ThumbBackdrop.light => Icons.light_mode_outlined,
      ThumbBackdrop.dark => Icons.dark_mode_outlined,
      ThumbBackdrop.checks => Icons.grid_on,
    };
