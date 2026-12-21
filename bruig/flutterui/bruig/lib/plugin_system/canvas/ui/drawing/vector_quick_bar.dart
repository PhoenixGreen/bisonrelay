import 'package:bruig/components/color_picker.dart';
import 'package:bruig/components/paint_spec.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/model/vector_groups.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_editing.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_tool_hint.dart';
import 'package:bruig/theming_system/theme_manager.dart';
import 'package:flutter/material.dart';

// vector_quick_bar.dart is a row over the canvas while a drawing is open --
// a sprite's frame or any drawing -- with the tools most drawn with and what
// the one in hand needs most: the pencil's colours and size, the eraser's
// size, a shape's colours, Delete for what is picked. On a pen display the
// settings panel is a reach away from the drawing, so these are where the
// pen already is. Undo and redo are the band's. Each sets what the
// settings panel sets; the panel keeps the rest.

/// _tools are the tools on the bar, in the order they are reached for.
const _tools = [
  VectorTool.select,
  VectorTool.selectShapes,
  VectorTool.pen,
  VectorTool.pencil,
  VectorTool.eraser,
  VectorTool.shapes,
  VectorTool.bones,
];

/// VectorQuickTools is the tools and quick settings for the drawing being
/// edited, laid in a line inside the bar over the canvas (VectorToolHint,
/// or SpriteFrameEditBar for a sprite's frame): one bar, not two, so the
/// eye stays in one place over the canvas.
/// Scrolls sideways where the bar is short of room. Nothing when no
/// drawing is edited. Rebuilt by the bar, which listens to the controller.
class VectorQuickTools extends StatelessWidget {
  final CanvasController controller;
  const VectorQuickTools({required this.controller, super.key});

  @override
  Widget build(BuildContext context) {
    var e = controller.editingVector;
    if (e == null) return const SizedBox.shrink();
    var theme = ThemeNotifier.of(context);
    var tool = controller.vectorTool;
    var settings = _settings(context, e, tool);
    return SingleChildScrollView(
      key: const ValueKey("vectorQuickBar"),
      scrollDirection: Axis.horizontal,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (var t in _tools)
          _ToolButton(
            key: ValueKey("vectorQuickTool-${t.name}"),
            tool: t,
            on: tool == t,
            onTap: () => controller.vectorTool = t,
          ),
        if (settings.isNotEmpty) ...[
          Container(
            width: 1,
            height: 22,
            margin: const EdgeInsets.symmetric(horizontal: 8),
            color: theme.colors.outlineVariant,
          ),
          for (var (i, w) in settings.indexed) ...[
            if (i > 0) const SizedBox(width: 6),
            w,
          ],
        ],
      ]),
    );
  }

  /// _settings is what the tool in hand most needs.
  List<Widget> _settings(
      BuildContext context, VectorElement e, VectorTool tool) {
    var c = controller;
    switch (tool) {
      case VectorTool.pencil:
        var brush = c.vectorBrush;
        var line = brush.line || !brush.fill;
        return [
          if (line)
            _Swatch(
                key: const ValueKey("vectorQuickPencilLine"),
                tip: "Line colour",
                color: c.vectorPencilColour,
                onChanged: (v) => c.vectorPencilColour = v),
          // A line, a fill, or both, never neither, as the panel has it.
          _Toggle(
            key: const ValueKey("vectorQuickPencilFill"),
            icon: Icons.format_color_fill,
            tip: brush.fill
                ? "Filling the strokes: tap for lines only"
                : "Fill the strokes",
            on: brush.fill,
            onTap: () => c.vectorBrush = brush.copyWith(
                fill: !brush.fill, line: brush.fill ? true : brush.line),
          ),
          if (brush.fill)
            _Swatch(
                key: const ValueKey("vectorQuickPencilFillColour"),
                tip: "Fill colour",
                color: c.vectorPencilFill,
                onChanged: (v) => c.vectorPencilFill = v),
          _Step(
            key: const ValueKey("vectorQuickPencilSize"),
            label: "Size",
            value: brush.size,
            min: 0.5,
            max: 400,
            step: brush.size < 4 ? 0.5 : (brush.size < 20 ? 1 : 5),
            onChanged: (v) => c.vectorBrush = brush.copyWith(size: v),
          ),
          _Step(
            key: const ValueKey("vectorQuickPencilOpacity"),
            label: "Strength",
            value: brush.opacity * 100,
            min: 5,
            max: 100,
            step: 5,
            suffix: "%",
            onChanged: (v) => c.vectorBrush = brush.copyWith(opacity: v / 100),
          ),
        ];
      case VectorTool.eraser:
        return [
          _Toggle(
            key: const ValueKey("vectorQuickEraseWhole"),
            icon: Icons.timeline,
            tip: c.vectorEraseWhole
                ? "Taking whole lines: tap to rub out"
                : "Take whole lines",
            on: c.vectorEraseWhole,
            onTap: () => c.vectorEraseWhole = !c.vectorEraseWhole,
          ),
          _Step(
            key: const ValueKey("vectorQuickEraseSize"),
            label: "Size",
            value: c.vectorEraseSize,
            min: 1,
            max: 400,
            step: c.vectorEraseSize < 20 ? 1 : 5,
            onChanged: (v) => c.vectorEraseSize = v,
          ),
        ];
      case VectorTool.shapes:
        return [
          _Swatch(
              key: const ValueKey("vectorQuickShapeFill"),
              tip: "Fill colour",
              color: c.vectorShapeFill ?? const Color(0x00000000),
              onChanged: (v) => c.vectorShapeFill = v),
          _Swatch(
              key: const ValueKey("vectorQuickShapeLine"),
              tip: "Line colour",
              color: c.vectorShapeLine ?? const Color(0x00000000),
              onChanged: (v) => c.vectorShapeLine = v),
          _Step(
            key: const ValueKey("vectorQuickShapeWidth"),
            label: "Line",
            value: c.vectorShapeWidth,
            min: 0,
            max: 100,
            step: 1,
            onChanged: (v) => c.vectorShapeWidth = v,
          ),
        ];
      case VectorTool.pen || VectorTool.select || VectorTool.selectShapes:
        var shapes = e.shapes ?? const <VectorShape>[];
        var at = c.vectorPenShape >= 0 ? c.vectorPenShape : c.vectorShape;
        var shape =
            at >= 0 && at < shapes.length ? shapes[groupOf(e, at)] : null;
        var picked = c.vectorPicks.isNotEmpty ||
            c.vectorItems.isNotEmpty ||
            (shape != null && tool != VectorTool.pen);
        void set(VectorShape Function(VectorShape s) edit) {
          var now = c.editingVector;
          var i = groupOf(e, at);
          var s = now?.shapes?.elementAtOrNull(i);
          if (now == null || s == null) return;
          c.replaceElement(now.withShape(i, edit(s)));
        }

        return [
          // The shape being drawn, or the one picked: its own colours.
          if (shape != null) ...[
            _Swatch(
                key: const ValueKey("vectorQuickShapeOwnLine"),
                tip: "This shape's line",
                color: shape.stroke ?? const Color(0x00000000),
                onChanged: (v) => set((s) => s.copyWith(stroke: v))),
            _Swatch(
                key: const ValueKey("vectorQuickShapeOwnFill"),
                tip: "This shape's fill",
                color: shape.fill ?? const Color(0x00000000),
                onChanged: (v) => set((s) => s.copyWith(fill: v))),
            _Step(
              key: const ValueKey("vectorQuickShapeOwnWidth"),
              label: "Line",
              value: shape.strokeWidth,
              min: 0,
              max: 200,
              step: shape.strokeWidth < 4 ? 0.5 : 1,
              onChanged: (v) => set((s) => s.copyWith(strokeWidth: v)),
            ),
          ],
          // Several shapes picked at once, without Shift (merged in Layers).
          if (tool == VectorTool.selectShapes) ...[
            _Toggle(
              key: const ValueKey("vectorQuickPickSeveral"),
              icon: Icons.library_add_check_outlined,
              tip: c.vectorPickSeveral ? "Picking several: each tap adds or takes one" : "Pick several",
              on: c.vectorPickSeveral,
              onTap: () => c.vectorPickSeveral = !c.vectorPickSeveral,
            ),
          ],
          if (tool != VectorTool.pen)
            _Button(
              key: const ValueKey("vectorQuickDelete"),
              icon: Icons.delete_outline,
              label: "Delete",
              onTap: picked ? () => c.deleteVectorPoint() : null,
            ),
        ];
      case VectorTool.bones:
        var picked = e.bones.where((b) => b.id == c.vectorBonePicked).firstOrNull;
        return [
          _Toggle(
            key: const ValueKey("vectorQuickBoneRig"),
            icon: Icons.construction,
            tip: "Rig: build the skeleton",
            on: c.vectorBoneRig,
            onTap: () => c.vectorBoneRig = true,
          ),
          _Toggle(
            key: const ValueKey("vectorQuickBonePaint"),
            icon: Icons.brush,
            tip: "Paint: how hard the picked bone pulls each point",
            on: c.vectorBonePaint,
            onTap: () => c.vectorBonePaint = true,
          ),
          _Toggle(
            key: const ValueKey("vectorQuickBonePose"),
            icon: Icons.directions_walk,
            tip: "Pose: move it",
            on: !c.vectorBoneRig && !c.vectorBonePaint,
            onTap: () => c.vectorBoneRig = false,
          ),
          if (c.vectorBonePaint) ...[
            _Toggle(
              key: const ValueKey("vectorQuickBoneErase"),
              icon: Icons.remove_circle_outline,
              tip: c.vectorBoneBrushErase ? "Taking the pull away" : "Take the pull away",
              on: c.vectorBoneBrushErase,
              onTap: () => c.vectorBoneBrushErase = !c.vectorBoneBrushErase,
            ),
          ] else if (c.vectorBoneRig) ...[
            _Toggle(
              key: const ValueKey("vectorQuickBoneTie"),
              icon: Icons.link,
              tip: c.vectorBoneTie ? "Tying: tap shapes to tie them to the bone picked" : "Tie shapes to the bone picked",
              on: c.vectorBoneTie,
              onTap: () => c.vectorBoneTie = !c.vectorBoneTie,
            ),
            _Button(
              key: const ValueKey("vectorQuickBoneEnd"),
              icon: Icons.check,
              label: "End chain",
              onTap: c.vectorBonePending == null ? null : c.endBoneChain,
            ),
            _Button(
              key: const ValueKey("vectorQuickBoneNearest"),
              icon: Icons.hub_outlined,
              label: "Tie to nearest",
              onTap: e.bones.isEmpty ? null : () => c.tieShapesToNearestBones(),
            ),
            _Button(
              key: const ValueKey("vectorQuickBoneDelete"),
              icon: Icons.delete_outline,
              label: "Delete bone",
              onTap: picked == null ? null : () => c.deleteBone(picked.id),
            ),
          ] else ...[
            // The picked limb's own bend: shown with a limb's lower bone picked.
            if (picked != null && e.bones.any((b) => b.id == picked.parent))
              _Toggle(
                key: const ValueKey("vectorQuickBoneFlip"),
                icon: Icons.flip,
                tip: "Bend ${picked.name.isEmpty ? "this limb" : picked.name} the other way",
                on: picked.flip,
                onTap: () => c.vectorBoneFlip = !picked.flip,
              ),
            _Toggle(
              key: const ValueKey("vectorQuickBonePin"),
              icon: Icons.push_pin_outlined,
              tip: picked == null ? "Pick a bone to pin its end" : "Pin its end where it is",
              on: picked != null && e.pins.contains(picked.id),
              onTap: () {
                if (picked != null) c.toggleBonePin(picked.id);
              },
            ),
            _Button(
              key: const ValueKey("vectorQuickBoneReset"),
              icon: Icons.restart_alt,
              label: "Rest",
              onTap: e.pose.isRest ? null : c.resetBonePose,
            ),
            _Button(
              key: const ValueKey("vectorQuickBoneKeep"),
              icon: Icons.bookmark_add_outlined,
              label: "Keep pose",
              onTap: e.pose.isRest ? null : () => c.keepBonePose("Pose ${e.poses.length + 1}"),
            ),
            if (c.spriteFrameEditing != null)
              _Button(
                key: const ValueKey("vectorQuickBoneFrame"),
                icon: Icons.add_photo_alternate_outlined,
                label: "Next frame",
                onTap: e.pose.isRest ? null : () => c.poseToNewFrame(),
              ),
          ],
        ];
      default:
        return const [];
    }
  }
}

class _ToolButton extends StatelessWidget {
  final VectorTool tool;
  final bool on;
  final VoidCallback onTap;
  const _ToolButton(
      {required this.tool, required this.on, required this.onTap, super.key});

  @override
  Widget build(BuildContext context) {
    var theme = ThemeNotifier.of(context);
    var label = tool == VectorTool.shapes ? "Shape maker" : tool.label;
    return CanvasTip(
      message: tool.key == null ? label : "$label (${tool.key})",
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          width: 32,
          height: 28,
          margin: const EdgeInsets.symmetric(horizontal: 1),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: on ? theme.colors.primary.withValues(alpha: 0.22) : null,
            border: on ? Border.all(color: theme.colors.primary) : null,
          ),
          child: Icon(vectorToolIcon(tool),
              size: 17,
              color: on ? theme.colors.primary : theme.colors.onSurface),
        ),
      ),
    );
  }
}

/// _Swatch is a colour, tapped to pick another in the theme editor's
/// picker; checks behind it show a colour see-through.
class _Swatch extends StatelessWidget {
  final String tip;
  final Color color;
  final ValueChanged<Color> onChanged;
  const _Swatch(
      {required this.tip,
      required this.color,
      required this.onChanged,
      super.key});

  @override
  Widget build(BuildContext context) {
    var theme = ThemeNotifier.of(context);
    return CanvasTip(
      message: tip,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () async {
          var picked = await pickPaint(context,
              initial: PaintSpec(color), allowAlpha: true, fades: false);
          if (picked != null && picked.color != color) onChanged(picked.color);
        },
        child: Container(
          width: 28,
          height: 28,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: theme.colors.outlineVariant),
          ),
          child: ClipOval(
            child: CustomPaint(painter: _SwatchPainter(color)),
          ),
        ),
      ),
    );
  }
}

class _SwatchPainter extends CustomPainter {
  final Color color;
  _SwatchPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    if (color.a < 1) {
      const cell = 5.0;
      canvas.drawRect(
          Offset.zero & size, Paint()..color = const Color(0xFFFFFFFF));
      var dark = Paint()..color = const Color(0xFFCCCCCC);
      for (var y = 0.0; y < size.height; y += cell) {
        for (var x = ((y / cell).floor().isOdd ? cell : 0.0);
            x < size.width;
            x += cell * 2) {
          canvas.drawRect(Rect.fromLTWH(x, y, cell, cell), dark);
        }
      }
    }
    canvas.drawRect(Offset.zero & size, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_SwatchPainter old) => old.color != color;
}

/// _Toggle is an icon, lit while on.
class _Toggle extends StatelessWidget {
  final IconData icon;
  final String tip;
  final bool on;
  final VoidCallback onTap;
  const _Toggle(
      {required this.icon,
      required this.tip,
      required this.on,
      required this.onTap,
      super.key});

  @override
  Widget build(BuildContext context) {
    var theme = ThemeNotifier.of(context);
    return CanvasTip(
      message: tip,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          width: 30,
          height: 28,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: on ? theme.colors.primary.withValues(alpha: 0.22) : null,
            border: Border.all(
                color: on ? theme.colors.primary : theme.colors.outlineVariant),
          ),
          child: Icon(icon,
              size: 16,
              color: on ? theme.colors.primary : theme.colors.onSurface),
        ),
      ),
    );
  }
}

/// _Button is a pressed action: an icon and its word; greyed with nothing
/// to do.
class _Button extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  const _Button(
      {required this.icon,
      required this.label,
      required this.onTap,
      super.key});

  @override
  Widget build(BuildContext context) {
    var theme = ThemeNotifier.of(context);
    var colour = onTap == null
        ? theme.colors.onSurface.withValues(alpha: 0.38)
        : theme.colors.onSurface;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: theme.colors.outlineVariant),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 15, color: colour),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(fontSize: 11.5, color: colour)),
        ]),
      ),
    );
  }
}

/// _Step is a number stepped down and up by [step]: big targets for a pen,
/// where a field to type in is a reach for the keyboard.
class _Step extends StatelessWidget {
  final String label;
  final double value, min, max, step;
  final String suffix;
  final ValueChanged<double> onChanged;
  const _Step({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.onChanged,
    this.suffix = "",
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    var theme = ThemeNotifier.of(context);
    var shown = value == value.roundToDouble()
        ? value.round().toString()
        : value.toStringAsFixed(1);
    Widget arrow(IconData icon, String which, double to) => InkWell(
          key: ValueKey("${(key as ValueKey?)?.value ?? label}-$which"),
          borderRadius: BorderRadius.circular(12),
          onTap: to == value ? null : () => onChanged(to),
          child: SizedBox(
              width: 24,
              height: 28,
              child: Icon(icon, size: 16, color: theme.colors.onSurface)),
        );
    double snap(double v) =>
        ((v / step).round() * step).clamp(min, max).toDouble();
    return Container(
      height: 28,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.colors.outlineVariant),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        arrow(Icons.remove, "down", snap(value - step)),
        Text("$label $shown$suffix",
            style: TextStyle(fontSize: 11.5, color: theme.colors.onSurface)),
        arrow(Icons.add, "up", snap(value + step)),
      ]),
    );
  }
}
