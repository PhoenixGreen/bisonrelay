import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/backdrop.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/background_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/audio_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/character3d_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/line_element.dart';
import 'package:bruig/plugin_system/canvas/model/stage_set.dart';
import 'package:bruig/plugin_system/canvas/model/stage_spot.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/render/stage/stage_camera.dart';
import 'package:bruig/plugin_system/canvas/render/stage/stage_scene.dart';

// stage_painter.dart draws a 3D stage -- its sky, its floor and what the
// floor is made of, its back wall, its light -- and works out where the
// elements standing on it are on the page. Both come from the one camera at
// the one frame, so feet stay on the floor where it is drawn. Where 3D
// cannot be drawn, the floor is still its own texture, laid through the
// camera as the 3D set lays it.

/// StageCameraOf is the camera [stage] is seen through on [frame]: its own,
/// or the one a Camera element makes of it (stageDirectorOf, camera_3d.dart).
/// Whoever draws a frame works it out and hands it on, so the stage, what
/// stands on it and what a press finds all see through the same one.
typedef StageCameraOf = StageCamera Function(
    Carried<StageSet> stage, int frame);

/// ownCamera is a stage's own camera on [frame]: what it is seen through
/// while no Camera element directs it.
StageCamera ownCamera(Carried<StageSet> stage, int frame) =>
    stage.cameraAt(frame);

/// stageView is [stage]'s own camera on [frame], framing the box its
/// carrier gives it.
StageView stageView(Carried<StageSet> stage, int frame) =>
    StageView(stage.box, stage.cameraAt(frame));

/// paintStage draws [stage] as seen on [frame] through [camera] (its own by
/// default), filling [box]: its set in 3D by [images] where it keeps stages
/// (stage_scene.dart), and a plain sketch of sky, floor and wall where 3D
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
      canvas.drawPath(Path()..addPolygon(wall, true), Paint()..color = stage.wallColor);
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
  canvas.drawRect(box,
      Paint()..color = light.tint.withValues(alpha: light.strength));
}

/// lightFilter is [light] laid over a character standing in it, or null
/// where it changes nothing.
ColorFilter? lightFilter(StageLight light) => light.strength <= 0
    ? null
    : ColorFilter.mode(
        light.tint.withValues(alpha: light.strength), BlendMode.srcATop);

/// stageNamed is the stage called [id] in [doc], as drawn: a Background
/// element showing one, or the background behind the canvas shown where it
/// is one, stretched to the page. Null where there is no such stage, or it
/// shows its pattern instead.
Carried<StageSet>? stageNamed(CanvasDocument doc, String id) =>
    _stagesOf(doc.elements, doc.drawnBackground, doc.size.rect)[id];

/// _stagesOf is every stage among [elements] and [backdrop] by id: the
/// background's own under backgroundStageId, which nothing else answers to,
/// and the first Background element showing one under each other id.
Map<String, Carried<StageSet>> _stagesOf(Iterable<CanvasElement> elements,
    CanvasBackground? backdrop, Rect? page) {
  var stages = <String, Carried<StageSet>>{};
  if (backdrop != null && page != null && backdrop.isStage) {
    stages[backgroundStageId] = backdrop.stageOn(page);
  }
  for (var el in elements) {
    if (el is BackgroundElement && el.isStage && el.id != backgroundStageId) {
      stages.putIfAbsent(el.id, () => el.staged);
    }
  }
  return stages;
}

/// stagesIn is every stage a character could stand on: the background's
/// first, then each Background element showing one.
List<({String id, String name})> stagesIn(Iterable<CanvasElement> elements,
        {CanvasBackground? backdrop}) =>
    [
      if (backdrop?.isStage == true)
        (id: backgroundStageId, name: "Canvas background"),
      for (var el in elements)
        if (el is BackgroundElement && el.isStage) (id: el.id, name: el.name),
    ];

/// canStand is whether [e] can stand on a stage: anything on the canvas
/// but a stage itself and scenery behind everything (a sound on the
/// timeline is not on the canvas at all).
bool canStand(CanvasElement e) =>
    !(e is BackgroundElement && (e.isStage || e.isParallax)) &&
    !isTimelineSound(e);

/// Staged is an element standing on a stage, as the camera sees it: the
/// four corners of where it is on the page and the box round them, how far
/// from the camera, and the stage's settings and its view.
class Staged {
  final StageSpot spot;
  final StageSet stage;
  final StageView view;

  /// quad is its corners on the page: top-left, top-right, bottom-right,
  /// bottom-left; box is round them.
  final List<Offset> quad;
  final Rect box;
  final double depth;

  /// foot is where its spot is seen: the point a drag holds it by -- the
  /// middle of its bottom edge, standing; its middle, lying on the floor.
  final Offset foot;

  /// shadow is a standing flat's shadow on the floor, as the camera sees
  /// it, or null: lying down, on the wall, a 3D character -- which casts
  /// its own -- or in a light that throws none.
  final Path? shadow;

  /// matrix lays the element's own box onto the stage, for a flat: see
  /// StageView.perspective. Null for a 3D character, drawn by its own
  /// scene through [view].
  final Float64List? matrix;

  Staged(
      {required this.spot,
      required this.stage,
      required this.view,
      required this.quad,
      required this.depth,
      required this.foot,
      this.shadow,
      this.matrix})
      : box = _around(quad);

  /// footOnStage is where its spot is in stage metres: on the wall's plane
  /// for one hung there, else on the floor at its lift.
  StagePoint get footOnStage => spot.stand == SpotStand.wall
      ? (x: spot.x, y: spot.lift, z: stage.wallZ)
      : (x: spot.x, y: spot.lift, z: spot.z);
}

/// stagedIn is where [e] stands in [doc] on [frame], seen through each
/// stage's own camera: for a question asked once, away from a frame being
/// drawn, which asks its Staging.
Staged? stagedIn(CanvasDocument doc, CanvasElement e, int frame) =>
    Staging.of(doc, frame).of(e);

/// Staging is where everything standing on a stage is on one [frame] of a
/// page of elements, each stage seen through [camera]: worked out once for
/// the frame, and handed to what draws it, marks what is selected on it and
/// finds what is pressed, which each ask it of every element. The
/// background behind the canvas, a stage where it is one, is [backdrop]
/// stretched to [page].
class Staging {
  final List<CanvasElement> _elements;
  final int frame;
  final CanvasBackground? _backdrop;
  final Rect? _page;
  final StageCameraOf camera;

  Staging(this._elements, this.frame,
      {CanvasBackground? backdrop, Rect? page, this.camera = ownCamera})
      : _backdrop = backdrop,
        _page = page;

  /// Staging.of is [doc] on [frame], against the background behind the
  /// canvas shown.
  Staging.of(CanvasDocument doc, int frame,
      {StageCameraOf camera = ownCamera})
      : this(doc.elements, frame,
            backdrop: doc.drawnBackground, page: doc.size.rect, camera: camera);

  late final Map<String, Carried<StageSet>> _stages =
      _stagesOf(_elements, _backdrop, _page);

  /// _staged is each element's answer by id, kept with the element it was
  /// worked out for: one drawn changed (designed, or its fields filled in)
  /// is worked out again.
  final Map<String, (CanvasElement, Staged?)> _staged = {};

  /// stage is the stage called [id] as drawn (see stageNamed).
  Carried<StageSet>? stage(String id) => _stages[id];

  /// at is this on [frame]: the same, or made again for what is drawn on
  /// another clock (the shared canvas's in a run of scenes).
  Staging at(int frame) => frame == this.frame
      ? this
      : Staging(_elements, frame,
          backdrop: _backdrop, page: _page, camera: camera);

  /// among is this over [list] in place of its own elements, its stages
  /// looked for there.
  Staging among(List<CanvasElement> list) => identical(list, _elements)
      ? this
      : Staging(list, frame, backdrop: _backdrop, page: _page, camera: camera);

  /// of is where [e] stands on its stage, or null where it is on the page,
  /// its stage is not there, or the camera cannot see it whole.
  Staged? of(CanvasElement e) {
    var kept = _staged[e.id];
    if (kept != null && identical(kept.$1, e)) return kept.$2;
    var at = _stage(e);
    _staged[e.id] = (e, at);
    return at;
  }

  Staged? _stage(CanvasElement e) {
    var spot = e.spotAt(frame);
    if (spot == null || !canStand(e)) return null;
    var stage = this.stage(spot.stage);
    if (stage == null) return null;
    var view = StageView(stage.box, camera(stage, frame));
    var set = stage.value;
    var turn = spot.facing * math.pi / 180;
    if (e is Character3dElement) {
      // A card as big as a person with their arms out a little, standing on
      // the spot turned to the camera: what is picked and outlined, its feet
      // in the middle of its bottom edge.
      var r = view.right;
      var corners = <SeenPoint>[
        for (var (across, up) in const [
          (-0.45, 1.75),
          (0.45, 1.75),
          (0.45, 0.0),
          (-0.45, 0.0)
        ])
          view.see(spot.x + r.x * across, spot.lift + r.y * across + up,
              spot.z + r.z * across)
      ];
      if (corners.any((p) => p.depth <= StageView.nearest)) return null;
      var feet = view.see(spot.x, spot.lift, spot.z);
      return Staged(
          spot: spot,
          stage: set,
          view: view,
          quad: [for (var p in corners) p.page],
          depth: feet.depth,
          foot: feet.page);
    }
    // A flat: its own box, longer side as long as the spot says, stood up,
    // turned to the camera, laid down or hung on the wall. A straight line's
    // box is given some height or width round its stroke, for a plane.
    var rect = Rect.fromLTWH(e.x, e.y, e.width, e.height);
    var thin = e is LineElement ? math.max(e.strokeWidth * 4, 8.0) : 1.0;
    if (rect.width < thin) {
      rect = Rect.fromCenter(
          center: rect.center, width: thin, height: rect.height);
    }
    if (rect.height < thin) {
      rect = Rect.fromCenter(
          center: rect.center, width: rect.width, height: thin);
    }
    var longest = math.max(rect.width, rect.height);
    var tall = spot.height * rect.height / longest,
        wide = spot.height * rect.width / longest;
    StagePoint across = switch (spot.stand) {
      SpotStand.camera => view.right,
      SpotStand.wall => (x: 1.0, y: 0.0, z: 0.0),
      _ => (x: math.cos(turn), y: 0.0, z: -math.sin(turn)),
    };
    // Its foot in the middle of its bottom edge, and which way is up it.
    StagePoint f = spot.stand == SpotStand.wall
        ? (x: spot.x, y: spot.lift, z: set.wallZ)
        : (
            x: spot.x,
            y: spot.lift + (spot.stand == SpotStand.floor ? 0.005 : 0),
            z: spot.z
          );
    StagePoint up = spot.stand == SpotStand.floor
        ? (x: -math.sin(turn), y: 0.0, z: -math.cos(turn))
        : (x: 0.0, y: 1.0, z: 0.0);
    StagePoint at(double a, double u) => f + across * a + up * u;
    var tl = at(-wide / 2, tall), tr = at(wide / 2, tall);
    var br = at(wide / 2, 0), bl = at(-wide / 2, 0);
    var seen = [for (var c in [tl, tr, br, bl]) view.see(c.x, c.y, c.z)];
    if (seen.any((p) => p.depth <= StageView.nearest)) return null;
    var matrix = view.perspective(rect, tl, tr, bl);
    if (matrix == null) return null;
    var middle = view.see(
        f.x + up.x * tall / 2, f.y + up.y * tall / 2, f.z + up.z * tall / 2);
    var foot = spot.stand == SpotStand.floor
        ? middle.page
        : view.see(f.x, f.y, f.z).page;
    // Standing, it throws a shadow on the floor under it: as wide as it is,
    // a little deep, pushed the way the light throws it.
    Path? shadow;
    if (set.light.shadows &&
        (spot.stand == SpotStand.upright || spot.stand == SpotStand.camera)) {
      var deep = math.max(0.12, math.min(wide, tall) * 0.14);
      var push = tall * set.light.shadowSlant * 0.25;
      var points = <Offset>[];
      for (var k = 0; k < 24; k++) {
        var a = k / 24 * 2 * math.pi;
        var side = math.cos(a) * wide * 0.52, depth = math.sin(a) * deep;
        var p = view.see(f.x + across.x * side - across.z * depth + push, 0,
            f.z + across.z * side + across.x * depth);
        if (p.depth <= StageView.nearest) break;
        points.add(p.page);
      }
      if (points.length == 24) shadow = Path()..addPolygon(points, true);
    }
    return Staged(
        spot: spot,
        stage: set,
        view: view,
        quad: [for (var p in seen) p.page],
        depth: middle.depth,
        foot: foot,
        shadow: shadow,
        matrix: matrix);
  }

  /// inOrder is its elements in drawing order: each element standing on a
  /// stage drawn just after its stage, furthest from the camera first, so
  /// the nearer stand in front however the camera moves. Those on the
  /// background's own stage come first, since that stage is behind
  /// everything.
  List<CanvasElement> get inOrder {
    var onStages = <String, List<(double, CanvasElement)>>{};
    for (var e in _elements) {
      if (e.base.spot == null) continue;
      var at = of(e);
      if (at == null) continue;
      (onStages[at.spot.stage] ??= []).add((at.depth, e));
    }
    if (onStages.isEmpty) return _elements;
    var moved = {
      for (var list in onStages.values)
        for (var (_, e) in list) e.id
    };
    var out = <CanvasElement>[];
    if (onStages[backgroundStageId] case var list?) {
      list.sort((a, b) => b.$1.compareTo(a.$1));
      out.addAll([for (var (_, c) in list) c]);
    }
    for (var e in _elements) {
      if (moved.contains(e.id)) continue;
      out.add(e);
      if (onStages[e.id] case var list?) {
        list.sort((a, b) => b.$1.compareTo(a.$1));
        out.addAll([for (var (_, c) in list) c]);
      }
    }
    return out;
  }
}

Rect _around(List<Offset> points) => Rect.fromLTRB(
    points.map((p) => p.dx).reduce(math.min),
    points.map((p) => p.dy).reduce(math.min),
    points.map((p) => p.dx).reduce(math.max),
    points.map((p) => p.dy).reduce(math.max));
