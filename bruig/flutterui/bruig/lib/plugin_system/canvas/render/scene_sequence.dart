import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/render/camera_3d.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_scene.dart';
import 'package:bruig/plugin_system/canvas/model/morph_pairs.dart';
import 'package:bruig/plugin_system/canvas/model/elements/audio_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/counter_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/metronome_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/video_element.dart';
import 'package:bruig/plugin_system/canvas/render/motion_document.dart'
    show sceneFraming, LiveMotion;
import 'package:bruig/plugin_system/canvas/render/audio_painter.dart';
import 'package:bruig/plugin_system/canvas/render/metronome_painter.dart'
    show MetronomeShow;
import 'package:bruig/plugin_system/canvas/render/video_painter.dart';

import 'package:bruig/plugin_system/canvas/render/procedural_cache.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/render/transition_covers.dart';
import 'package:flutter/painting.dart';

// scene_sequence.dart plays a document through: every scene in order, and
// whatever is drawn between them. The preview, the transport and the export
// all use it, so an export cannot disagree with the screen.
//
// A transition is two scenes and an effect, never one scene with an effect
// applied: both canvases stay real, so a cross fade fades and a push pushes.

/// SequencePlace is where a moment in the whole document falls: which scene,
/// which frame of it, and whether a transition is running.
class SequencePlace {
  /// scene is the scene showing, and frame the frame of it.
  final int scene;
  final int frame;

  /// next is the scene coming in, or -1 when nothing is.
  final int next;

  final int nextFrame;

  /// through is how far the transition has got, 0 to 1.
  final double through;

  const SequencePlace({
    required this.scene,
    required this.frame,
    this.next = -1,
    this.nextFrame = 0,
    this.through = 0,
  });

  bool get changing => next >= 0;
}

/// placeInSequence is where [at] falls in the document's whole run. Frames a
/// transition overlaps belong to both scenes -- see
/// CanvasDocument.sequenceFrames.
SequencePlace placeInSequence(CanvasDocument doc, int at) {
  var scenes = doc.allScenes;
  if (scenes.isEmpty) return const SequencePlace(scene: 0, frame: 0);

  var want = math.max(0, at);
  var start = 0;
  for (var i = 0; i < scenes.length; i++) {
    var scene = scenes[i];
    var (advance: over, shared: held, transition: runs) = doc.sceneStep(i);
    var local = want - start;

    if (i == scenes.length - 1) {
      return SequencePlace(
          scene: i, frame: math.min(math.max(0, local), scene.frames - 1));
    }

    // The transition begins where the two scenes start sharing frames, or at
    // the end of this scene when they share none, and runs its full length
    // even past the overlap.
    var begins = scene.frames - held;
    if (runs > 0 && local >= begins && local < begins + runs) {
      var into = local - begins;
      return SequencePlace(
        scene: i,
        // Both scenes play for the frames they share and are held either
        // side: the one leaving on its last frame, the one arriving on the
        // frame it has reached.
        frame: math.min(local, scene.frames - 1),
        next: i + 1,
        nextFrame: held == 0 ? 0 : math.min(into, held - 1),
        through: (into + 1) / runs,
      );
    }

    if (local < scene.frames) {
      return SequencePlace(scene: i, frame: math.max(0, local));
    }

    start += over;
  }

  var last = scenes.length - 1;
  return SequencePlace(scene: last, frame: scenes[last].frames - 1);
}

/// paintSequenceFrame draws the whole document at one moment of its run.
void paintSequenceFrame(
  ui.Canvas canvas,
  CanvasDocument doc,
  int at, {
  CanvasImageSource? images,

  /// backgrounds holds a raster for each canvas on screen -- during a
  /// transition, two -- or a generated backdrop is remade every frame. See
  /// ProceduralCache.
  ProceduralCache? backgrounds,

  /// audioState and videoShow are what the media on screen are doing, so
  /// videos move rather than show posters. Null in an export.
  AudioState Function(AudioElement)? audioState,
  VideoShow Function(VideoElement)? videoShow,

  /// backdrop is the shared background already rasterised for an export
  /// (see ExportBackdrop). Null draws each scene's own.
  ui.Image? backdrop,

  /// backdropOf is a scene's own background already rasterised, where the
  /// scenes differ (ExportBackdrop.forScene); null draws each as it goes.
  ui.Image? Function(int scene)? backdropOf,

  /// liveMotion, counterValue and metronomeShow are what plays from slots,
  /// what live counters show and how each metronome is going, so a run of
  /// scenes is drawn as one scene is. Null in an export, which plays the
  /// timeline alone.
  LiveMotion? liveMotion,
  double Function(CounterElement)? counterValue,
  MetronomeShow Function(MetronomeElement)? metronomeShow,

  /// exporting: see paintCanvasDocument.
  bool exporting = false,
}) {
  var place = placeInSequence(doc, at);
  var scenes = doc.allScenes;
  if (scenes.isEmpty) return;

  // The scene after this one, ready before its transition asks for it.
  if (backgrounds != null) {
    var after = (place.changing ? place.next : place.scene) + 1;
    if (after < scenes.length) {
      _warmBackdrop(canvas, doc, after, backgrounds, images);
    }
  }

  /// drawScene draws scene [index] at [frame]: without the elements
  /// [leaveOut], or with [only] that one, and nothing else (a Morph's).
  void drawScene(int index, int frame,
      {Set<String> leaveOut = const {}, String? only}) {
    // Each scene's own backdrop (CanvasDocument.backgroundOf), not the
    // document's, which is whichever scene was edited last.
    var shown = doc
        .goToScene(index)
        .copyWith(onMaster: false, background: doc.backgroundOf(index));
    if (only != null) {
      shown = shown.copyWith(masterOn: false, elements: [
        for (var e in shown.elements)
          if (e.id == only) e
      ]);
    } else if (leaveOut.isNotEmpty) {
      shown = shown.copyWith(elements: [
        for (var e in shown.elements)
          if (!leaveOut.contains(e.id)) e
      ]);
    }
    directedBy(
        shown,
        liveMotion,
        () => paintCanvasDocument(canvas, shown,
            frame: frame,
            images: images,
            backgrounds: backgrounds,
            audioState: audioState,
            videoShow: videoShow,
            backdrop: backdropOf?.call(index) ?? backdrop,
            liveMotion: liveMotion,
            counterValue: counterValue,
            metronomeShow: metronomeShow,
            exporting: exporting,
            part: only == null ? CanvasPaintPart.all : CanvasPaintPart.contents,
            // Its Camera, which takes over, or its slow move.
            camera: sceneFraming(shown, frame, live: liveMotion)));
  }

  if (!place.changing) {
    drawScene(place.scene, place.frame);
    return;
  }

  var over = doc.transitionAfter(place.scene);
  var t = over.ease.apply(place.through.clamp(0.0, 1.0));
  var page = doc.size.rect;

  if (over.kind == SceneTransitionKind.morph) {
    // As drawScene sees them: the scene being edited as it is now.
    var a = doc.goToScene(place.scene).elements;
    var b = doc.goToScene(place.next).elements;
    var pairs = morphPairs(a, b);
    // The rest cross fades, under what is carried across.
    var leaving = {for (var (x, _) in pairs) x};
    var arriving = {for (var (_, y) in pairs) y};
    drawScene(place.scene, place.frame, leaveOut: leaving);
    _faded(canvas, page, t,
        () => drawScene(place.next, place.nextFrame, leaveOut: arriving));
    for (var (x, y) in pairs) {
      var from = a.firstWhere((e) => e.id == x);
      var to = b.firstWhere((e) => e.id == y);
      _paintMorphed(canvas, from, to, t,
          from: () => drawScene(place.scene, place.frame, only: x),
          to: () => drawScene(place.next, place.nextFrame, only: y));
    }
    return;
  }

  paintTransition(
    canvas,
    page,
    over,
    t,
    from: () => drawScene(place.scene, place.frame),
    to: () => drawScene(place.next, place.nextFrame),
  );
}

/// _paintMorphed draws [from] on its way to being [to], [t] of the way: each
/// as its scene draws it, laid in the box between theirs, turned between
/// their turns. The one leaving is there, whole, under the one arriving
/// until half way; the one arriving shows over it from the start, so it
/// never thins as two half-seen copies would.
void _paintMorphed(ui.Canvas canvas, CanvasElement a, CanvasElement b, double t,
    {required void Function() from, required void Function() to}) {
  var ra = Rect.fromLTWH(a.x, a.y, a.width, a.height);
  var rb = Rect.fromLTWH(b.x, b.y, b.width, b.height);
  var r = Rect.lerp(ra, rb, t)!;
  var turn = a.base.rotation + (b.base.rotation - a.base.rotation) * t;

  // [box] turned [own] degrees, drawn into [r] turned [turn]: its own turn
  // undone, sized in its own axes, turned to the one between.
  void laid(Rect box, double own, double alpha, void Function() draw) {
    if (alpha <= 0.001 || box.width <= 0 || box.height <= 0) return;
    canvas.save();
    canvas.translate(r.center.dx, r.center.dy);
    canvas.rotate(turn * math.pi / 180);
    canvas.scale(r.width / box.width, r.height / box.height);
    canvas.rotate(-own * math.pi / 180);
    canvas.translate(-box.center.dx, -box.center.dy);
    if (alpha < 0.999) {
      canvas.saveLayer(null,
          Paint()..color = Color.fromRGBO(0, 0, 0, alpha.clamp(0.0, 1.0)));
      draw();
      canvas.restore();
    } else {
      draw();
    }
    canvas.restore();
  }

  laid(ra, a.base.rotation, (2 - t * 2).clamp(0.0, 1.0), from);
  laid(rb, b.base.rotation, (t * 2).clamp(0.0, 1.0), to);
}

/// _warmBackdrop makes scene [index]'s generated backdrop, if it has one, so
/// it is ready when the scene is drawn on [canvas].
void _warmBackdrop(ui.Canvas canvas, CanvasDocument doc, int index,
    ProceduralCache backgrounds, CanvasImageSource? images) {
  var bg = doc.backgroundOf(index);
  if (bg.isImage) return;
  backgrounds.warm(bg.spec, doc.size.size, images: images, on: canvas);
}

/// paintTransition draws one canvas giving way to another. The scenes are
/// passed as draw functions, not pictures, so a wipe or a push pays only for
/// the part it shows.
void paintTransition(
  ui.Canvas canvas,
  Rect page,
  SceneTransition over,
  double t, {
  required void Function() from,
  required void Function() to,
}) {
  var kind = over.kind;

  switch (kind) {
    case SceneTransitionKind.cut:
      (t >= 0.5 ? to : from)();

    // A morph with no scenes to look into (a preview's swatch) is a fade;
    // paintSequenceFrame carries what is in both across.
    case SceneTransitionKind.fade || SceneTransitionKind.morph:
      from();
      _faded(canvas, page, t, to);

    case SceneTransitionKind.through:
      // The first half belongs to the scene leaving, the second to the one
      // arriving; the colour is strongest between them.
      if (t < 0.5) {
        from();
        canvas.drawRect(
            page,
            Paint()
              ..color = over.color.withValues(alpha: (t * 2).clamp(0.0, 1.0)));
      } else {
        to();
        canvas.drawRect(
            page,
            Paint()
              ..color =
                  over.color.withValues(alpha: ((1 - t) * 2).clamp(0.0, 1.0)));
      }

    case SceneTransitionKind.slideLeft:
    case SceneTransitionKind.slideRight:
    case SceneTransitionKind.slideUp:
    case SceneTransitionKind.slideDown:
      from();
      _shifted(canvas, page, _away(kind, page, 1 - t), to);

    case SceneTransitionKind.pushLeft:
    case SceneTransitionKind.pushRight:
    case SceneTransitionKind.pushUp:
    case SceneTransitionKind.pushDown:
      // The old one goes with the new one rather than being covered by it.
      _shifted(canvas, page, -_away(kind, page, t), from);
      _shifted(canvas, page, _away(kind, page, 1 - t), to);

    case SceneTransitionKind.wipeLeft:
    case SceneTransitionKind.wipeRight:
    case SceneTransitionKind.wipeUp:
    case SceneTransitionKind.wipeDown:
      from();
      canvas.save();
      canvas.clipRect(_wipe(kind, page, t));
      to();
      canvas.restore();

    case SceneTransitionKind.zoomIn:
      from();
      _scaled(canvas, page, 0.6 + 0.4 * t, t, to, over);

    case SceneTransitionKind.zoomOut:
      _scaled(canvas, page, 1 + 0.4 * t, 1 - t, from, over);
      _faded(canvas, page, t, to);

    // Covers: a shape in the transition's colour grows over the page, the
    // scenes swap, and it goes. See transition_covers.dart, and
    // SceneTransitionKind.covers for why these are not masks.
    case SceneTransitionKind.band:
    case SceneTransitionKind.blinds:
    case SceneTransitionKind.barn:
    case SceneTransitionKind.shapeWipe:
    case SceneTransitionKind.clock:
    case SceneTransitionKind.arrow:
    case SceneTransitionKind.splatter:
    case SceneTransitionKind.brush:
    case SceneTransitionKind.tiles:
    case SceneTransitionKind.halftone:
    case SceneTransitionKind.burst:
    case SceneTransitionKind.rays:
      // Behind the cover, and swapped at the moment it is complete.
      (t >= 0.5 ? to : from)();
      _drawCover(canvas, page, over, t);

    case SceneTransitionKind.blurThrough:
      _blurThrough(canvas, page, over, t, from: from, to: to);

    case SceneTransitionKind.pageTurn:
      // One canvas has no reverse, so the leaf's back is its own face seen
      // through the paper, as a printed page looks held up to the light.
      _paintPageTurn(canvas, page, t,
          front: from, under: to, back: () => _seenThrough(canvas, page, from));
  }
}

/// _seenThrough draws a page as it is seen from behind: mirrored about its
/// left edge, where a leaf turned to the left lies, and mostly paper.
void _seenThrough(ui.Canvas canvas, Rect page, void Function() draw) {
  canvas.save();
  canvas.translate(page.left * 2, 0);
  canvas.scale(-1, 1);
  canvas.save();
  canvas.clipRect(page);
  draw();
  canvas.restore();
  canvas.drawRect(page, Paint()..color = const Color(0xD8F7F5F0));
  canvas.restore();
}

/// _paintPageTurn draws [leaf] turning over about its left edge, the spine.
///
/// [front] is the leaf's face and [under] what lies beneath, both drawn where
/// the leaf lies now; [back] is its reverse, drawn where it lies once turned.
///
/// The bottom outer corner travels over the spine on a low arc; the fold is
/// the line halfway between where the corner started and where it is, and
/// everything past it is reflected across it. The corner leads, so the fold
/// leans, as a page turned by hand does.
void _paintPageTurn(
  ui.Canvas canvas,
  Rect leaf,
  double t, {
  required void Function() front,
  void Function()? under,
  required void Function() back,
}) {
  if (t <= 0) {
    front();
    return;
  }
  var width = leaf.width, height = leaf.height;
  var spineTop = leaf.topLeft, spineFoot = leaf.bottomLeft;
  if (t >= 1) {
    under?.call();
    canvas.save();
    canvas.clipRect(leaf.shift(Offset(-width, 0)));
    back();
    canvas.restore();
    return;
  }

  var corner = leaf.bottomRight;
  var angle = math.pi * t;
  var lift = math.min(width, height) * 0.22;
  var held = Offset(leaf.left + width * math.cos(angle),
      leaf.bottom - lift * math.sin(angle));
  // The sheet cannot stretch: the corner stays within a page width of the
  // spine's foot and a diagonal of its head.
  held = _within(held, spineFoot, width);
  held = _within(held, spineTop, math.sqrt(width * width + height * height));

  var travel = held - corner;
  if (travel.distance < 0.5) {
    front();
    return;
  }
  var fold = (corner + held) / 2;
  var normal = travel / travel.distance;
  double side(Offset q) =>
      (q.dx - fold.dx) * normal.dx + (q.dy - fold.dy) * normal.dy;
  Offset reflect(Offset q) => q - normal * (2 * side(q));

  var sheet = [leaf.topLeft, leaf.topRight, leaf.bottomRight, leaf.bottomLeft];
  var staying = _clipPolygon(sheet, side, keep: true);
  var lifted = _clipPolygon(sheet, side, keep: false);
  var over = [for (var q in lifted) reflect(q)];

  // How far open the sheet is sets its shadow: none flat, most upright.
  var open = math.sin(angle);
  var reach = width * (0.04 + 0.12 * open);

  // What the turn uncovers, with the sheet's shadow darkest at the fold.
  if (under != null && lifted.length > 2) {
    canvas.save();
    canvas.clipPath(_polygon(lifted));
    under();
    canvas.drawPaint(Paint()
      ..shader = ui.Gradient.linear(fold, fold - normal * reach, [
        Color.fromRGBO(0, 0, 0, 0.35 * open + 0.1),
        const Color(0x00000000),
      ]));
    canvas.restore();
  }

  // The face still lying flat.
  if (staying.length > 2) {
    canvas.save();
    canvas.clipPath(_polygon(staying));
    front();
    canvas.restore();
  }

  if (over.length < 3) return;
  var flap = _polygon(over);

  // The turned part stands off the page and shadows what is under it.
  canvas.drawPath(
      flap.shift(Offset(-reach * 0.15, reach * 0.1)),
      Paint()
        ..color = Color.fromRGBO(0, 0, 0, 0.3 * open)
        ..maskFilter = ui.MaskFilter.blur(ui.BlurStyle.normal, reach * 0.35));

  // The reverse: [back] draws it where it lies once turned; mirroring about
  // the spine and reflecting across the fold is a rotation, so its words
  // read the right way round.
  var nx = normal.dx, ny = normal.dy;
  var a = 1 - 2 * nx * nx, b = -2 * nx * ny, d = 1 - 2 * ny * ny;
  var along = fold.dx * nx + fold.dy * ny;
  var x0 = leaf.left;
  var matrix = Float64List.fromList([
    -a, -b, 0, 0, //
    b, d, 0, 0, //
    0, 0, 1, 0, //
    2 * x0 * a + 2 * along * nx, 2 * x0 * b + 2 * along * ny, 0, 1,
  ]);
  canvas.save();
  canvas.clipPath(flap);
  canvas.save();
  canvas.transform(matrix);
  canvas.clipRect(leaf.shift(Offset(-width, 0)));
  back();
  canvas.restore();
  // Paper curving off the fold is shadowed there and catches light further
  // out.
  canvas.drawPaint(Paint()
    ..shader = ui.Gradient.linear(fold, fold + normal * reach * 2.2, [
      Color.fromRGBO(0, 0, 0, 0.28 * open + 0.06),
      const Color(0x00000000),
      Color.fromRGBO(255, 255, 255, 0.10 * open),
    ], [
      0,
      0.45,
      1
    ]));
  canvas.restore();
}

/// _within pulls [point] back onto a circle round [centre] when it is
/// further out than [radius].
Offset _within(Offset point, Offset centre, double radius) {
  var away = point - centre;
  if (away.distance <= radius) return point;
  return centre + away / away.distance * radius;
}

/// _clipPolygon is the part of a convex polygon on one side of a line, where
/// [side] is positive on the side [keep] asks for.
List<Offset> _clipPolygon(List<Offset> points, double Function(Offset) side,
    {required bool keep}) {
  double at(Offset q) => keep ? side(q) : -side(q);
  var out = <Offset>[];
  for (var i = 0; i < points.length; i++) {
    var p = points[i], q = points[(i + 1) % points.length];
    var sp = at(p), sq = at(q);
    if (sp >= 0) out.add(p);
    if ((sp >= 0) != (sq >= 0)) {
      out.add(p + (q - p) * (sp / (sp - sq)));
    }
  }
  return out;
}

Path _polygon(List<Offset> points) => Path()..addPolygon(points, true);

/// paintLeaf draws one page as printed: its paper, the neighbour's overhang,
/// then its own contents, clipped to the page. The same order as the editor
/// and the PDF, so a picture across the gutter is whole in a spread.
///
/// [frameOf] is which frame each leaf is showing -- see paintBookFrame.
void paintLeaf(
  ui.Canvas canvas,
  CanvasDocument doc,
  int index, {
  required int Function(int index) frameOf,
  CanvasImageSource? images,
  ProceduralCache? backgrounds,

  /// audioState and videoShow: see paintSequenceFrame.
  AudioState Function(AudioElement)? audioState,
  VideoShow Function(VideoElement)? videoShow,
}) {
  var size = doc.size.size;
  var page = doc
      .goToScene(index)
      .copyWith(onMaster: false, background: doc.backgroundOf(index));
  canvas.save();
  canvas.clipRect(Offset.zero & size);
  paintCanvasDocument(canvas, page,
      part: CanvasPaintPart.backdrop, images: images, backgrounds: backgrounds);
  if (doc.facingAt(index) case var beside?) {
    canvas.save();
    canvas.translate(beside > index ? size.width : -size.width, 0);
    paintCanvasDocument(canvas, doc.goToScene(beside).copyWith(onMaster: false),
        frame: frameOf(beside), part: CanvasPaintPart.contents, images: images);
    canvas.restore();
  }
  paintCanvasDocument(canvas, page,
      frame: frameOf(index),
      part: CanvasPaintPart.contents,
      images: images,
      audioState: audioState,
      videoShow: videoShow);
  canvas.restore();
}

/// bookSides is which sides of the book have a leaf on them at [at]: the
/// spread showing, and the one arriving while a transition runs.
(bool, bool) bookSides(CanvasDocument doc, int at) {
  var place = placeInSequence(doc, at);
  var here = doc.spreadOf(place.scene);
  var next = place.changing ? doc.spreadOf(place.next) : null;
  return (
    here?.left != null || next?.left != null,
    here?.right != null || next?.right != null,
  );
}

/// paintBookFrame draws a document of facing pages a spread at a time.
///
/// The left leaf is at [left] and the right a page further on, so the book
/// stays put and a lone leaf stands on its own side. A transition between
/// spreads moves both leaves, and a page turn turns the right leaf onto the
/// left. Nothing moves between the two leaves of one spread: both are
/// already on screen.
void paintBookFrame(
  ui.Canvas canvas,
  CanvasDocument doc,
  int at, {
  required double left,
  CanvasImageSource? images,
  ProceduralCache? backgrounds,

  /// audioState and videoShow: see paintSequenceFrame.
  AudioState Function(AudioElement)? audioState,
  VideoShow Function(VideoElement)? videoShow,
}) {
  var scenes = doc.allScenes;
  if (scenes.isEmpty) return;
  var place = placeInSequence(doc, at);
  var size = doc.size.size;

  // What each leaf shows: the playing one its own frame, a played one its
  // last, one to come its first, so an arriving page is seen arriving.
  int frameOf(int index) {
    if (index == place.scene) return place.frame;
    if (place.changing && index == place.next) return place.nextFrame;
    if (index < place.scene) return math.max(0, scenes[index].frames - 1);
    return 0;
  }

  Rect slot(bool onLeft) => Offset(onLeft ? left : left + size.width, 0) & size;

  void leaf(int index, bool onLeft) {
    canvas.save();
    canvas.translate(slot(onLeft).left, 0);
    paintLeaf(canvas, doc, index,
        frameOf: frameOf,
        images: images,
        backgrounds: backgrounds,
        audioState: audioState,
        videoShow: videoShow);
    canvas.restore();
  }

  void spine() {
    var join = left + size.width;
    canvas.drawRect(
      Rect.fromLTWH(
          join - size.width * 0.003, 0, size.width * 0.006, size.height),
      Paint()..color = const Color(0x22000000),
    );
  }

  void spread(({int? left, int? right})? pair) {
    if (pair == null) return;
    if (pair.left case var l?) leaf(l, true);
    if (pair.right case var r?) leaf(r, false);
    if (pair.left != null && pair.right != null) spine();
  }

  var here = doc.spreadOf(place.scene);
  var next = place.changing ? doc.spreadOf(place.next) : null;

  // The next spread, made ready before it is needed (ProceduralCache.warm).
  // Leaves on screen are asked for as drawn, keeping them most recently used.
  if (backgrounds != null) {
    var last = [here?.left, here?.right, next?.left, next?.right]
        .whereType<int>()
        .fold(place.scene, math.max);
    for (var i = last + 1; i <= last + 2 && i < scenes.length; i++) {
      _warmBackdrop(canvas, doc, i, backgrounds, images);
    }
  }

  if (!place.changing) {
    spread(here);
    return;
  }
  if (here == next) {
    spread(here);
    return;
  }

  var over = doc.transitionAfter(place.scene);
  var t = over.ease.apply(place.through.clamp(0.0, 1.0));

  if (over.kind == SceneTransitionKind.pageTurn && place.next > place.scene) {
    var turning = here?.right;
    if (turning == null) {
      // A lone left-hand leaf (only a mid-book cover gives one): nothing to
      // turn, so the pages change as a cut.
      spread(t >= 0.5 ? next : here);
      return;
    }
    // The leaf on the left lies still until the turned one comes down on it.
    if (here?.left case var l?) leaf(l, true);
    var arrivingLeft = next?.left;
    var arrivingRight = next?.right;
    _paintPageTurn(
      canvas,
      slot(false),
      t,
      front: () => leaf(turning, false),
      under: arrivingRight == null ? null : () => leaf(arrivingRight, false),
      back: arrivingLeft != null
          ? () => leaf(arrivingLeft, true)
          : () => _seenThrough(canvas, slot(false), () => leaf(turning, false)),
    );
    // No spine while it turns: it would be a line across a page in the air.
    return;
  }

  // Everything else moves a spread as the one picture it is.
  paintTransition(
    canvas,
    Rect.fromLTWH(left, 0, size.width * 2, size.height),
    over,
    t,
    from: () => spread(here),
    to: () => spread(next),
  );
}

/// _drawCover paints the overlay's own shape over the join.
void _drawCover(ui.Canvas canvas, Rect page, SceneTransition over, double t) {
  var shape = overlayPath(over, page, t);
  var paint = Paint()..color = over.color;
  if (over.softness > 0) {
    // Outwards only, so a cover grown to the page stays solid: blurred both
    // ways it eats its edges and the scene behind shows through.
    paint.maskFilter = ui.MaskFilter.blur(
        ui.BlurStyle.solid, page.shortestSide * over.softness * 0.06);
  }
  canvas.drawPath(shape, paint);
}

/// _blurThrough goes soft, changes, and comes back sharp.
void _blurThrough(ui.Canvas canvas, Rect page, SceneTransition over, double t,
    {required void Function() from, required void Function() to}) {
  // Sharp at either end, softest in the middle where the change happens.
  var away = (1 - (t * 2 - 1).abs()).clamp(0.0, 1.0);
  var sigma = math.max(0.1, page.shortestSide * 0.05 * away);

  canvas.saveLayer(
      page,
      Paint()
        ..imageFilter = ui.ImageFilter.blur(
            sigmaX: sigma, sigmaY: sigma, tileMode: ui.TileMode.decal));
  (t >= 0.5 ? to : from)();
  canvas.restore();

  // A veil of the colour, strongest in the middle, if one is given.
  if (over.color.a > 0) {
    canvas.drawRect(page,
        Paint()..color = over.color.withValues(alpha: over.color.a * away));
  }
}

/// _away is how far a moving scene has left to travel.
Offset _away(SceneTransitionKind kind, Rect page, double left) =>
    switch (kind) {
      SceneTransitionKind.slideLeft ||
      SceneTransitionKind.pushLeft =>
        Offset(page.width * left, 0),
      SceneTransitionKind.slideRight ||
      SceneTransitionKind.pushRight =>
        Offset(-page.width * left, 0),
      SceneTransitionKind.slideUp ||
      SceneTransitionKind.pushUp =>
        Offset(0, page.height * left),
      _ => Offset(0, -page.height * left),
    };

/// _wipe is the part of the page the arriving scene has taken.
Rect _wipe(SceneTransitionKind kind, Rect page, double t) => switch (kind) {
      SceneTransitionKind.wipeLeft => Rect.fromLTWH(
          page.right - page.width * t, page.top, page.width * t, page.height),
      SceneTransitionKind.wipeRight =>
        Rect.fromLTWH(page.left, page.top, page.width * t, page.height),
      SceneTransitionKind.wipeUp => Rect.fromLTWH(page.left,
          page.bottom - page.height * t, page.width, page.height * t),
      _ => Rect.fromLTWH(page.left, page.top, page.width, page.height * t),
    };

void _faded(ui.Canvas canvas, Rect page, double alpha, void Function() draw) {
  if (alpha <= 0) return;
  if (alpha >= 1) {
    draw();
    return;
  }
  canvas.saveLayer(
      page, Paint()..color = Color.fromRGBO(0, 0, 0, alpha.clamp(0.0, 1.0)));
  draw();
  canvas.restore();
}

void _shifted(ui.Canvas canvas, Rect page, Offset by, void Function() draw) {
  canvas.save();
  canvas.translate(by.dx, by.dy);
  draw();
  canvas.restore();
}

void _scaled(ui.Canvas canvas, Rect page, double scale, double alpha,
    void Function() draw, SceneTransition over) {
  canvas.save();
  // About its centre: the middle, or where it was moved to.
  var centre = Offset(page.left + page.width * over.centreX,
      page.top + page.height * over.centreY);
  canvas.translate(centre.dx, centre.dy);
  canvas.scale(scale, scale);
  canvas.translate(-centre.dx, -centre.dy);
  _faded(canvas, page, alpha, draw);
  canvas.restore();
}
