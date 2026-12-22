import 'dart:math' as math;

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/media_clip.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:flutter/material.dart';

// media_timeline_settings.dart puts a video or sound on the timeline: a
// timed clip plays and scrubs with the playhead and is exported. See
// MediaClip.timed.

/// timelineControls is the switch, the start frame and, where the clip runs
/// past the timeline's end, a button making room. [key] prefixes the keys.
List<Widget> timelineControls(
  CanvasController controller,
  MediaClip clip, {
  required String key,
  required void Function(MediaClip) now,
  required void Function(MediaClip) write,
  required VoidCallback commit,
}) {
  var document = controller.document;
  var rate = document.frameRate <= 0 ? 1 : document.frameRate;
  var lasts = (clip.runLength * rate).ceil();
  var ends = clip.at + lasts;
  // The master's timeline is the whole run, its length its scenes'; it
  // cannot be lengthened here.
  var short = !document.editingMaster &&
      clip.loop == MediaLoop.none &&
      ends > document.frames &&
      lasts > 0;

  return [
    CanvasToggle(
      key: ValueKey("${key}Timed"),
      label: "On the timeline",
      value: clip.timed,
      onChanged: (v) => now(clip.copyWith(timed: v)),
    ),
    if (clip.timed) ...[
      CanvasNumberField(
        key: ValueKey("${key}At"),
        label: "From frame",
        // One-based on screen, as the timeline's own frame field.
        value: (clip.at + 1).toDouble(),
        min: 1,
        max: maxFrameCount.toDouble() * 100,
        width: 68,
        onChanged: (v) => write(clip.copyWith(at: math.max(0, v.round() - 1))),
        onCommit: commit,
      ),
      if (short)
        CanvasIconButton(
          key: ValueKey("${key}Fit"),
          icon: Icons.unfold_more_double,
          tooltip: "It runs to frame $ends and the timeline stops at "
              "${document.frames}. Make the timeline long enough for it.",
          onPressed: () {
            controller.beginInteraction();
            controller.apply(controller.document
                .copyWith(frames: math.min(ends, maxFrameCount)));
            controller.endInteraction();
          },
        ),
      const CanvasHint(
          "On the timeline it plays with the playhead from this frame: "
          "scrubbed with it, held when it stops, and put into an exported "
          "video with its sound. Nothing on it is pressed, and it is not "
          "there before it starts or after it ends. Move it and trim it on "
          "the Channels strip."),
    ],
  ];
}

/// playlistRows is a line per file of [clip]'s playlist: its name, the part
/// that plays and its place in the list. More than one file is a playlist.
/// [key] prefixes the keys; [noun] names a file that has no name.
List<Widget> playlistRows(
  MediaClip clip, {
  required String key,
  required String noun,
  required void Function(MediaClip) now,
  required void Function(MediaClip) write,
  required VoidCallback commit,
}) {
  var list = clip.playlist;
  void setSource(int i, MediaSource next) {
    var sources = [...list];
    sources[i] = next;
    write(clip.copyWith(playlist: sources));
  }

  void move(int i, int by) {
    var j = i + by;
    if (j < 0 || j >= list.length) return;
    var sources = [...list];
    sources.insert(j, sources.removeAt(i));
    now(clip.copyWith(playlist: sources));
  }

  return [
    for (var (i, source) in list.indexed) ...[
      const CanvasLineBreak(),
      CanvasChip(
        label: source.name.isEmpty ? "$noun ${i + 1}" : source.name,
        onRemove: () => now(clip.copyWith(playlist: [...list]..removeAt(i))),
      ),
      CanvasNumberField(
        key: ValueKey("${key}Start$i"),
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
        key: ValueKey("${key}End$i"),
        label: "End",
        // Nought is "to the end", shown as the end where the length is
        // known: 0 beside a start of 10 reads as a backwards range.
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
  ];
}
