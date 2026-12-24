import 'package:bruig/plugin_system/canvas/model/json_read.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_choices.dart';

// procedural_params.dart is the settings a background style has beyond the
// shared ones. Each style lists its own (procedural_style_params.dart) and
// the panel draws whatever is listed. A table, not a class per style, so
// the panel, saving and looks treat every style the same way.

/// StyleParam is one setting a style has of its own. Every value is a
/// number, so looks and documents carry them as one map: a choice is its
/// index, a switch nought or one.
class StyleParam {
  /// id is what it is saved under. Styles with the same setting share an id,
  /// so the value survives switching between them.
  final String id;
  final String label;
  final double min;
  final double max;
  final int decimals;

  /// initial is the value a style starts with. A saved background leaves
  /// out every setting at its initial (see ProceduralSpec.toJson), so this,
  /// and what a choice's first answer draws, are what every saved canvas
  /// that never touched the setting means: changing either changes them.
  double get initial => _answer?.index.toDouble() ?? _initial;
  final double _initial;
  final StyleChoice? _answer;

  /// choices makes it a dropdown of these answers (an enum's values), its
  /// value the chosen answer's index.
  final List<StyleChoice> choices;

  final bool toggle;

  /// group is the heading it is shown under, or null for the style's first.
  final String? group;

  /// onlyWhen hides it unless each named choice has one of the answers
  /// listed: a cube's depth means nothing when the blocks are flat.
  final Map<String, List<StyleChoice>> onlyWhen;

  /// fine is whether it is for getting a camera exactly right once the pad
  /// has moved it near: folded away under "Fine tune" in its group.
  final bool fine;

  /// camera is whether it chooses a camera's view: the camera's own
  /// controls follow it in its group, and an answer chosen puts its view's
  /// first shot in place.
  final bool camera;

  const StyleParam(
    this.id,
    this.label, {
    this.min = 0,
    this.max = 1,
    double initial = 0.5,
    this.decimals = 2,
    this.group,
    this.onlyWhen = const {},
    this.fine = false,
  })  : _initial = initial,
        _answer = null,
        choices = const [],
        toggle = false,
        camera = false;

  const StyleParam.choice(
    this.id,
    this.label,
    this.choices, {
    StyleChoice? initial,
    this.group,
    this.onlyWhen = const {},
    this.camera = false,
  })  : min = 0,
        max = 1000,
        _initial = 0,
        _answer = initial,
        decimals = 0,
        toggle = false,
        fine = false;

  const StyleParam.toggle(
    this.id,
    this.label, {
    bool initial = false,
    this.group,
    this.onlyWhen = const {},
  })  : min = 0,
        max = 1,
        _initial = initial ? 1.0 : 0.0,
        _answer = null,
        decimals = 0,
        choices = const [],
        toggle = true,
        fine = false,
        camera = false;

  bool get isChoice => choices.isNotEmpty;

  /// clamped is [v] held inside this setting's range.
  double clamped(double v) {
    if (isChoice) return v.round().clamp(0, choices.length - 1).toDouble();
    if (toggle) return v >= 0.5 ? 1 : 0;
    return v.clamp(min, max);
  }
}

/// _minProceduralScale is the smallest a pattern's unit is, as a fraction of
/// the shorter side: the panel's least. A pattern's cells grow with the
/// inverse square of it, so a received one is held to it too.
const double _minProceduralScale = 0.004;

/// Amount is the range one of a background's settings takes, said once for
/// both what its panel field offers and what a saved one is held to.
class Amount {
  final double least;
  final double most;

  const Amount(this.least, this.most);

  /// read is the saved [v], or [fallback] where it is not a number, held to
  /// the range.
  double read(Object? v, double fallback) => hold(jsonDouble(v, fallback));

  /// hold is [v] held to the range: what an edit is held to.
  double hold(double v) => v.clamp(least, most);

  /// count is [read] for a whole number.
  int count(Object? v, int fallback) =>
      jsonInt(v, fallback).clamp(least.round(), most.round());
}

/// Amounts is the range of each setting every background shares: its own
/// amounts and movement, its effects, its light, its metal and its rings.
abstract final class Amounts {
  /// unit is nought to one: most amounts.
  static const unit = Amount(0, 1);

  /// frames counts frames of a movement: runs, gaps, a rest, a loop; a run
  /// takes at least one, and a rest eases in and out over [ease].
  static const frames = Amount(0, 100000);
  static const runFrames = Amount(1, 100000);
  static const ease = Amount(0, 1000);

  /// loopBlend is how much of a seamless loop's end blends into its start.
  static const loopBlend = Amount(0.02, 1);

  static const glow = Amount(0, 2);
  static const grainSize = Amount(0.3, 12);
  static const scanlineGap = Amount(1, 40);
  static const focusSize = Amount(0, 2);

  /// place is across or down the frame, a half frame off it either side: a
  /// focus, or where rings come from.
  static const place = Amount(-0.5, 1.5);

  /// hue turns the grade round the wheel in degrees; grade is the other
  /// three, nought leaving the frame as it is.
  static const hue = Amount(-180, 180);
  static const grade = Amount(-1, 1);

  /// brightness is a light's: past one it burns towards white.
  static const brightness = Amount(0, 2);

  /// lightPlace is where a light is, a whole frame off it either side.
  static const lightPlace = Amount(-1, 2);

  /// turn is an angle in degrees, a whole turn either way: a light's
  /// direction, a ring icon's turn and its scatter.
  static const turn = Amount(-360, 360);

  /// ringReach is where a ring is born or dies (one is the far corner),
  /// ringWidth its thickness, a share of the shorter side.
  static const ringReach = Amount(0, 2);
  static const ringWidth = Amount(0.0005, 0.2);
  static const ringSpacing = Amount(0.05, 0.95);
  static const ringCount = Amount(1, 200);
  static const accentEvery = Amount(0, 50);

  /// iconCount is how many of an icon go round a ring, iconSize its size
  /// (a share of its ring's radius) and iconBounds its least and most (a
  /// share of the page); weight is how often a picture is picked.
  static const iconCount = Amount(1, 60);
  static const iconSize = Amount(0.01, 4);
  static const iconBounds = Amount(0, 4);
  static const weight = Amount(0, 100);

  /// drift is how far a ring icon's place or moment scatters (a gap, a
  /// life), and driftSize how far its size does.
  static const drift = Amount(-1, 1);
  static const driftSize = Amount(-4, 4);

  /// seed is the span the panel offers a pattern's seed; a saved one is
  /// read whole.
  static const seed = Amount(0, 1000000);

  /// scale is the Size the panel offers a pattern, a share of the shorter
  /// side; speed its pace, and layerSpeed a layer's, which may stand still
  /// on the background's clock; lightSize a light's size. Its rotation is
  /// offered a turn either way ([turn]). Each is read over the wider range
  /// beside it, so a value typed elsewhere is kept.
  static const scale = Amount(_minProceduralScale, 0.25);
  static const keptScale = Amount(_minProceduralScale, 0.5);
  static const keptTurn = Amount(-3600, 3600);
  static const speed = Amount(0.05, 6);
  static const layerSpeed = Amount(0, 6);
  static const keptSpeed = Amount(-100, 100);
  static const lightSize = Amount(0.02, 3);
  static const keptLightSize = Amount(0.01, 3);
}
