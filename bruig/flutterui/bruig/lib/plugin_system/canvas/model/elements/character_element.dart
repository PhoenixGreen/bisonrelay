import 'dart:math' as math;
import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/character_reference.dart';
import 'package:bruig/plugin_system/canvas/model/elements/character_motion.dart';
import 'package:bruig/plugin_system/canvas/model/elements/character_appearance.dart';
import 'package:bruig/plugin_system/canvas/model/elements/character_drawing.dart';
import 'package:bruig/plugin_system/canvas/model/elements/character_face_rig.dart';
import 'package:bruig/plugin_system/canvas/model/elements/character_hair.dart';
import 'package:bruig/plugin_system/canvas/model/elements/character_layers.dart';
import 'package:bruig/plugin_system/canvas/model/elements/character_views.dart';
import 'package:bruig/plugin_system/canvas/model/elements/character_rig_points.dart';
import 'package:bruig/plugin_system/canvas/model/elements/character_types.dart';
import 'package:bruig/plugin_system/canvas/model/elements/character_puppet.dart';
import 'package:bruig/plugin_system/canvas/model/elements/character_moves.dart';
import 'package:bruig/plugin_system/canvas/model/elements/character_physics.dart';
import 'package:bruig/plugin_system/canvas/model/elements/character_wardrobe.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_animation.dart';

export 'package:bruig/plugin_system/canvas/model/elements/character_appearance.dart';
export 'package:bruig/plugin_system/canvas/model/elements/character_drawing.dart';
export 'package:bruig/plugin_system/canvas/model/elements/character_face_rig.dart';
export 'package:bruig/plugin_system/canvas/model/elements/character_hair.dart';
export 'package:bruig/plugin_system/canvas/model/elements/character_hands.dart';
export 'package:bruig/plugin_system/canvas/model/elements/character_layers.dart';
export 'package:bruig/plugin_system/canvas/model/elements/character_moves.dart';
export 'package:bruig/plugin_system/canvas/model/elements/character_physics.dart';
export 'package:bruig/plugin_system/canvas/model/elements/character_views.dart';
export 'package:bruig/plugin_system/canvas/model/elements/character_rig_points.dart';
export 'package:bruig/plugin_system/canvas/model/elements/character_types.dart';
export 'package:bruig/plugin_system/canvas/model/elements/character_puppet.dart';

// character_element.dart is a person, an animal or a monster on a canvas: a
// cast member with a body, a look and a pose.
//
// A character is drawn from settings -- its "DNA" -- rather than kept as a
// picture. How tall it is in heads, how broad, its skin, hair and clothes are
// numbers and choices, and a style draws them. That is what lets the same
// person be redrawn in another style, a shirt fit any body, and a cast of
// dozens cost nothing to ship.
//
// It stands on a skeleton. Every bone's angle is relative to the bone it
// hangs from, in degrees, clockwise on the page, and nought is the bone at
// rest: arms and legs hanging straight down, the body and head upright. The
// pose it is put in by hand is [CharacterElement.pose]. Once it is animated,
// a pose is a keyframe: each bone is a channel of the element's own track
// (see boneChannel), so the timeline, easing and undo all treat a character
// the way they treat a chart told how much of itself to draw.

/// CharacterBone is one bone of the skeleton.
///
/// Named for the side of the page it is on, not the character's own left and
/// right: a character facing the reader has their right hand on the page's
/// left, and "the left arm" meaning the one on the right of the screen is the
/// sort of thing nobody should have to think about while posing.
///
/// Serialised by name, so the order is free to change and the names are not.
enum CharacterBone {
  spine("Body lean"),

  /// hips is the hips tilted, one higher than the other: with the body
  /// leaning the other way, the weight on one leg -- contrapposto.
  hips("Hip tilt"),
  head("Head tilt"),
  upperArmL("Left upper arm"),
  foreArmL("Left forearm"),
  upperArmR("Right upper arm"),
  foreArmR("Right forearm"),
  thighL("Left thigh"),
  shinL("Left shin"),
  thighR("Right thigh"),
  shinR("Right shin"),

  /// wings is how far wings are raised from folded, in degrees: what a
  /// flap moves. A bird's arms are its wings, and rise with it.
  wings("Wing flap"),

  /// The hands and feet -- see character_hands.dart. A wrist bends as any
  /// bone does; a palm turns about the forearm, the back of the hand
  /// towards the reader as it goes negative and the palm as it goes
  /// positive. A finger's angle is how far it curls, at every knuckle, and
  /// a spread how far apart the fingers fan. An ankle's swing points the
  /// toes down -- up as it goes negative -- and its angle turns the foot
  /// out; the toes' swing bends them up at the ball.
  wristL("Left wrist", extremity: true),
  palmL("Left palm turn", extremity: true, mirrors: false),
  thumbL("Left thumb", extremity: true, mirrors: false),
  indexL("Left index finger", extremity: true, mirrors: false),
  middleL("Left middle finger", extremity: true, mirrors: false),
  ringL("Left ring finger", extremity: true, mirrors: false),
  littleL("Left little finger", extremity: true, mirrors: false),
  spreadL("Left finger spread", extremity: true, mirrors: false),
  wristR("Right wrist", extremity: true),
  palmR("Right palm turn", extremity: true, mirrors: false),
  thumbR("Right thumb", extremity: true, mirrors: false),
  indexR("Right index finger", extremity: true, mirrors: false),
  middleR("Right middle finger", extremity: true, mirrors: false),
  ringR("Right ring finger", extremity: true, mirrors: false),
  littleR("Right little finger", extremity: true, mirrors: false),
  spreadR("Right finger spread", extremity: true, mirrors: false),
  ankleL("Left ankle", extremity: true, mirrors: false),
  toesL("Left toes", extremity: true, mirrors: false),
  ankleR("Right ankle", extremity: true, mirrors: false),
  toesR("Right toes", extremity: true, mirrors: false);

  final String label;

  /// extremity is whether it is of a hand or a foot, which a pose is not
  /// told apart by -- see CharacterPose.near.
  final bool extremity;

  /// mirrors is whether its angle is a turn on the page, which a pose
  /// mirrored left for right turns the other way. A curl, a spread, a palm
  /// turned towards the reader and a foot turned out are the same either
  /// side.
  final bool mirrors;
  const CharacterBone(this.label,
      {this.extremity = false, this.mirrors = true});

  /// partner is the bone on the other side of the body, or this one.
  CharacterBone get partner {
    var n = name;
    if (n.endsWith("L")) return fromName("${n.substring(0, n.length - 1)}R") ?? this;
    if (n.endsWith("R")) return fromName("${n.substring(0, n.length - 1)}L") ?? this;
    return this;
  }

  static CharacterBone? fromName(String? name) {
    for (var b in values) {
      if (b.name == name) return b;
    }
    return null;
  }
}

/// boneChannelPrefix starts the name of every bone's keyframe channel.
const String boneChannelPrefix = "bone.";

/// boneChannel is the keyframe channel [bone]'s angle is pinned on.
String boneChannel(CharacterBone bone) => "$boneChannelPrefix${bone.name}";

/// swingChannelPrefix starts the name of every bone's forward-and-back
/// keyframe channel.
const String swingChannelPrefix = "swing.";

/// swingChannel is the keyframe channel [bone]'s swing is pinned on.
String swingChannel(CharacterBone bone) => "$swingChannelPrefix${bone.name}";

/// turnChannel and liftChannel are the keyframe channels the whole body's
/// turn and lift are pinned on.
const String turnChannel = "body.turn";
const String liftChannel = "body.lift";

/// tiltChannel is the channel the view of the body tilted is pinned on.
const String tiltChannel = "body.tilt";

/// CharacterPose is an angle for each bone, in degrees, relative to the bone
/// it hangs from -- two of them: [angles], the spread seen from the front,
/// and [swings], forward and back, seen from the side -- and how the whole
/// body is turned and lifted. A bone it does not name is at rest.
///
/// Two angles because a figure is not flat. A walk is legs swinging forward
/// and back: seen from the side that is the whole of it, and seen from the
/// front it is legs getting shorter and longer. See CharacterRig, which
/// works the joints out in three dimensions and lays them on the page.
class CharacterPose {
  final Map<CharacterBone, double> angles;
  final Map<CharacterBone, double> swings;

  /// turn is the whole body turned away from the reader, in degrees: to the
  /// page's left as it grows, side on at 90, the back at 180.
  final double turn;

  /// lift is the whole body raised off the ground, in head lengths: a jump,
  /// and the bounce in a walk.
  final double lift;

  /// tilt is the body seen from above, in degrees -- from below as it goes
  /// negative: an orbit round the character up and over, as [turn] is one
  /// round it. A body in 3D is seen from there; a drawn one has its limbs
  /// foreshortened as they would be.
  final double tilt;

  const CharacterPose(
      [this.angles = const {},
      this.swings = const {},
      this.turn = 0,
      this.lift = 0,
      this.tilt = 0]);

  static const CharacterPose rest = CharacterPose();

  double operator [](CharacterBone bone) => angles[bone] ?? 0;

  double swing(CharacterBone bone) => swings[bone] ?? 0;

  CharacterPose withAngle(CharacterBone bone, double degrees) =>
      CharacterPose({...angles, bone: degrees}, swings, turn, lift, tilt);

  CharacterPose withAngles(Map<CharacterBone, double> more) =>
      CharacterPose({...angles, ...more}, swings, turn, lift, tilt);

  CharacterPose withSwing(CharacterBone bone, double degrees) =>
      CharacterPose(angles, {...swings, bone: degrees}, turn, lift, tilt);

  CharacterPose withSwings(Map<CharacterBone, double> more) =>
      CharacterPose(angles, {...swings, ...more}, turn, lift, tilt);

  CharacterPose withTurn(double degrees) =>
      CharacterPose(angles, swings, degrees, lift, tilt);

  CharacterPose withLift(double heads) =>
      CharacterPose(angles, swings, turn, heads, tilt);

  CharacterPose withTilt(double degrees) =>
      CharacterPose(angles, swings, turn, lift, degrees);

  /// panelTurns and panelTilts are the views a sketched character is drawn
  /// in -- a panel each: round it every 45 degrees, and seen from a little
  /// below, level, a little above and from the top.
  static const List<double> panelTurns = [-135, -90, -45, 0, 45, 90, 135, 180];
  static const List<double> panelTilts = [-45, 0, 45, 85];

  /// panelTurn and panelTilt are the panel nearest this pose's view.
  double get panelTurn {
    var t = ((turn % 360) + 360) % 360;
    var snapped = (t / 45).round() * 45 % 360;
    return snapped > 180 ? snapped - 360.0 : snapped.toDouble();
  }

  double get panelTilt => panelTilts.reduce(
      (a, b) => (tilt - a).abs() <= (tilt - b).abs() ? a : b);

  /// inPanel is this pose seen from the panel nearest its view.
  CharacterPose get inPanel =>
      CharacterPose(angles, swings, panelTurn, lift, panelTilt);

  /// near is whether this pose is about [other]: every bone within a few
  /// degrees of it, on average -- what a view of a pose is drawn for.
  bool near(CharacterPose other, {double within = 8}) {
    var sum = 0.0, n = 0;
    for (var b in CharacterBone.values) {
      if (b.extremity) continue;
      sum += (this[b] - other[b]).abs() + (swing(b) - other.swing(b)).abs();
      n++;
    }
    return sum / n <= within;
  }

  /// inViews is this pose seen from the nearest of [views] -- or its
  /// mirror. See character_views.dart.
  CharacterPose inViews(List<CharacterView> views) {
    var (t, k) = nearestView(views, turn, tilt);
    return CharacterPose(angles, swings, t, lift, k);
  }

  /// lerp is this pose [t] of the way to [other], bone by bone.
  CharacterPose lerp(CharacterPose other, double t) {
    if (t <= 0) return this;
    if (t >= 1) return other;
    double mix(double a, double b) => a + (b - a) * t;
    return CharacterPose({
      for (var b in CharacterBone.values) b: mix(this[b], other[b]),
    }, {
      for (var b in CharacterBone.values) b: mix(swing(b), other.swing(b)),
    }, mix(turn, other.turn), mix(lift, other.lift), mix(tilt, other.tilt));
  }

  /// plus is this pose with [other] added to it, [weight] of it: a motion
  /// laid on top of another -- breathing over a walk.
  CharacterPose plus(CharacterPose other, [double weight = 1]) =>
      CharacterPose({
        for (var b in CharacterBone.values) b: this[b] + other[b] * weight,
      }, {
        for (var b in CharacterBone.values)
          b: swing(b) + other.swing(b) * weight,
      }, turn + other.turn * weight, lift + other.lift * weight,
          tilt + other.tilt * weight);

  /// only is this pose with only [bones] taken from [other], [weight] of the
  /// way: a wave laid over the arm of a walk, and nothing else of it.
  CharacterPose only(
          CharacterPose other, Set<CharacterBone> bones, double weight) =>
      CharacterPose({
        for (var b in CharacterBone.values)
          b: bones.contains(b) ? this[b] + (other[b] - this[b]) * weight : this[b],
      }, {
        for (var b in CharacterBone.values)
          b: bones.contains(b)
              ? swing(b) + (other.swing(b) - swing(b)) * weight
              : swing(b),
      }, turn, lift, tilt);

  /// over is this pose with whatever [frame]'s keyframe pins in its place:
  /// the pose the character has at that frame.
  CharacterPose over(Keyframe frame) {
    var v = frame.values;
    if (v.isEmpty) return this;
    Map<CharacterBone, double>? a, s;
    for (var bone in CharacterBone.values) {
      if (v[boneChannel(bone)] case var x?) (a ??= {...angles})[bone] = x;
      if (v[swingChannel(bone)] case var x?) (s ??= {...swings})[bone] = x;
    }
    var t = v[turnChannel], l = v[liftChannel], k = v[tiltChannel];
    if (a == null && s == null && t == null && l == null && k == null) {
      return this;
    }
    return CharacterPose(
        a ?? angles, s ?? swings, t ?? turn, l ?? lift, k ?? tilt);
  }

  /// channels is every bone as keyframe channels, at rest ones included: a
  /// pose keyed is the whole pose, or a bone left out would hold whatever an
  /// earlier keyframe gave it.
  Map<String, double> get channels => {
        for (var bone in CharacterBone.values) ...{
          boneChannel(bone): this[bone],
          swingChannel(bone): swing(bone),
        },
        turnChannel: turn,
        liftChannel: lift,
        tiltChannel: tilt,
      };

  Map<String, dynamic> toJson() => {
        for (var e in angles.entries)
          if (e.value != 0) e.key.name: e.value,
        if (swings.values.any((v) => v != 0))
          "swing": {
            for (var e in swings.entries)
              if (e.value != 0) e.key.name: e.value,
          },
        if (turn != 0) "turn": turn,
        if (lift != 0) "lift": lift,
        if (tilt != 0) "tilt": tilt,
      };

  factory CharacterPose.fromJson(Object? json) {
    if (json is! Map) return rest;
    Map<CharacterBone, double> bones(Object? m) => {
          if (m is Map)
            for (var e in m.entries)
              if (CharacterBone.fromName("${e.key}") case var bone?
                  when e.value is num)
                bone: (e.value as num).toDouble(),
        };
    return CharacterPose(bones(json), bones(json["swing"]),
        jsonDouble(json["turn"], 0), jsonDouble(json["lift"], 0),
        jsonDouble(json["tilt"], 0).clamp(-85.0, 85.0));
  }
}

/// FaceControl is one thing a face can do, as a number: how far the brows
/// are up, how open the mouth is, which way the head is turned.
///
/// Numbers rather than drawn expressions, so that a feeling is a setting of
/// these (see expressionPresets), two feelings mix by mixing the numbers,
/// and each one is a keyframe channel of its own -- the face is animated the
/// way the bones are. See faceChannel.
enum FaceControl {
  lookX("Look across", -1, 1, 0),
  lookY("Look up", -1, 1, 0),
  eyesOpen("Eyes open", 0, 1.3, 1),
  squint("Squint", 0, 1, 0),
  browRaise("Brows up", -1, 1, 0),
  browSqueeze("Frown", 0, 1, 0),
  browWorry("Worry", 0, 1, 0),
  smile("Smile", -1, 1, 0),
  jaw("Mouth open", 0, 1, 0),
  wide("Wide or pucker", -1, 1, 0),

  /// turn is the head turned away from the reader, in degrees: towards the
  /// page's left as it goes up, round to the back at 180.
  turn("Head turn", -180, 180, 0),

  /// nod is the head tipped down (up when negative), in degrees.
  nod("Nod", -30, 30, 0);

  final String label;
  final double min;
  final double max;
  final double rest;
  const FaceControl(this.label, this.min, this.max, this.rest);

  static FaceControl? fromName(String? name) {
    for (var c in values) {
      if (c.name == name) return c;
    }
    return null;
  }
}

/// MouthShape is one of the mouths speech is drawn with: the six basic
/// shapes and three extra that hand-drawn animation has used since the
/// Hanna-Barbera studios, named by their usual letters. [rest] is no shape
/// at all -- the mouth the face's own controls make, smiling or frowning.
enum MouthShape {
  rest("X", "Rest"),
  closed("A", "M B P"),
  teeth("B", "K S T EE"),
  open("C", "EH AE"),
  wide("D", "AA I"),
  round("E", "AO ER"),
  pucker("F", "OO W"),
  lip("G", "F V"),
  tongue("H", "L");

  final String letter;
  final String sounds;
  const MouthShape(this.letter, this.sounds);

  static MouthShape fromIndex(num? i) {
    var n = i?.round() ?? 0;
    return n >= 0 && n < values.length ? values[n] : rest;
  }

  static MouthShape fromName(String? name) =>
      values.firstWhere((m) => m.name == name, orElse: () => rest);
}

/// faceChannelPrefix starts the name of every face keyframe channel.
/// chartKeyOf is the state [kind]'s chart is in for [face]: the mouth of
/// its lip sync where it is speaking, else the mouth its expression makes;
/// the eyes as open as they are; the brows as they are set.
String chartKeyOf(ChartKind kind, CharacterFace face) {
  double v(FaceControl c) => face[c];
  switch (kind) {
    case ChartKind.mouth:
      if (face.mouth != MouthShape.rest) return face.mouth.name;
      var smile = v(FaceControl.smile), jaw = v(FaceControl.jaw);
      if (jaw > 0.55 && smile < 0.3) return "gasp";
      if (smile > 0.4) return jaw > 0.3 ? "grin" : "smile";
      if (smile < -0.4) return "frown";
      return "rest";
    case ChartKind.eyes:
      var open = v(FaceControl.eyesOpen);
      if (v(FaceControl.squint) > 0.5 && v(FaceControl.smile) > 0.3) {
        return "happy";
      }
      if (open < 0.25) return "closed";
      if (open < 0.6) return "half";
      if (open > 1.15) return "wide";
      return "open";
    case ChartKind.brows:
      if (v(FaceControl.browSqueeze) > 0.4) return "cross";
      if (v(FaceControl.browWorry) > 0.4) return "worried";
      if (v(FaceControl.browRaise) > 0.4) return "up";
      if (v(FaceControl.browRaise) < -0.4) return "down";
      return "rest";
  }
}

const String faceChannelPrefix = "face.";

/// faceChannel is the keyframe channel [control] is pinned on.
String faceChannel(FaceControl control) => "$faceChannelPrefix${control.name}";

/// mouthChannel is the keyframe channel the mouth shape is pinned on, as
/// its index in MouthShape. Held rather than eased: there is no shape half
/// way between an M and an O, so a mouth changes on the frame it is keyed.
const String mouthChannel = "${faceChannelPrefix}mouth";

/// performanceChannel is whether [channel] is part of a character's
/// performance -- a bone or the face -- rather than of where it is.
bool performanceChannel(String channel) =>
    channel.startsWith(boneChannelPrefix) ||
    channel.startsWith(swingChannelPrefix) ||
    channel.startsWith("body.") ||
    channel.startsWith(faceChannelPrefix);

/// posingChannel is a performance channel other than the mouth. Lip sync
/// keys only the mouth, and a character whose mouth has been synced to a
/// voice-over has not been posed: how it stands is still its stance.
bool posingChannel(String channel) =>
    performanceChannel(channel) && channel != mouthChannel;

/// CharacterFace is a setting for each face control, and a mouth shape. A
/// control it does not name is at its rest.
class CharacterFace {
  final Map<FaceControl, double> controls;
  final MouthShape mouth;

  const CharacterFace([this.controls = const {}, this.mouth = MouthShape.rest]);

  static const CharacterFace rest = CharacterFace();

  double operator [](FaceControl c) => controls[c] ?? c.rest;

  CharacterFace withControl(FaceControl c, double v) =>
      CharacterFace({...controls, c: v.clamp(c.min, c.max).toDouble()}, mouth);

  CharacterFace withControls(Map<FaceControl, double> more) =>
      CharacterFace({...controls, ...more}, mouth);

  CharacterFace withMouth(MouthShape m) => CharacterFace(controls, m);

  /// feeling is this face with the expression of [other] -- everything but
  /// how the head is turned, which is where the character is facing rather
  /// than how it feels. Where the eyes look is part of a feeling: thinking
  /// looks up and away.
  CharacterFace feeling(CharacterFace other) => CharacterFace({
        ...controls,
        for (var c in FaceControl.values)
          if (!c.aims) c: other[c],
      }, mouth);

  /// mixed is this face [t] of the way to [other].
  CharacterFace mixed(CharacterFace other, double t) => CharacterFace({
        for (var c in FaceControl.values) c: this[c] + (other[c] - this[c]) * t,
      }, t < 0.5 ? mouth : other.mouth);

  /// over is this face with whatever [frame]'s keyframe pins in its place.
  /// The mouth is not read here: it is held, see CharacterElement.faceAtFrame.
  CharacterFace over(Keyframe frame) {
    if (frame.values.isEmpty) return this;
    Map<FaceControl, double>? out;
    for (var c in FaceControl.values) {
      var v = frame.values[faceChannel(c)];
      if (v == null) continue;
      (out ??= {...controls})[c] = v;
    }
    return out == null ? this : CharacterFace(out, mouth);
  }

  /// channels is every control as a keyframe channel, and the mouth.
  Map<String, double> get channels => {
        for (var c in FaceControl.values) faceChannel(c): this[c],
        mouthChannel: mouth.index.toDouble(),
      };

  Map<String, dynamic> toJson() => {
        for (var e in controls.entries)
          if (e.value != e.key.rest) e.key.name: e.value,
        if (mouth != MouthShape.rest) "mouth": mouth.name,
      };

  factory CharacterFace.fromJson(Object? json) {
    if (json is! Map) return rest;
    return CharacterFace({
      for (var e in json.entries)
        if (FaceControl.fromName("${e.key}") case var c? when e.value is num)
          c: (e.value as num).toDouble().clamp(c.min, c.max).toDouble(),
    }, MouthShape.fromName(json["mouth"] as String?));
  }
}

/// SavedExpression is a feeling made in the Character Studio's Face
/// workspace: a mix of the face controls kept under a name, beside the
/// ready-made ones. Part of the character's design.
class SavedExpression {
  final String name;
  final CharacterFace face;
  const SavedExpression(this.name, this.face);

  Map<String, dynamic> toJson() => {"name": name, "face": face.toJson()};

  static SavedExpression? fromJson(Object? json) {
    if (json is! Map || json["name"] is! String) return null;
    return SavedExpression(
        json["name"] as String, CharacterFace.fromJson(json["face"]));
  }
}

extension on FaceControl {
  /// aims is whether this control is which way the head points rather than
  /// what the face feels.
  bool get aims => this == FaceControl.turn || this == FaceControl.nod;
}

/// CharacterLife is the small movements a character makes on its own:
/// blinking, breathing and glancing about. Worked out from the frame and
/// the character's id, never from a random number, so the export blinks on
/// the same frames the stage did.
class CharacterLife {
  final bool blink;
  final bool breathe;
  final bool glance;

  const CharacterLife(
      {this.blink = true, this.breathe = true, this.glance = false});

  static const CharacterLife still =
      CharacterLife(blink: false, breathe: false, glance: false);

  bool get any => blink || breathe || glance;

  CharacterLife copyWith({bool? blink, bool? breathe, bool? glance}) =>
      CharacterLife(
          blink: blink ?? this.blink,
          breathe: breathe ?? this.breathe,
          glance: glance ?? this.glance);

  Map<String, dynamic> toJson() =>
      {"blink": blink, "breathe": breathe, "glance": glance};

  factory CharacterLife.fromJson(Object? json) {
    if (json is! Map) return const CharacterLife();
    const d = CharacterLife();
    return CharacterLife(
        blink: jsonBool(json["blink"], d.blink),
        breathe: jsonBool(json["breathe"], d.breathe),
        glance: jsonBool(json["glance"], d.glance));
  }
}

/// CharacterStyle is how a character's DNA is drawn.
/// StyleFamily is a kind of drawing, as the Style section groups them: pick
/// a family, then the style within it closest to the look wanted.
enum StyleFamily {
  anime("Anime"),
  cartoon("Cartoon"),
  semiReal("Semi-realistic"),
  ink("Comic & ink"),
  craft("Craft & retro");

  final String label;
  const StyleFamily(this.label);
}

enum CharacterStyle {
  // Anime.
  /// anime is today's television anime: large layered eyes, hair in
  /// pointed clumps with a ring of shine, one hard shadow.
  anime("TV anime", "Layered eyes, clumped hair, one hard shadow",
      StyleFamily.anime),
  shojo("Shōjo", "Huge sparkling eyes, long lashes, soft pastels",
      StyleFamily.anime),
  shonen("Shōnen", "Sharp eyes, spiky hair, bold line", StyleFamily.anime),
  softFilm("Soft film", "Small gentle eyes, round faces, warm brown line",
      StyleFamily.anime),
  chibi("Chibi", "A big head on a small body", StyleFamily.anime),
  webtoon("Webtoon", "Tall and slim, fine eyes, soft shading",
      StyleFamily.anime),
  manga("Manga ink", "Black ink and screentone, no colour", StyleFamily.ink),

  // Cartoon.
  /// featureCartoon is soft shapes, a big readable face and a coloured
  /// outline a shade darker than what it goes round.
  featureCartoon("Feature 2D", "Soft shapes, readable faces, a shaded line",
      StyleFamily.cartoon),
  feature3d("Feature 3D", "Rounded volumes, glossy eyes, no line",
      StyleFamily.cartoon),

  /// illustrated is a feature film's character sheet: long elegant lines,
  /// almond eyes and soft painted light falling across rounded forms.
  illustrated("Illustrated", "Elegant curves, painted light, long lines",
      StyleFamily.cartoon),
  tvFlat("TV flat", "Flat colour and a thick even line", StyleFamily.cartoon),
  vectorFlat("Flat vector", "No line, flat shapes, simple shadows",
      StyleFamily.cartoon),
  kawaii("Kawaii", "Round, tiny features, pastel and blush",
      StyleFamily.cartoon),
  indie("Indie comic", "Hand-inked line and flat colour",
      StyleFamily.cartoon),
  rubberHose("Rubber hose", "1930s bendy limbs, gloves and pie eyes",
      StyleFamily.craft),

  // Semi-realistic.
  painterly("Painterly", "Real proportions, soft light, detailed eyes",
      StyleFamily.semiReal),
  comic("Comic book", "Heroic build, bold ink, halftone shadows",
      StyleFamily.ink),

  // Craft.
  storybook("Storybook", "Soft washed colour and a pencil line",
      StyleFamily.craft),
  clay("Clay", "Rounded and unlined, moving on twos", StyleFamily.craft),
  paperCutout("Paper cut-out", "Flat pieces with a shadow behind",
      StyleFamily.craft),
  pixel("Pixel", "Drawn small and scaled up crisply", StyleFamily.craft),
  noir("Noir", "A silhouette with a rim of light", StyleFamily.ink);

  final String label;

  /// about is what it looks like, under its tile.
  final String about;
  final StyleFamily family;
  const CharacterStyle(this.label, this.about, this.family);

  static CharacterStyle fromName(String? name) => values
      .firstWhere((s) => s.name == name, orElse: () => featureCartoon);

  static List<CharacterStyle> inFamily(StyleFamily f) =>
      [for (var s in values) if (s.family == f) s];

  /// onTwos is whether it moves on every second frame only, as stop-motion
  /// and much hand-drawn animation does.
  bool get onTwos => this == clay;

  /// frameOf is [frame] as this style moves: the even frame before it, for
  /// a style on twos.
  int frameOf(int frame) => onTwos ? frame - frame % 2 : frame;

  /// bias is how a style leans a face and body before drawing them: bigger
  /// eyes in shōjo, a squarer jaw in shōnen. Added to the character's own
  /// Appearance, so the person is still themselves, drawn the style's way.
  Appearance get bias => switch (this) {
        illustrated => const Appearance({
            Look.eyeSize: 0.45,
            Look.noseLength: -0.3,
            Look.noseWidth: -0.3,
            Look.lowerLip: 0.3,
            Look.legLength: 0.6,
            Look.neckLength: 0.3,
            Look.waist: -0.35,
            Look.wrists: -0.5,
            Look.ankles: -0.6,
          }),
        anime => const Appearance({Look.eyeSize: 0.35, Look.chin: 0.35,
            Look.noseLength: -0.4, Look.jaw: -0.2, Look.browThickness: -0.5,
            Look.mouthWidth: -0.5}),
        shojo => const Appearance({Look.eyeSize: 0.7, Look.iris: 0.4,
            Look.lashes: 0.6, Look.chin: 0.5, Look.jaw: -0.4,
            Look.noseLength: -0.6, Look.mouthWidth: -0.3, Look.blush: 0.35}),
        shonen => const Appearance({Look.eyeSize: 0.15, Look.eyeShape: 0.6,
            Look.eyeTilt: 0.25, Look.jaw: 0.2, Look.browThickness: 0.4,
            Look.browAngle: 0.4, Look.hairVolume: 0.4}),
        softFilm => const Appearance({Look.eyeSize: -0.2, Look.cheeks: 0.4,
            Look.chin: -0.4, Look.noseLength: -0.3}),
        chibi => const Appearance({Look.eyeSize: 0.9, Look.iris: 0.4,
            Look.cheeks: 0.5, Look.noseLength: -0.8}),
        webtoon => const Appearance({Look.eyeSize: -0.15, Look.eyeShape: 0.5,
            Look.chin: 0.4, Look.jaw: -0.1, Look.neckLength: 0.3,
            Look.legLength: 0.4, Look.shoulders: 0.1}),
        feature3d => const Appearance({Look.eyeSize: 0.55, Look.iris: 0.3,
            Look.cheeks: 0.3, Look.noseTip: 0.5}),
        kawaii => const Appearance({Look.eyeSize: -0.3, Look.cheeks: 0.8,
            Look.chin: -0.8, Look.noseLength: -1, Look.mouthWidth: -0.5,
            Look.blush: 0.7, Look.headWidth: 0.3}),
        painterly => const Appearance({Look.eyeSize: -0.35, Look.eyeShape: 0.4,
            Look.noseBridge: 0.3, Look.cheekbones: 0.2}),
        comic => const Appearance({Look.shoulders: 0.4, Look.muscle: 0.4,
            Look.jaw: 0.3, Look.eyeSize: -0.25}),
        _ => Appearance.rest,
      };

  /// dnaOf is [dna] as this style draws it: a chibi is at most two and a
  /// half heads tall whatever its own proportions say, a webtoon lead and a
  /// comic-book hero taller than life, and every face leant the style's
  /// way -- see bias.
  CharacterDna dnaOf(CharacterDna dna) {
    if (!dna.kind.person && dna.species != Species.monster) {
      return this == chibi && dna.headsTall > 2.6
          ? dna.copyWith(headsTall: 2.6)
          : dna;
    }
    var heads = switch (this) {
      chibi => math.min(dna.headsTall, 2.6),
      kawaii => math.min(dna.headsTall, 3.4),
      webtoon || comic =>
        math.min(CharacterDna.maxHeads, dna.headsTall * 1.12),
      _ => dna.headsTall,
    };
    var look = dna.look;
    for (var e in bias.values.entries) {
      look = look.withValue(e.key, look[e.key] + e.value);
    }
    return dna.copyWith(
        headsTall: heads,
        build: this == chibi ? math.min(1.0, dna.build + 0.15) : null,
        look: look);
  }
}

enum HairStyle {
  short("Short"),
  long("Long"),
  bun("Bun"),
  curly("Curly"),
  bald("None");

  final String label;
  const HairStyle(this.label);

  static HairStyle fromName(String? name) =>
      values.firstWhere((s) => s.name == name, orElse: () => short);
}

/// Species is what kind of creature a character is: its ears, its muzzle,
/// its nose and whiskers. A person is one too.
enum Species {
  human("Person"),
  cat("Cat"),
  dog("Dog"),
  fox("Fox"),
  bear("Bear"),
  rabbit("Rabbit"),
  mouse("Mouse"),
  pig("Pig"),
  hedgehog("Hedgehog"),
  horse("Horse"),
  bird("Bird"),
  fish("Fish"),
  monster("Monster");

  final String label;
  const Species(this.label);

  static Species fromName(String? name) =>
      values.firstWhere((s) => s.name == name, orElse: () => human);

  bool get animal => this != human && this != monster;

  /// legless is whether it has no legs to stand on: a fish swims.
  bool get legless => this == fish;
}

enum TailKind {
  none("None"),
  long("Long"),
  bushy("Bushy"),
  curly("Curly"),
  stub("Stub"),
  dragon("Dragon");

  final String label;
  const TailKind(this.label);

  static TailKind fromName(String? name) =>
      values.firstWhere((s) => s.name == name, orElse: () => none);
}

enum WingKind {
  none("None"),
  feathered("Feathered"),
  bat("Bat");

  final String label;
  const WingKind(this.label);

  static WingKind fromName(String? name) =>
      values.firstWhere((s) => s.name == name, orElse: () => none);
}

enum HornKind {
  none("None"),
  small("Small"),
  ram("Ram"),
  antlers("Antlers");

  final String label;
  const HornKind(this.label);

  static HornKind fromName(String? name) =>
      values.firstWhere((s) => s.name == name, orElse: () => none);
}

/// CharacterDna is everything a character looks like, with no style in it.
class CharacterDna {
  /// headsTall is the character's height in head lengths: about two and a
  /// half for a chibi, five and a half for a cartoon, seven and a half for a
  /// real adult.
  final double headsTall;

  /// build is how broad the character is, from 0 (slight) to 1 (broad).
  final double build;

  final Color skin;
  final Color hair;
  final HairStyle hairStyle;
  final Color eyes;

  /// wardrobe is what is worn, from the skin outwards: the order is which
  /// is worn over which. See character_wardrobe.dart.
  final List<Garment> wardrobe;

  /// baseLayer is whether the base layer -- underwear, swimwear -- is
  /// drawn. On, taking off a character's clothes never leaves it bare.
  final bool baseLayer;

  final Species species;

  /// fourLegs stands the character on four legs: the body pitched forward,
  /// the arms its front legs, the head brought up to look ahead.
  final bool fourLegs;

  final TailKind tail;
  final WingKind wings;
  final HornKind horns;

  /// eyeCount is how many eyes: 1 for a cyclops, 2, or 3.
  final int eyeCount;

  final bool fangs;
  final bool spikes;

  /// fur2 is the lighter fur of a muzzle, a belly, the inside of an ear --
  /// and a monster's spikes and horns.
  final Color fur2;

  /// look is the shape of the body and the face, control by control -- see
  /// character_appearance.dart.
  final Appearance look;

  /// hair2 is the colour of highlights in the hair.
  final Color hair2;

  /// hairModel and browModel are the hair and brows a sculpted body wears
  /// -- see human_wear.dart -- or empty for those its hairstyle and type
  /// suggest.
  final String hairModel;
  final String browModel;

  /// rigPoints is how a sketch's limbs are reshaped point by point -- see
  /// character_rig_points.dart.
  final RigPoints rigPoints;

  /// hairRig is a sketch's hair as strokes -- see character_hair.dart -- or
  /// null for hair drawn as its style draws it.
  final HairRig? hairRig;

  /// type is what kind of character this is -- a woman, a boy, a dog --
  /// which decides what the panel offers it. Null for one saved before
  /// types, which is told by its species and size; see typeOf.
  final CharacterType? type;

  const CharacterDna({
    this.headsTall = 5.5,
    this.build = 0.4,
    this.skin = const Color(0xFFF2C7A5),
    this.hair = const Color(0xFF3B2A20),
    this.hairStyle = HairStyle.short,
    this.eyes = const Color(0xFF5A3B28),
    this.wardrobe = defaultWardrobe,
    this.baseLayer = true,
    this.species = Species.human,
    this.fourLegs = false,
    this.tail = TailKind.none,
    this.wings = WingKind.none,
    this.horns = HornKind.none,
    this.eyeCount = 2,
    this.fangs = false,
    this.spikes = false,
    this.fur2 = const Color(0xFFF6EBDD),
    this.look = Appearance.rest,
    this.hair2 = const Color(0xFFD9A35B),
    this.type,
    this.hairModel = "",
    this.browModel = "",
    this.rigPoints = RigPoints.none,
    this.hairRig,
  });

  /// kind is [type], or what a character saved before types most likely is.
  CharacterType get kind => type ?? CharacterType.guess(this);

  /// defaultWardrobe is a new character's clothes: a hoodie and trousers
  /// over the base layer, and trainers.
  static const List<Garment> defaultWardrobe = [
    ...baseLayer_,
    Garment(GarmentKind.trousers, color: Color(0xFF2F3E5C)),
    Garment(GarmentKind.hoodie, color: Color(0xFF5B9CFF)),
    Garment(GarmentKind.trainers, color: Color(0xFFF2F2F2)),
  ];

  static const double minHeads = 2;
  static const double maxHeads = 8;

  /// worn is what is drawn: the wardrobe, without the base layer when it
  /// is switched off.
  List<Garment> get worn => baseLayer
      ? wardrobe
      : [for (var g in wardrobe) if (g.kind.slot != GarmentSlot.base) g];

  /// wornIn3D is what a body in 3D wears: not a garment that is only what
  /// is drawn by hand -- drawn on a sketch's panels, which a body in 3D has
  /// none of -- which showed as the shell made for its kind (the owner's gap).
  List<Garment> get wornIn3D => [for (var g in worn) if (!g.drawnOnly) g];

  CharacterDna copyWith({
    double? headsTall,
    double? build,
    Color? skin,
    Color? hair,
    HairStyle? hairStyle,
    Color? eyes,
    List<Garment>? wardrobe,
    bool? baseLayer,
    Species? species,
    bool? fourLegs,
    TailKind? tail,
    WingKind? wings,
    HornKind? horns,
    int? eyeCount,
    bool? fangs,
    bool? spikes,
    Color? fur2,
    Appearance? look,
    Color? hair2,
    CharacterType? type,
    String? hairModel,
    String? browModel,
    RigPoints? rigPoints,
    HairRig? hairRig,
    bool noHairRig = false,
  }) =>
      CharacterDna(
        headsTall: (headsTall ?? this.headsTall).clamp(minHeads, maxHeads),
        build: (build ?? this.build).clamp(0.0, 1.0),
        skin: skin ?? this.skin,
        hair: hair ?? this.hair,
        hairStyle: hairStyle ?? this.hairStyle,
        eyes: eyes ?? this.eyes,
        wardrobe: wardrobe ?? this.wardrobe,
        baseLayer: baseLayer ?? this.baseLayer,
        species: species ?? this.species,
        fourLegs: fourLegs ?? this.fourLegs,
        tail: tail ?? this.tail,
        wings: wings ?? this.wings,
        horns: horns ?? this.horns,
        eyeCount: (eyeCount ?? this.eyeCount).clamp(1, 3),
        fangs: fangs ?? this.fangs,
        spikes: spikes ?? this.spikes,
        fur2: fur2 ?? this.fur2,
        look: look ?? this.look,
        hair2: hair2 ?? this.hair2,
        type: type ?? this.type,
        hairModel: hairModel ?? this.hairModel,
        browModel: browModel ?? this.browModel,
        rigPoints: rigPoints ?? this.rigPoints,
        hairRig: noHairRig ? null : (hairRig ?? this.hairRig),
      );

  Map<String, dynamic> toJson() => {
        "heads": headsTall,
        "build": build,
        "skin": colorToJson(skin),
        "hair": colorToJson(hair),
        "hairStyle": hairStyle.name,
        "eyes": colorToJson(eyes),
        "wardrobe": [for (var g in wardrobe) g.toJson()],
        if (!baseLayer) "baseLayer": false,
        if (species != Species.human) "species": species.name,
        if (fourLegs) "fourLegs": true,
        if (tail != TailKind.none) "tail": tail.name,
        if (wings != WingKind.none) "wings": wings.name,
        if (horns != HornKind.none) "horns": horns.name,
        if (eyeCount != 2) "eyeCount": eyeCount,
        if (fangs) "fangs": true,
        if (spikes) "spikes": true,
        "fur2": colorToJson(fur2),
        if (!look.isRest) "look": look.toJson(),
        if (hair2 != const Color(0xFFD9A35B)) "hair2": colorToJson(hair2),
        if (type != null) "type": type!.name,
        if (hairModel.isNotEmpty) "hairModel": hairModel,
        if (browModel.isNotEmpty) "browModel": browModel,
        if (!rigPoints.isEmpty) "rigPoints": rigPoints.toJson(),
        if (hairRig != null) "hairRig": hairRig!.toJson(),
      };

  factory CharacterDna.fromJson(Map<String, dynamic> json) {
    const d = CharacterDna();
    return CharacterDna(
      headsTall: jsonDouble(json["heads"], d.headsTall)
          .clamp(minHeads, maxHeads),
      build: jsonDouble(json["build"], d.build).clamp(0.0, 1.0),
      skin: colorFromJson(json["skin"], d.skin),
      hair: colorFromJson(json["hair"], d.hair),
      hairStyle: HairStyle.fromName(json["hairStyle"] as String?),
      eyes: colorFromJson(json["eyes"], d.eyes),
      wardrobe: json["wardrobe"] is List
          ? [
              for (var g in json["wardrobe"] as List)
                if (Garment.fromJson(g) case var garment?) garment,
            ]
          : _olderClothes(json),
      baseLayer: jsonBool(json["baseLayer"], true),
      species: Species.fromName(json["species"] as String?),
      fourLegs: jsonBool(json["fourLegs"], false),
      tail: TailKind.fromName(json["tail"] as String?),
      wings: WingKind.fromName(json["wings"] as String?),
      horns: HornKind.fromName(json["horns"] as String?),
      eyeCount: jsonInt(json["eyeCount"], 2).clamp(1, 3),
      fangs: jsonBool(json["fangs"], false),
      spikes: jsonBool(json["spikes"], false),
      fur2: colorFromJson(json["fur2"], d.fur2),
      look: Appearance.fromJson(json["look"]),
      hair2: colorFromJson(json["hair2"], d.hair2),
      type: CharacterType.fromName(json["type"] as String?),
      hairModel: jsonString(json["hairModel"], ""),
      browModel: jsonString(json["browModel"], ""),
      rigPoints: RigPoints.fromJson(json["rigPoints"]),
      hairRig: HairRig.fromJson(json["hairRig"]),
    );
  }

  /// _olderClothes is the wardrobe of a character saved before it had one:
  /// a top, bottoms and shoes, each a kind and a colour.
  static List<Garment> _olderClothes(Map<String, dynamic> json) {
    var top = switch (json["top"]) {
      "tee" => GarmentKind.tee,
      "shirt" => GarmentKind.shirt,
      "dress" => GarmentKind.dress,
      _ => GarmentKind.hoodie,
    };
    var bottom = switch (json["bottom"]) {
      "shorts" => GarmentKind.shorts,
      "skirt" => GarmentKind.skirt,
      _ => GarmentKind.trousers,
    };
    return [
      ...baseLayer_,
      if (top != GarmentKind.dress)
        Garment(bottom,
            color: colorFromJson(json["bottomColor"], const Color(0xFF2F3E5C))),
      Garment(top,
          color: colorFromJson(json["topColor"], const Color(0xFF5B9CFF))),
      Garment(GarmentKind.trainers,
          color: colorFromJson(json["shoes"], const Color(0xFFF2F2F2))),
    ];
  }
}

/// CharacterShadow is the shadow a character casts on the ground it
/// stands on.
enum CharacterShadow {
  none("None"),
  soft("Soft"),
  hard("Hard");

  final String label;
  const CharacterShadow(this.label);

  static CharacterShadow fromName(String? name) =>
      values.firstWhere((s) => s.name == name, orElse: () => soft);
}

/// OnStage is where a character stands on a 3D stage: which stage, the spot
/// on its floor in metres, how tall it is, and which way it faces on it.
class OnStage {
  /// stage is the StageElement's id.
  final String stage;
  final double x;
  final double z;

  /// height is how tall the character stands, in metres.
  final double height;

  /// facing is which way round it stands on the floor, in degrees, before
  /// the camera is taken into account.
  final double facing;

  const OnStage(this.stage,
      {this.x = 0, this.z = 0, this.height = 1.7, this.facing = 0});

  OnStage copyWith(
          {double? x, double? z, double? height, double? facing}) =>
      OnStage(stage,
          x: x ?? this.x,
          z: z ?? this.z,
          height: (height ?? this.height).clamp(0.1, 30.0),
          facing: facing ?? this.facing);

  Map<String, dynamic> toJson() =>
      {"stage": stage, "x": x, "z": z, "height": height, "facing": facing};

  static OnStage? fromJson(Object? json) {
    if (json is! Map) return null;
    var id = jsonString(json["stage"], "");
    if (id.isEmpty) return null;
    return OnStage(id,
        x: jsonDouble(json["x"], 0),
        z: jsonDouble(json["z"], 0),
        height: jsonDouble(json["height"], 1.7).clamp(0.1, 30.0),
        facing: jsonDouble(json["facing"], 0));
  }
}

/// BodyKind is what a character's body is made of: drawn flat, as every
/// style draws it, or modelled in 3D.
enum BodyKind {
  /// drawn is the flat drawing: a sketch of the character, each style's
  /// shapes laid on the page.
  drawn("Sketch"),

  /// mannequin is the body sculpted in 3D -- the MakeHuman body made into
  /// this character, once it is downloaded; until then, and for animals, a
  /// smooth mannequin built from the character's proportions and colours.
  /// Called "mannequin" in saved canvases, as it was first.
  mannequin("Sculpted 3D"),

  /// model is a 3D character from a file: a .glb, .gltf or .vrm.
  model("Model");

  final String label;
  const BodyKind(this.label);

  static BodyKind fromName(String? name) =>
      values.firstWhere((k) => k.name == name, orElse: () => drawn);
}

/// ModelShading is how a body in 3D is lit.
enum ModelShading {
  soft("Soft"),

  /// toon is lit in two flat bands, as cel animation is.
  toon("Toon"),

  /// flat is every face of the mesh one shade, as early 3D was.
  flat("Faceted");

  final String label;
  const ModelShading(this.label);

  static ModelShading fromName(String? name) =>
      values.firstWhere((k) => k.name == name, orElse: () => soft);
}

/// CharacterBody is a character's body in 3D, when it has one.
class CharacterBody {
  final BodyKind kind;

  /// modelId is the stored model file -- see CanvasMedia and MediaKind.model
  /// -- and modelName what it was called when it was brought in.
  final String modelId;
  final String modelName;
  final ModelShading shading;

  /// outline draws a line round the figure, as ink round a cel.
  final bool outline;

  const CharacterBody({
    this.kind = BodyKind.drawn,
    this.modelId = "",
    this.modelName = "",
    this.shading = ModelShading.soft,
    this.outline = false,
  });

  bool get inThreeD => kind != BodyKind.drawn;

  CharacterBody copyWith({
    BodyKind? kind,
    String? modelId,
    String? modelName,
    ModelShading? shading,
    bool? outline,
  }) =>
      CharacterBody(
          kind: kind ?? this.kind,
          modelId: modelId ?? this.modelId,
          modelName: modelName ?? this.modelName,
          shading: shading ?? this.shading,
          outline: outline ?? this.outline);

  Map<String, dynamic> toJson() => {
        "kind": kind.name,
        if (modelId.isNotEmpty) "model": modelId,
        if (modelName.isNotEmpty) "modelName": modelName,
        if (shading != ModelShading.soft) "shading": shading.name,
        if (outline) "outline": true,
      };

  static CharacterBody fromJson(Object? json) {
    if (json is! Map) return const CharacterBody();
    return CharacterBody(
        kind: BodyKind.fromName(json["kind"] as String?),
        modelId: jsonString(json["model"], ""),
        modelName: jsonString(json["modelName"], ""),
        shading: ModelShading.fromName(json["shading"] as String?),
        outline: jsonBool(json["outline"], false));
  }

  @override
  bool operator ==(Object other) =>
      other is CharacterBody &&
      other.kind == kind &&
      other.modelId == modelId &&
      other.modelName == modelName &&
      other.shading == shading &&
      other.outline == outline;

  @override
  int get hashCode => Object.hash(kind, modelId, modelName, shading, outline);
}

class CharacterElement extends CanvasElement {
  final CharacterDna dna;
  final CharacterStyle style;

  /// pose is how the character stands when nothing on the timeline says
  /// otherwise. Bones keyed on the track take its place, frame by frame.
  final CharacterPose pose;

  /// face is how the face is set when nothing on the timeline says
  /// otherwise, as [pose] is for the bones.
  final CharacterFace face;

  final CharacterLife life;

  /// motions is the clips laid over the pose -- a walk, a wave -- in the
  /// order they were added. See withMotions.
  final List<MotionClip> motions;

  /// bareView shows the character without its clothes while it is being
  /// designed -- on the stage only. Every picture and video made from the
  /// canvas is dressed, whatever this says.
  final bool bareView;

  /// puppet is the body of the doll it is posed and drawn over -- see
  /// character_puppet.dart -- or null for the character's own.
  final PuppetForm? puppet;

  /// onStage is where it stands on a 3D stage, or null when it is drawn
  /// on the page like any other element.
  final OnStage? onStage;

  final CharacterShadow shadow;

  /// depth is how much nearer and bigger the character looks for being
  /// lower on the page, and further and smaller for being higher: nought
  /// is not at all. What makes a walk into a picture go into it. Not on a
  /// stage, where the camera does this.
  final double depth;

  final ElementAnimation animation;

  /// body is whether it is drawn or in 3D, and in 3D what from.
  final CharacterBody body;

  /// drawings is what is drawn by hand on the sketch, panel by panel -- see
  /// character_drawing.dart -- by panelKey.
  final Map<String, CharacterDrawing> drawings;

  /// drawingFor is what is drawn on the panel turned [turn] and tilted
  /// [tilt]: its own drawing, or, where it has none, the panel opposite's
  /// mirrored. The second is whether it is that mirror.
  (CharacterDrawing, bool) drawingFor(double turn, double tilt) =>
      drawingAt(panelKey(turn, tilt));

  /// drawingAt is the same for the view kept by [key] -- see viewKeyOf --
  /// and, for a view of a pose with nothing drawn on it, its view's.
  (CharacterDrawing, bool) drawingAt(String key) => drawingAtKey(drawings, key);

  /// lookValue is the value of the Appearance slider named [look].
  double lookValue(String look) => switch (Look.fromName(look)) {
        var l? => dna.look[l],
        null => switch (bendOf(look)) {
            var b? => pose[b],
            null => 0,
          },
      };

  /// drawingShown is the panel's drawing as it is drawn: its keyed layers
  /// as their keyforms make them at the sliders' values -- see LayerKeys --
  /// and whether it is the other side's, mirrored.
  (CharacterDrawing, bool) drawingShown(double turn, double tilt) =>
      drawingShownAt(panelKey(turn, tilt));

  (CharacterDrawing, bool) drawingShownAt(String key, {CharacterFace? face}) {
    var (d, mirrored) = drawingAt(key);
    d = keyedAt(d, lookValue);
    // The face's charts at the state it is in, where it is known.
    if (face != null) d = chartedAt(d, (k) => chartKeyOf(k, face));
    return (d, mirrored);
  }

  /// withDrawing is this with [drawing] on the panel turned [turn] and
  /// tilted [tilt]; an empty one takes the panel's own drawing away.
  CharacterElement withDrawing(double turn, double tilt, CharacterDrawing drawing) =>
      withDrawingAt(panelKey(turn, tilt), drawing);

  CharacterElement withDrawingAt(String key, CharacterDrawing drawing) =>
      copyWith(drawings: withDrawingAtKey(drawings, key, drawing));

  /// withoutDrawingAt is this with the view [key]'s own drawing gone, blank
  /// or not: the other side's mirrored again, or the view as it is made.
  CharacterElement withoutDrawingAt(String key) =>
      copyWith(drawings: withoutDrawingAtKey(drawings, key));

  /// views is the views a sketch is drawn from -- see character_views.dart
  /// -- front, side and back to start, and others as they are added.
  final List<CharacterView> views;

  /// inView is [pose] as the sketch is drawn in it: seen from the nearest
  /// view it has.
  CharacterPose inView(CharacterPose pose) =>
      pose.inViews([for (var v in views) if (v.pose == null) v]);

  /// viewKey is the key of the view [pose] is drawn from -- see viewKeyOf:
  /// the nearest view it has, and of those, one of a pose it is in.
  String viewKey(CharacterPose pose) {
    var seen = inView(pose);
    var turn = seen.turn.abs();
    for (var v in views) {
      if (v.pose != null && v.turn == turn && v.tilt == seen.tilt && v.posed != null &&
          pose.near(v.posed!)) {
        return viewKeyOf(seen.turn, seen.tilt, v.pose);
      }
    }
    return panelKey(seen.turn, seen.tilt);
  }

  /// withView is this with [v] added as a view, or -- [on] false -- taken
  /// away. What was drawn on it is kept, for it to come back to.
  CharacterElement withView(CharacterView v, {bool on = true}) {
    var next = [for (var w in views) if (w != v) w];
    if (on) next.add(v);
    if (next.isEmpty) return this;
    next.sort((a, b) => a.tilt != b.tilt
        ? CharacterView.tilts.indexOf(a.tilt).compareTo(CharacterView.tilts.indexOf(b.tilt))
        : a.turn.compareTo(b.turn));
    return copyWith(views: next);
  }

  /// hiddenLayers is the body layers left out of the drawing -- see
  /// character_layers.dart -- by BodyLayer name. A garment's is its own:
  /// Garment.hidden.
  final Set<String> hiddenLayers;

  /// reference is the model sheet it is drawn from in the Character
  /// Studio, cut into its views, or null; palette its own colours, named.
  /// See character_reference.dart.
  final CharacterReference? reference;
  final List<Swatch> palette;

  /// speaksFor is the mixer channel it speaks for, by key, or "": a slot
  /// played on that channel -- a narrator's line -- moves its mouth by the
  /// take's sounds, shows it while it is heard, and sets it talking with
  /// its hands. See CanvasController.spoken.
  final String speaksFor;

  /// characterId is the library character this is a placed copy of, or ""
  /// for one kept only here: see character_asset.dart. Its design is that
  /// character's, written back by the Studio to every copy.
  final String characterId;

  /// outfits are its own outfits, named -- part of its design; outfit the
  /// one it wears in this scene, by name, or "" for the clothes it was
  /// designed in. See [dressed].
  final List<CharacterOutfit> outfits;
  final String outfit;

  /// physics is how its hair follows its movement. See character_physics.dart.
  final HairPhysics physics;

  /// expressions is the feelings made for it, by name. See SavedExpression.
  final List<SavedExpression> expressions;

  /// feel is its walk and run tuned to it, and gameMotions what a game
  /// plays for each thing it does. See character_moves.dart.
  final MotionFeel feel;
  final GameMotions gameMotions;

  /// layerView is what of the sketch is drawn: every layer not hidden,
  /// and with [solo], that one alone, the rest faint behind it.
  LayerView layerView({String? solo}) => LayerView(hidden: {
        ...hiddenLayers,
        for (var (i, g) in dna.wardrobe.indexed)
          if (g.hidden) garmentLayer(i),
      }, solo: solo);

  /// withLayerShown is this with [layer] shown or hidden.
  CharacterElement withLayerShown(String layer, bool shown) {
    if (garmentOfLayer(layer) case var i? when i < dna.wardrobe.length) {
      var wardrobe = [...dna.wardrobe];
      wardrobe[i] = wardrobe[i].copyWith(hidden: !shown);
      return copyWith(dna: dna.copyWith(wardrobe: wardrobe));
    }
    var next = {...hiddenLayers};
    shown ? next.remove(layer) : next.add(layer);
    return copyWith(hiddenLayers: next);
  }

  /// faceRigs is the sketch's face set feature by feature, panel by panel
  /// -- see character_face_rig.dart -- by panelKey.
  final Map<String, FaceRig> faceRigs;

  /// faceRigFor is the face set on the panel turned [turn] and tilted
  /// [tilt]: its own, or the panel opposite's mirrored -- and whether it is
  /// that mirror. See drawingFor.
  (FaceRig, bool) faceRigFor(double turn, double tilt) => faceRigAt(panelKey(turn, tilt));

  (FaceRig, bool) faceRigAt(String key) {
    var (r, mirrored) = atViewKey(faceRigs, key, (r) => r.mirrored);
    return (r ?? FaceRig.none, mirrored);
  }

  /// withFaceRig is this with [rig] on the panel turned [turn] and tilted
  /// [tilt]; an empty one takes the panel's own away.
  CharacterElement withFaceRig(double turn, double tilt, FaceRig rig) =>
      withFaceRigAt(panelKey(turn, tilt), rig);

  CharacterElement withFaceRigAt(String key, FaceRig rig) {
    var next = {...faceRigs};
    if (rig.isEmpty) {
      next.remove(key);
    } else {
      next[key] = rig;
    }
    return copyWith(faceRigs: next);
  }

  const CharacterElement(
    super.base, {
    this.dna = const CharacterDna(),
    this.style = CharacterStyle.featureCartoon,
    this.pose = restPose,
    this.face = CharacterFace.rest,
    this.life = const CharacterLife(),
    this.motions = const [],
    this.bareView = false,
    this.puppet,
    this.onStage,
    this.shadow = CharacterShadow.soft,
    this.depth = 0,
    this.animation = const ElementAnimation(),
    this.body = const CharacterBody(),
    this.drawings = const {},
    this.faceRigs = const {},
    this.hiddenLayers = const {},
    this.views = CharacterView.start,
    this.reference,
    this.palette = const [],
    this.speaksFor = "",
    this.characterId = "",
    this.outfits = const [],
    this.outfit = "",
    this.physics = const HairPhysics(),
    this.expressions = const [],
    this.feel = MotionFeel.asMade,
    this.gameMotions = const GameMotions(),
  });

  /// dressed is this character in the outfit it wears here: its design's
  /// clothes swapped for the outfit's, or itself.
  CharacterElement get dressed {
    if (outfit.isEmpty) return this;
    for (var o in outfits) {
      if (o.name == outfit) {
        return copyWith(dna: dna.copyWith(wardrobe: o.wardrobe));
      }
    }
    return this;
  }

  /// restPose is a new character's stance: arms a little away from the body
  /// and feet a little apart, which reads as standing rather than as a
  /// diagram of a person.
  static const CharacterPose restPose = CharacterPose({
    CharacterBone.upperArmL: 10,
    CharacterBone.upperArmR: -10,
    CharacterBone.foreArmL: -4,
    CharacterBone.foreArmR: 4,
    CharacterBone.thighL: 3,
    CharacterBone.thighR: -3,
  });

  @override
  ElementKind get kind => ElementKind.character;

  // Its reference sheet is a stored picture, kept while it is used.
  @override
  Set<String> get assetIds => {
        ...super.assetIds,
        if (reference case var r?) ...{
          r.assetId,
          if (r.cutout.isNotEmpty) r.cutout,
        },
      };

  /// The model a modelled body is made from is a stored file, kept for as
  /// long as a character uses it.
  @override
  Set<String> get mediaIds =>
      body.modelId.isEmpty ? const {} : {body.modelId};

  /// poseAtFrame is how the character stands on [frame].
  CharacterPose poseAtFrame(int frame) => pose.over(poseAt(frame));

  /// faceAtFrame is how the face is set on [frame]: its controls eased
  /// between keyframes, and its mouth held from the last keyframe that
  /// named one.
  CharacterFace faceAtFrame(int frame) {
    var at = face.over(poseAt(frame));
    var keys = track?.keys;
    if (keys == null) return at;
    double? mouth;
    for (var k in keys) {
      if (k.frame > frame) break;
      mouth = k.values[mouthChannel] ?? mouth;
    }
    if (mouth == null) {
      // Before the first key that names a mouth, that key's mouth holds --
      // as every other channel does before its first keyframe.
      for (var k in keys) {
        if (k.values[mouthChannel] case var m?) {
          mouth = m;
          break;
        }
      }
    }
    return mouth == null ? at : at.withMouth(MouthShape.fromIndex(mouth));
  }

  /// performanceAt is how the character is on [frame] at [frameRate], as it
  /// is drawn: its pose and face, with its motion clips laid over them.
  (CharacterPose, CharacterFace) performanceAt(int frame, int frameRate) =>
      withMotions(poseAtFrame(frame), faceAtFrame(frame), motions, frame,
          frameRate,
          feel: feel);

  /// posedOnTimeline is whether any bone or any part of the face is keyed,
  /// which is what makes a change of pose or face a keyframe rather than a
  /// change of how the character stands.
  bool get posedOnTimeline =>
      track?.keys.any((k) => k.values.keys.any(posingChannel)) ?? false;

  /// mouthKeys is every mouth keyed on the track, in order.
  List<({int frame, MouthShape shape})> get mouthKeys => [
        for (var k in track?.keys ?? const <Keyframe>[])
          if (k.values[mouthChannel] case var m?)
            (frame: k.frame, shape: MouthShape.fromIndex(m)),
      ];

  /// withMouths is this character with its mouth keys from [from] up to
  /// [to] replaced by [mouths] -- the rest of its keyframes, and its mouths
  /// outside that stretch, as they were.
  CharacterElement withMouths(
      List<({int frame, MouthShape shape})> mouths,
      {int from = 0,
      int to = 1 << 30}) {
    var t = track ?? ElementTrack.empty;
    for (var k in t.keys) {
      if (k.frame < from || k.frame >= to) continue;
      if (!k.values.containsKey(mouthChannel)) continue;
      var without = k.withoutValue(mouthChannel);
      t = without.values.isEmpty && !without.posesElement && without.frame != 0
          ? t.withoutFrame(k.frame)
          : t.withKey(without);
    }
    for (var m in mouths) {
      var at = t.keyAt(m.frame) ?? t.restingAt(m.frame);
      t = t.withKey(at.withValue(mouthChannel, m.shape.index.toDouble()));
    }
    return (t.isEmpty ? withBase(clearTrack: true) : withBase(track: t))
        as CharacterElement;
  }

  @override
  CanvasElement rebase(ElementBase base) => CharacterElement(base,
      dna: dna,
      style: style,
      pose: pose,
      face: face,
      life: life,
      motions: motions,
      bareView: bareView,
      puppet: puppet,
      onStage: onStage,
      shadow: shadow,
      depth: depth,
      animation: animation,
      body: body,
      drawings: drawings,
      faceRigs: faceRigs,
      hiddenLayers: hiddenLayers,
      views: views,
      reference: reference,
      palette: palette,
      speaksFor: speaksFor,
      characterId: characterId,
      outfits: outfits,
      outfit: outfit,
      physics: physics,
      expressions: expressions,
      feel: feel,
      gameMotions: gameMotions);

  CharacterElement copyWith({
    CharacterDna? dna,
    CharacterStyle? style,
    CharacterPose? pose,
    CharacterFace? face,
    CharacterLife? life,
    List<MotionClip>? motions,
    bool? bareView,
    PuppetForm? puppet,
    bool ownPuppet = false,
    OnStage? onStage,
    bool offStage = false,
    CharacterShadow? shadow,
    double? depth,
    ElementAnimation? animation,
    CharacterBody? body,
    Map<String, CharacterDrawing>? drawings,
    Map<String, FaceRig>? faceRigs,
    Set<String>? hiddenLayers,
    List<CharacterView>? views,
    CharacterReference? reference,
    bool noReference = false,
    List<Swatch>? palette,
    String? speaksFor,
    String? characterId,
    List<CharacterOutfit>? outfits,
    String? outfit,
    HairPhysics? physics,
    List<SavedExpression>? expressions,
    MotionFeel? feel,
    GameMotions? gameMotions,
  }) =>
      CharacterElement(base,
          dna: dna ?? this.dna,
          style: style ?? this.style,
          pose: pose ?? this.pose,
          face: face ?? this.face,
          life: life ?? this.life,
          motions: motions ?? this.motions,
          bareView: bareView ?? this.bareView,
          puppet: ownPuppet ? null : (puppet ?? this.puppet),
          onStage: offStage ? null : (onStage ?? this.onStage),
          shadow: shadow ?? this.shadow,
          depth: (depth ?? this.depth).clamp(0.0, 2.0),
          animation: animation ?? this.animation,
          body: body ?? this.body,
          drawings: drawings ?? this.drawings,
          faceRigs: faceRigs ?? this.faceRigs,
          hiddenLayers: hiddenLayers ?? this.hiddenLayers,
          views: views ?? this.views,
          reference: noReference ? null : (reference ?? this.reference),
          palette: palette ?? this.palette,
          speaksFor: speaksFor ?? this.speaksFor,
          characterId: characterId ?? this.characterId,
          outfits: outfits ?? this.outfits,
          outfit: outfit ?? this.outfit,
          physics: physics ?? this.physics,
          expressions: expressions ?? this.expressions,
          feel: feel ?? this.feel,
          gameMotions: gameMotions ?? this.gameMotions);

  @override
  Map<String, dynamic> props() => {
        "dna": dna.toJson(),
        if (style != CharacterStyle.featureCartoon) "style": style.name,
        "pose": pose.toJson(),
        if (face.toJson().isNotEmpty) "face": face.toJson(),
        "life": life.toJson(),
        if (motions.isNotEmpty) "motions": [for (var m in motions) m.toJson()],
        if (bareView) "bareView": true,
        if (puppet != null) "puppet": puppet!.toJson(),
        if (onStage != null) "onStage": onStage!.toJson(),
        if (shadow != CharacterShadow.soft) "shadow": shadow.name,
        if (depth != 0) "depth": depth,
        if (animation.any) "anim": animation.toJson(),
        if (body != const CharacterBody()) "body": body.toJson(),
        if (drawings.isNotEmpty)
          "drawings": {for (var e in drawings.entries) e.key: e.value.toJson()},
        if (faceRigs.isNotEmpty)
          "faceRigs": {for (var e in faceRigs.entries) e.key: e.value.toJson()},
        if (hiddenLayers.isNotEmpty) "hiddenLayers": hiddenLayers.toList()..sort(),
        "views": [for (var v in views) v.toJson()],
        if (reference != null) "reference": reference!.toJson(),
        if (palette.isNotEmpty) "palette": [for (var s in palette) s.toJson()],
        if (speaksFor.isNotEmpty) "speaksFor": speaksFor,
        if (characterId.isNotEmpty) "character": characterId,
        if (outfits.isNotEmpty) "outfits": [for (var o in outfits) o.toJson()],
        if (outfit.isNotEmpty) "outfit": outfit,
        if (!physics.isDefault) "physics": physics.toJson(),
        if (expressions.isNotEmpty)
          "expressions": [for (var x in expressions) x.toJson()],
        if (!feel.isDefault) "feel": feel.toJson(),
        if (!gameMotions.isDefault) "gameMotions": gameMotions.toJson(),
      };

  factory CharacterElement.fromJson(Map<String, dynamic> json, ElementBase b) =>
      _withViews(json, CharacterElement(b,
          dna: json["dna"] is Map<String, dynamic>
              ? CharacterDna.fromJson(json["dna"] as Map<String, dynamic>)
              : const CharacterDna(),
          style: CharacterStyle.fromName(json["style"] as String?),
          // Absent is a character saved before it had a stance of its own,
          // which never happens yet -- but an empty map is a character
          // deliberately stood straight, and the two must not be confused.
          pose: json.containsKey("pose")
              ? CharacterPose.fromJson(json["pose"])
              : restPose,
          face: CharacterFace.fromJson(json["face"]),
          life: CharacterLife.fromJson(json["life"]),
          bareView: jsonBool(json["bareView"], false),
          puppet: PuppetForm.fromJson(json["puppet"]),
          onStage: OnStage.fromJson(json["onStage"]),
          shadow: CharacterShadow.fromName(json["shadow"] as String?),
          depth: jsonDouble(json["depth"], 0).clamp(0.0, 2.0),
          motions: [
            if (json["motions"] case List raw)
              for (var m in raw)
                if (MotionClip.fromJson(m) case var clip?) clip,
          ],
          animation: jsonSpec(json["anim"], ElementAnimation.fromJson,
              const ElementAnimation()),
          body: CharacterBody.fromJson(json["body"]),
          drawings: {
            if (json["drawings"] case Map raw)
              for (var e in raw.entries)
                if (e.value is Map<String, dynamic>)
                  "${e.key}": CharacterDrawing.fromJson(e.value as Map<String, dynamic>),
          },
          faceRigs: {
            if (json["faceRigs"] case Map raw)
              for (var e in raw.entries)
                if (FaceRig.fromJson(e.value) case var rig when !rig.isEmpty)
                  "${e.key}": rig,
          },
          hiddenLayers: {
            if (json["hiddenLayers"] case List raw)
              for (var l in raw)
                if (BodyLayer.fromName(l as String?) case var layer?) layer.name,
          },
          reference: CharacterReference.fromJson(json["reference"]),
          palette: [
            if (json["palette"] case List raw)
              for (var s in raw)
                if (Swatch.fromJson(s) case var swatch?) swatch,
          ],
          speaksFor: json["speaksFor"] is String ? json["speaksFor"] as String : "",
          characterId: json["character"] is String ? json["character"] as String : "",
          outfits: [
            if (json["outfits"] case List raw)
              for (var o in raw)
                if (CharacterOutfit.fromJson(o) case var outfit?) outfit,
          ],
          outfit: json["outfit"] is String ? json["outfit"] as String : "",
          physics: HairPhysics.fromJson(json["physics"]),
          expressions: [
            for (var x in json["expressions"] as List? ?? const [])
              if (SavedExpression.fromJson(x) case var made?) made,
          ],
          feel: MotionFeel.fromJson(json["feel"]),
          gameMotions: GameMotions.fromJson(json["gameMotions"])));

  /// _withViews is [e] with the views [json] keeps -- or, for a character
  /// saved before it had them, front, side and back and every panel drawn
  /// on, so nothing drawn goes unseen.
  static CharacterElement _withViews(Map<String, dynamic> json, CharacterElement e) {
    if (json["views"] case List raw) {
      var views = <CharacterView>{
        for (var v in raw)
          if (CharacterView.fromJson(v) case var view?) view,
      };
      return views.isEmpty ? e : e.copyWith(views: views.toList());
    }
    CharacterView? fromKey(String key) {
      var p = key.split(",");
      if (p.length != 2) return null;
      var t = double.tryParse(p[0]), k = double.tryParse(p[1]);
      return t == null || k == null ? null : CharacterView.of(t, k);
    }

    var keys = {
      ...e.drawings.keys,
      ...e.faceRigs.keys,
      for (var g in e.dna.wardrobe) ...g.drawings.keys,
    };
    var views = {...CharacterView.start};
    for (var k in keys) {
      if (fromKey(k) case var v?) views.add(v);
    }
    var out = e;
    for (var v in views) {
      out = out.withView(v);
    }
    return out;
  }
}
