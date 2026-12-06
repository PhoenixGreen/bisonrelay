import 'dart:math' as math;
import 'dart:ui' as ui;
import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';

// sprite_painter.dart draws a Sprite element: the frame of its sheet its
// action has reached, facing the way it faces. See sprite_element.dart.

/// SpritePaintView is what the renderer needs to show a sprite being
/// painted: the frame, its live pixels, the frame before it to show
/// faintly, and whether to rule the pixels. See
/// ui/drawing/sprite_painting.dart.
typedef SpritePaintView = ({int frame, ui.Image? live, int? onion, bool grid});

/// spritePaintingOf is how a sprite being painted in the editor is shown,
/// set by the editor; null for one not being painted.
SpritePaintView? Function(SpriteElement e)? spritePaintingOf;

/// SpriteOnion is a sprite frame being drawn in the Vector editor: the part
/// (the sprite's own id or a layer's) whose frames before and after it are
/// shown, tinted, under the drawing, in place of the part's own frame; and
/// [own], the frame being drawn, shown as a faint grey ghost of where it
/// stood (seen once the drawing is posed or moved off it), or null.
typedef SpriteOnion = ({String part, int? before, int? after, int? own});

/// spriteOnionOf is how a sprite whose frame is being edited is shown, set
/// by the editor; null for one not being edited.
SpriteOnion? Function(SpriteElement e)? spriteOnionOf;

/// onionBefore and onionAfter are the tints of the frames before and after
/// the one being drawn, as animators' light tables colour them.
const onionBefore = Color(0xFFE5484D), onionAfter = Color(0xFF3E8EF7);

/// onionFrames are the frames of [part] either side of [frame]: in the
/// animation it is in (its picked one first), round to the start for one
/// that loops; else the frames numbered either side.
(int?, int?) onionFrames(SpriteElement part, int frame) {
  var actions = [
    if (part.actionNamed(part.action) case var a?) a,
    ...part.actions.where((a) => a.name != part.action),
  ];
  for (var a in actions) {
    for (var list in a.frames.values) {
      var k = list.indexOf(frame);
      if (k < 0 || list.length < 2) continue;
      int? at(int i) {
        if (i >= 0 && i < list.length) return list[i];
        if (!a.loop || list.length < 3) return null;
        return list[i % list.length];
      }

      return (at(k - 1), at(k + 1));
    }
  }
  return (frame > 0 ? frame - 1 : null, frame + 1 < part.frameCount ? frame + 1 : null);
}

/// onionGhost is the tint of the frame being drawn as it was, under the
/// drawing: unseen while the drawing lies over it, a faint grey shadow of
/// where it stood once the drawing is posed or moved away.
const onionGhost = Color(0xFF9AA0A6);

/// _paintOnion draws [part]'s frame [own] as a faint grey ghost and its
/// frames either side of the one being drawn, each a flat see-through tint
/// of itself.
void _paintOnion(Canvas canvas, Rect box, SpriteElement part, SpriteOnion onion, bool flipped,
    CanvasImageSource? images, {int? own}) {
  if (own != null) {
    canvas.saveLayer(
        null,
        Paint()
          ..colorFilter = const ColorFilter.mode(onionGhost, BlendMode.srcIn)
          ..color = const Color(0x55000000));
    paintSpriteFrame(canvas, box, part, own, flipped, images);
    canvas.restore();
  }
  for (var (frame, tint) in [(onion.before, onionBefore), (onion.after, onionAfter)]) {
    if (frame == null) continue;
    canvas.saveLayer(
        null,
        Paint()
          ..colorFilter = ColorFilter.mode(tint, BlendMode.srcIn)
          ..color = const Color(0x99000000));
    paintSpriteFrame(canvas, box, part, frame, flipped, images);
    canvas.restore();
  }
}

/// paintSprite draws [e] in [box] on [frame] of a canvas played at
/// [frameRate]: its frame as big as the box allows, standing on the box's
/// bottom, its pixels square when it is pixel art. A sprite with no sheet
/// yet, or one still being read, is a dashed outline of a figure. With
/// [editing], one being painted is shown as its painter shows it.
void paintSprite(Canvas canvas, Rect box, SpriteElement e, int frame,
    {int frameRate = 12,
    CanvasImageSource? images,
    bool editing = false,
    double Function(int frame)? dxAt}) {
  var image = e.hasSheet ? images?.resolve(e.sheet, const BackgroundRemoval()) : null;
  var view = editing ? spritePaintingOf?.call(e) : null;
  if (view != null) {
    var sheet = view.live ?? image;
    if (sheet != null) {
      _paintPainted(canvas, box, e, sheet, view);
      return;
    }
  }
  var at = e.sheetFrameAt(frame, frameRate, dxAt: dxAt);
  var onion = editing ? spriteOnionOf?.call(e) : null;
  if (onion != null && onion.part == e.id) {
    _paintOnion(canvas, box, e, onion, at?.$2 ?? false, images, own: onion.own);
  } else if (at == null || !e.hasFrames) {
    if (e.layers.isEmpty) _paintEmpty(canvas, box);
  } else if (!paintSpriteFrame(canvas, box, e, at.$1, at.$2, images) && e.layers.isEmpty) {
    _paintEmpty(canvas, box);
    return;
  }
  // Its layers over it, in the same box, turned as it is turned; placed as
  // it faces and drawn as it faces (a mouth's side drawing facing
  // sideways), and a mouth or eyes not seen from behind.
  var flipped = at?.$2 ?? false;
  var facing = e.directions ? e.facingAt(frame, dxAt: dxAt) : SpriteFacing.front;
  for (var layer in e.layers) {
    if (!layer.visible || !layer.hasFrames) continue;
    if (facing == SpriteFacing.back && (identical(layer, e.mouthLayer) || identical(layer, e.eyesLayer))) continue;
    // A side drawing of its own, facing sideways: drawn as its own frames
    // say, mirrored for the other side -- not again as the sprite is. Else
    // as it always was, mirrored with the sprite.
    var sideways = facing == SpriteFacing.left || facing == SpriteFacing.right;
    var sided = sideways && sideDrawnAt(layer, frame, frameRate, facing);
    var l = sided ? layer.sheetFrameAt(frame, frameRate, asFacing: facing) : layer.sheetFrameAt(frame, frameRate);
    if (l == null) continue;
    var drawFlipped = sided ? l.$2 : flipped != l.$2;
    var spot = placedIn(layer, box, mirrored: flipped, facing: facing);
    // A mouth or eyes with no side drawing, facing sideways: the front one,
    // narrowed, as a face turned away shows less of them.
    if (sideways && !sided && isFacePart(layer)) {
      spot = Rect.fromCenter(center: spot.center, width: spot.width * 0.55, height: spot.height);
    }
    // Turned about its middle, the other way with the sprite turned.
    var turn = layer.place == null ? 0.0 : turnedIn(layer, facing: facing) * (flipped ? -1 : 1);
    if (turn != 0) {
      canvas.save();
      canvas.translate(spot.center.dx, spot.center.dy);
      canvas.rotate(turn * math.pi / 180);
      canvas.translate(-spot.center.dx, -spot.center.dy);
    }
    if (onion != null && onion.part == layer.id) {
      _paintOnion(canvas, spot, layer, onion, drawFlipped, images, own: onion.own);
    } else {
      paintSpriteFrame(canvas, spot, layer, l.$1, drawFlipped, images);
    }
    if (turn != 0) canvas.restore();
  }
}

/// paintSpriteFrame draws frame [index] of [e] fitted into [box], standing on its
/// bottom: a piece of its sheet, or one of its drawings. False when it has
/// nothing to draw yet (the picture is still being read).
bool paintSpriteFrame(Canvas canvas, Rect box, SpriteElement e, int index, bool flipped, CanvasImageSource? images) {
  void turn(Rect dst) {
    if (!flipped) return;
    canvas.translate(dst.center.dx, 0);
    canvas.scale(-1, 1);
    canvas.translate(-dst.center.dx, 0);
  }

  if (e.drawsVectors) {
    var id = e.vectorFrames[index.clamp(0, e.vectorFrames.length - 1)];
    var drawing = images?.resolveVector(id);
    if (drawing == null) return false;
    var size = drawing.size;
    var dst = (e.place == null ? spriteFit : spriteFitCentred)(size, box);
    canvas.save();
    turn(dst);
    canvas.translate(dst.left, dst.top);
    canvas.scale(dst.width / size.width, dst.height / size.height);
    var p = spritePaint(e);
    var layered = e.tint != null || e.glow;
    if (layered) canvas.saveLayer(Offset.zero & size, p);
    canvas.drawPicture(drawing.picture);
    if (layered) canvas.restore();
    canvas.restore();
    return true;
  }
  var image = e.hasSheet ? images?.resolve(e.sheet, const BackgroundRemoval()) : null;
  if (image == null) return false;
  var src = spriteSource(e, index, image);
  if (src.isEmpty) return true;
  var dst = (e.place == null ? spriteFit : spriteFitCentred)(src.size, box);
  canvas.save();
  turn(dst);
  canvas.drawImageRect(image, src, dst, spritePaint(e));
  canvas.restore();
  return true;
}

/// spritePaint is how [e]'s frames are laid on: square pixels or smooth,
/// tinted, and as light when it glows.
Paint spritePaint(SpriteElement e) {
  var p = Paint()..filterQuality = e.pixelArt ? FilterQuality.none : FilterQuality.medium;
  if (e.tint case var t?) p.colorFilter = ColorFilter.mode(t, BlendMode.modulate);
  if (e.glow) p.blendMode = BlendMode.screen;
  return p;
}

/// _paintPainted shows [e] being painted: the frame painted, still, on a
/// board of squares where it is clear, the frame before it faint under it,
/// and the pixels ruled where they are big enough to see.
void _paintPainted(Canvas canvas, Rect box, SpriteElement e, ui.Image sheet, SpritePaintView view) {
  var src = spriteSource(e, view.frame, sheet);
  if (src.isEmpty) return;
  var dst = spriteFit(src.size, box);
  canvas.save();
  canvas.clipRect(dst);
  var square = math.max(4.0, dst.width / math.max(1, src.width) * 2);
  var light = Paint()..color = const Color(0xFFF2F2F4), dark = Paint()..color = const Color(0xFFDADCE2);
  canvas.drawRect(dst, light);
  for (var y = 0; y * square < dst.height; y++) {
    for (var x = 0; x * square < dst.width; x++) {
      if ((x + y).isOdd) {
        canvas.drawRect(Rect.fromLTWH(dst.left + x * square, dst.top + y * square, square, square), dark);
      }
    }
  }
  canvas.restore();
  var pixel = Paint()..filterQuality = FilterQuality.none;
  if (view.onion case var before?) {
    canvas.drawImageRect(sheet, spriteSource(e, before, sheet), dst,
        Paint()
          ..filterQuality = FilterQuality.none
          ..color = const Color(0x55000000));
  }
  canvas.drawImageRect(sheet, src, dst, pixel);
  // Each pixel ruled, where one is big enough to see the lines between.
  var cell = dst.width / src.width;
  if (view.grid && cell >= 5) {
    var rule = Paint()
      ..strokeWidth = 1
      ..color = const Color(0x22000000);
    for (var x = 1; x < src.width; x++) {
      canvas.drawLine(Offset(dst.left + x * cell, dst.top), Offset(dst.left + x * cell, dst.bottom), rule);
    }
    for (var y = 1; y < src.height; y++) {
      canvas.drawLine(Offset(dst.left, dst.top + y * cell), Offset(dst.right, dst.top + y * cell), rule);
    }
  }
  canvas.drawRect(
      dst,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0x553D7EFF));
}

/// spriteSource is where frame [index] of [e] is on [image]: as [e] slices
/// its sheet, scaled to the picture as stored -- a sheet stored smaller or
/// larger than it was measured is still sliced the same.
Rect spriteSource(SpriteElement e, int index, ui.Image image) {
  var r = e.frameRect(index);
  var sx = image.width / math.max(1, e.sheetW), sy = image.height / math.max(1, e.sheetH);
  return Rect.fromLTWH(r.left * sx, r.top * sy, r.width * sx, r.height * sy)
      .intersect(Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()));
}



void _paintEmpty(Canvas canvas, Rect box) {
  var line = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = math.max(1.0, box.shortestSide * 0.012)
    ..color = const Color(0x998A8F99);
  var path = Path()..addRRect(RRect.fromRectAndRadius(box.deflate(2), Radius.circular(box.shortestSide * 0.06)));
  for (var m in path.computeMetrics()) {
    var dash = box.shortestSide * 0.05;
    for (var d = 0.0; d < m.length; d += dash * 2) {
      canvas.drawPath(m.extractPath(d, d + dash), line);
    }
  }
  // A running figure, plainly drawn.
  var c = box.center, u = box.shortestSide * 0.1;
  var figure = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = math.max(1.5, u * 0.35)
    ..strokeCap = StrokeCap.round
    ..color = const Color(0x998A8F99);
  canvas.drawCircle(c + Offset(u * 0.4, -u * 1.9), u * 0.45, figure);
  canvas.drawLine(c + Offset(u * 0.2, -u * 1.3), c + Offset(-u * 0.2, u * 0.3), figure);
  canvas.drawPath(
      Path()
        ..moveTo(c.dx - u * 0.9, c.dy - u * 0.3)
        ..lineTo(c.dx + u * 0.1, c.dy - u * 1.0)
        ..lineTo(c.dx + u * 1.0, c.dy - u * 0.4),
      figure);
  canvas.drawPath(
      Path()
        ..moveTo(c.dx - u * 1.0, c.dy + u * 1.6)
        ..lineTo(c.dx - u * 0.2, c.dy + u * 0.3)
        ..lineTo(c.dx + u * 0.5, c.dy + u * 1.0)
        ..lineTo(c.dx + u * 0.4, c.dy + u * 1.8),
      figure);
}
