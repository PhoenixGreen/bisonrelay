import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/colour_map.dart';
import 'package:bruig/plugin_system/canvas/model/eyes.dart';
import 'package:bruig/plugin_system/canvas/model/lip_sync.dart';
import 'package:bruig/plugin_system/canvas/model/speech_spec.dart';

// sprite_element.dart is the Sprite element: a sprite sheet sliced into
// frames (by a grid, or by the sheet's own notes) and its animations, each
// a run of frames at so many a second, optionally per facing. An animation
// is a SpriteAction, a name saved canvases keep.

/// SpriteFacing is a way a sprite faces: to or from the reader, or sideways.
enum SpriteFacing {
  front("Front"),
  back("Back"),
  left("Left"),
  right("Right");

  final String label;
  const SpriteFacing(this.label);

}

/// SpriteAction is one animation (stand, walk, jump): the frames for each
/// facing, how fast, and whether it loops.
class SpriteAction {
  final String name;
  final Map<SpriteFacing, List<int>> frames;
  final double fps;
  final bool loop;

  /// blink is the frames a blink shows (eyes shut), played over the action
  /// at random moments about every [blinkEvery] seconds; empty for none.
  /// A blink built into a loop comes round on the same beat for everyone;
  /// these come when they like, each sprite on its own times.
  final List<int> blink;
  final double blinkEvery;

  const SpriteAction(this.name,
      {this.frames = const {}, this.fps = 8, this.loop = true, this.blink = const [], this.blinkEvery = 4});

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = SpriteAction("");

  /// framesFor is the frames played facing [f], and whether drawn flipped. A
  /// side with none of its own is the other side mirrored; left with neither
  /// side is the front mirrored, since a pack's figure walks right in its
  /// frames.
  (List<int>, bool) framesFor(SpriteFacing f, {bool mirrorSides = true}) {
    var own = frames[f];
    if (own != null && own.isNotEmpty) return (own, false);
    if (mirrorSides && (f == SpriteFacing.left || f == SpriteFacing.right)) {
      var other = frames[f == SpriteFacing.left ? SpriteFacing.right : SpriteFacing.left];
      if (other != null && other.isNotEmpty) return (other, true);
      var front = frames[SpriteFacing.front];
      if (f == SpriteFacing.left && front != null && front.isNotEmpty) {
        return (front, true);
      }
    }
    for (var g in SpriteFacing.values) {
      var any = frames[g];
      if (any != null && any.isNotEmpty) return (any, false);
    }
    return (const [], false);
  }

  SpriteAction copyWith({
    String? name,
    Map<SpriteFacing, List<int>>? frames,
    double? fps,
    bool? loop,
    List<int>? blink,
    double? blinkEvery,
  }) =>
      SpriteAction(name ?? this.name,
          frames: frames ?? this.frames,
          fps: fps ?? this.fps,
          loop: loop ?? this.loop,
          blink: blink ?? this.blink,
          blinkEvery: blinkEvery ?? this.blinkEvery);

  SpriteAction withFrames(SpriteFacing f, List<int> list) =>
      copyWith(frames: {...frames, f: List.unmodifiable(list)});

  Map<String, dynamic> toJson() => {
        "name": name,
        "frames": {for (var e in frames.entries) e.key.name: e.value},
        "fps": fps,
        if (!loop) "loop": false,
        if (blink.isNotEmpty) "blink": blink,
        if (blink.isNotEmpty && blinkEvery != _defaults.blinkEvery) "blinkEvery": blinkEvery,
      };

  static SpriteAction? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    var name = json["name"];
    if (name is! String || name.isEmpty) return null;
    var frames = <SpriteFacing, List<int>>{};
    if (json["frames"] case Map raw) {
      for (var f in SpriteFacing.values) {
        if (raw[f.name] case List list) {
          frames[f] = [for (var v in list) if (v is num) v.toInt()];
        }
      }
    }
    return SpriteAction(name,
        frames: frames,
        fps: jsonDouble(json["fps"], _defaults.fps).clamp(0.5, 60.0),
        loop: jsonBool(json["loop"], true),
        blink: [
          if (json["blink"] case List list)
            for (var v in list.take(64))
              if (v is num) v.toInt()
        ],
        blinkEvery: jsonDouble(json["blinkEvery"], _defaults.blinkEvery).clamp(0.5, 60.0));
  }
}

/// SpriteCue is the action (and optionally facing) a sprite takes up on a
/// canvas frame, until the next cue.
typedef SpriteCue = ({int frame, String action, SpriteFacing? facing});

class SpriteElement extends CanvasElement {
  /// sheet is the stored picture id; sheetW and sheetH its size in pixels,
  /// kept so frames can be found without loading it.
  final String sheet;
  final String sheetName;
  final int sheetW;
  final int sheetH;

  /// columns and rows are the slicing grid; margin the inset of the first
  /// frame, spacing the gap between frames, in sheet pixels.
  final int columns;
  final int rows;
  final double margin;
  final double spacing;

  /// rects are the frames from the sheet's own notes (Aseprite,
  /// TexturePacker), used in place of the grid.
  final List<Rect> rects;

  final List<SpriteAction> actions;

  /// action is the action it takes, and cues where it changes.
  final String action;
  final List<SpriteCue> cues;

  /// pixelArt draws the frames' pixels as squares, not smoothed.
  final bool pixelArt;

  /// mirrorSides flips the other side for a side with no frames of its own.
  final bool mirrorSides;

  /// facing is the way it faces, until a cue turns it.
  final SpriteFacing facing;

  /// faceTravel faces it the way it moves across, held while it stands.
  final bool faceTravel;

  /// drawnLeft is whether front-only frames are drawn facing left (as
  /// Kenney's enemies are) rather than right, which flips the mirroring.
  final bool drawnLeft;

  /// directions is whether its animations have frames per facing (a
  /// figure) or one run whichever way (a flame).
  final bool directions;

  /// glow draws it as light: lightening what is under it, black as nothing.
  final bool glow;

  /// tint is laid over its colours (Godot's modulate), or null for none.
  final Color? tint;

  /// built is the builder's recipe (pieces and animations) when the builder
  /// made the sheet, so it can reopen with it. See sprite_builder.dart. Not
  /// put through mapColours: its colours are names of the builder's, and the
  /// sheet already drawn from them is a picture.
  final Map<String, dynamic>? built;

  /// drawn is the part of a frame anything is drawn in across all frames, as
  /// shares of a frame, or null if not measured: what a game touches, so a
  /// coin in a mostly empty square is not hit from a step away.
  final Rect? drawn;

  /// vectorFrames are drawings (ids in the Vectors store), one a frame, in
  /// place of a sheet: drawn at whatever size the sprite is shown, so sharp
  /// at any size and editable as drawings. sheetW and sheetH are then the
  /// drawings' size.
  final List<String> vectorFrames;

  /// layers are sprites drawn over this one in the same box, in order: a
  /// cut-out character's eyes or mouth, changing on cues of their own while
  /// the body does something else. A layer is a sprite in all but place: its
  /// box, movement and facing are this one's.
  final List<SpriteElement> layers;

  /// mouths is which animation shows each mouth shape, making this (or a
  /// layer) a mouth the lip sync can move; empty for none.
  final Map<MouthShape, String> mouths;

  /// spoken is the lip sync: a mouth shape from each frame until the next,
  /// shown in place of its own animation from the first. Kept apart from
  /// [cues], so syncing again replaces only the mouths.
  final List<MouthKey> spoken;

  /// eyes is which animation shows each look of the eyes, making this (or a
  /// layer) the eyes: blinking by itself now and then, and turned by
  /// [looked]. Empty for none. See eyes.dart.
  final Map<EyeShape, String> eyes;

  /// looked is the eyes' keys: a look from each frame until the next, as
  /// [spoken] is the mouth's; written by hand or by the lip sync.
  final List<EyeKey> looked;

  /// voice is how this character speaks -- engine, voice and feel, no lines
  /// -- so a conversation it is in speaks with it, and it keeps it from
  /// canvas to canvas; null for none yet.
  final SpeechSpec? voice;

  /// speaks is the sound (an Audio element's id) its lip sync was last made
  /// from, shown under its lip sync on the timeline; "" for none.
  final String speaks;

  /// place is where a layer is drawn on the sprite, as shares of its box
  /// (0 to 1 across and down): a mouth on the face; null for the whole box,
  /// as a layer drawn as big as the body is.
  final Rect? place;

  /// placeSide is where it is drawn while the sprite faces sideways (its
  /// side frames drawn facing right; facing left, mirrored); null for
  /// [place] whichever way it faces.
  final Rect? placeSide;

  /// turn and turnSide are how far a placed layer is turned, in degrees
  /// clockwise about its middle: facing front, and facing sideways.
  final double turn;
  final double turnSide;

  const SpriteElement(
    super.base, {
    this.sheet = "",
    this.sheetName = "",
    this.sheetW = 1,
    this.sheetH = 1,
    this.columns = 1,
    this.rows = 1,
    this.margin = 0,
    this.spacing = 0,
    this.rects = const [],
    this.actions = const [],
    this.action = "",
    this.cues = const [],
    this.pixelArt = true,
    this.mirrorSides = true,
    this.facing = SpriteFacing.front,
    this.faceTravel = false,
    this.drawnLeft = false,
    this.directions = false,
    this.glow = false,
    this.tint,
    this.built,
    this.drawn,
    this.vectorFrames = const [],
    this.layers = const [],
    this.mouths = const {},
    this.spoken = const [],
    this.eyes = const {},
    this.looked = const [],
    this.voice,
    this.speaks = "",
    this.place,
    this.placeSide,
    this.turn = 0,
    this.turnSide = 0,
  });

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = SpriteElement(ElementBase(id: ""));

  @override
  ElementKind get kind => ElementKind.sprite;

  bool get hasSheet => sheet.isNotEmpty;

  /// hasFrames is whether it has anything to show: a sheet or drawings.
  bool get hasFrames => sheet.isNotEmpty || vectorFrames.isNotEmpty;

  /// drawsVectors is whether its frames are drawings, not a sheet.
  bool get drawsVectors => vectorFrames.isNotEmpty;

  @override
  Set<String> get assetIds => {
        if (sheet.isNotEmpty) sheet,
        ...vectorFrames,
        for (var l in layers) ...l.assetIds,
      };

  /// isMouth is whether the lip sync can move it.
  bool get isMouth => mouths.isNotEmpty;

  /// isEyes is whether it is a character's eyes (see [eyes]).
  bool get isEyes => eyes.isNotEmpty;

  /// eyesLayer is its eyes: the first layer that is eyes, or this, or null.
  SpriteElement? get eyesLayer => layers.where((l) => l.isEyes).firstOrNull ?? (isEyes ? this : null);

  /// withLooked is this with [keys] as its eyes' keys, or unchanged with no
  /// eyes.
  SpriteElement withLooked(List<EyeKey> keys) {
    var eyes = eyesLayer;
    if (eyes == null) return this;
    if (identical(eyes, this)) return copyWith(looked: keys);
    return withLayer(eyes.copyWith(looked: keys));
  }

  /// eyesOn is the look the eyes show on [frame] of a canvas played at
  /// [frameRate], the frame it began, and its animation; null when it is not
  /// eyes. Its keys first; open between them, but for a blink now and then,
  /// each character on its own times.
  ({EyeShape shape, int from, String action})? eyesOn(int frame, int frameRate) {
    if (eyes.isEmpty) return null;
    var shape = EyeShape.open;
    var from = 0;
    for (var k in looked) {
      if (k.frame > frame) break;
      shape = k.shape;
      from = k.frame;
    }
    if (shape == EyeShape.open) {
      var rate = math.max(1, frameRate);
      if (_eyeBlinkAt(frame / rate) case var b?) {
        shape = eyeBlink[b];
        from = frame;
      }
    }
    var action = eyes[shape] ?? eyes[EyeShape.open];
    if (shape == EyeShape.half && eyes[EyeShape.half] == null) action = eyes[EyeShape.shut] ?? action;
    if (action == null || actionNamed(action) == null) return null;
    return (shape: shape, from: from, action: action);
  }

  /// _eyeBlinkAt is which of a blink's looks shows [seconds] in, or null
  /// between blinks: about every four seconds, at random, as blinkingAt.
  int? _eyeBlinkAt(double seconds) =>
      blinkingAt(seconds, const SpriteAction("", blink: [0, 1, 2], blinkEvery: 4));

  /// mouthLayer is what the lip sync moves: the first layer that is a mouth,
  /// or this, or null for neither.
  SpriteElement? get mouthLayer => layers.where((l) => l.isMouth).firstOrNull ?? (isMouth ? this : null);

  /// layerById is its layer [id], or null.
  SpriteElement? layerById(String id) => layers.where((l) => l.id == id).firstOrNull;

  /// withLayer is this with [layer] in place of the layer of its id, or
  /// added on top.
  SpriteElement withLayer(SpriteElement layer) => copyWith(layers: [
        if (layers.any((l) => l.id == layer.id))
          for (var l in layers) l.id == layer.id ? layer : l
        else ...[...layers, layer],
      ]);

  /// withSpoken is this with [keys] as the lip sync of its mouth (a layer,
  /// or itself), or unchanged when it has no mouth.
  SpriteElement withSpoken(List<MouthKey> keys) {
    var mouth = mouthLayer;
    if (mouth == null) return this;
    if (identical(mouth, this)) return copyWith(spoken: keys);
    return withLayer(mouth.copyWith(spoken: keys));
  }

  /// mouthOn is the mouth shape the lip sync shows on [frame] and the frame
  /// it began, or null before the first or with no animation for it.
  ({MouthShape shape, int from, String action})? mouthOn(int frame) {
    if (spoken.isEmpty || frame < spoken.first.frame) return null;
    MouthKey? on;
    for (var k in spoken) {
      if (k.frame > frame) break;
      on = k;
    }
    if (on == null) return null;
    var action = mouths[on.shape] ?? (on.shape == MouthShape.rest ? null : mouths[MouthShape.closed]);
    if (action == null || actionNamed(action) == null) return null;
    return (shape: on.shape, from: on.frame, action: action);
  }

  /// mouthsGuessed is a mouth map from its animations' names: each shape
  /// that an animation is named for, by its name ("open"), its letter ("C")
  /// or its sounds ("M B P").
  Map<MouthShape, String> get mouthsGuessed {
    String norm(String s) => s.toLowerCase().replaceAll(RegExp(r"[^a-z0-9]"), "");
    var out = <MouthShape, String>{};
    for (var shape in MouthShape.values) {
      var names = {norm(shape.name), norm(shape.letter), norm(shape.sounds), "mouth${norm(shape.name)}"};
      for (var a in actions) {
        if (names.contains(norm(a.name))) {
          out[shape] = a.name;
          break;
        }
      }
    }
    return out;
  }

  @override
  CanvasElement rebase(ElementBase base) => SpriteElement(base,
      sheet: sheet,
      sheetName: sheetName,
      sheetW: sheetW,
      sheetH: sheetH,
      columns: columns,
      rows: rows,
      margin: margin,
      spacing: spacing,
      rects: rects,
      actions: actions,
      action: action,
      cues: cues,
      pixelArt: pixelArt,
      mirrorSides: mirrorSides,
      facing: facing,
      faceTravel: faceTravel,
      drawnLeft: drawnLeft,
      directions: directions,
      glow: glow,
      tint: tint,
      built: built,
      drawn: drawn,
      vectorFrames: vectorFrames,
      layers: layers,
      mouths: mouths,
      spoken: spoken,
      eyes: eyes,
      looked: looked,
      voice: voice,
      speaks: speaks,
      place: place,
      placeSide: placeSide,
      turn: turn,
      turnSide: turnSide);

  /// frameCount is how many frames the sheet is sliced into.
  int get frameCount => drawsVectors
      ? vectorFrames.length
      : rects.isNotEmpty
          ? rects.length
          : columns * rows;

  /// cellSize is a grid frame's size, in the sheet's pixels.
  Size get cellSize => Size(
      math.max(1, (sheetW - margin * 2 - spacing * (columns - 1)) / columns),
      math.max(1, (sheetH - margin * 2 - spacing * (rows - 1)) / rows));

  /// frameRect is where frame [i] is on the sheet.
  Rect frameRect(int i) {
    if (drawsVectors) return Rect.fromLTWH(0, 0, sheetW.toDouble(), sheetH.toDouble());
    if (rects.isNotEmpty) return rects[i.clamp(0, rects.length - 1)];
    var c = cellSize;
    var col = i % columns, row = (i ~/ columns).clamp(0, rows - 1);
    return Rect.fromLTWH(
        margin + col * (c.width + spacing), margin + row * (c.height + spacing), c.width, c.height);
  }

  /// row is the frames of row [r] of the grid, left to right.
  List<int> row(int r) => [for (var c = 0; c < columns; c++) r * columns + c];

  SpriteAction? actionNamed(String name) =>
      actions.where((a) => a.name == name).firstOrNull;

  /// actionAt is the action on [frame]: the last cue's, or the one set.
  SpriteAction? actionAt(int frame) {
    var name = action;
    for (var c in cues) {
      if (c.frame <= frame) name = c.action;
    }
    return actionNamed(name) ?? actions.firstOrNull;
  }

  /// facingAt is the way it faces on [frame]: its travel with [faceTravel],
  /// else the last cue that turns it, or its own. [dxAt] is how far across it
  /// has been moved on a frame, clips included; without it, keyframes alone.
  SpriteFacing facingAt(int frame, {double Function(int frame)? dxAt}) {
    if (faceTravel) {
      if (_travelFacing(frame, dxAt) case var f?) return f;
    }
    if (!directions) return SpriteFacing.front;
    var f = facing;
    for (var c in cues) {
      if (c.frame <= frame && c.facing != null) f = c.facing!;
    }
    return f;
  }

  /// _travelFacing is the way it moves across at [frame]: its last move,
  /// held standing, else its next, or null if it never moves across.
  SpriteFacing? _travelFacing(int frame, double Function(int frame)? dxAt) {
    var track = base.track;
    var moved = dxAt ??
        (track == null || track.isEmpty ? null : (int f) => track.at(f).dx);
    if (moved == null) return null;
    // How far to look: back ten seconds at 60 fps, on to its last keyframe;
    // moved by clips, worked out pose by pose, five seconds each way at most.
    var reach = dxAt == null ? 600 : 120;
    var last = track != null && !track.isEmpty ? track.keys.last.frame : 0;
    if (dxAt != null) last = math.max(last, frame + reach);
    // Each frame's place asked once, the walk carrying the last one along.
    SpriteFacing? way(double from, double to) {
      var dx = to - from;
      if (dx.abs() < 0.01) return null;
      return dx < 0 ? SpriteFacing.left : SpriteFacing.right;
    }

    var after = moved(frame);
    for (var f = frame; f > frame - reach && f > 0; f--) {
      var before = moved(f - 1);
      if (way(before, after) case var w?) return w;
      after = before;
    }
    var at = moved(math.max(0, frame));
    for (var f = math.max(0, frame); f < last; f++) {
      var next = moved(f + 1);
      if (way(at, next) case var w?) return w;
      at = next;
    }
    return null;
  }

  /// sheetFrameAt is the sheet's frame drawn on [frame] of a canvas played at
  /// [frameRate], and whether flipped, or null with no frames to draw.
  /// [asFacing] is the way to face, for a layer, which faces as its sprite
  /// does; else its own.
  (int, bool)? sheetFrameAt(int frame, int frameRate,
      {double Function(int frame)? dxAt, SpriteFacing? asFacing}) {
    var facing = asFacing ?? facingAt(frame, dxAt: dxAt);
    var mouth = mouthOn(frame);
    var look = mouth == null ? eyesOn(frame, frameRate) : null;
    var a = mouth != null
        ? actionNamed(mouth.action)
        : look != null
            ? actionNamed(look.action)
            : actionAt(frame);
    if (a == null) return frameCount > 0 ? (0, false) : null;
    var (list, flip) = a.framesFor(facing, mirrorSides: mirrorSides);
    // Front-only frames drawn facing left are mirrored to face right.
    if (drawnLeft &&
        (facing == SpriteFacing.left || facing == SpriteFacing.right) &&
        (a.frames[SpriteFacing.left]?.isEmpty ?? true) &&
        (a.frames[SpriteFacing.right]?.isEmpty ?? true)) {
      flip = !flip;
    }
    if (list.isEmpty) return null;
    // Counted from the cue (or mouth) it began on.
    var start = 0;
    if (mouth != null) {
      start = mouth.from;
    } else if (look != null) {
      start = look.from;
    } else {
      for (var c in cues) {
        if (c.frame <= frame) start = c.frame;
      }
    }
    var t = (frame - start) / math.max(1, frameRate);
    var k = (t * a.fps).floor();
    k = a.loop ? k % list.length : math.min(k, list.length - 1);
    var shown = list[k];
    if (mouth == null && look == null && a.blink.isNotEmpty) {
      if (blinkingAt(frame / math.max(1, frameRate), a) case var b?) shown = a.blink[b];
    }
    return (shown.clamp(0, math.max(0, frameCount - 1)), flip);
  }

  /// blinkingAt is which of [a]'s blink frames shows [seconds] into the
  /// canvas, or null between blinks. Blinks come at random, each sprite on
  /// its own times (seeded by its id), so two characters never blink as one;
  /// counted from the canvas's start, so a cue doesn't restart them.
  int? blinkingAt(double seconds, SpriteAction a) {
    if (a.blink.isEmpty || seconds < 0) return null;
    const perFrame = 1 / 12;
    var length = a.blink.length * perFrame;
    var seed = _seed(id);
    var at = a.blinkEvery * (0.3 + 0.7 * _unit(seed, 0));
    for (var n = 1; at <= seconds; n++) {
      if (seconds < at + length) return ((seconds - at) / perFrame).floor().clamp(0, a.blink.length - 1);
      at += a.blinkEvery * (0.55 + 0.9 * _unit(seed, n)) + length;
    }
    return null;
  }

  static int _seed(String s) {
    var h = 0x811c9dc5;
    for (var c in s.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0xffffffff;
    }
    return h;
  }

  /// _unit is a number from 0 to 1 that [seed] and [n] always give.
  static double _unit(int seed, int n) {
    var x = (seed ^ (n * 0x9E3779B1)) & 0xffffffff;
    x = ((x ^ (x >> 16)) * 0x45d9f3b) & 0xffffffff;
    x = ((x ^ (x >> 16)) * 0x45d9f3b) & 0xffffffff;
    x = x ^ (x >> 16);
    return x / 0xffffffff;
  }

  SpriteElement copyWith({
    String? sheet,
    String? sheetName,
    int? sheetW,
    int? sheetH,
    int? columns,
    int? rows,
    double? margin,
    double? spacing,
    List<Rect>? rects,
    List<SpriteAction>? actions,
    String? action,
    List<SpriteCue>? cues,
    bool? pixelArt,
    bool? mirrorSides,
    SpriteFacing? facing,
    bool? faceTravel,
    bool? drawnLeft,
    bool? directions,
    bool? glow,
    Color? tint,
    bool noTint = false,
    Map<String, dynamic>? built,
    bool notBuilt = false,
    Rect? drawn,
    List<String>? vectorFrames,
    List<SpriteElement>? layers,
    Map<MouthShape, String>? mouths,
    List<MouthKey>? spoken,
    Map<EyeShape, String>? eyes,
    List<EyeKey>? looked,
    SpeechSpec? voice,
    bool noVoice = false,
    String? speaks,
    Rect? place,
    bool wholeBox = false,
    Rect? placeSide,
    bool noSidePlace = false,
    double? turn,
    double? turnSide,
  }) =>
      SpriteElement(
        base,
        sheet: sheet ?? this.sheet,
        sheetName: sheetName ?? this.sheetName,
        sheetW: sheetW ?? this.sheetW,
        sheetH: sheetH ?? this.sheetH,
        columns: math.max(1, columns ?? this.columns),
        rows: math.max(1, rows ?? this.rows),
        margin: margin ?? this.margin,
        spacing: spacing ?? this.spacing,
        rects: rects ?? this.rects,
        actions: actions ?? this.actions,
        action: action ?? this.action,
        cues: cues ?? this.cues,
        pixelArt: pixelArt ?? this.pixelArt,
        mirrorSides: mirrorSides ?? this.mirrorSides,
        facing: facing ?? this.facing,
        faceTravel: faceTravel ?? this.faceTravel,
        drawnLeft: drawnLeft ?? this.drawnLeft,
        directions: directions ?? this.directions,
        glow: glow ?? this.glow,
        tint: noTint ? null : (tint ?? this.tint),
        built: notBuilt ? null : (built ?? this.built),
        // A new sheet invalidates the measured area.
        drawn: drawn ??
            ((sheet == null || sheet == this.sheet) && (vectorFrames == null || vectorFrames == this.vectorFrames)
                ? this.drawn
                : null),
        vectorFrames: vectorFrames ?? this.vectorFrames,
        layers: layers ?? this.layers,
        mouths: mouths ?? this.mouths,
        spoken: spoken ?? this.spoken,
        eyes: eyes ?? this.eyes,
        looked: looked ?? this.looked,
        voice: noVoice ? null : (voice ?? this.voice),
        speaks: speaks ?? this.speaks,
        place: wholeBox ? null : (place ?? this.place),
        placeSide: wholeBox || noSidePlace ? null : (placeSide ?? this.placeSide),
        turn: wholeBox ? 0 : (turn ?? this.turn),
        turnSide: wholeBox || noSidePlace ? 0 : (turnSide ?? this.turnSide),
      );

  /// mapOwnColours maps its tint (none stays none). The builder's recipe
  /// names its colours, and is left alone.
  @override
  SpriteElement mapOwnColours(ColourMap f) {
    var c = tint;
    var next = c == null ? null : f(c, shown: true);
    var mapped = [for (var l in layers) l.mapOwnColours(f)];
    var layersSame = [for (var i = 0; i < layers.length; i++) identical(mapped[i], layers[i])].every((x) => x);
    if (next == c && layersSame) return this;
    return copyWith(tint: next, layers: layersSame ? null : mapped);
  }

  /// touchIn is the part of its current [box] a game touches: [drawn]
  /// within the fitted frame, or all of [box] if not measured.
  Rect touchIn(Rect box) {
    var d = drawn;
    if (d == null) return box;
    var f = spriteFit(frameRect(0).size, box);
    return Rect.fromLTRB(f.left + d.left * f.width, f.top + d.top * f.height,
        f.left + d.right * f.width, f.top + d.bottom * f.height);
  }

  /// withAction is this with [a] replacing the action named [replacing]
  /// (default a's name), or added if there is none.
  SpriteElement withAction(SpriteAction a, {String? replacing}) {
    var name = replacing ?? a.name;
    var found = actions.any((x) => x.name == name);
    return copyWith(
      actions: found ? [for (var x in actions) x.name == name ? a : x] : [...actions, a],
      action: action == name || action.isEmpty ? a.name : action,
    );
  }

  @override
  Map<String, dynamic> props() => {
        "sheet": sheet,
        if (sheetName.isNotEmpty) "sheetName": sheetName,
        // Not "w" and "h": those are the element's own width and height.
        "sheetW": sheetW,
        "sheetH": sheetH,
        "cols": columns,
        "rows": rows,
        if (margin != _defaults.margin) "margin": margin,
        if (spacing != _defaults.spacing) "spacing": spacing,
        if (rects.isNotEmpty)
          "rects": [
            for (var r in rects) [r.left, r.top, r.width, r.height]
          ],
        "actions": [for (var a in actions) a.toJson()],
        if (action.isNotEmpty) "action": action,
        if (cues.isNotEmpty)
          "cues": [
            for (var c in cues) [c.frame, c.action, if (c.facing != null) c.facing!.name]
          ],
        if (!pixelArt) "pixelArt": false,
        if (!mirrorSides) "mirrorSides": false,
        if (facing != _defaults.facing) "facing": facing.name,
        if (directions) "directions": true,
        if (faceTravel) "faceTravel": true,
        if (drawnLeft) "drawnLeft": true,
        if (glow) "glow": true,
        if (tint != null) "tint": colorToJson(tint!),
        if (built != null) "built": built,
        if (drawn case var d?)
          "drawn": [
            for (var v in [d.left, d.top, d.right, d.bottom]) (v * 1000).round() / 1000
          ],
        if (vectorFrames.isNotEmpty) "vframes": vectorFrames,
        if (layers.isNotEmpty) "layers": [for (var l in layers) l.layerJson()],
        if (mouths.isNotEmpty) "mouths": {for (var m in mouths.entries) m.key.name: m.value},
        if (spoken.isNotEmpty)
          "spoken": [
            for (var k in spoken) [k.frame, k.shape.name]
          ],
        if (eyes.isNotEmpty) "eyes": {for (var m in eyes.entries) m.key.name: m.value},
        if (looked.isNotEmpty)
          "looked": [
            for (var k in looked) [k.frame, k.shape.name]
          ],
        if (voice case var v?) "voice": voiceTemplate(v).toJson(),
        if (speaks.isNotEmpty) "speaks": speaks,
        if (place case var p?) "place": [p.left, p.top, p.width, p.height],
        if (placeSide case var p?) "placeSide": [p.left, p.top, p.width, p.height],
        if (turn != 0) "turn": turn,
        if (turnSide != 0) "turnSide": turnSide,
      };

  // Each list read is held to what a sprite could use: a received file
  // cannot make it huge.
  static const int _mostFrames = 4096;
  static const int _mostLayers = 32;

  /// _mostMouths is an hour of lip sync.
  static const int _mostMouths = 50000;

  /// layerJson is this as a layer of another sprite: its own id, name and
  /// visibility, and what a sprite keeps; its place is its owner's.
  Map<String, dynamic> layerJson() => {
        "id": id,
        if (name.isNotEmpty) "name": name,
        if (!visible) "visible": false,
        ...props(),
      };

  /// layerFromJson reads one of [layerJson], or null.
  static SpriteElement? layerFromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    var id = jsonStr(json["id"]);
    if (id == null || id.isEmpty) return null;
    return SpriteElement.fromJson(
        json, ElementBase(id: id, name: jsonStr(json["name"]) ?? "", visible: jsonBool(json["visible"], true)));
  }

  factory SpriteElement.fromJson(Map<String, dynamic> json, ElementBase b) {
    SpriteFacing? facingOf(Object? v) =>
        SpriteFacing.values.where((f) => f.name == v).firstOrNull;
    return SpriteElement(
      b,
      sheet: jsonStr(json["sheet"]) ?? "",
      sheetName: jsonStr(json["sheetName"]) ?? "",
      sheetW: jsonDouble(json["sheetW"], _defaults.sheetW.toDouble()).round().clamp(1, 1 << 15),
      sheetH: jsonDouble(json["sheetH"], _defaults.sheetH.toDouble()).round().clamp(1, 1 << 15),
      columns: jsonDouble(json["cols"], _defaults.columns.toDouble()).round().clamp(1, 512),
      rows: jsonDouble(json["rows"], _defaults.rows.toDouble()).round().clamp(1, 512),
      margin: jsonDouble(json["margin"], _defaults.margin),
      spacing: jsonDouble(json["spacing"], _defaults.spacing),
      rects: [
        if (json["rects"] case List raw)
          for (var r in raw)
            if (r is List && r.length == 4 && r.every((v) => v is num))
              Rect.fromLTWH(
                  (r[0] as num).toDouble(), (r[1] as num).toDouble(), (r[2] as num).toDouble(), (r[3] as num).toDouble()),
      ],
      actions: [
        if (json["actions"] case List raw)
          for (var a in raw)
            if (SpriteAction.fromJson(a) case var action?) action,
      ],
      action: jsonStr(json["action"]) ?? "",
      cues: [
        if (json["cues"] case List raw)
          for (var c in raw)
            if (c is List && c.length >= 2 && c[0] is num && c[1] is String)
              (
                frame: (c[0] as num).toInt(),
                action: c[1] as String,
                facing: c.length > 2 ? facingOf(c[2]) : null
              ),
      ],
      pixelArt: jsonBool(json["pixelArt"], true),
      mirrorSides: jsonBool(json["mirrorSides"], true),
      facing: facingOf(json["facing"]) ?? SpriteFacing.front,
      directions: jsonBool(json["directions"], false),
      faceTravel: jsonBool(json["faceTravel"], false),
      drawnLeft: jsonBool(json["drawnLeft"], false),
      glow: jsonBool(json["glow"], false),
      tint: json["tint"] is num ? colorFromJson(json["tint"]) : null,
      built: json["built"] is Map<String, dynamic> ? json["built"] as Map<String, dynamic> : null,
      drawn: switch (json["drawn"]) {
        [num l, num t, num r, num b] =>
          Rect.fromLTRB(l.toDouble(), t.toDouble(), r.toDouble(), b.toDouble()),
        _ => null,
      },
      vectorFrames: [
        if (json["vframes"] case List raw)
          for (var v in raw.take(_mostFrames))
            if (v is String && v.isNotEmpty && v.length <= 128) v
      ],
      layers: [
        if (json["layers"] case List raw)
          for (var l in raw.take(_mostLayers))
            if (SpriteElement.layerFromJson(l) case var layer?) layer
      ],
      mouths: {
        if (json["mouths"] case Map raw)
          for (var shape in MouthShape.values)
            if (raw[shape.name] case String a when a.isNotEmpty) shape: a
      },
      spoken: [
        if (json["spoken"] case List raw)
          for (var k in raw.take(_mostMouths))
            if (k is List && k.length >= 2 && k[0] is num && k[1] is String)
              (frame: (k[0] as num).toInt(), shape: MouthShape.fromName(k[1] as String))
      ]..sort((a, b) => a.frame.compareTo(b.frame)),
      eyes: {
        if (json["eyes"] case Map raw)
          for (var shape in EyeShape.values)
            if (raw[shape.name] case String a when a.isNotEmpty) shape: a
      },
      looked: [
        if (json["looked"] case List raw)
          for (var k in raw.take(_mostMouths))
            if (k is List && k.length >= 2 && k[0] is num && k[1] is String)
              (frame: (k[0] as num).toInt(), shape: EyeShape.fromName(k[1] as String))
      ]..sort((a, b) => a.frame.compareTo(b.frame)),
      voice: json["voice"] is Map<String, dynamic> ? SpeechSpec.fromJson(json["voice"]) : null,
      speaks: (jsonStr(json["speaks"]) ?? "").length <= 64 ? jsonStr(json["speaks"]) ?? "" : "",
      place: _placeOf(json["place"]),
      placeSide: _placeOf(json["placeSide"]),
      turn: jsonDouble(json["turn"], 0).clamp(-360.0, 360.0),
      turnSide: jsonDouble(json["turnSide"], 0).clamp(-360.0, 360.0),
    );
  }
}

/// _placeOf is a layer's place as kept: four shares, held inside the box
/// and never vanishingly small.
Rect? _placeOf(Object? raw) {
  if (raw is! List || raw.length != 4 || raw.any((v) => v is! num)) return null;
  var [l, t, w, h] = [for (var v in raw) (v as num).toDouble()];
  if (![l, t, w, h].every((v) => v.isFinite)) return null;
  w = w.clamp(0.02, 1.0);
  h = h.clamp(0.02, 1.0);
  return Rect.fromLTWH(l.clamp(-0.5, 1.0), t.clamp(-0.5, 1.0), w, h);
}

/// placedIn is the box layer [layer] is drawn in on a sprite drawn in [box]
/// facing [facing] -- its side place facing sideways, where it has one;
/// across the other way with [mirrored], the sprite turned.
Rect placedIn(SpriteElement layer, Rect box, {bool mirrored = false, SpriteFacing facing = SpriteFacing.front}) =>
    switch ((facing == SpriteFacing.left || facing == SpriteFacing.right) ? layer.placeSide ?? layer.place : layer.place) {
      null => box,
      var p => Rect.fromLTWH(box.left + (mirrored ? 1 - p.right : p.left) * box.width, box.top + p.top * box.height,
          p.width * box.width, p.height * box.height),
    };

/// isFacePart is whether [part] is a mouth or eyes -- by its map, or by its
/// name while it has none yet: drawn small on the face, not over the body.
bool isFacePart(SpriteElement part) =>
    part.isMouth || part.isEyes || const {"mouth", "eyes"}.contains(part.name.trim().toLowerCase());

/// sideDrawnAt is whether [part], on a sprite facing [facing] on [frame],
/// has a side drawing of its own for what it shows: else, facing sideways,
/// its front drawing is drawn narrowed (see the sprite painter).
bool sideDrawnAt(SpriteElement part, int frame, int frameRate, SpriteFacing facing) {
  if (facing != SpriteFacing.left && facing != SpriteFacing.right) return true;
  var mouth = part.mouthOn(frame);
  var look = mouth == null ? part.eyesOn(frame, frameRate) : null;
  var a = mouth != null
      ? part.actionNamed(mouth.action)
      : look != null
          ? part.actionNamed(look.action)
          : part.actionAt(frame);
  if (a == null) return true;
  bool has(SpriteFacing f) => a.frames[f]?.isNotEmpty ?? false;
  return has(SpriteFacing.left) || has(SpriteFacing.right);
}

/// turnedIn is how far layer [layer] is turned on a sprite facing [facing],
/// in degrees: its side turn facing sideways, where it has a side place.
double turnedIn(SpriteElement layer, {SpriteFacing facing = SpriteFacing.front}) =>
    (facing == SpriteFacing.left || facing == SpriteFacing.right) && layer.placeSide != null
        ? layer.turnSide
        : layer.turn;

/// spriteFitCentred is [size] as large as fits in [box], in its middle: a
/// placed layer's frame (a mouth stands on nothing).
Rect spriteFitCentred(Size size, Rect box) {
  var k = math.min(box.width / size.width, box.height / size.height);
  var w = size.width * k, h = size.height * k;
  return Rect.fromLTWH(box.center.dx - w / 2, box.center.dy - h / 2, w, h);
}

/// SheetNotes is what a sheet's Aseprite or TexturePacker .json says: each
/// frame's place, the sheet's size and file, and its tagged runs of frames.
class SheetNotes {
  final List<Rect> frames;
  final int width, height;
  final String image;
  final List<SpriteAction> actions;
  const SheetNotes(this.frames, this.width, this.height, this.image, this.actions);

  /// read parses [text], or is null for non-notes. Frames are a list or a
  /// map; each Aseprite tag becomes an action at its frames' speed.
  static SheetNotes? read(String text) {
    Object? json;
    try {
      json = jsonDecode(text);
    } catch (_) {
      return null;
    }
    if (json is! Map<String, dynamic>) return null;
    var raw = json["frames"];
    var entries = <Map<String, dynamic>>[];
    if (raw is List) {
      entries = [for (var f in raw) if (f is Map<String, dynamic>) f];
    } else if (raw is Map) {
      entries = [for (var f in raw.values) if (f is Map<String, dynamic>) f];
    } else {
      return null;
    }
    var frames = <Rect>[];
    var lasting = <double>[];
    for (var f in entries) {
      var r = f["frame"];
      if (r is! Map) return null;
      frames.add(Rect.fromLTWH(jsonDouble(r["x"], 0), jsonDouble(r["y"], 0),
          jsonDouble(r["w"], 1), jsonDouble(r["h"], 1)));
      lasting.add(jsonDouble(f["duration"], 100));
    }
    if (frames.isEmpty) return null;
    var meta = json["meta"] is Map ? json["meta"] as Map : const {};
    var size = meta["size"] is Map ? meta["size"] as Map : const {};
    var w = jsonDouble(size["w"], frames.map((r) => r.right).reduce(math.max)).round();
    var h = jsonDouble(size["h"], frames.map((r) => r.bottom).reduce(math.max)).round();
    var actions = <SpriteAction>[];
    if (meta["frameTags"] case List tags) {
      for (var t in tags) {
        if (t is! Map) continue;
        var name = t["name"];
        if (name is! String) continue;
        var from = jsonDouble(t["from"], 0).round(), to = jsonDouble(t["to"], 0).round();
        from = from.clamp(0, frames.length - 1);
        to = to.clamp(from, frames.length - 1);
        var list = [for (var i = from; i <= to; i++) i];
        if (t["direction"] == "reverse") list = list.reversed.toList();
        if (t["direction"] == "pingpong" && list.length > 2) {
          list = [...list, ...list.reversed.skip(1).take(list.length - 2)];
        }
        var ms = [for (var i = from; i <= to; i++) lasting[i]].reduce((a, b) => a + b) / (to - from + 1);
        actions.add(SpriteAction(name,
            frames: {SpriteFacing.front: list}, fps: (1000 / math.max(1, ms)).clamp(0.5, 60.0)));
      }
    }
    return SheetNotes(frames, math.max(1, w), math.max(1, h), jsonStr(meta["image"]) ?? "", actions);
  }
}

/// gridFromGaps is a [width] by [height] sheet's (columns, rows), from the
/// fully [clear] lines between frames, or null with none right across.
(int, int)? gridFromGaps(int width, int height, bool Function(int x, int y) clear) {
  List<bool> gaps(int along, int across, bool Function(int a, int b) at) => [
        for (var a = 0; a < along; a++)
          () {
            for (var b = 0; b < across; b++) {
              if (!at(a, b)) return false;
            }
            return true;
          }(),
      ];
  int runs(List<bool> gap) {
    var n = 0;
    var inside = false;
    for (var g in gap) {
      if (!g && !inside) n++;
      inside = !g;
    }
    return n;
  }

  var cols = runs(gaps(width, height, (x, y) => clear(x, y)));
  var rows = runs(gaps(height, width, (y, x) => clear(x, y)));
  if (cols < 1 || rows < 1 || (cols == 1 && rows == 1)) return null;
  return (cols, rows);
}

/// spriteFit is a frame of [size] in [box], bottom-centred.
Rect spriteFit(Size size, Rect box) {
  var k = math.min(box.width / size.width, box.height / size.height);
  var w = size.width * k, h = size.height * k;
  return Rect.fromLTWH(box.center.dx - w / 2, box.bottom - h, w, h);
}

/// voiceTemplate is [spec] as a voice to speak with: engine, voice and feel,
/// without the lines, takes or clip of the channel it came from.
SpeechSpec voiceTemplate(SpeechSpec spec) =>
    spec.copyWith(script: "", lines: const [], takes: const [], clip: "");
