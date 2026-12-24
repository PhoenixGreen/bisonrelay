import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/backdrop.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/colour_map.dart';
import 'package:bruig/plugin_system/canvas/model/json_read.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_params.dart'
    show Amount;
import 'package:bruig/plugin_system/canvas/model/procedural_spec.dart';

// cameraChannel: the same "cam." channels a stage's camera is keyed on.
import 'package:bruig/plugin_system/canvas/model/stage_camera.dart'
    show cameraChannel;
import 'package:flutter/foundation.dart' show listEquals;

// parallax_scenery.dart is a parallax background: layers of scenery each
// moving a different amount with the camera, after Godot's Parallax2D (a
// scroll scale, a repeat, an autoscroll). Like a stage it is a kind of
// background (backdrop.dart), carried by the canvas's background or a
// Background element; its camera is keyed as "cam." channels on the
// carrier's track, which stay keyframes when tracks become clips.

/// ParallaxAmounts is the range of each of the scenery's numbers, said once
/// for both what its panel offers and what an edit or a saved one is held
/// to: a received camera or drift out past them would move a layer
/// further than a number can say.
abstract final class ParallaxAmounts {
  /// camera is how far the camera travels across or down, in design units;
  /// zoom how far it is zoomed in.
  static const camera = Amount(-100000, 100000);
  static const zoom = Amount(0.25, 8);

  /// height and amount are a share of the page and of the most.
  static const height = Amount(0.02, 1);
  static const amount = Amount(0, 1);

  /// scroll is a layer's share of the camera's move.
  static const scroll = Amount(-4, 4);

  /// drift is design units a second, offset design units.
  static const drift = Amount(-2000, 2000);
  static const offset = Amount(-10000, 10000);

  /// size is a tile's width against the page's: a tiny one is thousands of
  /// tiles.
  static const size = Amount(0.1, 8);
  static const opacity = Amount(0, 1);
}

/// ParallaxCamera is where the camera is looking: how far it has travelled
/// across and down the scene, in design units, and how far it is zoomed in.
class ParallaxCamera {
  final double x;
  final double y;
  final double zoom;

  const ParallaxCamera({this.x = 0, this.y = 0, this.zoom = 1});

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = ParallaxCamera();

  ParallaxCamera copyWith({double? x, double? y, double? zoom}) =>
      ParallaxCamera(
          x: ParallaxAmounts.camera.hold(x ?? this.x),
          y: ParallaxAmounts.camera.hold(y ?? this.y),
          zoom: ParallaxAmounts.zoom.hold(zoom ?? this.zoom));

  @override
  bool operator ==(Object other) =>
      other is ParallaxCamera &&
      other.x == x &&
      other.y == y &&
      other.zoom == zoom;

  @override
  int get hashCode => Object.hash(x, y, zoom);

  ParallaxCamera _over(Keyframe frame) {
    var v = frame.values;
    if (v.isEmpty) return this;
    return copyWith(
        x: v[cameraChannel("x")],
        y: v[cameraChannel("y")],
        zoom: v[cameraChannel("zoom")]);
  }

  Map<String, double> get channels => {
        cameraChannel("x"): x,
        cameraChannel("y"): y,
        cameraChannel("zoom"): zoom,
      };

  Map<String, dynamic> toJson() => {"x": x, "y": y, "zoom": zoom};

  factory ParallaxCamera.fromJson(Object? json) {
    if (json is! Map) return _defaults;
    return _defaults.copyWith(
        x: jsonDouble(json["x"], _defaults.x),
        y: jsonDouble(json["y"], _defaults.y),
        zoom: jsonDouble(json["zoom"], _defaults.zoom));
  }
}

/// SceneryKind is what one layer is: scenery drawn from its settings, a
/// picture, or one of the generated patterns.
enum SceneryKind {
  sky("Sky"),
  clouds("Clouds"),
  mountains("Mountains"),
  hills("Hills"),
  trees("Trees"),
  city("City"),
  ground("Ground"),
  picture("Picture"),
  pattern("Pattern");

  final String label;
  const SceneryKind(this.label);

  static SceneryKind fromName(String? name) =>
      values.firstWhere((k) => k.name == name, orElse: () => hills);

  /// drawn is whether it is drawn from settings, not a picture or pattern.
  bool get drawn => this != picture && this != pattern;

  /// silhouette is whether it is a shape standing on the bottom of its band:
  /// what [ParallaxLayer.height] is the height of.
  bool get silhouette =>
      this == mountains ||
      this == hills ||
      this == trees ||
      this == city ||
      this == ground;
}

/// LayerAnchor is where a layer sits in the page when it is shorter than
/// it: along the bottom, as hills and ground do, the top, or over all of it.
enum LayerAnchor {
  fill("Fill"),
  bottom("Bottom"),
  top("Top");

  final String label;
  const LayerAnchor(this.label);

  static LayerAnchor fromName(String? name) =>
      values.firstWhere((a) => a.name == name, orElse: () => fill);
}

class ParallaxLayer {
  final String name;
  final SceneryKind kind;

  /// color and color2 are its colours: a silhouette's fill and the haze at
  /// its top; a sky's top and its horizon; the clouds' light and shade.
  final Color color;
  final Color color2;

  /// height is how tall a silhouette stands, as a share of the page; amount
  /// is how rough a ridge is, how many trees or buildings, how many clouds.
  final double height;
  final double amount;
  final int seed;

  /// assetId is a picture layer's picture; spec a pattern layer's pattern.
  final String assetId;
  final ProceduralSpec spec;

  /// scrollX and scrollY are how far it moves for each design unit the
  /// camera moves: Godot's scroll scale. 0 is pinned to the screen, 1 the
  /// ground the camera travels over, more than 1 passing in front.
  final double scrollX;
  final double scrollY;

  /// repeatX and repeatY are whether it goes on for ever that way.
  final bool repeatX;
  final bool repeatY;

  /// autoX and autoY are its own drift, in design units a second.
  final double autoX;
  final double autoY;

  /// loopDrift evens that drift to a whole number of tiles each time the
  /// timeline loops, so a cloud comes back where it was rather than jumping.
  final bool loopDrift;

  /// offset moves it from where it would be, in design units.
  final Offset offset;

  /// size scales its tile: one page across, times this.
  final double size;
  final LayerAnchor anchor;
  final double opacity;
  final bool visible;

  const ParallaxLayer({
    this.name = "",
    this.kind = SceneryKind.hills,
    this.color = const Color(0xFF6A9C5A),
    this.color2 = const Color(0xFFB7D7A8),
    this.height = 0.35,
    this.amount = 0.5,
    this.seed = 1,
    this.assetId = "",
    this.spec = const ProceduralSpec(),
    this.scrollX = 0.5,
    this.scrollY = 0.5,
    this.repeatX = true,
    this.repeatY = false,
    this.autoX = 0,
    this.autoY = 0,
    this.loopDrift = true,
    this.offset = Offset.zero,
    this.size = 1,
    this.anchor = LayerAnchor.bottom,
    this.opacity = 1,
    this.visible = true,
  });

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = ParallaxLayer();

  String get title => name.isNotEmpty ? name : kind.label;

  /// shown is whether it is drawn: not hidden, nor faded past seeing.
  bool get shown => visible && opacity > 0.002;

  /// identity is the saved form written out: what makes two equal, and what
  /// the drawn scenery is kept under. Worked out once a layer (layers never
  /// change); a const one cannot hold it, so an Expando does.
  String get identity => _identities[this] ??= "${toJson()}";
  static final _identities = Expando<String>("parallaxLayerIdentity");

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ParallaxLayer && other.identity == identity;

  @override
  int get hashCode => identity.hashCode;

  ParallaxLayer copyWith({
    String? name,
    SceneryKind? kind,
    Color? color,
    Color? color2,
    double? height,
    double? amount,
    int? seed,
    String? assetId,
    ProceduralSpec? spec,
    double? scrollX,
    double? scrollY,
    bool? repeatX,
    bool? repeatY,
    double? autoX,
    double? autoY,
    bool? loopDrift,
    Offset? offset,
    double? size,
    LayerAnchor? anchor,
    double? opacity,
    bool? visible,
  }) =>
      ParallaxLayer(
        name: name ?? this.name,
        kind: kind ?? this.kind,
        color: color ?? this.color,
        color2: color2 ?? this.color2,
        height: ParallaxAmounts.height.hold(height ?? this.height),
        amount: ParallaxAmounts.amount.hold(amount ?? this.amount),
        seed: seed ?? this.seed,
        assetId: assetId ?? this.assetId,
        spec: spec ?? this.spec,
        scrollX: ParallaxAmounts.scroll.hold(scrollX ?? this.scrollX),
        scrollY: ParallaxAmounts.scroll.hold(scrollY ?? this.scrollY),
        repeatX: repeatX ?? this.repeatX,
        repeatY: repeatY ?? this.repeatY,
        autoX: ParallaxAmounts.drift.hold(autoX ?? this.autoX),
        autoY: ParallaxAmounts.drift.hold(autoY ?? this.autoY),
        loopDrift: loopDrift ?? this.loopDrift,
        offset: offset == null
            ? this.offset
            : Offset(ParallaxAmounts.offset.hold(offset.dx),
                ParallaxAmounts.offset.hold(offset.dy)),
        size: ParallaxAmounts.size.hold(size ?? this.size),
        anchor: anchor ?? this.anchor,
        opacity: ParallaxAmounts.opacity.hold(opacity ?? this.opacity),
        visible: visible ?? this.visible,
      );

  /// mapColours maps the layer's two colours, shown only for scenery drawn
  /// from settings, and its pattern, shown only for a pattern layer; all
  /// hidden while the layer is hidden or wholly faded. Its two colours are
  /// saved for every kind, its pattern only for a pattern layer.
  ParallaxLayer mapColours(ColourMap f) {
    var g = f.shownOnlyIf(visible && opacity > 0);
    var p = ColourPass(g);
    var color = p(this.color, shown: kind.drawn);
    var color2 = p(this.color2, shown: kind.drawn);
    var spec = p.part(this.spec,
        (s) => s.mapColours(g.shownOnlyIf(kind == SceneryKind.pattern)));
    if (!p.changed) return this;
    return copyWith(color: color, color2: color2, spec: spec);
  }

  Map<String, dynamic> toJson() => {
        if (name.isNotEmpty) "name": name,
        "kind": kind.name,
        "color": colorToJson(color),
        "color2": colorToJson(color2),
        "height": height,
        "amount": amount,
        "seed": seed,
        if (assetId.isNotEmpty) "asset": assetId,
        if (kind == SceneryKind.pattern) "spec": spec.toJson(),
        "scrollX": scrollX,
        "scrollY": scrollY,
        if (repeatX != _defaults.repeatX) "repeatX": repeatX,
        if (repeatY != _defaults.repeatY) "repeatY": repeatY,
        if (autoX != _defaults.autoX) "autoX": autoX,
        if (autoY != _defaults.autoY) "autoY": autoY,
        if (!loopDrift) "freeDrift": true,
        if (offset != _defaults.offset) "offset": [offset.dx, offset.dy],
        if (size != _defaults.size) "size": size,
        "anchor": anchor.name,
        if (opacity != _defaults.opacity) "opacity": opacity,
        if (!visible) "visible": false,
      };

  factory ParallaxLayer.fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return _defaults;
    var off = json["offset"];
    var (dx, dy) =
        off is List && off.length == 2 ? (off[0], off[1]) : (null, null);
    return _defaults.copyWith(
      name: jsonLabel(json["name"], _defaults.name),
      kind: SceneryKind.fromName(jsonStr(json["kind"])),
      color: colorFromJson(json["color"], _defaults.color),
      color2: colorFromJson(json["color2"], _defaults.color2),
      height: jsonDouble(json["height"], _defaults.height),
      amount: jsonDouble(json["amount"], _defaults.amount),
      seed: jsonInt(json["seed"], _defaults.seed),
      assetId: jsonId(json["asset"], _defaults.assetId),
      spec: jsonSpec(json["spec"], ProceduralSpec.fromJson, _defaults.spec),
      scrollX: jsonDouble(json["scrollX"], _defaults.scrollX),
      scrollY: jsonDouble(json["scrollY"], _defaults.scrollY),
      repeatX: jsonBool(json["repeatX"], _defaults.repeatX),
      repeatY: jsonBool(json["repeatY"], _defaults.repeatY),
      autoX: jsonDouble(json["autoX"], _defaults.autoX),
      autoY: jsonDouble(json["autoY"], _defaults.autoY),
      loopDrift: json["freeDrift"] != true,
      offset: Offset(jsonDouble(dx, 0), jsonDouble(dy, 0)),
      size: jsonDouble(json["size"], _defaults.size),
      anchor: LayerAnchor.fromName(jsonStr(json["anchor"])),
      opacity: jsonDouble(json["opacity"], _defaults.opacity),
      visible: jsonBool(json["visible"], _defaults.visible),
    );
  }
}

/// greenHills is the scenery a background first becomes (see
/// [ParallaxScenery.initial]) and the first of the looks: green hills under
/// a sky with drifting cloud.
const List<ParallaxLayer> greenHills = [
  ParallaxLayer(
      kind: SceneryKind.sky,
      color: Color(0xFF7FBCEB),
      color2: Color(0xFFE2F3FB),
      amount: 0.5,
      scrollX: 0,
      scrollY: 0,
      anchor: LayerAnchor.fill),
  ParallaxLayer(
      kind: SceneryKind.clouds,
      color: Color(0xFFFFFFFF),
      color2: Color(0xFFDCE7EF),
      amount: 0.4,
      scrollX: 0.08,
      scrollY: 0.05,
      autoX: -6,
      anchor: LayerAnchor.fill),
  ParallaxLayer(
      kind: SceneryKind.mountains,
      color: Color(0xFF8CA7BF),
      color2: Color(0xFFDDE8F0),
      height: 0.5,
      amount: 0.55,
      seed: 3,
      scrollX: 0.15),
  ParallaxLayer(
      kind: SceneryKind.hills,
      color: Color(0xFF7DAE63),
      color2: Color(0xFFA9CF8E),
      height: 0.34,
      seed: 5,
      scrollX: 0.4),
  ParallaxLayer(
      kind: SceneryKind.hills,
      color: Color(0xFF4F8A3C),
      color2: Color(0xFF6EA552),
      height: 0.22,
      amount: 0.3,
      seed: 8,
      scrollX: 0.7),
  ParallaxLayer(
      kind: SceneryKind.ground,
      color: Color(0xFF3A6A2C),
      color2: Color(0xFF5A8F44),
      height: 0.09,
      scrollX: 1,
      scrollY: 1),
];

/// maxParallaxLayers is as many layers as one parallax background has.
const int maxParallaxLayers = 12;

/// ParallaxScenery is a parallax background's camera and layers. Its
/// carrier gives it a box to fill and a track for its camera's keys.
class ParallaxScenery {
  final ParallaxCamera camera;
  final List<ParallaxLayer> layers;

  const ParallaxScenery(
      {this.camera = const ParallaxCamera(), this.layers = const []});

  /// initial is the scenery a background that becomes scenery starts from,
  /// a whole scene. A carrier showing scenery with none set draws none.
  static const initial = ParallaxScenery(layers: greenHills);

  /// cameraAt is the camera on [frame], with what [track] keys over it.
  ParallaxCamera cameraAt(ElementTrack? track, int frame) =>
      camera._over(track?.at(frame) ?? Keyframe.rest);

  /// moves is whether it is ever a different picture from one frame to the
  /// next on its carrier's [track]: a keyed camera, a layer drifting, a
  /// pattern that moves; not a layer that is not drawn.
  bool moves(ElementTrack? track) =>
      (track?.keys.isNotEmpty ?? false) ||
      layers.any((l) =>
          l.shown &&
          (l.autoX != 0 ||
              l.autoY != 0 ||
              (l.kind == SceneryKind.pattern && l.spec.isMoving)));

  Set<String> get assetIds => {
        for (var l in layers)
          if (l.kind == SceneryKind.picture && l.assetId.isNotEmpty) l.assetId,
      };

  ParallaxScenery copyWith(
          {ParallaxCamera? camera, List<ParallaxLayer>? layers}) =>
      ParallaxScenery(
          camera: camera ?? this.camera, layers: layers ?? this.layers);

  ParallaxScenery withLayer(int i, ParallaxLayer layer) =>
      copyWith(layers: [...layers]..[i] = layer);

  @override
  bool operator ==(Object other) =>
      other is ParallaxScenery &&
      other.camera == camera &&
      listEquals(other.layers, layers);

  @override
  int get hashCode => Object.hash(camera, Object.hashAll(layers));

  ParallaxScenery mapColours(ColourMap f) {
    var next = mappedList(layers, (l) => l.mapColours(f));
    return identical(next, layers) ? this : copyWith(layers: next);
  }

  Map<String, dynamic> toJson() => {
        "camera": camera.toJson(),
        "layers": [for (var l in layers) l.toJson()],
      };

  factory ParallaxScenery.fromJson(Map<String, dynamic> json) =>
      ParallaxScenery(camera: ParallaxCamera.fromJson(json["camera"]), layers: [
        if (json["layers"] case List list)
          for (var l in list.take(maxParallaxLayers)) ParallaxLayer.fromJson(l),
      ]);
}

/// CarriedScenery is scenery's camera as its carrier shows it: on the
/// carrier's track.
extension CarriedScenery on Carried<ParallaxScenery> {
  ParallaxCamera cameraAt(int frame) => value.cameraAt(track, frame);
  bool get moves => value.moves(track);
}
