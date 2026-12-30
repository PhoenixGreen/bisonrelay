import 'dart:ui';

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_limits.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_highlight.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';

// The chart's data, design, highlights, animation and key live in their own
// files, exported so that importing chart_element.dart still brings a whole
// chart.
export 'package:bruig/plugin_system/canvas/model/elements/chart_animation.dart';
export 'package:bruig/plugin_system/canvas/model/elements/chart_design.dart';
export 'package:bruig/plugin_system/canvas/model/elements/chart_data.dart';
export 'package:bruig/plugin_system/canvas/model/elements/chart_highlight.dart';
export 'package:bruig/plugin_system/canvas/model/elements/chart_legend.dart';
export 'package:bruig/plugin_system/canvas/model/compare_op.dart';

import 'package:bruig/plugin_system/canvas/model/elements/chart_animation.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_design.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_data.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_legend.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_numbers.dart';
import 'dart:convert' show jsonEncode;
import 'package:bruig/plugin_system/canvas/model/colour_map.dart';

// chart_element.dart is a chart as data and settings, painted from scratch
// by render/chart_painter.dart on a ui.Canvas like every element, so it
// exports at any size, animates and turns the same way.

final String _plainBox = jsonEncode(const BoxSpec(padding: 0).toJson());

/// chartBoxIsPlain is whether [box] draws nothing and keeps no room: a chart
/// as made, with no card behind it.
bool chartBoxIsPlain(BoxSpec box) => jsonEncode(box.toJson()) == _plainBox;

/// _maxPictoCount is the most icons a pictogram is read with: the most its
/// panel offers, each icon still a few points across.
const _maxPictoCount = 200;

/// ChartLabel is a title or description: shown or not, and where with
/// [ChartElement.floatingLabels] (kept when that is off).
class ChartLabel {
  final bool show;

  /// x, y, width and height are fractions of the element's own box, so a
  /// title stays where it was put when the chart is resized.
  final double x;
  final double y;
  final double width;
  final double height;

  const ChartLabel({
    this.show = true,
    this.x = double.nan,
    this.y = 0,
    this.width = 1,
    this.height = 0.14,
  });

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = ChartLabel();

  /// hasPlace is whether it has its own coordinates; if not, a floating
  /// label goes where the chart puts it (see defaultTitlePlacement).
  bool get hasPlace => !x.isNaN;

  Rect rectIn(Rect box) => Rect.fromLTWH(
        box.left + x * box.width,
        box.top + y * box.height,
        width * box.width,
        height * box.height,
      );

  ChartLabel copyWith({
    bool? show,
    double? x,
    double? y,
    double? width,
    double? height,
  }) =>
      ChartLabel(
        show: show ?? this.show,
        x: x ?? this.x,
        y: y ?? this.y,
        width: width ?? this.width,
        height: height ?? this.height,
      );

  Map<String, dynamic> _toJson() => {
        if (!show) "off": true,
        if (hasPlace) "x": x,
        if (hasPlace) "y": y,
        if (hasPlace) "w": width,
        if (hasPlace) "h": height,
      };

  factory ChartLabel._fromJson(Map<String, dynamic> json) => ChartLabel(
        show: !jsonBool(json["off"], false),
        x: jsonIn(json["x"], _defaults.x, -1, 2),
        y: jsonIn(json["y"], _defaults.y, -1, 2),
        width: jsonIn(json["w"], _defaults.width, 0, 2),
        height: jsonIn(json["h"], _defaults.height, 0, 2),
      );
}

/// ChartBody is where the chart itself is drawn within the element's box,
/// as fractions of it: the whole box, until a floating label is dragged
/// outside. The box then grows to hold the label (so a marquee picks it up)
/// and the body is inset so the plot stays put. Handle resizes scale it.
class ChartBody {
  final double x;
  final double y;
  final double width;
  final double height;

  const ChartBody({this.x = 0, this.y = 0, this.width = 1, this.height = 1});

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = ChartBody();

  bool get isWhole => x == 0 && y == 0 && width == 1 && height == 1;

  Rect rectIn(Rect box) => Rect.fromLTWH(
        box.left + x * box.width,
        box.top + y * box.height,
        width * box.width,
        height * box.height,
      );

  /// fitting is the body that puts [want] inside [box], for when the box has
  /// just grown and the chart must not move.
  static ChartBody fitting(Rect want, Rect box) =>
      box.width <= 0 || box.height <= 0
          ? const ChartBody()
          : ChartBody(
              x: (want.left - box.left) / box.width,
              y: (want.top - box.top) / box.height,
              width: want.width / box.width,
              height: want.height / box.height,
            );

  Map<String, dynamic> _toJson() => {"x": x, "y": y, "w": width, "h": height};

  factory ChartBody._fromJson(Map<String, dynamic> json) => ChartBody(
        x: jsonIn(json["x"], _defaults.x, -1, 2),
        y: jsonIn(json["y"], _defaults.y, -1, 2),
        width: jsonIn(json["w"], _defaults.width, 0, 2),
        height: jsonIn(json["h"], _defaults.height, 0, 2),
      );
}

/// defaultTitlePlacement and defaultDescriptionPlacement are where labels
/// first float: across the top, the description under the title.
const ChartLabel defaultTitlePlacement =
    ChartLabel(x: 0.02, y: 0.02, width: 0.96, height: 0.14);

ChartLabel defaultDescriptionPlacement(ChartLabel title, bool hasTitle) {
  // Under the title wherever it is; with no title, at the top.
  var top = hasTitle
      ? (title.hasPlace
          ? title.y + title.height
          : defaultTitlePlacement.y + defaultTitlePlacement.height)
      : 0.02;
  return ChartLabel(
      x: hasTitle && title.hasPlace ? title.x : 0.02,
      y: top + 0.01,
      width: hasTitle && title.hasPlace ? title.width : 0.96,
      height: 0.1);
}

/// ChartRange is how far a chart's numbers can be set: the one range its
/// element panel and the Data Studio's Charts tab both offer for each.
abstract final class ChartRange {
  /// axisSteps is how many lines rule the value axis; nought is the chart's
  /// own choice.
  static const SetRange axisSteps = (min: 0, max: 40);

  /// titleSize is the title's and the description's type size; labelSize
  /// the axes' labels'.
  static const SetRange titleSize = (min: 4, max: 400),
      labelSize = (min: 4, max: 200);

  /// labelGap is how far an axis's labels stand from it; less than nought
  /// draws them over the plot.
  static const SetRange labelGap = (min: -40, max: 200);

  /// corner is a bar's corners; gap the space between bars, as a share of
  /// their slot.
  static const SetRange corner = (min: 0, max: 100), gap = (min: 0, max: 0.9);

  /// lineWidth and pointSize are a line's and its points'.
  static const SetRange lineWidth = (min: 0.5, max: 40),
      pointSize = (min: 0, max: 60);

  /// hole is a ring's hole, as a share of its radius.
  static const SetRange hole = (min: 0.1, max: 0.9);

  /// pictoCount is how many icons share a pictogram's whole.
  static const SetRange pictoCount = (min: 1, max: 200);

  /// keySize is the key's size, against its own.
  static const SetRange keySize = (min: 0.3, max: 4);
}

class ChartElement extends CanvasElement implements SheetView {
  final ChartType type;
  final ChartData data;

  /// reading is what its sheet says of [data] beyond the numbers (see
  /// ChartReading): worked out as the sheet is read, drawn from, and never
  /// saved, so a chart read from a file has none until its sheet is read.
  final ChartReading reading;

  final String title;
  final String description;

  /// titleBox and descriptionBox say whether those two are shown and, once
  /// moved, where. See [ChartLabel].
  final ChartLabel titleBox;
  final ChartLabel descriptionBox;

  final ChartBody body;

  final ChartAnimation animation;

  /// legend is all about the key but whether it shows ([showLegend]).
  final ChartLegend legend;

  /// floatingLabels puts the title, description and key *over* the chart
  /// instead of taking room from it, and lets them be dragged anywhere.
  final bool floatingLabels;

  /// descriptionSpec is the description's type, or null for [labelSpec].
  final TextSpec? descriptionSpec;

  final String xAxisLabel;
  final String yAxisLabel;

  /// showGrid is the ruled grid behind the plot.
  final bool showGrid;
  final bool showAxes;

  /// showXLabels and showYLabels are the tick values or category names along
  /// each axis: by axis, not content, since sideways bars swap which axis
  /// carries which. The axis titles are [showXTitle] and [showYTitle].
  final bool showXLabels;
  final bool showYLabels;

  /// xLabelSize, xLabelColor and the two beside them are that axis' own size
  /// and colour, or null for [labelSpec]'s. Font and weight are the chart's.
  final double? xLabelSize;
  final Color? xLabelColor;
  final double? yLabelSize;
  final Color? yLabelColor;

  /// xLabelGap and yLabelGap move each axis's values away from the chart
  /// (or, below zero, closer to it), in points.
  final double xLabelGap;
  final double yLabelGap;

  /// showXTitle and showYTitle show or hide the axis titles, [xAxisLabel] and
  /// [yAxisLabel], without emptying them.
  final bool showXTitle;
  final bool showYTitle;

  final bool showLegend;

  final bool showValues;

  final Color gridColor;
  final Color axisColor;

  /// riseColor and fallColor are the up and down colours, in place of the
  /// series', for the ways that draw them (ChartType.coloursDrawn): a
  /// candle, a waterfall's steps, a change either side of nought.
  final Color riseColor;
  final Color fallColor;

  /// sliceColors are the colours by category, for the ways that draw them
  /// (ChartType.coloursDrawn: a pie's slices, a funnel's stages); past its
  /// end, the way's own fallback. See itemColour.
  final List<Color> sliceColors;

  /// box is the card the chart is drawn on: its fill, border and corners
  /// round everything, title and key included, and its padding the room
  /// kept inside it (see chartInner). Clear and unpadded as made.
  final BoxSpec box;

  /// titleSpec, labelSpec and valueSpec are its three type sizes, apart so
  /// a chart shrunk into a corner keeps a readable title.
  final TextSpec titleSpec;
  final TextSpec labelSpec;
  final TextSpec valueSpec;

  /// numbers is how a value is written: on the bars, on the points, and in a
  /// legend that carries values. See [ChartNumbers].
  final ChartNumbers numbers;

  /// axisNumbers is how the axis figures are written, or null for [numbers]:
  /// a value can be exact (2.049M) while the axis stays round (2.0M).
  final ChartNumbers? axisNumbers;

  /// axisSteps is about how many divisions the value axis has (kept round),
  /// or zero to let the chart decide. On a log axis it counts decades.
  final int axisSteps;

  /// logScale asks for a value axis by decades, where it can; see [logs].
  final bool logScale;

  /// axisSpec is the axis titles' type, or null for [labelSpec].
  final TextSpec? axisSpec;

  /// axisGap is extra room between an axis title and the plot, in document
  /// units, on top of the usual one and a half title heights.
  final double axisGap;

  /// yMin and yMax pin the value axis, or NaN to work it out from the data.
  final double yMin;
  final double yMax;

  /// barGap is the space between bars as a fraction of the slot width.
  final double barGap;
  final double barRadius;

  /// barFloor is a bar's least height in pixels, so a measured nought makes
  /// a mark unlike a gap (see ChartData.hasValueAt).
  final double barFloor;

  /// innerRadius is the hole in a doughnut, as a fraction of the outer
  /// radius.
  final double innerRadius;

  /// centreLabel is the words in a doughnut's hole, or empty for none.
  /// "{total}" in them is the slices added up, counting up as they arrive.
  final String centreLabel;

  /// pictoShape is what a pictogram's icons are, and pictoCount how many,
  /// each a share of the whole (ten: a tenth each).
  final PictoShape pictoShape;
  final int pictoCount;

  /// showPoints marks each reading on a line or an area. A scatter, and a
  /// chart writing its values, has dots regardless.
  final bool showPoints;

  /// pointSize is the dots' radius, or 0 to take it from the line weight.
  final double pointSize;

  /// pointColor is the dots' colour, or transparent for the series'.
  final Color pointColor;

  /// strokeWidth is the line weight wherever a chart draws lines (a line,
  /// an area, a radar, a big number's sparkline), and the most a candle's
  /// wick is.
  final double strokeWidth;

  /// smooth curves a line through its points instead of straight segments.
  final bool smooth;

  /// sheet is the canvas sheet range this chart draws (data_sheet.dart) and
  /// its label and series columns, kept in step both ways (data_sync.dart).
  /// Null only until it is given a sheet.
  @override
  final SheetLink? sheet;

  /// highlights are marks picked out in colours of their own (see
  /// chart_highlight.dart), worked into its reading by data_sync.dart.
  final List<ChartHighlight> highlights;

  /// notes are lines, bands and words drawn on it (chart_highlight.dart).
  final List<ChartNote> notes;

  /// play is the seconds the chart spends on each date or step once it has
  /// arrived; 0, still.
  final double play;

  /// steps tell the chart in parts (ChartStep); [stepAt] is the one being
  /// worked on, whose title, highlights, notes and date are the chart's.
  final List<ChartStep> steps;
  final int stepAt;

  /// follow is what moves it between steps: its own pace, the timeline's
  /// marks, the scenes, the narration or the words said.
  final ChartStepsFollow follow;

  /// ground fills the chart's box behind everything (a style's ground, so a
  /// dark chart reads on a light page); clear for none.
  final Color ground;

  /// style is the name of the style last given (data_styles.dart), shown as
  /// picked in its settings. Empty, none. A name, whose colours are the
  /// app's: not put through mapColours.
  final String style;

  /// design is how its marks are drawn beyond its type (chart_design.dart).
  final ChartDesign design;

  const ChartElement(
    super.base, {
    this.type = ChartType.bar,
    this.data = const ChartData(),
    this.reading = const ChartReading(),
    this.title = "",
    this.description = "",
    this.titleBox = const ChartLabel(),
    this.descriptionBox = const ChartLabel(height: 0.1),
    this.body = const ChartBody(),
    this.animation = const ChartAnimation(),
    this.legend = const ChartLegend(),
    this.floatingLabels = false,
    this.descriptionSpec,
    this.xAxisLabel = "",
    this.yAxisLabel = "",
    this.showGrid = true,
    this.showAxes = true,
    this.showXLabels = true,
    this.showYLabels = true,
    this.xLabelSize,
    this.xLabelColor,
    this.yLabelSize,
    this.yLabelColor,
    this.xLabelGap = 0,
    this.yLabelGap = 0,
    this.showXTitle = true,
    this.showYTitle = true,
    this.showLegend = false,
    this.showValues = false,
    this.gridColor = const Color(0x33FFFFFF),
    this.axisColor = const Color(0x99FFFFFF),
    this.riseColor = const Color(0xFF2FD3A0),
    this.sliceColors = const [],
    this.fallColor = const Color(0xFFE85D75),
    this.axisSteps = 0,
    this.logScale = false,
    this.numbers = const ChartNumbers(),
    this.axisNumbers,
    this.axisSpec,
    this.axisGap = 0,
    this.box = const BoxSpec(padding: 0),
    this.titleSpec = const TextSpec(fontSize: 28, weight: 700),
    this.labelSpec = const TextSpec(fontSize: 16, weight: 400),
    this.valueSpec = const TextSpec(fontSize: 14, weight: 600),
    this.yMin = double.nan,
    this.yMax = double.nan,
    this.barGap = 0.3,
    this.barRadius = 4,
    this.barFloor = 0,
    this.innerRadius = 0.55,
    this.centreLabel = "",
    this.pictoShape = PictoShape.person,
    this.pictoCount = 10,
    this.showPoints = false,
    this.pointSize = 0,
    this.pointColor = const Color(0x00000000),
    this.strokeWidth = 3,
    this.smooth = false,
    this.sheet,
    this.highlights = const [],
    this.notes = const [],
    this.play = 0,
    this.steps = const [],
    this.stepAt = 0,
    this.follow = ChartStepsFollow.time,
    this.ground = const Color(0x00000000),
    this.style = "",
    this.design = const ChartDesign(),
  });

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = ChartElement(ElementBase(id: ""));

  @override
  ElementKind get kind => ElementKind.chart;

  /// aroundTheChart is this element with its box back round the chart itself
  /// (see [ChartBody]), for when floating labels are switched off.
  ChartElement aroundTheChart() {
    if (body.isWhole) return this;
    var was = body.rectIn(Rect.fromLTWH(x, y, width, height));
    return copyWith(body: const ChartBody()).withBase(
      x: was.left,
      y: was.top,
      width: was.width,
      height: was.height,
    ) as ChartElement;
  }

  /// axisText is the type the axis titles are set in, and axisFigures how
  /// the axis numbers are written: their own where given, else the values'.
  TextSpec get axisText => axisSpec ?? labelSpec;
  ChartNumbers get axisFigures => axisNumbers ?? numbers;

  /// logs is whether it is drawn on a log axis: [logScale] on a chart with
  /// axes, whose numbers a log axis can show (see [_positiveOnly]).
  bool get logs => logScale && type.hasAxes && _positiveOnly;

  /// way is which of its type's ways it is drawn ([design]'s mode), or null
  /// for a type drawn one way.
  ChartWay? get way => ChartWay.of(type, design.mode);

  /// keyShows is what its key lists (ChartType.keyShows): nothing for
  /// candles short of their four series, which draw no candle.
  ChartKeyShows get keyShows => type.needsFourSeries && data.series.length < 4
      ? ChartKeyShows.none
      : type.keyShows(way);

  /// pictoCounted is whether its way reads [pictoCount]: icons sharing out
  /// the whole do; a row's icon a unit and one big icon do not, so the
  /// panels offer How many only here.
  bool get pictoCounted => way == ChartWay.pictogramIcons;

  /// barShare is the share of its slot a bar fills: what barGap leaves, the
  /// gap held to 0-0.9 however it was set (a design device writes any value).
  double get barShare => 1 - barGap.clamp(0.0, 0.9);

  /// showAxisLabels is whether there is any writing on the axes, tick values
  /// or titles, which the gutters round the plot are kept for.
  bool get showAxisLabels =>
      showXLabels || showYLabels || showsXTitle || showsYTitle;

  /// xLabels and yLabels are the type each axis is written in: the chart's
  /// label type, with whatever that axis was told instead.
  TextSpec get xLabels => _axisLabelSpec(xLabelSize, xLabelColor);
  TextSpec get yLabels => _axisLabelSpec(yLabelSize, yLabelColor);

  TextSpec _axisLabelSpec(double? size, Color? color) {
    var spec = labelSpec;
    if (size != null) spec = spec.copyWith(fontSize: size);
    if (color != null) spec = spec.copyWith(color: color);
    return spec;
  }

  /// showsXTitle and showsYTitle are whether each axis title is drawn:
  /// switched on and with something to say.
  bool get showsXTitle => showXTitle && xAxisLabel.isNotEmpty;
  bool get showsYTitle => showYTitle && yAxisLabel.isNotEmpty;

  /// _positiveOnly is whether a log axis can show its numbers: none below
  /// zero, one above. Zeros are allowed, at the axis bottom, since a new row
  /// is all zeros and must not switch the log scale off. Kept by the data:
  /// the axis asks as it reads each value.
  bool get _positiveOnly => _positive[data] ??= () {
        var any = false;
        for (var series in data.series) {
          for (var v in series.values) {
            if (v < 0) return false;
            if (v > 0) any = true;
          }
        }
        // An empty chart has nothing to scale.
        return any;
      }();

  static final _positive = Expando<bool>();

  /// descriptionText is the description's type: its own, else the label's.
  TextSpec get descriptionText => descriptionSpec ?? labelSpec;

  @override
  CanvasElement rebase(ElementBase base) => _copy(base);

  @override
  ChartElement withLink(SheetLink link) => copyWith(sheet: link);

  /// withType is it drawn as [type], its first series following the chart
  /// so one pinned to bars changes with it; the others and the rest of its
  /// numbers (which rows are estimates) kept. Every panel's change of type
  /// is this.
  ChartElement withType(ChartType type) => copyWith(
        type: type,
        data: data.copyWith(series: [
          for (var (i, series) in data.series.indexed)
            i == 0 ? series.copyWith(followChart: true) : series,
        ]),
      );

  /// asStep is the chart's own title, highlights, notes and date as a step
  /// named [name]: the step being worked on, as it stands.
  ChartStep asStep({String name = ""}) => ChartStep(
      name: name,
      title: title,
      highlights: highlights,
      notes: notes,
      at: sheet?.at ?? "");

  /// showingStep is the chart with [step]'s title, highlights, notes and
  /// date as its own; its data is not read again.
  ChartElement showingStep(ChartStep step) => copyWith(
      title: step.title,
      highlights: step.highlights,
      notes: step.notes,
      sheet: sheet?.copyWith(at: step.at));

  /// shown is its numbers and their reading, as drawn.
  ChartShown get shown => (data: data, reading: reading);

  /// withShown is the chart drawn with [s]'s numbers and reading.
  ChartElement withShown(ChartShown s) =>
      copyWith(data: s.data, reading: s.reading);

  ChartElement copyWith({
    ChartType? type,
    ChartData? data,
    ChartReading? reading,
    String? title,
    String? description,
    ChartLabel? titleBox,
    ChartLabel? descriptionBox,
    ChartBody? body,
    ChartAnimation? animation,
    ChartLegend? legend,
    bool? floatingLabels,
    TextSpec? descriptionSpec,
    String? xAxisLabel,
    String? yAxisLabel,
    bool? showGrid,
    bool? showAxes,
    bool? showXLabels,
    bool? showYLabels,
    double? xLabelSize,
    Color? xLabelColor,
    double? yLabelSize,
    Color? yLabelColor,
    double? xLabelGap,
    double? yLabelGap,
    bool? showXTitle,
    bool? showYTitle,
    bool? showLegend,
    bool? showValues,
    Color? gridColor,
    Color? axisColor,
    Color? riseColor,
    List<Color>? sliceColors,
    Color? fallColor,
    int? axisSteps,
    bool? logScale,
    ChartNumbers? numbers,
    ChartNumbers? axisNumbers,
    bool axisFollowsValues = false,
    TextSpec? axisSpec,
    double? axisGap,
    BoxSpec? box,
    TextSpec? titleSpec,
    TextSpec? labelSpec,
    TextSpec? valueSpec,
    double? yMin,
    double? yMax,
    double? barGap,
    double? barRadius,
    double? barFloor,
    double? innerRadius,
    String? centreLabel,
    PictoShape? pictoShape,
    int? pictoCount,
    bool? showPoints,
    double? pointSize,
    Color? pointColor,
    double? strokeWidth,
    bool? smooth,
    SheetLink? sheet,
    List<ChartHighlight>? highlights,
    List<ChartNote>? notes,
    double? play,
    List<ChartStep>? steps,
    int? stepAt,
    ChartStepsFollow? follow,
    Color? ground,
    String? style,
    ChartDesign? design,
  }) =>
      _copy(base,
          type: type,
          data: data,
          reading: reading,
          title: title,
          description: description,
          titleBox: titleBox,
          descriptionBox: descriptionBox,
          body: body,
          animation: animation,
          legend: legend,
          floatingLabels: floatingLabels,
          descriptionSpec: descriptionSpec,
          xAxisLabel: xAxisLabel,
          yAxisLabel: yAxisLabel,
          showGrid: showGrid,
          showAxes: showAxes,
          showXLabels: showXLabels,
          showYLabels: showYLabels,
          xLabelSize: xLabelSize,
          xLabelColor: xLabelColor,
          yLabelSize: yLabelSize,
          yLabelColor: yLabelColor,
          xLabelGap: xLabelGap,
          yLabelGap: yLabelGap,
          showXTitle: showXTitle,
          showYTitle: showYTitle,
          showLegend: showLegend,
          showValues: showValues,
          gridColor: gridColor,
          axisColor: axisColor,
          riseColor: riseColor,
          sliceColors: sliceColors,
          fallColor: fallColor,
          axisSteps: axisSteps,
          logScale: logScale,
          numbers: numbers,
          axisNumbers: axisNumbers,
          axisFollowsValues: axisFollowsValues,
          axisSpec: axisSpec,
          axisGap: axisGap,
          box: box,
          titleSpec: titleSpec,
          labelSpec: labelSpec,
          valueSpec: valueSpec,
          yMin: yMin,
          yMax: yMax,
          barGap: barGap,
          barRadius: barRadius,
          barFloor: barFloor,
          innerRadius: innerRadius,
          centreLabel: centreLabel,
          pictoShape: pictoShape,
          pictoCount: pictoCount,
          showPoints: showPoints,
          pointSize: pointSize,
          pointColor: pointColor,
          strokeWidth: strokeWidth,
          smooth: smooth,
          sheet: sheet,
          highlights: highlights,
          notes: notes,
          play: play,
          steps: steps,
          stepAt: stepAt,
          follow: follow,
          ground: ground,
          style: style,
          design: design);

  /// mapOwnColours maps the chart's series, type, box, highlights, notes,
  /// story steps and arrival, and its own colours: the grid's and axes'
  /// hidden while they are off, the axis labels' (none is the label type's,
  /// and stays none) while those labels are off, the points' and the ground
  /// while transparent (as they are saved). The series', slices' and up and
  /// down colours are seen where its way draws them (ChartType.coloursDrawn);
  /// its key lists no others (keyShows).
  @override
  ChartElement mapOwnColours(ColourMap f) {
    var p = ColourPass(f);
    var drawn = type.coloursDrawn(way);
    var slicesShown = drawn.contains(ChartColourKind.slices);
    // A slice without a colour of its own may take its series'.
    var seriesShown = drawn.contains(ChartColourKind.series) || slicesShown;
    var data =
        p.part(this.data, (d) => d.mapColours(f.shownOnlyIf(seriesShown)));
    var animation = p.part(this.animation, (a) => a.mapColours(f));
    var descriptionSpec =
        p.partOrNone(this.descriptionSpec, (s) => s.mapColours(f));
    var xLabelColor = p.orNone(this.xLabelColor, shown: showXLabels);
    var yLabelColor = p.orNone(this.yLabelColor, shown: showYLabels);
    var gridColor = p(this.gridColor, shown: showGrid);
    var axisColor = p(this.axisColor, shown: showAxes);
    var riseFallShown = drawn.contains(ChartColourKind.riseFall);
    var riseColor = p(this.riseColor, shown: riseFallShown);
    var fallColor = p(this.fallColor, shown: riseFallShown);
    var sliceColors = p.list(this.sliceColors, (c) => p(c, shown: slicesShown));
    var axisSpec = p.partOrNone(this.axisSpec, (s) => s.mapColours(f));
    var box = p.part(this.box, (b) => b.mapColours(f));
    var titleSpec = p.part(this.titleSpec, (s) => s.mapColours(f));
    var labelSpec = p.part(this.labelSpec, (s) => s.mapColours(f));
    var valueSpec = p.part(this.valueSpec, (s) => s.mapColours(f));
    var pointColor =
        p(this.pointColor, shown: showPoints && this.pointColor.a > 0);
    var highlights = p.list(this.highlights, (h) => h.mapColours(f));
    var notes = p.list(this.notes, (n) => n.mapColours(f));
    var steps = p.list(this.steps, (s) => s.mapColours(f));
    var ground = p(this.ground, shown: this.ground.a > 0);
    if (!p.changed) return this;
    return copyWith(
      data: data,
      animation: animation,
      descriptionSpec: descriptionSpec,
      xLabelColor: xLabelColor,
      yLabelColor: yLabelColor,
      gridColor: gridColor,
      axisColor: axisColor,
      riseColor: riseColor,
      fallColor: fallColor,
      sliceColors: sliceColors,
      axisSpec: axisSpec,
      box: box,
      titleSpec: titleSpec,
      labelSpec: labelSpec,
      valueSpec: valueSpec,
      pointColor: pointColor,
      highlights: highlights,
      notes: notes,
      steps: steps,
      ground: ground,
    );
  }

  /// _copy is copyWith's and rebase's one body, so neither drops a field.
  ChartElement _copy(
    ElementBase newBase, {
    ChartType? type,
    ChartData? data,
    ChartReading? reading,
    String? title,
    String? description,
    ChartLabel? titleBox,
    ChartLabel? descriptionBox,
    ChartBody? body,
    ChartAnimation? animation,
    ChartLegend? legend,
    bool? floatingLabels,
    TextSpec? descriptionSpec,
    String? xAxisLabel,
    String? yAxisLabel,
    bool? showGrid,
    bool? showAxes,
    bool? showXLabels,
    bool? showYLabels,
    double? xLabelSize,
    Color? xLabelColor,
    double? yLabelSize,
    Color? yLabelColor,
    double? xLabelGap,
    double? yLabelGap,
    bool? showXTitle,
    bool? showYTitle,
    bool? showLegend,
    bool? showValues,
    Color? gridColor,
    Color? axisColor,
    Color? riseColor,
    List<Color>? sliceColors,
    Color? fallColor,
    int? axisSteps,
    bool? logScale,
    ChartNumbers? numbers,
    ChartNumbers? axisNumbers,
    bool axisFollowsValues = false,
    TextSpec? axisSpec,
    double? axisGap,
    BoxSpec? box,
    TextSpec? titleSpec,
    TextSpec? labelSpec,
    TextSpec? valueSpec,
    double? yMin,
    double? yMax,
    double? barGap,
    double? barRadius,
    double? barFloor,
    double? innerRadius,
    String? centreLabel,
    PictoShape? pictoShape,
    int? pictoCount,
    bool? showPoints,
    double? pointSize,
    Color? pointColor,
    double? strokeWidth,
    bool? smooth,
    SheetLink? sheet,
    List<ChartHighlight>? highlights,
    List<ChartNote>? notes,
    double? play,
    List<ChartStep>? steps,
    int? stepAt,
    ChartStepsFollow? follow,
    Color? ground,
    String? style,
    ChartDesign? design,
  }) =>
      ChartElement(newBase,
          type: type ?? this.type,
          data: data ?? this.data,
          reading: reading ?? this.reading,
          title: title ?? this.title,
          description: description ?? this.description,
          titleBox: titleBox ?? this.titleBox,
          descriptionBox: descriptionBox ?? this.descriptionBox,
          body: body ?? this.body,
          animation: animation ?? this.animation,
          legend: legend ?? this.legend,
          floatingLabels: floatingLabels ?? this.floatingLabels,
          descriptionSpec: descriptionSpec ?? this.descriptionSpec,
          xAxisLabel: xAxisLabel ?? this.xAxisLabel,
          yAxisLabel: yAxisLabel ?? this.yAxisLabel,
          showGrid: showGrid ?? this.showGrid,
          showAxes: showAxes ?? this.showAxes,
          showXLabels: showXLabels ?? this.showXLabels,
          showYLabels: showYLabels ?? this.showYLabels,
          xLabelSize: xLabelSize ?? this.xLabelSize,
          xLabelColor: xLabelColor ?? this.xLabelColor,
          yLabelSize: yLabelSize ?? this.yLabelSize,
          yLabelColor: yLabelColor ?? this.yLabelColor,
          xLabelGap: xLabelGap ?? this.xLabelGap,
          yLabelGap: yLabelGap ?? this.yLabelGap,
          showXTitle: showXTitle ?? this.showXTitle,
          showYTitle: showYTitle ?? this.showYTitle,
          showLegend: showLegend ?? this.showLegend,
          showValues: showValues ?? this.showValues,
          gridColor: gridColor ?? this.gridColor,
          axisColor: axisColor ?? this.axisColor,
          riseColor: riseColor ?? this.riseColor,
          sliceColors: sliceColors ?? this.sliceColors,
          fallColor: fallColor ?? this.fallColor,
          axisSteps: axisSteps ?? this.axisSteps,
          logScale: logScale ?? this.logScale,
          numbers: numbers ?? this.numbers,
          // A flag because null is the value being set ("follow the values").
          axisNumbers:
              axisFollowsValues ? null : (axisNumbers ?? this.axisNumbers),
          axisSpec: axisSpec ?? this.axisSpec,
          axisGap: axisGap ?? this.axisGap,
          box: box ?? this.box,
          titleSpec: titleSpec ?? this.titleSpec,
          labelSpec: labelSpec ?? this.labelSpec,
          valueSpec: valueSpec ?? this.valueSpec,
          yMin: yMin ?? this.yMin,
          yMax: yMax ?? this.yMax,
          barGap: barGap ?? this.barGap,
          barRadius: barRadius ?? this.barRadius,
          barFloor: barFloor ?? this.barFloor,
          innerRadius: innerRadius ?? this.innerRadius,
          centreLabel: centreLabel ?? this.centreLabel,
          pictoShape: pictoShape ?? this.pictoShape,
          pictoCount: pictoCount ?? this.pictoCount,
          showPoints: showPoints ?? this.showPoints,
          pointSize: pointSize ?? this.pointSize,
          pointColor: pointColor ?? this.pointColor,
          strokeWidth: strokeWidth ?? this.strokeWidth,
          smooth: smooth ?? this.smooth,
          sheet: sheet ?? this.sheet,
          highlights: highlights ?? this.highlights,
          notes: notes ?? this.notes,
          play: play ?? this.play,
          steps: steps ?? this.steps,
          stepAt: stepAt ?? this.stepAt,
          follow: follow ?? this.follow,
          ground: ground ?? this.ground,
          style: style ?? this.style,
          design: design ?? this.design);

  @override
  Map<String, dynamic> props() => {
        "type": type.name,
        "data": data.toJson(),
        if (title.isNotEmpty) "title": title,
        if (description.isNotEmpty) "desc": description,
        if (titleBox._toJson().isNotEmpty) "titleBox": titleBox._toJson(),
        if (descriptionBox._toJson().isNotEmpty)
          "descBox": descriptionBox._toJson(),
        if (!body.isWhole) "body": body._toJson(),
        if (animation.any) "anim": animation.toJson(),
        // Kept even with the legend switched off, so it comes back as left.
        if (showLegend || legend.toJson().length > 1)
          "legendSpec": legend.toJson(),
        if (floatingLabels) "floatLabels": true,
        if (descriptionSpec != null) "descSpec": descriptionSpec!.toJson(),
        if (xAxisLabel.isNotEmpty) "xlabel": xAxisLabel,
        if (yAxisLabel.isNotEmpty) "ylabel": yAxisLabel,
        "grid": showGrid,
        "axes": showAxes,
        // Both axes off is one key, which every build reads.
        if (!showXLabels && !showYLabels) "noAxisLabels": true,
        if (!showXLabels && showYLabels) "noXLabels": true,
        if (!showYLabels && showXLabels) "noYLabels": true,
        if (xLabelSize != null) "xLabelSize": xLabelSize,
        if (xLabelColor != null) "xLabelColor": colorToJson(xLabelColor!),
        if (yLabelSize != null) "yLabelSize": yLabelSize,
        if (yLabelColor != null) "yLabelColor": colorToJson(yLabelColor!),
        if (xLabelGap != _defaults.xLabelGap) "xLabelGap": xLabelGap,
        if (yLabelGap != _defaults.yLabelGap) "yLabelGap": yLabelGap,
        if (!showXTitle) "noXTitle": true,
        if (!showYTitle) "noYTitle": true,
        "legend": showLegend,
        "values": showValues,
        "gridColor": colorToJson(gridColor),
        "axisColor": colorToJson(axisColor),
        if (axisSteps > 0) "axisSteps": axisSteps,
        if (logScale) "log": true,
        if (numbers.toJson().isNotEmpty) "numbers": numbers.toJson(),
        if (axisNumbers != null) "axisNumbers": axisNumbers!.toJson(),
        if (axisSpec != null) "axisSpec": axisSpec!.toJson(),
        if (axisGap != _defaults.axisGap) "axisGap": axisGap,
        "riseColor": colorToJson(riseColor),
        if (sliceColors.isNotEmpty)
          "sliceColors": [for (var c in sliceColors) colorToJson(c)],
        "fallColor": colorToJson(fallColor),
        if (!chartBoxIsPlain(box)) "box": box.toJson(),
        "titleSpec": titleSpec.toJson(),
        "labelSpec": labelSpec.toJson(),
        "valueSpec": valueSpec.toJson(),
        if (!yMin.isNaN) "ymin": yMin,
        if (!yMax.isNaN) "ymax": yMax,
        "barGap": barGap,
        "barRadius": barRadius,
        if (barFloor > 0) "barFloor": barFloor,
        "inner": innerRadius,
        if (centreLabel.isNotEmpty) "centre": centreLabel,
        if (pictoShape != _defaults.pictoShape) "picto": pictoShape.name,
        if (pictoCount != _defaults.pictoCount) "pictoN": pictoCount,
        "sw": strokeWidth,
        if (showPoints) "points": true,
        if (pointSize > 0) "pointSize": pointSize,
        if (pointColor.a > 0) "pointColor": colorToJson(pointColor),
        if (smooth) "smooth": true,
        if (sheet != null) "sheet": sheet!.toJson(),
        if (highlights.isNotEmpty)
          "highlights": [for (var h in highlights) h.toJson()],
        if (notes.isNotEmpty) "notes": [for (var n in notes) n.toJson()],
        if (play > 0) "play": play,
        if (steps.isNotEmpty) "steps": [for (var st in steps) st.toJson()],
        if (steps.isNotEmpty) "stepAt": stepAt,
        if (follow != _defaults.follow) "follow": follow.name,
        if (ground.a > 0) "panel": colorToJson(ground),
        if (style.isNotEmpty) "style": style,
        if (design.any) "design": design.toJson(),
      };

  factory ChartElement.fromJson(Map<String, dynamic> json, ElementBase b) {
    var steps =
        jsonList(json["steps"], ChartStep.fromJson, most: maxChartMarkings);
    // The readings its fields share: a switch that is off unless saved on,
    // and an axis' own size or colour, null for the chart's.
    bool on(String key) => jsonBool(json[key], false);
    double? size(String key) => jsonNum(json[key]) == null
        ? null
        : TextSpec.fontSizeOf(json[key], _defaults.labelSpec.fontSize);
    Color? colour(String key) =>
        json[key] == null ? null : colorFromJson(json[key]);
    return ChartElement(b,
        type: jsonEnum(ChartType.values, json["type"], _defaults.type),
        data: jsonSpec(json["data"], ChartData.fromJson, _defaults.data),
        title: jsonLabel(json["title"], _defaults.title),
        description: jsonString(json["desc"], _defaults.description),
        titleBox: jsonSpec(
            json["titleBox"], ChartLabel._fromJson, _defaults.titleBox),
        descriptionBox: jsonSpec(
            json["descBox"], ChartLabel._fromJson, _defaults.descriptionBox),
        body: jsonSpec(json["body"], ChartBody._fromJson, _defaults.body),
        animation: jsonSpec(
            json["anim"], ChartAnimation.fromJson, _defaults.animation),
        legend: jsonSpec(
            json["legendSpec"], ChartLegend.fromJson, _defaults.legend),
        floatingLabels: on("floatLabels"),
        descriptionSpec:
            jsonSpec<TextSpec?>(json["descSpec"], TextSpec.fromJson, null),
        xAxisLabel: jsonLabel(json["xlabel"], _defaults.xAxisLabel),
        yAxisLabel: jsonLabel(json["ylabel"], _defaults.yAxisLabel),
        showGrid: jsonBool(json["grid"], true),
        showAxes: jsonBool(json["axes"], true),
        showXLabels: !on("noAxisLabels") && !on("noXLabels"),
        showYLabels: !on("noAxisLabels") && !on("noYLabels"),
        xLabelSize: size("xLabelSize"),
        xLabelColor: colour("xLabelColor"),
        yLabelSize: size("yLabelSize"),
        yLabelColor: colour("yLabelColor"),
        xLabelGap:
            jsonLength(json["xLabelGap"], _defaults.xLabelGap, signed: true),
        yLabelGap:
            jsonLength(json["yLabelGap"], _defaults.yLabelGap, signed: true),
        showXTitle: !on("noXTitle"),
        showYTitle: !on("noYTitle"),
        showLegend: on("legend"),
        showValues: on("values"),
        gridColor: colorFromJson(json["gridColor"], _defaults.gridColor),
        axisSteps: jsonInt(json["axisSteps"], _defaults.axisSteps).clamp(0, 40),
        logScale: on("log"),
        numbers:
            jsonSpec(json["numbers"], ChartNumbers.fromJson, _defaults.numbers),
        // Null when nothing is saved: the axis follows the values.
        axisNumbers: jsonSpec<ChartNumbers?>(
            json["axisNumbers"], ChartNumbers.fromJson, null),
        axisSpec:
            jsonSpec<TextSpec?>(json["axisSpec"], TextSpec.fromJson, null),
        axisGap: jsonLength(json["axisGap"], _defaults.axisGap, signed: true),
        riseColor: colorFromJson(json["riseColor"], _defaults.riseColor),
        sliceColors: jsonList(
            json["sliceColors"], (c) => c is num ? colorFromJson(c) : null,
            most: ChartData.maxChartPoints),
        fallColor: colorFromJson(json["fallColor"], _defaults.fallColor),
        axisColor: colorFromJson(json["axisColor"], _defaults.axisColor),
        box: jsonSpec(json["box"], BoxSpec.fromJson, _defaults.box),
        titleSpec:
            jsonSpec(json["titleSpec"], TextSpec.fromJson, _defaults.titleSpec),
        labelSpec:
            jsonSpec(json["labelSpec"], TextSpec.fromJson, _defaults.labelSpec),
        valueSpec:
            jsonSpec(json["valueSpec"], TextSpec.fromJson, _defaults.valueSpec),
        yMin: jsonDouble(json["ymin"], _defaults.yMin),
        yMax: jsonDouble(json["ymax"], _defaults.yMax),
        // As far as the painter spaces bars: past nine tenths a bar is
        // a hairline.
        barGap: jsonIn(json["barGap"], _defaults.barGap, 0, 0.9),
        barRadius: jsonLength(json["barRadius"], _defaults.barRadius),
        barFloor: jsonLength(json["barFloor"], _defaults.barFloor),
        innerRadius: jsonIn(json["inner"], _defaults.innerRadius, 0, 1),
        centreLabel: jsonString(json["centre"], _defaults.centreLabel),
        pictoShape:
            jsonEnum(PictoShape.values, json["picto"], _defaults.pictoShape),
        pictoCount: jsonInt(json["pictoN"], _defaults.pictoCount)
            .clamp(1, _maxPictoCount),
        strokeWidth: jsonLength(json["sw"], _defaults.strokeWidth),
        showPoints: on("points"),
        pointSize:
            jsonDouble(json["pointSize"], _defaults.pointSize).clamp(0, 200),
        pointColor: colorFromJson(json["pointColor"], _defaults.pointColor),
        smooth: on("smooth"),
        sheet: SheetLink.fromJson(json["sheet"]),
        highlights: jsonList(json["highlights"], ChartHighlight.fromJson,
            most: maxChartMarkings),
        notes:
            jsonList(json["notes"], ChartNote.fromJson, most: maxChartMarkings),
        play: jsonDouble(json["play"], _defaults.play).clamp(0, 600).toDouble(),
        steps: steps,
        stepAt: steps.isEmpty
            ? _defaults.stepAt
            : jsonInt(json["stepAt"], _defaults.stepAt)
                .clamp(0, steps.length - 1),
        follow:
            jsonEnum(ChartStepsFollow.values, json["follow"], _defaults.follow),
        ground: colorFromJson(json["panel"], _defaults.ground),
        style: jsonString(json["style"], _defaults.style),
        design: ChartDesign.fromJson(json["design"]));
  }
}
