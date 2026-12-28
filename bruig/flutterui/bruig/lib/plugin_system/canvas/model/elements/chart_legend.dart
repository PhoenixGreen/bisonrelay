import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';

// chart_legend.dart is a chart's key: where it sits, which way it runs, how
// big it is and what each entry says.

enum LegendPlacement {
  top("Top"),
  bottom("Bottom"),
  left("Left"),
  right("Right");

  final String label;
  const LegendPlacement(this.label);

  bool get isSide => this == left || this == right;
}

/// ChartLegend is everything about the key but whether it is shown, which
/// stays on the element as showLegend, where saved documents keep it.
class ChartLegend {
  final LegendPlacement placement;

  /// vertical puts one entry per line; otherwise entries wrap along the
  /// width given, which suits a key above or below the chart.
  final bool vertical;

  /// scale sizes the key against the chart's label size, so it stays in
  /// proportion when the labels change and can still differ from them.
  final double scale;

  /// spacing is the gap between entries, in ems of the key's type.
  final double spacing;

  /// x and y are where the key sits when the labels float, as fractions of
  /// the chart's box: NaN until dragged, and then [placement] stops deciding.
  final double x;
  final double y;

  /// entryJoin goes between an entry's name and number: one of [entryJoins].
  final String entryJoin;

  /// values writes each entry's number beside its name, apart from the
  /// chart's showValues so a radial bar can show its numbers only in the key.
  final bool values;

  const ChartLegend({
    this.placement = LegendPlacement.top,
    this.vertical = false,
    this.scale = 1,
    this.spacing = 1,
    this.values = false,
    this.entryJoin = ": ",
    this.x = double.nan,
    this.y = double.nan,
  });

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = ChartLegend();

  /// hasPlace is whether it has been dragged somewhere of its own.
  bool get hasPlace => !x.isNaN && !y.isNaN;

  /// entryJoins are the ones offered, and the only ones read from a file.
  static const List<(String, String)> entryJoins = [
    (": ", "Colon"),
    (" - ", "Dash"),
    (" — ", "Long dash"),
    ("  ", "A space"),
    (" = ", "Equals"),
  ];

  ChartLegend copyWith({
    LegendPlacement? placement,
    bool? vertical,
    double? scale,
    double? spacing,
    bool? values,
    String? entryJoin,
    double? x,
    double? y,
    bool unplace = false,
  }) =>
      ChartLegend(
        placement: placement ?? this.placement,
        vertical: vertical ?? this.vertical,
        scale: scale ?? this.scale,
        spacing: spacing ?? this.spacing,
        values: values ?? this.values,
        entryJoin: entryJoin ?? this.entryJoin,
        x: unplace ? double.nan : (x ?? this.x),
        y: unplace ? double.nan : (y ?? this.y),
      );

  Map<String, dynamic> toJson() => {
        "at": placement.name,
        if (vertical) "vertical": true,
        if (scale != _defaults.scale) "scale": scale,
        if (spacing != _defaults.spacing) "spacing": spacing,
        if (values) "values": true,
        if (entryJoin != _defaults.entryJoin) "sep": entryJoin,
        if (hasPlace) "x": x,
        if (hasPlace) "y": y,
      };

  factory ChartLegend.fromJson(Map<String, dynamic> json) => ChartLegend(
        placement:
            jsonEnum(LegendPlacement.values, json["at"], _defaults.placement),
        vertical: jsonBool(json["vertical"], false),
        scale: jsonDouble(json["scale"], _defaults.scale).clamp(0.3, 4.0),
        spacing: jsonDouble(json["spacing"], _defaults.spacing).clamp(0.0, 6.0),
        values: jsonBool(json["values"], false),
        entryJoin: entryJoins.any((s) => s.$1 == json["sep"])
            ? json["sep"] as String
            : _defaults.entryJoin,
        x: jsonIn(json["x"], _defaults.x, -1, 2),
        y: jsonIn(json["y"], _defaults.y, -1, 2),
      );
}
