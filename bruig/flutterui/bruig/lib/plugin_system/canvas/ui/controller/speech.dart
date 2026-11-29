part of '../canvas_controller.dart';

// Part of CanvasController: the Speech device, phrasing, hearing takes, MIDI
// files and the Vocaliser. Its state is _SpeechState, at the end of this file.

extension CanvasSpeech on CanvasController {
  SpeechSpec? speechOf(String channel) =>
      timelineChannels.where((c) => c.key == channel).firstOrNull?.mix.speech;

  /// setSpeech puts, changes or (null) takes off [channel]'s Speech device.
  void setSpeech(String channel, SpeechSpec? spec, {bool transient = false}) {
    var lane = timelineChannels.where((c) => c.key == channel).firstOrNull;
    if (lane == null) return;
    // Taken off: its view and its Phrasing go with it, back to the chain --
    // not left open on a "Speak a script" with no tab to leave by.
    if (spec == null) {
      _speechShown = false;
      if (_speechState.phrasing?.channel == channel) {
        _speechState.phrasing = null;
      }
    }
    setChannelMix(
        lane,
        spec == null
            ? lane.mix.copyWith(noSpeech: true)
            : lane.mix.copyWith(speech: spec),
        transient: transient);
    // A voice in a conversation: its lines as edited here go back into
    // the conversation's script.
    if (spec != null && dialogue.voices.containsValue(channel)) {
      pullDialogueVoice(channel, transient: transient);
    }
  }

  /// speechLineState is "speaking" or "waiting" for a queued line, or null.
  String? speechLineState(String channel, SpeechLine line) {
    var queue = speechQueue[channel];
    if (queue == null) return null;
    var key = CanvasController.speechLineKey(line);
    if (_speechState.speakingNow[channel]?.contains(key) ?? false) {
      return "speaking";
    }
    return queue.contains(key) ? "waiting" : null;
  }

  /// stopSpeaking stops what [channel] is speaking and drops the sections
  /// waiting, ending the program part way; the takes already made stay.
  void stopSpeaking(String channel) {
    var stop = _speechState.stops[channel];
    if (stop == null) return;
    speechQueue[channel]?.clear();
    stop.stop();
    notifyListeners();
  }

  /// _lineSpeech is [channel]'s device with its lines set out from its script.
  SpeechSpec? _lineSpeech(String channel) {
    var spec = speechOf(channel);
    if (spec == null || spec.lines.isNotEmpty) return spec;
    var lines = spec.shownLines;
    if (lines.isEmpty) return spec;
    spec = spec.copyWith(lines: lines);
    setSpeech(channel, spec, transient: true);
    return spec;
  }

  /// speakLines speaks [lines] of [channel] (by default every line with no
  /// take yet) in the background, each into its own slot: the one it is to
  /// replace, else its first free one. Nothing goes on the timeline or in
  /// the Audio library (see saveTake, addTake, joinSpeech). Lines asked for
  /// while it runs join the queue. Answers why not, where it could not.
  Future<String?> speakLines(String channel, {List<SpeechLine>? lines}) async {
    var spec = _lineSpeech(channel);
    if (spec == null) return null;
    var wanted = lines ??
        [
          for (var l in spec.lines)
            if (l.takes.isEmpty) l
        ];
    var queue = speechQueue[channel];
    var running = queue != null;
    queue ??= speechQueue[channel] = [];
    for (var l in wanted) {
      var key = CanvasController.speechLineKey(l);
      if (!queue.contains(key)) queue.add(key);
    }
    notifyListeners();
    if (running) return null;
    // Spoken for the canvas open now: one opened meanwhile gets none of it,
    // and its own queue is left alone.
    var loads = _loads;
    String? problem;
    try {
      while (queue.isNotEmpty && _stillOn(loads)) {
        var now = speechOf(channel);
        if (now == null) break;
        SpeechLine? lineOf(String k) => now.lines
            .where((l) => CanvasController.speechLineKey(l) == k)
            .firstOrNull;
        // Lines edited away while they waited are not spoken, nor those
        // with no slot to go into.
        var into = _speechState.into[channel] ?? const {};
        queue.removeWhere((k) {
          var l = lineOf(k);
          return l == null || (into[k] == null && l.freeSlot < 0);
        });
        if (queue.isEmpty) break;
        var engine = CanvasController.speechEngineFor(now);
        var stop = engine.stopper = _speechState.stops[channel] = SpeechStop();
        // Every line waiting at once where the engine batches; else the first.
        var keys = engine.batches ? [...queue] : [queue.first];
        var lines = [for (var k in keys) lineOf(k)!];
        _speechState.speakingNow[channel] = {...keys};
        notifyListeners();
        var audios = engine.batches
            ? await engine.speakLines(now, lines)
            // Another seed each time: a take replacing one is not the same.
            : [
                await engine.speakLine(now, lines.single,
                    seed: 1 + _speechState.seeds.nextInt(1 << 30))
              ];
        if (!_stillOn(loads)) return null;
        if (stop.stopped) break;
        for (var (i, key) in keys.indexed) {
          var kept = await _keepLineTake(channel, key, audios[i], loads);
          if (!_stillOn(loads)) return null;
          if (!kept) {
            problem = "The take could not be kept.";
            break;
          }
          queue.remove(key);
          _speechState.into[channel]?.remove(key);
          notifyListeners();
        }
        if (problem != null) break;
      }
    } on SpeechException catch (e) {
      // Stopped, it is as asked: nothing to say.
      if (!(_speechState.stops[channel]?.stopped ?? false)) problem = e.message;
    } catch (e) {
      debugPrint("Unable to speak a line: $e");
      problem = "The voice could not speak: $e";
    } finally {
      if (_stillOn(loads)) {
        _speechState.stops.remove(channel);
        speechQueue.remove(channel);
        _speechState.into.remove(channel);
        _speechState.speakingNow.remove(channel);
        notifyListeners();
      }
    }
    return _stillOn(loads) ? problem : null;
  }

  /// _keepLineTake keeps [audio] as a take of [channel]'s line [key], picked,
  /// in the slot it was to replace or its first free one, apart from the
  /// library (see speechTakeStore). False where it could not be kept;
  /// nothing is written where another canvas has opened since [loads].
  Future<bool> _keepLineTake(
      String channel, String key, SpokenAudio audio, int loads) async {
    var id = await CanvasController.speechTakeStore(wav16(audio.l, audio.r));
    if (id == null) return false;
    if (!_stillOn(loads)) return true;
    // Where the line is now: it may have moved while it was spoken.
    var after = speechOf(channel);
    if (after == null) return true;
    var at =
        after.lines.indexWhere((l) => CanvasController.speechLineKey(l) == key);
    if (at < 0) return true;
    var line = after.lines[at];
    var slot = _speechState.into[channel]?[key] ?? line.freeSlot;
    if (slot < 0) return true;
    var l = line.withSlot(
        slot, SpeechTake(id, audio.seconds, audio.words, exact: audio.exact));
    // A change of its own, not transient: with no gesture open, a transient
    // take would be taken away by the next Undo of anything.
    setSpeech(
        channel,
        after.copyWith(lines: [
          for (var (i, x) in after.lines.indexed) i == at ? l : x,
        ]));
    return true;
  }

  /// anotherTake speaks [line] of [channel] again into free slot [slot], or
  /// its first free one. With all three in use it says so: only the reader
  /// replaces a take, with replaceTake.
  Future<String?> anotherTake(String channel, SpeechLine line, {int? slot}) {
    var into = slot != null && line.slot(slot) == null ? slot : line.freeSlot;
    if (into < 0) {
      return Future.value(
          "All three slots are in use: pick one, and Replace it.");
    }
    (_speechState.into[channel] ??= {})[CanvasController.speechLineKey(line)] =
        into;
    return speakLines(channel, lines: [line]);
  }

  /// replaceTake speaks line [index] of [channel] again over slot [slot].
  Future<String?> replaceTake(String channel, int index, int slot) {
    var spec = _lineSpeech(channel);
    if (spec == null || index < 0 || index >= spec.lines.length) {
      return Future.value(null);
    }
    var line = spec.lines[index];
    (_speechState.into[channel] ??= {})[CanvasController.speechLineKey(line)] =
        slot;
    return speakLines(channel, lines: [line]);
  }

  /// speechReplacing is the slot [line] of [channel] is queued or being
  /// spoken into, or null.
  int? speechReplacing(String channel, SpeechLine line) {
    var key = CanvasController.speechLineKey(line);
    if (!(speechQueue[channel]?.contains(key) ?? false)) return null;
    return _speechState.into[channel]?[key] ?? line.freeSlot;
  }

  /// _slotTake is line [index]'s slot [slot] on [channel], with the device
  /// and the line, or null.
  (SpeechSpec, SpeechLine, SpeechTake)? _slotTake(
      String channel, int index, int slot) {
    var spec = speechOf(channel);
    if (spec == null || index < 0 || index >= spec.lines.length) return null;
    var line = spec.lines[index];
    var take = line.slot(slot);
    return take == null ? null : (spec, line, take);
  }

  void _setSlot(String channel, int index, int slot, SpeechTake? take,
      {bool transient = false}) {
    var spec = speechOf(channel);
    if (spec == null || index >= spec.lines.length) return;
    setSpeech(
        channel,
        spec.copyWith(lines: [
          for (var (i, l) in spec.lines.indexed)
            i == index ? l.withSlot(slot, take) : l
        ]),
        transient: transient);
  }

  /// chooseTake picks line [index]'s slot [slot] for "Add all lines".
  void chooseTake(String channel, int index, int slot) {
    var spec = speechOf(channel);
    if (spec == null || index < 0 || index >= spec.lines.length) return;
    var line = spec.lines[index];
    if (line.slot(slot) == null || line.chosen == slot) return;
    setSpeech(
        channel,
        spec.copyWith(lines: [
          for (var (i, l) in spec.lines.indexed)
            i == index ? l.copyWith(chosen: slot) : l
        ]));
  }

  /// removeTake empties slot [slot] of line [index]: one change to undo.
  /// Its file goes at the next tidy, once nothing has it -- unless it was
  /// saved, when the library keeps it.
  void removeTake(String channel, int index, int slot) {
    if (_slotTake(channel, index, slot) == null) return;
    beginInteraction();
    _setSlot(channel, index, slot, null, transient: false);
    endInteraction();
  }

  /// phrasing is the take Phrasing is open on: a channel's section and its
  /// slot, which may have no take yet.
  ({String channel, int line, int slot})? get phrasing => _speechState.phrasing;

  /// phrasingTake is the take Phrasing is open on, as it is now.
  SpeechTake? get phrasingTake {
    var p = _speechState.phrasing;
    return p == null ? null : _slotTake(p.channel, p.line, p.slot)?.$3;
  }

  /// openPhrasing opens Phrasing on slot [slot] of [channel]'s section
  /// [line] -- in the Speech device, in place of its sections -- and reads
  /// the take as spoken. Another take, its words picked afresh.
  void openPhrasing(String channel, int line, int slot) {
    var next = (channel: channel, line: line, slot: slot);
    if (next == _speechState.phrasing) return;
    _speechState.phrasing = next;
    phrasingPicked = const {0};
    notifyListeners();
    if (phrasingTake case var take?) unawaited(_readSpoken(take.asSpoken));
  }

  /// closePhrasing goes back to the device's sections.
  void closePhrasing() {
    if (_speechState.phrasing == null) return;
    _speechState.phrasing = null;
    notifyListeners();
  }

  /// pickWords picks [words], [adding] them to those picked (a word already
  /// picked is taken off).
  void pickWords(Iterable<int> words, {bool adding = false}) {
    var next = <int>{};
    if (adding) {
      next.addAll(phrasingPicked);
      for (var w in words) {
        if (!next.remove(w)) next.add(w);
      }
      // The last added first: its settings shown.
      var added = words.where(next.contains).toList();
      if (added.isNotEmpty) next = {added.last, ...next};
    } else {
      next.addAll(words);
    }
    if (next.isEmpty) return;
    phrasingPicked = next;
    notifyListeners();
  }

  /// readingOf is what was heard of [take] as spoken -- its pitch, each
  /// word's loudness -- or null until it has been read.
  TakeReading? readingOf(SpeechTake take) =>
      _speechState.readings[take.asSpoken.assetId];

  /// _readSpoken reads [spoken] (a take as the voice spoke it) once: its
  /// sound, or null where its file could not be.
  Future<Float32List?> _readSpoken(SpeechTake spoken) async {
    var id = spoken.assetId;
    Float32List? pcm;
    try {
      pcm = await CanvasController.takeAudio(id);
    } catch (exception) {
      debugPrint("A take could not be read: $exception");
    }
    if (_disposed) return pcm;
    if (pcm == null) {
      if (_speechState.unreadTakes.add(id)) notifyListeners();
      return null;
    }
    if (!_speechState.readings.containsKey(id) &&
        _speechState.readingTakes.add(id)) {
      var words = spoken.words;
      var sound = pcm;
      try {
        _speechState.readings[id] =
            await Isolate.run(() => readTake(sound, words));
      } catch (exception) {
        debugPrint("A take could not be read: $exception");
        _speechState.unreadTakes.add(id);
      } finally {
        _speechState.readingTakes.remove(id);
      }
      if (!_disposed) notifyListeners();
    }
    return pcm;
  }

  /// readPhrasingTake starts reading the take Phrasing is open on, where it
  /// is not read or being read: one spoken after Phrasing was opened.
  void readPhrasingTake() {
    var spoken = phrasingTake?.asSpoken;
    if (spoken == null) return;
    var id = spoken.assetId;
    if (_speechState.readings.containsKey(id) ||
        _speechState.readingTakes.contains(id) ||
        _speechState.unreadTakes.contains(id)) {
      return;
    }
    unawaited(_readSpoken(spoken));
  }

  /// phrasingUnread is whether Phrasing's take could not be read.
  bool get phrasingUnread =>
      _speechState.unreadTakes.contains(phrasingTake?.asSpoken.assetId);

  /// shapeWords shapes several words of Phrasing's take, by their places,
  /// as one change; its sound is made again a moment after the last change.
  void shapeWords(Map<int, WordShape> next, {bool transient = false}) {
    var p = _speechState.phrasing;
    var take = phrasingTake;
    if (p == null || take == null) return;
    var shapes = [
      for (var i = 0; i < take.asSpoken.words.length; i++)
        next[i] ?? take.shapeOf(i)
    ];
    _setSlot(p.channel, p.line, p.slot, take.withShapes(shapes),
        transient: transient);
    _shapeSoon();
  }

  /// resetPhrasing puts every word back as spoken: one change to undo.
  void resetPhrasing() {
    var p = _speechState.phrasing;
    var take = phrasingTake;
    if (p == null || take == null || !take.shaped) return;
    _setSlot(p.channel, p.line, p.slot, take.withShapes(const []),
        transient: false);
    _shapeSoon();
  }

  /// _shapeSoon makes the open take's sound again, a moment after the last
  /// change: ready to hear by the time it is asked for.
  void _shapeSoon() {
    _shapeTimer?.cancel();
    _shapeTimer = Timer(const Duration(milliseconds: 300), () {
      var p = _speechState.phrasing;
      if (p != null) unawaited(shapedTake(p.channel, p.line, p.slot));
    });
  }

  /// shapedTake is slot [slot]'s take of [channel]'s section [index], its
  /// sound made from its shapes first if needed: what is heard, saved, put
  /// on the timeline or joined.
  Future<SpeechTake?> shapedTake(String channel, int index, int slot) async {
    var key = "$channel/$index/$slot";
    for (var running = _speechState.shaping[key];
        running != null;
        running = _speechState.shaping[key]) {
      await running;
    }
    var take = _slotTake(channel, index, slot)?.$3;
    if (take == null || !take.needsShaping) return take;
    var job = _shapeTake(channel, index, slot, take);
    _speechState.shaping[key] = job;
    try {
      return await job;
    } finally {
      unawaited(_speechState.shaping.remove(key));
    }
  }

  Future<SpeechTake?> _shapeTake(
      String channel, int index, int slot, SpeechTake take) async {
    var spoken = take.asSpoken;
    var loads = _loads;
    SpeechTake? made;
    if (!take.shaped) {
      made = spoken;
    } else {
      var pcm = await _readSpoken(spoken);
      var reading = _speechState.readings[spoken.assetId];
      if (pcm == null || reading == null || !_stillOn(loads)) return take;
      var words = spoken.words, shapes = take.shapes;
      var shaped =
          await Isolate.run(() => shapeTake(pcm, words, shapes, reading));
      var id = await CanvasController.speechTakeStore(
          wav16(shaped.sound, shaped.sound));
      if (id == null || !_stillOn(loads)) return take;
      made = take.madeAs(id, shaped.sound.length / mixRate, shaped.words);
    }
    // Shaped again meanwhile: that is made next.
    var now = _slotTake(channel, index, slot)?.$3;
    if (now == null || now.shapesKey != take.shapesKey) return now;
    // The sound of the shaping, not a change of its own: Undo of the
    // shaping takes this with it, and it is made again when wanted.
    _setSlot(channel, index, slot, made, transient: true);
    return made;
  }

  /// hearSlot plays (or, playing, stops) slot [slot]'s take of [channel]'s
  /// section [index], shaped or [spoken], from [at] seconds into it.
  Future<String?> hearSlot(String channel, int index, int slot,
      {bool spoken = false, double at = 0}) async {
    var loads = _loads;
    var take = spoken
        ? _slotTake(channel, index, slot)?.$3.asSpoken
        : await shapedTake(channel, index, slot);
    if (take == null || !_stillOn(loads)) return null;
    return hearTake(take.assetId, at: at);
  }

  /// saveTake puts line [index]'s slot [slot] take in the Audio library,
  /// answering it saved, or why not.
  Future<(SpeechTake?, String?)> saveTake(
      String channel, int index, int slot) async {
    var loads = _loads;
    await shapedTake(channel, index, slot);
    if (!_stillOn(loads)) return (null, null);
    var found = _slotTake(channel, index, slot);
    if (found == null) return (null, null);
    var (spec, line, take) = found;
    if (take.saved) return (take, null);
    var file = await CanvasController.takePath(take.assetId);
    if (!_stillOn(loads)) return (null, null);
    if (file == null) return (null, "The take's file could not be found.");
    var id = await CanvasController.speechStore(file);
    if (!_stillOn(loads)) return (null, null);
    if (id == null) return (null, "The take could not be saved.");
    await CanvasController.speechLibrary(
        id,
        "${spec.voiceName.isEmpty ? "Speech" : spec.voiceName} · line "
        "${index + 1} · take ${String.fromCharCode(65 + slot)} · "
        "${CanvasController._firstWords(line.text)}",
        take.length);
    if (!_stillOn(loads)) return (null, null);
    var saved = take.copyWith(assetId: id, saved: true);
    _setSlot(channel, index, slot, saved);
    return (saved, null);
  }

  /// addTake puts slot [slot]'s take of line [index] in a clip of its own at
  /// the playhead, saved to the Audio library first and kept with the device
  /// so a character's lips follow it. One change to undo.
  Future<String?> addTake(String channel, int index, int slot) async {
    var loads = _loads;
    var (take, problem) = await saveTake(channel, index, slot);
    if (!_stillOn(loads)) return null;
    if (take == null) return problem;
    var lane = timelineChannels.where((c) => c.key == channel).firstOrNull;
    var spec = lane?.mix.speech;
    if (lane == null || spec == null) return null;
    beginInteraction();
    var mix = lane.mix.copyWith(
        speech: spec.copyWith(takes: [
      for (var t in spec.takes)
        if (t.assetId != take.assetId) t,
      take,
    ]));
    setChannelMix(lane, mix, transient: true);
    addElement(channelClip(_document, _frame,
        source: MediaSource(
            assetId: take.assetId,
            name: "Line ${index + 1} · take ${String.fromCharCode(65 + slot)}",
            length: take.length),
        channel: channel,
        channelName: lane.name,
        mix: mix));
    endInteraction();
    return null;
  }

  /// setSpeechLines changes [channel]'s lines -- a direction, own words, a
  /// join or a split -- the script written from them.
  void setSpeechLines(String channel, List<SpeechLine> lines) {
    var spec = speechOf(channel);
    if (spec == null) return;
    setSpeech(channel, spec.withLines(lines));
  }

  /// joinSpeechLine joins line [index] and the next, spoken as one: the
  /// first's direction, no takes yet.
  void joinSpeechLine(String channel, int index) {
    var lines = _lineSpeech(channel)?.lines;
    if (lines == null || index < 0 || index + 1 >= lines.length) return;
    var a = lines[index], b = lines[index + 1];
    setSpeechLines(channel, [
      ...lines.take(index),
      SpeechLine("${a.text} ${b.text}", direction: a.direction, own: a.own),
      ...lines.skip(index + 2),
    ]);
  }

  /// splitSpeechLine cuts line [index] in two at speechSplitAt, each with
  /// its direction and no takes yet.
  void splitSpeechLine(String channel, int index) {
    var lines = _lineSpeech(channel)?.lines;
    if (lines == null || index < 0 || index >= lines.length) return;
    var l = lines[index];
    var at = CanvasController.speechSplitAt(l.text);
    if (at == null) return;
    setSpeechLines(channel, [
      ...lines.take(index),
      SpeechLine(l.text.substring(0, at).trim(),
          direction: l.direction, own: l.own),
      SpeechLine(l.text.substring(at).trim(),
          direction: l.direction, own: l.own),
      ...lines.skip(index + 1),
    ]);
  }

  Future<String?> _keepWav(Uint8List wav, String name) async {
    var dir = await Directory.systemTemp.createTemp("canvas-take");
    try {
      var file = File(path.join(dir.path, "$name.wav"));
      await file.writeAsBytes(wav, flush: true);
      return await CanvasController.speechStore(file.path);
    } finally {
      await dir.delete(recursive: true).catchError((_) => dir);
    }
  }

  /// joinSpeech is "Add all lines to the timeline": [channel]'s lines, each
  /// its picked slot, a pause between each two, with the finish (room and
  /// speaker boost), in the channel's clip: its earlier one with the sound
  /// changed, or a new one at the playhead. Saved to the Audio library; only
  /// this and addTake put speech on the timeline. One change to undo.
  Future<String?> joinSpeech(String channel) async {
    // A voice in a conversation is one take as long as the conversation,
    // laid out with the others: its lines joined end to end over that
    // clip would put them out of step with everyone (the owner, 2026-11-29).
    if (dialogue.voices.containsValue(channel)) return layOutDialogue();
    var spec = speechOf(channel);
    if (spec == null || !joining.add(channel)) return null;
    notifyListeners();
    var loads = _loads;
    try {
      // Each take as it is shaped.
      for (var (i, l) in spec.lines.indexed) {
        if (l.take != null) await shapedTake(channel, i, l.chosen);
        if (!_stillOn(loads)) return null;
      }
      spec = speechOf(channel);
      if (spec == null) return null;
      var takes = [
        for (var l in spec.lines)
          if (l.take case var t?) t
      ];
      if (takes.isEmpty) return null;
      var sounds = <Float32List>[];
      for (var t in takes) {
        var sound = await CanvasController.takeAudio(t.assetId);
        if (!_stillOn(loads)) return null;
        if (sound == null) return "A take's file could not be read.";
        sounds.add(sound);
      }
      // Joined and finished in an isolate of its own: on the app's, the
      // finish holds everything up for seconds on a long script.
      var joined = await CanvasController._joinAway(sounds, takes, spec.speed,
          room: spec.room, boost: spec.boost);
      if (!_stillOn(loads)) return null;
      var id = await _keepWav(joined.wav, "speech");
      if (!_stillOn(loads)) return null;
      if (id == null) return "The clip could not be kept.";
      var lane = timelineChannels.where((c) => c.key == channel).firstOrNull;
      var now = lane?.mix.speech;
      if (lane == null || now == null) return null;
      var old = _document.elements
          .whereType<AudioElement>()
          .where((e) => e.id == now.clip)
          .firstOrNull;
      var oldId = old?.clip.playlist.firstOrNull?.assetId;
      var take =
          SpeechTake(id, joined.seconds, joined.words, exact: joined.exact);
      beginInteraction();
      var kept = now.copyWith(takes: [
        for (var t in now.takes)
          if (t.assetId != oldId) t,
        take,
      ]);
      var source =
          MediaSource(assetId: id, name: "Speech", length: joined.seconds);
      if (old != null) {
        setChannelMix(lane, lane.mix.copyWith(speech: kept), transient: true);
        var e = _document.elements
            .whereType<AudioElement>()
            .where((e) => e.id == old.id)
            .first;
        replaceElement(e.copyWith(
            clip: e.clip.copyWith(playlist: [
          source.copyWith(name: e.clip.playlist.firstOrNull?.name),
          ...e.clip.playlist.skip(1),
        ])));
      } else {
        var clip = channelClip(_document, _frame,
            source: source,
            channel: channel,
            channelName: lane.name,
            mix: lane.mix);
        kept = kept.copyWith(clip: clip.id);
        var mix = lane.mix.copyWith(speech: kept);
        setChannelMix(lane, mix, transient: true);
        addElement(clip.copyWith(clip: clip.clip.copyWith(mix: mix)));
      }
      endInteraction();
      // The clip in the Audio library: this one in place of the last.
      if (oldId != null && oldId != id) {
        await CanvasController.speechUnlist(oldId);
      }
      await CanvasController.speechLibrary(
          id,
          "Speech · ${now.voiceName.isEmpty ? "voice" : now.voiceName} · "
          "${CanvasController._firstWords(now.lines.map((l) => l.text).join(" "))}",
          joined.seconds);
      return null;
    } catch (e) {
      debugPrint("Unable to join the lines: $e");
      return _stillOn(loads) ? "The lines could not be joined: $e" : null;
    } finally {
      if (_stillOn(loads)) {
        joining.remove(channel);
        notifyListeners();
      }
    }
  }

  /// speechHeard is what is being heard on its own, outside the mix: a
  /// take's asset id, or "voice:" and the voice previewed -- null for
  /// nothing. speechPreviewing is the voice being spoken for its preview.
  String? get speechHeard => _speechState.heard;

  /// hearTake plays (or, playing, stops) take [assetId] on its own, from
  /// [at] seconds. Answers why not, where it could not.
  Future<String?> hearTake(String assetId, {double at = 0}) async {
    if (_speechState.heard == assetId) {
      stopHearing();
      return null;
    }
    var loads = _loads;
    var file = await CanvasController.takePath(assetId);
    if (!_stillOn(loads)) return null;
    if (file == null) return "The take's file could not be found.";
    return _hear(file, assetId, at: at);
  }

  /// hearSound plays the Audio library's sound [assetId] on its own at
  /// [volume], to try a transition's before keeping it; or, playing, stops
  /// it. Found as a take is, library first; answers why not, where it can't.
  Future<String?> hearSound(String assetId, {double volume = 1}) async {
    var what = "sound:$assetId";
    if (_speechState.heard == what) {
      stopHearing();
      return null;
    }
    var loads = _loads;
    var file = await CanvasController.takePath(assetId);
    if (!_stillOn(loads)) return null;
    if (file == null) return "The sound's file could not be found.";
    return _hear(file, what, volume: volume);
  }

  /// hearingSound is whether [assetId] is being heard on its own.
  bool hearingSound(String assetId) => _speechState.heard == "sound:$assetId";

  /// heardSeconds is how far what is heard on its own has played, or null.
  double? get heardSeconds {
    var v = _speechState.heardVoice;
    if (v == null || _speechState.heard == null) return null;
    return audio.engine.position(v);
  }

  Future<String?> _hear(String file, String what,
      {double at = 0, double volume = 1}) async {
    stopHearing();
    var loads = _loads;
    var engine = audio.engine;
    if (!await engine.start()) {
      return _stillOn(loads) ? "There is no sound to play it on." : null;
    }
    var track = await engine.open(file);
    // Not heard over a canvas opened while its file was being opened.
    if (!_stillOn(loads)) {
      if (track != null) engine.close(track);
      return null;
    }
    if (track == null) return "It could not be played.";
    _speechState.heardTrack = track;
    _speechState.heardVoice = engine.play(track, volume: volume, at: at);
    _speechState.heard = what;
    _heardWatch = Timer.periodic(const Duration(milliseconds: 250), (_) {
      var v = _speechState.heardVoice;
      if (v == null || !engine.alive(v)) stopHearing();
    });
    notifyListeners();
    return null;
  }

  void stopHearing() {
    _heardWatch?.cancel();
    _heardWatch = null;
    var voice = _speechState.heardVoice, track = _speechState.heardTrack;
    _speechState.heardVoice = null;
    _speechState.heardTrack = null;
    if (voice != null) audio.engine.stop(voice);
    if (track != null) audio.engine.close(track);
    if (_speechState.heard != null) {
      _speechState.heard = null;
      if (!_disposed) notifyListeners();
    }
  }

  /// previewVoice speaks speechSample in [voice] with [channel]'s device's
  /// engine, language, feel and finish and plays it, or, playing, stops it.
  /// Nothing is added to the library.
  Future<String?> previewVoice(String channel, String voice) async {
    var what = "voice:$voice";
    if (_speechState.heard == what) {
      stopHearing();
      return null;
    }
    var now = speechOf(channel);
    if (now == null || speechPreviewing != null) return null;
    var loads = _loads;
    var spec = now.copyWith(voice: voice);
    var key = [
      spec.engine.name,
      voice,
      spec.language,
      spec.speed.toStringAsFixed(2),
      spec.steadiness.toStringAsFixed(2),
      spec.expression.toStringAsFixed(2),
      spec.room.toStringAsFixed(2),
      spec.boost,
    ].join("|");
    var file = _speechState.previews[key];
    if (file == null || !await File(file).exists()) {
      speechPreviewing = voice;
      notifyListeners();
      try {
        var said = await CanvasController.speechEngineFor(spec)
            .speakLine(spec, const SpeechLine(CanvasController.speechSample));
        var finished = await CanvasController._joinAway([
          said.l
        ], [
          SpeechTake("", said.seconds, said.words, exact: said.exact)
        ], spec.speed, room: spec.room, boost: spec.boost);
        if (!_stillOn(loads)) return null;
        _previewDir ??= await Directory.systemTemp.createTemp("canvas-voices");
        file = path.join(
            _previewDir!.path, "voice-${_speechState.previews.length}.wav");
        await File(file).writeAsBytes(finished.wav, flush: true);
        _speechState.previews[key] = file;
      } on SpeechException catch (e) {
        return _stillOn(loads) ? e.message : null;
      } catch (e) {
        debugPrint("Unable to preview a voice: $e");
        return _stillOn(loads) ? "The voice could not speak: $e" : null;
      } finally {
        if (_stillOn(loads)) {
          speechPreviewing = null;
          notifyListeners();
        }
      }
    }
    if (!_stillOn(loads)) return null;
    return _hear(file, what);
  }

  /// addMidiChannelFrom makes a MIDI channel playing MIDI file [source],
  /// from [frame] -- the playhead with none -- named after the file.
  Future<AudioElement?> addMidiChannelFrom(MediaSource source,
      {int? frame, bool onCanvas = true}) async {
    var loads = _loads;
    var read = await CanvasController.midiOfAsset(source.assetId);
    if (read == null || !_stillOn(loads)) return null;
    var e = newInstrument(_document);
    var part = e.instrument!.copyWith(notes: read.notes);
    e = e
        .copyWith(instrument: part, clip: e.clip.copyWith(at: frame ?? _frame))
        .rebase(e.base.copyWith(
            name: source.name.isEmpty ? "MIDI file" : source.name,
            visible: onCanvas &&
                (_document.hasCanvas ||
                    !_document.kind.isAudio))) as AudioElement;
    addElement(e);
    return e;
  }

  /// putMidiOn adds MIDI file [assetId]'s notes to MIDI channel [channel]'s
  /// part, from [frame]: one change to undo.
  Future<bool> putMidiOn(String channel, String assetId, int frame) async {
    var loads = _loads;
    var read = await CanvasController.midiOfAsset(assetId);
    if (read == null || !_stillOn(loads)) return false;
    var e = _instrumentOf(channel);
    if (e == null) return false;
    var rate = math.max(1, _document.frameRate);
    var offset = math.max(0, frame - e.clip.at) / rate;
    var part = e.instrument!;
    setInstrument(
        e,
        part.copyWith(
            notes: [
          ...part.notes,
          for (var n in read.notes) n.copyWith(start: n.start + offset),
        ]..sort((a, b) => a.start.compareTo(b.start))));
    return true;
  }

  /// midiClipFromFile fills slot [row] of MIDI channel [channel] with MIDI
  /// file [assetId]'s notes, in beats, as many whole bars long as they are.
  Future<bool> midiClipFromFile(String channel, int row, String assetId,
      {String name = ""}) async {
    var loads = _loads;
    var read = await CanvasController.midiOfAsset(assetId);
    if (read == null || !_stillOn(loads) || _instrumentOf(channel) == null) {
      return false;
    }
    var spb = math.max(0.001, _document.audio.secondsPerBeat);
    var notes = [
      for (var n in read.notes)
        n.copyWith(start: n.start / spb, length: n.length / spb),
    ];
    var end = notes.isEmpty ? 0.0 : notes.map((n) => n.end).reduce(math.max);
    var index = timelineChannels.indexWhere((c) => c.key == channel);
    setSessionClip(
        channel,
        row,
        SessionClip(
          id: newElementId(),
          name: name.isEmpty ? "MIDI file" : name,
          color: math.max(0, index) % sectionColors.length,
          midi: true,
          notes: notes,
          bars: math
              .max(1, (end / _document.audio.beatsPerBar).ceil())
              .toDouble(),
        ));
    return true;
  }

  VocaliserSpec? vocaliserOf(String channel) => timelineChannels
      .where((c) => c.key == channel)
      .firstOrNull
      ?.mix
      .vocaliser;

  /// setVocaliser puts, changes or (null) takes off [channel]'s Vocaliser.
  void setVocaliser(String channel, VocaliserSpec? spec,
      {bool transient = false}) {
    var lane = timelineChannels.where((c) => c.key == channel).firstOrNull;
    if (lane == null) return;
    setChannelMix(
        lane,
        spec == null
            ? lane.mix.copyWith(noVocaliser: true)
            : lane.mix.copyWith(vocaliser: spec),
        transient: transient);
  }

  /// midiChannels are the MIDI channels, by key and name, a Vocaliser can
  /// sing the notes of.
  List<(String, String)> get midiChannels => [
        for (var c in timelineChannels)
          if (instrumentChannel(c.key)) (c.key, c.name),
      ];

  /// singsWhat is what [channel]'s Vocaliser sings, in a line -- the latest
  /// take on the timeline, else its sections' chosen takes, one after
  /// another -- or null, with nothing spoken yet.
  String? singsWhat(String channel) {
    var spec = speechOf(channel);
    if (spec == null) return null;
    if (spec.takes.lastOrNull case var t?) {
      return "Sings Take ${spec.takes.length}: ${t.words.length} words.";
    }
    var takes = [
      for (var l in spec.lines)
        if (l.take case var t?) t
    ];
    if (takes.isEmpty) return null;
    var words = takes.fold(0, (n, t) => n + t.words.length);
    return "Sings the sections' takes, ${takes.length} of them: "
        "$words words.";
  }

  /// _singSource is what [channel] sings: the latest take on the timeline,
  /// or its sections' chosen takes, shaped, a quarter of a second apart --
  /// its sound and its words. Null with nothing to sing, or unreadable.
  Future<(Float32List, List<TimedWord>)?> _singSource(String channel) async {
    var spec = speechOf(channel);
    if (spec == null) return null;
    if (spec.takes.lastOrNull case var t?) {
      var sound = await CanvasController.takeAudio(t.assetId);
      return sound == null ? null : (sound, t.words);
    }
    var sound = <double>[];
    var words = <TimedWord>[];
    for (var (i, l) in spec.lines.indexed) {
      if (l.take == null) continue;
      var t = await shapedTake(channel, i, l.chosen);
      if (t == null) continue;
      var part = await CanvasController.takeAudio(t.assetId);
      if (part == null) return null;
      if (sound.isNotEmpty) sound.addAll(Float32List((0.25 * mixRate).round()));
      var at = sound.length / mixRate;
      for (var w in t.words) {
        words.add((text: w.text, start: w.start + at, end: w.end + at));
      }
      sound.addAll(part);
    }
    return words.isEmpty ? null : (Float32List.fromList(sound), words);
  }

  /// sing sings [channel]'s Speech (see singsWhat) to its Vocaliser's
  /// melody, a MIDI channel's notes, into a new clip where the melody starts.
  /// One change to undo. Answers why not, where it could not.
  Future<String?> sing(String channel) async {
    var spec = vocaliserOf(channel);
    if (spec == null) return null;
    if (singsWhat(channel) == null) {
      return "Nothing to sing yet: speak a take with this channel's "
          "Speech device first.";
    }
    var melodyKey = spec.melody.isNotEmpty
        ? spec.melody
        : midiChannels.firstOrNull?.$1 ?? "";
    var tune = _instrumentOf(melodyKey);
    if (tune == null || tune.instrument!.notes.isEmpty) {
      return "Nothing to sing to: pick a MIDI channel with notes on it.";
    }
    if (!singing.add(channel)) return null;
    notifyListeners();
    var loads = _loads;
    try {
      var said = await _singSource(channel);
      if (!_stillOn(loads)) return null;
      if (said == null) return "The take's file could not be read.";
      var (source, words) = said;
      var rate = math.max(1, _document.frameRate);
      var partStart = tune.clip.at / rate;
      var melody = melodyOf(tune.instrument!.notes);
      var sung = assignSyllables(syllablesOf(words), melody);
      if (sung.isEmpty) return "The take has no words to sing.";
      var settings =
          SingSettings(vibrato: spec.vibrato, glideSeconds: spec.glide);
      var out = await _sungAway(source, sung, settings);
      if (!_stillOn(loads)) return null;
      var dir = await Directory.systemTemp.createTemp("canvas-sung");
      String? id;
      try {
        var file = File(path.join(dir.path, "sung.wav"));
        await file.writeAsBytes(wav16(out, out), flush: true);
        id = await CanvasController.speechStore(file.path);
      } finally {
        await dir.delete(recursive: true).catchError((_) => dir);
      }
      if (!_stillOn(loads)) return null;
      if (id == null) return "The sung take could not be kept.";
      var lane = timelineChannels.where((c) => c.key == channel).firstOrNull;
      if (lane == null) return null;
      var count = _document.elements
              .whereType<AudioElement>()
              .where((e) =>
                  e.clip.playlist.any((s) => s.name.startsWith("Sung take")))
              .length +
          1;
      addElement(channelClip(
          _document, ((partStart + melody.first.start) * rate).round(),
          source: MediaSource(
              assetId: id,
              name: "Sung take $count",
              length: out.length / 48000),
          channel: channel,
          channelName: lane.name,
          mix: lane.mix));
      return null;
    } catch (e) {
      debugPrint("Unable to sing: $e");
      return _stillOn(loads) ? "It could not be sung: $e" : null;
    } finally {
      if (_stillOn(loads)) {
        singing.remove(channel);
        notifyListeners();
      }
    }
  }

  /// renderParts plays every instrument's part that needs it into its file.
  Future<void> renderParts() async {
    _partTimer?.cancel();
    for (var e in [..._document.elements]) {
      if (e is! AudioElement) continue;
      // As its macros turn it: see macroedPart.
      var part = e.instrument == null
          ? null
          : macroedPart(CanvasController._channelOf(e), e.instrument!);
      var spb = _document.audio.secondsPerBeat;
      if (part == null || !part.needsPlayingAt(spb)) continue;
      var signature = part.signatureAt(spb);
      // Played on the piano of our own for want of the bank: again only
      // once the bank is here.
      var stood = "$signature~";
      var wantsBank = part.sound == InstrumentSound.bank;
      var bankHere = wantsBank && await CanvasController.bankReady();
      if (part.rendered == stood && !bankHere) continue;
      if (!_speechState.rendering.add(signature)) continue;
      try {
        var bank = bankHere ? await soundBankPath() : null;
        // Through its MIDI effects: what is played, not what is written.
        var wav = await CanvasController.partRenderer(part.played(spb),
            bankPath: bank);
        var id = await CanvasController.partStore(wav);
        if (id == null || _disposed) continue;
        // Written onto the element as it is now -- if it still sounds the
        // same: changed again meanwhile, that change plays next.
        var now = _document.elementById(e.id);
        if (now is! AudioElement ||
            now.instrument == null ||
            macroedPart(CanvasController._channelOf(now), now.instrument!)
                    .signatureAt(spb) !=
                signature) {
          continue;
        }
        var clip = now.clip.copyWith(timed: true, playlist: [
          MediaSource(
              assetId: id,
              name: "${part.name} part",
              length: part.played(spb).length),
        ]);
        // Not a change of its own to undo: the file follows the notes.
        apply(
            _document.withElement(now.copyWith(
                clip: clip,
                instrument: now.instrument!.copyWith(
                    rendered: wantsBank && !bankHere ? stood : signature))),
            transient: true);
      } catch (exception) {
        debugPrint("Unable to play the part: $exception");
      } finally {
        _speechState.rendering.remove(signature);
      }
    }
  }

  /// pressAudio is a press on one of [e]'s own controls. [volume] is where
  /// on the volume bar, for that one.
  void pressAudio(AudioElement e, AudioControl part, {double? volume}) {
    var current = _audioById(e.id) ?? e;
    switch (part) {
      case AudioControl.playPause:
        _heard();
        unawaited(audio.toggle(current));
      case AudioControl.mute:
        audio.toggleMute(current);
      case AudioControl.volume:
        if (volume == null) return;
        audio.setVolume(current, volume);
        // Turning it up is asking to hear it.
        if (volume > 0 && audio.view(current).muted) {
          audio.setMuted(current, false);
        }
    }
  }

  /// _mediaById is an Audio or Video element on the canvas showing or the
  /// master: what a button's media action aims at.
  CanvasElement? _mediaById(String id) {
    for (var e in [
      ..._document.elements,
      ...?_document.masterScene?.elements,
      ..._document.drawnBackground.media,
    ]) {
      if (e.id == id && (e is AudioElement || e is VideoElement)) return e;
    }
    return null;
  }

  /// _audioById finds an audio element on the canvas showing or the master.
  AudioElement? _audioById(String id) {
    for (var e in _document.elements) {
      if (e is AudioElement && e.id == id) return e;
    }
    for (var e in _masterHeard) {
      if (e is AudioElement && e.id == id) return e;
    }
    return null;
  }

  /// _pageAudio is every sound on screen: the canvas showing and its master.
  Iterable<AudioElement> get _pageAudio sync* {
    for (var e in _document.elements) {
      if (e is AudioElement) yield e;
    }
    for (var e in _masterHeard) {
      if (e is AudioElement) yield e;
    }
  }

  /// _masterHeard is the master as heard from the scene showing: all of it
  /// where the scene draws it, else (CanvasScene.masterOff, a game's title
  /// with no HUD) still its sounds, since its channels are every scene's --
  /// the music, effects, narrator -- and must play through their strips at
  /// one level. None while the master itself is being edited.
  List<CanvasElement> get _masterHeard {
    var doc = _document;
    if (doc.editingMaster) return const [];
    if (doc.masterScene case var m?) return m.elements;
    var master = doc.master;
    if (!doc.masterOn || master == null) return const [];
    return [
      for (var e in master.elements)
        if (e is AudioElement) e,
    ];
  }

  /// _audioFollowsPage stops whatever does not belong on the canvas now
  /// showing. [turned] is whether the page changed: a master sound set to
  /// stop at the join stops then, not at an unrelated edit.
  void _audioFollowsPage({required bool turned}) {
    var a = _audio;
    if (a == null) return;
    bool media(CanvasElement e) => e is AudioElement || e is VideoElement;
    // On the master's timeline, a clip runs on the run's clock under every
    // scene, so a turn is nothing to it: stopped at the turn, the timeline
    // would start it again at once, heard as a restart.
    bool carries(CanvasElement e) => switch (e) {
          AudioElement e => e.clip.acrossPages || e.clip.timed,
          VideoElement e => e.clip.acrossPages || e.clip.timed,
          _ => false,
        };
    // The background's too: what is drawn is what plays. A master's shared
    // backdrop is the master's, and carries on across a turn on the same
    // terms as anything else on the master.
    var fromMaster = _document.editingMaster || _document.sharedBackdrop;
    var keep = <String>{
      for (var e in _document.elements)
        if (media(e)) e.id,
      for (var e in _masterHeard)
        if (media(e) && (!turned || carries(e))) e.id,
      for (var e in _document.drawnBackground.media)
        if (!turned || !fromMaster || carries(e)) e.id,
    };
    _video?.keepOnly(keep.contains);
    // A video's sound goes where its video goes -- see VideoRuntime.
    a.keepOnly((id) => keep.contains(VideoRuntime.videoOfSound(id) ?? id));
  }

  /// _timedOnScreen is every piece of media on the timeline that is on
  /// screen, and the frame of *its* timeline the playhead is at: the scene's,
  /// or for media on the master and its backdrop the whole run's.
  Iterable<(CanvasElement, int)> get _timedOnScreen sync* {
    bool timed(CanvasElement e) => switch (e) {
          VideoElement v => v.clip.timed && !v.isLink && !v.clip.isEmpty,
          // An instrument is on its channel before it has a note: a MIDI
          // channel waiting to be played into. So is an empty audio channel
          // waiting for a sound (see addEmptyAudioChannel).
          AudioElement a => a.clip.timed &&
              (!a.clip.isEmpty ||
                  a.instrument != null ||
                  a.clip.channelName.isNotEmpty),
          _ => false,
        };
    var onMaster = _document.editingMaster;
    var run = onMaster
        ? _frame
        : previewAt ?? _document.startOfScene(_document.at) + _frame;
    for (var e in _document.elements) {
      if (timed(e)) yield (e, onMaster ? run : _frame);
    }
    for (var e in _masterHeard) {
      if (timed(e)) yield (e, run);
    }
    var fromMaster = onMaster || _document.sharedBackdrop;
    for (var e in _document.drawnBackground.media) {
      if (timed(e)) yield (e, fromMaster ? run : _frame);
    }
    // The transitions' own sounds, on the run's timeline like the master's.
    for (var e in _document.transitionSounds) {
      yield (e, run);
    }
  }

  /// timedLanes is the media on the timeline that is on screen, for the
  /// Channels strip: each clip, how far its timeline is ahead of the scene's
  /// (the start of this scene in the run, for media that follows the run),
  /// and whether it can be changed from here.
  ///
  /// Kept until the document, the frame, Play all scenes or a preview
  /// changes: the mix, the placements and the channels each ask for it on
  /// every edit.
  List<TimedLane> get timedLanes {
    if (_lanesKept case ((var d, var f, var all, var preview), var kept)
        when identical(d, _document) &&
            f == _frame &&
            all == _playAll &&
            preview == previewAt) {
      return kept;
    }
    var made = List<TimedLane>.unmodifiable(_makeTimedLanes());
    _lanesKept = ((_document, _frame, _playAll, previewAt), made);
    return made;
  }

  List<TimedLane> _makeTimedLanes() {
    var document = _document;
    var here = {for (var e in document.elements) e.id};
    // The master's, from any scene: its channels are every scene's, so a
    // game's sounds on it can be changed while the game is played on another.
    // A change is written back to the master: see _replacedAnywhere.
    var master = {...?document.master?.elements.map((e) => e.id)};
    var backdrop = {for (var e in document.drawnBackground.media) e.id};
    var onMaster = document.editingMaster;
    var fromMaster = onMaster || document.sharedBackdrop;
    // Which canvas each clip is on, for its label: master or edited scene.
    int sceneOf(CanvasElement e) => onMaster ||
            (!here.contains(e.id) && !backdrop.contains(e.id)) ||
            (backdrop.contains(e.id) && fromMaster)
        ? -1
        : document.at;
    // While every scene plays, every clip on the timeline can be moved and
    // trimmed from it -- the master's included, wherever it is seen from.
    var lanes = [
      for (var (e, at) in _timedOnScreen)
        TimedLane(
          e,
          offset: at - _frame,
          // A transition's sound is changed on its transition.
          editable: !e.id.startsWith(transitionSoundPrefix) &&
              (allChannels ||
                  here.contains(e.id) ||
                  master.contains(e.id) ||
                  backdrop.contains(e.id)),
          scene: sceneOf(e),
        ),
    ];
    // Every other scene's as well, where that has been asked for: each at its
    // place in the run, to be moved, trimmed and cut from here, held to its
    // own scene. Not played from here: a clip is played on its own scene.
    if (allChannels && document.hasScenes) {
      var base = onMaster ? 0 : document.startOfScene(document.at);
      for (var (i, scene) in document.allScenes.indexed) {
        if (!onMaster && i == document.at) continue;
        var offset = base - document.startOfScene(i);
        for (var e in scene.elements) {
          var clip = switch (e) {
            VideoElement v when !v.isLink => v.clip,
            AudioElement a => a.clip,
            _ => null,
          };
          if (clip == null || !clip.timed || clip.isEmpty) continue;
          lanes.add(TimedLane(e, offset: offset, scene: i));
        }
      }
    }
    return lanes;
  }

  /// allChannels is whether the timeline lists every scene's channels, or
  /// only the edited scene's and the master's: on with Play all scenes.
  bool get allChannels => _playAll;

  /// timelineReach is how many frames the timeline shows: the scene's, or
  /// more where a clip runs past its end, so the rest can be seen and
  /// trimmed. Frames past the scene are drawn as out of it; nothing plays.
  int get timelineReach {
    var most = _document.frames;
    var rate = math.max(1, _document.frameRate);
    for (var lane in timedLanes) {
      var clip = lane.clip;
      if (clip.isEmpty || clip.runLength <= 0) continue;
      var end = clip.at - lane.offset + (clip.runLength * rate).ceil();
      if (end > most) most = end;
    }
    return most;
  }

  /// interactiveLanes are the sounds on the canvas that play when pressed:
  /// this canvas's, and the master's seen from it. Each is on a channel so
  /// every sound has the same strip and effects; the timeline shows the
  /// channel greyed, since there is nothing on it to place in time.
  ///
  /// Kept per document, as timedLanes is.
  List<TimedLane> get interactiveLanes {
    if (_pressedKept case (var d, var kept) when identical(d, _document)) {
      return kept;
    }
    var made = List<TimedLane>.unmodifiable(_makeInteractiveLanes());
    _pressedKept = (_document, made);
    return made;
  }

  List<TimedLane> _makeInteractiveLanes() {
    var document = _document;
    var onMaster = document.editingMaster;
    var pressed = <CanvasElement>[
      for (var e in _pageAudio)
        if (!e.clip.timed && !e.clip.isEmpty) e,
      // And a video's sound -- not a link's, which plays on its own site.
      for (var e in [
        ...document.elements,
        if (!onMaster) ...?document.masterScene?.elements,
      ])
        if (e is VideoElement && !e.isLink && !e.clip.timed && !e.clip.isEmpty)
          e,
    ];
    if (pressed.isEmpty) return const [];
    var here = {for (var e in document.elements) e.id};
    var master = {...?document.master?.elements.map((e) => e.id)};
    return [
      for (var e in pressed)
        TimedLane(e,
            editable: here.contains(e.id) || master.contains(e.id),
            scene: onMaster || !here.contains(e.id) ? -1 : document.at),
    ];
  }

  /// timelineChannels is the timeline's channels, each with the sounds on it,
  /// in the order they first appear. A channel is its sounds: one with none
  /// left is gone, and the empty lane under the last is where a new channel
  /// is started.
  List<TimelineChannel> get timelineChannels {
    // Asked for many times a frame -- by the timeline, the mixer, the
    // strips -- and the same until one of these changes.
    var key =
        (_document, _frame, _playAll, previewAt, _speechState.channelOrder);
    if (_channels case (var k, var known)
        when CanvasController._sameChannelKey(k, key)) {
      return known;
    }
    var made = _makeTimelineChannels();
    _channels = (key, made);
    return made;
  }

  List<TimelineChannel> _makeTimelineChannels() {
    var by = <String, List<TimedLane>>{};
    for (var lane in [...timedLanes, ...interactiveLanes]) {
      (by[lane.channelKey] ??= []).add(lane);
    }
    var found = [
      for (var entry in by.entries) TimelineChannel(entry.key, entry.value),
    ];
    // By scene (S1, S2, S3, the master's last), and in the order each was
    // first met within a scene, so the list does not reshuffle at every turn
    // of the page.
    var met = {for (var (i, c) in found.indexed) c.key: i};
    // The sounds played by pressing them after all those on the timeline.
    int rank(TimelineChannel c) {
      var scene = c.first.scene;
      return (c.interactive ? 1 << 22 : 0) + (scene < 0 ? 1 << 20 : scene);
    }

    found.sort((a, b) {
      var by = rank(a).compareTo(rank(b));
      return by != 0 ? by : met[a.key]!.compareTo(met[b.key]!);
    });
    if (_speechState.channelOrder.isEmpty) return found;
    // Then as they have been dragged into: the channels that have been
    // placed take the places such channels have in that order, among
    // themselves, and a channel never placed keeps its own.
    var placed = {for (var (i, k) in _speechState.channelOrder.indexed) k: i};
    var moved = [
      for (var c in found)
        if (placed.containsKey(c.key)) c
    ]..sort((a, b) => placed[a.key]!.compareTo(placed[b.key]!));
    var next = 0;
    return [
      for (var c in found) placed.containsKey(c.key) ? moved[next++] : c,
    ];
  }

  /// moveChannel puts channel [key] at [to] in the list: its strip dragged.
  void moveChannel(String key, int to) {
    var keys = [for (var c in timelineChannels) c.key];
    var from = keys.indexOf(key);
    if (from < 0) return;
    keys.removeAt(from);
    keys.insert(to.clamp(0, keys.length).toInt(), key);
    // Those not in view (another scene's) keep the places they were given.
    _speechState.channelOrder = [
      ...keys,
      for (var k in _speechState.channelOrder)
        if (!keys.contains(k)) k,
    ];
    notifyListeners();
  }

  /// _setClips writes several clips at once, as one change: every sound on a
  /// channel when its strip is changed, say. Media on the backdrop has a lane
  /// of its own and is written through the backdrop.
  void _setClips(List<(CanvasElement, MediaClip)> changes,
      {bool transient = false}) {
    var next = _document;
    for (var (e, clip) in changes) {
      var changed = switch (e) {
        VideoElement v => v.copyWith(clip: clip),
        AudioElement a => a.copyWith(clip: clip),
        _ => null,
      };
      if (changed == null) continue;
      var anywhere = _replacedAnywhere(next, changed);
      if (anywhere != null) {
        next = anywhere;
      } else if (changes.length == 1) {
        setTimedClip(e, clip, transient: transient);
        return;
      }
    }
    apply(next, transient: transient);
  }
}

/// _SpeechState is what CanvasSpeech keeps between calls, here beside the code that
/// uses it. The controller holds one, as _speechState; most fields are read and
/// set through CanvasSpeech's getters and setters above, which say what each is.
class _SpeechState {
  /// layingOut is whether a conversation is being laid out.
  bool layingOut = false;

  final Set<String> rendering = {};

  /// speakingNow is the lines each channel's engine is speaking now: the
  /// first waiting, or every one, where it speaks them together.
  final Map<String, Set<String>> speakingNow = {};

  /// stops is Stop, for each channel speaking now.
  final Map<String, SpeechStop> stops = {};

  /// into is the slot each waiting line replaces, by channel and
  /// line, where it is not the line's first free slot.
  final Map<String, Map<String, int>> into = {};

  final seeds = math.Random();

  ({String channel, int line, int slot})? phrasing;

  final Map<String, TakeReading> readings = {};

  /// readingTakes are the takes being read now, and unreadTakes those
  /// whose sound could not be read, so they say so rather than "Reading…".
  final Set<String> readingTakes = {}, unreadTakes = {};

  final Map<String, Future<SpeechTake?>> shaping = {};

  String? heard;

  AudioTrack? heardTrack;

  AudioVoice? heardVoice;

  /// previews are the voices previewed, by everything that changes how they
  /// sound, each its file: heard again at once.
  final Map<String, String> previews = {};

  /// channelOrder is the order channels have been dragged into, by key.
  /// Where somebody is working, not what they made, so it is not saved.
  List<String> channelOrder = const [];
}
