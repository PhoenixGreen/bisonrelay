import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bruig/components/paint_spec.dart';

import 'package:bruig/plugin_system/canvas/model/bones.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/outline_points.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart'
    show fontWeightOf;
import 'package:bruig/plugin_system/canvas/render/paint_util.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/painting.dart';
import 'package:bruig/plugin_system/canvas/model/own_motion.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart' show MotionKind;

// vector_painter.dart draws a Vector element: the file it came from, exactly,
// until it has been taken apart for editing -- and its shapes after that.

/// _paths remembers each shape's outline. Shapes are never changed in place,
/// so an outline is worked out once, not every frame.
final Expando<Path> _paths = Expando<Path>();

Path vectorShapePath(VectorShape shape) =>
    _paths[shape] ??= _hasPoints(shape) || shape.label == null
        ? shape.path
        : (Path()..addRect(shape.label!.box));

/// _hasPoints is whether [shape] has an outline, not only a label.
bool _hasPoints(VectorShape shape) =>
    shape.paths.any((run) => run.nodes.isNotEmpty);

/// _drawnShare is how much of each shape's line is drawn, while a drawing
/// arrives by Draw on: 1 the whole line. See withVectorDrawn.
double _drawnShare = 1;

/// _trim is how much of each shape's line is drawn, as a trim keys it (see
/// StrokeTrim); all of it but while withVectorTrim runs.
StrokeTrim _trim = untrimmed;

/// withVectorTrim runs [paint] with every shape's line trimmed to [trim]:
/// a drawing's lines drawn from and to where a clip's Trim keys them.
void withVectorTrim(StrokeTrim trim, void Function() paint) {
  if (isUntrimmed(trim)) return paint();
  var was = _trim;
  _trim = trim;
  try {
    paint();
  } finally {
    _trim = was;
  }
}

/// withVectorDrawn runs [paint] with only [share] of every line drawn, the
/// fills faded in behind, the labels faded in: the Draw on arrival.
void withVectorDrawn(double share, void Function() paint) {
  var was = _drawnShare;
  _drawnShare = share.clamp(0.0, 1.0);
  try {
    paint();
  } finally {
    _drawnShare = was;
  }
}

final Expando<List<VectorShape>> _shown = Expando<List<VectorShape>>();

/// vectorShown is what [shapes] draw once their repeats are laid out and
/// their bound sizes applied: each repeated shape as its copies, in turn,
/// each bound shape stretched to its value. Editing works on [shapes]
/// themselves; only the painters and their timing read this. Worked out
/// once per list -- shapes are never changed in place.
List<VectorShape> vectorShown(List<VectorShape> shapes) {
  if (!shapes.any((s) => s.repeat != null || s.bind?.share != null)) {
    return shapes;
  }
  return _shown[shapes] ??= [
    for (var s in shapes) ..._copiesOf(_bound(s)),
  ];
}

/// _bound is [shape] stretched by its bound value, from its left edge (or
/// its foot), its label and points alike.
VectorShape _bound(VectorShape shape) {
  var k = shape.bind?.share;
  if (k == null) return shape;
  var box = shape.path.getBounds();
  if (box.isEmpty && box.width == 0 && box.height == 0) return shape;
  var vertical = shape.bind!.vertical;
  VectorNode stretch(VectorNode n) => vertical
      ? n.copyWith(
          y: box.bottom - (box.bottom - n.y) * k,
          inY: n.inY * k,
          outY: n.outY * k)
      : n.copyWith(
          x: box.left + (n.x - box.left) * k, inX: n.inX * k, outX: n.outX * k);
  return shape.copyWith(paths: [
    for (var run in shape.paths)
      run.copyWith(nodes: [for (var n in run.nodes) stretch(n)]),
  ]);
}

/// _copiesOf is [shape]'s repeat laid out: the shape itself, then each copy
/// moved on and coming in after the one before.
List<VectorShape> _copiesOf(VectorShape shape) {
  var r = shape.repeat;
  if (r == null || r.count <= 1) return [shape];
  var each = r.each ?? shape.cueLength;
  return [
    for (var i = 0; i < r.count; i++) _copy(shape, r, i, each),
  ];
}

VectorShape _copy(VectorShape shape, VectorRepeat r, int i, int? each) {
  var by = r.offsetOf(i);
  var colour = r.colours.isEmpty ? null : r.colours[i % r.colours.length];
  var timed = shape.cue == VectorCue.at;
  return shape.copyWith(
    paths: by == Offset.zero
        ? null
        : [
            for (var run in shape.paths)
              run.copyWith(
                  nodes: [for (var n in run.nodes) n.moved(n.point + by)]),
          ],
    label: shape.label?.moved(by),
    fill: colour != null && shape.fill != null ? colour : null,
    stroke: colour != null && shape.stroke != null ? colour : null,
    // The first keeps the shape's own cue; each copy follows the one before
    // (or, set in time, [each] frames after it).
    cue: i == 0 ? null : (timed ? VectorCue.at : VectorCue.after),
    cueAt: timed ? shape.cueAt + i * (each ?? 1) : null,
    cueLength: each,
    clearRepeat: true,
  );
}

final Expando<Path> _lines = Expando<Path>();

/// vectorLinePath is [shape]'s line as an area to fill, drawn point by
/// point (see VectorShape.ownLine). Worked out once per shape.
Path vectorLinePath(VectorShape shape) => _lines[shape] ??= _lineOutline(shape);

/// _lineOutline lays a band along each run in short steps, the width
/// blending point to point: a four-sided piece per step, a disc per step of
/// a curve so it bends without gaps, and each corner and cap. Every piece is
/// wound the same way so they fill as one shape, with no double paint where
/// they overlap: that matters for a half see-through line.
Path _lineOutline(VectorShape shape) {
  var out = Path()..fillType = PathFillType.nonZero;
  var base = shape.strokeWidth;
  if (base <= 0) return out;
  void piece(List<Offset> pts) {
    var area = 0.0;
    for (var i = 0; i < pts.length; i++) {
      var a = pts[i], b = pts[(i + 1) % pts.length];
      area += a.dx * b.dy - b.dx * a.dy;
    }
    if (area.abs() < 1e-12) return;
    out.addPolygon(area < 0 ? pts.reversed.toList() : pts, true);
  }

  void disc(Offset c, double r) {
    if (r <= 0) return;
    piece([
      for (var k = 0; k < 16; k++)
        c + Offset(math.cos(k * math.pi / 8), math.sin(k * math.pi / 8)) * r,
    ]);
  }

  Offset unit(Offset d) =>
      d.distance == 0 ? const Offset(1, 0) : d / d.distance;
  Offset normal(Offset d) {
    var u = unit(d);
    return Offset(-u.dy, u.dx);
  }

  // An end: nothing past the point for flat, a half disc's worth for round,
  // half the width on for square. [dir] points out of the line.
  void end(StrokeCap cap, Offset p, Offset dir, double w) {
    switch (cap) {
      case StrokeCap.butt:
        break;
      case StrokeCap.round:
        disc(p, w / 2);
      case StrokeCap.square:
        var s = normal(dir) * (w / 2), past = unit(dir) * (w / 2);
        piece([p + s, p + s + past, p - s + past, p - s]);
    }
  }

  // A corner, on its outside: the side the line turns away from.
  void corner(StrokeJoin join, Offset p, Offset into, Offset outOf, double w) {
    var a = unit(into), b = unit(outOf);
    var cross = a.dx * b.dy - a.dy * b.dx;
    if (cross.abs() < 1e-4 && a.dx * b.dx + a.dy * b.dy > 0) return;
    if (join == StrokeJoin.round) {
      disc(p, w / 2);
      return;
    }
    var nIn = normal(a), nOut = normal(b);
    var side = nIn.dx * b.dx + nIn.dy * b.dy > 0 ? -1.0 : 1.0;
    var h = w / 2;
    var e1 = p + nIn * side * h, e2 = p + nOut * side * h;
    var mid = nIn + nOut;
    var cosHalf = mid.distance / 2;
    // Sharp, unless so sharp the point would run off -- past four times
    // the width, as a stroke's own corners give up.
    if (join == StrokeJoin.miter && cosHalf > 1 / 4) {
      var tip = p + unit(mid) * side * (h / cosHalf);
      piece([p, e1, tip, e2]);
    } else {
      piece([p, e1, e2]);
    }
  }

  for (var run in shape.paths) {
    var nodes = run.nodes;
    if (nodes.length < 2) {
      if (nodes.length == 1) {
        disc(nodes.single.point, base * nodes.single.width / 2);
      }
      continue;
    }
    // How wide the line is [t] along the segment from point [i]: a curve
    // through the points' widths, so it does not level off at each.
    double widthAt(int i, double t) {
      double w(int k) {
        if (run.closed) return nodes[k % nodes.length].width;
        return nodes[k.clamp(0, nodes.length - 1)].width;
      }

      var w0 = w(i), w1 = w(i + 1);
      var m0 = (w1 - w(i - 1 + (run.closed ? nodes.length : 0))) / 2;
      var m1 = (w(i + 2) - w0) / 2;
      var t2 = t * t, t3 = t2 * t;
      var v = (2 * t3 - 3 * t2 + 1) * w0 +
          (t3 - 2 * t2 + t) * m0 +
          (-2 * t3 + 3 * t2) * w1 +
          (t3 - t2) * m1;
      // Never thinner than the thinner end, nor past the wider: no dips or
      // bulges the points do not have.
      return v.clamp(math.min(w0, w1), math.max(w0, w1)).toDouble();
    }

    var segments = <List<(Offset, Offset, double)>>[];
    var count = run.closed ? nodes.length : nodes.length - 1;
    for (var i = 0; i < count; i++) {
      var a = nodes[i], b = nodes[(i + 1) % nodes.length];
      var curved = a.hasOut || b.hasIn;
      var seg = Path()..moveTo(a.x, a.y);
      if (!curved) {
        seg.lineTo(b.x, b.y);
      } else {
        seg.cubicTo(a.outHandle.dx, a.outHandle.dy, b.inHandle.dx,
            b.inHandle.dy, b.x, b.y);
      }
      var metrics = seg.computeMetrics().toList();
      if (metrics.isEmpty || metrics.first.length == 0) continue;
      var m = metrics.first;
      var n = 1;
      if (curved || a.width != b.width) {
        var thinnest = base * math.max(0.05, math.min(a.width, b.width));
        n = (m.length / math.max(thinnest / 2, m.length / 200)).ceil();
        n = n.clamp(1, 200);
      }
      var steps = <(Offset, Offset, double)>[];
      for (var k = 0; k <= n; k++) {
        var t = k / n;
        var at = m.getTangentForOffset(m.length * t);
        if (at == null) continue;
        steps.add((at.position, at.vector, base * widthAt(i, t)));
      }
      if (steps.length < 2) continue;
      for (var k = 0; k + 1 < steps.length; k++) {
        var (p0, d0, w0) = steps[k];
        var (p1, d1, w1) = steps[k + 1];
        var s0 = normal(d0) * (w0 / 2), s1 = normal(d1) * (w1 / 2);
        piece([p0 + s0, p1 + s1, p1 - s1, p0 - s0]);
        if (curved && k > 0) disc(p0, w0 / 2);
      }
      segments.add(steps);
    }
    if (segments.isEmpty) continue;
    var joints = run.closed ? segments.length : segments.length - 1;
    for (var i = 0; i < joints; i++) {
      var before = segments[i], after = segments[(i + 1) % segments.length];
      var node = nodes[(i + 1) % nodes.length];
      var (p, into, w) = before.last;
      corner(node.join ?? shape.join, p, into, after.first.$2, w);
    }
    if (!run.closed) {
      var (p0, d0, w0) = segments.first.first;
      end(nodes.first.cap ?? shape.cap, p0, -d0, w0);
      var (p1, d1, w1) = segments.last.last;
      end(nodes.last.cap ?? shape.cap, p1, d1, w1);
    }
  }
  return out;
}

/// VectorDrawn is one thing a drawing draws: a shape, or a run of shapes
/// combined -- see VectorCombine -- the first one's colours on the outline
/// they make together.
typedef VectorDrawn = ({
  VectorShape style,
  Path outline,
  bool combined,
  List<VectorShape> members
});

final Expando<(List<VectorShape>, Path)> _combined =
    Expando<(List<VectorShape>, Path)>();

/// vectorDrawn is what [shapes] draw, in order: each shape alone, and each
/// run of combining shapes as one outline, worked out once while none of
/// its shapes changes.
List<VectorDrawn> vectorDrawn(List<VectorShape> shapes) {
  var out = <VectorDrawn>[];
  var i = 0;
  while (i < shapes.length) {
    var base = shapes[i];
    var j = i + 1;
    while (j < shapes.length && shapes[j].combine != null) {
      j++;
    }
    if (j == i + 1) {
      out.add((
        style: base,
        outline: vectorShapePath(base),
        combined: false,
        members: [base]
      ));
    } else {
      var members = shapes.sublist(i, j);
      var kept = _combined[base];
      Path outline;
      if (kept != null &&
          kept.$1.length == members.length &&
          [for (var k = 0; k < members.length; k++) k]
              .every((k) => identical(kept.$1[k], members[k]))) {
        outline = kept.$2;
      } else {
        outline = vectorShapePath(base);
        for (var m in members.skip(1)) {
          outline =
              Path.combine(m.combine!.operation, outline, vectorShapePath(m));
        }
        _combined[base] = (members, outline);
      }
      out.add(
          (style: base, outline: outline, combined: true, members: members));
    }
    i = j;
  }
  return out;
}

/// _paintLabel sets [label]'s words in its box, in [colour].
void _paintLabel(ui.Canvas canvas, VectorLabel label, Color colour) {
  if (colour.a <= 0) return;
  var painter = TextPainter(
    text: TextSpan(
      text: label.text,
      style: TextStyle(
        fontFamily: label.family,
        fontSize: label.size,
        fontWeight: fontWeightOf(label.weight),
        letterSpacing: label.spacing,
        height: label.leading,
        color: colour,
      ),
    ),
    textAlign: label.align,
    textDirection: TextDirection.ltr,
  )..layout(minWidth: label.width, maxWidth: label.width);
  painter.paint(canvas, label.at);
  painter.dispose();
}

/// maxDashPieces is the most dashes one shape's line is cut into: far more
/// than a line drawn here shows, and few enough to cut again on every
/// frame. Past it the rest of the line is drawn unbroken, so a dash too fine
/// to see on a line too long to cut still paints in a moment.
const maxDashPieces = 20000;

/// vectorDashed is [path] dashed as a shape's line is, for a test to count
/// the pieces it is cut into.
@visibleForTesting
Path vectorDashed(Path path, List<double> dash) => _dashed(path, dash);

/// _dashed is [path] broken into [dash] (on, off, on, off ...) lengths.
Path _dashed(Path path, List<double> dash) {
  var total = dash.fold(0.0, (a, b) => a + b);
  if (dash.isEmpty || total <= 0) return path;
  var out = Path();
  var pieces = 0;
  for (var m in path.computeMetrics()) {
    var at = 0.0, k = 0;
    while (at < m.length) {
      if (pieces >= maxDashPieces) {
        out.addPath(m.extractPath(at, m.length), Offset.zero);
        break;
      }
      var len = dash[k % dash.length];
      if (k.isEven) {
        out.addPath(
            m.extractPath(at, math.min(m.length, at + len)), Offset.zero);
        pieces++;
      }
      at += len;
      k++;
    }
  }
  return out;
}

/// _trimmedTo is the first [share] of each run of [path], for Draw on.
Path _trimmedTo(Path path, double share) {
  if (share >= 1) return path;
  var out = Path();
  for (var m in path.computeMetrics()) {
    out.addPath(m.extractPath(0, m.length * share), Offset.zero);
  }
  return out;
}

/// _headSpread and _headBarb are a drawing's arrowhead: its barbs end its
/// size back from the tip and 0.55 of that out either side.
final double _headSpread = math.atan(0.55);
final double _headBarb = math.sqrt(1 + 0.55 * 0.55);

/// _withHeads draws [shape]'s line ends on [path]'s open runs, and gives
/// back the line cut short so it ends inside an arrowhead, not past its tip.
Path _withHeads(ui.Canvas canvas, VectorShape shape, Path path, Paint paint) {
  if (shape.headStart == VectorHead.none && shape.headEnd == VectorHead.none) {
    return path;
  }
  var size = shape.headSize * shape.strokeWidth;
  var solid = Paint()
    ..color = paint.color
    ..shader = paint.shader
    ..isAntiAlias = true;
  var out = Path();
  for (var m in path.computeMetrics()) {
    if (m.isClosed || m.length <= 0) {
      out.addPath(m.extractPath(0, m.length), Offset.zero);
      continue;
    }
    var from = 0.0, to = m.length;
    void head(VectorHead kind, ui.Tangent? t, bool atEnd) {
      if (t == null || kind == VectorHead.none) return;
      // The way out of the line at this end.
      var dir = atEnd ? t.vector : -t.vector;
      var unit = dir.distance == 0 ? const Offset(1, 0) : dir / dir.distance;
      var side = Offset(-unit.dy, unit.dx);
      var tip = t.position;
      switch (kind) {
        case VectorHead.arrow:
          var (a, b) = arrowBarbs(tip, math.atan2(-unit.dy, -unit.dx),
              size * _headBarb, _headSpread);
          canvas.drawPath(Path()..addPolygon([tip, a, b], true), solid);
          var cut = math.min(size * 0.7, m.length / 2);
          if (atEnd) {
            to -= cut;
          } else {
            from += cut;
          }
        case VectorHead.dot:
          canvas.drawCircle(tip, size / 2, solid);
        case VectorHead.bar:
          canvas.drawLine(
              tip + side * (size / 2),
              tip - side * (size / 2),
              Paint()
                ..color = paint.color
                ..strokeWidth = shape.strokeWidth
                ..strokeCap = StrokeCap.butt);
        case VectorHead.none:
          break;
      }
    }

    head(shape.headStart, m.getTangentForOffset(0), false);
    head(shape.headEnd, m.getTangentForOffset(m.length), true);
    if (to > from) out.addPath(m.extractPath(from, to), Offset.zero);
  }
  return out;
}

/// _strokeDrawn draws the line of [d] with [paint]: a shape's own, or one
/// stroke round a combined outline -- [extra] wider, for a tint's reach --
/// [drawn] of it along, dashed and ended as the shape asks.
void _strokeDrawn(ui.Canvas canvas, VectorDrawn d, Paint paint,
    {double extra = 0, double drawn = 1}) {
  var shape = d.style;
  var plain = drawn >= 1 &&
      isUntrimmed(_trim) &&
      shape.dash == null &&
      shape.headStart == VectorHead.none &&
      shape.headEnd == VectorHead.none;
  if (!plain && !d.combined && !shape.ownLine) {
    var line = _trimmedTo(trimPath(vectorShapePath(shape), _trim), drawn);
    line = _withHeads(canvas, shape, line, paint);
    if (shape.dash case var dash?) line = _dashed(line, dash);
    canvas.drawPath(
        line,
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = shape.strokeWidth + extra
          ..strokeCap = shape.cap
          ..strokeJoin = shape.join);
    return;
  }
  if (!d.combined && shape.ownLine) {
    var band = vectorLinePath(shape);
    canvas.drawPath(band, paint..style = PaintingStyle.fill);
    if (extra > 0) {
      canvas.drawPath(
          band,
          paint
            ..style = PaintingStyle.stroke
            ..strokeWidth = extra
            ..strokeJoin = StrokeJoin.round);
    }
    return;
  }
  canvas.drawPath(
      d.combined ? d.outline : vectorShapePath(shape),
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = shape.strokeWidth + extra
        ..strokeCap = shape.cap
        ..strokeJoin = shape.join);
}

/// _atRest is the drawing whose skeleton is being built, drawn at rest
/// rather than posed, since bones are built on the rest pose (bones.dart);
/// null but while withVectorAtRest runs.
String? _atRest;

/// withVectorAtRest runs [paint] with the drawing [id] drawn at rest. The
/// stage building its skeleton paints through it, so no other stage, and
/// nothing painted once that stage is gone, draws the drawing unposed.
void withVectorAtRest(String? id, void Function() paint) {
  if (id == null) return paint();
  var was = _atRest;
  _atRest = id;
  try {
    paint();
  } finally {
    _atRest = was;
  }
}

final Expando<VectorElement> _shownKept = Expando<VectorElement>();

/// shownDrawing is [e] as it is drawn: posed by its skeleton (each shape
/// tied to a bone moved with it), or as it is with none.
VectorElement shownDrawing(VectorElement e) {
  if (e.bones.isEmpty || e.pose.isRest || e.id == _atRest) return e;
  var kept = _shownKept[e];
  if (kept != null) return kept;
  var shown = e.copyWith(shapes: e.posedShapes, pose: BonePose.rest);
  _shownKept[e] = shown;
  return shown;
}

/// paintVector draws [e] fitted into [box].
void paintVector(
    ui.Canvas canvas, Rect box, VectorElement e, CanvasImageSource? images) {
  if (box.width <= 0 || box.height <= 0) return;
  // Tinted, the drawing goes into a layer of its own and the tint is laid on
  // with srcIn: the colour wherever the drawing put anything, at its
  // opacity. See VectorElement.tint.
  var tint = e.tint;
  if (tint != null) {
    canvas.saveLayer(null, Paint());
    _paintVector(canvas, box, e, images);
    canvas.drawPaint(Paint()
      ..color = tint
      ..blendMode = BlendMode.srcIn);
    canvas.restore();
    return;
  }
  _paintVector(canvas, box, e, images);
}

void _paintVector(
    ui.Canvas canvas, Rect box, VectorElement e, CanvasImageSource? images) {
  var shapes = e.shapes;
  if (shapes == null) {
    // The only exact way to draw a drawing not yet taken apart.
    var drawn = images?.resolveVector(e.assetId);
    if (drawn == null) {
      _placeholder(canvas, box);
      return;
    }
    var whole = Offset.zero & drawn.size;
    var p = e.placement(box, whole);
    canvas.save();
    // A cropped drawing shows only its window -- see VectorElement.crop.
    if (e.shownIn(box, whole) case var shown?) canvas.clipRect(shown);
    canvas.translate(p.dx, p.dy);
    canvas.scale(p.sx, p.sy);
    canvas.drawPicture(drawn.picture);
    canvas.restore();
    return;
  }

  var p = e.placement(box, e.viewBox);
  canvas.save();
  if (e.shownIn(box, e.viewBox) case var shown?) canvas.clipRect(shown);
  canvas.translate(p.dx, p.dy);
  canvas.scale(p.sx, p.sy);
  for (var d in vectorDrawn(vectorShown(shapes))) {
    _paintGroup(canvas, d);
  }
  canvas.restore();
}

/// _paintGroup draws one shape -- with whatever is combined into it, its
/// tints and its rub-outs -- in the drawing's own units.
void _paintGroup(ui.Canvas canvas, VectorDrawn d, {bool evenHidden = false}) {
  var shape = d.style;
  // Hidden from its Layers row: left out, its place in the order kept.
  if (shape.hidden && !evenHidden) return;
  // Tinted or rubbed out, a shape goes into a layer of its own, so what is
  // drawn over it later is untouched. See _paintTints and _paintErasures.
  var layered = shape.tints.isNotEmpty || shape.erasures.isNotEmpty;
  if (layered) canvas.saveLayer(null, Paint());
  // A fade runs across the shape's own box, as a shape element's does.
  Paint paintOf(Color c, GradientSpec? fade, Rect area) {
    var paint = Paint()
      ..color = c
      ..isAntiAlias = true;
    if (fade != null) {
      paint.shader = PaintSpec(c, gradient: fade).shaderFor(area);
    }
    return paint;
  }

  // Drawing on, the fill comes in behind the line: faint until it is
  // nearly all drawn.
  var drawn = _drawnShare;
  Color faded(Color c, double k) => k >= 1 ? c : c.withValues(alpha: c.a * k);
  if (shape.fill case var fill?
      when fill.a > 0 && (d.combined || _hasPoints(shape))) {
    canvas.drawPath(
        d.outline,
        paintOf(
            faded(fill, drawn * drawn), shape.fillFade, d.outline.getBounds()));
  }
  if (shape.stroke case var stroke?
      when stroke.a > 0 && shape.strokeWidth > 0 && drawn > 0) {
    _strokeDrawn(
        canvas,
        d,
        paintOf(stroke, shape.strokeFade,
            d.outline.getBounds().inflate(shape.strokeWidth / 2)),
        drawn: drawn);
  }
  if (shape.label case var label? when label.text.isNotEmpty) {
    _paintLabel(canvas, label,
        faded(label.color ?? shape.fill ?? const Color(0xFFFFFFFF), drawn));
  }
  if (layered) {
    if (shape.tints.isNotEmpty) _paintTints(canvas, d.members, shape.tints);
    if (shape.erasures.isNotEmpty) {
      _paintErasures(canvas, d.members, shape.erasures);
    }
    canvas.restore();
  }
}

/// naturalTimes is when each of [shapes]' groups comes in, in its own frames,
/// before the arrival is fitted round them all: its start, counted from the
/// first, and its length (its own, or the drawing's [span]). With the one
/// before, it starts as that one starts; after it, as that one finishes;
/// after a gap, that many frames later (earlier if negative). See VectorCue.
List<(double, double)> naturalTimes(List<VectorShape> shapes, int span) {
  var out = <(double, double)>[];
  for (var (i, d) in vectorDrawn(shapes).indexed) {
    var s = d.style;
    var length = math.max(1, s.cueLength ?? span).toDouble();
    var start = 0.0;
    if (i > 0) {
      var (before, took) = out[i - 1];
      start = switch (s.cue) {
        VectorCue.together => before,
        VectorCue.after => before + took,
        VectorCue.gap => math.max(before, before + took + s.cueGap),
        VectorCue.at => s.cueAt.toDouble(),
      };
    }
    out.add((start, length));
  }
  return out;
}

/// naturalLength is how many of their own frames [shapes] take to come in,
/// first start to last finish.
double naturalLength(List<VectorShape> shapes, int span) {
  var times = naturalTimes(shapes, span);
  if (times.isEmpty) return span.toDouble();
  return times.map((t) => t.$1 + t.$2).reduce(math.max);
}

/// cueTimes is when each of [shapes]' groups comes in, in frames from the
/// start of the drawing's arrival, all fitted into its [span]: stretching
/// the arrival stretches them alike. See naturalTimes.
List<(double, double)> cueTimes(List<VectorShape> shapes, int span) {
  var times = naturalTimes(shapes, span);
  // Set in time, they are real frames: not fitted to the arrival.
  if (vectorTimed(shapes)) return times;
  var whole = naturalLength(shapes, span);
  var k = whole <= 0 ? 1.0 : span / whole;
  return [for (var (start, length) in times) (start * k, length * k)];
}

/// cueStarts is the frame each group starts on -- see cueTimes.
List<double> cueStarts(List<VectorShape> shapes, int span) =>
    [for (var (start, _) in cueTimes(shapes, span)) start];

/// vectorTimed is whether any of [shapes] is set to a time of its own
/// (VectorCue.at): then every shape's times are real frames.
bool vectorTimed(List<VectorShape> shapes) =>
    shapes.any((s) => s.cue == VectorCue.at && s.combine == null);

/// sequenced is whether any of [shapes] comes in other than with the one
/// before -- whether the drawing comes in shape by shape rather than as one.
bool sequenced(List<VectorShape> shapes) {
  var groups = vectorDrawn(shapes);
  return vectorTimed(shapes) ||
      groups.skip(1).any((d) => d.style.cue != VectorCue.together) ||
      groups.any((d) => d.style.cueLength != null);
}

/// vectorArrivalSpan is where [e]'s arrival starts on the timeline and how
/// many frames it takes at [rate], or null where it has none. See
/// own_motion.dart.
(int, int)? vectorArrivalSpan(VectorElement e, int rate) =>
    ownSpan(e, MotionKind.arrive, rate);

/// paintVectorGroup draws [d], one of [e]'s groups, alone, fitted into [box]
/// as the whole drawing is: for a drawing coming in shape by shape.
void paintVectorGroup(
    ui.Canvas canvas, Rect box, VectorElement e, VectorDrawn d) {
  var p = e.placement(box, e.viewBox);
  canvas.save();
  if (e.shownIn(box, e.viewBox) case var shown?) canvas.clipRect(shown);
  canvas.translate(p.dx, p.dy);
  canvas.scale(p.sx, p.sy);
  _paintGroup(canvas, d);
  canvas.restore();
}

/// paintVectorThumbnail draws [d], one layer of a drawing, alone and filling
/// [size] for its Layers row: drawn even if hidden, so it still shows what
/// it is.
void paintVectorThumbnail(ui.Canvas canvas, Size size, VectorDrawn d) =>
    paintVectorThumbnails(canvas, size, [d]);

/// paintVectorThumbnails draws [drawn] together, as they stand to each other,
/// fitted to [size]: a merged layer of several shapes, each in its own fill
/// and line.
void paintVectorThumbnails(
    ui.Canvas canvas, Size size, List<VectorDrawn> drawn) {
  Rect? r;
  for (var d in drawn) {
    var b = d.outline
        .getBounds()
        .inflate(d.style.stroke == null ? 0 : d.style.strokeWidth / 2);
    r = r == null ? b : r.expandToInclude(b);
  }
  if (r == null || r.isEmpty || r.width <= 0 && r.height <= 0) return;
  var w = math.max(r.width, 1e-6), h = math.max(r.height, 1e-6);
  var k = math.min(size.width / w, size.height / h) * 0.86;
  canvas.save();
  canvas.clipRect(Offset.zero & size);
  canvas.translate(size.width / 2, size.height / 2);
  canvas.scale(k);
  canvas.translate(-r.center.dx, -r.center.dy);
  for (var d in drawn) {
    _paintGroup(canvas, d, evenHidden: true);
  }
  canvas.restore();
}

/// vectorGroupBox is where [d], one of [e]'s groups, lies when the drawing
/// is fitted into [box].
Rect vectorGroupBox(Rect box, VectorElement e, VectorDrawn d) {
  var p = e.placement(box, e.viewBox);
  var r = d.outline
      .getBounds()
      .inflate(d.style.stroke == null ? 0 : d.style.strokeWidth / 2);
  return Rect.fromLTRB(r.left * p.sx + p.dx, r.top * p.sy + p.dy,
      r.right * p.sx + p.dx, r.bottom * p.sy + p.dy);
}

/// _paintTints lays the tint brush's strokes over [shapes], each seen only
/// on the drawing's lines, fills or both.
///
/// The strokes go into a layer of their own, cut down afterwards to those
/// parts, so a soft brush fades into the drawing and an eraser takes tint
/// off without touching it. Strokes in a row showing in the same places
/// share one cut. The layer is laid source-atop, recolouring the drawing
/// within its edges; laid over, half-covered edge pixels would keep a ring
/// of the old colour.
void _paintTints(
    ui.Canvas canvas, List<VectorShape> shapes, List<VectorTint> tints) {
  // A pixel and a half, in the drawing's units: how far each part's cut
  // reaches past its edge, so the edge pixels are tinted whole. Source-atop
  // keeps the reach off anything the drawing does not cover.
  var m = canvas.getTransform();
  var pixel = math.sqrt(m[0] * m[0] + m[1] * m[1]);
  var bleed = pixel > 0 ? 1.5 / pixel : 0.0;
  canvas.saveLayer(null, Paint()..blendMode = BlendMode.srcATop);
  var i = 0;
  while (i < tints.length) {
    var t = tints[i];
    if (t.erase) {
      _paintTintStroke(canvas, t, Paint()..blendMode = BlendMode.dstOut);
      i++;
      continue;
    }
    canvas.saveLayer(null, Paint());
    var j = i;
    while (j < tints.length &&
        !tints[j].erase &&
        tints[j].line == t.line &&
        tints[j].fill == t.fill) {
      _paintTintStroke(canvas, tints[j], Paint());
      j++;
    }
    canvas.saveLayer(null, Paint()..blendMode = BlendMode.dstIn);
    _paintCoverage(canvas, shapes, line: t.line, fill: t.fill, bleed: bleed);
    canvas.restore();
    canvas.restore();
    i = j;
  }
  canvas.restore();
}

/// _paintErasures takes the eraser's rub-outs out of the drawing's layer:
/// everything under each, or only its lines or fills where it rubs out only
/// those. Rub-outs in a row taking out the same parts share one cut.
void _paintErasures(
    ui.Canvas canvas, List<VectorShape> shapes, List<VectorTint> erasures) {
  var i = 0;
  while (i < erasures.length) {
    var t = erasures[i];
    var j = i;
    while (j < erasures.length &&
        erasures[j].line == t.line &&
        erasures[j].fill == t.fill) {
      j++;
    }
    var run = erasures.sublist(i, j);
    i = j;
    if (!t.line && !t.fill) continue;
    if (t.line && t.fill) {
      for (var r in run) {
        _paintTintStroke(canvas, r, Paint()..blendMode = BlendMode.dstOut);
      }
      continue;
    }
    canvas.saveLayer(null, Paint()..blendMode = BlendMode.dstOut);
    for (var r in run) {
      _paintTintStroke(canvas, r, Paint());
    }
    canvas.saveLayer(null, Paint()..blendMode = BlendMode.dstIn);
    _paintCoverage(canvas, shapes, line: t.line, fill: t.fill);
    canvas.restore();
    canvas.restore();
  }
}

/// _paintTintStroke draws one stroke of the brush with [paint]: its colour,
/// or its gradient laid across the stroke.
void _paintTintStroke(ui.Canvas canvas, VectorTint t, Paint paint) {
  var width = math.max(t.width, 1e-3);
  var soft = t.soft.clamp(0.0, 1.0);
  paint.isAntiAlias = true;
  if (t.erase) {
    paint.color = const Color(0xFF000000);
  } else {
    var area = Rect.fromPoints(t.points.first, t.points.first);
    for (var p in t.points) {
      area = area.expandToInclude(Rect.fromPoints(p, p));
    }
    t.paint.into(paint, area.inflate(t.width / 2));
  }
  if (soft > 0) {
    // The fade is the blur; the hard middle shrinks to leave room for it, so
    // the brush covers about as much soft as hard.
    paint.maskFilter = MaskFilter.blur(BlurStyle.normal, width * soft / 4);
    width *= 1 - soft / 2;
  }
  var first = t.points.first;
  if (t.points.length == 1) {
    canvas.drawCircle(first, width / 2, paint);
    return;
  }
  var path = Path()..moveTo(first.dx, first.dy);
  for (var p in t.points.skip(1)) {
    path.lineTo(p.dx, p.dy);
  }
  canvas.drawPath(
      path,
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round);
}

/// _paintCoverage draws where the drawing shows, solid: its fills, lines or
/// both, the shape a tint is cut down to. In drawing order, so a line over a
/// fill hides that much of it; what is not to be tinted is drawn as a cut.
void _paintCoverage(ui.Canvas canvas, List<VectorShape> shapes,
    {required bool line, required bool fill, double bleed = 0}) {
  Paint mark(bool keep) => Paint()
    ..color = const Color(0xFF000000)
    ..blendMode = keep ? BlendMode.srcOver : BlendMode.dstOut
    ..isAntiAlias = true;
  // First each kept part reaching [bleed] past its edges, so its edge pixels
  // are covered whole; then the parts in order over that, kept or cut, so
  // the reach survives only off the drawing's edge (where source-atop keeps
  // it to half-covered pixels) and never onto a part not being tinted.
  var drawn = vectorDrawn(shapes);
  if (bleed > 0) {
    for (var d in drawn) {
      var shape = d.style;
      if (fill && (shape.fill?.a ?? 0) > 0) {
        canvas.drawPath(
            d.outline,
            mark(true)
              ..style = PaintingStyle.stroke
              ..strokeWidth = bleed * 2
              ..strokeJoin = StrokeJoin.round);
      }
      if (line && (shape.stroke?.a ?? 0) > 0 && shape.strokeWidth > 0) {
        _strokeDrawn(canvas, d, mark(true), extra: bleed * 2);
      }
    }
  }
  for (var d in drawn) {
    var shape = d.style;
    if ((shape.fill?.a ?? 0) > 0) canvas.drawPath(d.outline, mark(fill));
    if ((shape.stroke?.a ?? 0) > 0 && shape.strokeWidth > 0) {
      _strokeDrawn(canvas, d, mark(line));
    }
  }
}

/// _placeholder is a Vector element with nothing in it yet: a dashed box
/// with a pen in it, so it can be found and picked.
void _placeholder(ui.Canvas canvas, Rect box) {
  var ink = Paint()
    ..color = const Color(0x99888888)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.5;
  var r = RRect.fromRectAndRadius(box.deflate(1), const Radius.circular(6));
  canvas.drawRRect(r, Paint()..color = const Color(0x22888888));
  // Dashed by hand: short pieces round the box.
  canvas.drawPath(
      dashedOutline("vectorPlaceholder", box, 5, 10, () => Path()..addRRect(r)),
      ink);
  // A curve and its two handles: what a drawing is made of.
  var c = box.center;
  var s = box.shortestSide * 0.18;
  var curve = Path()
    ..moveTo(c.dx - s, c.dy + s * 0.4)
    ..cubicTo(c.dx - s * 0.4, c.dy - s * 1.2, c.dx + s * 0.4, c.dy + s * 1.2,
        c.dx + s, c.dy - s * 0.4);
  canvas.drawPath(curve, ink..strokeWidth = 2);
  var dot = Paint()..color = const Color(0xCC888888);
  canvas.drawCircle(Offset(c.dx - s, c.dy + s * 0.4), 3, dot);
  canvas.drawCircle(Offset(c.dx + s, c.dy - s * 0.4), 3, dot);
}
