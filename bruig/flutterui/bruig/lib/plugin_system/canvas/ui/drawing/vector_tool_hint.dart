import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_editing.dart';
import 'package:bruig/theming_system/theme_manager.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_quick_bar.dart';
import 'package:flutter/material.dart';

// vector_tool_hint.dart is the pill over the canvas while a drawing is edited,
// like a picture's (see image_tool_hint.dart): the tool in hand, what to do
// with it, and the way back to the points tool or out of the drawing.

/// vectorToolIcon is each drawing tool's icon, on its tile and over the canvas.
IconData vectorToolIcon(VectorTool tool) => switch (tool) {
      VectorTool.select => Icons.near_me_outlined,
      VectorTool.selectShapes => Icons.near_me,
      VectorTool.pen => Icons.draw_outlined,
      VectorTool.scale => Icons.open_in_full,
      VectorTool.tint => Icons.brush_outlined,
      VectorTool.shadow => Icons.dark_mode_outlined,
      VectorTool.highlight => Icons.light_mode_outlined,
      VectorTool.boolean => Icons.join_inner,
      VectorTool.align => Icons.align_horizontal_center,
      VectorTool.corner => Icons.rounded_corner,
      VectorTool.pencil => Icons.edit,
      VectorTool.eraser => Icons.cleaning_services_outlined,
      VectorTool.shapes => Icons.category_outlined,
      VectorTool.knife => Icons.content_cut,
      VectorTool.bones => Icons.accessibility_new,
      VectorTool.text => Icons.text_fields,
    };

/// vectorToolLine is what to do with [tool], in a line.
String vectorToolLine(VectorTool tool) => switch (tool) {
      VectorTool.select => "Click a shape or a point · drag a box round points",
      VectorTool.selectShapes => "Click shapes to pick them · Shift adds",
      VectorTool.pen => "Click to put points down · drag to curve",
      VectorTool.scale => "Drag right to thicken the line, left to thin it",
      VectorTool.tint =>
        "Paint over the drawing to tint it -- only the shapes picked, if any · Alt rubs off",
      VectorTool.shadow =>
        "Paint shadow over a shape, in its own colour darker -- only the shapes picked, if any",
      VectorTool.highlight =>
        "Paint light over a shape, in its own colour lighter -- only the shapes picked, if any",
      VectorTool.boolean => "Pick shapes, then combine them",
      VectorTool.align => "Line up what the last select tool picked",
      VectorTool.corner => "Click a point to round or cut its corner",
      VectorTool.pencil =>
        "Draw freehand · on a picked shape, in its colour, it adds to it",
      VectorTool.eraser =>
        "Rub out what the eraser goes over -- only the shapes picked, if any",
      VectorTool.shapes => "Drag a shape out · a click puts one down",
      VectorTool.knife => "Draw a line through a shape to cut it",
      VectorTool.bones => "Rig: tap joint to joint for bones · Pose: drag a bone, or a hand or foot",
      VectorTool.text => "Click to start text, or click text to type into it",
    };

/// VectorToolHint is the pill over the canvas while a drawing is edited.
class VectorToolHint extends StatelessWidget {
  final CanvasController controller;
  const VectorToolHint({required this.controller, super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          if (controller.editingVector == null || controller.playing) {
            return const SizedBox.shrink();
          }
          // A sprite's frame open on the canvas: its own bar says the tool
          // too, on one line (SpriteFrameEditBar).
          var f0 = controller.spriteFrameEditing;
          if (f0 != null && f0.vector == controller.editingVector?.id) {
            return const SizedBox.shrink();
          }
          var theme = ThemeNotifier.of(context);
          var tool = controller.vectorTool;
          var muted = theme.colors.onSurfaceVariant;
          var points = tool == VectorTool.select;
          return Container(
            key: const ValueKey("vectorToolHint"),
            padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
            decoration: BoxDecoration(
              color: theme.colors.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: theme.colors.outlineVariant),
              boxShadow: const [
                BoxShadow(
                    color: Color(0x55000000),
                    blurRadius: 14,
                    offset: Offset(0, 4)),
              ],
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              // The tools and what the one in hand needs, then what it does:
              // short of room, the words go first, then the tools scroll.
              Flexible(
                  flex: 5, child: VectorQuickTools(controller: controller)),
              const SizedBox(width: 8),
              Flexible(
                flex: 2,
                child: Text(vectorToolLine(tool),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: muted)),
              ),
              const SizedBox(width: 8),
              // Escape steps back the same way: the tool first, then out.
              _Pill(
                key: const ValueKey("vectorToolDone"),
                label: points ? "Done · Esc" : "Done",
                onTap: () => controller.editVector(null),
              ),
            ]),
          );
        },
      );
}

class _Pill extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback onTap;

  /// primary is the one to press: filled with the accent.
  final bool primary;
  const _Pill(
      {required this.label,
      required this.onTap,
      this.icon,
      this.primary = false,
      super.key});

  @override
  Widget build(BuildContext context) {
    var theme = ThemeNotifier.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            color: primary ? theme.colors.primary : null,
            border: Border.all(
                color: primary
                    ? theme.colors.primary
                    : theme.colors.outlineVariant),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[
              Icon(icon,
                  size: 14,
                  color: primary
                      ? theme.colors.onPrimary
                      : theme.colors.onSurface),
              const SizedBox(width: 5),
            ],
            Text(label,
                style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: primary ? FontWeight.w600 : null,
                    color: primary
                        ? theme.colors.onPrimary
                        : theme.colors.onSurface)),
          ]),
        ),
      ),
    );
  }
}

/// SpriteFrameEditBar is over the canvas while a sprite's frame is open on
/// it (CanvasController.editSpriteFrame): which frame, what to do with it,
/// and the way out -- saved, or let go.
class SpriteFrameEditBar extends StatelessWidget {
  final CanvasController controller;
  const SpriteFrameEditBar({required this.controller, super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          var f = controller.spriteFrameEditing;
          if (f == null || controller.playing) return const SizedBox.shrink();
          var theme = ThemeNotifier.of(context);
          var sprite = controller.document.elementById(f.sprite);
          var name = sprite == null || sprite.name.isEmpty
              ? "the sprite"
              : sprite.name;
          var layer = f.part != f.sprite;
          var partName = layer && sprite is SpriteElement
              ? sprite.layerById(f.part)?.name ?? "layer"
              : "";
          var drawing = controller.editingVector?.id == f.vector;
          // Every frame open, in frame order, and where this one is in it.
          var open = controller.spriteFrameEditsOpen;
          var order = [...open]..sort((a, b) => a.frame.compareTo(b.frame));
          var at = order.indexWhere((o) => o.vector == f.vector);
          var line = layer && !drawing
              ? "Drag to move, corners to size, the handle to turn"
              : vectorToolLine(controller.vectorTool);
          return Container(
            key: const ValueKey("spriteFrameEditBar"),
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.fromLTRB(12, 5, 6, 5),
            decoration: BoxDecoration(
              color: theme.colors.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: theme.colors.primary),
              boxShadow: const [
                BoxShadow(
                    color: Color(0x55000000),
                    blurRadius: 14,
                    offset: Offset(0, 4))
              ],
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              // What is open, then (drawing) the tools and what the one in
              // hand needs: one bar, not two (the owner). Short of room, the
              // words shorten and the tools scroll; the buttons keep their
              // size.
              Icon(drawing ? Icons.edit : Icons.open_with,
                  size: 16, color: theme.colors.primary),
              const SizedBox(width: 6),
              // As much as the name needs, up to a cap: a share kept for it
              // that it did not use was room the tools went without.
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: drawing ? 150 : 260),
                child: Text(
                    "$name${layer ? " · $partName" : ""} · ${f.fresh ? "new frame" : "frame"} ${f.frame + 1}",
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: theme.colors.onSurface)),
              ),
              const SizedBox(width: 8),
              // Several frames open together: which of them, and the way to
              // the one before or after (a tap on one on the canvas too).
              if (open.length > 1) ...[
                _Step(
                  key: const ValueKey("spriteFrameEditPrev"),
                  icon: Icons.chevron_left,
                  onTap: () => controller.switchSpriteFrameEdit(order[(at - 1 + order.length) % order.length].vector),
                ),
                Text("${at + 1} of ${order.length}",
                    style: TextStyle(fontSize: 11.5, color: theme.colors.onSurfaceVariant)),
                _Step(
                  key: const ValueKey("spriteFrameEditNext"),
                  icon: Icons.chevron_right,
                  onTap: () => controller.switchSpriteFrameEdit(order[(at + 1) % order.length].vector),
                ),
                const SizedBox(width: 6),
              ],
              if (drawing)
                Flexible(child: VectorQuickTools(controller: controller))
              else
                Flexible(
                  flex: 3,
                  child: Text(line,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 12, color: theme.colors.onSurfaceVariant)),
                ),
              const SizedBox(width: 8),
              if (layer && !drawing) ...[
                _Pill(
                  key: const ValueKey("spriteFrameEditDraw"),
                  label: "Change the drawing",
                  icon: Icons.gesture,
                  onTap: () => controller.editVector(f.vector),
                ),
                const SizedBox(width: 6),
              ],
              _Pill(
                key: const ValueKey("spriteFrameEditCancel"),
                label: "Cancel",
                onTap: controller.cancelSpriteFrameEdit,
              ),
              const SizedBox(width: 6),
              _Pill(
                key: const ValueKey("spriteFrameEditSave"),
                label: open.length > 1 ? "Save frames" : "Save frame",
                icon: Icons.check,
                primary: true,
                onTap: controller.finishSpriteFrameEdit,
              ),
            ]),
          );
        },
      );
}

/// _Step is a small round arrow on the frame's bar.
class _Step extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _Step({required this.icon, required this.onTap, super.key});

  @override
  Widget build(BuildContext context) => InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(width: 26, height: 26, child: Icon(icon, size: 18, color: ThemeNotifier.of(context).colors.onSurface)),
      );
}
