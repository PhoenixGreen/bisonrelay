import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';

// morph_pairs.dart is which elements a Morph between two scenes carries
// across (SceneTransitionKind.morph): the same thing in both, moved, sized
// or turned between them -- by its Cast member (the copies of one member,
// a copy in each scene), or failing that by name and kind -- so it glides
// from where it was to where it is next rather than fading out and in.

/// morphPairs are the elements of [from] and [to] that are the same thing,
/// each used once, by id: (in the scene leaving, in the scene arriving).
List<(String, String)> morphPairs(
    List<CanvasElement> from, List<CanvasElement> to) {
  var out = <(String, String)>[];
  var taken = <String>{};
  // A Cast member's copies first: they are the same by design.
  for (var a in from) {
    if (a.base.cast.isEmpty) continue;
    for (var b in to) {
      if (taken.contains(b.id) || b.base.cast != a.base.cast) continue;
      out.add((a.id, b.id));
      taken.add(b.id);
      break;
    }
  }
  var paired = {for (var (a, _) in out) a};
  // Then the same name on the same kind of thing: a "Title" text in both.
  for (var a in from) {
    // Its own name: an unnamed one is only called by its kind.
    if (paired.contains(a.id) || a.base.name.isEmpty) continue;
    for (var b in to) {
      if (taken.contains(b.id) ||
          b.base.name != a.base.name ||
          b.runtimeType != a.runtimeType) {
        continue;
      }
      out.add((a.id, b.id));
      taken.add(b.id);
      paired.add(a.id);
      break;
    }
  }
  return out;
}
