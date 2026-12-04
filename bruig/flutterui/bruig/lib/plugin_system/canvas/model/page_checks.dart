import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart' show elementKeyedSpan;
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
import 'package:bruig/plugin_system/canvas/model/lip_sync.dart';

// page_checks.dart is what a task card's "done on the page" step asks of the
// page, in plain words -- a lesson that knows when its reader has done it:
// "frames 3", "mouth", "lipsync". Each word asks something of a sprite on the
// page; a step is met when one sprite meets every word it lists.
//
//   sprite            a sprite on the page
//   named             given a name of its own (not "Sprite")
//   frames N          N frames or more
//   facing            frames for more than one way it faces
//   animations N      N animations or more
//   animation NAME    an animation called NAME (any case)
//   walk              an animation with "walk" in its name, 2 frames or more
//   blink             an animation with a blink frame
//   mouth             a mouth part with 5 of its shapes or more
//   placed            its mouth placed on the face
//   eyes              an eyes part with 3 of its looks or more
//   side              its mouth or eyes drawn from the side too
//   parts N           N parts (layers) or more
//   poses N           N poses (cues) or more, on it or its parts
//   voice             a voice: a Speech device on its channel, or kept
//   lipsync           4 mouths or more on its lip sync
//   moves             movement: keyed, or a motion clip
//   cast              in the Cast: a linked copy of a member, or one
//   kept              kept for other canvases (in the Cast's characters)
//
// Words are joined with commas: "frames 3, facing".

/// PageFacts is what a check can ask that the page alone does not say:
/// whether sprite [e] has a Speech device on its own channel, and whether a
/// character is kept by [e]'s name.
typedef PageFacts = ({bool Function(SpriteElement e) speaks, bool Function(String name) kept});

/// pageWords are a step's words: each a word and its number or name.
List<(String, String)> pageWords(String steps) => [
      for (var part in steps.split(","))
        if (part.trim().isNotEmpty)
          () {
            var words = part.trim().split(RegExp(r"\s+"));
            return (words.first.toLowerCase(), words.skip(1).join(" "));
          }(),
    ];

/// knownPageWords are the words a check understands.
const knownPageWords = {
  "sprite", "named", "frames", "facing", "animations", "animation", "walk", "blink", "mouth", "placed",
  "parts", "poses", "voice", "lipsync", "moves", "cast", "kept", "eyes", "side",
};

/// pageCheckMet is whether [steps] are met on a page of [elements].
bool pageCheckMet(String steps, Iterable<CanvasElement> elements, PageFacts facts) {
  var words = pageWords(steps);
  if (words.isEmpty) return false;
  for (var e in elements.whereType<SpriteElement>()) {
    if (words.every((w) => _met(w.$1, w.$2, e, facts))) return true;
  }
  return false;
}

bool _met(String word, String arg, SpriteElement e, PageFacts facts) {
  int n(int fallback) => int.tryParse(arg) ?? fallback;
  var mouth = e.mouthLayer;
  return switch (word) {
    "sprite" => true,
    "named" => e.name.trim().isNotEmpty && e.name.trim().toLowerCase() != "sprite",
    "frames" => e.hasFrames && e.frameCount >= n(1),
    "facing" => e.directions &&
        e.actions.any((a) => SpriteFacing.values.where((f) => (a.frames[f] ?? const []).isNotEmpty).length > 1),
    "animations" => e.actions.length >= n(1),
    "animation" => e.actions.any((a) => a.name.toLowerCase() == arg.toLowerCase()),
    "walk" => e.actions.any((a) =>
        a.name.toLowerCase().contains("walk") && a.frames.values.any((list) => list.length >= 2)),
    "blink" => e.actions.any((a) => a.blink.isNotEmpty),
    "mouth" => mouth != null && mouth.mouths.length >= 5 && mouth.hasFrames,
    "placed" => mouth != null && !identical(mouth, e) && mouth.place != null,
    "eyes" => (e.eyesLayer?.eyes.length ?? 0) >= 3 && (e.eyesLayer?.hasFrames ?? false),
    "side" => [mouth, e.eyesLayer].any((p) =>
        p != null &&
        p.actions.any((a) => (a.frames[SpriteFacing.right]?.isNotEmpty ?? false) || (a.frames[SpriteFacing.left]?.isNotEmpty ?? false))),
    "parts" => e.layers.length >= n(1),
    "poses" => e.cues.length + e.layers.fold(0, (t, l) => t + l.cues.length) >= n(1),
    "voice" => e.voice != null || facts.speaks(e),
    "lipsync" => (mouth?.spoken.where((k) => k.shape != MouthShape.rest).length ?? 0) >= 4,
    "moves" => elementKeyedSpan(e) != null || e.base.motion.placed.isNotEmpty,
    "cast" => e.base.cast.isNotEmpty,
    "kept" => facts.kept(e.name),
    _ => false,
  };
}
