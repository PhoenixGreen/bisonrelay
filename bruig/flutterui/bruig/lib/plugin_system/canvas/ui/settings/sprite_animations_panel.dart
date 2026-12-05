import 'dart:math' as math;

import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_parts.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/sprite_settings.dart' show SpriteFrameThumb, spriteActionNames;
import 'package:bruig/theming_system/theme_manager.dart';
import 'package:flutter/material.dart';

// sprite_animations_panel.dart is the Sprite panel's animations: a card for
// each (picked to show it, its name clicked to rename it, its ⋯ to copy or
// delete it) and a + card for a new one; under them the one picked, in a
// card of its own -- its frames (the frame picked above added with its +),
// its speed and loop, its blink -- and the sprite's facing.

/// SpriteAnimations is part [part]'s animations, written with [now] (a
/// step of its own) or [write] and [commit] (a stepper's run).
class SpriteAnimations extends StatefulWidget {
  final CanvasController controller;
  final SpriteElement part;
  final void Function(SpriteElement) now;
  final SettingsWrite write;
  final VoidCallback commit;

  /// body is whether [part] is the sprite itself: its facing is shown.
  final bool body;
  const SpriteAnimations(
      {required this.controller,
      required this.part,
      required this.now,
      required this.write,
      required this.commit,
      this.body = true,
      super.key});

  @override
  State<SpriteAnimations> createState() => _SpriteAnimationsState();
}

class _SpriteAnimationsState extends State<SpriteAnimations> {
  /// _renaming is whether the picked card's name is being typed.
  bool _renaming = false;
  final _name = TextEditingController();
  final _nameFocus = FocusNode();

  /// _strip is the frame picked in the animation's strip, by its place.
  int _strip = -1;

  SpriteElement get s => widget.part;
  CanvasController get c => widget.controller;
  Set<String> get _names => {for (var a in s.actions) a.name};
  SpriteFacing get _face => s.directions ? s.facing : SpriteFacing.front;

  @override
  void dispose() {
    _name.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  void _rename(SpriteAction action) {
    setState(() => _renaming = false);
    var name = _name.text.trim();
    if (name.isEmpty || name == action.name || _names.contains(name)) return;
    // Its cues follow it.
    widget.now(s.withAction(action.copyWith(name: name), replacing: action.name).copyWith(
        action: name,
        cues: [
          for (var c in s.cues) (frame: c.frame, action: c.action == action.name ? name : c.action, facing: c.facing)
        ]));
  }

  void _copy(SpriteAction action) {
    var name = "${action.name} copy";
    for (var n = 2; _names.contains(name); n++) {
      name = "${action.name} copy $n";
    }
    widget.now(s.withAction(action.copyWith(name: name)).copyWith(action: name));
  }

  void _delete(SpriteAction action) {
    var rest = [for (var a in s.actions) if (a.name != action.name) a];
    if (rest.isEmpty) return;
    widget.now(s.copyWith(
        actions: rest, action: rest.first.name, cues: [for (var c in s.cues) if (c.action != action.name) c]));
  }

  void _add(String n) {
    var name = n;
    if (n == "+") {
      var k = 1;
      while (_names.contains("Animation $k")) {
        k++;
      }
      name = "Animation $k";
    }
    widget.now(s.withAction(SpriteAction(name)).copyWith(action: name));
  }

  @override
  Widget build(BuildContext context) {
    var theme = ThemeNotifier.of(context);
    var action = s.actionNamed(s.action) ?? s.actions.firstOrNull;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      CanvasControlGroup(
        key: const ValueKey("spriteAnimationsGroup"),
        label: "Animations",
        help: "Each card is an animation. Click one to show it below; click "
            "its name to rename it, its ⋯ to copy or delete it. The + adds "
            "another.",
        children: [
          SizedBox(
            width: double.infinity,
            child: LayoutBuilder(builder: (context, room) {
              var cols = math.max(3, (room.maxWidth / 86).floor());
              var w = (room.maxWidth - (cols - 1) * 6) / cols;
              return Wrap(spacing: 6, runSpacing: 6, children: [
                for (var a in s.actions) _card(theme, a, a.name == action?.name, w),
                _plus(theme, w),
              ]);
            }),
          ),
        ],
      ),
      if (action != null) ...[
        const SizedBox(height: 12),
        _picked(theme, action),
      ],
      if (widget.body) ...[
        const SizedBox(height: 12),
        _facing(theme),
      ],
    ]);
  }

  /// _card is animation [a]'s card: its first frame and its name.
  Widget _card(ThemeNotifier theme, SpriteAction a, bool on, double w) {
    var first = a.framesFor(SpriteFacing.front).$1.firstOrNull;
    return SizedBox(
      width: w,
      child: Material(
        color: on ? theme.colors.secondaryContainer : theme.colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          key: ValueKey("spriteAnimCard-${a.name}"),
          borderRadius: BorderRadius.circular(10),
          onTap: () {
            if (!on) widget.now(s.copyWith(action: a.name));
            // Its frames picked in Frames too, ticked, to edit together
            // (Edit): the frames it plays, every way it faces. Pressed again,
            // picked again.
            if (s.drawsVectors) {
              widget.controller.pickSpriteFramesMany(s.id, {for (var list in a.frames.values) ...list});
            }
          },
          child: Container(
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: on ? theme.colors.primary : Colors.transparent, width: 1.5),
            ),
            child: Column(children: [
              Stack(children: [
                SizedBox(
                    height: w * 0.85,
                    width: double.infinity,
                    child: first == null ? null : SpriteFrameThumb(controller: c, sprite: s, index: first)),
                if (on)
                  Positioned(
                    top: 0,
                    right: 0,
                    child: PopupMenuButton<String>(
                      key: const ValueKey("spriteAnimMenu"),
                      padding: EdgeInsets.zero,
                      iconSize: 16,
                      icon: Icon(Icons.more_horiz, size: 16, color: theme.colors.onSurface),
                      onSelected: (v) => switch (v) {
                        "rename" => setState(() {
                            _name.text = a.name;
                            _renaming = true;
                            _nameFocus.requestFocus();
                          }),
                        "copy" => _copy(a),
                        _ => _delete(a),
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(key: ValueKey("animMenu-rename"), value: "rename", height: 32, child: Text("Rename")),
                        const PopupMenuItem(key: ValueKey("animMenu-copy"), value: "copy", height: 32, child: Text("Duplicate")),
                        PopupMenuItem(
                            key: const ValueKey("animMenu-delete"),
                            value: "delete",
                            height: 32,
                            enabled: s.actions.length > 1,
                            child: const Text("Delete")),
                      ],
                    ),
                  ),
              ]),
              const SizedBox(height: 3),
              // Its name: clicked, typed over where it is.
              if (on && _renaming)
                SizedBox(
                  height: 22,
                  child: TextField(
                    key: const ValueKey("spriteAnimName"),
                    controller: _name,
                    focusNode: _nameFocus,
                    autofocus: true,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11.5),
                    decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.zero, border: InputBorder.none),
                    onSubmitted: (_) => _rename(a),
                    onTapOutside: (_) => _rename(a),
                  ),
                )
              else
                GestureDetector(
                  key: ValueKey("spriteAnimLabel-${a.name}"),
                  onTap: on
                      ? () => setState(() {
                            _name.text = a.name;
                            _renaming = true;
                          })
                      : null,
                  child: Text(a.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                          decoration: on ? TextDecoration.underline : null,
                          decorationStyle: TextDecorationStyle.dotted)),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  /// _plus is the card that adds an animation: the usual names, or another.
  Widget _plus(ThemeNotifier theme, double w) => PopupMenuButton<String>(
        key: const ValueKey("spriteActionAdd"),
        tooltip: "",
        onSelected: _add,
        itemBuilder: (_) => [
          for (var n in spriteActionNames)
            if (!_names.contains(n)) PopupMenuItem(key: ValueKey("animAdd-$n"), value: n, height: 32, child: Text(n)),
          const PopupMenuDivider(),
          const PopupMenuItem(key: ValueKey("animAdd-+"), value: "+", height: 32, child: Text("Another, named later")),
        ],
        child: Container(
          width: w,
          height: w * 0.85 + 30,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: theme.colors.outlineVariant),
          ),
          child: Icon(Icons.add, size: 20, color: theme.colors.onSurfaceVariant),
        ),
      );

  /// _picked is the animation shown, in a card of its own: its frames,
  /// then how it plays.
  Widget _picked(ThemeNotifier theme, SpriteAction action) {
    var own = action.frames[_face] ?? const <int>[];
    var (shown, flipped) = action.framesFor(_face, mirrorSides: s.mirrorSides);
    var strip = _strip >= 0 && _strip < own.length ? _strip : -1;
    var picked = c.spriteFramePicked(s.id);
    void setFrames(List<int> list, {int pick = -1}) {
      setState(() => _strip = pick);
      widget.now(s.withAction(action.withFrames(_face, list)));
    }

    var tile = 46.0;
    return Container(
      key: const ValueKey("spriteActionGroup"),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: theme.colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.colors.outlineVariant),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text("Frames in ${action.name}",
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: theme.colors.onSurface)),
        const SizedBox(height: 8),
        if (s.directions)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: CanvasSegmented<SpriteFacing>(
              key: const ValueKey("spriteFacing"),
              options: [for (var f in SpriteFacing.values) (f, f.label)],
              value: s.facing,
              keyOf: (f) => "spriteFacing-${f.name}",
              onChanged: (f) => widget.now(s.copyWith(facing: f)),
            ),
          ),
        // Its frames, in order: the frame picked above added with +.
        SizedBox(
          height: tile * 1.2 + 4,
          child: ListView(
            key: const ValueKey("spriteFrames"),
            scrollDirection: Axis.horizontal,
            children: [
              if (own.isEmpty && shown.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Center(
                      child: Text(flipped ? "The other side, mirrored" : "The front's frames",
                          style: TextStyle(fontSize: 11.5, color: theme.colors.onSurfaceVariant))),
                ),
              for (var (k, i) in own.indexed)
                GestureDetector(
                  key: ValueKey("spriteFrame-$k"),
                  onTap: () => setState(() => _strip = k == strip ? -1 : k),
                  child: Container(
                    width: tile,
                    margin: const EdgeInsets.only(right: 4),
                    decoration: BoxDecoration(
                      color: theme.colors.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                          width: k == strip ? 2 : 1,
                          color: k == strip ? theme.colors.primary : theme.colors.outlineVariant),
                    ),
                    child: Column(children: [
                      Expanded(child: SpriteFrameThumb(controller: c, sprite: s, index: i)),
                      Text("${i + 1}", style: TextStyle(fontSize: 9.5, color: theme.colors.onSurfaceVariant)),
                    ]),
                  ),
                ),
              // The frame picked in Frames, put at the end.
              InkWell(
                key: const ValueKey("spriteFrameAddPicked"),
                borderRadius: BorderRadius.circular(6),
                onTap: picked >= 0 && picked < s.frameCount ? () => setFrames([...own, picked]) : null,
                child: Container(
                  width: tile,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: theme.colors.outlineVariant),
                  ),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(Icons.add,
                        size: 16,
                        color: picked >= 0 ? theme.colors.onSurface : theme.colors.onSurfaceVariant.withValues(alpha: 0.5)),
                    if (picked >= 0)
                      Text("${picked + 1}", style: TextStyle(fontSize: 9.5, color: theme.colors.onSurfaceVariant)),
                  ]),
                ),
              ),
            ],
          ),
        ),
        if (picked < 0 && own.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text("Pick a frame above, then + to add it.",
                style: TextStyle(fontSize: 11.5, color: theme.colors.onSurfaceVariant)),
          ),
        // The strip's frame picked: moved, played twice, or taken out.
        if (strip >= 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(spacing: 4, children: [
              CanvasIconButton(
                key: const ValueKey("spriteFrameEarlier"),
                icon: Icons.chevron_left,
                tooltip: "Earlier",
                onPressed: strip > 0
                    ? () => setFrames([...own]
                      ..removeAt(strip)
                      ..insert(strip - 1, own[strip]), pick: strip - 1)
                    : null,
              ),
              CanvasIconButton(
                key: const ValueKey("spriteFrameLater"),
                icon: Icons.chevron_right,
                tooltip: "Later",
                onPressed: strip < own.length - 1
                    ? () => setFrames([...own]
                      ..removeAt(strip)
                      ..insert(strip + 1, own[strip]), pick: strip + 1)
                    : null,
              ),
              CanvasIconButton(
                key: const ValueKey("spriteFrameCopy"),
                icon: Icons.copy_outlined,
                tooltip: "Play it twice",
                onPressed: () => setFrames([...own]..insert(strip + 1, own[strip]), pick: strip + 1),
              ),
              CanvasIconButton(
                key: const ValueKey("spriteFrameRemove"),
                icon: Icons.remove_circle_outline,
                tooltip: "Take it out of this animation",
                onPressed: () => setFrames([...own]..removeAt(strip)),
              ),
            ]),
          ),
        // A sheet's: a whole row of it at once.
        if (!s.drawsVectors && s.hasSheet)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: CanvasDropdown<int>(
              key: const ValueKey("spriteUseRow"),
              label: "Use a row",
              value: -1,
              options: [
                (-1, "Pick a row…"),
                if (s.rects.isEmpty)
                  for (var r = 0; r < s.rows; r++) (r, "Row ${r + 1}"),
                (-2, "Every frame"),
              ],
              onChanged: (r) {
                if (r == -1) return;
                setFrames(r == -2 ? [for (var i = 0; i < s.frameCount; i++) i] : s.row(r));
              },
            ),
          ),
        const SizedBox(height: 12),
        Divider(height: 1, color: theme.colors.outlineVariant),
        const SizedBox(height: 12),
        panelRow([
          (
            CanvasStepper(
              key: const ValueKey("spriteFps"),
              label: "Speed",
              value: action.fps,
              min: 1,
              max: 30,
              step: 1,
              suffix: " fps",
              defaultValue: 8,
              onChanged: (v) => widget.write(s.withAction(action.copyWith(fps: v))),
              onCommit: widget.commit,
            ),
            flex: 1,
            width: null,
            min: 120
          ),
          (
            CanvasToggle(
              key: const ValueKey("spriteLoop"),
              label: "Loop",
              value: action.loop,
              onChanged: (v) => widget.now(s.withAction(action.copyWith(loop: v))),
            ),
            flex: 1,
            width: null,
            min: 90
          ),
        ]),
        const SizedBox(height: 10),
        panelRow([
          (
            CanvasDropdown<int>(
              key: const ValueKey("spriteBlink"),
              label: "Blink",
              value: action.blink.isEmpty ? -1 : action.blink.first,
              options: [
                (-1, "None"),
                for (var i = 0; i < s.frameCount; i++) (i, "Frame ${i + 1}"),
              ],
              onChanged: (i) => widget.now(s.withAction(action.copyWith(blink: i < 0 ? const [] : [i]))),
            ),
            flex: 1,
            width: null,
            min: 110
          ),
          if (action.blink.isNotEmpty)
            (
              CanvasStepper(
                key: const ValueKey("spriteBlinkEvery"),
                label: "About every",
                value: action.blinkEvery,
                min: 1,
                max: 20,
                step: 0.5,
                suffix: " s",
                defaultValue: 4,
                onChanged: (v) => widget.write(s.withAction(action.copyWith(blinkEvery: v))),
                onCommit: widget.commit,
              ),
              flex: 1,
              width: null,
              min: 120
            ),
        ]),
      ]),
    );
  }

  /// _facing is which way the sprite faces, and how it turns.
  Widget _facing(ThemeNotifier theme) => CanvasControlGroup(
        key: const ValueKey("spriteFacingGroup"),
        label: "Facing",
        help: "With frames for each way it faces, each animation has frames of "
            "its own for front, back and the sides (pick which above its "
            "frames); a side left empty is the other mirrored.",
        children: [
          CanvasToggle(
            key: const ValueKey("spriteDirections"),
            label: "Frames for each way it faces",
            value: s.directions,
            onChanged: (v) => widget.now(s.copyWith(directions: v)),
          ),
          if (s.directions)
            CanvasToggle(
              key: const ValueKey("spriteMirror"),
              label: "Mirror an empty side",
              value: s.mirrorSides,
              onChanged: (v) => widget.now(s.copyWith(mirrorSides: v)),
            ),
          CanvasToggle(
            key: const ValueKey("spriteFaceTravel"),
            label: "Turns to face where it goes",
            value: s.faceTravel,
            onChanged: (v) => widget.now(s.copyWith(faceTravel: v)),
          ),
          if (s.faceTravel || !s.directions)
            CanvasSegmented<bool>(
              key: const ValueKey("spriteDrawnLeft"),
              label: "Drawn facing",
              options: const [(true, "Left"), (false, "Right")],
              value: s.drawnLeft,
              keyOf: (v) => v ? "spriteDrawnLeft-left" : "spriteDrawnLeft-right",
              onChanged: (v) => widget.now(s.copyWith(drawnLeft: v)),
            ),
        ],
      );
}
