import 'dart:math' as math;
import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart'
    show Keyframe;
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart'
    show ElementPlace;
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';

// vector_space.dart is where a drawing's own units lie on the canvas, for
// the tools that take a point there and the marks drawn over the drawing.

/// VectorSpace turns the drawing's own units into the canvas's and back, for
/// one element where it is drawn: fitted into its box [box], and the box
/// laid on the page by [place]. On the stage the place is the painter's on
/// the frame shown, so a drawing's points, handles, outlines and every
/// vector tool land where it is drawn however the frame moves, turns,
/// slants, sizes, squashes or spins it; with no frame, [VectorSpace.atRest].
/// Every edit that takes a point on the canvas (vector_editing.dart) takes
/// the space the drawing is drawn in, and without one works where the
/// drawing rests.
class VectorSpace {
  final VectorElement e;

  /// place is where the element's box is laid on the page.
  final ElementPlace place;
  final ({double sx, double sy, double dx, double dy}) _p;
  final Offset _centre;
  final double _cos, _sin;

  // Turned as it rests and no more, the drawing is worked about its middle
  // by that turn alone, so a drawing at rest gives the very same numbers
  // whichever way it is asked; anything else goes through the place.
  final bool _turnedOnly;

  VectorSpace(this.e, this.place, Rect box)
      : _p = e.placement(box, e.viewBox),
        _centre = place.centre,
        _cos = math.cos(place.frame.rotation * math.pi / 180),
        _sin = math.sin(place.frame.rotation * math.pi / 180),
        _turnedOnly = place.turnsAndSlantsOnly && !place.frame.slanted;

  /// atRest is [e] where it rests, turned and slanted as it rests: what asks
  /// with no frame (the model's own tests, the drawing as it is saved).
  VectorSpace.atRest(VectorElement e)
      : this(e, e.placedBy(Keyframe.rest), e.bounds);

  Offset toCanvas(Offset v) {
    var inBox = Offset(v.dx * _p.sx + _p.dx, v.dy * _p.sy + _p.dy);
    if (!_turnedOnly) return place.place(inBox);
    var at = inBox - _centre;
    return _centre +
        Offset(at.dx * _cos - at.dy * _sin, at.dx * _sin + at.dy * _cos);
  }

  Offset toDrawing(Offset c) {
    Offset un;
    if (_turnedOnly) {
      var at = c - _centre;
      un = _centre +
          Offset(at.dx * _cos + at.dy * _sin, -at.dx * _sin + at.dy * _cos);
    } else {
      un = place.unplace(c);
    }
    return Offset((un.dx - _p.dx) / (_p.sx == 0 ? 1 : _p.sx),
        (un.dy - _p.dy) / (_p.sy == 0 ? 1 : _p.sy));
  }

  /// applyTo lays [canvas] out so that what is drawn next in the drawing's
  /// units lands where the drawing is drawn: an outline over it.
  void applyTo(Canvas canvas) {
    place.applyTo(canvas);
    canvas.translate(_p.dx, _p.dy);
    canvas.scale(_p.sx, _p.sy);
  }

  /// pageUnit is how long, at the least, one of the drawing's units is drawn
  /// on the page: what a hairline over it is drawn thin by.
  double get pageUnit {
    var grows = place.stretch;
    return math.max(1e-6, math.min(_p.sx, _p.sy)) * (grows <= 0 ? 1 : grows);
  }

  /// unitsPer is how many of the drawing's units one canvas unit is, for
  /// turning a reach on the canvas into one in the drawing: shrunk by what
  /// the frame grows the drawing by, so the reach drawn is the reach asked.
  double get unitsPer {
    var s = math.min(_p.sx.abs(), _p.sy.abs());
    var grows = place.stretch;
    return (s == 0 ? 1 : 1 / s) / (grows == 0 ? 1 : grows);
  }
}
