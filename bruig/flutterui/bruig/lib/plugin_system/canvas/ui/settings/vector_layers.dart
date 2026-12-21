import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/vector_drawn.dart';
import 'package:bruig/plugin_system/canvas/model/vector_groups.dart';
import 'package:bruig/plugin_system/canvas/render/vector_painter.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_dialogs.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/image_layer_settings.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/sprite_frame_bounds.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_editing.dart';
import 'package:bruig/theming_system/theme_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// vector_layers.dart is a drawing's layers (a shape, a combined run, or
// several merged into one, each keeping its own fill and line), after
// ImageLayersList. Pressing one picks it and opens the drawing; again lets
// it go. With Pick several (or Shift), each press adds a layer or takes it
// out, as picking shapes on the canvas does, and Merge makes them one.

/// VectorLayersList is [element]'s layers. [onChanged] writes a change to
/// the drawing as one step.
class VectorLayersList extends StatefulWidget {
  final CanvasController controller;
  final VectorElement element;
  final void Function(VectorElement) onChanged;

  const VectorLayersList(
      {required this.controller,
      required this.element,
      required this.onChanged,
      super.key});

  @override
  State<VectorLayersList> createState() => _VectorLayersListState();
}

/// _VectorAdd is what the strip's Add starts: a tool to make a layer with.
enum _VectorAdd {
  pen("Pen", Icons.draw_outlined, VectorTool.pen),
  pencil("Pencil", Icons.edit, VectorTool.pencil),
  shape("Shape", Icons.category_outlined, VectorTool.shapes),
  text("Text", Icons.text_fields, VectorTool.text);

  final String label;
  final IconData icon;
  final VectorTool tool;
  const _VectorAdd(this.label, this.icon, this.tool);
}

class _VectorLayersListState extends State<VectorLayersList> {
  static const _remember = "vectorLayersList";
  late bool _list = rememberedSection(_remember) ?? false;
  bool _adding = false;

  CanvasController get controller => widget.controller;
  VectorElement get e => widget.element;

  @override
  void initState() {
    super.initState();
    if (rememberedSection(_remember) == null) {
      restoreSection(_remember, (open) {
        if (mounted) setState(() => _list = open);
      });
    }
  }

  /// _picked is the picked layer's first shape, or -1: only while the
  /// drawing is open, as with a picture's layers.
  int get _picked {
    if (controller.vectorEditing != e.id) return -1;
    var at = controller.vectorShape;
    // A pick left over from shapes since taken away (a layer deleted, an
    // undo) is no pick: read, it was past the end of the list.
    if (at < 0 || at >= (e.shapes?.length ?? 0)) return -1;
    return rowOf(e, at)?.start ?? -1;
  }

  /// _on is where each layer lit up starts: every one with a shape picked,
  /// on the canvas or here.
  Set<int> get _on =>
      controller.vectorEditing == e.id ? controller.vectorPickedRows : const {};

  /// _several is whether a press adds a layer to those picked: Pick several
  /// on (a pen display has no Shift), or Shift or Command held.
  bool get _several =>
      controller.vectorPickSeveral ||
      HardwareKeyboard.instance.isShiftPressed ||
      HardwareKeyboard.instance.isMetaPressed;

  /// _pick picks the layer starting at [start], opening the drawing, or if
  /// already picked lets it go: every shape, as with none picked. Picking
  /// several, it is added or taken out, and boxed on the canvas.
  void _pick(int start) {
    if (controller.vectorEditing != e.id) controller.editVector(e.id);
    if (_several) {
      controller.pickVectorRow(start, toggle: true);
      return;
    }
    var only = _on.length == 1 && _on.contains(start);
    if (controller.vectorTool == VectorTool.selectShapes) {
      // Boxed on the canvas, as a click on it there would.
      if (only) {
        controller.pickVectorItem(null);
      } else {
        controller.pickVectorRow(start);
      }
      return;
    }
    if (controller.vectorItems.isNotEmpty) controller.pickVectorItem(null);
    controller.pickVectorShape(only ? -1 : start);
  }

  /// _merge asks what to call the layers picked made one, then merges them.
  Future<void> _merge(BuildContext context) async {
    var name = await askForName(context,
        title: "Merge ${_on.length} layers",
        label: "Name of the merged layer",
        ok: "Merge",
        maxLength: 80,
        fieldKey: const ValueKey("vectorMergeName"));
    if (name == null) return;
    controller.mergeVectorRows(name);
  }

  /// _pickAll picks the whole drawing (no layer, every shape), opening it.
  void _pickAll() {
    if (controller.vectorEditing != e.id) controller.editVector(e.id);
    controller.pickVectorShape(-1);
  }

  /// _typed is the name being typed for the picked layer, until committed.
  String? _typed;

  /// _wholeThumb is the whole drawing's tile, [w] by [h], on the backdrop
  /// chosen for frame tiles (ThumbBackdrop): a dark pencil is lost on a
  /// dark panel.
  Widget _wholeThumb(double w, double h) =>
      ThumbOnBackdrop(width: w, height: h, painter: _WholePainter(e));

  /// _change is [e] with [edit] on every shape of the layer at [start]
  /// (hidden, locked): a merged layer's shapes all go together.
  void _change(int start, VectorShape Function(VectorShape) edit) {
    var (from, to) = _span(start);
    var shapes = [...e.shapes!];
    for (var i = from; i < to; i++) {
      shapes[i] = edit(shapes[i]);
    }
    widget.onChanged(e.copyWith(shapes: shapes));
  }

  /// _span is the layer's shapes from [start]: it and whatever is combined
  /// or merged with it.
  (int, int) _span(int start) {
    var row = rowOf(e, start);
    return (start, row?.end ?? start + 1);
  }

  void _remove(int start) => _removeAll({start});

  /// _removeAll takes out the layers starting at [starts].
  void _removeAll(Set<int> starts) {
    var spans = [for (var s in starts) _span(s)];
    controller.pickVectorItem(null);
    controller.pickVectorShape(-1);
    widget.onChanged(e.copyWith(shapes: [
      for (var (i, s) in e.shapes!.indexed)
        if (!spans.any((r) => i >= r.$1 && i < r.$2)) s
    ]));
  }

  /// _removable is the layers lit up, unless one is locked: what Delete
  /// takes out.
  Set<int> get _removable {
    var on = _on;
    if (on.isEmpty || on.any((s) => e.shapes![s].locked)) return const {};
    return on;
  }

  void _duplicate(int start) {
    var (from, to) = _span(start);
    var shapes = [...e.shapes!];
    // In front of the original, and picked, as a copied picture layer is.
    shapes.insertAll(to, shapes.sublist(from, to));
    widget.onChanged(e.copyWith(shapes: shapes));
    controller.pickVectorShape(to);
  }

  /// _name is layer [index]'s name (drawing order, back first): its words
  /// while still text, or its number.
  String _name(VectorRow r, int index) {
    var d = r.drawn.first;
    if (d.style.name.trim().isNotEmpty) return d.style.name.trim();
    if (r.drawn.length > 1) return "Merged ${index + 1}";
    if (d.style.liveText case var t?) {
      var words = t.text.trim().replaceAll(RegExp(r"\s+"), " ");
      if (words.isNotEmpty) return words;
    }
    return d.combined ? "Combined ${index + 1}" : "Shape ${index + 1}";
  }

  @override
  Widget build(BuildContext context) {
    var theme = ThemeNotifier.of(context);
    var rows = layerRows(e);
    var n = rows.length;
    var muted = theme.colors.onSurfaceVariant;
    var picked = _picked;
    var on = _on;

    // Backspace or Delete removes the picked layer, here, where the click
    // that picked it put the keys.
    return Focus(
      debugLabel: "vectorLayers",
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent || _removable.isEmpty) {
          return KeyEventResult.ignored;
        }
        if (event.logicalKey != LogicalKeyboardKey.backspace &&
            event.logicalKey != LogicalKeyboardKey.delete) {
          return KeyEventResult.ignored;
        }
        _removeAll(_removable);
        return KeyEventResult.handled;
      },
      child: Builder(
          builder: (context) => RepaintBoundary(
                  child: Container(
                key: const ValueKey("vectorLayers"),
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: theme.colors.outlineVariant),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(children: [
                      Expanded(
                        child: Material(
                          type: MaterialType.transparency,
                          child: InkWell(
                            key: const ValueKey("vectorLayersOpen"),
                            borderRadius: BorderRadius.circular(10),
                            onTap: () {
                              setState(() => _list = !_list);
                              keepSection(_remember, _list);
                            },
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(8, 8, 4, 8),
                              child: Row(children: [
                                AnimatedRotation(
                                  turns: _list ? 0.25 : 0,
                                  duration: const Duration(milliseconds: 120),
                                  child: Icon(Icons.chevron_right,
                                      size: 18, color: muted),
                                ),
                                const SizedBox(width: 4),
                                // Giving way first to the buttons beside it,
                                // in the narrowest sidebar.
                                Flexible(
                                  child: Text("Layers",
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: theme.colors.onSurface)),
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                      "$n layer${n == 1 ? "" : "s"} · "
                                      "${_list ? "front at the top" : "front first"}",
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontSize: 10.5, color: muted)),
                                ),
                              ]),
                            ),
                          ),
                        ),
                      ),
                      // Behind the layers' pictures: light, dark or checks,
                      // shared with a sprite's frame tiles.
                      ValueListenableBuilder<ThumbBackdrop>(
                        valueListenable: spriteThumbBackdrop,
                        builder: (context, b, _) => CanvasIconButton(
                          key: const ValueKey("vectorLayersBackdrop"),
                          tight: true,
                          icon: thumbBackdropIcon(b),
                          tooltip: "Layer background: ${b.label}",
                          onPressed: nextSpriteThumbBackdrop,
                        ),
                      ),
                      // Solo: only the picked layer can be worked on, the
                      // rest held as if locked.
                      CanvasIconButton(
                        key: const ValueKey("vectorLayersSolo"),
                        tight: true,
                        icon: Icons.center_focus_strong_outlined,
                        tooltip: controller.vectorSolo
                            ? "Solo on: only the picked layer can be edited"
                            : "Solo: lock every layer but the picked one",
                        active: controller.vectorSolo,
                        onPressed: () {
                          if (controller.vectorEditing != e.id) {
                            controller.editVector(e.id);
                          }
                          controller.vectorSolo = !controller.vectorSolo;
                        },
                      ),
                      // Removes the picked layers, from the strip as well as
                      // the list: a tablet has no Delete key.
                      CanvasIconButton(
                        key: const ValueKey("vectorLayersDelete"),
                        tight: true,
                        icon: Icons.delete_outline,
                        tooltip: on.length > 1
                            ? "Delete the ${on.length} picked layers"
                            : "Delete the picked layer",
                        onPressed: _removable.isEmpty
                            ? null
                            : () => _removeAll(_removable),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: LayersAddButton(
                          tapKey: "vectorLayersAdd",
                          open: _adding,
                          onPressed: () => setState(() => _adding = !_adding),
                        ),
                      ),
                    ]),
                    // What a layer is made with, shown as a picture's kinds
                    // are: picking one takes up its tool.
                    if (_adding)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
                        child: CanvasTiles<_VectorAdd>(
                          key: const ValueKey("vectorAddTiles"),
                          tiles: [
                            for (var a in _VectorAdd.values)
                              CanvasTile(a, a.label, icon: a.icon),
                          ],
                          columns: 4,
                          previewHeight: 26,
                          selected: (_) => false,
                          keyOf: (a) => "vectorLayersAdd-${a.name}",
                          onPick: (a) {
                            setState(() => _adding = false);
                            if (controller.vectorEditing != e.id) {
                              controller.editVector(e.id);
                            }
                            controller.vectorTool = a.tool;
                          },
                        ),
                      ),
                    if (_list)
                      _rows(context, theme, rows, on)
                    else
                      _strip(context, theme, rows, on),
                    // Several layers picked -- each press here or on the
                    // canvas adds one, a pen display having no Shift -- and
                    // made one, named, each shape keeping its fill and line.
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                      child: Wrap(spacing: 6, runSpacing: 6, children: [
                        CanvasTextButton(
                          key: const ValueKey("vectorLayersPickSeveral"),
                          grow: false,
                          icon: Icons.library_add_check_outlined,
                          label: "Pick several",
                          primary: controller.vectorPickSeveral,
                          onPressed: () {
                            if (controller.vectorEditing != e.id) {
                              controller.editVector(e.id);
                            }
                            controller.vectorPickSeveral =
                                !controller.vectorPickSeveral;
                          },
                        ),
                        Builder(
                          builder: (context) => CanvasTextButton(
                            key: const ValueKey("vectorLayersMerge"),
                            grow: false,
                            icon: Icons.call_merge,
                            label: on.length >= 2
                                ? "Merge ${on.length}"
                                : "Merge",
                            tooltip: on.length >= 2
                                ? ""
                                : "Pick two or more layers to merge",
                            onPressed:
                                on.length >= 2 ? () => _merge(context) : null,
                          ),
                        ),
                      ]),
                    ),
                    // The picked layer's name: what it is called here, kept
                    // with the drawing, so a character's parts are found by
                    // name ("Left arm") rather than by number.
                    if (picked >= 0 &&
                        picked < (e.shapes?.length ?? 0) &&
                        on.length <= 1)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                        child: CanvasTextField(
                          key: ValueKey("vectorLayerName-$picked"),
                          label: "Name",
                          value: e.shapes![picked].name,
                          onChanged: (v) => _typed = v,
                          onCommit: () {
                            var name = (_typed ?? e.shapes![picked].name).trim();
                            _typed = null;
                            if (name != e.shapes![picked].name) widget.onChanged(e.withShape(picked, e.shapes![picked].copyWith(name: name)));
                          },
                        ),
                      ),
                  ],
                ),
              ))),
    );
  }

  /// _thumb is row [r]'s tile, [w] by [h], on the same backdrop.
  Widget _thumb(VectorRow r, double w, double h) =>
      ThumbOnBackdrop(width: w, height: h, painter: _ThumbPainter(r.drawn));

  /// _strip is the layers in a line, front first.
  Widget _strip(BuildContext context, ThemeNotifier theme,
      List<VectorRow> rows, Set<int> lit) {
    var accent = theme.colors.primary;
    var all = lit.isEmpty;
    // The whole drawing first, outside the order: every shape at once.
    var whole = Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 6, 8),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: const ValueKey("vectorLayerAll"),
          borderRadius: BorderRadius.circular(8),
          onTap: _pickAll,
          child: Container(
            width: 70,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              color: all ? accent.withValues(alpha: 0.14) : null,
              border: Border.all(
                  color: all ? accent : theme.colors.outlineVariant,
                  width: all ? 1.5 : 1),
            ),
            child: Column(children: [
              _wholeThumb(60, 42),
              const SizedBox(height: 2),
              // Short enough for a chip; the list says it in full.
              Text("Drawing",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: all ? FontWeight.w600 : FontWeight.normal,
                      color: theme.colors.onSurface)),
            ]),
          ),
        ),
      ),
    );
    return SizedBox(
      height: 84,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        whole,
        Expanded(child: _chips(context, theme, rows, lit)),
      ]),
    );
  }

  Widget _chips(BuildContext context, ThemeNotifier theme,
      List<VectorRow> rows, Set<int> lit) {
    var n = rows.length;
    var accent = theme.colors.primary;
    return SizedBox(
      height: 84,
      child: ReorderableListView(
        key: const ValueKey("vectorLayersStrip"),
        scrollDirection: Axis.horizontal,
        buildDefaultDragHandles: false,
        padding: const EdgeInsets.fromLTRB(0, 0, 8, 8),
        onReorderItem: (from, to) {
          controller.pickVectorShape(-1);
          widget.onChanged(withRowMoved(e, n - 1 - from, n - 1 - to));
        },
        children: [
          for (var row = 0; row < n; row++)
            Builder(
                key: ValueKey("vectorLayerChip-${rows[n - 1 - row].start}"),
                builder: (context) {
                  var index = n - 1 - row;
                  var r = rows[index];
                  var d = r.drawn.first;
                  var start = r.start;
                  var on = lit.contains(start);
                  return ReorderableDelayedDragStartListener(
                      index: row,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: Opacity(
                          opacity: d.style.hidden ? 0.5 : 1,
                          child: Material(
                            type: MaterialType.transparency,
                            child: InkWell(
                              key: ValueKey("vectorLayer-$start"),
                              borderRadius: BorderRadius.circular(8),
                              onTap: () {
                                _pick(start);
                                Focus.of(context).requestFocus();
                              },
                              child: Container(
                                width: 70,
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(8),
                                  color: on
                                      ? accent.withValues(alpha: 0.14)
                                      : null,
                                  border: Border.all(
                                      color: on
                                          ? accent
                                          : theme.colors.outlineVariant,
                                      width: on ? 1.5 : 1),
                                ),
                                child: Column(children: [
                                  Stack(children: [
                                    _thumb(r, 60, 42),
                                    if (d.style.hidden || d.style.locked)
                                      Positioned(
                                        right: 2,
                                        top: 2,
                                        child: Icon(
                                            d.style.hidden
                                                ? Icons.visibility_off
                                                : Icons.lock,
                                            size: 12,
                                            color: theme.colors.onSurface),
                                      ),
                                  ]),
                                  const SizedBox(height: 2),
                                  Text(_name(r, index),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: on
                                              ? FontWeight.w600
                                              : FontWeight.normal,
                                          color: theme.colors.onSurface)),
                                ]),
                              ),
                            ),
                          ),
                        ),
                      ));
                }),
        ],
      ),
    );
  }

  /// _rows is the layers down the panel, front at the top.
  Widget _rows(BuildContext context, ThemeNotifier theme,
      List<VectorRow> rows, Set<int> lit) {
    var n = rows.length;
    var muted = theme.colors.onSurfaceVariant;
    var all = lit.isEmpty;
    // The whole drawing at the top, outside the order: every shape at once.
    var whole = Container(
      margin: const EdgeInsets.only(bottom: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        color: all ? theme.colors.primary.withValues(alpha: 0.12) : null,
      ),
      child: InkWell(
        key: const ValueKey("vectorLayerAll"),
        borderRadius: BorderRadius.circular(8),
        onTap: _pickAll,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            const SizedBox(width: 20),
            _wholeThumb(40, 30),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text("Whole drawing",
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: all ? FontWeight.w600 : FontWeight.normal,
                          color: theme.colors.onSurface)),
                  Text("Every shape at once",
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10, color: muted)),
                ],
              ),
            ),
          ]),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            whole,
            ReorderableListView(
              key: const ValueKey("vectorLayersRows"),
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              onReorderItem: (from, to) {
                controller.pickVectorShape(-1);
                widget.onChanged(withRowMoved(e, n - 1 - from, n - 1 - to));
              },
              children: [
                for (var row = 0; row < n; row++)
                  _row(context, theme, rows[n - 1 - row], n - 1 - row, row, n,
                      lit),
              ],
            ),
          ]),
    );
  }

  Widget _row(BuildContext context, ThemeNotifier theme, VectorRow r,
      int index, int row, int n, Set<int> lit) {
    var muted = theme.colors.onSurfaceVariant;
    var d = r.drawn.first;
    var start = r.start;
    var on = lit.contains(start);
    var merged = r.drawn.length > 1;
    var style = d.style;

    Widget tap(String key, IconData icon, VoidCallback? onTap,
            {String label = ""}) =>
        Semantics(
          button: true,
          label: label,
          child: InkWell(
            key: ValueKey(key),
            onTap: onTap,
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.all(5),
              child: Icon(icon,
                  size: 15,
                  color: onTap == null ? muted.withValues(alpha: 0.3) : muted),
            ),
          ),
        );

    Widget swatch(Color? c) => Container(
          width: 10,
          height: 10,
          margin: const EdgeInsets.only(right: 4),
          decoration: BoxDecoration(
            color: c,
            borderRadius: BorderRadius.circular(2),
            border: Border.all(color: muted.withValues(alpha: 0.6)),
          ),
        );

    var details = [
      if (merged)
        "Merged · ${r.drawn.length} shapes"
      else if (style.liveText != null)
        "Text"
      else if (d.combined)
        "Combined",
      if (style.fill == null && style.stroke == null) "No paint",
      if (style.stroke != null) "line ${_width(style.strokeWidth)}",
    ].join(" · ");
    // A merged layer's own colours, a few of them.
    var swatches = {
      for (var g in r.drawn) ...[g.style.fill, g.style.stroke]
    }.whereType<Color>().take(merged ? 4 : 2).toList();
    // The picked layer's own buttons.
    var own = [
      if (on && lit.length == 1) ...[
        tap(
            "vectorLayerUp-$start",
            Icons.arrow_upward,
            index == n - 1
                ? null
                : () {
                    controller.pickVectorShape(-1);
                    widget.onChanged(withRowMoved(e, index, index + 1));
                  },
            label: "Move up"),
        tap(
            "vectorLayerDown-$start",
            Icons.arrow_downward,
            index == 0
                ? null
                : () {
                    controller.pickVectorShape(-1);
                    widget.onChanged(withRowMoved(e, index, index - 1));
                  },
            label: "Move down"),
        if (merged)
          tap("vectorLayerSplit", Icons.call_split,
              () => widget.onChanged(withRowSplit(e, start)),
              label: "Split into its shapes again"),
        tap("vectorLayerDuplicate", Icons.copy_all_outlined,
            () => _duplicate(start),
            label: "Duplicate"),
        tap("vectorLayerDelete", Icons.delete_outline, () => _remove(start),
            label: "Delete"),
      ],
    ];
    // Every layer's lock and eye. Locked, it is held while the others are
    // worked on: nothing on the canvas picks it.
    var kept = [
      tap(
          "vectorLayerLock-$start",
          style.locked
              ? Icons.lock
              : shapeHeld(e, start) && !style.hidden
                  ? Icons.lock_outline
                  : Icons.lock_open_outlined,
          () => _change(start, (s) => s.copyWith(locked: !s.locked)),
          label: style.locked ? "Unlock" : "Lock"),
      tap(
          "vectorLayerShow-$start",
          style.hidden
              ? Icons.visibility_off_outlined
              : Icons.visibility_outlined,
          () => _change(start, (s) => s.copyWith(hidden: !s.hidden)),
          label: style.hidden ? "Show" : "Hide"),
    ];
    return Container(
      key: ValueKey("vectorLayerRow-$start"),
      margin: const EdgeInsets.only(bottom: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        color: on ? theme.colors.primary.withValues(alpha: 0.12) : null,
      ),
      child: InkWell(
        key: ValueKey("vectorLayer-$start"),
        borderRadius: BorderRadius.circular(8),
        onTap: () {
          _pick(start);
          Focus.of(context).requestFocus();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          // Narrow, the picked layer's own buttons go on a line of their own
          // under it, as a panel's row stacks: beside its name they would
          // leave no room for its colours.
          child: LayoutBuilder(builder: (context, box) {
            var room = box.maxWidth -
                _rowFixed -
                (own.length + kept.length) * _rowTapWidth;
            var stack = own.isNotEmpty && room < swatches.length * 14 + 16;
            var line = Row(children: [
              ReorderableDragStartListener(
                index: row,
                child: Semantics(
                  label: "Drag to move",
                  child: MouseRegion(
                    cursor: SystemMouseCursors.grab,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Icon(Icons.drag_indicator, size: 16, color: muted),
                    ),
                  ),
                ),
              ),
              Opacity(
                opacity: style.hidden ? 0.5 : 1,
                child: _thumb(r, 40, 30),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_name(r, index),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight:
                                on ? FontWeight.w600 : FontWeight.normal,
                            color: style.hidden
                                ? muted
                                : theme.colors.onSurface)),
                    Row(children: [
                      for (var c in swatches) swatch(c),
                      Flexible(
                        child: Text(details,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 10, color: muted)),
                      ),
                    ]),
                  ],
                ),
              ),
              if (!stack) ...own,
              ...kept,
            ]);
            if (!stack) return line;
            return Column(mainAxisSize: MainAxisSize.min, children: [
              line,
              Row(mainAxisAlignment: MainAxisAlignment.end, children: own),
            ]);
          }),
        ),
      ),
    );
  }

  /// _rowFixed is what a row's drag handle, thumbnail and the gap after it
  /// take across, and _rowTapWidth one of its buttons.
  static const _rowFixed = 68.0, _rowTapWidth = 25.0;

  static String _width(double w) =>
      w == w.roundToDouble() ? "${w.round()}" : w.toStringAsFixed(1);
}

/// _ThumbPainter draws one layer, alone, filling its tile.
class _ThumbPainter extends CustomPainter {
  final List<VectorDrawn> drawn;
  _ThumbPainter(this.drawn);

  @override
  void paint(Canvas canvas, Size size) =>
      paintVectorThumbnails(canvas, size, drawn);

  @override
  bool shouldRepaint(_ThumbPainter old) {
    if (old.drawn.length != drawn.length) return true;
    for (var i = 0; i < drawn.length; i++) {
      var a = old.drawn[i], b = drawn[i];
      if (!identical(a.style, b.style) ||
          a.members.length != b.members.length ||
          !identical(a.outline, b.outline)) {
        return true;
      }
    }
    return false;
  }
}

/// _WholePainter draws the whole drawing, filling its tile.
class _WholePainter extends CustomPainter {
  final VectorElement e;
  _WholePainter(this.e);

  @override
  void paint(Canvas canvas, Size size) => paintVector(
      canvas,
      (Offset.zero & size).deflate(3),
      e.copyWith(fit: VectorFit.contain),
      null);

  /// shouldRepaint is whether anything paintVector reads of the drawing
  /// has changed: where it sits on the page does not, and its fit is always
  /// contain here. A crop is never changed in place, so a new one is a
  /// change.
  @override
  bool shouldRepaint(_WholePainter old) =>
      !identical(old.e.shapes, e.shapes) ||
      old.e.tint != e.tint ||
      !identical(old.e.crop, e.crop) ||
      old.e.viewBox != e.viewBox ||
      old.e.assetId != e.assetId;
}
