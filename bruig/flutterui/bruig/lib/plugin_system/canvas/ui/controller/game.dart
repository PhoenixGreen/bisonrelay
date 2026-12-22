part of '../canvas_controller.dart';

// A canvas played as a game, and practising. Part of CanvasController. Its
// state is _GameState, at the end of this file.

extension CanvasGame on CanvasController {
  /// gameTabOpen is whether the Game tab is showing: the stage draws what a
  /// game touches while it is -- see gameTouchArea.
  bool get gameTabOpen => _gameState.tabOpen;

  set gameTabOpen(bool on) {
    if (on == _gameState.tabOpen) return;
    _gameState.tabOpen = on;
    notifyListeners();
  }

  /// gaming is whether the canvas is being played as a game: what is set to
  /// be played answers keys and controllers, and the view follows the
  /// player. See canvas_game.dart.
  bool get gaming => _game != null;

  @visibleForTesting
  GameRun? get game => _game;

  /// gameView is the canvas as the game has it now, for the stage to draw,
  /// or null when not playing.
  CanvasDocument? get gameView => _gameState.view;

  /// gameFraming is how a game frames the page: the view following its
  /// player as closely as it asks (GameRun.framing), with the scene's Camera
  /// on it (push in, shake, moves round the player), or the scene's framing
  /// alone where the game asks for none. Null for the page as it is.
  (double, Offset)? get gameFraming {
    var run = _game;
    var scene = sceneFraming(_document, _frame, live: liveMotion);
    var own = run?.framing;
    if (own == null) return scene;
    var page = _document.size.rect;
    var (zoom, at) = own;
    // The Camera's own move, before it is held in to the page: at the
    // page's size its shake would be clamped away.
    if (cameraOf(_document) case var cam? when !isStageScene(_document)) {
      var pose = poseWithMotion(cam, _frame, _document, live: liveMotion);
      zoom *= math.max(1.0,
          page.width / math.max(1.0, cam.width) * math.max(0.01, pose.scale));
      at += cam.bounds.center + Offset(pose.dx, pose.dy) - page.center;
    }
    var hx = page.width / 2 / zoom, hy = page.height / 2 / zoom;
    return (
      zoom,
      Offset(at.dx.clamp(page.left + hx, page.right - hx),
          at.dy.clamp(page.top + hy, page.bottom - hy)),
    );
  }

  /// gameChange is the scene a game is leaving while its transition plays:
  /// as last seen and on which frame, the transition, and how far through
  /// it is (0 to 1, eased), or null when none is playing. Its elements'
  /// slot playback is held as it was left; the next scene's start clears it.
  (CanvasDocument, int, SceneTransition, double, LiveMotion)? get gameChange {
    var left = _gameState.left;
    if (left == null || !gaming) return null;
    var (from, at, over, began, live) = left;
    var length = over.frames / math.max(1, _document.frameRate);
    var t = length <= 0 ? 1.0 : (_gameClock - began) / length;
    if (t >= 1) {
      _gameState.left = null;
      return null;
    }
    return (from, at, over, over.ease.apply(t.clamp(0.0, 1.0)), live);
  }

  /// _gameLeaving keeps the scene being left, as last seen, for its
  /// transition to play from.
  void _gameLeaving() {
    _gameSceneEndSounds();
    // As last seen, or as it is now if left on its very first step.
    var seen = _gameState.view ??
        switch (_game) {
          var run? => spoken(
              run.view(_document, frame: _frame, playing: _touchClipPlaying)),
          null => null,
        };
    var over = _document.transitionAfter(_document.at);
    _gameState.left = seen == null || over.kind == SceneTransitionKind.cut
        ? null
        : (seen, _frame, over, _gameClock, motionPlayer.frozen());
  }

  /// makingGame is whether the canvas is being made into a game (see
  /// CanvasDocument.game). Turned off, it stops being played.
  set makingGame(bool on) {
    if (on == _document.game) return;
    if (!on) gaming = false;
    apply(_document.copyWith(game: on));
  }

  set gaming(bool on) {
    if (on == gaming) return;
    if (on) {
      // Start on its own first scene (a title, a menu), and come back to
      // the one being worked on after.
      _gameState.sceneBeforeGame = _document.at;
      var start = _document.gameStart.isEmpty
          ? -1
          : _document.sceneIndexNamed(_document.gameStart);
      if (start >= 0 && start != _document.at) goToScene(start);
      // From its beginning (a title, a wait for Space), not wherever the
      // playhead was left while editing.
      frame = 0;
      var run = GameRun();
      _game = run;
      _gameClockWatch
        ..reset()
        ..start();
      unawaited(run.listen());
      HardwareKeyboard.instance.addHandler(_gameKeyHook);
      _gameState.watch
        ..reset()
        ..start();
      _gameTimer = Timer.periodic(const Duration(milliseconds: 16), (_) {
        var dt = _gameState.watch.elapsedMicroseconds / 1e6;
        _gameState.watch
          ..reset()
          ..start();
        stepGame(math.min(dt, 0.05));
      });
      if (!playing) play();
      // The start scene's sounds after Play, which stops slots playing on
      // their own.
      _gameSceneSounds();
      _gameMotionStart();
    } else {
      // The game's slots stop with it, at once rather than on the next bar,
      // while it is still on its own clock.
      _haltClips();
      // Its elements' slots too: back on their timelines, and endless
      // motion back on the timeline's time.
      motionPlayer.clear();
      motionPlayer.running = null;
      for (var id in _gameState.sounded) {
        audio.stop(id);
      }
      _gameState.sounded.clear();
      // Where it last set each channel's sound off: heard from there only
      // while it plays, not in the editor after, nor on another canvas.
      _soundFrom.clear();
      _gameClockWatch.stop();
      // Held by a pause, let go: the engine is shared.
      if (_gamePaused) {
        if (audio.engine case DartAudioEngine e) e.held = false;
      }
      HardwareKeyboard.instance.removeHandler(_gameKeyHook);
      _gameTimer?.cancel();
      _gameTimer = null;
      _game?.dispose();
      _game = null;
      _gameState.view = null;
      _gameState.left = null;
      _gamePaused = false;
      if (playing) pause();
      if (_gameState.sceneBeforeGame case var at? when at != _document.at) {
        goToScene(at);
      }
      _gameState.sceneBeforeGame = null;
    }
    notifyListeners();
  }

  /// gamePaused is whether a game being played is held: bodies still, the
  /// timeline stopped.
  bool get gamePaused => _gamePaused;

  set gamePaused(bool on) {
    if (!gaming || on == _gamePaused) return;
    _gamePaused = on;
    // Its sound held with it, every voice where it is, and its slots' clock,
    // so they go on from there.
    if (audio.engine case DartAudioEngine e) e.held = on;
    if (on) {
      _gameClockWatch.stop();
      if (playing) pause();
    } else {
      _gameClockWatch.start();
      // From now, not from when it was held: no leap forward on letting go.
      _gameState.watch
        ..reset()
        ..start();
      play();
    }
    notifyListeners();
  }

  /// stepGame moves the game on by [dt] seconds.
  void stepGame(double dt) {
    var run = _game;
    if (run == null) return;
    // Its slots, on its own clock, held or not, stopped on its timeline
    // or not.
    if (_clipChannels.isNotEmpty) {
      _sessionStep(_sessionNow);
      _applyMix();
    }
    if (_gamePaused) return;
    // The elements' slots on the game's clock, before the bodies move
    // against where they have got to.
    if (motionPlayer.offTimeline) _motionStep();
    // The game's own time, for endless motion: on through a timeline stop
    // and past its end (see LiveMotion.running). As far as this step goes,
    // so what is drawn is where the bodies met it.
    motionPlayer.running = run.clock + dt;
    run.step(_document, _frame, dt, live: liveMotion);
    // What the game asked for: a sound, another scene, the end.
    var asked = [...run.events];
    run.events.clear();
    for (var event in asked) {
      if (event.sound case var ref?) gameSound(ref, from: event.soundFrom);
      // Another scene: a chosen one, the next (game over after the last),
      // or the game's first when restarted.
      if (event.scene case var id?) _gameScene(run, id);
      if (event.next) {
        var next = _document.at + 1;
        if (next >= _document.allScenes.length) {
          // Past the last: the game over, as its last scene ends.
          _gameSceneEndSounds();
          gaming = false;
          return;
        }
        _gameEnter(run, next);
      }
      if (event.restart) _gameRestart(run);
      if (event.press case var id?) {
        _gamePress(run, id);
        // Pressed in a game is clicked: its clips that start on that.
        fireMotionTrigger(ClipTriggerKind.clicked, id);
      }
      if (event.touched case var id?) {
        fireMotionTrigger(ClipTriggerKind.touched, id);
      }
      if (event.hit case var id?) {
        fireMotionTrigger(ClipTriggerKind.hit, id);
      }
      if (event.counted case (var id, var value)) {
        fireMotionTrigger(ClipTriggerKind.count, id, value.toDouble());
      }
      if (event.stop) {
        _gameSceneEndSounds();
        gaming = false;
        return;
      }
    }
    _gameState.view =
        spoken(run.view(_document, frame: _frame, playing: _touchClipPlaying));
    // A step of the game is not a change to the canvas: see _notifyStep.
    _notifyStep();
  }

  /// waitingFor is the action a stop is waiting for, by id, or null.
  @visibleForTesting
  String? get waitingFor => _gameState.waitingFor;

  /// _waitForAction holds a stop until [id] is pressed on keyboard or
  /// controller, then plays on. Pressing Play meanwhile also ends the wait.
  void _waitForAction(String id) {
    _endWait();
    _gameState.waitingFor = id;
    HardwareKeyboard.instance.addHandler(_waitKeyHook);
    var input = GameInput();
    try {
      _gameState.waitPads = Gamepads.normalizedEvents.listen((e) {
        input.gamepad(e);
        var action = _waitedAction;
        if (action != null && action.pad.any(input.pad.contains)) {
          _goOnFromWait();
        }
      });
    } catch (exception) {
      debugPrint("Controllers are not available: $exception");
    }
  }

  ControlAction? get _waitedAction => _document.controlsNow
      .where((a) => a.id == _gameState.waitingFor)
      .firstOrNull;

  bool _waitKey(KeyEvent event) => waitKey(event);

  /// waitKey is a key while a stop waits: the waited action's, pressed,
  /// plays on.
  @visibleForTesting
  bool waitKey(KeyEvent event) {
    var action = _waitedAction;
    if (action == null || event is! KeyDownEvent) return false;
    if (!action.keys.contains(event.logicalKey.keyId)) return false;
    _goOnFromWait();
    return true;
  }

  void _goOnFromWait() {
    _endWait();
    play();
  }

  void _endWait() {
    if (_gameState.waitingFor == null) return;
    _gameState.waitingFor = null;
    HardwareKeyboard.instance.removeHandler(_waitKeyHook);
    unawaited(_gameState.waitPads?.cancel());
    _gameState.waitPads = null;
  }

  /// _gameScene goes to scene [id] (by id or name) for the game: its
  /// players where they were put, the counts carried on.
  void _gameScene(GameRun run, String id) {
    var to = _document.sceneIndexNamed(id);
    if (to < 0) return;
    _gameEnter(run, to);
  }

  /// _gameEnter moves the game on to scene [to]: the one left giving way,
  /// this one from its beginning (not the frame it was left on while
  /// editing), its timeline playing, its sounds and clips started. A stop
  /// held by the scene left (a title's "Press Space") must not carry over,
  /// or it holds the timeline of every later level at its first frame.
  void _gameEnter(GameRun run, int to) {
    _gameLeaving();
    goToScene(to);
    frame = 0;
    run.newScene();
    // Played, as the game's start plays it, before its sounds, since Play
    // stops slots playing on their own.
    if (!playing) play();
    _gameSceneSounds();
    _gameMotionStart();
  }

  /// _gameRestart begins the game again: counts at their starts, on the
  /// scene it begins on (CanvasDocument.gameStart, else this one from its
  /// beginning), its sounds and clips started as they were.
  void _gameRestart(GameRun run) {
    run.startOver(_document);
    if (_document.gameStart.isNotEmpty &&
        _document.sceneIndexNamed(_document.gameStart) >= 0) {
      _gameScene(run, _document.gameStart);
      return;
    }
    _gameEnter(run, _document.at);
  }

  /// _touchClipPlaying is whether [id] is playing a clip a touch or hit
  /// started (a coin's pop, a foe's fall), during which a taken pickup or
  /// beaten foe stays in view.
  bool _touchClipPlaying(String id) {
    // One copy of an element reused, by its key: its element's clips.
    var at = id.indexOf("#");
    var e = _document.elementById(at > 0 ? id.substring(0, at) : id);
    if (e == null) return false;
    var onTouch = {
      for (var c in e.base.motion.clips)
        if (c.triggers.any((t) =>
            t.kind == ClipTriggerKind.touched || t.kind == ClipTriggerKind.hit))
          c.id,
    };
    return onTouch.isNotEmpty && motionPlayer.isPlaying(id, only: onTouch);
  }

  /// _gameMotionStart is a scene beginning in a game: its elements' slots
  /// cleared and the clips that start with the scene started.
  void _gameMotionStart() {
    motionPlayer.clear();
    fireMotionTrigger(ClipTriggerKind.sceneStarts);
  }

  /// gameSound plays what a game asks for by [ref] (see gameSoundOf): a
  /// sound on the canvas, from its start; a mixer slot, at once unless its
  /// Launch waits for a beat or bar; or a channel's slots stopped, at once.
  ///
  /// [from], if given, is where across the page the sound is set off (a
  /// touched instance of a reused element), so a placed sound is heard
  /// from there.
  void gameSound(String ref, {double? from}) {
    switch (gameSoundOf(ref)) {
      case GameSoundElement(:var id):
        if (_audioById(id) case var sound?) {
          var channel = CanvasController._channelOf(sound);
          if (from != null && sound.clip.place.by == PlaceBy.canvas) {
            _soundFrom[channel] =
                heardAcross(_document, from, sound.clip.place);
          } else {
            _soundFrom.remove(channel);
          }
          audio.stop(id);
          _gameState.sounded.add(id);
          unawaited(audio.play(sound));
        }
      case GameSoundSlot(:var clip):
        if (session.find(clip) case (var channel, var row)) {
          var c = session.at(channel, row)!;
          launchClip(channel, row, quantise: c.quantise ?? Quantise.off);
        }
      case GameSoundStop(:var channel):
        stopChannelClips(channel, now: true);
      case null:
        break;
    }
  }

  /// spoken is [doc] with each character that speaks for a channel (see
  /// CharacterPerformance.speaksFor) speaking while a slot is heard on it:
  /// its mouth the take's at the moment reached, and shown. [doc] itself
  /// where nobody is speaking.
  CanvasDocument spoken(CanvasDocument doc) {
    if (_clipChannels.isEmpty) return doc;
    var changed = false;
    List<CanvasElement> speaking(List<CanvasElement> elements) => [
          for (var e in elements)
            if (e is Character3dElement && e.performance.speaksFor.isNotEmpty)
              (_speaking3dAs(e) ?? e)
            else
              e,
        ];
    var elements = speaking(doc.elements);
    for (var (i, e) in elements.indexed) {
      if (!identical(e, doc.elements[i])) changed = true;
    }
    var out = changed ? doc.copyWith(elements: elements) : doc;
    if (doc.masterScene case var m? when !doc.editingMaster) {
      var mine = speaking(m.elements);
      var any = false;
      for (var (i, e) in mine.indexed) {
        if (!identical(e, m.elements[i])) any = true;
      }
      if (any) out = out.withMaster(m.copyWith(elements: mine));
    }
    return out;
  }

  /// _speaking3dAs is 3D character [e] saying what its channel's slot says
  /// now, shown while it does, or null where nothing is heard on it.
  Character3dElement? _speaking3dAs(Character3dElement e) {
    var mouth = _heardMouth(e.performance.speaksFor);
    // Nothing heard on its channel: its mouth shut rather than the face's
    // own, which may have been made open-mouthed and would stay open after
    // every line.
    if (mouth == null) {
      return _clipChannels.containsKey(e.performance.speaksFor)
          ? e.performing(e.performance
              .copyWith(mouths: [(t: -1e6, shape: MouthShape.rest)]))
          : null;
    }
    // Held from long before any frame of its scene: it is the mouth now,
    // wherever its scene has got to.
    var spoke =
        e.performing(e.performance.copyWith(mouths: [(t: -1e6, shape: mouth)]));
    return e.visible
        ? spoke
        : spoke.withBase(visible: true) as Character3dElement;
  }

  /// _heardMouth is the mouth channel [key]'s slot says now, or null where
  /// nothing is heard on it.
  MouthShape? _heardMouth(String key) {
    var ch = _clipChannels[key];
    var play = ch?.now;
    if (ch == null || play == null || play.sound == null) return null;
    var now = _sessionNow;
    var t = now - play.origin;
    if (now < play.from || (!play.loops && t >= play.length)) return null;
    if (ch.stopAt case var stop? when now >= stop) return null;
    var rate = math.max(1, _document.frameRate);
    var sound = play.sound!;
    var heard = ((sound.start + play.into(t)) * rate).floor();
    var mouth = MouthShape.rest;
    for (var k in _slotMouths(play.clipId, sound, rate) ?? const <MouthKey>[]) {
      if (k.frame > heard) break;
      mouth = k.shape;
    }
    return mouth;
  }

  /// _slotMouths are the mouths of slot [clipId] playing [sound], by its
  /// file's frames: from its words for a Speech device's take (found on any
  /// channel), else from its loudness, read once in the background (null
  /// until then).
  List<MouthKey>? _slotMouths(String clipId, MediaSource sound, int rate) {
    var key = "$clipId:${sound.assetId}:$rate";
    if (_gameState.mouthsOfSlots.containsKey(key)) {
      return _gameState.mouthsOfSlots[key];
    }
    SpeechTake? take;
    for (var e in [
      ..._document.elements,
      for (var sc in _document.allScenes) ...sc.elements,
      ...?_document.master?.elements,
    ]) {
      if (e is! AudioElement) continue;
      var speech = e.clip.mix.speech;
      for (var t in [
        ...?speech?.takes,
        for (var l in speech?.lines ?? const <SpeechLine>[]) ...l.takes,
      ]) {
        if (t.assetId == sound.assetId && t.words.isNotEmpty) take = t;
      }
    }
    List<SpokenWord>? words;
    if (take != null) {
      words = [
        for (var w in take.words)
          SpokenWord(
              text: w.text,
              frame: (w.start * rate).round(),
              end: (w.end * rate).round(),
              from: "slot:$clipId"),
      ];
    }
    // From its words at once, where it has them, and once its sound has been
    // read, fitted to the voice as heard (mouthsFromWordsHeard): words timed
    // by length alone drift from it.
    _gameState.mouthsOfSlots[key] =
        words == null ? null : mouthsFromWords(words, frameRate: rate);
    var loads = _loads;
    unawaited(() async {
      var length = sound.length;
      if (length <= 0) return;
      var file = await CanvasMedia.existingPath(MediaKind.audio, sound.assetId);
      if (file == null || !_stillOn(loads)) return;
      var count = math.max(1, (length * 100).ceil());
      var peaks = await audio.engine.peaks(file, count);
      if (peaks == null || !_stillOn(loads)) return;
      _gameState.mouthsOfSlots[key] = words == null
          ? mouthsFromLoudness(peaks, length,
              startFrame: 0, frameRate: rate, feel: const LipSyncFeel())
          : mouthsFromWordsHeard(words, peaks, length, frameRate: rate);
      notifyListeners();
    }());
    return _gameState.mouthsOfSlots[key];
  }

  /// _gameSceneSounds is what each channel does as a game comes to the
  /// scene showing: see CanvasScene.gameSounds.
  void _gameSceneSounds() {
    for (var MapEntry(key: channel, value: does)
        in _document.scene.gameSounds.entries) {
      gameSound(does == "stop" ? gameSoundStop(channel) : does);
    }
  }

  /// _gameSceneEndSounds is what each channel does as the game leaves the
  /// scene showing, for another or ending on it: see
  /// CanvasScene.gameSoundsAtEnd.
  void _gameSceneEndSounds() {
    for (var MapEntry(key: channel, value: does)
        in _document.scene.gameSoundsAtEnd.entries) {
      gameSound(does == "stop" ? gameSoundStop(channel) : does);
    }
  }

  /// _gamePress is [id] pressed by an action while the game plays: what a
  /// click would do (a Button's own action, else its press). Shown or
  /// hidden is the game's state, not the document's: stopped, the gate is
  /// where it was put. A link is not followed mid-game.
  void _gamePress(GameRun run, String id) {
    var e = _document.elementById(id);
    if (e == null) return;
    if (e.base.play.pressSound case var ref when ref.isNotEmpty) {
      gameSound(ref);
    }
    var action = e is ButtonElement ? e.action : e.base.play.press;
    switch (action.kind) {
      case ButtonActionKind.toggleElement:
        if (action.elementId.isNotEmpty) run.toggle(action.elementId);
      case ButtonActionKind.goToScene:
        _gameScene(run, action.elementId);
      case ButtonActionKind.openLink:
        break;
      default:
        runButtonAction(action);
    }
  }

  bool _gameKey(KeyEvent event) => gameKey(event);

  /// gameKey is a key while playing: held, let go, and taken where it
  /// presses an action, so Space jumps rather than pausing. Escape stops
  /// the game.
  @visibleForTesting
  bool gameKey(KeyEvent event) {
    var run = _game;
    if (run == null) return false;
    var id = event.logicalKey.keyId;
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      gaming = false;
      return true;
    }
    var bound = _document.players
        .any((p) => _document.controlsFor(p).any((a) => a.keys.contains(id)));
    if (event is KeyDownEvent || event is KeyRepeatEvent) {
      run.input.keys.add(id);
      // The clips that start on this key.
      if (event is KeyDownEvent) {
        fireMotionTrigger(ClipTriggerKind.key, motionKeyName(event.logicalKey));
      }
    } else if (event is KeyUpEvent) {
      run.input.keys.remove(id);
    }
    return bound;
  }

  /// practising is the Sheet music being practised, or null.
  String? get practising => _practice;

  double get _clockRate {
    var id = _practice ?? _slowSheet;
    var sheet = id == null ? null : _document.elementById(id);
    return sheet is SheetElement ? sheet.tempo : 1;
  }

  /// _practised is the sheet being practised, the instrument it follows and
  /// its part, or null where one of them has gone.
  (SheetElement, AudioElement, InstrumentPart)? get _practised {
    var sheet = _practice == null ? null : _document.elementById(_practice!);
    if (sheet is! SheetElement) return null;
    var inst = _document.elementById(sheet.follows);
    if (inst is! AudioElement || inst.instrument == null) return null;
    return (sheet, inst, inst.instrument!);
  }

  int _noteFrame(AudioElement inst, MidiNote n) =>
      inst.clip.at + (n.start * math.max(1, _document.frameRate)).round();

  int _noteEndFrame(AudioElement inst, MidiNote n) =>
      inst.clip.at + (n.end * math.max(1, _document.frameRate)).round();

  /// importScore puts MusicXML [score] into the part of the instrument
  /// [sheet] shows, replacing its notes, on this canvas's tempo so its bars
  /// are this canvas's, and writes [sheet] in its key. One undo step.
  /// Returns why not, or null.
  String? importScore(SheetElement sheet, MusicXmlScore score) {
    // A sheet showing a score part: the file becomes that score, its part
    // the one the sheet shows, on the same channel.
    if (sheet.score.isNotEmpty && scoreById(sheet.score) != null) {
      var was = scoreById(sheet.score)!;
      var part = was.partById(sheet.part) ?? was.parts.first;
      var tempo = score.tempo ?? 100;
      var made = scoreFromNotes(sheet.score, score.played(tempo),
          title: score.title,
          instrument: part.instrument,
          tempo: tempo,
          beats: score.beatsPerBar,
          beatUnit: score.beatUnit,
          fifths: score.fifths);
      made = made.copyWith(parts: [
        made.parts.first.copyWith(name: part.name, channel: part.channel),
      ]);
      // The part keeps its id, so the sheet still shows it.
      made = MusicScore.fromJson({
        ...made.toJson(),
        "parts": [
          {...made.parts.first.toJson(), "id": part.id}
        ],
      });
      beginInteraction();
      apply(scoreRemoved(_document, sheet.score));
      addScore(made);
      apply(_document.withElement(sheet.copyWith(
          key: score.fifths, title: sheet.title.isEmpty ? score.title : null)));
      endInteraction();
      return null;
    }
    var e = _document.elementById(sheet.follows);
    if (e is! AudioElement || e.instrument == null) {
      return "Choose the instrument it shows first.";
    }
    var notes = score.played(_document.audio.tempo);
    var next = _document
        .withElement(
            e.copyWith(instrument: e.instrument!.copyWith(notes: notes)))
        .withElement(sheet.copyWith(
            key: score.fifths,
            title: sheet.title.isEmpty ? score.title : null));
    apply(next);
    return null;
  }

  /// exportScore is the part [sheet] shows as MusicXML, written as it is
  /// engraved, or null where it shows none.
  String? exportScore(SheetElement sheet) {
    var e = _document.elementById(sheet.follows);
    if (e is! AudioElement || e.instrument == null) return null;
    var audio = _document.audio;
    return scoreToMusicXml(sheetScore(e.instrument!, audio, fifths: sheet.key),
        title: sheet.title, tempo: audio.tempo);
  }

  /// startPractice starts a take on [sheet]: marks cleared, playing from
  /// the playhead.
  void startPractice(SheetElement sheet) {
    if (playing) pause();
    _gameState.marks.clear();
    _gameState.wrongKeys.clear();
    _waiting.clear();
    _gameState.found.clear();
    _practice = sheet.id;
    sheetMarksOf = _sheetMarksHook;
    play();
    notifyListeners();
  }

  /// stopPractice ends the take, its marks left to look at.
  void stopPractice() => pause();

  void _endPractice() {
    var p = _practised;
    if (p != null) {
      for (var k in _gameState.accompanying) {
        audio.noteOff(CanvasController._channelOf(p.$2), k);
      }
    }
    _gameState.accompanying.clear();
    _waiting.clear();
    _practice = null;
    // The take's marks stay on the score until the next.
  }

  SheetMarks _sheetMarks(SheetElement e) => SheetMarks(
      marks: Map.of(_gameState.marks),
      waiting: _practice == e.id ? Set.of(_waiting) : const {},
      wrongKeys: Map.of(_gameState.wrongKeys));

  /// practiceScore is the take so far: how many right, how many wrong.
  (int, int) get practiceScore => (
        _gameState.marks.values.where((m) => m == NoteMark.right).length,
        _gameState.marks.values.where((m) => m == NoteMark.wrong).length
      );

  /// _practiceHolds is whether the playhead holds before [next], waiting
  /// to be played: Wait for me, with a note of the player's there unplayed.
  bool _practiceHolds(int next) {
    var p = _practised;
    if (p == null) return false;
    var (sheet, inst, part) = p;
    if (sheet.mode != PracticeMode.wait) return false;
    if (_waiting.isNotEmpty) return true;
    for (var (i, n) in part.notes.indexed) {
      if (!CanvasController._mine(sheet, n) || _gameState.found.contains(i)) {
        continue;
      }
      // Due on the frame it is on, or the one it is going to.
      var f = _noteFrame(inst, n);
      if (f >= _frame && f <= next) _waiting.add(i);
    }
    return _waiting.isNotEmpty;
  }

  /// _practiceStep is the playhead moved from [was] to [now]: the other
  /// hand's notes started and stopped, and, when playing along, notes gone
  /// by unplayed marked missed.
  void _practiceStep(int was, int now) {
    var p = _practised;
    if (p == null) return;
    var (sheet, inst, part) = p;
    var channel = CanvasController._channelOf(inst);
    if (now < was) {
      // Round a loop: everything let go and the take begun again, its notes
      // marked afresh each time round.
      for (var k in _gameState.accompanying) {
        audio.noteOff(channel, k);
      }
      _gameState.accompanying.clear();
      _waiting.clear();
      for (var (i, n) in part.notes.indexed) {
        if (_noteFrame(inst, n) >= now) {
          _gameState.marks.remove(i);
          _gameState.wrongKeys.remove(i);
          _gameState.found.remove(i);
        }
      }
    }
    var rate = math.max(1, _document.frameRate);
    for (var (i, n) in part.notes.indexed) {
      var start = _noteFrame(inst, n), end = _noteEndFrame(inst, n);
      if (!CanvasController._mine(sheet, n)) {
        // Each stretch from where it was up to where it is, so a note on
        // the very first frame is played, and none twice.
        if (start >= was && start < now) {
          unawaited(audio.noteOn(
              channel, macroedPart(channel, part), n.key, n.velocity));
          _gameState.accompanying.add(n.key);
        }
        if (end >= was && end < now && _gameState.accompanying.remove(n.key)) {
          audio.noteOff(channel, n.key);
        }
        continue;
      }
      if (sheet.mode == PracticeMode.along &&
          !_gameState.marks.containsKey(i) &&
          now - start > 0.25 * rate &&
          was - start <= 0.25 * rate) {
        _gameState.marks[i] = NoteMark.missed;
      }
    }
  }

  /// _practiceHeard is [key] played on [inst]: right, if it is a note of
  /// the player's due now; wrong, if one is due and this is not it.
  void _practiceHeard(AudioElement inst, int key) {
    var p = _practised;
    if (p == null || p.$2.id != inst.id) return;
    var (sheet, followed, part) = p;
    if (sheet.mode == PracticeMode.listen) return;
    if (sheet.mode == PracticeMode.wait) {
      if (_waiting.isEmpty) return;
      var hit = _waiting.where((i) => part.notes[i].key == key).firstOrNull;
      if (hit != null) {
        // Found: it goes on. Right only if right the first time: a wrong
        // key before it stays marked, so the score is honest.
        _waiting.remove(hit);
        _gameState.found.add(hit);
        _gameState.marks.putIfAbsent(hit, () => NoteMark.right);
      } else {
        var first = _waiting.first;
        _gameState.marks.putIfAbsent(first, () => NoteMark.wrong);
        _gameState.wrongKeys[first] = key;
      }
      return;
    }
    // Playing along: the nearest of the player's notes due within a quarter
    // of a second either way.
    var rate = math.max(1, _document.frameRate);
    var now = _frame + betweenFrames;
    int? due;
    var best = double.infinity;
    for (var (i, n) in part.notes.indexed) {
      if (!CanvasController._mine(sheet, n) ||
          _gameState.marks.containsKey(i)) {
        continue;
      }
      var d = (_noteFrame(followed, n) - now).abs() / rate;
      if (d > 0.25) continue;
      if (n.key == key) {
        _gameState.marks[i] = NoteMark.right;
        return;
      }
      if (d < best) {
        best = d;
        due = i;
      }
    }
    if (due != null) {
      _gameState.marks[due] = NoteMark.wrong;
      _gameState.wrongKeys[due] = key;
    }
  }

  /// addMidiChannel adds a MIDI channel: an instrument on its own channel,
  /// played live from a MIDI keyboard, with Record. With no canvas it lives
  /// on the timeline alone; on a canvas its keyboard is on the page too,
  /// unless [onCanvas] is false. Picked, so a MIDI keyboard plays it and
  /// its settings are open.
  AudioElement addMidiChannel({bool onCanvas = true}) {
    var e = newInstrument(_document);
    // Named for what it plays, numbered where that is taken: Piano, Piano 2.
    var taken = {for (var c in timelineChannels) c.name};
    var name = e.name;
    for (var n = 2; taken.contains(name); n++) {
      name = "${e.name} $n";
    }
    e = e.rebase(e.base.copyWith(
        name: name,
        visible: onCanvas &&
            (_document.hasCanvas || !_document.kind.isAudio))) as AudioElement;
    addElement(e);
    return e;
  }

  /// addEmptyAudioChannel adds an audio channel with nothing on it yet: a
  /// lane for sounds to be dropped onto, with its mixer strip (slots,
  /// effects) ready.
  AudioElement addEmptyAudioChannel() {
    var taken = {for (var c in timelineChannels) c.name};
    var name = "Audio";
    for (var n = 2; taken.contains(name); n++) {
      name = "Audio $n";
    }
    var e = AudioElement(
      ElementBase(id: newElementId(), name: name, visible: false),
      clip: MediaClip(timed: true, channelName: name),
      controls: const [],
    );
    addElement(e);
    return e;
  }

  void setInstrument(AudioElement e, InstrumentPart part,
      {bool transient = false}) {
    var current = _document.elementById(e.id);
    if (current is! AudioElement) return;
    replaceElement(current.copyWith(instrument: part), transient: transient);
  }

  /// _scheduleParts plays, a moment after the last change, any instrument
  /// whose sound file is not its part any more.
  void _scheduleParts() {
    var waiting = _document.elements.any((e) =>
        e is AudioElement &&
        e.instrument != null &&
        macroedPart(CanvasController._channelOf(e), e.instrument!)
            .needsPlayingAt(_document.audio.secondsPerBeat));
    if (!waiting) return;
    _partTimer?.cancel();
    _partTimer = Timer(const Duration(milliseconds: 300), () {
      unawaited(renderParts());
    });
  }
}

/// _GameState is what CanvasGame keeps between calls, here beside the code that
/// uses it. The controller holds one, as _gameState; most fields are read and
/// set through CanvasGame's getters and setters above, which say what each is.
class _GameState {
  CanvasDocument? view;

  /// left is the scene a game has just left, as last seen, with its
  /// transition and when it began on the game's clock: drawn giving way to
  /// the next. See gameChange.
  (CanvasDocument, int, SceneTransition, double, LiveMotion)? left;

  final Stopwatch watch = Stopwatch();

  bool tabOpen = false;

  String? waitingFor;

  // Cancelled by the controller's _endWait, which dispose calls.
  // ignore: cancel_subscriptions
  StreamSubscription<NormalizedGamepadEvent>? waitPads;

  /// sceneBeforeGame is the scene shown when the game began, to return to.
  int? sceneBeforeGame;

  /// mouthsOfSlots are each slot's mouths once worked out (_slotMouths).
  final Map<String, List<MouthKey>?> mouthsOfSlots = {};

  /// sounded are the sounds on the canvas a game has played, stopped
  /// when it ends -- one still opening its file would be heard after.
  final Set<String> sounded = {};

  final Map<int, NoteMark> marks = {};

  final Map<int, int> wrongKeys = {};

  /// found are the notes Wait for me has had played, this time round: it
  /// goes on past them, whatever they were marked.
  final Set<int> found = {};

  /// accompanying is the keys the hand not practised has sounding.
  final Set<int> accompanying = {};
}
