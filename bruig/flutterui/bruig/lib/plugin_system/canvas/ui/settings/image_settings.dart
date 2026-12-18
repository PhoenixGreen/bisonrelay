import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_layers.dart';
import 'package:bruig/plugin_system/canvas/model/elements/layer_space.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/image_sections.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/picking/recent_pictures.dart';
import 'package:bruig/plugin_system/canvas/ui/picking/image_picking.dart';
import 'package:bruig/components/text.dart';
import 'package:flutter/material.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_parts.dart';

// image_settings.dart is a picture's settings.

/// imageSettings is a picture's settings (see image_sections.dart); a
/// backdrop's picture, with no layers, box or arrival, keeps plain groups.
List<Widget> imageSettings(
    BuildContext context,
    CanvasController controller,
    ImageElement e,
    SettingsWrite write,
    VoidCallback begin,
    VoidCallback commit,
    {bool background = false}) {
  if (background) {
    return _pictureSettings(context, controller, e, write, begin, commit);
  }
  return imagePanel(context, controller, e, write, begin, commit);
}

/// _pictureSettings is a backdrop's picture: its own picture, with no
/// layers, box or arrival.
List<Widget> _pictureSettings(
    BuildContext context,
    CanvasController controller,
    ImageElement e,
    SettingsWrite write,
    VoidCallback begin,
    VoidCallback commit) {
  var look = e.baseLook;
  void writeLook(PictureLook next) => write(e.withBaseLook(next));
  void tone(PictureColours next) {
    begin();
    writeLook(look.copyWith(colours: next));
  }

  return [
    // No caption: the panel header already says "Picture settings".
    CanvasControlGroup(
        label: "Picture",
        hideCaption: true,
        // No rule: the picture and what is removed from it are one question.
        rule: false,
        children: [
          ...pictureSourceButtons(
              context,
              look,
              (id, size) => write(withPictureFile(e, baseLayerId, id, size)),
              begin,
              commit),
          CanvasDropdown<ImageFit>(
            label: "Fills its box",
            value: look.fit,
            width: 106,
            options: [for (var f in ImageFit.values) (f, f.label)],
            onChanged: (v) {
              begin();
              writeLook(look.copyWith(fit: v));
              commit();
            },
          ),
          CanvasNumberField(
            label: "Saturation",
            decimals: 2,
            width: 62,
            value: look.colours.saturation,
            min: 0,
            max: PictureColours.maxTone,
            onChanged: (v) => tone(look.colours.copyWith(saturation: v)),
            onCommit: commit,
          ),
          CanvasNumberField(
            label: "Brightness",
            decimals: 2,
            width: 62,
            value: look.colours.brightness,
            min: 0,
            max: PictureColours.maxTone,
            onChanged: (v) => tone(look.colours.copyWith(brightness: v)),
            onCommit: commit,
          ),
        ]),
    pictureRemovalGroup(controller, look, writeLook, begin, commit,
        layer: false),
    ...pictureLookGroups(look, writeLook, begin, commit,
        shown: look.hasImage,
        cropTo: (c) => write(withCrop(e, baseLayerId, c))),
  ];
}

/// pictureRemovalGroup keys out a flat colour or paper (logos, scans) from
/// [look], written back by [write]; a photo's subject is the mask's.
/// [layer]: methods only, as the brushes paint the base picture.
Widget pictureRemovalGroup(CanvasController controller, PictureLook look,
    ValueChanged<PictureLook> write, VoidCallback begin, VoidCallback commit,
    {required bool layer}) {
  var removal = look.removal;
  void remove(BackgroundRemoval next) => write(look.copyWith(removal: next));

  return CanvasControlGroup(
      label: "Logos and scans",
      help: "Take out a flat colour or the paper behind a drawing: A colour "
          "keys out one colour, Edges floods in from the sides, Brightness "
          "cuts at a level. A photograph's subject is the Mask tools' work.",
      rule: false,
      children: [
        // The brush before the method and outside its check: a fresh picture
        // has neither, and the brush does photographs no method can.
        if (!layer) ...[
          // Brushing is the mask tools' job on every layer (see
          // image_layer_settings.dart); this serves pictures painted with the
          // old brushes. A drawn stroke waits here until applied, so the
          // settings above can be tuned against it.
          if (controller.hasPendingStroke) ...[
            Padding(
              padding: const EdgeInsets.only(top: controlLabelHeight, right: 6),
              child: SizedBox(
                height: controlHeight,
                child: Center(
                  child: Txt.S(controller.pendingTeaches
                      ? "Mark drawn — adjust the brush, then keep it"
                      : "Stroke drawn — adjust the brush, then apply it"),
                ),
              ),
            ),
            CanvasIconButton(
              icon: Icons.check,
              tooltip: "Apply this stroke",
              active: true,
              onPressed: controller.applyStroke,
            ),
            CanvasIconButton(
              icon: Icons.close,
              tooltip: "Throw this stroke away",
              onPressed: controller.discardStroke,
            ),
          ],
          if (controller.retouch.on) ...[
            CanvasNumberField(
              label: "Brush",
              min: 0.005,
              max: 0.6,
              decimals: 3,
              width: 62,
              value: controller.brushSize,
              onChanged: (v) => controller.brushSize = v,
            ),
            // Only for brushes that mark the picture. A hint is a sample,
            // taken exactly where drawn.
            if (!controller.retouch.teaches) ...[
              CanvasNumberField(
                label: "Hardness",
                min: 0.05,
                max: 1,
                decimals: 2,
                width: 62,
                value: controller.brushHardness,
                onChanged: (v) => controller.brushHardness = v,
              ),
              // Not for putting back or cutting around: clinging finds a
              // background's edge by colour, and a subject is every colour.
              if (!controller.retouch.keeps && !controller.retouch.fills)
                CanvasNumberField(
                  label: "Cling",
                  min: 0,
                  max: 0.6,
                  decimals: 3,
                  width: 62,
                  value: controller.brushSnap,
                  onChanged: (v) => controller.brushSnap = v,
                ),
              // Which side goes, read when the stroke is applied, so it can be
              // flipped with a stroke held.
              if (controller.retouch.fills)
                CanvasIconButton(
                  icon: controller.cutInside
                      ? Icons.flip_to_back
                      : Icons.flip_to_front,
                  tooltip: controller.cutInside
                      ? "Taking what is inside the line — press to take what is "
                          "outside"
                      : "Taking what is outside the line — press to take what is "
                          "inside",
                  active: controller.cutInside,
                  onPressed: () => controller.cutInside = !controller.cutInside,
                ),
              // The magnet reads Cling off the picture, as nobody can read it
              // off a photograph (CanvasController.magnetiseCling).
              if (!controller.retouch.keeps &&
                  !controller.retouch.fills &&
                  controller.hasPendingStroke)
                CanvasIconButton(
                  icon: Icons.my_location,
                  tooltip: "Find the edge this stroke crossed and cling to it",
                  onPressed: () async {
                    var found = await controller.magnetiseCling();
                    if (!found) {
                      // A stroke wholly on the background has no edge; finding
                      // one would cut the background in half.
                      controller.brushSnap = 0;
                    }
                  },
                ),
            ],
          ],
          if (removal.strokes.isNotEmpty) ...[
            CanvasIconButton(
              icon: Icons.undo,
              tooltip: "Undo the last brush stroke",
              onPressed: () {
                begin();
                remove(removal.copyWith(
                    strokes: removal.strokes
                        .sublist(0, removal.strokes.length - 1)));
                commit();
              },
            ),
            CanvasIconButton(
              icon: Icons.layers_clear_outlined,
              tooltip: "Clear every brush stroke",
              onPressed: () {
                begin();
                remove(removal.copyWith(strokes: const []));
                commit();
              },
            ),
          ],
        ],
        CanvasDropdown<RemovalMode>(
          key: const ValueKey("removalMethod"),
          label: "Take out",
          width: 120,
          options: [
            (RemovalMode.none, "Off"),
            (RemovalMode.chromaKey, "A colour"),
            (RemovalMode.cornerFlood, "Edges"),
            (RemovalMode.luminance, "Brightness"),
            // Select subject does this better; kept for pictures already
            // using it.
            if (removal.mode == RemovalMode.learn) (RemovalMode.learn, "Marks"),
          ],
          value: removal.mode,
          onChanged: (v) {
            begin();
            remove(removal.copyWith(mode: v));
            commit();
          },
        ),
        if (removal.mode == RemovalMode.chromaKey)
          CanvasColorButton(
            label: "Key",
            color: removal.keyColor,
            allowAlpha: false,
            onChanged: (c) {
              begin();
              remove(removal.copyWith(keyColor: c));
              commit();
            },
          ),
        if (removal.mode == RemovalMode.luminance)
          CanvasNumberField(
            label: "Threshold",
            min: 0,
            max: 1,
            decimals: 2,
            width: 62,
            value: removal.threshold,
            onChanged: (v) {
              begin();
              remove(removal.copyWith(threshold: v));
            },
            onCommit: commit,
          ),
        // A method's settings only while one is chosen: hand work alone
        // reads no tolerance or softness.
        if (removal.mode != RemovalMode.none) ...[
          // Edge first: on a photograph it does the work, setting how sharp a
          // change ends the flood. Tolerance is the runaway guard.
          if (removal.mode == RemovalMode.cornerFlood)
            CanvasNumberField(
              label: "Edge",
              min: 0.005,
              max: 0.5,
              decimals: 3,
              width: 62,
              value: removal.edge,
              onChanged: (v) {
                begin();
                remove(removal.copyWith(edge: v));
              },
              onCommit: commit,
            ),
          // Every method but brightness, which cuts at a threshold.
          if (removal.mode != RemovalMode.luminance)
            CanvasNumberField(
              label: removal.mode == RemovalMode.cornerFlood
                  ? "Spread"
                  : "Tolerance",
              min: 0,
              decimals: 2,
              width: 62,
              value: removal.tolerance,
              max: 1,
              onChanged: (v) {
                begin();
                remove(removal.copyWith(tolerance: v));
              },
              onCommit: commit,
            ),
          CanvasNumberField(
            label: "Softness",
            min: 0,
            decimals: 2,
            width: 62,
            value: removal.softness,
            max: 0.3,
            onChanged: (v) {
              begin();
              remove(removal.copyWith(softness: v));
            },
            onCommit: commit,
          ),
          // Marks for the learning method: mark some background and some
          // subject; the numbers below only fine-tune.
          if (removal.mode == RemovalMode.learn) ...[
            CanvasIconButton(
              icon: Icons.format_paint_outlined,
              tooltip: controller.retouch == RetouchBrush.markBackground
                  ? "Stop marking background"
                  : "Mark some background — draw over a few parts that should "
                      "go",
              active: controller.retouch == RetouchBrush.markBackground,
              onPressed: () => controller.retouch =
                  controller.retouch == RetouchBrush.markBackground
                      ? RetouchBrush.off
                      : RetouchBrush.markBackground,
            ),
            CanvasIconButton(
              icon: Icons.person_outline,
              tooltip: controller.retouch == RetouchBrush.markSubject
                  ? "Stop marking the subject"
                  : "Mark the subject — draw over a few parts that should "
                      "stay",
              active: controller.retouch == RetouchBrush.markSubject,
              onPressed: () => controller.retouch =
                  controller.retouch == RetouchBrush.markSubject
                      ? RetouchBrush.off
                      : RetouchBrush.markSubject,
            ),
            if (removal.hints.isNotEmpty)
              CanvasIconButton(
                icon: Icons.layers_clear_outlined,
                tooltip: "Forget the marks and start again",
                onPressed: () {
                  begin();
                  remove(removal.copyWith(hints: const []));
                  commit();
                },
              ),
            Padding(
              padding: const EdgeInsets.only(top: controlLabelHeight, right: 6),
              child: SizedBox(
                height: controlHeight,
                child: Center(
                  child: Txt.S(removal.backgroundHints.isEmpty ||
                          removal.subjectHints.isEmpty
                      ? "Mark both, then it can compare them"
                      : "${removal.hints.length} marks"),
                ),
              ),
            ),
          ],
          CanvasToggle(
            label: "Invert",
            value: removal.invert,
            onChanged: (v) {
              begin();
              remove(removal.copyWith(invert: v));
              commit();
            },
          ),
        ],
      ]);
}

/// pictureSourceButtons put in, remove or resize [look]'s picture, from a
/// file or the store. [put] puts a picture in by its id ("" to take it
/// out), with its size where known, so the picture's place can take its
/// proportions (withPictureFile).
List<Widget> pictureSourceButtons(
    BuildContext context,
    PictureLook look,
    void Function(String assetId, Size? size) put,
    VoidCallback begin,
    VoidCallback commit) {
  void now(String id, Size? size) {
    begin();
    put(id, size);
    commit();
  }

  Future<void> use(String id) async => now(id, await pictureSize(id));

  return [
    // Somewhere to put a picture: without one the element does nothing.
    CanvasIconButton(
      icon: look.hasImage ? Icons.image_outlined : Icons.add_photo_alternate,
      tooltip: look.hasImage ? "Replace this picture" : "Add a picture",
      onPressed: () async {
        var id = await pickCanvasImage(context, vectors: false);
        if (id != null) await use(id);
      },
    ),
    // The store's pictures, to reuse one without finding the file again.
    CanvasIconButton(
      icon: Icons.photo_library_outlined,
      tooltip: "Use a picture you have already added",
      onPressed: () async {
        var id = await showRecentPictures(context);
        if (id != null) await use(id);
      },
    ),
    // The size controls again: on import they are offered only past half
    // a megabyte. The app's own width, quality and format controls.
    if (look.hasImage)
      CanvasIconButton(
        icon: Icons.compress,
        tooltip: "Change this picture's size and quality",
        onPressed: () async {
          var id = await compressCanvasPicture(context, look.assetId);
          if (id != null) await use(id);
        },
      ),
    if (look.hasImage)
      CanvasIconButton(
        icon: Icons.hide_image_outlined,
        tooltip: "Take the picture out",
        onPressed: () => now("", null),
      ),
  ];
}

/// grownForPadding gives [e] new padding and grows its box, as a picture
/// cannot reflow and would crop. From the drawn place, so a drag's
/// repeated calls keep the picture still.
ImageElement grownForPadding(ImageElement e, BoxSpec box) {
  var inner = e.box.inner(e.bounds);
  if (inner.width <= 0 || inner.height <= 0) return e.copyWith(box: box);
  var grown = Rect.fromLTRB(
    inner.left - box.padLeft,
    inner.top - box.padTop,
    inner.right + box.padRight,
    inner.bottom + box.padBottom,
  );
  return e.copyWith(box: box).withBase(
      x: grown.left,
      y: grown.top,
      width: grown.width,
      height: grown.height) as ImageElement;
}

/// frameShapeDropdown is the shape a picture is cut to, [value], with null
/// for none. The rectangle is the same as none, so it is shown and written
/// as none rather than offered twice.
Widget frameShapeDropdown(ShapeKind? value, ValueChanged<ShapeKind?> onChanged,
        {Key? key}) =>
    CanvasDropdown<ShapeKind?>(
      key: key,
      label: "Cut to",
      value: value == ShapeKind.rectangle ? null : value,
      width: 128,
      options: [
        (null, "Rectangle"),
        for (var k in ShapeKind.values)
          if (k != ShapeKind.rectangle) (k, k.label),
      ],
      onChanged: onChanged,
    );

/// pictureLookGroups is how [look] is drawn: cut shape, framing, crop,
/// filter, overlay, outline; shared with video. [write] puts the look back
/// where it came from, [tryLook] shows one for a moment (null for none).
/// The crop is shown where [cropTo] is given, which crops the picture and
/// trims its place to match (withCrop). [shown]: anything yet.
List<Widget> pictureLookGroups(PictureLook look,
    ValueChanged<PictureLook> write, VoidCallback begin, VoidCallback commit,
    {required bool shown,
    ValueChanged<PictureLook?>? tryLook,
    bool shape = true,
    bool framing = true,
    ValueChanged<ImageCrop>? cropTo,
    bool filter = true,
    bool overlay = true,
    bool outline = true}) {
  void now(PictureLook next) {
    begin();
    write(next);
    commit();
  }

  void live(PictureLook next) {
    begin();
    write(next);
  }

  var colours = look.colours;
  PictureLook coloured(PictureColours next) => look.copyWith(colours: next);
  return [
    if (shown && shape)
      CanvasControlGroup(label: "Shape", rule: false, children: [
        frameShapeDropdown(
            look.frame,
            (k) => now(k == null
                ? look.copyWith(clearFrame: true)
                : look.copyWith(frame: k))),
      ]),
    // Framing is the double-click gesture's three numbers (see
    // CanvasStageState._applyFraming), so pictures can match exactly;
    // explained, not hidden, where they would do nothing.
    if (shown && framing && look.fit != ImageFit.cover)
      const CanvasHint(
          "Framing — moving the picture about inside its box and zooming it "
          "— is for a picture that fills its frame. Set Fills its box to Cover to "
          "reach it: contained shows the whole picture and stretched pulls "
          "it to the box, and neither leaves anything to move."),
    if (shown && framing && look.fit == ImageFit.cover)
      CanvasControlGroup(label: "Framing", rule: false, children: [
        const CanvasHint(
            "Double-click the picture to drag it about inside its box, "
            "and scroll to zoom."),
        for (var (label, value, apply)
            in <(String, double, ImageFraming Function(double))>[
          ("Across", look.framing.x, (v) => look.framing.copyWith(x: v)),
          ("Down", look.framing.y, (v) => look.framing.copyWith(y: v)),
          ("Zoom", look.framing.zoom, (v) => look.framing.copyWith(zoom: v)),
        ])
          CanvasNumberField(
            label: label,
            min: label == "Zoom" ? 1 : 0,
            max: label == "Zoom" ? 8 : 1,
            decimals: 2,
            width: 62,
            value: value,
            onChanged: (v) => live(look.copyWith(framing: apply(v))),
            onCommit: commit,
          ),
        CanvasIconButton(
          icon: Icons.filter_center_focus,
          tooltip: "Put the picture back in the middle",
          onPressed: () => now(look.copyWith(framing: const ImageFraming())),
        ),
      ]),
    if (shown && cropTo != null)
      CanvasControlGroup(
          label: "Crop",
          rule: false,
          children: cropControls(look, cropTo, begin, commit)),
    if (shown && (filter || overlay))
      CanvasControlGroup(
          label: filter ? "Look" : "Overlay",
          rule: false,
          children: [
            if (filter)
              CanvasDropdown<ImageFilterPreset>(
                label: "Filter",
                value: colours.filter,
                width: 116,
                options: [for (var f in ImageFilterPreset.values) (f, f.label)],
                onChanged: (v) => now(coloured(colours.copyWith(filter: v))),
                onPreview: tryLook == null
                    ? null
                    : (v) => tryLook(v == null
                        ? null
                        : coloured(colours.copyWith(filter: v))),
              ),
            if (overlay)
              CanvasDropdown<OverlayBlend>(
                label: "Overlay",
                value: colours.blend,
                width: 116,
                options: [for (var b in OverlayBlend.values) (b, b.label)],
                onChanged: (v) => now(coloured(colours.copyWith(blend: v))),
                onPreview: tryLook == null
                    ? null
                    : (v) => tryLook(v == null
                        ? null
                        : coloured(colours.copyWith(blend: v))),
              ),
            if (overlay && colours.blend != OverlayBlend.none)
              CanvasColorButton(
                key: const ValueKey("imageOverlayColour"),
                label: "Colour",
                color: colours.overlay,
                onChanged: (c) => now(coloured(colours.copyWith(overlay: c))),
              ),
          ]),
    // Not under "Remove background", though that is its use: it traces the
    // alpha channel however it got there.
    if (shown && outline)
      CanvasControlGroup(label: "Outline", rule: false, children: [
        CanvasNumberField(
          label: "Width",
          min: 0,
          max: 60,
          decimals: 1,
          width: 62,
          value: look.outline.width,
          onChanged: (v) =>
              live(look.copyWith(outline: look.outline.copyWith(width: v))),
          onCommit: commit,
        ),
        if (look.outline.width > 0) ...[
          CanvasColorButton(
            key: const ValueKey("imageOutlineColour"),
            label: "Colour",
            color: look.outline.color,
            onChanged: (c) =>
                now(look.copyWith(outline: look.outline.copyWith(color: c))),
          ),
          CanvasDropdown<OutlineStyle>(
            label: "Style",
            value: look.outline.style,
            width: 116,
            options: [for (var o in OutlineStyle.values) (o, o.label)],
            onChanged: (v) =>
                now(look.copyWith(outline: look.outline.copyWith(style: v))),
          ),
          CanvasNumberField(
            label: "Feather",
            min: 0,
            max: 1,
            decimals: 2,
            width: 62,
            value: look.outline.feather,
            onChanged: (v) =>
                live(look.copyWith(outline: look.outline.copyWith(feather: v))),
            onCommit: commit,
          ),
        ],
      ]),
  ];
}

/// cropControls are the Crop tool: trims per edge of [look]'s picture and a
/// show-all button. [cropTo] crops it and trims its place to match, so what
/// is left stays put (withCrop).
List<Widget> cropControls(PictureLook look, ValueChanged<ImageCrop> cropTo,
    VoidCallback begin, VoidCallback commit) {
  var crop = look.crop;
  return [
    for (var (label, value, apply)
        in <(String, double, ImageCrop Function(double))>[
      ("Left", crop.left, (v) => crop.copyWith(left: v)),
      ("Top", crop.top, (v) => crop.copyWith(top: v)),
      ("Right", crop.right, (v) => crop.copyWith(right: v)),
      ("Bottom", crop.bottom, (v) => crop.copyWith(bottom: v)),
    ])
      CanvasNumberField(
        key: ValueKey("crop$label"),
        label: label,
        min: 0,
        max: 1,
        decimals: 2,
        width: 62,
        value: value,
        onChanged: (v) {
          begin();
          cropTo(apply(v));
        },
        onCommit: commit,
      ),
    CanvasIconButton(
      key: const ValueKey("cropShowWhole"),
      icon: Icons.crop_free,
      tooltip: "Show the whole picture again",
      onPressed: () {
        begin();
        cropTo(const ImageCrop());
        commit();
      },
    ),
  ];
}
