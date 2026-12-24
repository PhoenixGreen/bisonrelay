import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/elements/camera_element.dart';
import 'package:bruig/plugin_system/canvas/model/stage_set.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart';
import 'package:bruig/plugin_system/canvas/render/motion_document.dart';
import 'package:bruig/plugin_system/canvas/render/motion_pose.dart';
import 'package:bruig/plugin_system/canvas/render/stage/stage_camera.dart';

// camera_3d.dart is a Camera element in a scene on a 3D stage: the stage's
// camera from the Camera's view (or the stage's), moved by its clips. A turn
// orbits round what it looks at; a size dollies it (2 is half as far); an
// "on" another element aims it at that element's stage spot as far as the
// clip has got; across and down without a place (a shake) pan it. Used while
// playing, exporting and looking through it; editing uses the stage's own.

/// camera3dAt is what [cam] makes of a stage's [own] camera, framing [box],
/// on [frame] of [doc].
StageCamera camera3dAt(
    CameraElement cam, StageCamera own, Rect box, int frame, CanvasDocument doc,
    {LiveMotion? live}) {
  var base = cam.view ?? own;
  var pose = poseWithMotion(cam, frame, doc, live: live);
  var yaw = base.yaw + pose.rotate;
  var distance = base.distance / math.max(0.05, pose.scale);
  var (tx, ty, tz) = (base.tx, base.ty, base.tz);
  var aim = _aim(cam, frame, doc, pose.dx, pose.dy);
  if (aim != null) {
    var (spot, f) = aim;
    tx += (spot.$1 - tx) * f;
    ty += (spot.$2 - ty) * f;
    tz += (spot.$3 - tz) * f;
  } else if (pose.dx != 0 || pose.dy != 0) {
    // Panned in the picture's plane: across along the camera's right.
    var view = StageView(box, base.copyWith(yaw: yaw));
    var hfov = 2 * math.atan(36 / (2 * base.lens));
    var metres =
        2 * distance * math.tan(hfov / 2) / math.max(1, doc.size.rect.width);
    var (rx, _, rz) = view.right;
    tx += rx * pose.dx * metres;
    tz += rz * pose.dx * metres;
    ty -= pose.dy * metres;
  }
  return base.copyWith(yaw: yaw, distance: distance, tx: tx, ty: ty, tz: tz);
}

/// _aim is the stage spot [cam]'s clip aims at on [frame] (an "on" place in
/// its x keys) and how far along to it, from [dx] and [dy] against the whole
/// move; null where it aims at nothing.
((double, double, double), double)? _aim(
    CameraElement cam, int frame, CanvasDocument doc, double dx, double dy) {
  var motion = cam.base.motion;
  if (motion.isEmpty) return null;
  // The clip whose place it is: the one playing, or the last before it.
  var t = frame / math.max(1, doc.frameRate);
  var times = motionTimesOf(doc);
  MotionClip? clip;
  var latest = double.negativeInfinity;
  for (var p in motion.placed) {
    var span = times.span(p.id);
    var c = motion.clip(p.clip);
    if (span == null || c == null || span.start > t + 1e-9) continue;
    if (span.start >= latest) {
      latest = span.start;
      clip = c;
    }
  }
  String? target;
  for (var k in clip?.keys[MotionProp.x] ?? const <MotionKey>[]) {
    if (k.value case MotionPlace(kind: MotionPlaceKind.on, target: var named)
        when named.isNotEmpty) {
      target = named;
    }
  }
  if (clip == null || target == null) return null;
  var who = doc.elementById(target);
  var spot = who?.spotAt(frame);
  if (who == null || spot == null) return null;
  // How far along: the move made of the whole way there.
  var scene = motionSceneOf(doc, frame);
  var self = boxOf(cam);
  var whole = MotionPlace(MotionPlaceKind.on, target: target);
  var wx = motionValue(clip, MotionProp.x, whole, self, scene);
  var wy = motionValue(clip, MotionProp.y, whole, self, scene);
  var f = wx.abs() > 1
      ? dx / wx
      : wy.abs() > 1
          ? dy / wy
          : 1.0;
  return ((spot.x, spot.lift, spot.z), f.clamp(0.0, 1.0));
}

/// directedBy runs [paint] with [doc]'s Camera directing every 3D stage
/// drawn, then puts the stages back on their own cameras.
T directedBy<T>(CanvasDocument doc, LiveMotion? live, T Function() paint) {
  var cam = cameraOf(doc);
  if (cam == null || !isStageScene(doc)) return paint();
  var was = StageSet.director;
  StageSet.director =
      (own, box, frame) => camera3dAt(cam, own, box, frame, doc, live: live);
  try {
    return paint();
  } finally {
    StageSet.director = was;
  }
}
