import 'dart:math' as math;
import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/camera_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/counter_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_layers.dart';
import 'package:bruig/plugin_system/canvas/model/elements/layer_space.dart';
import 'package:bruig/plugin_system/canvas/model/elements/player_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/stroke.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_element.dart';
import 'package:bruig/plugin_system/canvas/render/motion_document.dart';
import 'package:bruig/plugin_system/canvas/render/paint_util.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:bruig/plugin_system/canvas/render/stage3d/stage3d_staging.dart';
import 'package:bruig/plugin_system/canvas/render/team_painter.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/stage_geometry.dart';

/// layerAt is [e]'s topmost shown picture layer under [canvasPoint], or
/// the base; layers [locked] marks are pressed through. The element's box
/// is [box] laid on the page by [place], where it is drawn (see LayerSpace);
/// without them, where it rests. A layer cut to a shape is pressed inside
/// the shape, mirrored as it is drawn, as a picture element cut to one is
/// (StageHitTest): its empty corners are left to what is under it.
ImageLayer layerAt(ImageElement e, Offset canvasPoint,
    {bool Function(ImageLayer)? locked, ElementPlace? place, Rect? box}) {
  for (var layer in e.stack.reversed) {
    if (!layer.visible || layer.kind != LayerKind.picture) continue;
    if (locked?.call(layer) ?? layer.locked) continue;
    var space = place == null || box == null
        ? LayerSpace.atRest(e, layer)
        : LayerSpace(e, layer, place, box);
    var local = space.toLayer(canvasPoint);
    if (!space.rect.contains(local)) continue;
    var frame = layer.look?.frame;
    if (frame == null) return layer;
    var c = space.rect.center;
    var drawn = Offset(layer.flipX ? 2 * c.dx - local.dx : local.dx,
        layer.flipY ? 2 * c.dy - local.dy : local.dy);
    if (frameOutline(frame, space.rect).contains(drawn)) return layer;
  }
  return e.stack.firstWhere((l) => l.isBase);
}

/// _edgesKept is a shape outline's edge walked into points for one reach,
/// kept with the outline itself: shapeOutline keeps each outline it builds
/// and hands back the same one for the same shape in the same box, and a
/// pointer moving over one shape asks at every move. Let go with the
/// outline.
final Expando<(double, List<List<Offset>>)> _edgesKept =
    Expando("outline edges");

/// _edgesOf is [outline]'s edge as runs of points, in steps short beside
/// [reach] so a corner is not stepped over, and never more than a few
/// thousand of them.
List<List<Offset>> _edgesOf(Path outline, double reach) {
  if (_edgesKept[outline] case (var r, var edges) when r == reach) {
    return edges;
  }
  var edges = [
    for (var metric in outline.computeMetrics())
      [
        for (var d = 0.0;
            d < metric.length;
            d += math.max(reach / 4, metric.length / 2000))
          metric.getTangentForOffset(d)!.position,
        metric.getTangentForOffset(metric.length)!.position,
      ],
  ];
  _edgesKept[outline] = (reach, edges);
  return edges;
}

/// StageHitTest answers "what is at this point of the document, now": where
/// each element is drawn at this frame, and which is under a point. Made
/// from the document as it is and nothing else, so it can be asked without
/// a stage.
class StageHitTest {
  /// document is what is on the page.
  final CanvasDocument document;

  /// frame is the frame the page is drawn at.
  final int frame;

  /// live is what plays off the timeline (CanvasController.liveMotion), or
  /// null when everything plays from it.
  final LiveMotion? live;

  /// scale is stage pixels to a document unit, for a reach that is so many
  /// pixels on screen (a thin line's, a small tab's).
  final double scale;

  /// cameras is whether a Camera's frame is drawn over the page, and so can
  /// be hit there (CanvasStageState._camerasShown).
  final bool cameras;

  /// staging is where what stands on a stage is on [frame], seen as the
  /// page is drawn: through a Camera directing it where the page is played
  /// (cameraDirecting), so a press lands where it looks to.
  final Staging staging;

  StageHitTest({
    required this.document,
    required this.frame,
    this.live,
    required this.scale,
    this.cameras = true,
    Staging? staging,
  }) : staging = staging ?? Staging.of(document, frame);

  /// posed is [e]'s resting box moved and sized by its motion, upright
  /// (movedBoundsAt): a camera's frame, and the box of what keeps an answer
  /// of its own. An element's own parts are pressed through [inBox].
  Rect posed(CanvasElement e) => e.movedBoundsAt(frame, document, live: live);

  /// placed is [e], or its copy [instance], as the painter lays it out now
  /// (placeOnPage). An element nothing moves but its own keys is laid out by
  /// its keys' pose alone, which is what placeOnPage would find, without
  /// working out a whole pose at every move of the pointer. One docked in a
  /// layout is carried by the layout's motion, so it asks placeOnPage.
  ElementOnPage placed(CanvasElement e, {int? instance}) {
    if (instance != null || movesAtAll(e) || e.base.dock.isNotEmpty) {
      return placeOnPage(e, frame, document, live, instance: instance);
    }
    var pose = e.poseAt(frame);
    var box = switch (e) {
      CounterElement c => c.drawnBox(c.bounds,
          page: document.size.rect, leftHand: document.pageIsLeftHand),
      _ => e.bounds,
    };
    return ElementOnPage(e, pose, e.placedIn(box, pose), box: box);
  }

  /// inBox is document point [at] taken into [e]'s box as the painter lays
  /// it out now ([placed]), with that layout: a press on one of the
  /// element's own parts (a counter's button, a chart's key, a table's
  /// cell) is tested against the part's rectangle laid out in that box
  /// (on.box), which is where the painter draws it before laying the box
  /// on the page. A drag on a part measures its travel there too. Of an
  /// element reused, the copy under the point. Null where the
  /// place draws the box flat, to a line or a point, so no point of the
  /// page is in it.
  ({ElementOnPage on, Offset point})? inBox(CanvasElement e, Offset at) {
    var on = placed(e, instance: copyAt(e, at));
    if (on.place.flattens) return null;
    return (on: on, point: on.place.unplace(at));
  }

  /// outlines is [e]'s outline as drawn now: its box's four corners laid on
  /// the page by its place, in order round it, one for each copy of an
  /// element reused. Null for what keeps an answer of its own
  /// (placesItsBox: a line or a path, text on a line, something on a 3D
  /// stage, a camera, a team on a pitch).
  List<List<Offset>>? outlines(CanvasElement e) {
    if (!placesItsBox(e, document, frame, staging: staging)) return null;
    List<Offset> one(int? i) {
      var on = placed(e, instance: i);
      return on.place.corners(on.box);
    }

    var set = e.base.motion.instances;
    if (set == null || set.count == 0) return [one(null)];
    return [for (var i = 0; i < set.count; i++) one(i)];
  }

  /// reaches is the upright box round each of [outlines]: what a move snaps
  /// to and by. Null for what keeps an answer of its own.
  List<Rect>? reaches(CanvasElement e) => outlines(e)?.map(_round).toList();

  /// reach is the upright box round all of [e] as drawn now, every copy
  /// (see [reaches]): what several selected are boxed round. Null for what
  /// keeps an answer of its own.
  Rect? reach(CanvasElement e) =>
      reaches(e)?.reduce((a, b) => a.expandToInclude(b));

  /// meets is whether [e] as drawn now overlaps [box]: any copy's outline
  /// (see [outlines]) sharing more than an edge with it, or for what keeps
  /// an answer of its own, [posed]. What a marquee takes.
  bool meets(CanvasElement e, Rect box) {
    var quads = outlines(e);
    if (quads == null) return box.overlaps(posed(e));
    return quads.any((q) => _quadMeets(q, box));
  }

  /// _quadMeets is whether convex [quad] and [box] overlap: no line square
  /// to one of their sides has them apart along it, touching counting as
  /// apart as Rect.overlaps has it.
  static bool _quadMeets(List<Offset> quad, Rect box) {
    var corners = [box.topLeft, box.topRight, box.bottomRight, box.bottomLeft];
    var axes = <Offset>[
      const Offset(1, 0),
      const Offset(0, 1),
      for (var i = 0; i < 4; i++)
        Offset(-(quad[(i + 1) % 4] - quad[i]).dy,
            (quad[(i + 1) % 4] - quad[i]).dx),
    ];
    for (var axis in axes) {
      if (axis == Offset.zero) continue;
      double lo(List<Offset> ps) =>
          ps.map((p) => p.dx * axis.dx + p.dy * axis.dy).reduce(math.min);
      double hi(List<Offset> ps) =>
          ps.map((p) => p.dx * axis.dx + p.dy * axis.dy).reduce(math.max);
      if (hi(quad) <= lo(corners) || hi(corners) <= lo(quad)) return false;
    }
    return true;
  }

  static Rect _round(List<Offset> corners) {
    var left = corners[0].dx, right = left;
    var top = corners[0].dy, bottom = top;
    for (var p in corners.skip(1)) {
      left = math.min(left, p.dx);
      right = math.max(right, p.dx);
      top = math.min(top, p.dy);
      bottom = math.max(bottom, p.dy);
    }
    return Rect.fromLTRB(left, top, right, bottom);
  }

  /// copyAt is which copy of reused [e] is under document point [at], the
  /// last drawn first, each pressed where it is drawn as [contains] presses
  /// an element; null where none is, or [e] is not reused.
  int? copyAt(CanvasElement e, Offset at) {
    var set = e.base.motion.instances;
    if (set == null) return null;
    for (var i = set.count - 1; i >= 0; i--) {
      if (_onPlaced(e, placed(e, instance: i), at)) return i;
    }
    return null;
  }

  /// contains is whether document point [at] is on [e] as drawn: taken back
  /// through where the painter lays it out on this frame, and pressed on it
  /// as it rests. An element reused is pressed on each copy, never between
  /// them.
  bool contains(CanvasElement e, Offset at) {
    // A camera is hit by its frame's edge: what it shows inside is picked as
    // if it were not there. Where the frame is not drawn, nothing is hit.
    if (e is CameraElement) {
      if (!cameras) return false;
      var frame = posed(e);
      // Its name tab is drawn upright, so it is hit upright: longer on one
      // shown that does not frame the scene, for saying so.
      var inUse = !e.visible || cameraOf(document)?.id == e.id;
      if (cameraTab(e, frame, scale, inUse: inUse).contains(at)) return true;
      // The frame and its corners are drawn turned by its roll, so the
      // point is turned back before they are tried.
      var roll = cameraLookAt(e, this.frame, document, live: live).roll;
      var local = roll == 0
          ? at
          : frame.center + BoxFrame(roll, 0, 0).invert(at - frame.center);
      var reach = _strokeReach(2) + 4 / scale;
      if (frame.inflate(reach).contains(local) &&
          !frame.deflate(reach).contains(local)) {
        return true;
      }
      // Its corner brackets too, the size they are drawn: an edge on the
      // page's edge is hard to pick.
      var corner = math.min(18 / scale, frame.shortestSide / 4);
      for (var c in [
        frame.topLeft,
        frame.topRight,
        frame.bottomLeft,
        frame.bottomRight,
      ]) {
        var inside = Rect.fromCenter(
            center: Offset(c.dx + (c.dx == frame.left ? 1 : -1) * corner / 2,
                c.dy + (c.dy == frame.top ? 1 : -1) * corner / 2),
            width: corner,
            height: corner);
        if (inside.contains(local)) return true;
      }
      return false;
    }
    // A team on a pitch is wherever the pitch puts its players.
    if (e is TeamElement && e.linked) return playerOf(e, at) != null;
    // Something on a stage is inside the four corners the camera sees.
    if (e.base.spot != null) {
      if (staging.of(e) case var staged?) {
        return (Path()..addPolygon(staged.quad, true)).contains(at);
      }
    }
    // A curve is hit by its stroke, not its box: a bowed line or path bulges
    // out of its box, and text on a line is wherever the line is. What is
    // drawn on its ends is hit where it is drawn, however far it reaches.
    if (e is StrokedElement) {
      var drawn = strokeOnPage(e, frame, document, live);
      if (drawn != null && drawn.curve.length >= 2) {
        return _nearPolyline(drawn.curve, at,
                _strokeReach(e.strokeWidth * drawn.place.stretch)) ||
            _onEnds(drawn, at);
      }
    }
    if (e is TextElement) {
      var curve = curveUnderText(e, document, frame);
      if (curve != null && curve.length >= 2) {
        // Generous: the target is a row of letters on the line.
        return _nearPolyline(
            curve, at, _strokeReach(e.textSpec.fontSize * 1.2));
      }
    }

    if (e.base.motion.instances case var set? when set.count > 0) {
      return copyAt(e, at) != null;
    }
    return _onPlaced(e, placed(e), at);
  }

  /// _onPlaced is whether document point [at] is on [e] laid out as [on]:
  /// the point taken back into its box as it rests, and found there.
  bool _onPlaced(CanvasElement e, ElementOnPage on, Offset at) {
    var box = on.box;
    var local = on.place.unplace(at);
    // As it is drawn then, its Design's settings on it.
    var shape = switch (on.drawn) {
      ShapeElement drawn => drawn,
      _ => e is ShapeElement ? e : null,
    };
    // A shape's outline is drawn centred on its edge, so half of a thick one
    // lies outside its box, and is pressed there too.
    var outside =
        shape != null && shape.strokeWidth > 0 ? shape.strokeWidth / 2 : 0.0;
    if (!box.inflate(outside).contains(local)) return false;

    // A shape is pressed inside its outline, filled or not, or near enough
    // its edge to pick a thin one; its box's empty corners are left to
    // what is behind it. The reach is the pointer's, so the same on the page
    // however much the pose sizes or squashes the shape: in the box it is
    // shorter by as much as the place stretches it.
    if (shape != null) {
      var stretch = on.place.stretch <= 0 ? 1.0 : on.place.stretch;
      var reach =
          math.max(shape.strokeWidth / 2, 0) + strokeHitSlop / scale / stretch;
      var outline = shapeOutline(shape, box);
      return outline.contains(local) || _nearOutline(outline, local, reach);
    }

    // A picture cut to a shape is pressed inside the shape it is cut to, as
    // a shape is, unless its box shows round it; the empty corners are left
    // to what is behind it.
    var picture = switch (on.drawn) {
      ImageElement drawn => drawn,
      _ => e is ImageElement ? e : null,
    };
    if (picture != null && picture.cutsToFrame && !picture.box.drawsItself) {
      if (picture.frame case var frame?) {
        var stretch = on.place.stretch <= 0 ? 1.0 : on.place.stretch;
        var outline = frameOutline(frame, picture.box.inner(box));
        return outline.contains(local) ||
            _nearOutline(outline, local, strokeHitSlop / scale / stretch);
      }
    }
    return true;
  }

  /// topmost is the element drawn over the others at [at], or null: the
  /// first from the front that is shown, unlocked and [contains] it.
  /// [among] narrows the search to those elements, in the order they are
  /// drawn (the document's by default); [where] to those it accepts.
  CanvasElement? topmost(Offset at,
      {Iterable<CanvasElement>? among, bool Function(CanvasElement e)? where}) {
    var from = among?.toList() ?? document.elements;
    for (var i = from.length - 1; i >= 0; i--) {
      var e = from[i];
      if (!e.visible || e.locked) continue;
      if (where != null && !where(e)) continue;
      if (contains(e, at)) return e;
    }
    return null;
  }

  /// playerOf is the topmost of [team]'s players at [at], or null. A locked
  /// player cannot be hit, so a run can be dragged through a pinned back
  /// four.
  int? playerOf(TeamElement team, Offset at) {
    var rx = team.dotWidth / 2;
    var ry = team.dotHeight / 2;
    if (rx <= 0 || ry <= 0) return null;
    var ground = teamGround(document, team, frame);

    for (var i = team.players.length - 1; i >= 0; i--) {
      var spot = team.players[i];
      if (spot.locked || spot.hidden) continue;
      // Where the pitch draws them on this frame.
      var place = playerPlace(ground, team, spot, frame);
      if (!place.shown) continue;
      var d = at - place.centre;
      var own = spot.ball ? team.radiusOf(spot) : null;
      var sx = (own ?? rx) * place.size, sy = (own ?? ry) * place.size;
      // Tested against the ellipse, so gaps between dots in a tight back four
      // stay gaps.
      if ((d.dx * d.dx) / (sx * sx) + (d.dy * d.dy) / (sy * sy) <= 1) return i;
    }
    return null;
  }

  /// _onEnds is whether [at] is on what [drawn] draws on its ends: inside
  /// the outline round one's ink (EndMark.ink: a hollow one's middle, its
  /// edge, a bar's width), or within the pointer's slop of it. A mark is
  /// looked at only when [at] is within its reach.
  bool _onEnds(StrokeOnPage drawn, Offset at) {
    var e = drawn.shaped;
    // In the curve's own space, before it is laid on the page, where the
    // marks are worked out: the pointer's slop shrinks there by as much as
    // the pose grows the stroke.
    var stretch = drawn.place.stretch <= 0 ? 1.0 : drawn.place.stretch;
    var slop = _strokeReach(0) / stretch;
    var local = drawn.place.unplace(at);
    for (var mark in strokeEndMarks(e.curve, e.drawnStroke)) {
      if ((local - mark.at).distance > mark.reach + slop) continue;
      if (mark.inkPath.contains(local)) return true;
      if (_nearPolyline([...mark.ink, mark.ink.first], local, slop)) {
        return true;
      }
    }
    return false;
  }

  /// _strokeReach is how near a line, in document units, counts as on it.
  double _strokeReach(double strokeWidth) =>
      math.max(strokeWidth / 2, 0) + strokeHitSlop / scale;

  /// _nearOutline is whether [point] is within [reach] of [outline]'s edge.
  bool _nearOutline(Path outline, Offset point, double reach) {
    if (!outline.getBounds().inflate(reach).contains(point)) return false;
    return _edgesOf(outline, reach)
        .any((run) => _nearPolyline(run, point, reach));
  }

  bool _nearPolyline(List<Offset> points, Offset point, double reach) {
    for (var i = 1; i < points.length; i++) {
      var a = points[i - 1], b = points[i];
      var ab = b - a;
      var lengthSquared = ab.dx * ab.dx + ab.dy * ab.dy;
      var t = lengthSquared == 0
          ? 0.0
          : (((point.dx - a.dx) * ab.dx + (point.dy - a.dy) * ab.dy) /
                  lengthSquared)
              .clamp(0.0, 1.0);
      var closest = Offset(a.dx + ab.dx * t, a.dy + ab.dy * t);
      if ((point - closest).distance <= reach) return true;
    }
    return false;
  }
}
