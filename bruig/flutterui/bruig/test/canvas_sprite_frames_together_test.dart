import 'dart:convert';
import 'dart:io';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/svg_import.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_library.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_media.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_storage.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_editing.dart' show VectorTool;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_sprite_frames_together_test.dart is the owner's ask for Lesson 2
// (2026-12-05): a sprite's front, side and back frames open on the canvas
// at once, side by side, each moved over its place on the page's guide and
// drawn on in turn, then all saved together.

VectorShape _square(Color fill) => VectorShape(fill: fill, paths: const [
      VectorPath([
        VectorNode(10, 10),
        VectorNode(90, 10),
        VectorNode(90, 90),
        VectorNode(10, 90)
      ], closed: true)
    ]);

void main() {
  late Directory root;
  setUp(() {
    root = Directory.systemTemp.createTempSync("frames_together");
    CanvasStorage.rootOverride = root.path;
    CanvasLibrary.resetForTest();
  });
  tearDown(() {
    CanvasStorage.rootOverride = null;
    root.deleteSync(recursive: true);
  });

  /// _withFrames is a sprite with three drawn frames: red, green, blue.
  Future<CanvasController> withFrames() async {
    var c = CanvasController(CanvasDocument(frames: 24, elements: [
      const SpriteElement(ElementBase(
          id: "s", name: "Bodie", x: 100, y: 50, width: 200, height: 300)),
    ]));
    for (var colour in [
      const Color(0xFFFF0000),
      const Color(0xFF00FF00),
      const Color(0xFF0000FF)
    ]) {
      await c.drawNewSpriteFrame("s", "s");
      var v =
          c.document.elementById(c.spriteFrameEditing!.vector) as VectorElement;
      c.replaceElement(v.copyWith(shapes: [_square(colour)]));
      await c.finishSpriteFrameEdit();
    }
    return c;
  }

  SpriteElement sprite(CanvasController c) =>
      c.document.elementById("s") as SpriteElement;
  Future<Color?> fillOf(String id) async =>
      importSvg(utf8.decode((await CanvasMedia.load(MediaKind.vector, id))!))!
          .shapes
          .single
          .fill;

  test(
      "three frames open side by side, moved and drawn on in turn, saved together",
      () async {
    var c = await withFrames();
    addTearDown(c.dispose);
    var before = sprite(c);
    expect(before.vectorFrames.length, 3);
    var box = (before.x, before.y, before.width, before.height);
    expect(await c.editSpriteFrames("s", "s", [0, 1, 2]), isNull);
    var open = c.spriteFrameEditsOpen;
    expect(open.map((f) => f.frame), [0, 1, 2]);
    var drawings = [
      for (var f in open) c.document.elementById(f.vector) as VectorElement
    ];
    expect(drawings[1].x, greaterThan(drawings[0].x + drawings[0].width),
        reason: "side by side");
    expect(c.vectorEditing, open.first.vector,
        reason: "the first open to draw on");
    // The back frame moved over its place on the guide, and recoloured.
    c.replaceElement(
        drawings[2].rebase(drawings[2].base.copyWith(x: 900, y: 600)));
    c.vectorTool = VectorTool.pencil;
    c.switchSpriteFrameEdit(open[2].vector);
    expect(c.spriteFrameEditing!.frame, 2);
    expect(c.vectorTool, VectorTool.pencil, reason: "the pencil carried to the next frame");
    expect(c.vectorEditing, open[2].vector);
    var back = c.document.elementById(open[2].vector) as VectorElement;
    c.replaceElement(back.copyWith(shapes: [_square(const Color(0xFFFFFF00))]));
    // A tap on the front one moves back to it.
    c.selectOnly(open[0].vector);
    expect(c.spriteFrameEditing!.frame, 0);
    var front = c.document.elementById(open[0].vector) as VectorElement;
    c.replaceElement(
        front.copyWith(shapes: [_square(const Color(0xFF000000))]));
    await c.finishSpriteFrameEdit();
    var after = sprite(c);
    expect(c.spriteFrameEditsOpen, isEmpty);
    expect(c.document.elements.whereType<VectorElement>(), isEmpty,
        reason: "every drawing taken off");
    expect((after.x, after.y, after.width, after.height), box,
        reason: "where they stood changes nothing");
    expect((after.opacity, after.locked), (1.0, false));
    expect(await fillOf(after.vectorFrames[0]), const Color(0xFF000000));
    expect(await fillOf(after.vectorFrames[1]), const Color(0xFF00FF00),
        reason: "the untouched one as it was");
    expect(await fillOf(after.vectorFrames[2]), const Color(0xFFFFFF00));
  });

  test("let go together; and open again after the canvas is closed", () async {
    var c = await withFrames();
    addTearDown(c.dispose);
    await c.editSpriteFrames("s", "s", [0, 2]);
    c.cancelSpriteFrameEdit();
    expect(c.document.elements.whereType<VectorElement>(), isEmpty);
    expect(sprite(c).locked, isFalse);

    await c.editSpriteFrames("s", "s", [1, 2]);
    var saved = CanvasDocument.fromJson(
        jsonDecode(jsonEncode(c.document.toJson())) as Map<String, dynamic>);
    var d = CanvasController(const CanvasDocument());
    addTearDown(d.dispose);
    d.load(saved);
    expect(d.spriteFrameEditsOpen.map((f) => f.frame).toSet(), {1, 2},
        reason: "both open again");
    await d.finishSpriteFrameEdit();
    expect(d.document.elements.whereType<VectorElement>(), isEmpty);
    expect(sprite(d).vectorFrames.length, 3);
    c.cancelSpriteFrameEdit();
  });

  test("many frames open in a grid, every one on the page", () async {
    var c = await withFrames();
    addTearDown(c.dispose);
    for (var k = 0; k < 6; k++) {
      await c.drawNewSpriteFrame("s", "s");
      var v =
          c.document.elementById(c.spriteFrameEditing!.vector) as VectorElement;
      c.replaceElement(v.copyWith(shapes: [_square(const Color(0xFF888888))]));
      await c.finishSpriteFrameEdit();
    }
    expect(sprite(c).vectorFrames.length, 9);
    // Big: nine in a row would run off the page.
    c.replaceElement(sprite(c).withBase(width: 600, height: 900));
    await c.editSpriteFrames("s", "s", [for (var k = 0; k < 9; k++) k]);
    var page = Offset.zero & c.document.size.size;
    var boxes = [
      for (var f in c.spriteFrameEditsOpen)
        () {
          var v = c.document.elementById(f.vector) as VectorElement;
          return Rect.fromLTWH(v.x, v.y, v.width, v.height);
        }()
    ];
    expect(boxes.length, 9);
    for (var b in boxes) {
      expect(page.contains(b.topLeft) && page.contains(b.bottomRight - const Offset(0.01, 0.01)), isTrue,
          reason: "$b is on the page $page");
    }
    expect(boxes.map((b) => b.top.round()).toSet().length, greaterThan(1),
        reason: "in rows, not one long line");
    for (var a = 0; a < boxes.length; a++) {
      for (var b = a + 1; b < boxes.length; b++) {
        expect(boxes[a].overlaps(boxes[b]), isFalse, reason: "none on another");
      }
    }
    c.cancelSpriteFrameEdit();
  });
}
