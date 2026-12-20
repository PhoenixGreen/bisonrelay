part of '../canvas_controller.dart';

// Staging: lip sync from a take's words, the 3D stage and backdrops a scene is
// filmed on, and the keys the stage's camera and spots take. Part of
// CanvasController: its fields and lifecycle are in canvas_controller.dart.

extension CanvasStaging on CanvasController {
  /// lipSync gives [e] mouths for what [voice] says: from the words (heard
  /// first if need be), or from loudness alone with [words] off. Replaces
  /// its earlier mouths over the stretch, as one undo step. Returns what
  /// stopped it, or how many mouths it laid.
  Future<({String? problem, int mouths})> lipSync(
      CanvasElement e, AudioElement voice,
      {bool words = true,
      LipSyncFeel feel = const LipSyncFeel(),
      ({int from, int to})? only}) async {
    var source = voice.clip.playlist.firstOrNull;
    if (source == null) {
      return (problem: "That sound has nothing in it to hear.", mouths: 0);
    }
    var rate = math.max(1, _document.frameRate);
    var length = source.length > 0 ? source.length : 0.0;
    var from = source.start, to = source.end > 0 ? source.end : length;
    // Laid on the canvas it was asked on, or on none.
    var loads = _loads;
    // Where the voice starts and stops in the run, and the character's frames.
    var voiceAt = _clipOffset(voice) + voice.clip.at;
    var voiceEnd = voiceAt + ((to - from) * rate).ceil();
    var mine = _clipOffset(e);

    List<MouthKey> keys;
    if (words) {
      var tag = "voice:${voice.id}";
      // A Speech take knows its words and timing: read, not heard again.
      var said = _takeWords(voice, voiceAt, rate) ??
          [
            for (var w in this.words)
              if (w.from == tag) w,
          ];
      if (said.isEmpty) {
        var problem = await hearWords(voice);
        if (!_stillOn(loads)) return (problem: null, mouths: 0);
        if (problem != null) return (problem: problem, mouths: 0);
        said = [
          for (var w in this.words)
            if (w.from == tag) w,
        ];
      }
      // Kept to the voice saying them where it can be read: the words choose
      // each mouth, the sound when it opens and shuts -- shut through a
      // pause, the timing as heard rather than as the words were timed.
      var heard = length > 0 ? await _peaksOf(source.assetId, length, from, to) : null;
      if (!_stillOn(loads)) return (problem: null, mouths: 0);
      if (heard != null) {
        var local = [
          for (var w in said)
            SpokenWord(text: w.text, frame: w.frame - voiceAt, end: w.end - voiceAt, from: w.from),
        ];
        keys = [
          for (var k in mouthsFromWordsHeard(local, heard, to - from, frameRate: rate, feel: feel))
            (frame: k.frame + voiceAt, shape: k.shape),
        ];
      } else {
        keys = mouthsFromWords(said, frameRate: rate, feel: feel);
      }
    } else {
      if (length <= 0) {
        return (
          problem: "That recording's length is not known yet.",
          mouths: 0
        );
      }
      var file =
          await CanvasMedia.existingPath(MediaKind.audio, source.assetId);
      if (file == null) {
        return (
          problem: "The recording is missing from the library.",
          mouths: 0
        );
      }
      // A hundred readings a second: the timeline's own waveform is too thin
      // for a mouth on a long recording.
      var count = math.max(1, (length * 100).ceil());
      var peaks = await audio.engine.peaks(file, count);
      if (!_stillOn(loads)) return (problem: null, mouths: 0);
      if (peaks == null) {
        return (problem: "That recording could not be read.", mouths: 0);
      }
      var a = (from / length * count).floor().clamp(0, count);
      var b = (to / length * count).ceil().clamp(a, count);
      keys = mouthsFromLoudness(Float32List.sublistView(peaks, a, b), to - from,
          startFrame: voiceAt, frameRate: rate, feel: feel);
    }

    // Read again: the character may have been changed while listening.
    var now = _document.elementById(e.id);
    if (now is Character3dElement) {
      // A 3D character's mouths are in seconds of its own scene.
      var local = [
        for (var k in keys)
          if (k.frame - mine >= 0) (t: (k.frame - mine) / rate, shape: k.shape),
      ];
      replaceElement(now.performing(now.performance.withMouths(local,
          from: math.max(0, voiceAt - mine - feel.lead - 1) / rate,
          to: (voiceEnd - mine + 1) / rate)));
      return (problem: null, mouths: local.length);
    }
    if (now is SpriteElement) {
      // A sprite's mouth (a layer, or itself) shows the animation its mouth
      // map names for each shape; one with no map yet gets one from its
      // animations' names, when enough of them name mouths.
      var mouthed = spriteWithMouth(now);
      if (mouthed == null) {
        return (
          problem: "Give it a mouth first: in its Mouth section, pick the animation that shows each mouth shape.",
          mouths: 0
        );
      }
      var mouth = mouthed.mouthLayer!;
      var from = math.max(0, voiceAt - mine - feel.lead - 1);
      var to = voiceEnd - mine + 1;
      // A stretch of it again: the mouths outside left as they are.
      if (only != null) {
        from = math.max(from, only.from);
        to = math.min(to, only.to);
        keys = [
          for (var k in keys)
            if (k.frame - mine >= from && k.frame - mine < to) k
        ];
      }
      var local = [
        for (var k in keys)
          if (k.frame - mine >= 0) (frame: k.frame - mine, shape: k.shape),
      ];
      var kept = [
        for (var k in mouth.spoken)
          if (k.frame < from || k.frame > to) k,
      ];
      var spoken = [...kept, ...local]..sort((a, b) => a.frame.compareTo(b.frame));
      var synced = mouthed.withSpoken(spoken).copyWith(speaks: voice.id);
      // Its eyes, where it has them: a blink at each pause, a glance now and
      // then, over the same stretch -- the looks outside it left as they are.
      if (synced.eyesLayer case var eyes?) {
        var looks = eyesForSpeech(local, math.max(1, _document.frameRate), seed: synced.id.hashCode);
        var keptLooks = [
          for (var k in eyes.looked)
            if (k.frame < from || k.frame > to) k,
        ];
        synced = synced.withLooked([...keptLooks, ...looks]..sort((a, b) => a.frame.compareTo(b.frame)));
      }
      replaceElement(synced);
      return (problem: null, mouths: local.length);
    }
    return (problem: null, mouths: 0);
  }

  /// placeAt is where [e]'s box is on [frame]: its resting place moved by
  /// its keyframes. A walk is keyed from it, so it is the keys' place alone;
  /// a drawing laid over a sprite goes by [_spriteOnFrame].
  Offset placeAt(CanvasElement e, int frame) {
    var k = e.track?.at(frame);
    return Offset(e.x + (k?.dx ?? 0), e.y + (k?.dy ?? 0));
  }

  /// _spriteOnFrame is sprite [e] as the painter lays it out on this frame
  /// (placeOnPage): a drawing laid over one of its frames to be edited, or
  /// drawn over it to be made one, is laid on and read back through [on], so
  /// it lies on the sprite as drawn however the frame moves, turns, slants,
  /// sizes, squashes or spins it. [box] is the box its frames are laid out
  /// in. Moved and no more (or drawn flat, where nothing could be laid on
  /// it), [on] is null and [box] is its resting box moved: the very numbers
  /// a sprite moved by its keys always had.
  ({Rect box, ElementOnPage? on}) _spriteOnFrame(SpriteElement e) {
    var on = placeOnPage(e, _frame, _document, liveMotion);
    if (on.place.movesOnly || on.place.flattens) {
      var by = on.place.flattens ? Offset.zero : on.place.shift;
      return (box: Rect.fromLTWH(e.x + by.dx, e.y + by.dy, e.width, e.height), on: null);
    }
    return (box: on.box, on: on);
  }

  /// _overSprite is [r], a rectangle of a sprite's box turned [turn] degrees
  /// about its middle, where [on] draws the sprite: the box, and the turn and
  /// slant, a drawing is given to lie over that part of it.
  (Rect, BoxFrame) _overSprite(ElementOnPage? on, Rect r, double turn) =>
      on == null ? (r, BoxFrame(turn, 0, 0)) : on.place.boxOnPage(r, turn: turn);

  /// _backOnSprite is drawing [v]'s box taken back into the box of the sprite
  /// [on] draws: the rectangle there and its turn in degrees. A part has no
  /// slant, so what the drawing was slanted by is let go.
  (Rect, double) _backOnSprite(ElementOnPage on, VectorElement v) {
    var c = v.bounds.center, f = v.boxFrame;
    var middle = on.place.unplace(c);
    var across = on.place.unplace(c + f.apply(Offset(v.width / 2, 0))) - middle;
    var down = on.place.unplace(c + f.apply(Offset(0, v.height / 2))) - middle;
    var angle = math.atan2(across.dy, across.dx);
    // Its height is what of the way down is square to the way across.
    var up = (down.dy * math.cos(angle) - down.dx * math.sin(angle)).abs();
    return (Rect.fromCenter(center: middle, width: across.distance * 2, height: up * 2), angle * 180 / math.pi);
  }

  /// walkStartOf is where and when sprite [id]'s walk was started, or null.
  ({int frame, Offset at})? walkStartOf(String id) => _panelState.walks[id];

  /// startWalk marks sprite [id]'s walk as starting from where it is at the
  /// playhead; [arriveWalk] then finishes it where it is dragged to.
  void startWalk(String id, {bool cancel = false}) {
    var e = _document.elementById(id);
    if (cancel || e == null) {
      _panelState.walks.remove(id);
    } else {
      _panelState.walks[id] = (frame: _frame, at: placeAt(e, _frame));
    }
    notifyListeners();
  }

  /// arriveWalk walks sprite [id] from where its walk was started to where
  /// it is now: a movement key at each end (nothing between), [walk] cued
  /// as it sets off and [then] as it arrives, turned to face its way. It
  /// arrives at the playhead when that is later than the start, else as long
  /// after as [speed] (units a second) takes. One undo step; returns what
  /// stopped it.
  String? arriveWalk(String id, {required String walk, required String then, double speed = 300}) {
    var e = _document.elementById(id);
    var start = _panelState.walks[id];
    if (e is! SpriteElement || start == null) return "Start the walk first, where it sets off.";
    var end = placeAt(e, _frame);
    var distance = (end - start.at).distance;
    if (distance < 1) return "It hasn't moved: drag it to where the walk ends, then press Arrive.";
    var rate = math.max(1, _document.frameRate);
    var from = start.frame;
    int arrive = _frame > from ? _frame : from + math.max(1, (distance / speed * rate).round()).toInt();
    // Keys are offsets from where it rests now (a drag without keys moved
    // that), so the start is kept where it was seen.
    var base = Offset(e.x, e.y);
    var track = e.track ?? ElementTrack.empty;
    track = ElementTrack([
      for (var k in track.keys)
        if (k.frame < from || k.frame > arrive) k,
    ]);
    Keyframe key(int f, Offset p, KeyframeEasing ease) =>
        track.at(f).copyWith(frame: f, dx: p.dx - base.dx, dy: p.dy - base.dy, easing: ease);
    track = track
        .withKey(key(from, start.at, KeyframeEasing.linear))
        .withKey(key(arrive, end, KeyframeEasing.linear));
    var cues = [
      for (var c in e.cues)
        if (c.frame < from || c.frame > arrive) c,
      (frame: from, action: walk, facing: null),
      (frame: arrive, action: then, facing: null),
    ]..sort((a, b) => a.frame.compareTo(b.frame));
    var walked = (e.withBase(track: track) as SpriteElement)
        .copyWith(cues: cues, faceTravel: e.faceTravel || (end.dx - start.at.dx).abs() > 1);
    _panelState.walks.remove(id);
    replaceElement(walked);
    return null;
  }

  /// voiceOfSprite is the sound sprite [e] speaks with: the clip of the
  /// conversation's speaker it plays, else the sound its lip sync was last
  /// made from, else what the Speech device on its own channel speaks; null
  /// for none.
  AudioElement? voiceOfSprite(SpriteElement e) {
    for (var who in dialogue.voices.keys) {
      if (dialogueActorOf(who)?.id != e.id) continue;
      var clip = speechOf(dialogue.voices[who]!)?.clip;
      if (_document.elementById(clip ?? "") case AudioElement a when a.clip.playlist.isNotEmpty) return a;
    }
    if (_document.elementById(e.speaks) case AudioElement a when a.clip.playlist.isNotEmpty) return a;
    // A Speech device on its own channel: what that speaks.
    var own = speechOf(elementSoundKey(e.id))?.clip;
    if (_document.elementById(own ?? "") case AudioElement a when a.clip.playlist.isNotEmpty) return a;
    return null;
  }

  /// moveSpokenVoice moves sprite [id]'s voice [by] frames, its mouths with
  /// it. A conversation's voice moves the whole conversation -- every
  /// speaker's track and every character's mouths -- so none goes out of
  /// step with the others.
  void moveSpokenVoice(String id, int by, {bool transient = false}) {
    var e = _document.elementById(id);
    if (e is! SpriteElement || by == 0) return;
    var voice = voiceOfSprite(e);
    if (voice == null) return;
    var d = dialogue;
    var inTalk = [
      for (var who in d.voices.keys)
        if (speechOf(d.voices[who]!)?.clip == voice.id) who
    ].isNotEmpty;
    var clips = <AudioElement>[
      if (!inTalk) voice,
      if (inTalk)
        for (var who in d.voices.keys)
          if (_document.elementById(speechOf(d.voices[who]!)?.clip ?? "") case AudioElement a) a,
    ];
    if (clips.any((c) => c.clip.at + by < 0)) by = -clips.map((c) => c.clip.at).reduce(math.min);
    if (by == 0) return;
    var speakers = <SpriteElement>[
      if (!inTalk) e,
      if (inTalk)
        for (var who in d.voices.keys)
          if (dialogueActorOf(who) case SpriteElement s) s,
    ];
    var next = _document;
    for (var c in clips) {
      // Wherever the clip lives (this scene, the master, another scene).
      var moved = c.copyWith(clip: c.clip.copyWith(at: c.clip.at + by));
      next = _replacedAnywhere(next, moved) ?? next.withElement(moved);
    }
    for (var s in speakers) {
      var mouth = s.mouthLayer;
      if (mouth == null) continue;
      var moved = s.withSpoken([for (var k in mouth.spoken) (frame: math.max(0, k.frame + by), shape: k.shape)]);
      // Its eyes' looks with it: written with the lip sync, kept in step.
      if (moved.eyesLayer case var eyes?) {
        moved = moved.withLooked([for (var k in eyes.looked) (frame: math.max(0, k.frame + by), shape: k.shape)]);
      }
      next = next.withElement(moved);
    }
    if (inTalk) {
      next = next.copyWith(
          dialogue: d.copyWith(at: d.at + by, laid: [for (var f in d.laid) f + by]));
    }
    apply(next, transient: transient);
  }

  /// framesFromDrawings makes drawings [vectorIds] on the canvas frames of
  /// part [partId] of sprite [spriteId], one each, in their order: sized
  /// against each other as they are on the canvas, in one frame size they
  /// share -- standing on its bottom for the body, in its middle for a layer.
  /// Each drawing's name says what it is (frameNameOf): "Front", "Back" and
  /// "Side" face that way, "Walk 1", "Walk 2" make a walk. Added to the
  /// part's frames, or in place of them with [replace] (always for a part
  /// with none, or one of a sheet's). A layer drawn over the sprite is placed
  /// where it was drawn; a mouth's shapes are found by name. With [takeOff],
  /// the drawings leave the canvas. One undo step; what stopped it, or null.
  Future<String?> framesFromDrawings(String spriteId, String partId, List<String> vectorIds,
      {bool replace = false, bool takeOff = true}) async {
    var loads = _loads;
    var drawn = <(String, String, List<VectorShape>, Rect)>[];
    for (var id in vectorIds) {
      var v = _document.elementById(id);
      if (v is! VectorElement) continue;
      var shapes = v.shapes;
      var viewed = v;
      if (shapes == null) {
        // A drawing still as its file: read in.
        var bytes = await CanvasMedia.load(MediaKind.vector, v.assetId);
        if (!_stillOn(loads)) return null;
        var read = bytes == null ? null : await importSvgAsync(utf8.decode(bytes, allowMalformed: true));
        if (!_stillOn(loads)) return null;
        if (read == null) return "${v.name.isEmpty ? "A drawing" : v.name} could not be read.";
        shapes = read.shapes;
        if (v.viewBox.isEmpty) viewed = v.copyWith(viewBox: read.viewBox);
      }
      var (kx, ky, by) = onCanvas(viewed);
      var placed = shapesMoved(shapes, kx, ky, by);
      var bounds = shapesBounds(placed);
      if (bounds == null || bounds.isEmpty) continue;
      drawn.add((id, v.name, placed, bounds));
    }
    if (drawn.isEmpty) return "Pick the drawings to make frames of: none of those has anything drawn.";
    var e = _document.elementById(spriteId);
    if (e is! SpriteElement) return null;
    var layer = partId != e.id;
    var w = drawn.map((d) => d.$4.width).reduce(math.max).ceilToDouble();
    var h = drawn.map((d) => d.$4.height).reduce(math.max).ceilToDouble();
    var ids = <String>[];
    for (var (_, _, shapes, b) in drawn) {
      var x = (w - b.width) / 2, y = layer ? (h - b.height) / 2 : h - b.height;
      var svg = vectorSvg(Rect.fromLTWH(0, 0, w, h), shapesMoved(shapes, 1, 1, Offset(x - b.left, y - b.top)));
      var id = await CanvasMedia.saveVector(utf8.encode(svg));
      if (!_stillOn(loads)) return null;
      if (id == null) return "The frames could not be kept.";
      ids.add(id);
    }
    // As it is now: the drawings were read and kept in the background.
    var now = _document.elementById(spriteId);
    if (now is! SpriteElement) return null;
    var part = layer ? now.layerById(partId) : now;
    if (part == null) return null;
    var names = [for (var (i, d) in drawn.indexed) d.$2.isEmpty ? "frame ${i + 1}" : d.$2];
    var fresh = replace || !part.hasFrames || !part.drawsVectors;
    var first = fresh ? 0 : part.vectorFrames.length;
    var (actions, faces) = withFramesNamed(fresh ? const [] : part.actions, names, first);
    var made = part.copyWith(
      sheet: fresh ? "" : null,
      vectorFrames: [if (!fresh) ...part.vectorFrames, ...ids],
      sheetW: fresh ? w.round() : null,
      sheetH: fresh ? h.round() : null,
      rects: fresh ? const [] : null,
      columns: fresh ? 1 : null,
      rows: fresh ? 1 : null,
      pixelArt: fresh ? false : null,
      actions: actions,
      action: fresh || part.actionNamed(part.action) == null ? actions.first.name : null,
      directions: !layer && faces ? true : null,
    );
    var (:box, :on) = _spriteOnFrame(now);
    var all = drawn.map((d) => d.$4).reduce((a, b) => a.expandToInclude(b));
    if (layer) {
      // Drawn over the sprite as it is drawn: there, its middle taken into
      // the sprite's box and its size shrunk as the frame grows the sprite.
      // Else, a fresh mouth on the face.
      var over = on == null ? box : on.place.reach(box);
      var middle = on == null ? all.center : on.place.unplace(all.center);
      var grows = on == null || on.place.stretch <= 0 ? 1.0 : on.place.stretch;
      var pw = w / grows, ph = h / grows;
      if (all.overlaps(over) && box.width > 0 && box.height > 0) {
        made = made.copyWith(
            place: Rect.fromLTWH((middle.dx - pw / 2 - box.left) / box.width,
                (middle.dy - ph / 2 - box.top) / box.height, pw / box.width, ph / box.height));
      } else if (made.place == null) {
        made = made.copyWith(place: _faceSpot(now, w, h));
      }
      if (made.isMouth || made.name.toLowerCase().contains("mouth")) {
        var guessed = made.mouthsGuessed;
        if (guessed.isNotEmpty) made = made.copyWith(mouths: guessed);
      }
    }
    beginInteraction();
    if (layer) {
      replaceElement(now.withLayer(made));
    } else if (!part.hasFrames) {
      // A sprite with nothing yet: where its first drawing is, as big.
      var b = drawn.first.$4;
      replaceElement(made.rebase(made.base.copyWith(
          x: b.left - (w - b.width) / 2, y: b.bottom - h, width: w, height: h, lockAspect: true)));
    } else {
      replaceElement(made);
    }
    if (takeOff) {
      for (var (id, _, _, _) in drawn) {
        deleteElement(id);
      }
    }
    endInteraction();
    return null;
  }

  /// faceSpot is where a fresh mouth goes on sprite [e]: across a quarter
  /// of it, a little above its middle, its frame [w] by [h] unsquashed.
  Rect _faceSpot(SpriteElement e, double w, double h) {
    if (e.width <= 0 || e.height <= 0) return const Rect.fromLTWH(0.38, 0.38, 0.24, 0.16);
    var across = 0.24, down = across * e.width * h / w / e.height;
    return Rect.fromLTWH(0.5 - across / 2, 0.42 - down / 2, across, down);
  }

  /// _eyeSpot is where eyes [w] by [h] go to start with: as wide as the
  /// mouth's spot, just above it. Moved to the face as a mouth is.
  Rect _eyeSpot(SpriteElement e, double w, double h) {
    var mouth = _faceSpot(e, w, h);
    return mouth.translate(0, -mouth.height * 1.1);
  }

  /// addStockMouths gives sprite [spriteId] the nine stock mouths (see
  /// stock_mouths.dart) as its mouth: in place of layer [partId]'s frames,
  /// or as a new Mouth layer on its face. Each shape's animation is named
  /// for it, so the lip sync finds them all. One undo step; what stopped it,
  /// or null.
  Future<String?> addStockMouths(String spriteId, {String? partId}) async {
    var loads = _loads;
    var ids = <String>[];
    // Each shape from the front, then from the side.
    for (var set in [stockMouths, stockMouthsSide]) {
      for (var shape in MouthShape.values) {
        var id = await CanvasMedia.saveVector(utf8.encode(set[shape]!));
        if (!_stillOn(loads)) return null;
        if (id == null) return "The mouths could not be kept.";
        ids.add(id);
      }
    }
    var n = MouthShape.values.length;
    var e = _document.elementById(spriteId);
    if (e is! SpriteElement) return null;
    var old = partId == null ? null : e.layerById(partId);
    var mouth = (old ?? SpriteElement(ElementBase(id: newElementId(), name: "Mouth"))).copyWith(
      sheet: "",
      vectorFrames: ids,
      sheetW: stockMouthWidth.round(),
      sheetH: stockMouthHeight.round(),
      rects: const [],
      columns: 1,
      rows: 1,
      pixelArt: false,
      actions: [
        for (var (i, m) in MouthShape.values.indexed)
          SpriteAction(m.name, frames: {
            SpriteFacing.front: [i],
            SpriteFacing.right: [n + i],
          }),
      ],
      action: MouthShape.rest.name,
      mouths: {for (var m in MouthShape.values) m: m.name},
      place: old?.place ?? _faceSpot(e, stockMouthWidth, stockMouthHeight),
    );
    beginInteraction();
    replaceElement(e.withLayer(mouth));
    endInteraction();
    showSpriteLayer(spriteId, mouth.id);
    return null;
  }

  /// addStockEyes gives sprite [spriteId] a pair of stock eyes (see
  /// stock_eyes.dart): each look from the front and from the side, on its
  /// own Eyes part, or on [partId] in place of its frames. Blinking by
  /// themselves from then on. Answers what stopped it.
  Future<String?> addStockEyes(String spriteId, {String? partId}) async {
    var loads = _loads;
    var ids = <String>[];
    for (var set in [stockEyes, stockEyesSide]) {
      for (var shape in EyeShape.values) {
        var id = await CanvasMedia.saveVector(utf8.encode(set[shape]!));
        if (!_stillOn(loads)) return null;
        if (id == null) return "The eyes could not be kept.";
        ids.add(id);
      }
    }
    var n = EyeShape.values.length;
    var e = _document.elementById(spriteId);
    if (e is! SpriteElement) return null;
    var old = partId == null ? null : e.layerById(partId);
    var eyes = (old ?? SpriteElement(ElementBase(id: newElementId(), name: "Eyes"))).copyWith(
      sheet: "",
      vectorFrames: ids,
      sheetW: stockEyeWidth.round(),
      sheetH: stockEyeHeight.round(),
      rects: const [],
      columns: 1,
      rows: 1,
      pixelArt: false,
      actions: [
        for (var (i, look) in EyeShape.values.indexed)
          SpriteAction(look.name, frames: {
            SpriteFacing.front: [i],
            SpriteFacing.right: [n + i],
          }),
      ],
      action: EyeShape.open.name,
      eyes: {for (var look in EyeShape.values) look: look.name},
      place: old?.place ?? _eyeSpot(e, stockEyeWidth, stockEyeHeight),
    );
    beginInteraction();
    replaceElement(e.withLayer(eyes));
    endInteraction();
    showSpriteLayer(spriteId, eyes.id);
    return null;
  }

  /// mouthsSpeakingWith are the sprites whose voice is sound [audioId], each
  /// with its lip sync as it is now: moved with the sound when it is dragged
  /// on its channel (moveMouthsBy).
  List<SpeakingWith> mouthsSpeakingWith(String audioId) => [
        for (var e in _document.elements.whereType<SpriteElement>())
          if (e.mouthLayer case var m? when m.spoken.isNotEmpty && voiceOfSprite(e)?.id == audioId)
            (e.id, m.spoken, e.eyesLayer?.looked ?? const []),
      ];

  /// moveMouthsBy puts each of [was]'s lip syncs [by] frames from where it
  /// was: kept in step with its voice moved as much.
  void moveMouthsBy(List<SpeakingWith> was, int by, {bool transient = false}) {
    var next = _document;
    for (var (id, spoken, looked) in was) {
      var e = next.elementById(id);
      if (e is! SpriteElement) continue;
      var moved = e.withSpoken([for (var k in spoken) (frame: math.max(0, k.frame + by), shape: k.shape)]);
      if (looked.isNotEmpty) {
        moved = moved.withLooked([for (var k in looked) (frame: math.max(0, k.frame + by), shape: k.shape)]);
      }
      next = next.withElement(moved);
    }
    apply(next, transient: transient);
  }

  /// _spriteOnion is how the sprite whose frame is being edited is drawn
  /// under it: that part's frames either side, tinted.
  SpriteOnion? _spriteOnion(SpriteElement e) {
    var f = _panelState.frameEdit;
    if (f == null || f.sprite != e.id) return null;
    var part = f.part == e.id ? e : e.layerById(f.part);
    if (part == null) return null;
    // Several open side by side: each is seen beside the others, so none
    // either side; the part's own frame only a faint ghost (the owner: posing a
    // frame, the sprite's full-coloured frame under it cluttered the page).
    var own = f.fresh || f.frame >= part.frameCount ? null : f.frame;
    if (_panelState.frameEditsOthers.isNotEmpty) return (part: f.part, before: null, after: null, own: own);
    var (before, after) = onionFrames(part, f.frame);
    return (part: f.part, before: before, after: after, own: own);
  }

  /// spriteFrameEditing is the sprite frame being edited, or null.
  FrameEdit? get spriteFrameEditing => _panelState.frameEdit;

  /// editSpriteFrame edits frame [frame] of part [partId] of sprite
  /// [spriteId]. A drawn frame opens on the canvas as a drawing laid
  /// exactly over it, the sprite shown faintly under it with the part's frames
  /// either side tinted in place of its own (onion skin: red before, blue
  /// after), and held still. The body's frame opens to draw on; a layer's
  /// (a mouth) picked, to move, size and turn on the face, and drawn on with
  /// a double-click. Saved with finishSpriteFrameEdit, or let go with
  /// cancelSpriteFrameEdit. A sheet's frame is painted on instead. Answers
  /// what stopped it.
  Future<String?> editSpriteFrame(String spriteId, String partId, int frame) async {
    var e = _document.elementById(spriteId);
    if (e is! SpriteElement) return null;
    var part = partId == e.id ? e : e.layerById(partId);
    if (part == null || frame < 0 || frame >= part.frameCount) return null;
    if (!part.drawsVectors) {
      if (identical(part, e) && e.hasSheet) {
        paintSprite(e.id);
        return null;
      }
      return "Only drawn frames and the sprite's own sheet can be edited here.";
    }
    if (_panelState.frameEdit != null) await finishSpriteFrameEdit();
    var loads = _loads;
    var bytes = await CanvasMedia.load(MediaKind.vector, part.vectorFrames[frame]);
    if (!_stillOn(loads)) return null;
    var read = bytes == null ? null : await importSvgAsync(utf8.decode(bytes, allowMalformed: true));
    if (!_stillOn(loads)) return null;
    if (read == null) return "That frame's drawing could not be read.";
    // As the sprite draws the frame now: where the painter lays it out.
    var now = _document.elementById(spriteId);
    if (now is! SpriteElement) return null;
    var (box: drawnIn, :on) = _spriteOnFrame(now);
    // A layer where it is placed on the body, a mouth on the face, turned
    // as it is drawn.
    var facing = now.directions ? now.facingAt(_frame) : SpriteFacing.front;
    var mirrored = now.sheetFrameAt(_frame, math.max(1, _document.frameRate))?.$2 ?? false;
    var layer = partId != now.id;
    var box = placedIn(part, drawnIn, facing: facing, mirrored: mirrored);
    var fitted = (part.place == null ? spriteFit : spriteFitCentred)(
        Size(part.sheetW.toDouble(), part.sheetH.toDouble()), box);
    var (dst, laid) = _overSprite(
        on, fitted, part.place == null ? 0.0 : turnedIn(part, facing: facing) * (mirrored ? -1 : 1));
    FrameEdit edit = (
      sprite: spriteId,
      part: partId,
      frame: frame,
      vector: newElementId(),
      opacity: now.opacity,
      locked: now.locked,
      facing: facing,
      mirrored: mirrored,
      fresh: false,
    );
    var v = VectorElement(
        ElementBase(
            id: edit.vector,
            name: "Frame ${frame + 1} of ${now.name.isEmpty ? "the sprite" : now.name}",
            frameOf: frameEditJson(edit),
            x: dst.left,
            y: dst.top,
            width: dst.width,
            height: dst.height,
            rotation: laid.rotation,
            skewX: laid.skewX,
            skewY: laid.skewY,
            lockAspect: true),
        viewBox: read.viewBox,
        // Squashed, the box's sides keep the frame's share of the drawing.
        fit: on == null ? VectorFit.contain : VectorFit.stretch,
        shapes: read.shapes,
        bones: read.bones);
    beginInteraction();
    addElement(v);
    // Faint, and held still: the drawing is laid over it where it is.
    replaceElement(now.withBase(opacity: now.opacity * 0.6, locked: true));
    endInteraction();
    _panelState.frameEdit = edit;
    spriteOnionOf = _onionHook;
    if (layer) {
      selectOnly(v.id);
    } else {
      editVector(v.id);
    }
    return null;
  }

  /// drawNewSpriteFrame opens a blank drawing on the canvas to be part
  /// [partId] of sprite [spriteId]'s next frame: laid over the sprite as big
  /// as its frames (as big as the sprite, for its first; a new layer's on
  /// the face), the frame before shown in red under it. Saved
  /// (finishSpriteFrameEdit), it is added after the others -- a first frame
  /// with an idle animation to play it. A sheet's part is painted instead.
  /// Answers what stopped it.
  Future<String?> drawNewSpriteFrame(String spriteId, String partId) async {
    var e = _document.elementById(spriteId);
    if (e is! SpriteElement) return null;
    var part = partId == e.id ? e : e.layerById(partId);
    if (part == null) return null;
    if (part.hasFrames && !part.drawsVectors) {
      return "Its frames are a sprite sheet: paint a new one there instead.";
    }
    if (_panelState.frameEdit != null) await finishSpriteFrameEdit();
    var now = _document.elementById(spriteId);
    if (now is! SpriteElement) return null;
    part = partId == now.id ? now : now.layerById(partId);
    if (part == null) return null;
    var layer = partId != now.id;
    // A mouth or eyes drawn from nothing: a frame their size on the face.
    // Any other part (a head, an arm) as big as the body, its first frame
    // fitted to what is drawn when saved.
    var face = layer && isFacePart(part);
    if (face && !part.hasFrames && part.place == null) {
      var eyes = part.isEyes || part.name.trim().toLowerCase() == "eyes";
      part = part.copyWith(sheetW: 120, sheetH: 80, place: (eyes ? _eyeSpot : _faceSpot)(now, 120, 80));
    }
    var own = part.hasFrames || face;
    var w = own ? part.sheetW.toDouble() : math.max(16.0, now.width.roundToDouble());
    var h = own ? part.sheetH.toDouble() : math.max(16.0, now.height.roundToDouble());
    var (box: drawnIn, :on) = _spriteOnFrame(now);
    var facing = now.directions ? now.facingAt(_frame) : SpriteFacing.front;
    var box = placedIn(part, drawnIn, facing: facing);
    var (dst, laid) = _overSprite(on, (part.place == null ? spriteFit : spriteFitCentred)(Size(w, h), box),
        part.place == null ? 0 : turnedIn(part, facing: facing));
    FrameEdit edit = (
      sprite: spriteId,
      part: partId,
      // A sprite with no frames yet still counts its one empty cell.
      frame: part.hasFrames ? part.frameCount : 0,
      vector: newElementId(),
      opacity: now.opacity,
      locked: now.locked,
      facing: facing,
      mirrored: false,
      fresh: true,
    );
    var v = VectorElement(
        ElementBase(
            id: edit.vector,
            name: "New frame of ${now.name.isEmpty ? "the sprite" : now.name}",
            frameOf: frameEditJson(edit),
            x: dst.left,
            y: dst.top,
            width: dst.width,
            height: dst.height,
            rotation: laid.rotation,
            skewX: laid.skewX,
            skewY: laid.skewY,
            lockAspect: true),
        viewBox: Rect.fromLTWH(0, 0, w, h),
        fit: on == null ? VectorFit.contain : VectorFit.stretch,
        shapes: const []);
    beginInteraction();
    addElement(v);
    var held = now.withBase(opacity: now.opacity * 0.6, locked: true) as SpriteElement;
    // A layer given its first size and place: kept as it is drawn.
    if (layer) held = held.withLayer(part);
    replaceElement(held);
    endInteraction();
    _panelState.frameEdit = edit;
    spriteOnionOf = _onionHook;
    editVector(v.id);
    return null;
  }

  /// _resumeSpriteFrameEdit opens again the sprite frame that was being
  /// edited when the canvas was closed, from the mark on its drawing
  /// (ElementBase.frameOf). A mark whose sprite or part has gone is taken
  /// off, leaving an ordinary drawing; a second is too.
  void _resumeSpriteFrameEdit() {
    var found = <FrameEdit>[];
    for (var e in _document.elements.whereType<VectorElement>().toList()) {
      if (e.base.frameOf.isEmpty) continue;
      var f = frameEditFromJson(e.base.frameOf, e.id);
      var sprite = f == null ? null : _document.elementById(f.sprite);
      var whole = sprite is SpriteElement && (f!.part == sprite.id || sprite.layerById(f.part) != null);
      // Several open together, of one sprite: all of them again.
      if (whole && (found.isEmpty || (found.first.sprite == f.sprite && found.first.part == f.part))) {
        found.add(f);
        if (frameEditAside(e.base.frameOf)) _panelState.frameEditAside.add(e.id);
        continue;
      }
      // Nothing to go back to: a drawing of its own.
      _document = _document.withElement(e.rebase(e.base.copyWith(frameOf: "")));
    }
    if (found.isEmpty) return;
    var f = found.first;
    _panelState.frameEditsOthers = found.sublist(1);
    _panelState.frameEdit = f;
    spriteOnionOf = _onionHook;
    // As it opened: the body's frame to draw on, a layer's picked.
    if (f.part == f.sprite) {
      editVector(f.vector);
    } else {
      _selection = {f.vector};
    }
  }

  /// editSpriteFrames opens [frames] of part [partId] of sprite [spriteId] on
  /// the canvas together: each its own drawing, the first where the frame
  /// stands and the rest side by side after it, each to be moved where it is
  /// wanted (over a lesson's guide, say) and drawn on in turn -- a tap on one
  /// (or switchSpriteFrameEdit) moves to it. Saved together
  /// (finishSpriteFrameEdit) or let go together. Where they stand changes
  /// nothing of the sprite. One frame is editSpriteFrame. Answers what
  /// stopped it.
  Future<String?> editSpriteFrames(String spriteId, String partId, List<int> frames) async {
    if (frames.length <= 1) return frames.isEmpty ? null : editSpriteFrame(spriteId, partId, frames.first);
    var e = _document.elementById(spriteId);
    if (e is! SpriteElement) return null;
    var part = partId == e.id ? e : e.layerById(partId);
    if (part == null || !part.drawsVectors) return "Only drawn frames can be opened together.";
    if (_panelState.frameEdit != null) await finishSpriteFrameEdit();
    var loads = _loads;
    var drawings = <(int, SvgImport)>[];
    for (var frame in frames) {
      if (frame < 0 || frame >= part.frameCount) continue;
      var bytes = await CanvasMedia.load(MediaKind.vector, part.vectorFrames[frame]);
      if (!_stillOn(loads)) return null;
      var read = bytes == null ? null : await importSvgAsync(utf8.decode(bytes, allowMalformed: true));
      if (!_stillOn(loads)) return null;
      if (read == null) return "Frame ${frame + 1}'s drawing could not be read.";
      drawings.add((frame, read));
    }
    var now = _document.elementById(spriteId);
    if (now is! SpriteElement || drawings.isEmpty) return null;
    part = partId == now.id ? now : now.layerById(partId);
    if (part == null) return null;
    var at = placeAt(now, _frame);
    var facing = now.directions ? now.facingAt(_frame) : SpriteFacing.front;
    var box = placedIn(part, Rect.fromLTWH(at.dx, at.dy, now.width, now.height), facing: facing);
    var dst = (part.place == null ? spriteFit : spriteFitCentred)(Size(part.sheetW.toDouble(), part.sheetH.toDouble()), box);
    // Laid in a grid on the page, every one of them on it: as big as they
    // are where that fits, smaller where it does not, the grid's shape the
    // one that keeps them biggest (the owner: side by side, some ran off the page
    // and could not be picked).
    var page = _document.size.size;
    var n = drawings.length;
    var best = (cols: n, k: 0.0);
    for (var cols = 1; cols <= n; cols++) {
      var rows = (n / cols).ceil();
      var gapShare = 0.1;
      var k = math.min(1.0, math.min(
          page.width * 0.92 / (cols * dst.width + (cols - 1) * dst.width * gapShare),
          page.height * 0.92 / (rows * dst.height + (rows - 1) * dst.height * gapShare)));
      // Of shapes keeping them as big, the widest: side by side where
      // they all fit in a row.
      if (k >= best.k) best = (cols: cols, k: k);
    }
    var cols = best.cols, rows = (n / cols).ceil();
    var cellW = dst.width * best.k, cellH = dst.height * best.k;
    var gap = cellW * 0.1;
    var gridW = cols * cellW + (cols - 1) * gap, gridH = rows * cellH + (rows - 1) * gap;
    var origin = Offset((page.width - gridW) / 2, (page.height - gridH) / 2);
    var edits = <FrameEdit>[];
    beginInteraction();
    for (var (i, (frame, read)) in drawings.indexed) {
      FrameEdit edit = (
        sprite: spriteId,
        part: partId,
        frame: frame,
        vector: newElementId(),
        opacity: now.opacity,
        locked: now.locked,
        facing: facing,
        mirrored: false,
        fresh: false,
      );
      var spot = Rect.fromLTWH(origin.dx + (i % cols) * (cellW + gap), origin.dy + (i ~/ cols) * (cellH + gap), cellW, cellH);
      addElement(VectorElement(
          ElementBase(
              id: edit.vector,
              name: "Frame ${frame + 1} of ${now.name.isEmpty ? "the sprite" : now.name}",
              x: spot.left,
              y: spot.top,
              width: spot.width,
              height: spot.height,
              lockAspect: true,
              frameOf: frameEditJson(edit, aside: true)),
          viewBox: read.viewBox,
          shapes: read.shapes,
          bones: read.bones));
      _panelState.frameEditAside.add(edit.vector);
      edits.add(edit);
    }
    replaceElement(now.withBase(opacity: now.opacity * 0.6, locked: true));
    endInteraction();
    _panelState.frameEdit = edits.first;
    _panelState.frameEditsOthers = edits.sublist(1);
    spriteOnionOf = _onionHook;
    editVector(edits.first.vector);
    return null;
  }

  /// switchSpriteFrameEdit moves to the frame open as drawing [vector], one
  /// of several open together: drawn on from now, the one before kept open.
  void switchSpriteFrameEdit(String vector) {
    var others = _panelState.frameEditsOthers;
    var at = others.indexWhere((f) => f.vector == vector);
    var was = _panelState.frameEdit;
    if (at < 0 || was == null) return;
    var to = others[at];
    _panelState.frameEditsOthers = [...others]..[at] = was;
    _panelState.frameEdit = to;
    // The tool in hand carries over: drawing frame after frame, the pencil
    // stays the pencil.
    var tool = _vectors.tool;
    editVector(to.vector);
    if (tool != VectorTool.select) vectorTool = tool;
  }

  /// cancelSpriteFrameEdit lets go of the frame being edited: its drawing
  /// taken off the canvas, the frame and the sprite as they were.
  void cancelSpriteFrameEdit() {
    var f = _panelState.frameEdit;
    if (f == null) return;
    if (_vectorEditing == f.vector) editVector(null);
    _panelState.frameEdit = null;
    var others = _panelState.frameEditsOthers;
    _panelState.frameEditsOthers = [];
    _panelState.frameEditAside.clear();
    if (spriteOnionOf == _onionHook) spriteOnionOf = null;
    beginInteraction();
    if (_document.elementById(f.vector) != null) deleteElement(f.vector);
    for (var o in others) {
      if (_document.elementById(o.vector) != null) deleteElement(o.vector);
    }
    if (_document.elementById(f.sprite) case SpriteElement e) {
      replaceElement(e.withBase(opacity: f.opacity, locked: f.locked));
    }
    endInteraction();
    selectOnly(f.sprite);
  }

  /// finishSpriteFrameEdit saves the drawing being edited as its sprite's
  /// frame (a new drawing in the Vectors store, so an undo brings the old
  /// one back) and, for a layer, where it was moved, sized and turned to as
  /// its place on the body (every one of its frames is drawn there); then
  /// takes the drawing off the canvas and shows the sprite again.
  ///
  /// Called again while it is saving, it is the same save.
  Future<void> finishSpriteFrameEdit() {
    var f = _panelState.frameEdit;
    if (f == null) return _panelState.frameEditSaving ?? Future.value();
    // Out of its points first, while it is still known as the frame (kept
    // its own box: see _fitEditedVector).
    if (_vectorEditing == f.vector) editVector(null);
    _panelState.frameEdit = null;
    // Several open together: each saved, one after another.
    var all = [f, ..._panelState.frameEditsOthers];
    _panelState.frameEditsOthers = [];
    if (spriteOnionOf == _onionHook) spriteOnionOf = null;
    Future<void> saveAll() async {
      for (var one in all) {
        await _saveSpriteFrameEdit(one);
      }
      _panelState.frameEditAside.clear();
      await _growPartsToDrawings(all);
    }

    return _panelState.frameEditSaving = saveAll().whenComplete(() => _panelState.frameEditSaving = null);
  }

  /// _growPartsToDrawings makes room in each part edited in [edits] for
  /// what was drawn past its frames' edges (the owner: drawn over the top of the
  /// frame, a head was cut off once saved, though whole when opened again).
  /// Each frame is drawn fitted to the part's box by its own size, so every
  /// frame of the part grows by the same margins, and the box with them:
  /// nothing drawn moves or changes size. A whole sprite grown keeps its
  /// parts where they are drawn. One undo step for each part grown.
  Future<void> _growPartsToDrawings(List<FrameEdit> edits) async {
    var loads = _loads;
    var byPart = <(String, String), Set<int>>{};
    for (var f in edits) {
      byPart.putIfAbsent((f.sprite, f.part), () => {}).add(f.frame);
    }
    for (var MapEntry(key: (spriteId, partId), value: frames) in byPart.entries) {
      var e = _document.elementById(spriteId);
      if (e is! SpriteElement) continue;
      var part = partId == e.id ? e : e.layerById(partId);
      if (part == null || !part.drawsVectors) continue;
      var ids = [...part.vectorFrames];
      var read = <SvgImport?>[];
      for (var id in ids) {
        var bytes = await CanvasMedia.load(MediaKind.vector, id);
        if (!_stillOn(loads)) return;
        read.add(bytes == null ? null : await importSvgAsync(utf8.decode(bytes, allowMalformed: true)));
        if (!_stillOn(loads)) return;
      }
      // How far past each edge, as shares of the frame: the most of any
      // frame edited.
      var (l, t, r, b) = (0.0, 0.0, 0.0, 0.0);
      for (var i in frames) {
        var one = i >= 0 && i < read.length ? read[i] : null;
        var vb = one?.viewBox;
        var drawn = one == null ? null : shapesBounds(one.shapes);
        if (vb == null || drawn == null || vb.width <= 0 || vb.height <= 0) continue;
        l = math.max(l, (vb.left - drawn.left) / vb.width);
        t = math.max(t, (vb.top - drawn.top) / vb.height);
        r = math.max(r, (drawn.right - vb.right) / vb.width);
        b = math.max(b, (drawn.bottom - vb.bottom) / vb.height);
      }
      if (math.max(math.max(l, t), math.max(r, b)) < 0.002) continue;
      // A little room past the drawing, on the sides it ran over.
      double room(double m) => m < 0.002 ? 0 : m + 0.02;
      (l, t, r, b) = (room(l), room(t), room(r), room(b));
      Rect grow(Rect a) => Rect.fromLTRB(
          a.left - l * a.width, a.top - t * a.height, a.right + r * a.width, a.bottom + b * a.height);
      Size? size;
      for (var (i, one) in read.indexed) {
        if (one == null || one.viewBox.isEmpty) continue;
        size ??= one.viewBox.size;
        var saved = await CanvasMedia.saveVector(utf8.encode(vectorSvg(grow(one.viewBox), one.shapes, bones: one.bones)));
        if (!_stillOn(loads)) return;
        // Not written: left as it was, and the part not grown at all.
        if (saved == null) {
          size = null;
          break;
        }
        ids[i] = saved;
      }
      if (size == null) continue;
      // Again: the sprite may have changed while the frames were written.
      e = _document.elementById(spriteId);
      if (e is! SpriteElement) continue;
      part = partId == e.id ? e : e.layerById(partId);
      if (part == null || part.vectorFrames.length != ids.length) continue;
      var grown = part.copyWith(
          vectorFrames: ids,
          sheetW: math.max(1, (part.sheetW * (1 + l + r)).round()),
          sheetH: math.max(1, (part.sheetH * (1 + t + b)).round()));
      SpriteElement next;
      if (partId == e.id) {
        // The sprite's box grown about where its frames are drawn in it; its
        // parts, shares of that box, put back where they were.
        var box = Rect.fromLTWH(e.x, e.y, e.width, e.height);
        var nb = grow((e.place == null ? spriteFit : spriteFitCentred)(size, box));
        if (nb.width <= 0 || nb.height <= 0) continue;
        Rect shares(Rect a) => Rect.fromLTWH(
            (a.left - nb.left) / nb.width, (a.top - nb.top) / nb.height, a.width / nb.width, a.height / nb.height);
        grown = grown.copyWith(layers: [
          for (var layer in grown.layers)
            layer.copyWith(
                place: shares(placedIn(layer, box)),
                placeSide: layer.placeSide == null ? null : shares(placedIn(layer, box, facing: SpriteFacing.left))),
        ]);
        next = grown.rebase(grown.base.copyWith(x: nb.left, y: nb.top, width: nb.width, height: nb.height))
            as SpriteElement;
      } else {
        // A part: its place on the body grown the same way, front and side.
        var box = Rect.fromLTWH(0, 0, e.width, e.height);
        if (box.isEmpty) continue;
        Rect regrow(SpriteFacing facing) {
          var g = grow(spriteFitCentred(size!, placedIn(part!, box, facing: facing)));
          return Rect.fromLTWH(g.left / box.width, g.top / box.height, g.width / box.width, g.height / box.height);
        }
        grown = grown.copyWith(
            place: regrow(SpriteFacing.front),
            placeSide: part.placeSide == null ? null : regrow(SpriteFacing.left));
        next = e.withLayer(grown);
      }
      beginInteraction();
      replaceElement(next);
      endInteraction();
    }
  }

  Future<void> _saveSpriteFrameEdit(FrameEdit f) async {
    var loads = _loads;
    if (_vectorEditing == f.vector) editVector(null);
    var v = _document.elementById(f.vector);
    // Posed by its skeleton: kept as it is seen, the pose its new rest.
    if (v is VectorElement) v = v.baked;
    String? id;
    // A new frame with nothing drawn on it: nothing to keep.
    if (f.fresh && (v is! VectorElement || (v.shapes ?? const []).isEmpty)) {
      _panelState.frameEdit = f;
      cancelSpriteFrameEdit();
      return;
    }
    // A character's only frame: its frame, and the sprite, made to fit what
    // was drawn -- drawn past the sprite's box, it is not cut off there. A
    // part's only frame too, the part placed where it was drawn (the owner: a
    // Head part drawn big was kept as a sliver of a mouth-sized frame); not
    // one turned, which would swing about another middle.
    var viewBox = v is VectorElement ? v.viewBox : Rect.zero;
    var shapes = v is VectorElement ? v.shapes : null;
    Rect? fitted;
    Offset? fitBy;
    var before = _document.elementById(f.sprite);
    var partBefore = before is! SpriteElement ? null : (f.part == f.sprite ? before : before.layerById(f.part));
    // Turned on the sprite: the drawing's turn against the sprite's as drawn.
    var onBefore = before is SpriteElement ? _spriteOnFrame(before).on : null;
    bool unturned(VectorElement v) => onBefore == null ? v.rotation == 0 : _backOnSprite(onBefore, v).$2.abs() < 1e-6;
    if (partBefore != null &&
        v is VectorElement &&
        shapes != null &&
        // Not a mouth or eyes: their frames keep one size, so each shape
        // keeps its size against the others.
        (f.part == f.sprite || (unturned(v) && !isFacePart(partBefore)))) {
      var only = f.fresh ? !partBefore.hasFrames : partBefore.drawsVectors && partBefore.frameCount == 1;
      var b = only ? shapesBounds(shapes) : null;
      if (b != null && !b.isEmpty) {
        b = b.inflate(math.max(b.width, b.height) * 0.03);
        var (kx, ky, by) = onCanvas(v);
        fitted = Rect.fromLTRB(b.left * kx + by.dx, b.top * ky + by.dy, b.right * kx + by.dx, b.bottom * ky + by.dy);
        shapes = shapesMoved(shapes, 1, 1, -b.topLeft);
        fitBy = b.topLeft;
        viewBox = Rect.fromLTWH(0, 0, b.width, b.height);
      }
    }
    if (shapes != null) {
      // Its skeleton with it, moved as its drawing was where that was fitted.
      var bones = v is VectorElement ? v.bones : const <VectorBone>[];
      if (fitBy != null) bones = [for (var b in bones) b.copyWith(x: b.x - fitBy.dx, y: b.y - fitBy.dy)];
      id = await CanvasMedia.saveVector(utf8.encode(vectorSvg(viewBox, shapes, bones: bones)));
      if (!_stillOn(loads)) return;
    }
    beginInteraction();
    if (_document.elementById(f.vector) != null) deleteElement(f.vector);
    var e = _document.elementById(f.sprite);
    if (e is SpriteElement) {
      var shown = e.withBase(opacity: f.opacity, locked: f.locked) as SpriteElement;
      var part = f.part == e.id ? shown : shown.layerById(f.part);
      if (part != null) {
        var edited = id == null
            ? part
            : f.fresh
                ? _withNewFrame(part, id, viewBox.size)
                : f.frame < part.vectorFrames.length
                    ? part.copyWith(vectorFrames: [...part.vectorFrames]..[f.frame] = id)
                    : part;
        var (box: drawnIn, :on) = _spriteOnFrame(shown);
        if (fitted != null && f.part == e.id && v is VectorElement) {
          // Its one frame's new size, and the sprite where it was drawn.
          edited = edited.copyWith(sheetW: viewBox.width.round(), sheetH: viewBox.height.round());
          var rest = on == null
              ? Rect.fromLTWH(edited.x + fitted.left - drawnIn.left, edited.y + fitted.top - drawnIn.top, fitted.width,
                  fitted.height)
              : _restUnder(shown, on, v, fitted);
          edited = edited.rebase(edited.base.copyWith(
              x: rest.left, y: rest.top, width: rest.width, height: rest.height, lockAspect: true)) as SpriteElement;
        }
        // A layer: where its drawing was put, as shares of the sprite -- the
        // drawing's own bounds, where its one frame was fitted to them.
        if (f.part != e.id && v is VectorElement && !_panelState.frameEditAside.contains(f.vector)) {
          if (fitted != null) {
            edited = edited.copyWith(sheetW: viewBox.width.round(), sheetH: viewBox.height.round());
            // Turned or slanted with the sprite, the fitted part keeps its
            // middle where it is drawn.
            var middle = on == null ? fitted.topLeft : v.boxFrame.place(fitted.center, v.bounds.center) - fitted.size.center(Offset.zero);
            v = v.rebase(v.base.copyWith(x: middle.dx, y: middle.dy, width: fitted.width, height: fitted.height));
          }
          edited = _placedFrom(shown, edited, v, f);
        }
        shown = f.part == e.id ? edited : shown.withLayer(edited);
      }
      replaceElement(shown);
    }
    endInteraction();
    selectOnly(f.sprite);
    // The frame just made, picked: added to an animation from there.
    if (f.fresh && id != null) pickSpriteFrame(f.part, f.frame);
  }

  /// _restUnder is the resting box sprite [e] is given so that the part
  /// [fitted] of drawing [v] laid over it (where [on] draws it) is its frame
  /// and stays where it is drawn: as large as that part is in the sprite's
  /// box, and put where, laid on by the same pose, its middle lands on that
  /// part's middle as drawn. A box of one size is laid on the same way
  /// wherever it is, so where a box at the page's corner lands says where
  /// to put it.
  Rect _restUnder(SpriteElement e, ElementOnPage on, VectorElement v, Rect fitted) {
    var (back, _) = _backOnSprite(on, v);
    var kx = v.width == 0 ? 1.0 : back.width / v.width, ky = v.height == 0 ? 1.0 : back.height / v.height;
    var w = fitted.width * kx, h = fitted.height * ky;
    var drawnMiddle = v.boxFrame.place(fitted.center, v.bounds.center);
    var trial = Rect.fromLTWH(0, 0, w, h);
    var sized = e.rebase(e.base.copyWith(x: 0, y: 0, width: w, height: h));
    var lands = sized.placedIn(trial, on.pose).place(trial.center) - trial.center;
    // Taken back through what a layout the sprite is docked in carries it by,
    // which a box of any size is carried by alike.
    var middle = on.place.uncarry(drawnMiddle) - lands;
    return Rect.fromCenter(center: middle, width: w, height: h);
  }

  /// _withNewFrame is [part] with drawing [id] added as its last frame: its
  /// first, the drawing's size its frames' and an idle animation to play it.
  SpriteElement _withNewFrame(SpriteElement part, String id, Size size) {
    if (part.hasFrames) return part.copyWith(vectorFrames: [...part.vectorFrames, id]);
    return part.copyWith(
      sheet: "",
      vectorFrames: [id],
      sheetW: size.width.round(),
      sheetH: size.height.round(),
      rects: const [],
      columns: 1,
      rows: 1,
      pixelArt: false,
      actions: part.actions.isEmpty ? const [SpriteAction("idle", frames: {SpriteFacing.front: [0]})] : null,
      action: part.actions.isEmpty ? "idle" : null,
    );
  }

  /// _placedFrom is [layer] placed where drawing [v] stood in for it on
  /// sprite [e]: its box as shares of the sprite's, its turn -- the side's
  /// place when it was edited facing sideways, mirrored back facing left.
  SpriteElement _placedFrom(SpriteElement e, SpriteElement layer, VectorElement v, FrameEdit f) {
    var (box: drawnIn, :on) = _spriteOnFrame(e);
    if (e.width <= 0 || e.height <= 0) return layer;
    Rect r;
    double turn;
    if (on == null) {
      var at = drawnIn.topLeft;
      r = Rect.fromLTWH((v.x - at.dx) / e.width, (v.y - at.dy) / e.height, v.width / e.width, v.height / e.height);
      turn = v.rotation;
    } else {
      // Taken back through where the sprite is drawn into its own box.
      var (back, t) = _backOnSprite(on, v);
      var b = on.box;
      r = Rect.fromLTWH(
          (back.left - b.left) / b.width, (back.top - b.top) / b.height, back.width / b.width, back.height / b.height);
      turn = t;
    }
    if (f.mirrored) {
      r = Rect.fromLTWH(1 - r.right, r.top, r.width, r.height);
      turn = -turn;
    }
    turn = ((turn + 180) % 360) - 180;
    var side = f.facing == SpriteFacing.left || f.facing == SpriteFacing.right;
    // Edited facing sideways: its side place, set apart from the front's.
    return side ? layer.copyWith(placeSide: r, turnSide: turn) : layer.copyWith(place: r, turn: turn);
  }

  /// spriteWithMouth is [e] with a mouth the lip sync can move: as it is
  /// when it has one, else with a mouth map guessed from the animation names
  /// of a layer (or itself) naming at least four mouth shapes; null for none.
  SpriteElement? spriteWithMouth(SpriteElement e) {
    if (e.mouthLayer != null) return e;
    for (var l in [...e.layers, e]) {
      var guess = l.mouthsGuessed;
      if (guess.length < 4) continue;
      if (identical(l, e)) return e.copyWith(mouths: guess);
      return e.withLayer(l.copyWith(mouths: guess));
    }
    return null;
  }

  /// _peaksOf is how loud recording [asset] is from [from] to [to] seconds
  /// of its [length], a hundred readings a second; null where it cannot be
  /// read.
  Future<Float32List?> _peaksOf(String asset, double length, double from, double to) async {
    var file = await CanvasMedia.existingPath(MediaKind.audio, asset);
    if (file == null) return null;
    var count = math.max(1, (length * 100).ceil());
    var peaks = await audio.engine.peaks(file, count);
    if (peaks == null) return null;
    var a = (from / length * count).floor().clamp(0, count);
    var b = (to / length * count).ceil().clamp(a, count);
    return b > a ? Float32List.sublistView(peaks, a, b) : null;
  }

  /// _takeWords are [voice]'s words where it is a Speech device's take, as
  /// run frames from [voiceAt], kept by its trim; null for any other sound.
  List<SpokenWord>? _takeWords(AudioElement voice, int voiceAt, int rate) {
    var source = voice.clip.playlist.firstOrNull;
    if (source == null) return null;
    var take = voice.clip.mix.speech?.takes
        .where((t) => t.assetId == source.assetId)
        .firstOrNull;
    if (take == null || take.words.isEmpty) return null;
    var end = source.end > 0 ? source.end : take.length;
    return [
      for (var w in take.words)
        if (w.end > source.start && w.start < end)
          SpokenWord(
              text: w.text,
              frame: voiceAt + ((w.start - source.start) * rate).round(),
              end: voiceAt + ((w.end - source.start) * rate).round(),
              from: "voice:${voice.id}"),
    ];
  }

  /// clearLipSync takes every mouth off [e], a 3D character.
  void clearLipSync(CanvasElement e) => replaceElement(switch (e) {
        Character3dElement c => c.performing(c.performance.withMouths(const [])),
        SpriteElement s => s.withSpoken(const []),
        _ => e,
      });

  /// stageFilmed is [stage] with its camera at [camera]: its own setting
  /// until the camera is keyed, then this frame's key.
  StageElement stageFilmed(StageElement stage, StageCamera camera) {
    var keyed = stage.track?.keys
            .any((k) => k.values.keys.any((c) => c.startsWith("cam."))) ??
        false;
    if (!keyed) return stage.copyWith(camera: camera);
    return stage.withBase(
            track: _pinnedAt(stage.track!, _frame, camera.channels))
        as StageElement;
  }

  /// stageOf is the stage called [id] as it is drawn on this canvas: a
  /// Background element showing one, or the background behind the canvas.
  StageElement? stageOf(String id) => stageNamed(id, _document.elements,
      backdrop: _document.drawnBackground, page: _document.size.rect);

  /// putStage writes [stage] back where it lives (see putBackdrop), its
  /// settings and its camera's keys both.
  void putStage(StageElement stage, {bool transient = false}) =>
      putBackdrop(stage, transient: transient);

  /// parallaxOf is the parallax scenery [id] as drawn, as [stageOf] is.
  ParallaxElement? parallaxOf(String id) {
    if (id == backgroundParallaxId) {
      var bg = _document.drawnBackground;
      return bg.isParallax ? bg.parallaxOn(_document.size.rect) : null;
    }
    if (_document.elementById(id) case BackgroundElement b
        when b.isParallax) {
      return b.parallaxed;
    }
    return null;
  }

  /// parallaxFilmed is [p] with its camera at [camera], as [stageFilmed].
  ParallaxElement parallaxFilmed(ParallaxElement p, ParallaxCamera camera) {
    if (!_cameraKeyed(p)) return p.copyWith(camera: camera);
    return p.withBase(track: _pinnedAt(p.track!, _frame, camera.channels))
        as ParallaxElement;
  }

  /// putBackdrop writes a stage or a parallax back where it lives: its
  /// Background element, or the background behind the canvas.
  void putBackdrop(CanvasElement backdrop, {bool transient = false}) {
    var bg = _document.editedBackground;
    switch (backdrop) {
      case StageElement s when s.id == backgroundStageId:
        setBackground(bg.copyWith(backdrop: BackdropKind.stage, stage: s),
            transient: transient);
        return;
      case ParallaxElement p when p.id == backgroundParallaxId:
        setBackground(
            bg.copyWith(backdrop: BackdropKind.parallax, parallax: p),
            transient: transient);
        return;
    }
    if (_document.elementById(backdrop.id) case BackgroundElement b) {
      switch (backdrop) {
        case StageElement s:
          replaceElement(b.withStage(s), transient: transient);
          return;
        case ParallaxElement p:
          replaceElement(b.withParallax(p), transient: transient);
          return;
      }
    }
    replaceElement(backdrop, transient: transient);
  }

  /// panAcross keys [p]'s camera to travel [distance] design units across
  /// the scene, from the first frame to the last.
  void panAcross(ParallaxElement p, double distance) {
    var last = math.max(1, _document.frames - 1);
    var from = p.cameraAt(0);
    var track = _pinnedAt(p.track ?? ElementTrack.empty, 0, from.channels);
    track =
        _pinnedAt(track, last, from.copyWith(x: from.x + distance).channels);
    putBackdrop(p.withBase(track: track));
  }

  bool _cameraKeyed(CanvasElement e) =>
      e.track?.keys.any((k) => k.values.keys.any((c) => c.startsWith("cam."))) ??
      false;

  /// _cameraNow and _cameraRest are a filmed backdrop's camera on this frame
  /// and its own setting, as keyframe channels.
  Map<String, double> _cameraNow(CanvasElement e) => switch (e) {
        StageElement s => s.cameraAt(_frame).channels,
        ParallaxElement p => p.cameraAt(_frame).channels,
        _ => const {},
      };

  Map<String, double> _cameraRest(CanvasElement e) => switch (e) {
        StageElement s => s.camera.channels,
        ParallaxElement p => p.camera.channels,
        _ => const {},
      };

  /// keyCamera keys [stage]'s camera on this frame, and on the first frame
  /// the first time, so the move starts where the camera was.
  void keyCamera(CanvasElement stage) {
    var track = stage.track ?? ElementTrack.empty;
    if (!_cameraKeyed(stage) && _frame != 0) {
      track = _pinnedAt(track, 0, _cameraRest(stage));
    }
    putBackdrop(
        stage.withBase(track: _pinnedAt(track, _frame, _cameraNow(stage))));
  }

  bool hasCameraKey(CanvasElement stage) =>
      stage.track
          ?.keyAt(_frame)
          ?.values
          .keys
          .any((c) => c.startsWith("cam.")) ??
      false;

  void clearCameraKey(CanvasElement stage) {
    var track = stage.track;
    var at = track?.keyAt(_frame);
    if (track == null || at == null) return;
    var without = at.copyWith(values: {
      for (var v in at.values.entries)
        if (!v.key.startsWith("cam.")) v.key: v.value,
    });
    putBackdrop(stage.withBase(
        track: without.isRest && without.frame != 0
            ? track.withoutFrame(_frame)
            : track.withKey(without)));
  }

  bool spotKeyed(CanvasElement e) =>
      e.track?.keys.any((k) => k.values.keys.any((c) => c.startsWith("spot."))) ??
      false;

  /// spotted is [e] standing at [spot]: its own spot until keyed, then this
  /// frame's key. Its stage and how it stands are never keyed.
  CanvasElement spotted(CanvasElement e, StageSpot spot) {
    var own = e.base.spot;
    if (own == null || !spotKeyed(e)) return e.withBase(spot: spot);
    var kept = e.withBase(
        spot: own.copyWith(stage: spot.stage, stand: spot.stand));
    return kept.withBase(track: _pinnedAt(e.track!, _frame, spot.channels));
  }

  /// keySpot keys [e]'s spot here, and the first time frame 0 too.
  void keySpot(CanvasElement e) {
    var spot = e.spotAt(_frame);
    if (spot == null) return;
    var track = e.track ?? ElementTrack.empty;
    if (!spotKeyed(e) && _frame != 0) {
      track = _pinnedAt(track, 0, e.base.spot!.channels);
    }
    replaceElement(e.withBase(track: _pinnedAt(track, _frame, spot.channels)));
  }

  bool hasSpotKey(CanvasElement e) =>
      e.track
          ?.keyAt(_frame)
          ?.values
          .keys
          .any((c) => c.startsWith("spot.")) ??
      false;

  void clearSpotKey(CanvasElement e) {
    var track = e.track;
    var at = track?.keyAt(_frame);
    if (track == null || at == null) return;
    var without = at.copyWith(values: {
      for (var v in at.values.entries)
        if (!v.key.startsWith("spot.")) v.key: v.value,
    });
    replaceElement(e.withBase(
        track: without.isRest && without.frame != 0
            ? track.withoutFrame(_frame)
            : track.withKey(without)));
  }
}
