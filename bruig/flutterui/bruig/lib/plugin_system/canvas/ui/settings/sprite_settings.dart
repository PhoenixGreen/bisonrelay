import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:convert' show utf8;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/storage/tiled_maps.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart' show VectorElement;
import 'package:bruig/plugin_system/canvas/model/speech_spec.dart' show SpeechSpec;
import 'package:bruig/plugin_system/canvas/ui/sound/element_sound.dart' show ElementSound, elementSoundKey;
import 'package:bruig/plugin_system/canvas/model/lip_sync.dart';
import 'package:bruig/plugin_system/canvas/model/svg_import.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_media.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/character3d_settings.dart';
import 'package:bruig/plugin_system/canvas/render/sprite_pixels.dart';
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart' show CanvasImageSource;
import 'package:bruig/plugin_system/canvas/render/sprite_painter.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_assets.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_library.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/sprite_painting.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/sprite_export.dart';
import 'package:bruig/plugin_system/canvas/ui/timeline/sprite_timeline.dart' show SpriteCueDrag;
import 'package:bruig/plugin_system/canvas/ui/settings/sprite_builder_settings.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_parts.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/element_panel.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/sprite_frame_bounds.dart';
import 'package:bruig/theming_system/theme_manager.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as path;

// sprite_settings.dart is a Sprite's settings: its sheet sliced into
// frames, its actions per facing, and timeline cues.

/// spriteActionNames is the usual actions, offered when one is added.
const List<String> spriteActionNames = [
  "Idle", "Walk", "Run", "Jump", "Fall", "Attack", "Shoot", "Cast", "Hurt", "Die", "Climb",
];

/// spriteFromSheet is [e] made of sheet [id]: sliced by [notes] (a .json
/// beside it) or the gaps between frames, an action per tag or grid row.
Future<SpriteElement> spriteFromSheet(SpriteElement e, String id, String name, ui.Image image,
    {SheetNotes? notes}) async {
  var w = image.width, h = image.height;
  // What a game touches: the part of its frames drawn in.
  Future<SpriteElement> measured(SpriteElement m) async => m.copyWith(
      drawn: await spriteDrawnPart(image, [for (var i = 0; i < m.frameCount; i++) m.frameRect(i)]));
  if (notes != null) {
    var actions = notes.actions.isNotEmpty
        ? notes.actions
        : [
            SpriteAction("Play",
                frames: {SpriteFacing.front: [for (var i = 0; i < notes.frames.length; i++) i]}),
          ];
    return measured(e.copyWith(
        sheet: id,
        sheetName: name,
        sheetW: notes.width,
        sheetH: notes.height,
        rects: notes.frames,
        columns: 1,
        rows: 1,
        actions: actions,
        action: actions.first.name,
        cues: const []));
  }
  var (cols, rows) = await findGrid(image) ?? (1, 1);
  var made = e.copyWith(
      sheet: id,
      sheetName: name,
      sheetW: w,
      sheetH: h,
      rects: const [],
      columns: cols,
      rows: rows,
      margin: 0,
      spacing: 0,
      cues: const []);
  var actions = [
    for (var r = 0; r < rows; r++)
      SpriteAction(rows == 1 ? "Play" : "Row ${r + 1}", frames: {SpriteFacing.front: made.row(r)}),
  ];
  return measured(made.copyWith(actions: actions, action: actions.first.name));
}

/// findGrid is [image]'s frame grid, from the clear columns and rows
/// between frames, or null when it cannot tell.
Future<(int, int)?> findGrid(ui.Image image) async {
  var data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  if (data == null) return null;
  var w = image.width;
  bool clear(int x, int y) => data.getUint8((y * w + x) * 4 + 3) < 8;
  return gridFromGaps(w, image.height, clear);
}

/// readSheet reads [file] (a picture, or a .json beside one), stores the
/// picture and gives [e] made of it, or says why not.
Future<(SpriteElement?, String)> readSheet(SpriteElement e, String file) async {
  try {
    SheetNotes? notes;
    var picture = file;
    if (file.toLowerCase().endsWith(".json")) {
      notes = SheetNotes.read(await File(file).readAsString());
      if (notes == null) return (null, "That .json does not describe a sprite sheet.");
      var beside = nearFile(path.dirname(file),
          notes.image.isNotEmpty ? notes.image : "${path.basenameWithoutExtension(file)}.png",
          only: pictureExtensions);
      if (beside == null) {
        return (null, "The sheet's picture must be a picture beside its .json.");
      }
      if (!await File(beside).exists()) {
        return (null, "The sheet's picture, ${path.basename(beside)}, is not beside its .json.");
      }
      picture = beside;
    }
    var bytes = await File(picture).readAsBytes();
    // A picture before it is stored: a sheet's notes could name any file.
    try {
      (await (await ui.instantiateImageCodec(bytes)).getNextFrame()).image.dispose();
    } catch (_) {
      return (null, "That is not a picture.");
    }
    var id = await CanvasAssets.save(bytes);
    if (id == null) return (null, "That picture could not be stored.");
    var name = path.basenameWithoutExtension(picture);
    await CanvasLibrary.addPicture(id, name, bytes);
    var codec = await ui.instantiateImageCodec(Uint8List.fromList(bytes));
    var image = (await codec.getNextFrame()).image;
    var made = await spriteFromSheet(e, id, name, image, notes: notes);
    var said = notes != null
        ? "${made.frameCount} frames and ${made.actions.length} actions, from its notes."
        : made.frameCount > 1
            ? "Sliced into ${made.columns} by ${made.rows} frames. Check the grid below."
            : "Set the grid below: how many frames across and down.";
    return (made, said);
  } on FileSystemException {
    return (null, "That file could not be opened.");
  } catch (_) {
    return (null, "That file could not be read as a picture.");
  }
}

List<Widget> spriteSettings(BuildContext context, CanvasController controller, SpriteElement e,
    SettingsWrite write, VoidCallback begin, VoidCallback commit) {
  void now(SpriteElement next) {
    begin();
    write(next);
    commit();
  }

  // What the panel shows: the sprite (its body), or one of its layers,
  // written back into the sprite.
  var layerId = controller.spriteLayerShown(e.id);
  var layer = layerId == null ? null : e.layerById(layerId);
  var s = layer ?? e;
  void writeShown(CanvasElement next) => write(layer == null ? next : e.withLayer(next as SpriteElement));
  void nowShown(SpriteElement next) {
    begin();
    writeShown(next);
    commit();
  }

  void nowFresh(SpriteElement Function(SpriteElement shown) change) {
    var f = freshOf(controller, e);
    if (f == null) return;
    if (layer == null) {
      now(change(f));
    } else if (f.layerById(layer.id) case var l?) {
      now(f.withLayer(change(l)));
    }
  }

  var painting = layer == null && controller.spritePaint?.id == e.id ? controller.spritePaint : null;
  var isMouthPart = s.isMouth || (layer != null && layer.name.toLowerCase().contains("mouth"));
  return [
    elementPanel(context, controller, e, write, begin, commit,
        contentOpen: true,
        parts: _SpriteHeader(key: ValueKey("spriteHeader-${e.id}"), controller: controller, sprite: e, now: now),
        bits: [
          PanelBit(PanelSection.content,
              summary: s.hasFrames
                  ? "${s.frameCount} frame${s.frameCount == 1 ? "" : "s"} · "
                      "${s.actions.length} animation${s.actions.length == 1 ? "" : "s"}"
                  : "No frames yet",
              children: [
                if (!s.hasFrames)
                  _FramesMakers(controller: controller, sprite: e, layer: layer, place: (made) => nowFresh((_) => made))
                else ...[
                  if (layer == null)
                    if (_nextStep(controller, e, now) case var next?) next,
                  _FramesGroup(
                      key: ValueKey("spriteFrames-${s.id}"),
                      controller: controller,
                      sprite: e,
                      shown: s,
                      layer: layer,
                      nowShown: nowShown,
                      place: (made) => nowFresh((_) => made)),
                  _animationsGroup(controller, s, nowShown, writeShown, commit),
                  if (isMouthPart && s.actions.isNotEmpty) _mouthGrid(controller, s, nowShown),
                  if (layer != null)
                    _PlaceGroup(
                        key: ValueKey("spritePlace-${s.id}"),
                        layer: s,
                        sides: e.directions,
                        write: (l) => write(e.withLayer(l)),
                        commit: commit),
                ],
                if (layer == null && e.hasFrames && e.actions.isNotEmpty) ...[
                  _voiceGroup(controller, e, now),
                  LipSyncGroup(key: ValueKey("spriteLip-${e.id}"), controller: controller, character: e, keys: "sprite"),
                  if (e.mouthLayer != null) _mouthAtPlayhead(controller, e, now),
                ],
              ]),
          if (s.hasFrames && s.actions.isNotEmpty)
            PanelBit(PanelSection.motion, summary: s.cues.isEmpty ? "" : "${s.cues.length} poses", children: [
              _cuesGroup(controller, s, nowShown),
              if (layer == null) _WalkGroup(key: ValueKey("spriteWalk-${e.id}"), controller: controller, sprite: e),
            ]),
          PanelBit(PanelSection.more, children: [
            if (s.hasFrames) _frameLook(controller, s, writeShown, nowShown, commit, nowFresh),
            if (layer == null && e.hasSheet) _paintGroup(controller, e, painting),
            if (s.hasSheet && s.actions.isNotEmpty)
              SpriteExportGroup(key: ValueKey("spriteExport-${s.id}"), controller: controller, sprite: s),
          ]),
        ]),
  ];
}

/// _SpriteHeader is the panel's top: the animation playing, large, and the
/// sprite's parts -- its body and each layer -- as chips with a picture of
/// each; the part picked is the one the panel shows. A layer picked has its
/// name, whether shown, its order and taking it off on a row of its own.
class _SpriteHeader extends StatelessWidget {
  final CanvasController controller;
  final SpriteElement sprite;
  final void Function(SpriteElement) now;
  const _SpriteHeader({required this.controller, required this.sprite, required this.now, super.key});

  @override
  Widget build(BuildContext context) {
    var e = sprite;
    var theme = ThemeNotifier.of(context);
    var layerId = controller.spriteLayerShown(e.id);
    var layer = layerId == null ? null : e.layerById(layerId);
    var s = layer ?? e;
    var action = s.actionNamed(s.action) ?? s.actions.firstOrNull;
    var face = s.directions ? s.facing : SpriteFacing.front;
    var (frames, flipped) = action?.framesFor(face, mirrorSides: s.mirrorSides) ?? (const <int>[], false);
    String freshId() {
      var ids = {for (var l in e.layers) l.id};
      var n = e.layers.length + 1;
      while (ids.contains("${e.id}-layer$n")) {
        n++;
      }
      return "${e.id}-layer$n";
    }

    Widget chip(String key, String label, SpriteElement part, bool on, VoidCallback tap) => InkWell(
          key: ValueKey(key),
          onTap: tap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            height: 32,
            padding: const EdgeInsets.fromLTRB(4, 3, 11, 3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              color: on ? theme.colors.secondaryContainer : null,
              border: Border.all(color: on ? theme.colors.primary : theme.colors.outlineVariant),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              SizedBox(
                  width: 20,
                  height: 24,
                  child: part.hasFrames
                      ? SpriteFrameThumb(controller: controller, sprite: part, index: 0)
                      : Icon(identical(part, e) ? Icons.accessibility_new : Icons.layers_outlined,
                          size: 16, color: theme.colors.onSurfaceVariant)),
              const SizedBox(width: 4),
              Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
            ]),
          ),
        );

    var at = layer == null ? -1 : e.layers.indexWhere((l) => l.id == layer.id);
    void moved(int to) {
      var list = [...e.layers]..removeAt(at);
      list.insert(to, layer!);
      now(e.copyWith(layers: list));
    }

    var typed = layer?.name ?? "";
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 96,
          child: s.hasFrames && frames.isNotEmpty
              ? SpritePreview(
                  key: ValueKey("spriteHeaderPreview-${s.id}-${action?.name}"),
                  controller: controller,
                  sprite: s,
                  frames: frames,
                  flipped: flipped,
                  fps: action!.fps,
                  loop: action.loop,
                  compact: true)
              : AspectRatio(
                  aspectRatio: 5 / 6,
                  child: DecoratedBox(
                      decoration: BoxDecoration(
                          color: theme.colors.surfaceContainerHighest, borderRadius: BorderRadius.circular(8)))),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(e.name.isEmpty ? "Sprite" : e.name, style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(
                action == null ? "No animations yet" : "Playing ${action.name}${layer == null ? "" : " · ${layer.name}"}",
                style: TextStyle(fontSize: 12, color: theme.colors.onSurfaceVariant)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              chip("spritePart-${e.id}", "Body", e, layer == null, () => controller.showSpriteLayer(e.id, null)),
              for (var l in e.layers)
                chip("spritePart-${l.id}", l.name.isEmpty ? "Layer" : l.name, l, layer?.id == l.id,
                    () => controller.showSpriteLayer(e.id, l.id)),
              // A part to add, a chip as tall as the parts.
              InkWell(
                key: const ValueKey("spriteLayerAdd"),
                borderRadius: BorderRadius.circular(16),
                onTap: () {
                  var id = freshId();
                  var names = {for (var l in e.layers) l.name};
                  var name = names.contains("Mouth") || e.mouths.isNotEmpty ? "Layer ${e.layers.length + 1}" : "Mouth";
                  now(e.withLayer(SpriteElement(ElementBase(id: id, name: name), pixelArt: e.pixelArt)));
                  controller.showSpriteLayer(e.id, id);
                },
                child: Container(
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: theme.colors.outlineVariant),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.add, size: 15, color: theme.colors.onSurfaceVariant),
                    const SizedBox(width: 3),
                    Text(e.mouthLayer == null && !e.layers.any((l) => l.name == "Mouth") ? "Mouth" : "Part",
                        style: TextStyle(fontSize: 12, color: theme.colors.onSurfaceVariant)),
                  ]),
                ),
              ),
            ]),
          ]),
        ),
      ]),
      if (layer != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: panelRow([
            (
              CanvasTextField(
                key: ValueKey("spriteLayerName-${layer.id}"),
                label: "Part",
                value: layer.name,
                onChanged: (v) => typed = v,
                onCommit: () {
                  var name = typed.trim();
                  if (name.isNotEmpty && name != layer.name) {
                    now(e.withLayer(layer.rebase(layer.base.copyWith(name: name)) as SpriteElement));
                  }
                },
              ),
              flex: 1,
              width: null,
              min: 90
            ),
            (
              CanvasIconButton(
                key: const ValueKey("spriteLayerVisible"),
                icon: layer.visible ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                tooltip: "Shown",
                onPressed: () =>
                    now(e.withLayer(layer.rebase(layer.base.copyWith(visible: !layer.visible)) as SpriteElement)),
              ),
              flex: 0,
              width: 34,
              min: 34
            ),
            (
              CanvasIconButton(
                  key: const ValueKey("spriteLayerDown"),
                  icon: Icons.arrow_downward,
                  tooltip: "Lower",
                  onPressed: at > 0 ? () => moved(at - 1) : null),
              flex: 0,
              width: 34,
              min: 34
            ),
            (
              CanvasIconButton(
                  key: const ValueKey("spriteLayerUp"),
                  icon: Icons.arrow_upward,
                  tooltip: "Raise",
                  onPressed: at < e.layers.length - 1 ? () => moved(at + 1) : null),
              flex: 0,
              width: 34,
              min: 34
            ),
            (
              CanvasIconButton(
                key: const ValueKey("spriteLayerRemove"),
                icon: Icons.delete_outline,
                tooltip: "Take off",
                onPressed: () {
                  controller.showSpriteLayer(e.id, null);
                  now(e.copyWith(layers: [for (var l in e.layers) if (l.id != layer.id) l]));
                },
              ),
              flex: 0,
              width: 34,
              min: 34
            ),
          ]),
        ),
    ]);
  }
}

/// _FramesMakers is the ways to give a part its first frames, all shown:
/// drawings, a sheet, a folder for a talking character, painted, built,
/// from a 3D character.
class _FramesMakers extends StatefulWidget {
  final CanvasController controller;
  final SpriteElement sprite;
  final SpriteElement? layer;
  final void Function(SpriteElement made) place;
  const _FramesMakers({required this.controller, required this.sprite, required this.layer, required this.place});

  @override
  State<_FramesMakers> createState() => _FramesMakersState();
}

/// _StartWay is one way to give a part its first frames, as its tile shows
/// it.
typedef _StartWay = ({String key, IconData icon, String title});

class _FramesMakersState extends State<_FramesMakers> {
  /// _way is the way picked, its controls shown; "" shows them all as tiles.
  String _way = "";
  String _said = "";

  CanvasController get c => widget.controller;
  SpriteElement get s => widget.layer ?? widget.sprite;

  Future<void> _draw() async {
    var problem = await c.drawNewSpriteFrame(widget.sprite.id, s.id);
    if (mounted) setState(() => _said = problem ?? "");
  }

  @override
  Widget build(BuildContext context) {
    var theme = ThemeNotifier.of(context);
    var layer = widget.layer;
    var mouth = layer != null && layer.name.toLowerCase().contains("mouth");
    var drawings = c.document.elements.whereType<VectorElement>().length;
    var ways = <_StartWay>[
      if (layer != null) (key: "stock", icon: Icons.sentiment_satisfied_alt_outlined, title: "Stock mouths"),
      if (layer == null) (key: "paint", icon: Icons.brush_outlined, title: "Paint pixels"),
      if (drawings > 0) (key: "canvas", icon: Icons.auto_awesome_motion_outlined, title: "From the canvas"),
      (key: "drawings", icon: Icons.folder_open_outlined, title: "Drawing files"),
      (key: "sheet", icon: Icons.grid_on_outlined, title: "Sprite sheet"),
      if (layer == null) (key: "folder", icon: Icons.record_voice_over_outlined, title: "Talking folder"),
      if (layer == null) (key: "build", icon: Icons.accessibility_new, title: "Build a figure"),
      if (layer == null) (key: "character", icon: Icons.view_in_ar_outlined, title: "3D character"),
    ];
    Widget tile(_StartWay w, double width) => SizedBox(
          width: width,
          height: 64,
          child: Material(
            color: theme.colors.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              key: ValueKey("spriteStart-${w.key}"),
              borderRadius: BorderRadius.circular(10),
              onTap: () {
                if (w.key == "stock") {
                  c.addStockMouths(widget.sprite.id, partId: layer?.id);
                  return;
                }
                setState(() => _way = w.key);
              },
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(w.icon, size: 20, color: theme.colors.onSurface),
                const SizedBox(height: 5),
                Text(w.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: theme.colors.onSurface)),
              ]),
            ),
          ),
        );
    return CanvasControlGroup(
      key: const ValueKey("spriteMakers"),
      label: layer == null ? "Start your sprite" : "Start the ${layer.name.isEmpty ? "layer" : layer.name}",
      help: "Draw its first frame here on the canvas, or start another way: "
          "paint it in pixels, make it of drawings already on the canvas or in "
          "files, a sprite sheet, a folder of a talking character's drawings, a "
          "built figure or a 3D character.",
      children: [
        if (_way.isEmpty) ...[
          // The way most start: drawn here, over the sprite.
          Material(
            color: theme.colors.primary,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              key: const ValueKey("spriteDrawFirst"),
              borderRadius: BorderRadius.circular(12),
              onTap: _draw,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                child: Row(children: [
                  Icon(Icons.draw_outlined, size: 28, color: theme.colors.onPrimary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(mouth ? "Draw a mouth" : "Draw it here",
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: theme.colors.onPrimary)),
                      Text("A blank frame opens on the canvas",
                          style: TextStyle(fontSize: 11.5, color: theme.colors.onPrimary.withValues(alpha: 0.85))),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
          if (_said.isNotEmpty) CanvasStatus(_said),
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 4),
            child: Text("Or start from",
                style: TextStyle(fontSize: 11.5, color: theme.colors.onSurfaceVariant)),
          ),
          SizedBox(
            width: double.infinity,
            child: LayoutBuilder(builder: (context, room) {
              var cols = room.maxWidth >= 300 ? 3 : 2;
              var w = (room.maxWidth - (cols - 1) * 6) / cols;
              return Wrap(spacing: 6, runSpacing: 6, children: [for (var way in ways) tile(way, w)]);
            }),
          ),
        ] else ...[
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey("spriteStartBack"),
              onPressed: () => setState(() => _way = ""),
              icon: const Icon(Icons.chevron_left, size: 18),
              label: const Text("All the ways to start"),
            ),
          ),
          switch (_way) {
            "canvas" => SpriteCanvasDrawings(
                key: ValueKey("spriteCanvasDrawings-${s.id}"), controller: c, sprite: widget.sprite, part: s),
            "drawings" =>
              SpriteDrawingsPicker(key: ValueKey("spriteDrawings-${s.id}"), controller: c, sprite: s, place: widget.place),
            "sheet" => SpriteSheetPicker(
                key: ValueKey("spriteImport-${s.id}"), controller: c, sprite: s, place: layer == null ? null : widget.place),
            "folder" => SpriteFolderPicker(key: ValueKey("spriteFolder-${s.id}"), controller: c, sprite: widget.sprite),
            "paint" => BlankSheetMaker(key: ValueKey("spriteBlank-${s.id}"), controller: c, sprite: widget.sprite),
            "build" => SpriteBuilderGroup(key: ValueKey("spriteBuilder-${s.id}"), controller: c, sprite: widget.sprite),
            _ => CharacterSpriteMaker(key: ValueKey("spriteFromCharacter-${s.id}"), controller: c, sprite: widget.sprite),
          },
        ],
      ],
    );
  }
}

/// _FramesGroup is a part's frames as pictures, one picked; more frames
/// added from a dropdown; a drawing's frame copied or taken out.
class _FramesGroup extends StatefulWidget {
  final CanvasController controller;
  final SpriteElement sprite;
  final SpriteElement shown;
  final SpriteElement? layer;
  final void Function(SpriteElement) nowShown;
  final void Function(SpriteElement made) place;
  const _FramesGroup(
      {required this.controller,
      required this.sprite,
      required this.shown,
      required this.layer,
      required this.nowShown,
      required this.place,
      super.key});

  @override
  State<_FramesGroup> createState() => _FramesGroupState();
}

class _FramesGroupState extends State<_FramesGroup> {
  /// _making is the way of making frames opened from Add frames, or "".
  String _making = "";

  /// _said is why a frame could not be opened to edit, or "".
  String _said = "";

  /// _edit opens frame [i] on the canvas to edit.
  Future<void> _edit(int i) async {
    var problem = await editSpriteFrame(c, widget.sprite, s, i);
    if (mounted) setState(() => _said = problem ?? "");
  }

  CanvasController get c => widget.controller;
  SpriteElement get s => widget.shown;

  /// _over is the frame a dragged frame is held over, or -1.
  int _over = -1;

  /// _move puts frame [from] at place [to], picked there.
  void _move(int from, int to) {
    if (from == to) return;
    widget.nowShown(spriteWithFrameMoved(s, from, to));
    c.pickSpriteFrame(s.id, to);
  }

  /// _movable is frame tile [tile] ([i], [w] wide) dragged to another place
  /// and let go on one, where [can].
  Widget _movable(int i, double w, bool can, Widget tile) {
    if (!can) return tile;
    var theme = ThemeNotifier.of(context);
    return DragTarget<int>(
      onWillAcceptWithDetails: (d) {
        if (d.data == i) return false;
        setState(() => _over = i);
        return true;
      },
      onLeave: (_) => setState(() => _over = -1),
      onAcceptWithDetails: (d) {
        setState(() => _over = -1);
        _move(d.data, i);
      },
      builder: (context, held, gone) => Draggable<int>(
        key: ValueKey("spriteFrameDrag-$i"),
        data: i,
        feedback: Opacity(
          opacity: 0.85,
          child: SizedBox(width: w, height: w * 1.2, child: SpriteFrameThumb(controller: c, sprite: s, index: i)),
        ),
        childWhenDragging: Opacity(opacity: 0.35, child: tile),
        child: Container(
          decoration: _over == i
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  border: Border(left: BorderSide(color: theme.colors.primary, width: 3)))
              : null,
          child: tile,
        ),
      ),
    );
  }

  void _pick(int i) {
    var choosing = c.spriteShapeChoosing(s.id);
    if (choosing != null) {
      // A mouth shape's frame: that shape now shows it.
      var shape = MouthShape.fromName(choosing);
      var name = s.mouths[shape] ?? shape.name;
      var a = (s.actionNamed(name) ?? SpriteAction(name)).withFrames(SpriteFacing.front, [i]);
      widget.nowShown(s.withAction(a, replacing: name).copyWith(mouths: {...s.mouths, shape: name}));
      c.chooseSpriteShape(s.id, null);
      c.pickSpriteFrame(s.id, i);
      return;
    }
    c.pickSpriteFrame(s.id, c.spriteFramePicked(s.id) == i ? -1 : i);
  }

  @override
  Widget build(BuildContext context) {
    var theme = ThemeNotifier.of(context);
    var picked = c.spriteFramePicked(s.id);
    var choosing = c.spriteShapeChoosing(s.id);
    var drawn = s.drawsVectors;
    return CanvasControlGroup(
      key: const ValueKey("spriteFramesGroup"),
      label: "Frames",
      help: "The part's frames. Click one to pick it, then edit it on the "
          "canvas, copy it or delete it; drag it, or use the arrows, to put it "
          "in another place (its animations keep it). The + draws a new one "
          "over the sprite, the frame before it shown in red to trace.",
      children: [
        if (choosing != null)
          CanvasStatus("Pick the frame for the $choosing mouth.", key: const ValueKey("spriteChoosingFrame")),
        SizedBox(
          width: double.infinity,
          child: LayoutBuilder(builder: (context, room) {
            var cols = math.max(4, (room.maxWidth / 50).floor());
            var w = (room.maxWidth - (cols - 1) * 4) / cols;
            return Wrap(spacing: 4, runSpacing: 4, children: [
              for (var i = 0; i < s.frameCount; i++)
                _movable(i, w, drawn && choosing == null, GestureDetector(
                  key: ValueKey("spriteFrameTile-$i"),
                  onTap: () => _pick(i),
                  child: Container(
                    width: w,
                    height: w * 1.2,
                    decoration: BoxDecoration(
                      color: theme.colors.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(
                          width: i == picked || choosing != null ? 2 : 1,
                          color: i == picked
                              ? theme.colors.primary
                              : choosing != null
                                  ? theme.colors.tertiary
                                  : theme.colors.outlineVariant),
                    ),
                    child: Stack(children: [
                      Positioned.fill(child: SpriteFrameThumb(controller: c, sprite: s, index: i)),
                      Positioned(
                          right: 3,
                          bottom: 1,
                          child: Text("${i + 1}",
                              style: TextStyle(fontSize: 9.5, color: theme.colors.onSurfaceVariant))),
                      // The frame picked: edited from here.
                      if (i == picked && choosing == null)
                        Positioned(
                          top: 2,
                          right: 2,
                          child: Material(
                            color: theme.colors.primary,
                            shape: const CircleBorder(),
                            child: InkWell(
                              key: ValueKey("spriteFrameTileEdit-$i"),
                              customBorder: const CircleBorder(),
                              onTap: () => _edit(i),
                              child: Padding(
                                padding: const EdgeInsets.all(3),
                                child: Icon(Icons.edit, size: 12, color: theme.colors.onPrimary),
                              ),
                            ),
                          ),
                        ),
                    ]),
                  ),
                )),
              // One more, drawn from nothing on the canvas.
              if (s.drawsVectors && choosing == null)
                InkWell(
                    key: const ValueKey("spriteFrameTileNew"),
                    borderRadius: BorderRadius.circular(5),
                    onTap: () async {
                      var problem = await c.drawNewSpriteFrame(widget.sprite.id, s.id);
                      if (mounted) setState(() => _said = problem ?? "");
                    },
                    child: Container(
                      width: w,
                      height: w * 1.2,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: theme.colors.outlineVariant),
                      ),
                      child: Icon(Icons.add, size: 18, color: theme.colors.onSurfaceVariant),
                    ),
                ),
            ]);
          }),
        ),
        if (_said.isNotEmpty) CanvasStatus(_said),
        if (c.spriteFrameEditing case var f? when f.sprite == widget.sprite.id)
          panelRow([
            (
              CanvasTextButton(
                key: const ValueKey("spriteFrameEditSavePanel"),
                label: "Save frame ${f.frame + 1}",
                icon: Icons.check,
                primary: true,
                onPressed: c.finishSpriteFrameEdit,
              ),
              flex: 1,
              width: null,
              min: 100
            ),
            (
              CanvasTextButton(
                key: const ValueKey("spriteFrameEditCancelPanel"),
                label: "Cancel",
                onPressed: c.cancelSpriteFrameEdit,
              ),
              flex: 1,
              width: null,
              min: 80
            ),
          ]),
        // The frame picked: edited on the canvas, copied, or taken out.
        if (picked >= 0 && picked < s.frameCount && choosing == null)
          panelRow([
            (
              CanvasTextButton(
                key: const ValueKey("spriteFrameEdit"),
                label: "Edit",
                icon: Icons.edit_outlined,
                primary: true,
                onPressed: () => _edit(picked),
              ),
              flex: 1,
              width: null,
              min: 70
            ),
            if (drawn) ...[
              (
                CanvasTextButton(
                  key: const ValueKey("spriteFrameDuplicate"),
                  label: "Copy",
                  icon: Icons.copy_outlined,
                  onPressed: () {
                    widget.nowShown(spriteWithFrameCopied(s, picked));
                    c.pickSpriteFrame(s.id, picked + 1);
                  },
                ),
                flex: 1,
                width: null,
                min: 70
              ),
              (
                CanvasTextButton(
                  key: const ValueKey("spriteFrameDelete"),
                  label: "Delete",
                  icon: Icons.delete_outline,
                  onPressed: s.frameCount > 1
                      ? () {
                          widget.nowShown(spriteWithFrameRemoved(s, picked));
                          c.pickSpriteFrame(s.id, -1);
                        }
                      : null,
                ),
                flex: 1,
                width: null,
                min: 70
              ),
              // Moved along, one place at a time (or dragged to its place).
              (
                CanvasIconButton(
                  key: const ValueKey("spriteFrameMoveEarlier"),
                  icon: Icons.chevron_left,
                  tooltip: "Move it earlier",
                  onPressed: picked > 0 ? () => _move(picked, picked - 1) : null,
                ),
                flex: 0,
                width: 34,
                min: 34
              ),
              (
                CanvasIconButton(
                  key: const ValueKey("spriteFrameMoveLater"),
                  icon: Icons.chevron_right,
                  tooltip: "Move it later",
                  onPressed: picked < s.frameCount - 1 ? () => _move(picked, picked + 1) : null,
                ),
                flex: 0,
                width: 34,
                min: 34
              ),
            ],
          ]),
        // The other ways in, kept out of the way.
        CanvasDropdown<String>(
          key: const ValueKey("spriteFramesAdd"),
          label: "",
          value: "",
          options: [
            ("", "More ways to add frames…"),
            ("canvas", "Drawings on the canvas…"),
            if (widget.layer != null) ("stock", "Stock mouths"),
            ("drawings", "Drawing files…"),
            ("sheet", "A sprite sheet…"),
            if (widget.layer == null) ("folder", "A talking character's folder…"),
            if (widget.layer == null && !widget.sprite.hasFrames) ("paint", "Paint a new sheet"),
            if (widget.layer == null) ("build", "Build a figure…"),
            if (widget.layer == null) ("character", "From a 3D character…"),
          ],
          onChanged: (v) {
            if (v == "stock") {
              c.addStockMouths(widget.sprite.id, partId: widget.layer?.id);
              return;
            }
            setState(() => _making = _making == v ? "" : v);
          },
        ),
        if (_making == "canvas")
          SpriteCanvasDrawings(
              key: ValueKey("spriteCanvasDrawings-${s.id}"), controller: c, sprite: widget.sprite, part: s),
        if (_making == "drawings")
          SpriteDrawingsPicker(key: ValueKey("spriteDrawings-${s.id}"), controller: c, sprite: s, place: widget.place),
        if (_making == "sheet")
          SpriteSheetPicker(
              key: ValueKey("spriteImport-${s.id}"),
              controller: c,
              sprite: s,
              place: widget.layer == null ? null : widget.place),
        if (_making == "folder") SpriteFolderPicker(key: ValueKey("spriteFolder-${s.id}"), controller: c, sprite: widget.sprite),
        if (_making == "paint") BlankSheetMaker(key: ValueKey("spriteBlank-${s.id}"), controller: c, sprite: widget.sprite),
        if (_making == "build") SpriteBuilderGroup(key: ValueKey("spriteBuilder-${s.id}"), controller: c, sprite: widget.sprite),
        if (_making == "character")
          CharacterSpriteMaker(key: ValueKey("spriteFromCharacter-${s.id}"), controller: c, sprite: widget.sprite),
      ],
    );
  }
}

/// spriteWithFrameCopied is [s] with drawing [i] copied in after it, the
/// animations' later frames moved up one.
SpriteElement spriteWithFrameCopied(SpriteElement s, int i) {
  if (!s.drawsVectors || i < 0 || i >= s.vectorFrames.length) return s;
  return s.copyWith(
      vectorFrames: [...s.vectorFrames]..insert(i + 1, s.vectorFrames[i]),
      actions: [
        for (var a in s.actions)
          a.copyWith(
              frames: {
                for (var f in a.frames.entries) f.key: [for (var x in f.value) x > i ? x + 1 : x]
              },
              blink: [for (var x in a.blink) x > i ? x + 1 : x]),
      ]);
}

/// spriteWithFrameMoved is [s] with drawing [from] moved to place [to],
/// the others closing up round it; every animation (and blink) keeps the
/// drawings it had, renumbered.
SpriteElement spriteWithFrameMoved(SpriteElement s, int from, int to) {
  var n = s.vectorFrames.length;
  if (!s.drawsVectors || from < 0 || from >= n || to < 0 || to >= n || from == to) return s;
  var order = [for (var i = 0; i < n; i++) i]
    ..removeAt(from)
    ..insert(to, from);
  // Where each old frame now is.
  var place = {for (var (k, old) in order.indexed) old: k};
  List<int> fix(List<int> list) => [for (var x in list) place[x] ?? x];
  return s.copyWith(
      vectorFrames: [for (var old in order) s.vectorFrames[old]],
      actions: [
        for (var a in s.actions)
          a.copyWith(frames: {for (var f in a.frames.entries) f.key: fix(f.value)}, blink: fix(a.blink)),
      ]);
}

/// spriteWithFrameRemoved is [s] without drawing [i]: taken out of every
/// animation, the later frames moved down one.
SpriteElement spriteWithFrameRemoved(SpriteElement s, int i) {
  if (!s.drawsVectors || i < 0 || i >= s.vectorFrames.length || s.vectorFrames.length < 2) return s;
  List<int> fix(List<int> list) => [
        for (var x in list)
          if (x != i) x > i ? x - 1 : x
      ];
  return s.copyWith(
      vectorFrames: [...s.vectorFrames]..removeAt(i),
      actions: [
        for (var a in s.actions)
          a.copyWith(frames: {for (var f in a.frames.entries) f.key: fix(f.value)}, blink: fix(a.blink)),
      ]);
}

/// _animationsGroup is the part's animations as cards, the one picked shown
/// in full below (AnimationsEditor), with the frame picked in Frames added
/// to it from here.
Widget _animationsGroup(CanvasController controller, SpriteElement s, void Function(SpriteElement) nowShown,
    SettingsWrite writeShown, VoidCallback commit) {
  var action = s.actionNamed(s.action) ?? s.actions.firstOrNull;
  var picked = controller.spriteFramePicked(s.id);
  return Builder(builder: (context) {
    var theme = ThemeNotifier.of(context);
    return CanvasControlGroup(
      key: const ValueKey("spriteAnimationsGroup"),
      label: "Animations",
      help: "Each card is an animation, shown by its first frame. Pick one to "
          "change it below: its frames in order, its speed, whether it loops, "
          "and the frame its blinks show.",
      children: [
        if (s.actions.isNotEmpty)
          SizedBox(
            width: double.infinity,
            child: LayoutBuilder(builder: (context, room) {
              var cols = math.max(3, (room.maxWidth / 86).floor());
              var w = (room.maxWidth - (cols - 1) * 5) / cols;
              return Wrap(spacing: 5, runSpacing: 5, children: [
                for (var a in s.actions)
                  InkWell(
                    key: ValueKey("spriteAnimCard-${a.name}"),
                    onTap: () => nowShown(s.copyWith(action: a.name)),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      width: w,
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        color: a.name == action?.name ? theme.colors.secondaryContainer : null,
                        border: Border.all(
                            color: a.name == action?.name ? theme.colors.primary : theme.colors.outlineVariant),
                      ),
                      child: Column(children: [
                        SizedBox(
                          height: w * 0.9,
                          child: a.framesFor(SpriteFacing.front).$1.isEmpty
                              ? null
                              : SpriteFrameThumb(
                                  controller: controller, sprite: s, index: a.framesFor(SpriteFacing.front).$1.first),
                        ),
                        Text(a.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
                      ]),
                    ),
                  ),
              ]);
            }),
          ),
        // A new one, named for what it is or numbered.
        CanvasDropdown<String>(
          key: const ValueKey("spriteActionAdd"),
          label: "",
          value: "",
          options: [
            ("", "New animation…"),
            for (var n in spriteActionNames)
              if (!s.actions.any((a) => a.name == n)) (n, n),
            ("+", "Another, named later"),
          ],
          onChanged: (n) {
            if (n.isEmpty) return;
            var name = n;
            if (n == "+") {
              var k = 1;
              while (s.actions.any((a) => a.name == "Animation $k")) {
                k++;
              }
              name = "Animation $k";
            }
            nowShown(s.withAction(SpriteAction(name)).copyWith(action: name));
          },
        ),
        // The frame picked, put in the animation shown -- not one already in it.
        if (action != null &&
            picked >= 0 &&
            picked < s.frameCount &&
            !(action.frames[s.directions ? s.facing : SpriteFacing.front] ?? const <int>[]).contains(picked))
          CanvasTextButton(
            key: const ValueKey("spriteFrameAddPicked"),
            label: "Add frame ${picked + 1} to ${action.name}",
            icon: Icons.add,
            onPressed: () {
              var face = s.directions ? s.facing : SpriteFacing.front;
              var own = action.frames[face] ?? const <int>[];
              nowShown(s.withAction(action.withFrames(face, [...own, picked])));
            },
          ),
        AnimationsEditor(
            key: ValueKey("spriteAnimations-${s.id}"),
            controller: controller,
            sprite: s,
            write: writeShown,
            commit: commit,
            cards: true),
      ],
    );
  });
}

/// _mouthGrid is a mouth's nine shapes as pictures: each shows the frame it
/// uses; clicked, the next frame picked in Frames is that shape's.
Widget _mouthGrid(CanvasController controller, SpriteElement s, void Function(SpriteElement) now) {
  var guess = s.mouthsGuessed;
  var choosing = controller.spriteShapeChoosing(s.id);
  return Builder(builder: (context) {
    var theme = ThemeNotifier.of(context);
    return CanvasControlGroup(
      key: const ValueKey("spriteMouthGroup"),
      label: "Mouth shapes",
      help: "The nine mouths speech is drawn with, each showing the frame it "
          "uses: this part is the mouth the lip sync moves. Click a shape, "
          "then its frame in Frames. Rest is the mouth between words; a shape "
          "with no frame closes the mouth.",
      children: [
        if (s.mouths.isEmpty && guess.isNotEmpty)
          CanvasTextButton(
            key: const ValueKey("spriteMouthGuess"),
            label: "Use the ${guess.length} found by name",
            icon: Icons.auto_fix_high,
            onPressed: () => now(s.copyWith(mouths: guess)),
          ),
        SizedBox(
          width: double.infinity,
          child: LayoutBuilder(builder: (context, room) {
            var w = (room.maxWidth - 10) / 3;
            return Wrap(spacing: 5, runSpacing: 5, children: [
              for (var m in MouthShape.values)
                () {
                  var a = s.mouths[m] == null ? null : s.actionNamed(s.mouths[m]!);
                  var frame = a?.framesFor(SpriteFacing.front).$1.firstOrNull;
                  var on = choosing == m.name;
                  return InkWell(
                    key: ValueKey("spriteMouthTile-${m.name}"),
                    onTap: () => controller.chooseSpriteShape(s.id, on ? null : m.name),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      width: w,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        color: on ? theme.colors.secondaryContainer : null,
                        border: Border.all(
                            width: on ? 2 : 1, color: on ? theme.colors.primary : theme.colors.outlineVariant),
                      ),
                      child: Column(children: [
                        SizedBox(
                            height: w * 0.62,
                            child: frame == null
                                ? Center(
                                    child: Text("—",
                                        style: TextStyle(color: theme.colors.onSurfaceVariant, fontSize: 16)))
                                : SpriteFrameThumb(controller: controller, sprite: s, index: frame)),
                        Text("${m.name}  ${m.letter}",
                            overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
                        Text(m == MouthShape.rest ? "between words" : m.sounds,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 9.5, color: theme.colors.onSurfaceVariant)),
                      ]),
                    ),
                  );
                }(),
            ]);
          }),
        ),
        if (s.spoken.isNotEmpty)
          CanvasTextButton(
            key: const ValueKey("spriteMouthClear"),
            label: "Clear its ${s.spoken.length} mouths",
            icon: Icons.backspace_outlined,
            onPressed: () => now(s.copyWith(spoken: const [])),
          ),
      ],
    );
  });
}

/// _frameLook is how the frames are drawn: square pixels, glow, tint, and a
/// sheet's grid.
Widget _frameLook(CanvasController controller, SpriteElement s, SettingsWrite writeShown,
    void Function(SpriteElement) nowShown, VoidCallback commit, void Function(SpriteElement Function(SpriteElement)) nowFresh) {
  return CanvasControlGroup(
    key: const ValueKey("spriteFrameLook"),
    label: "Frames drawn",
    help: "How the frames are drawn: square pixels for pixel art, as light "
        "(black clear) for glows and flames, a tint over them; and how a "
        "sheet is cut into frames.",
    children: [
      if (!s.drawsVectors)
        CanvasToggle(
          key: const ValueKey("spritePixelArt"),
          label: "Pixel art: square pixels",
          value: s.pixelArt,
          onChanged: (v) => nowShown(s.copyWith(pixelArt: v)),
        ),
      CanvasToggle(
        key: const ValueKey("spriteGlow"),
        label: "Glow: its black clear, the rest light",
        value: s.glow,
        onChanged: (v) => nowShown(s.copyWith(glow: v)),
      ),
      CanvasColorButton(
        key: const ValueKey("spriteTint"),
        label: "Tint",
        color: s.tint ?? const Color(0xFFFFFFFF),
        onChanged: (c) => nowShown(c.toARGB32() == 0xFFFFFFFF ? s.copyWith(noTint: true) : s.copyWith(tint: c)),
      ),
      if (s.hasSheet && s.rects.isEmpty) ...[
        for (var (key, label, value, max, set) in [
          ("spriteColumns", "Across", s.columns.toDouble(), 64.0, (double v) => s.copyWith(columns: v.round())),
          ("spriteRows", "Down", s.rows.toDouble(), 64.0, (double v) => s.copyWith(rows: v.round())),
          ("spriteMargin", "Margin", s.margin, 256.0, (double v) => s.copyWith(margin: v)),
          ("spriteSpacing", "Gap", s.spacing, 256.0, (double v) => s.copyWith(spacing: v)),
        ])
          CanvasStepper(
            key: ValueKey(key),
            label: label,
            value: value,
            min: key == "spriteColumns" || key == "spriteRows" ? 1 : 0,
            max: max,
            step: 1,
            onChanged: (v) => writeShown(set(v)),
            onCommit: commit,
          ),
        CanvasTextButton(
          key: const ValueKey("spriteFindGrid"),
          label: "Find the grid",
          icon: Icons.auto_fix_high,
          onPressed: () async {
            var image = controller.images.resolve(s.sheet, const BackgroundRemoval());
            if (image == null) return;
            if (await findGrid(image) case (var c, var r)) {
              nowFresh((f) => f.copyWith(columns: c, rows: r, margin: 0, spacing: 0));
            }
          },
        ),
      ],
    ],
  );
}

/// _voiceGroup is the voice the character speaks with wherever it goes:
/// taken from a voice on the timeline, or given by the first conversation
/// it is in.
Widget _voiceGroup(CanvasController controller, SpriteElement e, void Function(SpriteElement) now) {
  var channels = [
    for (var ch in controller.timelineChannels)
      if (ch.mix.speech != null) ch
  ];
  var v = e.voice;
  return CanvasControlGroup(
    key: const ValueKey("spriteVoiceGroup"),
    label: "Voice",
    help: "How this character speaks -- the engine, the voice and its feel -- "
        "kept with it, in the Cast and in another canvas it is brought into. A "
        "conversation it is in speaks with it, and gives it one if it has none.",
    children: [
      CanvasStatus(switch ((v, controller.speechOf(elementSoundKey(e.id)))) {
        (_, var own?) => "Its Speech device: ${own.voiceName.isEmpty ? "built in" : own.voiceName} · ${own.engine.label}",
        (null, _) => "None yet: add one, or a conversation it is in gives it one.",
        (var v?, _) => "${v.voiceName.isEmpty ? "Built in" : v.voiceName} · ${v.engine.label}",
      }),
      if (controller.speechOf(elementSoundKey(e.id)) == null)
        CanvasTextButton(
          key: const ValueKey("spriteVoiceAdd"),
          label: "Add its voice",
          icon: Icons.record_voice_over_outlined,
          onPressed: () {
            controller.beginInteraction();
            var own = controller.ensureElementSound(e.id);
            controller.setSpeech(own, v ?? const SpeechSpec());
            controller.endInteraction();
            controller.showSpeech(own);
          },
        )
      else
        CanvasTextButton(
          key: const ValueKey("spriteVoiceOpen"),
          label: "Open its Speech device",
          icon: Icons.open_in_new,
          onPressed: () => controller.showSpeech(elementSoundKey(e.id)),
        ),
      if (channels.isNotEmpty)
        CanvasDropdown<String>(
          key: const ValueKey("spriteVoiceFrom"),
          label: "Take the voice of",
          value: "",
          width: 200,
          options: [
            ("", "A voice on the timeline…"),
            for (var ch in channels) (ch.key, ch.name),
          ],
          onChanged: (k) {
            if (controller.speechOf(k) case var spec?) now(e.copyWith(voice: voiceTemplate(spec)));
          },
        ),
      if (v != null)
        CanvasTextButton(
          key: const ValueKey("spriteVoiceForget"),
          label: "Forget its voice",
          icon: Icons.voice_over_off_outlined,
          onPressed: () => now(e.copyWith(noVoice: true)),
        ),
    ],
  );
}

/// _WalkGroup walks the sprite to a mark: started where it is, then dragged
/// to where it stops, keyed and cued in one step.
class _WalkGroup extends StatefulWidget {
  final CanvasController controller;
  final SpriteElement sprite;
  const _WalkGroup({required this.controller, required this.sprite, super.key});

  @override
  State<_WalkGroup> createState() => _WalkGroupState();
}

class _WalkGroupState extends State<_WalkGroup> {
  String? _walk;
  String? _then;
  double _speed = 300;
  String _said = "";

  SpriteElement get e => widget.sprite;

  String _named(String? picked, List<String> likely, String fallback) {
    var names = [for (var a in e.actions) a.name];
    if (picked != null && names.contains(picked)) return picked;
    for (var n in names) {
      if (likely.any((l) => n.toLowerCase().contains(l))) return n;
    }
    return names.contains(fallback) ? fallback : names.first;
  }

  @override
  Widget build(BuildContext context) {
    var c = widget.controller;
    var walk = _named(_walk, const ["walk", "run"], e.action);
    var then = _named(_then, const ["idle", "stand"], e.action);
    var start = c.walkStartOf(e.id);
    return CanvasControlGroup(
      key: const ValueKey("spriteWalkGroup"),
      label: "Walk to a mark",
      help: "Start the walk where it sets off, at the frame it sets off. Then "
          "drag it to where it stops -- at the frame it should arrive, or "
          "anywhere on the timeline to let its speed say when -- and press "
          "Arrive. It walks there in a straight line, playing the walk, and "
          "takes up the other animation as it arrives, turned the way it went.",
      children: [
        CanvasDropdown<String>(
          key: const ValueKey("spriteWalkAction"),
          label: "Walk",
          value: walk,
          width: 140,
          options: [for (var a in e.actions) (a.name, a.name)],
          onChanged: (n) => setState(() => _walk = n),
        ),
        CanvasDropdown<String>(
          key: const ValueKey("spriteWalkThen"),
          label: "Then",
          value: then,
          width: 140,
          options: [for (var a in e.actions) (a.name, a.name)],
          onChanged: (n) => setState(() => _then = n),
        ),
        CanvasStepper(
          key: const ValueKey("spriteWalkSpeed"),
          label: "Speed",
          value: _speed,
          min: 20,
          max: 3000,
          step: 10,
          suffix: " a second",
          onChanged: (v) => setState(() => _speed = v),
        ),
        if (start == null)
          CanvasTextButton(
            key: const ValueKey("spriteWalkStart"),
            label: "Start a walk here",
            icon: Icons.flag_outlined,
            onPressed: () {
              c.startWalk(e.id);
              setState(() => _said = "Now drag it to where it stops, and press Arrive.");
            },
          )
        else ...[
          CanvasTextButton(
            key: const ValueKey("spriteWalkArrive"),
            label: "Arrive here",
            icon: Icons.sports_score,
            primary: true,
            onPressed: () {
              c.beginInteraction();
              var problem = c.arriveWalk(e.id, walk: walk, then: then, speed: _speed);
              c.endInteraction();
              setState(() => _said = problem ?? "Walked: keys at both ends, the walk and the stop cued.");
            },
          ),
          CanvasTextButton(
            key: const ValueKey("spriteWalkCancel"),
            label: "Cancel",
            icon: Icons.close,
            onPressed: () {
              c.startWalk(e.id, cancel: true);
              setState(() => _said = "");
            },
          ),
        ],
        if (_said.isNotEmpty || start != null)
          CanvasStatus(_said.isNotEmpty ? _said : "Started at frame ${start!.frame}."),
      ],
    );
  }
}

/// SpriteDrawingsPicker brings in drawings (.svg), one a frame, in place of
/// a sheet: drawn at whatever size the sprite is shown.
class SpriteDrawingsPicker extends StatefulWidget {
  final CanvasController controller;
  final SpriteElement sprite;
  final void Function(SpriteElement made) place;
  const SpriteDrawingsPicker({required this.controller, required this.sprite, required this.place, super.key});

  @override
  State<SpriteDrawingsPicker> createState() => _SpriteDrawingsPickerState();
}

class _SpriteDrawingsPickerState extends State<SpriteDrawingsPicker> {
  String _said = "";

  Future<void> importFrom(List<String> files) async {
    var (made, said) = await spriteFromDrawings(widget.sprite, files);
    if (made != null) widget.place(made);
    if (mounted) setState(() => _said = said);
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        CanvasTextButton(
          key: const ValueKey("spriteDrawingsImport"),
          label: widget.sprite.drawsVectors ? "Bring in other drawings…" : "Bring in drawings as frames…",
          icon: Icons.draw_outlined,
          onPressed: () async {
            var picked = await FilePicker.platform.pickFiles(
              type: FileType.custom,
              allowedExtensions: const ["svg"],
              allowMultiple: true,
              withData: false,
            );
            var files = [for (var f in picked?.files ?? const <PlatformFile>[]) if (f.path != null) f.path!];
            if (files.isNotEmpty) await importFrom(files);
          },
        ),
        if (_said.isNotEmpty) CanvasStatus(_said),
      ]);
}

/// editSpriteFrame edits frame [i] of [part] (a part of [sprite]): a drawn
/// frame in the Vector editor on the canvas, a sheet's by painting it.
/// Answers what stopped it, or null.
Future<String?> editSpriteFrame(CanvasController c, SpriteElement sprite, SpriteElement part, int i) =>
    c.editSpriteFrame(sprite.id, part.id, i);

/// SpriteFolderPicker makes a talking character from a folder of drawings:
/// see spriteFromFolder.
class SpriteFolderPicker extends StatefulWidget {
  final CanvasController controller;
  final SpriteElement sprite;
  const SpriteFolderPicker({required this.controller, required this.sprite, super.key});

  @override
  State<SpriteFolderPicker> createState() => _SpriteFolderPickerState();
}

class _SpriteFolderPickerState extends State<SpriteFolderPicker> {
  String _said = "";

  Future<void> importFrom(String dir) async {
    var (made, said) = await spriteFromFolder(widget.sprite, dir);
    if (made != null) {
      var c = widget.controller;
      // As it is now: the drawings were read in the background.
      var now = freshOf(c, widget.sprite) ?? widget.sprite;
      var box = now.base;
      var width = made.sheetH <= 0 ? box.width : box.height * made.sheetW / made.sheetH;
      c.beginInteraction();
      c.replaceElement(made.rebase(box.copyWith(width: width, lockAspect: true)));
      c.endInteraction();
    }
    if (mounted) setState(() => _said = said);
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        CanvasTextButton(
          key: const ValueKey("spriteFolderImport"),
          label: "Make it talk, from a folder…",
          icon: Icons.record_voice_over_outlined,
          onPressed: () async {
            var dir = await FilePicker.platform.getDirectoryPath();
            if (dir != null) await importFrom(dir);
          },
        ),
        CanvasStatus(_said.isNotEmpty
            ? _said
            : "A folder with body/ and mouth/ drawings (.svg): idle.svg, idle-blink.svg, "
                "walk-1.svg… make the animations; mouth/open.svg… the mouth."),
      ]);
}

/// _mouthAtPlayhead puts a mouth on [e]'s lip sync at the playhead, held
/// until the next: a word's mouth fixed by hand, in one click.
Widget _mouthAtPlayhead(CanvasController c, SpriteElement e, void Function(SpriteElement) now) {
  var mouth = e.mouthLayer!;
  int? frameOf(MouthShape m) => switch (mouth.mouths[m]) {
        var name? => mouth.actionNamed(name)?.framesFor(SpriteFacing.front).$1.firstOrNull,
        null => null,
      };
  return Builder(builder: (context) {
    var theme = ThemeNotifier.of(context);
    return CanvasControlGroup(
      key: const ValueKey("spriteMouthAtPlayhead"),
      label: "A mouth at the playhead",
      help: "Puts the mouth clicked on the lip sync from the playhead's frame "
          "until the next mouth. Each is shown with the sounds it is for.",
      children: [
        SizedBox(
          width: double.infinity,
          child: LayoutBuilder(builder: (context, room) {
            var w = (room.maxWidth - 8 * 4) / 9;
            return Wrap(spacing: 4, runSpacing: 4, children: [
              for (var m in MouthShape.values)
                InkWell(
                  key: ValueKey("spriteMouthAt-${m.name}"),
                  borderRadius: BorderRadius.circular(6),
                  // Where the playhead is when clicked, on the sprite as it is.
                  onTap: () {
                    var f = c.frame;
                    var fresh = freshOf(c, e) ?? e;
                    var spoken = fresh.mouthLayer?.spoken ?? const <MouthKey>[];
                    now(fresh.withSpoken([
                      for (var k in spoken)
                        if (k.frame != f) k,
                      (frame: f, shape: m),
                    ]..sort((a, b) => a.frame.compareTo(b.frame))));
                  },
                  child: Container(
                    width: math.max(26.0, w),
                    height: 46,
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: theme.colors.outlineVariant),
                    ),
                    child: Column(children: [
                      // The character's own mouth for it, where it has one.
                      Expanded(
                        child: switch (frameOf(m)) {
                          var i? => SpriteFrameThumb(controller: c, sprite: mouth, index: i),
                          null => const SizedBox.shrink(),
                        },
                      ),
                      Text(m.letter,
                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: theme.colors.onSurface)),
                    ]),
                  ),
                ),
            ]);
          }),
        ),
        // What each letter is for.
        Text(
            [for (var m in MouthShape.values) "${m.letter} ${m.name}"].join("  ·  "),
            style: TextStyle(fontSize: 10.5, color: theme.colors.onSurfaceVariant)),
      ],
    );
  });
}

/// _nextStep is what a character still needs, the first of them, with the
/// button that does it: a second frame to move, a mouth to talk, a voice.
/// Null once it has them all.
Widget? _nextStep(CanvasController c, SpriteElement e, void Function(SpriteElement) now) {
  var mouthed = e.mouthLayer != null || e.layers.any((l) => l.name.toLowerCase().contains("mouth"));
  var (String text, List<Widget> buttons) = switch (e) {
    _ when e.drawsVectors && e.frameCount < 2 => (
        "Draw a second frame to make it move: the first shows in red under it to trace.",
        [
          CanvasTextButton(
            key: const ValueKey("spriteNextFrame"),
            label: "Draw the next frame",
            icon: Icons.add,
            primary: true,
            onPressed: () => c.drawNewSpriteFrame(e.id, e.id),
          ),
        ]
      ),
    _ when !mouthed => (
        "Give it a mouth, so it can talk: start from the stock mouths or draw one on its face.",
        [
          CanvasTextButton(
            key: const ValueKey("spriteNextStockMouths"),
            label: "Stock mouths",
            icon: Icons.sentiment_satisfied_alt_outlined,
            primary: true,
            onPressed: () => c.addStockMouths(e.id),
          ),
          CanvasTextButton(
            key: const ValueKey("spriteNextDrawMouth"),
            label: "Draw a mouth",
            icon: Icons.draw_outlined,
            onPressed: () {
              var id = newElementId();
              now(e.withLayer(SpriteElement(ElementBase(id: id, name: "Mouth"), pixelArt: false)));
              c.showSpriteLayer(e.id, id);
              c.drawNewSpriteFrame(e.id, id);
            },
          ),
        ]
      ),
    _ when e.voice == null && c.speechOf(elementSoundKey(e.id)) == null => (
        "Give it a voice: a Speech device on its own channel, or its lines in the Dialogue panel "
            "with its name as the speaker.",
        [
          CanvasTextButton(
            key: const ValueKey("spriteNextVoice"),
            label: "Add its voice",
            icon: Icons.record_voice_over_outlined,
            primary: true,
            onPressed: () {
              c.beginInteraction();
              var own = c.ensureElementSound(e.id);
              c.setSpeech(own, e.voice ?? const SpeechSpec());
              c.endInteraction();
              c.showSpeech(own);
            },
          ),
        ]
      ),
    _ => ("", const <Widget>[]),
  };
  if (text.isEmpty) return null;
  return Builder(builder: (context) {
    var theme = ThemeNotifier.of(context);
    return Container(
      key: const ValueKey("spriteNextStep"),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: theme.colors.primaryContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colors.primary.withValues(alpha: 0.5)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.lightbulb_outline, size: 16, color: theme.colors.primary),
          const SizedBox(width: 6),
          Text("Next", style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: theme.colors.primary)),
        ]),
        const SizedBox(height: 4),
        Text(text, style: TextStyle(fontSize: 12.5, color: theme.colors.onSurface)),
        if (buttons.isNotEmpty) ...[
          const SizedBox(height: 8),
          panelRow([for (var b in buttons) (b, flex: 1, width: null, min: 100)]),
        ],
      ]),
    );
  });
}

/// _PlaceGroup is where a layer sits on the body: across, down and how big,
/// as shares of the sprite -- a mouth on the face. A sprite with directions
/// has a second place for its side view, used facing either side.
class _PlaceGroup extends StatefulWidget {
  final SpriteElement layer;
  final bool sides;
  final void Function(SpriteElement) write;
  final VoidCallback commit;
  const _PlaceGroup(
      {required this.layer, required this.sides, required this.write, required this.commit, super.key});

  @override
  State<_PlaceGroup> createState() => _PlaceGroupState();
}

class _PlaceGroupState extends State<_PlaceGroup> {
  bool _side = false;

  @override
  Widget build(BuildContext context) {
    var layer = widget.layer;
    var side = widget.sides && _side;
    var p = (side ? layer.placeSide ?? layer.place : layer.place) ?? const Rect.fromLTWH(0, 0, 1, 1);
    var aspect = p.height / math.max(0.0001, p.width);
    SpriteElement placed(double cx, double cy, double w) {
      var h = w * aspect;
      var r = Rect.fromLTWH(cx - w / 2, cy - h / 2, w, h);
      return side ? layer.copyWith(placeSide: r) : layer.copyWith(place: r);
    }

    var turn = side && layer.placeSide != null ? layer.turnSide : layer.turn;
    SpriteElement turned(double t) {
      // Turned for the side: its side place set apart, from the front's.
      if (side) return layer.copyWith(placeSide: layer.placeSide ?? p, turnSide: t);
      return layer.copyWith(place: p, turn: t);
    }

    return CanvasControlGroup(
      key: const ValueKey("spritePlaceGroup"),
      label: "On the body",
      help: "Where this part is drawn on the sprite, how big and how turned: a "
          "mouth on the face. Across and down are its middle; size is its width, "
          "both as a share of the sprite. Or open one of its frames (the pencil "
          "on a frame) and move, size and turn it on the canvas with its "
          "handles. With directions, its place for the side view "
          "is set apart (drawn facing right; facing left, mirrored); a mouth "
          "is not drawn while the sprite faces away.",
      children: [
        if (widget.sides)
          CanvasSegmented<bool>(
            key: const ValueKey("spritePlaceView"),
            options: const [(false, "Front"), (true, "Side")],
            value: side,
            keyOf: (v) => v ? "spritePlaceSide" : "spritePlaceFront",
            onChanged: (v) => setState(() => _side = v),
          ),
        for (var (key, label, value, lo, hi, set) in [
          ("spritePlaceX", "Across", p.center.dx * 100, -50.0, 150.0, (double v) => placed(v / 100, p.center.dy, p.width)),
          ("spritePlaceY", "Down", p.center.dy * 100, -50.0, 150.0, (double v) => placed(p.center.dx, v / 100, p.width)),
          ("spritePlaceSize", "Size", p.width * 100, 2.0, 150.0, (double v) => placed(p.center.dx, p.center.dy, v / 100)),
        ])
          CanvasStepper(
            key: ValueKey(key),
            label: label,
            value: value,
            min: lo,
            max: hi,
            step: 1,
            suffix: "%",
            onChanged: (v) => widget.write(set(v)),
            onCommit: widget.commit,
          ),
        CanvasStepper(
          key: const ValueKey("spritePlaceTurn"),
          label: "Turn",
          value: turn,
          min: -180,
          max: 180,
          step: 1,
          suffix: "°",
          defaultValue: 0,
          onChanged: (v) => widget.write(turned(v)),
          onCommit: widget.commit,
        ),
        if (side && layer.placeSide != null)
          CanvasTextButton(
            key: const ValueKey("spritePlaceSideSame"),
            label: "Same as the front",
            icon: Icons.undo,
            onPressed: () {
              widget.write(layer.copyWith(noSidePlace: true));
              widget.commit();
            },
          )
        else if (!side && layer.place != null)
          CanvasTextButton(
            key: const ValueKey("spritePlaceWhole"),
            label: "As big as the body",
            icon: Icons.fit_screen_outlined,
            onPressed: () {
              widget.write(layer.copyWith(wholeBox: true));
              widget.commit();
            },
          ),
      ],
    );
  }
}

/// SpriteCanvasDrawings makes drawings on the canvas -- Vector elements --
/// frames of a sprite's part, each named for what it is: see
/// CanvasController.framesFromDrawings.
class SpriteCanvasDrawings extends StatefulWidget {
  final CanvasController controller;
  final SpriteElement sprite;

  /// part is the sprite itself or one of its layers.
  final SpriteElement part;
  const SpriteCanvasDrawings({required this.controller, required this.sprite, required this.part, super.key});

  @override
  State<SpriteCanvasDrawings> createState() => _SpriteCanvasDrawingsState();
}

class _SpriteCanvasDrawingsState extends State<SpriteCanvasDrawings> {
  Set<String>? _chosen;
  bool _takeOff = true, _replace = false;
  String _said = "";

  @override
  Widget build(BuildContext context) {
    var c = widget.controller;
    var editing = c.spriteFrameEditing?.vector;
    var drawings = [
      for (var e in c.document.elements)
        if (e is VectorElement && e.id != editing) e
    ];
    // At first: the drawings picked on the canvas, else every one.
    var picked = {for (var d in drawings) if (c.selection.contains(d.id)) d.id};
    var chosen = _chosen ??= picked.isNotEmpty ? picked : {for (var d in drawings) d.id};
    chosen.removeWhere((id) => !drawings.any((d) => d.id == id));
    var part = widget.part;
    var has = part.drawsVectors && part.hasFrames;
    return CanvasControlGroup(
      key: const ValueKey("spriteCanvasDrawingsGroup"),
      label: "Drawings on the canvas",
      help: "Each drawing picked becomes a frame, named for what it is: Front, "
          "Back and Side face that way; Walk 1, Walk 2 make a walk; Idle blink "
          "is idle's blink; for a mouth, Rest, Closed, Open, Wide, Round, "
          "Pucker, Teeth, Lip and Tongue. They keep their sizes against each "
          "other. A mouth drawn over the sprite is put where it was drawn.",
      children: [
        if (drawings.isEmpty)
          const CanvasStatus("No drawings on the canvas yet: add a Vector element and draw, "
              "one for each frame (duplicate one to start the next).")
        else
          for (var d in drawings)
            CanvasToggle(
              key: ValueKey("spriteCanvasDrawing-${d.id}"),
              label: d.name.isEmpty ? "Drawing" : d.name,
              value: chosen.contains(d.id),
              onChanged: (on) => setState(() => on ? chosen.add(d.id) : chosen.remove(d.id)),
            ),
        CanvasToggle(
          key: const ValueKey("spriteCanvasTakeOff"),
          label: "Take them off the canvas",
          value: _takeOff,
          onChanged: (v) => setState(() => _takeOff = v),
        ),
        if (has)
          CanvasToggle(
            key: const ValueKey("spriteCanvasReplace"),
            label: "In place of its ${part.frameCount} frames",
            value: _replace,
            onChanged: (v) => setState(() => _replace = v),
          ),
        CanvasTextButton(
          key: const ValueKey("spriteCanvasMake"),
          label: chosen.length == 1 ? "Make a frame of it" : "Make ${chosen.length} frames",
          icon: Icons.auto_awesome_motion_outlined,
          primary: true,
          onPressed: chosen.isEmpty
              ? null
              : () async {
                  var ids = [for (var d in drawings) if (chosen.contains(d.id)) d.id];
                  var problem = await c.framesFromDrawings(widget.sprite.id, part.id, ids,
                      replace: _replace, takeOff: _takeOff);
                  if (!mounted) return;
                  setState(() {
                    _said = problem ?? "${ids.length} frame${ids.length == 1 ? "" : "s"} made.";
                    _chosen = null;
                  });
                },
        ),
        if (_said.isNotEmpty) CanvasStatus(_said),
      ],
    );
  }
}

/// _storeDrawings stores [files] (.svg) in the Vectors store, in name
/// order: their ids and the first one's size, or what went wrong.
Future<(List<String>, Size?, String?)> _storeDrawings(List<String> files) async {
  var sorted = [...files]..sort((a, b) => path.basenameWithoutExtension(a).compareTo(path.basenameWithoutExtension(b)));
  var ids = <String>[];
  Size? size;
  for (var f in sorted) {
    String text;
    try {
      text = await File(f).readAsString();
    } on FileSystemException {
      return (ids, size, "${path.basename(f)} could not be opened.");
    }
    var read = importSvg(text);
    if (read == null || read.viewBox.isEmpty) return (ids, size, "${path.basename(f)} could not be read as a drawing.");
    size ??= read.viewBox.size;
    var id = await CanvasMedia.saveVector(utf8.encode(text));
    if (id == null) return (ids, size, "${path.basename(f)} could not be stored.");
    ids.add(id);
  }
  return (ids, size, null);
}

/// drawingNames are what a talking character's drawings' file names say:
/// for each, the animation it is in (a leading "00-" and a trailing number
/// left out: walk-1, walk-2 are walk) and whether it is that animation's
/// blink (idle-blink, scrollBlink; a lone "blink" is idle's).
List<({String action, bool blink})> drawingNames(List<String> files) => [
      for (var f in files)
        () {
          var base = path.basenameWithoutExtension(f).replaceFirst(RegExp(r"^\d+[-_ ]*"), "");
          var blink = base.toLowerCase().endsWith("blink");
          if (blink) base = base.substring(0, base.length - 5);
          base = base.replaceFirst(RegExp(r"[-_ ]*\d+$"), "").replaceFirst(RegExp(r"[-_ ]+$"), "");
          return (action: base.isEmpty ? "idle" : base, blink: blink);
        }(),
    ];

/// spriteFromFolder is [e] made a talking character from folder [dir]: its
/// body from the drawings in body/ (or the folder itself), each animation
/// from their names (see drawingNames), and a Mouth part from mouth/, each
/// drawing named for its shape, mapped by name. Its earlier frames, layers
/// and animations are replaced.
Future<(SpriteElement?, String)> spriteFromFolder(SpriteElement e, String dir) async {
  List<String> svgs(String d) {
    var folder = Directory(d);
    if (!folder.existsSync()) return const [];
    return [
      for (var f in folder.listSync())
        if (f is File && f.path.toLowerCase().endsWith(".svg")) f.path
    ]..sort((a, b) => path.basenameWithoutExtension(a).compareTo(path.basenameWithoutExtension(b)));
  }

  var bodyFiles = svgs(path.join(dir, "body"));
  if (bodyFiles.isEmpty) bodyFiles = svgs(dir);
  var mouthFiles = svgs(path.join(dir, "mouth"));
  if (bodyFiles.isEmpty) return (null, "No drawings (.svg) in that folder or its body/ folder.");
  var (bodyIds, size, problem) = await _storeDrawings(bodyFiles);
  if (problem != null || size == null) return (null, problem ?? "The drawings could not be read.");
  // Animations in the order their first drawing comes.
  var names = drawingNames(bodyFiles);
  var frames = <String, List<int>>{};
  var blinks = <String, int>{};
  for (var (i, n) in names.indexed) {
    if (n.blink) {
      blinks[n.action] = i;
    } else {
      frames.putIfAbsent(n.action, () => []).add(i);
    }
  }
  var actions = [
    for (var MapEntry(key: name, value: list) in frames.entries)
      SpriteAction(name,
          frames: {SpriteFacing.front: list},
          fps: 8,
          blink: blinks[name] == null ? const [] : [blinks[name]!],
          blinkEvery: 3.5),
  ];
  var layers = [for (var l in e.layers) if (!l.isMouth && l.name != "Mouth") l];
  if (mouthFiles.isNotEmpty) {
    var (mouthIds, mouthSize, mouthProblem) = await _storeDrawings(mouthFiles);
    if (mouthProblem != null) return (null, mouthProblem);
    var mouthNames = drawingNames(mouthFiles);
    var mouth = SpriteElement(ElementBase(id: "${e.id}-mouth", name: "Mouth"),
        vectorFrames: mouthIds,
        sheetW: (mouthSize ?? size).width.round(),
        sheetH: (mouthSize ?? size).height.round(),
        actions: [
          for (var (i, n) in mouthNames.indexed) SpriteAction(n.action, frames: {SpriteFacing.front: [i]})
        ],
        action: mouthNames.any((n) => n.action == "rest") ? "rest" : mouthNames.first.action,
        pixelArt: false);
    layers.add(mouth.copyWith(mouths: mouth.mouthsGuessed));
  }
  var made = e.copyWith(
      sheet: "",
      vectorFrames: bodyIds,
      sheetW: size.width.round(),
      sheetH: size.height.round(),
      rects: const [],
      columns: 1,
      rows: 1,
      actions: actions,
      action: frames.containsKey("idle") ? "idle" : actions.first.name,
      cues: const [],
      pixelArt: false,
      layers: layers);
  var mouthed = layers.where((l) => l.isMouth).firstOrNull;
  return (
    made,
    "${bodyIds.length} drawings, ${actions.length} animations"
        "${mouthed == null ? "" : ", and a mouth with ${mouthed.mouths.length} of its 9 shapes"}."
  );
}

/// spriteFromDrawings is [s] with [files] (.svg, in name order) as its
/// frames, stored in the Vectors store, and what to tell the user. Its
/// animations are kept; one with none gets one playing them all.
Future<(SpriteElement?, String)> spriteFromDrawings(SpriteElement s, List<String> files) async {
  var sorted = [...files]..sort((a, b) => path.basenameWithoutExtension(a).compareTo(path.basenameWithoutExtension(b)));
  var ids = <String>[];
  Size? size;
  for (var f in sorted) {
    String text;
    try {
      text = await File(f).readAsString();
    } on FileSystemException {
      return (null, "${path.basename(f)} could not be opened.");
    }
    var read = importSvg(text);
    if (read == null || read.viewBox.isEmpty) return (null, "${path.basename(f)} could not be read as a drawing.");
    size ??= read.viewBox.size;
    var id = await CanvasMedia.saveVector(utf8.encode(text));
    if (id == null) return (null, "${path.basename(f)} could not be stored.");
    ids.add(id);
  }
  if (ids.isEmpty || size == null) return (null, "No drawings were picked.");
  var actions = s.actions.isNotEmpty
      ? s.actions
      : [SpriteAction("Animation 1", frames: {SpriteFacing.front: [for (var i = 0; i < ids.length; i++) i]})];
  var made = s.copyWith(
      sheet: "",
      vectorFrames: ids,
      sheetW: size.width.round(),
      sheetH: size.height.round(),
      rects: const [],
      columns: 1,
      rows: 1,
      actions: actions,
      action: s.action.isEmpty ? actions.first.name : null,
      pixelArt: false);
  return (made, "${ids.length} drawings, one a frame.");
}

/// _paintGroup is pixel painting on the frames: tool, colour, size, the
/// frame, onion skin, and adding or copying frames.
Widget _paintGroup(CanvasController controller, SpriteElement e, SpritePaintSession? painting) {
  return CanvasControlGroup(
    key: const ValueKey("spritePaintGroup"),
    label: "Paint frames",
    help: "Paint the frames pixel by pixel, right on the sprite on the "
        "canvas: the frame shown big, the one before it faint under it. Each "
        "stroke is one undo.",
    children: [
      CanvasToggle(
        key: const ValueKey("spritePaintOn"),
        label: "Paint on the canvas",
        value: painting != null,
        onChanged: (v) => controller.paintSprite(v ? e.id : null),
      ),
      if (painting != null) ...[
        CanvasTiles<SpriteTool>(
          key: const ValueKey("spritePaintTools"),
          columns: 5,
          previewHeight: 24,
          tiles: [
            for (var t in SpriteTool.values)
              CanvasTile(t, t.label,
                  icon: switch (t) {
                    SpriteTool.pencil => Icons.edit,
                    SpriteTool.eraser => Icons.auto_fix_normal,
                    SpriteTool.fill => Icons.format_color_fill,
                    SpriteTool.picker => Icons.colorize,
                    SpriteTool.line => Icons.horizontal_rule,
                  }),
          ],
          selected: (t) => t == painting.tool,
          keyOf: (t) => "spritePaintTool-${t.name}",
          onPick: (t) => painting.set(tool: t),
        ),
        CanvasColorButton(
          key: const ValueKey("spritePaintColour"),
          label: "Colour",
          color: painting.colour,
          onChanged: (c) => painting.set(colour: c),
        ),
        CanvasStepper(
          key: const ValueKey("spritePaintSize"),
          label: "Size",
          value: painting.size.toDouble(),
          min: 1,
          max: 16,
          step: 1,
          defaultValue: 1,
          onChanged: (v) => painting.set(size: v.round()),
        ),
        CanvasStepper(
          key: const ValueKey("spritePaintFrame"),
          label: "Frame",
          value: painting.frame + 1.0,
          min: 1,
          max: math.max(1, e.frameCount).toDouble(),
          step: 1,
          onChanged: (v) => painting.set(frame: v.round() - 1),
        ),
        CanvasToggle(
          key: const ValueKey("spritePaintOnion"),
          label: "Show the frame before",
          value: painting.onion,
          onChanged: (v) => painting.set(onion: v),
        ),
        CanvasToggle(
          key: const ValueKey("spritePaintGrid"),
          label: "Rule the pixels",
          value: painting.grid,
          onChanged: (v) => painting.set(grid: v),
        ),
        if (e.rects.isEmpty) ...[
          CanvasTextButton(
            key: const ValueKey("spritePaintAddFrame"),
            label: "Add a frame",
            icon: Icons.add_box_outlined,
            onPressed: () => painting.addFrame(),
          ),
          CanvasTextButton(
            key: const ValueKey("spritePaintCopyFrame"),
            label: "Copy this frame to a new one",
            icon: Icons.copy_all_outlined,
            onPressed: () => painting.addFrame(copy: true),
          ),
        ],
      ],
    ],
  );
}

/// BlankSheetMaker makes a new clear sheet to paint: so many frames of so
/// many pixels.
class BlankSheetMaker extends StatefulWidget {
  final CanvasController controller;
  final SpriteElement sprite;
  const BlankSheetMaker({required this.controller, required this.sprite, super.key});

  @override
  State<BlankSheetMaker> createState() => BlankSheetMakerState();
}

class BlankSheetMakerState extends State<BlankSheetMaker> {
  int _w = 32, _h = 32, _count = 4;

  Future<void> make() async {
    var c = widget.controller;
    var made = await blankSprite(c, widget.sprite, _w, _h, _count);
    if (made == null) return;
    c.beginInteraction();
    var box = made.base;
    c.replaceElement(made.rebase(box.copyWith(width: box.height * _w / _h, lockAspect: true)));
    c.endInteraction();
    c.paintSprite(made.id);
  }

  @override
  Widget build(BuildContext context) => CanvasControlGroup(
        key: const ValueKey("spriteBlankGroup"),
        label: "Or paint one",
        help: "A clear sheet of frames to paint pixel by pixel, on the canvas.",
        children: [
          CanvasStepper(
            key: const ValueKey("spriteBlankWidth"),
            label: "Width",
            value: _w.toDouble(),
            min: 4,
            max: 256,
            step: 1,
            suffix: " px",
            onChanged: (v) => setState(() => _w = v.round()),
          ),
          CanvasStepper(
            key: const ValueKey("spriteBlankHeight"),
            label: "Height",
            value: _h.toDouble(),
            min: 4,
            max: 256,
            step: 1,
            suffix: " px",
            onChanged: (v) => setState(() => _h = v.round()),
          ),
          CanvasStepper(
            key: const ValueKey("spriteBlankFrames"),
            label: "Frames",
            value: _count.toDouble(),
            min: 1,
            max: 32,
            step: 1,
            onChanged: (v) => setState(() => _count = v.round()),
          ),
          CanvasTextButton(
            key: const ValueKey("spriteBlankMake"),
            label: "Paint a new sheet",
            icon: Icons.brush_outlined,
            primary: true,
            onPressed: make,
          ),
        ],
      );
}

/// AnimationsEditor is the sprite's animations, as Godot's sprite frames
/// editor: a preview, its frames in order, speed and looping; a figure's
/// per facing.
class AnimationsEditor extends StatefulWidget {
  final CanvasController controller;
  final SpriteElement sprite;
  final SettingsWrite write;
  final VoidCallback commit;
  /// cards is whether the animations are picked from cards above it, so its
  /// own Animation dropdown is left out.
  final bool cards;
  const AnimationsEditor(
      {required this.controller,
      required this.sprite,
      required this.write,
      required this.commit,
      this.cards = false,
      super.key});

  @override
  State<AnimationsEditor> createState() => AnimationsEditorState();
}

/// _spaced is [children] with room between them, in the panel ([on]):
/// controls laid one under another, not run together.
List<Widget> _spaced(bool on, List<Widget> children) => !on
    ? children
    : [
        for (var (i, w) in children.indexed) ...[
          if (i > 0) const SizedBox(height: 12),
          w,
        ],
      ];

class AnimationsEditorState extends State<AnimationsEditor> {
  /// _picked is the picked strip frame, by its place.
  int _picked = -1;
  String _typed = "";

  SpriteElement get e => widget.sprite;

  void _now(SpriteElement next) {
    widget.controller.beginInteraction();
    widget.write(next);
    widget.commit();
  }

  SpriteFacing get _face => e.directions ? e.facing : SpriteFacing.front;

  /// _rename renames [action] as typed: its cues follow it.
  void _rename(SpriteAction action, Set<String> names) {
    var name = _typed.trim();
    if (name.isEmpty || name == action.name || names.contains(name)) return;
    _now(e.withAction(action.copyWith(name: name), replacing: action.name).copyWith(
        action: name,
        cues: [
          for (var c in e.cues) (frame: c.frame, action: c.action == action.name ? name : c.action, facing: c.facing)
        ]));
  }

  void _copy(SpriteAction action, Set<String> names) {
    var name = "${action.name} copy";
    var n = 2;
    while (names.contains(name)) {
      name = "${action.name} copy ${n++}";
    }
    _now(e.withAction(action.copyWith(name: name)).copyWith(action: name));
  }

  void _remove(SpriteAction action) {
    var rest = [for (var a in e.actions) if (a.name != action.name) a];
    _now(e.copyWith(
        actions: rest, action: rest.first.name, cues: [for (var c in e.cues) if (c.action != action.name) c]));
  }

  @override
  Widget build(BuildContext context) {
    var theme = ThemeNotifier.of(context);
    var action = e.actionNamed(e.action) ?? e.actions.firstOrNull;
    var names = {for (var a in e.actions) a.name};
    String fresh() {
      var n = 1;
      while (names.contains("Animation $n")) {
        n++;
      }
      return "Animation $n";
    }

    var (shown, flipped) = action?.framesFor(_face, mirrorSides: e.mirrorSides) ?? (const <int>[], false);
    var own = action?.frames[_face] ?? const <int>[];
    var picked = _picked >= 0 && _picked < own.length ? _picked : -1;
    void setFrames(List<int> list, {int? pick}) {
      if (action == null) return;
      setState(() => _picked = pick ?? -1);
      _now(e.withAction(action.withFrames(_face, list)));
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _spaced(widget.cards, [
      CanvasControlGroup(
        key: const ValueKey("spriteActionGroup"),
        label: widget.cards && action != null ? "Frames in ${action.name}" : "Animation",
        help: "What it plays: walk, flicker, spin, open. Each is a run of the "
            "sheet's frames at its own speed. Turn on directions for a "
            "figure, to give each way it faces frames of its own.",
        children: [
          if (!widget.cards)
          CanvasDropdown<String>(
            key: const ValueKey("spriteAction"),
            label: "Animation",
            value: action?.name ?? "",
            options: [
              if (action == null) ("", "None"),
              for (var a in e.actions) (a.name, a.name),
            ],
            onChanged: (n) => _now(e.copyWith(action: n)),
          ),
          if (!widget.cards)
          CanvasDropdown<String>(
            key: const ValueKey("spriteActionAdd"),
            label: "Add",
            value: "",
            options: [
              ("", "Add an animation…"),
              ("+", "A new one"),
              for (var n in spriteActionNames)
                if (!names.contains(n)) (n, n),
            ],
            onChanged: (n) {
              if (n.isEmpty) return;
              var name = n == "+" ? fresh() : n;
              _now(e.withAction(SpriteAction(name)).copyWith(action: name));
            },
          ),
          if (action != null && widget.cards)
            panelRow([
              (
                CanvasTextField(
                  key: ValueKey("spriteActionName-${action.name}"),
                  label: "Name",
                  value: action.name,
                  onChanged: (v) => _typed = v,
                  onCommit: () => _rename(action, names),
                ),
                flex: 1,
                width: null,
                min: 90
              ),
              (
                CanvasIconButton(
                  key: const ValueKey("spriteActionCopy"),
                  icon: Icons.copy_outlined,
                  tooltip: "Copy it",
                  onPressed: () => _copy(action, names),
                ),
                flex: 0,
                width: 34,
                min: 34
              ),
              (
                CanvasIconButton(
                  key: const ValueKey("spriteActionRemove"),
                  icon: Icons.delete_outline,
                  tooltip: "Delete it",
                  onPressed: e.actions.length > 1 ? () => _remove(action) : null,
                ),
                flex: 0,
                width: 34,
                min: 34
              ),
            ]),
          if (action != null && !widget.cards) ...[
            CanvasTextField(
              key: ValueKey("spriteActionName-${action.name}"),
              label: "Name",
              value: action.name,
              // Renamed once typed, not per letter: cues follow it.
              onChanged: (v) => _typed = v,
              onCommit: () => _rename(action, names),
            ),
            CanvasTextButton(
              key: const ValueKey("spriteActionCopy"),
              label: "Copy",
              icon: Icons.copy_outlined,
              onPressed: () => _copy(action, names),
            ),
            if (e.actions.length > 1)
              CanvasTextButton(
                key: const ValueKey("spriteActionRemove"),
                label: "Remove",
                icon: Icons.delete_outline,
                onPressed: () => _remove(action),
              ),
          ],
        ],
      ),
      if (action != null) ...[
        if (!widget.cards) ...[
        CanvasToggle(
          key: const ValueKey("spriteDirections"),
          label: "Directions: frames for each way it faces",
          value: e.directions,
          onChanged: (v) => _now(e.copyWith(directions: v)),
        ),
        if (e.directions)
          CanvasTiles<SpriteFacing>(
            key: const ValueKey("spriteFacing"),
            label: "Facing",
            columns: 4,
            previewHeight: 22,
            tiles: [
              for (var f in SpriteFacing.values)
                CanvasTile(f, f.label,
                    icon: switch (f) {
                      SpriteFacing.front => Icons.south,
                      SpriteFacing.back => Icons.north,
                      SpriteFacing.left => Icons.west,
                      SpriteFacing.right => Icons.east,
                    }),
            ],
            selected: (f) => f == e.facing,
            keyOf: (f) => "spriteFacing-${f.name}",
            onPick: (f) => _now(e.copyWith(facing: f)),
          ),
        ],
        // Playing as it will on the canvas -- in the panel, the header's.
        if (!widget.cards)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: SpritePreview(
              key: const ValueKey("spritePreview"),
              controller: widget.controller,
              sprite: e,
              frames: shown,
              flipped: flipped,
              fps: action.fps,
              loop: action.loop),
        ),
        SizedBox(
          height: 64,
          child: own.isEmpty
              ? Align(
                  alignment: Alignment.centerLeft,
                  child: CanvasStatus(shown.isEmpty
                      ? "No frames yet: click them on the sheet above, or use a row."
                      : flipped
                          ? "The other side, flipped. Click frames to give it its own."
                          : "The front's frames. Click frames to give it its own."))
              : ListView(
                  key: const ValueKey("spriteFrames"),
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (var (k, i) in own.indexed)
                      GestureDetector(
                        key: ValueKey("spriteFrame-$k"),
                        onTap: () => setState(() => _picked = k == picked ? -1 : k),
                        child: Container(
                          width: 52,
                          margin: const EdgeInsets.only(right: 4),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                                width: k == picked ? 2 : 1,
                                color: k == picked ? theme.colors.primary : theme.colors.outlineVariant),
                          ),
                          child: Column(children: [
                            Expanded(
                                child: SpriteFrameThumb(
                                    controller: widget.controller, sprite: e, index: i)),
                            Text("${k + 1}",
                                style: TextStyle(fontSize: 10, color: theme.colors.onSurfaceVariant)),
                          ]),
                        ),
                      ),
                  ],
                ),
        ),
        Wrap(spacing: 2, children: [
          CanvasIconButton(
            key: const ValueKey("spriteFrameEarlier"),
            icon: Icons.chevron_left,
            tooltip: "Move the picked frame earlier",
            onPressed: picked > 0
                ? () => setFrames([...own]
                  ..removeAt(picked)
                  ..insert(picked - 1, own[picked]), pick: picked - 1)
                : null,
          ),
          CanvasIconButton(
            key: const ValueKey("spriteFrameLater"),
            icon: Icons.chevron_right,
            tooltip: "Move the picked frame later",
            onPressed: picked >= 0 && picked < own.length - 1
                ? () => setFrames([...own]
                  ..removeAt(picked)
                  ..insert(picked + 1, own[picked]), pick: picked + 1)
                : null,
          ),
          CanvasIconButton(
            key: const ValueKey("spriteFrameCopy"),
            icon: Icons.copy_outlined,
            tooltip: "Play the picked frame twice",
            onPressed: picked >= 0
                ? () => setFrames([...own]..insert(picked + 1, own[picked]), pick: picked + 1)
                : null,
          ),
          CanvasIconButton(
            key: const ValueKey("spriteFrameRemove"),
            icon: Icons.delete_outline,
            tooltip: "Take the picked frame out",
            onPressed: picked >= 0 ? () => setFrames([...own]..removeAt(picked)) : null,
          ),
          CanvasIconButton(
            key: const ValueKey("spriteFramesClear"),
            icon: Icons.clear_all,
            tooltip: "Take every frame out",
            onPressed: own.isNotEmpty ? () => setFrames(const []) : null,
          ),
        ]),
        if (!e.drawsVectors)
        CanvasDropdown<int>(
          key: const ValueKey("spriteUseRow"),
          label: "Use a row",
          value: -1,
          options: [
            (-1, "Pick a row…"),
            if (e.rects.isEmpty)
              for (var r = 0; r < e.rows; r++) (r, "Row ${r + 1}"),
            (-2, "Every frame"),
          ],
          onChanged: (r) {
            if (r == -1) return;
            setFrames(r == -2 ? [for (var i = 0; i < e.frameCount; i++) i] : e.row(r));
          },
        ),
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
              onChanged: (v) => widget.write(e.withAction(action.copyWith(fps: v))),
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
              onChanged: (v) => _now(e.withAction(action.copyWith(loop: v))),
            ),
            flex: 1,
            width: null,
            min: 90
          ),
        ]),
        // Blinks: an eyes-shut frame shown now and then, at random -- the
        // frame and how often, side by side.
        panelRow([
          (
            CanvasDropdown<int>(
              key: const ValueKey("spriteBlink"),
              label: "Blink",
              value: action.blink.isEmpty ? -1 : action.blink.first,
              options: [
                (-1, "None"),
                for (var i = 0; i < e.frameCount; i++) (i, "Frame ${i + 1}"),
              ],
              onChanged: (i) => _now(e.withAction(action.copyWith(blink: i < 0 ? const [] : [i]))),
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
                onChanged: (v) => widget.write(e.withAction(action.copyWith(blinkEvery: v))),
                onCommit: widget.commit,
              ),
              flex: 1,
              width: null,
              min: 120
            ),
        ]),
        if (widget.cards)
          CanvasControlGroup(
            key: const ValueKey("spriteFacingGroup"),
            label: "Facing",
            help: "Which way it faces. With directions on, each animation has "
                "frames of its own for front, back and the sides; a side left "
                "empty is the other mirrored.",
            children: [
              CanvasToggle(
                key: const ValueKey("spriteDirections"),
                label: "Frames for each way it faces",
                value: e.directions,
                onChanged: (v) => _now(e.copyWith(directions: v)),
              ),
              if (e.directions)
                CanvasTiles<SpriteFacing>(
                  key: const ValueKey("spriteFacing"),
                  label: "Showing",
                  columns: 4,
                  previewHeight: 22,
                  tiles: [
                    for (var f in SpriteFacing.values)
                      CanvasTile(f, f.label,
                          icon: switch (f) {
                            SpriteFacing.front => Icons.south,
                            SpriteFacing.back => Icons.north,
                            SpriteFacing.left => Icons.west,
                            SpriteFacing.right => Icons.east,
                          }),
                  ],
                  selected: (f) => f == e.facing,
                  keyOf: (f) => "spriteFacing-${f.name}",
                  onPick: (f) => _now(e.copyWith(facing: f)),
                ),
              if (e.directions)
                CanvasToggle(
                  key: const ValueKey("spriteMirror"),
                  label: "Mirror an empty side",
                  value: e.mirrorSides,
                  onChanged: (v) => _now(e.copyWith(mirrorSides: v)),
                ),
              CanvasToggle(
                key: const ValueKey("spriteFaceTravel"),
                label: "Turns to face where it goes",
                value: e.faceTravel,
                onChanged: (v) => _now(e.copyWith(faceTravel: v)),
              ),
              if (e.faceTravel || !e.directions)
                CanvasDropdown<bool>(
                  key: const ValueKey("spriteDrawnLeft"),
                  label: "Drawn facing",
                  value: e.drawnLeft,
                  width: 110,
                  options: const [(false, "Right"), (true, "Left")],
                  onChanged: (v) => _now(e.copyWith(drawnLeft: v)),
                ),
            ],
          ),
        if (!widget.cards && e.directions)
          CanvasToggle(
            key: const ValueKey("spriteMirror"),
            label: "Mirror an empty side",
            value: e.mirrorSides,
            onChanged: (v) => _now(e.copyWith(mirrorSides: v)),
          ),
        // Turned the way it moves on the timeline (a patrol), and which way
        // its frames face, for what is mirrored.
        if (!widget.cards)
        CanvasToggle(
          key: const ValueKey("spriteFaceTravel"),
          label: "Turns to face where it goes",
          value: e.faceTravel,
          onChanged: (v) => _now(e.copyWith(faceTravel: v)),
        ),
        if (!widget.cards)
        CanvasDropdown<bool>(
          key: const ValueKey("spriteDrawnLeft"),
          label: "Drawn facing",
          value: e.drawnLeft,
          width: 110,
          options: const [(false, "Right"), (true, "Left")],
          onChanged: (v) => _now(e.copyWith(drawnLeft: v)),
        ),
      ],
    ]));
  }
}

/// SpriteFrameThumb is frame [index] of [sprite]'s sheet, fitted to it.
class SpriteFrameThumb extends StatelessWidget {
  final CanvasController controller;
  final SpriteElement sprite;
  final int index;
  final bool flipped;
  const SpriteFrameThumb(
      {required this.controller, required this.sprite, required this.index, this.flipped = false, super.key});

  /// The frames shown by what is drawn in them (spriteDrawnShare): a
  /// mouth drawn small on a big canvas fills its tile.
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([controller.images, spriteBoundsFound]),
        builder: (context, _) {
          var painting = controller.spritePaint;
          var live = painting != null && painting.id == sprite.id
              ? painting.view(sprite).live
              : null;
          var share = spriteDrawnShare(sprite, controller.images);
          if (sprite.drawsVectors) {
            return CustomPaint(
                size: Size.infinite, painter: _DrawingPainter(sprite, controller.images, index, flipped, share));
          }
          var image = live ?? controller.images.resolve(sprite.sheet, const BackgroundRemoval());
          return CustomPaint(
              size: Size.infinite,
              painter: _FramePainter(sprite, image, index, flipped, share));
        },
      );
}

/// _DrawingPainter is a sprite's frame that is a drawing.
class _DrawingPainter extends CustomPainter {
  final SpriteElement e;
  final CanvasImageSource images;
  final int index;
  final bool flipped;

  /// share is where its frames are drawn, which fills the tile; null, the
  /// whole frame does.
  final Rect? share;
  _DrawingPainter(this.e, this.images, this.index, this.flipped, this.share);

  @override
  void paint(Canvas canvas, Size size) {
    var tile = (Offset.zero & size).deflate(3);
    var drawing = e.drawsVectors && e.vectorFrames.isNotEmpty
        ? images.resolveVector(e.vectorFrames[index.clamp(0, e.vectorFrames.length - 1)])
        : null;
    if (share case var s? when drawing != null) {
      canvas.save();
      canvas.clipRect(tile);
      paintSpriteFrame(canvas, drawnBox(drawing.size, s, tile), e, index, flipped, images);
      canvas.restore();
      return;
    }
    paintSpriteFrame(canvas, tile, e, index, flipped, images);
  }

  @override
  bool shouldRepaint(_DrawingPainter old) =>
      old.e != e || old.index != index || old.flipped != flipped || old.share != share;
}

class _FramePainter extends CustomPainter {
  final SpriteElement e;
  final ui.Image? image;
  final int index;
  final bool flipped;
  final Rect? share;
  _FramePainter(this.e, this.image, this.index, this.flipped, this.share);

  @override
  void paint(Canvas canvas, Size size) {
    var img = image;
    if (img == null || e.frameCount == 0) return;
    var src = spriteSource(e, index.clamp(0, e.frameCount - 1), img);
    if (src.isEmpty) return;
    var tile = (Offset.zero & size).deflate(3);
    var dst = share == null ? spriteFit(src.size, tile) : drawnBox(src.size, share!, tile);
    canvas.clipRect(tile);
    if (flipped) {
      canvas.translate(dst.center.dx, 0);
      canvas.scale(-1, 1);
      canvas.translate(-dst.center.dx, 0);
    }
    canvas.drawImageRect(
        img, src, dst, Paint()..filterQuality = e.pixelArt ? FilterQuality.none : FilterQuality.medium);
  }

  @override
  bool shouldRepaint(_FramePainter old) =>
      !identical(old.e, e) ||
      old.image != image ||
      old.index != index ||
      old.flipped != flipped ||
      old.share != share;
}

/// SpritePreview plays [frames] of [sprite] at [fps], looping or once, with
/// a stop and start button.
class SpritePreview extends StatefulWidget {
  final CanvasController controller;
  final SpriteElement sprite;
  final List<int> frames;
  final bool flipped;
  final double fps;
  final bool loop;

  /// compact is the frame alone, filling its room, with play over it: the
  /// panel's header, where there is no room for the frame count beside it.
  final bool compact;
  const SpritePreview(
      {required this.controller,
      required this.sprite,
      required this.frames,
      required this.flipped,
      required this.fps,
      required this.loop,
      this.compact = false,
      super.key});

  @override
  State<SpritePreview> createState() => SpritePreviewState();
}

class SpritePreviewState extends State<SpritePreview> with SingleTickerProviderStateMixin {
  /// _ticker is made on first play, never while the panel is torn down.
  Ticker? _ticker;
  Duration _at = Duration.zero;

  /// _playing is whether it plays: not until asked, as Godot's preview, so
  /// an open panel is not left spinning.
  bool _playing = false;

  @override
  void dispose() {
    _ticker?.dispose();
    super.dispose();
  }

  /// _tick moves it on, rebuilding only when the shown frame changes; not
  /// looping, it stops on its last.
  void _tick(Duration t) {
    var list = widget.frames;
    int k(Duration d) => (d.inMicroseconds / 1e6 * widget.fps).floor();
    if (!widget.loop && list.isNotEmpty && k(t) >= list.length - 1) {
      _ticker?.stop();
      setState(() {
        _at = t;
        _playing = false;
      });
      return;
    }
    if (k(t) != k(_at)) setState(() => _at = t);
  }

  @override
  Widget build(BuildContext context) {
    var theme = ThemeNotifier.of(context);
    var list = widget.frames;
    var k = (_at.inMicroseconds / 1e6 * widget.fps).floor();
    var shown = list.isEmpty
        ? -1
        : list[widget.loop ? k % list.length : math.min(k, list.length - 1)];
    var play = CanvasIconButton(
      key: const ValueKey("spritePreviewPlay"),
      icon: _playing ? Icons.pause : Icons.play_arrow,
      tooltip: _playing ? "Stop the preview" : "Play the preview",
      onPressed: () {
        setState(() => _playing = !_playing);
        var ticker = _ticker ??= createTicker(_tick);
        if (_playing) {
          ticker.start();
        } else {
          ticker.stop();
        }
      },
    );
    if (widget.compact) {
      // As tall as the placeholder shown before it has frames.
      return AspectRatio(aspectRatio: 5 / 6, child: Stack(children: [
        Positioned.fill(
          child: Container(
            decoration: BoxDecoration(
              color: theme.colors.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: theme.colors.outlineVariant),
            ),
            child: shown < 0
                ? null
                : SpriteFrameThumb(
                    controller: widget.controller, sprite: widget.sprite, index: shown, flipped: widget.flipped),
          ),
        ),
        Positioned(right: 0, bottom: 0, child: play),
      ]));
    }
    return Row(children: [
      Container(
        width: 96,
        height: 96,
        decoration: BoxDecoration(
          color: theme.colors.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: theme.colors.outlineVariant),
        ),
        child: shown < 0
            ? null
            : SpriteFrameThumb(
                controller: widget.controller, sprite: widget.sprite, index: shown, flipped: widget.flipped),
      ),
      const SizedBox(width: 8),
      play,
      Expanded(
        child: Text(
            shown < 0 ? "" : "Frame ${list.indexOf(shown) + 1} of ${list.length}",
            style: TextStyle(fontSize: 11, color: theme.colors.onSurfaceVariant)),
      ),
    ]);
  }
}

/// _cuesGroup is where on the timeline it changes animation or turns.
Widget _cuesGroup(CanvasController controller, SpriteElement e, void Function(SpriteElement) now) {
  var frame = controller.frame;
  var here = e.cues.where((c) => c.frame == frame).firstOrNull;
  var turn = e.directions ? " facing ${e.facing.label.toLowerCase()}" : "";
  return CanvasControlGroup(
    key: const ValueKey("spriteCueGroup"),
    label: "Cues",
    help: "Where on the timeline it changes what it plays -- or, with "
        "directions, the way it faces: from the frame the playhead is on "
        "until the next cue.",
    children: [
      CanvasTextButton(
        key: const ValueKey("spriteCueAdd"),
        label: here == null ? "Cue ${e.action}$turn here" : "Change this cue",
        icon: Icons.add_alarm,
        onPressed: () => now(e.copyWith(cues: [
          for (var c in e.cues)
            if (c.frame != frame) c,
          (frame: frame, action: e.action, facing: e.directions ? e.facing : null),
        ]..sort((a, b) => a.frame.compareTo(b.frame)))),
      ),
      // Dragged onto the sprite's lane on the timeline, cued where dropped.
      const CanvasStatus("Or drag an animation onto its lane on the timeline:"),
      Wrap(spacing: 4, runSpacing: 4, children: [
        for (var a in e.actions)
          Draggable<SpriteCueDrag>(
            key: ValueKey("spriteCueDrag-${a.name}"),
            data: (part: e.id, action: a.name),
            feedback: Material(color: Colors.transparent, child: CanvasChip(label: a.name, here: true)),
            child: CanvasChip(label: a.name),
          ),
      ]),
      for (var (k, c) in e.cues.indexed)
        CanvasChip(
          key: ValueKey("spriteCue-$k"),
          label: "${c.frame}: ${c.action}${c.facing == null ? "" : " · ${c.facing!.label}"}",
          here: c.frame == frame,
          onRemove: () => now(e.copyWith(cues: [...e.cues]..removeAt(k))),
        ),
    ],
  );
}

/// SpriteSheetPicker imports a sheet: a picture, or a sheet's .json with
/// its picture beside it.
class SpriteSheetPicker extends StatefulWidget {
  final CanvasController controller;
  final SpriteElement sprite;

  /// place puts the sprite made in its place: null for the element itself
  /// (its box taking a frame's shape), else a layer's own.
  final void Function(SpriteElement made)? place;
  const SpriteSheetPicker({required this.controller, required this.sprite, this.place, super.key});

  @override
  State<SpriteSheetPicker> createState() => SpriteSheetPickerState();
}

class SpriteSheetPickerState extends State<SpriteSheetPicker> {
  String _said = "";

  Future<void> importFrom(String file) async {
    var (made, said) = await readSheet(widget.sprite, file);
    if (made != null && widget.place != null) {
      widget.place!(made);
    } else if (made != null) {
      var c = widget.controller;
      c.beginInteraction();
      // The box takes a frame's shape, keeping its height.
      var f = made.frameRect(0).size;
      var box = made.base;
      var width = f.height <= 0 ? box.width : box.height * f.width / f.height;
      c.replaceElement(made.rebase(box.copyWith(width: width, lockAspect: true)));
      c.endInteraction();
    }
    if (mounted) setState(() => _said = said);
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        CanvasTextButton(
          key: const ValueKey("spriteImport"),
          label: widget.sprite.hasSheet ? "Bring in another sheet…" : "Bring in a sprite sheet…",
          icon: Icons.file_open_outlined,
          primary: !widget.sprite.hasSheet,
          onPressed: () async {
            var picked = await FilePicker.platform.pickFiles(
              type: FileType.custom,
              allowedExtensions: const ["png", "gif", "webp", "jpg", "jpeg", "json"],
              withData: false,
            );
            var file = picked?.files.singleOrNull?.path;
            if (file != null) await importFrom(file);
          },
        ),
        CanvasStatus(_said.isNotEmpty
            ? _said
            : widget.sprite.hasSheet
                ? "Click a frame on the sheet to add it to the action, facing the way picked."
                : "A picture of the frames side by side, or an Aseprite or "
                    "TexturePacker .json with its picture beside it."),
      ]);
}

/// SpriteSheetView is the sheet with its frames marked and numbered, the
/// picked action's frames for the picked facing lit; a click adds one.
class SpriteSheetView extends StatelessWidget {
  final CanvasController controller;
  final SpriteElement sprite;
  final ValueChanged<int>? onTapFrame;
  const SpriteSheetView({required this.controller, required this.sprite, this.onTapFrame, super.key});

  @override
  Widget build(BuildContext context) {
    var theme = ThemeNotifier.of(context);
    var e = sprite;
    if (e.drawsVectors) {
      // Drawings: each its own tile, clicked to add it.
      var action = e.actionNamed(e.action) ?? e.actions.firstOrNull;
      var lit = (action?.framesFor(e.facing, mirrorSides: e.mirrorSides).$1 ?? const <int>[]).toSet();
      return Wrap(spacing: 4, runSpacing: 4, children: [
        for (var i = 0; i < e.frameCount; i++)
          GestureDetector(
            key: ValueKey("spriteDrawing-$i"),
            onTap: onTapFrame == null ? null : () => onTapFrame!(i),
            child: Container(
              width: 56,
              height: 66,
              decoration: BoxDecoration(
                color: theme.colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                    width: lit.contains(i) ? 2 : 1,
                    color: lit.contains(i) ? theme.colors.primary : theme.colors.outlineVariant),
              ),
              child: Column(children: [
                Expanded(child: SpriteFrameThumb(controller: controller, sprite: e, index: i)),
                Text("${i + 1}", style: TextStyle(fontSize: 10, color: theme.colors.onSurfaceVariant)),
              ]),
            ),
          ),
      ]);
    }
    return ListenableBuilder(
      listenable: controller.images,
      builder: (context, _) {
        var image = controller.images.resolve(e.sheet, const BackgroundRemoval());
        return LayoutBuilder(builder: (context, room) {
          var w = room.maxWidth.isFinite ? room.maxWidth : 300.0;
          var k = w / math.max(1, e.sheetW);
          var h = math.min(e.sheetH * k, 360.0);
          k = math.min(k, h / math.max(1, e.sheetH));
          var action = e.actionNamed(e.action) ?? e.actions.firstOrNull;
          var lit = action?.framesFor(e.facing, mirrorSides: e.mirrorSides).$1 ?? const <int>[];
          return GestureDetector(
            onTapUp: onTapFrame == null
                ? null
                : (d) {
                    var p = d.localPosition / k;
                    for (var i = 0; i < e.frameCount; i++) {
                      if (e.frameRect(i).contains(p)) {
                        onTapFrame!(i);
                        return;
                      }
                    }
                  },
            child: Container(
              height: e.sheetH * k,
              width: e.sheetW * k,
              alignment: Alignment.topLeft,
              decoration: BoxDecoration(
                  color: theme.colors.surfaceContainerHighest,
                  border: Border.all(color: theme.colors.outlineVariant)),
              child: CustomPaint(
                size: Size(e.sheetW * k, e.sheetH * k),
                painter: _SheetPainter(e, image, k, lit.toSet(), theme.colors.primary),
              ),
            ),
          );
        });
      },
    );
  }
}

class _SheetPainter extends CustomPainter {
  final SpriteElement e;
  final ui.Image? image;
  final double k;
  final Set<int> lit;
  final Color accent;
  _SheetPainter(this.e, this.image, this.k, this.lit, this.accent);

  @override
  void paint(Canvas canvas, Size size) {
    if (image case var img?) {
      canvas.drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
          Offset.zero & size, Paint()..filterQuality = e.pixelArt ? FilterQuality.none : FilterQuality.medium);
    }
    var line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = accent.withValues(alpha: 0.5);
    var on = Paint()..color = accent.withValues(alpha: 0.22);
    var tp = TextPainter(textDirection: TextDirection.ltr);
    for (var i = 0; i < e.frameCount; i++) {
      var r = e.frameRect(i);
      var s = Rect.fromLTWH(r.left * k, r.top * k, r.width * k, r.height * k);
      if (lit.contains(i)) canvas.drawRect(s, on);
      canvas.drawRect(s, line);
      if (s.width > 14 && s.height > 12) {
        tp.text = TextSpan(
            text: "${i + 1}",
            style: TextStyle(fontSize: 9, color: accent, fontWeight: FontWeight.w600));
        tp.layout();
        tp.paint(canvas, s.topLeft + const Offset(2, 1));
      }
    }
  }

  @override
  bool shouldRepaint(_SheetPainter old) =>
      !identical(old.e, e) || old.image != image || old.k != k || old.lit.length != lit.length;
}

