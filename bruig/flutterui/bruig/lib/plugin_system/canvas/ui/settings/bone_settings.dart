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
    CanvasSegmented<bool>(
      key: const ValueKey("vectorBoneMode"),
      label: "Bones",
      value: c.vectorBoneRig,
      options: const [(true, "Rig"), (false, "Pose")],
      onChanged: (v) => c.vectorBoneRig = v,
    ),
    if (c.vectorBoneRig) ...[
      CanvasStatus(
          e.bones.isEmpty
              ? "Tap a joint, then the next: each makes a bone. Tap a bone's end to branch from it."
              : "Pick a bone, then tap shapes to tie them to it -- or tie each to its nearest.",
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
      if (picked != null) ...[
        CanvasTextField(
          key: ValueKey("vectorBoneName-${picked.id}"),
          label: "Bone",
          value: picked.name,
          onChanged: (v) =>
              c.setBone(picked.id, (b) => b.copyWith(name: v.trim())),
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
      CanvasToggle(
        key: const ValueKey("vectorBoneFlip"),
        label: "Bend the other way",
        value: c.vectorBoneFlip,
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
