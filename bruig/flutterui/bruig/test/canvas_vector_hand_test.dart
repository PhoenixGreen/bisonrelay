import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/vector_points.dart';
import 'package:bruig/plugin_system/canvas/model/vector_shapes.dart';
import 'package:bruig/plugin_system/canvas/storage/font_files.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_editing.dart';

// canvas_vector_hand_test.dart is what the drawing tools hold while one
// drawing is edited (what is picked, a chain of bones under way, a corner
// being made, typing): all of it let go of when the editing ends, while the
// tools' settings stay for the next drawing.

/// _square is a 100-unit square at [x] in its drawing.
VectorShape _square(double x) =>
    shapeOf(VectorShapeKind.box, Rect.fromLTWH(x, 0, 100, 100),
        fill: const Color(0xFF3366CC));

/// _canvas has two drawings, "v" (two squares) and "w" (one).
CanvasController _canvas() => CanvasController(const CanvasDocument()
    .addElement(VectorElement(
        const ElementBase(id: "v", x: 100, y: 100, width: 300, height: 100),
        viewBox: const Rect.fromLTWH(0, 0, 300, 100),
        shapes: [_square(0), _square(200)]))
    .addElement(VectorElement(
        const ElementBase(id: "w", x: 100, y: 400, width: 100, height: 100),
        viewBox: const Rect.fromLTWH(0, 0, 100, 100),
        shapes: [_square(0)])));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test("a drawing's editing ending lets go of everything in hand", () async {
    var c = _canvas();
    addTearDown(c.dispose);
    c.selectOnly("v");
    c.editVector("v");
    expect(c.vectorHandAtStart, isTrue);

    // Settings, which stay.
    c.vectorCornerSize = 12;
    c.vectorKnifeGap = 4;
    c.vectorShapeKind = VectorShapeKind.star;

    // Everything that can be in hand, each set as a person sets it.
    c.vectorTool = VectorTool.selectShapes;
    c.pickVectorItem((shape: 0, part: 0));
    c.toggleCombining(0);
    c.vectorShapeMade = 0;
    c.vectorPickSeveral = true;
    c.putBoneJoint(const Offset(10, 10));
    c.putBoneJoint(const Offset(60, 10));
    expect(c.roundCorner(const VectorPick(0, 0, 1)), isTrue);
    c.penFrom(const VectorPick(0, 0, 0));
    // A type setting dragged on the second square, its undo step held open.
    const type = VectorText(text: "Hi", origin: Offset(210, 80));
    await FontFiles.instance.load(type.family, type.weight, type.italic);
    c.retypeVectorText(1, type, live: true);
    expect(c.interacting, isTrue, reason: "the type's drag holds a step");
    expect(c.vectorHandAtStart, isFalse);
    expect(c.vectorItems, isNotEmpty);
    expect(c.vectorCombining, isNotEmpty);
    expect(c.vectorPickSeveral, isTrue);
    expect(c.vectorBonePending, isNotNull);
    expect(c.vectorBonePicked, isNotNull);
    expect(c.vectorPenFrom, isNotNull);
    expect(c.vectorPicks, isNotEmpty);

    c.editVector("w");
    expect(c.vectorHandAtStart, isTrue,
        reason: "every field in hand as a fresh one has it");
    expect(c.vectorShape, -1);
    expect(c.vectorPicks, isEmpty);
    expect(c.vectorItems, isEmpty);
    expect(c.vectorPenFrom, isNull);
    expect(c.vectorCombining, isEmpty);
    expect(c.vectorShapeMade, -1);
    expect(c.vectorPickSeveral, isFalse);
    expect(c.vectorBonePending, isNull);
    expect(c.vectorBonePicked, isNull);
    expect(c.vectorCornerActive, isFalse);
    expect(c.vectorTyping, -1);
    expect(c.interacting, isFalse, reason: "the type's step closed");
    // The tool goes back to Select; its settings stay.
    expect(c.vectorTool, VectorTool.select);
    expect(c.vectorAlignsShapes, isFalse);
    expect(c.vectorCornerSize, 12);
    expect(c.vectorKnifeGap, 4);
    expect(c.vectorShapeKind, VectorShapeKind.star);
  });

  test("typing ends with the drawing's editing, its undo step closed", () {
    var c = _canvas();
    addTearDown(c.dispose);
    c.selectOnly("v");
    c.editVector("v");
    c.startVectorTyping(1);
    expect(c.vectorTyping, 1);
    expect(c.interacting, isTrue);
    c.editVector(null);
    expect(c.vectorTyping, -1);
    expect(c.interacting, isFalse);
    expect(c.vectorHandAtStart, isTrue);
  });

  test(
      "shift-clicking the drawing being edited out of the selection stops "
      "editing it as picking something else does, its box grown to what "
      "was drawn past it", () {
    VectorElement leftBy(void Function(CanvasController c) leave) {
      var c = _canvas();
      addTearDown(c.dispose);
      c.selectOnly("v");
      c.editVector("v");
      // The second square dragged out past the drawing's right edge.
      var v = c.editingVector!;
      c.replaceElement(v.withShape(1, _square(260)));
      leave(c);
      expect(c.vectorEditing, isNull);
      expect(c.vectorHandAtStart, isTrue);
      return c.document.elementById("v") as VectorElement;
    }

    var picked = leftBy((c) => c.selectOnly("w"));
    var shifted = leftBy((c) => c.toggleSelected("v"));
    expect(picked.width, greaterThan(300), reason: "the box takes it in");
    expect(shifted.bounds, picked.bounds);
    expect(shifted.viewBox, picked.viewBox);
  });

  test("a corner being made is finished when its drawing's editing ends", () {
    var c = _canvas();
    addTearDown(c.dispose);
    c.selectOnly("v");
    c.editVector("v");
    expect(c.roundCorner(const VectorPick(0, 0, 1)), isTrue);
    var made = c.vectorPicks;
    expect(c.vectorCornerActive, isTrue);
    c.editVector(null);
    c.selectOnly("v");
    c.editVector("v");
    // The same two points picked again: a corner of a past editing, not
    // one being made, so the corner settings no longer reshape it.
    c.pickVectorPoints(made);
    expect(c.vectorCornerActive, isFalse);
  });

  test("everything in hand is compared when asked whether it is at start", () {
    // A field added to _VectorHand and left out of sameAs would escape the
    // first test's check: every field must be named there.
    var lines = File("lib/plugin_system/canvas/ui/controller/vectors.dart")
        .readAsLinesSync();
    var start = lines.indexOf("class _VectorHand {");
    expect(start, greaterThan(0));
    var end = lines.indexOf("}", start);
    var body = lines.sublist(start + 1, end);
    var fields = <String>[];
    for (var (i, l) in body.indexed) {
      // A field: a line at two spaces ending "name;" or "name = value;",
      // or the record type's closing "})? name;".
      var m = RegExp(r"^  (?!///)(?!bool sameAs).*?\b(\w+)( = .*)?;$")
          .firstMatch(l);
      if (m != null && !body.sublist(0, i).any((b) => b.contains("sameAs"))) {
        fields.add(m.group(1)!);
      }
    }
    expect(fields, hasLength(greaterThan(10)), reason: "the fields were read");
    var compared = body.skipWhile((l) => !l.contains("bool sameAs")).join("\n");
    for (var f in fields) {
      expect(compared, contains("o.$f"), reason: "$f is compared in sameAs");
    }
  });
}
