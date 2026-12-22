import 'dart:convert';
import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/bones.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';

// vector_svg.dart writes a drawing's shapes back out as an SVG file: each
// shape a path (its runs of points, curved where they have handles), with
// its fill, stroke, width, ends, joins, dashes and fill rule -- what svg_import.dart
// reads in. A sprite's drawn frame edited in the Vector editor is saved so.
// Gradients are written as their first colour, as they are read. A shape's
// rub-outs (the eraser) are written as a mask over it, so a sprite drawing
// the frame sees them; its rub-outs and tint strokes are kept whole on the
// path (data-rub, data-tints) for importSvg to read back. Tints are not drawn
// in the SVG itself.

/// vectorSvg is [shapes] as an SVG file over [viewBox].
String vectorSvg(Rect viewBox, List<VectorShape> shapes, {List<VectorBone> bones = const []}) {
  String n(double v) => (v * 100).round() / 100 == v.roundToDouble() ? "${v.round()}" : ((v * 100).round() / 100).toString();
  String colour(Color c) =>
      "#${[c.r, c.g, c.b].map((v) => (v * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, "0")).join()}";
  var out = StringBuffer()
    ..write('<svg xmlns="http://www.w3.org/2000/svg" viewBox="${n(viewBox.left)} ${n(viewBox.top)} '
        '${n(viewBox.width)} ${n(viewBox.height)}" width="${n(viewBox.width)}" height="${n(viewBox.height)}"'
        // Its skeleton, read back by importSvg: a sprite's frame keeps its rig.
        '${bones.isEmpty ? "" : ' data-bones="${_attr(bonesJson(bones))}"'}>\n');
  var masks = 0;
  for (var s in shapes) {
    if (s.hidden) continue;
    var d = StringBuffer();
    for (var run in s.paths) {
      var nodes = run.nodes;
      if (nodes.isEmpty) continue;
      d.write("M${n(nodes.first.x)},${n(nodes.first.y)} ");
      var count = run.closed ? nodes.length : nodes.length - 1;
      for (var i = 0; i < count; i++) {
        var a = nodes[i], b = nodes[(i + 1) % nodes.length];
        if (a.hasOut || b.hasIn) {
          d.write("C${n(a.outHandle.dx)},${n(a.outHandle.dy)} ${n(b.inHandle.dx)},${n(b.inHandle.dy)} "
              "${n(b.x)},${n(b.y)} ");
        } else {
          d.write("L${n(b.x)},${n(b.y)} ");
        }
      }
      if (run.closed) d.write("Z ");
    }
    if (d.isEmpty) continue;
    var attrs = <String>['d="${d.toString().trim()}"'];
    var fill = s.fill;
    attrs.add(fill == null || fill.a == 0 ? 'fill="none"' : 'fill="${colour(fill)}"');
    if (fill != null && fill.a > 0 && fill.a < 1) attrs.add('fill-opacity="${n(fill.a)}"');
    var stroke = s.stroke;
    if (stroke != null && stroke.a > 0 && s.strokeWidth > 0) {
      attrs.add('stroke="${colour(stroke)}"');
      if (stroke.a < 1) attrs.add('stroke-opacity="${n(stroke.a)}"');
      attrs.add('stroke-width="${n(s.strokeWidth)}"');
      attrs.add('stroke-linecap="${switch (s.cap) { StrokeCap.round => "round", StrokeCap.square => "square", _ => "butt" }}"');
      attrs.add('stroke-linejoin="${switch (s.join) { StrokeJoin.round => "round", StrokeJoin.bevel => "bevel", _ => "miter" }}"');
      // A length too short to write to two places is written a hundredth
      // long, as the panel's dots are, so it reads back a dot, not nought.
      if (s.dash case var dash? when dash.isNotEmpty) {
        attrs.add('stroke-dasharray="${dash.map((d) => n(d < 0.01 ? 0.01 : d)).join(" ")}"');
      }
    }
    if (s.evenOdd) attrs.add('fill-rule="evenodd"');
    // Its name, read back by importSvg: a sprite's frames are kept as SVG.
    if (s.name.isNotEmpty) attrs.add('data-name="${_attr(s.name)}"');
    if (s.bone.isNotEmpty && bones.isNotEmpty) attrs.add('data-bone="${_attr(s.bone)}"');
    if (s.boneByHand && bones.isNotEmpty) attrs.add('data-bone-hand="1"');
    if (s.weights.isNotEmpty && bones.isNotEmpty) {
      attrs.add('data-weights="${_attr(jsonEncode(weightsJson(s.weights)))}"');
    }
    if (s.layer.isNotEmpty) attrs.add('data-layer="${_attr(s.layer)}"');
    if (s.tints.isNotEmpty) {
      attrs.add('data-tints="${_attr(jsonEncode([for (var t in s.tints) t.toJson()]))}"');
    }
    if (s.erasures.isNotEmpty) {
      // Rubbed out where the eraser went: black in the mask, the rest white.
      var id = "rub${masks++}";
      Rect? box;
      void take(Rect r) => box = box == null ? r : box!.expandToInclude(r);
      for (var run in s.paths) {
        for (var p in run.nodes) {
          take(Rect.fromCircle(center: p.point, radius: s.strokeWidth + 1));
          if (p.hasIn) take(Rect.fromCircle(center: p.inHandle, radius: 1));
          if (p.hasOut) take(Rect.fromCircle(center: p.outHandle, radius: 1));
        }
      }
      var marks = StringBuffer();
      for (var t in s.erasures) {
        var r = t.width / 2;
        if (t.points.length == 1) {
          var c = t.points.first;
          marks.write('<circle cx="${n(c.dx)}" cy="${n(c.dy)}" r="${n(r)}" fill="black"/>');
        } else {
          var line = [for (var (i, p) in t.points.indexed) "${i == 0 ? "M" : "L"}${n(p.dx)},${n(p.dy)}"].join(" ");
          marks.write('<path d="$line" fill="none" stroke="black" stroke-width="${n(t.width)}" '
              'stroke-linecap="round" stroke-linejoin="round"/>');
        }
      }
      var b = box;
      if (b != null) {
        out.write('<mask id="$id" data-rub="1" maskUnits="userSpaceOnUse" x="${n(b.left)}" y="${n(b.top)}" '
            'width="${n(b.width)}" height="${n(b.height)}"><rect x="${n(b.left)}" y="${n(b.top)}" '
            'width="${n(b.width)}" height="${n(b.height)}" fill="white"/>$marks</mask>\n');
        attrs.add('mask="url(#$id)"');
      }
      attrs.add('data-rub="${_attr(jsonEncode([for (var t in s.erasures) t.toJson()]))}"');
    }
    out.write("<path ${attrs.join(" ")}/>\n");
  }
  out.write("</svg>\n");
  return out.toString();
}

/// _attr is [v] safe inside a double-quoted attribute.
String _attr(String v) =>
    v.replaceAll("&", "&amp;").replaceAll('"', "&quot;").replaceAll("<", "&lt;").replaceAll(">", "&gt;");
