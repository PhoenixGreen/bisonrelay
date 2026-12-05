part of 'canvas_stage.dart';

// The bone tool on the canvas (see bone_editing.dart): in Rig, a tap puts a
// joint (each after the first makes a bone), a tap on a bone picks it, and
// with Tie shapes on a tap ties a shape to the bone picked; in Pose, a
// drag on a bone turns it, on a hand or foot (a bone's end with a bone
// above it) reaches, and on the first bone moves the whole. The bones are
// drawn over the drawing (_boneMarks, paintBones). Part of CanvasStageState.

extension StageBones on CanvasStageState {
  /// _pressBones answers a press on drawing [e] with the bone tool.
  void _pressBones(
      VectorElement e, Offset doc, VectorSpace space, double reach) {
    var p = space.toDrawing(doc);
    var near = reach * space.unitsPer;
    _mode = _DragMode.none;
    if (controller.vectorBoneRig) {
      // Rest: bones are built on the drawing as it rests.
      var rest = boneTurns(e.bones, BonePose.rest);
      if (controller.vectorBonePending != null) {
        controller.putBoneJoint(p, snap: near);
        return;
      }
      // Tying: a shape tapped goes with the bone picked.
      if (controller.vectorBoneTie && controller.vectorBonePicked != null) {
        var under = shapeAt(e, doc, reach, space: space);
        if (under >= 0) controller.tieShapeToBone(under);
        return;
      }
      // On a bone's end or joint: a chain from there. On its body: picked.
      for (var b in e.bones) {
        if ((b.end - p).distance <= near || (b.start - p).distance <= near) {
          controller.putBoneJoint(p, snap: near);
          return;
        }
      }
      if (nearestBone(e.bones, p, rest) case (var b, var d) when d <= near) {
        controller.pickBone(b.id);
        return;
      }
      controller.putBoneJoint(p, snap: near);
      return;
    }
    // Pose: which bone, and how it is taken.
    var turns = boneTurns(e.bones, e.pose);
    String? tipOf;
    for (var b in e.bones) {
      if ((posedTip(b, turns) - p).distance <= near) tipOf = b.id;
    }
    var byId = {for (var b in e.bones) b.id: b};
    if (tipOf != null) {
      var b = byId[tipOf]!;
      controller.pickBone(b.id);
      _boneDragId = b.id;
      // A hand or foot: the bone above it bends too. A root's end turns it.
      _boneDragKind = byId[b.parent] == null ? _BoneDrag.turn : _BoneDrag.reach;
    } else if (nearestBone(e.bones, p, turns) case (var b, var d)
        when d <= near) {
      controller.pickBone(b.id);
      _boneDragId = b.id;
      _boneDragKind = byId[b.parent] == null ? _BoneDrag.move : _BoneDrag.turn;
    } else {
      controller.pickBone(null);
      return;
    }
    _boneDragFrom = p;
    controller.beginInteraction();
    _mode = _DragMode.vectorBone;
  }

  /// _dragBone follows a drag on a bone in Pose.
  void _dragBone(Offset doc) {
    var e = controller.editingVector;
    var id = _boneDragId;
    if (e == null || id == null) return;
    var p = _vectorSpace(e).toDrawing(doc);
    switch (_boneDragKind) {
      case _BoneDrag.turn:
        controller.turnBoneToward(id, p, transient: true);
      case _BoneDrag.reach:
        controller.reachBoneToward(id, p, transient: true);
      case _BoneDrag.move:
        var from = _boneDragFrom ?? p;
        controller.moveBoneRoot(id, p - from, transient: true);
    }
    _boneDragFrom = p;
  }

  /// _releaseBone ends a drag on a bone: one undo step.
  void _releaseBone() {
    _boneDragId = null;
    _boneDragFrom = null;
    controller.endInteraction();
  }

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
    var marks = <BoneMark>[
      for (var (i, b) in e.bones.indexed)
        (
          joint: space.toCanvas(posedJoint(b, turns)),
          tip: space.toCanvas(posedTip(b, turns)),
          colour: i,
          picked: b.id == controller.vectorBonePicked,
          pinned: e.pins.contains(b.id),
        ),
    ];
    var pending = controller.vectorBonePending;
    return (EqualList(marks), pending == null ? null : space.toCanvas(pending));
  }
}

/// _BoneDrag is how a drag on a bone in Pose moves it.
enum _BoneDrag { turn, reach, move }
