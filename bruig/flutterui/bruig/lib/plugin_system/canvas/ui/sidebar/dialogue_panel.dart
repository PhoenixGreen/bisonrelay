import 'package:bruig/plugin_system/canvas/model/dialogue.dart';
import 'package:bruig/plugin_system/canvas/model/elements/character3d_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:flutter/material.dart';

// dialogue_panel.dart is the Dialogue panel: a conversation written as one
// script with who says each line, a voice for each speaker (a channel with a
// Speech device), the character each speaker is, and the buttons that speak
// the lines and lay them out on the timeline. See controller/dialogue.dart.

class DialoguePanel extends StatefulWidget {
  final CanvasController controller;
  const DialoguePanel({required this.controller, super.key});

  @override
  State<DialoguePanel> createState() => _DialoguePanelState();
}

class _DialoguePanelState extends State<DialoguePanel> {
  CanvasController get c => widget.controller;
  String? _typed;
  String? _sayTyped;
  final Map<String, String> _manners = {};
  String _said = "";
  bool _speaking = false;

  void _commitScript() {
    var typed = _typed;
    if (typed == null || typed == c.dialogue.script) return;
    c.beginInteraction();
    c.setDialogue(c.dialogue.copyWith(script: typed));
    c.syncDialogueVoices();
    c.endInteraction();
    _typed = null;
  }

  void _commitSay() {
    var typed = _sayTyped;
    if (typed == null) return;
    c.beginInteraction();
    c.setDialogue(c.dialogue.copyWith(say: parseSay(typed)));
    c.syncDialogueVoices();
    c.endInteraction();
    _sayTyped = null;
  }

  Future<void> _run(Future<String?> Function() work, String done) async {
    _commitScript();
    setState(() {
      _speaking = true;
      _said = "";
    });
    var problem = await work();
    if (!mounted) return;
    setState(() {
      _speaking = false;
      _said = problem ?? done;
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: c,
        builder: (context, _) {
          var d = c.dialogue;
          var lines = d.lines;
          var speakers = speakersOf(lines);
          var missing = c.dialogueMissing;
          var actors = [
            for (var e in c.document.elements)
              if (e is SpriteElement || e is Character3dElement) e,
          ];
          var busy = _speaking || c.layingOutDialogue || speechBusy(c, d);
          return SingleChildScrollView(
            key: const ValueKey("dialoguePanelScroll"),
            padding: const EdgeInsets.all(8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              CanvasControlGroup(
                key: const ValueKey("dialogueScriptGroup"),
                label: "Script",
                help: "A line each, starting with who says it: \"STAKEY: Wake "
                    "up!\". A line with no name carries on the last speaker's. "
                    "Start a line with a direction the voice reads, as "
                    "\"[angry]\" or \"[whisper]\". \"(pause 0.9)\" on a line "
                    "of its own is the pause after the line before, in "
                    "seconds; \"(beat)\" a longer one than usual.",
                children: [
                  CanvasTextField(
                    key: const ValueKey("dialogueScript"),
                    label: "Who says what",
                    value: _typed ?? d.script,
                    width: 400,
                    maxLines: 14,
                    hint: "STAKEY: Ninja! Wake up!\nNINJA: I'm not asleep.",
                    onChanged: (v) => _typed = v,
                    onCommit: _commitScript,
                  ),
                  CanvasStepper(
                    key: const ValueKey("dialogueGap"),
                    label: "Pause between lines",
                    value: d.gap,
                    min: 0,
                    max: 3,
                    step: 0.05,
                    suffix: " s",
                    defaultValue: 0.3,
                    onChanged: (v) => c.setDialogue(d.copyWith(gap: v), transient: true),
                    onCommit: () => c.setDialogue(c.dialogue),
                  ),
                  CanvasStepper(
                    key: const ValueKey("dialoguePace"),
                    label: "Pace",
                    value: d.pace,
                    min: 0.5,
                    max: 2,
                    step: 0.05,
                    suffix: "x",
                    defaultValue: 1,
                    onChanged: (v) => c.setDialogue(d.copyWith(pace: v), transient: true),
                    onCommit: () => c.setDialogue(c.dialogue),
                  ),
                  CanvasStepper(
                    key: const ValueKey("dialogueTighten"),
                    label: "Shorten pauses over",
                    value: d.tighten,
                    min: 0,
                    max: 3,
                    step: 0.05,
                    suffix: d.tighten == 0 ? " (off)" : " s",
                    defaultValue: 0,
                    onChanged: (v) => c.setDialogue(d.copyWith(tighten: v), transient: true),
                    onCommit: () => c.setDialogue(c.dialogue),
                  ),
                  CanvasTextField(
                    key: const ValueKey("dialogueSay"),
                    label: "Said as",
                    value: _sayTyped ?? [for (var e in d.say.entries) "${e.key} = ${e.value}"].join("\n"),
                    width: 400,
                    maxLines: 3,
                    hint: "Politeia = Polly-tay-uh",
                    onChanged: (v) => _sayTyped = v,
                    onCommit: _commitSay,
                  ),
                  CanvasStatus(lines.isEmpty
                      ? "Nothing written yet."
                      : "${lines.length} lines, ${speakers.length} speaker${speakers.length == 1 ? "" : "s"}."),
                ],
              ),
              for (var who in speakers) _speaker(who, actors),
              CanvasControlGroup(
                key: const ValueKey("dialogueRunGroup"),
                label: "Voice it",
                help: "Speak gives every line without a take one, each in its "
                    "speaker's voice; pick or redo takes in each voice's Speech "
                    "device. Lay out puts the conversation on the timeline from "
                    "the playhead: each speaker one clip as long as it, silent "
                    "while the others speak, and each speaker's character "
                    "lip-synced to it. Lay it out again after a retake.",
                children: [
                  CanvasTextButton(
                    key: const ValueKey("dialogueSpeak"),
                    label: missing.lines == 0 ? "Speak the lines" : "Speak ${missing.lines} line${missing.lines == 1 ? "" : "s"}",
                    icon: Icons.record_voice_over_outlined,
                    primary: missing.lines > 0,
                    onPressed: busy || speakers.isEmpty || missing.voiceless.isNotEmpty
                        ? null
                        : () => _run(c.speakDialogue, "Spoken: every line has a take."),
                  ),
                  CanvasTextButton(
                    key: const ValueKey("dialogueLayOut"),
                    label: "Lay it out from the playhead",
                    icon: Icons.view_timeline_outlined,
                    primary: missing.lines == 0 && speakers.isNotEmpty,
                    onPressed: busy || speakers.isEmpty
                        ? null
                        : () => _run(() => c.layOutDialogue(at: c.frame), "Laid out, and the characters lip-synced."),
                  ),
                  if (d.at > 0 || speakers.any((w) => c.dialogueVoiceOf(w) != null))
                    CanvasTextButton(
                      key: const ValueKey("dialogueLayOutAgain"),
                      label: "Lay it out again where it was",
                      icon: Icons.refresh,
                      onPressed: busy || speakers.isEmpty
                          ? null
                          : () => _run(() => c.layOutDialogue(), "Laid out again, and lip-synced."),
                    ),
                  if (busy) const CanvasStatus("Working…"),
                  if (_said.isNotEmpty) CanvasStatus(_said),
                ],
              ),
            ]),
          );
        },
      );

  Widget _speaker(String who, List<dynamic> actors) {
    var d = c.dialogue;
    var voice = c.dialogueVoiceOf(who);
    var spec = voice == null ? null : c.speechOf(voice);
    var actor = c.dialogueActorOf(who);
    var count = d.lines.where((l) => l.who == who).length;
    return CanvasControlGroup(
      key: ValueKey("dialogueSpeaker-$who"),
      label: "$who · $count line${count == 1 ? "" : "s"}",
      children: [
        if (spec == null)
          CanvasTextButton(
            key: ValueKey("dialogueAddVoice-$who"),
            label: "Give $who a voice",
            icon: Icons.add,
            primary: true,
            onPressed: () {
              _commitScript();
              c.beginInteraction();
              c.addDialogueVoice(who);
              c.endInteraction();
            },
          )
        else ...[
          CanvasStatus("Voice: ${spec.voiceName.isEmpty ? "built in" : spec.voiceName} · "
              "${spec.lines.where((l) => l.take != null).length} of ${spec.lines.length} spoken"),
          CanvasTextButton(
            key: ValueKey("dialogueOpenVoice-$who"),
            label: "Open its Speech device",
            icon: Icons.tune,
            onPressed: () => c.showSpeech(voice!),
          ),
        ],
        CanvasTextField(
          key: ValueKey("dialogueManner-$who"),
          label: "Manner",
          value: d.manners[who] ?? "",
          width: 260,
          maxLines: 2,
          hint: "Completely flat and deadpan",
          onChanged: (v) => _manners[who] = v,
          onCommit: () {
            var typed = _manners.remove(who);
            if (typed == null || typed == (c.dialogue.manners[who] ?? "")) return;
            _commitScript();
            c.beginInteraction();
            c.setDialogue(c.dialogue.copyWith(manners: {...c.dialogue.manners, who: typed.trim()}));
            c.syncDialogueVoices();
            c.endInteraction();
          },
        ),
        CanvasDropdown<String>(
          key: ValueKey("dialogueActor-$who"),
          label: "Is",
          value: actor?.id ?? "",
          width: 200,
          options: [
            ("", "No character"),
            for (var e in actors) (e.id as String, (e.name as String).isEmpty ? "Unnamed" : e.name as String),
          ],
          onChanged: (id) => c.setDialogue(c.dialogue.copyWith(actors: {...c.dialogue.actors, who: id})),
        ),
      ],
    );
  }
}

/// speechBusy is whether any of [d]'s voices is speaking now.
bool speechBusy(CanvasController c, DialogueSpec d) => [
      for (var who in speakersOf(d.lines))
        if (c.dialogueVoiceOf(who) case var key?) key
    ].any((key) => c.speechQueue.containsKey(key));
