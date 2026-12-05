import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/bones.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';

// vector_svg.dart writes a drawing's shapes back out as an SVG file: each
// shape a path (its runs of points, curved where they have handles), with
// its fill, stroke, width, ends, joins and fill rule -- what svg_import.dart
// reads in. A sprite's drawn frame edited in the Vector editor is saved so.
// Gradients are written as their first colour, as they are read; tints and
// rub-outs, which SVG has no plain way to say, are left out.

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
    }
    if (s.evenOdd) attrs.add('fill-rule="evenodd"');
    // Its name, read back by importSvg: a sprite's frames are kept as SVG.
    if (s.name.isNotEmpty) attrs.add('data-name="${_attr(s.name)}"');
    if (s.bone.isNotEmpty && bones.isNotEmpty) attrs.add('data-bone="${_attr(s.bone)}"');
    if (s.layer.isNotEmpty) attrs.add('data-layer="${_attr(s.layer)}"');
    out.write("<path ${attrs.join(" ")}/>\n");
  }
  out.write("</svg>\n");
  return out.toString();
}

/// _attr is [v] safe inside a double-quoted attribute.
String _attr(String v) =>
    v.replaceAll("&", "&amp;").replaceAll('"', "&quot;").replaceAll("<", "&lt;").replaceAll(">", "&gt;");
