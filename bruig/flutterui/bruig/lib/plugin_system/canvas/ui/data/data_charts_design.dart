import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_limits.dart';
import 'package:bruig/plugin_system/canvas/model/chart_play.dart';
import 'package:bruig/plugin_system/canvas/model/chart_presets.dart';
import 'package:bruig/plugin_system/canvas/model/chart_story.dart';
import 'package:bruig/plugin_system/canvas/model/chart_words.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/data_styles.dart';
import 'package:bruig/plugin_system/canvas/model/data_sync.dart';
import 'package:bruig/plugin_system/canvas/model/design_use.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_numbers.dart';
import 'package:bruig/plugin_system/canvas/model/page_style.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/render/chart_common.dart';
import 'package:bruig/plugin_system/canvas/render/chart_painter.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart' show CanvasHint;
import 'package:bruig/plugin_system/canvas/ui/data/data_studio_side.dart';
import 'package:bruig/plugin_system/canvas/ui/data/data_style_picker.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/type_parts.dart'
    show fontOptions;
import 'package:bruig/plugin_system/canvas/ui/studio_controls.dart';
import 'package:bruig/theming_system/theme_manager.dart';

part 'charts_checks.dart';
part 'charts_board.dart';
part 'charts_gallery.dart';
part 'charts_slots_stage.dart';
part 'charts_panel.dart';
part 'charts_motion_panels.dart';
part 'charts_part_panels.dart';

// data_charts_design.dart is the Data Studio's Charts tab. On the left, the
// sheet's columns and its charts; along the top, the slots (labels, values,
// colour by, play through, kind); in the middle the chart as the canvas
// draws it, where clicking a part picks what the right-hand panel is about.
// The marks are found by the painter itself (ChartPart, chart_common.dart),
// so what is clicked is what was drawn; each change is one undo step.

class ChartsDesign extends StatefulWidget {
  final CanvasController controller;
  final String sheetId;
  final ChartElement chart;
  final ValueChanged<String> onPickChart;

  /// startInGallery opens on the gallery, its design replacing [chart]: a
  /// first chart is chosen from the designs, not made plain then remade.
  final bool startInGallery;
  const ChartsDesign(
      {required this.controller,
      required this.sheetId,
      required this.chart,
      required this.onPickChart,
      this.startInGallery = false,
      super.key});

  @override
  State<ChartsDesign> createState() => ChartsDesignState();
}

/// _ChartPick is what is picked in the Charts tab: the whole chart, a part
/// of it, a series, one mark, a note or a highlight.
sealed class _ChartPick {
  const _ChartPick();

  /// key is what its panel is keyed by: `chartsPanel-<key>`.
  String get key;

  /// up is what Esc and the header's way up go back to: a mark's series,
  /// else the whole chart; none from the whole chart.
  _ChartPick? get up => const _ChartWhole();
}

/// _ChartWhole is the chart itself.
final class _ChartWhole extends _ChartPick {
  const _ChartWhole();
  @override
  String get key => "chart";
  @override
  _ChartPick? get up => null;
  @override
  bool operator ==(Object other) => other is _ChartWhole;
  @override
  int get hashCode => 0;
}

/// _ChartPartPick is one of the chart's parts: its title, key, plot or
/// labels, as the painter notes them. Its marks and notes are picked by
/// their own kinds.
final class _ChartPartPick extends _ChartPick {
  final ChartPartKind part;
  const _ChartPartPick(this.part);
  @override
  String get key => part.name;
  @override
  bool operator ==(Object other) =>
      other is _ChartPartPick && other.part == part;
  @override
  int get hashCode => part.hashCode;
}

/// _SeriesPick is series [series], all its marks.
final class _SeriesPick extends _ChartPick {
  final int series;
  const _SeriesPick(this.series);
  @override
  String get key => "series";
  @override
  bool operator ==(Object other) =>
      other is _SeriesPick && other.series == series;
  @override
  int get hashCode => Object.hash(1, series);
}

/// _MarkPick is one mark: series [series]'s at category [index].
final class _MarkPick extends _ChartPick {
  final int series, index;
  const _MarkPick(this.series, this.index);
  @override
  String get key => "mark";
  @override
  _ChartPick? get up => _SeriesPick(series);
  @override
  bool operator ==(Object other) =>
      other is _MarkPick && other.series == series && other.index == index;
  @override
  int get hashCode => Object.hash(2, series, index);
}

/// _NotePick is note [index] (ChartElement.notes).
final class _NotePick extends _ChartPick {
  final int index;
  const _NotePick(this.index);
  @override
  String get key => "note";
  @override
  bool operator ==(Object other) => other is _NotePick && other.index == index;
  @override
  int get hashCode => Object.hash(3, index);
}

/// _HighlightPick is highlight [index] (ChartElement.highlights).
final class _HighlightPick extends _ChartPick {
  final int index;
  const _HighlightPick(this.index);
  @override
  String get key => "highlight";
  @override
  bool operator ==(Object other) =>
      other is _HighlightPick && other.index == index;
  @override
  int get hashCode => Object.hash(4, index);
}

const _palette = [
  0x4C8DF6, 0x2FE08A, 0x0C8310, 0xF2B33D, 0xF7DE8E, 0xE8645A, 0xC82B0E, //
  0x9B7CF4, 0x3FC1D9, 0xFFFFFF, 0xC9D6EA, 0x8D97A6, 0x1D2127, 0x073E8C,
];
const _hoverInk = StudioInk.chart;
final _groups = <(Aggregate?, String)>[
  (null, "each row"),
  for (var a in Aggregate.values) (a, a.label),
];
const _commonTypes = [
  ChartType.bar,
  ChartType.horizontalBar,
  ChartType.groupedBar,
  ChartType.line,
  ChartType.area,
  ChartType.scatter,
  ChartType.lollipop,
  ChartType.pie,
  ChartType.donut,
];

/// ChartsDesignState is public so a test can find it, press setState and
/// map a drawn part onto the stage; the panels reach it as extensions in
/// this library's parts.
@visibleForTesting
class ChartsDesignState extends State<ChartsDesign>
    with TickerProviderStateMixin {
  // The parts are extensions, and call setState: overridden so the call
  // is this class's own, not State's protected one.
  @override
  void setState(VoidCallback fn) => super.setState(fn);

  /// _preview plays the chart through its dates or steps on the stage, as
  /// the canvas will once it has arrived (chart_play.dart). Only the stage
  /// is drawn again as it plays (_stageMoves); the tab, as it starts and
  /// stops.
  late final AnimationController _preview = AnimationController(vsync: this)
    ..addStatusListener((_) => setState(() {}));

  /// _glided ticks while the chart's numbers glide to new ones, the stage
  /// drawing them on the way.
  final ValueNotifier<int> _glided = ValueNotifier(0);

  /// _stageMoves is what draws the stage again on its own: the preview
  /// playing, and a glide.
  late final Listenable _stageMoves = Listenable.merge([_preview, _glided]);

  CanvasController get c => widget.controller;
  ChartElement get e => widget.chart;
  _ChartPick _picked = const _ChartWhole();
  _ChartPick? _hover;
  int? _hoverHighlight;
  int? _offering;
  late final _write = StudioWriter(() => c);

  /// _gallery is the gallery while it is open; null, shut.
  _ChartGallery? _gallery;

  /// _galleryPlay is the picked design's arrival, played in the gallery's
  /// preview alone.
  late final AnimationController _galleryPlay = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1600), value: 1);

  /// _boardOn shows every view of the sheet together.
  bool _boardOn = false;
  final FocusNode _focus = FocusNode();

  /// parts and where they were drawn, for clicks: what the painter noted
  /// last, and the stage's scale and offset to map a click into it. Seen
  /// by tests, which click a part where it was drawn.
  @visibleForTesting
  List<ChartPart> parts = const [];
  double _k = 1;
  Offset _o = Offset.zero;

  /// stageOffsetOf is where a part was drawn, on the stage, for a test to
  /// click it.
  @visibleForTesting
  Offset stageOffsetOf(ChartPart part) => stageAt(part.rect.center);

  /// stageAt is a point of the chart's own, on the stage, for a test to
  /// click it.
  @visibleForTesting
  Offset stageAt(Offset local) => _o + local * _k;

  DataSheet? get _sheet => c.sheetById(widget.sheetId);
  SheetLink get _link => e.sheet!;

  @override
  void didUpdateWidget(ChartsDesign oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chart.id != e.id) {
      _picked = const _ChartWhole();
      _hover = null;
    }
    // What was picked and has since gone: the whole chart instead.
    var gone = switch (_picked) {
      _HighlightPick(:var index) => index >= e.highlights.length,
      _NotePick(:var index) => index >= e.notes.length,
      _SeriesPick(:var series) ||
      _MarkPick(:var series) =>
        series >= e.data.series.length,
      _ChartWhole() || _ChartPartPick() => false,
    };
    if (gone) _picked = const _ChartWhole();
  }

  @override
  void dispose() {
    c.keysHeld.removeListener(_glideTick);
    _write.end();
    _preview.dispose();
    _galleryPlay.dispose();
    _glided.dispose();
    _focus.dispose();
    super.dispose();
  }

  // Motion: a preview, and steps.

  /// _playable is whether the chart moves: through dates, or by steps.
  bool get _playable => e.sheet!.through != null || e.steps.length > 1;

  /// _shown is the chart as the stage draws it: playing, while previewing.
  ChartElement _shown() {
    var s = _sheet;
    if (!_preview.isAnimating || s == null) {
      // Numbers just changed ease to their new values, as on the canvas.
      var glides = c.chartGlides;
      return glides.gliding(e.id)
          ? e.withShown(glides.glided(e.id, e.shown))
          : e;
    }
    // The preview plays steps at a pace, whatever moves them on the canvas.
    var playing = (e.play > 0 ? e : e.copyWith(play: 1.0))
        .copyWith(follow: ChartStepsFollow.time);
    return chartPlaying(playing, s, _preview.value * playLength(playing, s));
  }

  /// _gliding is whether the stage drew a glide at the last tick, so the
  /// tick after it ends draws the numbers themselves.
  bool _gliding = false;

  void _glideTick() {
    var now = c.chartGlides.gliding(e.id);
    if ((now || _gliding) && mounted) _glided.value++;
    _gliding = now;
  }

  @override
  void initState() {
    super.initState();
    c.keysHeld.addListener(_glideTick);
    if (widget.startInGallery) {
      _gallery =
          _ChartGallery(_startingPicks(), style: e.style, replacing: true);
    }
  }

  void _play() {
    var s = _sheet;
    if (s == null) return;
    var each = e.play > 0 ? e.play : 1.0;
    var length = playLength(e.play > 0 ? e : e.copyWith(play: each), s);
    if (length <= 0) return;
    _preview.duration = Duration(milliseconds: (length * 1000).round());
    _preview.forward(from: 0);
  }

  /// _stepsSaved is the steps, the one worked on saved from its fields.
  List<ChartStep> _stepsSaved() => [
        for (var k = 0; k < e.steps.length; k++) stepOf(e, k),
      ];

  /// _loadStep is [next] (steps saved) showing step [k] in its own fields.
  ChartElement _loadStep(ChartElement next, int k) =>
      next.showingStep(next.steps[k]).copyWith(stepAt: k);

  void _toStep(int k) {
    if (k == e.stepAt || k < 0 || k >= e.steps.length) return;
    _write.set(_loadStep(e.copyWith(steps: _stepsSaved()), k));
    _pick(const _ChartWhole());
  }

  /// _addStep is a copy of the step being worked on, after it, to change.
  void _addStep() {
    var here = e.asStep();
    if (e.steps.isEmpty) {
      _write.set(e.copyWith(steps: [
        here.copyWith(name: "Step 1"),
        here.copyWith(name: "Step 2"),
      ], stepAt: 1));
    } else {
      var steps = _stepsSaved()
        ..insert(
            e.stepAt + 1, here.copyWith(name: "Step ${e.steps.length + 1}"));
      _write.set(e.copyWith(steps: steps, stepAt: e.stepAt + 1));
    }
    _pick(const _ChartWhole());
  }

  void _deleteStep() {
    if (e.steps.length < 2) return;
    var steps = _stepsSaved()..removeAt(e.stepAt);
    if (steps.length == 1) {
      // One step left is no steps: the chart is that step.
      var only = e.copyWith(steps: steps, stepAt: 0);
      _write.set(_loadStep(only, 0).copyWith(steps: const [], stepAt: 0));
    } else {
      _write.set(_loadStep(
          e.copyWith(steps: steps), (e.stepAt - 1).clamp(0, steps.length - 1)));
    }
    _pick(const _ChartWhole());
  }

  Widget _stepStrip(BuildContext context) {
    final colors = ThemeNotifier.of(context).colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 2, 10, 6),
      child: Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text("STEPS",
                style: TextStyle(
                    fontSize: 10,
                    letterSpacing: 0.8,
                    fontWeight: FontWeight.w700,
                    color: colors.onSurfaceVariant)),
            if (e.steps.isEmpty)
              const StudioPill(label: "1 Whole chart", selected: true)
            else
              for (var (k, st) in e.steps.indexed)
                StudioPill(
                    key: ValueKey("chartsStep-$k"),
                    label: "${k + 1} ${st.name.isEmpty ? "Step" : st.name}",
                    selected: k == e.stepAt,
                    onTap: () => _toStep(k)),
            StudioPill(
                key: const ValueKey("chartsAddStep"),
                label: "+",
                tooltip: "A step: a copy of this one to change",
                onTap: _addStep),
            if (e.steps.length > 1)
              StudioPill(
                  key: const ValueKey("chartsDeleteStep"),
                  label: "Delete step",
                  onTap: _deleteStep),
            if (_playable)
              StudioPill(
                  key: const ValueKey("chartsPreview"),
                  label: _preview.isAnimating ? "Playing…" : "▶ Preview",
                  filled: true,
                  onTap: _preview.isAnimating ? null : _play),
            if (e.steps.isEmpty)
              Text(
                  "Add a step to tell it in parts: each has its own title, highlights, notes and date.",
                  style: TextStyle(
                      fontSize: 11.5, color: colors.onSurfaceVariant)),
          ]),
    );
  }

  // Writing.

  void _setLink(SheetLink next) {
    _write.end();
    c.setLink(e, next);
  }

  void _pick(_ChartPick p) => setState(() {
        _picked = p;
        _offering = null;
      });

  // The sheet's columns, as the chart's range has them.

  String _columnName(int col) {
    var s = _sheet;
    if (s == null) return "Column ${col + 1}";
    var name = sheetShown(s, _link.range.r0, _link.range.c0 + col).trim();
    return name.isEmpty ? columnName(_link.range.c0 + col) : name;
  }

  // What a column holds is read from the sheet once and kept with it
  // (keptBy) while the range is the same: the tab is built again on every
  // hover and every change, and each read is a walk down the column. Its
  // kind is read from its first rows (_factRows), as a sheet can be
  // thousands of rows long and its first rows say what it holds.

  /// _factRows is how many rows under its heading a column's kind is read
  /// from.
  static const _factRows = 200;

  /// _numbers is whether column [col] of the range holds numbers.
  bool _numbers(int col) {
    var s = _sheet;
    if (s == null) return false;
    var g = _link.range;
    return keptBy(s, "chartsNumbers$col", g, () {
      var seen = 0, ok = 0;
      for (var r = g.r0 + 1; r <= math.min(g.r1, g.r0 + _factRows); r++) {
        var v = sheetValue(s, r, g.c0 + col);
        if (v == null || v == "") continue;
        seen++;
        if (v is double) ok++;
      }
      return seen > 0 && ok * 2 > seen;
    });
  }

  /// _kindOf is what column [col] of the range holds, as the gallery reads
  /// it.
  ColumnKind _kindOf(int col) {
    var s = _sheet;
    var g = _link.range;
    if (s == null || col < 0 || col >= g.cols) return ColumnKind.empty;
    return keptBy(
        s,
        "chartsKind$col",
        g,
        () => sheetColumnKinds(
                s,
                CellRange(g.r0, g.c0 + col, math.min(g.r1, g.r0 + _factRows),
                    g.c0 + col))
            .single);
  }

  List<int> get _columns => [for (var i = 0; i < _link.range.cols; i++) i];

  /// _read is the columns whose contents the tab reads, to say what each
  /// holds and offer it where it fits: the range's first [menuMost], as a
  /// range can be thousands of columns wide. Every column is offered by
  /// name (Labels, Colour by).
  List<int> get _read =>
      [for (var i = 0; i < math.min(_link.range.cols, menuMost); i++) i];

  /// _dates is the values of column [col] in the sheet's order, each once:
  /// what Play through steps along.
  List<String> _dates(int col) {
    var s = _sheet;
    if (s == null) return const [];
    var g = _link.range;
    return keptBy(s, "chartsDates$col", g, () {
      // A set keeps the order they came in.
      return {
        for (var r = g.r0 + 1; r <= g.r1; r++) sheetShown(s, r, g.c0 + col)
      }.toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = ThemeNotifier.of(context).colors;
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: (node, ev) {
        if (ev is KeyDownEvent && ev.logicalKey == LogicalKeyboardKey.escape) {
          _pick(_picked.up ?? const _ChartWhole());
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(width: 210, child: _left(context)),
        VerticalDivider(width: 1, thickness: 1, color: colors.outlineVariant),
        Expanded(
          child: Column(children: [
            if (_gallery == null) _shelf(context),
            if (_offering != null && _gallery == null)
              _offer(context, _offering!),
            if (_gallery == null) ..._checkRows(context),
            if (_gallery == null && !_boardOn) _stepStrip(context),
            Divider(height: 1, thickness: 1, color: colors.outlineVariant),
            Expanded(
                child: _gallery != null
                    ? _galleryView(context)
                    : _boardOn
                        ? _board(context)
                        : _stage(context)),
          ]),
        ),
        VerticalDivider(width: 1, thickness: 1, color: colors.outlineVariant),
        SizedBox(
            width: 380,
            child: _gallery != null ? _galleryPanel(context) : _panel(context)),
      ]),
    );
  }

  // ---- charts_checks.dart -------------------------------------------------

  // Checks: what makes a chart hard to read, each with a fix.

  // ---- charts_board.dart --------------------------------------------------

  // Left: columns and charts.

  // The board: every view of the sheet together.

  PageLayout _pageLayout = PageLayout.rows2;

  // Suggestions: a new chart chosen by how it looks with your numbers.

  // ---- charts_gallery.dart ------------------------------------------------

  // The gallery: every kind of chart, built from the ticked columns.

  static const _synonyms = {
    "spider": [ChartType.radar],
    "race": [ChartType.horizontalBar],
    "coxcomb": [ChartType.radialBar],
    "kpi": [ChartType.gauge, ChartType.bullet],
    "money": [ChartType.sankey],
    "share": [
      ChartType.pie,
      ChartType.donut,
      ChartType.waffle,
      ChartType.shareBar
    ],
  };

  static const _useColours = {
    DesignUse.infographic: Color(0xFF7FA8F5),
    DesignUse.video: Color(0xFFE59BF0),
    DesignUse.analysis: Color(0xFF6FD6B0),
  };

  // ---- charts_slots_stage.dart --------------------------------------------

  // The slots.

  // The stage.

  static int _rank(ChartPartKind k) => switch (k) {
        ChartPartKind.title || ChartPartKind.description => 5,
        ChartPartKind.legend || ChartPartKind.note => 4,
        ChartPartKind.mark => 3,
        ChartPartKind.xLabels || ChartPartKind.yLabels => 2,
        ChartPartKind.plot => 1,
      };

  // ---- charts_panel.dart --------------------------------------------------

  // The panel: the Studio's sidebar (data_studio_side.dart), the part
  // picked in its header, a strip of the most used, folding sections.

  static String _num(double v) =>
      v == v.roundToDouble() ? "${v.round()}" : v.toStringAsFixed(2);

  // ---- charts_motion_panels.dart ------------------------------------------

  static String _noteName(ChartNote n) => switch (n.kind) {
        ChartNoteKind.line =>
          "${n.text.isEmpty ? "Line" : n.text} · ${n.value.isNaN ? "at the average" : "at ${_num(n.value)}"}",
        ChartNoteKind.band =>
          "${n.text.isEmpty ? "Band" : n.text} · places ${n.from}–${n.to}",
        ChartNoteKind.label =>
          "“${n.text.isEmpty ? n.who : n.text}” on ${n.who}",
        ChartNoteKind.callout =>
          "Callout on ${n.who}${n.text.isEmpty ? "" : ": “${n.text}”"}",
        ChartNoteKind.arrow =>
          "Arrow to ${n.who}${n.text.isEmpty ? "" : ": “${n.text}”"}",
        ChartNoteKind.bracket => "Bracket, ${n.who} to ${n.whom}",
      };

  // ---- charts_part_panels.dart --------------------------------------------
}

/// _ChartGallery is the gallery while it is open: the columns ticked for a
/// new chart, the kind and design looked at, and the cards' filters and
/// style. Made fresh each time it opens, so none of the last one stays.
class _ChartGallery {
  /// columns are those ticked, a new list at each tick.
  List<int> columns;

  /// replacing is whether its design takes the place of the chart open
  /// (ChartsDesign.startInGallery) rather than adding one.
  final bool replacing;

  /// kind is the kind opened and [preset] the design picked in it.
  ChartType? kind;
  int? preset;
  ChartQuestion? question;
  DesignUse? use;
  String query = "";
  String style;
  Set<ChartModifier> mods = {};
  _ChartGallery(this.columns, {required this.style, this.replacing = false});
}

/// _ChartStage draws the chart as the canvas does, fitted, outlining what
/// is hovered and picked, and notes where each part was put.
class _ChartStage extends CustomPainter {
  final ChartElement e;
  final double k;
  final Offset o;
  final Color ground, accent;
  final _ChartPick picked;
  final _ChartPick? hover;
  final ValueChanged<List<ChartPart>> onParts;
  _ChartStage({
    required this.e,
    required this.k,
    required this.o,
    required this.ground,
    required this.accent,
    required this.picked,
    required this.hover,
    required this.onParts,
  });

  @override
  void paint(Canvas canvas, Size size) {
    var rect = Rect.fromLTWH(0, 0, e.width, e.height);
    canvas.save();
    canvas.translate(o.dx, o.dy);
    canvas.scale(k);
    canvas.drawRRect(
        RRect.fromRectAndRadius(rect.inflate(10), const Radius.circular(8)),
        Paint()..color = ground);
    var parts = chartPartsOf(e, rect, canvas: canvas);
    onParts(parts);

    List<ChartPart> partsOf(_ChartPick p) => switch (p) {
          _SeriesPick(:var series) => [
              for (var q in parts)
                if (q.kind == ChartPartKind.mark && q.series == series) q
            ],
          _MarkPick(:var series, :var index) => [
              for (var q in parts)
                if (q.kind == ChartPartKind.mark &&
                    q.series == series &&
                    q.index == index)
                  q
            ],
          _NotePick(:var index) => [
              for (var q in parts)
                if (q.kind == ChartPartKind.note && q.index == index) q
            ],
          _ChartWhole() || _HighlightPick() => const [],
          _ChartPartPick(:var part) => [
              for (var q in parts)
                if (q.kind == part) q
            ],
        };
    void outline(List<ChartPart> ps, Color colour, double width) {
      var paint = Paint()
        ..color = colour
        ..style = PaintingStyle.stroke
        ..strokeWidth = width / k;
      for (var q in ps.take(200)) {
        if (q.path != null) {
          canvas.drawPath(q.path!, paint);
        } else {
          canvas.drawRect(q.rect, paint);
        }
      }
    }

    var hv = hover;
    if (hv != null && hv != picked) outline(partsOf(hv), _hoverInk, 1.5);
    outline(partsOf(picked), accent, 2);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ChartStage old) =>
      !identical(old.e, e) ||
      old.k != k ||
      old.o != o ||
      old.picked != picked ||
      old.hover != hover ||
      old.ground != ground ||
      old.accent != accent;
}

class _SlotChip extends StatelessWidget {
  final String label;
  final VoidCallback? onRemove;
  const _SlotChip({required this.label, this.onRemove, super.key});

  @override
  Widget build(BuildContext context) {
    final colors = ThemeNotifier.of(context).colors;
    return Container(
      margin: const EdgeInsets.only(right: 4),
      padding: const EdgeInsets.fromLTRB(8, 3, 4, 3),
      decoration: BoxDecoration(
          color: const Color(0x334C8DF6),
          borderRadius: BorderRadius.circular(6)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(label,
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colors.onSurface)),
        if (onRemove != null)
          InkWell(
            key: ValueKey("chartsRemove-$label"),
            onTap: onRemove,
            child: Padding(
              padding: const EdgeInsets.only(left: 4),
              child:
                  Icon(Icons.close, size: 13, color: colors.onSurfaceVariant),
            ),
          ),
      ]),
    );
  }
}

/// startedChart is a new sheet chart set as a person would start: labelled
/// by the column naming its rows, showing its last numbers.
CanvasElement startedChart(CanvasController c, CanvasElement made) {
  var link = linkOf(made);
  var sheet = link == null ? null : c.sheetById(link.sheet);
  if (link == null || sheet == null) return made;
  var g = link.range;
  int? last;
  for (var col = 0; col < g.cols; col++) {
    var values = [
      for (var r = g.r0 + 1; r <= g.r1; r++) sheetValue(sheet, r, g.c0 + col)
    ];
    var filled = values.where((v) => v != null && v != "").toList();
    if (filled.isNotEmpty && filled.every((v) => v is double)) last = col;
  }
  var names = namingColumn(sheet, g);
  if (names == null || last == null) return made;
  var next = withLink(made, link.copyWith(labels: names, series: [last]));
  c.replaceElement(next);
  return next;
}

/// _firstRows is [c] cut to its first rows for a gallery card, as the
/// gallery draws dozens; kept by the chart, so a card repaints only when
/// the chart changes.
ChartElement _firstRows(ChartElement c) =>
    keptBy(c, "first rows", null, () => firstOf(c));
