import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/export/video_export.dart'
    show ffmpegPath;
import 'package:bruig/plugin_system/canvas/export/mix_render.dart';
import 'package:bruig/plugin_system/canvas/media/ffmpeg_video.dart';
import 'package:bruig/plugin_system/canvas/model/audio_tools.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/audio_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/video_element.dart';
import 'package:bruig/plugin_system/canvas/model/media_clip.dart';
import 'package:bruig/plugin_system/canvas/model/mix.dart';
import 'package:bruig/plugin_system/canvas/model/surround.dart';
import 'package:bruig/plugin_system/canvas/render/sound_placement.dart';
import 'package:bruig/plugin_system/canvas/render/video_painter.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_media.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;

// export_media.dart is the media on the timeline, for an export: the frame
// each video shows on each frame of the run, and the sound to put under it.
// An export has no sound-card clock, so it asks MediaClip.momentAt where each
// clip is and decodes, one reader per video, read forward with the export.
// Only timed media is here (see _timed): audio a reader presses is silent.

/// ExportSound is one stretch of one file in the finished sound: where it
/// starts in the export, which part of the file, and how it fades.
class ExportSound {
  final String path;

  /// at is seconds into the export; from and length are the part of the file.
  final double at;
  final double from;
  final double length;
  final double fadeIn;
  final double fadeOut;
  final double volume;

  /// mix is the channel strip it plays through, and channel its key: a
  /// channel's stretches are summed, then through the strip once, as in
  /// the editor. Empty for a stretch with its own strip.
  final ChannelMix mix;
  final String channel;

  /// envelope is the stretch's volume envelope (its channel's ducking), in
  /// seconds from the start of this stretch.
  final List<GainPoint> envelope;

  /// place is where a placed sound is heard from over the export: each
  /// (seconds into the export, where), in order. See SoundPlacement.
  final List<(double, Heard)> place;

  /// inScene is whether it is a transition's sound, heard through the Scenes
  /// strip (sceneBuses), not straight to the master.
  final bool inScene;

  /// clock is the seconds into the export its channel's timeline counts from
  /// (its scene's start), for the channel's automation lanes.
  final double clock;

  const ExportSound({
    this.inScene = false,
    this.clock = 0,
    this.place = const [],
    required this.path,
    required this.at,
    required this.from,
    required this.length,
    this.fadeIn = 0,
    this.fadeOut = 0,
    this.volume = 1,
    this.mix = const ChannelMix(),
    this.channel = "",
    this.envelope = const [],
  });
}

/// _Placed is one piece of timed media as it sits in the run.
class _Placed {
  final CanvasElement element;

  /// start is the run frame its timeline counts from (its scene's first, or
  /// nought on the master); until the frame after its last seen or heard.
  final int start;
  final int until;

  FrameReader? reader;
  int readerIndex = -1;
  double readFrom = -1;
  VideoFrame? current;
  VideoFrame? pending;
  bool ended = false;

  /// scene is the scene it is in, or null for one on the master or a
  /// transition: where a placed sound finds its stage.
  final int? scene;

  /// inScene is whether it is heard through the Scenes strip.
  final bool inScene;

  _Placed(this.element, this.start, this.until,
      [this.scene, this.inScene = false]);

  /// clip is the element's clip as the export plays it: a video off the
  /// timeline plays from the start of its scene.
  MediaClip get clip => switch (element) {
        VideoElement v when !v.clip.timed => v.clip.copyWith(at: 0),
        VideoElement v => v.clip,
        AudioElement a => a.clip,
        _ => const MediaClip(),
      };

  void close() {
    reader?.close();
    reader = null;
    current?.image.dispose();
    current = null;
    pending?.image.dispose();
    pending = null;
  }
}

/// _timed is whether [e] plays in an export. A video off the timeline
/// starts with its scene: a film has no viewer to press play.
bool _timed(CanvasElement e) => switch (e) {
      VideoElement v => !v.isLink && !v.clip.isEmpty,
      AudioElement a => a.clip.timed && !a.clip.isEmpty,
      _ => false,
    };

/// ExportMedia is the timed media of one export run: see the file comment.
class ExportMedia {
  final CanvasDocument document;
  final FrameSource frames;
  final Future<String?> Function(MediaKind kind, String id) locate;

  /// scale is the export's own multiplier, so a video is decoded at the size
  /// it will be drawn in the file.
  final double scale;
  final List<_Placed> _placed;

  ExportMedia._(
      this.document, this.frames, this.locate, this.scale, this._placed);

  /// of is the timed media in [document], or null where there is none, so an
  /// export with nothing on its timeline costs nothing extra.
  static ExportMedia? of(
    CanvasDocument document, {
    double scale = 1,
    FrameSource? frames,
    Future<String?> Function(MediaKind kind, String id)? locate,
  }) {
    var placed = <_Placed>[];
    var scenes = document.allScenes;
    var run = math.max(1, document.playFrames);
    var master = document.masterScene;

    for (var i = 0; i < scenes.length; i++) {
      var from = document.hasScenes ? document.startOfScene(i) : 0;
      var until = math.min(run, from + scenes[i].frames);
      for (var e in scenes[i].elements) {
        if (_timed(e)) placed.add(_Placed(e, from, until, i));
      }
      // A scene's backdrop is its own, unless the master's covers it, which
      // is placed once, below, against the whole run.
      if (master?.sharedBackground == null) {
        for (var e in document.backgroundOf(i).media) {
          if (_timed(e)) placed.add(_Placed(e, from, until));
        }
      }
    }
    if (master != null) {
      for (var e in [...master.elements, ...?master.sharedBackground?.media]) {
        if (_timed(e)) placed.add(_Placed(e, 0, run));
      }
    }
    // What the transitions carry (CanvasDocument.transitionSounds): the
    // Scenes strip's, the only sounds heard through it.
    for (var e in document.transitionSounds) {
      placed.add(_Placed(e, 0, run, null, true));
    }
    if (placed.isEmpty) return null;
    return ExportMedia._(
        document,
        frames ?? FfmpegFrames(ffmpegPath),
        locate ?? (kind, id) => CanvasMedia.existingPath(kind, id),
        scale,
        placed);
  }

  double get _rate =>
      (document.frameRate <= 0 ? 1 : document.frameRate).toDouble();

  ClipMoment? _momentAt(_Placed p, int frame) {
    if (frame < p.start || frame >= p.until) return null;
    return p.clip.momentAt((frame - p.start - p.clip.at) / _rate);
  }

  /// at decodes the frames run frame [frame] needs, for the renderer. Ask in
  /// order: out of order it reopens each reader, which is slow.
  Future<VideoShow Function(VideoElement)> at(int frame) async {
    var shows = <String, VideoShow>{};
    for (var p in _placed) {
      var e = p.element;
      if (e is! VideoElement) continue;
      // Past its last frame, its decoder goes, or a run of scenes with a
      // video in each would hold every one open by the end.
      if (frame >= p.until) {
        p.close();
        continue;
      }
      if (frame < p.start) continue;
      var moment = _momentAt(p, frame);
      if (moment == null) {
        // A video off the timeline stays on its last frame once it has played,
        // as on the page; one on the timeline has been cut out.
        shows[e.id] = e.clip.timed
            ? const VideoShow(hidden: true)
            : VideoShow(
                controls: false,
                frame: p.current?.image,
                poster: e.clip.playlist.last.posterId);
        continue;
      }
      await _frameAt(p, moment);
      var source = e.clip.playlist[moment.index];
      shows[e.id] = VideoShow(
        playing: true,
        muted: e.clip.muted,
        volume: e.clip.volume,
        position: moment.time,
        start: source.start,
        end: source.endOr(source.length),
        frame: p.current?.image,
        poster: source.posterId,
        opacity: moment.gain,
        controls: false,
      );
    }
    return (e) => shows[e.id] ?? VideoShow.idle(e);
  }

  Future<void> _frameAt(_Placed p, ClipMoment moment) async {
    var e = p.element as VideoElement;
    var source = e.clip.playlist[moment.index];
    var step = 1 / _rate;
    var behind = p.current != null && moment.time < p.current!.time - step / 2;
    var jumped = p.current != null && moment.time > p.current!.time + 1.0;
    if (p.reader == null || p.readerIndex != moment.index || behind || jumped) {
      p.close();
      p.ended = false;
      var path = await locate(MediaKind.video, source.assetId);
      if (path == null) return;
      var (w, h) = decodeSize(
          ui.Size(source.width.toDouble(), source.height.toDouble()),
          ui.Size(e.width * scale, e.height * scale),
          maxWidth: 1920);
      p.reader = await frames.open(path,
          from: moment.time, width: w, height: h, fps: _rate);
      p.readerIndex = moment.index;
      p.readFrom = moment.time;
    }
    var reader = p.reader;
    if (reader == null) return;
    // Forward to the last frame due by now: the export's frames and the
    // file's are at the same rate, so this is usually exactly one.
    while (!p.ended) {
      var next = p.pending ?? await reader.next();
      p.pending = null;
      if (next == null) {
        p.ended = true;
        break;
      }
      if (p.current != null && next.time > moment.time + step / 2) {
        p.pending = next;
        break;
      }
      p.current?.image.dispose();
      p.current = next;
      if (next.time >= moment.time - step / 2) break;
    }
  }

  /// sounds is every stretch of sound the export carries, placed.
  Future<List<ExportSound>> sounds() async {
    var out = <ExportSound>[];
    var total = document.playFrames / _rate;
    var ducks = await _duckEnvelopes();
    // A muted channel a vocoder, a gate or a compressor listens to is still
    // carried: unheard itself, it is heard through them.
    var carriers = {
      for (var p in _placed) ...p.clip.mix.sidechains,
      for (var r in document.returns) ...[
        for (var d in r.devices)
          if (d.sidechain case var c?) c,
        ...r.mix.sidechains,
      ],
    };
    for (var p in _placed) {
      var clip = p.clip;
      if (clip.muted || clip.volume <= 0) continue;
      // A video at a speed of its own plays without its sound.
      if (p.element is VideoElement && clip.silentAtSpeed) continue;
      if (clip.mix.mute && !carriers.contains(_channelOf(p.element, clip))) {
        continue;
      }
      var begins = (p.start + clip.at) / _rate;
      var limit = math.min(p.until / _rate, total) - begins;
      if (limit <= 0) continue;
      var run = clip.runLength;
      if (run <= 0) continue;
      var place = _placeOf(p, clip, begins, limit);

      var t = 0.0;
      // Bounded, for a loop of something a sliver long.
      var repeats = 0;
      while (t < limit && repeats++ < 10000) {
        for (var source in clip.playlist) {
          var span = source.span;
          if (span <= 0 || t >= limit) continue;
          var file = switch (p.element) {
            VideoElement _ => source.soundId,
            _ => source.assetId,
          };
          // Begun before the run -- a master sound under a range of scenes
          // from later on (CanvasDocument.scenesFrom) -- what fell before it
          // is left out, and the rest starts at once.
          var skip = math.max(0.0, -(begins + t));
          if (file.isNotEmpty && skip < math.min(span, limit - t)) {
            var path = await locate(MediaKind.audio, file);
            if (path != null) {
              var length = math.min(span, limit - t) - skip;
              var at = begins + t + skip;
              out.add(ExportSound(
                path: path,
                at: at,
                from: source.start + skip,
                length: length,
                // Cut into, it comes in over a hundredth of a second rather
                // than with a click; its own fade belongs to the file's start.
                fadeIn: skip > 0 ? 0.01 : clip.fadeIn,
                // Cut short by the end of the scene, it stops rather than
                // fading: the fade belongs to the end of the file.
                fadeOut: length + skip < span ? 0 : clip.fadeOut,
                volume: clip.volume,
                // Its LFOs set to Sync at the tempo's rate.
                mix: clip.mix
                    .copyWith(devices: document.synced(clip.mix.devices)),
                channel:
                    clip.channel.isNotEmpty ? clip.channel : p.element.id,
                clock: p.start / _rate,
                inScene: p.inScene,
                place: place,
                // The run's ducking, from where this stretch starts.
                envelope: [
                  for (var g in ducks[_channelOf(p.element, clip)] ??
                      const <GainPoint>[])
                    GainPoint(g.time - at, g.gain),
                ],
              ));
            }
          }
          t += span;
        }
        if (clip.loop == MediaLoop.none) break;
      }
    }
    return out;
  }

  /// _placeOf is where [p]'s sound is heard from, frame by frame, from
  /// [begins] for [limit] seconds (changes only); empty if not placed.
  List<(double, Heard)> _placeOf(
      _Placed p, MediaClip clip, double begins, double limit) {
    if (clip.place.isOff) return const [];
    var doc = p.scene == null ? document : document.goToScene(p.scene!);
    var out = <(double, Heard)>[];
    var first = (begins * _rate).floor();
    var last = ((begins + limit) * _rate).ceil();
    for (var f = first; f <= last; f++) {
      var h = heardAt(doc, p.element, clip.place, f - p.start);
      if (h == null) continue;
      if (out.isNotEmpty) {
        var was = out.last.$2;
        if ((wrapAngle(h.angle - was.angle)).abs() < 0.5 &&
            (h.gain - was.gain).abs() < 0.005) {
          continue;
        }
      }
      out.add((f / _rate, h));
    }
    return out;
  }

  /// _channelOf is the channel a sound is on: its own, untagged.
  static String _channelOf(CanvasElement e, MediaClip clip) =>
      clip.channel.isNotEmpty ? clip.channel : e.id;

  /// _duckEnvelopes is the run's ducking (see duckEnvelopes), the ducking
  /// channels' shapes read from their files by ffmpeg, as the editor does.
  Future<Map<String, List<GainPoint>>> _duckEnvelopes() async {
    var wanted = {
      for (var s in timedSounds(document))
        if (s.clip.mix.duck.on)
          for (var source in s.clip.playlist) source.assetId,
    };
    if (wanted.isEmpty) return const {};
    var ffmpeg = await ffmpegPath();
    if (ffmpeg == null) return const {};
    var peaks = <String, Float32List>{};
    for (var id in wanted) {
      var file = await locate(MediaKind.audio, id);
      if (file == null) continue;
      if (await filePeaks(ffmpeg, file) case var p?) peaks[id] = p;
    }
    return duckEnvelopes(document, (id) => peaks[id]);
  }

  void dispose() {
    for (var p in _placed) {
      p.close();
    }
  }
}

/// SceneBus is the Scenes strip over the seconds of the run it plays for.
typedef SceneBus = ({double from, double until, ChannelMix bus});

/// sceneBuses is the Scenes strip (CanvasDocument.scenesBus) over the whole
/// of [document]'s run, for the transitions' sounds heard through it (see
/// ExportSound.inScene): one strip, as the editor plays it.
List<SceneBus> sceneBuses(CanvasDocument document) {
  var rate = (document.frameRate <= 0 ? 1 : document.frameRate).toDouble();
  var bus = document.scenesBus;
  return [
    (
      from: 0,
      until: math.max(1, document.playFrames) / rate,
      bus: bus.copyWith(devices: document.synced(bus.devices)),
    ),
  ];
}

/// renderSoundtrack is [document]'s mixed timeline sound as AAC, exactly
/// the timeline's length, for a layered book page; null where silent or
/// without ffmpeg.
Future<Uint8List?> renderSoundtrack(CanvasDocument document,
    {Future<String?> Function(MediaKind kind, String id)? locate}) async {
  var ffmpeg = await ffmpegPath();
  if (ffmpeg == null) return null;
  var media = ExportMedia.of(document, locate: locate);
  if (media == null) return null;
  Directory? work;
  try {
    var sounds = await media.sounds();
    if (sounds.isEmpty) return null;
    var seconds = document.playFrames /
        (document.frameRate <= 0 ? 1 : document.frameRate);
    work = await Directory.systemTemp.createTemp("canvas-soundtrack");
    var mixed = path.join(work.path, "mix.wav");
    // A book's player is a browser's: two speakers, folded down.
    if (!await renderMixWav(sounds, document.syncedMaster,
        seconds: seconds,
        ffmpeg: ffmpeg,
        out: mixed,
        returns: document.syncedReturns,
        scenes: sceneBuses(document),
        speakers: document.audio.speakers,
        fold: true)) {
      return null;
    }
    var out = path.join(work.path, "sound.m4a");
    var run = await Process.run(ffmpeg, [
      "-hide_banner", "-loglevel", "error", "-y", //
      "-i", mixed,
      "-t", seconds.toStringAsFixed(3),
      "-c:a", "aac", "-b:a", "192k",
      "-movflags", "+faststart",
      out,
    ]);
    if (run.exitCode != 0 || !await File(out).exists()) {
      debugPrint("Unable to render the soundtrack: ${run.stderr}");
      return null;
    }
    return await File(out).readAsBytes();
  } catch (exception) {
    debugPrint("Unable to render the soundtrack: $exception");
    return null;
  } finally {
    media.dispose();
    try {
      await work?.delete(recursive: true);
    } catch (_) {}
  }
}

/// Loudness is what a mix measured, the way broadcast measures it: EBU R128
/// integrated loudness, loudness range and true peak.
class Loudness {
  final double integrated;
  final double range;
  final double truePeak;
  const Loudness(this.integrated, this.range, this.truePeak);
}

/// parseLoudness reads the summary ffmpeg's ebur128 filter prints at the end.
@visibleForTesting
Loudness? parseLoudness(String report) {
  var at = report.lastIndexOf("Summary:");
  if (at < 0) return null;
  var summary = report.substring(at);
  double? read(String label) {
    var m = RegExp("$label:\\s+(-?[\\d.]+|-inf)").firstMatch(summary);
    var v = m?.group(1);
    if (v == null) return null;
    return v == "-inf" ? double.negativeInfinity : double.tryParse(v);
  }

  var integrated = read("I");
  var range = read("LRA");
  var peak = read("Peak");
  if (integrated == null) return null;
  return Loudness(integrated, range ?? 0, peak ?? double.negativeInfinity);
}

/// measureMix renders [document]'s timeline sound through its mix, as an
/// export would, and measures it with ffmpeg's loudness meter.
Future<Loudness?> measureMix(CanvasDocument document,
    {Future<String?> Function(MediaKind kind, String id)? locate}) async {
  var ffmpeg = await ffmpegPath();
  if (ffmpeg == null) return null;
  var media = ExportMedia.of(document, locate: locate);
  if (media == null) return null;
  Directory? work;
  try {
    var sounds = await media.sounds();
    if (sounds.isEmpty) return null;
    var seconds = document.playFrames /
        (document.frameRate <= 0 ? 1 : document.frameRate);
    work = await Directory.systemTemp.createTemp("canvas-measure");
    var mixed = path.join(work.path, "mix.wav");
    if (!await renderMixWav(sounds, document.syncedMaster,
        seconds: seconds,
        ffmpeg: ffmpeg,
        out: mixed,
        returns: document.syncedReturns,
        scenes: sceneBuses(document),
        // Every speaker: ffmpeg's meter weights them as BS.1770 says.
        speakers: document.audio.speakers)) {
      return null;
    }
    var run = await Process.run(ffmpeg, [
      "-hide_banner", "-nostats", //
      "-i", mixed,
      "-filter_complex", "ebur128=peak=true",
      "-f", "null", "-",
    ]);
    return parseLoudness(run.stderr.toString());
  } catch (exception) {
    debugPrint("Unable to measure the mix: $exception");
    return null;
  } finally {
    media.dispose();
    if (work != null) await work.delete(recursive: true).catchError((_) => work!);
  }
}
