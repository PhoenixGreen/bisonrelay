import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bruig/plugin_system/canvas/model/backdrop.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/background_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/parallax_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/stage_element.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_effects.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_light.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_params.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_spec.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_library.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_storage.dart';
import 'package:bruig/plugin_system/canvas/storage/saved_preset_store.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/orbit_pad.dart';

import 'canvas_app.dart';
import 'canvas_panel_helpers.dart';
import 'canvas_sidebar_host.dart';
import 'element_samples.dart';
import 'panel_controls.dart';

// background_panel_sweep.dart is every control of a background's panel
// pressed once: a Background element's for every style (and every answer a
// setting of the style hides others behind), its layers each picked, and
// the canvas's own background's. For each control, what is saved changes
// where the control says it writes, one undo puts it back exactly, and
// nothing throws or overruns.
//
// Where a control writes is said by its key, in _landsOf, as places in the
// saved form (the element's props, or the canvas background's): the style's
// own settings under "params", the effects under "effects", and so on. A
// control shown that _landsOf does not know fails, so a control added to the
// panel must be added there. Each state also checks that every setting of
// its style that should show (StyleParam.onlyWhen) is shown.
//
// A background showing a 3D stage or scenery is swept the same way, its
// stage's camera, set and light, and its scenery's layers, scenes, camera
// and each kind of layer picked in turn; a camera keyed writes its keys on
// the track rather than the camera.
//
// The states are swept a few to a test (_Group), each only for what it
// shows that those before it did not, every style's beside Plain's, so a
// control shown in every state is pressed once. A state's panel is built
// once and its controls pressed in turn, each put back by its own undo
// (which is checked); a press that may change what the panel shows as well
// as the background, or one found wrong, has the state taken up again,
// and one found wrong is tried again from a fresh controller, then from a
// panel built afresh, before it is said.

// ---- The states ----------------------------------------------------------

const _doc = CanvasDocument(frames: 96, frameRate: 24);

/// _State is a background on show, and which of its patterns is being
/// edited.
class _State {
  final String name;
  final ProceduralSpec spec;

  /// layer is which pattern is edited: nought for the background's own, one
  /// more than a layer's index for that layer, picked in the layers list.
  final int layer;

  /// canvas is the canvas's own background, nothing selected, rather than a
  /// Background element.
  final bool canvas;

  /// pressed is whether its controls are pressed, or the panel only opened
  /// and looked over: the canvas's own background in a style other than
  /// [_canvasPressed] shows the controls the element's panel does, through
  /// the same wiring that one's presses.
  final bool pressed;

  /// shows is a background showing a 3D stage or scenery, its settings and
  /// its camera's keys, or null for one showing [spec].
  final BackgroundElement? shows;

  /// scenery is which of [shows]'s scenery layers is picked, or null for
  /// the panel's own choice (the front one).
  final int? scenery;

  const _State(this.name, this.spec,
      {this.layer = 0, this.canvas = false, this.pressed = true})
      : shows = null,
        scenery = null;

  /// _State.showing is [shows] on show, with the scenery layer [scenery]
  /// picked.
  _State.showing(this.name, BackgroundElement this.shows,
      {this.canvas = false, this.scenery})
      : spec = shows.spec,
        layer = 0,
        pressed = true;

  bool get isStage => shows?.isStage ?? false;
  bool get isScenery => shows?.isParallax ?? false;

  /// backdropAt is where the stage or scenery is in the saved form, and
  /// trackAt where its camera's keys are: on the element's own track, or
  /// on the canvas background's stage or scenery.
  List<Object> get backdropAt => [isStage ? "stage" : "parallax"];
  List<Object> get trackAt => [if (canvas) ...backdropAt, "track"];

  /// keyed is whether its camera is keyed, so that a change of camera is
  /// a key at the frame shown.
  bool get keyed =>
      shows?.track?.keys
          .any((k) => k.values.keys.any((c) => c.startsWith("cam."))) ??
      false;

  /// picked is the scenery layer edited: [scenery], or the front one.
  int get picked => scenery ?? (shows!.parallax!.layers.length - 1);

  /// target is where in the saved form the pattern being edited is.
  List<Object> get target => [
        "spec",
        if (layer > 0) ...["layers", layer - 1, "spec"],
      ];

  /// edited is the pattern being edited.
  ProceduralSpec get edited => layer == 0 ? spec : spec.layers[layer - 1].spec;
}

/// _Group is states swept in one test, each for what it shows that those
/// before it did not: the first whole, unless [beside] is given.
class _Group {
  final String name;
  final List<_State> states;

  /// beside is a state of another group its states are swept beside, for
  /// what that one does not show: what every style shows is pressed in
  /// Plain's group alone.
  final _State? beside;
  const _Group(this.name, this.states, {this.beside});
}

/// backgroundPanelSpec is the spec every style's panel opens on here: its
/// movement, effects and light all on, so that what each hides until
/// wanted is shown.
ProceduralSpec backgroundPanelSpec(ProceduralStyle style) => ProceduralSpec(
      style: style,
      animated: ProceduralSpec(style: style).moves,
      loopFrames: 48,
      pauseFor: 6,
      // Its own characters, so that putting the default back changes them.
      glyphs: style.usesGlyphs ? "ABC" : defaultGlyphs,
      effects: const EffectsSpec(
          glow: 0.4,
          grain: 0.3,
          scanlines: 0.3,
          focus: 0.4,
          clear: ClearArea.centre),
      light: const LightSpec(on: true, reach: 0.3),
    );

/// _answers says what a setting's conditions ask of the others, by their
/// labels: "Draw Network".
String _answers(ProceduralStyle style, StyleParam p) => [
      for (var MapEntry(:key, :value) in p.onlyWhen.entries)
        if (style.params.where((q) => q.id == key).firstOrNull case var q?)
          "${q.label} ${value.first.label}",
    ].join(", ");

/// _styleStates are [style]'s panel as it opens, then once for each set of
/// answers that shows a setting hidden there.
List<_State> _styleStates(ProceduralStyle style, {bool canvas = false}) {
  var first = backgroundPanelSpec(style);
  var where = canvas ? "canvas background" : "Background";
  var states = [
    _State("$where, ${style.label}", first,
        canvas: canvas, pressed: !canvas || style == _canvasPressed),
  ];
  if (canvas) return states;
  var seen = <String>{};
  for (var p in style.params) {
    if (first.shows(p)) continue;
    var params = {
      for (var MapEntry(:key, :value) in p.onlyWhen.entries)
        key: value.first.index.toDouble(),
    };
    if (!seen.add(jsonEncode(params))) continue;
    states.add(_State("$where, ${style.label}, ${_answers(style, p)}",
        first.copyWith(params: params)));
  }
  return states;
}

/// _canvasPressed is the style the canvas's own background is swept in: one
/// that moves, so that the movement's buttons only the canvas has (a loop
/// or a run the canvas's length) show.
const _canvasPressed = ProceduralStyle.starfield;

/// _full is the filled sample's pattern: rings with both icons and their
/// other pictures, three layers, a light and every effect.
final ProceduralSpec _full = fullBackground(_doc).spec;

/// _plain is Plain's panel, which every other style's is swept beside.
final _plain = _styleStates(ProceduralStyle.plain).single;

/// _stage and _scenery are the filled samples' stage and scenery; _newStage
/// a stage as first picked, its camera not keyed; _keyedScenery a scene
/// whose camera is keyed on the frame shown.
final BackgroundElement _stage = fullStage(_doc);
final BackgroundElement _scenery = fullScenery(_doc);
final BackgroundElement _newStage = BackgroundElement(const ElementBase(id: ""),
    backdrop: BackdropKind.stage,
    stage: const StageElement(ElementBase(id: "")));
final BackgroundElement _keyedScenery = BackgroundElement(
    ElementBase(
        id: "",
        track: ElementTrack([
          Keyframe(frame: 0, values: const ParallaxCamera(x: 50).channels),
          Keyframe(frame: 60, values: const ParallaxCamera(x: 900).channels),
        ])),
    backdrop: BackdropKind.parallax,
    parallax: ParallaxElement(const ElementBase(id: ""),
        layers: _scenery.parallax!.layers.take(3).toList()));

List<_Group> _groups() => [
      for (var style in ProceduralStyle.values)
        _Group(
            style.name,
            beside: style == ProceduralStyle.plain ? null : _plain,
            [
              ..._styleStates(style),
              if (style == ProceduralStyle.rings) ...[
                _State("Background, every part used", _full),
                for (var layer = 1; layer <= _full.layers.length; layer++)
                  _State(
                      "Background, every part used, layer $layer picked", _full,
                      layer: layer),
              ],
              // Counted in runs, the movement shows its frames instead of its
              // speed and loop.
              if (style == ProceduralStyle.starfield)
                _State(
                    "Background, Starfield, counted in runs",
                    backgroundPanelSpec(style)
                        .copyWith(loopTimes: 2, loopGap: 6)),
            ]),
      for (var canvas in const [false, true]) ...[
        _Group(
            canvas ? "canvas stage" : "stage",
            beside: canvas ? null : _plain,
            [
              _State.showing(
                  "${canvas ? "canvas background" : "Background"}, a 3D stage with every setting",
                  _stage,
                  canvas: canvas),
              _State.showing(
                  "${canvas ? "canvas background" : "Background"}, a new 3D stage",
                  _newStage,
                  canvas: canvas),
            ]),
        _Group(
            canvas ? "canvas scenery" : "scenery",
            beside: canvas ? null : _plain,
            [
              for (var i = 0; i < _scenery.parallax!.layers.length; i++)
                _State.showing(
                    "${canvas ? "canvas background" : "Background"}, scenery with every layer, layer ${i + 1} picked",
                    _scenery,
                    canvas: canvas,
                    scenery: i),
              _State.showing(
                  "${canvas ? "canvas background" : "Background"}, scenery with its camera keyed",
                  _keyedScenery,
                  canvas: canvas),
            ]),
      ],
      _Group("canvas", [
        ..._styleStates(_canvasPressed, canvas: true),
        _State(
            "canvas background, Starfield, counted in runs",
            backgroundPanelSpec(_canvasPressed)
                .copyWith(loopTimes: 2, loopGap: 6),
            canvas: true),
        for (var style in ProceduralStyle.values)
          if (style != _canvasPressed) ..._styleStates(style, canvas: true),
      ]),
    ];

// ---- Where a control writes ----------------------------------------------

/// _At is where a control writes.
enum _At {
  /// saved is the places in the saved form [_Lands.places] names: they
  /// change, nothing else does, and one undo puts them back.
  saved,

  /// anything is a change that may reach anything saved (a style or look
  /// chosen): something changes, and one undo puts it back.
  anything,

  /// shown is only what the panel shows: nothing is written, and no undo
  /// step is made.
  shown,

  /// off is a control shown but not to be pressed here.
  off,

  /// asks opens a file picker or a dialog, which a widget test cannot
  /// answer: it is not pressed.
  asks,
}

/// _Lands is where a control writes: [places] in the saved form, each a
/// path of keys and indexes, from the pattern being edited unless [whole].
class _Lands {
  final _At at;
  final String what;
  final List<List<Object>> places;
  final bool whole;

  /// afresh is a press that may pick another scenery layer, after which
  /// the panel is built again, its first layer picked as it was.
  final bool afresh;
  const _Lands(this.at, this.what,
      [this.places = const [], this.whole = false, this.afresh = false]);
}

_Lands _spec(String what, List<List<Object>> places) =>
    _Lands(_At.saved, what, places);
_Lands _key(String key) => _spec(key, [
      [key]
    ]);
_Lands _in(String part, String key) => _spec("$part $key", [
      [part, key]
    ]);
_Lands _wholeOf(String what, List<List<Object>> places) =>
    _Lands(_At.saved, what, places, true);
_Lands _anything(String what) => _Lands(_At.anything, what);
_Lands _layers(List<Object> at) => _Lands(
    _At.saved,
    "layers",
    [
      [...at, "layers"]
    ],
    true,
    true);
_Lands _shownOnly(String what) => _Lands(_At.shown, "shows $what");
_Lands _off(String why) => _Lands(_At.off, "off: $why");
_Lands _asks(String what) => _Lands(_At.asks, "asks $what");

/// _ringKeys are the rings' own controls and what each is saved as.
const _ringKeys = {
  "ringCount": "count",
  "ringWidth": "width",
  "ringAccentEvery": "accentEvery",
  "ringSpacing": "spacing",
  "ringFrom": "from",
  "ringTo": "to",
  "ringCentreX": "cx",
  "ringCentreY": "cy",
  "ringInward": "inward",
  "ringBuildUp": "buildUp",
  "ringFadeIn": "fadeIn",
  "ringFadeOut": "fadeOut",
  "ringEdge": "edge",
  "ringSpacingJitter": "spacingJitter",
  "ringWidthJitter": "widthJitter",
  "ringColorJitter": "colorJitter",
  "ringNoise": "noise",
  "ringGlitch": "glitch",
  "ringDistortion": "distortion",
  "ringGrunge": "grunge",
};

/// _movement are every field the movement's run saves, which turning the
/// movement on or off, or counting it in runs, writes or leaves out.
const _movement = [
  "animated",
  "speed",
  "passFrames",
  "loopTimes",
  "loopGap",
  "pauseAt",
  "pauseFor",
  "pauseEase",
  "loopFrames",
  "loopBlend",
];

const _colours = ["bg", "fg", "accent", "gradient", "fgFade", "accentFade"];

/// _landsOf is where the control [id] writes in [state], or null for one
/// not known.
_Lands? _landsOf(String id, _State state) {
  if (state.isStage) {
    if (_stageLands(id, state) case var lands?) return lands;
  }
  if (state.isScenery) {
    if (_sceneryLands(id, state) case var lands?) return lands;
  }
  // The bottom layer goes no further down, nor the top one further up.
  if (id == "layerDown-1" || id == "layerUp-${state.spec.layers.length}") {
    return _off("it is already at that end");
  }
  if (id.startsWith("param-")) {
    var param = id.substring(6);
    // A pitch's View starts the camera on its first shot, Size and all.
    if (param == "view") {
      return _spec("view and camera", [
        ["params"],
        ["scale"]
      ]);
    }
    return _spec("setting $param", [
      ["params", param]
    ]);
  }
  if (id == "fx-vignette") return _key("vignette");
  if (id.startsWith("fx-")) return _in("effects", id.substring(3));
  if (id == "lightOn") {
    return _spec("light", [
      ["light"]
    ]);
  }
  if (id.startsWith("light")) {
    var field = id.substring(5);
    var key = field == "Colour"
        ? "color"
        : field[0].toLowerCase() + field.substring(1);
    return _in("light", key);
  }
  if (id.startsWith("metal")) {
    return _in("metal", id.substring(5).toLowerCase());
  }
  if (_ringKeys[id] case var key?) return _in("rings", key);
  if (RegExp(r"^ringIcon(Also)?(Pick|Library)-").hasMatch(id)) {
    return _asks("a picture");
  }
  if (id.startsWith("ringIcon")) return _in("rings", "icons");
  if (id.startsWith("look-")) return _anything("a look");
  if (id.startsWith("layerRow-")) return _shownOnly("that layer's settings");
  if (RegExp(r"^layer(Eye|Up|Down|Delete)-").hasMatch(id) ||
      id == "addLayer" ||
      id == "layerOpacity" ||
      id == "layerBlend") {
    return _wholeOf("layers", [
      ["spec", "layers"]
    ]);
  }
  return switch (id) {
    "backgroundStyle" => _anything("the style and its first look"),
    "resetBackground" => _anything("every setting put back"),
    "~CanvasNumberField:Seed" ||
    "~CanvasIconButton:Try the next variation" =>
      _key("seed"),
    "~CanvasDropdown:Sport" => _key("sport"),
    "backgroundPalette" => _spec("colours", [
        for (var c in _colours) [c]
      ]),
    "~CanvasColorButton:Base" => _key("bg"),
    "~CanvasColorButton:Main" => _key("fg"),
    "~CanvasColorButton:Accent" => _key("accent"),
    "~CanvasNumberField:Density" => _key("density"),
    "~CanvasNumberField:Size" || "pitchZoom" => _key("scale"),
    "~CanvasNumberField:Brightness" => _key("intensity"),
    "~CanvasNumberField:Variation" => _key("variation"),
    "~CanvasNumberField:Rotation" => _key("rotation"),
    "pitchShot" || "pitchOrbitPad" => _spec("camera", [
        ["params"],
        ["scale"]
      ]),
    "pitchSavedView" => _off("no view is saved to choose"),
    "pitchViewName" => _shownOnly("the name a view is saved under"),
    "pitchSaveView" => _shownOnly("a view saved, which is not the canvas's"),
    "glyphSet" ||
    "~CanvasTextField:Characters used" ||
    "~CanvasIconButton:Back to the default characters" =>
      _key("glyphs"),
    "animate" => _spec("movement", [
        for (var k in _movement) [k]
      ]),
    "loopTimes" || "loopGap" => _spec("runs", [
        [id],
        ["passFrames"]
      ]),
    "speed" || "layerSpeed" => _key("speed"),
    "seamlessFrames" || "seamlessFit" => _spec("loop", [
        ["loopFrames"],
        ["loopBlend"]
      ]),
    "seamlessBlend" => _key("loopBlend"),
    "passFrames" || "passFramesFit" => _key("passFrames"),
    "pauseAt" || "pauseEase" => _key(id),
    "pauseFor" => _spec("pause", [
        ["pauseAt"],
        ["pauseFor"],
        ["pauseEase"]
      ]),
    "backdropKind" => _wholeOf("backdrop", [
        ["backdrop"],
        ["stage"],
        ["parallax"]
      ]),
    "~CanvasNumberField:Radius" => _wholeOf("corners", [
        ["cr"]
      ]),
    _ => null,
  };
}

/// _stageLands is where a stage's control [id] writes in [state], or null
/// for one that is not the stage's.
_Lands? _stageLands(String id, _State state) {
  var at = state.backdropAt;
  _Lands field(String what, String key) => _wholeOf(what, [
        [...at, key]
      ]);
  var camera = state.keyed
      ? _wholeOf("the camera's key", [state.trackAt])
      : field("the camera", "camera");
  return switch (id) {
    "~CanvasTiles:Shot" ||
    "stageOrbitPad" ||
    "stageYaw" ||
    "stagePitch" ||
    "stageDistance" ||
    "stageLens" ||
    "stageAimX" ||
    "stageAimY" ||
    "stageAimZ" =>
      camera,
    "stageKey" || "stageUnkey" => _wholeOf("the camera's key", [state.trackAt]),
    "~CanvasTiles:Floor" => field("the floor", "pattern"),
    "~CanvasColorButton:Floor" => field("the floor's colour", "floor"),
    "~CanvasColorButton:Wall" => field("the wall's colour", "wallColor"),
    "~CanvasColorButton:Sky" => field("the sky", "sky"),
    "stageWall" => field("the wall", "wall"),
    "stageSize" => field("the floor's size", "size"),
    "~CanvasTiles:Light" => field("the light", "light"),
    _ => null,
  };
}

/// _sceneryKeys are the picked layer's steppers and what each is saved as.
const _sceneryKeys = {
  "parallax-height": "height",
  "parallax-amount": "amount",
  "parallax-scrollX": "scrollX",
  "parallax-scrollY": "scrollY",
  "parallax-autoX": "autoX",
  "parallax-autoY": "autoY",
  "parallax-size": "size",
  "parallax-offsetX": "offset",
  "parallax-offsetY": "offset",
  "parallax-opacity": "opacity",
  "parallaxLoopDrift": "freeDrift",
  "parallaxAnchor": "anchor",
  "parallaxRepeatX": "repeatX",
  "parallaxRepeatY": "repeatY",
  "parallaxShuffle": "seed",
  "parallaxPatternStyle": "spec",
  "~CanvasDropdown:Look": "spec",
  "~CanvasColorButton:Colour": "color",
  "~CanvasColorButton:Top": "color",
  "~CanvasColorButton:Horizon": "color2",
  "~CanvasColorButton:Windows": "color2",
  "~CanvasColorButton:Shade": "color2",
  "~CanvasColorButton:Haze": "color2",
};

/// _sceneryLands is where a scenery control [id] writes in [state], or
/// null for one that is not the scenery's.
_Lands? _sceneryLands(String id, _State state) {
  var at = state.backdropAt;
  var count = state.shows!.parallax!.layers.length;
  if (id == "parallaxDown-0" || id == "parallaxUp-${count - 1}") {
    return _off("it is already at that end");
  }
  if (RegExp(r"^parallax(Up|Down|Delete)-").hasMatch(id) ||
      id == "parallaxAdd" ||
      id == "~CanvasTiles:Start from") {
    return _layers(at);
  }
  if (RegExp(r"^parallaxEye-(\d+)$").firstMatch(id) case var m?) {
    return _wholeOf("that layer", [
      [...at, "layers", int.parse(m[1]!)]
    ]);
  }
  var layer = [...at, "layers", state.picked];
  if (_sceneryKeys[id] case var key?) {
    return _wholeOf("the layer's $key", [
      [...layer, key]
    ]);
  }
  return switch (id) {
    "parallaxCamX" || "parallaxCamY" || "parallaxCamZoom" => state.keyed
        ? _wholeOf("the camera's key", [state.trackAt])
        : _wholeOf("the camera", [
            [...at, "camera"]
          ]),
    "parallaxKey" ||
    "parallaxUnkey" ||
    "parallaxPanAcross" =>
      _wholeOf("the camera's keys", [state.trackAt]),
    "parallaxPicture" ||
    "parallaxFromPictures" ||
    "parallaxFromVectors" =>
      _asks("a picture"),
    _ => null,
  };
}

/// _failingYet are controls known to go wrong, by "state|control", each
/// with what is wrong: left out until it is put right.
const _failingYet = <String, String>{};

// ---- The sweep ------------------------------------------------------------

/// _sectionNames are the sections swept, by their widgets' keys: the
/// pattern's own and, for an element, its panel's corners.
const _sectionNames = {
  "backgroundSection-layers": "layers",
  "backgroundSection-layer": "layer",
  "backgroundSection-pattern": "pattern",
  "backgroundSection-colour": "colour",
  "backgroundSection-movement": "movement",
  "backgroundSection-effects": "effects",
  "backgroundSection-lights": "lights",
  "elementSection-panel": "panel",
  "elementSection-camera": "stage camera",
  "elementSection-set": "stage set",
  "elementSection-light": "stage light",
  "parallaxSection-looks": "scenes",
  "parallaxSection-camera": "scenery camera",
  "parallaxSection-layer": "scenery layer",
};

Map<String, Map<String, FoundControl>> _controls() =>
    controlsShown(_sectionNames,
        alsoKeyed: (w) => w is GestureDetector || w is CanvasOrbitPad);

/// _saved is what of [c]'s document [state] edits, as saved.
Map<String, dynamic> _saved(CanvasController c, _State state) {
  var doc = c.document;
  var e = doc.elementById("bg");
  var json = state.canvas
      ? doc.editedBackground.toJson()
      : {
          ...(e! as BackgroundElement).props(),
          // Where a Background element's camera is keyed.
          if (e.track case var track? when !track.isEmpty)
            "track": track.toJson(),
        };
  return jsonDecode(jsonEncode(json)) as Map<String, dynamic>;
}

/// _at is what is at [path] in [json], or null.
Object? _at(Object? json, List<Object> path) {
  var v = json;
  for (var step in path) {
    if (v is Map && step is String) {
      v = v[step];
    } else if (v is List && step is int && step < v.length) {
      v = v[step];
    } else {
      return null;
    }
  }
  return v;
}

/// _put sets [path] in [json] to [value], or takes it out for null.
void _put(Map<String, dynamic> json, List<Object> path, Object? value) {
  Object? v = json;
  for (var step in path.take(path.length - 1)) {
    v = v is Map ? v[step] : (v is List ? v[step as int] : null);
    if (v == null) return;
  }
  var last = path.last;
  if (v is Map) {
    value == null ? v.remove(last) : v[last] = value;
    // What leaves a map empty leaves it out, as the writer does.
    if (v.isEmpty && path.length > 1) {
      _put(json, path.sublist(0, path.length - 1), null);
    }
  } else if (v is List && last is int && last < v.length) {
    v[last] = value;
  }
}

/// _apart is where [a] and [b] differ, as paths, down to [depth] levels.
List<String> _apart(Object? a, Object? b, [String at = "", int depth = 4]) {
  if (_said(a) == _said(b)) return const [];
  if (depth == 0 || a is! Map || b is! Map) return [at.isEmpty ? "/" : at];
  return [
    for (var k in {...a.keys, ...b.keys})
      ..._apart(a[k], b[k], "$at/$k", depth - 1),
  ];
}

/// _said is [v] written out with every map's keys in order, so that a key
/// put back is not taken for a change by where it now stands.
String _said(Object? v) => jsonEncode(_ordered(v));

Object? _ordered(Object? v) => switch (v) {
      Map m => {
          for (var k in m.keys.map((k) => "$k").toList()..sort())
            k: _ordered(m[k]),
        },
      List l => [for (var x in l) _ordered(x)],
      _ => v,
    };

CanvasDocument _documentOf(_State state) {
  if (state.shows case var shows?) return _showing(state, shows);
  if (state.canvas) {
    return _doc.copyWith(background: CanvasBackground(spec: state.spec));
  }
  return _doc.addElement(BackgroundElement(
      const ElementBase(id: "bg", x: 40, y: 40, width: 600, height: 340),
      spec: state.spec));
}

/// _showing is the document of [state], whose background shows [shows]:
/// the element in the box every state's has, or the canvas's own
/// background, its stage or scenery filling the page and its camera keyed
/// on it as on the element.
CanvasDocument _showing(_State state, BackgroundElement shows) {
  if (!state.canvas) {
    return _doc.addElement(shows.rebase(ElementBase(
        id: "bg", x: 40, y: 40, width: 600, height: 340, track: shows.track)));
  }
  var page = _doc.size.rect;
  T onPage<T extends CanvasElement>(T e, String id) => e.rebase(ElementBase(
      id: id,
      name: e.name,
      x: page.left,
      y: page.top,
      width: page.width,
      height: page.height,
      track: shows.track)) as T;
  return _doc.copyWith(
      background: CanvasBackground(
          backdrop: shows.backdrop,
          stage: shows.isStage
              ? onPage(shows.stage ?? defaultBackgroundStage, backgroundStageId)
              : null,
          parallax: shows.isParallax
              ? onPage(shows.parallax!, backgroundParallaxId)
              : null));
}

/// _enter makes a fresh controller holding [state]'s background, picks its
/// layer, and builds the panel with every section and "more" group open.
/// With [fresh] false the panel already up is given the new controller,
/// which costs a fraction of building it afresh; what its widgets hold of
/// their own (the layer picked) stays.
Future<CanvasController> _enter(WidgetTester tester, _State state,
    {bool fresh = true}) async {
  if (fresh) await tester.pumpWidget(const SizedBox());
  SharedPreferences.setMockInitialValues({});
  forgetPanelsForTest();
  CanvasSection.openAll = true;
  var c = CanvasController(_documentOf(state));
  addTearDown(c.dispose);
  if (!state.canvas) c.selectOnly("bg");
  await tester.pumpWidget(canvasApp(settingsSidebar(c)));
  await _settle(tester);
  if (fresh && state.scenery != null) {
    tester
        .widget<InkWell>(find
            .descendant(
                of: find.byKey(ValueKey("parallaxLayer-${state.scenery}")),
                matching: find.byType(InkWell))
            .first)
        .onTap!();
    await _settle(tester);
  }
  if (fresh && state.layer > 0) {
    tester
        .widget<InkWell>(find
            .descendant(
                of: find.byKey(ValueKey("layerRow-${state.layer}")),
                matching: find.byType(InkWell))
            .first)
        .onTap!();
    await _settle(tester);
  }
  await openEverything(tester, find.byType(CanvasSidebarHost));
  return c;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// _check presses the control and says what was wrong with what it did,
/// or nothing.
Future<String?> _check(WidgetTester tester, CanvasController c, _State state,
    _Lands lands, FoundControl found) async {
  var before = _saved(c, state);
  var said = _said(before);
  if (c.canUndo) return "an undo step was left open before it";
  switch (lands.at) {
    case _At.asks:
      return null;
    case _At.off:
      var pressed = !found.held && await pressControl(tester, found.el);
      await _settle(tester);
      return pressed ? "should be off here, but presses" : null;
    default:
  }
  if (found.held) return "is shown held: nothing reaches it";
  if (!await pressControl(tester, found.el)) return "is shown off";
  await _settle(tester);
  var after = _saved(c, state);
  switch (lands.at) {
    case _At.shown:
      if (_said(after) != said) return "writes the background";
      if (c.canUndo) return "makes an undo step";
      return null;
    case _At.anything:
      if (_said(after) == said) return "writes nowhere";
    default:
      var places = [
        for (var p in lands.places) [if (!lands.whole) ...state.target, ...p],
      ];
      if (places.every((p) => _said(_at(after, p)) == _said(_at(before, p)))) {
        return "writes nowhere: ${lands.what} unchanged";
      }
      var kept = jsonDecode(jsonEncode(after)) as Map<String, dynamic>;
      for (var p in places) {
        _put(kept, p, _at(before, p));
      }
      if (_said(kept) != said) {
        return "writes outside ${lands.what}: ${_apart(kept, before).join(", ")}";
      }
  }
  if (!c.canUndo) return "makes no undo step";
  c.undo();
  await _settle(tester);
  if (_said(_saved(c, state)) != said) return "one undo does not put it back";
  if (c.canUndo) return "makes more than one undo step";
  return null;
}

/// _pressIn presses [control] in [state] in the panel up, driving [c],
/// and says what was wrong, or nothing.
Future<String?> _pressIn(WidgetTester tester, CanvasController c, _State state,
    String section, String control) async {
  var lands = _landsOf(control, state)!;
  var found = _controls()[section]?[control];
  if (found == null) return "is not shown";
  var problem = await _check(tester, c, state, lands, found);
  var thrown = tester.takeException();
  if (problem != null) return "${lands.what}: $problem";
  if (thrown != null) return "threw: $thrown";
  return null;
}

/// _tryRow presses [control] in [state], in a panel built afresh or, with
/// [fresh] false, the one already up given a new controller, and says what
/// was wrong, or nothing.
Future<String?> _tryRow(
    WidgetTester tester, _State state, String section, String control,
    {required bool fresh}) async {
  var c = await _enter(tester, state, fresh: fresh);
  return _pressIn(tester, c, state, section, control);
}

/// BackgroundSweep is one group's sweep: [title] names its test, and [run]
/// is the test, made with testWidgets. It reads no semantics, so its test
/// is made with semanticsEnabled false.
typedef BackgroundSweep = ({String title, WidgetTesterCallback run});

/// backgroundSweepKeys is every key the panel shows in the states swept,
/// and backgroundSweepPressed every one a sweep pressed.
final Set<String> backgroundSweepKeys = {};
final Set<String> backgroundSweepPressed = {};

/// backgroundSweepPart is which test file sweeps the group [group] (each
/// style by its name, "canvas", the canvas's own background in every
/// style, and a stage and scenery on each): "light", "rings", "tech",
/// "graphic", "pitch", "canvas", "stage" or "scenery", each
/// canvas_background_sweep_panel_light_test.dart and so on, so that none
/// runs long.
/// Every group falls in one.
String backgroundSweepPart(String group) {
  if (group == "canvas") return "canvas";
  if (group.endsWith("stage")) return "stage";
  if (group.endsWith("scenery")) return "scenery";
  var style = ProceduralStyle.values.byName(group);
  if (style == ProceduralStyle.rings || style == ProceduralStyle.starfield) {
    return "rings";
  }
  return switch (style.family) {
    StyleFamily.light => "light",
    StyleFamily.organic => "rings",
    StyleFamily.tech => "tech",
    StyleFamily.graphic || StyleFamily.surface => "graphic",
    StyleFamily.sport => "pitch",
  };
}

/// setUpBackgroundSweeps sets up the sweeps of the groups [which] picks out
/// by name, and gives them to be made tests of.
List<BackgroundSweep> setUpBackgroundSweeps(bool Function(String group) which) {
  late Directory root;
  setUp(() {
    root = Directory.systemTemp.createTempSync("background_panel_sweep");
    CanvasStorage.rootOverride = root.path;
    CanvasLibrary.resetForTest();
    SavedPresetStore.pitchViews.forget();
    forgetPanelsForTest();
    forgetSectionsForTest();
  });
  tearDown(() {
    CanvasSection.openAll = false;
    CanvasStorage.rootOverride = null;
    root.deleteSync(recursive: true);
  });

  Future<void> sweep(WidgetTester tester, _Group group) async {
    setTestScreen(tester, const Size(300, 9000));
    var problems = <String>[];
    Set<String> shownNow() => {
          for (var MapEntry(key: s, value: controls) in _controls().entries)
            for (var control in controls.keys) "$s|$control",
        };
    var seen = <String>{};
    if (group.beside case var beside?) {
      await _enter(tester, beside);
      seen = shownNow();
    }
    for (var state in group.states) {
      var c = await _enter(tester, state);
      if (tester.takeException() case var thrown?) {
        problems.add("${state.name}: building the panel threw $thrown");
      }
      var built = shownNow();
      backgroundSweepKeys.addAll(built.map((s) => s.split("|").last));
      // Every setting of the style that its other answers let show.
      var ids = {for (var s in built) s.split("|").last};
      for (var p in state.shows == null ? state.edited.style.params : []) {
        if (state.edited.shows(p) && !ids.contains("param-${p.id}")) {
          problems.add("${state.name}: param-${p.id} should show but does not");
        }
      }
      var fresh = built.difference(seen);
      seen.addAll(built);
      for (var row in fresh.toList()..sort()) {
        var [section, control] = row.split("|");
        var at = "${state.name}: $section $control";
        var lands = _landsOf(control, state);
        if (lands == null) {
          problems.add("$at is shown but has no row");
          continue;
        }
        if (!state.pressed ||
            _failingYet.containsKey("${state.name}|$control")) {
          continue;
        }
        var problem = await _pressIn(tester, c, state, section, control);
        for (var again in const [false, true]) {
          if (problem == null) break;
          problem =
              await _tryRow(tester, state, section, control, fresh: again);
        }
        if (lands.afresh) {
          c = await _enter(tester, state);
        } else if (problem != null ||
            lands.at == _At.shown ||
            lands.at == _At.anything) {
          c = await _enter(tester, state, fresh: false);
        }
        if (lands.at != _At.asks) backgroundSweepPressed.add(control);
        if (problem != null) problems.add("$at $problem");
      }
    }
    await tester.pumpWidget(const SizedBox());
    expect(problems, isEmpty, reason: problems.join("\n"));
  }

  return [
    for (var group in _groups())
      if (which(group.name))
        (
          title: "${group.name}: each control writes where it says, "
              "one undo step",
          run: (tester) => sweep(tester, group),
        ),
  ];
}
