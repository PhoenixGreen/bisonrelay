import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_limits.dart';
import 'package:bruig/plugin_system/canvas/model/colour_map.dart';

// procedural_rings.dart is the Rings background's own settings beyond those
// every generator shares: where rings start, end, and what happens between.

/// RingEdge is what happens at the two ends of a ring's life.
enum RingEdge {
  /// hard is on and off: a ring appears at full strength and vanishes.
  hard("Hard"),

  /// soft rolls it in and out, so rings read as light, not drawn circles.
  soft("Soft");

  final String label;
  const RingEdge(this.label);

  static RingEdge fromName(String? name) =>
      values.firstWhere((e) => e.name == name, orElse: () => soft);
}

/// RingIconPlace is where an icon sits on the ring it belongs to.
enum RingIconPlace {
  /// middle puts one in its ring's middle, sized against it, growing with it.
  middle("In the middle"),

  /// around spaces several along the ring itself.
  around("Around the ring");

  final String label;
  const RingIconPlace(this.label);

  static RingIconPlace fromName(String? name) =>
      values.firstWhere((p) => p.name == name, orElse: () => middle);
}

/// RingDrift is a range each icon around a ring takes its own number from,
/// so the icons scatter. Nought to nought, the default, is no scatter.
class RingDrift {
  /// least and most are the range's ends, in either order, either negative.
  final double least;
  final double most;

  const RingDrift({this.least = 0, this.most = 0});

  /// _resting is whether the range is just [rest], the no-scatter value:
  /// nought where the number is added, one where it multiplies.
  bool _resting(double rest) => least == rest && most == rest;

  bool get _none => _resting(0);

  /// at is the number for one icon, given its own roll of nought to one.
  double at(double roll) => least + (most - least) * roll.clamp(0.0, 1.0);

  /// _within is this range clamped, for numbers read back that must stay
  /// meaningful (a fade share of nought draws nothing).
  RingDrift _within(double lowest, double highest) => RingDrift(
        least: least.clamp(lowest, highest),
        most: most.clamp(lowest, highest),
      );

  RingDrift copyWith({double? least, double? most}) =>
      RingDrift(least: least ?? this.least, most: most ?? this.most);

  List<double> toJson() => [least, most];

  factory RingDrift.fromJson(dynamic json, {double rest = 0}) =>
      json is List && json.length >= 2
          ? RingDrift(
              least: jsonDouble(json[0], rest),
              most: jsonDouble(json[1], rest),
            )
          : RingDrift(least: rest, most: rest);
}

/// RingPick is one more picture an icon may be drawn as; each place picks at
/// random by weight (two twice as often as one, nought never).
class RingPick {
  final String asset;
  final double weight;

  const RingPick({this.asset = "", this.weight = 1});

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = RingPick();

  RingPick copyWith({String? asset, double? weight}) =>
      RingPick(asset: asset ?? this.asset, weight: weight ?? this.weight);

  Map<String, dynamic> toJson() => {
        "asset": asset,
        if (weight != _defaults.weight) "weight": weight,
      };

  factory RingPick.fromJson(Map<String, dynamic> json) => RingPick(
        asset: jsonId(json["asset"], _defaults.asset),
        weight: jsonDouble(json["weight"], _defaults.weight).clamp(0, 100),
      );
}

/// RingIcon is a picture carried by a ring. It takes the ring's place, size
/// and fade, so it arrives, swells and dissolves with it.
class RingIcon {
  /// asset is a picture in the canvas's own store: a drawing or a bitmap.
  final String asset;

  /// ring is which ring carries it, from one; past the last ring it is not
  /// drawn. Nought ties it to the movement instead: it lives one run, sized
  /// against the page, so with both fades held it stays while rings pass.
  final int ring;

  final RingIconPlace place;

  /// count is how many are spaced around the ring ([RingIconPlace.around]).
  final int count;

  /// size is a fraction of its ring's radius.
  final double size;

  /// tinted paints it in one colour, [tint], rather than its own.
  final bool tinted;
  final Color tint;

  /// turn is extra rotation in degrees; icons around a ring already face out.
  final double turn;

  /// turnMost is how far [turn] and [driftTurn] reach either way, in
  /// degrees, and driftMost and driftSizeMost how far [driftWhen] and
  /// [driftWhere] (a life, a gap) and [driftSize] do: the panel's ranges.
  static const double turnMost = 360, driftMost = 1, driftSizeMost = 4;

  /// The drift ranges are how far each icon around a ring may differ from
  /// the rest (see [RingDrift]). driftWhen is in ring lives, so an icon
  /// arrives at its own moment; driftWhere is in gaps between icons;
  /// driftSize is added to one; driftTurn is in degrees.
  ///
  /// driftFade is a share of the ring's strength, not an offset: an offset
  /// could not brighten a ring at full strength, and a share never lifts an
  /// icon above its ring, so a fade out still reaches nothing.
  final RingDrift driftWhen;
  final RingDrift driftWhere;
  final RingDrift driftSize;
  final RingDrift driftTurn;
  final RingDrift driftFade;

  /// also is more pictures this one may be drawn as (see [RingPick]);
  /// [weight] is how often [asset] itself comes up.
  final List<RingPick> also;
  final double weight;

  /// opacity, smallest and largest override what the icon takes from its
  /// ring; null inherits. opacity replaces the ring's strength, so a picture
  /// can sit steadily behind rings; smallest and largest hold its size
  /// between two fractions of the page.
  final double? opacity;
  final double? smallest;
  final double? largest;

  /// holdIn and holdOut leave out the ring's arrival or departure: there from
  /// the first frame, or staying once arrived.
  final bool holdIn;
  final bool holdOut;

  /// firstRunOnly draws it only in the movement's first run, like a title.
  final bool firstRunOnly;

  const RingIcon({
    this.asset = "",
    this.ring = 1,
    this.place = RingIconPlace.middle,
    this.count = 6,
    this.size = 0.5,
    this.tinted = false,
    this.tint = const Color(0xFFFFFFFF),
    this.turn = 0,
    this.driftWhen = const RingDrift(),
    this.driftWhere = const RingDrift(),
    this.driftSize = const RingDrift(),
    this.driftTurn = const RingDrift(),
    this.driftFade = const RingDrift(least: 1, most: 1),
    this.also = const [],
    this.weight = 1,
    this.opacity,
    this.smallest,
    this.largest,
    this.holdIn = false,
    this.holdOut = false,
    this.firstRunOnly = false,
  });

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = RingIcon();

  RingIcon copyWith({
    String? asset,
    int? ring,
    RingIconPlace? place,
    int? count,
    double? size,
    bool? tinted,
    Color? tint,
    double? turn,
    RingDrift? driftWhen,
    RingDrift? driftWhere,
    RingDrift? driftSize,
    RingDrift? driftTurn,
    RingDrift? driftFade,
    List<RingPick>? also,
    double? weight,
    // The nullable fields take a set flag: null is a real value here.
    bool setOpacity = false,
    double? opacity,
    bool setSmallest = false,
    double? smallest,
    bool setLargest = false,
    double? largest,
    bool? holdIn,
    bool? holdOut,
    bool? firstRunOnly,
  }) =>
      RingIcon(
        asset: asset ?? this.asset,
        ring: ring ?? this.ring,
        place: place ?? this.place,
        count: count ?? this.count,
        size: size ?? this.size,
        tinted: tinted ?? this.tinted,
        tint: tint ?? this.tint,
        turn: turn ?? this.turn,
        driftWhen: driftWhen ?? this.driftWhen,
        driftWhere: driftWhere ?? this.driftWhere,
        driftSize: driftSize ?? this.driftSize,
        driftTurn: driftTurn ?? this.driftTurn,
        driftFade: driftFade ?? this.driftFade,
        also: also ?? this.also,
        weight: weight ?? this.weight,
        opacity: setOpacity ? opacity : this.opacity,
        smallest: setSmallest ? smallest : this.smallest,
        largest: setLargest ? largest : this.largest,
        holdIn: holdIn ?? this.holdIn,
        holdOut: holdOut ?? this.holdOut,
        firstRunOnly: firstRunOnly ?? this.firstRunOnly,
      );

  /// mapColours maps the icon's tint, shown only while it is [tinted] (as it
  /// is saved).
  RingIcon mapColours(ColourMap f) {
    var next = f(tint, shown: tinted);
    return next == tint ? this : copyWith(tint: next);
  }

  Map<String, dynamic> toJson() => {
        "asset": asset,
        "ring": ring,
        "place": place.name,
        "count": count,
        "size": size,
        if (tinted) "tinted": true,
        if (tinted) "tint": colorToJson(tint),
        if (turn != _defaults.turn) "turn": turn,
        if (!driftWhen._none) "driftWhen": driftWhen.toJson(),
        if (!driftWhere._none) "driftWhere": driftWhere.toJson(),
        if (!driftSize._none) "driftSize": driftSize.toJson(),
        if (!driftTurn._none) "driftTurn": driftTurn.toJson(),
        // A key of its own: older files kept an offset under the old key,
        // and those numbers read as a share would hide the icon.
        if (!driftFade._resting(1)) "fadeShare": driftFade.toJson(),
        if (also.isNotEmpty) "also": [for (var pick in also) pick.toJson()],
        if (weight != _defaults.weight) "weight": weight,
        if (opacity != null) "opacity": opacity,
        if (smallest != null) "smallest": smallest,
        if (largest != null) "largest": largest,
        if (holdIn) "holdIn": true,
        if (holdOut) "holdOut": true,
        if (firstRunOnly) "firstRunOnly": true,
      };

  factory RingIcon.fromJson(Map<String, dynamic> json) => RingIcon(
        asset: jsonId(json["asset"], _defaults.asset),
        ring: jsonInt(json["ring"], _defaults.ring).clamp(0, 200),
        place: RingIconPlace.fromName(jsonStr(json["place"])),
        count: jsonInt(json["count"], _defaults.count).clamp(1, 60),
        size: jsonDouble(json["size"], _defaults.size).clamp(0.01, 4),
        tinted: jsonBool(json["tinted"], false),
        tint: colorFromJson(json["tint"], _defaults.tint),
        turn:
            jsonDouble(json["turn"], _defaults.turn).clamp(-turnMost, turnMost),
        driftWhen: RingDrift.fromJson(json["driftWhen"])
            ._within(-driftMost, driftMost),
        driftWhere: RingDrift.fromJson(json["driftWhere"])
            ._within(-driftMost, driftMost),
        driftSize: RingDrift.fromJson(json["driftSize"])
            ._within(-driftSizeMost, driftSizeMost),
        driftTurn:
            RingDrift.fromJson(json["driftTurn"])._within(-turnMost, turnMost),
        driftFade: RingDrift.fromJson(json["fadeShare"], rest: 1)._within(0, 1),
        also: jsonObjects(json["also"], RingPick.fromJson, most: maxRingPicks),
        weight: jsonDouble(json["weight"], _defaults.weight).clamp(0, 100),
        opacity: json["opacity"] == null
            ? null
            : jsonDouble(json["opacity"], 1).clamp(0.0, 1.0),
        smallest: json["smallest"] == null
            ? null
            : jsonDouble(json["smallest"], 0).clamp(0.0, 4.0),
        largest: json["largest"] == null
            ? null
            : jsonDouble(json["largest"], 1).clamp(0.0, 4.0),
        holdIn: jsonBool(json["holdIn"], false),
        holdOut: jsonBool(json["holdOut"], false),
        firstRunOnly: jsonBool(json["firstRunOnly"], false),
      );
}

/// RingSpec is the Rings style's own settings.
class RingSpec {
  /// count is how many rings are on the page at once.
  final int count;

  /// width is each ring's thickness, a fraction of the shorter side.
  final double width;

  /// from and to are where a ring is born and dies, outwards: nought the
  /// page's middle, one the far corner (off the picture).
  final double from;
  final double to;

  /// centreX and centreY are where rings come from, across and down the page:
  /// from centreLeast to centreMost, a half page off it either side.
  final double centreX;
  final double centreY;
  static const double centreLeast = -0.5, centreMost = 1.5;

  /// inward runs it backwards: rings shrink towards the middle.
  final bool inward;

  /// spacing bunches the rings towards their start (below a half) or end
  /// (above); a half spaces them evenly.
  final double spacing;

  /// spacingJitter, widthJitter and colorJitter are how much each ring may
  /// differ from the next in place, thickness and colour.
  final double spacingJitter;
  final double widthJitter;
  final double colorJitter;

  /// accentEvery is how often a ring is in the accent colour; nought never.
  final int accentEvery;

  /// buildUp opens the animation on an empty screen, rings arriving one at a
  /// time. Read only when animated: a still shows the full set.
  final bool buildUp;

  /// fadeIn and fadeOut are the fractions of a ring's travel spent arriving
  /// and leaving; edge is a roll or a switch. About a third each by default,
  /// the least that reads as a fade: a young ring is only a few pixels
  /// across, so a shorter fade ends before it can be seen.
  final double fadeIn;
  final double fadeOut;
  final RingEdge edge;

  /// noise wobbles a ring's own outline, so it is drawn rather than struck.
  final double noise;

  /// glitch knocks slices of a ring sideways.
  final double glitch;

  /// distortion squashes the rings into ellipses and leans them over.
  final double distortion;

  /// grunge eats the stroke away: gaps, speckles, a line thinning out.
  final double grunge;

  final List<RingIcon> icons;

  const RingSpec({
    this.count = 12,
    this.width = 0.004,
    this.from = 0.05,
    this.to = 1,
    this.centreX = 0.5,
    this.centreY = 0.5,
    this.inward = false,
    this.spacing = 0.5,
    this.spacingJitter = 0,
    this.widthJitter = 0,
    this.colorJitter = 0,
    this.accentEvery = 5,
    this.buildUp = true,
    this.fadeIn = 0.35,
    this.fadeOut = 0.35,
    this.edge = RingEdge.soft,
    this.noise = 0,
    this.glitch = 0,
    this.distortion = 0,
    this.grunge = 0,
    this.icons = const [],
  });

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = RingSpec();

  RingSpec copyWith({
    int? count,
    double? width,
    double? from,
    double? to,
    double? centreX,
    double? centreY,
    bool? inward,
    double? spacing,
    double? spacingJitter,
    double? widthJitter,
    double? colorJitter,
    int? accentEvery,
    bool? buildUp,
    double? fadeIn,
    double? fadeOut,
    RingEdge? edge,
    double? noise,
    double? glitch,
    double? distortion,
    double? grunge,
    List<RingIcon>? icons,
  }) =>
      RingSpec(
        count: count ?? this.count,
        width: width ?? this.width,
        from: from ?? this.from,
        to: to ?? this.to,
        centreX: centreX ?? this.centreX,
        centreY: centreY ?? this.centreY,
        inward: inward ?? this.inward,
        spacing: spacing ?? this.spacing,
        spacingJitter: spacingJitter ?? this.spacingJitter,
        widthJitter: widthJitter ?? this.widthJitter,
        colorJitter: colorJitter ?? this.colorJitter,
        accentEvery: accentEvery ?? this.accentEvery,
        buildUp: buildUp ?? this.buildUp,
        fadeIn: fadeIn ?? this.fadeIn,
        fadeOut: fadeOut ?? this.fadeOut,
        edge: edge ?? this.edge,
        noise: noise ?? this.noise,
        glitch: glitch ?? this.glitch,
        distortion: distortion ?? this.distortion,
        grunge: grunge ?? this.grunge,
        icons: icons ?? this.icons,
      );

  RingSpec mapColours(ColourMap f) {
    var next = mappedList(icons, (i) => i.mapColours(f));
    return identical(next, icons) ? this : copyWith(icons: next);
  }

  /// ageOf is how far through its life ring [index] is at [t], in lives;
  /// negative before birth while building up. Rings are a life/[count] apart.
  double ageOf(int index, double t, {double jitter = 0}) {
    var many = count <= 0 ? 1 : count;
    return t - (index + jitter) / many;
  }

  /// spread is where ring [index] is in its travel: nought born, one dying.
  double spread(int index, double t, {double jitter = 0}) {
    var wrapped = ageOf(index, t, jitter: jitter) % 1;
    return wrapped < 0 ? wrapped + 1 : wrapped;
  }

  /// alphaAt is how strongly a ring shows at [through]. [arriving] and
  /// [leaving] are false for an icon holding one end ([RingIcon.holdIn]).
  double alphaAt(double through, {bool arriving = true, bool leaving = true}) {
    // The weaker of the two ends wins, so fades that overlap both apply.
    var came =
        arriving && fadeIn > 0 ? (through / fadeIn).clamp(0.0, 1.0) : 1.0;
    var goes = leaving && fadeOut > 0
        ? ((1 - through) / fadeOut).clamp(0.0, 1.0)
        : 1.0;
    var on = math.min(came, goes);
    if (edge == RingEdge.hard) return on <= 0 ? 0 : 1;
    // Smoothed at both ends, so a ring eases in and out, not linearly.
    return on * on * (3 - 2 * on);
  }

  Map<String, dynamic> toJson() => {
        "count": count,
        "width": width,
        "from": from,
        "to": to,
        "cx": centreX,
        "cy": centreY,
        if (inward) "inward": true,
        "spacing": spacing,
        if (spacingJitter != _defaults.spacingJitter)
          "spacingJitter": spacingJitter,
        if (widthJitter != _defaults.widthJitter) "widthJitter": widthJitter,
        if (colorJitter != _defaults.colorJitter) "colorJitter": colorJitter,
        "accentEvery": accentEvery,
        if (!buildUp) "buildUp": false,
        "fadeIn": fadeIn,
        "fadeOut": fadeOut,
        "edge": edge.name,
        if (noise != _defaults.noise) "noise": noise,
        if (glitch != _defaults.glitch) "glitch": glitch,
        if (distortion != _defaults.distortion) "distortion": distortion,
        if (grunge != _defaults.grunge) "grunge": grunge,
        if (icons.isNotEmpty) "icons": [for (var icon in icons) icon.toJson()],
      };

  factory RingSpec.fromJson(Map<String, dynamic> json) => RingSpec(
        count: jsonInt(json["count"], _defaults.count).clamp(1, 200),
        width: jsonDouble(json["width"], _defaults.width).clamp(0.0005, 0.2),
        from: jsonDouble(json["from"], _defaults.from).clamp(0.0, 2.0),
        to: jsonDouble(json["to"], _defaults.to).clamp(0.0, 2.0),
        centreX: jsonDouble(json["cx"], _defaults.centreX)
            .clamp(centreLeast, centreMost),
        centreY: jsonDouble(json["cy"], _defaults.centreY)
            .clamp(centreLeast, centreMost),
        inward: jsonBool(json["inward"], false),
        spacing:
            jsonDouble(json["spacing"], _defaults.spacing).clamp(0.05, 0.95),
        spacingJitter:
            jsonDouble(json["spacingJitter"], _defaults.spacingJitter)
                .clamp(0.0, 1.0),
        widthJitter: jsonDouble(json["widthJitter"], _defaults.widthJitter)
            .clamp(0.0, 1.0),
        colorJitter: jsonDouble(json["colorJitter"], _defaults.colorJitter)
            .clamp(0.0, 1.0),
        accentEvery:
            jsonInt(json["accentEvery"], _defaults.accentEvery).clamp(0, 50),
        buildUp: jsonBool(json["buildUp"], true),
        fadeIn: jsonDouble(json["fadeIn"], _defaults.fadeIn).clamp(0.0, 1.0),
        fadeOut: jsonDouble(json["fadeOut"], _defaults.fadeOut).clamp(0.0, 1.0),
        edge: RingEdge.fromName(jsonStr(json["edge"])),
        noise: jsonDouble(json["noise"], _defaults.noise).clamp(0.0, 1.0),
        glitch: jsonDouble(json["glitch"], _defaults.glitch).clamp(0.0, 1.0),
        distortion: jsonDouble(json["distortion"], _defaults.distortion)
            .clamp(0.0, 1.0),
        grunge: jsonDouble(json["grunge"], _defaults.grunge).clamp(0.0, 1.0),
        icons:
            jsonObjects(json["icons"], RingIcon.fromJson, most: maxRingIcons),
      );
}
