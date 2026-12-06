import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:flutter/material.dart';

// bone_settings.dart is the bone tool's settings in the drawing's panel:
// Rig or Pose; in Rig the picked bone's name and limits, tying shapes to
// bones and taking a bone out; in Pose flipping a reached limb's bend,
// pinning, poses kept by name, resting, and a pose made a sprite's next
// frame. The bar over the canvas carries the most used of them
// (vector_quick_bar.dart). See bone_editing.dart.

/// boneToolSettings are the bone tool's settings for drawing [e].
List<Widget> boneToolSettings(CanvasController c, VectorElement e) {
  var picked = e.bones.where((b) => b.id == c.vectorBonePicked).firstOrNull;
  return [
    CanvasSegmented<String>(
      key: const ValueKey("vectorBoneMode"),
      label: "Bones",
      value: c.vectorBonePaint
          ? "paint"
          : c.vectorBoneRig
              ? "rig"
              : "pose",
      options: const [("rig", "Rig"), ("paint", "Paint"), ("pose", "Pose")],
      onChanged: (v) => v == "paint" ? c.vectorBonePaint = true : c.vectorBoneRig = v == "rig",
    ),
    if (c.vectorBonePaint) ...[
      CanvasStatus(
          picked == null
              ? "Tap a bone to pick it, then brush over the points it should pull."
              : "Brush over points: red goes all the way with ${picked.name.isEmpty ? "the bone" : picked.name}, "
                  "blue barely. Pose it first to see the bend as you paint.",
          key: const ValueKey("vectorBonePaintTip")),
      if (e.bones.isNotEmpty)
        CanvasDropdown<String?>(
          key: const ValueKey("vectorBonePaintBone"),
          label: "Bone",
          value: picked?.id,
          width: 150,
          options: [
            if (picked == null) (null, "Pick one"),
            for (var (i, b) in e.bones.indexed) (b.id, b.name.isEmpty ? "Bone ${i + 1}" : b.name),
          ],
          onChanged: (v) => c.pickBone(v),
        ),
      CanvasNumberField(
        key: const ValueKey("vectorBoneBrush"),
        label: "Size",
        value: c.vectorBoneBrush,
        min: 4,
        max: 400,
        decimals: 0,
        width: 56,
        onChanged: (v) => c.vectorBoneBrush = v,
      ),
      CanvasNumberField(
        key: const ValueKey("vectorBoneBrushStrength"),
        label: "Strength",
        value: c.vectorBoneBrushStrength * 100,
        min: 1,
        max: 100,
        decimals: 0,
        width: 56,
        suffix: "%",
        onChanged: (v) => c.vectorBoneBrushStrength = v / 100,
      ),
      CanvasToggle(
        key: const ValueKey("vectorBoneBrushErase"),
        label: "Take the pull away",
        value: c.vectorBoneBrushErase,
        onChanged: (v) => c.vectorBoneBrushErase = v,
      ),
      CanvasTextButton(
        key: const ValueKey("vectorBoneClearWeights"),
        label: c.vectorPickedRows.isEmpty ? "Clear all painting" : "Clear the picked layer's painting",
        icon: Icons.format_color_reset_outlined,
        onPressed: (e.shapes ?? const <VectorShape>[]).any((s) => s.weights.isNotEmpty)
            ? () => c.clearBoneWeights(c.vectorPickedRows)
            : null,
      ),
    ] else if (c.vectorBoneRig) ...[
      CanvasStatus(
          e.bones.isEmpty
              ? "Tap a joint, then the next: each makes a bone. Tap a bone's end to branch from it."
              : c.vectorBoneTie
                  ? "Tap a bone to pick it, then tap shapes to tie them to it (again to untie)."
                  : "Drag a joint or a bone to move it. Tie each shape to its nearest bone, then put any "
                      "wrong ones right by hand: lines show what each bone holds.",
          key: const ValueKey("vectorBoneRigTip")),
      CanvasTextButton(
        key: const ValueKey("vectorBoneEndChain"),
        label: "End the chain",
        icon: Icons.check,
        onPressed: c.vectorBonePending == null ? null : c.endBoneChain,
      ),
      CanvasTextButton(
        key: const ValueKey("vectorBoneTieNearest"),
        label: "Tie each shape to its nearest bone",
        icon: Icons.link,
        onPressed: e.bones.isEmpty ? null : () => c.tieShapesToNearestBones(),
      ),
      // Those tied by hand are left be by the button above; this ties them
      // all again.
      if ((e.shapes ?? const <VectorShape>[]).any((s) => s.boneByHand))
        CanvasTextButton(
          key: const ValueKey("vectorBoneTieAll"),
          label: "Tie all again, mine too",
          icon: Icons.link_off,
          onPressed: () => c.tieShapesToNearestBones(all: true),
        ),
      CanvasToggle(
        key: const ValueKey("vectorBoneTie"),
        label: "Tie by tapping",
        value: c.vectorBoneTie,
        onChanged: (v) => c.vectorBoneTie = v,
      ),
      // The layers picked in Layers, tied to a bone chosen by name.
      if (e.bones.isNotEmpty && c.vectorPickedRows.isNotEmpty)
        Builder(builder: (context) {
          var rows = c.vectorPickedRows;
          var bones = {for (var s in rows) e.shapes![s].bone};
          var known = {for (var b in e.bones) b.id};
          String? now = bones.length == 1 && (bones.first.isEmpty || known.contains(bones.first)) ? bones.first : null;
          return CanvasDropdown<String?>(
            key: const ValueKey("vectorBoneOfPicked"),
            label: rows.length == 1 ? "Picked layer goes with" : "Picked layers go with",
            value: now,
            width: 150,
            options: [
              if (now == null) (null, "Mixed"),
              ("", "No bone"),
              for (var (i, b) in e.bones.indexed) (b.id, b.name.isEmpty ? "Bone ${i + 1}" : b.name),
            ],
            onChanged: (v) {
              if (v != null) c.tieRowsToBone(rows, v);
            },
          );
        }),
      if (picked != null) ...[
        CanvasTextField(
          key: ValueKey("vectorBoneName-${picked.id}"),
          label: "Bone",
          value: picked.name,
          onChanged: (v) =>
              c.setBone(picked.id, (b) => b.copyWith(name: v.trim())),
        ),
        if (picked.parent.isNotEmpty)
          CanvasToggle(
            key: const ValueKey("vectorBoneSmooth"),
            label: "Bend smoothly at its joint",
            value: picked.smooth,
            onChanged: (v) => c.setBone(picked.id, (b) => b.copyWith(smooth: v)),
          ),
        CanvasToggle(
          key: const ValueKey("vectorBoneLimited"),
          label: "Limit its bend",
          value: picked.limited,
          onChanged: (v) => c.setBone(
              picked.id,
              (b) => v
                  ? b.copyWith(minTurn: -90, maxTurn: 90)
                  : b.copyWith(clearLimits: true)),
        ),
        if (picked.limited) ...[
          CanvasNumberField(
            key: const ValueKey("vectorBoneMin"),
            label: "Back to",
            value: picked.minTurn ?? -180,
            min: -180,
            max: 0,
            decimals: 0,
            width: 56,
            onChanged: (v) =>
                c.setBone(picked.id, (b) => b.copyWith(minTurn: v)),
          ),
          CanvasNumberField(
            key: const ValueKey("vectorBoneMax"),
            label: "On to",
            value: picked.maxTurn ?? 180,
            min: 0,
            max: 180,
            decimals: 0,
            width: 56,
            onChanged: (v) =>
                c.setBone(picked.id, (b) => b.copyWith(maxTurn: v)),
          ),
        ],
        CanvasTextButton(
          key: const ValueKey("vectorBoneDelete"),
          label: "Delete ${picked.name.isEmpty ? "the bone" : picked.name}",
          icon: Icons.delete_outline,
          onPressed: () => c.deleteBone(picked.id),
        ),
      ],
    ] else ...[
      const CanvasStatus(
          "Drag a bone to turn it. Drag a hand or foot to reach: the joint above bends. Drag the first bone "
          "to move it all, pinned feet kept down.",
          key: ValueKey("vectorBonePoseTip")),
      if (e.bones.any((b) => b.parent.isNotEmpty))
        CanvasToggle(
          key: const ValueKey("vectorBoneSmoothAll"),
          label: "Bend smoothly at every joint",
          value: e.bones.where((b) => b.parent.isNotEmpty).every((b) => b.smooth),
          onChanged: c.setBonesSmooth,
        ),
      // The picked limb's own bend: the joint above the bone picked.
      if (picked != null && e.bones.any((b) => b.id == picked.parent))
        CanvasToggle(
          key: const ValueKey("vectorBoneFlip"),
          label: "Bend ${picked.name.isEmpty ? "this limb" : picked.name} the other way",
          value: picked.flip,
          onChanged: (v) => c.vectorBoneFlip = v,
        ),
      if (picked != null)
        CanvasToggle(
          key: const ValueKey("vectorBonePin"),
          label:
              "Pin ${picked.name.isEmpty ? "its end" : "${picked.name}'s end"}",
          value: e.pins.contains(picked.id),
          onChanged: (_) => c.toggleBonePin(picked.id),
        ),
      CanvasTextButton(
        key: const ValueKey("vectorBoneReset"),
        label: "Back to rest",
        icon: Icons.restart_alt,
        onPressed: e.pose.isRest ? null : c.resetBonePose,
      ),
      CanvasTextButton(
        key: const ValueKey("vectorBoneKeepPose"),
        label: "Keep this pose",
        icon: Icons.bookmark_add_outlined,
        onPressed: e.pose.isRest
            ? null
            : () => c.keepBonePose("Pose ${e.poses.length + 1}"),
      ),
      for (var name in e.poses.keys)
        CanvasTextButton(
          key: ValueKey("vectorBoneUsePose-$name"),
          label: name,
          icon: Icons.accessibility_new,
          onPressed: () => c.useBonePose(name),
        ),
      if (c.spriteFrameEditing != null)
        CanvasTextButton(
          key: const ValueKey("vectorBonePoseFrame"),
          label: "Make it the next frame",
          icon: Icons.add_photo_alternate_outlined,
          primary: true,
          onPressed: e.pose.isRest ? null : () => c.poseToNewFrame(),
        )
      else
        CanvasTextButton(
          key: const ValueKey("vectorBoneBake"),
          label: "Keep the drawing posed",
          icon: Icons.check,
          onPressed: e.pose.isRest ? null : c.bakeBonePose,
        ),
    ],
  ];
}
