import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/cubic_segment.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_data.dart';
import 'package:bruig/plugin_system/canvas/model/elements/stroke.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/outline_points.dart';
import 'package:bruig/plugin_system/canvas/model/svg_import.dart';
import 'package:bruig/plugin_system/canvas/model/vector_brush.dart';
import 'package:bruig/plugin_system/canvas/model/vector_cut.dart';
import 'package:bruig/plugin_system/canvas/model/vector_geometry.dart';
import 'package:bruig/plugin_system/canvas/model/vector_shapes.dart';
import 'package:bruig/plugin_system/canvas/render/chart_pictogram.dart';
import 'package:bruig/plugin_system/canvas/render/paint_util.dart';
import 'package:bruig/plugin_system/canvas/render/vector_paths.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_editing.dart';

// The drawing's geometry, one of each: the thinning the knife, the outline
// tracer and the pencil share, the stretch of a run the knife and the
// editing tools share, kappa, arrowheads and stars. The pinned numbers are
// what each use gave before they shared, so a use that drifts shows here.

/// wiggle is a hand-drawn line: a slow wave with a tremor.
final wiggle = [
  for (var i = 0; i < 90; i++)
    Offset(10 + i * 0.9 + math.cos(i * 0.7) * 0.6,
        50 + math.sin(i * 0.11) * 30 + ((i * 13) % 7 - 3) * 0.3)
];

String _nodes(VectorShape s) => [
      for (var p in s.paths)
        '${p.closed} ${p.part}: '
            '${[
          for (var n in p.nodes)
            '${n.x},${n.y},${n.inX},${n.inY},'
                '${n.outX},${n.outY},${n.smooth}'
        ].join(' ')}'
    ].join(' | ');

void main() {
  group("simplified", () {
    test("keeps the points a knife's line needs, as it always has", () {
      var kept = [for (var i in simplified(wiggle, 2)) wiggle[i]];
      expect(kept, const [
        Offset(10.6, 49.1),
        Offset(17.66533952710615, 74.02216636696909),
        Offset(24.52180291829125, 80.06462951412854),
        Offset(47.541654757134026, 19.22794480813264),
        Offset(52.35196851913115, 22.786684314510726),
        Offset(69.0383674917953, 75.16156617169506),
        Offset(74.40659811207749, 80.87098891509488),
        Offset(82.51193206463356, 67.84751578675285),
        Offset(90.61712128005341, 38.985299066078376),
      ]);
    });

    test("measures from the first point where a stretch ends where it began",
        () {
      var pts = const [
        Offset(1, 1),
        Offset(1, 1),
        Offset(5, 1),
        Offset(1, 1),
        Offset(1, 1)
      ];
      expect(simplified(pts, 0.5), [0, 2, 4]);
    });

    test("keeps two points or one as they are", () {
      expect(simplified(const [Offset(1, 1), Offset(3, 4)], 0.5), [0, 1]);
      expect(simplified(const [Offset(1, 1)], 0.5), [0]);
    });

    test("keeps where a stroke swells on a straight stretch", () {
      var pts = [for (var i = 0; i < 7; i++) Offset(i.toDouble(), 0)];
      expect(simplified(pts, 0.5), [0, 6]);
      expect(simplified(pts, 0.5, widths: const [1, 1, 1, 3, 1, 1, 1]),
          [0, 2, 3, 4, 6]);
    });

    test("thins a closed outline as two runs meeting at its furthest point",
        () {
      // A square traced finely: only its corners are needed, the start and
      // the corner opposite it among them.
      var pts = <Offset>[
        for (var i = 0; i < 10; i++) Offset(i.toDouble(), 0),
        for (var i = 0; i < 10; i++) Offset(10, i.toDouble()),
        for (var i = 0; i < 10; i++) Offset(10 - i.toDouble(), 10),
        for (var i = 0; i < 10; i++) Offset(0, 10 - i.toDouble()),
      ];
      expect(simplified(pts, 0.1, closed: true), [0, 10, 20, 30]);
    });

    test("an outline traced is thinned as it always was", () {
      var open = Path()
        ..moveTo(0, 0)
        ..cubicTo(30, 80, 60, -40, 100, 30)
        ..lineTo(120, 31);
      var run = vectorPathsOf(open, tolerance: 1).single;
      expect([
        for (var n in run.nodes) Offset(n.x, n.y)
      ], const [
        Offset(0.0, 0.0),
        Offset(10.039883613586426, 19.829265594482422),
        Offset(15.406171798706055, 25.419734954833984),
        Offset(21.325551986694336, 28.337583541870117),
        Offset(32.37514877319336, 27.04229164123535),
        Offset(59.546077728271484, 10.404938697814941),
        Offset(72.76632690429688, 7.039828777313232),
        Offset(79.78227233886719, 8.581506729125977),
        Offset(86.84611511230469, 13.01735782623291),
        Offset(100.0945816040039, 30.004728317260742),
        Offset(120.0, 31.0),
      ]);
    });

    test("a pencil line keeps the points it swells and thins at", () {
      var e = VectorElement(
          const ElementBase(id: "v", x: 100, y: 100, width: 100, height: 100),
          assetId: "0123456789abcdef.svg",
          viewBox: const Rect.fromLTWH(0, 0, 100, 100),
          shapes: const []);
      var samples = [
        for (var (i, p) in wiggle.indexed)
          PenSample(const Offset(100, 100) + p,
              pressure: 0.2 + 0.8 * ((i * 7) % 10) / 10,
              tilt: (i % 5) * 0.2,
              time: Duration(milliseconds: i * 8))
      ];
      var line = pencilShape(
          e, samples, builtInBrushes[2], const Color(0xFF112233), 9)!;
      expect([
        for (var n in line.paths.single.nodes) n.width
      ], const [
        0.015, 0.136, 0.182, 0.551, 0.358, 0.86, 0.678, 0.299, 0.76, 0.353, //
        0.838, 0.612, 0.412, 0.918, 0.685, 0.299, 0.76, 0.353, 0.838, 0.412,
        0.918, 0.299, 0.76, 0.353, 0.838, 0.412, 0.918, 0.299, 0.76, 0.542,
        0.353, 0.838, 0.612, 0.412, 0.918, 0.299, 0.76, 0.353, 0.838, 0.412,
        0.918, 0.299, 0.76, 0.353, 0.838, 0.412, 0.917, 0.682, 0.295, 0.742,
        0.525, 0.339, 0.799, 0.381, 0.828, 0.605, 0.241, 0.571, 0.216, 0.443,
        0.159, 0.265, 0.024,
      ]);
    });
  });

  group("VectorSegment", () {
    var curve = VectorSegment(const Offset(0, 0), const Offset(0, 40),
        const Offset(60, 40), const Offset(60, 0));

    test("a straight stretch is as far along as its parameter says", () {
      var line = VectorSegment.straight(Offset.zero, const Offset(10, 0));
      expect(line.at(0.25), const Offset(2.5, 0));
      expect(line.points(4), const [
        Offset(0, 0),
        Offset(2.5, 0),
        Offset(5, 0),
        Offset(7.5, 0),
        Offset(10, 0)
      ]);
      // As a cubic with its handles on its ends, it would dawdle at each.
      expect(
          const CubicSegment(
                  Offset.zero, Offset.zero, Offset(10, 0), Offset(10, 0))
              .at(0.25)
              .dx,
          lessThan(2.5));
      expect(line.turns(), isEmpty);
    });

    test("is the stretch between two points of a run", () {
      var plain = VectorSegment.between(
          const VectorNode(0, 0), const VectorNode(10, 0));
      expect(plain.straight, isTrue);
      var pulled = VectorSegment.between(
          const VectorNode(0, 0, outY: 5), const VectorNode(10, 0));
      expect(pulled.straight, isFalse);
      expect(pulled.c1, const Offset(0, 5));
      expect(pulled.c2, const Offset(10, 0));
    });

    test("split at t is two stretches that are exactly it", () {
      var (a, b) = curve.split(0.3);
      expect(a.p3, b.p0);
      for (var t in [0.0, 0.4, 1.0]) {
        expect((a.at(t) - curve.at(0.3 * t)).distance, lessThan(1e-9));
        expect((b.at(t) - curve.at(0.3 + 0.7 * t)).distance, lessThan(1e-9));
      }
      var mid = curve.between(0.25, 0.75);
      expect((mid.at(0.5) - curve.at(0.5)).distance, lessThan(1e-9));
      expect((curve.reversed.at(0.2) - curve.at(0.8)).distance, lessThan(1e-9));
    });

    test("heads towards the next handle where its own lies on its end", () {
      var folded = VectorSegment(
          Offset.zero, Offset.zero, const Offset(10, 10), const Offset(20, 0));
      expect(folded.tangent(0), const Offset(10, 10));
      expect(curve.tangent(0), const Offset(0, 120));
    });

    test("turns where its heading's x or y is nought", () {
      expect(curve.turns(), [0.5]);
      expect(curve.at(0.5), const Offset(30, 30));
    });

    test("a shape reaches through its curves, not to its handles", () {
      var heart =
          shapeOf(VectorShapeKind.heart, const Rect.fromLTWH(12, 17, 70, 53));
      expect(shapeExtent(heart), const Rect.fromLTRB(12, 17, 82, 70));
      var line = VectorShape(paths: [
        VectorPath(const [
          VectorNode(10, 60, outX: 0, outY: -50),
          VectorNode(90, 60, inX: 0, inY: -50, outX: 10, outY: 20),
          VectorNode(60, 90, inX: 20, inY: 0),
        ])
      ], stroke: const Color(0xFF0000FF), strokeWidth: 3);
      expect(shapeExtent(line),
          const Rect.fromLTRB(8.5, 21.0, 94.15986323710904, 91.5));
    });

    test("the knife cuts a circle as it always has", () {
      var circle = shapeOf(
          VectorShapeKind.circle, const Rect.fromLTWH(12, 17, 70, 53),
          fill: const Color(0xFF00FF00));
      var cut = cutShape(circle, const [Offset(0, 50), Offset(100, 52)], 0.7)!;
      expect(
          _nodes(cut),
          'true 1: 13.143093729040393,50.612931867582205,0.0,0.0,'
          '3.948397280390493,11.359542950940494,false '
          '47.0,70.0,-16.242888828396573,0.0,15.595535096627806,0.0,true '
          '80.32500404055443,51.956570073812486,-4.523314692197403,'
          '10.670358233739407,0.0,0.0,false | '
          'true 2: 80.33900124139416,51.256710031826486,0.0,0.0,'
          '1.0831309837542733,-2.555072197531821,false '
          '82.0,43.5,0.0,2.827497867967516,0.0,-14.6355458697,true '
          '47.0,17.0,19.329966243,0.0,-19.329966242999998,0.0,true '
          '12.0,43.5,0.0,-14.6355458697,0.0,2.33735861391402,true '
          '13.157090929880114,49.913071825596205,-0.7504211964355552,'
          '-2.1589625376711865,0.0,0.0,false');
    });
  });

  group("kappa", () {
    test("an imported circle has the circle tool's handles", () {
      var imported = importSvg('<svg xmlns="http://www.w3.org/2000/svg" '
              'viewBox="0 0 100 100"><circle cx="40" cy="30" r="17"/></svg>')!
          .shapes
          .single
          .paths
          .single
          .nodes;
      var drawn =
          shapeOf(VectorShapeKind.circle, const Rect.fromLTWH(23, 13, 34, 34))
              .paths
              .single
              .nodes;
      // The import takes a handle to a point and back, which rounds;
      // 0.5523 would be four ten-thousandths off.
      expect(imported.first.outY, closeTo(17 * kappa, 1e-9));
      expect(drawn.first.outX, 17 * kappa);
    });
  });

  group("arrowBarbs", () {
    test("a drawing's arrow keeps its head: a fifth of its length, 30 degrees",
        () {
      var arrow = shapeOf(VectorShapeKind.arrow, Rect.zero,
          from: Offset.zero, to: const Offset(100, 0));
      expect([
        for (var n in arrow.paths[1].nodes) Offset(n.x, n.y)
      ], const [
        Offset(82.67949192431122, -9.999999999999998),
        Offset(100, 0),
        Offset(82.67949192431122, 9.999999999999996),
      ]);
    });

    test("a line's arrow ends keep their barbs", () {
      expect(
          EndMark.of(LineEnd.arrow, const Offset(30, 40), 0.7, 3, 1)!.corners,
          const [
            Offset(30, 40),
            Offset(19.908917897736906, 37.0982656900768),
            Offset(25.42533431409452, 30.5489453571467),
          ]);
      expect(
          EndMark.of(LineEnd.openArrow, const Offset(30, 40), 0.7, 3, 1)!
              .corners,
          const [
            Offset(30, 40),
            Offset(17.890701477284285, 36.517918828092164),
            Offset(24.410533295324957, 35.29205714166695),
            Offset(24.510401176913426, 28.658734428576036),
          ]);
    });

    test("barbs end their length from the tip, either side of the way back",
        () {
      var (a, b) = arrowBarbs(const Offset(10, 0), math.pi, 4, math.pi / 2);
      expect((a - const Offset(10, 4)).distance, lessThan(1e-12));
      expect((b - const Offset(10, -4)).distance, lessThan(1e-12));
    });
  });

  group("stars", () {
    test("a drawing's star is the shape element's star stretched to its box",
        () {
      var star = shapeOf(
          VectorShapeKind.star, const Rect.fromLTWH(12, 17, 70, 53),
          sides: 6, inner: 0.43);
      var nodes = star.paths.single.nodes;
      expect(nodes, hasLength(12));
      expect(nodes.first.x, closeTo(47, 1e-12));
      expect(nodes.first.y, 17);
      var ys = [for (var n in nodes) n.y];
      expect(ys.reduce(math.max), closeTo(70, 1e-12));
    });

    test("a chart's star icon is drawn where it always was", () {
      var p =
          pictoPathForTest(PictoShape.star, const Rect.fromLTWH(3, 5, 40, 44));
      var b = p.getBounds();
      expect([
        b.left,
        b.top,
        b.right,
        b.bottom
      ], const [
        3.978869676589966,
        6.320000171661377,
        42.0211296081543,
        46.11837387084961
      ]);
      expect(regularPoints(Offset.zero, 1, 1, 10, inner: 0.42), hasLength(10));
    });
  });
}
