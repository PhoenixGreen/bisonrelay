import 'dart:ui' show Rect;

import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';

// backdrop.dart is the choice every background makes first: a generated
// pattern, a 3D stage (floor and wall through a camera, that characters
// stand on), or parallax scenery that slides as the camera pans. The stage
// (StageSet) and the scenery (ParallaxScenery) are plain settings the
// background carries; Carried is one as its carrier shows it.

enum BackdropKind {
  flat("2D background"),
  stage("3D stage"),
  parallax("Parallax");

  final String label;
  const BackdropKind(this.label);

  static BackdropKind fromName(String? name) =>
      values.firstWhere((k) => k.name == name, orElse: () => flat);
}

/// backgroundStageId is the id of the stage the canvas's own background
/// carries: what a character standing on it names as its stage, so saved
/// in every spot on it. Characters on a Background element's stage name
/// that element instead.
const String backgroundStageId = "backgroundStage";

/// backgroundParallaxId is what the canvas's own scenery is asked for and
/// written back by, as a Background element's is by the element's id.
const String backgroundParallaxId = "backgroundParallax";

/// Carried is a stage or scenery ([value]) as its carrier shows it: under
/// the carrier's [id] (what a character standing on a stage names, and
/// where an edit is written back), filling the carrier's [box], its
/// camera's keys on the carrier's [track], and held still while the
/// carrier is [locked].
class Carried<T> {
  final String id;
  final T value;
  final Rect box;
  final ElementTrack? track;
  final bool locked;

  const Carried(this.id, this.value,
      {this.box = Rect.zero, this.track, this.locked = false});

  Carried<T> withValue(T value) =>
      Carried(id, value, box: box, track: track, locked: locked);

  Carried<T> withTrack(ElementTrack? track) =>
      Carried(id, value, box: box, track: track, locked: locked);
}
