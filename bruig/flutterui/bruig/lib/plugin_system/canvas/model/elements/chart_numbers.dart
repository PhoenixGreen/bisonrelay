import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';

// chart_numbers.dart is how a number is written on a chart: the value axis,
// the bars and the legend all use it, so they always agree.

enum NumberStyle {
  /// automatic is the default; see [_automaticNumber].
  automatic("Automatic", "1000000, 12.5"),

  /// compact picks the unit per number (1.0K and 1.0T on one axis); the
  /// fixed styles scale by one amount, for numbers of one size.
  compact("Shortened", "1.2K, 3.4M, 5.6B"),
  plain("In full", "1,000,000"),
  thousands("Thousands", "1,000K"),
  millions("Millions", "1.0M"),
  billions("Billions", "0.0B");

  final String label;

  /// example is a sample beside the name, telling the styles apart.
  final String example;

  const NumberStyle(this.label, this.example);

  static NumberStyle fromName(String? name) =>
      values.firstWhere((s) => s.name == name, orElse: () => automatic);

  /// _by is what a number is divided by before it is written; meaningless for
  /// [compact], which picks per number.
  double get _by => switch (this) {
        automatic || compact || plain => 1,
        thousands => 1e3,
        millions => 1e6,
        billions => 1e9,
      };

  String get _suffix => switch (this) {
        automatic || compact || plain => "",
        thousands => "K",
        millions => "M",
        billions => "B",
      };
}

/// ChartNumbers is the style, decimals and thousands grouping. [decimals]
/// is ignored by automatic; zero means no point at all: "1M", not "1.0M".
class ChartNumbers {
  final NumberStyle style;
  final int decimals;

  /// separators groups the thousands: 1,000,000 rather than 1000000. On the
  /// scaled styles too, since a chart in thousands can still reach 1,000K.
  final bool separators;

  /// before and after go either side of every number ("\$300", "40%"),
  /// kept out of the data so the figures stay numbers.
  final String before;
  final String after;

  const ChartNumbers({
    this.style = NumberStyle.automatic,
    this.decimals = 1,
    this.separators = true,
    this.before = "",
    this.after = "",
  });

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = ChartNumbers();

  ChartNumbers copyWith(
          {NumberStyle? style,
          int? decimals,
          bool? separators,
          String? before,
          String? after}) =>
      ChartNumbers(
        style: style ?? this.style,
        decimals: decimals ?? this.decimals,
        separators: separators ?? this.separators,
        before: before ?? this.before,
        after: after ?? this.after,
      );

  /// format writes [v] out, with whatever goes either side of it. A minus
  /// sign goes before the currency's: -\$5, not \$-5.
  String format(double v) {
    var figures = _figures(v);
    if (figures.isEmpty || (before.isEmpty && after.isEmpty)) return figures;
    var negative = figures.startsWith("-");
    if (negative) figures = figures.substring(1);
    return "${negative ? "-" : ""}$before$figures$after";
  }

  String _figures(double v) {
    if (!v.isFinite) return "";
    if (style == NumberStyle.automatic) return _automaticNumber(v);

    var (by, suffix) = style == NumberStyle.compact
        ? _compactUnit(v)
        : (style._by, style._suffix);
    var scaled = v / by;
    var places = decimals.clamp(0, 6);
    var text = scaled.toStringAsFixed(places);
    // Trailing noughts are kept: two places gives "1.50M".
    return "${separators ? _grouped(text) : text}$suffix";
  }

  /// _grouped groups the whole part only: not the decimals or the sign.
  static String _grouped(String text) {
    var negative = text.startsWith("-");
    var body = negative ? text.substring(1) : text;
    var point = body.indexOf(".");
    var whole = point < 0 ? body : body.substring(0, point);
    var rest = point < 0 ? "" : body.substring(point);

    var out = StringBuffer();
    for (var i = 0; i < whole.length; i++) {
      if (i > 0 && (whole.length - i) % 3 == 0) out.write(",");
      out.write(whole[i]);
    }
    return "${negative ? "-" : ""}$out$rest";
  }

  Map<String, dynamic> toJson() => {
        if (style != _defaults.style) "style": style.name,
        if (decimals != _defaults.decimals) "decimals": decimals,
        if (!separators) "plain": true,
        if (before.isNotEmpty) "pre": before,
        if (after.isNotEmpty) "post": after,
      };

  factory ChartNumbers.fromJson(Map<String, dynamic> json) => ChartNumbers(
        style: NumberStyle.fromName(jsonStr(json["style"])),
        decimals: jsonInt(json["decimals"], _defaults.decimals).clamp(0, 6),
        separators: !jsonBool(json["plain"], false),
        before: jsonString(json["pre"], _defaults.before),
        after: jsonString(json["post"], _defaults.after),
      );
}

/// _compactUnit is what to divide [v] by and what letter to put after it: the
/// largest unit it reaches, up to Q (quadrillion).
(double, String) _compactUnit(double v) {
  var size = v.abs();
  if (size >= 1e15) return (1e15, "Q");
  if (size >= 1e12) return (1e12, "T");
  if (size >= 1e9) return (1e9, "B");
  if (size >= 1e6) return (1e6, "M");
  if (size >= 1e3) return (1e3, "K");
  return (1, "");
}

/// _automaticNumber writes [v] automatically: whole numbers as they are,
/// from ten thousand shortened (12k, 1.5M, 13.8B, 2.1T), fractions to two
/// places. Under a billion it writes what charts always have; past it, in
/// billions and trillions, not "13800.0M".
String _automaticNumber(double v) {
  if (v == v.roundToDouble() && v.abs() < 1e15) {
    var n = v.round();
    if (n.abs() >= 1e12) return "${(n / 1e12).toStringAsFixed(1)}T";
    if (n.abs() >= 1e9) return "${(n / 1e9).toStringAsFixed(1)}B";
    if (n.abs() >= 1000000) return "${(n / 1000000).toStringAsFixed(1)}M";
    if (n.abs() >= 10000) return "${(n / 1000).toStringAsFixed(0)}k";
    return "$n";
  }
  return v.toStringAsFixed(v.abs() < 1 ? 2 : 1);
}
