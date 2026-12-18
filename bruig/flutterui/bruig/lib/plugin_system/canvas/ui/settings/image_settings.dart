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
        // A picture's saved removal strokes still cut it, and are taken back
        // or cleared here, though nothing draws new ones. A held learning
        // mark waits here until kept, so its size can be tuned against it.
        if (!layer) ...[
          ..._heldMarkControls(controller),
          ..._savedStrokeButtons(removal, remove, begin, commit),
        ],
        _removalMethodDropdown(removal, remove, begin, commit),
        ..._removalKeyControls(removal, remove, begin, commit),
        // A method's settings only while one is chosen: hand work alone
        // reads no tolerance or softness.
        if (removal.mode != RemovalMode.none) ...[
          ..._removalFineTuning(removal, remove, begin, commit),
          // Marks for the learning method: mark some background and some
          // subject; the numbers below only fine-tune.
          if (removal.mode == RemovalMode.learn)
            ..._learningMarkControls(
                controller, removal, remove, begin, commit),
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

/// _heldMarkControls keep or throw away a learning mark still held, and
/// size the brush while one is being drawn.
List<Widget> _heldMarkControls(CanvasController controller) => [
      if (controller.hasPendingStroke) ...[
        const Padding(
          padding: EdgeInsets.only(top: controlLabelHeight, right: 6),
          child: SizedBox(
            height: controlHeight,
            child: Center(
              child: Txt.S("Mark drawn — adjust the brush, then keep it"),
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
      if (controller.markBrush.on)
        CanvasNumberField(
          label: "Brush",
          min: 0.005,
          max: 0.6,
          decimals: 3,
          width: 62,
          value: controller.brushSize,
          onChanged: (v) => controller.brushSize = v,
        ),
    ];

/// _savedStrokeButtons take back the last of [removal]'s saved strokes, or
/// clear them all.
List<Widget> _savedStrokeButtons(
        BackgroundRemoval removal,
        ValueChanged<BackgroundRemoval> remove,
        VoidCallback begin,
        VoidCallback commit) =>
    [
      if (removal.strokes.isNotEmpty) ...[
        CanvasIconButton(
          icon: Icons.undo,
          tooltip: "Undo the last brush stroke",
          onPressed: () {
            begin();
            remove(removal.copyWith(
                strokes:
                    removal.strokes.sublist(0, removal.strokes.length - 1)));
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
    ];

/// _removalMethodDropdown picks how [removal] takes out the background.
Widget _removalMethodDropdown(
        BackgroundRemoval removal,
        ValueChanged<BackgroundRemoval> remove,
        VoidCallback begin,
        VoidCallback commit) =>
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
    );

/// _removalKeyControls are what a keying method cuts at: the colour keyed
/// out, or the brightness threshold.
List<Widget> _removalKeyControls(
        BackgroundRemoval removal,
        ValueChanged<BackgroundRemoval> remove,
        VoidCallback begin,
        VoidCallback commit) =>
    [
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
    ];

/// _removalFineTuning are the chosen method's edge, tolerance and softness.
List<Widget> _removalFineTuning(
        BackgroundRemoval removal,
        ValueChanged<BackgroundRemoval> remove,
        VoidCallback begin,
        VoidCallback commit) =>
    [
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
          label:
              removal.mode == RemovalMode.cornerFlood ? "Spread" : "Tolerance",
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
    ];

/// _learningMarkControls mark background and subject for the learning
/// method, forget the marks, and say how many there are.
List<Widget> _learningMarkControls(
    CanvasController controller,
    BackgroundRemoval removal,
    ValueChanged<BackgroundRemoval> remove,
    VoidCallback begin,
    VoidCallback commit) {
  void toggle(MarkBrush brush) => controller.markBrush =
      controller.markBrush == brush ? MarkBrush.off : brush;
  return [
    CanvasIconButton(
      icon: Icons.format_paint_outlined,
      tooltip: controller.markBrush == MarkBrush.markBackground
          ? "Stop marking background"
          : "Mark some background — draw over a few parts that should "
              "go",
      active: controller.markBrush == MarkBrush.markBackground,
      onPressed: () => toggle(MarkBrush.markBackground),
    ),
    CanvasIconButton(
      icon: Icons.person_outline,
      tooltip: controller.markBrush == MarkBrush.markSubject
          ? "Stop marking the subject"
          : "Mark the subject — draw over a few parts that should "
              "stay",
      active: controller.markBrush == MarkBrush.markSubject,
      onPressed: () => toggle(MarkBrush.markSubject),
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
          child: Txt.S(
              removal.backgroundHints.isEmpty || removal.subjectHints.isEmpty
                  ? "Mark both, then it can compare them"
                  : "${removal.hints.length} marks"),
        ),
      ),
    ),
  ];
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
  var w = _LookWrites(look, write, begin, commit);
  return [
    if (shown && shape)
      CanvasControlGroup(label: "Shape", rule: false, children: [
        frameShapeDropdown(
            look.frame,
            (k) => w.now(k == null
                ? look.copyWith(clearFrame: true)
                : look.copyWith(frame: k))),
      ]),
    if (shown && framing) _framingGroup(w),
    if (shown && cropTo != null)
      CanvasControlGroup(
          label: "Crop",
          rule: false,
          children: cropControls(look, cropTo, begin, commit)),
    if (shown && (filter || overlay))
      _filterGroup(w, tryLook, filter: filter, overlay: overlay),
    // Not under "Remove background", though that is its use: it traces the
    // alpha channel however it got there.
    if (shown && outline) _outlineGroup(w),
  ];
}

/// _LookWrites is a look and the two ways pictureLookGroups' controls
/// write it back: [now] as one step, [live] as a drag's step left open.
class _LookWrites {
  final PictureLook look;
  final ValueChanged<PictureLook> _write;
  final VoidCallback _begin;
  final VoidCallback commit;
  _LookWrites(this.look, this._write, this._begin, this.commit);

  void now(PictureLook next) {
    _begin();
    _write(next);
    commit();
  }

  void live(PictureLook next) {
    _begin();
    _write(next);
  }
}

/// _framingGroup is the double-click gesture's three numbers (see
/// CanvasStageState._applyFraming), so pictures can match exactly;
/// explained, not hidden, where they would do nothing.
Widget _framingGroup(_LookWrites w) {
  var look = w.look;
  if (look.fit != ImageFit.cover) {
    return const CanvasHint(
        "Framing — moving the picture about inside its box and zooming it "
        "— is for a picture that fills its frame. Set Fills its box to Cover to "
        "reach it: contained shows the whole picture and stretched pulls "
        "it to the box, and neither leaves anything to move.");
  }
  return CanvasControlGroup(label: "Framing", rule: false, children: [
    const CanvasHint(
        "Double-click the picture to drag it about inside its box, "
        "and scroll to zoom."),
    for (var (:label, :value, :min, :max, :apply) in <({
      String label,
      double value,
      double min,
      double max,
      ImageFraming Function(double) apply
    })>[
      (
        label: "Across",
        value: look.framing.x,
        min: 0,
        max: 1,
        apply: (v) => look.framing.copyWith(x: v)
      ),
      (
        label: "Down",
        value: look.framing.y,
        min: 0,
        max: 1,
        apply: (v) => look.framing.copyWith(y: v)
      ),
      (
        label: "Zoom",
        value: look.framing.zoom,
        min: ImageFraming.minZoom,
        max: ImageFraming.maxZoom,
        apply: (v) => look.framing.copyWith(zoom: v)
      ),
    ])
      CanvasNumberField(
        label: label,
        min: min,
        max: max,
        decimals: 2,
        width: 62,
        value: value,
        onChanged: (v) => w.live(look.copyWith(framing: apply(v))),
        onCommit: w.commit,
      ),
    CanvasIconButton(
      icon: Icons.filter_center_focus,
      tooltip: "Put the picture back in the middle",
      onPressed: () => w.now(look.copyWith(framing: const ImageFraming())),
    ),
  ]);
}

/// _filterGroup is the picture's filter and coloured overlay, each tried
/// on the picture while hovered where [tryLook] is given.
Widget _filterGroup(_LookWrites w, ValueChanged<PictureLook?>? tryLook,
    {required bool filter, required bool overlay}) {
  var colours = w.look.colours;
  PictureLook coloured(PictureColours next) => w.look.copyWith(colours: next);
  return CanvasControlGroup(
      label: filter ? "Look" : "Overlay",
      rule: false,
      children: [
        if (filter)
          CanvasDropdown<ImageFilterPreset>(
            label: "Filter",
            value: colours.filter,
            width: 116,
            options: [for (var f in ImageFilterPreset.values) (f, f.label)],
            onChanged: (v) => w.now(coloured(colours.copyWith(filter: v))),
            onPreview: tryLook == null
                ? null
                : (v) => tryLook(
                    v == null ? null : coloured(colours.copyWith(filter: v))),
          ),
        if (overlay)
          CanvasDropdown<OverlayBlend>(
            label: "Overlay",
            value: colours.blend,
            width: 116,
            options: [for (var b in OverlayBlend.values) (b, b.label)],
            onChanged: (v) => w.now(coloured(colours.copyWith(blend: v))),
            onPreview: tryLook == null
                ? null
                : (v) => tryLook(
                    v == null ? null : coloured(colours.copyWith(blend: v))),
          ),
        if (overlay && colours.blend != OverlayBlend.none)
          CanvasColorButton(
            key: const ValueKey("imageOverlayColour"),
            label: "Colour",
            color: colours.overlay,
            onChanged: (c) => w.now(coloured(colours.copyWith(overlay: c))),
          ),
      ]);
}

/// _outlineGroup traces the picture's edge: width, then the rest once
/// there is one.
Widget _outlineGroup(_LookWrites w) {
  var look = w.look;
  var outline = look.outline;
  return CanvasControlGroup(label: "Outline", rule: false, children: [
    CanvasNumberField(
      label: "Width",
      min: 0,
      max: 60,
      decimals: 1,
      width: 62,
      value: outline.width,
      onChanged: (v) =>
          w.live(look.copyWith(outline: outline.copyWith(width: v))),
      onCommit: w.commit,
    ),
    if (outline.width > 0) ...[
      CanvasColorButton(
        key: const ValueKey("imageOutlineColour"),
        label: "Colour",
        color: outline.color,
        onChanged: (c) =>
            w.now(look.copyWith(outline: outline.copyWith(color: c))),
      ),
      CanvasDropdown<OutlineStyle>(
        label: "Style",
        value: outline.style,
        width: 116,
        options: [for (var o in OutlineStyle.values) (o, o.label)],
        onChanged: (v) =>
            w.now(look.copyWith(outline: outline.copyWith(style: v))),
      ),
      CanvasNumberField(
        label: "Feather",
        min: 0,
        max: 1,
        decimals: 2,
        width: 62,
        value: outline.feather,
        onChanged: (v) =>
            w.live(look.copyWith(outline: outline.copyWith(feather: v))),
        onCommit: w.commit,
      ),
    ],
  ]);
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
