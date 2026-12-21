part of 'canvas_stage.dart';

// The bone tool on the canvas (see bone_editing.dart): in Rig, a tap puts a
// joint (each after the first makes a bone), a tap on a bone picks it, a
// joint or a bone dragged moves it, and with Tie shapes on a tap on a bone
// picks it and a tap on a shape ties it to the bone picked; in Pose, a
// drag on a bone turns it, on a hand or foot (a bone's end with a bone
// above it) reaches, and on the first bone moves the whole. The bones are
// drawn over the drawing (_boneMarks, paintBones). The drag is a _BoneGrab
// (stage_vector_gestures.dart). Part of CanvasStageState.

extension StageBones on CanvasStageState {
  /// _pressBones answers a press on drawing [e] with the bone tool.
  void _pressBones(
      VectorElement e, Offset doc, VectorSpace space, double reach) {
    var p = space.toDrawing(doc);
    var near = reach * space.unitsPer;
    if (controller.vectorBoneRig) {
      // Rest: bones are built on the drawing as it rests.
      var rest = boneTurns(e.bones, BonePose.rest);
      if (controller.vectorBonePending != null) {
        controller.putBoneJoint(p, snap: near);
        return;
      }
      var onBone = nearestBone(e.bones, p, rest);
      // Tying: a bone tapped is picked; a shape tapped goes with it.
      if (controller.vectorBoneTie) {
        if (onBone case (var b, var d) when d <= near) {
          controller.pickBone(b.id);
          return;
        }
        var under = shapeAt(e, doc, reach, space: space);
        if (under >= 0 && controller.vectorBonePicked != null) {
          controller.tieShapeToBone(under);
        }
        return;
      }
      // On a joint or an end: dragged, it moves; let go where it was
      // pressed, a chain from there. On a bone's body: picked, and dragged,
      // the bone moves.
      Offset? joint;
      _BoneGrab grab;
      for (var b in e.bones) {
        if ((b.end - p).distance <= near) {
          joint = b.end;
        } else if (joint == null && (b.start - p).distance <= near) {
          joint = b.start;
        }
      }
      if (joint != null) {
        grab = _BoneGrab(_BoneDrag.joint,
            from: p, jointAt: joint, tap: p, tapSnap: near);
      } else if (onBone case (var b, var d) when d <= near) {
        controller.pickBone(b.id);
        grab = _BoneGrab(_BoneDrag.body, id: b.id, from: p);
      } else {
        controller.putBoneJoint(p, snap: near);
        return;
      }
      controller.beginInteraction();
      _gesture = grab;
      return;
    }
    // Paint: brushed, the picked bone's pull painted on the points under
    // the brush; a tap on a bone picks it instead.
    if (controller.vectorBonePaint) {
      controller.beginInteraction();
      _gesture = _BoneGrab(_BoneDrag.paint, from: p, tap: p, tapSnap: near);
      return;
    }
    // Pose: which bone, and how it is taken.
    var turns = boneTurns(e.bones, e.pose);
    String? tipOf;
    for (var b in e.bones) {
      if ((posedTip(b, turns) - p).distance <= near) tipOf = b.id;
    }
    var byId = {for (var b in e.bones) b.id: b};
    _BoneDrag kind;
    String id;
    if (tipOf != null) {
      var b = byId[tipOf]!;
      controller.pickBone(b.id);
      id = b.id;
      // A hand or foot: the bone above it bends too. A root's end turns it.
      kind = byId[b.parent] == null ? _BoneDrag.turn : _BoneDrag.reach;
    } else if (nearestBone(e.bones, p, turns) case (var b, var d)
        when d <= near) {
      controller.pickBone(b.id);
      id = b.id;
      kind = byId[b.parent] == null ? _BoneDrag.move : _BoneDrag.turn;
    } else {
      controller.pickBone(null);
      return;
    }
    controller.beginInteraction();
    _gesture = _BoneGrab(kind, id: id, from: p);
  }

  /// _dragBone follows [grab]'s drag to [doc].
  void _dragBone(_BoneGrab grab, Offset doc) {
    var e = controller.editingVector;
    var id = grab.id;
    if (e == null) return;
    var space = _vectorSpace(e);
    var p = space.toDrawing(doc);
    if (grab.kind == _BoneDrag.paint) {
      controller.paintBoneWeights(p, _brushRadius(space), transient: true);
      return;
    }
    if (grab.kind == _BoneDrag.joint) {
      var at = grab.jointAt;
      if (at == null) return;
      controller.moveBoneJoint(at, p, transient: true);
      grab.jointAt = p;
      return;
    }
    if (id == null) return;
    switch (grab.kind) {
      case _BoneDrag.turn:
        controller.turnBoneToward(id, p, transient: true);
      case _BoneDrag.reach:
        controller.reachBoneToward(id, p, transient: true);
      case _BoneDrag.move:
        controller.moveBoneRoot(id, p - grab.from, transient: true);
      case _BoneDrag.body:
        controller.moveBoneWhole(id, p - grab.from, transient: true);
      case _BoneDrag.joint || _BoneDrag.paint:
        break;
    }
    grab.from = p;
  }

  /// _releaseBone ends [grab] let go: a press that never [travelled] is a
  /// tap, which in Rig on a joint starts a chain from there, and in Paint on
  /// a bone picks it, elsewhere one dab. Within the grab's undo step. A
  /// cancelled press makes no tap (_BoneGrab.cancel).
  void _releaseBone(_BoneGrab grab, {required bool travelled}) {
    var tap = grab.tap;
    if (travelled || tap == null) return;
    if (grab.kind == _BoneDrag.joint) {
      controller.putBoneJoint(tap, snap: grab.tapSnap);
    }
    var e = controller.editingVector;
    if (grab.kind == _BoneDrag.paint && e != null) {
      var turns = boneTurns(e.bones, e.pose);
      if (nearestBone(e.bones, tap, turns) case (var b, var d) when d <= grab.tapSnap) {
        controller.pickBone(b.id);
      } else {
        controller.paintBoneWeights(tap, _brushRadius(_vectorSpace(e)));
      }
    }
  }

  /// _brushRadius is the weight brush's reach in the drawing's units.
  double _brushRadius(VectorSpace space) => controller.vectorBoneBrush / 2 / _scale * space.unitsPer;

  /// _boneMarks are the bones of the drawing being edited, on the page, while
  /// the bone tool is out -- at rest in Rig, posed in Pose.
  (EqualList<BoneMark>, Offset?) _boneMarks() {
    var e = controller.editingVector;
    if (e == null || controller.vectorTool != VectorTool.bones) {
      return (EqualList(const []), null);
    }
    var space = _vectorSpace(e);
    var turns =
        boneTurns(e.bones, controller.vectorBoneRig ? BonePose.rest : e.pose);
    // In Rig, the middle of each layer tied to each bone.
    var tied = <String, List<Offset>>{};
    if (controller.vectorBoneRig) {
      var shapes = e.shapes ?? const <VectorShape>[];
      for (var row in layerRows(e)) {
        var bone = shapes[row.start].bone;
        if (bone.isEmpty) continue;
        var box = shapesBounds(shapes.sublist(row.start, row.end));
        if (box != null) tied.putIfAbsent(bone, () => []).add(space.toCanvas(box.center));
      }
    }
    // In Paint, each point the picked bone pulls (or whose shape is tied to
    // it), where it is posed, and how hard.
    var heat = <({Offset at, double w})>[];
    var pickedBone = controller.vectorBonePicked;
    if (controller.vectorBonePaint && pickedBone != null) {
      var shapes = e.shapes ?? const <VectorShape>[];
      var posed = e.posedShapes ?? shapes;
      var skin = BoneSkin(e.bones);
      for (var (si, s) in shapes.indexed) {
        if (s.hidden || si >= posed.length) continue;
        var index = 0;
        for (var (ri, run) in s.paths.indexed) {
          var seenRun = ri < posed[si].paths.length ? posed[si].paths[ri] : run;
          for (var (ni, n) in run.nodes.indexed) {
            var w = skin.weightsAt(s, index++, n.point)[pickedBone] ?? 0;
            if (w < 0.005 && s.bone != pickedBone) continue;
            var seen = ni < seenRun.nodes.length ? seenRun.nodes[ni].point : n.point;
            heat.add((at: space.toCanvas(seen), w: w));
          }
        }
      }
    }
    var marks = <BoneMark>[
      for (var (i, b) in e.bones.indexed)
        (
          joint: space.toCanvas(posedJoint(b, turns)),
          tip: space.toCanvas(posedTip(b, turns)),
          colour: i,
          picked: b.id == controller.vectorBonePicked,
          pinned: e.pins.contains(b.id),
          tied: EqualList(tied[b.id] ?? const <Offset>[]),
          heat: EqualList(b.id == pickedBone ? heat : const <({Offset at, double w})>[]),
        ),
    ];
    var pending = controller.vectorBonePending;
    return (EqualList(marks), pending == null ? null : space.toCanvas(pending));
  }
}

/// _BoneDrag is how a drag on a bone moves it: in Pose turned, reaching or
/// moving the whole; in Rig, at rest, a joint moved or a bone moved whole;
/// in Paint, the picked bone's pull brushed on.
enum _BoneDrag { turn, reach, move, joint, body, paint }
