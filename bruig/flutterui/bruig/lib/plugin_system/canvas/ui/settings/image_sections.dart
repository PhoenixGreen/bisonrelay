import 'dart:ui' as ui;
import 'package:bruig/components/paint_spec.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_align.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_adjustment.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_effects.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_layers.dart';
import 'package:bruig/plugin_system/canvas/model/elements/look_actions.dart';
import 'package:bruig/plugin_system/canvas/model/elements/layer_space.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_mask.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_strokes.dart';
import 'package:bruig/plugin_system/canvas/render/image_look.dart';
import 'package:bruig/plugin_system/canvas/render/layer_effects.dart';
import 'package:bruig/plugin_system/canvas/render/picture_shaders.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/controller/image_tools.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/adjustment_settings.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/effects_settings.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/element_panel.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_parts.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/image_layer_settings.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/image_settings.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/paint_brushes.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/image_actions.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/image_saved.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/position_group.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/box_group.dart';
import 'package:flutter/material.dart';

// image_sections.dart is a picture's panel: its layers, then the picked
// layer's folding sections, each summarised in a line when shut. See
// panel_kit.dart for the parts.

/// ImageMemory is every name a picture's panel remembers what is open by:
/// its sections, its folding cards of tiles, its layer list. A person's
/// open and shut choices are kept under these names, so each must stay as
/// written here for them to be found again.
abstract final class ImageMemory {
  /// section is section [section] of a layer of [kind]: "picture" for the
  /// base and a picture layer, else the layer kind's name, so a picture's
  /// and an adjustment's are kept apart.
  static String section(String kind, String section) => "image.$kind.$section";

  /// tiles is the folding card of tiles [card]: filter, adjust, texture,
  /// brush or blend.
  static String tiles(String card) => "image.tiles.$card";

  static const arrange = "image.arrange";
  static const actions = "image.actions";
  static const frame = "image.frame";

  /// box is the frame's background and border, which boxGroup adds its own
  /// names to.
  static const box = "image";

  /// layersList is whether the layers are shown as a list or a strip.
  static const layersList = "imageLayersList";
}

/// imagePanel is picture [e]'s settings: layers over a quick strip, then
/// the usual five sections; the mask in Content, retouch, colour and
/// effects in Look, position and frame in Layout.
List<Widget> imagePanel(
    BuildContext context,
    CanvasController controller,
    ImageElement e,
    SettingsWrite write,
    VoidCallback begin,
    VoidCallback commit) {
  var editing = controller.imageEditing == e.id;
  // The picture's own base layer, not a fresh one: its blend, opacity and
  // effects are the picture's, layers open or not.
  var base = e.stack.firstWhere((l) => l.isBase, orElse: () => ImageLayer.base);
  var picked = editing ? controller.pickedLayer ?? base : base;
  var s = _Sections(context, controller, e, picked, write, begin, commit);
  var together = editing && controller.alignableLayers.length >= 2;
  var picture = picked.isPicture;
  return [
    elementPanel(context, controller, e, write, begin, commit,
        // The layers, over everything, the menu's bar included.
        parts: ImageLayersList(
            key: const ValueKey("imageLayers"),
            controller: controller,
            element: e),
        quick: picture ? s.quick() : null,
        position: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (together) s.arrange(),
            if (picture) s.position(),
          ],
        ),
        contentOpen: true,
        bits: [
          PanelBit(PanelSection.content, children: [
            if (picked.content case FramedContent own) s.own(own),
            s.mask(),
          ]),
          PanelBit(PanelSection.look, children: [
            if (picture) ...[
              s.retouch(),
              s.colour(),
            ] else
              s.blend(),
            if (picked.kind != LayerKind.adjustment) s.effects(),
            s.actions(),
          ]),
          PanelBit(PanelSection.layout, children: [s.frame()]),
        ]),
  ];
}

class _Sections {
  final BuildContext context;
  final CanvasController controller;
  final ImageElement e;
  final ImageLayer picked;
  final SettingsWrite write;
  final VoidCallback begin;
  final VoidCallback commit;

  _Sections(this.context, this.controller, this.e, this.picked, this.write,
      this.begin, this.commit);

  bool get _picture => picked.isPicture;

  /// _look is the picked picture: the element's own for the base, the
  /// layer's for a picture layer.
  PictureLook get _look => lookOf(e, picked.id)!;

  /// _kind names the sections' remembered open states, so a picture's and
  /// an adjustment's are kept apart.
  String get _kind => _picture ? "picture" : picked.kind.name;

  String _remember(String section) => ImageMemory.section(_kind, section);

  void _writeLook(PictureLook next) => write(withLook(e, picked.id, next));

  void _tryLook(PictureLook? look) =>
      controller.tryElement(look == null ? null : withLook(e, picked.id, look));

  /// _cropTo crops the picked picture, its place trimmed to match.
  void _cropTo(ImageCrop next) => write(withCrop(e, picked.id, next));

  /// _putPicture puts a picture in the picked one's place.
  void _putPicture(String assetId, Size? size) =>
      write(withPictureFile(e, picked.id, assetId, size));

  bool _holds(List<ImageTool> tools) =>
      controller.imageEditing == e.id && tools.contains(controller.imageTool);

  void _now(ImageElement next) {
    begin();
    write(next);
    commit();
  }

  // ---- Quick strip ------------------------------------------------------

  /// quick is the picked picture's most-changed settings: fill mode,
  /// filter, saturation and brightness.
  Widget quick() {
    var look = _look;
    var colours = look.colours;
    void now(PictureLook next) {
      begin();
      _writeLook(next);
      commit();
    }

    Widget stepper(String key, String label, double value,
            PictureColours Function(double) set) =>
        CanvasStepper(
          key: ValueKey(key),
          label: label,
          value: value * 100,
          min: 0,
          max: PictureColours.maxTone * 100,
          decimals: 0,
          step: 5,
          suffix: "%",
          fill: true,
          onChanged: (v) {
            begin();
            _writeLook(look.copyWith(colours: set(v / 100)));
          },
          onCommit: commit,
        );

    return CanvasQuickStrip(key: const ValueKey("quickStrip"), children: [
      panelRow([
        cell(
            CanvasDropdown<ImageFit>(
              key: const ValueKey("quickImageFit"),
              label: "Fills its box",
              value: look.fit,
              options: [for (var f in ImageFit.values) (f, f.label)],
              onChanged: (v) => now(look.copyWith(fit: v)),
            ),
            flex: 1,
            min: 104),
        cell(
            CanvasDropdown<ImageFilterPreset>(
              key: const ValueKey("quickImageFilter"),
              label: "Filter",
              value: colours.filter,
              options: [for (var f in ImageFilterPreset.values) (f, f.label)],
              onChanged: (v) =>
                  now(look.copyWith(colours: colours.copyWith(filter: v))),
            ),
            flex: 1,
            min: 104),
      ]),
      const SizedBox(height: 8),
      panelRow([
        cell(
            stepper("quickImageSaturation", "Saturation", colours.saturation,
                (v) => colours.copyWith(saturation: v)),
            flex: 1,
            min: 110),
        cell(
            stepper("quickImageBrightness", "Brightness", colours.brightness,
                (v) => colours.copyWith(brightness: v)),
            flex: 1,
            min: 110),
      ]),
    ]);
  }

  // ---- Arrange: several picture layers picked ----------------------------

  Widget arrange() {
    var n = controller.alignableLayers.length;
    return CanvasSection(
      key: const ValueKey("imageSection-arrange"),
      icon: Icons.align_horizontal_left,
      title: "Arrange",
      summary: "$n layers picked",
      remember: ImageMemory.arrange,
      initiallyOpen: true,
      forceOpen: true,
      children: [
        CanvasControlGroup(
          key: const ValueKey("imageArrangeAlign"),
          label: "Line up",
          help: "Lined up against the box the picked layers make between "
              "them, so the outermost stay where they are. Shift- or "
              "Command-click a layer, here or on the canvas, to pick it with "
              "the others.",
          rule: false,
          children: [
            for (var align in CanvasAlign.values)
              CanvasTextButton(
                key: ValueKey("layerAlign-${align.name}"),
                icon: align.icon,
                label: "",
                tooltip: align.label,
                onPressed: () => controller.alignSelected(align),
              ),
          ],
        ),
        CanvasControlGroup(
          key: const ValueKey("imageArrangeSpread"),
          label: "Spread out",
          help: "Even gaps between three or more picked layers; the two on "
              "the ends stay put.",
          rule: false,
          children: [
            CanvasTextButton(
              key: const ValueKey("layerSpreadAcross"),
              icon: Icons.horizontal_distribute,
              label: "Across",
              onPressed: n < 3 ? null : () => controller.spreadSelected(true),
            ),
            CanvasTextButton(
              key: const ValueKey("layerSpreadDown"),
              icon: Icons.vertical_distribute,
              label: "Down",
              onPressed: n < 3 ? null : () => controller.spreadSelected(false),
            ),
          ],
        ),
      ],
    );
  }

  // ---- Position ---------------------------------------------------------

  /// _frameShapeDropdown is the shape the whole picture (every layer and
  /// its paint) is cut to, which turns Clip to frame on.
  Widget _frameShapeDropdown() => frameShapeDropdown(e.frame, (k) {
        begin();
        write(k == null
            ? e.copyWith(clearFrame: true)
            : e.copyWith(frame: k, clip: true));
        commit();
      }, key: const ValueKey("imageFrameShapeKind"));

  /// _framedAsElement: a plain picture (nothing over it) is its frame,
  /// placed as any element; with layers, its base has a place in the frame
  /// (the Frame section's).
  bool get _framedAsElement =>
      picked.isBase &&
      (!e.layered || (e.stack.length == 1 && picked.basePlace == null));

  /// _positionSummary is the picked picture's place and size, and its turn
  /// where it has one.
  String _positionSummary(bool framed) {
    if (framed) {
      return "${e.x.round()}, ${e.y.round()} · "
          "${e.width.round()} × ${e.height.round()}";
    }
    var r = layerRect(e.box.inner(e.bounds), picked.place);
    return "${r.left.round()}, ${r.top.round()} · "
        "${r.width.round()} × ${r.height.round()}"
        "${picked.turn != 0 ? " · ${picked.turn.round()}°" : ""}";
  }

  Widget position() {
    var look = _look;
    var framed = _framedAsElement;
    var tools = [
      PositionTool.place,
      if (_picture) ...[
        PositionTool.flip,
        PositionTool.fit,
        PositionTool.shape,
        PositionTool.warp,
      ],
    ];
    // The Warp tool open on this picture shows its grid; any other tool
    // hides it.
    var open = controller.positionTool;
    if (!tools.contains(open)) open = null;
    return CanvasSection(
      key: const ValueKey("imageSection-position"),
      icon: Icons.open_with,
      title: "Position",
      summary: _positionSummary(framed),
      remember: _remember("position"),
      initiallyOpen: true,
      children: [
        CanvasToolTiles<PositionTool>(
          key: const ValueKey("imagePositionTools"),
          tools: [for (var t in tools) (t, t.icon, t.label)],
          active: open,
          keyOf: (t) => "positionTool-${t.name}",
          tooltipOf: (t) => t.label,
          help: "Where the picture is and how big; its mirror; how it fills "
              "its box; the shape it is cut to; and its warp. Pick one to see "
              "its settings; pick it again to put it away.",
          onPick: (t) {
            controller.positionTool = t;
            if (t == PositionTool.warp) {
              controller.editWarp(e.id, picked.id);
            } else if (controller.warpLayer != null) {
              controller.editWarp(e.id, picked.id, on: false);
            }
          },
          settings: _positionSettings(open, framed),
        ),
        CanvasControlGroup(
          label: "Picture",
          help: "Put a picture in or replace it -- from a file or from the "
              "pictures already added -- change its size and quality, or "
              "take it out.",
          rule: false,
          children: [
            ...pictureSourceButtons(context, look, _putPicture, begin, commit),
          ],
        ),
      ],
    );
  }

  /// _positionSettings are the settings of the Position tool [open].
  List<Widget> _positionSettings(PositionTool? open, bool framed) {
    var look = _look;
    return switch (open) {
      PositionTool.place => [
          framed
              // Compact, as every panel: keyframes are the Chain's.
              ? positionGroup(controller, e, write, begin, commit)
              : layerPositionGroup(controller, e, picked, write, begin, commit),
        ],
      PositionTool.flip =>
        flipControls(controller, e, picked, write, begin, commit),
      PositionTool.fit => _fitSettings(framed),
      PositionTool.shape => picked.isBase
          ? [
              _frameShapeDropdown(),
              const CanvasHint("The base picture's shape cuts the whole "
                  "picture -- every layer and the paint on it -- and turns "
                  "Clip to frame on."),
            ]
          : pictureLookGroups(look, _writeLook, begin, commit,
              shown: look.hasImage,
              framing: false,
              filter: false,
              overlay: false,
              outline: false),
      PositionTool.warp => controller.warpLayer == picked.id
          ? warpControls(controller, e, picked, begin, commit)
          : const <Widget>[],
      null => const <Widget>[],
    };
  }

  /// _fitSettings are the Fit tool's: how the picture fills its box, the
  /// one-press moves for a layer, and the framing.
  List<Widget> _fitSettings(bool framed) {
    var look = _look;
    return [
      CanvasDropdown<ImageFit>(
        label: "Fills its box",
        value: look.fit,
        width: 106,
        options: [for (var f in ImageFit.values) (f, f.label)],
        onChanged: (v) {
          begin();
          _writeLook(look.copyWith(fit: v));
          commit();
        },
      ),
      if (!framed) ...[
        const CanvasLineBreak(),
        ...fitButtons(controller, e, picked, write, begin, commit),
      ],
      ...pictureLookGroups(look, _writeLook, begin, commit,
          shown: look.hasImage,
          tryLook: _tryLook,
          framing: look.fit == ImageFit.cover,
          shape: false,
          filter: false,
          overlay: false,
          outline: false),
      const CanvasHint("Fills its box is how the picture fills the box it "
          "is in: Cover fills it and trims what runs over, Show whole "
          "shows all of it inside, Stretch pulls it to the box. Cover "
          "frame and Inside frame size the picture's box to the frame. "
          "With Cover, double-click the picture to move it about inside "
          "its box and scroll to zoom."),
    ];
  }

  // ---- Mask -------------------------------------------------------------

  Widget mask() {
    var framed = !_picture;
    var mask = maskOf(e, picked.id) ?? const ImageMask();
    var tools = framed ? framedMaskTools : maskTools;
    void put(ImageMask next) => write(withMask(e, picked.id, next));

    // Crop's settings are the trims, Edge's the mask's edge; other tools'
    // are their brush's or their own.
    var settings = !_holds(tools)
        ? const <Widget>[]
        : switch (controller.imageTool) {
            ImageTool.crop => cropControls(_look, _cropTo, begin, commit),
            ImageTool.edge =>
              maskEdgeControls(mask, put, begin, commit, framed: framed),
            _ => maskToolSettings(controller, e, picked),
          };
    var feather = mask.refine.feather;
    var summary = mask.empty
        ? framed
            ? "Shows everywhere"
            : "Nothing hidden"
        : [
            !mask.on
                ? "Mask off"
                : mask.invert
                    ? "Swapped"
                    : mask.subject.isNotEmpty
                        ? "Subject kept"
                        : "Masked",
            if (mask.marks.isNotEmpty)
              "${mask.marks.length} mark${mask.marks.length == 1 ? "" : "s"}",
            if (feather > 0) "feather ${shortNumber(feather)} px",
          ].join(" · ");
    if (_picture && _look.removal.mode != RemovalMode.none) {
      summary += " · ${_look.removal.mode.label}";
    }
    if (_picture && !_look.crop.isWhole) summary += " · cropped";
    var changes = (mask.empty ? 0 : 1) + (mask.refine.any ? 1 : 0);

    return CanvasSection(
      key: const ValueKey("imageSection-mask"),
      icon: Icons.content_cut,
      // How much of the picture shows: what is painted away and what is
      // trimmed off.
      title: "Mask",
      summary: summary,
      remember: _remember("mask"),
      forceOpen: _holds(tools),
      changes: changes,
      onReset: () {
        begin();
        put(const ImageMask());
        commit();
      },
      children: [
        imageToolTiles(controller, e, picked, tools, settings,
            help: framed
                ? "Hide parts of this layer: brush it away, draw round it, or "
                    "fade it across, and soften its edge with Edge. Every "
                    "mark can be taken back."
                : "Trim the picture with Crop and soften the mask's edge "
                    "with Edge. Hide the background, or anything else: let "
                    "Select subject find the person, brush over what to "
                    "keep, refine the hair, or mark by hand. Every mark can "
                    "be taken back."),
        ...maskGroupsFor(mask, put, begin, commit,
            framed: framed, controller: controller),
        if (_picture)
          pictureRemovalGroup(controller, _look, _writeLook, begin, commit,
              layer: !picked.isBase),
      ],
    );
  }

  // ---- Retouch ----------------------------------------------------------

  Widget retouch() {
    var look = _look;
    var n = look.retouch.length;
    var settings = _holds(retouchTools)
        ? brushToolSettings(controller, picked)
        : const <Widget>[];
    void set(List<dynamic> next) {
      begin();
      _writeLook(look.copyWith(retouch: next.cast()));
      commit();
    }

    return CanvasSection(
      key: const ValueKey("imageSection-retouch"),
      icon: Icons.healing,
      title: "Retouch",
      summary: n == 0 ? "No retouching yet" : "$n stroke${n == 1 ? "" : "s"}",
      remember: _remember("retouch"),
      forceOpen: _holds(retouchTools),
      // Strokes are work done, not a setting: no dot and no reset to wipe
      // them; the Strokes group undoes them one at a time or clears them.
      children: [
        imageToolTiles(controller, e, picked, retouchTools, settings,
            help: "Brushwork on the picture itself: copy one part over "
                "another, heal a spot, lighten or darken, soften, crisp or "
                "smudge. Kept as strokes, so it stays sharp at any size."),
        strokesGroup("Retouching", look.retouch, set),
      ],
    );
  }

  // ---- Colour -----------------------------------------------------------

  Widget colour() {
    var look = _look;
    var colours = look.colours;
    var changes = [
      colours.filter != ImageFilterPreset.none,
      picked.blend != LayerBlend.normal,
      picked.opacity < 1,
      colours.saturation != 1,
      colours.brightness != 1,
      colours.tint.a > 0,
      colours.blend != OverlayBlend.none,
      picked.clip,
    ].where((c) => c).length;
    return CanvasSection(
      key: const ValueKey("imageSection-colour"),
      icon: Icons.palette_outlined,
      title: "Colour",
      summary: "${colours.filter.label} · ${picked.blend.label} · "
          "${(picked.opacity * 100).round()}%",
      remember: _remember("colour"),
      changes: changes,
      onReset: () {
        var next = withLook(
            e, picked.id, look.copyWith(colours: const PictureColours()));
        _now(next.withLayer(
            picked.id,
            (l) =>
                l.copyWith(blend: LayerBlend.normal, opacity: 1, clip: false)));
      },
      children: [
        _filterTiles(look),
        layerBlendTiles(controller, e, picked, write, begin, commit),
        layerStrengthGroup(e, picked, write, begin, commit),
        _fineTuneGroup(look),
        ...pictureLookGroups(look, _writeLook, begin, commit,
            shown: look.hasImage,
            tryLook: _tryLook,
            shape: false,
            framing: false,
            filter: false,
            outline: false),
        // Designs kept to reuse; actions have their own section.
        ImageSaved(controller: controller, element: e),
      ],
    );
  }

  /// _writeColours writes [next] as [look]'s colours, as one step or, for
  /// a drag, with the step left open.
  void _writeColours(PictureLook look, PictureColours next,
      {bool live = false}) {
    begin();
    _writeLook(look.copyWith(colours: next));
    if (!live) commit();
  }

  /// _filterTiles are the ready-made filters, each drawn on the picture.
  Widget _filterTiles(PictureLook look) {
    var picture = look.hasImage
        ? controller.images.resolve(look.assetId, look.removal)
        : null;
    var image = picture == null ? null : controller.images.thumbnail(picture);
    var colours = look.colours;
    return CanvasTiles<ImageFilterPreset>(
      key: const ValueKey("imageFilter"),
      foldAs: ImageMemory.tiles("filter"),
      label: "Filter",
      help: "A ready-made look for the whole picture. Click one to "
          "use it.",
      columns: 4,
      tiles: [
        for (var f in ImageFilterPreset.values)
          CanvasTile(f, f.label,
              drawnFrom: (f, image),
              paint: (canvas, size) =>
                  _paintFilterPreview(canvas, size, image, f)),
      ],
      selected: (f) => colours.filter == f,
      keyOf: (f) => "imageFilter-${f.name}",
      onPreview: (f) => _tryLook(f == null
          ? null
          : look.copyWith(colours: colours.copyWith(filter: f))),
      onPick: (f) => _writeColours(look, colours.copyWith(filter: f)),
    );
  }

  /// _fineTuneGroup is saturation, brightness and tint over the filter.
  Widget _fineTuneGroup(PictureLook look) {
    var colours = look.colours;
    return CanvasControlGroup(
        label: "Fine-tune",
        help: "Small changes on top of the filter. 1 is as the picture "
            "came. The tint is a colour its colours are multiplied by; "
            "clear is none.",
        rule: false,
        children: [
          CanvasStepper(
            key: const ValueKey("imageSaturation"),
            label: "Saturation",
            decimals: 2,
            step: 0.05,
            dragStep: 0.01,
            min: 0,
            max: PictureColours.maxTone,
            defaultValue: 1,
            value: colours.saturation,
            onChanged: (v) => _writeColours(
                look, colours.copyWith(saturation: v),
                live: true),
            onCommit: commit,
          ),
          CanvasStepper(
            key: const ValueKey("imageBrightness"),
            label: "Brightness",
            decimals: 2,
            step: 0.05,
            dragStep: 0.01,
            min: 0,
            max: PictureColours.maxTone,
            defaultValue: 1,
            value: colours.brightness,
            onChanged: (v) => _writeColours(
                look, colours.copyWith(brightness: v),
                live: true),
            onCommit: commit,
          ),
          CanvasColorButton(
            key: const ValueKey("imageTint"),
            label: "Tint",
            color: colours.tint,
            onChanged: (c) => _writeColours(look, colours.copyWith(tint: c)),
          ),
        ]);
  }

  // ---- Effects ----------------------------------------------------------

  Widget effects() {
    var effects = picked.effects;
    var outline = _picture ? _look.outline.width : 0.0;
    var names = [
      for (var f in effects) f.kind.label,
      if (outline > 0) "Outline",
    ];
    return CanvasSection(
      key: const ValueKey("imageSection-effects"),
      icon: Icons.auto_awesome_outlined,
      title: "Effects",
      summary: names.isEmpty ? "None" : names.join(" · "),
      remember: _remember("effects"),
      changes: names.length,
      onReset: () {
        var next = e.withLayer(picked.id, (l) => l.copyWith(effects: const []));
        if (_picture) {
          next = withLook(next, picked.id,
              _look.copyWith(outline: _look.outline.copyWith(width: 0)));
        }
        _now(next);
      },
      children: [
        EffectTiles(
          element: e,
          layer: picked,
          write: write,
          begin: begin,
          commit: commit,
          tiles: [
            for (var k in EffectKind.values)
              CanvasTile(k, k.label, icon: _effectIcon(k)),
          ],
        ),
        if (_picture)
          ...pictureLookGroups(_look, _writeLook, begin, commit,
              shown: _look.hasImage,
              shape: false,
              framing: false,
              filter: false,
              overlay: false),
      ],
    );
  }

  // ---- Actions ----------------------------------------------------------

  /// actions are steps done to the picture in one go: see ImageActions.
  Widget actions() {
    var steps = e.stack.where((l) => inLook(e, l)).length;
    return CanvasSection(
      key: const ValueKey("imageSection-actions"),
      icon: Icons.auto_fix_high_outlined,
      title: "Actions",
      summary: steps == 0
          ? "Steps done to the picture in one go"
          : "$steps step${steps == 1 ? "" : "s"} on this picture",
      remember: ImageMemory.actions,
      children: [ImageActions(controller: controller, element: e)],
    );
  }

  // ---- A layer's own kind -----------------------------------------------

  /// own is the section for what a layer over the frame holds: one for
  /// each kind, so a new kind does not build until it has its own.
  Widget own(FramedContent content) => switch (content) {
        AdjustmentContent c => _adjustment(c.adjust),
        TextureContent c => _texture(c.texture),
        PaintContent c => _paint(c.strokes),
        FillContent c => _fill(c.fill),
      };

  Widget _adjustment(ImageAdjustment adjust) {
    // High pass shows its detail on grey, so it starts in Overlay, where
    // that sharpens; leaving it, an Overlay it brought goes with it.
    LayerBlend? blendFor(AdjustKind k, LayerBlend was) =>
        k == AdjustKind.highPass && was == LayerBlend.normal
            ? LayerBlend.overlay
            : adjust.kind == AdjustKind.highPass &&
                    k != AdjustKind.highPass &&
                    was == LayerBlend.overlay
                ? LayerBlend.normal
                : null;
    ImageElement withKind(AdjustKind k) => e.withLayer(
        picked.id,
        (l) => l.copyWith(
            adjust: adjust.copyWith(kind: k), blend: blendFor(k, l.blend)));
    return CanvasSection(
      key: const ValueKey("imageSection-adjustment"),
      icon: Icons.tune,
      title: "Adjustment",
      summary: "${adjust.kind.label} · "
          "${picked.clip ? "the layer under it" : "every layer under it"}",
      remember: _remember("own"),
      initiallyOpen: true,
      changes: adjust.changed ? 1 : 0,
      onReset: () => _now(
          e.withLayer(picked.id, (l) => l.copyWith(adjust: adjust.reset()))),
      children: [
        CanvasTiles<AdjustKind>(
          help:
              "What the adjustment does to every layer under it -- or, clipped, to the one under it.",
          key: const ValueKey("adjustKind"),
          foldAs: ImageMemory.tiles("adjust"),
          columns: 4,
          previewHeight: 28,
          tiles: [
            for (var k in AdjustKind.values)
              CanvasTile(k, k.label, icon: _adjustIcon(k)),
          ],
          selected: (k) => adjust.kind == k,
          keyOf: (k) => "adjustKind-${k.name}",
          onPreview: (k) =>
              controller.tryElement(k == null ? null : withKind(k)),
          onPick: (k) => _now(withKind(k)),
        ),
        ...adjustmentSettings(controller, e, picked, write, begin, commit),
      ],
    );
  }

  Widget _texture(TextureSpec texture) {
    ImageElement withKind(TextureKind k) {
      var next = texture.copyWith(kind: k, plainColours: true);
      // A new kind brings its usual blend unless the blend was chosen by
      // hand, told by its not being the old kind's.
      var blend = picked.blend == texture.kind.blend ? k.blend : picked.blend;
      return e.withLayer(
          picked.id, (l) => l.copyWith(texture: next, blend: blend));
    }

    return CanvasSection(
      key: const ValueKey("imageSection-texture"),
      icon: Icons.grain,
      title: "Texture",
      summary: texture.kind.label,
      remember: _remember("own"),
      initiallyOpen: true,
      changes: texture.values.isEmpty ? 0 : 1,
      onReset: () => _now(e.withLayer(picked.id,
          (l) => l.copyWith(texture: texture.copyWith(values: const {})))),
      children: [
        CanvasTiles<TextureKind>(
          help: "Drawn over the whole frame by the canvas itself, at any size.",
          key: const ValueKey("textureKind"),
          foldAs: ImageMemory.tiles("texture"),
          columns: 4,
          tiles: [
            for (var k in TextureKind.values)
              CanvasTile(k, k.label,
                  drawnFrom: (k, textureShader.ready.value),
                  paint: (canvas, size) =>
                      _TexturePainter(k).paint(canvas, size)),
          ],
          selected: (k) => texture.kind == k,
          keyOf: (k) => "textureKind-${k.name}",
          onPreview: (k) =>
              controller.tryElement(k == null ? null : withKind(k)),
          onPick: (k) => _now(withKind(k)),
        ),
        ...textureSettings(e, picked, write, begin, commit),
      ],
    );
  }

  Widget _paint(List<StrokeMark> strokes) {
    var settings = _holds(paintTools)
        ? brushToolSettings(controller, picked)
        : const <Widget>[];
    var retouching = _holds(retouchTools)
        ? brushToolSettings(controller, picked)
        : const <Widget>[];
    var n = strokes.length;
    void set(List<dynamic> next) {
      begin();
      write(e.withLayer(picked.id, (l) => l.copyWith(strokes: next.cast())));
      commit();
    }

    return CanvasSection(
      key: const ValueKey("imageSection-paint"),
      icon: Icons.brush,
      title: "Paint",
      summary: n == 0 ? "Nothing painted yet" : "$n stroke${n == 1 ? "" : "s"}",
      remember: _remember("own"),
      initiallyOpen: true,
      forceOpen: _holds(paintTools) || _holds(retouchTools),
      // Strokes are work done: no dot and no reset, as in Retouch.
      children: [
        imageToolTiles(controller, e, picked, paintTools, settings,
            help: "Paint on this layer, and rub it out again. Pick a brush "
                "below, or make one of your own; a pen's pressure and lean "
                "drive it as its Pen settings say."),
        if (_holds(paintTools)) PaintBrushCards(controller: controller),
        imageToolTiles(controller, e, picked, retouchTools, retouching,
            help: "Retouching on a paint layer works on everything under it, "
                "anywhere in the frame: copy one part over another, heal, "
                "lighten or darken, soften, crisp or smudge."),
        strokesGroup("Paint", strokes, set),
      ],
    );
  }

  Widget _fill(PaintSpec fill) => CanvasSection(
        key: const ValueKey("imageSection-fill"),
        icon: Icons.format_color_fill,
        title: LayerKind.fill.label,
        summary: fill.fades ? "A fade" : "One colour",
        remember: _remember("own"),
        initiallyOpen: true,
        children: [
          ...fillLayerSettings(e, picked, write, begin, commit),
        ],
      );

  // ---- Blend, for a layer that is not a picture -------------------------

  Widget blend() => CanvasSection(
        key: const ValueKey("imageSection-blend"),
        icon: Icons.join_inner,
        title: "Blend",
        summary: "${picked.blend.label} · ${(picked.opacity * 100).round()}%"
            "${picked.clip ? " · clipped" : ""}",
        remember: _remember("blend"),
        changes: [
          picked.blend != LayerBlend.normal,
          picked.opacity < 1,
          picked.clip,
        ].where((c) => c).length,
        onReset: () => _now(e.withLayer(
            picked.id,
            (l) =>
                l.copyWith(blend: LayerBlend.normal, opacity: 1, clip: false))),
        children: [
          layerBlendTiles(controller, e, picked, write, begin, commit),
          layerStrengthGroup(e, picked, write, begin, commit),
        ],
      );

  // ---- Frame: the whole image -------------------------------------------

  Widget frame() {
    // The frame round the layers is only a layered picture's: a plain one is
    // its frame, placed in Position.
    var tools = [
      if (e.layered) ...[FrameTool.image, FrameTool.content],
      FrameTool.shape,
      FrameTool.box,
    ];
    var open = controller.frameTool;
    if (open != null && !tools.contains(open)) open = tools.first;
    return CanvasSection(
      key: const ValueKey("imageSection-frame"),
      icon: Icons.crop_square,
      title: "Frame",
      scope: "Whole image",
      summary: e.layered
          ? "${e.width.round()} × ${e.height.round()} · "
              "${e.scaleContent ? "content scales" : "content stays put"}"
          : "Shape, background and border",
      remember: ImageMemory.frame,
      children: [
        CanvasToolTiles<FrameTool>(
          key: const ValueKey("imageFrameTools"),
          title: "Frame",
          idle: "Pick one to see its settings.",
          tools: [for (var t in tools) (t, t.icon, t.label)],
          active: open,
          keyOf: (t) => "frameTool-${t.name}",
          tooltipOf: (t) => t.about,
          help: e.layered
              ? "The whole image: where it is and how big; what happens to "
                  "what is in it when it is resized or runs past it; the "
                  "shape it is cut to; its background and border. Pick one "
                  "to see its settings; pick it again to put it away."
              : "The whole image: the shape it is cut to, and its "
                  "background and border. Pick one to see its settings; "
                  "pick it again to put it away.",
          onPick: (t) => controller.frameTool = t,
          settings: _frameSettings(open),
        ),
      ],
    );
  }

  /// _frameSettings are the settings of the Frame tool [open].
  List<Widget> _frameSettings(FrameTool? open) => switch (open) {
        FrameTool.image => [positionGroup(controller, e, write, begin, commit)],
        FrameTool.content => _frameContentSettings(),
        FrameTool.shape => [
            _frameShapeDropdown(),
            const CanvasHint("Cut the whole picture -- every layer and the "
                "paint on it -- to a shape. Choosing one turns Clip to frame "
                "on."),
          ],
        // Rounding the corners cuts to them: corners round a picture that
        // spills past them are not corners.
        FrameTool.box => [
            boxGroup(
                e.box,
                (box) => write(e.copyWith(
                    box: box,
                    clip: box.isRounded && !e.box.isRounded ? true : null)),
                begin,
                commit,
                remember: ImageMemory.box,
                // Unnamed: the shelf already says "Background and border".
                label: "",
                fillLabel: "Background",
                rule: false,
                onPadding: (box) => write(grownForPadding(e, box))),
          ],
        null => const <Widget>[],
      };

  /// _frameContentSettings are what the frame does to what is in it: scale
  /// it, cut it, or wrap round it.
  List<Widget> _frameContentSettings() => [
        CanvasToggle(
          key: const ValueKey("imageScaleContent"),
          label: "Scale content",
          value: e.scaleContent,
          onChanged: (v) => _now(e.copyWith(scaleContent: v)),
        ),
        CanvasToggle(
          key: const ValueKey("imageClip"),
          label: "Clip to frame",
          value: e.clip,
          onChanged: (v) => _now(e.copyWith(clip: v)),
        ),
        const CanvasLineBreak(),
        CanvasTextButton(
          key: const ValueKey("imageFitFrame"),
          icon: Icons.fit_screen_outlined,
          label: "Wrap frame to content",
          onPressed: () => _now(e.fittedToContent()),
        ),
        const CanvasHint("Scale content: on, everything in the frame is "
            "scaled with it when it is resized; off, the frame is resized "
            "round the layers, each staying its size where it is on the "
            "page -- so a layer can run past the base picture, and the base "
            "picture can be sized on its own in Position."),
        const CanvasHint("Clip to frame: off, nothing is cut -- paint a "
            "stroke past the frame or drag a layer out of it and the frame "
            "grows to take it in, and a shadow or a glow is drawn where it "
            "falls. On, everything is cut to the frame, as a picture cut to "
            "a shape or with rounded corners needs. Wrap frame to content "
            "makes the frame exactly round what is in it, smaller as well "
            "as larger."),
      ];
}

IconData _effectIcon(EffectKind k) => switch (k) {
      EffectKind.dropShadow => Icons.filter_none,
      EffectKind.outerGlow => Icons.wb_sunny_outlined,
      EffectKind.innerShadow => Icons.crop_din,
      EffectKind.blur => Icons.blur_on,
      EffectKind.motionBlur => Icons.fast_forward_outlined,
      EffectKind.zoomBlur => Icons.center_focus_strong_outlined,
      EffectKind.fringe => Icons.blur_linear,
    };

IconData _adjustIcon(AdjustKind k) => switch (k) {
      AdjustKind.brightness => Icons.brightness_6_outlined,
      AdjustKind.levels => Icons.bar_chart,
      AdjustKind.curves => Icons.show_chart,
      AdjustKind.exposure => Icons.exposure,
      AdjustKind.hueSaturation => Icons.palette_outlined,
      AdjustKind.vibrance => Icons.auto_awesome_outlined,
      AdjustKind.temperature => Icons.thermostat,
      AdjustKind.photoFilter => Icons.camera_outlined,
      AdjustKind.keepColour => Icons.colorize,
      AdjustKind.blackWhite => Icons.contrast,
      AdjustKind.gradientMap => Icons.gradient,
      AdjustKind.posterise => Icons.layers_outlined,
      AdjustKind.threshold => Icons.filter_b_and_w,
      AdjustKind.invert => Icons.invert_colors,
      AdjustKind.colourMixer => Icons.color_lens_outlined,
      AdjustKind.colourBalance => Icons.balance,
      AdjustKind.channelMixer => Icons.tune,
      AdjustKind.shadowsHighlights => Icons.wb_shade_outlined,
      AdjustKind.clarity => Icons.deblur,
      AdjustKind.colourTable => Icons.movie_filter_outlined,
      AdjustKind.sharpen => Icons.details,
      AdjustKind.highPass => Icons.filter_tilt_shift,
      AdjustKind.noise => Icons.grain,
      AdjustKind.pixelate => Icons.grid_on,
      AdjustKind.findEdges => Icons.border_style,
      AdjustKind.emboss => Icons.texture,
      AdjustKind.oilPaint => Icons.brush_outlined,
      AdjustKind.ripple => Icons.waves,
    };

/// _paintFilterPreview is the picture through [filter], or with no picture
/// yet a strip of colour, so the tiles still differ.
void _paintFilterPreview(
    Canvas canvas, Size size, ui.Image? image, ImageFilterPreset filter) {
  var all = Offset.zero & size;
  var matrix = presetMatrix(filter);
  var paint = Paint()..filterQuality = FilterQuality.medium;
  if (matrix != null) paint.colorFilter = ColorFilter.matrix(matrix);
  if (image == null) {
    paint.shader = const LinearGradient(colors: [
      Color(0xFF3E4A5C),
      Color(0xFFE8B630),
      Color(0xFF3F8A4E),
    ]).createShader(all);
    canvas.drawRect(all, paint);
    return;
  }
  canvas.drawImageRect(image, coverPart(image, size), all, paint);
}

class _TexturePainter extends CustomPainter {
  final TextureKind kind;
  _TexturePainter(this.kind);

  @override
  void paint(Canvas canvas, Size size) {
    var all = Offset.zero & size;
    canvas.drawRect(all, Paint()..color = const Color(0xFF7D8794));
    canvas.saveLayer(all, Paint());
    canvas.drawRect(all, Paint()..color = const Color(0xFF7D8794));
    // Drawn at a bigger frame's scale then shrunk, so a grain meant for a
    // whole picture reads at tile size.
    canvas.save();
    canvas.scale(0.4);
    paintTexture(canvas, Offset.zero & (size / 0.4), TextureSpec(kind: kind));
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TexturePainter old) => old.kind != kind;
}
