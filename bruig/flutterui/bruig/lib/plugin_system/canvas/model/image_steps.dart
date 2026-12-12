import 'dart:ui';

import 'package:bruig/components/paint_spec.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_limits.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_adjustment.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_effects.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_layers.dart';
import 'package:bruig/plugin_system/canvas/model/elements/look_actions.dart';
import 'package:bruig/plugin_system/canvas/presets/film_tables.dart';

// image_steps.dart is a picture's actions written as plain steps -- "an
// adjustment of this kind with these settings", "a copy of the picture,
// screened and blurred" -- for an assistant or a script to do to a picture
// without knowing how its layers are saved. Read forgivingly: a step it
// cannot make is named, and the rest are made. imageReference says what
// every step can be.

/// ImageSteps is steps read: the action they make, and what could not be
/// made of them.
class ImageSteps {
  final LookAction action;
  final List<String> problems;
  const ImageSteps(this.action, this.problems);

  int get count => action.steps;
}

const _stand = ImageElement(ElementBase(id: "steps", width: 1000, height: 1000),
    assetId: "steps-picture");

/// _Step is what one step makes: a layer, or an effect on the picture
/// itself; and what was wrong with it, if anything.
typedef _Step = ({ImageLayer? layer, LayerEffect? effect, String? problem});

_Step _problem(String problem) => (layer: null, effect: null, problem: problem);

_Step _layer(ImageLayer layer, [String? problem]) =>
    (layer: layer, effect: null, problem: problem);

/// imageStepsFrom reads [raw], a list of steps, into an action.
ImageSteps imageStepsFrom(Object? raw) {
  var problems = <String>[];
  var under = <ImageLayer>[], over = <ImageLayer>[];
  var effects = <LayerEffect>[];
  if (raw is! List) {
    return const ImageSteps(LookAction(), ["Steps are a list."]);
  }
  for (var (i, item) in raw.take(maxImageLayers).indexed) {
    if (item is! Map) {
      problems.add("Step ${i + 1} is not an object.");
      continue;
    }
    var step = Map<String, dynamic>.from(item);
    var (:layer, :effect, :problem) = _step(step);
    if (problem != null) problems.add("Step ${i + 1}: $problem");
    if (effect != null) effects.add(effect);
    if (layer == null) continue;
    layer = layer.copyWith(
      opacity: _num(step["opacity"]),
      blend: step["blend"] is String ? _blend("${step["blend"]}") : null,
      clip: step["clip"] is bool ? step["clip"] as bool : null,
      name: step["name"] is String ? "${step["name"]}" : null,
    );
    (step["under"] == true ? under : over).add(layer);
  }
  var e = _stand.withLayers([
    ...under,
    ImageLayer.base.copyWith(effects: effects.take(maxLayerEffects).toList()),
    ...over,
  ]);
  return ImageSteps(LookAction.of(e), problems);
}

double? _num(Object? v) => v is num && v.isFinite ? v.toDouble() : null;

LayerBlend? _blend(String name) =>
    LayerBlend.values.where((b) => b.name == name).firstOrNull;

Color? _colour(Object? v) {
  if (v is! String) return null;
  var hex = v.replaceFirst("#", "");
  if (hex.length == 3) hex = [for (var c in hex.split("")) "$c$c"].join();
  if (hex.length == 6) hex = "FF$hex";
  var n = int.tryParse(hex, radix: 16);
  return hex.length == 8 && n != null ? Color(n) : null;
}

Map<String, double> _values(Object? v) => {
      if (v is Map)
        for (var e in v.entries)
          if (e.key is String && e.value is num && (e.value as num).isFinite)
            e.key as String: (e.value as num).toDouble()
    };

/// _fade is [colours], dark to light, spread evenly.
PaintSpec? _fade(Object? v) {
  if (v is! List) return null;
  var colours = [for (var c in v.take(maxFadeColours)) _colour(c)]
      .whereType<Color>()
      .toList();
  if (colours.isEmpty) return null;
  if (colours.length == 1) return PaintSpec(colours.single);
  return PaintSpec(colours.first,
      gradient:
          GradientSpec(to: colours[1], end: 1 / (colours.length - 1), more: [
        for (var i = 2; i < colours.length; i++)
          GradientStop(colours[i], i / (colours.length - 1))
      ]));
}

/// _points are a curve's points as a step writes them, [[x, y]...].
List<Offset> _points(Object? raw) => <Offset>[
      for (var p in (raw is List ? raw : const []).take(maxCurvePoints))
        if (p case [num x, num y]) Offset(x.toDouble(), y.toDouble())
    ];

CurveChannel _channel(Object? name) =>
    CurveChannel.values.where((c) => c.name == name).firstOrNull ??
    CurveChannel.rgb;

_Step _step(Map<String, dynamic> step) =>
    switch ("${step["step"] ?? step["type"] ?? ""}") {
      "adjust" || "adjustment" => _adjustStep(step),
      "curve" => _curveStep(step),
      "texture" => _textureStep(step),
      "fill" => _fillStep(step),
      "copy" => _copyStep(step),
      "effect" => switch (_effect(step)) {
          (:var effect, :var problem) => (
              layer: null,
              effect: effect,
              problem: problem
            ),
        },
      _ => _problem(
          "a step is one of adjust, curve, texture, fill, copy or effect."),
    };

_Step _adjustStep(Map<String, dynamic> step) {
  var kind = "${step["kind"] ?? ""}";
  var k = AdjustKind.values.where((a) => a.name == kind).firstOrNull;
  if (k == null) return _problem("no adjustment called \"$kind\".");
  var a = ImageAdjustment(kind: k);
  String? problem;
  for (var e in _values(step["values"]).entries) {
    if (!k.params.any((p) => p.key == e.key) &&
        !k.switches.any((s) => s.key == e.key)) {
      problem = "${k.name} has no setting \"${e.key}\".";
      continue;
    }
    a = a.withValue(e.key, e.value);
  }
  if (_colour(step["colour"]) case var c?) a = a.copyWith(colour: c);
  if (_fade(step["colours"]) case var f?) a = a.copyWith(fade: f);
  if (step["table"] is String) {
    var table = "${step["table"]}";
    if (filmTables.any((t) => t.id == table)) {
      a = a.copyWith(table: table);
    } else {
      problem = "no film table called \"$table\".";
    }
  }
  if (step["points"] is List) {
    var points = _points(step["points"]);
    if (points.length >= 2) a = a.withCurve(_channel(step["channel"]), points);
  }
  return _layer(ImageLayer.adjusting(k).copyWith(adjust: a), problem);
}

_Step _curveStep(Map<String, dynamic> step) {
  var points = _points(step["points"]);
  if (points.length < 2) return _problem("a curve needs two points.");
  return _layer(ImageLayer.adjusting(AdjustKind.curves).copyWith(
      adjust: const ImageAdjustment(kind: AdjustKind.curves)
          .withCurve(_channel(step["channel"]), points)));
}

_Step _textureStep(Map<String, dynamic> step) {
  var kind = "${step["kind"] ?? ""}";
  var k = TextureKind.values.where((t) => t.name == kind).firstOrNull;
  if (k == null) return _problem("no texture called \"$kind\".");
  var layer = ImageLayer.texturing(k);
  var t = layer.texture;
  for (var e in _values(step["values"]).entries) {
    t = t.withValue(e.key, e.value);
  }
  t = t.copyWith(
      colour: _colour(step["colour"]), second: _colour(step["second"]));
  return _layer(layer.copyWith(texture: t));
}

_Step _fillStep(Map<String, dynamic> step) {
  var plain = _colour(step["colour"]);
  var fill =
      _fade(step["colours"]) ?? (plain == null ? null : PaintSpec(plain));
  if (fill == null) return _problem("a fill needs a colour.");
  return _layer(ImageLayer.solid(fill));
}

_Step _copyStep(Map<String, dynamic> step) {
  var copy = pictureCopy(_stand, shift: CopyShift.fromJson(step["shift"]));
  return _layer(copy.copyWith(
      flipX: step["flipX"] == true ? true : null,
      flipY: step["flipY"] == true ? true : null,
      effects: [
        if (step["effects"] case List list)
          for (var f in list.take(maxLayerEffects))
            if (f is Map) _effect(Map<String, dynamic>.from(f)).effect
      ].whereType<LayerEffect>().toList()));
}

({LayerEffect? effect, String? problem}) _effect(Map<String, dynamic> step) {
  var kind = "${step["kind"] ?? ""}";
  var k = EffectKind.values.where((e) => e.name == kind).firstOrNull;
  if (k == null) return (effect: null, problem: "no effect called \"$kind\".");
  var effect = LayerEffect(kind: k, colour: _colour(step["colour"]));
  for (var e in _values(step["values"]).entries) {
    effect = effect.withValue(e.key, e.value);
  }
  return (effect: effect, problem: null);
}

Map<String, Object?> _param(AdjustParam p) => {
      "key": p.key,
      "label": p.label,
      "min": p.min,
      "max": p.max,
      "default": p.initial,
    };

/// imageReference is every step a picture's action can hold, and what each
/// is set by: for an assistant, so it writes steps that are made.
Map<String, Object?> imageReference() => {
      "steps": {
        "adjust": "An adjustment layer: kind, values (switches among them, "
            "1 for on, 0 for off); colour for "
            "photoFilter/keepColour/blackWhite; colours (dark to light) for "
            "gradientMap; table for colourTable; points [[x,y]...] and "
            "channel (rgb/red/green/blue) for curves. It changes every layer "
            "under it, or with clip: true only the layer just under it.",
        "curve": "A curves adjustment: points [[x,y]...] 0 to 1, channel.",
        "texture": "A texture drawn over the frame: kind, values, colour.",
        "fill": "A colour layer: colour, or colours for a fade.",
        "copy": "A copy of the picture itself: blend, opacity, effects "
            "[{kind, values}], shift [across, down, width, height] as "
            "fractions of the picture (0,0,1,1 is in place), flipX.",
        "effect": "An effect on the picture itself: kind, values, colour.",
        "every step": "Also: blend, opacity (0 to 1), clip, under (true "
            "puts a layer under the picture), name.",
      },
      "adjustments": {
        for (var k in AdjustKind.values)
          k.name: {
            "label": k.label,
            "settings": [for (var p in k.params) _param(p)],
            if (k.switches.isNotEmpty)
              "switches": [
                for (var w in k.switches)
                  {"key": w.key, "label": w.label, "default": w.on}
              ],
            if (k.neighbours)
              "sizes": "thousandths of the picture's shorter side",
          }
      },
      "textures": {
        for (var k in TextureKind.values)
          k.name: {
            "label": k.label,
            "blend": k.blend.name,
            "settings": [for (var p in k.params) _param(p)],
          }
      },
      "effects": {
        for (var k in EffectKind.values)
          k.name: {
            "label": k.label,
            "settings": [for (var p in k.params) _param(p)],
          }
      },
      "blends": [for (var b in LayerBlend.values) b.name],
      "filmTables": [
        for (var t in filmTables) {"id": t.id, "name": t.name, "group": t.group}
      ],
      "filmTablesCredit": filmTablesCredit,
    };
