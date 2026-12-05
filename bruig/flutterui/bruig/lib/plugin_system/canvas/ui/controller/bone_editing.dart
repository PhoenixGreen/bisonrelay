part of '../canvas_controller.dart';

// bone_editing.dart is the bone tool's controller side (tier 1, see
// reports/Bone tool/PLAN.md): building a drawing's skeleton -- joints and
// bones, shapes tied to them, limits -- in Rig, and posing it in Pose:
// turning a bone, reaching a limb's end, moving the root with pinned feet
// kept down, poses kept by name, and a pose made a sprite's next frame.
// The drawing is the one being edited (editingVector); its points never
// move while posing. See bones.dart. Part of CanvasController.

extension CanvasBones on CanvasController {
  /// vectorBoneRig is whether the bone tool builds the skeleton (Rig) or
  /// poses it (Pose). A drawing is built at rest: drawn so while Rig is on.
  bool get vectorBoneRig => _vectors.boneRig;

  set vectorBoneRig(bool on) {
    if (_vectors.boneRig == on) return;
    _vectors.boneRig = on;
    _vectors.bonePending = null;
    notifyListeners();
  }

  /// vectorBoneTie is whether a tap in Rig ties a shape to the bone picked
  /// (or unties it) rather than putting a joint.
  bool get vectorBoneTie => _vectors.boneTie;

  set vectorBoneTie(bool on) {
    _vectors.boneTie = on;
    _vectors.bonePending = null;
    notifyListeners();
  }

  /// vectorBonePicked is the bone picked, or null.
  String? get vectorBonePicked => _vectors.bonePicked;

  void pickBone(String? id) {
    if (_vectors.bonePicked == id) return;
    _vectors.bonePicked = id;
    notifyListeners();
  }

  /// vectorBonePending is the joint a chain being built goes on from, in
  /// the drawing's units, or null with none.
  Offset? get vectorBonePending => _vectors.bonePending;

  /// vectorBoneFlip is whether a limb reached by its end bends the other
  /// way (a knee forward, not back).
  bool get vectorBoneFlip => _vectors.boneFlip;

  set vectorBoneFlip(bool on) {
    _vectors.boneFlip = on;
    notifyListeners();
  }

  /// _withBones puts [e] back, the drawing with its skeleton changed.
  void _withBones(VectorElement e, {bool transient = false}) =>
      replaceElement(e, transient: transient);

  /// putBoneJoint puts a joint at [at] (the drawing's units) in Rig: the
  /// first starts a chain, each after it makes a bone from the one before,
  /// hanging from the bone before. A joint put on an existing bone's end
  /// starts from there, a branch (a hip into two legs). [snap] is how near,
  /// in the drawing's units, counts as on a joint.
  void putBoneJoint(Offset at, {double snap = 0}) {
    var e = editingVector;
    if (e == null) return;
    var from = _vectors.bonePending;
    if (from == null) {
      // On an existing joint or end: go on from there.
      String parent = "";
      Offset start = at;
      for (var b in e.bones) {
        if ((b.end - at).distance <= snap) {
          parent = b.id;
          start = b.end;
        } else if (parent.isEmpty && (b.start - at).distance <= snap) {
          parent = b.parent;
          start = b.start;
        }
      }
      _vectors.bonePending = start;
      _vectors.bonePendingParent = parent;
      notifyListeners();
      return;
    }
    var d = at - from;
    if (d.distance < 1e-3) return;
    var id =
        "b${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${e.bones.length}";
    var bone = VectorBone(
      id: id,
      name: "Bone ${e.bones.length + 1}",
      parent: _vectors.bonePendingParent,
      x: from.dx,
      y: from.dy,
      angle: math.atan2(d.dy, d.dx) * 180 / math.pi,
      length: d.distance,
    );
    _vectors.bonePending = at;
    _vectors.bonePendingParent = id;
    _vectors.bonePicked = id;
    _withBones(e.copyWith(bones: [...e.bones, bone]));
  }

  /// endBoneChain stops building the chain under way.
  void endBoneChain() {
    if (_vectors.bonePending == null) return;
    _vectors.bonePending = null;
    notifyListeners();
  }

  /// tieShapeToBone ties shape [shape] (and what is combined into it) to
  /// the picked bone, or unties it if it is tied to it already.
  void tieShapeToBone(int shape) {
    var e = editingVector;
    var bone = _vectors.bonePicked;
    var shapes = e?.shapes;
    if (e == null ||
        bone == null ||
        shapes == null ||
        shape < 0 ||
        shape >= shapes.length) {
      return;
    }
    var group = groupMembers(e, groupOf(e, shape));
    var tied = shapes[group.first].bone == bone;
    _withBones(e.copyWith(shapes: [
      for (var (i, s) in shapes.indexed)
        group.contains(i) ? s.copyWith(bone: tied ? "" : bone) : s,
    ]));
  }

  /// tieShapesToNearestBones ties every shape not tied yet to the bone its
  /// middle is nearest, as the skeleton stands at rest.
  void tieShapesToNearestBones({bool all = false}) {
    var e = editingVector;
    var shapes = e?.shapes;
    if (e == null || shapes == null || e.bones.isEmpty) return;
    var rest = boneTurns(e.bones, BonePose.rest);
    _withBones(e.copyWith(shapes: [
      for (var s in shapes)
        if (s.bone.isNotEmpty && !all)
          s
        else if (shapesBounds([s]) case var box?)
          s.copyWith(bone: nearestBone(e.bones, box.center, rest)?.$1.id ?? "")
        else
          s,
    ]));
  }

  /// deleteBone takes bone [id] out: what hung from it hangs from its
  /// parent, the shapes tied to it come untied, its turn goes.
  void deleteBone(String id) {
    var e = editingVector;
    if (e == null) return;
    var gone = e.bones.where((b) => b.id == id).firstOrNull;
    if (gone == null) return;
    var pose = BonePose(
      turns: {...e.pose.turns}..remove(id),
      moves: {...e.pose.moves}..remove(id),
    );
    if (_vectors.bonePicked == id) _vectors.bonePicked = null;
    _withBones(e.copyWith(
      bones: [
        for (var b in e.bones)
          if (b.id != id) b.parent == id ? b.copyWith(parent: gone.parent) : b,
      ],
      shapes: [
        for (var s in e.shapes ?? const <VectorShape>[])
          s.bone == id ? s.copyWith(bone: "") : s
      ],
      pose: pose,
      pins: {...e.pins}..remove(id),
    ));
  }

  /// setBone changes bone [id] by [edit]: its name, or its limits.
  void setBone(String id, VectorBone Function(VectorBone b) edit) {
    var e = editingVector;
    if (e == null) return;
    _withBones(
        e.copyWith(bones: [for (var b in e.bones) b.id == id ? edit(b) : b]));
  }

  /// turnBoneToward turns bone [id] (Pose) to point at [target], the
  /// drawing's units; what hangs from it follows.
  void turnBoneToward(String id, Offset target, {bool transient = false}) {
    var e = editingVector;
    if (e == null) return;
    var next = turnToward(e.bones, e.pose, id, target);
    if (next == e.pose) return;
    _withBones(e.copyWith(pose: next), transient: transient);
  }

  /// reachBoneToward bends bone [id] and its parent (Pose) so its end
  /// reaches [target]: a hand put where it is wanted, the elbow found.
  void reachBoneToward(String id, Offset target, {bool transient = false}) {
    var e = editingVector;
    if (e == null) return;
    var next =
        reachToward(e.bones, e.pose, id, target, flip: _vectors.boneFlip);
    if (next == e.pose) return;
    _withBones(e.copyWith(pose: next), transient: transient);
  }

  /// moveBoneRoot moves the skeleton by its root [id] (Pose) by [by]; pinned
  /// bones' ends stay where they are.
  void moveBoneRoot(String id, Offset by, {bool transient = false}) {
    var e = editingVector;
    if (e == null) return;
    var root = rootOf(e.bones, id);
    if (root == null) return;
    _withBones(
        e.copyWith(
            pose: moveRoot(e.bones, e.pose, root.id, by, pinned: e.pins)),
        transient: transient);
  }

  /// toggleBonePin pins bone [id]'s end where it stands, or lets it go.
  void toggleBonePin(String id) {
    var e = editingVector;
    if (e == null) return;
    var pins = {...e.pins};
    if (!pins.remove(id)) pins.add(id);
    _withBones(e.copyWith(pins: pins));
  }

  /// resetBonePose stands the skeleton back at rest.
  void resetBonePose() {
    var e = editingVector;
    if (e == null || e.pose.isRest) return;
    _withBones(e.copyWith(pose: BonePose.rest));
  }

  /// keepBonePose keeps the pose as it stands, by [name], to put back.
  void keepBonePose(String name) {
    var e = editingVector;
    var n = name.trim();
    if (e == null || n.isEmpty) return;
    _withBones(e.copyWith(poses: {...e.poses, n: e.pose}));
  }

  /// useBonePose puts back the pose kept as [name].
  void useBonePose(String name) {
    var e = editingVector;
    var p = e?.poses[name];
    if (e == null || p == null) return;
    _withBones(e.copyWith(pose: p));
  }

  /// forgetBonePose lets go of the pose kept as [name].
  void forgetBonePose(String name) {
    var e = editingVector;
    if (e == null || !e.poses.containsKey(name)) return;
    _withBones(e.copyWith(poses: {...e.poses}..remove(name)));
  }

  /// bakeBonePose makes the pose the drawing's rest: its shapes and bones
  /// moved there for good.
  void bakeBonePose() {
    var e = editingVector;
    if (e == null || e.pose.isRest) return;
    _withBones(e.baked);
  }

  /// poseToNewFrame makes the pose of the sprite frame open (its drawing
  /// posed by its skeleton) the part's next frame, the open frame left as
  /// it was: draw a character once, pose its walk a frame at a time. The
  /// new frame keeps the skeleton, posed there as its rest. Answers what
  /// stopped it, or null.
  Future<String?> poseToNewFrame() async {
    var f = _panelState.frameEdit;
    var v = f == null ? null : _document.elementById(f.vector);
    if (f == null || v is! VectorElement) {
      return "Open a sprite's frame to pose first.";
    }
    if (v.pose.isRest) return "Pose it first: drag a bone in Pose.";
    var loads = _loads;
    var baked = v.baked;
    var id = await CanvasMedia.saveVector(utf8.encode(vectorSvg(
        baked.viewBox, baked.shapes ?? const [],
        bones: baked.bones)));
    if (!_stillOn(loads) || id == null) {
      return id == null ? "The frame could not be kept." : null;
    }
    var e = _document.elementById(f.sprite);
    if (e is! SpriteElement) return null;
    var part = f.part == e.id ? e : e.layerById(f.part);
    if (part == null) return null;
    var made = part.copyWith(vectorFrames: [...part.vectorFrames, id]);
    beginInteraction();
    replaceElement(f.part == e.id
        ? made.withBase(opacity: e.opacity, locked: e.locked) as SpriteElement
        : e.withLayer(made));
    endInteraction();
    pickSpriteFrame(f.part, made.vectorFrames.length - 1);
    return null;
  }
}
