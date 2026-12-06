import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:bruig/plugin_system/canvas/model/bone_skin.dart';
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
import 'package:bruig/plugin_system/canvas/ui/stage/canvas_stage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/canvas_app.dart';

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

  test("a joint moved at rest: the bones meeting there follow, their other ends kept", () {
    var moved = withJointMoved(_arm, const Offset(10, 0), const Offset(10, 5));
    _near(moved[0].start, Offset.zero);
    _near(moved[0].end, const Offset(10, 5));
    _near(moved[1].start, const Offset(10, 5));
    _near(moved[1].end, const Offset(20, 0));
    expect(moved[1].parent, "up");
    // A bone moved whole: both ends, the one joined to it stretching.
    var whole = withBoneMoved(_arm, "lo", const Offset(0, 3));
    _near(whole[1].start, const Offset(10, 3));
    _near(whole[1].end, const Offset(20, 3));
    _near(whole[0].start, Offset.zero, 1e-9);
    _near(whole[0].end, const Offset(10, 3));
  });

  test("a long shape goes with the bone it runs along, not the one nearest its middle", () {
    // A sleeve along the forearm whose middle sits nearer the elbow end.
    var sleeve = [
      for (var x = 8.0; x <= 20; x += 1) Offset(x, 0.5),
    ];
    expect(boneNearestPoints(_arm, sleeve)!.id, "lo");
    expect(boneNearestPoints(_arm, const [Offset(2, 1), Offset(4, -1)])!.id, "up");
    expect(boneNearestPoints(const [], sleeve), isNull);
  });

  test("a smooth joint bends a sleeve round the elbow; a hinge does not; paint wins", () {
    // A sleeve along the whole arm, tied to the upper arm, points every 2.
    var sleeve = VectorShape(fill: const Color(0xFF888888), bone: "up", paths: [
      VectorPath([
        for (var x = 0.0; x <= 20; x += 2) VectorNode(x, -1),
        for (var x = 20.0; x >= 0; x -= 2) VectorNode(x, 1),
      ], closed: true)
    ]);
    var smooth = [_upper, _lower.copyWith(smooth: true)];
    var bent = const BonePose(turns: {"lo": 90});
    VectorElement arm(List<VectorBone> bones, List<VectorShape> shapes) =>
        VectorElement(const ElementBase(id: "v", width: 40, height: 40),
            viewBox: const Rect.fromLTWH(-20, -20, 40, 40), shapes: shapes, bones: bones, pose: bent);
    Offset node(VectorElement e, int i) => e.posedShapes!.first.paths.first.nodes[i].point;
    // A hinge: the whole sleeve stays with the upper arm.
    var hinge = arm(_arm, [sleeve]);
    _near(node(hinge, 10), const Offset(20, -1), 1e-9);
    // Smooth: the forearm's end goes with the forearm, the shoulder stays,
    // the elbow halfway.
    var curved = arm(smooth, [sleeve]);
    var t = boneTurns(smooth, bent);
    _near(node(curved, 10), t["lo"]!.apply(const Offset(20, -1)), 0.05);
    _near(node(curved, 0), const Offset(0, -1), 0.05);
    var elbow = node(curved, 5);
    var rigid = const Offset(10, -1), turned = t["lo"]!.apply(const Offset(10, -1));
    _near(elbow, (rigid + turned) / 2, 0.3);
    var skin = BoneSkin(smooth);
    var w = skin.weightsAt(sleeve, 5, const Offset(10, -1));
    expect(w["up"]! + w["lo"]!, closeTo(1, 1e-9));
    // Painted: the shoulder point made all the forearm's.
    var painted = sleeve.copyWith(weights: {
      "lo": {0: 1.0}
    });
    _near(arm(_arm, [painted]).posedShapes!.first.paths.first.nodes[0].point,
        t["lo"]!.apply(const Offset(0, -1)), 1e-9);
    // Painted half on a shape tied to nothing: halfway between still and moved.
    var loose = sleeve.copyWith(bone: "", weights: {
      "lo": {10: 0.5}
    });
    _near(arm(_arm, [loose]).posedShapes!.first.paths.first.nodes[10].point,
        (const Offset(20, -1) + Offset.zero + t["lo"]!.apply(const Offset(20, -1))) / 2, 1e-9);
    // Kept: smooth joints and painted pulls, in JSON and a frame's SVG.
    var e = arm(smooth, [painted]);
    var back = VectorElement.fromJson(e.props(), e.base);
    expect(back.bones.last.smooth, isTrue);
    expect(back.shapes!.first.weights, {
      "lo": {0: 1.0}
    });
    var read = importSvg(vectorSvg(e.viewBox, e.shapes!, bones: e.bones))!;
    expect(read.bones.last.smooth, isTrue);
    expect(read.shapes.first.weights, {
      "lo": {0: 1.0}
    });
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

    test("tied by hand stays tied; the rest tie again after a joint is moved", () {
      var c = CanvasController(const CanvasDocument().addElement(VectorElement(
          const ElementBase(id: "v", width: 100, height: 100),
          viewBox: const Rect.fromLTWH(-20, -20, 40, 40),
          shapes: [_bar(1, 9, ""), _bar(11, 19, ""), _bar(12, 18, "")],
          bones: _arm)));
      addTearDown(c.dispose);
      c.selectOnly("v");
      c.editVector("v");
      c.vectorTool = VectorTool.bones;
      VectorElement v() => c.document.elementById("v") as VectorElement;
      c.tieShapesToNearestBones();
      expect(v().shapes!.map((s) => s.bone), ["up", "lo", "lo"]);
      // The last put on the upper arm by hand, from Layers.
      c.tieRowsToBone({2}, "up");
      expect(v().shapes![2].bone, "up");
      expect(v().shapes![2].boneByHand, isTrue);
      // The elbow moved far along: the second bar is now nearer the upper arm.
      c.moveBoneJoint(const Offset(10, 0), const Offset(25, 0));
      expect(v().bones.first.length, closeTo(25, 1e-9));
      c.tieShapesToNearestBones();
      expect(v().shapes!.map((s) => s.bone), ["up", "up", "up"]);
      expect(v().shapes![2].boneByHand, isTrue, reason: "left be");
      c.moveBoneJoint(const Offset(25, 0), const Offset(10, 0));
      c.tieShapesToNearestBones();
      expect(v().shapes![2].bone, "up", reason: "still as tied by hand");
      c.tieShapesToNearestBones(all: true);
      expect(v().shapes![2].bone, "lo", reason: "tied all again");
      // A tap with Tie on, on a shape: tied to the bone picked, by hand.
      c.pickBone("up");
      c.tieShapeToBone(1);
      expect((v().shapes![1].bone, v().shapes![1].boneByHand), ("up", true));
      c.tieShapeToBone(1);
      expect((v().shapes![1].bone, v().shapes![1].boneByHand), ("", true),
          reason: "untied, and kept untied");
      // Kept through a frame's SVG.
      var read = importSvg(vectorSvg(v().viewBox, v().shapes!, bones: v().bones))!;
      expect(read.shapes.map((s) => s.boneByHand), v().shapes!.map((s) => s.boneByHand));
    });

    testWidgets("in Rig on the stage: a joint dragged moves, a bone dragged moves whole, a tap still branches",
        (tester) async {
      var c = CanvasController(const CanvasDocument().addElement(VectorElement(
          const ElementBase(id: "v", x: 100, y: 100, width: 300, height: 100),
          viewBox: const Rect.fromLTWH(0, 0, 300, 100),
          shapes: [_bar(60, 90, "")],
          bones: const [
            VectorBone(id: "a", x: 50, y: 50, angle: 0, length: 50),
            VectorBone(id: "b", parent: "a", x: 100, y: 50, angle: 0, length: 50),
          ])));
      addTearDown(c.dispose);
      var key = GlobalKey<CanvasStageState>();
      setTestScreen(tester, const Size(1200, 900));
      await tester.pumpWidget(canvasApp(SizedBox(
          width: 1200, height: 900, child: CanvasStage(key: key, controller: c))));
      await tester.pumpAndSettle();
      var page = key.currentState!.pageRect;
      var scale = page.width / c.document.size.size.width;
      Offset at(Offset drawing) => page.topLeft + (drawing + const Offset(100, 100)) * scale;
      VectorElement v() => c.document.elementById("v") as VectorElement;
      Future<void> pause() => tester.pump(const Duration(milliseconds: 500));
      c.selectOnly("v");
      c.editVector("v");
      c.vectorTool = VectorTool.bones;
      await tester.pumpAndSettle();
      // The elbow dragged down: the upper bone's end and the lower's start.
      await tester.dragFrom(at(const Offset(100, 50)), const Offset(0, 30) * scale);
      await tester.pumpAndSettle();
      await pause();
      _near(v().bones[0].end, const Offset(100, 80), 0.6);
      _near(v().bones[1].start, const Offset(100, 80), 0.6);
      _near(v().bones[1].end, const Offset(150, 50), 1e-6);
      expect(c.vectorBonePending, isNull, reason: "a drag starts no chain");
      // The lower bone dragged by its middle: both its ends.
      await tester.dragFrom(at(const Offset(125, 65)), const Offset(0, 10) * scale);
      await tester.pumpAndSettle();
      await pause();
      _near(v().bones[1].end, const Offset(150, 60), 0.6);
      _near(v().bones[0].end, const Offset(100, 90), 0.6);
      // A tap on the hand: a chain goes on from there, as before.
      await tester.tapAt(at(v().bones[1].end));
      await tester.pumpAndSettle();
      expect(c.vectorBonePending, isNotNull);
      _near(c.vectorBonePending!, v().bones[1].end, 1e-6);
    });

    test("the weight brush paints the picked bone's pull, takes it away, and is cleared", () {
      var c = CanvasController(const CanvasDocument().addElement(VectorElement(
          const ElementBase(id: "v", width: 100, height: 100),
          viewBox: const Rect.fromLTWH(-20, -20, 40, 40),
          shapes: [_bar(0, 20, "up")],
          bones: _arm)));
      addTearDown(c.dispose);
      c.selectOnly("v");
      c.editVector("v");
      c.vectorTool = VectorTool.bones;
      c.vectorBonePaint = true;
      expect((c.vectorBonePaint, c.vectorBoneRig), (true, false));
      VectorElement v() => c.document.elementById("v") as VectorElement;
      c.pickBone("lo");
      c.vectorBoneBrushStrength = 1;
      // Over the bar's right end: nodes 1 (20,-1) and 2 (20,1).
      c.paintBoneWeights(const Offset(20, 0), 3);
      var w = v().shapes!.first.weights["lo"]!;
      expect(w.keys.toSet(), {1, 2});
      expect(w[1]!, greaterThan(0.5));
      c.vectorBoneBrushErase = true;
      c.paintBoneWeights(const Offset(20, 0), 3);
      expect(v().shapes!.first.weights["lo"]![1]!, lessThan(w[1]!));
      c.clearBoneWeights();
      expect(v().shapes!.first.weights, isEmpty);
      // Every joint smooth, from Pose.
      c.setBonesSmooth(true);
      expect(v().bones.map((b) => b.smooth), [false, true], reason: "a root has no joint above it");
      c.vectorBoneRig = true;
      expect(c.vectorBonePaint, isFalse);
    });

    testWidgets("Paint on the stage: a drag paints, a tap on a bone picks it", (tester) async {
      var c = CanvasController(const CanvasDocument().addElement(VectorElement(
          const ElementBase(id: "v", x: 100, y: 100, width: 300, height: 100),
          viewBox: const Rect.fromLTWH(0, 0, 300, 100),
          shapes: [_bar(50, 150, "a")],
          bones: const [
            VectorBone(id: "a", x: 50, y: 50, angle: 0, length: 50),
            VectorBone(id: "b", parent: "a", x: 100, y: 50, angle: 0, length: 50),
          ])));
      addTearDown(c.dispose);
      var key = GlobalKey<CanvasStageState>();
      setTestScreen(tester, const Size(1200, 900));
      await tester.pumpWidget(canvasApp(SizedBox(
          width: 1200, height: 900, child: CanvasStage(key: key, controller: c))));
      await tester.pumpAndSettle();
      var page = key.currentState!.pageRect;
      var scale = page.width / c.document.size.size.width;
      Offset at(Offset drawing) => page.topLeft + (drawing + const Offset(100, 100)) * scale;
      VectorElement v() => c.document.elementById("v") as VectorElement;
      c.selectOnly("v");
      c.editVector("v");
      c.vectorTool = VectorTool.bones;
      c.vectorBonePaint = true;
      await tester.pumpAndSettle();
      await tester.tapAt(at(const Offset(125, 50)));
      await tester.pumpAndSettle();
      expect(c.vectorBonePicked, "b");
      expect(v().shapes!.first.weights, isEmpty, reason: "a tap on a bone paints nothing");
      await tester.pump(const Duration(milliseconds: 500));
      c.vectorBoneBrush = 60;
      await tester.dragFrom(at(const Offset(150, 20)), const Offset(0, -30) * scale);
      await tester.pumpAndSettle();
      expect(v().shapes!.first.weights["b"], isNotEmpty);
    });

    test("each limb bends its own way: one flipped, the other left be, flipped where it stands", () {
      // Two legs from one hip: thigh and shin each, the shins downward.
      const bones = [
        VectorBone(id: "hip", x: 50, y: 0, angle: 90, length: 10),
        VectorBone(id: "lt", parent: "hip", x: 50, y: 10, angle: 90, length: 20),
        VectorBone(id: "ls", parent: "lt", x: 50, y: 30, angle: 90, length: 20),
        VectorBone(id: "rt", parent: "hip", x: 50, y: 10, angle: 90, length: 20),
        VectorBone(id: "rs", parent: "rt", x: 50, y: 30, angle: 90, length: 20),
      ];
      var c = CanvasController(const CanvasDocument().addElement(VectorElement(
          const ElementBase(id: "v", width: 100, height: 100),
          viewBox: const Rect.fromLTWH(0, 0, 100, 100),
          shapes: [_bar(40, 60, "hip")],
          bones: bones)));
      addTearDown(c.dispose);
      c.selectOnly("v");
      c.editVector("v");
      c.vectorTool = VectorTool.bones;
      c.vectorBoneRig = false;
      VectorElement v() => c.document.elementById("v") as VectorElement;
      Offset knee(String thigh) => posedTip(v().bones.firstWhere((b) => b.id == thigh), boneTurns(v().bones, v().pose));
      Offset foot(String shin) => posedTip(v().bones.firstWhere((b) => b.id == shin), boneTurns(v().bones, v().pose));
      // Both feet lifted the same: both knees bend the same way.
      c.reachBoneToward("ls", const Offset(50, 40));
      c.reachBoneToward("rs", const Offset(50, 40));
      var bentLeft = knee("lt").dx - 50;
      expect(bentLeft.abs(), greaterThan(5));
      expect((knee("rt").dx - 50).sign, bentLeft.sign);
      // The left shin picked, flipped: its knee goes over, its foot stays,
      // the right leg untouched.
      var rightKnee = knee("rt"), leftFoot = foot("ls");
      c.pickBone("ls");
      expect(c.vectorBoneFlip, isFalse);
      c.vectorBoneFlip = true;
      expect(c.vectorBoneFlip, isTrue);
      expect((knee("lt").dx - 50).sign, -bentLeft.sign, reason: "flipped there and then");
      _near(foot("ls"), leftFoot, 1e-3);
      _near(knee("rt"), rightKnee, 1e-9);
      // Reached again: each as its own.
      c.reachBoneToward("ls", const Offset(52, 42));
      c.reachBoneToward("rs", const Offset(52, 42));
      expect((knee("lt").dx - 50).sign, isNot((knee("rt").dx - 50).sign));
      expect(v().bones.firstWhere((b) => b.id == "ls").flip, isTrue);
      expect(VectorBone.fromJson(v().bones.firstWhere((b) => b.id == "ls").toJson())!.flip, isTrue);
    });
  });
}
