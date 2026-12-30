import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:bruig/plugin_system/canvas/canvas_preferences.dart';
import 'package:bruig/plugin_system/canvas/model/sheet_formula.dart'
    show textFormat;
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/theming_system/theme_manager.dart';

// data_editor_shell.dart is the frame round a block of data being edited in
// an element panel (a chart's numbers, a table's cells): the text/grid
// switch, the height it is dragged to, the grip, and the line that sends
// the rows past the first few hundred to the Data Studio. Grid or text and
// each element's height are kept in CanvasPreferences (dataEditor); a
// height dragged this session is also kept here, as it is obeyed exactly
// where a kept one is only a floor (editorHeight).

const double _minHeight = 70;

/// _maxHeight is as tall as the box may get on its own: generous, since the
/// panel scrolls and a grid scrolling inside it fights it for the wheel.
const double _maxHeight = 1200;

/// editorHeight is how tall the box is: what was dragged this session, else
/// the larger of the rows it holds and [stored]. [stored] is a floor, not
/// the answer: one number shared by every table, so a height chosen for
/// three rows must not make twenty scroll. A drag is obeyed exactly.
double editorHeight({double? dragged, double? stored, double wanted = 0}) {
  if (dragged != null) return dragged.clamp(_minHeight, _maxHeight);
  var floor = stored ?? 132;
  return math.max(floor, wanted).clamp(_minHeight, _maxHeight);
}

/// editorRowsMost is the most rows an editor in a panel holds: as many as
/// anyone edits by hand there, and few enough to build at once. The rest
/// are edited in the Data Studio, which reads only the cells it shows.
const editorRowsMost = 200;

/// editorRowsBuilt is the most rows an editor's grid builds at once; past
/// it, rows are built as they scroll into its box.
const editorRowsBuilt = 40;

/// CanvasDataEditorShell is the frame; [text] and [grid] go in it.
class CanvasDataEditorShell extends StatefulWidget {
  /// remember names where this editor's chosen view is kept, so a chart and
  /// a table are switched separately.
  final String remember;

  /// scope is the element whose height is kept, by id: apart from
  /// [remember], since grid or text is per editor, height per content.
  final String scope;

  /// wanted is how tall the grid would be uncut: enough for every row. The
  /// box grows to it, up to [_maxHeight], until the grip is dragged.
  final double wanted;

  /// gridTooltip and textTooltip name the two views in the switch.
  final String gridTooltip;
  final String textTooltip;

  /// toolbar is whatever else belongs on the switch's line: the buttons that
  /// add a row, a column or a series.
  final List<Widget> toolbar;

  final Widget Function(BuildContext) text;
  final Widget Function(BuildContext) grid;

  /// below is drawn under the grip, for what describes the editor's contents
  /// rather than being part of them: a chart's series, say.
  final List<Widget> below;

  /// rows is how many rows the data has; past [editorRowsMost] the editor
  /// holds the first of them, and a line under it says so, with a button
  /// ([onOpenStudio]) to the Data Studio for the rest where there is a way
  /// there (none where it is null).
  final int rows;
  final VoidCallback? onOpenStudio;

  const CanvasDataEditorShell({
    required this.remember,
    this.scope = "",
    this.wanted = 0,
    required this.gridTooltip,
    required this.textTooltip,
    required this.text,
    required this.grid,
    this.toolbar = const [],
    this.below = const [],
    this.rows = 0,
    this.onOpenStudio,
    super.key,
  });

  @override
  State<CanvasDataEditorShell> createState() => _CanvasDataEditorShellState();
}

/// forgetDataEditorsForTest lets go of the heights dragged this session, as
/// a new run starts with none.
void forgetDataEditorsForTest() => _CanvasDataEditorShellState._dragged.clear();

class _CanvasDataEditorShellState extends State<CanvasDataEditorShell> {
  /// _dragged is each editor's height dragged this session, by kind and
  /// element (see editorHeight).
  static final Map<String, double> _dragged = {};

  /// _prefs is where grid or text and the heights are kept. With none (an
  /// editor shown on its own) grid or text lasts as long as the editor
  /// ([_gridHere]), and a height as long as the session.
  CanvasPreferences? get _prefs => context.read<CanvasPreferences?>();
  bool _gridHere = false;

  DataEditorKept get _kept =>
      _prefs?.dataEditor(widget.remember) ?? const DataEditorKept();

  bool get _grid => _prefs == null ? _gridHere : _kept.grid;

  /// _mine is where this editor's dragged height is kept: its kind and
  /// element.
  String get _mine => "${widget.remember}.${widget.scope}";

  double get _height => editorHeight(
        dragged: _dragged[_mine],
        stored: _kept.heights[widget.scope],
        wanted: widget.wanted,
      );

  /// _keepHeight writes the height down once a drag ends.
  void _keepHeight() => _prefs?.setDataEditor(widget.remember,
      _kept.copyWith(heights: {..._kept.heights, widget.scope: _height}));

  @override
  Widget build(BuildContext context) {
    var theme = ThemeNotifier.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(children: [
          CanvasIconButton(
            icon: _grid ? Icons.notes : Icons.grid_on,
            tooltip: _grid ? widget.textTooltip : widget.gridTooltip,
            active: _grid,
            onPressed: () {
              var grid = !_grid;
              _prefs?.setDataEditor(
                  widget.remember, _kept.copyWith(grid: grid));
              setState(() => _gridHere = grid);
            },
          ),
          ...widget.toolbar,
        ]),
        SizedBox(
          key: const ValueKey("dataEditorBody"),
          width: double.infinity,
          height: _height,
          child: _grid ? widget.grid(context) : widget.text(context),
        ),
        _grip(theme),
        if (widget.rows > editorRowsMost) _rest(theme),
        ...widget.below,
      ],
    );
  }

  /// _rest says the editor holds only the first rows, and where the rest are.
  Widget _rest(ThemeNotifier theme) {
    String n(int v) => textFormat(v.toDouble(), "#,##0");
    return Padding(
      key: const ValueKey("dataEditorRest"),
      padding: const EdgeInsets.only(bottom: 6),
      child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text("The first ${n(editorRowsMost)} of ${n(widget.rows)} rows.",
                style: TextStyle(
                    fontSize: 11, color: theme.colors.onSurfaceVariant)),
            if (widget.onOpenStudio case var open?)
              CanvasTextButton(
                key: const ValueKey("dataEditorRestOpen"),
                label: "The rest in the Data Studio",
                icon: Icons.table_view_outlined,
                onPressed: open,
              ),
          ]),
    );
  }

  /// _grip drags the editor taller or shorter.
  Widget _grip(ThemeNotifier theme) => MouseRegion(
        cursor: SystemMouseCursors.resizeRow,
        child: GestureDetector(
          key: const ValueKey("dataEditorGrip"),
          behavior: HitTestBehavior.opaque,
          onVerticalDragUpdate: (d) => setState(() {
            // Kept as it moves, not only at the end: a drag the surrounding
            // list wins ends as a cancel.
            _dragged[_mine] =
                (_height + d.delta.dy).clamp(_minHeight, _maxHeight);
          }),
          onVerticalDragEnd: (_) => _keepHeight(),
          onVerticalDragCancel: _keepHeight,
          child: SizedBox(
            height: 11,
            child: Center(
              child: Container(
                height: 3,
                width: 34,
                decoration: BoxDecoration(
                  color: theme.colors.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
        ),
      );
}
