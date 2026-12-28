import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/model/backdrop.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_params.dart'
    show Amount;
import 'package:bruig/plugin_system/canvas/model/stage_camera.dart';
import 'package:bruig/plugin_system/canvas/model/stage_set.dart';
import 'package:bruig/plugin_system/canvas/render/stage3d/stage3d_painter.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/orbit_pad.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/element_sections.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_parts.dart';
import 'package:flutter/material.dart';

// stage_settings.dart is a 3D stage's camera, set and light, each choice a
// tile drawn from this stage itself.

List<Widget> stageSettings(
  BuildContext context,
  CanvasController controller,
  Carried<StageSet> stage,
  void Function(Carried<StageSet>) write,
  VoidCallback begin,
  VoidCallback commit,
) {
  var panel = _StagePanel(controller, stage, write, begin, commit);
  return [panel.camera(), panel.set(), panel.light()];
}

/// _StagePanel is one build of a stage's panel: the stage, how a change to
/// it is written, and its three sections.
class _StagePanel {
  final CanvasController controller;
  final Carried<StageSet> stage;
  final void Function(Carried<StageSet>) write;
  final VoidCallback begin, commit;
  _StagePanel(this.controller, this.stage, this.write, this.begin, this.commit);

  StageSet get e => stage.value;

  /// start is what each number goes back to on a double click: the camera
  /// as made.
  static const start = StageCamera();

  void put(Carried<StageSet> next) {
    begin();
    write(next);
    commit();
  }

  void now(StageSet next) => put(stage.withValue(next));

  // A tile drawn from the stage as [next] would make it: on its own track,
  // so a keyed camera is drawn as keyed on the first frame.
  void tile(ui.Canvas canvas, Size size, StageSet next) =>
      paintStage(canvas, Offset.zero & size, stage.withValue(next), 0);

  // What the tiles draw from: the stage and its keys, not where it sits on
  // the page, so moving it does not draw every tile again. A shot brings
  // its own camera, so turning this one draws only the floors and lights.
  Object get drawn => (e, stage.track);

  void film(StageCamera next, {bool live = false}) {
    var filmed = controller.stageFilmed(stage, next);
    if (live) {
      write(filmed);
    } else {
      put(filmed);
    }
  }

  Widget camera() {
    var camera = stage.cameraAt(controller.frame);
    return kindSection("stage", "camera",
        icon: Icons.videocam_outlined,
        title: "Camera",
        summary: "${camera.lens.round()} mm · ${camera.distance.toStringAsFixed(1)} m"
            "${cameraKeyedSaid(controller, stage)}",
        initiallyOpen: true,
        children: [
          _shots(camera),
          _whereItIs(camera),
          _looksAt(camera),
          cameraKeyGroup(controller, stage,
              keyPrefix: "stage",
              help: "Key the camera on one frame, change it on a later one, "
                  "and it moves between them -- a dolly in, a crane up, an "
                  "orbit round. Once it is keyed, every change of camera is "
                  "made on the frame being looked at."),
        ]);
  }

  Widget _shots(StageCamera camera) => CanvasTiles<int>(
        label: "Shot",
        help: "A ready-made camera. Characters on the stage are seen "
            "through it -- placed, sized and turned by it.",
        columns: 4,
        previewHeight: 44,
        tiles: [
          for (var (i, shot) in cameraShots.indexed)
            CanvasTile(i, shot.name,
                drawnFrom: (e.copyWith(camera: start), stage.track),
                paint: (canvas, size) =>
                    tile(canvas, size, e.copyWith(camera: shot.camera))),
        ],
        selected: (i) => _sameCamera(cameraShots[i].camera, camera),
        keyOf: (i) => "stageShot-${cameraShots[i].name}",
        onPick: (i) => film(cameraShots[i].camera),
      );

  Widget _whereItIs(StageCamera camera) => CanvasControlGroup(
          label: "Where it is",
          help: "Drag the globe to orbit the camera round the stage -- "
              "across to go round, down to look from higher -- or hold "
              "Option and drag on the stage itself. Orbit swings the "
              "camera round the stage; Height raises it to look down; "
              "Distance moves it nearer or further; Lens is wide at "
              "24 mm and close at 85.",
          children: [
            CanvasOrbitPad(
              key: const ValueKey("stageOrbitPad"),
              turn: camera.yaw,
              tilt: camera.pitch,
              minTilt: StageCamera.pitchRange.least,
              maxTilt: StageCamera.pitchRange.most,
              rest: (start.yaw, start.pitch),
              tooltip: "Drag to orbit the camera: across to go round "
                  "the stage, down to look from higher. Double click "
                  "for the camera's start.",
              onStart: begin,
              onChanged: (t, k) =>
                  film(camera.copyWith(yaw: t, pitch: k), live: true),
              onEnd: commit,
            ),
            _stepper("stageYaw", "Orbit", camera.yaw, StageCamera.orbitRange,
                15, "°", start.yaw, (v) => camera.copyWith(yaw: v)),
            _stepper(
                "stagePitch",
                "Height",
                camera.pitch,
                StageCamera.pitchRange,
                5,
                "°",
                start.pitch,
                (v) => camera.copyWith(pitch: v)),
            _stepper(
                "stageDistance",
                "Distance",
                camera.distance,
                StageCamera.distanceRange,
                0.5,
                " m",
                start.distance,
                (v) => camera.copyWith(distance: v),
                decimals: 1),
            _stepper("stageLens", "Lens", camera.lens, StageCamera.lensRange, 5,
                " mm", start.lens, (v) => camera.copyWith(lens: v)),
          ]);

  // The aim: a metre over the floor's middle until panned or framed, both
  // by the view controls at the stage's right.
  Widget _looksAt(StageCamera camera) => CanvasControlGroup(
          label: "Looks at",
          help: "Where the camera looks, in metres from a metre above "
              "the middle of the floor: across, up and nearer. Pan and "
              "Frame in the view controls at the stage's right move it; "
              "Reset there puts it back in the middle.",
          children: [
            _stepper("stageAimX", "Across", camera.tx, StageCamera.aimAcross,
                0.25, " m", start.tx, (v) => camera.copyWith(tx: v),
                decimals: 2),
            _stepper("stageAimY", "Up", camera.ty, StageCamera.aimUp, 0.25,
                " m", start.ty, (v) => camera.copyWith(ty: v),
                decimals: 2),
            _stepper("stageAimZ", "Nearer", camera.tz, StageCamera.aimNearer,
                0.25, " m", start.tz, (v) => camera.copyWith(tz: v),
                decimals: 2),
          ]);

  /// _stepper is a number of the camera's, over [range], filmed live as it
  /// changes; [rest] is what a double click puts back.
  CanvasStepper _stepper(
          String key,
          String label,
          double value,
          Amount range,
          double step,
          String suffix,
          double rest,
          StageCamera Function(double) set,
          {int decimals = 0}) =>
      CanvasStepper(
        key: ValueKey(key),
        label: label,
        value: value,
        min: range.least,
        max: range.most,
        step: step,
        decimals: decimals,
        suffix: suffix,
        defaultValue: rest,
        onChanged: (v) => film(set(v), live: true),
        onCommit: commit,
      );

  Widget set() => kindSection("stage", "set",
          icon: Icons.foundation_outlined,
          title: "Set",
          summary: "${e.pattern.label} floor${e.wall ? " · back wall" : ""}",
          children: [
            _floors(),
            CanvasControlGroup(
                label: "Colours and size",
                help: "The floor, the back wall and the sky behind; how far "
                    "the floor runs each way from the middle, in metres.",
                children: [
                  CanvasColorButton(
                    label: "Floor",
                    color: e.floor,
                    onChanged: (c) => now(e.copyWith(floor: c)),
                  ),
                  CanvasColorButton(
                    label: "Wall",
                    color: e.wallColor,
                    onChanged: (c) => now(e.copyWith(wallColor: c)),
                  ),
                  CanvasColorButton(
                    label: "Sky",
                    color: e.sky,
                    onChanged: (c) => now(e.copyWith(sky: c)),
                  ),
                  CanvasToggle(
                    key: const ValueKey("stageWall"),
                    label: "Back wall",
                    value: e.wall,
                    onChanged: (v) => now(e.copyWith(wall: v)),
                  ),
                  CanvasStepper(
                    key: const ValueKey("stageSize"),
                    label: "Floor size",
                    value: e.size,
                    min: StageSet.sizeRange.least,
                    max: StageSet.sizeRange.most,
                    suffix: " m",
                    defaultValue: StageSet.initial.size,
                    onChanged: (v) =>
                        write(stage.withValue(e.copyWith(size: v))),
                    onCommit: commit,
                  ),
                ]),
          ]);

  Widget _floors() => CanvasTiles<FloorPattern>(
        label: "Floor",
        help: "What the floor is made of. Its colour is below.",
        columns: 5,
        previewHeight: 40,
        tiles: [
          for (var p in FloorPattern.values)
            CanvasTile(p, p.label,
                drawnFrom: drawn,
                paint: (canvas, size) =>
                    tile(canvas, size, e.copyWith(pattern: p))),
        ],
        selected: (p) => e.pattern == p,
        keyOf: (p) => "stageFloor-${p.name}",
        onPick: (p) => now(e.copyWith(pattern: p)),
      );

  Widget light() => kindSection("stage", "light",
          icon: Icons.wb_sunny_outlined,
          title: "Light",
          summary: e.light.label,
          children: [
            CanvasTiles<StageLight>(
              label: "Light",
              help: "How the stage is lit: a colour laid over it and everyone "
                  "on it, and which way their shadows fall.",
              columns: 3,
              previewHeight: 40,
              tiles: [
                for (var l in StageLight.values)
                  CanvasTile(l, l.label,
                      drawnFrom: drawn,
                      paint: (canvas, size) =>
                          tile(canvas, size, e.copyWith(light: l))),
              ],
              selected: (l) => e.light == l,
              keyOf: (l) => "stageLight-${l.name}",
              onPick: (l) => now(e.copyWith(light: l)),
            ),
          ]);
}

bool _sameCamera(StageCamera a, StageCamera b) =>
    (a.yaw - b.yaw).abs() < 0.5 &&
    (a.pitch - b.pitch).abs() < 0.5 &&
    (a.distance - b.distance).abs() < 0.05 &&
    (a.lens - b.lens).abs() < 0.5 &&
    (a.tx - b.tx).abs() < 0.01 &&
    (a.ty - b.ty).abs() < 0.01 &&
    (a.tz - b.tz).abs() < 0.01;
