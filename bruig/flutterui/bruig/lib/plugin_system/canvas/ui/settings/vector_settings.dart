import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bruig/models/snackbar.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart'
    show ImageCrop;
import 'package:bruig/plugin_system/canvas/model/data_sync.dart'
    show boundValue;
import 'package:bruig/plugin_system/canvas/model/elements/vector_connect.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/model/svg_import.dart';
import 'package:bruig/plugin_system/canvas/model/vector_brush.dart';
import 'package:bruig/plugin_system/canvas/storage/saved_preset_store.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_media.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_dialogs.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/picking/image_picking.dart';
import 'package:bruig/plugin_system/canvas/ui/picking/recent_pictures.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/element_sections.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/bone_settings.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/tablet_input.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_editing.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_tool_hint.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_shapes.dart';
import 'package:flutter/material.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/element_panel.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_parts.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/vector_layers.dart';

// vector_settings.dart is a drawing's settings: which drawing, its fit,
// point editing, and the picked shape's paint.

/// startVectorEditing opens [e] for point editing, taking it apart first;
/// where that loses something (a gradient, words) the reader is asked.
Future<void> startVectorEditing(
    BuildContext context, CanvasController controller, VectorElement e) async {
  if (e.edited) {
    controller.editVector(e.id);
    return;
  }
  // Nothing in it yet: a blank drawing for the pen.
  if (!e.hasDrawing) {
    controller.replaceElement(blankDrawing(e));
    controller.editVector(e.id);
    controller.vectorPen = true;
    return;
  }
  var parts = await takeApart(e);
  if (!context.mounted) return;
  if (parts == null || parts.shapes.isEmpty) {
    SnackBarModel.of(context).error(parts == null
        ? "This drawing could not be read."
        : "This drawing has no shapes that can be edited.");
    return;
  }
  if (parts.dropped.isNotEmpty) {
    var sure = await askToConfirm(context,
        title: "Edit this drawing?",
        message: "Editing turns the drawing into shapes you can change. "
            "Some of it cannot be kept as it is: "
            "${parts.dropped.join(", ")}. "
            "Those parts will look different from now on. "
            "Back to the original puts the file's drawing back.",
        confirm: "Edit it");
    if (!sure || !context.mounted) return;
  }
  // The element as it is now: the read took time, and it may have moved.
  var now = controller.document.elementById(e.id);
  if (now is! VectorElement) return;
  controller.replaceElement(
      now.copyWith(viewBox: parts.viewBox, shapes: parts.shapes));
  controller.editVector(e.id);
}

/// _drawingAspect is a drawing's proportions from its file, or null where
/// it gives none: from the box its first tag declares, read from the start
/// of the file alone, and only where that gives none from its shapes.
Future<double?> _drawingAspect(String id) async {
  var bytes = await CanvasMedia.load(MediaKind.vector, id);
  if (bytes == null) return null;
  var head =
      bytes.length <= svgHeadLength ? bytes : bytes.sublist(0, svgHeadLength);
  var box = svgViewBox(utf8.decode(head, allowMalformed: true)) ??
      (await importSvgAsync(utf8.decode(bytes, allowMalformed: true)))
          ?.viewBox;
  if (box == null || box.width <= 0 || box.height <= 0) return null;
  return box.width / box.height;
}

/// vectorPanel is [e]'s panel: shapes over a quick strip, then Content
/// (the drawing and its tools fold), Look, Layout (with crop), Motion, More.
Widget vectorPanel(
    BuildContext context,
    CanvasController controller,
    VectorElement e,
    SettingsWrite write,
    VoidCallback begin,
    VoidCallback commit) {
  void now(VectorElement next) {
    begin();
    write(next);
    commit();
  }

  return elementPanel(context, controller, e, write, begin, commit,
      // Its shapes, once taken apart into them.
      parts: e.edited && (e.shapes?.isNotEmpty ?? false)
          ? VectorLayersList(
              key: const ValueKey("vectorLayersList"),
              controller: controller,
              element: e,
              onChanged: now)
          : null,
      quick: CanvasQuickStrip(key: const ValueKey("quickStrip"), children: [
        panelRow([
          cell(
              CanvasDropdown<VectorFit>(
                key: const ValueKey("quickVectorFit"),
                label: "Fits its box",
                value: e.fit,
                options: [for (var f in VectorFit.values) (f, f.label)],
                onChanged: (v) => now(e.copyWith(fit: v)),
              ),
              flex: 1,
              min: 110),
          // Its one colour, while still its file's drawing.
          if (!e.edited)
            cell(
                CanvasColorButton(
                  key: const ValueKey("quickVectorTint"),
                  label: "Tint",
                  color: e.tint ?? const Color(0x00000000),
                  onChanged: (c) => now(e.copyWith(tint: c)),
                ),
                width: 104),
        ]),
      ]),
      contentOpen: true,
      bits: [
        PanelBit(PanelSection.content,
            summary: e.hasDrawing ? "A drawing" : "No drawing yet",
            children: [
              vectorDrawingControls(
                  context, controller, e, write, begin, commit),
              ...vectorSettings(context, controller, e, write, begin, commit),
            ]),
        if (e.hasDrawing)
          PanelBit(PanelSection.layout, children: [
            vectorCropControls(controller, e, write, begin, commit),
          ]),
      ]);
}

List<Widget> vectorSettings(
    BuildContext context,
    CanvasController controller,
    VectorElement e,
    SettingsWrite write,
    VoidCallback begin,
    VoidCallback commit) {
  void now(VectorElement next) {
    begin();
    write(next);
    commit();
  }

  var editing = controller.vectorEditing == e.id && e.edited;
  var shapes = e.shapes ?? const <VectorShape>[];
  var picked = controller.vectorShape;
  var one = picked >= 0 && picked < shapes.length;

  /// change applies [edit] to the picked shape, or every shape with none
  /// picked: recolouring a one-colour icon is one change, not twelve.
  void change(VectorShape Function(VectorShape) edit, {bool live = false}) {
    if (shapes.isEmpty) return;
    var next = [
      for (var (i, s) in shapes.indexed) one && i != picked ? s : edit(s),
    ];
    begin();
    write(e.copyWith(shapes: next));
    if (!live) commit();
  }

  // What the shape controls show: the picked shape's, or the first's.
  var shown = one ? shapes[picked] : (shapes.isEmpty ? null : shapes.first);

  var short = {
    VectorTool.select: "Points",
    VectorTool.selectShapes: "Shapes",
    VectorTool.pen: "Pen",
    VectorTool.scale: "Thickness",
    VectorTool.tint: "Tint",
    VectorTool.shadow: "Shadow",
    VectorTool.highlight: "Highlight",
    VectorTool.boolean: "Combine",
    VectorTool.align: "Align",
    VectorTool.corner: "Corners",
    VectorTool.pencil: "Pencil",
    VectorTool.eraser: "Eraser",
    VectorTool.shapes: "Add shape",
    VectorTool.knife: "Knife",
    VectorTool.text: "Text",
    VectorTool.bones: "Bones",
  };
  // The align tool lights the select tool whose picks it lines up, as well
  // as itself.
  var lit = controller.vectorTool == VectorTool.align
      ? (controller.vectorAlignsShapes
          ? VectorTool.selectShapes
          : VectorTool.select)
      : controller.vectorTool;
  var tools = [
    for (var tool in const [
      VectorTool.select,
      VectorTool.selectShapes,
      VectorTool.pen,
      VectorTool.scale,
      VectorTool.tint,
      VectorTool.shadow,
      VectorTool.highlight,
      VectorTool.boolean,
      VectorTool.align,
      VectorTool.corner,
      VectorTool.pencil,
      VectorTool.eraser,
      VectorTool.shapes,
      VectorTool.knife,
      VectorTool.text,
      VectorTool.bones,
    ])
      (tool, vectorToolIcon(tool), short[tool]!),
  ];
  var drawing = <Widget>[
    // The tools, as a picture's mask tools: picking one opens the drawing
    // to work on; pressing the held one again puts the drawing down.
    CanvasToolTiles<VectorTool>(
      key: const ValueKey("vectorTools"),
      help: editing
          ? _toolHint(controller.vectorTool)
          : "Pick a tool to edit the drawing's points, handles and "
              "colours -- or, with no drawing in it yet, to draw one. "
              "Double-clicking the drawing opens it too. A drawing from "
              "a file is drawn exactly as the file draws it until then. "
              "Pick the tool in hand again to stop editing.",
      idle: "Pick a tool to edit the drawing.",
      tools: tools,
      active: editing ? controller.vectorTool : null,
      alsoActive: (tool) => editing && tool == lit,
      onPick: (tool) async {
        if (tool == null) {
          controller.editVector(null);
          return;
        }
        if (!editing) {
          await startVectorEditing(context, controller, e);
          if (controller.vectorEditing != e.id) return;
        }
        controller.vectorTool = tool;
      },
      keyOf: (tool) => "vectorTool-${tool.name}",
      tooltipOf: (tool) =>
          tool.key == null ? tool.label : "${tool.label} (${tool.key})",
      settings: editing
          ? [
              ..._toolSettings(e, controller),
              ..._toolMore(controller),
            ]
          : const [],
    ),
    // The picked layer's colours (every shape's, with none picked), with
    // the tools that make and change them.
    if (e.edited && shown != null)
      _shapeGroup(e, shapes, picked, one, shown, change, commit,
          points: editing ? controller.vectorPicks : const {},
          onPoints: (which, edit) {
        var next = e;
        // A joint is one point: every end lying there takes it.
        for (var pick in joinedTo(e, which)) {
          if (vectorNodeAt(next, pick) case var n?) {
            next = withVectorNode(next, pick, edit(n));
          }
        }
        now(next);
      }),
    if (e.edited && shown != null && one)
      _shapeExtras(controller, shown, change, commit),
  ];
  return [
    section(e, "drawing",
        icon: Icons.draw_outlined,
        title: "Drawing",
        summary: [
          e.hasDrawing ? "A drawing" : "No drawing yet",
          e.fit.label,
          if (e.tint != null) "tinted",
          if (editing) controller.vectorTool.label else if (e.edited) "edited",
        ].join(" · "),
        initiallyOpen: true,
        forceOpen: editing,
        children: drawing),
    // How it and its shapes come in, loop and go: the Chain's Motion view.
  ];
}

/// vectorDrawingControls is the drawing under Position: which one, its fit,
/// a tint before editing, and back to the file's.
Widget vectorDrawingControls(
    BuildContext context,
    CanvasController controller,
    VectorElement e,
    SettingsWrite write,
    VoidCallback begin,
    VoidCallback commit) {
  void now(VectorElement next) {
    begin();
    write(next);
    commit();
  }

  /// use puts drawing [id] in, fitting the box to its proportions as for a
  /// picture: shrunk, never grown.
  Future<void> use(String id) async {
    var aspect = await _drawingAspect(id);
    var next =
        e.copyWith(assetId: id, viewBox: ui.Rect.zero, clearShapes: true);
    if (aspect != null) {
      var b = e.bounds;
      var w = b.width, h = b.height;
      if (w / h > aspect) {
        w = h * aspect;
      } else {
        h = w / aspect;
      }
      next = next.withBase(
          x: b.center.dx - w / 2,
          y: b.center.dy - h / 2,
          width: w,
          height: h) as VectorElement;
    }
    controller.editVector(null);
    now(next);
  }

  return CanvasControlGroup(
    key: const ValueKey("vectorDrawingControls"),
    label: "Drawing",
    hideCaption: true,
    rule: false,
    children: [
      CanvasIconButton(
        key: const ValueKey("vectorChoose"),
        icon: e.hasDrawing ? Icons.draw_outlined : Icons.add,
        tooltip: e.hasDrawing ? "Change drawing" : "Add drawing",
        onPressed: () async {
          var id = await pickCanvasVector(context);
          if (id != null) await use(id);
        },
      ),
      CanvasIconButton(
        key: const ValueKey("vectorRecent"),
        icon: Icons.photo_library_outlined,
        tooltip: "Recent drawings",
        onPressed: () async {
          var id = await showRecentPictures(context, drawings: true);
          if (id != null) await use(id);
        },
      ),
      // Taken apart, another drawing laid inside it: an icon in a diagram.
      if (e.shapes != null)
        CanvasIconButton(
          key: const ValueKey("vectorPlaceInside"),
          icon: Icons.add_photo_alternate_outlined,
          tooltip: "Place a drawing inside",
          onPressed: () async {
            var id = await showRecentPictures(context, drawings: true);
            if (id == null) return;
            var problem = await controller.placeDrawingIn(e.id, id);
            if (problem != null && context.mounted) {
              ScaffoldMessenger.maybeOf(context)
                  ?.showSnackBar(SnackBar(content: Text(problem)));
            }
          },
        ),
      // No heading: its choices say what it is.
      CanvasDropdown<VectorFit>(
        key: const ValueKey("vectorFit"),
        label: "",
        value: e.fit,
        width: 86,
        options: [for (var f in VectorFit.values) (f, f.label)],
        onChanged: (v) => now(e.copyWith(fit: v)),
      ),
      // A tint keeps it a reference to its file (VectorElement.tint): the
      // only colouring before it is taken apart; after, only removable.
      if (!e.edited || e.tint != null)
        CanvasColorButton(
          key: const ValueKey("vectorTint"),
          label: "Tint",
          labelWidth: 26,
          color: e.tint ?? const Color(0x00000000),
          onChanged: (c) => now(e.copyWith(tint: c)),
        ),
      if (e.tint != null)
        CanvasIconButton(
          key: const ValueKey("vectorTintOff"),
          icon: Icons.format_color_reset_outlined,
          tooltip: "Back to the drawing's own colours",
          onPressed: () => now(e.copyWith(clearTint: true)),
        ),
      if (e.edited && e.assetId.isNotEmpty)
        CanvasIconButton(
          key: const ValueKey("vectorRevert"),
          icon: Icons.restore,
          tooltip: "Revert drawing",
          onPressed: () async {
            var sure = await askToConfirm(context,
                title: "Back to the original?",
                message: "Every change made to this drawing's points and "
                    "colours will be lost.",
                confirm: "Put it back");
            if (!sure) return;
            controller.editVector(null);
            now(e.copyWith(viewBox: ui.Rect.zero, clearShapes: true));
          },
        ),
      const CanvasHint("Change the drawing for another, or one used "
          "before; Fit is how it sits in its box. Tint lays one "
          "colour over a drawing not yet edited. Revert puts the "
          "file's own drawing back."),
    ],
  );
}

/// vectorWhole is [e]'s drawing bounds in its own units, the crop's space:
/// the view box once taken apart, the file's size before; empty unread.
ui.Rect vectorWhole(CanvasController controller, VectorElement e) {
  if (e.edited) return e.viewBox;
  var drawn = controller.images.resolveVector(e.assetId);
  return drawn == null ? ui.Rect.zero : ui.Offset.zero & drawn.size;
}

/// vectorCropControls are a picture's Crop for a drawing: the box is
/// trimmed with it, so what is left stays put (VectorElement.croppedTo).
Widget vectorCropControls(CanvasController controller, VectorElement e,
    SettingsWrite write, VoidCallback begin, VoidCallback commit) {
  var whole = vectorWhole(controller, e);
  void crop(ImageCrop next) => write(e.croppedTo(next, whole));
  return CanvasControlGroup(
    key: const ValueKey("vectorCropControls"),
    label: "Crop",
    rule: false,
    children: [
      for (var (label, value, apply)
          in <(String, double, ImageCrop Function(double))>[
        ("Left", e.crop.left, (v) => e.crop.copyWith(left: v)),
        ("Top", e.crop.top, (v) => e.crop.copyWith(top: v)),
        ("Right", e.crop.right, (v) => e.crop.copyWith(right: v)),
        ("Bottom", e.crop.bottom, (v) => e.crop.copyWith(bottom: v)),
      ])
        CanvasNumberField(
          key: ValueKey("vectorCrop$label"),
          label: label,
          min: 0,
          max: 1,
          decimals: 2,
          width: 62,
          value: value,
          onChanged: (v) {
            begin();
            crop(apply(v));
          },
          onCommit: commit,
        ),
      CanvasIconButton(
        key: const ValueKey("vectorCropWhole"),
        icon: Icons.crop_free,
        tooltip: "Show the whole drawing again",
        onPressed: () {
          begin();
          crop(const ImageCrop());
          commit();
        },
      ),
      const CanvasHint("Trims the drawing's edges, as a picture's crop does "
          "-- a logo's mark without its name, say. The drawing stays a "
          "reference to its file."),
    ],
  );
}

/// _dormantIf shows [settings] faint and unreachable while [idle], with
/// [wake] saying what wakes them, so a tool's abilities show early.
List<Widget> _dormantIf(bool idle, String wake, List<Widget> settings) => idle
    ? [
        for (var w in settings)
          Opacity(
              opacity: 0.4,
              child: IgnorePointer(child: ExcludeSemantics(child: w))),
        CanvasHint(wake),
      ]
    : settings;

/// _toolSettings is the held tool's settings for the row under the tools:
/// empty for a tool with none just now.
List<Widget> _toolSettings(VectorElement e, CanvasController controller) {
  var picks = controller.vectorPicks;
  switch (controller.vectorTool) {
    // The picked points' handles: how the pair move together, what dragging
    // one may change, and two quick fixes.
    case VectorTool.select || VectorTool.pen:
      var idle = picks.isEmpty;
      var first = idle ? null : vectorNodeAt(e, picks.first);
      return _dormantIf(
          idle, "Pick points on the drawing to set their handles.", [
        CanvasDropdown<VectorHandles>(
          key: const ValueKey("vectorHandles"),
          label: "Handles",
          value: first?.handles ?? VectorHandles.free,
          width: 92,
          options: [for (var h in VectorHandles.values) (h, h.label)],
          onChanged: (h) => controller
              .editPickedPoints((e, picks) => withHandles(e, picks, h)),
        ),
        CanvasDropdown<VectorHandleDrag>(
          key: const ValueKey("vectorHandleDrag"),
          label: "Dragging one",
          value: controller.vectorHandleDrag,
          width: 104,
          options: [for (var d in VectorHandleDrag.values) (d, d.label)],
          onChanged: (d) => controller.vectorHandleDrag = d,
        ),
        CanvasToggle(
          key: const ValueKey("vectorHandleSnap"),
          label: "Snap 15°",
          value: controller.vectorHandleSnap,
          onChanged: (v) => controller.vectorHandleSnap = v,
        ),
        CanvasIconButton(
          key: const ValueKey("vectorHandlesEven"),
          icon: Icons.straighten,
          tooltip: "Even handles",
          onPressed: () => controller.editPickedPoints(withEvenHandles),
        ),
      ]);
    case VectorTool.selectShapes:
      // Two shapes picked: join them. A connector picked: its way, and
      // the words on it.
      if (controller.vectorConnector case (_, var shape)) {
        var c = shape.connect!;
        return [
          CanvasDropdown<ConnectRoute>(
            key: const ValueKey("vectorConnectRoute"),
            label: "Route",
            value: c.route,
            width: 100,
            options: [for (var r in ConnectRoute.values) (r, r.label)],
            onChanged: (r) => controller.editVectorConnector(route: r),
          ),
          CanvasTextField(
            key: const ValueKey("vectorConnectLabel"),
            label: "Label",
            value: shape.label?.text ?? "",
            width: 140,
            onChanged: (t) => controller.editVectorConnector(label: t),
          ),
        ];
      }
      if (controller.vectorConnectable) {
        return [
          CanvasTextButton(
            key: const ValueKey("vectorConnect"),
            label: "Connect",
            icon: Icons.arrow_right_alt,
            onPressed: controller.connectVectorShapes,
          ),
        ];
      }
      return const [];
    case VectorTool.align:
      // Shapes, where the select shapes tool was last used; else points.
      var shapes = controller.vectorAlignsShapes;
      var enough =
          shapes ? controller.vectorItems.length >= 2 : picks.length >= 2;
      return [
        for (var (how, icon) in const [
          (VectorAlign.left, Icons.align_horizontal_left),
          (VectorAlign.centreX, Icons.align_horizontal_center),
          (VectorAlign.right, Icons.align_horizontal_right),
          (VectorAlign.top, Icons.align_vertical_top),
          (VectorAlign.centreY, Icons.align_vertical_center),
          (VectorAlign.bottom, Icons.align_vertical_bottom),
          (VectorAlign.spreadX, Icons.horizontal_distribute),
          (VectorAlign.spreadY, Icons.vertical_distribute),
        ])
          CanvasIconButton(
            key: ValueKey("vectorAlign-${how.name}"),
            icon: icon,
            tooltip: how.label,
            onPressed: !enough
                ? null
                : shapes
                    ? () => controller.alignVectorItems(how)
                    : () => controller.editPickedPoints(
                        (e, picks) => withAligned(e, picks, how)),
          ),
      ];
    case VectorTool.corner:
      return [
        CanvasDropdown<bool>(
          key: const ValueKey("vectorCornerRound"),
          label: "Corner",
          value: controller.vectorCornerRound,
          width: 80,
          options: const [(true, "Round"), (false, "Cut")],
          onChanged: (v) => controller.vectorCornerRound = v,
        ),
        CanvasNumberField(
          key: const ValueKey("vectorCornerSize"),
          label: "Size",
          value: controller.vectorCornerSize,
          min: 0.5,
          max: 2000,
          decimals: 0,
          width: 56,
          onChanged: (v) => controller.vectorCornerSize = v,
        ),
      ];
    // The brush: its colour, where it shows (by the colour, as that is what
    // it is shown on), size and edge.
    case VectorTool.tint || VectorTool.shadow || VectorTool.highlight:
      return [
        // Shadow and highlight take their colour from what they paint on.
        if (controller.vectorTool == VectorTool.tint)
        CanvasColorButton(
          key: const ValueKey("vectorTintColour"),
          label: "Tint",
          color: controller.vectorTint.color,
          gradient: controller.vectorTint.gradient,
          onChanged: (c) =>
              controller.vectorTint = controller.vectorTint.copyWith(color: c),
          onGradientChanged: (g) => controller.vectorTint = g == null
              ? controller.vectorTint.copyWith(plain: true)
              : controller.vectorTint.copyWith(gradient: g),
        ),
        CanvasIconButton(
          key: const ValueKey("vectorTintLine"),
          icon: Icons.border_outer,
          tooltip: "Tint lines",
          active: controller.vectorTintLine,
          onPressed: () =>
              controller.vectorTintLine = !controller.vectorTintLine,
        ),
        CanvasIconButton(
          key: const ValueKey("vectorTintFill"),
          icon: Icons.square_rounded,
          tooltip: "Tint fills",
          active: controller.vectorTintFill,
          onPressed: () =>
              controller.vectorTintFill = !controller.vectorTintFill,
        ),
        CanvasNumberField(
          key: const ValueKey("vectorBrushSize"),
          label: "Size",
          value: controller.vectorBrushSize,
          min: 1,
          max: 400,
          decimals: 0,
          width: 52,
          onChanged: (v) => controller.vectorBrushSize = v,
        ),
        CanvasSlider(
          key: const ValueKey("vectorBrushSoft"),
          label: "Soft",
          value: controller.vectorBrushSoft,
          width: 80,
          onChanged: (v) => controller.vectorBrushSoft = v,
        ),
        if (hasTints(e))
          CanvasIconButton(
            key: const ValueKey("vectorTintClear"),
            icon: Icons.layers_clear_outlined,
            tooltip: "Clear tints",
            onPressed: controller.clearVectorTints,
          ),
      ];
    // The operators the picked shapes are combined by.
    case VectorTool.boolean:
      return [
        for (var (op, icon) in const [
          (VectorCombine.unite, Icons.join_full),
          (VectorCombine.subtract, Icons.join_left),
          (VectorCombine.intersect, Icons.join_inner),
          (VectorCombine.exclude, Icons.join_right),
        ])
          CanvasIconButton(
            key: ValueKey("vectorCombine-${op.name}"),
            icon: icon,
            tooltip: op.label,
            onPressed: controller.vectorCombining.length < 2
                ? null
                : () => controller.combineVector(op),
          ),
        CanvasIconButton(
          key: const ValueKey("vectorSeparate"),
          icon: Icons.call_split,
          tooltip: "Separate",
          onPressed: controller.vectorCombining
                  .any((b) => groupMembers(e, b).length > 1)
              ? controller.separateVector
              : null,
        ),
      ];
    case VectorTool.pencil:
      return [_brushPicker(controller)];
    case VectorTool.text:
      return _textSettings(e, controller);
    case VectorTool.bones:
      return boneToolSettings(controller, e);
    case VectorTool.knife:
      return [
        CanvasNumberField(
          key: const ValueKey("vectorKnifeGap"),
          label: "Gap",
          value: controller.vectorKnifeGap,
          min: 0,
          max: 20,
          decimals: 1,
          width: 48,
          onChanged: (v) => controller.vectorKnifeGap = v,
        ),
      ];
    // The shapes: which to draw, its settings and colours.
    case VectorTool.shapes:
      var kind = controller.vectorShapeKind;
      return [
        for (var (k, icon) in const [
          (VectorShapeKind.box, Icons.crop_square),
          (VectorShapeKind.roundedBox, Icons.check_box_outline_blank),
          (VectorShapeKind.circle, Icons.circle_outlined),
          (VectorShapeKind.oval, Icons.egg_outlined),
          (VectorShapeKind.polygon, Icons.hexagon_outlined),
          (VectorShapeKind.star, Icons.star_outline),
          (VectorShapeKind.line, Icons.horizontal_rule),
          (VectorShapeKind.arrow, Icons.arrow_right_alt),
          (VectorShapeKind.check, Icons.check),
          (VectorShapeKind.cross, Icons.close),
          (VectorShapeKind.plus, Icons.add),
          (VectorShapeKind.heart, Icons.favorite_border),
        ])
          CanvasIconButton(
            key: ValueKey("vectorShape-${k.name}"),
            icon: icon,
            tooltip: k.label,
            active: kind == k,
            onPressed: () => controller.vectorShapeKind = k,
          ),
        if (kind == VectorShapeKind.polygon || kind == VectorShapeKind.star)
          CanvasNumberField(
            key: const ValueKey("vectorShapeSides"),
            label: kind == VectorShapeKind.star ? "Points" : "Sides",
            value: controller.vectorShapeSides.toDouble(),
            min: 3,
            max: 40,
            decimals: 0,
            width: 52,
            onChanged: (v) => controller.vectorShapeSides = v.round(),
          ),
        if (kind == VectorShapeKind.star)
          CanvasSlider(
            key: const ValueKey("vectorStarInner"),
            label: "Depth",
            value: 1 - controller.vectorStarInner,
            min: 0,
            max: 0.95,
            width: 80,
            onChanged: (v) => controller.vectorStarInner = 1 - v,
          ),
        if (kind == VectorShapeKind.roundedBox)
          CanvasSlider(
            key: const ValueKey("vectorShapeCorner"),
            label: "Corners",
            value: controller.vectorShapeCorner,
            max: 0.5,
            width: 80,
            onChanged: (v) => controller.vectorShapeCorner = v,
          ),
        if (!kind.lined) ...[
          CanvasToggle(
            key: const ValueKey("vectorShapeFillOn"),
            label: "Fill",
            value: controller.vectorShapeFill != null,
            onChanged: (on) => controller.vectorShapeFill =
                on ? const Color(0xFF8AB4F8) : null,
          ),
          if (controller.vectorShapeFill case var fill?)
            CanvasColorButton(
              key: const ValueKey("vectorShapeFill"),
              label: "Fill",
              color: fill,
              onChanged: (c) => controller.vectorShapeFill = c,
            ),
          CanvasToggle(
            key: const ValueKey("vectorShapeLineOn"),
            label: "Line",
            value: controller.vectorShapeLine != null,
            onChanged: (on) => controller.vectorShapeLine =
                on ? const Color(0xFF202124) : null,
          ),
        ],
        if (controller.vectorShapeLine != null || kind.lined) ...[
          CanvasColorButton(
            key: const ValueKey("vectorShapeLine"),
            label: "Line",
            color: controller.vectorShapeLine ?? const Color(0xFF202124),
            onChanged: (c) => controller.vectorShapeLine = c,
          ),
          CanvasNumberField(
            key: const ValueKey("vectorShapeWidth"),
            label: "Width",
            value: controller.vectorShapeWidth,
            min: 0.5,
            max: 100,
            decimals: 1,
            width: 52,
            onChanged: (v) => controller.vectorShapeWidth = v,
          ),
        ],
      ];
    // The eraser: rubbing out or removing whole lines; size, softness, and
    // what it rubs out.
    case VectorTool.eraser:
      var rub = !controller.vectorEraseWhole;
      return [
        CanvasDropdown<bool>(
          key: const ValueKey("vectorEraseWhole"),
          label: "Erase",
          value: controller.vectorEraseWhole,
          width: 104,
          options: const [(false, "Rub out"), (true, "Whole lines")],
          onChanged: (v) => controller.vectorEraseWhole = v,
        ),
        CanvasNumberField(
          key: const ValueKey("vectorEraseSize"),
          label: "Size",
          value: controller.vectorEraseSize,
          min: 1,
          max: 400,
          decimals: 0,
          width: 52,
          onChanged: (v) => controller.vectorEraseSize = v,
        ),
        if (rub) ...[
          CanvasSlider(
            key: const ValueKey("vectorEraseSoft"),
            label: "Soft",
            value: controller.vectorEraseSoft,
            width: 80,
            onChanged: (v) => controller.vectorEraseSoft = v,
          ),
          CanvasIconButton(
            key: const ValueKey("vectorEraseLine"),
            icon: Icons.border_outer,
            tooltip: "Erase lines",
            active: controller.vectorEraseLine,
            onPressed: () =>
                controller.vectorEraseLine = !controller.vectorEraseLine,
          ),
          CanvasIconButton(
            key: const ValueKey("vectorEraseFill"),
            icon: Icons.square_rounded,
            tooltip: "Erase fills",
            active: controller.vectorEraseFill,
            onPressed: () =>
                controller.vectorEraseFill = !controller.vectorEraseFill,
          ),
          if (hasErasures(e))
            CanvasIconButton(
              key: const ValueKey("vectorEraseClear"),
              icon: Icons.restore,
              tooltip: "Undo rub-outs",
              onPressed: controller.clearVectorErasures,
            ),
        ],
      ];
    // The picked points' own thickness, typed as a share of the stroke
    // width: 1 as set, 2 twice as thick.
    case VectorTool.scale:
      var idle = picks.isEmpty;
      var width = idle ? 1.0 : vectorNodeAt(e, picks.first)?.width ?? 1;
      VectorElement thick(VectorElement e, Set<VectorPick> picks, double v) =>
          withWidths(e, {for (var p in joinedTo(e, picks)) p: 1}, v);
      return _dormantIf(
          idle, "Pick points on the drawing to set how thick they are.", [
        CanvasNumberField(
          key: const ValueKey("vectorPointWidth"),
          label: "Thickness",
          value: width,
          min: 0,
          max: 20,
          decimals: 2,
          width: 64,
          onChanged: (v) =>
              controller.editPickedPoints((e, picks) => thick(e, picks, v)),
        ),
        CanvasIconButton(
          key: const ValueKey("vectorPointWidthReset"),
          icon: Icons.restart_alt,
          tooltip: "Reset thickness",
          onPressed: width == 1
              ? null
              : () =>
                  controller.editPickedPoints((e, picks) => thick(e, picks, 1)),
        ),
      ]);
  }
}

/// _brushPicker is the pencil's row: brush, colour, size, opacity,
/// steadying, saving. Watches the saved brushes too.
Widget _brushPicker(CanvasController controller) {
  var store = SavedPresetStore.brushes;
  store.load();
  return ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      var brush = controller.vectorBrush;
      var saved = [
        for (var p in store.presets) (p, VectorBrush.fromJson(p.data)),
      ];
      // Which entry the held brush is: the saved or built-in one it still
      // draws exactly as, by name, or itself, changed.
      String? picked;
      for (var (p, b) in saved) {
        if (p.name == brush.name && b.sameAs(brush)) picked = "saved:${p.id}";
      }
      for (var b in builtInBrushes) {
        if (picked == null && b.name == brush.name && b.sameAs(brush)) {
          picked = "built:${b.name}";
        }
      }
      var mine = saved.where((s) => s.$1.name == brush.name).firstOrNull;
      Widget slider(String key, String label, double value,
              VectorBrush Function(double) set,
              {double min = 0, double max = 1}) =>
          CanvasSlider(
            key: ValueKey(key),
            label: label,
            value: value.clamp(min, max),
            min: min,
            max: max,
            width: 80,
            onChanged: (v) => controller.vectorBrush = set(v),
          );
      return CanvasWrap(children: [
        CanvasDropdown<String>(
          key: const ValueKey("vectorBrush"),
          label: "Brush",
          value: picked ?? "current",
          width: 130,
          options: [
            if (picked == null) ("current", "${brush.name} (changed)"),
            for (var b in builtInBrushes) ("built:${b.name}", b.name),
            for (var (p, _) in saved) ("saved:${p.id}", p.name),
          ],
          onChanged: (key) {
            if (key.startsWith("built:")) {
              var name = key.substring(6);
              controller.vectorBrush =
                  builtInBrushes.firstWhere((b) => b.name == name);
            } else if (key.startsWith("saved:")) {
              var id = key.substring(6);
              var (p, b) = saved.firstWhere((s) => s.$1.id == id);
              controller.vectorBrush = b.copyWith(name: p.name);
            }
          },
        ),
        // A line, a fill, or both, never neither: turning one off turns the
        // other on.
        CanvasToggle(
          key: const ValueKey("vectorBrushLine"),
          label: "Line",
          value: brush.line || !brush.fill,
          onChanged: (v) => controller.vectorBrush =
              brush.copyWith(line: v, fill: v ? brush.fill : true),
        ),
        // A fill with no line has no line colour to choose.
        if (brush.line || !brush.fill)
          CanvasColorButton(
            key: const ValueKey("vectorPencilColour"),
            label: "Line",
            color: controller.vectorPencilColour,
            onChanged: (c) => controller.vectorPencilColour = c,
          ),
        CanvasToggle(
          key: const ValueKey("vectorBrushFill"),
          label: "Fill",
          value: brush.fill,
          onChanged: (v) => controller.vectorBrush =
              brush.copyWith(fill: v, line: v ? brush.line : true),
        ),
        // The fill colour by the Fill switch, and the quick fill by it: both
        // fill with it.
        CanvasColorButton(
          key: const ValueKey("vectorPencilFill"),
          label: "Fill",
          color: controller.vectorPencilFill,
          onChanged: (c) => controller.vectorPencilFill = c,
        ),
        CanvasIconButton(
          key: const ValueKey("vectorQuickFill"),
          icon: Icons.format_color_fill,
          tooltip: "Quick fill",
          active: controller.vectorQuickFill,
          onPressed: () =>
              controller.vectorQuickFill = !controller.vectorQuickFill,
        ),
        if (controller.vectorQuickFill)
          CanvasNumberField(
            key: const ValueKey("vectorFillGap"),
            label: "Gap",
            value: controller.vectorFillGap,
            min: 0,
            max: 50,
            decimals: 0,
            width: 48,
            onChanged: (v) => controller.vectorFillGap = v,
          ),
        CanvasNumberField(
          key: const ValueKey("vectorBrushWidth"),
          label: "Size",
          value: brush.size,
          min: 0.5,
          max: 400,
          decimals: 1,
          width: 56,
          onChanged: (v) => controller.vectorBrush = brush.copyWith(size: v),
        ),
        slider("vectorBrushOpacity", "Opacity", brush.opacity,
            (v) => brush.copyWith(opacity: v)),
        slider("vectorBrushSmoothing", "Steady", brush.smoothing,
            (v) => brush.copyWith(smoothing: v)),
        CanvasIconButton(
          key: const ValueKey("vectorMirrorAcross"),
          icon: Icons.swap_horiz,
          tooltip: "Vertical mirror",
          active: controller.vectorMirrorAcross,
          onPressed: () =>
              controller.vectorMirrorAcross = !controller.vectorMirrorAcross,
        ),
        CanvasIconButton(
          key: const ValueKey("vectorMirrorDown"),
          icon: Icons.swap_vert,
          tooltip: "Horizontal mirror",
          active: controller.vectorMirrorDown,
          onPressed: () =>
              controller.vectorMirrorDown = !controller.vectorMirrorDown,
        ),
        const _PenMeter(key: ValueKey("vectorPenMeter")),
        CanvasIconButton(
          key: const ValueKey("vectorPencilPoints"),
          icon: Icons.scatter_plot_outlined,
          tooltip:
              controller.vectorPencilPoints ? "Hide points" : "Show points",
          active: controller.vectorPencilPoints,
          onPressed: () =>
              controller.vectorPencilPoints = !controller.vectorPencilPoints,
        ),
        CanvasTextField(
          key: const ValueKey("vectorBrushName"),
          label: "Name",
          value: brush.name,
          width: 110,
          onChanged: (v) => controller.vectorBrush = brush.copyWith(name: v),
        ),
        CanvasIconButton(
          key: const ValueKey("vectorBrushSave"),
          icon: Icons.bookmark_add_outlined,
          tooltip: mine != null ? "Save changes" : "Save brush",
          onPressed: brush.name.trim().isEmpty
              ? null
              : () async {
                  var name = brush.name.trim();
                  // A built-in brush's name belongs to it.
                  if (builtInBrushes.any((b) => b.name == name)) {
                    name = "$name (mine)";
                  }
                  if (mine != null) await store.remove(mine.$1);
                  await store.save(name, brush.copyWith(name: name).toJson());
                  controller.vectorBrush = brush.copyWith(name: name);
                },
        ),
        if (mine != null)
          CanvasIconButton(
            key: const ValueKey("vectorBrushDelete"),
            icon: Icons.delete_outline,
            tooltip: "Delete brush",
            onPressed: () async {
              await store.remove(mine.$1);
              controller.vectorBrush = builtInBrushes.first;
            },
          ),
      ]);
    },
  );
}

/// _toolMore is the held tool's settings beyond its row: for the pencil,
/// what shapes its line and what the pen's buttons do.
List<Widget> _toolMore(CanvasController controller) {
  if (controller.vectorTool != VectorTool.pencil) return const [];
  var brush = controller.vectorBrush;
  Widget slider(String key, String label, double value,
          VectorBrush Function(double) set,
          {double min = 0, double max = 1}) =>
      CanvasSlider(
        key: ValueKey(key),
        label: label,
        value: value.clamp(min, max),
        min: min,
        max: max,
        width: 80,
        onChanged: (v) => controller.vectorBrush = set(v),
      );
  return [
    CanvasMoreGroup(
      key: const ValueKey("vectorBrushMore"),
      label: "Brush shape",
      remember: "vectorBrushMore",
      tooltip: "Brush shape",
      rule: false,
      row: [
        CanvasToggle(
          key: const ValueKey("vectorBrushPressure"),
          label: "Pressure",
          value: brush.pressure,
          onChanged: (v) =>
              controller.vectorBrush = brush.copyWith(pressure: v),
        ),
        if (brush.pressure) ...[
          slider("vectorBrushThinnest", "Lightest", brush.thinnest,
              (v) => brush.copyWith(thinnest: v)),
          slider("vectorBrushCurve", "Firmness", brush.curve,
              (v) => brush.copyWith(curve: v),
              min: 0.3, max: 3),
        ],
      ],
      more: [
        slider("vectorBrushTaperIn", "Taper in", brush.taperIn,
            (v) => brush.copyWith(taperIn: v),
            max: 0.5),
        slider("vectorBrushTaperOut", "Taper out", brush.taperOut,
            (v) => brush.copyWith(taperOut: v),
            max: 0.5),
        slider("vectorBrushTilt", "Tilt", brush.tilt,
            (v) => brush.copyWith(tilt: v),
            max: 2),
        slider(
            "vectorBrushNib", "Nib", brush.nib, (v) => brush.copyWith(nib: v)),
        if (brush.nib > 0)
          CanvasNumberField(
            key: const ValueKey("vectorBrushNibAngle"),
            label: "Nib angle",
            value: brush.nibAngle,
            min: -180,
            max: 180,
            decimals: 0,
            width: 56,
            onChanged: (v) =>
                controller.vectorBrush = brush.copyWith(nibAngle: v),
          ),
        if (brush.fill)
          CanvasToggle(
            key: const ValueKey("vectorBrushLine"),
            label: "Line",
            value: brush.line,
            onChanged: (v) => controller.vectorBrush = brush.copyWith(line: v),
          ),
        CanvasToggle(
          key: const ValueKey("vectorBrushFlat"),
          label: "Flat ends",
          value: brush.flat,
          onChanged: (v) => controller.vectorBrush = brush.copyWith(flat: v),
        ),
        const CanvasHint("Pressure makes the line thicker the harder the pen "
            "presses -- or, with a mouse or where the pen's pressure does "
            "not reach the app, the slower it moves. Lightest is how thin "
            "the lightest touch goes; Firmness how hard a press it takes to "
            "go wide. Tapers swell the start and fade the end. Tilt widens "
            "the line as the pen leans over, for shading. Nib makes it a "
            "broad nib, thin along its angle and wide across it."),
      ],
    ),
    CanvasMoreGroup(
      key: const ValueKey("vectorPenButtons"),
      label: "Pen buttons",
      remember: "vectorPenButtons",
      tooltip: "Pen buttons",
      rule: false,
      row: const [],
      more: [
        for (var (i, label) in const [
          (0, "Button 1"),
          (1, "Button 2"),
          (2, "Button 3"),
        ])
          CanvasDropdown<StylusAction>(
            key: ValueKey("vectorStylus-$i"),
            label: label,
            value: controller.stylusButtons[i],
            width: 120,
            options: [for (var a in StylusAction.values) (a, a.label)],
            onChanged: (a) => controller.setStylusButton(i, a),
          ),
        CanvasToggle(
          key: const ValueKey("vectorReadTablet"),
          label: "Read the tablet",
          value: TabletInput.instance.reading,
          onChanged: (v) {
            TabletInput.instance.reading = v;
            // The reader is not the controller's, so nothing else redraws the
            // switch: setting the brush to itself does.
            controller.vectorBrush = controller.vectorBrush;
          },
        ),
        CanvasDropdown<StylusAction>(
          key: const ValueKey("vectorStylusEraser"),
          label: "Other end",
          value: controller.stylusEraser,
          width: 120,
          options: [for (var a in StylusAction.values) (a, a.label)],
          onChanged: (a) => controller.stylusEraser = a,
        ),
        const CanvasHint("A tablet's driver acts on the pen's buttons itself "
            "unless it is told to send them on as clicks. In Wacom Center, "
            "give Bison Relay settings of its own and set the pen's buttons "
            "to Right click (Button 1), Middle click (Button 2) and 4th "
            "click (Button 3); other apps keep theirs. Or hold a key as the "
            "pen touches: Shift for Button 1, Option for Button 2, Control "
            "for Button 3 -- the way on a pen display whose buttons are its "
            "own, such as a MovinkPad, whose sidebar has these keys. The "
            "other end is the eraser end, on a pen that has one."),
      ],
    ),
  ];
}

String _capName(StrokeCap c) => switch (c) {
      StrokeCap.butt => "Flat",
      StrokeCap.round => "Round",
      StrokeCap.square => "Square",
    };

String _joinName(StrokeJoin j) => switch (j) {
      StrokeJoin.miter => "Sharp",
      StrokeJoin.round => "Round",
      StrokeJoin.bevel => "Cut",
    };

/// _toolHint is how [tool] is used, shown where the reader is looking.
String _toolHint(VectorTool tool) => switch (tool) {
      VectorTool.select => "Click a shape to pick it. Drag across the drawing "
          "-- or in from outside it -- to pick the points in a box. Click a "
          "point to pick it and show its handles; Shift and a click picks "
          "several, and dragging one of them, or the box round them, moves "
          "them all. Hold Alt to move one handle on its own. Double-click a "
          "point to make it a corner or smooth, and double-click a shape's "
          "outline to add a point there. Delete takes out the points picked. "
          "Escape, or a click outside the drawing, finishes. With points "
          "picked, the row below sets how their handles move: free, aligned "
          "or mirrored; what dragging one may change; and snapping.",
      VectorTool.pen => "Click to put points down, dragging to pull a curve "
          "out of each. Points and handles are taken hold of and moved as "
          "with picking -- and the next point put down joins on from the "
          "point taken: from the end of a line the line goes on, from the "
          "middle a new line branches off, joined there, and moved, the "
          "joint moves as one point. Click the first point to close the "
          "shape. Double-click, Return or Escape finishes the line, ready "
          "to start another; Escape again puts the pen away.",
      VectorTool.scale => "Drag right or up to make the line thicker, left "
          "or down to make it thinner. Click a point to pick it -- Shift and "
          "a click picks several -- and a drag, or Thickness, changes those "
          "points alone; click off the points to let them go. With nothing "
          "picked, drag across a line to thicken or thin every point the "
          "drag passes near. The points are hidden while you drag.",
      VectorTool.shadow => "Paint shadow over a shape: in its own colour, "
          "deeper and a little cooler -- over an orange sleeve, a darker "
          "orange -- with a hard edge, as cel shading has. With shapes picked, "
          "only on those, however far over their edges the brush goes. Size "
          "and softness are the tint brush's.",
      VectorTool.highlight => "Paint light over a shape: in its own colour, "
          "lighter and a little warmer -- where the light catches hair, a "
          "cheek, a fold. With shapes picked, only on those. Size and softness "
          "are the tint brush's.",
      VectorTool.tint => "Paint over the drawing to tint it. The tint shows "
          "only where the drawing is: on its lines, in its fills, or both -- "
          "Tint line and Tint fill. A soft brush blends into what is under "
          "it; a gradient from the colour button is laid across each stroke. "
          "Hold Alt to rub tint off.",
      VectorTool.boolean => "Click shapes to pick them -- click again to "
          "unpick -- then press an operator: Unite makes one shape round "
          "them all; Subtract cuts the others out of the lowest, which is "
          "how a hole is made; Intersect keeps only where they overlap; "
          "Exclude keeps where they do not. The result takes the lowest "
          "shape's colours. The shapes keep their own points, to edit with "
          "the other tools, and Separate makes them shapes of their own "
          "again.",
      VectorTool.align => "Lines up what the last select tool picked -- "
          "points with Select points, shapes with Select shapes: to the "
          "left, middle or right of the box round them, its top, middle or "
          "bottom, or spread out evenly across or down.",
      VectorTool.shapes => "Pick a shape and drag it out where you want it, "
          "the size you want it. Shift keeps a box square and a line to "
          "steps of forty-five degrees; Option draws out from the middle. A "
          "click puts one down at a standard size. Every shape is points "
          "and handles, to edit like anything else.",
      VectorTool.selectShapes => "Click a shape -- or a piece of one cut "
          "with the knife -- to pick it, Shift-click to pick more. Drag it "
          "to move it, a handle of its box to size it, and the round handle "
          "above to turn it. The align tool lines up the shapes picked here.",
      VectorTool.text => "Click to start text and type it on the drawing; "
          "click text to type into it again. It stays text -- its font and "
          "size can be changed -- until its points are edited with another "
          "tool, when it becomes a shape like any other.",
      VectorTool.bones => "Bones move a character's parts without drawing them again. In Rig, tap where a "
          "joint goes, then the next: each pair makes a bone, hanging from the one before; tap a bone's end "
          "to branch from it. Pick a bone and tap shapes to tie them to it, or tie each shape to its "
          "nearest. In Pose, drag a bone to turn it, drag a hand or foot to reach and the joint above "
          "bends, drag the first bone to move it all -- a pinned foot stays down. A sprite's frame posed "
          "makes its next frame.",
      VectorTool.knife => "Draw a line through a shape to cut it: each "
          "piece stays part of the one shape, so it animates as one, and "
          "can be picked with a click and moved on its own. With a shape "
          "picked, only that shape is cut.",
      VectorTool.eraser => "Rub out what the eraser goes over -- the lines, "
          "the fills, or both -- soft-edged if you like; or set Erase to "
          "Whole lines to take out every line and shape it touches. Undo "
          "rub-outs takes every rub-out back, leaving what was rubbed out "
          "whole again.",
      VectorTool.pencil => "Draw freehand: each stroke is a line of its own, "
          "thick and thin as the brush and the pen say, to edit like any "
          "other. Pick a brush -- or make one: change it, name it, and keep "
          "it with the bookmark. The pen's buttons do what Pen buttons sets.",
      VectorTool.corner => "Click a point between two others to round its "
          "corner -- or cut it, with Corner set to Cut -- as far back along "
          "each side as Size says. Drag out from the point as you press to "
          "set how far by eye. Elsewhere a click picks, as the select tool "
          "does.",
    };

/// _shapeGroup is how the picked shape, or all with none picked, is
/// painted; ends and corners only where they change something.
Widget _shapeGroup(
    VectorElement e,
    List<VectorShape> shapes,
    int picked,
    bool one,
    VectorShape shown,
    void Function(VectorShape Function(VectorShape), {bool live}) change,
    VoidCallback commit,
    {Set<VectorPick> points = const {},
    void Function(Set<VectorPick>, VectorNode Function(VectorNode))?
        onPoints}) {
  var considered = one ? [shapes[picked]] : shapes;
  var lined = considered.any((s) => s.stroke != null);
  var open = considered.any((s) => s.paths.any((p) => !p.closed));

  // With points picked, their own end and corner: open line ends among them
  // take an end, the rest a corner. Each can revert to the shape's.
  var ends = <VectorPick>{}, corners = <VectorPick>{};
  for (var pick in points) {
    if (pick.shape >= shapes.length) continue;
    var runs = shapes[pick.shape].paths;
    if (pick.path >= runs.length) continue;
    var run = runs[pick.path];
    if (pick.node >= run.nodes.length) continue;
    var atEnd =
        !run.closed && (pick.node == 0 || pick.node == run.nodes.length - 1);
    (atEnd ? ends : corners).add(pick);
  }
  VectorNode? nodeOf(VectorPick p) =>
      shapes[p.shape].paths[p.path].nodes[p.node];
  var pointLined = points
      .any((p) => p.shape < shapes.length && shapes[p.shape].stroke != null);
  var mine = points.isNotEmpty && onPoints != null;
  var several = points.length > 1;
  var layer = groupStarts(e).indexOf(groupOf(e, picked)) + 1;
  return CanvasMoreGroup(
    key: const ValueKey("vectorShapeGroup"),
    label: one ? "Colour · shape $layer" : "Colour · every shape",
    remember: "vectorShapeMore",
    tooltip: "Ends & corners",
    rule: false,
    // A row per paint: its colour and what goes with it, and a button to
    // remove or add it.
    row: [
      if (shown.fill != null) ...[
        CanvasColorButton(
          key: const ValueKey("vectorFill"),
          label: "Fill",
          color: shown.fill!,
          gradient: shown.fillFade,
          onChanged: (c) => change((s) => s.copyWith(fill: c)),
          onGradientChanged: (g) => change((s) =>
              g == null ? s.copyWith(flatFill: true) : s.copyWith(fillFade: g)),
        ),
        CanvasIconButton(
          key: const ValueKey("vectorFillOn"),
          icon: Icons.format_color_reset_outlined,
          tooltip: "No fill",
          onPressed: () => change((s) => s.copyWith(clearFill: true)),
        ),
      ] else
        CanvasTextButton(
          key: const ValueKey("vectorFillOn"),
          icon: Icons.format_color_fill,
          label: "Add fill",
          onPressed: () => change(
              (s) => s.copyWith(fill: s.fill ?? const Color(0xFF888888))),
        ),
      const CanvasLineBreak(),
      if (shown.stroke != null) ...[
        CanvasColorButton(
          key: const ValueKey("vectorStroke"),
          label: "Line",
          color: shown.stroke!,
          gradient: shown.strokeFade,
          onChanged: (c) => change((s) => s.copyWith(stroke: c)),
          onGradientChanged: (g) => change((s) => g == null
              ? s.copyWith(flatStroke: true)
              : s.copyWith(strokeFade: g)),
        ),
        CanvasNumberField(
          key: const ValueKey("vectorStrokeWidth"),
          label: "Width",
          value: shown.strokeWidth,
          min: 0,
          max: 500,
          decimals: 1,
          width: 56,
          onChanged: (v) =>
              change((s) => s.copyWith(strokeWidth: v), live: true),
          onCommit: commit,
        ),
        CanvasIconButton(
          key: const ValueKey("vectorStrokeOn"),
          icon: Icons.format_color_reset_outlined,
          tooltip: "No line",
          onPressed: () => change((s) => s.copyWith(clearStroke: true)),
        ),
      ] else
        CanvasTextButton(
          key: const ValueKey("vectorStrokeOn"),
          icon: Icons.border_color_outlined,
          label: "Add line",
          onPressed: () => change((s) => s.copyWith(
              stroke: s.stroke ?? const Color(0xFF000000),
              strokeWidth: s.strokeWidth > 0 ? s.strokeWidth : 1)),
        ),
    ],
    more: [
      if (mine && pointLined && ends.isNotEmpty)
        CanvasDropdown<StrokeCap?>(
          key: const ValueKey("vectorPointCap"),
          label: several ? "Points' line end" : "Point's line end",
          value: nodeOf(ends.first)?.cap,
          width: 96,
          options: [
            (null, "As shape (${_capName(shown.cap)})"),
            (StrokeCap.butt, "Flat"),
            (StrokeCap.round, "Round"),
            (StrokeCap.square, "Square"),
          ],
          onChanged: (v) => onPoints(
              ends,
              (n) =>
                  v == null ? n.copyWith(clearCap: true) : n.copyWith(cap: v)),
        ),
      if (mine && pointLined && corners.isNotEmpty)
        CanvasDropdown<StrokeJoin?>(
          key: const ValueKey("vectorPointJoin"),
          label: several ? "Points' line corner" : "Point's line corner",
          value: nodeOf(corners.first)?.join,
          width: 96,
          options: [
            (null, "As shape (${_joinName(shown.join)})"),
            (StrokeJoin.miter, "Sharp"),
            (StrokeJoin.round, "Round"),
            (StrokeJoin.bevel, "Cut"),
          ],
          onChanged: (v) => onPoints(
              corners,
              (n) => v == null
                  ? n.copyWith(clearJoin: true)
                  : n.copyWith(join: v)),
        ),
      if (lined && open)
        CanvasDropdown<StrokeCap>(
          key: const ValueKey("vectorCap"),
          label: "Line ends",
          value: shown.cap,
          width: 80,
          options: const [
            (StrokeCap.butt, "Flat"),
            (StrokeCap.round, "Round"),
            (StrokeCap.square, "Square"),
          ],
          onChanged: (v) => change((s) => s.copyWith(cap: v)),
        ),
      if (lined)
        CanvasDropdown<StrokeJoin>(
          key: const ValueKey("vectorJoin"),
          label: "Line corners",
          value: shown.join,
          width: 80,
          options: const [
            (StrokeJoin.miter, "Sharp"),
            (StrokeJoin.round, "Round"),
            (StrokeJoin.bevel, "Cut"),
          ],
          onChanged: (v) => change((s) => s.copyWith(join: v)),
        ),
      if (lined && open) ...[
        for (var (start, key, label) in const [
          (true, "vectorHeadStart", "Start"),
          (false, "vectorHeadEnd", "End"),
        ])
          CanvasDropdown<VectorHead>(
            key: ValueKey(key),
            label: label,
            value: start ? shown.headStart : shown.headEnd,
            width: 80,
            options: [for (var h in VectorHead.values) (h, h.label)],
            onChanged: (v) => change((s) =>
                start ? s.copyWith(headStart: v) : s.copyWith(headEnd: v)),
          ),
        if (shown.headStart != VectorHead.none ||
            shown.headEnd != VectorHead.none)
          CanvasNumberField(
            key: const ValueKey("vectorHeadSize"),
            label: "Head size",
            value: shown.headSize,
            min: 1,
            max: 20,
            decimals: 1,
            width: 56,
            onChanged: (v) =>
                change((s) => s.copyWith(headSize: v), live: true),
            onCommit: commit,
          ),
      ],
      if (lined)
        CanvasDropdown<int>(
          key: const ValueKey("vectorDash"),
          label: "Dashes",
          value: _dashKind(shown),
          width: 80,
          options: const [
            (0, "None"),
            (1, "Dashed"),
            (2, "Long"),
            (3, "Dotted"),
          ],
          onChanged: (v) => change((s) {
            var w = math.max(1.0, s.strokeWidth);
            return switch (v) {
              1 => s.copyWith(dash: [w * 3, w * 2]),
              2 => s.copyWith(dash: [w * 6, w * 3]),
              3 => s.copyWith(dash: [w * 0.01, w * 2], cap: StrokeCap.round),
              _ => s.copyWith(clearDash: true),
            };
          }),
        ),
      if (lined)
        CanvasHint([
          if (mine && pointLined)
            "With points picked, the point's own end or corner: the shape's "
                "below say how every other point ends and turns. A point "
                "that is smooth has no corner to show.",
          if (lined && open)
            "Line ends is how an open line finishes: cut square at the "
                "point, rounded, or squared off past it.",
          if (lined)
            "Line corners is how the line turns where it bends sharply: a "
                "point, a curve, or cut off.",
        ].join(" ")),
    ],
  );
}

/// _PenMeter shows what the pen reports: pressure as a bar and number, and
/// tilt, or that no pen reading arrives (a mouse, or an unheard tablet).
class _PenMeter extends StatefulWidget {
  const _PenMeter({super.key});

  @override
  State<_PenMeter> createState() => _PenMeterState();
}

class _PenMeterState extends State<_PenMeter> {
  late final Timer _tick;
  Object? _shown;

  @override
  void initState() {
    super.initState();
    // A tenth of a second follows a press, far below the pen's rate; rebuilt
    // only on change, so an open panel does not redraw for an idle pen.
    _tick = Timer.periodic(const Duration(milliseconds: 100), (_) {
      var t = TabletInput.instance;
      var now = (t.fresh, t.heard, t.eraser, t.buttons,
          (t.pressure * 100).round(), (t.tilt * 180 / math.pi).round());
      if (now == _shown) return;
      _shown = now;
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    var tablet = TabletInput.instance;
    var theme = Theme.of(context);
    var live = tablet.fresh;
    var heard = tablet.heard;
    var held = [
      for (var (bit, n) in const [(2, 1), (4, 2), (8, 3)])
        if (tablet.buttons & bit != 0) n,
    ];
    var label = live
        ? "Pen \u2013 pressure ${(tablet.pressure * 100).round()}%, "
            "tilt ${(tablet.tilt * 180 / math.pi).round()}\u00b0"
            "${held.isEmpty ? "" : ", button ${held.join("+")}"}"
        : heard
            ? (tablet.eraser ? "Pen \u2013 eraser end" : "Pen \u2013 lifted")
            : "No pen pressure yet";
    return Tooltip(
      message: "Pen pressure",
      child: SizedBox(
        width: 150,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: theme.textTheme.bodySmall, overflow: TextOverflow.fade),
            const SizedBox(height: 3),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: live ? tablet.pressure : 0,
                minHeight: 4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// _textSettings is the text tool's row: type and colour of the text being
/// typed or picked, and of new text.
List<Widget> _textSettings(VectorElement e, CanvasController controller) {
  // In page units as drawn, as the controller sets it.
  var px = controller.vectorSpaceOf(e).unitsPer;
  var t = controller.typedText;
  var style = t == null
      ? controller.vectorTextStyle
      : t.copyWith(size: t.size / (px == 0 ? 1 : px));
  void set(VectorText s) => controller.setVectorTextStyle(s);
  return [
    CanvasDropdown<String>(
      key: const ValueKey("vectorTextFont"),
      label: "Font",
      value: style.family,
      width: 130,
      options: [for (var f in canvasFonts) (f, f)],
      onChanged: (f) => set(style.copyWith(family: f)),
    ),
    CanvasDropdown<int>(
      key: const ValueKey("vectorTextWeight"),
      label: "Weight",
      value: style.weight,
      width: 104,
      options: const [
        (100, "Thin"),
        (200, "Extra light"),
        (300, "Light"),
        (400, "Regular"),
        (500, "Medium"),
        (600, "Semibold"),
        (700, "Bold"),
        (800, "Extra bold"),
        (900, "Black"),
      ],
      onChanged: (w) => set(style.copyWith(weight: w)),
    ),
    CanvasIconButton(
      key: const ValueKey("vectorTextItalic"),
      icon: Icons.format_italic,
      tooltip: "Italic",
      active: style.italic,
      onPressed: () => set(style.copyWith(italic: !style.italic)),
    ),
    CanvasNumberField(
      key: const ValueKey("vectorTextSize"),
      label: "Size",
      value: style.size,
      min: 1,
      max: 2000,
      decimals: 0,
      width: 52,
      onChanged: (v) => set(style.copyWith(size: v)),
    ),
    CanvasNumberField(
      key: const ValueKey("vectorTextSpacing"),
      label: "Spacing",
      value: style.spacing * 100,
      min: -50,
      max: 200,
      decimals: 0,
      width: 52,
      suffix: "%",
      onChanged: (v) => set(style.copyWith(spacing: v / 100)),
    ),
    CanvasNumberField(
      key: const ValueKey("vectorTextLeading"),
      label: "Line",
      value: style.leading,
      min: 0.5,
      max: 4,
      decimals: 2,
      width: 52,
      onChanged: (v) => set(style.copyWith(leading: v)),
    ),
    for (var (a, icon) in const [
      (VectorTextAlign.left, Icons.format_align_left),
      (VectorTextAlign.centre, Icons.format_align_center),
      (VectorTextAlign.right, Icons.format_align_right),
    ])
      CanvasIconButton(
        key: ValueKey("vectorTextAlign-${a.name}"),
        icon: icon,
        tooltip: a.label,
        active: style.align == a,
        onPressed: () => set(style.copyWith(align: a)),
      ),
    CanvasColorButton(
      key: const ValueKey("vectorTextColour"),
      label: "Colour",
      // The text's own, where text is being typed or picked.
      color: (() {
            var i = controller.vectorTyping >= 0
                ? controller.vectorTyping
                : controller.vectorShape;
            var shapes = e.shapes ?? const <VectorShape>[];
            return t != null && i >= 0 && i < shapes.length
                ? shapes[i].fill
                : null;
          })() ??
          controller.vectorTextColour,
      onChanged: (c) => controller.vectorTextColour = c,
    ),
  ];
}

/// _dashKind is which of the Dashes choices [s]'s dashes are: 0 none, 1
/// dashed, 2 long, 3 dotted.
int _dashKind(VectorShape s) {
  var d = s.dash;
  if (d == null || d.length < 2) return 0;
  if (d[0] < 0.1 * d[1]) return 3;
  return d[0] / math.max(1e-6, s.strokeWidth) > 4.5 ? 2 : 1;
}

/// _shapeExtras is the picked shape's words, its repeat and its data: what
/// a diagram asks of a shape beyond its colours.
Widget _shapeExtras(
    CanvasController controller,
    VectorShape shown,
    void Function(VectorShape Function(VectorShape), {bool live}) change,
    VoidCallback commit) {
  var label = shown.label;
  var repeat = shown.repeat;
  var bind = shown.bind;
  var sheets = controller.document.sheets;
  // Words start across the top of the shape, as wide as it.
  VectorLabel fresh(VectorShape s) {
    var box = s.path.getBounds();
    return box.isEmpty && box.width == 0
        ? const VectorLabel()
        : VectorLabel(at: box.topLeft, width: math.max(40, box.width));
  }

  VectorShape bound(VectorShape s, VectorBind b) =>
      s.copyWith(bind: b.withValue(boundValue(controller.document.sheets, b)));
  return CanvasMoreGroup(
    key: const ValueKey("vectorShapeExtras"),
    label: "Words · repeat · data",
    remember: "vectorShapeExtrasMore",
    tooltip: "Repeat & data",
    rule: false,
    row: [
      CanvasTextField(
        key: const ValueKey("vectorLabelText"),
        label: "Words",
        value: label?.text ?? "",
        hint: "Words on the shape",
        onChanged: (v) => change(
            (s) => v.isEmpty
                ? s.copyWith(clearLabel: true)
                : s.copyWith(label: (s.label ?? fresh(s)).copyWith(text: v)),
            live: true),
        onCommit: commit,
      ),
      if (label != null) ...[
        CanvasNumberField(
          key: const ValueKey("vectorLabelSize"),
          label: "Size",
          value: label.size,
          min: 4,
          max: 400,
          width: 56,
          onChanged: (v) => change(
              (s) => s.copyWith(label: s.label?.copyWith(size: v)),
              live: true),
          onCommit: commit,
        ),
        CanvasColorButton(
          key: const ValueKey("vectorLabelColour"),
          label: "Colour",
          color: label.color ?? shown.fill ?? const Color(0xFFFFFFFF),
          onChanged: (c) =>
              change((s) => s.copyWith(label: s.label?.copyWith(color: c))),
        ),
        CanvasDropdown<TextAlign>(
          key: const ValueKey("vectorLabelAlign"),
          label: "Align",
          value: label.align,
          width: 72,
          options: const [
            (TextAlign.left, "Left"),
            (TextAlign.center, "Centre"),
            (TextAlign.right, "Right"),
          ],
          onChanged: (v) =>
              change((s) => s.copyWith(label: s.label?.copyWith(align: v))),
        ),
      ],
    ],
    more: [
      CanvasNumberField(
        key: const ValueKey("vectorRepeatCount"),
        label: "Copies",
        value: (repeat?.count ?? 1).toDouble(),
        min: 1,
        max: VectorRepeat.maxCount.toDouble(),
        width: 56,
        onChanged: (v) => change((s) {
          var n = v.round();
          if (n <= 1) return s.copyWith(clearRepeat: true);
          var r = s.repeat;
          var w = s.path.getBounds().width;
          return s.copyWith(
              repeat: VectorRepeat(
                  count: n,
                  columns: r?.columns ?? n,
                  step: r?.step ?? Offset(w * 1.2, 0),
                  rowStep: r?.rowStep ?? s.path.getBounds().height * 1.2,
                  colours: r?.colours ?? const [],
                  each: r?.each));
        }, live: true),
        onCommit: commit,
      ),
      if (repeat != null)
        for (var (key, name, get, set) in <(
          String,
          String,
          double,
          VectorRepeat Function(VectorRepeat, double)
        )>[
          (
            "vectorRepeatCols",
            "Across",
            repeat.columns.toDouble(),
            (r, v) => VectorRepeat(
                count: r.count,
                columns: v.round().clamp(1, r.count),
                step: r.step,
                rowStep: r.rowStep,
                colours: r.colours,
                each: r.each)
          ),
          (
            "vectorRepeatStep",
            "Apart",
            repeat.step.dx,
            (r, v) => VectorRepeat(
                count: r.count,
                columns: r.columns,
                step: Offset(v, r.step.dy),
                rowStep: r.rowStep,
                colours: r.colours,
                each: r.each)
          ),
          (
            "vectorRepeatRow",
            "Row apart",
            repeat.rowStep,
            (r, v) => VectorRepeat(
                count: r.count,
                columns: r.columns,
                step: r.step,
                rowStep: v,
                colours: r.colours,
                each: r.each)
          ),
          (
            "vectorRepeatEach",
            "Frames each",
            (repeat.each ?? 0).toDouble(),
            (r, v) => VectorRepeat(
                count: r.count,
                columns: r.columns,
                step: r.step,
                rowStep: r.rowStep,
                colours: r.colours,
                each: v < 1 ? null : v.round())
          ),
        ])
          CanvasNumberField(
            key: ValueKey(key),
            label: name,
            value: get,
            min: key == "vectorRepeatCols"
                ? 1
                : (key == "vectorRepeatEach" ? 0 : -5000),
            max: 5000,
            width: 56,
            onChanged: (v) => change(
                (s) => s.repeat == null
                    ? s
                    : s.copyWith(repeat: set(s.repeat!, v)),
                live: true),
            onCommit: commit,
          ),
      if (sheets.isNotEmpty) ...[
        CanvasDropdown<String>(
          key: const ValueKey("vectorBindSheet"),
          label: "Size from",
          value: bind?.sheet ?? "",
          width: 110,
          options: [
            ("", "Its own"),
            for (var sh in sheets) (sh.id, sh.name.isEmpty ? sh.id : sh.name),
          ],
          onChanged: (v) => change((s) => v.isEmpty
              ? s.copyWith(clearBind: true)
              : bound(
                  s,
                  VectorBind(
                      sheet: v,
                      cell: s.bind?.cell ?? "B2",
                      max: s.bind?.max ?? 100,
                      vertical: s.bind?.vertical ?? false))),
        ),
        if (bind != null) ...[
          CanvasTextField(
            key: const ValueKey("vectorBindCell"),
            label: "Cell",
            value: bind.cell,
            width: 56,
            grow: false,
            onChanged: (v) => change(
                (s) => s.bind == null
                    ? s
                    : bound(
                        s,
                        VectorBind(
                            sheet: s.bind!.sheet,
                            cell: v,
                            max: s.bind!.max,
                            vertical: s.bind!.vertical)),
                live: true),
            onCommit: commit,
          ),
          CanvasNumberField(
            key: const ValueKey("vectorBindMax"),
            label: "Full at",
            value: bind.max,
            min: 0,
            max: 1e9,
            decimals: 2,
            width: 72,
            onChanged: (v) => change(
                (s) => s.bind == null
                    ? s
                    : bound(
                        s,
                        VectorBind(
                            sheet: s.bind!.sheet,
                            cell: s.bind!.cell,
                            max: v,
                            vertical: s.bind!.vertical)),
                live: true),
            onCommit: commit,
          ),
          CanvasDropdown<bool>(
            key: const ValueKey("vectorBindAxis"),
            label: "Grows",
            value: bind.vertical,
            width: 80,
            options: const [(false, "Across"), (true, "Up")],
            onChanged: (v) => change((s) => s.bind == null
                ? s
                : bound(
                    s,
                    VectorBind(
                        sheet: s.bind!.sheet,
                        cell: s.bind!.cell,
                        max: s.bind!.max,
                        vertical: v))),
          ),
        ],
      ],
      const CanvasHint("Words are set in a font on the shape and scale with the "
          "drawing. Copies repeats the shape in rows (Across to a row), each "
          "coming in after the one before. Size from stretches the shape by "
          "a sheet's cell: the cell's number over Full at, from its left edge "
          "or its foot."),
    ],
  );
}
