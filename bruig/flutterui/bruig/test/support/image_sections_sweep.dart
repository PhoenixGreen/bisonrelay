import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_adjustment.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_effects.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_layers.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_mask.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_strokes.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_library.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_storage.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/image_editing.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/effects_settings.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';

import 'canvas_app.dart';
import 'canvas_sidebar_host.dart';
import 'element_samples.dart';

// image_sections_sweep.dart is every control of a picture's panel pressed
// once, with each layer of the full picture (element_samples'
// fullPicture) picked in turn and each tool in hand: the base, a picture
// layer, a colour fill, each kind of adjustment, a texture and paint. For
// each control, the picture changes where the control says it writes (a
// picture layer's look in lookOf, a layer's own settings on the layer, its
// mask in maskOf), one undo puts it back exactly, and nothing throws or
// overruns. A setting of the tool in hand changes the tool, not the
// picture, and makes no undo step.
//
// _rows is the table of what each control writes. A control shown that has
// no row, or a row whose control is not shown, fails, so a control added to
// a section must be added here. A row with a [skip] is a control known not
// to land where it says, or not to make one undo step: the reason says why,
// and it is lifted when the code is put right.
//
// The Frame and Actions sections and the layer list are the whole
// picture's, the same whichever layer is picked: they are swept with the
// base picked. The text sizes are canvas_panel_sweep_test.dart's.
//
// The sweep is run a few kinds of layer to a file (setUpImageSweeps), so
// no one file runs long: canvas_image_sweep_base_test.dart,
// canvas_image_sweep_picture_test.dart, canvas_image_sweep_layers_test.dart
// and canvas_image_sweep_adjustments_test.dart.

/// _Tool is what is in hand: a picture tool, a Position tool, a Frame tool,
/// or the effects' settings opened. Null fields are as a picture is first
/// opened (no tool, Place, Image).
typedef _Tool = ({
  ImageTool? image,
  PositionTool? position,
  FrameTool? frame,
  bool effects,
});

const _Tool _none = (image: null, position: null, frame: null, effects: false);
_Tool _image(ImageTool t) =>
    (image: t, position: null, frame: null, effects: false);
_Tool _position(PositionTool t) =>
    (image: null, position: t, frame: null, effects: false);
_Tool _frame(FrameTool t) =>
    (image: null, position: null, frame: t, effects: false);
const _Tool _effectsOpen =
    (image: null, position: null, frame: null, effects: true);

String _toolName(_Tool t) => t.image != null
    ? "the ${t.image!.label} tool"
    : t.position != null
        ? "Position's ${t.position!.label}"
        : t.frame != null
            ? "Frame's ${t.frame!.label}"
            : t.effects
                ? "its effects open"
                : "nothing in hand";

/// _At is where a control writes.
enum _At {
  /// look is the picked picture's look, lookOf(e, layer).
  look,

  /// layer is the picked layer's own settings.
  layer,

  /// mask is the picked layer's mask, maskOf(e, layer).
  mask,

  /// element is the whole picture: its frame, box, place.
  element,

  /// hand is the tool in hand's settings, kept by the controller: no undo.
  hand,

  /// shown is only what the panel shows: nothing is written.
  shown,

  /// off is a control shown but not to be pressed here.
  off,

  /// asks opens a file picker, a dialog or the system's subject finder,
  /// which a widget test cannot answer: it is not pressed.
  asks,
}

/// _Seen is what a row reads its value from.
class _Seen {
  final CanvasController c;
  final ImageElement e;
  final String layer;
  _Seen(this.c, this.e, this.layer);
  PictureLook get look => lookOf(e, layer)!;
  ImageLayer get picked => e.layerById(layer)!;
  ImageMask get mask => maskOf(e, layer)!;
}

/// _Lands is where a control writes and what of it, and how to read it.
class _Lands {
  final _At at;
  final String what;
  final Object? Function(_Seen)? read;
  const _Lands(this.at, this.what, [this.read]);
}

_Lands _look(String what, Object? Function(PictureLook) read) =>
    _Lands(_At.look, "the look's $what", (s) => read(s.look));
_Lands _layer(String what, Object? Function(ImageLayer) read) =>
    _Lands(_At.layer, "the layer's $what", (s) => read(s.picked));
_Lands _mask(String what, Object? Function(ImageMask) read) =>
    _Lands(_At.mask, "the mask's $what", (s) => read(s.mask));
_Lands _element(String what, Object? Function(ImageElement) read) =>
    _Lands(_At.element, "the picture's $what", (s) => read(s.e));
_Lands _hand(String what, Object? Function(CanvasController) read) =>
    _Lands(_At.hand, "in hand: $what", (s) => read(s.c));
_Lands _shown(String what) => _Lands(_At.shown, "shows $what");
_Lands _off(String why) => _Lands(_At.off, "off: $why");
_Lands _asks(String what) => _Lands(_At.asks, "asks $what");

/// _Row is one control of one section, for one kind of layer and one tool
/// in hand: what it should change. [control] is its key, or "~Type:words"
/// for one with none, or "reset" for the section's reset. [group] is the
/// adjustment's group it is shown under, for one shown a group at a time.
class _Row {
  final String kind, section, control;
  final _Tool tool;
  final _Lands lands;
  final String? group;
  final String? skip;
  const _Row(this.kind, this.section, this.control, this.lands,
      {this.tool = _none, this.group, this.skip});
}

// ---- The states: which layer is picked, on what -------------------------

const _doc = CanvasDocument(frames: 96, frameRate: 24);

/// _full is fullPicture, made once: its id is fresh each time it is made.
final ImageElement _full = fullPicture(_doc);

/// _croppedLayer is _full with its picture layer's picture cropped.
final ImageElement _croppedLayer = _full.withLayer(
    "picture",
    (l) => l.copyWith(
        look: l.look!.copyWith(crop: const ImageCrop(left: 0.1, right: 0.9))));

/// _Kind is a kind of layer swept: the layer of _full picked, or the
/// picture changed first so that layer is of the kind.
class _Kind {
  final String name;
  final String layer;
  final ImageElement element;

  /// sections are the sections swept with it picked.
  final List<String> sections;
  final List<_Tool> tools;
  const _Kind(this.name, this.layer, this.element, this.sections, this.tools);
}

const _pictureSections = [
  "quick",
  "position",
  "mask",
  "retouch",
  "colour",
  "effects",
];

/// _otherSections are the sections swept that are not a picture's.
const _otherSections = [
  "layers",
  "actions",
  "frame",
  "fill",
  "texture",
  "paint",
  "blend",
  "adjustment",
];
const _maskTools = [
  ImageTool.crop,
  ImageTool.edge,
  ImageTool.subject,
  ImageTool.quick,
  ImageTool.refine,
  ImageTool.brush,
  ImageTool.lasso,
  ImageTool.fade,
];
const _framedMaskTools = [
  ImageTool.edge,
  ImageTool.brush,
  ImageTool.lasso,
  ImageTool.fade,
];
const _retouchTools = [
  ImageTool.clone,
  ImageTool.heal,
  ImageTool.dodge,
  ImageTool.soften,
  ImageTool.sharpen,
  ImageTool.smudge,
];

/// _adjusted is _full with its curves layer made a [kind] adjustment, one
/// number moved so its reset shows.
ImageElement _adjusted(AdjustKind kind) {
  var a = ImageAdjustment(kind: kind);
  if (kind.params.isNotEmpty) {
    var p = kind.params.first;
    a = a.withValue(p.key, p.initial == p.max ? p.min : p.max);
  }
  return _full.withLayer("curves", (l) => l.copyWith(adjust: a));
}

/// _ownLayer is the layer of _full that is already an adjustment of [kind]:
/// its curves, its mixer, its gradient map and its colour table read in.
String? _ownLayer(AdjustKind kind) => switch (kind) {
      AdjustKind.curves => "curves",
      AdjustKind.colourMixer => "mixer",
      AdjustKind.gradientMap => "gradient-map",
      AdjustKind.colourTable => "table",
      _ => null,
    };

List<_Kind> _kinds() => [
      _Kind("base", baseLayerId, _full, [
        "layers",
        ..._pictureSections,
        "actions",
        "frame",
      ], [
        _none,
        for (var t in [..._maskTools, ..._retouchTools]) _image(t),
        for (var t in [
          PositionTool.flip,
          PositionTool.fit,
          PositionTool.shape,
          PositionTool.warp
        ])
          _position(t),
        for (var t in [FrameTool.content, FrameTool.shape, FrameTool.box])
          _frame(t),
        _effectsOpen,
      ]),
      // Its picture cropped, so Show whole has something to undo.
      _Kind("picture", "picture", _croppedLayer, _pictureSections, [
        _none,
        for (var t in [..._maskTools, ..._retouchTools]) _image(t),
        for (var t in [
          PositionTool.flip,
          PositionTool.fit,
          PositionTool.shape,
          PositionTool.warp
        ])
          _position(t),
        _effectsOpen,
      ]),
      _Kind("fill", "fill", _full, [
        "mask",
        "fill",
        "blend",
        "effects"
      ], [
        _none,
        for (var t in _framedMaskTools) _image(t),
      ]),
      _Kind("texture", "texture", _full, [
        "mask",
        "texture",
        "blend",
        "effects"
      ], [
        _none,
        for (var t in _framedMaskTools) _image(t),
      ]),
      _Kind("paint", "paint", _full, [
        "mask",
        "paint",
        "blend",
        "effects"
      ], [
        _none,
        for (var t in [
          ..._framedMaskTools,
          ImageTool.paint,
          ImageTool.erase,
          ..._retouchTools
        ])
          _image(t),
      ]),
      // The mask and blend of an adjustment are every framed layer's: swept
      // on its curves; each kind's own settings on every kind.
      for (var k in AdjustKind.values)
        _Kind("adjustment: ${k.label}", _ownLayer(k) ?? "curves",
            _ownLayer(k) != null ? _full : _adjusted(k), [
          "adjustment",
          if (k == AdjustKind.curves) ...["mask", "blend"],
        ], [
          _none,
          if (k == AdjustKind.curves)
            for (var t in _framedMaskTools) _image(t),
        ]),
    ];

// ---- The table ----------------------------------------------------------

/// _groupOf is the group an adjustment's setting is shown under, for a kind
/// that shows its settings a group at a time: the first group whose key
/// starts the setting's, as the panel picks them.
String? _groupOf(AdjustKind kind, String key) {
  var groups = switch (kind) {
    AdjustKind.colourMixer => [for (var b in mixerBands) b.key],
    AdjustKind.colourBalance => const ["shadows", "mids", "highs"],
    AdjustKind.channelMixer => const ["r", "g", "b"],
    _ => const <String>[],
  };
  for (var g in groups) {
    if (key.startsWith(g)) return g;
  }
  return null;
}

List<_Row> _rows() => [
      ..._pictureRows("base"),
      ..._pictureRows("picture"),
      ..._wholePictureRows(),
      for (var kind in ["fill", "texture", "paint", "adjustment: Curves"])
        ..._framedRows(kind),
      ..._fillRows(),
      ..._textureRows(),
      ..._paintRows(),
      for (var k in AdjustKind.values) ..._adjustmentRows(k),
    ];

/// _pictureRows are the base's and a picture layer's sections: the quick
/// strip, Position, Mask, Retouch, Colour and Effects.
List<_Row> _pictureRows(String kind) {
  var base = kind == "base";
  _Row r(String section, String control, _Lands lands,
          {_Tool tool = _none, String? skip}) =>
      _Row(kind, section, control, lands, tool: tool, skip: skip);
  var place = _layer("place", (l) => l.place);
  return [
    // Quick strip.
    r("quick", "quickImageFit", _look("fit", (l) => l.fit)),
    r("quick", "quickImageFilter", _look("filter", (l) => l.colours.filter)),
    r("quick", "quickImageSaturation",
        _look("saturation", (l) => l.colours.saturation)),
    r("quick", "quickImageBrightness",
        _look("brightness", (l) => l.colours.brightness)),

    // Position, with Place in hand.
    r("position", "imagePositionTools",
        _hand("the Position tool", (c) => c.positionTool)),
    r("position", "layerX", place),
    r("position", "layerY", place),
    r("position", "layerW", place),
    r("position", "layerH", place),
    if (!base) r("position", "layerAngle", _layer("turn", (l) => l.turn)),
    r(
        "position",
        "layerLockAspect",
        base
            ? _element("held proportions", (e) => e.base.lockAspect)
            : _look("held proportions", (l) => l.keepsProportions)),
    r("position", "~CanvasIconButton:Replace this picture",
        _asks("for a picture file")),
    r("position", "~CanvasIconButton:Use a picture you have already added",
        _asks("for one of the pictures added")),
    r("position", "~CanvasIconButton:Change this picture's size and quality",
        _asks("for a size and quality")),
    r("position", "~CanvasIconButton:Take the picture out",
        _look("picture", (l) => l.assetId)),
    // Flip.
    for (var (key, read) in [
      ("imageLayerFlipX", (ImageLayer l) => l.flipX),
      ("imageLayerFlipY", (ImageLayer l) => l.flipY),
    ])
      r("position", key, _layer("mirroring", read),
          tool: _position(PositionTool.flip)),
    // Fit.
    r("position", "~CanvasDropdown:Fills its box", _look("fit", (l) => l.fit),
        tool: _position(PositionTool.fit)),
    for (var key in [
      "imageLayerFill",
      "imageLayerFit",
      "imageLayerCentre",
      "imageLayerProportions"
    ])
      r(
          "position",
          key,
          // The base is placed by its layer; a picture layer's own shape is
          // its look's place.
          key == "imageLayerProportions" && !base
              ? _look("place", (l) => l.place)
              : place,
          tool: _position(PositionTool.fit)),
    // The base fills its box by Cover, so its framing shows.
    if (base) ...[
      for (var label in ["Across", "Down", "Zoom"])
        r("position", "~CanvasNumberField:$label",
            _look("framing", (l) => l.framing),
            tool: _position(PositionTool.fit)),
      r("position", "~CanvasIconButton:Put the picture back in the middle",
          _look("framing", (l) => l.framing),
          tool: _position(PositionTool.fit)),
    ],
    // Shape: the base's cuts the whole picture; a layer's its own picture.
    base
        ? r("position", "imageFrameShapeKind",
            _element("cut shape", (e) => e.frame),
            tool: _position(PositionTool.shape))
        : r("position", "~CanvasDropdown:Cut to",
            _look("cut shape", (l) => l.frame),
            tool: _position(PositionTool.shape)),
    // Warp.
    for (var key in ["imageWarpCols", "imageWarpRows", "imageWarpReset"])
      r("position", key, _look("warp", (l) => l.warp),
          tool: _position(PositionTool.warp)),

    // Mask, with nothing in hand.
    r("mask", "imageTools-crop", _hand("the tool", (c) => c.imageTool)),
    r("mask", "maskOn", _mask("switch", (m) => m.on)),
    r("mask", "maskInvert", _mask("swap", (m) => m.invert)),
    r("mask", "maskView", _hand("how the mask shows", (c) => c.maskView)),
    r("mask", "maskUndoMark", _mask("marks", (m) => m.marks)),
    r("mask", "maskClear", _mask("whole", (m) => m)),
    r("mask", "reset", _mask("whole", (m) => m)),
    r("mask", "removalMethod", _look("removal", (l) => l.removal.mode)),
    // The base's background is taken out by marks, the old method kept for
    // pictures already using it: its numbers, its strokes and its marks.
    if (base) ...[
      for (var label in ["Tolerance", "Softness"])
        r("mask", "~CanvasNumberField:$label",
            _look("removal", (l) => l.removal)),
      r("mask", "~CanvasToggle:Invert",
          _look("removal's swap", (l) => l.removal.invert)),
      r("mask", "~CanvasIconButton:Undo the last brush stroke",
          _look("removal strokes", (l) => l.removal.strokes)),
      r("mask", "~CanvasIconButton:Clear every brush stroke",
          _look("removal strokes", (l) => l.removal.strokes)),
      r(
          "mask",
          "~CanvasIconButton:Mark some background — draw over a few parts "
              "that should go",
          _hand("the removal brush", (c) => c.retouch)),
      r(
          "mask",
          "~CanvasIconButton:Mark the subject — draw over a few parts that "
              "should stay",
          _hand("the removal brush", (c) => c.retouch)),
      r("mask", "~CanvasIconButton:Forget the marks and start again",
          _look("removal marks", (l) => l.removal.hints)),
    ],
    // Crop: the base's frame is trimmed with it, so what is left stays put.
    for (var key in ["cropLeft", "cropTop", "cropRight", "cropBottom"])
      r("mask", key,
          base ? _element("crop", (e) => e.crop) : _look("crop", (l) => l.crop),
          tool: _image(ImageTool.crop)),
    r("mask", "cropShowWhole",
        base ? _element("crop", (e) => e.crop) : _look("crop", (l) => l.crop),
        tool: _image(ImageTool.crop)),
    // Edge.
    for (var key in [
      "maskFeather",
      "maskShift",
      "maskDecontaminate",
      "maskSmooth",
      "maskContrast"
    ])
      r("mask", key, _mask("edge", (m) => m.refine),
          tool: _image(ImageTool.edge)),
    r("mask", "maskSubjectAll", _asks("the system to find the subject"),
        tool: _image(ImageTool.subject)),
    r("mask", "maskQuickSize", _hand("brush size", (c) => c.maskBrushSize),
        tool: _image(ImageTool.quick)),
    r("mask", "maskRefineSize", _hand("brush size", (c) => c.maskBrushSize),
        tool: _image(ImageTool.refine)),
    ..._maskBrushRows(kind),

    // Retouch.
    r("retouch", "imageTools-clone", _hand("the tool", (c) => c.imageTool)),
    r("retouch", "strokesUndo-Retouching",
        _look("retouching", (l) => l.retouch)),
    r("retouch", "strokesClear-Retouching",
        _look("retouching", (l) => l.retouch)),
    for (var t in _retouchTools) ...[
      r("retouch", "retouchScope",
          _hand("what it works on", (c) => c.retouchWholeFrame),
          tool: _image(t)),
      ..._brushRows(kind, "retouch", t),
    ],

    // Colour.
    r("colour", "imageFilter", _look("filter", (l) => l.colours.filter)),
    r("colour", "imageLayerBlend", _layer("blend", (l) => l.blend)),
    r("colour", "imageLayerOpacity", _layer("opacity", (l) => l.opacity)),
    r("colour", "imageLayerClip", _layer("clipping", (l) => l.clip)),
    r("colour", "imageSaturation",
        _look("saturation", (l) => l.colours.saturation)),
    r("colour", "imageBrightness",
        _look("brightness", (l) => l.colours.brightness)),
    r("colour", "imageTint", _look("tint", (l) => l.colours.tint)),
    r("colour", "~CanvasDropdown:Overlay",
        _look("overlay's blend", (l) => l.colours.blend)),
    // The base's overlay is in use, so its colour shows.
    if (base)
      r("colour", "imageOverlayColour",
          _look("overlay's colour", (l) => l.colours.overlay)),
    // Both are tinted, so their colours are changed and the reset shows.
    // The colours as saved, since a record is compared by how it prints.
    r(
        "colour",
        "reset",
        _Lands(
            _At.element,
            "the look's colours and the layer's blend",
            (s) =>
                (s.look.colours.toJson(), s.picked.blend, s.picked.opacity))),
    r("colour", "elementPresets", _asks("for a saved design")),
    r("colour", "elementPresetSave", _asks("for a name to keep it under")),

    // Effects.
    r("effects", "imageEffects", _layer("effects", (l) => l.effects)),
    r(
        "effects",
        "reset",
        _Lands(_At.element, "the layer's effects and the look's outline",
            (s) => (s.picked.effects, s.look.outline))),
    r("effects", "~CanvasNumberField:Width",
        _look("outline", (l) => l.outline.width)),
    r("effects", "imageOutlineColour",
        _look("outline", (l) => l.outline.color)),
    r("effects", "~CanvasDropdown:Style",
        _look("outline", (l) => l.outline.style)),
    r("effects", "~CanvasNumberField:Feather",
        _look("outline", (l) => l.outline.feather)),
    ..._effectCardRows(kind),
  ];
}

/// _effectCardRows are the settings of each effect on [kind]'s layer of
/// _full, once its tile has opened them.
List<_Row> _effectCardRows(String kind) {
  var layer = _full.layerById(kind == "base" ? baseLayerId : kind)!;
  var effects = _Lands(_At.layer, "the layer's effects",
      (s) => s.picked.effects.map((f) => f.toJson()).toList());
  return [
    for (var f in layer.effects) ...[
      _Row(kind, "effects", "effectOn-${f.kind.name}", effects,
          tool: _effectsOpen),
      if (f.kind.usesColour)
        _Row(kind, "effects", "effectColour-${f.kind.name}", effects,
            tool: _effectsOpen),
      for (var p in f.kind.params)
        _Row(kind, "effects", "effect-${f.kind.name}-${p.key}", effects,
            tool: _effectsOpen),
      _Row(kind, "effects", "effectRemove-${f.kind.name}", effects,
          tool: _effectsOpen),
    ],
  ];
}

/// _maskBrushRows are the hand-drawn mask tools' settings: hide or show,
/// the brush's size, hardness and strength, and a fade's shape.
List<_Row> _maskBrushRows(String kind) {
  _Row r(String control, _Lands lands, ImageTool tool) =>
      _Row(kind, "mask", control, lands, tool: _image(tool));
  var hide = _hand("hide or show", (c) => c.maskHide);
  return [
    r("maskHideShow", hide, ImageTool.brush),
    r("maskBrushSize", _hand("brush size", (c) => c.maskBrushSize),
        ImageTool.brush),
    r("maskHardness", _hand("hardness", (c) => c.maskHardness),
        ImageTool.brush),
    r("maskStrength", _hand("strength", (c) => c.maskStrength),
        ImageTool.brush),
    r("maskHideShow", hide, ImageTool.lasso),
    r("maskHideShow", hide, ImageTool.fade),
    r("maskRadial", _hand("a fade's shape", (c) => c.maskRadial),
        ImageTool.fade),
    r("maskFadeStrength", _hand("strength", (c) => c.maskStrength),
        ImageTool.fade),
  ];
}

/// _brushRows are a paint or retouching brush's size, hardness and
/// strength, and the dodge tool's burn.
List<_Row> _brushRows(String kind, String section, ImageTool tool) => [
      _Row(kind, section, "paintSize", _hand("size", (c) => c.paintSize),
          tool: _image(tool)),
      _Row(kind, section, "paintHardness",
          _hand("hardness", (c) => c.paintHardness),
          tool: _image(tool)),
      _Row(kind, section, "paintStrength",
          _hand("strength", (c) => c.paintStrength),
          tool: _image(tool)),
      if (tool == ImageTool.dodge)
        _Row(kind, section, "paintBurn", _hand("burning", (c) => c.burning),
            tool: _image(tool)),
    ];

/// _wholePictureRows are the layer list, Actions and Frame: the whole
/// picture's, swept with the base picked.
List<_Row> _wholePictureRows() {
  _Row r(String section, String control, _Lands lands,
          {_Tool tool = _none, String? skip}) =>
      _Row("base", section, control, lands, tool: tool, skip: skip);
  var place = _element("place", (e) => e.bounds);
  var box = _element("box", (e) => e.box);
  return [
    r("layers", "imageLayersOpen", _shown("the layers as a list")),
    r("layers", "imageLayersAdd", _shown("the kinds of layer to add")),
    r("layers", "imageLayersSolo", _hand("solo", (c) => c.imageSolo)),
    r("layers", "imageLayersDelete", _off("the base cannot be deleted")),
    r("actions", "imageActionReplace", _shown("whether an action replaces")),
    r("actions", "imageActionTiles", _element("layers", (e) => e.stack.length)),
    r("actions", "imageActionSave", _asks("for a name and the steps")),
    r("actions", "imageActionImport", _asks("for an action's file")),
    r("frame", "imageFrameTools", _hand("the Frame tool", (c) => c.frameTool)),
    for (var key in ["elementX", "elementY", "elementW", "elementH"])
      r("frame", key, place),
    r("frame", "elementAngle", _element("turn", (e) => e.base.rotation)),
    r("frame", "elementOpacity", _element("opacity", (e) => e.base.opacity)),
    r("frame", "elementSkewX", _element("slant", (e) => e.base.skewX)),
    r("frame", "elementSkewY", _element("slant", (e) => e.base.skewY)),
    r(
        "frame",
        "elementAnchorShow",
        _Lands(_At.hand, "in hand: the anchor shown",
            (s) => s.c.anchorShown(s.e.id))),
    r("frame", "elementSkewHandles",
        _hand("slanting handles", (c) => c.skewHandles)),
    r(
        "frame",
        "~CanvasIconButton:Proportions are held — the width and the height "
            "move together",
        _element("held proportions", (e) => e.base.lockAspect)),
    r("frame", "imageScaleContent",
        _element("content scaling", (e) => e.scaleContent),
        tool: _frame(FrameTool.content)),
    r("frame", "imageClip", _element("clipping", (e) => e.clip),
        tool: _frame(FrameTool.content)),
    r("frame", "imageFitFrame", place, tool: _frame(FrameTool.content)),
    r("frame", "imageFrameShapeKind", _element("cut shape", (e) => e.frame),
        tool: _frame(FrameTool.shape)),
    for (var key in [
      "imageBoxPadding",
      "imageBoxBorder",
      "imageBoxRadius",
      "imageBorderInset",
      "~CanvasColorButton:Background",
      "~CanvasColorButton:Colour",
    ])
      r("frame", key, box, tool: _frame(FrameTool.box)),
    for (var key in [
      "imageBoxPaddingLink",
      "imageBoxBorderLink",
      "imageBoxRadiusLink"
    ])
      r("frame", key, _shown("each side's number"),
          tool: _frame(FrameTool.box)),
  ];
}

/// _framedRows are the Mask, Blend and Effects of a layer over the whole
/// frame: a colour, a texture, paint, an adjustment.
List<_Row> _framedRows(String kind) {
  var layer = _full.layerById(switch (kind) {
    "adjustment: Curves" => "curves",
    var k => k,
  })!;
  var marked = layer.mask.marks.isNotEmpty;
  var bottom = _full.stack.indexOf(layer) == 0;
  _Row r(String section, String control, _Lands lands, {_Tool tool = _none}) =>
      _Row(kind, section, control, lands, tool: tool);
  return [
    r("mask", "imageTools-edge", _hand("the tool", (c) => c.imageTool)),
    r("mask", "maskOn", _mask("switch", (m) => m.on)),
    r("mask", "maskInvert", _mask("swap", (m) => m.invert)),
    r("mask", "maskView", _hand("how the mask shows", (c) => c.maskView)),
    r("mask", "maskUndoMark",
        marked ? _mask("marks", (m) => m.marks) : _off("no marks yet")),
    r("mask", "maskClear",
        marked ? _mask("whole", (m) => m) : _off("nothing to clear")),
    if (marked) r("mask", "reset", _mask("whole", (m) => m)),
    for (var key in ["maskFeather", "maskShift", "maskSmooth", "maskContrast"])
      r("mask", key, _mask("edge", (m) => m.refine),
          tool: _image(ImageTool.edge)),
    ..._maskBrushRows(kind),
    r("blend", "imageLayerBlend", _layer("blend", (l) => l.blend)),
    r("blend", "imageLayerOpacity", _layer("opacity", (l) => l.opacity)),
    if (!bottom)
      r("blend", "imageLayerClip", _layer("clipping", (l) => l.clip)),
    if (layer.blend != LayerBlend.normal || layer.opacity < 1 || layer.clip)
      r("blend", "reset", _layer("blend", (l) => (l.blend, l.opacity, l.clip))),
    if (kind != "adjustment: Curves")
      r("effects", "imageEffects", _layer("effects", (l) => l.effects)),
  ];
}

List<_Row> _fillRows() => [
      const _Row("fill", "fill", "imageLayerColour",
          _Lands(_At.layer, "the layer's colour", _fillOf)),
    ];

Object? _fillOf(_Seen s) => s.picked.fill.toJson();

List<_Row> _textureRows() {
  var texture = _full.layerById("texture")!.texture;
  var spec = _Lands(_At.layer, "the layer's texture",
      (s) => (s.picked.texture.toJson(), s.picked.blend));
  return [
    _Row("texture", "texture", "textureKind", spec),
    _Row("texture", "texture", "reset", spec),
    _Row("texture", "texture", "textureSeed", spec),
    for (var p in texture.kind.params)
      _Row("texture", "texture", "texture-${p.key}", spec),
    if (texture.kind.usesColour)
      _Row("texture", "texture", "textureColour", spec),
    if (texture.kind.usesSecond)
      _Row("texture", "texture", "textureSecond", spec),
  ];
}

List<_Row> _paintRows() {
  _Row r(String control, _Lands lands, {_Tool tool = _none}) =>
      _Row("paint", "paint", control, lands, tool: tool);
  var tip = _hand("the brush's tip", (c) => c.paintTip.toJson());
  return [
    r("imageTools-paint", _hand("the tool", (c) => c.imageTool)),
    r("imageTools-clone", _hand("the tool", (c) => c.imageTool)),
    r("strokesUndo-Paint", _layer("strokes", (l) => l.strokes)),
    r("strokesClear-Paint", _layer("strokes", (l) => l.strokes)),
    for (var t in [ImageTool.paint, ImageTool.erase]) ...[
      if (t == ImageTool.paint)
        r("paintColour", _hand("colour", (c) => c.paintColour),
            tool: _image(t)),
      ..._brushRows("paint", "paint", t),
      r("paintBrushes", _hand("the brush", (c) => c.paintBrush),
          tool: _image(t)),
      for (var key in [
        "paintRound",
        "paintAngle",
        "paintFollowTilt",
        "paintSpacing",
        "paintScatter",
        "paintGrain",
        "paintPressureSize",
        "paintPressureOpacity",
        "paintPressureCurve",
        "paintTiltSize",
      ])
        r(key, tip, tool: _image(t)),
      r("paintBrushName", _shown("the name to keep it under"), tool: _image(t)),
      r("paintBrushSave", _asks("the disk to keep the brush"), tool: _image(t)),
    ],
    for (var t in _retouchTools) ..._brushRows("paint", "paint", t),
  ];
}

/// _adjustmentRows are one adjustment kind's own settings, its rows made
/// from what the kind lists (its numbers), as the panel claims to.
List<_Row> _adjustmentRows(AdjustKind k) {
  var kind = "adjustment: ${k.label}";
  var element = _ownLayer(k) != null ? _full : _adjusted(k);
  var adjust = element.layerById(_ownLayer(k) ?? "curves")!.adjust;
  var all = _Lands(_At.layer, "the layer's adjustment",
      (s) => (s.picked.adjust.toJson(), s.picked.blend));
  _Row r(String control, _Lands lands, {String? group}) =>
      _Row(kind, "adjustment", control, lands, group: group);
  var grouped = _groupOf(k, k.params.firstOrNull?.key ?? "") != null;
  return [
    r("adjustKind", all),
    if (adjust.values.isNotEmpty || adjust.curves.isNotEmpty) r("reset", all),
    for (var p in k.params)
      r("adjust-${p.key}",
          _layer("adjustment's ${p.label}", (l) => l.adjust.value(p.key)),
          group: _groupOf(k, p.key)),
    if (grouped) r("adjustGroup-picker", _shown("another group's settings")),
    if (k == AdjustKind.hueSaturation)
      r(
          "adjustColourise",
          _layer("colourise switch",
              (l) => l.adjust.isOn(AdjustSwitch.colourise))),
    if (k == AdjustKind.photoFilter)
      r(
          "adjustKeepLight",
          _layer(
              "keep brightness", (l) => l.adjust.isOn(AdjustSwitch.keepLight))),
    if (k == AdjustKind.colourBalance)
      r(
          "adjustBalanceKeepLight",
          _layer(
              "keep brightness", (l) => l.adjust.isOn(AdjustSwitch.keepLight))),
    if (k.usesColour)
      r("adjustColour", _layer("adjustment's colour", (l) => l.adjust.colour)),
    if (k == AdjustKind.gradientMap)
      r("adjustFade",
          _layer("adjustment's fade", (l) => l.adjust.fade.toJson())),
    if (k == AdjustKind.colourTable) ...[
      r("adjustTablePick", all),
      r("adjustTableLoad", _asks("for a .cube or HaldCLUT file")),
    ],
    if (k == AdjustKind.levels)
      r("levelsHistogram", _layer("levels", (l) => l.adjust.values.toString())),
    if (k == AdjustKind.curves) ...[
      r("curveSquare",
          _layer("curves", (l) => l.adjust.toJson()["curves"].toString())),
      for (var c in CurveChannel.values)
        r("curveChannel-${c.name}", _shown("another channel's curve")),
    ],
  ];
}

// ---- Finding and pressing controls --------------------------------------

/// _atomic are the controls whose insides are theirs: a stepper's arrows, a
/// segmented choice's options, a tile grid's tiles.
bool _atomic(Widget w) =>
    w is CanvasToggle ||
    w is CanvasStepper ||
    w is CanvasNumberField ||
    w is CanvasDropdown ||
    w is CanvasTiles ||
    w is CanvasSegmented ||
    w is CanvasColorButton ||
    w is CanvasTextButton ||
    w is CanvasIconButton ||
    w is CanvasTextField ||
    w is CanvasSlider;

/// _unswept are keyed taps that are not settings: a section's head and its
/// fold, a tile grid's fold, a tool's tile (its shelf is the control), a
/// layer's chip (which picks it).
const _unswept = [
  "section-",
  "sectionFold-",
  "tilesFold-",
  "imageTool-",
  "positionTool-",
  "frameTool-",
  "imageLayer-",
  "expander-",
  "more-",
];

String _typeName(Widget w) => w.runtimeType.toString().split("<").first;

String _wordsOf(Widget w) {
  var d = w as dynamic;
  String words = "";
  try {
    words = d.label as String;
  } catch (_) {}
  if (words.isEmpty) {
    try {
      words = d.tooltip as String;
    } catch (_) {}
  }
  return words;
}

String _idOf(Widget w) {
  var key = w.key is ValueKey<String> ? (w.key as ValueKey<String>).value : "";
  if (key.startsWith("sectionReset-")) return "reset";
  return key.isNotEmpty ? key : "~${_typeName(w)}:${_wordsOf(w)}";
}

String _sectionKey(String section) => switch (section) {
      "quick" => "quickStrip",
      "layers" => "imageLayers",
      var s => "imageSection-$s",
    };

/// _controls are the controls shown in each section, by section and id,
/// found in one walk of what is shown. A section inside another is in both.
Map<String, Map<String, Element>> _controls() {
  var sectionOf = {
    for (var s in [..._pictureSections, ..._otherSections]) _sectionKey(s): s
  };
  var found = <String, Map<String, Element>>{};
  var inside = <Map<String, Element>>[];
  void visit(Element el) {
    var w = el.widget;
    var key =
        w.key is ValueKey<String> ? (w.key as ValueKey<String>).value : "";
    if (sectionOf[key] case var s? when !found.containsKey(s)) {
      var controls = found[s] = {};
      inside.add(controls);
      el.visitChildren(visit);
      inside.removeLast();
      return;
    }
    if (inside.isEmpty) {
      // As a finder looks: only what is on stage.
      el.debugVisitOnstageChildren(visit);
      return;
    }
    String? id;
    var leaf = false;
    if (_atomic(w)) {
      id = _idOf(w);
      leaf = true;
    } else if (w is CanvasToolTiles) {
      id = _idOf(w);
    } else if ((w is InkWell || w is Listener || w is ChoiceChip) &&
        key.isNotEmpty &&
        !_unswept.any(key.startsWith)) {
      id = key;
      leaf = true;
    }
    if (id != null) {
      for (var controls in inside) {
        controls[id] = el;
      }
    }
    if (!leaf) el.visitChildren(visit);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(visit);
  return found;
}

/// _Hand is what the tools in hand were set to as the canvas opened.
typedef _Hand = ({
  bool maskHide,
  double maskBrushSize,
  double maskHardness,
  double maskStrength,
  bool maskRadial,
  MaskView maskView,
  Color paintColour,
  double paintSize,
  double paintHardness,
  double paintStrength,
});

_Hand _handOf(CanvasController c) => (
      maskHide: c.maskHide,
      maskBrushSize: c.maskBrushSize,
      maskHardness: c.maskHardness,
      maskStrength: c.maskStrength,
      maskRadial: c.maskRadial,
      maskView: c.maskView,
      paintColour: c.paintColour,
      paintSize: c.paintSize,
      paintHardness: c.paintHardness,
      paintStrength: c.paintStrength,
    );

/// _actions is the Actions section's name. Its tiles each draw the whole
/// picture wearing an action, which is most of the time a panel takes to
/// build, and they are drawn again whenever it is built afresh: it is open
/// only where it is swept.
const _actions = "image.actions";

/// _opened are the sections that open as each is shown: every one but
/// [_actions], as CanvasSection.openAll would open them.
final Set<String> _opened = {};

/// _shut are the sections shown shut: their bodies are not built.
Set<String> _shut() {
  var sections = <String>{}, bodies = <String>{};
  void visit(Element el) {
    var w = el.widget;
    if (w is CanvasSection) sections.add(w.remember);
    if (w.key case ValueKey<String>(:var value)
        when value.startsWith("sectionBody-")) {
      bodies.add(value.substring("sectionBody-".length));
    }
    el.visitChildren(visit);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(visit);
  return sections.difference(bodies);
}

/// _enter opens the picture's layers on [layer] with [tool] in hand, the
/// panel built afresh with every section open (the Actions only with
/// [actions]) and every tool as it was when the canvas opened [hand], so
/// what one row pressed does not show in the next.
Future<void> _enter(WidgetTester tester, CanvasController c, String id,
    String layer, _Tool tool, _Hand hand,
    {bool actions = false}) async {
  // A section not opened yet is opened and the panel built again, till
  // every one but the Actions shows open.
  for (;;) {
    await tester.pumpWidget(const SizedBox());
    // What a section remembers is on disk too.
    SharedPreferences.setMockInitialValues({});
    forgetPanelsForTest();
    forgetSectionsForTest();
    forgetEffectsForTest();
    _hold(c, id, layer, tool, hand);
    for (var s in _opened) {
      keepSection(s, true);
    }
    keepSection(_actions, actions);
    await tester.pumpWidget(canvasApp(designSidebar(c)));
    var shut = _shut()..remove(_actions);
    if (shut.isEmpty) break;
    expect(shut.difference(_opened), isNotEmpty,
        reason: "sections that stay shut when opened: $shut");
    _opened.addAll(shut);
  }
  await _settle(tester);
  if (tool.effects) {
    var tiles = find.byKey(const ValueKey("imageEffects"));
    var w = tester.widget<CanvasTiles<EffectKind>>(tiles);
    for (var f in c.pickedLayer!.effects) {
      w.onPick(f.kind);
    }
    await _settle(tester);
  }
}

/// _hold puts every tool back as it was when the canvas opened [hand], and
/// [tool] in hand on [layer].
void _hold(
    CanvasController c, String id, String layer, _Tool tool, _Hand hand) {
  c.retouch = RetouchBrush.off;
  c.imageSolo = false;
  c.skewHandles = false;
  c.retouchWholeFrame = false;
  c.burning = false;
  c.showAnchor(id, false);
  c.maskHide = hand.maskHide;
  c.maskBrushSize = hand.maskBrushSize;
  c.maskHardness = hand.maskHardness;
  c.maskStrength = hand.maskStrength;
  c.maskRadial = hand.maskRadial;
  c.maskView = hand.maskView;
  c.paintColour = hand.paintColour;
  c.useBrush(brushPresets.first);
  c.paintSize = hand.paintSize;
  c.paintHardness = hand.paintHardness;
  c.paintStrength = hand.paintStrength;
  c.editImage(id, layer: layer);
  c.imageTool = tool.image ?? ImageTool.move;
  c.frameTool = tool.frame ?? FrameTool.image;
  if (tool.position == PositionTool.warp) {
    c.editWarp(id, layer);
  } else {
    if (c.warpLayer != null) c.editWarp(id, layer, on: false);
    c.positionTool = tool.position ?? PositionTool.place;
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// _next is a number a step from [value] within [min] and [max].
double _next(double value, double min, double max, double step) {
  var up = value + step;
  return up <= max ? up : value - step;
}

/// _press presses the control at [el] once, as a person would: a toggle
/// toggled, a choice changed, a number stepped, a button pressed. False if
/// it is shown off.
Future<bool> _press(WidgetTester tester, Element el) async {
  var w = el.widget;
  var d = w as dynamic;
  switch (w) {
    case CanvasToggle t:
      t.onChanged(!t.value);
    case CanvasStepper s:
      var step = s.step ?? math.pow(10, -s.decimals).toDouble();
      s.onChanged(_next(s.value, s.min, s.max, step));
      s.onCommit?.call();
    case CanvasNumberField f:
      var step = math.max(math.pow(10, -f.decimals).toDouble(),
          (f.max - f.min).clamp(0, 1000) / 20);
      f.onChanged(_next(f.value, f.min, f.max, step));
      f.onCommit?.call();
    case CanvasSlider f:
      f.onChanged(_next(f.value, f.min, f.max, (f.max - f.min) / 20));
      f.onCommit?.call();
    case CanvasDropdown _:
      var other = (d.options as List)
          .map((o) => (o as dynamic).$1)
          .firstWhere((v) => v != d.value, orElse: () => null);
      if (other == null) return false;
      d.onChanged(other);
    case CanvasTiles _:
      // One not chosen, and not ticked as already in use: an effect's tile
      // already on only opens its settings.
      var values = [for (var t in d.tiles as List) (t as dynamic).value];
      bool ticked(Object? v) => d.ticked == null ? false : d.ticked(v) as bool;
      var other = values.firstWhere(
          (v) => !(d.selected(v) as bool) && !ticked(v),
          orElse: () => values.firstWhere((v) => !(d.selected(v) as bool),
              orElse: () => null));
      if (other == null) return false;
      d.onPick(other);
    case CanvasSegmented _:
      var other = (d.options as List)
          .map((o) => (o as dynamic).$1)
          .firstWhere((v) => v != d.value, orElse: () => null);
      if (other == null) return false;
      d.onChanged(other);
    case CanvasToolTiles _:
      var other = (d.tools as List)
          .map((t) => (t as dynamic).$1)
          .firstWhere((v) => v != d.active, orElse: () => null);
      d.onPick(other);
    case CanvasColorButton b:
      b.onChanged(const Color(0xFF2A9D8F));
    case CanvasTextButton b:
      if (b.onPressed == null) return false;
      b.onPressed!();
    case CanvasIconButton b:
      if (b.onPressed == null) return false;
      b.onPressed!();
    case CanvasTextField f:
      f.onChanged("Another");
      f.onCommit?.call();
    case InkWell i:
      if (i.onTap == null) return false;
      i.onTap!();
    case ChoiceChip chip:
      chip.onSelected?.call(true);
    case Listener _:
      // A curve's square and the levels' histogram are dragged.
      var box = el.renderObject as RenderBox;
      var at = box
          .localToGlobal(Offset(box.size.width * 0.3, box.size.height * 0.5));
      var g = await tester.startGesture(at);
      await tester.pump();
      for (var i = 0; i < 3; i++) {
        await g.moveBy(const Offset(12, -6));
        await tester.pump();
      }
      await g.up();
    default:
      // A section's reset.
      if (el.findAncestorWidgetOfExactType<CanvasSection>()
          case CanvasSection s?) {
        if (s.onReset == null) return false;
        s.onReset!();
      } else {
        return false;
      }
  }
  return true;
}

String _json(ImageElement e) => jsonEncode(e.toJson());

/// _same is whether two values a row read are the same.
bool _same(Object? a, Object? b) => _said(a) == _said(b);

String _said(Object? v) {
  if (v is List) return "[${v.map(_said).join(",")}]";
  if (v is Map) return jsonEncode(v);
  try {
    return jsonEncode((v as dynamic).toJson());
  } catch (_) {}
  return "$v";
}

/// _check presses [row]'s control in [section] and says what was wrong with
/// what it did, or nothing.
Future<String?> _check(WidgetTester tester, CanvasController c, String id,
    String layer, _Row row, Element el) async {
  ImageElement now() => c.document.elementById(id)! as ImageElement;
  var before = now();
  // Encoded once, for every comparison with the picture as it was.
  late var said = _json(before);
  var doc = c.document;
  var read = row.lands.read;
  var was = read?.call(_Seen(c, before, layer));
  var undoable = c.canUndo;
  if (undoable) return "an undo step was left open before it";
  switch (row.lands.at) {
    case _At.asks:
      return null;
    case _At.off:
      var pressed = await _press(tester, el);
      await _settle(tester);
      return pressed ? "should be off here, but presses" : null;
    default:
  }
  if (row.group case var g?) {
    var picker = tester.widget<CanvasSegmented<String>>(
        find.byKey(const ValueKey("adjustGroup-picker")));
    picker.onChanged(g);
    await _settle(tester);
    var shown = _controls()[row.section]?[row.control];
    if (shown == null) return "not shown under its group $g";
    el = shown;
  }
  if (!await _press(tester, el)) return "is shown off";
  await _settle(tester);
  var after = now();
  var seen = _Seen(c, after, layer);
  switch (row.lands.at) {
    case _At.hand:
      if (_same(was, read!(seen))) return "changes nothing in hand";
      if (_json(after) != said) return "writes the picture too";
      if (c.canUndo) return "makes an undo step";
      return null;
    case _At.shown:
      if (!identical(c.document, doc) && _json(after) != said) {
        return "writes the picture";
      }
      if (c.canUndo) return "makes an undo step";
      return null;
    default:
  }
  if (_same(was, read!(seen))) {
    return "writes nowhere: ${row.lands.what} unchanged";
  }
  var kept = switch (row.lands.at) {
    _At.look => withLook(after, layer, lookOf(before, layer)!),
    _At.layer => after.withLayer(layer, (_) => before.layerById(layer)!),
    _At.mask => withMask(after, layer, maskOf(before, layer)!),
    _ => before,
  };
  if (_json(kept) != said) {
    return "writes outside ${row.lands.what}";
  }
  if (!c.canUndo) return "makes no undo step";
  c.undo();
  await _settle(tester);
  if (_json(now()) != said) return "one undo does not put it back";
  if (c.canUndo) return "makes more than one undo step";
  return null;
}

/// _seed puts small pictures in the store for the picture's files, so the
/// controls that wait on a picture's size are shown.
Future<void> _seed(WidgetTester tester, CanvasController c) async {
  await tester.runAsync(() async {
    for (var (id, w, h) in [
      ("picture-asset", 32, 24),
      ("layer-picture", 24, 24),
      ("subject-asset", 32, 24),
    ]) {
      var pixels = Uint8List(w * h * 4);
      for (var i = 0; i < w * h; i++) {
        pixels[i * 4] = (i * 7) % 255;
        pixels[i * 4 + 1] = (i * 3) % 255;
        pixels[i * 4 + 2] = 120;
        pixels[i * 4 + 3] = 255;
      }
      var done = Completer<ui.Image>();
      ui.decodeImageFromPixels(
          pixels, w, h, ui.PixelFormat.rgba8888, done.complete);
      c.images.putForTest(id, await done.future);
    }
  });
}

/// ImageSweep is one kind of layer's sweep: [title] names its test, and
/// [run] is the test, made with testWidgets. It reads no semantics, so its
/// test is made with semanticsEnabled false: the tree is not built.
typedef ImageSweep = ({String title, WidgetTesterCallback run});

/// setUpImageSweeps sets up the sweeps of the kinds of layer [which] picks
/// out by name ("base", "picture", "fill", "texture", "paint" and
/// "adjustment: " with each adjustment's name), with a test that the table
/// has their rows, and gives the sweeps to be made tests of.
List<ImageSweep> setUpImageSweeps(bool Function(String kind) which) {
  late Directory root;
  setUp(() {
    root = Directory.systemTemp.createTempSync("image_sections_sweep");
    CanvasStorage.rootOverride = root.path;
    CanvasLibrary.resetForTest();
    forgetPanelsForTest();
    forgetSectionsForTest();
    forgetEffectsForTest();
  });
  tearDown(() {
    CanvasStorage.rootOverride = null;
    root.deleteSync(recursive: true);
  });

  var rows = _rows();
  var kinds = [
    for (var k in _kinds())
      if (which(k.name)) k
  ];

  test("the table has a row for every section of every kind swept", () {
    expect(kinds, isNotEmpty);
    for (var kind in kinds) {
      for (var s in kind.sections) {
        expect(rows.any((r) => r.kind == kind.name && r.section == s), isTrue,
            reason: "${kind.name}'s $s");
        // _controls looks only in the sections it knows.
        expect([..._pictureSections, ..._otherSections], contains(s));
      }
    }
  });

  Future<void> sweep(WidgetTester tester, _Kind kind) async {
    SharedPreferences.setMockInitialValues({});
    setTestScreen(tester, const Size(300, 9000));
    var c = CanvasController(_doc.addElement(kind.element));
    addTearDown(c.dispose);
    var id = kind.element.id;
    c.selectOnly(id);
    await _seed(tester, c);
    var hand = _handOf(c);
    var problems = <String>[];
    var pressed = 0;
    Set<String> shownNow() {
      var shown = _controls();
      return {
        for (var s in kind.sections)
          for (var control in shown[s]?.keys ?? const <String>[]) "$s|$control",
      };
    }

    // What shows with nothing in hand, the Actions with it.
    expect(kind.tools.first, _none);
    late Set<String> plain;
    for (var tool in kind.tools) {
      var actions = tool == _none && kind.sections.contains("actions");
      await _enter(tester, c, id, kind.layer, tool, hand, actions: actions);
      var mine = [
        for (var r in rows)
          if (r.kind == kind.name && r.tool == tool) r
      ];
      // What this tool adds to what shows with nothing in hand, against
      // the rows for it. The Actions show only the picture, the same
      // whatever is in hand: shut with a tool in hand, they add nothing.
      var built = shownNow();
      if (tool == _none) plain = built;
      var shown = tool == _none ? {...built} : built.difference(plain);
      // A kind shown a group at a time shows each group's in turn.
      var grouped = find
          .byKey(const ValueKey("adjustGroup-picker"))
          .evaluate()
          .isNotEmpty;
      if (grouped) {
        var picker = tester.widget<CanvasSegmented<String>>(
            find.byKey(const ValueKey("adjustGroup-picker")));
        for (var (g, _) in picker.options) {
          tester
              .widget<CanvasSegmented<String>>(
                  find.byKey(const ValueKey("adjustGroup-picker")))
              .onChanged(g);
          await _settle(tester);
          shown.addAll(shownNow());
        }
      }
      var listed = {for (var r in mine) "${r.section}|${r.control}"};
      for (var s in shown.difference(listed).toList()..sort()) {
        problems.add("${_toolName(tool)}: $s is shown but has no row");
      }
      // The panel is built afresh only after a row that changed what it
      // shows, or went wrong, and to open the Actions for their rows and
      // shut them after: open, every row's write draws their tiles again.
      // After a write, its undo puts the picture back; after a change to
      // what is in hand, the tools are put back as they were, and the panel
      // built afresh only if it then shows other controls than it was built
      // with.
      var fresh = !grouped;
      var actionsOpen = actions;
      for (var row in mine) {
        var at = "${_toolName(tool)}: ${row.section} ${row.control}";
        if (row.skip != null) continue;
        var needsActions = row.section == "actions";
        if (!fresh || needsActions != actionsOpen) {
          await _enter(tester, c, id, kind.layer, tool, hand,
              actions: needsActions);
          built = shownNow();
          actionsOpen = needsActions;
        }
        fresh = true;
        if (row.group case var g?) {
          tester
              .widget<CanvasSegmented<String>>(
                  find.byKey(const ValueKey("adjustGroup-picker")))
              .onChanged(g);
          await _settle(tester);
        }
        var el = _controls()[row.section]?[row.control];
        if (el == null) {
          problems.add("$at has a row but is not shown");
          continue;
        }
        var problem = await _check(tester, c, id, kind.layer, row, el);
        pressed++;
        if (problem != null) problems.add("$at ${row.lands.what}: $problem");
        // Whatever it left, the next starts from the picture as it was.
        if (c.canUndo) {
          while (c.canUndo) {
            c.undo();
          }
          await _settle(tester);
        }
        if (problem != null || row.lands.at == _At.shown) {
          fresh = false;
        } else if (row.lands.at == _At.hand) {
          _hold(c, id, kind.layer, tool, hand);
          await _settle(tester);
          var now = shownNow();
          fresh = now.length == built.length && now.containsAll(built);
        }
      }
    }
    expect(problems, isEmpty, reason: problems.join("\n"));
    expect(pressed,
        rows.where((r) => r.kind == kind.name && r.skip == null).length,
        reason: "every row was tried");
  }

  return [
    for (var kind in kinds)
      (
        title: "${kind.name}: each control writes where it says, one undo step",
        run: (tester) => sweep(tester, kind),
      ),
  ];
}
