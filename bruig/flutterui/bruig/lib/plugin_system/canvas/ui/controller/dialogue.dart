part of '../canvas_controller.dart';

// Part of CanvasController: the Dialogue -- a conversation's script, each
// speaker's lines handed to a voice channel's Speech device, spoken there,
// then laid out end to end: each speaker one take as long as the
// conversation, silent while the others speak, its words timed from the
// start, and the characters who say them lip-synced. See model/dialogue.dart.

extension CanvasDialogue on CanvasController {
  DialogueSpec get dialogue => _document.dialogue ?? const DialogueSpec();

  /// setDialogue writes the conversation; [voices] true also gives each
  /// speaker's voice its lines.
  void setDialogue(DialogueSpec spec, {bool transient = false}) =>
      apply(_document.copyWith(dialogue: spec), transient: transient);

  /// dialogueVoiceOf is [speaker]'s voice channel, while it has a Speech
  /// device, else null.
  String? dialogueVoiceOf(String speaker) {
    var key = dialogue.voices[speakerKey(speaker)];
    if (key == null || speechOf(key) == null) return null;
    return key;
  }

  /// dialogueActorOf is the element [speaker] is: the one picked, else a
  /// sprite or 3D character named as the speaker is ("Stakey" for STAKEY);
  /// null for none.
  CanvasElement? dialogueActorOf(String speaker) {
    var who = speakerKey(speaker);
    var id = dialogue.actors[who];
    if (id != null) return id.isEmpty ? null : _document.elementById(id);
    return _document.elements
        .where((e) => (e is SpriteElement || e is Character3dElement) && speakerKey(e.name) == who)
        .firstOrNull;
  }

  /// dialogueVoices are the voices offered to a new speaker, in turn.
  static const dialogueVoices = ["aiden", "ryan", "vivian", "serena", "eric", "dylan"];

  /// addDialogueVoice gives [speaker] a voice channel of its own with a
  /// Speech device -- the expressive voices where they run, else the built
  /// in -- and returns its key. One undo step with the caller's.
  ///
  /// A speaker played by a character is voiced on the character's own
  /// channel, so the character, its motion and its voice are one row of the
  /// timeline and one strip of the mixer.
  String addDialogueVoice(String speaker) {
    var who = speakerKey(speaker);
    var name = who.split(" ").map((w) => w.isEmpty ? w : "${w[0]}${w.substring(1).toLowerCase()}").join(" ");
    var actor = dialogueActorOf(who);
    var key = actor == null ? null : elementSoundKey(actor.id);
    var channelName = actor == null || actor.name.isEmpty ? name : actor.name;
    var own = key == null ? null : timelineChannels.where((c) => c.key == key).firstOrNull;
    if (own != null) channelName = own.name;
    if (key == null) {
      var taken = {for (var c in timelineChannels) c.name};
      channelName = "$name voice";
      for (var n = 2; taken.contains(channelName); n++) {
        channelName = "$name voice $n";
      }
    }
    var e = AudioElement(
      ElementBase(id: newElementId(), name: "$name voice", visible: false),
      clip: MediaClip(
          timed: true, channel: key ?? "", channelName: channelName, mix: own?.mix ?? const ChannelMix()),
      controls: const [],
    );
    addElement(e);
    var channel = key ?? e.id;
    // The character's own voice, where it has one; else the next not taken,
    // which the character then keeps.
    var ownVoice = actor is SpriteElement ? actor.voice : null;
    var used = {for (var k in dialogue.voices.values) speechOf(k)?.voice};
    var voice = dialogueVoices.firstWhere((v) => !used.contains(v), orElse: () => dialogueVoices.first);
    var expressive = qwenSupported;
    var spec = ownVoice ??
        SpeechSpec(
          engine: expressive ? SpeechEngineKind.expressive : SpeechEngineKind.local,
          voice: expressive ? voice : "",
          voiceName: expressive ? "${voice[0].toUpperCase()}${voice.substring(1)}" : "",
          language: expressive ? "English" : "",
        );
    setSpeech(channel, spec.withScript(dialogue.scriptOf(who)));
    if (actor is SpriteElement && ownVoice == null) replaceElement(actor.copyWith(voice: voiceTemplate(spec)));
    setDialogue(dialogue.copyWith(voices: {...dialogue.voices, who: channel}));
    return channel;
  }

  /// voicesOntoActors moves each speaker's voice that is a channel of its
  /// own onto its character's (made before voices went there): its sounds,
  /// with its strip and Speech device, which the character's channel then
  /// is. One undo step with the caller's.
  void voicesOntoActors({bool transient = false}) {
    var d = dialogue;
    var voices = {...d.voices};
    for (var MapEntry(key: who, value: key) in d.voices.entries) {
      var actor = dialogueActorOf(who);
      if (actor == null) continue;
      var into = elementSoundKey(actor.id);
      if (key == into) continue;
      var from = timelineChannels.where((c) => c.key == key).firstOrNull;
      if (from == null || from.mix.speech == null) continue;
      var name = actor.name.isEmpty ? from.name : actor.name;
      var there = timelineChannels.where((c) => c.key == into).firstOrNull;
      _setClips([
        for (var l in from.lanes) (l.element, l.clip.copyWith(channel: into, channelName: name, mix: from.mix)),
        // What the character's channel had keeps it, under the voice's strip.
        for (var l in there?.lanes ?? const <TimedLane>[]) (l.element, l.clip.copyWith(channelName: name, mix: from.mix)),
      ], transient: transient);
      voices[who] = into;
    }
    if (voices.entries.any((v) => d.voices[v.key] != v.value)) {
      setDialogue(dialogue.copyWith(voices: voices), transient: transient);
    }
  }

  /// syncDialogueVoices gives each speaker's voice its lines from the
  /// script, as paragraphs: lines unchanged keep their takes.
  void syncDialogueVoices({bool transient = false, bool pull = false}) {
    // Laying out or speaking: an edit a voice has that its script has not
    // (made before edits flowed back) is taken in first, not written over.
    if (pull) {
      for (var key in [...dialogue.voices.values]) {
        if (speechOf(key) != null) pullDialogueVoice(key, transient: transient);
      }
    }
    var d = dialogue;
    for (var who in speakersOf(d.lines)) {
      var key = dialogueVoiceOf(who);
      if (key == null) continue;
      var spec = speechOf(key)!;
      var script = d.scriptOf(who);
      if (spec.script != script) setSpeech(key, spec.withScript(script), transient: transient);
    }
  }

  /// pullDialogueVoice takes what [channel]'s Speech device now has for a
  /// speaker's lines -- words, direction, the reader's own direction -- back
  /// into the conversation's script, so an edit made there is kept, not
  /// written over by the script the next time the voices are given their
  /// lines (the owner, 2026-11-29). A line as the script would give it (said as
  /// "said as" respells it, with the speaker's manner) is left as written.
  void pullDialogueVoice(String channel, {bool transient = false}) {
    var d = dialogue;
    var who = d.voices.entries.where((e) => e.value == channel).firstOrNull?.key;
    var spec = speechOf(channel);
    if (who == null || spec == null) return;
    var given = scriptLines(d.scriptOf(who));
    var mine = [for (var l in d.lines) if (l.who == who) l];
    var manner = (d.manners[who] ?? "").replaceAll("]", "").trim();
    var texts = <String>[];
    var changed = spec.lines.length != mine.length;
    for (var (k, l) in spec.lines.indexed) {
      if (k < given.length && k < mine.length && l.written == given[k].written) {
        texts.add(mine[k].text);
        continue;
      }
      changed = true;
      // The speaker's manner is the script's to add, not to write out.
      texts.add(manner.isNotEmpty && l.own.trim() == manner ? l.copyWith(own: "").written : l.written);
    }
    if (!changed) return;
    setDialogue(d.withSpeakerLines(who, texts), transient: transient);
  }

  /// dialogueMissing is how many lines have no take yet, and the speakers
  /// with no voice.
  ({int lines, List<String> voiceless}) get dialogueMissing {
    var d = dialogue;
    var lines = 0;
    var voiceless = <String>[];
    for (var who in speakersOf(d.lines)) {
      var key = dialogueVoiceOf(who);
      if (key == null) {
        voiceless.add(who);
        continue;
      }
      lines += speechOf(key)!.lines.where((l) => l.take == null).length;
    }
    return (lines: lines, voiceless: voiceless);
  }

  /// speakDialogue speaks every speaker's lines that have no take yet, one
  /// voice after another. Answers what stopped it.
  Future<String?> speakDialogue() async {
    voicesOntoActors();
    syncDialogueVoices(pull: true);
    var missing = dialogueMissing.voiceless;
    if (missing.isNotEmpty) return "Give ${missing.join(", ")} a voice first.";
    for (var who in speakersOf(dialogue.lines)) {
      var key = dialogueVoiceOf(who);
      if (key == null) continue;
      var problem = await speakLines(key);
      if (problem != null) return "$who: $problem";
    }
    return null;
  }

  /// layingOut is whether the conversation is being laid out.
  bool get layingOutDialogue => _speechState.layingOut;

  /// layOutDialogue lays the conversation out from frame [at] of the scene
  /// (by default where it was laid before, else the playhead): every line's
  /// picked take in order, each [DialogueLine.gap] after the one before.
  /// Each speaker gets one take as long as the conversation in its channel's
  /// clip, silent while the others speak, with every word timed; then each
  /// speaker's character is lip-synced to it. One undo step for the layout;
  /// answers what stopped it.
  Future<String?> layOutDialogue({int? at}) async {
    var d = dialogue;
    var lines = d.lines;
    if (lines.isEmpty) return "Write the conversation first: a line each, with who says it.";
    voicesOntoActors();
    syncDialogueVoices(pull: true);
    // As pulled from the voices.
    d = dialogue;
    lines = d.lines;
    var missing = dialogueMissing;
    if (missing.voiceless.isNotEmpty) return "Give ${missing.voiceless.join(", ")} a voice first.";
    if (missing.lines > 0) {
      return "${missing.lines} line${missing.lines == 1 ? " has" : "s have"} no take yet: speak them first.";
    }
    if (_speechState.layingOut) return null;
    _speechState.layingOut = true;
    notifyListeners();
    var loads = _loads;
    try {
      // Each speaker's takes, in order, shaped as Phrasing left them.
      var speakers = speakersOf(lines);
      var takesOf = <String, List<SpeechTake>>{};
      for (var who in speakers) {
        var key = dialogueVoiceOf(who)!;
        var spec = speechOf(key)!;
        for (var (i, l) in spec.lines.indexed) {
          if (l.take != null) await shapedTake(key, i, l.chosen);
          if (!_stillOn(loads)) return null;
        }
        takesOf[who] = [
          for (var l in speechOf(key)!.lines)
            if (l.take case var t?) t
        ];
      }
      // Each line's sound, in conversation order.
      var said = <String, int>{};
      var pieces = <({String who, Float32List sound, SpeechTake take, double gap})>[];
      for (var l in lines) {
        var k = said[l.who] = (said[l.who] ?? -1) + 1;
        var takes = takesOf[l.who]!;
        if (k >= takes.length) return "${l.who}'s lines and takes don't match: speak them again.";
        var sound = await CanvasController.takeAudio(takes[k].assetId);
        if (!_stillOn(loads)) return null;
        if (sound == null) return "A take of ${l.who}'s could not be read.";
        pieces.add((who: l.who, sound: sound, take: takes[k], gap: l.gap));
      }
      // Long beats inside each line cut down, and the lines brought to the
      // pace asked, pitch kept -- the words moved with them; off the app's
      // isolate, as stretching a minute of voice takes a while.
      if (d.tighten > 0 || d.pace != 1) {
        var most = d.tighten, pace = d.pace;
        var raw = [for (var p in pieces) (sound: p.sound, words: p.take.words)];
        var shaped = await Isolate.run(() => [
              for (var p in raw)
                () {
                  var t = most > 0
                      ? tightened(p.sound, p.words, most: most, kept: math.min(0.25, most))
                      : (sound: p.sound, words: p.words);
                  if (pace == 1) return t;
                  return (
                    sound: paced(t.sound, pace),
                    words: [for (var w in t.words) (text: w.text, start: w.start / pace, end: w.end / pace)],
                  );
                }(),
            ]);
        if (!_stillOn(loads)) return null;
        pieces = [
          for (var (i, p) in pieces.indexed)
            (
              who: p.who,
              sound: shaped[i].sound,
              take: SpeechTake(p.take.assetId, shaped[i].sound.length / mixRate, shaped[i].words,
                  exact: p.take.exact),
              gap: p.gap
            ),
        ];
      }
      // One track each, made and finished off the app's isolate.
      var made = <String, ({Uint8List wav, double seconds, List<TimedWord> words})>{};
      for (var who in speakers) {
        var spec = speechOf(dialogueVoiceOf(who)!)!;
        var track = await CanvasController._dialogueTrackAway(
            [for (var p in pieces) (mine: p.who == who, sound: p.sound, words: p.take.words, gap: p.gap)],
            room: spec.room,
            boost: spec.boost);
        if (!_stillOn(loads)) return null;
        made[who] = track;
      }
      var ids = <String, String>{};
      for (var who in speakers) {
        var id = await _keepWav(made[who]!.wav, "dialogue");
        if (!_stillOn(loads)) return null;
        if (id == null) return "$who's track could not be kept.";
        ids[who] = id;
      }
      // Laid in one step: each voice's clip, and its take for lip sync.
      var from = at ?? (_dialogueClips().isNotEmpty ? d.at : _frame);
      var clips = <String, AudioElement>{};
      beginInteraction();
      try {
        for (var who in speakers) {
          var key = dialogueVoiceOf(who)!;
          var lane = timelineChannels.where((c) => c.key == key).firstOrNull;
          var spec = lane?.mix.speech;
          if (lane == null || spec == null) continue;
          var track = made[who]!;
          var take = SpeechTake(ids[who]!, track.seconds, track.words, exact: true, saved: true);
          var old = _document.elements.whereType<AudioElement>().where((e) => e.id == spec.clip).firstOrNull;
          var oldId = old?.clip.playlist.firstOrNull?.assetId;
          var kept = spec.copyWith(takes: [
            for (var t in spec.takes)
              if (t.assetId != oldId) t,
            take,
          ]);
          var source = MediaSource(assetId: take.assetId, name: "$who · dialogue", length: track.seconds);
          if (old != null) {
            setChannelMix(lane, lane.mix.copyWith(speech: kept), transient: true);
            var e = _document.elements.whereType<AudioElement>().where((e) => e.id == old.id).first;
            var moved = e.copyWith(clip: e.clip.copyWith(at: from, playlist: [source]));
            replaceElement(moved, transient: true);
            clips[who] = moved;
          } else {
            var clip = channelClip(_document, from, source: source, channel: key, channelName: lane.name, mix: lane.mix);
            kept = kept.copyWith(clip: clip.id);
            var mix = lane.mix.copyWith(speech: kept);
            setChannelMix(lane, mix, transient: true);
            var e = clip.copyWith(clip: clip.clip.copyWith(mix: mix));
            addElement(e);
            clips[who] = e;
          }
        }
        // Where each line starts, for poses put on a line.
        var rate = math.max(1, _document.frameRate);
        var t = 0.0;
        var starts = <int>[];
        for (var p in pieces) {
          starts.add(from + (t * rate).round());
          t += p.sound.length / mixRate + p.gap;
        }
        setDialogue(dialogue.copyWith(at: from, laid: starts), transient: true);
      } finally {
        endInteraction();
      }
      for (var who in speakers) {
        await CanvasController.speechLibrary(ids[who]!, "Dialogue · $who", made[who]!.seconds);
      }
      // The characters' mouths, from their own voices.
      var problems = <String>[];
      for (var who in speakers) {
        var actor = dialogueActorOf(who);
        var clip = clips[who];
        if (actor == null || clip == null) continue;
        var now = _document.elementById(clip.id);
        if (now is! AudioElement) continue;
        beginInteraction();
        try {
          var done = await lipSync(actor, now);
          if (done.problem != null) problems.add("$who: ${done.problem}");
        } finally {
          endInteraction();
        }
        if (!_stillOn(loads)) return null;
      }
      return problems.isEmpty ? null : problems.join("\n");
    } catch (e) {
      debugPrint("Unable to lay out the dialogue: $e");
      return _stillOn(loads) ? "The conversation could not be laid out: $e" : null;
    } finally {
      if (_stillOn(loads)) {
        _speechState.layingOut = false;
        notifyListeners();
      }
    }
  }

  /// _dialogueClips are the clips the dialogue's voices play in now.
  List<AudioElement> _dialogueClips() => [
        for (var who in speakersOf(dialogue.lines))
          if (dialogueVoiceOf(who) case var key?)
            if (speechOf(key)?.clip case var id? when id.isNotEmpty)
              if (_document.elementById(id) case AudioElement e) e,
      ];
}
