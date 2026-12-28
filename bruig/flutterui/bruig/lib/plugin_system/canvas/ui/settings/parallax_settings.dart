import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import 'package:bruig/plugin_system/canvas/model/backdrop.dart';
import 'package:bruig/plugin_system/canvas/model/parallax_scenery.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_params.dart'
    show Amount;
import 'package:bruig/plugin_system/canvas/presets/parallax_looks.dart';
import 'package:bruig/plugin_system/canvas/render/parallax_painter.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/picking/recent_pictures.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/backdrop_settings.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/background/background_settings.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_parts.dart';

// parallax_settings.dart is parallax scenery's settings: its layers,
// starting scenes, the panning camera, and the picked layer's depth.

/// ParallaxSettings edits [scenery], handing each edit to [write] to put
/// back where the scenery lives.
class ParallaxSettings extends StatefulWidget {
  final CanvasController controller;
  final Carried<ParallaxScenery> scenery;
  final Widget picker;
  final void Function(Carried<ParallaxScenery>) write;
  final VoidCallback begin;
  final VoidCallback commit;
  final String rememberAs;

  const ParallaxSettings({
    required this.controller,
    required this.scenery,
    required this.picker,
    required this.write,
    required this.begin,
    required this.commit,
    required this.rememberAs,
    super.key,
  });

  @override
  State<ParallaxSettings> createState() => _ParallaxSettingsState();
}

class _ParallaxSettingsState extends State<ParallaxSettings> {
  /// picked is the layer being edited, the panel's to remember, not the
  /// document's. Null for the front one.
  int? picked;

  Carried<ParallaxScenery> get carried => widget.scenery;
  ParallaxScenery get p => carried.value;
  CanvasController get controller => widget.controller;

  void _now(ParallaxScenery next) {
    widget.begin();
    widget.write(carried.withValue(next));
    widget.commit();
  }

  void _layers(List<ParallaxLayer> next, {int? select}) {
    _now(p.copyWith(layers: next));
    if (select != null) setState(() => picked = select);
  }

  @override
  Widget build(BuildContext context) {
    var layers = p.layers;
    var at = layers.isEmpty
        ? null
        : (picked ?? layers.length - 1).clamp(0, layers.length - 1);
    var camera = carried.cameraAt(controller.frame);
    var remember = widget.rememberAs;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        backdropTopSection(BackdropKind.parallax, remember,
            summary: "Parallax · ${layers.length} "
                "${layers.length == 1 ? "layer" : "layers"}",
            children: [widget.picker, _list(layers, at)]),
        _looks(layers, remember),
        CanvasSection(
          key: const ValueKey("parallaxSection-camera"),
          icon: Icons.videocam_outlined,
          title: "Camera",
          summary: "${camera.x.round()}, ${camera.y.round()}"
              "${camera.zoom == 1 ? "" : " · ×${camera.zoom.toStringAsFixed(2)}"}"
              "${cameraKeyedSaid(controller, carried)}",
          remember: "$remember.parallaxCamera",
          initiallyOpen: true,
          children: _camera(camera),
        ),
        if (at != null)
          CanvasSection(
            key: const ValueKey("parallaxSection-layer"),
            icon: Icons.tune,
            title: layers[at].title,
            summary: "Moves ${(layers[at].scrollX * 100).round()}%",
            remember: "$remember.parallaxLayer",
            initiallyOpen: true,
            children: _layer(context, at, layers[at]),
          ),
      ],
    );
  }

  /// _looks are the whole scenes to start from.
  Widget _looks(List<ParallaxLayer> layers, String remember) => CanvasSection(
        key: const ValueKey("parallaxSection-looks"),
        icon: Icons.landscape_outlined,
        title: "Scenes",
        summary: parallaxLooks
                .where((l) => listEquals(l.layers, layers))
                .firstOrNull
                ?.name ??
            "Your own",
        remember: "$remember.parallaxLooks",
        children: [
          CanvasTiles<int>(
            label: "Start from",
            help: "A whole scene, back to front. Every layer can be "
                "changed, moved, hidden or taken out afterwards.",
            columns: 3,
            previewHeight: 48,
            tiles: [
              for (var (i, look) in parallaxLooks.indexed)
                CanvasTile(i, look.name,
                    paint: (canvas, size) => paintParallax(
                        canvas, Offset.zero & size, look.scenery, 0)),
            ],
            selected: (i) => listEquals(parallaxLooks[i].layers, layers),
            keyOf: (i) => "parallaxLook-${parallaxLooks[i].name}",
            onPick: (i) => _layers(parallaxLooks[i].layers,
                select: parallaxLooks[i].layers.length - 1),
          ),
        ],
      );

  Widget _list(List<ParallaxLayer> layers, int? at) {
    var full = layers.length >= maxParallaxLayers;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Front first, as a stack is seen from the camera.
        for (var i = layers.length - 1; i >= 0; i--) _row(layers, i, at),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: CanvasDropdown<SceneryKind?>(
            key: const ValueKey("parallaxAdd"),
            label: full ? "As many layers as there can be" : "Add a layer",
            value: null,
            width: 170,
            options: [
              (null, "Choose…"),
              if (!full)
                for (var k in SceneryKind.values) (k, k.label),
            ],
            onChanged: (k) {
              if (k == null) return;
              _layers([...layers, parallaxLayerStart(k)],
                  select: layers.length);
            },
          ),
        ),
      ],
    );
  }

  /// _row is layer [i] in the list, [at] the one picked.
  Widget _row(List<ParallaxLayer> layers, int i, int? at) {
    var layer = layers[i];
    return LayerRow(
      key: ValueKey("parallaxLayer-$i"),
      keyPrefix: "parallax",
      index: i,
      thumb: SizedBox(
        width: 44,
        height: 26,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: CustomPaint(painter: _LayerThumb(layer)),
        ),
      ),
      title: "${layer.title} · ${(layer.scrollX * 100).round()}%",
      chosen: at == i,
      onTap: () => setState(() => picked = i),
      visible: layer.visible,
      onVisible: () =>
          _now(p.withLayer(i, layer.copyWith(visible: !layer.visible))),
      upTooltip: "Nearer: in front of the one above",
      onUp: i == layers.length - 1
          ? null
          : () => _layers(
              [...layers]
                ..insert(i + 2, layers[i])
                ..removeAt(i),
              select: i + 1),
      downTooltip: "Further: behind the one below",
      onDown: i == 0
          ? null
          : () => _layers(
              [...layers]
                ..removeAt(i)
                ..insert(i - 1, layer),
              select: i - 1),
      onDelete: () =>
          _layers([...layers]..removeAt(i), select: (i - 1).clamp(0, 1 << 20)),
    );
  }

  List<Widget> _camera(ParallaxCamera camera) {
    var animated = controller.document.isAnimated;
    void film(ParallaxCamera next) =>
        widget.write(controller.parallaxFilmed(carried, next));
    var across = controller.document.size.width * 1.5;
    return [
      _whereItLooks(camera, film),
      cameraKeyGroup(controller, carried,
          keyPrefix: "parallax",
          help: "Key the camera on one frame, move it on a later one, and "
              "it pans between them. Pan across keys the whole move at "
              "once: from where the camera is on the first frame to a page "
              "and a half further on by the last.",
          more: [
            CanvasTextButton(
              key: const ValueKey("parallaxPanAcross"),
              icon: Icons.east,
              label: "Pan across",
              onPressed: animated
                  ? () {
                      controller.beginInteraction();
                      controller.panAcross(carried, across);
                      controller.endInteraction();
                    }
                  : null,
            ),
          ]),
    ];
  }

  /// _whereItLooks is the camera's place and zoom, each change handed to
  /// [film].
  Widget _whereItLooks(
      ParallaxCamera camera, void Function(ParallaxCamera) film) {
    // What each number goes back to on a double click: the camera as made.
    const start = ParallaxCamera();
    return CanvasControlGroup(
        label: "Where it looks",
        help: "How far the camera has travelled across and down the "
            "scene, in the canvas's units, and how far it is zoomed in. "
            "Each layer moves by its own share of that -- so the far "
            "hills slide slowly and the near ground keeps up. Hold Option "
            "and drag on the canvas to pan it by hand.",
        children: [
          CanvasStepper(
            key: const ValueKey("parallaxCamX"),
            label: "Across",
            value: camera.x,
            min: ParallaxAmounts.camera.least,
            max: ParallaxAmounts.camera.most,
            step: 50,
            defaultValue: start.x,
            onChanged: (v) => film(camera.copyWith(x: v)),
            onCommit: widget.commit,
          ),
          CanvasStepper(
            key: const ValueKey("parallaxCamY"),
            label: "Down",
            value: camera.y,
            min: ParallaxAmounts.camera.least,
            max: ParallaxAmounts.camera.most,
            step: 25,
            defaultValue: start.y,
            onChanged: (v) => film(camera.copyWith(y: v)),
            onCommit: widget.commit,
          ),
          CanvasStepper(
            key: const ValueKey("parallaxCamZoom"),
            label: "Zoom",
            value: camera.zoom,
            min: ParallaxAmounts.zoom.least,
            max: ParallaxAmounts.zoom.most,
            step: 0.1,
            decimals: 2,
            suffix: "×",
            defaultValue: start.zoom,
            onChanged: (v) => film(camera.copyWith(zoom: v)),
            onCommit: widget.commit,
          ),
        ]);
  }

  List<Widget> _layer(BuildContext context, int i, ParallaxLayer layer) {
    var edit = _LayerEdit(this, i, layer);
    var kind = layer.kind;
    return [
      if (kind.drawn) edit.look(),
      if (kind == SceneryKind.picture) edit.picture(context),
      if (kind == SceneryKind.pattern) edit.pattern(),
      edit.depth(),
      edit.placing(),
    ];
  }
}

/// _LayerEdit is the picked layer's settings, a group a method: layer [i]
/// of [state]'s scenery, as [layer].
class _LayerEdit {
  final _ParallaxSettingsState state;
  final int i;
  final ParallaxLayer layer;
  _LayerEdit(this.state, this.i, this.layer);

  ParallaxScenery get p => state.p;
  SceneryKind get kind => layer.kind;

  /// start is what a double click puts back.
  static const start = ParallaxLayer();

  void live(ParallaxLayer next) =>
      state.widget.write(state.carried.withValue(p.withLayer(i, next)));
  void now(ParallaxLayer next) => state._now(p.withLayer(i, next));

  // After a dialog: the layer as it is now, so what changed while the
  // dialog was open is kept; nothing where it has gone.
  void picked(String id) {
    if (!state.mounted || i >= p.layers.length) return;
    now(p.layers[i].copyWith(assetId: id));
  }

  // A number field over [range], shown a hundred times over where it is
  // [percent]; [reset] is what a double click puts back.
  CanvasStepper stepper(String key, String label, double value, Amount range,
      double step, ParallaxLayer Function(double) set,
      {bool percent = false, double? reset}) {
    var k = percent ? 100.0 : 1.0;
    return CanvasStepper(
      key: ValueKey("parallax-$key"),
      label: label,
      value: value * k,
      min: range.least * k,
      max: range.most * k,
      step: step,
      suffix: percent ? "%" : "",
      defaultValue: reset == null ? null : reset * k,
      onChanged: (v) {
        state.widget.begin();
        live(set(v / k));
      },
      onCommit: state.widget.commit,
    );
  }

  Widget look() => CanvasControlGroup(
          label: "Look",
          help: switch (kind) {
            SceneryKind.sky => "The top of the sky and the horizon; "
                "Sun is the size of a sun or moon in it, none at nought.",
            SceneryKind.clouds =>
              "The clouds' light and their shade; Amount is how many.",
            SceneryKind.city => "The buildings and their lit windows; "
                "Amount is how many buildings to a page.",
            SceneryKind.trees => "Amount is how many trees to a page.",
            _ => "Its colour, and the haze at its top; Height is how "
                "tall it stands, Amount how rough.",
          },
          children: [
            CanvasColorButton(
              label: kind == SceneryKind.sky ? "Top" : "Colour",
              color: layer.color,
              onChanged: (c) => now(layer.copyWith(color: c)),
            ),
            if (kind != SceneryKind.trees)
              CanvasColorButton(
                label: switch (kind) {
                  SceneryKind.sky => "Horizon",
                  SceneryKind.city => "Windows",
                  SceneryKind.clouds => "Shade",
                  _ => "Haze",
                },
                color: layer.color2,
                onChanged: (c) => now(layer.copyWith(color2: c)),
              ),
            if (kind.silhouette)
              stepper("height", "Height", layer.height, ParallaxAmounts.height,
                  2, (v) => layer.copyWith(height: v),
                  percent: true),
            stepper(
                "amount",
                kind == SceneryKind.sky ? "Sun" : "Amount",
                layer.amount,
                ParallaxAmounts.amount,
                5,
                (v) => layer.copyWith(amount: v),
                percent: true),
            CanvasIconButton(
              key: const ValueKey("parallaxShuffle"),
              icon: Icons.casino_outlined,
              tooltip: "Try the next variation",
              onPressed: () => now(layer.copyWith(seed: layer.seed + 1)),
            ),
          ]);

  Widget picture(BuildContext context) => CanvasControlGroup(
          label: "Picture",
          help: "A picture with a see-through sky works best -- a row of "
              "trees, a skyline -- so the layers behind show through it.",
          children: [
            ...pictureChoosers(context, picked,
                fileKey: const ValueKey("parallaxPicture"),
                fileIcon: Icons.add_photo_alternate_outlined,
                fileLabel: layer.assetId.isEmpty
                    ? "Choose a picture"
                    : "Change the picture",
                libraryKey: const ValueKey("parallaxFromPictures")),
            // Or one of the library's drawings, as a picture.
            libraryChooser(context, picked,
                key: const ValueKey("parallaxFromVectors"),
                drawings: true,
                icon: Icons.gesture),
          ]);

  Widget pattern() => CanvasControlGroup(label: "Pattern", children: [
        patternStyleDropdown(
          key: const ValueKey("parallaxPatternStyle"),
          spec: layer.spec,
          onChanged: (s) => now(layer.copyWith(spec: s)),
        ),
        patternLookDropdown(
          spec: layer.spec,
          onChanged: (s) => now(layer.copyWith(spec: s)),
        ),
      ]);

  Widget depth() => CanvasControlGroup(
          label: "Depth",
          help: "How much of the camera's move this layer makes: 0% stays "
              "put, like a sky; 100% keeps up with the camera, like the "
              "ground it travels over; more than 100% passes in front. "
              "Drift moves it by itself, in units a second -- clouds "
              "crossing the sky -- evened out, while it loops with the "
              "timeline, to go round a whole number of times each time "
              "the timeline loops, so a cloud comes back where it was "
              "instead of jumping.",
          children: [
            stepper("scrollX", "Across", layer.scrollX, ParallaxAmounts.scroll,
                5, (v) => layer.copyWith(scrollX: v),
                percent: true, reset: start.scrollX),
            stepper("scrollY", "Down", layer.scrollY, ParallaxAmounts.scroll, 5,
                (v) => layer.copyWith(scrollY: v),
                percent: true, reset: start.scrollY),
            stepper("autoX", "Drift across", layer.autoX, ParallaxAmounts.drift,
                5, (v) => layer.copyWith(autoX: v),
                reset: start.autoX),
            stepper("autoY", "Drift down", layer.autoY, ParallaxAmounts.drift,
                5, (v) => layer.copyWith(autoY: v),
                reset: start.autoY),
            if (layer.autoX != 0 || layer.autoY != 0)
              CanvasToggle(
                key: const ValueKey("parallaxLoopDrift"),
                label: "Drift loops with the timeline",
                value: layer.loopDrift,
                onChanged: (v) => now(layer.copyWith(loopDrift: v)),
              ),
          ]);

  Widget placing() => CanvasControlGroup(
          label: "Placing",
          help: "Where it sits in the page, how big one tile of it is, and "
              "whether it goes on for ever across or down -- with repeat "
              "off it ends, and the camera can pan past it.",
          children: [
            CanvasSegmented<LayerAnchor>(
              key: const ValueKey("parallaxAnchor"),
              options: [for (var a in LayerAnchor.values) (a, a.label)],
              value: layer.anchor,
              keyOf: (a) => "parallaxAnchor-${a.name}",
              onChanged: (a) => now(layer.copyWith(anchor: a)),
            ),
            stepper("size", "Size", layer.size, ParallaxAmounts.size, 10,
                (v) => layer.copyWith(size: v),
                percent: true, reset: start.size),
            stepper(
                "offsetX",
                "Nudge across",
                layer.offset.dx,
                ParallaxAmounts.offset,
                10,
                (v) => layer.copyWith(offset: Offset(v, layer.offset.dy)),
                reset: start.offset.dx),
            stepper(
                "offsetY",
                "Nudge down",
                layer.offset.dy,
                ParallaxAmounts.offset,
                10,
                (v) => layer.copyWith(offset: Offset(layer.offset.dx, v)),
                reset: start.offset.dy),
            CanvasToggle(
              key: const ValueKey("parallaxRepeatX"),
              label: "Repeat across",
              value: layer.repeatX,
              onChanged: (v) => now(layer.copyWith(repeatX: v)),
            ),
            CanvasToggle(
              key: const ValueKey("parallaxRepeatY"),
              label: "Repeat down",
              value: layer.repeatY,
              onChanged: (v) => now(layer.copyWith(repeatY: v)),
            ),
            stepper("opacity", "Opacity", layer.opacity,
                ParallaxAmounts.opacity, 5, (v) => layer.copyWith(opacity: v),
                percent: true, reset: start.opacity),
          ]);
}

/// _LayerThumb is one layer by itself, at rest, for its row.
class _LayerThumb extends CustomPainter {
  final ParallaxLayer layer;
  _LayerThumb(this.layer);

  @override
  void paint(ui.Canvas canvas, Size size) {
    canvas.drawRect(
        Offset.zero & size, Paint()..color = const Color(0x22808080));
    paintParallax(
        canvas,
        Offset.zero & size,
        ParallaxScenery(layers: [layer.copyWith(visible: true, opacity: 1)]),
        0);
  }

  @override
  bool shouldRepaint(_LayerThumb old) => old.layer != layer;
}
