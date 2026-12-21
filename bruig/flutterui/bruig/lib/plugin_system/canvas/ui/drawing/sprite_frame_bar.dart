import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_quick_bar.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_tool_hint.dart';
import 'package:bruig/theming_system/theme_manager.dart';
import 'package:flutter/material.dart';

// sprite_frame_bar.dart is the bar over the canvas while a sprite's frames
// are open on it to be drawn, beside the painting of a sprite's pixels
// (sprite_painting.dart): which frame, the way between frames open
// together, and the way out. A frame drawn as a drawing shows the drawing's
// own tools in it, so it borrows the drawing's hint pills and quick tools.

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
              // hand needs: one bar, not two, so the eye stays in one place
              // over the canvas. Short of room, the words shorten and the
              // tools scroll; the buttons keep their size.
              Icon(drawing ? Icons.edit : Icons.open_with,
                  size: 16, color: theme.colors.primary),
              const SizedBox(width: 6),
              // As much as the name needs, up to a cap: a share kept for it
              // and not used would be room the tools go without.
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
                  onTap: () => controller.switchSpriteFrameEdit(
                      order[(at - 1 + order.length) % order.length].vector),
                ),
                Text("${at + 1} of ${order.length}",
                    style: TextStyle(
                        fontSize: 11.5, color: theme.colors.onSurfaceVariant)),
                _Step(
                  key: const ValueKey("spriteFrameEditNext"),
                  icon: Icons.chevron_right,
                  onTap: () => controller.switchSpriteFrameEdit(
                      order[(at + 1) % order.length].vector),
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
                ToolHintPill(
                  key: const ValueKey("spriteFrameEditDraw"),
                  label: "Change the drawing",
                  icon: Icons.gesture,
                  onTap: () => controller.editVector(f.vector),
                ),
                const SizedBox(width: 6),
              ],
              ToolHintPill(
                key: const ValueKey("spriteFrameEditCancel"),
                label: "Cancel",
                onTap: controller.cancelSpriteFrameEdit,
              ),
              const SizedBox(width: 6),
              ToolHintPill(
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
        child: SizedBox(
            width: 26,
            height: 26,
            child: Icon(icon,
                size: 18, color: ThemeNotifier.of(context).colors.onSurface)),
      );
}
