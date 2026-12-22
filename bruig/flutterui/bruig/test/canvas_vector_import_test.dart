import 'dart:convert';
import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/svg_import.dart';
import 'package:bruig/plugin_system/canvas/model/vector_svg.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/element_samples.dart';

// canvas_vector_import_test.dart is an .svg taken apart into the shapes a
// Vector element edits, and the element itself saved and read back.

SvgImport read(String body, {String attrs = 'viewBox="0 0 100 100"'}) =>
    importSvg('<svg xmlns="http://www.w3.org/2000/svg" $attrs>$body</svg>')!;

/// outOfBounds is every number of [read] a saved drawing could not hold: not
/// finite, or past a drawing's limits (canvas_limits.dart), or a colour's
/// alpha outside nought to one. Empty for a drawing in bounds.
List<String> outOfBounds(SvgImport read) {
  var out = <String>[];
  void place(String what, double v) {
    if (!v.isFinite || v.abs() > maxDrawingCoordinate) out.add("$what $v");
  }

  var box = read.viewBox;
  for (var v in [box.left, box.top, box.width, box.height]) {
    place("viewBox", v);
  }
  for (var s in read.shapes) {
    place("line width", s.strokeWidth);
    if (s.strokeWidth < 0) out.add("line width ${s.strokeWidth}");
    for (var c in [s.fill, s.stroke]) {
      if (c != null && !(c.a >= 0 && c.a <= 1)) out.add("alpha ${c.a}");
    }
    for (var p in s.paths) {
      for (var n in p.nodes) {
        for (var v in [n.x, n.y, n.inX, n.inY, n.outX, n.outY]) {
          place("point", v);
        }
      }
    }
    for (var t in [...s.tints, ...s.erasures]) {
      place("tint width", t.width);
      for (var p in t.points) {
        place("tint point", p.dx);
        place("tint point", p.dy);
      }
    }
    for (var d in s.dash ?? const <double>[]) {
      if (!(d >= minDashLength && d <= maxDrawingCoordinate)) {
        out.add("dash $d");
      }
    }
  }
  return out;
}

/// pointsIn is how many points [read] holds as a drawing counts them
/// (maxDrawingPoints): every point, and one more for each run and stroke.
int pointsIn(SvgImport read) {
  var n = 0;
  for (var s in read.shapes) {
    for (var p in s.paths) {
      n += p.nodes.length + 1;
    }
    for (var t in [...s.tints, ...s.erasures]) {
      n += t.points.length + 1;
    }
  }
  return n;
}

void main() {
  group("paths", () {
    test("lines, closed", () {
      var s = read('<path d="M10 10 L90 10 L50 80 Z"/>');
      expect(s.shapes, hasLength(1));
      var run = s.shapes.single.paths.single;
      expect(run.closed, isTrue);
      expect([
        for (var n in run.nodes) n.point
      ], const [
        Offset(10, 10),
        Offset(90, 10),
        Offset(50, 80),
      ]);
      expect(s.shapes.single.fill, const Color(0xFF000000),
          reason: "black when nothing says otherwise, as SVG has it");
      expect(s.shapes.single.stroke, isNull);
    });

    test("relative, horizontal and vertical, and run together", () {
      var s = read('<path d="m10,10h20v20h-20z"/>');
      expect([
        for (var n in s.shapes.single.paths.single.nodes) n.point
      ], const [
        Offset(10, 10),
        Offset(30, 10),
        Offset(30, 30),
        Offset(10, 30)
      ]);
      var tight = read('<path d="M1-1L2.5.5-3e1,4"/>');
      expect([for (var n in tight.shapes.single.paths.single.nodes) n.point],
          const [Offset(1, -1), Offset(2.5, 0.5), Offset(-30, 4)]);
    });

    test("numbers run together: signs, points and exponents", () {
      var s = read('<path d="M-.5.5L1e1-1E-1h+3 2e 1"/>');
      expect([
        for (var n in s.shapes.single.paths.single.nodes) n.point
      ], const [
        Offset(-0.5, 0.5),
        Offset(10, -0.1),
        Offset(13, -0.1),
        Offset(15, -0.1),
      ], reason: "an e with no digits after it is no part of the number");
    });

    test("curves keep their handles, and a smooth join is smooth", () {
      var s = read('<path d="M0 50 C0 0 50 0 50 50 S100 100 100 50"/>');
      var nodes = s.shapes.single.paths.single.nodes;
      expect(nodes, hasLength(3));
      expect(nodes[0].outHandle, const Offset(0, 0));
      expect(nodes[1].inHandle, const Offset(50, 0));
      expect(nodes[1].outHandle, const Offset(50, 100),
          reason: "S reflects the last handle");
      expect(nodes[1].smooth, isTrue);
      expect(nodes[0].smooth, isFalse, reason: "an end has one handle");
    });

    test("quadratics become cubics through the same points", () {
      var s = read('<path d="M0 0 Q50 100 100 0"/>');
      var path = s.shapes.single.path;
      var mid = path.computeMetrics().single;
      var half = mid.getTangentForOffset(mid.length / 2)!.position;
      expect(half.dx, closeTo(50, 0.5));
      expect(half.dy, closeTo(50, 0.5), reason: "a quadratic peaks at half");
    });

    test("arcs are drawn as curves, ending where they should", () {
      var s = read('<path d="M10 50 A40 40 0 0 1 90 50"/>');
      var nodes = s.shapes.single.paths.single.nodes;
      expect(nodes.last.point.dx, closeTo(90, 1e-6));
      expect(nodes.last.point.dy, closeTo(50, 1e-6));
      var b = s.shapes.single.path.getBounds();
      expect(b.top, closeTo(10, 0.3), reason: "a half circle over the top");
    });
  });

  group("basic shapes", () {
    test("a rectangle, square and rounded", () {
      expect(
          read('<rect x="10" y="10" width="50" height="20"/>')
              .shapes
              .single
              .paths
              .single
              .nodes,
          hasLength(4));
      var round = read('<rect x="0" y="0" width="100" height="50" rx="10"/>');
      expect(round.shapes.single.paths.single.nodes, hasLength(maxDashLengths));
      var b = round.shapes.single.path.getBounds();
      expect(b.left, closeTo(0, 1e-6));
      expect(b.width, closeTo(100, 1e-6));
      expect(b.height, closeTo(50, 1e-6));
    });

    test("circles, ellipses, lines and polygons", () {
      var c = read('<circle cx="50" cy="50" r="40"/>').shapes.single;
      expect(c.paths.single.nodes, hasLength(4));
      var b = c.path.getBounds();
      expect(b.left, closeTo(10, 0.01));
      expect(b.bottom, closeTo(90, 0.01));
      expect(
          read('<ellipse cx="50" cy="50" rx="40" ry="20"/>')
              .shapes
              .single
              .path
              .getBounds()
              .height,
          closeTo(40, 0.01));
      var line = read('<line x1="0" y1="0" x2="10" y2="10" stroke="red"/>');
      expect(line.shapes.single.paths.single.closed, isFalse);
      expect(
          read('<polygon points="0,0 10,0 5,10"/>')
              .shapes
              .single
              .paths
              .single
              .closed,
          isTrue);
    });
  });

  group("style and placement", () {
    test("inherited from groups, from classes, and its own wins", () {
      var s = read('''
        <style>.blue { fill: #00f } .wide { stroke-width: 6 }</style>
        <g fill="red" stroke="#000">
          <rect width="10" height="10"/>
          <rect class="blue wide" width="10" height="10"/>
          <rect class="blue" style="fill: lime" width="10" height="10"/>
        </g>''');
      expect([
        for (var x in s.shapes) x.fill
      ], const [
        Color(0xFFFF0000),
        Color(0xFF0000FF),
        Color(0xFF00FF00),
      ]);
      expect(s.shapes[1].strokeWidth, 6);
      expect(s.shapes[0].stroke, const Color(0xFF000000));
    });

    test("transforms move the points and widen the strokes", () {
      var s = read('<g transform="translate(10 20) scale(2)">'
          '<rect width="10" height="5" stroke="black" stroke-width="1"/></g>');
      var b = s.shapes.single.path.getBounds();
      expect(b, const Rect.fromLTWH(10, 20, 20, 10));
      expect(s.shapes.single.strokeWidth, 2);
    });

    test("nothing to paint is nothing; hidden is left out", () {
      var s = read('<rect width="5" height="5" fill="none"/>'
          '<rect width="5" height="5" style="display:none"/>');
      expect(s.shapes, isEmpty);
    });

    test("what cannot be kept is said, and a gradient is made solid", () {
      var s = read('''
        <defs><linearGradient id="g"><stop offset="0" stop-color="#f00"/>
          <stop offset="1" stop-color="#00f"/></linearGradient></defs>
        <rect width="10" height="10" fill="url(#g)"/>
        <text x="0" y="0">Hello</text>''');
      expect(s.shapes.single.fill, const Color(0xFFFF0000));
      expect(s.dropped, containsAll(["gradients (made solid)", "text"]));
    });

    test("the viewBox, or the size where there is none", () {
      expect(
          read('<rect width="1" height="1"/>', attrs: 'viewBox="5 5 40 20"')
              .viewBox,
          const Rect.fromLTWH(5, 5, 40, 20));
      expect(
          read('<rect width="1" height="1"/>', attrs: 'width="64" height="32"')
              .viewBox,
          const Rect.fromLTWH(0, 0, 64, 32));
    });

    test("colours as SVG writes them", () {
      expect(parseSvgColor("#abc"), const Color(0xFFAABBCC));
      expect(parseSvgColor("#11223380"), const Color(0x80112233));
      expect(parseSvgColor("rgb(255, 0, 0)"), const Color(0xFFFF0000));
      expect(parseSvgColor("rgba(0,0,255,0.5)")!.a, closeTo(0.5, 0.01));
      expect(parseSvgColor("rebeccapurple-nonsense"), isNull);
      expect(parseSvgColor("navy"), const Color(0xFF000080));
    });
  });

  group("dashes", () {
    test("a dashed line written out as SVG and read back keeps its dash", () {
      var dashed = DashKind.dashed.on(
          read('<path d="M0 0 L50 0" stroke="black" stroke-width="2"/>')
              .shapes
              .single);
      var back = read(vectorSvg(const Rect.fromLTWH(0, 0, 100, 100), [dashed])
              .replaceAll(RegExp(r"^<svg[^>]*>|</svg>\s*$"), ""))
          .shapes
          .single;
      expect(dashed.dash, [6, 4]);
      expect(back.dash, dashed.dash);
      expect(DashKind.of(back), DashKind.dashed);
    });

    test("a dash array is read as SVG draws it, widened with the line", () {
      List<double>? dashOf(String attrs) =>
          read('<path d="M0 0 L50 0" stroke="black" $attrs/>')
              .shapes
              .single
              .dash;
      expect(dashOf('stroke-dasharray="4 2"'), [4, 2]);
      expect(dashOf('style="stroke-dasharray: 4, 2"'), [4, 2]);
      // An odd count is repeated to make it even.
      expect(dashOf('stroke-dasharray="4 2 1"'), [4, 2, 1, 4, 2, 1]);
      expect(dashOf('stroke-dasharray="4 2" transform="scale(2)"'), [8, 4]);
      // A dot: a dash of nought, drawn by a round end.
      expect(dashOf('stroke-dasharray="0 3"'), [minDashLength, 3]);
      // Solid: none, all nought, or a length that will not read.
      expect(dashOf('stroke-dasharray="none"'), isNull);
      expect(dashOf('stroke-dasharray="0 0"'), isNull);
      expect(dashOf('stroke-dasharray="4 -2"'), isNull);
      expect(dashOf(''), isNull);
      expect(
          read('<g stroke-dasharray="5 1"><path d="M0 0 L50 0" '
                  'stroke="black"/></g>')
              .shapes
              .single
              .dash,
          [5, 1],
          reason: "inherited from a group");
      expect(dashOf('stroke-dasharray="${List.filled(40, "1").join(" ")}"'),
          hasLength(maxDashLengths),
          reason: "no more lengths than a drawing holds");
    });
  });

  group("the element", () {
    test("reads back everything it wrote", () {
      var shapes = read('<path d="M0 0 C10 0 20 10 20 20 Z" stroke="red" '
              'stroke-width="3" stroke-linecap="round"/>')
          .shapes;
      var e = VectorElement(const ElementBase(id: "v", width: 50, height: 50),
          assetId: "0123456789abcdef.svg",
          viewBox: const Rect.fromLTWH(0, 0, 100, 100),
          shapes: shapes,
          fit: VectorFit.stretch,
          handleColor: const Color(0xFFFF00FF),
          handleSize: 12);
      var back = elementFromJson(e.toJson()) as VectorElement;
      expect(back.assetId, e.assetId);
      expect(back.viewBox, e.viewBox);
      expect(back.fit, VectorFit.stretch);
      expect(back.handleColor, const Color(0xFFFF00FF));
      expect(back.handleSize, 12);
      var shape = back.shapes!.single;
      expect(shape.stroke, const Color(0xFFFF0000));
      expect(shape.strokeWidth, 3);
      expect(shape.cap, StrokeCap.round);
      expect(shape.paths.single.closed, isTrue);
      expect(shape.paths.single.nodes[0].outHandle, const Offset(10, 0));
      expect(back.mediaIds, {"0123456789abcdef.svg"},
          reason: "a drawing is the Vectors store's");
    });

    test("not yet edited, it has no shapes", () {
      var e = elementFromJson(const VectorElement(ElementBase(id: "v"),
              assetId: "0123456789abcdef.svg")
          .toJson()) as VectorElement;
      expect(e.edited, isFalse);
    });

    test("fitted into its box, kept in proportion or stretched", () {
      var e = VectorElement(const ElementBase(id: "v"),
          viewBox: const Rect.fromLTWH(0, 0, 100, 50));
      var p = e.placement(const Rect.fromLTWH(0, 0, 100, 100), e.viewBox);
      expect([p.sx, p.sy, p.dy], [1, 1, 25], reason: "centred, not squashed");
      var s = e.copyWith(fit: VectorFit.stretch);
      var q = s.placement(const Rect.fromLTWH(0, 0, 100, 100), e.viewBox);
      expect([q.sx, q.sy], [1, 2]);
    });
  });

  test("a document keeps a drawing's file alive", () {
    var doc = const CanvasDocument().addElement(const VectorElement(
        ElementBase(id: "v"),
        assetId: "0123456789abcdef.svg"));
    expect(doc.mediaIds, contains("0123456789abcdef.svg"));
  });

  group("a drawing someone sent", () {
    String svg(String body) =>
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10">$body</svg>';

    test("a number that will not read ends the path, not the app", () {
      var read = importSvg(svg('<path d="M0 0 L1 1 @" fill="#000"/>'));
      expect(read, isNotNull);
    });

    test("a <use> of itself, or uses multiplying, are bounded", () {
      expect(importSvg(svg('<g id="a"><use href="#a"/></g>')), isNotNull);
      var levels = StringBuffer('<rect id="l0" width="1" height="1" '
          'fill="#000"/>');
      for (var i = 1; i < 12; i++) {
        levels.write('<g id="l$i">');
        for (var j = 0; j < 10; j++) {
          levels.write('<use href="#l${i - 1}"/>');
        }
        levels.write("</g>");
      }
      var read = importSvg(svg(levels.toString()))!;
      expect(read.shapes.length, lessThanOrEqualTo(20000));
    });
  });

  group("a drawing someone sent, its numbers", () {
    SvgImport bounded(String body, {String box = 'viewBox="0 0 10 10"'}) {
      var read =
          importSvg('<svg xmlns="http://www.w3.org/2000/svg" $box>$body</svg>');
      expect(read, isNotNull, reason: "a number too big is still a number");
      expect(outOfBounds(read!), isEmpty);
      // And it saves: one infinite number and jsonEncode refuses the lot.
      jsonEncode([for (var s in read.shapes) s.toJson()]);
      return read;
    }

    test(
        "an infinite or huge number in a path is read within a drawing's "
        "limits", () {
      bounded('<path stroke="#000" d="M1e999 10 L1e300 -1e999 '
          'C 1e999 1e999 1 1 5 5 S -1e999 2 3 1e300 Q 1e999 0 4 4 '
          'A 1e300 1e999 1e999 1 1 1e999 7 l 1e300 1e300 h 1e300 v -1e999 Z"/>');
      bounded('<rect x="1e999" y="-1e999" width="1e999" height="1e300" '
          'rx="1e999"/><circle cx="1e300" r="1e999"/>'
          '<polygon points="1e999 0 0 -1e999 1e300 1e300"/>');
    });

    test("an infinite or huge transform is read within a drawing's limits", () {
      bounded('<g transform="scale(1e999) matrix(1e300 0 0 1e300 1e999 0)">'
          '<path stroke="#000" stroke-width="1e999" d="M0 0 L10 10"/></g>'
          '<g transform="rotate(1e999 1e300 1e300) skewX(90) translate(1e999)">'
          '<path stroke="#000" d="M0 0 L10 10"/></g>'
          '${'<g transform="scale(1e200)">' * 5}'
          '<path stroke="#000" stroke-width="3" d="M1 1 L2 2"/>'
          '${'</g>' * 5}');
    });

    test("an infinite or tiny dash is read within a drawing's limits", () {
      bounded('<path stroke="#000" stroke-dasharray="1e-12 1e999" '
          'd="M0 0 L10 10"/>');
    });

    test(
        "an infinite or huge viewBox or size is read within a drawing's "
        "limits", () {
      bounded('<path d="M0 0 L1 1 L0 1 Z"/>',
          box: 'viewBox="-1e999 0 1e999 1e300"');
      bounded('<path d="M0 0 L1 1 L0 1 Z"/>',
          box: 'width="1e999in" height="1e300"');
    });

    test("an infinite colour, opacity or gradient stop is read as a colour",
        () {
      var read = bounded('<defs><linearGradient id="g"><stop offset="1e999" '
          'stop-color="rgb(1e999, -1e999, 50%)" stop-opacity="1e999"/>'
          '</linearGradient></defs>'
          '<rect width="5" height="5" fill="url(#g)"/>'
          '<rect width="5" height="5" fill="hsl(1e999, 1e999%, 50%)"/>'
          '<rect width="5" height="5" fill="#000" opacity="1e999" '
          'fill-opacity="-1e999"/>');
      expect(read.shapes, hasLength(3));
      expect(read.shapes.first.fill, const Color(0xFFFF0080));
    });

    test("a path of millions of points is cut at a run's limit", () {
      var read = bounded('<path stroke="#000" d="M0 0${" 1 1" * 3000000}"/>');
      expect(read.shapes.single.paths.single.nodes, hasLength(maxMarkPoints));
      expect(read.dropped, isNotEmpty, reason: "the person is told");
    });

    test("a file of millions of points keeps no more than a drawing holds", () {
      // Read but not saved: 2,000,000 points written out would take longer
      // than the reading, and the tests above save.
      var run = "M0 0${" 1 1" * (maxMarkPoints - 1)}";
      var read = importSvg('<svg xmlns="http://www.w3.org/2000/svg">'
          '<path stroke="#000" d="${"M0 0 " * (maxShapeRuns + 10)}"/>'
          '${'<path stroke="#000" d="$run"/>' * 21}</svg>')!;
      expect(read.shapes.first.paths, hasLength(maxShapeRuns));
      expect(pointsIn(read), lessThanOrEqualTo(maxDrawingPoints));
      expect(read.dropped, isNotEmpty, reason: "the person is told");
    });
  });

  group("a large file", () {
    /// large is a drawing with every part a file keeps (bones, tints,
    /// rub-outs, weights) laid out [copies] times over, with its root's box
    /// taken off where [boxed] is false, so its proportions come from its
    /// shapes.
    String large({bool boxed = true}) {
      var e = fullDrawing(const CanvasDocument(frames: 96, frameRate: 24));
      var shapes = [for (var i = 0; i < 300; i++) ...e.shapes!];
      var src = vectorSvg(e.viewBox, shapes, bones: e.bones);
      if (boxed) return src;
      return src.replaceFirst(
          RegExp(r' viewBox="[^"]*" width="[^"]*" height="[^"]*"'), "");
    }

    // A plain test, not a widget test: under a widget test's clock another
    // isolate's answer never arrives without runAsync.
    test("is read on another isolate, the same as in place", () async {
      for (var boxed in [true, false]) {
        var src = large(boxed: boxed);
        expect(src.length, greaterThan(svgInPlaceLength));
        var here = importSvg(src)!;
        var there = (await importSvgAsync(src))!;
        expect(there.viewBox, here.viewBox);
        expect(there.dropped, here.dropped);
        expect(there.bones, isNotEmpty);
        expect(jsonEncode([for (var b in there.bones) b.toJson()]),
            jsonEncode([for (var b in here.bones) b.toJson()]));
        expect(jsonEncode([for (var s in there.shapes) s.toJson()]),
            jsonEncode([for (var s in here.shapes) s.toJson()]));
      }
    });

    testWidgets("a small file is read in place, as a widget test can wait for",
        (tester) async {
      var small = '<svg xmlns="http://www.w3.org/2000/svg" '
          'viewBox="0 0 4 2"><rect width="4" height="2"/></svg>';
      var back = (await importSvgAsync(small))!;
      expect(back.viewBox, const Rect.fromLTWH(0, 0, 4, 2));
      expect(back.shapes, hasLength(1));
    }, timeout: const Timeout(Duration(seconds: 10)));
  });

  group("a drawing's box, read from the start of its file", () {
    String file(String attrs, {String before = ""}) =>
        '$before<svg xmlns="http://www.w3.org/2000/svg" $attrs>'
        '<rect width="3" height="1"/></svg>';

    test("its viewBox, or its width and height, as the whole file reads", () {
      for (var (attrs, box) in const [
        ('viewBox="5 5 40 20"', Rect.fromLTWH(5, 5, 40, 20)),
        (
          'viewBox="0,0,40,20" width="1" height="9"',
          Rect.fromLTWH(0, 0, 40, 20)
        ),
        ('width="2in" height="1in"', Rect.fromLTWH(0, 0, 192, 96)),
        ('viewBox="0 0 10" width="8" height="4"', Rect.fromLTWH(0, 0, 8, 4)),
      ]) {
        expect(svgViewBox(file(attrs)), box, reason: attrs);
        expect(importSvg(file(attrs))!.viewBox, box, reason: attrs);
      }
    });

    test("past a prolog, a doctype and a comment holding a tag", () {
      expect(
          svgViewBox(file('viewBox="0 0 4 2"',
              before: '<?xml version="1.0"?>\n<!DOCTYPE svg>\n'
                  '<!-- <svg viewBox="0 0 1 9"> -->\n')),
          const Rect.fromLTWH(0, 0, 4, 2));
    });

    test("none where it gives none: missing, malformed or zero", () {
      for (var attrs in const [
        '',
        'viewBox="a b c d"',
        'viewBox="0 0 10"',
        'viewBox="0 0 0 20"',
        'viewBox="0 0 10 -5" width="0" height="3"',
        'width="100%"  height=""',
      ]) {
        expect(svgViewBox(file(attrs)), isNull, reason: attrs);
      }
      expect(svgViewBox("not a drawing"), isNull);
      expect(svgViewBox('<svg viewBox="0 0 4 2"'), isNull,
          reason: "a tag never closed");
    });

    test("an infinite one is read within a drawing's limits", () {
      var box = svgViewBox(file('viewBox="0 0 1e999 10"'))!;
      expect(box, const Rect.fromLTWH(0, 0, maxDrawingCoordinate, 10));
      expect(importSvg(file('viewBox="0 0 1e999 10"'))!.viewBox, box);
    });

    test("only the start of the file is looked at", () {
      expect(
          svgViewBox(file('viewBox="0 0 4 2"',
              before: '<!-- ${"x" * svgHeadLength} -->')),
          isNull);
    });
  });
}
