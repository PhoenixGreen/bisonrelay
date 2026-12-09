
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_connect.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_editing.dart';
import 'package:flutter/material.dart' hide Path;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/canvas_app.dart';
import 'support/canvas_sidebar_host.dart';

// canvas_vector_connect_test.dart is a connector in a drawing
// (vector_connect.dart): a line from one shape to another that keeps hold
// of both -- laid straight, elbowed or curved between them, following one
// moved, its label centred on it, kept by name through a rename and a
// save, and made from two shapes picked. Item 9 of the owner's video report,
// 2026-12-09: "connectors in vector drawings".

/// _box is a closed square [size] across at [at], named [name].
VectorShape _box(String name, Offset at, {double size = 40}) =>
    VectorShape(name: name, fill: const Color(0xFF2266CC), paths: [
      VectorPath([
        VectorNode(at.dx, at.dy),
        VectorNode(at.dx + size, at.dy),
        VectorNode(at.dx + size, at.dy + size),
        VectorNode(at.dx, at.dy + size),
      ], closed: true)
    ]);

/// _drawing has box A at (0, 0) and B at (200, 80), and an arrow joining
/// them [route].
VectorElement _drawing({ConnectRoute route = ConnectRoute.straight}) =>
    const VectorElement(ElementBase(id: "v", width: 300, height: 200),
            viewBox: Rect.fromLTWH(0, 0, 300, 200))
        .copyWith(shapes: [
      _box("A", Offset.zero),
      _box("B", const Offset(200, 80)),
      VectorShape(
          paths: const [],
          stroke: const Color(0xFF000000),
          strokeWidth: 4,
          headEnd: VectorHead.arrow,
          connect: VectorConnect(from: "A", to: "B", route: route)),
    ]);

List<VectorNode> _run(VectorElement e) => e.shapes![2].paths.single.nodes;

void main() {
  group("laid between its shapes", () {
    test("straight: edge to edge, a gap short of each", () {
      var run = _run(_drawing());
      expect(run, hasLength(2));
      // Leaves A's right side (x 40) and meets B's left (x 200).
      expect(run.first.x, greaterThan(40));
      expect(run.first.x, lessThan(52));
      expect(run.last.x, lessThan(200));
      expect(run.last.x, greaterThan(188));
    });

    test("elbow: across, up, across, at right angles", () {
      var run = _run(_drawing(route: ConnectRoute.elbow));
      expect(run, hasLength(4));
      expect(run[0].y, 20, reason: "out of A's middle");
      expect(run[1].x, run[2].x, reason: "the upright");
      expect(run[0].y, run[1].y);
      expect(run[2].y, run[3].y);
      expect(run[3].y, 100, reason: "into B's middle");
    });

    test("curve: out square, in square, bending between", () {
      var run = _run(_drawing(route: ConnectRoute.curve));
      expect(run, hasLength(2));
      expect(run.first.outY, 0);
      expect(run.first.outX, greaterThan(0));
      expect(run.last.inX, lessThan(0));
    });

    test("up and down where that is the longer way", () {
      var e = _drawing(route: ConnectRoute.elbow);
      e = e.copyWith(shapes: [
        e.shapes![0],
        _box("B", const Offset(10, 150)),
        e.shapes![2],
      ]);
      var run = _run(e);
      expect(run.first.x, 20, reason: "out of A's bottom middle");
      expect(run.first.y, greaterThan(40));
    });
  });

  test("a shape moved brings the connector with it", () {
    var e = _drawing();
    var before = _run(e).last.point;
    e = e.withShape(1, _box("B", const Offset(200, 150)));
    expect(_run(e).last.point.dy, greaterThan(before.dy + 30));
  });

  test("its label stays centred on it", () {
    var e = _drawing();
    e = e.withShape(
        2, e.shapes![2].copyWith(label: const VectorLabel(text: "sends")));
    var label = e.shapes![2].label!;
    var mid = connectorMiddle(_run(e));
    expect((label.box.center - mid).distance, lessThan(0.5));
    e = e.withShape(1, _box("B", const Offset(200, 150)));
    expect((e.shapes![2].label!.box.center - connectorMiddle(_run(e))).distance,
        lessThan(0.5));
  });

  test("a shape renamed keeps its connectors; one gone leaves it be", () {
    var e = _drawing();
    e = e.withShape(1, e.shapes![1].copyWith(name: "Server"));
    expect(e.shapes![2].connect!.to, "Server");
    var where = _run(e);
    e = e.copyWith(shapes: [e.shapes![0], e.shapes![2]]);
    expect(e.shapes![1].paths.single.nodes.last.point, where.last.point,
        reason: "where it last was");
  });

  test("kept through a save", () {
    var c = const VectorConnect(
        from: "A", to: "B", route: ConnectRoute.elbow, gap: 3);
    expect(VectorConnect.fromJson(c.toJson()), c);
    var shape = _drawing().shapes![2];
    expect(VectorShape.fromJson(shape.toJson())!.connect, shape.connect);
  });

  group("made from two shapes picked", () {
    CanvasController editing() {
      SharedPreferences.setMockInitialValues({});
      var e = const VectorElement(ElementBase(id: "v", width: 300, height: 200),
              viewBox: Rect.fromLTWH(0, 0, 300, 200))
          .copyWith(shapes: [
        _box("", Offset.zero),
        _box("", const Offset(200, 80)),
      ]);
      var c = CanvasController(const CanvasDocument().addElement(e));
      c.selectOnly("v");
      c.editVector("v");
      c.vectorTool = VectorTool.selectShapes;
      c.pickVectorItems({(shape: 0, part: 0), (shape: 1, part: 0)});
      return c;
    }

    test("named, joined by an arrow, and it picked", () {
      var c = editing();
      addTearDown(c.dispose);
      expect(c.vectorConnectable, isTrue);
      c.connectVectorShapes();
      var e = c.document.elementById("v") as VectorElement;
      expect(e.shapes, hasLength(3));
      expect(e.shapes![0].name, isNotEmpty);
      expect(e.shapes![2].connect!.from, e.shapes![0].name);
      expect(e.shapes![2].connect!.to, e.shapes![1].name);
      expect(e.shapes![2].headEnd, VectorHead.arrow);
      expect(e.shapes![2].paths.single.nodes, hasLength(2));
      expect(c.vectorConnector?.$1, 2);
      c.editVectorConnector(route: ConnectRoute.elbow, label: "Yes");
      e = c.document.elementById("v") as VectorElement;
      expect(e.shapes![2].paths.single.nodes, hasLength(4));
      expect(e.shapes![2].label?.text, "Yes");
    });

    testWidgets("from the panel: Connect, then its Route and Label",
        (tester) async {
      var c = editing();
      addTearDown(c.dispose);
      setTestScreen(tester, const Size(1400, 1600));
      await tester.pumpWidget(canvasApp(designSidebar(c)));
      await tester.pumpAndSettle();
      var connect = find.byKey(const ValueKey("vectorConnect"));
      expect(connect, findsOneWidget);
      await tester.ensureVisible(connect);
      await tester.tap(connect);
      await tester.pumpAndSettle();
      var e = c.document.elementById("v") as VectorElement;
      expect(e.shapes, hasLength(3), reason: "joined");
      expect(find.byKey(const ValueKey("vectorConnectRoute")), findsOneWidget);
      var label = find.descendant(
          of: find.byKey(const ValueKey("vectorConnectLabel")),
          matching: find.byType(TextField));
      await tester.ensureVisible(label);
      await tester.enterText(label, "sends");
      await tester.pumpAndSettle();
      e = c.document.elementById("v") as VectorElement;
      expect(e.shapes![2].label?.text, "sends");
    });
  });
}
