import 'dart:ui';

import 'package:bruig/components/paint_spec.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_limits.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_effects.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_layers.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_light.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_metal.dart';
import 'package:bruig/plugin_system/canvas/model/pitch_camera.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_choices.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_params.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_rings.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_style_params.dart';
import 'package:bruig/plugin_system/canvas/model/colour_map.dart';

// procedural_spec.dart is the recipe for a generated background, shared by
// the canvas background and a background element. A recipe, not a picture:
// it weighs nothing in a saved document, redraws sharp at any export width,
// and shuffling is one integer changing.

/// ProceduralStyle is which generator runs, ordered quietest to loudest as
/// the dropdown shows. See render/procedural/.
enum ProceduralStyle {
  plain("Plain"),
  gradientMesh("Gradient mesh"),
  dotGrid("Dot grid"),
  lineGrid("Line grid"),
  hexGrid("Hex grid"),
  contours("Contours"),
  flowWaves("Flow waves"),
  bokeh("Bokeh"),
  starfield("Starfield"),
  circuit("Circuit"),
  rain("Symbol rain"),
  rings("Rings"),
  blockchain("Blockchain"),
  // The drawn ones: pen and brush marks, suited to a pattern in lettering.
  halftone("Halftone"),
  speedLines("Speed lines"),
  crosshatch("Crosshatch"),
  splatter("Paint splatter"),
  flames("Flames"),
  pitch("Sports pitch"),
  // Surfaces: the ground itself rather than marks on one.
  metal("Metal texture"),
  surface("Surface");

  final String label;
  const ProceduralStyle(this.label);

  StyleFamily get family => switch (this) {
        plain ||
        gradientMesh ||
        bokeh ||
        flowWaves ||
        rings ||
        starfield =>
          StyleFamily.light,
        dotGrid ||
        lineGrid ||
        hexGrid ||
        circuit ||
        blockchain ||
        rain =>
          StyleFamily.tech,
        contours || flames => StyleFamily.organic,
        halftone || speedLines || crosshatch || splatter => StyleFamily.graphic,
        metal || surface => StyleFamily.surface,
        pitch => StyleFamily.sport,
      };

  List<StyleParam> get params => paramsOf(this);

  static ProceduralStyle fromName(String? name) => values.firstWhere(
        (s) => s.name == name,
        orElse: () => ProceduralStyle.plain,
      );

  /// usesGlyphs is whether the settings bar shows the glyph set.
  bool get usesGlyphs => this == ProceduralStyle.rain;
}

enum StyleFamily {
  light("Gradient & light"),
  tech("Grids & tech"),
  organic("Organic"),
  graphic("Graphic & comic"),
  surface("Surfaces"),
  sport("Sport");

  final String label;
  const StyleFamily(this.label);
}

/// PitchSport is which surface [ProceduralStyle.pitch] marks out, in the
/// sport's real proportions letterboxed in the rectangle, so players placed
/// on a diagram stay in the right places.
enum PitchSport {
  // The names are saved in documents; labels and order may change.
  football("Football"),
  futsal("Futsal"),
  basketball("Basketball (FIBA)"),
  basketballNba("Basketball (NBA)"),
  tennis("Tennis"),
  hockey("Field hockey"),
  iceHockey("Ice hockey (NHL)"),
  rugby("Rugby union"),
  rugbyLeague("Rugby league"),
  americanFootball("American football"),
  blank("Blank field");

  final String label;
  const PitchSport(this.label);

  static PitchSport fromName(String? name) => values
      .firstWhere((s) => s.name == name, orElse: () => PitchSport.football);
}

/// minProceduralScale is the smallest a pattern's unit is, as a fraction of
/// the shorter side: the panel's least. A pattern's cells grow with the
/// inverse square of it, so a received one is held to it too.
const double minProceduralScale = 0.004;

/// defaultGlyphs is the rain's default characters: half-width katakana and
/// digits, which read as rain rather than text.
const String defaultGlyphs =
    "0123456789ｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿﾀﾁﾂﾃﾄﾅﾆﾇﾈﾉﾊﾋﾌﾍﾎﾏﾐﾑﾒﾓﾔﾕﾖﾗﾘﾙﾚﾛﾜﾝ";

class ProceduralSpec {
  final ProceduralStyle style;

  /// seed starts every generator's pseudo-random sequence, so one seed is one
  /// picture on every machine and at every export size.
  final int seed;

  /// background is painted before the generator runs.
  final Color background;

  /// foreground and accent are the generator's two colours (for rain, the
  /// trail and the lit head).
  final Color foreground;
  final Color accent;

  /// gradient fades [background] to a second colour, or null for flat.
  final GradientSpec? gradient;

  /// foregroundFade and accentFade fade those two across the frame, or null.
  final GradientSpec? foregroundFade;
  final GradientSpec? accentFade;

  /// density is "how much of it", 0 nothing to 1 full; turned down it should
  /// give a quieter version of the same picture.
  final double density;

  /// scale sizes the generator's repeating unit (a grid cell, a rain glyph, a
  /// bokeh disc) as a fraction of the shorter side, so a background looks the
  /// same at every export width.
  final double scale;

  /// intensity is how bright the brightest parts get.
  final double intensity;

  /// variation is how much the generator differs from itself: grid jitter,
  /// bokeh size spread, flow-field curl.
  final double variation;

  /// rotation turns the whole pattern, in degrees.
  final double rotation;

  final String glyphs;

  /// animated moves the pattern with the frame. Off by default.
  final bool animated;

  /// speed multiplies how far the pattern advances per frame.
  final double speed;

  /// passFrames is how many frames one run takes, for a movement counted in
  /// runs. See proceduralRunSeconds.
  final int passFrames;

  /// loopTimes is how many runs play before the movement holds (0 is for
  /// ever), and loopGap the frames of stillness between runs. Either one set
  /// counts the movement in runs ([inRuns]), timed by [passFrames] not
  /// [speed].
  final int loopTimes;
  final int loopGap;

  /// pauseAt, pauseFor and pauseEase are a rest mid-movement: the frame it
  /// stops on, how many frames it stays, and how many it spends easing in and
  /// out. The pattern's clock is held while the document's runs on, so it
  /// picks up where it left off. pauseFor 0 is no pause.
  final int pauseAt;
  final int pauseFor;
  final int pauseEase;

  /// sport is read only by [ProceduralStyle.pitch].
  final PitchSport sport;

  /// rings is read only by [ProceduralStyle.rings].
  final RingSpec rings;

  /// light is the one light over the finished pattern. See LightSpec.
  final LightSpec light;

  /// metal is read only by [ProceduralStyle.metal].
  final MetalSpec metal;

  /// vignette darkens the edges, which is most of what makes a pattern read
  /// as a background.
  final double vignette;

  /// loopFrames brings the movement back to its start every this many frames,
  /// so an exported GIF or video loops without a jump; 0 runs on. loopBlend is
  /// how much of the loop's end blends into its start.
  final int loopFrames;
  final double loopBlend;

  bool get seamless => animated && !inRuns && loopFrames > 0;

  /// effects is what is done to the pattern once drawn. See EffectsSpec.
  final EffectsSpec effects;

  /// params is the style's own settings by id where they differ from its
  /// defaults; read through [p].
  final Map<String, double> params;

  /// layers is the patterns laid over this one, bottom first.
  final List<BackgroundLayer> layers;

  const ProceduralSpec({
    this.style = ProceduralStyle.plain,
    this.seed = 1,
    this.background = const Color(0xFF0B0F14),
    this.foreground = const Color(0xFF2FE08A),
    this.accent = const Color(0xFFDFFFF0),
    this.gradient,
    this.foregroundFade,
    this.accentFade,
    this.density = 0.5,
    this.scale = 0.05,
    this.intensity = 0.8,
    this.variation = 0.5,
    this.rotation = 0,
    this.glyphs = defaultGlyphs,
    this.animated = false,
    this.speed = 1,
    this.passFrames = 120,
    this.loopTimes = 0,
    this.loopGap = 0,
    this.pauseAt = 0,
    this.pauseFor = 0,
    this.pauseEase = 6,
    this.sport = PitchSport.football,
    this.rings = const RingSpec(),
    this.light = const LightSpec(),
    this.metal = const MetalSpec(),
    this.vignette = 0.25,
    this.loopFrames = 0,
    this.loopBlend = 0.3,
    this.effects = const EffectsSpec(),
    this.params = const {},
    this.layers = const [],
  });

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = ProceduralSpec();

  /// relativeScale is [scale] against the default's: one as made, two a
  /// unit twice the size. A lit surface's features and a pitch's zoom are
  /// sized in it.
  double get relativeScale => scale / _defaults.scale;

  /// withRelativeScale is this one with [relativeScale] set to [v].
  ProceduralSpec withRelativeScale(double v) =>
      copyWith(scale: v * _defaults.scale);

  /// p is the style's own setting [id], or the style's default for it.
  double p(String id) {
    var set = params[id];
    for (var param in style.params) {
      if (param.id == id) {
        return set == null ? param.initial : param.clamped(set);
      }
    }
    return set ?? 0;
  }

  /// choice is [p] for a choice setting, as the index chosen.
  int choice(String id) => p(id).round();

  /// choiceOf is [p] for a choice setting, as the answer chosen of
  /// [answers] (the setting's enum's values).
  T choiceOf<T extends Enum>(List<T> answers, String id) =>
      answers[choice(id).clamp(0, answers.length - 1)];

  /// shows is whether [param] means anything here: each choice it depends
  /// on has one of the answers it asks for (StyleParam.onlyWhen).
  bool shows(StyleParam param) => param.onlyWhen.entries
      .every((w) => w.value.any((answer) => answer.index == choice(w.key)));

  /// on is [p] for a switch.
  bool on(String id) => p(id) >= 0.5;

  ProceduralSpec withParam(String id, double value) =>
      copyWith(params: {...params, id: value});

  /// inRuns is whether the movement is counted in runs (one that holds, a set
  /// number, or with gaps), timed in frames, rather than going for ever.
  bool get inRuns => animated && (loopTimes > 0 || loopGap > 0);

  /// moves is whether this pattern changes as the frame advances once it is
  /// [animated]: by its style and, where its kinds differ, its kind. It
  /// must say what the generator does, since a pattern said to move is
  /// offered the movement's controls and drawn afresh every frame, and one
  /// said to hold still is kept as a picture.
  bool get moves => switch (style) {
        ProceduralStyle.plain ||
        ProceduralStyle.crosshatch ||
        ProceduralStyle.pitch ||
        ProceduralStyle.metal ||
        ProceduralStyle.surface =>
          false,
        // Lit evenly, dots hold still; an LED wall's light always drifts.
        ProceduralStyle.dotGrid =>
          choiceOf(DotKind.values, "dotKind") == DotKind.ledWall ||
              choiceOf(DotShading.values, "shading") != DotShading.even,
        // Ink across or from the middle is a fixed fade; only drifts move.
        ProceduralStyle.halftone =>
          choiceOf(HalftoneInk.values, "ink") == HalftoneInk.drifts,
        // Blobs wobble and drips run; spray, splash and watercolour lie
        // where they landed.
        ProceduralStyle.splatter => switch (
              choiceOf(SplatKind.values, "splatKind")) {
            SplatKind.blobs || SplatKind.drips => true,
            SplatKind.spray ||
            SplatKind.splash ||
            SplatKind.watercolour =>
              false,
          },
        ProceduralStyle.gradientMesh ||
        ProceduralStyle.lineGrid ||
        ProceduralStyle.hexGrid ||
        ProceduralStyle.contours ||
        ProceduralStyle.flowWaves ||
        ProceduralStyle.bokeh ||
        ProceduralStyle.starfield ||
        ProceduralStyle.circuit ||
        ProceduralStyle.rain ||
        ProceduralStyle.rings ||
        ProceduralStyle.blockchain ||
        ProceduralStyle.speedLines ||
        ProceduralStyle.flames =>
          true,
      };

  /// canMove is whether this background's patterns change as the frame
  /// advances once it is [animated]: its own or a visible layer's (each by
  /// its own style and kind, on this one's clock). The panel offers the
  /// movement where they can.
  bool get canMove => moves || layers.any((l) => l.visible && l.spec.moves);

  /// isMoving is whether it is a different picture from one frame to the
  /// next: [animated], with a pattern that moves or grain that does. The
  /// animated switch alone is not enough: it survives a change to a still
  /// style.
  bool get isMoving =>
      animated && (canMove || effects.grainMoves && effects.grain > 0);

  ProceduralSpec copyWith({
    ProceduralStyle? style,
    int? seed,
    Color? background,
    Color? foreground,
    Color? accent,
    GradientSpec? gradient,
    bool flatBackground = false,
    GradientSpec? foregroundFade,
    bool flatForeground = false,
    GradientSpec? accentFade,
    bool flatAccent = false,
    double? density,
    double? scale,
    double? intensity,
    double? variation,
    double? rotation,
    String? glyphs,
    bool? animated,
    double? speed,
    int? passFrames,
    int? loopTimes,
    int? loopGap,
    int? pauseAt,
    int? pauseFor,
    int? pauseEase,
    PitchSport? sport,
    RingSpec? rings,
    LightSpec? light,
    MetalSpec? metal,
    double? vignette,
    EffectsSpec? effects,
    int? loopFrames,
    double? loopBlend,
    Map<String, double>? params,
    List<BackgroundLayer>? layers,
  }) =>
      ProceduralSpec(
        style: style ?? this.style,
        seed: seed ?? this.seed,
        background: background ?? this.background,
        foreground: foreground ?? this.foreground,
        accent: accent ?? this.accent,
        gradient: flatBackground ? null : (gradient ?? this.gradient),
        foregroundFade:
            flatForeground ? null : (foregroundFade ?? this.foregroundFade),
        accentFade: flatAccent ? null : (accentFade ?? this.accentFade),
        density: density ?? this.density,
        scale: scale ?? this.scale,
        intensity: intensity ?? this.intensity,
        variation: variation ?? this.variation,
        rotation: rotation ?? this.rotation,
        glyphs: glyphs ?? this.glyphs,
        animated: animated ?? this.animated,
        speed: speed ?? this.speed,
        passFrames: passFrames ?? this.passFrames,
        loopTimes: loopTimes ?? this.loopTimes,
        loopGap: loopGap ?? this.loopGap,
        pauseAt: pauseAt ?? this.pauseAt,
        pauseFor: pauseFor ?? this.pauseFor,
        pauseEase: pauseEase ?? this.pauseEase,
        sport: sport ?? this.sport,
        rings: rings ?? this.rings,
        light: light ?? this.light,
        metal: metal ?? this.metal,
        vignette: vignette ?? this.vignette,
        effects: effects ?? this.effects,
        loopFrames: loopFrames ?? this.loopFrames,
        loopBlend: loopBlend ?? this.loopBlend,
        params: params ?? this.params,
        layers: layers ?? this.layers,
      );

  /// _showsForeground and _showsAccent are whether this pattern draws its
  /// main colour and its accent at all, by its style and kind: a plain one
  /// draws neither, a metal its accent only as rust, and carbon fibre and
  /// leather only the main colour over the base.
  bool get _showsForeground => style != ProceduralStyle.plain;
  bool get _showsAccent => switch (style) {
        ProceduralStyle.plain => false,
        ProceduralStyle.metal => metal.rust > 0,
        ProceduralStyle.surface => !const {
            SurfaceKind.carbonFibre,
            SurfaceKind.leather
          }.contains(choiceOf(SurfaceKind.values, "surfaceKind")),
        _ => true,
      };

  /// mapColours maps the pattern's colours and their fades, its rings'
  /// tints, its light and its layers, each shown only where it is drawn: the
  /// main colour and accent as the style and kind draw them, the tints only
  /// for the rings style (the only one that saves or draws them), the light
  /// while it is on. [asLayer] is for a pattern laid over another (see
  /// BackgroundLayer): only a plain one draws its base, and none its light.
  ProceduralSpec mapColours(ColourMap f, {bool asLayer = false}) {
    var p = ColourPass(f);
    var showsBase = !asLayer || style == ProceduralStyle.plain;
    var background = p(this.background, shown: showsBase);
    var foreground = p(this.foreground, shown: _showsForeground);
    var accent = p(this.accent, shown: _showsAccent);
    var gradient = p.partOrNone(
        this.gradient, (g) => g.mapColours(f.shownOnlyIf(showsBase)));
    var foregroundFade = p.partOrNone(this.foregroundFade,
        (g) => g.mapColours(f.shownOnlyIf(_showsForeground)));
    var accentFade = p.partOrNone(
        this.accentFade, (g) => g.mapColours(f.shownOnlyIf(_showsAccent)));
    var rings = p.part(this.rings,
        (r) => r.mapColours(f.shownOnlyIf(style == ProceduralStyle.rings)));
    var light =
        p.part(this.light, (l) => l.mapColours(f.shownOnlyIf(!asLayer)));
    var layers = p.list(this.layers, (l) => l.mapColours(f));
    if (!p.changed) return this;
    return copyWith(
      background: background,
      foreground: foreground,
      accent: accent,
      gradient: gradient,
      foregroundFade: foregroundFade,
      accentFade: accentFade,
      rings: rings,
      light: light,
      layers: layers,
    );
  }

  /// identity is the saved form written out: what caches key a pattern on
  /// and what makes two equal. Asked for on every paint, so worked out once
  /// a spec (specs never change); a const one cannot hold it, so an Expando
  /// does.
  String get identity => _identities[this] ??= "${toJson()}";
  static final _identities = Expando<String>("proceduralIdentity");

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ProceduralSpec && other.identity == identity;

  @override
  int get hashCode => identity.hashCode;

  /// shuffled is the next seed along: sequential, so an earlier pick can be
  /// found again.
  ProceduralSpec shuffled() => copyWith(seed: seed + 1);

  Map<String, dynamic> toJson() => {
        "style": style.name,
        "seed": seed,
        "bg": colorToJson(background),
        "fg": colorToJson(foreground),
        "accent": colorToJson(accent),
        if (gradient != null) "gradient": gradient!.toJson(),
        if (foregroundFade != null) "fgFade": foregroundFade!.toJson(),
        if (accentFade != null) "accentFade": accentFade!.toJson(),
        "density": density,
        "scale": scale,
        "intensity": intensity,
        "variation": variation,
        if (rotation != _defaults.rotation) "rotation": rotation,
        if (glyphs != _defaults.glyphs) "glyphs": glyphs,
        if (animated) "animated": true,
        if (animated) "speed": speed,
        if (animated && inRuns) "passFrames": passFrames,
        if (animated && loopTimes > 0) "loopTimes": loopTimes,
        if (animated && loopGap > 0) "loopGap": loopGap,
        if (animated && pauseFor > 0) "pauseAt": pauseAt,
        if (animated && pauseFor > 0) "pauseFor": pauseFor,
        if (animated && pauseFor > 0) "pauseEase": pauseEase,
        if (animated && loopFrames > 0) "loopFrames": loopFrames,
        if (animated && loopFrames > 0) "loopBlend": loopBlend,
        if (style == ProceduralStyle.pitch) "sport": sport.name,
        if (style == ProceduralStyle.rings) "rings": rings.toJson(),
        if (light.on) "light": light.toJson(),
        if (style == ProceduralStyle.metal) "metal": metal.toJson(),
        "vignette": vignette,
        if (effects.toJson() case var e when e.isNotEmpty) "effects": e,
        // Only this style's own, where they differ from its defaults. Another
        // style's settings are kept while open and dropped on save.
        if (_ownParams() case var own when own.isNotEmpty) "params": own,
        if (layers.isNotEmpty) "layers": [for (var l in layers) l.toJson()],
      };

  /// _ownParams is this style's own settings where they differ from its
  /// defaults, and a pitch's camera whole under a View other than Flat (see
  /// pitchSavedCamera).
  Map<String, double> _ownParams() {
    var camera = style == ProceduralStyle.pitch
        ? pitchSavedCamera(params)
        : const <String, double>{};
    return {
      for (var param in style.params)
        if (camera[param.id] ?? params[param.id] case var v?)
          if (camera.containsKey(param.id) || param.clamped(v) != param.initial)
            param.id: param.clamped(v),
    };
  }

  /// A pitch saved without its camera takes its View's (see
  /// pitchCameraParams).
  factory ProceduralSpec.fromJson(Map<String, dynamic> json) {
    var spec = ProceduralSpec._fromJson(json);
    if (spec.style != ProceduralStyle.pitch) return spec;
    return spec.copyWith(params: pitchCameraParams(spec.params));
  }

  factory ProceduralSpec._fromJson(Map<String, dynamic> json) => ProceduralSpec(
        style: ProceduralStyle.fromName(jsonStr(json["style"])),
        seed: jsonInt(json["seed"], _defaults.seed),
        background: colorFromJson(json["bg"], _defaults.background),
        foreground: colorFromJson(json["fg"], _defaults.foreground),
        accent: colorFromJson(json["accent"], _defaults.accent),
        gradient: jsonSpec(json["gradient"], GradientSpec.fromJson, null),
        foregroundFade: jsonSpec(json["fgFade"], GradientSpec.fromJson, null),
        accentFade: jsonSpec(json["accentFade"], GradientSpec.fromJson, null),
        density: Amounts.unit.read(json["density"], _defaults.density),
        scale: jsonDouble(json["scale"], _defaults.scale)
            .clamp(minProceduralScale, 0.5),
        intensity: Amounts.unit.read(json["intensity"], _defaults.intensity),
        variation: Amounts.unit.read(json["variation"], _defaults.variation),
        rotation: jsonDouble(json["rotation"], _defaults.rotation)
            .clamp(-3600.0, 3600.0),
        glyphs: jsonString(json["glyphs"], _defaults.glyphs),
        animated: jsonBool(json["animated"], _defaults.animated),
        speed: jsonDouble(json["speed"], _defaults.speed).clamp(-100.0, 100.0),
        passFrames:
            Amounts.runFrames.count(json["passFrames"], _defaults.passFrames),
        loopTimes: Amounts.frames.count(json["loopTimes"], _defaults.loopTimes),
        loopGap: Amounts.frames.count(json["loopGap"], _defaults.loopGap),
        pauseAt: Amounts.frames.count(json["pauseAt"], _defaults.pauseAt),
        pauseFor: Amounts.frames.count(json["pauseFor"], _defaults.pauseFor),
        pauseEase: Amounts.ease.count(json["pauseEase"], _defaults.pauseEase),
        loopFrames:
            Amounts.frames.count(json["loopFrames"], _defaults.loopFrames),
        loopBlend:
            Amounts.loopBlend.read(json["loopBlend"], _defaults.loopBlend),
        sport: PitchSport.fromName(jsonStr(json["sport"])),
        rings: jsonSpec(json["rings"], RingSpec.fromJson, _defaults.rings),
        light: jsonSpec(json["light"], LightSpec.fromJson, _defaults.light),
        metal: jsonSpec(json["metal"], MetalSpec.fromJson, _defaults.metal),
        vignette: Amounts.unit.read(json["vignette"], _defaults.vignette),
        effects:
            jsonSpec(json["effects"], EffectsSpec.fromJson, _defaults.effects),
        // Only settings some style has, looked up by name, so a received
        // map of any size costs no more than the styles' own.
        params: json["params"] is Map
            ? {
                for (var id in styleParamIds)
                  if (jsonNum((json["params"] as Map)[id]) case var v?)
                    id: v.toDouble(),
              }
            : const {},
        layers: jsonObjects(json["layers"], BackgroundLayer.fromJson,
            most: maxBackgroundLayers),
      );
}
