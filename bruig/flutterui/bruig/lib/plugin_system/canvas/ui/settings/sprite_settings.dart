import 'dart:io';
import 'dart:math' as math;
import 'dart:convert' show utf8;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/storage/tiled_maps.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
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
import 'package:bruig/plugin_system/canvas/ui/settings/element_sections.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_parts.dart';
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

  // What the panel shows: the sprite, or one of its layers, written back
  // into the sprite.
  var layerId = controller.spriteLayerShown(e.id);
  var layer = layerId == null ? null : e.layerById(layerId);
  var s = layer ?? e;
  void writeShown(CanvasElement next) => write(layer == null ? next : e.withLayer(next as SpriteElement));
  void nowShown(SpriteElement next) {
    begin();
    writeShown(next);
    commit();
  }

  /// freshShown is the shown part as it is now, after a wait.
  SpriteElement? freshShown() {
    var f = freshOf(controller, e);
    return layer == null ? f : f?.layerById(layer.id);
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

  var action = s.actionNamed(s.action) ?? s.actions.firstOrNull;
  var painting = layer == null && controller.spritePaint?.id == e.id ? controller.spritePaint : null;
  var part = layer == null ? "" : " · ${layer.name.isEmpty ? "Layer" : layer.name}";
  return [
    section(e, "spriteLayers",
        icon: Icons.layers_outlined,
        title: "Layers",
        summary: e.layers.isEmpty ? "One picture" : "${e.layers.length + 1} · showing ${layer == null ? "the body" : layer.name}",
        children: [_layersGroup(controller, e, layer, now)]),
    section(e, "spriteSheet",
        icon: Icons.grid_on,
        title: "Sheet$part",
        summary: s.drawsVectors
            ? "${s.frameCount} drawings"
            : s.hasSheet
                ? "${s.sheetName.isEmpty ? "Sheet" : s.sheetName} · ${s.frameCount} frames"
                : "None yet",
        initiallyOpen: true,
        children: [
          SpriteSheetPicker(
              key: ValueKey("spriteImport-${s.id}"),
              controller: controller,
              sprite: s,
              place: layer == null ? null : (made) => nowFresh((_) => made)),
          SpriteDrawingsPicker(
              key: ValueKey("spriteDrawings-${s.id}"),
              controller: controller,
              sprite: s,
              place: (made) => nowFresh((_) => made)),
          if (layer == null) ...[
            if (!e.hasSheet) BlankSheetMaker(key: ValueKey("spriteBlank-${e.id}"), controller: controller, sprite: e),
            CharacterSpriteMaker(key: ValueKey("spriteFromCharacter-${e.id}"), controller: controller, sprite: e),
            SpriteBuilderGroup(key: ValueKey("spriteBuilder-${e.id}"), controller: controller, sprite: e),
          ],
          if (s.hasFrames) ...[
            SpriteSheetView(
              key: const ValueKey("spriteSheetView"),
              controller: controller,
              sprite: s,
              onTapFrame: action == null
                  ? null
                  : (i) {
                      var face = s.directions ? s.facing : SpriteFacing.front;
                      var own = action.frames[face] ?? const <int>[];
                      nowShown(s.withAction(action.withFrames(face, [...own, i])));
                    },
            ),
            if (s.rects.isEmpty && !s.drawsVectors)
              CanvasControlGroup(
                key: const ValueKey("spriteGrid"),
                label: "Grid",
                help: "How the sheet is cut into frames: how many across and "
                    "down, how far in from the edge the first one starts, and "
                    "the gap between them, in the sheet's pixels.",
                children: [
                  for (var (key, label, value, max, set) in [
                    ("spriteColumns", "Across", s.columns.toDouble(), 64.0,
                        (double v) => s.copyWith(columns: v.round())),
                    ("spriteRows", "Down", s.rows.toDouble(), 64.0,
                        (double v) => s.copyWith(rows: v.round())),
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
                        // As it is now: the grid is found in the background.
                        if (freshShown() != null) {
                          nowFresh((f) => f.copyWith(columns: c, rows: r, margin: 0, spacing: 0));
                        }
                      }
                    },
                  ),
                ],
              ),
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
              onChanged: (c) =>
                  nowShown(c.toARGB32() == 0xFFFFFFFF ? s.copyWith(noTint: true) : s.copyWith(tint: c)),
            ),
          ],
        ]),
    section(e, "spriteActions",
        icon: Icons.movie_filter_outlined,
        title: "Animations$part",
        summary: action == null ? "None" : "${action.name}${s.directions ? " · ${s.facing.label}" : ""}",
        initiallyOpen: true,
        children: [
          if (s.hasFrames)
            AnimationsEditor(
                key: ValueKey("spriteAnimations-${s.id}"),
                controller: controller,
                sprite: s,
                write: writeShown,
                commit: commit)
          else
            const CanvasStatus("Bring in a sheet or drawings, or paint a new sheet: its frames are "
                "what each animation is played from."),
        ]),
    if (s.hasFrames && s.actions.isNotEmpty)
      section(e, "spriteMouth",
          icon: Icons.record_voice_over_outlined,
          title: "Mouth",
          summary: e.mouthLayer == null
              ? "None"
              : "${e.mouthLayer!.mouths.length} shapes · ${e.mouthLayer!.spoken.length} mouths",
          children: [
            _mouthGroup(controller, s, nowShown),
            if (layer == null) _voiceGroup(controller, e, now),
            LipSyncGroup(key: ValueKey("spriteLip-${e.id}"), controller: controller, character: e, keys: "sprite"),
          ]),
    if (layer == null && e.hasSheet)
      section(e, "spritePaint",
          icon: Icons.brush_outlined,
          title: "Paint",
          summary: painting == null ? "Off" : "Frame ${painting.frame + 1} · ${painting.tool.label}",
          children: [_paintGroup(controller, e, painting)]),
    if (s.hasSheet && s.actions.isNotEmpty)
      section(e, "spriteExport",
          icon: Icons.ios_share,
          title: "Save it out",
          summary: "Sheet and notes, or a GIF",
          children: [SpriteExportGroup(key: ValueKey("spriteExport-${s.id}"), controller: controller, sprite: s)]),
    if (s.hasFrames && s.actions.isNotEmpty)
      section(e, "spriteCues",
          icon: Icons.schedule,
          title: "On the timeline",
          summary: s.cues.isEmpty ? "One animation" : "${s.cues.length} cues",
          children: [
            _cuesGroup(controller, s, nowShown),
            if (layer == null) _WalkGroup(key: ValueKey("spriteWalk-${e.id}"), controller: controller, sprite: e),
          ]),
  ];
}

/// _layersGroup is which part the panel shows -- the sprite or a layer --
/// and the layers themselves: added, named, shown or hidden, raised,
/// lowered, taken off.
Widget _layersGroup(
    CanvasController controller, SpriteElement e, SpriteElement? layer, void Function(SpriteElement) now) {
  String freshId() {
    var ids = {for (var l in e.layers) l.id};
    var n = e.layers.length + 1;
    while (ids.contains("${e.id}-layer$n")) {
      n++;
    }
    return "${e.id}-layer$n";
  }

  var at = layer == null ? -1 : e.layers.indexWhere((l) => l.id == layer.id);
  // Renamed once typed, not per letter.
  var typed = layer?.name ?? "";
  void moved(int to) {
    var list = [...e.layers]..removeAt(at);
    list.insert(to, layer!);
    now(e.copyWith(layers: list));
  }

  return CanvasControlGroup(
    key: const ValueKey("spriteLayersGroup"),
    label: "Layers",
    help: "A cut-out character in parts: the body, with eyes or a mouth over "
        "it that change on their own while the body does something else. "
        "Each layer is drawn over the sprite in the same box, turned with it, "
        "with its own sheet or drawings, animations and cues. Pick one to "
        "show its settings below.",
    children: [
      CanvasDropdown<String>(
        key: const ValueKey("spriteLayerShown"),
        label: "Showing",
        value: layer?.id ?? "",
        width: 200,
        options: [
          ("", "The sprite (the body)"),
          for (var l in e.layers) (l.id, l.name.isEmpty ? "Layer" : l.name),
        ],
        onChanged: (id) => controller.showSpriteLayer(e.id, id.isEmpty ? null : id),
      ),
      CanvasTextButton(
        key: const ValueKey("spriteLayerAdd"),
        label: "Add a layer",
        icon: Icons.add,
        onPressed: () {
          var id = freshId();
          var names = {for (var l in e.layers) l.name};
          var name = names.contains("Mouth") || e.mouths.isNotEmpty ? "Layer ${e.layers.length + 1}" : "Mouth";
          now(e.withLayer(SpriteElement(ElementBase(id: id, name: name), pixelArt: e.pixelArt)));
          controller.showSpriteLayer(e.id, id);
        },
      ),
      if (layer != null) ...[
        CanvasTextField(
          key: ValueKey("spriteLayerName-${layer.id}"),
          label: "Name",
          value: layer.name,
          onChanged: (v) => typed = v,
          onCommit: () {
            var name = typed.trim();
            if (name.isNotEmpty && name != layer.name) now(e.withLayer(layer.rebase(layer.base.copyWith(name: name)) as SpriteElement));
          },
        ),
        CanvasToggle(
          key: const ValueKey("spriteLayerVisible"),
          label: "Shown",
          value: layer.visible,
          onChanged: (v) => now(e.withLayer(layer.rebase(layer.base.copyWith(visible: v)) as SpriteElement)),
        ),
        Wrap(spacing: 2, children: [
          CanvasIconButton(
            key: const ValueKey("spriteLayerDown"),
            icon: Icons.arrow_downward,
            tooltip: "Lower it: drawn earlier, under the layers above",
            onPressed: at > 0 ? () => moved(at - 1) : null,
          ),
          CanvasIconButton(
            key: const ValueKey("spriteLayerUp"),
            icon: Icons.arrow_upward,
            tooltip: "Raise it: drawn later, over the layers below",
            onPressed: at < e.layers.length - 1 ? () => moved(at + 1) : null,
          ),
          CanvasIconButton(
            key: const ValueKey("spriteLayerRemove"),
            icon: Icons.delete_outline,
            tooltip: "Take this layer off",
            onPressed: () {
              controller.showSpriteLayer(e.id, null);
              now(e.copyWith(layers: [for (var l in e.layers) if (l.id != layer.id) l]));
            },
          ),
        ]),
      ],
    ],
  );
}

/// _mouthGroup is [s]'s mouth map: which animation shows each mouth shape,
/// making it the mouth the lip sync moves.
Widget _mouthGroup(CanvasController controller, SpriteElement s, void Function(SpriteElement) now) {
  var guess = s.mouthsGuessed;
  return CanvasControlGroup(
    key: const ValueKey("spriteMouthGroup"),
    label: "Mouth shapes",
    help: "Which animation shows each of the nine mouths speech is drawn "
        "with, making this the mouth the lip sync moves. Rest is the mouth "
        "between words; a shape with nothing of its own closes the mouth. "
        "Animations named for the shapes (open, wide, or the letters A to H "
        "and X) are found by themselves.",
    children: [
      if (s.mouths.isEmpty && guess.isNotEmpty)
        CanvasTextButton(
          key: const ValueKey("spriteMouthGuess"),
          label: "Use the ${guess.length} found by name",
          icon: Icons.auto_fix_high,
          onPressed: () => now(s.copyWith(mouths: guess)),
        ),
      for (var shape in MouthShape.values)
        CanvasDropdown<String>(
          key: ValueKey("spriteMouth-${shape.name}"),
          label: "${shape.name[0].toUpperCase()}${shape.name.substring(1)} (${shape.sounds})",
          value: s.mouths[shape] ?? "",
          width: 200,
          options: [
            ("", "None"),
            for (var a in s.actions) (a.name, a.name),
          ],
          onChanged: (a) => now(s.copyWith(
              mouths: {
            for (var m in s.mouths.entries)
              if (m.key != shape) m.key: m.value,
            if (a.isNotEmpty) shape: a,
          })),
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
      CanvasStatus(v == null
          ? "None yet: the first conversation it is in gives it one."
          : "${v.voiceName.isEmpty ? "Built in" : v.voiceName} · ${v.engine.label}"),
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

/// spriteFromDrawings is [s] with [files] (.svg, in name order) as its
/// frames, stored in the Vectors store, and what to tell the user. Its
/// animations are kept; one with none gets one playing them all.
Future<(SpriteElement?, String)> spriteFromDrawings(SpriteElement s, List<String> files) async {
  var sorted = [...files]..sort((a, b) => path.basename(a).compareTo(path.basename(b)));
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
  const AnimationsEditor(
      {required this.controller,
      required this.sprite,
      required this.write,
      required this.commit,
      super.key});

  @override
  State<AnimationsEditor> createState() => AnimationsEditorState();
}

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

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      CanvasControlGroup(
        key: const ValueKey("spriteActionGroup"),
        label: "Animation",
        help: "What it plays: walk, flicker, spin, open. Each is a run of the "
            "sheet's frames at its own speed. Turn on directions for a "
            "figure, to give each way it faces frames of its own.",
        children: [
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
          if (action != null) ...[
            CanvasTextField(
              key: ValueKey("spriteActionName-${action.name}"),
              label: "Name",
              value: action.name,
              // Renamed once typed, not per letter: cues follow it.
              onChanged: (v) => _typed = v,
              onCommit: () {
                var name = _typed.trim();
                if (name.isEmpty || name == action.name || names.contains(name)) return;
                _now(e.withAction(action.copyWith(name: name), replacing: action.name).copyWith(
                    action: name,
                    cues: [
                      for (var c in e.cues)
                        (frame: c.frame, action: c.action == action.name ? name : c.action, facing: c.facing)
                    ]));
              },
            ),
            CanvasTextButton(
              key: const ValueKey("spriteActionCopy"),
              label: "Copy",
              icon: Icons.copy_outlined,
              onPressed: () {
                var name = "${action.name} copy";
                var n = 2;
                while (names.contains(name)) {
                  name = "${action.name} copy ${n++}";
                }
                _now(e.withAction(action.copyWith(name: name)).copyWith(action: name));
              },
            ),
            if (e.actions.length > 1)
              CanvasTextButton(
                key: const ValueKey("spriteActionRemove"),
                label: "Remove",
                icon: Icons.delete_outline,
                onPressed: () {
                  var rest = [for (var a in e.actions) if (a.name != action.name) a];
                  _now(e.copyWith(
                      actions: rest,
                      action: rest.first.name,
                      cues: [for (var c in e.cues) if (c.action != action.name) c]));
                },
              ),
          ],
        ],
      ),
      if (action != null) ...[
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
        // Playing as it will on the canvas.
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
        CanvasToggle(
          key: const ValueKey("spriteLoop"),
          label: "Loop",
          value: action.loop,
          onChanged: (v) => _now(e.withAction(action.copyWith(loop: v))),
        ),
        // Blinks: an eyes-shut frame shown now and then, at random.
        CanvasDropdown<int>(
          key: const ValueKey("spriteBlink"),
          label: "Blink",
          value: action.blink.isEmpty ? -1 : action.blink.first,
          width: 140,
          options: [
            (-1, "None"),
            for (var i = 0; i < e.frameCount; i++) (i, "Frame ${i + 1}"),
          ],
          onChanged: (i) => _now(e.withAction(action.copyWith(blink: i < 0 ? const [] : [i]))),
        ),
        if (action.blink.isNotEmpty)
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
        if (e.directions)
          CanvasToggle(
            key: const ValueKey("spriteMirror"),
            label: "Mirror an empty side",
            value: e.mirrorSides,
            onChanged: (v) => _now(e.copyWith(mirrorSides: v)),
          ),
        // Turned the way it moves on the timeline (a patrol), and which way
        // its frames face, for what is mirrored.
        CanvasToggle(
          key: const ValueKey("spriteFaceTravel"),
          label: "Turns to face where it goes",
          value: e.faceTravel,
          onChanged: (v) => _now(e.copyWith(faceTravel: v)),
        ),
        CanvasDropdown<bool>(
          key: const ValueKey("spriteDrawnLeft"),
          label: "Drawn facing",
          value: e.drawnLeft,
          width: 110,
          options: const [(false, "Right"), (true, "Left")],
          onChanged: (v) => _now(e.copyWith(drawnLeft: v)),
        ),
      ],
    ]);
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

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: controller.images,
        builder: (context, _) {
          var painting = controller.spritePaint;
          var live = painting != null && painting.id == sprite.id
              ? painting.view(sprite).live
              : null;
          if (sprite.drawsVectors) {
            return CustomPaint(size: Size.infinite, painter: _DrawingPainter(sprite, controller.images, index, flipped));
          }
          var image = live ?? controller.images.resolve(sprite.sheet, const BackgroundRemoval());
          return CustomPaint(
              size: Size.infinite,
              painter: _FramePainter(sprite, image, index, flipped));
        },
      );
}

/// _DrawingPainter is a sprite's frame that is a drawing.
class _DrawingPainter extends CustomPainter {
  final SpriteElement e;
  final CanvasImageSource images;
  final int index;
  final bool flipped;
  _DrawingPainter(this.e, this.images, this.index, this.flipped);

  @override
  void paint(Canvas canvas, Size size) =>
      paintSpriteFrame(canvas, (Offset.zero & size).deflate(3), e, index, flipped, images);

  @override
  bool shouldRepaint(_DrawingPainter old) => old.e != e || old.index != index || old.flipped != flipped;
}

class _FramePainter extends CustomPainter {
  final SpriteElement e;
  final ui.Image? image;
  final int index;
  final bool flipped;
  _FramePainter(this.e, this.image, this.index, this.flipped);

  @override
  void paint(Canvas canvas, Size size) {
    var img = image;
    if (img == null || e.frameCount == 0) return;
    var src = spriteSource(e, index.clamp(0, e.frameCount - 1), img);
    if (src.isEmpty) return;
    var dst = spriteFit(src.size, (Offset.zero & size).deflate(3));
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
      !identical(old.e, e) || old.image != image || old.index != index || old.flipped != flipped;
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
  const SpritePreview(
      {required this.controller,
      required this.sprite,
      required this.frames,
      required this.flipped,
      required this.fps,
      required this.loop,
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
      CanvasIconButton(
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
      ),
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

