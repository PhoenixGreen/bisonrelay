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
    if (_vectors.boneRig == on && !_vectors.bonePaint) return;
    _vectors.boneRig = on;
    _vectors.bonePaint = false;
    _vectors.hand.bonePending = null;
    notifyListeners();
  }

  /// vectorBonePaint is whether the bone tool paints weights: how hard the
  /// picked bone pulls each point it is brushed over, seen posed. Neither
  /// Rig nor Pose while it is on.
  bool get vectorBonePaint => _vectors.bonePaint;

  set vectorBonePaint(bool on) {
    if (_vectors.bonePaint == on) return;
    _vectors.bonePaint = on;
    if (on) _vectors.boneRig = false;
    _vectors.hand.bonePending = null;
    notifyListeners();
  }

  /// vectorBoneBrush is the weight brush's width on screen, in pixels;
  /// vectorBoneBrushStrength how much each pass paints, 0 to 1; and
  /// vectorBoneBrushErase whether it takes the pull away.
  double get vectorBoneBrush => _vectors.boneBrush;

  set vectorBoneBrush(double v) {
    _vectors.boneBrush = v.clamp(4.0, 400.0);
    notifyListeners();
  }

  double get vectorBoneBrushStrength => _vectors.boneBrushStrength;

  set vectorBoneBrushStrength(double v) {
    _vectors.boneBrushStrength = v.clamp(0.01, 1.0);
    notifyListeners();
  }

  bool get vectorBoneBrushErase => _vectors.boneBrushErase;

  set vectorBoneBrushErase(bool on) {
    _vectors.boneBrushErase = on;
    notifyListeners();
  }

  /// paintBoneWeights paints the picked bone's pull on every point within
  /// [radius] of [at] (the drawing's units, the drawing as posed): toward
  /// all of it, or with the brush taking away, none, by the brush's
  /// strength, softer toward the brush's edge. A point starts from the pull
  /// it had (tied, or bent at a smooth joint).
  void paintBoneWeights(Offset at, double radius, {bool transient = false}) {
    var e = editingVector;
    var bone = _vectors.hand.bonePicked;
    var shapes = e?.shapes;
    if (e == null || bone == null || shapes == null || radius <= 0) return;
    if (!e.bones.any((b) => b.id == bone)) return;
    var posed = e.posedShapes ?? shapes;
    var skin = BoneSkin(e.bones);
    var target = _vectors.boneBrushErase ? 0.0 : 1.0;
    var k = _vectors.boneBrushStrength;
    var changed = false;
    var next = [...shapes];
    for (var (si, s) in shapes.indexed) {
      if (s.hidden || si >= posed.length) continue;
      var seen = posed[si];
      Map<int, double>? mine;
      var index = 0;
      for (var (ri, run) in s.paths.indexed) {
        var seenRun = ri < seen.paths.length ? seen.paths[ri] : run;
        for (var (ni, n) in run.nodes.indexed) {
          var here = ni < seenRun.nodes.length ? seenRun.nodes[ni].point : n.point;
          var d = (here - at).distance;
          if (d <= radius) {
            var soft = 1 - d / radius;
            var now = skin.weightsAt(s, index, n.point)[bone] ?? 0;
            var w = (now + (target - now) * k * soft).clamp(0.0, 1.0);
            if ((w - now).abs() > 1e-4) {
              mine ??= {...?s.weights[bone]};
              mine[index] = w;
            }
          }
          index++;
        }
      }
      if (mine != null) {
        next[si] = s.copyWith(weights: {...s.weights, bone: mine});
        changed = true;
      }
    }
    if (changed) _withBones(e.copyWith(shapes: next), transient: transient);
  }

  /// clearBoneWeights lets go of the weights painted on the layers starting
  /// at [starts], or on every shape with none: they go as tied and bent.
  void clearBoneWeights([Set<int> starts = const {}]) {
    var e = editingVector;
    var shapes = e?.shapes;
    if (e == null || shapes == null) return;
    var picked = <int>{
      for (var start in starts)
        if (rowOf(e, start) case var r?)
          for (var i = r.start; i < r.end; i++) i,
    };
    var next = [
      for (var (i, s) in shapes.indexed)
        (picked.isEmpty || picked.contains(i)) && s.weights.isNotEmpty ? s.copyWith(weights: const {}) : s,
    ];
    _withBones(e.copyWith(shapes: next));
  }

  /// setBonesSmooth sets every bone hanging from another to bend smoothly
  /// at its joint, or not.
  void setBonesSmooth(bool on) {
    var e = editingVector;
    if (e == null) return;
    _withBones(e.copyWith(bones: [for (var b in e.bones) b.parent.isEmpty ? b : b.copyWith(smooth: on)]));
  }

  /// vectorBoneTie is whether a tap in Rig ties a shape to the bone picked
  /// (or unties it) rather than putting a joint.
  bool get vectorBoneTie => _vectors.boneTie;

  set vectorBoneTie(bool on) {
    _vectors.boneTie = on;
    _vectors.hand.bonePending = null;
    notifyListeners();
  }

  /// vectorBonePicked is the bone picked, or null.
  String? get vectorBonePicked => _vectors.hand.bonePicked;

  void pickBone(String? id) {
    if (_vectors.hand.bonePicked == id) return;
    _vectors.hand.bonePicked = id;
    notifyListeners();
  }

  /// vectorBonePending is the joint a chain being built goes on from, in
  /// the drawing's units, or null with none.
  Offset? get vectorBonePending => _vectors.hand.bonePending;

  /// vectorBoneFlip is whether the picked bone, reached by its end, bends
  /// the joint above it the other way (a knee forward, not back): the
  /// picked bone's own, so one leg's bend leaves the others be. Changed,
  /// the limb flips there and then, its end kept where it is.
  bool get vectorBoneFlip =>
      editingVector?.bones.where((b) => b.id == _vectors.hand.bonePicked).firstOrNull?.flip ?? false;

  set vectorBoneFlip(bool on) {
    var e = editingVector;
    var id = _vectors.hand.bonePicked;
    var bone = e?.bones.where((b) => b.id == id).firstOrNull;
    if (e == null || id == null || bone == null || bone.flip == on) return;
    var bones = [for (var b in e.bones) b.id == id ? b.copyWith(flip: on) : b];
    var pose = e.pose;
    // Bent the other way now, where it reaches: its end where it was.
    if (e.bones.any((b) => b.id == bone.parent)) {
      var tip = posedTip(bone, boneTurns(e.bones, e.pose));
      pose = reachToward(bones, e.pose, id, tip, flip: on);
    }
    _withBones(e.copyWith(bones: bones, pose: pose));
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
    var from = _vectors.hand.bonePending;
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
      _vectors.hand.bonePending = start;
      _vectors.hand.bonePendingParent = parent;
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
      parent: _vectors.hand.bonePendingParent,
      x: from.dx,
      y: from.dy,
      angle: math.atan2(d.dy, d.dx) * 180 / math.pi,
      length: d.distance,
    );
    _vectors.hand.bonePending = at;
    _vectors.hand.bonePendingParent = id;
    _vectors.hand.bonePicked = id;
    _withBones(e.copyWith(bones: [...e.bones, bone]));
  }

  /// endBoneChain stops building the chain under way.
  void endBoneChain() {
    if (_vectors.hand.bonePending == null) return;
    _vectors.hand.bonePending = null;
    notifyListeners();
  }

  /// tieShapeToBone ties shape [shape] (and the rest of its layer) to the
  /// picked bone, or unties it if it is tied to it already: by hand, so
  /// tying each to its nearest leaves it be.
  void tieShapeToBone(int shape) {
    var e = editingVector;
    var bone = _vectors.hand.bonePicked;
    var shapes = e?.shapes;
    if (e == null || bone == null || shapes == null || shape < 0 || shape >= shapes.length) {
      return;
    }
    var row = rowOf(e, shape);
    if (row == null) return;
    var tied = shapes[row.start].bone == bone;
    _tieRange(e, row.start, row.end, tied ? "" : bone);
  }

  /// tieRowsToBone ties the Layers rows starting at [starts] to bone [bone]
  /// (empty unties them), by hand.
  void tieRowsToBone(Set<int> starts, String bone) {
    var e = editingVector;
    if (e == null || starts.isEmpty) return;
    var shapes = [...?e.shapes];
    for (var start in starts) {
      var row = rowOf(e, start);
      if (row == null) continue;
      for (var i = row.start; i < row.end; i++) {
        shapes[i] = shapes[i].copyWith(bone: bone, boneByHand: true);
      }
    }
    _withBones(e.copyWith(shapes: shapes));
  }

  void _tieRange(VectorElement e, int from, int to, String bone) {
    _withBones(e.copyWith(shapes: [
      for (var (i, s) in e.shapes!.indexed)
        i >= from && i < to ? s.copyWith(bone: bone, boneByHand: true) : s,
    ]));
  }

  /// tieShapesToNearestBones ties each layer (a shape, or a merged layer as
  /// one) to the bone its points lie nearest on the whole, at rest -- all
  /// but those tied by hand, or with [all], those too. Pressed again after
  /// the bones are moved, it ties them again.
  void tieShapesToNearestBones({bool all = false}) {
    var e = editingVector;
    var shapes = e?.shapes;
    if (e == null || shapes == null || e.bones.isEmpty) return;
    var next = [...shapes];
    for (var row in layerRows(e)) {
      var mine = [for (var i = row.start; i < row.end; i++) i];
      if (!all && mine.every((i) => shapes[i].boneByHand)) continue;
      var points = <Offset>[
        for (var i in mine)
          if (!shapes[i].hidden)
            for (var run in shapes[i].paths)
              for (var n in run.nodes) n.point,
      ];
      var bone = boneNearestPoints(e.bones, points);
      if (bone == null) continue;
      for (var i in mine) {
        if (!all && shapes[i].boneByHand) continue;
        next[i] = shapes[i].copyWith(bone: bone.id, boneByHand: false);
      }
    }
    _withBones(e.copyWith(shapes: next));
  }

  /// moveBoneJoint moves the joint at [from] to [to] (Rig, at rest, the
  /// drawing's units): the bones meeting there follow, each keeping its
  /// other end.
  void moveBoneJoint(Offset from, Offset to, {bool transient = false}) {
    var e = editingVector;
    if (e == null) return;
    if (_vectors.hand.bonePending case var p? when (p - from).distance < 1e-6) {
      _vectors.hand.bonePending = to;
    }
    _withBones(e.copyWith(bones: withJointMoved(e.bones, from, to)), transient: transient);
  }

  /// moveBoneWhole moves bone [id] by [by] (Rig): both its ends, the bones
  /// joined to it stretching to stay joined.
  void moveBoneWhole(String id, Offset by, {bool transient = false}) {
    var e = editingVector;
    if (e == null) return;
    _withBones(e.copyWith(bones: withBoneMoved(e.bones, id, by)), transient: transient);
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
    if (_vectors.hand.bonePicked == id) _vectors.hand.bonePicked = null;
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
        reachToward(e.bones, e.pose, id, target,
            flip: e.bones.where((b) => b.id == id).firstOrNull?.flip ?? false);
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
