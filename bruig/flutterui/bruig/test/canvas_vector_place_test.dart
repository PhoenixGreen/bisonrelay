import 'dart:io';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_place.dart';
import 'package:bruig/plugin_system/canvas/model/sprite_frames.dart'
    show shapesBounds;
import 'package:bruig/plugin_system/canvas/storage/canvas_library.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_media.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_storage.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_editing.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:flutter/material.dart' hide Path;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/canvas_app.dart';
import 'support/canvas_sidebar_host.dart';

// canvas_vector_place_test.dart is one drawing placed inside another
// (vector_place.dart): a library icon laid among a diagram's own shapes,
// sized and centred, as one Layers row, so the diagram is one element.
// Item 10 of the owner's video report, 2026-12-09: "icons inside drawings".

/// _icon is two shapes in a 10-unit file: a square and a line beside it.
const _icon = [
  VectorShape(fill: Color(0xFFFF0000), paths: [
    VectorPath([
      VectorNode(0, 0),
      VectorNode(10, 0),
      VectorNode(10, 10),
      VectorNode(0, 10),
    ], closed: true)
  ]),
  VectorShape(stroke: Color(0xFF000000), strokeWidth: 1, dash: [
    2,
    1
  ], paths: [
    VectorPath([VectorNode(0, 5), VectorNode(10, 5)])
  ]),
];

void main() {
  const viewBox = Rect.fromLTWH(0, 0, 400, 200);

  test("a quarter of the shorter side, in the middle, as one row", () {
    var placed = placedShapes(_icon, viewBox, layer: "m1", name: "Lock");
    var box = shapesBounds(placed)!;
    expect(box.center.dx, closeTo(200, 0.5));
    expect(box.center.dy, closeTo(100, 0.5));
    expect(box.width, closeTo(50, 1), reason: "a quarter of 200");
    expect(placed.every((s) => s.layer == "m1"), isTrue);
    expect(placed.first.name, "Lock");
    expect(placed.first.fill, const Color(0xFFFF0000),
        reason: "its own colours kept");
    // Its line and dashes sized with it: its ink 11 across (the line's
    // width counted) made 50.
    const k = 50 / 11;
    expect(placed[1].strokeWidth, closeTo(k, 0.01));
    expect(placed[1].dash![0], closeTo(2 * k, 0.01));
    expect(placed[1].dash![1], closeTo(k, 0.01));
  });

  test("where asked, and as big", () {
    var placed = placedShapes(_icon, viewBox,
        layer: "m1", at: const Offset(50, 60), share: 0.5);
    var box = shapesBounds(placed)!;
    expect(box.center.dx, closeTo(50, 0.5));
    expect(box.center.dy, closeTo(60, 0.5));
    expect(box.width, closeTo(100, 1));
  });

  test("a layer name no shape uses", () {
    expect(freshLayer(const []), "m1");
    expect(
        freshLayer(const [
          VectorShape(paths: [], layer: "m1"),
          VectorShape(paths: [], layer: "m2")
        ]),
        "m3");
  });

  group("from the library", () {
    late Directory root;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      root = await Directory.systemTemp.createTemp("canvas_place");
      CanvasStorage.rootOverride = root.path;
      CanvasLibrary.resetForTest();
    });
    tearDown(() async {
      CanvasStorage.rootOverride = null;
      if (await root.exists()) await root.delete(recursive: true);
    });

    test("laid inside the drawing edited, and picked to move", () async {
      var id = (await CanvasMedia.saveVector(
          '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10">'
                  '<rect width="10" height="10" fill="#00ff00"/></svg>'
              .codeUnits))!;
      var e = VectorElement(const ElementBase(id: "v", width: 400, height: 200),
          viewBox: viewBox,
          shapes: [
            const VectorShape(fill: Color(0xFF0000FF), paths: [
              VectorPath(
                  [VectorNode(0, 0), VectorNode(20, 0), VectorNode(0, 20)],
                  closed: true)
            ])
          ]);
      var c = CanvasController(const CanvasDocument().addElement(e));
      addTearDown(c.dispose);
      c.selectOnly("v");
      c.editVector("v");
      expect(await c.placeDrawingIn("v", id, name: "Key"), isNull);
      var now = c.document.elementById("v") as VectorElement;
      expect(now.shapes, hasLength(2));
      expect(now.shapes![1].name, "Key");
      expect(now.shapes![1].layer, isNotEmpty);
      expect(shapesBounds([now.shapes![1]])!.center.dx, closeTo(200, 0.5));
      expect(c.vectorTool, VectorTool.selectShapes);
      expect(c.vectorSelectedShapes, {1});
      expect(await c.placeDrawingIn("v", "nothing.svg"), isNotNull,
          reason: "one that cannot be read is said so");
    });
  });

  testWidgets("offered on a drawing taken apart, not on one still its file",
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    CanvasSection.openAll = true;
    addTearDown(() => CanvasSection.openAll = false);
    Future<Finder> panelOf(VectorElement e) async {
      var c = CanvasController(const CanvasDocument().addElement(e));
      addTearDown(c.dispose);
      c.selectOnly("v");
      setTestScreen(tester, const Size(1400, 1600));
      await tester.pumpWidget(canvasApp(designSidebar(c)));
      await tester.pumpAndSettle();
      return find.byKey(const ValueKey("vectorPlaceInside"));
    }

    expect(
        await panelOf(const VectorElement(ElementBase(id: "v"),
            viewBox: viewBox, shapes: [])),
        findsOneWidget);
    expect(
        await panelOf(const VectorElement(ElementBase(id: "v"),
            assetId: "0123456789abcdef.svg", viewBox: viewBox)),
        findsNothing);
  });
}
