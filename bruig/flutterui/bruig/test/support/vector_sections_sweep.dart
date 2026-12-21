import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/model/vector_drawn.dart';
import 'package:bruig/plugin_system/canvas/model/vector_groups.dart';
import 'package:bruig/plugin_system/canvas/model/vector_points.dart';
import 'package:bruig/plugin_system/canvas/model/vector_shapes.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_library.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_storage.dart';
import 'package:bruig/plugin_system/canvas/storage/font_files.dart';
import 'package:bruig/plugin_system/canvas/storage/saved_preset_store.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/drawing/vector_editing.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/sprite_frame_bounds.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/tablet_input.dart';

import 'canvas_app.dart';
import 'canvas_panel_helpers.dart';
import 'canvas_sidebar_host.dart';
import 'element_samples.dart';

// vector_sections_sweep.dart is every control of a drawing's panel pressed
// once, on the full drawing (element_samples' fullDrawing), with nothing in
// hand, with each tool in hand, with a shape picked and with a shape that
// is still text picked. For each control, the drawing changes where the
// control says it writes (a shape, every shape, the drawing as a whole), one
// undo puts it back exactly, and nothing throws or overruns. A setting of
// the tool in hand changes the tool, not the drawing, and makes no undo step.
//
// _rows is the table of what each control writes, by state and section. A
// control shown that has no row, or a row whose control is not shown, fails,
// so a control added to a drawing's panel must be added here.
//
// The states are swept a few to a test (_Group): the first of a group is
// swept whole, and each after it only for what it shows that the first does
// not, so a control shown in every state is pressed once. Each row starts
// from a fresh controller holding the drawing as it was, the state taken up
// again, so what one row set in hand or picked does not show in the next.
//
// The sections swept are the drawing's own: the quick strip, the layers,
// Content (the drawing, its tools and the tool's settings, the picked
// shape's colours, words, repeat and data) and the crop under Layout. Look,
// Layout's place and size, Motion and More are every element's, swept by
// canvas_panel_sweep_test.dart for what they show.

// ---- The states ----------------------------------------------------------

/// _doc holds a sheet, so a shape can be sized from it.
const _doc = CanvasDocument(frames: 96, frameRate: 24, sheets: [
  DataSheet(id: "s1", name: "Bench", cells: [
    ["Name", "Value"],
    ["Ada", "30"],
    ["Bo", "45"],
  ]),
]);

/// _full is fullDrawing with its box fitted to what it draws, as leaving it
/// fits it, so a state that leaves the drawing changes nothing.
final VectorElement _full = boxedToDrawing(fullDrawing(_doc));

/// The shapes of _full the states pick: the box (merged with the curve
/// into one layer), the curve, the text, the head with its hole combined
/// into it, the connector.
const _box = 0, _curve = 1, _text = 2, _head = 3, _link = 5;

/// _twoPoints are the curve's middle point, twice its line's width, and its
/// first, a line end: a point's own corner and end both show, and its own
/// thickness can be reset.
final _twoPoints = {VectorPick(_curve, 0, 1), VectorPick(_curve, 0, 0)};

/// _State is what is in hand and picked: [take] takes it up on a fresh
/// controller holding the drawing, selected.
class _State {
  final String name;
  final void Function(CanvasController c, String id) take;

  /// layersList opens the layers as a list, with each layer's own buttons,
  /// rather than as a strip.
  final bool layersList;

  /// fonts are the faces its rows lay text out in, read before it is
  /// taken up: a face read under the test's clock never arrives.
  final List<(String, int, bool)> fonts;

  /// failingYet says what is known to go wrong as its panel is built, a
  /// problem left out until it is put right.
  final String? failingYet;

  /// base is the state of its group whose controls it is swept beside: it
  /// is swept for what it shows that that one does not. Null for the
  /// group's first.
  final String? base;

  const _State(this.name, this.take,
      {this.layersList = false,
      this.fonts = const [],
      this.failingYet,
      this.base});
}

void _edit(CanvasController c, String id, VectorTool tool,
    {Set<VectorPick> points = const {}, int shape = -1}) {
  c.editVector(id);
  c.vectorTool = tool;
  if (shape >= 0) c.pickVectorShape(shape);
  if (points.isNotEmpty) c.pickVectorPoints(points);
}

final _none = _State("nothing in hand", (c, id) {});

final _textTool = _tool(VectorTool.text, "");

_State _tool(VectorTool tool, String what,
        {Set<VectorPick> points = const {},
        int shape = -1,
        void Function(CanvasController c)? then,
        bool layersList = false,
        List<(String, int, bool)> fonts = const [],
        String? failingYet,
        String? base}) =>
    _State(_named(tool, what), (c, id) {
      _edit(c, id, tool, points: points, shape: shape);
      then?.call(c);
    },
        layersList: layersList,
        fonts: fonts,
        failingYet: failingYet,
        base: base);

/// _textFonts are the faces the text's settings lay it out in when pressed:
/// as it is, at the first other weight, upright, and in the first other
/// font.
final _textFonts = [
  ("Inter", 700, true),
  ("Inter", 100, true),
  ("Inter", 700, false),
  (canvasFonts.firstWhere((f) => f != "Inter"), 700, true),
];

/// _Group is states swept in one test: the first whole, the rest for what
/// they add to it.
class _Group {
  final String name;
  final List<_State> states;

  /// sections are the sections swept.
  final List<String> sections;

  /// beside is a state of another group its first is swept beside, for
  /// what that one does not show; null to sweep the first whole.
  final _State? beside;
  const _Group(this.name, this.states, this.sections, {this.beside});
}

const _allSections = ["quick", "layers", "content", "crop"];

String _sectionKey(String section) => switch (section) {
      "quick" => "quickStrip",
      "layers" => "vectorLayers",
      "crop" => "vectorCropControls",
      var s => "elementSection-$s",
    };

List<_Group> _groups() => [
      _Group("nothing in hand", [_none], _allSections),
      _Group(
          "points picked",
          [
            _tool(VectorTool.select, ", two points picked",
                points: _twoPoints, layersList: true),
            _tool(VectorTool.pen, ", two points picked", points: _twoPoints),
            _tool(VectorTool.scale, ", two points picked", points: _twoPoints),
            _tool(VectorTool.align, ", three points picked",
                points: {..._twoPoints, const VectorPick(_curve, 0, 2)}),
            _tool(VectorTool.align, ", two points picked", points: _twoPoints),
            _tool(VectorTool.corner, ""),
            _tool(VectorTool.knife, ""),
            _tool(VectorTool.boolean, ", the head and the box combining",
                then: (c) => c
                  ..toggleCombining(_head)
                  ..toggleCombining(_box)),
          ],
          _allSections),
      _Group(
          "a shape picked",
          [
            _tool(VectorTool.select, ", the box picked", shape: _box),
            _tool(VectorTool.selectShapes, ", the connector picked",
                then: (c) => c.pickVectorItem((shape: _link, part: 0))),
            _tool(VectorTool.selectShapes, ", the text and the head picked",
                then: (c) => c.pickVectorItems(
                    {(shape: _text, part: 0), (shape: _head, part: 0)})),
            _tool(VectorTool.tint, ""),
            _tool(VectorTool.shadow, ""),
            _tool(VectorTool.highlight, ""),
            _tool(VectorTool.eraser, ""),
          ],
          _allSections),
      _Group(
          "shapes and the pencil",
          [
            _tool(VectorTool.shapes, ", a box"),
            _tool(VectorTool.shapes, ", a star",
                then: (c) => c.vectorShapeKind = VectorShapeKind.star),
            _tool(VectorTool.shapes, ", a rounded box",
                then: (c) => c.vectorShapeKind = VectorShapeKind.roundedBox),
            _tool(VectorTool.shapes, ", a line",
                then: (c) => c.vectorShapeKind = VectorShapeKind.line),
            _tool(VectorTool.pencil, ""),
            _tool(VectorTool.pencil, ", quick fill on, pressure and a nib",
                base: _named(VectorTool.pencil, ""), then: (c) {
              c.vectorQuickFill = true;
              c.vectorBrush =
                  c.vectorBrush.copyWith(pressure: true, nib: 0.5, fill: true);
            }),
          ],
          _allSections),
      _Group(
          "text",
          [
            _textTool,
            _tool(VectorTool.text, ", the text picked",
                shape: _text, fonts: _textFonts),
          ],
          _allSections),
      _Group(
          "bones",
          [
            _tool(VectorTool.bones, ", rigging"),
            _tool(VectorTool.bones, ", rigging, a bone picked",
                base: _named(VectorTool.bones, ", rigging"),
                then: (c) => c.pickBone("b2")),
            _tool(VectorTool.bones, ", painting weights",
                then: (c) => c.vectorBonePaint = true),
            _tool(VectorTool.bones, ", posing",
                then: (c) => c.vectorBoneRig = false),
            _tool(VectorTool.bones, ", posing, the neck picked",
                base: _named(VectorTool.bones, ", posing"), then: (c) {
              c.vectorBoneRig = false;
              c.pickBone("b2");
            }),
          ],
          _allSections,
          beside: _textTool),
    ];

/// VectorPanelState is a state the sweep opens, for what its panel shows to
/// be kept (canvas_vector_panel_keys_test.dart): the drawing on its canvas,
/// and [take], which takes the state up on a controller with it selected.
/// [failingYet] says what is known to go wrong as its panel is built.
typedef VectorPanelState = ({
  String name,
  CanvasDocument document,
  String id,
  void Function(CanvasController c) take,
  String? failingYet,
});

/// vectorPanelStates are every state the sweep opens.
List<VectorPanelState> vectorPanelStates() => [
      for (var g in _groups())
        for (var s in g.states)
          (
            name: "Vector, every part used, ${s.name}",
            document: _doc.addElement(_full),
            id: _full.id,
            take: (c) {
              keepSection("vectorLayersList", s.layersList);
              s.take(c, _full.id);
            },
            failingYet: s.failingYet,
          ),
    ];

// ---- Where a control writes ----------------------------------------------

/// _At is where a control writes.
enum _At {
  /// drawing is the drawing: [_Lands.read] says what of it, and
  /// [_Lands.keep] puts that back, after which it must be as it was.
  drawing,

  /// hand is the tool in hand's settings, or what is picked, kept by the
  /// controller: no undo.
  hand,

  /// shown is only what the panel shows: nothing is written.
  shown,

  /// off is a control shown but not to be pressed here.
  off,

  /// asks opens a file picker or a dialog, which a widget test cannot
  /// answer: it is not pressed.
  asks,
}

/// _Lands is where a control writes and what of it, how to read it, and
/// how to put it back for the check that nothing else changed.
class _Lands {
  final _At at;
  final String what;
  final Object? Function(CanvasController c, VectorElement e)? read;
  final VectorElement Function(VectorElement after, VectorElement before)? keep;
  const _Lands(this.at, this.what, [this.read, this.keep]);
}

/// _shape is shape [i]'s [what]: the rest of the drawing stays as it was,
/// but for the shapes at [also] (a connector that holds it by name).
_Lands _shape(int i, String what, Object? Function(VectorShape s) read,
        {Set<int> also = const {}}) =>
    _Lands(_At.drawing, "shape $i's $what", (c, e) => read(e.shapes![i]),
        (after, before) => _withShapes(after, before, {i, ...also}));

/// _shapes is every shape's [what]: the drawing's own settings stay.
_Lands _shapes(String what, Object? Function(VectorShape s) read) => _Lands(
    _At.drawing,
    "every shape's $what",
    (c, e) => [for (var s in e.shapes!) read(s)],
    (after, before) => after.copyWith(shapes: before.shapes));

/// _fillable are the shapes of _full a fill colour reaches with none picked:
/// the box, the text, the head, its hole and the words alone; not the open
/// curve, nor the connector.
const _fillable = {_box, _text, _head, 4, 6};

/// _fill is the picked shape's fill, or with none picked the fill of every
/// shape that can hold one (_fillable).
_Lands get _fill => _picked("fill", (s) => s.fill?.toARGB32(), none: _fillable);

/// _picked is the picked shape's [what], or with none picked every shape's
/// (or only those at [none]), as the shape's colours and settings write.
_Lands _picked(String what, Object? Function(VectorShape s) read,
    {Set<int>? none}) {
  int? one(CanvasController c, VectorElement e) =>
      c.vectorShape >= 0 && c.vectorShape < e.shapes!.length
          ? c.vectorShape
          : null;
  late CanvasController seen;
  var every = none == null ? "every shape's" : "shapes ${none.join(", ")}'s";
  return _Lands(_At.drawing, "the picked shape's (or $every) $what", (c, e) {
    seen = c;
    return switch (one(c, e)) {
      var i? => read(e.shapes![i]),
      null => [
          for (var (i, s) in e.shapes!.indexed)
            if (none == null || none.contains(i)) read(s)
        ],
    };
  },
      (after, before) => switch (one(seen, before)) {
            var i? => _withShapes(after, before, {i}),
            null => none == null
                ? after.copyWith(shapes: before.shapes)
                : _withShapes(after, before, none),
          });
}

/// _withShapes is [after] with the shapes at [at] as [before] had them.
VectorElement _withShapes(
        VectorElement after, VectorElement before, Set<int> at) =>
    after.shapes!.length != before.shapes!.length
        ? after
        : after.copyWith(shapes: [
            for (var (j, s) in after.shapes!.indexed)
              at.contains(j) ? before.shapes![j] : s,
          ]);

/// _layer is [what] of the shapes of the layer starting at [start].
_Lands _layer(int start, String what, Object? Function(VectorShape s) read) {
  Set<int> span(VectorElement e) {
    var row = rowOf(e, start)!;
    return {for (var i = row.start; i < row.end; i++) i};
  }

  return _Lands(
      _At.drawing,
      "layer $start's $what",
      (c, e) => [for (var i in span(e)) read(e.shapes![i])],
      (after, before) => _withShapes(after, before, span(before)));
}

/// _points is [what] of the points picked.
_Lands _points(String what, Object? Function(VectorNode n) read) {
  late Set<VectorPick> picks;
  return _Lands(_At.drawing, "the picked points' $what", (c, e) {
    picks = c.vectorPicks;
    return [
      for (var p in picks)
        if (vectorNodeAt(e, p) case var n?) read(n)
    ];
  }, (after, before) {
    var e = after;
    for (var p in picks) {
      e = withVectorNode(e, p, vectorNodeAt(before, p)!);
    }
    return e;
  });
}

/// _whole is the drawing's own [what], read by [read] and put back by
/// [keep].
_Lands _whole(
        String what,
        Object? Function(VectorElement e) read,
        VectorElement Function(VectorElement after, VectorElement before)
            keep) =>
    _Lands(_At.drawing, "the drawing's $what", (c, e) => read(e), keep);

_Lands get _fit => _whole("fit", (e) => e.fit.name,
    (after, before) => after.copyWith(fit: before.fit));

_Lands get _tint => _whole("tint", (e) => e.tint?.toARGB32(),
    (after, before) => after.copyWith(tint: before.tint));

/// _crop is the drawing's crop, its box trimmed with it.
_Lands get _crop => _whole(
    "crop",
    (e) => e.crop.toJson(),
    (after, before) => after.copyWith(crop: before.crop).withBase(
        x: before.base.x,
        y: before.base.y,
        width: before.base.width,
        height: before.base.height) as VectorElement);

_Lands _bones(String what) => _whole(
    "bones' $what",
    (e) => [for (var b in e.bones) b.toJson()],
    (after, before) => after.copyWith(bones: before.bones));

_Lands get _pose => _whole("pose", (e) => e.pose.toJson(),
    (after, before) => after.copyWith(pose: before.pose));

/// _renamed is shape [i]'s name, and the connector that holds it by name.
_Lands _renamed(int i) =>
    _shape(i, "name, and the connector's hold on it", (s) => s.name,
        also: {_link});

/// _drawn is a change to the shapes as a whole (one taken out, copied,
/// added, reordered): the drawing's own settings stay.
_Lands _drawn(String what) => _Lands(
    _At.drawing,
    what,
    (c, e) => jsonEncode([for (var s in e.shapes!) s.toJson()]),
    (after, before) => after.copyWith(shapes: before.shapes));

/// _all is a change that may reach anything of the drawing.
_Lands _all(String what) => _Lands(_At.drawing, what,
    (c, e) => jsonEncode(e.toJson()), (after, before) => before);

_Lands _hand(String what, Object? Function(CanvasController c) read) =>
    _Lands(_At.hand, "in hand: $what", (c, e) => read(c));
_Lands _shown(String what) => _Lands(_At.shown, "shows $what");
_Lands _off(String why) => _Lands(_At.off, "off: $why");
_Lands _asks(String what) => _Lands(_At.asks, "asks $what");

/// _Row is one control of one section in one state: what it should change.
/// [control] is its key, or "~Type:words" for one with none.
class _Row {
  final String state, section, control;
  final _Lands lands;

  /// disk is whether what it does waits on the disk, given real time to.
  final bool disk;
  const _Row(this.state, this.section, this.control, this.lands,
      {this.disk = false});
}

// ---- The table -----------------------------------------------------------

/// _named is the state with [tool] in hand, as _tool names it.
String _named(VectorTool tool, String what) => "the ${tool.label} tool$what";

List<_Row> _rows() {
  var plain = "nothing in hand";
  var points = _named(VectorTool.select, ", two points picked");
  var box = _named(VectorTool.select, ", the box picked");
  var shapes = _named(VectorTool.shapes, ", a box");
  var text = _named(VectorTool.text, "");
  return [
    // With nothing in hand: the quick strip, the drawing, the shapes'
    // colours (every shape's, with none picked), the crop and the layers
    // as a strip.
    ..._drawingRows(plain, editing: false),
    ..._paintRows(plain, open: true),
    ..._cropRows(plain),
    ..._stripRows(plain),

    // Two of the curve's points picked: their handles, their own end and
    // corner, the curve's colours and words, and the layers as a list.
    ..._drawingRows(points),
    ..._paintRows(points, open: true, heads: true, added: true),
    ..._extrasRows(points, all: false),
    ..._cropRows(points),
    ..._listRows(points),
    ..._handleRows(points),
    _Row(points, "content", "vectorPointCap",
        _points("own line end", (n) => n.cap?.name)),
    _Row(points, "content", "vectorPointJoin",
        _points("own corner", (n) => n.join?.name)),
    for (var key in ["vectorPointWidth", "vectorPointWidthReset"])
      _Row(_named(VectorTool.scale, ", two points picked"), "content", key,
          _points("thickness", (n) => n.width)),
    // Two points line up but cannot be spread: that takes one between.
    for (var (points, spreads) in [("three", true), ("two", false)])
      for (var how in [
        "left",
        "centreX",
        "right",
        "top",
        "centreY",
        "bottom",
        "spreadX",
        "spreadY"
      ])
        _Row(
            _named(VectorTool.align, ", $points points picked"),
            "content",
            "vectorAlign-$how",
            spreads || !how.startsWith("spread")
                ? _points("places", (n) => [n.x, n.y])
                : _off("fewer than three points are picked")),
    for (var tool in [VectorTool.corner, VectorTool.knife])
      _Row(_named(tool, ""), "content", "vectorFill", _fill),
    _Row(_named(VectorTool.corner, ""), "content", "vectorCornerRound",
        _hand("the corner's shape", (c) => c.vectorCornerRound)),
    _Row(_named(VectorTool.corner, ""), "content", "vectorCornerSize",
        _hand("the corner's size", (c) => c.vectorCornerSize)),
    _Row(_named(VectorTool.knife, ""), "content", "vectorKnifeGap",
        _hand("the knife's gap", (c) => c.vectorKnifeGap)),
    ..._combineRows(
        _named(VectorTool.boolean, ", the head and the box combining")),

    // The box picked: its colours, its words, repeat and data, the layers
    // as a strip; the points' handles shown faint, with no points picked.
    ..._drawingRows(box),
    ..._paintRows(box, open: false),
    ..._extrasRows(box, all: true),
    ..._cropRows(box),
    ..._layersRows(box, lit: true),
    _Row(box, "layers", "vectorLayerName-0", _renamed(0)),
    for (var key in [
      "vectorHandles",
      "vectorHandleDrag",
      "vectorHandleSnap",
      "vectorHandlesEven"
    ])
      _Row(box, "content", key, _off("no points picked: shown faint")),
    ..._connectorRows(),
    for (var tool in [VectorTool.tint, VectorTool.shadow, VectorTool.highlight])
      ..._brushRows(_named(tool, ""), colour: tool == VectorTool.tint),
    ..._eraserRows(_named(VectorTool.eraser, "")),

    // The shapes tool with a box, a star, a rounded box and a line in hand.
    ..._drawingRows(shapes),
    ..._paintRows(shapes, open: true),
    ..._cropRows(shapes),
    ..._stripRows(shapes, whole: true),
    ..._shapeToolRows(),
    ..._pencilRows(_named(VectorTool.pencil, ""), more: false),
    ..._pencilRows(
        _named(VectorTool.pencil, ", quick fill on, pressure and a nib"),
        more: true),

    // The text tool with nothing picked, then with the text picked; the
    // bones in each of their modes.
    ..._drawingRows(text),
    ..._paintRows(text, open: true),
    ..._cropRows(text),
    ..._stripRows(text, whole: true),
    ..._textRows(text, picked: false),
    ..._textRows(_named(VectorTool.text, ", the text picked"), picked: true),
    ..._boneRows(),
  ];
}

/// _drawingRows are the quick strip's fit, the drawing's own controls and
/// the tools, in [state].
List<_Row> _drawingRows(String state, {bool editing = true}) => [
      _Row(state, "quick", "quickVectorFit", _fit),
      _Row(state, "content", "vectorChoose", _asks("for a drawing file")),
      _Row(state, "content", "vectorRecent",
          _asks("for one of the drawings used before")),
      _Row(state, "content", "vectorPlaceInside",
          _asks("for a drawing to place inside")),
      _Row(state, "content", "vectorFit", _fit),
      _Row(state, "content", "vectorTint", _tint),
      _Row(state, "content", "vectorTintOff", _tint),
      _Row(state, "content", "vectorRevert",
          _asks("whether to put the file's drawing back")),
      _Row(
          state,
          "content",
          "vectorTools",
          _hand("the tool, the drawing open",
              (c) => "${c.vectorEditing} ${c.vectorTool.name}")),
    ];

/// _paintRows are the shape's colours and line, and [open]'s line ends
/// and arrowheads; [added] where the shape shown has no fill, so Add fill
/// shows; [heads] where it has heads, so their size shows.
List<_Row> _paintRows(String state,
    {required bool open, bool heads = false, bool added = false}) {
  _Row r(String key, _Lands lands) => _Row(state, "content", key, lands);
  return [
    if (!added) r("vectorFill", _fill),
    r("vectorFillOn", _picked("fill", (s) => s.fill?.toARGB32())),
    r("vectorStroke", _picked("line", (s) => s.stroke?.toARGB32())),
    r("vectorStrokeWidth", _picked("line's width", (s) => s.strokeWidth)),
    r("vectorStrokeOn", _picked("line", (s) => s.stroke?.toARGB32())),
    if (open) ...[
      r("vectorCap", _picked("line ends", (s) => s.cap.name)),
      r("vectorHeadStart", _picked("start", (s) => s.headStart.name)),
      r("vectorHeadEnd", _picked("end", (s) => s.headEnd.name)),
    ],
    if (heads) r("vectorHeadSize", _picked("heads' size", (s) => s.headSize)),
    r("vectorJoin", _picked("line corners", (s) => s.join.name)),
    r("vectorDash", _picked("dashes", (s) => s.dash)),
  ];
}

/// _extrasRows are the picked shape's words, repeat and data: [all] where
/// it has them all, so each one's settings show.
List<_Row> _extrasRows(String state, {required bool all}) {
  _Row r(String key, _Lands lands) => _Row(state, "content", key, lands);
  _Lands label(String what, Object? Function(VectorLabel? l) read) =>
      _picked("words' $what", (s) => read(s.label));
  _Lands repeat(String what, Object? Function(VectorRepeat? r) read) =>
      _picked("repeat's $what", (s) => read(s.repeat));
  _Lands bind(String what, Object? Function(VectorBind? b) read) =>
      _picked("data's $what", (s) => read(s.bind));
  return [
    r("vectorLabelText", label("text", (l) => l?.text)),
    r("vectorRepeatCount", repeat("count", (r) => r?.count)),
    r("vectorBindSheet", bind("sheet", (b) => b?.sheet)),
    if (all) ...[
      r("vectorLabelSize", label("size", (l) => l?.size)),
      r("vectorLabelColour", label("colour", (l) => l?.color?.toARGB32())),
      r("vectorLabelAlign", label("alignment", (l) => l?.align.name)),
      r("vectorRepeatCols", repeat("columns", (r) => r?.columns)),
      r("vectorRepeatStep", repeat("step", (r) => r?.step.dx)),
      r("vectorRepeatRow", repeat("row step", (r) => r?.rowStep)),
      r("vectorRepeatEach", repeat("frames each", (r) => r?.each)),
      r("vectorBindCell", bind("cell", (b) => b?.cell)),
      r("vectorBindMax", bind("full value", (b) => b?.max)),
      r("vectorBindAxis", bind("axis", (b) => b?.vertical)),
    ],
  ];
}

List<_Row> _cropRows(String state) => [
      for (var side in ["Left", "Top", "Right", "Bottom", "Whole"])
        _Row(state, "crop", "vectorCrop$side", _crop),
    ];

/// _starts are where each layer of the full drawing starts: the box with
/// the curve merged into it, the text, the head with its hole, the
/// connector, the hidden words.
const _starts = [0, 2, 3, 5, 6];

/// _layersRows are the layers' head, the same as a strip or a list.
List<_Row> _layersRows(String state, {required bool lit, bool whole = false}) {
  _Row r(String key, _Lands lands) => _Row(state, "layers", key, lands);
  return [
    r("vectorLayersOpen", _shown("the layers as a list or a strip")),
    r("vectorLayersBackdrop",
        _hand("the layers' backdrop", (c) => spriteThumbBackdrop.value.name)),
    r("vectorLayersSolo", _hand("solo", (c) => c.vectorSolo)),
    r(
        "vectorLayersDelete",
        lit
            ? _drawn("the picked layer taken out")
            : _off("no layer is picked")),
    r("vectorLayersAdd", _shown("what a layer is made with")),
    r("vectorLayersPickSeveral",
        _hand("picking several", (c) => c.vectorPickSeveral)),
    r("vectorLayersMerge", _off("fewer than two layers are picked")),
    r(
        "vectorLayerAll",
        whole
            ? _shown("the whole drawing, already picked")
            : _hand("the whole drawing picked",
                (c) => "${c.vectorEditing} ${c.vectorShape}")),
    for (var start in _starts)
      r(
          "vectorLayer-$start",
          _hand("layer $start picked",
              (c) => "${c.vectorEditing} ${c.vectorShape}")),
  ];
}

/// _stripRows are the layers as a strip: [whole] where the drawing is open
/// with no layer picked, so picking it all again changes nothing.
List<_Row> _stripRows(String state, {bool whole = false}) =>
    _layersRows(state, lit: false, whole: whole);

/// _listRows are the layers as a list, the merged one lit: its own
/// buttons, and every layer's lock and eye.
List<_Row> _listRows(String state) {
  _Row r(String key, _Lands lands) => _Row(state, "layers", key, lands);
  return [
    ..._layersRows(state, lit: true),
    r("vectorLayerName-0", _renamed(0)),
    r("vectorLayerUp-0", _drawn("the merged layer moved up")),
    r("vectorLayerDown-0", _off("the merged layer is at the back")),
    r("vectorLayerSplit", _layer(0, "layer", (s) => s.layer)),
    r("vectorLayerDuplicate", _drawn("the merged layer copied")),
    r("vectorLayerDelete", _drawn("the merged layer taken out")),
    for (var start in _starts) ...[
      r("vectorLayerLock-$start", _layer(start, "lock", (s) => s.locked)),
      r("vectorLayerShow-$start", _layer(start, "eye", (s) => s.hidden)),
    ],
  ];
}

/// _handleRows are the picked points' handles.
List<_Row> _handleRows(String state) {
  _Row r(String key, _Lands lands) => _Row(state, "content", key, lands);
  return [
    r("vectorHandles", _points("handles", (n) => [n.smooth, n.mirrored])),
    r("vectorHandleDrag",
        _hand("what dragging a handle changes", (c) => c.vectorHandleDrag)),
    r("vectorHandleSnap", _hand("handles snapping", (c) => c.vectorHandleSnap)),
    r(
        "vectorHandlesEven",
        _points("handles",
            (n) => [n.inX, n.inY, n.outX, n.outY].map((v) => v.round()))),
  ];
}

List<_Row> _combineRows(String state) {
  _Row r(String key, _Lands lands) => _Row(state, "content", key, lands);
  return [
    for (var op in ["unite", "subtract", "intersect", "exclude"])
      r("vectorCombine-$op", _drawn("the head and the box combined")),
    r("vectorSeparate", _drawn("the head and its hole separated")),
    r("vectorFill", _fill),
  ];
}

List<_Row> _connectorRows() {
  var link = _named(VectorTool.selectShapes, ", the connector picked");
  _Row r(String key, _Lands lands) => _Row(link, "content", key, lands);
  return [
    r("vectorConnectRoute",
        _shape(_link, "route", (s) => s.connect?.route.name)),
    r("vectorConnectLabel", _shape(_link, "words", (s) => s.label?.text)),
    r("vectorCap", _picked("line ends", (s) => s.cap.name)),
    r("vectorHeadStart", _picked("start", (s) => s.headStart.name)),
    r("vectorHeadEnd", _picked("end", (s) => s.headEnd.name)),
    r("vectorHeadSize", _picked("heads' size", (s) => s.headSize)),
    _Row(link, "layers", "vectorLayerName-5",
        _shape(_link, "name", (s) => s.name)),
    _Row(_named(VectorTool.selectShapes, ", the text and the head picked"),
        "content", "vectorConnect", _drawn("a connector added")),
  ];
}

/// _openRows are the line ends and heads of every shape, shown with no
/// shape picked where the box picked hid them.
List<_Row> _openRows(String state) => [
      _Row(state, "content", "vectorCap",
          _picked("line ends", (s) => s.cap.name)),
      _Row(state, "content", "vectorHeadStart",
          _picked("start", (s) => s.headStart.name)),
      _Row(state, "content", "vectorHeadEnd",
          _picked("end", (s) => s.headEnd.name)),
    ];

List<_Row> _brushRows(String state, {required bool colour}) {
  _Row r(String key, _Lands lands) => _Row(state, "content", key, lands);
  return [
    if (colour)
      r("vectorTintColour", _hand("the tint", (c) => c.vectorTint.toJson())),
    r("vectorTintLine", _hand("tinting lines", (c) => c.vectorTintLine)),
    r("vectorTintFill", _hand("tinting fills", (c) => c.vectorTintFill)),
    r("vectorBrushSize", _hand("the brush's size", (c) => c.vectorBrushSize)),
    r("vectorBrushSoft", _hand("the brush's edge", (c) => c.vectorBrushSoft)),
    r("vectorTintClear", _shapes("tints", (s) => s.tints.length)),
    ..._openRows(state),
  ];
}

List<_Row> _eraserRows(String state) {
  _Row r(String key, _Lands lands) => _Row(state, "content", key, lands);
  return [
    r("vectorEraseWhole",
        _hand("rubbing out or whole lines", (c) => c.vectorEraseWhole)),
    r("vectorEraseSize", _hand("the eraser's size", (c) => c.vectorEraseSize)),
    r("vectorEraseSoft", _hand("the eraser's edge", (c) => c.vectorEraseSoft)),
    r("vectorEraseLine", _hand("rubbing out lines", (c) => c.vectorEraseLine)),
    r("vectorEraseFill", _hand("rubbing out fills", (c) => c.vectorEraseFill)),
    r("vectorEraseClear", _shapes("rub-outs", (s) => s.erasures.length)),
    ..._openRows(state),
  ];
}

List<_Row> _shapeToolRows() {
  var box = _named(VectorTool.shapes, ", a box");
  _Row r(String state, String key, _Lands lands) =>
      _Row(state, "content", key, lands);
  _Lands kind = _hand("the shape to draw", (c) => c.vectorShapeKind);
  return [
    for (var k in VectorShapeKind.values)
      r(
          box,
          "vectorShape-${k.name}",
          k == VectorShapeKind.box
              ? _shown("the shape already in hand")
              : kind),
    r(box, "vectorShapeFillOn", _hand("a fill", (c) => c.vectorShapeFill)),
    r(box, "vectorShapeFill", _hand("the fill", (c) => c.vectorShapeFill)),
    r(box, "vectorShapeLineOn", _hand("a line", (c) => c.vectorShapeLine)),
    r(box, "vectorShapeLine", _hand("the line", (c) => c.vectorShapeLine)),
    r(box, "vectorShapeWidth",
        _hand("the line's width", (c) => c.vectorShapeWidth)),
    r(_named(VectorTool.shapes, ", a star"), "vectorShapeSides",
        _hand("the points", (c) => c.vectorShapeSides)),
    r(_named(VectorTool.shapes, ", a star"), "vectorStarInner",
        _hand("the star's depth", (c) => c.vectorStarInner)),
    r(_named(VectorTool.shapes, ", a rounded box"), "vectorShapeCorner",
        _hand("the corners", (c) => c.vectorShapeCorner)),
  ];
}

/// _pencilRows are the pencil's brush and pen: [more] with quick fill on,
/// pressure and a nib, so the gap and the nib's angle show.
List<_Row> _pencilRows(String state, {required bool more}) {
  _Row r(String key, _Lands lands, {bool disk = false}) =>
      _Row(state, "content", key, lands, disk: disk);
  _Lands brush(String what) =>
      _hand("the brush's $what", (c) => c.vectorBrush.toJson());
  return [
    if (!more) ...[
      r("vectorBrush", brush("choice")),
      r("vectorBrushLine", brush("line")),
      r("vectorBrushFill", brush("fill")),
      r("vectorBrushWidth", brush("size")),
      r("vectorBrushOpacity", brush("opacity")),
      r("vectorBrushSmoothing", brush("steadying")),
      r("vectorBrushPressure", brush("pressure")),
      r("vectorBrushThinnest", brush("lightest")),
      r("vectorBrushCurve", brush("firmness")),
      r("vectorBrushTaperIn", brush("taper in")),
      r("vectorBrushTaperOut", brush("taper out")),
      r("vectorBrushTilt", brush("tilt")),
      r("vectorBrushNib", brush("nib")),
      r("vectorBrushFlat", brush("ends")),
      r("vectorBrushName", brush("name")),
      r(
          "vectorBrushSave",
          _hand(
              "the brush, saved under its name", (c) => c.vectorBrush.toJson()),
          disk: true),
      r("vectorPencilColour",
          _hand("the line's colour", (c) => c.vectorPencilColour)),
      r("vectorPencilFill",
          _hand("the fill's colour", (c) => c.vectorPencilFill)),
      r("vectorQuickFill", _hand("quick fill", (c) => c.vectorQuickFill)),
      r("vectorMirrorAcross",
          _hand("the mirror across", (c) => c.vectorMirrorAcross)),
      r("vectorMirrorDown",
          _hand("the mirror down", (c) => c.vectorMirrorDown)),
      r("vectorPencilPoints",
          _hand("the points shown", (c) => c.vectorPencilPoints)),
      r("vectorReadTablet",
          _hand("reading the tablet", (c) => TabletInput.instance.reading)),
      for (var i = 0; i < 3; i++)
        r("vectorStylus-$i",
            _hand("the pen's button ${i + 1}", (c) => c.stylusButtons[i])),
      r("vectorStylusEraser",
          _hand("the pen's other end", (c) => c.stylusEraser)),
    ] else ...[
      r("vectorFillGap", _hand("quick fill's gap", (c) => c.vectorFillGap)),
      r("vectorBrushNibAngle", brush("nib's angle")),
      // With a fill, the line beside the brush's shape too.
      r("vectorBrushLineMore", brush("line")),
    ],
  ];
}

/// _textRows are the text tool's type and colour: in hand with nothing
/// picked, and laid on the text with it [picked].
List<_Row> _textRows(String state, {required bool picked}) {
  _Row r(String key, _Lands lands) => _Row(state, "content", key, lands);
  _Lands type(String what) => picked
      ? _shape(_text, "text's $what", (s) => s.liveText?.toJson())
      : _hand("the type's $what", (c) => c.vectorTextStyle.toJson());
  return [
    r("vectorTextFont", type("font")),
    r("vectorTextWeight", type("weight")),
    r("vectorTextItalic", type("slant")),
    r("vectorTextSize", type("size")),
    r("vectorTextSpacing", type("spacing")),
    r("vectorTextLeading", type("line spacing")),
    for (var a in VectorTextAlign.values)
      r(
          "vectorTextAlign-${a.name}",
          !picked && a == VectorTextAlign.left
              ? _shown("the alignment already set")
              : type("alignment")),
    r(
        "vectorTextColour",
        picked
            ? _shape(_text, "colour", (s) => s.fill?.toARGB32())
            : _hand("the text's colour", (c) => c.vectorTextColour)),
    if (picked) ...[
      ..._extrasRows(state, all: false),
      _Row(state, "layers", "vectorLayerName-2",
          _shape(_text, "name", (s) => s.name)),
    ],
  ];
}

List<_Row> _boneRows() {
  var rig = _named(VectorTool.bones, ", rigging");
  var rigPicked = _named(VectorTool.bones, ", rigging, a bone picked");
  var paint = _named(VectorTool.bones, ", painting weights");
  var pose = _named(VectorTool.bones, ", posing");
  var posePicked = _named(VectorTool.bones, ", posing, the neck picked");
  _Row r(String state, String key, _Lands lands) =>
      _Row(state, "content", key, lands);
  _Lands mode = _hand(
      "rig, paint or pose", (c) => "${c.vectorBoneRig} ${c.vectorBonePaint}");
  return [
    r(rig, "vectorBoneMode", mode),
    r(rig, "vectorBoneEndChain", _off("no chain is under way")),
    r(rig, "vectorBoneTie", _hand("tying as drawn", (c) => c.vectorBoneTie)),
    r(rig, "vectorBoneTieAll", _shapes("bone", (s) => s.bone)),
    r(rig, "vectorBoneTieNearest", _shapes("bone", (s) => s.bone)),
    r(rigPicked, "vectorBoneName-b2", _bones("names")),
    r(rigPicked, "vectorBoneSmooth", _bones("bends")),
    r(rigPicked, "vectorBoneLimited", _bones("limits")),
    r(rigPicked, "vectorBoneMin", _bones("limits")),
    r(rigPicked, "vectorBoneMax", _bones("limits")),
    r(rigPicked, "vectorBoneDelete", _all("the neck taken out")),
    r(paint, "vectorBoneBrush", _hand("the brush", (c) => c.vectorBoneBrush)),
    r(paint, "vectorBoneBrushStrength",
        _hand("the brush's strength", (c) => c.vectorBoneBrushStrength)),
    r(paint, "vectorBoneBrushErase",
        _hand("taking pull away", (c) => c.vectorBoneBrushErase)),
    r(paint, "vectorBoneClearWeights", _shapes("weights", (s) => s.weights)),
    r(paint, "vectorBonePaintBone",
        _hand("the bone painted", (c) => c.vectorBonePicked)),
    r(pose, "vectorBoneSmoothAll", _bones("bends")),
    r(pose, "vectorBoneReset", _pose),
    r(
        pose,
        "vectorBoneKeepPose",
        _whole("kept poses", (e) => e.poses.keys.toList(),
            (after, before) => after.copyWith(poses: before.poses))),
    r(pose, "vectorBoneUsePose-Wave", _pose),
    r(pose, "vectorBoneBake", _all("the drawing kept as posed")),
    // Flipped, the limb bends the other way there and then: its pose too.
    r(
        posePicked,
        "vectorBoneFlip",
        _whole(
            "bones' bends and pose",
            (e) => [for (var b in e.bones) b.flip],
            (after, before) =>
                after.copyWith(bones: before.bones, pose: before.pose))),
    r(
        posePicked,
        "vectorBonePin",
        _whole("pins", (e) => e.pins.toList(),
            (after, before) => after.copyWith(pins: before.pins))),
  ];
}

// ---- Finding and pressing controls ---------------------------------------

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
/// fold, a "more" group's button, a tool's tile (its shelf is the control).
const _unswept = [
  "section-",
  "sectionFold-",
  "tilesFold-",
  "vectorTool-",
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
  return key.isNotEmpty ? key : "~${_typeName(w)}:${_wordsOf(w)}";
}

/// _Found is a control shown, and whether something over it lets no press
/// through (a tool's settings shown faint until points are picked).
typedef _Found = ({Element el, bool held});

/// _controls are the controls shown in each section, by section and id,
/// found in one walk of what is shown. A section inside another is in both.
Map<String, Map<String, _Found>> _controls() {
  var sectionOf = {for (var s in _allSections) _sectionKey(s): s};
  var found = <String, Map<String, _Found>>{};
  var inside = <Map<String, _Found>>[];
  var held = 0;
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
    if (w is IgnorePointer && w.ignoring) {
      held++;
      el.visitChildren(visit);
      held--;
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
    } else if ((w is InkWell || w is Listener) &&
        key.isNotEmpty &&
        !_unswept.any(key.startsWith)) {
      // A layer's row is pressed to pick it, and holds buttons of its own.
      id = key;
    }
    if (id != null) {
      for (var controls in inside) {
        controls[id] = (el: el, held: held > 0);
      }
    }
    if (!leaf) el.visitChildren(visit);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(visit);
  return found;
}

/// _resetGlobals puts back what the panel keeps outside the controller: the
/// layers' thumbnail backdrop and whether the tablet is read.
void _resetGlobals() {
  spriteThumbBackdrop.value = ThumbBackdrop.values.first;
  TabletInput.instance.reading = _tabletReading;
}

final bool _tabletReading = TabletInput.instance.reading;

/// _enter makes a fresh controller holding the drawing as it was, takes up
/// [state] on it, and builds the panel afresh with every section and "more"
/// group open. With [fresh] false the panel is the one already up given the
/// new controller, which costs a fraction of building it afresh; what its
/// widgets hold of their own (an Add strip opened, say) stays.
Future<CanvasController> _enter(WidgetTester tester, _State state,
    {bool fresh = true}) async {
  if (fresh) await tester.pumpWidget(const SizedBox());
  SharedPreferences.setMockInitialValues({});
  forgetPanelsForTest();
  _resetGlobals();
  CanvasSection.openAll = true;
  keepSection("vectorLayersList", state.layersList);
  for (var (family, weight, italic) in state.fonts) {
    await tester
        .runAsync(() => FontFiles.instance.load(family, weight, italic));
  }
  var c = CanvasController(_doc.addElement(_full));
  addTearDown(c.dispose);
  c.selectOnly(_full.id);
  state.take(c, _full.id);
  await tester.pumpWidget(canvasApp(designSidebar(c)));
  await _settle(tester);
  // The list or the strip, whatever an earlier state left on the disk.
  var listed =
      find.byKey(const ValueKey("vectorLayersRows")).evaluate().isNotEmpty;
  if (listed != state.layersList) {
    tester
        .widget<InkWell>(find.byKey(const ValueKey("vectorLayersOpen")))
        .onTap!();
    await _settle(tester);
  }
  await openEverything(tester, find.byType(CanvasSidebarHost));
  return c;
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
      // By place, not by value: null is an option in a dropdown of choices
      // that may be none.
      var values = [for (var o in d.options as List) (o as dynamic).$1];
      var at = values.indexWhere((v) => v != d.value);
      if (at < 0) return false;
      d.onChanged(values[at]);
    case CanvasTiles _:
      var values = [for (var t in d.tiles as List) (t as dynamic).value];
      var other = values.firstWhere((v) => !(d.selected(v) as bool),
          orElse: () => null);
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
    default:
      return false;
  }
  return true;
}

String _json(VectorElement e) => jsonEncode(e.toJson());

/// _same is whether two values a row read are the same.
bool _same(Object? a, Object? b) => _said(a) == _said(b);

String _said(Object? v) {
  if (v is List) return "[${v.map(_said).join(",")}]";
  if (v is Set) return "{${v.map(_said).join(",")}}";
  if (v is Map) {
    return "{${[
      for (var e in v.entries) "${e.key}:${_said(e.value)}"
    ].join(",")}}";
  }
  try {
    return jsonEncode((v as dynamic).toJson());
  } catch (_) {}
  return "$v";
}

/// _check presses [row]'s control and says what was wrong with what it
/// did, or nothing.
Future<String?> _check(
    WidgetTester tester, CanvasController c, _Row row, _Found found) async {
  var id = _full.id;
  VectorElement now() => c.document.elementById(id)! as VectorElement;
  var before = now();
  var said = _json(before);
  var doc = c.document;
  var read = row.lands.read;
  var was = read?.call(c, before);
  if (c.canUndo) return "an undo step was left open before it";
  switch (row.lands.at) {
    case _At.asks:
      return null;
    case _At.off:
      var pressed = !found.held && await _press(tester, found.el);
      await _settle(tester);
      return pressed ? "should be off here, but presses" : null;
    default:
  }
  if (found.held) return "is shown held: nothing reaches it";
  if (!await _press(tester, found.el)) return "is shown off";
  await _settle(tester);
  // What waits on the disk is given real time, a little at a time, till
  // it lands or a second has passed.
  for (var i = 0; row.disk && i < 50; i++) {
    if (!_same(was, read!(c, now()))) break;
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
  var after = now();
  switch (row.lands.at) {
    case _At.hand:
      if (_same(was, read!(c, after))) return "changes nothing in hand";
      if (_json(after) != said) return "writes the drawing too";
      if (c.canUndo) return "makes an undo step";
      return null;
    case _At.shown:
      if (!identical(c.document, doc) && _json(after) != said) {
        return "writes the drawing";
      }
      if (c.canUndo) return "makes an undo step";
      return null;
    default:
  }
  if (_same(was, read!(c, after))) {
    return "writes nowhere: ${row.lands.what} unchanged";
  }
  if (_json(row.lands.keep!(after, before)) != said) {
    return "writes outside ${row.lands.what}";
  }
  if (!c.canUndo) return "makes no undo step";
  c.undo();
  await _settle(tester);
  if (_json(now()) != said) return "one undo does not put it back";
  if (c.canUndo) return "makes more than one undo step";
  return null;
}

/// _tryRow presses [row]'s control in [state], in a panel built afresh or,
/// with [fresh] false, the one already up, and says what was wrong, or
/// nothing.
Future<String?> _tryRow(WidgetTester tester, _State state, _Row row,
    {required bool fresh}) async {
  var c = await _enter(tester, state, fresh: fresh);
  if (state.failingYet != null) tester.takeException();
  var found = _controls()[row.section]?[row.control];
  if (found == null) return "has a row but is not shown";
  var problem = await _check(tester, c, row, found);
  var thrown = tester.takeException();
  if (problem != null) return "${row.lands.what}: $problem";
  if (thrown != null && state.failingYet == null) return "threw: $thrown";
  return null;
}

/// VectorSweep is one group's sweep: [title] names its test, and [run] is
/// the test, made with testWidgets. It reads no semantics, so its test is
/// made with semanticsEnabled false.
typedef VectorSweep = ({String title, WidgetTesterCallback run});

/// vectorSweepKeys is every key a drawing's panel shows in the states
/// swept, found by [setUpVectorSweeps]' tests and counted by the last.
final Set<String> vectorSweepKeys = {};

/// vectorSweepPressed is every key a row of the table pressed.
final Set<String> vectorSweepPressed = {};

/// setUpVectorSweeps sets up the sweeps of the groups [which] picks out by
/// name ("nothing in hand", "points picked", "a shape picked", "shapes and
/// the pencil", "text", "bones"), with a test that the table has their
/// rows, and gives the sweeps to be made tests of.
List<VectorSweep> setUpVectorSweeps(bool Function(String group) which) {
  late Directory root;
  setUp(() {
    root = Directory.systemTemp.createTempSync("vector_sections_sweep");
    CanvasStorage.rootOverride = root.path;
    CanvasLibrary.resetForTest();
    SavedPresetStore.brushes.forget();
    forgetPanelsForTest();
    forgetSectionsForTest();
  });
  tearDown(() {
    CanvasSection.openAll = false;
    TabletInput.instance.reading = _tabletReading;
    FontFiles.forgetForTest();
    CanvasStorage.rootOverride = null;
    root.deleteSync(recursive: true);
  });

  var rows = _rows();
  var groups = [
    for (var g in _groups())
      if (which(g.name)) g
  ];

  test("the table names only states that are swept", () {
    expect(groups, isNotEmpty);
    var names = {
      for (var g in _groups())
        for (var s in g.states) s.name
    };
    for (var r in rows) {
      expect(names, contains(r.state), reason: r.control);
    }
  });

  Future<void> sweep(WidgetTester tester, _Group group) async {
    setTestScreen(tester, const Size(300, 9000));
    var problems = <String>[];
    var pressed = 0;
    Set<String> shownNow() {
      var shown = _controls();
      return {
        for (var s in group.sections)
          for (var control in shown[s]?.keys ?? const <String>[]) "$s|$control",
      };
    }

    var seen = <String, Set<String>>{};
    if (group.beside case var beside?) {
      await _enter(tester, beside);
      seen[beside.name] = shownNow();
    }
    for (var state in group.states) {
      await _enter(tester, state);
      var built = seen[state.name] = shownNow();
      vectorSweepKeys.addAll(built.map((s) => s.split("|").last));
      var first = state == group.states.first;
      var base = seen[
          state.base ?? (first ? group.beside?.name : group.states.first.name)];
      var shown = base == null ? {...built} : built.difference(base);
      if (tester.takeException() case var thrown?
          when state.failingYet == null) {
        problems.add("${state.name}: building the panel threw $thrown");
      }
      var mine = [
        for (var r in rows)
          if (r.state == state.name) r
      ];
      var listed = {for (var r in mine) "${r.section}|${r.control}"};
      for (var s in shown.difference(listed).toList()..sort()) {
        problems.add("${state.name}: $s is shown but has no row");
      }
      for (var row in mine) {
        var at = "${state.name}: ${row.section} ${row.control}";
        // Tried first in the panel already up, and where anything is wrong
        // there, again in one built afresh, which is what is said.
        String? problem;
        for (var fresh in const [false, true]) {
          problem = await _tryRow(tester, state, row, fresh: fresh);
          if (problem == null) break;
        }
        pressed++;
        if (row.lands.at != _At.asks) vectorSweepPressed.add(row.control);
        if (problem != null) problems.add("$at $problem");
      }
    }
    await tester.pumpWidget(const SizedBox());
    _resetGlobals();
    expect(problems, isEmpty, reason: problems.join("\n"));
    expect(pressed,
        rows.where((r) => group.states.any((s) => s.name == r.state)).length,
        reason: "every row was tried");
  }

  return [
    for (var group in groups)
      (
        title: "${group.name}: each control writes where it says, "
            "one undo step",
        run: (tester) => sweep(tester, group),
      ),
  ];
}
