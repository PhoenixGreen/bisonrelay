import 'dart:math' as math;
import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/backdrop.dart';
import 'package:bruig/plugin_system/canvas/model/stage_camera.dart';
import 'package:bruig/plugin_system/canvas/model/stage_set.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/render/stage3d/stage3d_scene.dart';
import 'package:bruig/plugin_system/canvas/render/stage3d/stage3d_staging.dart';
import 'package:bruig/plugin_system/canvas/render/stage3d/stage3d_view.dart';

// stage3d_painter.dart draws a 3D stage -- its sky, its floor and what the
// floor is made of, its back wall, its light -- through the camera that
// places what stands on it (stage3d_staging.dart), so feet stay on the
// floor where it is drawn. Where 3D cannot be drawn, the floor is still its
// own texture, laid through the camera as the 3D set lays it.

/// paintStage draws [stage] as seen on [frame] through [camera] (its own by
/// default), filling [box]: its set in 3D by [images] where it keeps stages
/// (stage3d_scene.dart), and a plain sketch of sky, floor and wall where 3D
/// cannot be drawn, or not yet.
void paintStage(Canvas canvas, Rect box, Carried<StageSet> stage, int frame,
    {CanvasImageSource? images, StageCameraOf camera = ownCamera}) {
  var seen = camera(stage, frame);
  var source = images is CanvasStageSource ? images as CanvasStageSource : null;
  var scene = source?.resolveStage(stage.id);
  if (scene != null) {
    // As many pixels as the box covers, at the canvas's own scale.
    var m = canvas.getTransform();
    var scale = math.sqrt(m[0] * m[0] + m[1] * m[1]);
    var most = 4096 / math.max(box.width, box.height);
    scene.paint(canvas, box, stage.value, seen,
        pixelRatio: scale.clamp(0.25, math.max(0.25, most)));
  } else {
    _sketch(canvas, box, stage.value, seen);
  }
  canvas.save();
  canvas.clipRect(box);
  _light(canvas, box, stage.value.light);
  canvas.restore();
}

/// _sketch is [stage] where 3D cannot be drawn: its sky and its wall in
/// their colours and its floor's texture, through [camera], so what
/// stands on it is where it will be.
void _sketch(Canvas canvas, Rect box, StageSet stage, StageCamera camera) {
  var view = StageView(box, camera);
  var s = stage.size;
  canvas.save();
  canvas.clipRect(box);
  canvas.drawRect(box, Paint()..color = stage.sky);
  if (stage.wall) {
    const h = StageSet.wallHeight;
    var wall = view.polygon([
      (x: -s, y: 0, z: -s),
      (x: s, y: 0, z: -s),
      (x: s, y: h, z: -s),
      (x: -s, y: h, z: -s)
    ]);
    if (wall.length >= 3) {
      canvas.drawPath(
          Path()..addPolygon(wall, true), Paint()..color = stage.wallColor);
    }
  }
  var floor = view.polygon([
    (x: -s, y: 0, z: -s),
    (x: s, y: 0, z: -s),
    (x: s, y: 0, z: s),
    (x: -s, y: 0, z: s)
  ]);
  if (floor.length >= 3) {
    var path = Path()..addPolygon(floor, true);
    canvas.drawPath(path, Paint()..color = stage.floor);
    canvas.clipPath(path);
    _layFloor(canvas, view, stage);
  }
  canvas.restore();
}

/// _layFloor lays [stage]'s floor texture on its floor as [view] sees it:
/// whole where all of the floor is in front of the lens, else in pieces,
/// each laid where all of it is, the plain floor showing where none is.
/// The texture is its shading alone, multiplied into the floor's colour.
void _layFloor(Canvas canvas, StageView view, StageSet stage) {
  if (stage.pattern == FloorPattern.plain) return;
  var image = _floorShading(stage);
  var s = stage.size, w = image.width.toDouble(), h = image.height.toDouble();
  var paint = Paint()
    ..filterQuality = FilterQuality.medium
    ..blendMode = BlendMode.modulate;
  // A piece of the texture, its pixels laid on the floor's metres.
  bool lay(Rect piece) {
    StagePoint at(double x, double y) =>
        (x: -s + 2 * s * x / w, y: 0, z: -s + 2 * s * y / h);
    var m = view.perspective(piece, at(piece.left, piece.top),
        at(piece.right, piece.top), at(piece.left, piece.bottom));
    if (m == null) return false;
    canvas.save();
    canvas.transform(m);
    canvas.drawImageRect(image, piece, piece, paint);
    canvas.restore();
    return true;
  }

  if (lay(Rect.fromLTWH(0, 0, w, h))) return;
  const n = 8;
  for (var j = 0; j < n; j++) {
    for (var i = 0; i < n; i++) {
      lay(Rect.fromLTWH(w * i / n, h * j / n, w / n, h / n));
    }
  }
}

/// _floors are the sketch's floor shadings as pictures, by pattern and
/// size: one costs milliseconds to make, the panel draws five, and a stage
/// drawn without 3D draws its floor every frame. Without its colour, a
/// colour dragged makes none again.
final Map<(FloorPattern, double), Image> _floors = {};

/// _sketchFloorPixels is how many pixels across a sketch's floor texture is
/// at most: plenty for a panel tile or a stand-in, half the 3D set's.
const _sketchFloorPixels = 512;

/// _white is the floor a shading is made on, so it is the floor's texture
/// with nothing of its colour.
const _white = Color(0xFFFFFFFF);

Image _floorShading(StageSet stage) {
  var key = (stage.pattern, stage.size);
  var kept = _floors[key];
  if (kept != null) return kept;
  var (px, w, h) =
      floorTexture(stage.copyWith(floor: _white), most: _sketchFloorPixels);
  // Made a picture as white and, down each column, every run of shade: a
  // grass blade or a board's edge runs down the floor. (Pixels cannot be
  // made a picture at once where Flutter draws with Skia.)
  var rec = PictureRecorder();
  var canvas = Canvas(rec);
  var paint = Paint()..isAntiAlias = false;
  canvas.drawRect(
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), paint..color = _white);
  var word = px.buffer.asUint32List();
  for (var x = 0; x < w; x++) {
    var y = 0;
    while (y < h) {
      var c = word[y * w + x];
      var end = y + 1;
      while (end < h && word[end * w + x] == c) {
        end++;
      }
      // All four bytes 255 is white, whichever way round they are read.
      if (c != 0xFFFFFFFF) {
        var i = (y * w + x) * 4;
        paint.color = Color.fromARGB(px[i + 3], px[i], px[i + 1], px[i + 2]);
        canvas.drawRect(
            Rect.fromLTRB(x.toDouble(), y.toDouble(), x + 1.0, end.toDouble()),
            paint);
      }
      y = end;
    }
  }
  var picture = rec.endRecording();
  var image = picture.toImageSync(w, h);
  picture.dispose();
  if (_floors.length >= 6) _floors.remove(_floors.keys.first)?.dispose();
  return _floors[key] = image;
}

/// clearStageFloors lets go of the sketch's floor textures: see
/// clearRenderCaches.
void clearStageFloors() {
  for (var image in _floors.values) {
    image.dispose();
  }
  _floors.clear();
}

void _light(Canvas canvas, Rect box, StageLight light) {
  if (light.strength <= 0) return;
  canvas.drawRect(
      box, Paint()..color = light.tint.withValues(alpha: light.strength));
}

/// lightFilter is [light] laid over a character standing in it, or null
/// where it changes nothing.
ColorFilter? lightFilter(StageLight light) => light.strength <= 0
    ? null
    : ColorFilter.mode(
        light.tint.withValues(alpha: light.strength), BlendMode.srcATop);
