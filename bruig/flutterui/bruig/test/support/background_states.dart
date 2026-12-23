import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'package:bruig/plugin_system/canvas/model/pitch_camera.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_params.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_rings.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_spec.dart';
import 'package:bruig/plugin_system/canvas/render/procedural/generators.dart';

// background_states.dart is every way a generated background can be drawn:
// each style with each answer to each of its choices (a kind, a mode, a
// shape, a layout, a view), for the drawing sweep
// (canvas_background_sweep_drawn_test.dart) and the pictures kept of it
// (canvas_background_pictures_test.dart).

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
