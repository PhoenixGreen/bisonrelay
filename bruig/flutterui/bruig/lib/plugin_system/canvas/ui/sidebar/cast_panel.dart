import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/element_reading.dart';
import 'package:bruig/plugin_system/canvas/model/element_preset.dart';
import 'package:bruig/plugin_system/canvas/model/elements/character3d_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
import 'package:bruig/plugin_system/canvas/storage/element_preset_store.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/sprite_settings.dart' show SpriteFrameThumb;
import 'package:bruig/plugin_system/canvas/ui/sound/element_sound.dart' show elementSoundKey;
import 'package:bruig/theming_system/theme_manager.dart';
import 'package:flutter/material.dart';

// cast_panel.dart is the Cast in the sidebar: the document's elements kept
// once (a game's hero), each with linked copies in its scenes. The picked
// element can be added, linking it and its copies in every other scene; a
// copy picked says what it is linked to, and can be let go. A member
// clicked places a copy on the canvas. See model/cast.dart.

/// CastPanel lists the Cast, a click placing a linked copy; the link above.
class CastPanel extends StatelessWidget {
  final CanvasController controller;
  const CastPanel({required this.controller, super.key});

  @override
  Widget build(BuildContext context) {
    // The characters saved from any canvas, read once.
    ElementPresetStore.instance.load();
    return ListenableBuilder(
        listenable: Listenable.merge([controller, ElementPresetStore.instance]),
        builder: (context, _) {
          var colors = ThemeNotifier.of(context).colors;
          var muted = TextStyle(fontSize: 12, color: colors.onSurfaceVariant);
          var picked = controller.selection.length == 1
              ? controller.document.elementById(controller.selection.single)
              : null;
          var member = picked == null ? null : controller.castOf(picked.id);
          return SingleChildScrollView(
            key: const ValueKey("castPanelScroll"),
            padding: const EdgeInsets.all(8),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (picked != null && member != null) ...[
                Text(
                    "${picked.name} is a copy of ${member.name} in the "
                    "Cast: its place, size and what it does here are "
                    "its own; the rest is every copy's.",
                    key: const ValueKey("castLinkedNote"),
                    style: muted),
                const SizedBox(height: 4),
                TextButton.icon(
                  key: const ValueKey("castUnlink"),
                  onPressed: () => controller.unlinkFromCast(picked.id),
                  icon: const Icon(Icons.link_off, size: 16),
                  label: const Text("Unlink this copy"),
                ),
              ] else if (picked != null)
                TextButton.icon(
                  key: const ValueKey("castAdd"),
                  onPressed: () => controller.addToCast(picked.id),
                  icon: const Icon(Icons.group_add_outlined, size: 16),
                  label: Text("Add ${picked.name} to the Cast"),
                )
              else
                Text(
                    "Pick an element -- a game's hero -- to add it to "
                    "the Cast: it and its copies in the other scenes "
                    "are linked, each keeping its own place and size.",
                    style: muted),
              const SizedBox(height: 8),
              if (controller.cast.isEmpty)
                Text("Nobody in the Cast yet.",
                    key: const ValueKey("castEmpty"), style: muted)
              else
                for (var m in controller.cast)
                  _CastRow(controller: controller, member: m),
              const SizedBox(height: 12),
              // Characters kept from canvas to canvas: saved here, brought
              // into another.
              Text("Your characters", style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: colors.onSurface)),
              if (picked case var p? when p is SpriteElement || p is Character3dElement)
                TextButton.icon(
                  key: const ValueKey("castSaveCharacter"),
                  onPressed: () => keepCharacter(controller, p),
                  icon: const Icon(Icons.bookmark_add_outlined, size: 16),
                  label: Text(keptNamed(p.name) == null
                      ? "Keep ${p.name} for other canvases"
                      : "Update ${p.name} kept for other canvases"),
                ),
              if (savedCharacters().isEmpty)
                Text("None kept yet: pick a character and keep it, to bring it into another canvas with its voice.",
                    key: const ValueKey("castNoCharacters"), style: muted)
              else
                for (var p in savedCharacters())
                  Row(key: ValueKey("castCharacter-${p.id}"), children: [
                    characterThumb(controller, elementFromJson({...p.element, "id": "kept-${p.id}"}),
                        Icons.person_pin_outlined, colors),
                    const SizedBox(width: 10),
                    Expanded(
                        child: Text(p.name,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, color: colors.onSurface))),
                    TextButton(
                      key: ValueKey("castBringIn-${p.id}"),
                      onPressed: () => controller.selectOnly(controller.bringInCharacter(p.element)),
                      child: const Text("Bring in"),
                    ),
                  ]),
            ]),
          );
        },
      );
  }
}

/// keptNamed is the character kept as [name], or null.
ElementPreset? keptNamed(String name) {
  var n = (name.isEmpty ? "Character" : name).trim().toLowerCase();
  return savedCharacters().where((p) => p.name.trim().toLowerCase() == n).firstOrNull;
}

/// keepCharacter keeps [e] (the Cast member it is a copy of, where it is
/// one) for other canvases, in place of one kept by its name before: with
/// the voice its own channel speaks with now, so the voice edited in its
/// Speech device is the voice it takes along.
Future<void> keepCharacter(CanvasController controller, CanvasElement e) async {
  var kept = castOf(controller, e);
  if (kept is SpriteElement) {
    for (var id in {e.id, kept.id}) {
      if (controller.speechOf(elementSoundKey(id)) case var spec?) {
        kept = (kept as SpriteElement).copyWith(voice: voiceTemplate(spec));
        break;
      }
    }
  }
  var name = e.name.isEmpty ? "Character" : e.name;
  if (keptNamed(name) case var old?) await ElementPresetStore.instance.remove(old);
  await ElementPresetStore.instance.save(name, kept);
}

/// characterThumb is a small picture of character [e] (a sprite: its first
/// frame, on the frame backdrop), or [icon] for anything else.
Widget characterThumb(CanvasController controller, CanvasElement? e, IconData icon, ColorScheme colors) {
  if (e is SpriteElement && e.hasFrames) {
    var first = (e.actionNamed(e.action) ?? e.actions.firstOrNull)?.framesFor(SpriteFacing.front).$1.firstOrNull ?? 0;
    return SizedBox(
      key: ValueKey("castThumb-${e.id}"),
      width: 40,
      height: 48,
      child: SpriteFrameThumb(controller: controller, sprite: e, index: first),
    );
  }
  return SizedBox(width: 40, height: 48, child: Icon(icon, size: 20, color: colors.onSurface));
}

/// savedCharacters are the sprites kept as presets: characters to bring in.
List<ElementPreset> savedCharacters() => [
      for (var p in ElementPresetStore.instance.presets)
        if (!p.builtIn && p.kind == ElementKind.sprite) p
    ];

/// castOf is [e] as it is kept: the member it is a copy of, where it is one.
CanvasElement castOf(CanvasController controller, CanvasElement e) => controller.castOf(e.id) ?? e;

/// _CastRow is one member: its name and how many copies it has, clicked to
/// place a copy, with a way to take it out of the Cast.
class _CastRow extends StatelessWidget {
  final CanvasController controller;
  final CanvasElement member;
  const _CastRow({required this.controller, required this.member});

  @override
  Widget build(BuildContext context) {
    var colors = ThemeNotifier.of(context).colors;
    var copies = controller.castCopiesOf(member.id);
    return InkWell(
      key: ValueKey("castMember-${member.id}"),
      onTap: () => controller.placeFromCast(member.id),
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Row(children: [
          characterThumb(controller, member, Icons.person_outline, colors),
          const SizedBox(width: 8),
          Expanded(
            child: Text(member.name,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: colors.onSurface)),
          ),
          Text(copies == 1 ? "1 copy" : "$copies copies",
              style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant)),
          IconButton(
            key: ValueKey("castRemove-${member.id}"),
            tooltip: "Take out of the Cast: every copy kept, as it is",
            visualDensity: VisualDensity.compact,
            iconSize: 16,
            onPressed: () => controller.removeFromCast(member.id),
            icon: const Icon(Icons.close),
          ),
        ]),
      ),
    );
  }
}
