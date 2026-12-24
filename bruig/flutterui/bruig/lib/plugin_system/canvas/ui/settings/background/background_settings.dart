import 'package:flutter/material.dart';

import 'package:bruig/plugin_system/canvas/media/speech_text.dart'
    show cardinal;
import 'package:bruig/plugin_system/canvas/model/backdrop.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_limits.dart';
import 'package:bruig/plugin_system/canvas/model/pitch_camera.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_choices.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_effects.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_layers.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_light.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_metal.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_palettes.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_params.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_rings.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_spec.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_style_params.dart';
import 'package:bruig/plugin_system/canvas/presets/background_looks.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/picking/recent_pictures.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/backdrop_settings.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/background/background_thumb.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/pitch_orbit_pad.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/pitch_views.dart';

part 'background_panel_kit.dart';
part 'background_sections.dart';
part 'background_groups.dart';
part 'background_rings.dart';
part 'background_effects.dart';

// background_settings.dart is the one panel for a generated background, on the
// canvas or in an element. The five shared amounts (density, scale, intensity,
// variation, seed) and the colours show for every style, so every generator
// must give all five a meaning; see render/procedural/generators.dart.

/// ProceduralSettings edits a [ProceduralSpec].
class ProceduralSettings extends StatelessWidget {
  final ProceduralSpec spec;
  final ValueChanged<ProceduralSpec> onChanged;
  final VoidCallback onBegin;
  final VoidCallback onCommit;

  /// onReset puts the whole thing back to its default, where the caller has
  /// something for that to mean. Null leaves the button out.
  final VoidCallback? onReset;

  /// canvasFrames is how long the canvas is, for the button that makes one
  /// run of the movement fit it; null where there is none to offer.
  final int? canvasFrames;

  /// layer is whether this is a layer over a background: only its pattern is
  /// drawn, so the light, lens, film and the movement's run are not offered.
  final bool layer;

  /// fill is whether this is a pattern painted into text or a shape, with its
  /// style, look, colours and amounts on the row above: only the style's own
  /// settings and the effects are left.
  final bool fill;

  /// rememberAs is the name each of its sections is remembered open or
  /// shut under. See panel_kit.dart.
  final String rememberAs;

  /// kindPicker chooses what the background draws (this pattern, a 3D stage
  /// or parallax scenery), put first in its Pattern layers; null for a layer
  /// or a fill. See backdrop_settings.dart.
  final Widget? kindPicker;

  const ProceduralSettings({
    this.kindPicker,
    this.rememberAs = "background",
    required this.spec,
    required this.onChanged,
    required this.onBegin,
    required this.onCommit,
    this.onReset,
    this.canvasFrames,
    this.layer = false,
    this.fill = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    if (fill) {
      return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            ..._ownGroups(),
            if (spec.style.usesGlyphs) _symbols(),
            if (spec.style == ProceduralStyle.metal) _metalGroup(),
            _effects(),
          ]);
    }
    if (!layer) return _Layered(owner: this);
    return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: _sectioned(_groups(context)));
  }
}

/// _Layered is a background's settings with its layers: a list of them over
/// the settings of the one chosen, which is this panel's to remember, not
/// the document's.
class _Layered extends StatefulWidget {
  final ProceduralSettings owner;
  const _Layered({required this.owner});

  @override
  State<_Layered> createState() => _LayeredState();
}

class _LayeredState extends State<_Layered> {
  /// editing is nought for the background's own pattern, or one more than
  /// the index of the layer being edited.
  int editing = 0;

  ProceduralSettings get owner => widget.owner;
  ProceduralSpec get spec => owner.spec;

  void _layers(List<BackgroundLayer> next, {int? select}) {
    owner.onBegin();
    owner.onChanged(spec.copyWith(layers: next));
    owner.onCommit();
    if (select != null) setState(() => editing = select);
  }

  void _put(int i, BackgroundLayer next, {bool now = true}) {
    var layers = [...spec.layers];
    layers[i] = next;
    if (now) {
      _layers(layers);
    } else {
      owner.onChanged(spec.copyWith(layers: layers));
    }
  }

  /// _added is a new layer: a fine dot grid in the background's own colours,
  /// screened over it -- something to see at once, and to change from there.
  BackgroundLayer _added() {
    var first = looksFor(ProceduralStyle.dotGrid).firstOrNull?.spec ??
        const ProceduralSpec(style: ProceduralStyle.dotGrid);
    return BackgroundLayer(
      spec: first.copyWith(
        background: spec.background,
        foreground: spec.foreground,
        accent: spec.accent,
        vignette: 0,
      ),
      opacity: 0.6,
      blend: LayerBlend.screen,
    );
  }

  /// _layerRow is one row of the layer list: index nought is the
  /// background, the rest are layers; [at] is the one being edited.
  Widget _layerRow(int index, int at) {
    var layers = spec.layers;
    if (index == 0) {
      return LayerRow(
        key: const ValueKey("layerRow-0"),
        keyPrefix: "layer",
        index: 0,
        thumb: ProceduralThumb(spec.copyWith(layers: const [])),
        title: "Background · ${spec.style.label}",
        chosen: at == 0,
        onTap: () => setState(() => editing = 0),
      );
    }
    var layer = layers[index - 1];
    // A layer's base is the background's, unless it is plain: a wash.
    var shown = layer.spec.copyWith(
        background:
            layer.spec.style == ProceduralStyle.plain ? null : spec.background,
        vignette: 0);
    void moved(int to) {
      var next = [...layers];
      next.insert(to - 1, next.removeAt(index - 1));
      _layers(next, select: to);
    }

    return LayerRow(
      key: ValueKey("layerRow-$index"),
      keyPrefix: "layer",
      index: index,
      thumb: ProceduralThumb(shown),
      title: "${layer.spec.style.label}"
          "${layer.blend == LayerBlend.normal ? "" : " · ${layer.blend.label}"}",
      chosen: at == index,
      onTap: () => setState(() => editing = index),
      visible: layer.visible,
      onVisible: () => _put(index - 1, layer.copyWith(visible: !layer.visible)),
      onUp: index == layers.length ? null : () => moved(index + 1),
      onDown: index == 1 ? null : () => moved(index - 1),
      onDelete: () => _layers([...layers]..removeAt(index - 1), select: 0),
    );
  }

  /// _layerList is the layers, top first as a stack is seen from above,
  /// the background last, and the button that adds one.
  Widget _layerList(int at) {
    var layers = spec.layers;
    var most = cardinal(maxBackgroundLayers);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Top first, as a stack is seen from above: the background last.
        for (var i = layers.length; i >= 0; i--) _layerRow(i, at),
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey("addLayer"),
            onPressed: layers.length >= maxBackgroundLayers
                ? null
                : () =>
                    _layers([...layers, _added()], select: layers.length + 1),
            icon: const Icon(Icons.add, size: 16),
            label: Text(layers.length >= maxBackgroundLayers
                ? "${most[0].toUpperCase()}${most.substring(1)} layers at most"
                : "Add layer"),
          ),
        ),
      ],
    );
  }

  /// _layerBody is the settings of the one being edited ([at]): the
  /// background's own groups, or a layer's opacity and blend and then its
  /// pattern's settings.
  List<Widget> _layerBody(BuildContext context, int at) {
    if (at == 0) return owner._sectioned(owner._groups(context));
    var layer = spec.layers[at - 1];
    return [
      CanvasControlGroup(label: "Layer", children: [
        CanvasNumberField(
          key: const ValueKey("layerOpacity"),
          label: "Opacity",
          value: layer.opacity,
          min: Amounts.unit.least,
          max: Amounts.unit.most,
          decimals: 2,
          width: 62,
          onChanged: (v) {
            owner.onBegin();
            _put(at - 1, layer.copyWith(opacity: v), now: false);
          },
          onCommit: owner.onCommit,
        ),
        CanvasDropdown<LayerBlend>(
          key: const ValueKey("layerBlend"),
          label: "Blend",
          value: layer.blend,
          width: 110,
          options: [for (var b in LayerBlend.values) (b, b.label)],
          onChanged: (v) => _put(at - 1, layer.copyWith(blend: v)),
        ),
      ]),
      ProceduralSettings(
        key: ValueKey("layerSettings-$at"),
        layer: true,
        rememberAs: "${owner.rememberAs}.layer",
        spec: layer.spec,
        onBegin: owner.onBegin,
        onCommit: owner.onCommit,
        onChanged: (s) => _put(at - 1, layer.copyWith(spec: s), now: false),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    var layers = spec.layers;
    var at = editing.clamp(0, layers.length);
    var body = _layerBody(context, at);
    // The layers as a section of their own, and the picked one's settings
    // under them, its opacity and blend in their own section.
    var picked = at == 0 ? null : layers[at - 1];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        backdropTopSection(BackdropKind.flat, owner.rememberAs,
            summary: layers.isEmpty
                ? "One pattern"
                : "${layers.length + 1} patterns · editing "
                    "${at == 0 ? "the background" : "layer $at"}",
            children: [if (owner.kindPicker case var k?) k, _layerList(at)]),
        if (picked != null)
          CanvasSection(
            key: const ValueKey("backgroundSection-layer"),
            icon: Icons.tune,
            title: "Layer $at",
            summary: "${(picked.opacity * 100).round()}% · "
                "${picked.blend.label}",
            remember: "${owner.rememberAs}.layer",
            initiallyOpen: true,
            children: [body.first],
          ),
        ...(picked == null ? body : body.skip(1)),
      ],
    );
  }
}
