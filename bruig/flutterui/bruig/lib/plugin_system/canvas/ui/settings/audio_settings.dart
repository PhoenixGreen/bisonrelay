import 'dart:math' as math;

import 'package:bruig/plugin_system/canvas/model/elements/audio_element.dart';
import 'package:bruig/plugin_system/canvas/model/media_clip.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/picking/image_picking.dart';
import 'package:bruig/plugin_system/canvas/ui/picking/media_picking.dart';
import 'package:bruig/plugin_system/canvas/ui/picking/recent_pictures.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/media_timeline_settings.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/element_sections.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/settings_shared.dart';
import 'package:bruig/plugin_system/canvas/ui/mixer/canvas_mixer.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/placement_settings.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/instrument_settings.dart';
import 'package:flutter/material.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_parts.dart'
    show panelRow, cell, CanvasQuickStrip;
import 'package:bruig/plugin_system/canvas/ui/settings/element_panel.dart';

// audio_settings.dart is an Audio element's settings, in the order one is set
// up: the sound (first, since an empty Audio element does nothing), how it
// plays, what the reader can do to it, then what the speaker looks like.

List<Widget> audioSettings(
  BuildContext context,
  CanvasController controller,
  AudioElement e,
  SettingsWrite write,
  VoidCallback begin,
  VoidCallback commit, {
  /// background is a backdrop's sound, which is never drawn: nothing to
  /// press, no icon, no box.
  bool background = false,

  /// panel lays the sections out as every rebuilt element's are (the owner,
  /// 2026-11-11: batch 5).
  bool panel = false,
}) {
  // An instrument: its own settings, a keyboard and a part.
  if (e.instrument != null && !background) {
    return instrumentSettings(context, controller, e, write, begin, commit);
  }
  var across = controller.document.editingMaster ||
      (background && controller.document.sharedBackdrop);
  void now(AudioElement next) {
    begin();
    write(next);
    commit();
  }

  var clip = e.clip;
  void clipNow(MediaClip next) => now(e.copyWith(clip: next));
  var list = clip.playlist;
  var state = controller.audioState(e);
  var word = controller.document.kind;

  Future<void> add() async {
    // A speaker plays a sound, not notes: no MIDI files here.
    var source = await pickCanvasAudio(context, controller, midi: false);
    if (source == null) return;
    // Read again: the element may have been edited while the file dialog
    // was open, and writing the stale one back would undo that.
    var current = controller.document.elementById(e.id);
    if (current is! AudioElement) return;
    now(current.copyWith(
        clip: current.clip
            .copyWith(playlist: [...current.clip.playlist, source])));
  }

  void setSource(int i, MediaSource next) {
    var sources = [...list];
    sources[i] = next;
    write(e.copyWith(clip: clip.copyWith(playlist: sources)));
  }

  void move(int i, int by) {
    var j = i + by;
    if (j < 0 || j >= list.length) return;
    var sources = [...list];
    var moved = sources.removeAt(i);
    sources.insert(j, moved);
    clipNow(clip.copyWith(playlist: sources));
  }

  var soundGroup = CanvasControlGroup(
    label: "Sound",
    hideCaption: true,
    rule: false,
    children: [
      CanvasIconButton(
        key: const ValueKey("audioAdd"),
        icon: Icons.library_music_outlined,
        tooltip: list.isEmpty ? "Add a sound file" : "Add another file",
        onPressed: add,
      ),
      if (!clip.isEmpty)
        CanvasIconButton(
          key: const ValueKey("audioListen"),
          icon: state.playing ? Icons.pause : Icons.play_arrow,
          tooltip: state.playing ? "Pause" : "Listen",
          onPressed: () => controller.pressAudio(e, AudioControl.playPause),
        ),
      if (!clip.isEmpty)
        CanvasIconButton(
          icon: Icons.stop,
          tooltip: "Stop, and back to the start",
          onPressed: () => controller.audio.stop(e.id),
        ),
      if (list.isEmpty)
        const CanvasHint(
            "Add a sound file: MP3, WAV, Ogg or FLAC. M4A and AIFF are "
            "converted when ffmpeg is installed."),
      if (controller.audioUnavailable)
        const CanvasHint(
            "No sound device could be opened, so nothing will be heard. "
            "Check that one is connected and not in use."),
      // One line per file: its name, the part of it that plays, and where
      // it sits in the list. More than one file is a playlist.
      for (var (i, source) in list.indexed) ...[
        const CanvasLineBreak(),
        CanvasChip(
          label: source.name.isEmpty ? "Sound ${i + 1}" : source.name,
          onRemove: () =>
              clipNow(clip.copyWith(playlist: [...list]..removeAt(i))),
        ),
        CanvasNumberField(
          key: ValueKey("audioStart$i"),
          label: "Start",
          value: source.start,
          min: 0,
          max: source.length > 0 ? source.length : 36000,
          decimals: 1,
          width: 58,
          onChanged: (v) => setSource(i, source.copyWith(start: v)),
          onCommit: commit,
        ),
        CanvasNumberField(
          key: ValueKey("audioEnd$i"),
          label: "End",
          // Nought is "to the end", and shows as the end where the length
          // is known -- a field reading 0 beside a start of 10 reads as a
          // range that is backwards.
          value: source.end > 0 ? source.end : source.length,
          min: 0,
          max: source.length > 0 ? source.length : 36000,
          decimals: 1,
          width: 58,
          onChanged: (v) => setSource(
              i,
              source.copyWith(
                  end: source.length > 0 && v >= source.length ? 0 : v)),
          onCommit: commit,
        ),
        if (list.length > 1) ...[
          CanvasIconButton(
            icon: Icons.arrow_upward,
            tooltip: "Play earlier",
            onPressed: i == 0 ? null : () => move(i, -1),
          ),
          CanvasIconButton(
            icon: Icons.arrow_downward,
            tooltip: "Play later",
            onPressed: i == list.length - 1 ? null : () => move(i, 1),
          ),
        ],
      ],
      if (list.isNotEmpty)
        const CanvasHint("Start and End are seconds into the file."),
    ],
  );
  var playbackGroup = CanvasMoreGroup(
    label: "Playback",
    remember: "audioPlaybackMore",
    rule: false,
    tooltip: "Fades, and where it starts",
    row: [
      // In percent, as every volume is (the quick strip's, a transition
      // sound's). A sound on the timeline goes to twice -- six decibels up;
      // a speaker's is where its own control starts, which tops out at one.
      CanvasNumberField(
        key: const ValueKey("audioVolume"),
        label: "Volume",
        value: clip.volume.clamp(0.0, clip.timed ? 2.0 : 1.0) * 100,
        min: 0,
        max: clip.timed ? 200 : 100,
        decimals: 0,
        suffix: "%",
        width: 72,
        onChanged: (v) =>
            write(e.copyWith(clip: clip.copyWith(volume: v / 100))),
        onCommit: commit,
      ),
      CanvasDropdown<MediaLoop>(
        key: const ValueKey("audioLoop"),
        label: "Repeat",
        value: clip.loop,
        width: 130,
        options: [for (var l in MediaLoop.values) (l, l.label)],
        onChanged: (v) => clipNow(clip.copyWith(loop: v)),
      ),
      if (!clip.timed)
        CanvasToggle(
          key: const ValueKey("audioAutoplay"),
          label: "Start by itself",
          value: clip.autoplay,
          onChanged: (v) => clipNow(clip.copyWith(autoplay: v)),
        ),
      // The one setting only the master can mean -- see
      // MediaClip.acrossPages -- so it is only offered there.
      if (across && !clip.timed) ...[
        CanvasToggle(
          key: const ValueKey("audioAcross"),
          label: "Across ${word.many}",
          value: clip.acrossPages,
          onChanged: (v) => clipNow(clip.copyWith(acrossPages: v)),
        ),
        CanvasHint(clip.acrossPages
            ? "Keeps playing as the ${word.many} change."
            : "Stops when the ${word.one} changes."),
      ],
      // The timeline is for a backdrop's sound, which is a soundtrack; a
      // speaker is something a reader presses, which is the opposite.
      if (background) ...[
        const CanvasLineBreak(),
        ...timelineControls(controller, clip,
            key: "audio",
            now: clipNow,
            write: (next) => write(e.copyWith(clip: next)),
            commit: commit),
      ],
    ],
    more: [
      CanvasNumberField(
        key: const ValueKey("audioFadeIn"),
        label: "Fade in",
        value: clip.fadeIn,
        min: 0,
        max: 60,
        decimals: 1,
        width: 58,
        onChanged: (v) => write(e.copyWith(clip: clip.copyWith(fadeIn: v))),
        onCommit: commit,
      ),
      CanvasNumberField(
        key: const ValueKey("audioFadeOut"),
        label: "Fade out",
        value: clip.fadeOut,
        min: 0,
        max: 60,
        decimals: 1,
        width: 58,
        onChanged: (v) => write(e.copyWith(clip: clip.copyWith(fadeOut: v))),
        onCommit: commit,
      ),
      CanvasToggle(
        label: "Start muted",
        value: clip.muted,
        onChanged: (v) => clipNow(clip.copyWith(muted: v)),
      ),
      CanvasHint(clip.autoplay
          ? "It starts when the canvas plays, and on each ${word.one} it "
              "is on as that ${word.one} opens during playback."
          : "Fades are seconds, at the start and end of each file."),
    ],
  );
  // A backdrop's sound or one on the timeline: its groups, laid into
  // whatever section shows it -- not a speaker on the canvas, so no
  // controls of a reader's, no icon, no box, no arrival.
  if (background) {
    return [
      soundGroup,
      playbackGroup,
      // Where it is heard from: a stage behind, or something on it.
      placementGroup(controller, e, clip, clipNow,
          clipLive: (c) {
            begin();
            write(e.copyWith(clip: c));
          },
          commit: commit),
      // The sound's channel in the mix, beside the master: its level, its
      // effects -- opening here, in place -- and what it ducks.
      if (background && clip.timed)
        CanvasMixer.section(
            key: ValueKey(
                "mixerSection-${clip.channel.isEmpty ? e.id : clip.channel}"),
            controller: controller,
            channel: clip.channel.isEmpty ? e.id : clip.channel),
    ];
  }
  var files = list.length;
  var all = [
    section(e, "sound",
        icon: Icons.library_music_outlined,
        title: "Sound",
        summary: files == 0
            ? "No sound yet"
            : "$files file${files == 1 ? "" : "s"} · ${clip.loop.label}"
                "${clip.autoplay ? " · starts by itself" : ""}",
        initiallyOpen: true,
        children: [soundGroup, playbackGroup]),
    section(e, "placement",
        icon: Icons.surround_sound_outlined,
        title: "Placement",
        summary: placementSummary(clip.place),
        children: [
          placementGroup(controller, e, clip, clipNow,
              clipLive: (c) {
                begin();
                write(e.copyWith(clip: c));
              },
              commit: commit),
        ]),
    section(e, "controls",
        icon: Icons.tune,
        title: "Reader's controls",
        summary: e.controls.isEmpty
            ? "Nothing to press"
            : e.controls.map((c) => c.label).join(" · "),
        children: [
          CanvasControlGroup(
            label: "Reader's controls",
            rule: false,
            children: [
              for (var control in AudioControl.values)
                CanvasToggle(
                  key: ValueKey("audioControl${control.name}"),
                  label: control.label,
                  value: e.has(control),
                  onChanged: (on) {
                    var controls = [
                      for (var c in AudioControl.values)
                        if (c == control ? on : e.has(c)) c,
                    ];
                    now(_fitted(e.copyWith(controls: controls)));
                  },
                ),
              if (e.controls.isEmpty)
                const CanvasHint(
                    "Nothing to press: the speaker is a picture, and the sound "
                    "plays by itself or from a button. A sound only ever started by "
                    "buttons can be hidden -- hidden is not drawn, and still plays."),
            ],
          ),
        ]),
    section(e, "icon",
        icon: Icons.volume_up_outlined,
        title: "Icon",
        summary: e.glyph.label,
        children: [
          CanvasMoreGroup(
            label: "Icon",
            remember: "audioIconMore",
            rule: false,
            tooltip: "Your own pictures for the icon",
            row: [
              CanvasDropdown<AudioGlyph>(
                key: const ValueKey("audioGlyph"),
                label: "Shape",
                value: e.glyph,
                width: 130,
                options: [for (var g in AudioGlyph.values) (g, g.label)],
                onChanged: (v) => now(e.copyWith(glyph: v)),
              ),
              CanvasColorButton(
                label: "Icon",
                color: e.iconColor,
                onChanged: (c) => now(e.copyWith(iconColor: c)),
              ),
              CanvasColorButton(
                label: "Playing",
                color: e.accent,
                onChanged: (c) => now(e.copyWith(accent: c)),
              ),
            ],
            more: [
              for (var (label, id, set) in [
                ("Icon", e.picture, (String v) => e.copyWith(picture: v)),
                (
                  "Paused",
                  e.pausedPicture,
                  (String v) => e.copyWith(pausedPicture: v)
                ),
                (
                  "Muted",
                  e.mutedPicture,
                  (String v) => e.copyWith(mutedPicture: v)
                ),
              ]) ...[
                CanvasReadout(
                    label: label,
                    value: id.isEmpty ? "Drawn" : "Picture",
                    width: 64),
                CanvasIconButton(
                  icon: Icons.add_photo_alternate_outlined,
                  tooltip: "Use a picture for the ${label.toLowerCase()} icon",
                  onPressed: () async {
                    var picked = await pickCanvasImage(context);
                    if (picked != null) now(set(picked));
                  },
                ),
                CanvasIconButton(
                  icon: Icons.photo_library_outlined,
                  tooltip: "Use a picture you have already added",
                  onPressed: () async {
                    var picked = await showRecentPictures(context);
                    if (picked != null) now(set(picked));
                  },
                ),
                if (id.isNotEmpty)
                  CanvasIconButton(
                    icon: Icons.hide_image_outlined,
                    tooltip: "Back to the drawn icon",
                    onPressed: () => now(set("")),
                  ),
                const CanvasLineBreak(),
              ],
              const CanvasHint(
                  "Paused and Muted fall back to Icon, so one picture is enough. "
                  "Three make an icon that changes with the sound."),
            ],
          ),
        ]),
    section(e, "box",
        icon: Icons.crop_square,
        title: "Box",
        summary: boxSummary(e.box),
        children: [
          boxGroup(e.box, (box) => write(e.copyWith(box: box)), begin, commit,
              remember: "audio", rule: false),
        ]),
    // How it comes in, loops and goes: the Chain's Motion view (the owner,
    // 2026-11-08), not a section here.
  ];
  if (!panel) return all;
  var [sound, placement, controls, icon, box] = all;
  // What it plays and how in Content, its placement and the reader's
  // buttons folds under it; the speaker's icon in Look, its box a fold.
  return [
    elementPanel(context, controller, e, write, begin, commit,
        quick: CanvasQuickStrip(key: const ValueKey("quickStrip"), children: [
          panelRow([
            cell(
                CanvasDropdown<MediaLoop>(
                  key: const ValueKey("quickAudioLoop"),
                  label: "Repeat",
                  value: clip.loop,
                  options: [for (var l in MediaLoop.values) (l, l.label)],
                  onChanged: (v) => clipNow(clip.copyWith(loop: v)),
                ),
                flex: 1,
                min: 104),
            cell(
                CanvasDropdown<AudioGlyph>(
                  key: const ValueKey("quickAudioGlyph"),
                  label: "Icon",
                  value: e.glyph,
                  options: [for (var g in AudioGlyph.values) (g, g.label)],
                  onChanged: (v) => now(e.copyWith(glyph: v)),
                ),
                flex: 1,
                min: 104),
          ]),
          const SizedBox(height: 8),
          panelRow([
            cell(
                CanvasStepper(
                  key: const ValueKey("quickAudioVolume"),
                  label: "Volume",
                  value: clip.volume.clamp(0.0, clip.timed ? 2.0 : 1.0) * 100,
                  min: 0,
                  max: clip.timed ? 200 : 100,
                  decimals: 0,
                  step: 5,
                  suffix: "%",
                  fill: true,
                  onChanged: (v) {
                    begin();
                    write(e.copyWith(clip: clip.copyWith(volume: v / 100)));
                  },
                  onCommit: commit,
                ),
                width: 132),
            // On the timeline, the clip says when it starts.
            if (!clip.timed)
              cell(
                CanvasToggle(
                  key: const ValueKey("quickAudioAutoplay"),
                  label: "Starts by itself",
                  value: clip.autoplay,
                  onChanged: (v) => clipNow(clip.copyWith(autoplay: v)),
                ),
                flex: 1,
                min: 120),
          ]),
        ]),
        contentOpen: true,
        bits: [
          PanelBit(PanelSection.content,
              summary: (sound as CanvasSection).summary,
              children: [...sectionContents(sound), placement, controls]),
          PanelBit(PanelSection.look,
              summary: e.glyph.label,
              children: [...sectionContents(icon), box]),
        ]),
  ];
}

/// _fitted is [e] made wide enough for the controls it has, or square again
/// when it has none beside the icon. Worked out from the layout's own
/// proportions (see audioParts) so a volume bar arrives at a usable width.
AudioElement _fitted(AudioElement e) {
  var pad = e.box.pad;
  var side = math.max(1.0, e.height - pad.top - pad.bottom);
  var across = side;
  if (e.has(AudioControl.mute)) across += side * 0.95;
  if (e.has(AudioControl.volume)) across += side * 3.25;
  var width = across + pad.left + pad.right;
  return e.withBase(width: width) as AudioElement;
}
