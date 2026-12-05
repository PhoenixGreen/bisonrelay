import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:bruig/plugin_system/canvas/model/bones.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/svg_import.dart';
import 'package:bruig/plugin_system/canvas/model/vector_svg.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_library.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_media.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_storage.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_editing.dart'
    show VectorTool;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_bones_test.dart is the bone tool, tier 1 (the owner, 2026-12-05; see
// reports/Bone tool/PLAN.md): a drawing's skeleton built joint to joint,
// shapes tied to its bones, posed by turning a bone, reaching with a limb's
// end, and moving the whole with a foot pinned; kept through a sprite
// frame's SVG; and a pose made the frame after it.

/// An arm: shoulder at (0,0), upper arm to (10,0), forearm to (20,0).
const _upper =
    VectorBone(id: "up", name: "Upper arm", x: 0, y: 0, angle: 0, length: 10);
const _lower = VectorBone(
    id: "lo", name: "Forearm", parent: "up", x: 10, y: 0, angle: 0, length: 10);
const _arm = [_upper, _lower];

void _near(Offset a, Offset b, [double by = 1e-6]) {
  expect((a - b).distance, lessThan(by), reason: "$a is not $b");
}

VectorShape _bar(double from, double to, String bone) =>
    VectorShape(fill: const Color(0xFF888888), bone: bone, paths: [
      VectorPath([
        VectorNode(from, -1),
        VectorNode(to, -1),
        VectorNode(to, 1),
        VectorNode(from, 1)
      ], closed: true)
    ]);

void main() {
  test("turning a bone turns what hangs from it", () {
    var pose = const BonePose(turns: {"up": 90});
    var t = boneTurns(_arm, pose);
    _near(posedTip(_upper, t), const Offset(0, 10));
    _near(posedJoint(_lower, t), const Offset(0, 10), 1e-9);
    _near(posedTip(_lower, t), const Offset(0, 20));
    // Its own turn on top of its parent's.
    var t2 = boneTurns(_arm, pose.withTurn("lo", -90));
    _near(posedTip(_lower, t2), const Offset(10, 10));
    // Turned toward a point: it points there.
    var toward = turnToward(_arm, BonePose.rest, "up", const Offset(0, -5));
    _near(posedTip(_upper, boneTurns(_arm, toward)), const Offset(0, -10));
  });

  test(
      "a limb's end reaches its target, the joint above bending; flipped, the other way",
      () {
    var target = const Offset(10, 10);
    var p = reachToward(_arm, BonePose.rest, "lo", target);
    var t = boneTurns(_arm, p);
    _near(posedTip(_lower, t), target, 1e-6);
    var elbow = posedTip(_upper, t);
    var flipped = boneTurns(
        _arm, reachToward(_arm, BonePose.rest, "lo", target, flip: true));
    _near(posedTip(_lower, flipped), target, 1e-6);
    expect((posedTip(_upper, flipped) - elbow).distance, greaterThan(1),
        reason: "the elbow on the other side");
    // Out of reach: stretched straight toward it.
    var far = boneTurns(
        _arm, reachToward(_arm, BonePose.rest, "lo", const Offset(0, 100)));
    expect(posedTip(_lower, far).dx.abs(), lessThan(0.01));
    expect((posedTip(_lower, far) - Offset.zero).distance, closeTo(20, 1e-3));
  });

  test("limits hold a bend; the root moves with a pinned foot kept down", () {
    var knee = _lower.copyWith(minTurn: 0, maxTurn: 90);
    var leg = [_upper, knee];
    var bent = turnToward(leg, BonePose.rest, "lo", const Offset(10, -10));
    expect(bent.turnOf("lo"), 0, reason: "it cannot bend back past rest");
    var foot = posedTip(knee, boneTurns(leg, BonePose.rest));
    var moved =
        moveRoot(_arm, BonePose.rest, "up", const Offset(3, 2), pinned: {"lo"});
    var t = boneTurns(_arm, moved);
    _near(posedJoint(_upper, t), const Offset(3, 2), 1e-9);
    _near(posedTip(_lower, t), foot, 1e-3);
  });

  test("posed shapes move whole with their bone; baked, the pose is the rest",
      () {
    var e = VectorElement(const ElementBase(id: "v", width: 40, height: 40),
        viewBox: const Rect.fromLTWH(-20, -20, 40, 40),
        shapes: [_bar(0, 10, "up"), _bar(10, 20, "lo"), _bar(-5, -1, "")],
        bones: _arm,
        pose: const BonePose(turns: {"up": 90}));
    var posed = e.posedShapes!;
    _near(
        Offset(
            posed[0].paths.first.nodes[1].x, posed[0].paths.first.nodes[1].y),
        const Offset(1, 10),
        1e-9);
    expect(posed[2], same(e.shapes![2]),
        reason: "a shape tied to nothing stays");
    var baked = e.baked;
    expect(baked.pose.isRest, isTrue);
    _near(baked.bones.first.end, const Offset(0, 10), 1e-6);
    expect(baked.posedShapes!.first.paths.first.nodes[1].y, closeTo(10, 1e-9));
    // Kept and read back: the skeleton, its pose, pins and poses kept.
    var withPoses = e.copyWith(pins: {
      "lo"
    }, poses: {
      "Reach": const BonePose(turns: {"lo": 45})
    });
    var back = VectorElement.fromJson(withPoses.props(), withPoses.base);
    expect(back.bones.map((b) => (b.id, b.parent, b.length)),
        withPoses.bones.map((b) => (b.id, b.parent, b.length)));
    expect(back.pose, withPoses.pose);
    expect(back.pins, {"lo"});
    expect(back.poses["Reach"], const BonePose(turns: {"lo": 45}));
    expect(back.shapes!.first.bone, "up");
  });

  test("a frame's SVG keeps its skeleton and what each shape is tied to", () {
    var svg = vectorSvg(const Rect.fromLTWH(-20, -20, 40, 40),
        [_bar(0, 10, "up"), _bar(10, 20, "lo")],
        bones: _arm);
    var read = importSvg(svg)!;
    expect(read.bones.map((b) => b.id), ["up", "lo"]);
    expect(read.bones.last.parent, "up");
    expect(read.shapes.map((s) => s.bone), ["up", "lo"]);
  });

  group("the tool", () {
    late Directory root;
    setUp(() {
      root = Directory.systemTemp.createTempSync("bones");
      CanvasStorage.rootOverride = root.path;
      CanvasLibrary.resetForTest();
    });
    tearDown(() {
      CanvasStorage.rootOverride = null;
      root.deleteSync(recursive: true);
    });

    test("built joint to joint, branched, tied, posed and a bone taken out",
        () {
      var c = CanvasController(const CanvasDocument().addElement(VectorElement(
          const ElementBase(id: "v", width: 100, height: 100),
          viewBox: const Rect.fromLTWH(0, 0, 100, 100),
          shapes: [_bar(50, 60, ""), _bar(60, 70, ""), _bar(50, 50.5, "")])));
      addTearDown(c.dispose);
      c.selectOnly("v");
      c.editVector("v");
      c.vectorTool = VectorTool.bones;
      expect(c.vectorBoneRig, isTrue);
      // Hip, knee, ankle: two bones in a chain.
      c.putBoneJoint(const Offset(50, 0));
      c.putBoneJoint(const Offset(60, 0));
      c.putBoneJoint(const Offset(70, 0));
      c.endBoneChain();
      VectorElement v() => c.document.elementById("v") as VectorElement;
      expect(v().bones.length, 2);
      expect(v().bones.last.parent, v().bones.first.id);
      // A branch from the hip's end: hangs from the first bone.
      c.putBoneJoint(const Offset(60, 0.2), snap: 1);
      c.putBoneJoint(const Offset(60, 10));
      c.endBoneChain();
      expect(v().bones.length, 3);
      expect(v().bones.last.parent, v().bones.first.id,
          reason: "branched from the first bone's end");
      // Each shape to its nearest bone.
      c.tieShapesToNearestBones();
      expect(
          v().shapes!.map((s) => s.bone).toList()
            ..removeWhere((b) => b.isEmpty),
          isNotEmpty);
      expect(v().shapes![1].bone, v().bones[1].id);
      // Posed: the second bone turned, its shape with it, its points kept.
      c.vectorBoneRig = false;
      c.turnBoneToward(v().bones[1].id, const Offset(60, 10));
      expect(v().pose.turnOf(v().bones[1].id), closeTo(90, 1e-6));
      expect(v().shapes![1].paths.first.nodes.first.x, 60,
          reason: "the points at rest");
      expect(v().posedShapes![1].paths.first.nodes.first.y, closeTo(0, 1.5));
      c.keepBonePose("Kick");
      c.resetBonePose();
      expect(v().pose.isRest, isTrue);
      c.useBonePose("Kick");
      expect(v().pose.isRest, isFalse);
      // A bone taken out: what hung from it hangs from its parent.
      var mid = v().bones[1].id;
      c.deleteBone(mid);
      expect(v().bones.length, 2);
      expect(v().shapes!.any((s) => s.bone == mid), isFalse);
    });

    test(
        "a sprite frame posed makes its next frame, posed, keeping the skeleton",
        () async {
      var c = CanvasController(CanvasDocument(frames: 24, elements: [
        const SpriteElement(
            ElementBase(id: "s", name: "Bodie", width: 100, height: 100)),
      ]));
      addTearDown(c.dispose);
      await c.drawNewSpriteFrame("s", "s");
      var v =
          c.document.elementById(c.spriteFrameEditing!.vector) as VectorElement;
      c.replaceElement(v.copyWith(shapes: [
        _bar(40, 60, "up")
      ], bones: const [
        VectorBone(id: "up", x: 40, y: 50, angle: 0, length: 20),
      ]));
      await c.finishSpriteFrameEdit();
      var s = c.document.elementById("s") as SpriteElement;
      expect(s.vectorFrames.length, 1);
      // Opened: its skeleton came with it.
      await c.editSpriteFrame("s", "s", 0);
      var open =
          c.document.elementById(c.spriteFrameEditing!.vector) as VectorElement;
      expect(open.bones.single.id, "up");
      c.vectorTool = VectorTool.bones;
      c.vectorBoneRig = false;
      var at = open.bones.single.start;
      c.turnBoneToward("up", at + const Offset(0, 10));
      expect(await c.poseToNewFrame(), isNull);
      s = c.document.elementById("s") as SpriteElement;
      expect(s.vectorFrames.length, 2, reason: "the pose made the next frame");
      var made = importSvg(utf8.decode(
          (await CanvasMedia.load(MediaKind.vector, s.vectorFrames[1]))!))!;
      expect(made.bones.single.angle, closeTo(90, 1e-6),
          reason: "its skeleton posed there as its rest");
      var bar = made.shapes.single.paths.first.nodes;
      var tall = bar.map((n) => n.y).reduce(math.max) -
          bar.map((n) => n.y).reduce(math.min);
      expect(tall, greaterThan(15), reason: "the bar turned upright");
      c.cancelSpriteFrameEdit();
    });
  });
}
