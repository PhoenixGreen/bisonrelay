import 'dart:math' as math;

import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/decimal_dates.dart';
import 'package:bruig/plugin_system/canvas/model/tabular_text.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:petitparser/petitparser.dart';

// sheet_formula.dart is the Data element's spreadsheet formulas: a cell typed
// "=SUM(B2:B9)" shows what it works out to. A formula is parsed into FNodes
// and worked out by _SheetCalc (data_sheet.dart) to a double, String, bool,
// SheetError or null (blank). Spreadsheet rules: blanks are 0 in sums and ""
// in text, SUM passes over text in a range, an error in a sum is the sum's.
// Dates are day numbers from 30 December 1899.

/// SheetError is an error a formula works out to, written as spreadsheets
/// do ([code]): #DIV/0!, #VALUE!, #REF! (a cell or range no sheet has, or
/// more cells than a formula may read), #NAME?, #N/A, #NUM!; and the
/// canvas's own, #CYCLE! (a formula reading itself) and #ERR! (one that
/// does not parse).
enum SheetError {
  divZero("#DIV/0!"),
  value("#VALUE!"),
  ref("#REF!"),
  badName("#NAME?"),
  notAvailable("#N/A"),
  badNumber("#NUM!"),
  cycle("#CYCLE!"),
  syntax("#ERR!");

  final String code;
  const SheetError(this.code);

  /// _coded is the error written [code], #ERR! for one no spreadsheet has.
  static SheetError _coded(String code) =>
      values.where((e) => e.code == code).firstOrNull ?? syntax;

  @override
  String toString() => code;
}

class _Thrown implements Exception {
  final SheetError error;
  const _Thrown(this.error);
}

Never _fail(SheetError e) => throw _Thrown(e);

// ---------- The tree ----------

sealed class FNode {
  const FNode();
}

class _FValue extends FNode {
  final Object? value;
  const _FValue(this.value);
}

class _FRef extends FNode {
  final int r, c;
  const _FRef(this.r, this.c);
}

class _FRange extends FNode {
  final int r0, c0, r1, c1;
  const _FRange(this.r0, this.c0, this.r1, this.c1);
}

class _FCall extends FNode {
  final String name;
  final List<FNode> args;
  const _FCall(this.name, this.args);
}

class _FUnary extends FNode {
  final _Unary op;
  final FNode x;
  const _FUnary(this.op, this.x);
}

class _FBinary extends FNode {
  final _Op op;
  final FNode a, b;
  const _FBinary(this.op, this.a, this.b);
}

/// _Unary is an operator before or after one value: -5, 20%.
enum _Unary { negate, percent }

/// _Op is an operator between two values, as a formula writes it
/// ([symbol]): arithmetic, joining words, and comparing.
enum _Op {
  add("+"),
  subtract("-"),
  multiply("*"),
  divide("/"),
  power("^"),
  join("&"),
  equal("="),
  notEqual("<>"),
  less("<"),
  more(">"),
  atMost("<="),
  atLeast(">=");

  final String symbol;
  const _Op(this.symbol);

  /// comparisons are the ones comparing, longest first, as they are read.
  static const comparisons = [atMost, atLeast, notEqual, equal, less, more];

  static _Op? _written(String symbol) =>
      values.where((o) => o.symbol == symbol).firstOrNull;

  /// holds is whether a comparison is true of two values [_compareValues]
  /// orders as [d].
  bool holds(int d) => switch (this) {
        equal => d == 0,
        notEqual => d != 0,
        less => d < 0,
        more => d > 0,
        atMost => d <= 0,
        _ => d >= 0,
      };
}

// ---------- Parsing ----------

(int, int)? _a1(String s) => cellAt(s.toUpperCase());

Parser<FNode> _build() {
  var expr = undefined<FNode>();

  var number = (digit().plus() &
              (char('.') & digit().plus()).optional() &
              (anyOf('eE') & anyOf('+-').optional() & digit().plus())
                  .optional() |
          char('.') & digit().plus())
      .flatten()
      .trim()
      .map<FNode>((s) => _FValue(double.parse(s)));
  var text = (char('"') &
          (string('""').map((_) => '"') | pattern('^"')).star() &
          char('"'))
      .map<FNode>((v) => _FValue((v[1] as List).join()))
      .trim();
  var cell = (char(r'$').optional() &
          letter().plus() &
          char(r'$').optional() &
          digit().plus())
      .flatten();
  var range = (cell & char(':') & cell).map<FNode>((v) {
    var a = _a1(v[0] as String), b = _a1(v[2] as String);
    if (a == null || b == null) return const _FValue(SheetError.ref);
    return _FRange(math.min(a.$1, b.$1), math.min(a.$2, b.$2),
        math.max(a.$1, b.$1), math.max(a.$2, b.$2));
  }).trim();
  var ref = cell.map<FNode>((s) {
    var at = _a1(s);
    return at == null ? const _FValue(SheetError.ref) : _FRef(at.$1, at.$2);
  }).trim();
  var args = (expr &
          ((char(',') | char(';')).trim() & expr).map((v) => v[1]).star())
      .map<List<FNode>>((v) => [v[0] as FNode, ...(v[1] as List).cast<FNode>()])
      .optional()
      .map((v) => v ?? const <FNode>[]);
  var call = ((letter() & (word() | char('.')).star()).flatten().trim() &
          char('(').trim() &
          args &
          char(')').trim())
      .map<FNode>(
          (v) => _FCall((v[0] as String).toUpperCase(), v[2] as List<FNode>));
  var boolean =
      (string('TRUE', ignoreCase: true) | string('FALSE', ignoreCase: true))
          .flatten()
          .trim()
          .map<FNode>((s) => _FValue(s.toUpperCase() == "TRUE"));
  var error = (char('#') & (word() | anyOf('/!?')).plus())
      .flatten()
      .trim()
      .map<FNode>((s) => _FValue(SheetError._coded(s.toUpperCase())));

  var builder = ExpressionBuilder<FNode>();
  builder.primitive(
      [call, range, ref, number, text, boolean, error].toChoiceParser());
  builder.group().wrapper(char('(').trim(), char(')').trim(), (l, v, r) => v);
  builder.group()
    ..prefix(char('-').trim(), (op, x) => _FUnary(_Unary.negate, x))
    ..prefix(char('+').trim(), (op, x) => x);
  builder
      .group()
      .postfix(char('%').trim(), (x, op) => _FUnary(_Unary.percent, x));
  // Each group binds less tightly than the one before.
  for (var ops in [
    [_Op.power],
    [_Op.multiply, _Op.divide],
    [_Op.add, _Op.subtract],
    [_Op.join],
    _Op.comparisons,
  ]) {
    var group = builder.group();
    for (var o in ops) {
      group.left(string(o.symbol).trim(), (a, _, b) => _FBinary(o, a, b));
    }
  }
  expr.set(builder.build());
  return expr.end();
}

final Parser<FNode> _parser = _build();
final Map<String, FNode?> _parsed = {};

/// parseFormula is the tree of [src] (without its "="), or null where it does
/// not parse. Cached: the same few formulas are worked out at every change.
FNode? parseFormula(String src) {
  // A formula longer than any sheet's (deeply nested brackets) is refused
  // before the parser recurses through it.
  if (src.length > _maxFormulaLength) return null;
  if (_parsed.length > 4000) _parsed.clear();
  return _parsed.putIfAbsent(src, () {
    try {
      var r = _parser.parse(src);
      return r is Success<FNode> ? r.value : null;
    } catch (_) {
      return null;
    }
  });
}

/// _maxFormulaLength is the longest formula worked out, as spreadsheets have.
const _maxFormulaLength = 8192;

/// _maxFormulaCells is the most cells one formula reads, across all its
/// ranges once each is clipped to its sheet: every cell a sheet holds, once.
/// A formula over a bare reader, with no sheet to clip to, is held to it too.
const _maxFormulaCells = DataSheet.maxCells;

// ---------- Working out ----------

/// evaluateFormula works [node] out against [cell], each cell's value, an
/// error where it fails.
/// Its ranges are clipped to [within] (the sheet's used cells) where given:
/// the cells past them are blank, counted as blanks but never read.
Object? evaluateFormula(FNode node, Object? Function(int r, int c) cell,
    {CellRange? within}) {
  try {
    var v = _Eval(cell, within).eval(node);
    if (v is _Grid) return v.at(0, 0);
    return v;
  } on _Thrown catch (t) {
    return t.error;
  } catch (_) {
    // Anything else (a number too big to round, a date past the calendar, a
    // stack too deep) is the formula's error, not the sheet's or canvas's.
    return SheetError.badNumber;
  }
}

/// _Grid is a range's [rows] by [cols] cells, of which only the first
/// [filledRows] by [filledCols] are read, row by row, into [cells]: the rest
/// lie past the sheet, and are blank.
class _Grid {
  final int rows, cols, filledRows, filledCols;
  final List<Object?> cells;
  const _Grid(
      this.rows, this.cols, this.cells, this.filledRows, this.filledCols);
  _Grid.one(Object? v) : this(1, 1, [v], 1, 1);

  int get size => rows * cols;
  int get blanksPast => size - cells.length;

  Object? at(int r, int c) =>
      r < filledRows && c < filledCols ? cells[r * filledCols + c] : null;

  /// flatAt is the [i]th cell counted row by row through the whole range.
  Object? flatAt(int i) => at(i ~/ cols, i % cols);

  /// read is each cell read, with where it is counted row by row through the
  /// whole range, in that order.
  Iterable<(int, Object?)> get read sync* {
    for (var r = 0; r < filledRows; r++) {
      for (var c = 0; c < filledCols; c++) {
        yield (r * cols + c, cells[r * filledCols + c]);
      }
    }
  }

  /// firstPast is where the first blank past the cells read is, counted as
  /// [read] counts; null where every cell was read.
  int? get firstPast => filledCols < cols
      ? filledCols
      : (filledRows < rows ? filledRows * cols : null);

  _Grid column(int c) => _Grid(
      rows, 1, [for (var r = 0; r < filledRows; r++) at(r, c)], filledRows, 1);
}

/// formulaNow is the time TODAY() reads: a test's own clock where it sets
/// one, to see a sheet's day turn.
@visibleForTesting
DateTime Function() formulaNow = DateTime.now;

/// formulaQuarter is which quarter of an hour it is by [formulaNow]: a
/// sheet's values are kept no longer, so TODAY() turns at midnight.
int formulaQuarter() => formulaNow().millisecondsSinceEpoch ~/ 900000;

/// serialOf is [d]'s spreadsheet day number.
double serialOf(DateTime d) => DateTime.utc(d.year, d.month, d.day)
    .difference(DateTime.utc(1899, 12, 30))
    .inDays
    .toDouble();

DateTime _dateOf(double serial) =>
    DateTime.utc(1899, 12, 30).add(Duration(days: serial.floor()));

class _Eval {
  final Object? Function(int r, int c) cell;
  final CellRange? within;

  /// _read is how many cells its ranges have read so far.
  int _read = 0;
  _Eval(this.cell, this.within);

  Object? eval(FNode n) => switch (n) {
        _FValue(:var value) => value is SheetError ? _fail(value) : value,
        _FRef(:var r, :var c) => _cellValue(r, c),
        _FRange(:var r0, :var c0, :var r1, :var c1) =>
          _range(CellRange(r0, c0, r1, c1)),
        _FUnary(op: _Unary.negate, :var x) => -_num(eval(x)),
        _FUnary(op: _Unary.percent, :var x) => _num(eval(x)) / 100,
        _FBinary(:var op, :var a, :var b) => _binary(op, eval(a), eval(b)),
        _FCall(:var name, :var args) => _call(name, args),
      };

  _Grid _range(CellRange all) {
    var g = within == null ? all : all.clippedTo(within!);
    _read += g.rows * g.cols;
    if (_read > _maxFormulaCells) _fail(SheetError.ref);
    return _Grid(
        all.rows,
        all.cols,
        [
          for (var r = g.r0; r <= g.r1; r++)
            for (var c = g.c0; c <= g.c1; c++) cell(r, c)
        ],
        g.rows,
        g.cols);
  }

  Object? _cellValue(int r, int c) {
    var v = cell(r, c);
    if (v is SheetError) _fail(v);
    return v;
  }

  Object? _scalar(Object? v) {
    if (v is _Grid) {
      if (v.size == 1) return _scalar(v.at(0, 0));
      _fail(SheetError.value);
    }
    if (v is SheetError) _fail(v);
    return v;
  }

  double _num(Object? v) {
    v = _scalar(v);
    return switch (v) {
      null => 0,
      double d => d,
      int i => i.toDouble(),
      bool b => b ? 1 : 0,
      String s => cellNumber(s) ?? _fail(SheetError.value),
      _ => _fail(SheetError.value),
    };
  }

  String _text(Object? v) {
    v = _scalar(v);
    return switch (v) {
      null => "",
      bool b => b ? "TRUE" : "FALSE",
      double d => generalNumber(d),
      _ => "$v",
    };
  }

  bool _bool(Object? v) {
    v = _scalar(v);
    return switch (v) {
      null => false,
      bool b => b,
      double d => d != 0,
      String s when s.toUpperCase() == "TRUE" => true,
      String s when s.toUpperCase() == "FALSE" => false,
      _ => _fail(SheetError.value),
    };
  }

  Object? _binary(_Op op, Object? a, Object? b) {
    switch (op) {
      case _Op.add:
        return _num(a) + _num(b);
      case _Op.subtract:
        return _num(a) - _num(b);
      case _Op.multiply:
        return _num(a) * _num(b);
      case _Op.divide:
        var d = _num(b);
        if (d == 0) _fail(SheetError.divZero);
        return _num(a) / d;
      case _Op.power:
        var r = math.pow(_num(a), _num(b)).toDouble();
        if (r.isNaN || r.isInfinite) _fail(SheetError.badNumber);
        return r;
      case _Op.join:
        return _text(a) + _text(b);
      default:
        return op.holds(_compareValues(_scalar(a), _scalar(b)));
    }
  }

  /// _numbers is every number [args] give, ranges spread out; a range's
  /// text, TRUE/FALSE and blanks are passed over (SUM, AVERAGE).
  List<double> _numbers(List<FNode> args) {
    var out = <double>[];
    for (var a in args) {
      var v = eval(a);
      if (v is _Grid) {
        for (var x in v.cells) {
          if (x is SheetError) _fail(x);
          if (x is double) out.add(x);
        }
      } else {
        out.add(_num(v));
      }
    }
    return out;
  }

  List<Object?> _all(List<FNode> args) => [
        for (var a in args)
          ...switch (eval(a)) {
            _Grid g => g.cells,
            var v => [v],
          }
      ];

  _Grid _grid(FNode n) => switch (eval(n)) {
        _Grid g => g,
        var v => _Grid.one(v),
      };

  void _arity(List<FNode> a, int min, [int? max]) {
    if (a.length < min || a.length > (max ?? min)) _fail(SheetError.value);
  }

  /// _call works out the function [name] over [a], unworked: a function in
  /// [_functions] works out only the arguments it needs.
  Object? _call(String name, List<FNode> a) =>
      (_functions[name] ?? _fail(SheetError.badName))(this, a);

  Object? _valueAt(List<FNode> a, int i) => _scalar(eval(a[i]));
  double _numAt(List<FNode> a, int i) => _num(eval(a[i]));
  int _wholeAt(List<FNode> a, int i) => _num(eval(a[i])).truncate();
  String _textAt(List<FNode> a, int i) => _text(eval(a[i]));

  /// _ifTaken is the numbers SUMIF and AVERAGEIF take: [a] is a range, a
  /// criterion and the range to take from, the first where there is none.
  List<double> _ifTaken(List<FNode> a) {
    _arity(a, 2, 3);
    var where = _grid(a[0]);
    var crit = _criterion(eval(a[1]));
    var take = a.length == 3 ? _grid(a[2]) : where;
    // Paired cell for cell, counted through each range row by row: only
    // a number read in [take] adds anything.
    return [
      for (var (i, v) in take.read)
        if (v is double && i < where.size && crit(where.flatAt(i))) v
    ];
  }

  /// _ifsTests is the ranges and criteria SUMIFS and its kin are given, in
  /// pairs.
  List<_Test> _ifsTests(List<FNode> pairs) {
    if (pairs.isEmpty || pairs.length.isOdd) _fail(SheetError.value);
    return [
      for (var i = 0; i < pairs.length; i += 2)
        (_grid(pairs[i]), _criterion(eval(pairs[i + 1]))),
    ];
  }

  /// _ifsTaken is the numbers SUMIFS and AVERAGEIFS take: [a] is the range
  /// to take from, then ranges and criteria in pairs.
  List<double> _ifsTaken(List<FNode> a) {
    var take = _grid(a[0]);
    var tests = _ifsTests(a.sublist(1));
    return [
      for (var (i, v) in take.read)
        if (v is double && _holdAt(tests, i)) v
    ];
  }

  double _countIfs(List<FNode> a) {
    var tests = _ifsTests(a);
    // A place every range has, counted where every test holds: those read
    // in any range one by one, the blanks past them all at once.
    var size = tests.map((t) => t.$1.size).reduce(math.min);
    var seen = <int>{
      for (var t in tests)
        for (var (i, _) in t.$1.read)
          if (i < size) i,
    };
    var count = seen.where((i) => _holdAt(tests, i)).length;
    if (tests.every((t) => t.$2(null))) count += size - seen.length;
    return count.toDouble();
  }

  /// _rounded is ROUND and its kin: [how] as [_roundTo] reads it.
  double _rounded(List<FNode> a, int how) {
    _arity(a, 1, 2);
    var x = _numAt(a, 0);
    var d = a.length > 1 ? _wholeAt(a, 1) : 0;
    return _roundTo(x, d, how: how);
  }

  /// _end is LEFT's or RIGHT's: so many letters from one end of a word.
  String _end(List<FNode> a, {required bool left}) {
    _arity(a, 1, 2);
    var s = _textAt(a, 0);
    var n = a.length > 1 ? _wholeAt(a, 1) : 1;
    if (n < 0) _fail(SheetError.value);
    n = math.min(n, s.length);
    return left ? s.substring(0, n) : s.substring(s.length - n);
  }

  /// _datePart is one part of a day number, as YEAR, MONTH and DAY read it.
  double _datePart(List<FNode> a, int Function(DateTime d) part) {
    _arity(a, 1);
    return part(_dateOf(_numAt(a, 0))).toDouble();
  }

  Object? _cellOrValue(FNode n) {
    var v = n is _FRef ? cell(n.r, n.c) : _scalar(eval(n));
    return v;
  }

  /// _exactIn is where the first of [keys] equal to [key] is, counted row
  /// by row; -1 for none. A blank past the cells read is one too.
  int _exactIn(_Grid keys, Object? key) {
    var past = keys.firstPast;
    var blank = past != null && _compareValues(null, key) == 0;
    for (var (i, k) in keys.read) {
      if (blank && past < i) return past;
      if (k is! SheetError && _compareValues(k, key) == 0) return i;
    }
    return blank ? past : -1;
  }

  /// _approxIn is where the last of sorted [keys] no larger than [key] is,
  /// blanks passed over.
  int _approxIn(_Grid keys, Object? key) {
    var at = -1;
    for (var (i, k) in keys.read) {
      if (k == null || k is SheetError) continue;
      if (_compareValues(k, key) <= 0) {
        at = i;
      } else {
        break;
      }
    }
    return at;
  }

  /// _criterion is a COUNTIF criterion; see criterionMatches. No criterion
  /// meets an error cell.
  bool Function(Object?) _criterion(Object? spec) {
    var meets = _criterionOf(spec);
    return (v) => v is! SheetError && meets(v);
  }

  bool Function(Object?) _criterionOf(Object? spec) {
    spec = _scalar(spec);
    if (spec is! String) {
      return (v) => _compareValues(v, spec) == 0 && v != null;
    }
    var m = _criterionParts.firstMatch(spec)!;
    var op = _Op._written(m.group(1) ?? "=")!;
    var raw = m.group(2)!;
    Object? want = cellNumber(raw) ?? raw;
    if (want is String && op == _Op.equal || op == _Op.notEqual) {
      if (want is String && (want.contains("*") || want.contains("?"))) {
        var re = RegExp(
            "^${RegExp.escape(want).replaceAll(r"\*", ".*").replaceAll(r"\?", ".")}\$",
            caseSensitive: false);
        return op == _Op.equal
            ? (v) => re.hasMatch(_text(v))
            : (v) => !re.hasMatch(_text(v));
      }
    }
    return (v) {
      if (want is double && v is! double) return op == _Op.notEqual;
      if (want is String && raw.isEmpty) {
        return op == _Op.equal
            ? (v == null || v == "")
            : !(v == null || v == "");
      }
      return op.holds(_compareValues(v, want));
    };
  }
}

final _criterionParts = RegExp(r"^(<=|>=|<>|=|<|>)?(.*)$");

/// criterionMatches is whether [value] meets [criterion] as COUNTIF reads
/// one: ">5", "<>0", "=Arsenal", "Ars*", or a value to equal.
bool criterionMatches(Object? value, String criterion) {
  // Each criterion is read once: a colour rule or a view's filter asks it
  // of every cell.
  if (_criteria.length > 4000) _criteria.clear();
  var meets = _criteria[criterion] ??=
      _Eval((_, __) => null, null)._criterion(criterion);
  try {
    return meets(value);
  } on _Thrown {
    return false;
  }
}

final Map<String, bool Function(Object?)> _criteria = {};

/// _Handler works out one function over its unworked arguments [a] in [e].
typedef _Handler = Object? Function(_Eval e, List<FNode> a);

/// _Test is one range and the criterion its cells are held to.
typedef _Test = (_Grid, bool Function(Object?));

bool _holdAt(List<_Test> tests, int i) =>
    tests.every((t) => i < t.$1.size && t.$2(t.$1.flatAt(i)));

double _sum(List<double> n) => n.fold<double>(0.0, (s, v) => s + v);

double _mean(List<double> n) {
  if (n.isEmpty) _fail(SheetError.divZero);
  return _sum(n) / n.length;
}

Object? _concat(_Eval e, List<FNode> a) =>
    [for (var v in e._all(a)) e._text(v)].join();

final _spaces = RegExp(r" +");

/// _groups is every function a formula knows, by group: adding one is an
/// entry here, and help can list them from [formulaFunctions].
final Map<String, Map<String, _Handler>> _groups = {
  "Sums and counts": {
    "SUM": (e, a) => _sum(e._numbers(a)),
    "PRODUCT": (e, a) => e._numbers(a).fold<double>(1.0, (s, v) => s * v),
    "COUNT": (e, a) => e._all(a).whereType<double>().length.toDouble(),
    "COUNTA": (e, a) =>
        e._all(a).where((v) => v != null && v != "").length.toDouble(),
    "COUNTBLANK": (e, a) {
      var n = 0;
      for (var x in a) {
        switch (e.eval(x)) {
          case _Grid g:
            n += g.blanksPast + g.cells.where(_blank).length;
          case var v when _blank(v):
            n++;
        }
      }
      return n.toDouble();
    },
  },
  "Conditions": {
    "COUNTIF": (e, a) {
      e._arity(a, 2);
      var crit = e._criterion(e.eval(a[1]));
      var g = e._grid(a[0]);
      return (g.cells.where(crit).length + (crit(null) ? g.blanksPast : 0))
          .toDouble();
    },
    "SUMIF": (e, a) => _sum(e._ifTaken(a)),
    "AVERAGEIF": (e, a) => _mean(e._ifTaken(a)),
    "SUMIFS": (e, a) => _sum(e._ifsTaken(a)),
    "COUNTIFS": (e, a) => e._countIfs(a),
    "AVERAGEIFS": (e, a) => _mean(e._ifsTaken(a)),
  },
  "Statistics": {
    "AVERAGE": (e, a) => _mean(e._numbers(a)),
    "MIN": (e, a) {
      var n = e._numbers(a);
      return n.isEmpty ? 0.0 : n.reduce(math.min);
    },
    "MAX": (e, a) {
      var n = e._numbers(a);
      return n.isEmpty ? 0.0 : n.reduce(math.max);
    },
    "MEDIAN": (e, a) {
      var n = e._numbers(a)..sort();
      if (n.isEmpty) _fail(SheetError.badNumber);
      var m = n.length ~/ 2;
      return n.length.isOdd ? n[m] : (n[m - 1] + n[m]) / 2;
    },
    "RANK": (e, a) {
      e._arity(a, 2, 3);
      var x = e._numAt(a, 0);
      var list = e._grid(a[1]).cells.whereType<double>().toList();
      var up = a.length > 2 && e._numAt(a, 2) != 0;
      if (!list.contains(x)) _fail(SheetError.notAvailable);
      return (list.where((v) => up ? v < x : v > x).length + 1).toDouble();
    },
    "PERCENTILE": (e, a) {
      e._arity(a, 2);
      var list = e._grid(a[0]).cells.whereType<double>().toList()..sort();
      var k = e._numAt(a, 1);
      if (list.isEmpty || k < 0 || k > 1) _fail(SheetError.badNumber);
      var at = k * (list.length - 1);
      var lo = at.floor(), hi = at.ceil();
      return list[lo] + (list[hi] - list[lo]) * (at - lo);
    },
  },
  "Logic": {
    "IF": (e, a) {
      e._arity(a, 1, 3);
      return e._bool(e.eval(a[0]))
          ? (a.length > 1 ? e._valueAt(a, 1) : true)
          : (a.length > 2 ? e._valueAt(a, 2) : false);
    },
    "IFS": (e, a) {
      if (a.isEmpty || a.length.isOdd) _fail(SheetError.value);
      for (var i = 0; i < a.length; i += 2) {
        if (e._bool(e.eval(a[i]))) return e._valueAt(a, i + 1);
      }
      _fail(SheetError.notAvailable);
    },
    "IFERROR": (e, a) {
      e._arity(a, 2);
      try {
        return e._valueAt(a, 0);
      } on _Thrown {
        return e._valueAt(a, 1);
      }
    },
    "IFNA": (e, a) {
      e._arity(a, 2);
      try {
        return e._valueAt(a, 0);
      } on _Thrown catch (t) {
        if (t.error != SheetError.notAvailable) rethrow;
        return e._valueAt(a, 1);
      }
    },
    "AND": (e, a) =>
        e._all(a).where((v) => v != null && v is! String).every(e._bool),
    "OR": (e, a) =>
        e._all(a).where((v) => v != null && v is! String).any(e._bool),
    "NOT": (e, a) {
      e._arity(a, 1);
      return !e._bool(e.eval(a[0]));
    },
    "TRUE": (e, a) => true,
    "FALSE": (e, a) => false,
    "ISBLANK": (e, a) {
      e._arity(a, 1);
      return e._cellOrValue(a[0]) == null;
    },
    "ISNUMBER": (e, a) {
      e._arity(a, 1);
      return e._cellOrValue(a[0]) is double;
    },
    "ISTEXT": (e, a) {
      e._arity(a, 1);
      return e._cellOrValue(a[0]) is String;
    },
    "ISERROR": (e, a) {
      e._arity(a, 1);
      try {
        e._valueAt(a, 0);
        return false;
      } on _Thrown {
        return true;
      }
    },
  },
  "Maths": {
    "ROUND": (e, a) => e._rounded(a, 0),
    "ROUNDUP": (e, a) => e._rounded(a, 1),
    "ROUNDDOWN": (e, a) => e._rounded(a, -1),
    "INT": (e, a) {
      e._arity(a, 1);
      return e._numAt(a, 0).floorToDouble();
    },
    "ABS": (e, a) {
      e._arity(a, 1);
      return e._numAt(a, 0).abs();
    },
    "SQRT": (e, a) {
      e._arity(a, 1);
      var x = e._numAt(a, 0);
      if (x < 0) _fail(SheetError.badNumber);
      return math.sqrt(x);
    },
    "POWER": (e, a) {
      e._arity(a, 2);
      return e._binary(_Op.power, e.eval(a[0]), e.eval(a[1]));
    },
    "MOD": (e, a) {
      e._arity(a, 2);
      var x = e._numAt(a, 0), y = e._numAt(a, 1);
      if (y == 0) _fail(SheetError.divZero);
      return x - y * (x / y).floorToDouble();
    },
    "PI": (e, a) => math.pi,
  },
  "Lookup": {
    "VLOOKUP": (e, a) {
      e._arity(a, 3, 4);
      var key = e._valueAt(a, 0);
      var t = e._grid(a[1]);
      var col = e._wholeAt(a, 2);
      if (col < 1 || col > t.cols) _fail(SheetError.ref);
      var approx = a.length < 4 || e._bool(e.eval(a[3]));
      var row =
          approx ? e._approxIn(t.column(0), key) : e._exactIn(t.column(0), key);
      if (row < 0) _fail(SheetError.notAvailable);
      return e._scalar(t.at(row, col - 1));
    },
    "XLOOKUP": (e, a) {
      e._arity(a, 3, 4);
      var key = e._valueAt(a, 0);
      var keys = e._grid(a[1]), back = e._grid(a[2]);
      var i = e._exactIn(keys, key);
      if (i < 0 || i >= back.size) {
        if (a.length == 4) return e._valueAt(a, 3);
        _fail(SheetError.notAvailable);
      }
      return e._scalar(back.flatAt(i));
    },
    "MATCH": (e, a) {
      e._arity(a, 2, 3);
      var key = e._valueAt(a, 0);
      var list = e._grid(a[1]);
      var type = a.length > 2 ? e._wholeAt(a, 2) : 1;
      var i = type == 0 ? e._exactIn(list, key) : e._approxIn(list, key);
      if (i < 0) _fail(SheetError.notAvailable);
      return (i + 1).toDouble();
    },
    "INDEX": (e, a) {
      e._arity(a, 2, 3);
      var t = e._grid(a[0]);
      var r = e._wholeAt(a, 1);
      var c = a.length > 2 ? e._wholeAt(a, 2) : 1;
      if (t.rows == 1 && a.length == 2) (r, c) = (1, r);
      if (r < 1 || r > t.rows || c < 1 || c > t.cols) _fail(SheetError.ref);
      return e._scalar(t.at(r - 1, c - 1));
    },
  },
  "Text": {
    "CONCAT": _concat,
    "CONCATENATE": _concat,
    "TEXT": (e, a) {
      e._arity(a, 2);
      return textFormat(e._valueAt(a, 0), e._textAt(a, 1));
    },
    "LEFT": (e, a) => e._end(a, left: true),
    "RIGHT": (e, a) => e._end(a, left: false),
    "MID": (e, a) {
      e._arity(a, 3);
      var s = e._textAt(a, 0);
      var from = e._wholeAt(a, 1), n = e._wholeAt(a, 2);
      if (from < 1 || n < 0) _fail(SheetError.value);
      if (from > s.length) return "";
      return s.substring(from - 1, math.min(s.length, from - 1 + n));
    },
    "LEN": (e, a) {
      e._arity(a, 1);
      return e._textAt(a, 0).length.toDouble();
    },
    "UPPER": (e, a) {
      e._arity(a, 1);
      return e._textAt(a, 0).toUpperCase();
    },
    "LOWER": (e, a) {
      e._arity(a, 1);
      return e._textAt(a, 0).toLowerCase();
    },
    "TRIM": (e, a) {
      e._arity(a, 1);
      return e._textAt(a, 0).trim().replaceAll(_spaces, " ");
    },
    "VALUE": (e, a) {
      e._arity(a, 1);
      return e._numAt(a, 0);
    },
  },
  // Dates are day numbers.
  "Dates": {
    "TODAY": (e, a) => serialOf(formulaNow()),
    "DATE": (e, a) {
      e._arity(a, 3);
      return serialOf(
          DateTime.utc(e._wholeAt(a, 0), e._wholeAt(a, 1), e._wholeAt(a, 2)));
    },
    "YEAR": (e, a) => e._datePart(a, (d) => d.year),
    "MONTH": (e, a) => e._datePart(a, (d) => d.month),
    "DAY": (e, a) => e._datePart(a, (d) => d.day),
    "EOMONTH": (e, a) {
      e._arity(a, 2);
      var d = _dateOf(e._numAt(a, 0));
      var m = e._wholeAt(a, 1);
      return serialOf(DateTime.utc(d.year, d.month + m + 1, 0));
    },
  },
};

/// _functions is every function a formula knows, by name.
final Map<String, _Handler> _functions = {
  for (var g in _groups.values) ...g,
};

/// formulaFunctions is the name of every function a formula knows, by
/// group, in the order help would list them.
final Map<String, List<String>> formulaFunctions = {
  for (var MapEntry(:key, :value) in _groups.entries)
    key: List.unmodifiable(value.keys),
};

bool _blank(Object? v) => v == null || v == "";

/// _compareValues orders two values as a spreadsheet does: numbers, then text
/// (case-blind), then TRUE/FALSE, then errors (all one); a blank as 0 or "".
int _compareValues(Object? a, Object? b) {
  int rank(Object? v) => switch (v) {
        String() => 1,
        bool() => 2,
        SheetError() => 3,
        _ => 0,
      };
  a ??= b is String ? "" : 0.0;
  b ??= a is String ? "" : 0.0;
  var ra = rank(a), rb = rank(b);
  if (ra != rb) return ra.compareTo(rb);
  return switch (a) {
    double x => x.compareTo(b as double),
    String x => x.toLowerCase().compareTo((b as String).toLowerCase()),
    bool x => (x ? 1 : 0).compareTo((b as bool) ? 1 : 0),
    _ => 0,
  };
}

/// _compareCells orders two cells' values for a sort, as Calc sorts: by
/// [_compareValues], largest first where [descending], then errors, then
/// blanks, whichever way it runs.
int _compareCells(Object? a, Object? b, {bool descending = false}) {
  int place(Object? v) => _blank(v) ? 2 : (v is SheetError ? 1 : 0);
  var pa = place(a), pb = place(b);
  if (pa != pb || pa > 0) return pa.compareTo(pb);
  var d = _compareValues(a, b);
  return descending ? -d : d;
}

/// sortedCells is [items] in the order of their cells' values, as
/// [_compareCells] orders them: a stable sort, ties keeping their order,
/// each item's value read once.
List<T> sortedCells<T>(Iterable<T> items, Object? Function(T item) value,
    {bool descending = false}) {
  var keyed = [for (var (i, item) in items.indexed) (i, item, value(item))];
  keyed.sort((a, b) {
    var d = _compareCells(a.$3, b.$3, descending: descending);
    return d != 0 ? d : a.$1.compareTo(b.$1);
  });
  return [for (var (_, item, _) in keyed) item];
}

/// _roundTo is [x] to [places] decimals: halves away from zero ([how] 0,
/// ROUND), always away (1) or toward it (-1). A hair is added first, so
/// 2.675 rounds to 2.68 as spreadsheets do, not 2.67 as binary would.
double _roundTo(double x, int places, {int how = 0}) {
  var f = math.pow(10, places).toDouble();
  var y = (x.abs() * f) * (1 + 1e-13);
  var r = how == 0
      ? (y + 0.5).floorToDouble()
      : (how > 0 ? y.ceilToDouble() : y.floorToDouble());
  return (x < 0 ? -r : r) / f;
}

/// generalNumber is [v] in a spreadsheet's General format: whole numbers
/// whole, others to ten significant figures without trailing noughts.
String generalNumber(double v) {
  if (v.isNaN) return SheetError.badNumber.code;
  if (v == v.roundToDouble() && v.abs() < 1e15) return v.toInt().toString();
  var s = v.toStringAsPrecision(10);
  if (s.contains("e")) {
    var parts = s.split("e");
    var m = parts[0].contains(".") ? _noughtsCut(parts[0]) : parts[0];
    // Dart writes the exponent's sign, "e+21" as "e-12".
    return "${m}E${parts[1]}";
  }
  return s.contains(".") ? _noughtsCut(s) : s;
}

final _trailingNoughts = RegExp(r"0+$"), _trailingPoint = RegExp(r"\.$");

/// _noughtsCut is decimal [s] without its trailing noughts, or its point
/// where none is left after it.
String _noughtsCut(String s) =>
    s.replaceAll(_trailingNoughts, "").replaceAll(_trailingPoint, "");

/// textFormat is [v] written by a number format code (TEXT's, or a cell's):
/// "0.00", "#,##0", "0%", "$#,##0.00", "dd/mm/yyyy", "d mmm yyyy",
/// "yyyy-mm-dd", "mmmm". Text stays as it is.
String textFormat(Object? v, String code) {
  if (v is! double) {
    return v == null ? "" : (v is bool ? (v ? "TRUE" : "FALSE") : "$v");
  }
  var lower = code.toLowerCase();
  if (_dateCode.hasMatch(lower) ||
      (lower.contains("m") && _dayOrYear.hasMatch(lower))) {
    return _dateFormat(_dateOf(v), code);
  }
  var percent = code.contains("%");
  var x = percent ? v * 100 : v;
  var m = _numberCode.firstMatch(code.replaceAll("%", ""))!;
  var before = m.group(1) ?? "", whole = m.group(2) ?? "";
  var places = (m.group(3) ?? "").length;
  var after = (m.group(4) ?? "") + (percent ? "%" : "");
  var grouped = whole.contains(",");
  var r = _roundTo(x, places);
  // Past 20 places toStringAsFixed throws, and from 1e21 (or not finite) it
  // writes an exponent with no decimals to read: General writes those.
  if (places > 20 || !r.isFinite || r.abs() >= 1e21) return generalNumber(v);
  var neg = r < 0;
  var fixed = r.abs().toStringAsFixed(places);
  var parts = fixed.split(".");
  var intPart = parts[0];
  if (grouped) intPart = _grouped(intPart);
  var out = places > 0 ? "$intPart.${parts[1]}" : intPart;
  return "${neg ? "-" : ""}$before$out$after";
}

final _dateCode = RegExp(r"[dy]|m{3,}"), _dayOrYear = RegExp(r"[dy]");

/// _numberCode reads a number format code: what comes before the digits,
/// the whole digits (with "," to group them), the decimals, what follows.
final _numberCode = RegExp(r"([^#0,.]*)([#0,]*)(?:\.(0+|#+))?(.*)");

String _grouped(String digits) {
  var b = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) b.write(",");
    b.write(digits[i]);
  }
  return b.toString();
}

String _dateFormat(DateTime d, String code) {
  var out = StringBuffer();
  var i = 0;
  var lower = code.toLowerCase();
  while (i < code.length) {
    var ch = lower[i];
    var run = 1;
    while (i + run < code.length && lower[i + run] == ch) {
      run++;
    }
    switch (ch) {
      case 'y':
        out.write(run <= 2 ? "${d.year % 100}".padLeft(2, "0") : "${d.year}");
      case 'm':
        out.write(switch (run) {
          1 => "${d.month}",
          2 => "${d.month}".padLeft(2, "0"),
          3 => shortName(monthNames[d.month - 1]),
          _ => monthNames[d.month - 1],
        });
      case 'd':
        out.write(switch (run) {
          1 => "${d.day}",
          2 => "${d.day}".padLeft(2, "0"),
          3 => shortName(dayNames[d.weekday - 1]),
          _ => dayNames[d.weekday - 1],
        });
      default:
        out.write(code.substring(i, i + run));
    }
    i += run;
  }
  return out.toString();
}

// ---------- References moved ----------

final _refs = RegExp(
    r'("(?:[^"]|"")*")|(\$?[A-Za-z]{1,3}\$?\d+)(?::(\$?[A-Za-z]{1,3}\$?\d+))?(?![A-Za-z0-9_(])');
final _refParts = RegExp(r'^(\$?)([A-Za-z]{1,3})(\$?)(\d+)$');

/// _Ref is one reference as written: column, row, and which are $-fixed.
class _Ref {
  final bool fixC, fixR;
  final int r, c;
  const _Ref(this.fixC, this.c, this.fixR, this.r);
  static _Ref? parse(String s) {
    var m = _refParts.firstMatch(s);
    var at = m == null ? null : _a1("${m.group(2)}${m.group(4)}");
    if (m == null || at == null) return null;
    return _Ref(m.group(1)!.isNotEmpty, at.$2, m.group(3)!.isNotEmpty, at.$1);
  }

  _Ref at(int r, int c) => _Ref(fixC, c, fixR, r);
  @override
  String toString() =>
      "${fixC ? r"$" : ""}${columnName(c)}${fixR ? r"$" : ""}${r + 1}";
}

String _rewrite(String raw, String? Function(_Ref a, _Ref? b) f) =>
    raw.replaceAllMapped(_refs, (m) {
      if (m.group(1) != null) return m.group(0)!;
      var a = _Ref.parse(m.group(2)!);
      var b = m.group(3) == null ? null : _Ref.parse(m.group(3)!);
      if (a == null || (m.group(3) != null && b == null)) return m.group(0)!;
      return f(a, b) ?? m.group(0)!;
    });

/// shiftedFormula is [raw] (with its "=") copied [dr] rows down and [dc]
/// columns across: relative references move, $ ones stay, as a fill does.
String shiftedFormula(String raw, int dr, int dc) {
  if (!raw.startsWith("=") || (dr == 0 && dc == 0)) return raw;
  _Ref? move(_Ref x) {
    var r = x.fixR ? x.r : x.r + dr, c = x.fixC ? x.c : x.c + dc;
    return r < 0 || c < 0 ? null : x.at(r, c);
  }

  return _rewrite(raw, (a, b) {
    var na = move(a), nb = b == null ? null : move(b);
    if (na == null || (b != null && nb == null)) return SheetError.ref.code;
    return nb == null ? "$na" : "$na:$nb";
  });
}

/// columnsMovedFormula is [raw] after its sheet's columns were rearranged,
/// the one at c now at [to](c): every reference follows its cell, and a
/// range its two ends.
String columnsMovedFormula(String raw, int Function(int c) to) {
  if (!raw.startsWith("=")) return raw;
  return _rewrite(raw, (a, b) {
    var na = a.at(a.r, to(a.c));
    if (b == null) return "$na";
    var nb = b.at(b.r, to(b.c));
    return na.c <= nb.c ? "$na:$nb" : "${b.at(a.r, nb.c)}:${a.at(b.r, na.c)}";
  });
}

/// movedFormula is [raw] after [n] rows (or [columns]) were put in before
/// [at] (n > 0) or taken out from [at] (n < 0): every reference to a moved
/// cell follows it, $ or not; a range shrinks or grows; a reference to a
/// removed cell is #REF!, as Calc does.
String movedFormula(String raw, int at, int n, {bool columns = false}) {
  if (!raw.startsWith("=") || n == 0) return raw;
  int get(_Ref x) => columns ? x.c : x.r;
  _Ref put(_Ref x, int v) => columns ? x.at(x.r, v) : x.at(v, x.c);
  var end = at - n - 1; // the last taken out, when n < 0
  return _rewrite(raw, (a, b) {
    if (n > 0) {
      int moved(int v) => v >= at ? v + n : v;
      var na = put(a, moved(get(a)));
      return b == null ? "$na" : "$na:${put(b, moved(get(b)))}";
    }
    if (b == null) {
      var v = get(a);
      if (v >= at && v <= end) return SheetError.ref.code;
      return "${put(a, v > end ? v + n : v)}";
    }
    var lo = get(a), hi = get(b);
    if (lo >= at && hi <= end) return SheetError.ref.code;
    var nlo = lo < at ? lo : (lo > end ? lo + n : at);
    var nhi = hi < at ? hi : (hi > end ? hi + n : at - 1);
    return "${put(a, nlo)}:${put(b, nhi)}";
  });
}
