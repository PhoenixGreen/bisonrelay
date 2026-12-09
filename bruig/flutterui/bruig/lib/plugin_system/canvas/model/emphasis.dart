import 'dart:math' as math;
import 'dart:ui';

import 'package:bruig/components/paint_spec.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_cues.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_animation.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_loop.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_animation.dart'
    show TextAnimationScope;
import 'package:bruig/plugin_system/canvas/model/motion.dart';

// emphasis.dart is an element's emphasis: a short motion or flash played
// once, while it is on screen, to point at it -- a pulse on the word that
// names it, a glow as it is mentioned, a shake. Each is a clip of kind
// MotionKind.emphasis, placed on the timeline like any other (an element
// can have as many as it likes), its settings in the clip's inside
// ["emphasis"]. Most are a loop's single go (element_loop.dart), so every
// element can have one without its own code; Shake, Pop, Grow and Flash
// are emphasis only.
//
// A text sweep (EmphasisFamily.sweep) is a selector run across a text's
// letters, words or lines: each piece rises, swells, takes a colour, blurs
// or dims as it passes, or a highlighter is drawn behind it. Paced by the
// voice, it is on the word being said (spokenAlong): a caption lit word by
// word as it is heard.

/// EmphasisFamily is a kind of emphasis, as the Preset's first list has it.
enum EmphasisFamily {
  motion("Motion"),
  light("Light"),
  sweep("Text sweep");

  final String label;
  const EmphasisFamily(this.label);
}

enum EmphasisPreset {
  /// pulse swells and settles.
  pulse("Pulse", EmphasisFamily.motion, LoopPreset.pulse),

  /// pop jumps bigger, quickly, and drops back.
  pop("Pop", EmphasisFamily.motion),

  /// grow swells and stays grown, until the scene ends.
  grow("Grow and stay", EmphasisFamily.motion),

  /// shake shakes side to side, dying away.
  shake("Shake", EmphasisFamily.motion),

  heartbeat("Heartbeat", EmphasisFamily.motion, LoopPreset.heartbeat),

  /// bounce hops up once and lands, squashing as it does.
  bounce("Bounce", EmphasisFamily.motion),
  jelly("Jelly", EmphasisFamily.motion, LoopPreset.jelly),
  wiggle("Wiggle", EmphasisFamily.motion, LoopPreset.wiggle),
  spin("Spin", EmphasisFamily.motion, LoopPreset.spin),

  /// glow swells a glow round it and lets it fade.
  glow("Glow", EmphasisFamily.light, LoopPreset.glowPulse),

  /// flash washes it with its colour, at once, then fades back.
  flash("Flash", EmphasisFamily.light),

  shimmer("Shimmer", EmphasisFamily.light, LoopPreset.shimmer),
  sparkle("Sparkle", EmphasisFamily.light, LoopPreset.sparkle),

  /// trace runs a bright spark once round its outline.
  trace("Trace", EmphasisFamily.light, LoopPreset.trace),

  /// underline draws a line under its words, left to right, and keeps it:
  /// under each line in turn; under its box for anything but text.
  underline("Underline sweep", EmphasisFamily.light),

  /// colourTo turns it its colour, and keeps it so.
  colourTo("Colour to", EmphasisFamily.light),

  /// waveUp lifts each piece as the selector passes it, and sets it down.
  waveUp("Wave up", EmphasisFamily.sweep),

  /// swell grows each piece as the selector passes.
  swell("Swell across", EmphasisFamily.sweep),

  /// colourAcross washes each piece its colour as the selector passes.
  colourAcross("Colour across", EmphasisFamily.sweep),

  /// colourAlong turns each piece its colour as the selector reaches it,
  /// and keeps it so: a caption coloured as it is said.
  colourAlong("Colour as it goes", EmphasisFamily.sweep),

  /// fadeAcross dims each piece as the selector passes.
  fadeAcross("Dim across", EmphasisFamily.sweep),

  /// blurAcross blurs each piece as the selector passes.
  blurAcross("Blur across", EmphasisFamily.sweep),

  /// highlighter draws a marker behind each piece as the selector reaches
  /// it, and keeps it.
  highlighter("Highlighter", EmphasisFamily.sweep);

  final String label;
  final EmphasisFamily family;

  /// loop is the loop whose one go this is, null for one of its own.
  final LoopPreset? loop;
  const EmphasisPreset(this.label, this.family, [this.loop]);

  /// moves is whether it moves, turns or sizes the element (see
  /// Emphasis.poseAt), rather than drawing over it.
  bool get moves => family == EmphasisFamily.motion;

  /// holds is whether it stays as it ends, after its clip, until the scene
  /// ends (a grown size, an underline, a colour); the rest end where they
  /// began.
  bool get holds =>
      this == grow ||
      this == underline ||
      this == colourTo ||
      this == colourAlong ||
      this == highlighter;

  /// sweeps is whether it runs across the pieces of a text (see
  /// EmphasisFamily.sweep); anything else takes it as one piece.
  bool get sweeps => family == EmphasisFamily.sweep;

  /// coloured is whether its colour shows.
  bool get coloured => switch (this) {
        glow ||
        flash ||
        shimmer ||
        sparkle ||
        trace ||
        underline ||
        colourTo ||
        colourAcross ||
        colourAlong ||
        highlighter =>
          true,
        _ => false,
      };

  static EmphasisPreset fromName(Object? name) =>
      values.firstWhere((p) => p.name == name, orElse: () => pulse);

  static List<EmphasisPreset> inFamily(EmphasisFamily family) => [
        for (var p in values)
          if (p.family == family) p
      ];
}

/// Emphasis is one emphasis clip's settings.
class Emphasis {
  final EmphasisPreset preset;

  /// strength is how much: 1 as the preset is, 2 twice.
  final double strength;
  final ChartEase ease;

  /// colour is what a light one draws with.
  final PaintSpec colour;

  /// unit is what a sweep runs across: letters, words or lines.
  final TextAnimationScope unit;

  /// width is how many pieces a sweep's selector covers at once.
  final double width;

  /// voice paces a sweep by the words said in its time (spokenAlong),
  /// rather than evenly across it.
  final bool voice;

  const Emphasis({
    this.preset = EmphasisPreset.pulse,
    this.strength = 1,
    this.ease = ChartEase.linear,
    this.colour = const PaintSpec(Color(0xFFFFFFFF)),
    this.unit = TextAnimationScope.word,
    this.width = 1,
    this.voice = false,
  });

  static const _defaults = Emphasis();

  Emphasis copyWith(
          {EmphasisPreset? preset,
          double? strength,
          ChartEase? ease,
          PaintSpec? colour,
          TextAnimationScope? unit,
          double? width,
          bool? voice}) =>
      Emphasis(
        preset: preset ?? this.preset,
        strength: strength ?? this.strength,
        ease: ease ?? this.ease,
        colour: colour ?? this.colour,
        unit: unit ?? this.unit,
        width: width ?? this.width,
        voice: voice ?? this.voice,
      );

  /// sweepAt is where a sweep's selector is [p] of the way through (0 to
  /// 1), over [n] pieces, in pieces: its middle runs from a width before
  /// the first to a width past the last. [spoken] (see spokenAlong) puts it
  /// on the piece being said instead: one that holds fills it as it is
  /// said; any other stays on it, whole, until the next is.
  double sweepAt(double p, int n, {double? spoken}) {
    var w = math.max(0.05, width);
    if (spoken != null) {
      var k = spoken.floorToDouble();
      // A held one's word k is (at - k) / w + 0.5 filled: as it is said.
      return preset.holds ? k + (spoken - k - 0.5) * w : k;
    }
    return -w + p * (math.max(0, n - 1) + 2 * w);
  }

  /// sweepWeight is how much piece [i] is swept with the selector at [at]:
  /// 1 under its middle, easing to 0 a width away; one that holds stays
  /// at 1 once passed.
  double sweepWeight(int i, double at) {
    var w = math.max(0.05, width);
    if (preset.holds) return ((at - i) / w + 0.5).clamp(0.0, 1.0);
    var d = (i - at).abs() / w;
    if (d >= 1) return 0;
    return 0.5 + 0.5 * math.cos(math.pi * d);
  }

  /// asLoop is the loop whose single go it plays, where it is one.
  ElementLoop? get asLoop => switch (preset.loop) {
        var l? => ElementLoop(preset: l, strength: strength, colour: colour),
        null => null,
      };

  /// poseAt is how it moves, turns and sizes the element [p] of the way
  /// through (0 to 1), or null for a light one.
  LoopPose? poseAt(double p) {
    if (!preset.moves) return null;
    var s = strength;
    switch (preset) {
      case EmphasisPreset.pop:
        // Up fast to its peak, a third in; back, a touch under, and settled.
        var up = p < 0.3
            ? math.sin(math.pi / 2 * p / 0.3)
            : math.cos(math.pi * (p - 0.3) / 0.7) * (1 - p) * 1.1;
        var k = 1 + up * 0.2 * s;
        return LoopPose(sx: k, sy: k);
      case EmphasisPreset.grow:
        var k = 1 + p * 0.15 * s;
        return LoopPose(sx: k, sy: k);
      case EmphasisPreset.bounce:
        // A loop's bounce starts and ends squashed, landing; one hop is in
        // the air for four fifths, then squashes and settles.
        if (p < 0.8) {
          var up = math.sin(math.pi * p / 0.8);
          return LoopPose(
              dy: -up * 0.18 * s,
              sy: 1 + up * 0.04 * s,
              pivot: const Offset(0.5, 1));
        }
        var land = math.sin(math.pi * (p - 0.8) / 0.2) * 0.12 * s;
        return LoopPose(
            sx: 1 + land, sy: 1 - land, pivot: const Offset(0.5, 1));
      case EmphasisPreset.shake:
        return LoopPose(
            dx: math.sin(2 * math.pi * 4 * p) * 0.035 * s * (1 - p));
      default:
        return switch (preset.loop) {
          var l? => loopMotion(l, p, s),
          null => null,
        };
    }
  }

  Map<String, dynamic> toJson() => {
        "preset": preset.name,
        if (strength != _defaults.strength) "strength": strength,
        if (ease != _defaults.ease) "ease": ease.name,
        if (colour != _defaults.colour) "colour": colour.toJson(),
        if (unit != _defaults.unit) "unit": unit.name,
        if (width != _defaults.width) "width": width,
        if (voice) "voice": true,
      };

  factory Emphasis.fromJson(Object? json) {
    if (json is! Map) return const Emphasis();
    return Emphasis(
      preset: EmphasisPreset.fromName(json["preset"]),
      strength: jsonDouble(json["strength"], 1).clamp(0.0, 5.0),
      ease: json["ease"] == null
          ? ChartEase.linear
          : ChartEase.fromName(jsonStr(json["ease"])),
      colour: json["colour"] == null
          ? const PaintSpec(Color(0xFFFFFFFF))
          : PaintSpec.fromJson(json["colour"], const Color(0xFFFFFFFF)),
      unit: TextAnimationScope.values.firstWhere(
          (u) => u.name == json["unit"] && u != TextAnimationScope.block,
          orElse: () => TextAnimationScope.word),
      width: jsonDouble(json["width"], 1).clamp(0.05, 50.0),
      voice: json["voice"] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Emphasis &&
      other.preset == preset &&
      other.strength == strength &&
      other.ease == ease &&
      other.colour == colour &&
      other.unit == unit &&
      other.width == width &&
      other.voice == voice;

  @override
  int get hashCode =>
      Object.hash(preset, strength, ease, colour, unit, width, voice);
}

/// emphasisOf is [clip]'s emphasis, or null for a clip of another kind.
Emphasis? emphasisOf(MotionClip clip) => clip.kind == MotionKind.emphasis
    ? Emphasis.fromJson(clip.inside["emphasis"])
    : null;

/// withEmphasis is [clip] made [em]: an emphasis clip, with no keys.
MotionClip withEmphasis(MotionClip clip, Emphasis em) => clip.copyWith(
      kind: MotionKind.emphasis,
      keys: const {},
      preset: "",
      edited: false,
      loop: false,
      inside: {
        for (var MapEntry(:key, :value) in clip.inside.entries)
          if (key != "own") key: value,
        "emphasis": em.toJson(),
      },
    );

/// emphasesAt are [e]'s emphases playing on [frame], at [rate] frames a
/// second, each with how far through it is (eased, 0 to 1), earliest
/// first; one that holds (EmphasisPreset.holds) stays, at 1, once over.
///
/// [times] is where the scene's clips play, pins followed (MotionTimes):
/// one pinned to a word or marker plays there. Without them, where each is
/// placed.
List<(Emphasis, double)> emphasesAt(CanvasElement e, num frame, int rate,
        {MotionTimes? times}) =>
    [
      for (var (em, t, _, _) in emphasisSpansAt(e, frame, rate, times: times))
        (em, t)
    ];

/// emphasisSpansAt are as emphasesAt, each with where it plays in frames:
/// its start and length.
List<(Emphasis, double, double, double)> emphasisSpansAt(
    CanvasElement e, num frame, int rate,
    {MotionTimes? times}) {
  var m = e.base.motion;
  if (m.placed.isEmpty) return const [];
  var r = math.max(1, rate);
  var out = <(Emphasis, double, double, double)>[];
  for (var p in m.placed) {
    var c = m.clip(p.clip);
    if (c == null || c.kind != MotionKind.emphasis) continue;
    var em = Emphasis.fromJson(c.inside["emphasis"]);
    var span = times?.span(p.id);
    var start = (span?.start ?? p.start) * r;
    var length = math.max(1.0, (span?.length ?? p.length ?? c.span) * r);
    var t = (frame - start) / length;
    if (t < 0 || (t >= 1 && !em.preset.holds)) continue;
    out.add(
        (em, em.ease.apply(t.clamp(0.0, 1.0)).clamp(0.0, 1.0), start, length));
  }
  if (out.isEmpty) return const [];
  out.sort((a, b) => a.$3.compareTo(b.$3));
  return out;
}

/// spokenAlong is where in [words] (frames of the whole run, as
/// CanvasDocument.words) the voice is at [frame], counted in the words
/// said from [from] for [length] frames: 2.5 is half way through the
/// third, and it stays short of 3 until the fourth starts; -1 before the
/// first. Null where none is said in that time.
double? spokenAlong(List<SpokenWord> words, num frame, num from, num length) {
  var said = [
    for (var w in words)
      if (w.frame >= from && w.frame < from + length) w
  ]..sort((a, b) => a.frame.compareTo(b.frame));
  if (said.isEmpty) return null;
  var at = -1.0;
  for (var (i, w) in said.indexed) {
    if (frame < w.frame) break;
    var long = math.max(1, w.end - w.frame);
    at = i + math.min(0.999, (frame - w.frame) / long);
  }
  return at;
}

/// joinPoses is [a] then [b]: moves added, turns added, sizes and fades
/// multiplied, about [b]'s pivot where it turns or sizes, else [a]'s.
LoopPose joinPoses(LoopPose? a, LoopPose b) {
  if (a == null) return b;
  var bSizes = b.turn != 0 || b.sx != 1 || b.sy != 1;
  return LoopPose(
    dx: a.dx + b.dx,
    dy: a.dy + b.dy,
    turn: a.turn + b.turn,
    sx: a.sx * b.sx,
    sy: a.sy * b.sy,
    opacity: a.opacity * b.opacity,
    pivot: bSizes ? b.pivot : a.pivot,
  );
}

/// emphasisPoseAt is how [e]'s moving emphases on [frame] move it, joined,
/// or null where none does.
LoopPose? emphasisPoseAt(CanvasElement e, num frame, int rate,
    {MotionTimes? times}) {
  LoopPose? out;
  for (var (em, t) in emphasesAt(e, frame, rate, times: times)) {
    if (em.poseAt(t) case var pose?) out = joinPoses(out, pose);
  }
  return out;
}
