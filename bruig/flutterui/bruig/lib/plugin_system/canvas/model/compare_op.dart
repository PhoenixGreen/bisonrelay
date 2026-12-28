// compare_op.dart is how a rule tests a number, shared by a chart's
// highlights and a table's styles so the two offer, say and save the same
// comparisons.

/// CompareOp is a number's test against a value: "at least 40". Saved as
/// its [symbol].
enum CompareOp {
  atLeast(">=", "at least", "or more"),
  atMost("<=", "at most", "or less"),
  over(">", "over"),
  under("<", "under"),
  exactly("=", "exactly");

  final String symbol;

  /// words come before the value ("at least 40"); [_after], where set, is
  /// said after it instead ("40 or more").
  final String words;
  final String? _after;
  const CompareOp(this.symbol, this.words, [this._after]);

  /// holds is whether [v] passes against [value].
  bool holds(double v, double value) => switch (this) {
        atLeast => v >= value,
        atMost => v <= value,
        over => v > value,
        under => v < value,
        exactly => v == value,
      };

  /// shortWords are the words beside a value already said: "or more".
  String get shortWords => _after ?? words;

  /// sentence is "is [v] or more", "is over [v]", "is [v]".
  String sentence(String v) => _after != null
      ? "is $v $_after"
      : this == exactly
          ? "is $v"
          : "is $words $v";

  /// fromSymbol is the comparison saved as [symbol]; at least for any
  /// other.
  static CompareOp fromSymbol(Object? symbol) =>
      values.where((o) => o.symbol == symbol).firstOrNull ?? atLeast;
}
