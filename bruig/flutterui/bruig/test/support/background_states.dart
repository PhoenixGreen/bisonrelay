import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'package:bruig/plugin_system/canvas/model/backdrop.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/background_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_removal.dart';
import 'package:bruig/plugin_system/canvas/model/parallax_scenery.dart';
import 'package:bruig/plugin_system/canvas/model/pitch_camera.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_params.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_rings.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_spec.dart';
import 'package:bruig/plugin_system/canvas/model/stage_camera.dart';
import 'package:bruig/plugin_system/canvas/model/stage_set.dart';
import 'package:bruig/plugin_system/canvas/presets/parallax_looks.dart';
import 'package:bruig/plugin_system/canvas/render/procedural/generators.dart';
import 'package:bruig/plugin_system/canvas/render/raster_cache.dart'
    show pixelCanvas;
import 'package:bruig/plugin_system/canvas/render/scene_renderer.dart';

// background_states.dart is every way a generated background can be drawn:
// each style with each answer to each of its choices (a kind, a mode, a
// shape, a layout, a view), for the drawing sweep
// (canvas_background_sweep_drawn_test.dart) and the pictures kept of it
// (canvas_background_pictures_test.dart); and a background showing a 3D
// stage or scenery, for the pictures kept of those.

/// BackgroundState is one style with one answer to one of its choices:
/// [name] is the style's name for a style with no choices, else the style's,
/// the choice's and the answer's, as "dotGrid-dotShape-2".
typedef BackgroundState = ({String name, ProceduralSpec spec});

/// backgroundSize is the size each is drawn at: small, so that a hundred and
/// more are cheap, and still wide enough to hold a pattern.
const ui.Size backgroundSize = ui.Size(160, 90);

/// backgroundTimes are the moments each is drawn at, in seconds: the first
/// for every one, both for a style that can move.
const backgroundTimes = [0.5, 3.3];

/// _base is [style] in colours that read against each other, full enough to
/// show its marks, and moving where it can: rings without their build-up,
/// which opens on an empty page.
ProceduralSpec _base(ProceduralStyle style) => ProceduralSpec(
      style: style,
      seed: 4,
      background: const Color(0xFF000000),
      foreground: const Color(0xFF00FF88),
      accent: const Color(0xFFFFFFFF),
      density: 0.9,
      intensity: 1,
      variation: 0.6,
      vignette: 0,
      animated: ProceduralSpec(style: style).moves,
      rings: const RingSpec(buildUp: false),
    );

/// _shownWith is [params] with what [p] needs to be shown at all (see
/// StyleParam.onlyWhen): each condition met by its first answer.
Map<String, double> _shownWith(StyleParam p, Map<String, double> params) => {
      for (var MapEntry(:key, :value) in p.onlyWhen.entries)
        key: value.first.index.toDouble(),
      ...params,
    };

/// backgroundStates are every style, once for each answer to each of its
/// choices; a style with none, once. A choice that puts other settings in
/// place (a pitch's View) puts them in place here too, as the panel does.
List<BackgroundState> backgroundStates() => [
      for (var style in ProceduralStyle.values)
        if (style.params.where((p) => p.isChoice).isEmpty)
          (name: style.name, spec: _base(style))
        else
          for (var p in style.params)
            if (p.isChoice)
              for (var answer = 0; answer < p.choices.length; answer++)
                (
                  name: "${style.name}-${p.id}-$answer",
                  spec: _base(style).copyWith(
                      params: _shownWith(p, {
                    p.id: answer.toDouble(),
                    if (p.id == "view")
                      ...pitchSavedCamera({p.id: answer.toDouble()}),
                  })),
                ),
    ];

/// drawBackground is [spec] drawn at [backgroundSize] at [time], for the
/// caller to read and dispose of.
Future<ui.Image> drawBackground(ProceduralSpec spec, double time) {
  var recorder = ui.PictureRecorder();
  paintProcedural(ui.Canvas(recorder), Offset.zero & backgroundSize, spec,
      time: time, frameRate: 30);
  var picture = recorder.endRecording();
  return picture
      .toImage(backgroundSize.width.round(), backgroundSize.height.round())
      .whenComplete(picture.dispose);
}

/// BackdropState is a Background element showing a 3D stage or scenery,
/// drawn at [zoom] times [backgroundSize] as the editor draws it zoomed in,
/// and at [times]: a stage's every frame alike, scenery that drifts not.
typedef BackdropState = ({
  String name,
  BackgroundElement element,
  double zoom,
  List<double> times,
});

BackgroundElement _backdrop(
        {StageSet? stage, List<ParallaxLayer> layers = const []}) =>
    BackgroundElement(
        ElementBase(
            id: "bg",
            width: backgroundSize.width,
            height: backgroundSize.height),
        backdrop: stage == null ? BackdropKind.parallax : BackdropKind.stage,
        stage: stage,
        parallax: stage == null
            ? ParallaxScenery(
                camera: const ParallaxCamera(x: 40, y: 6, zoom: 1.2),
                layers: layers)
            : null);

/// _sky is behind every scenery state's layer, so that what is drawn over
/// it is seen against something.
const _sky = ParallaxLayer(kind: SceneryKind.sky, scrollX: 0, scrollY: 0);

/// backdropStates are a stage on each floor, in each light and without its
/// wall, each from two shots; and scenery of each kind over a sky, drifting,
/// and a still pattern layer at the editor's zoom 1 and 2, each at both
/// [backgroundTimes].
List<BackdropState> backdropStates() {
  var shots = [cameraShots.first, cameraShots[4]];
  const stage = StageSet();
  BackdropState still(String name, StageSet s) => (
        name: name,
        element: _backdrop(stage: s),
        zoom: 1,
        times: const [0.5],
      );
  BackdropState moving(String name, List<ParallaxLayer> layers,
          {double zoom = 1}) =>
      (
        name: name,
        element: _backdrop(layers: layers),
        zoom: zoom,
        times: backgroundTimes,
      );
  return [
    for (var shot in shots)
      for (var (what, s) in [
        for (var p in FloorPattern.values)
          ("floor-${p.name}", stage.copyWith(pattern: p)),
        for (var l in StageLight.values)
          ("light-${l.name}", stage.copyWith(light: l)),
        ("no-wall", stage.copyWith(wall: false)),
      ])
        still("stage-${shot.name.toLowerCase().replaceAll(" ", "-")}-$what",
            s.copyWith(camera: shot.camera)),
    for (var kind in SceneryKind.values)
      moving("scenery-${kind.name}", [
        if (kind != SceneryKind.sky) _sky,
        parallaxLayerStart(kind).copyWith(
            assetId: kind == SceneryKind.picture ? backdropPicture : null,
            autoX: 14,
            autoY: kind == SceneryKind.clouds ? 3 : 0,
            loopDrift: false),
      ]),
    for (var zoom in const [1.0, 2.0])
      moving(
          "scenery-pattern-zoom-${zoom.round()}",
          [
            ParallaxLayer(
                kind: SceneryKind.pattern,
                spec: _base(ProceduralStyle.dotGrid).copyWith(animated: false),
                anchor: LayerAnchor.fill,
                size: 0.5,
                repeatY: true,
                autoX: 9),
          ],
          zoom: zoom),
  ];
}

/// backdropPicture is the picture a picture layer shows: [BackdropPictures]
/// hands it over.
const backdropPicture = "backdrop-picture";

/// BackdropPictures hands a picture layer its picture: a small one made in
/// [make], since a test reads no files.
class BackdropPictures extends CanvasImageSource {
  ui.Image? _picture;

  Future<void> make() async {
    var recorder = ui.PictureRecorder();
    var canvas = ui.Canvas(recorder);
    canvas.drawRect(const Rect.fromLTWH(0, 12, 24, 12),
        Paint()..color = const Color(0xFF2E7D32));
    canvas.drawCircle(
        const Offset(12, 8), 6, Paint()..color = const Color(0xFFFFB300));
    var picture = recorder.endRecording();
    _picture = await picture.toImage(24, 24);
    picture.dispose();
  }

  void dispose() => _picture?.dispose();

  @override
  ui.Image? resolve(String assetId, BackgroundRemoval removal) =>
      assetId == backdropPicture ? _picture : null;
}

/// drawBackdrop is [state] drawn at [time] through the renderer, as the
/// editor draws the element, for the caller to read and dispose of.
Future<ui.Image> drawBackdrop(BackdropState state, double time,
    {CanvasImageSource? images}) {
  const rate = 24;
  var doc =
      CanvasDocument(frames: 96, frameRate: rate).addElement(state.element);
  var recorder = ui.PictureRecorder();
  // A picture of its own pixels, as a frame on the screen is.
  var canvas = pixelCanvas(recorder)..scale(state.zoom);
  paintElement(canvas, state.element, (time * rate).round(),
      frameRate: rate, images: images, document: doc);
  var picture = recorder.endRecording();
  return picture
      .toImage((backgroundSize.width * state.zoom).round(),
          (backgroundSize.height * state.zoom).round())
      .whenComplete(picture.dispose);
}
