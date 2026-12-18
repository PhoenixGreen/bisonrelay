import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_limits.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_effects.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_layers.dart';

// look_actions.dart is a picture's look carried to another picture: the
// layers done to it (adjustments, textures, colours, copies of the picture
// itself) and its base's blend, opacity and effects. An action kept in the
// app, sent as a file, written as steps or read from a Lightroom preset is
// one of these, and is saved as its JSON.

/// _lookKinds are a look's layer kinds: what is done to a picture.
const _lookKinds = {LayerKind.adjustment, LayerKind.texture, LayerKind.fill};

/// isPictureCopy is whether [l] is a copy of [e]'s own picture laid over or
/// under it -- what an action keeps as "a copy of the picture", since a
/// glow, a double exposure or a split of the colours is drawn from one.
bool isPictureCopy(ImageElement e, ImageLayer l) =>
    l.kind == LayerKind.picture && e.hasImage && l.look?.assetId == e.assetId;

/// inLook is whether layer [l] of [e] is part of its look: what a look or
/// an action keeps and what wearing another takes off.
bool inLook(ImageElement e, ImageLayer l) =>
    _lookKinds.contains(l.kind) || isPictureCopy(e, l);

/// CopyShift is where a copy of a picture lies against the picture's own
/// place: moved [across] and [down] by fractions of that place, then
/// [width] and [height] times its size. [none] is in place.
class CopyShift {
  final double across;
  final double down;
  final double width;
  final double height;

  const CopyShift(this.across, this.down, this.width, this.height);

  static const none = CopyShift(0, 0, 1, 1);

  /// fromJson reads [raw], four numbers, within what a copy can be moved
  /// and sized by: [none] for anything else.
  factory CopyShift.fromJson(Object? raw) => switch (raw) {
        [num x, num y, num w, num h] when w > 0 && h > 0 => CopyShift(
            x.toDouble().clamp(-4.0, 4.0),
            y.toDouble().clamp(-4.0, 4.0),
            w.toDouble().clamp(0.05, 8.0),
            h.toDouble().clamp(0.05, 8.0)),
        _ => none,
      };

  List<double> toJson() => [across, down, width, height];
}

/// pictureCopy is a layer drawing [e]'s own picture over the frame, as the
/// base draws it -- its crop, cut-out and colours -- moved by [shift].
ImageLayer pictureCopy(ImageElement e, {CopyShift shift = CopyShift.none}) {
  var base = e.stack.firstWhere((l) => l.isBase, orElse: () => ImageLayer.base);
  var at = base.place;
  var place = Rect.fromLTWH(
      at.left + shift.across * at.width,
      at.top + shift.down * at.height,
      at.width * shift.width,
      at.height * shift.height);
  return ImageLayer.holding(
    PictureContent(
        e.baseLook.copyWith(
            outline: const ImageOutline(),
            clearFrame: true,
            place: place,
            turn: 0,
            keepsProportions: true),
        flipX: base.flipX,
        flipY: base.flipY),
    id: newElementId(),
    name: "Copy of the picture",
  );
}

/// ActionBase is what an action does to the picture it is done to, as a
/// layer: its blend and opacity (null leaves them as they are when added
/// to a look) and the effects it adds.
class ActionBase {
  final LayerBlend? blend;
  final double? opacity;
  final List<LayerEffect> effects;

  const ActionBase({this.blend, this.opacity, this.effects = const []});

  /// of is what an action keeps of the picture [base]: its blend and
  /// opacity where they are not the plain ones, and its effects.
  factory ActionBase.of(ImageLayer base) => ActionBase(
        blend: base.blend != LayerBlend.normal ? base.blend : null,
        opacity: base.opacity != 1 ? base.opacity : null,
        effects: base.effects,
      );

  /// isEmpty is whether it does nothing to the picture it is done to.
  bool get isEmpty => blend == null && opacity == null && effects.isEmpty;

  Map<String, dynamic> toJson() => {
        if (blend case var b?) "blend": b.name,
        if (opacity case var o?) "op": o,
        if (effects.isNotEmpty) "fx": [for (var f in effects) f.toJson()],
      };

  factory ActionBase.fromJson(Map<String, dynamic> json) => ActionBase(
        blend: json["blend"] == null
            ? null
            : LayerBlend.fromName(jsonStr(json["blend"])),
        opacity: json["op"] == null ? null : jsonDouble(json["op"], 1),
        effects: layerEffectsFromJson(json["fx"]),
      );
}

/// ActionStep is one layer an action lays on a picture: a layer of one of
/// the [_lookKinds], or a copy of the picture it is laid on.
sealed class ActionStep {
  const ActionStep();

  /// on is the layer this step lays on [e], or null where it has none to
  /// lay (a copy, on an element with no picture).
  ImageLayer? on(ImageElement e);

  /// toJson is the step as an action saves it, [under] saying whether it
  /// goes under the picture.
  Map<String, dynamic> toJson({required bool under});

  /// fromJson is the step [json] saves, or null for one no action can hold
  /// (a picture of its own, paint).
  static ActionStep? fromJson(Map<String, dynamic> json) {
    if (json["copy"] is Map) return CopyStep.fromJson(json);
    var layer = ImageLayer.fromJson(json);
    if (layer == null || !_lookKinds.contains(layer.kind)) return null;
    return LayerStep(layer);
  }
}

/// LayerStep is a layer of one of the [_lookKinds], laid on as it is.
final class LayerStep extends ActionStep {
  final ImageLayer layer;

  const LayerStep(this.layer);

  @override
  ImageLayer on(ImageElement e) => layer;

  @override
  Map<String, dynamic> toJson({required bool under}) =>
      {...layer.toJson(), "under": under};
}

/// CopyStep is a copy of the picture it is laid on: how it is coloured,
/// moved and mirrored, and its settings as a layer, never which picture.
final class CopyStep extends ActionStep {
  /// layer is the copy's settings as a layer and its colours (its look's);
  /// its picture, place and mirroring come from where it is laid.
  final ImageLayer layer;

  /// flipX and flipY mirror the copy; null mirrors it as the picture it is
  /// laid on is mirrored.
  final bool? flipX;
  final bool? flipY;

  final CopyShift shift;

  const CopyStep(this.layer,
      {this.flipX, this.flipY, this.shift = CopyShift.none});

  /// of is the copy [l], laid in a picture whose own place is [at].
  factory CopyStep.of(ImageLayer l, Rect at) => CopyStep(
        l.copyWith(
            look: PictureLook(colours: l.look!.colours),
            flipX: false,
            flipY: false),
        // Saved only when on, so off reads back as following the picture.
        flipX: l.flipX ? true : null,
        flipY: l.flipY ? true : null,
        shift: at.width == 0 || at.height == 0
            ? CopyShift.none
            : CopyShift(
                (l.place.left - at.left) / at.width,
                (l.place.top - at.top) / at.height,
                l.place.width / at.width,
                l.place.height / at.height),
      );

  factory CopyStep.fromJson(Map<String, dynamic> json) {
    var colours = PictureColours.fromJson(
        {for (var c in (json["copy"] as Map).entries) "${c.key}": c.value});
    var settings = ImageLayer.settingsFromJson(
        json, PictureContent(PictureLook(colours: colours)));
    return CopyStep(settings,
        flipX:
            json.containsKey("flipX") ? jsonBool(json["flipX"], false) : null,
        flipY: json.containsKey("fy") ? jsonBool(json["fy"], false) : null,
        shift: CopyShift.fromJson(json["shift"]));
  }

  /// on is the copy laid on [e], with every one of its settings as a layer,
  /// as any other step comes with its own.
  @override
  ImageLayer? on(ImageElement e) {
    if (!e.hasImage) return null;
    var copy = pictureCopy(e, shift: shift);
    return layer.copyWith(
      id: copy.id,
      name: layer.name.isEmpty ? copy.name : null,
      look: copy.look!.copyWith(colours: layer.look!.colours),
      flipX: flipX ?? copy.flipX,
      flipY: flipY ?? copy.flipY,
    );
  }

  @override
  Map<String, dynamic> toJson({required bool under}) => {
        for (var entry in layer
            .copyWith(flipX: flipX ?? false, flipY: flipY ?? false)
            .toJson()
            .entries)
          if (entry.key != "look" && entry.key != "id") entry.key: entry.value,
        // How it is coloured, never which picture.
        "copy": layer.look!.colours.toJson(),
        "shift": shift.toJson(),
        "under": under,
      };
}

/// LookAction is a look to lay on another picture: the steps under it and
/// over it, bottom first, and what is done to the picture itself.
class LookAction {
  final ActionBase base;
  final List<ActionStep> under;
  final List<ActionStep> over;

  const LookAction(
      {this.base = const ActionBase(),
      this.under = const [],
      this.over = const []});

  /// of is [e]'s look as an action: its [inLook] layers, each under or over
  /// the base, and the base's blend, opacity and effects. [only] keeps just
  /// the layers with those ids (the base's settings count as the base's
  /// id); null keeps them all.
  factory LookAction.of(ImageElement e, {Set<String>? only}) {
    var stack = e.stack;
    var baseAt = stack.indexWhere((l) => l.isBase);
    var base = stack[baseAt];
    var withBase = only == null || only.contains(base.id);
    var under = <ActionStep>[], over = <ActionStep>[];
    for (var (i, l) in stack.indexed) {
      if (!inLook(e, l) || (only != null && !only.contains(l.id))) continue;
      (i < baseAt ? under : over)
          .add(isPictureCopy(e, l) ? CopyStep.of(l, base.place) : LayerStep(l));
    }
    var action = LookAction(
      base: withBase ? ActionBase.of(base) : const ActionBase(),
      under: under,
      over: over,
    );
    // As read back from what it saves, so an action holds what a kept or
    // sent one would, however it was made.
    return LookAction.fromJson(action.toJson());
  }

  /// steps is how many steps it takes: its layers and the base's effects.
  int get steps => under.length + over.length + base.effects.length;

  Map<String, dynamic> toJson() => {
        "base": base.toJson(),
        "layers": [
          for (var s in under) s.toJson(under: true),
          for (var s in over) s.toJson(under: false),
        ],
      };

  /// fromJson reads an action as saved, keeping only the steps an action
  /// can hold.
  factory LookAction.fromJson(Map<String, dynamic> json) {
    var under = <ActionStep>[], over = <ActionStep>[];
    if (json["layers"] case List raw) {
      // Each layer is drawn again for every one over it: a received action
      // is kept to as many as a person would make.
      for (var item in raw.take(maxImageLayers)) {
        if (item is! Map<String, dynamic>) continue;
        var step = ActionStep.fromJson(item);
        if (step == null) continue;
        (item["under"] == true ? under : over).add(step);
      }
    }
    return LookAction(
      base: switch (json["base"]) {
        Map<String, dynamic> base => ActionBase.fromJson(base),
        _ => const ActionBase(),
      },
      under: under,
      over: over,
    );
  }
}

/// _lookLayers are the layers [action] puts on [e], fresh, under the base
/// and over it.
(List<ImageLayer>, List<ImageLayer>) _lookLayers(
    ImageElement e, LookAction action) {
  // Fresh ids: a look worn by two pictures is two sets of layers.
  List<ImageLayer> laid(List<ActionStep> steps) => [
        for (var s in steps)
          if (s.on(e) case var l?) l.copyWith(id: newElementId())
      ];
  return (laid(action.under), laid(action.over));
}

/// withLookApplied is [e] wearing [action]. Replacing, it takes the place
/// of [e]'s own look: pictures and paint kept, [inLook] layers swapped, the
/// base's settings as the action has them. Not replacing, the action is
/// added to what is there: its layers over (and under) those already
/// there, its effects after the base's own.
ImageElement withLookApplied(ImageElement e, LookAction action,
    {bool replace = true}) {
  var kept = [
    for (var l in e.stack)
      if (!replace || !inLook(e, l)) l
  ];
  var (under, over) = _lookLayers(e, action);
  var base = action.base;
  var stack = <ImageLayer>[];
  for (var l in kept) {
    if (l.isBase) {
      stack.addAll(under);
      stack.add(replace
          ? l.copyWith(
              blend: base.blend ?? LayerBlend.normal,
              opacity: base.opacity ?? 1,
              effects: base.effects,
            )
          : l.copyWith(
              blend: base.blend,
              opacity: base.opacity,
              effects: [...l.effects, ...base.effects]
                  .take(maxLayerEffects)
                  .toList(),
            ));
    } else {
      stack.add(l);
    }
  }
  stack.addAll(over);
  return e.withLayers(stack);
}
