import 'package:intl/intl.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/data_source_interval.dart';
import 'package:bruig/plugin_system/canvas/model/tabular_text.dart';

// data_source.dart is where a sheet's numbers come from, when they are not
// typed: a general mapping from JSON to rows, filled in by the presets in
// presets/data_presets.dart, and how many of the rows are kept. No
// credential is kept here: a canvas is shared, so an API key stays on the
// reader's machine (storage/canvas_api_keys.dart) and the document holds
// only URL and paths.

enum DataKind {
  /// typed is the ordinary case: the cells are the data.
  typed("Typed in"),

  /// file is a JSON file on this machine, re-read on demand. The app makes
  /// no network request for it.
  file("A JSON file"),

  /// url is fetched over the internet, and is off unless the reader has turned
  /// it on. See CanvasPreferences.allowFetching.
  url("A web address");

  final String label;
  const DataKind(this.label);
}

/// DataShape is how the response is laid out: a list of records (one object
/// per row, as a league table arrives), or parallel arrays where row i is the
/// i-th of each (as dcrdata sends a chain's history).
enum DataShape {
  records("A list of records"),
  columns("Parallel arrays");

  final String label;
  const DataShape(this.label);
}

/// SourceColumn is one column of the table: what it is called, and where to
/// find it in each record. (Not DataColumn, which is a Material widget.)
class SourceColumn {
  final String header;

  /// path is a dotted route into one record -- "team.name", "points",
  /// "team.crest". Empty means the record itself, for a list of plain values.
  final String path;

  /// picture marks a column whose value is the address of an image -- a club
  /// crest, a flag -- rather than something to write in the cell. Only
  /// honoured when fetching is on, since each picture is a request; off, the
  /// address is written into the cell as text.
  final bool picture;

  /// keep leaves whatever is already in this column alone, for a hand-filled
  /// column in a sheet whose other columns come from an API. Kept values are
  /// matched by [DataSource.matchColumn], not by row number, because the rows
  /// move.
  final bool keep;

  /// spread lays a comma-separated value ("D,W,W,W,W", a form guide) out as
  /// that many slots, padded on the left with an em dash so the letters line
  /// up down the table. Zero leaves the value alone.
  final int spread;

  /// divider goes before the last result, where a form guide usually marks
  /// the most recent game off from the ones before it.
  final String divider;

  /// template builds a cell out of other fields instead of taking one: each
  /// {path} is replaced by what the record has there, so
  /// "{team.tla} ({points})" gives "MCI (6)". Substitution only, no
  /// arithmetic or conditions. [path] is ignored when this is set.
  final String template;

  /// divide scales a number on the way in, such as atoms to DCR. The scaled
  /// figure is what lands in the cell and what the chart draws. One, the
  /// default, leaves it alone, as does a value that is not a number.
  final double divide;

  /// date reads the value as a time (see [_asDate]) and writes it out in this
  /// DateFormat pattern. Empty leaves it alone.
  final String date;

  const SourceColumn({
    this.header = "",
    this.path = "",
    this.picture = false,
    this.keep = false,
    this.spread = 0,
    this.divider = "",
    this.template = "",
    this.divide = 1,
    this.date = "",
  });

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = SourceColumn();

  // The keys it is saved under that are not its fields' names: short, as
  // a source saves a set for every column.
  static const _headerKey = "h",
      _pathKey = "p",
      _pictureKey = "pic",
      _templateKey = "tpl",
      _dividerKey = "div",
      _divideKey = "div10";

  SourceColumn copyWith({
    String? header,
    String? path,
    bool? picture,
    bool? keep,
    int? spread,
    String? divider,
    String? template,
    double? divide,
    String? date,
  }) =>
      SourceColumn(
        header: header ?? this.header,
        path: path ?? this.path,
        picture: picture ?? this.picture,
        keep: keep ?? this.keep,
        spread: spread ?? this.spread,
        divider: divider ?? this.divider,
        template: template ?? this.template,
        divide: divide ?? this.divide,
        date: date ?? this.date,
      );

  Map<String, dynamic> toJson() => {
        _headerKey: header,
        _pathKey: path,
        if (picture) _pictureKey: true,
        if (keep) "keep": true,
        if (spread > 0) "spread": spread,
        if (divider.isNotEmpty) _dividerKey: divider,
        if (template.isNotEmpty) _templateKey: template,
        if (divide != _defaults.divide) _divideKey: divide,
        if (date.isNotEmpty) "date": date,
      };

  factory SourceColumn.fromJson(Map<String, dynamic> json) => SourceColumn(
        header: jsonString(json[_headerKey], _defaults.header),
        path: jsonString(json[_pathKey], _defaults.path),
        picture: jsonBool(json[_pictureKey], false),
        keep: jsonBool(json["keep"], false),
        // A form guide's games: a handful. A received canvas's million would
        // be filled in one at a time.
        spread: jsonInt(json["spread"], _defaults.spread).clamp(0, 50),
        divider: jsonString(json[_dividerKey], _defaults.divider),
        template: jsonString(json[_templateKey], _defaults.template),
        divide: jsonDouble(json[_divideKey], _defaults.divide),
        date: jsonString(json["date"], _defaults.date),
      );
}

/// DataSource is the whole recipe for filling a sheet from JSON.
class DataSource {
  final DataKind kind;

  /// path is the file path or the web address, depending on [kind].
  final String path;

  /// rowsPath is the route to the list of records inside the document, such
  /// as "standings.0.table". Empty means the document is itself the list.
  final String rowsPath;

  final List<SourceColumn> columns;

  /// matchColumn is the column that says which row is which across a refresh
  /// (the team's name, usually), for the columns marked [SourceColumn.keep].
  /// Null matches by position, which is only right for a source whose
  /// order never changes.
  final int? matchColumn;

  /// namingColumn is the column whose words name each row, as a sheet's own
  /// columns and the rows asked for by name are matched on: [matchColumn],
  /// else the first.
  int get namingColumn => matchColumn ?? 0;

  final DataShape shape;

  /// preset is which named recipe filled the paths in, kept so the settings
  /// panel can show it and offer to fill them in again. Empty for a mapping
  /// somebody wrote themselves.
  final String preset;

  /// fetchedAt is when the numbers last arrived, so the Source panel can say
  /// how old they are.
  final DateTime? fetchedAt;

  /// fromRows asks the source for whatever the sheet already has rows for,
  /// instead of a fixed choice: a refresh reads the match column and asks for
  /// those (the coins already in a coin comparison, say). Only for a preset
  /// whose choice is a list of rows; see DataPreset.choiceFromRows.
  final bool fromRows;

  /// most and interval are how many of the rows are kept (see [kept]): a
  /// daily series going back years is thousands, and drawn in full on a
  /// canvas a few inches wide it is a grey smear. most thins them evenly to
  /// that many (zero keeps all); an interval that is on takes a reading on
  /// the dates it names instead, read from the first column with a date
  /// pattern.
  final int most;
  final SourceInterval interval;

  const DataSource({
    this.kind = DataKind.typed,
    this.path = "",
    this.rowsPath = "",
    this.columns = const [],
    this.matchColumn,
    this.shape = DataShape.records,
    this.preset = "",
    this.fetchedAt,
    this.fromRows = false,
    this.most = 0,
    this.interval = const SourceInterval(),
  }) : assert(matchColumn == null || matchColumn >= 0);

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = DataSource();

  // The keys it is saved under that are not its fields' names.
  static const _pathKey = "where",
      _rowsPathKey = "rows",
      _columnsKey = "cols",
      _matchKey = "match",
      _fetchedAtKey = "at";

  bool get on => kind != DataKind.typed && path.isNotEmpty;

  /// _same is what copyWith is given for a match column it leaves as it is,
  /// so null can say "by position": no column is negative.
  static const _same = -0x7fffffff;

  /// fetchedSays is when the numbers last arrived, as every panel writes
  /// it; null before they first did.
  String? get fetchedSays => fetchedAt == null
      ? null
      : DateFormat("d MMM y, HH:mm").format(fetchedAt!.toLocal());

  /// host is the address's host, which is what an API key is filed under.
  String get host =>
      kind == DataKind.url ? (Uri.tryParse(path)?.host ?? "") : "";

  DataSource copyWith({
    DataKind? kind,
    String? path,
    String? rowsPath,
    List<SourceColumn>? columns,
    int? matchColumn = _same,
    DataShape? shape,
    String? preset,
    DateTime? fetchedAt,
    bool? fromRows,
    int? most,
    SourceInterval? interval,
  }) =>
      DataSource(
        kind: kind ?? this.kind,
        path: path ?? this.path,
        rowsPath: rowsPath ?? this.rowsPath,
        columns: columns ?? this.columns,
        matchColumn: matchColumn == _same ? this.matchColumn : matchColumn,
        shape: shape ?? this.shape,
        preset: preset ?? this.preset,
        fetchedAt: fetchedAt ?? this.fetchedAt,
        fromRows: fromRows ?? this.fromRows,
        most: most ?? this.most,
        interval: interval ?? this.interval,
      );

  /// withColumnMoved is this source with one column shifted along the row;
  /// the order of the columns is the order of the table.
  DataSource withColumnMoved(int from, int to) {
    if (from == to || from < 0 || to < 0) return this;
    if (from >= columns.length || to >= columns.length) return this;
    var next = [...columns];
    next.insert(to, next.removeAt(from));
    return copyWith(
      columns: next,
      matchColumn: switch (matchColumn) {
        var m? => movedIndex(m, from, to),
        null => null,
      },
    );
  }

  /// withColumnsShifted is this source as its sheet has [n] columns put in
  /// before [at] (n > 0) or the -n from [at] taken out (n < 0). One put in
  /// among its columns is kept as typed (SourceColumn.keep), so a refresh
  /// leaves what is typed there; one taken out is fetched no more.
  DataSource withColumnsShifted(int at, int n) {
    if (n < 0) {
      var out = this;
      for (var i = 0; i < -n; i++) {
        out = out.withoutColumn(at);
      }
      return out;
    }
    if (at < 0 || at >= columns.length) return this;
    return copyWith(
      columns: [
        ...columns.sublist(0, at),
        for (var i = 0; i < n; i++) const SourceColumn(keep: true),
        ...columns.sublist(at),
      ],
      matchColumn: switch (matchColumn) {
        var m? when m >= at => m + n,
        var m => m,
      },
    );
  }

  /// withoutColumn is this source with one column taken out, and whatever
  /// referred to the columns by number moved up behind it.
  DataSource withoutColumn(int at) {
    if (at < 0 || at >= columns.length) return this;
    return copyWith(
      columns: [
        for (var i = 0; i < columns.length; i++)
          if (i != at) columns[i],
      ],
      matchColumn: switch (matchColumn) {
        var m? => indexAfterRemoval(m, at),
        null => null,
      },
    );
  }

  Map<String, dynamic> toJson() => {
        "kind": kind.name,
        _pathKey: path,
        if (rowsPath.isNotEmpty) _rowsPathKey: rowsPath,
        if (columns.isNotEmpty)
          _columnsKey: [for (var c in columns) c.toJson()],
        if (matchColumn != null) _matchKey: matchColumn,
        if (shape != _defaults.shape) "shape": shape.name,
        if (preset.isNotEmpty) "preset": preset,
        if (fetchedAt != null) _fetchedAtKey: fetchedAt!.toIso8601String(),
        if (fromRows) "fromRows": true,
        if (most > 0) "most": most,
        if (interval.on) "interval": interval.toJson(),
      };

  factory DataSource.fromJson(Map<String, dynamic> json) => DataSource(
        kind: jsonEnum(DataKind.values, json["kind"], DataKind.typed),
        path: jsonString(json[_pathKey], _defaults.path),
        rowsPath: jsonString(json[_rowsPathKey], _defaults.rowsPath),
        columns: jsonObjects(json[_columnsKey], SourceColumn.fromJson,
            most: DataSheet.maxColumns),
        // By position where none is named: an older file wrote that -1.
        matchColumn: switch (jsonInt(json[_matchKey], -1)) {
          >= 0 && var m => m,
          _ => null,
        },
        shape: jsonEnum(DataShape.values, json["shape"], DataShape.records),
        preset: jsonString(json["preset"], _defaults.preset),
        fetchedAt: DateTime.tryParse(jsonString(json[_fetchedAtKey], "")),
        fromRows: jsonBool(json["fromRows"], false),
        most:
            jsonInt(json["most"], _defaults.most).clamp(0, DataSheet.maxCells),
        interval: jsonSpec(
            json["interval"], SourceInterval.fromJson, _defaults.interval),
      );

  /// kept is [rows] (header first) as this source keeps them (see [most]
  /// and [interval]): each reading the row nearest its date, or its
  /// period's rows combined (numbers as [SourceInterval.how] says, words the
  /// first row's), the dates read from [raw], the same rows as they came.
  /// Without dates for every row, it thins.
  List<List<String>> kept(List<List<String>> rows, List<List<String>> raw) {
    if (rows.length < 2 || (most <= 0 && !interval.on)) return rows;
    var body = rows.sublist(1);
    var dated = columns.indexWhere((c) => c.date.isNotEmpty);
    var when = interval.on ? _datesIn(raw, dated) : null;
    if (when != null && when.length >= body.length) {
      when = when.sublist(0, body.length);
      var readings = interval.how.combines
          ? [
              for (var g in groupAtIntervals(when, interval))
                _combined([for (var i in g.rows) body[i]], dated),
            ]
          : [for (var i in pickAtIntervals(when, interval)) body[i]];
      if (readings.isNotEmpty) return [rows.first, ...readings];
    }
    return [rows.first, ..._thinTo(body, most)];
  }

  /// _combined is one reading of a period's [rows]: in each column but the
  /// [dated] one holding a number, the numbers combined (a word counting as
  /// zero); elsewhere the first row's.
  List<String> _combined(List<List<String>> rows, int dated) {
    var width = rows.fold(0, (n, r) => n > r.length ? n : r.length);
    return [
      for (var c = 0; c < width; c++)
        if (c != dated &&
            rows.any((r) => c < r.length && cellNumber(r[c]) != null))
          numText(interval.how.of([
            for (var r in rows) c < r.length ? cellNumber(r[c]) ?? 0 : 0,
          ]))
        else
          c < rows.first.length ? rows.first[c] : "",
    ];
  }
}

/// _datesIn reads the date of each body row out of the unformatted,
/// header-first rows [raw], or null when there are none.
List<DateTime?>? _datesIn(List<List<String>> raw, int column) {
  if (raw.length < 2 || column < 0) return null;
  var out = <DateTime?>[];
  var any = false;
  for (var row in raw.skip(1)) {
    var at = column < row.length ? _asDate(row[column]) : null;
    if (at != null) any = true;
    out.add(at);
  }
  return any ? out : null;
}

/// _thinTo keeps at most [most] rows spread evenly, always ending on the
/// last, or a price chart can be quietly weeks out of date.
List<List<String>> _thinTo(List<List<String>> rows, int most) {
  if (most <= 0 || rows.length <= most) return rows;
  if (most == 1) return [rows.last];
  var step = (rows.length - 1) / (most - 1);
  return [
    for (var i = 0; i < most; i++) rows[(i * step).round()],
  ];
}

/// asRowKey turns a cell into something an address can ask for: lower case,
/// hyphens for spaces, nothing else. "Bitcoin Cash" becomes bitcoin-cash,
/// CoinGecko's id. A guess: the few it gets wrong (BNB is binancecoin) come
/// back missing rather than wrong, and the refresh says which.
String asRowKey(String cell) {
  var out = StringBuffer();
  for (var rune in cell.trim().toLowerCase().runes) {
    var c = String.fromCharCode(rune);
    if (_letterOrDigit.hasMatch(c)) {
      out.write(c);
    } else if (c == " " || c == "-" || c == "_" || c == ".") {
      if (out.isNotEmpty && !out.toString().endsWith("-")) out.write("-");
    }
  }
  return out.toString().replaceAll(_trailingDashes, "");
}

// Compiled once: asRowKey tests every character of every cell.
final RegExp _letterOrDigit = RegExp(r"[a-z0-9]");
final RegExp _trailingDashes = RegExp(r"-+$");

/// movedIndex is where the thing at [index] ends up when the column at
/// [from] is moved to [to]. Anything that refers to a column by number must
/// go through this when the columns move, or it silently points at another.
int movedIndex(int index, int from, int to) {
  if (index == from) return to;
  if (from < to) return index > from && index <= to ? index - 1 : index;
  return index >= to && index < from ? index + 1 : index;
}

/// indexAfterRemoval is where the thing at [index] ends up when the column at
/// [removed] is taken out, or null if it was that column.
int? indexAfterRemoval(int index, int removed) {
  if (index == removed) return null;
  return index > removed ? index - 1 : index;
}

/// valueAtPath walks a dotted path into decoded JSON: numbers are list
/// indices, anything else a key. Anything missing gives null rather than
/// throwing, so a changed API is a blank cell, not a broken canvas.
dynamic valueAtPath(dynamic json, String path) {
  if (path.isEmpty) return json;
  dynamic at = json;
  for (var step in path.split(".")) {
    if (at == null) return null;
    var index = int.tryParse(step);
    if (index != null && at is List) {
      at = index >= 0 && index < at.length ? at[index] : null;
    } else if (at is Map) {
      at = at[step];
    } else {
      return null;
    }
  }
  return at;
}

/// rowsFromJson turns a decoded document into table rows, header first, or
/// an empty list when the path does not lead to a list (shown as "nothing
/// came back" rather than replacing good rows). [raw] leaves date columns
/// as their timestamps, for a chart that picks points by date; raw rows are
/// used at once and never stored.
List<List<String>> rowsFromJson(dynamic json, DataSource source,
    {bool raw = false}) {
  if (source.columns.isEmpty) return const [];
  if (raw) {
    source = source.copyWith(columns: [
      for (var c in source.columns) c.copyWith(date: ""),
    ]);
  }
  if (source.shape == DataShape.columns) return _rowsFromColumns(json, source);

  var records = valueAtPath(json, source.rowsPath);
  if (records is! List) return const [];

  // Made a row at a time, and no more rows than a sheet holds.
  return DataSheet.capped([
    [for (var column in source.columns) column.header],
  ].followedBy(records.map((record) => [
        for (var column in source.columns)
          spreadValue(_cell(record, column), column)
      ])));
}

/// _rowsFromColumns reads parallel arrays, row i the i-th of each. The
/// length is the shortest array's: a source read mid-write (dcrdata's
/// timestamps one ahead of its values) would otherwise end on an empty value.
List<List<String>> _rowsFromColumns(dynamic json, DataSource source) {
  var at = valueAtPath(json, source.rowsPath);
  var arrays = <List>[];
  for (var column in source.columns) {
    var found = valueAtPath(at, column.path);
    if (found is! List) return const [];
    arrays.add(found);
  }
  if (arrays.isEmpty) return const [];

  var length = arrays.first.length;
  for (var array in arrays) {
    if (array.length < length) length = array.length;
  }

  return DataSheet.capped([
    [for (var column in source.columns) column.header],
  ].followedBy(Iterable.generate(
      length,
      (i) => [
            for (var (c, column) in source.columns.indexed)
              spreadValue(_scaled(arrays[c][i], column), column)
          ])));
}

/// _cell is one column's value out of one record: a field, or a template
/// built from several.
String _cell(dynamic record, SourceColumn column) => column.template.isEmpty
    ? _scaled(valueAtPath(record, column.path), column)
    : _fillTemplate(column.template, record);

/// _scaled is one value as a cell, with the column's conversions applied: a
/// number brought into the units the chart is drawn in, or a timestamp
/// written out as a date. See [SourceColumn.divide] and [SourceColumn.date].
String _scaled(dynamic value, SourceColumn column) {
  if (column.date.isNotEmpty) {
    var when = _asDate(value);
    if (when != null) return DateFormat(column.date).format(when);
  }
  if (column.divide != 1 && column.divide != 0) {
    var number = value is num
        ? value.toDouble()
        : value is String
            ? cellNumber(value)
            : null;
    if (number != null) return _text(number / column.divide);
  }
  return _text(value);
}

/// _asDate reads a timestamp however it was sent. Seconds and milliseconds
/// since the epoch are told apart by size: seconds do not reach 1e11 until
/// 5138, milliseconds passed it in 1973. Else DateTime.parse (ISO strings).
DateTime? _asDate(dynamic value) {
  if (value is num) {
    var n = value.toDouble();
    var ms = n >= 1e11 ? n : n * 1000;
    // Past the calendar's 100 million days either side of 1970 is no date.
    if (n <= 0 || !(ms <= 8.64e15)) return null;
    return DateTime.fromMillisecondsSinceEpoch(ms.round());
  }
  if (value is String) {
    var n = double.tryParse(value);
    if (n != null) return _asDate(n);
    return DateTime.tryParse(value);
  }
  return null;
}

/// _fillTemplate replaces every {path} in [template] with what the record has
/// there, or empty where it leads nowhere. See [SourceColumn.template].
String _fillTemplate(String template, dynamic record) =>
    template.replaceAllMapped(
        _templatePath, (m) => _text(valueAtPath(record, m.group(1)!.trim())));

final _templatePath = RegExp(r"\{([^{}]*)\}");

/// spreadValue lays a comma-separated value out as a row of results (see
/// [SourceColumn.spread]), keeping the newest when there are too many.
/// Public so football_form.dart lays out a guide built from fixtures alike.
String spreadValue(String value, SourceColumn column) {
  if (column.spread <= 0) return value;
  var results = [for (var part in value.split(",")) part.trim()]
    ..removeWhere((p) => p.isEmpty);

  if (results.length > column.spread) {
    results = results.sublist(results.length - column.spread);
  }
  while (results.length < column.spread) {
    results.insert(0, "\u2014");
  }
  if (column.divider.isNotEmpty && results.length > 1) {
    results.insert(results.length - 1, column.divider);
  }
  return results.join(" ");
}

/// _text is a JSON value as a cell: a number as a cell holds one (numText),
/// and anything that is not a scalar empty.
String _text(dynamic value) => switch (value) {
      num n => numText(n),
      String() || bool() => "$value",
      _ => "",
    };

/// keepColumns puts back the columns marked [SourceColumn.keep] from the
/// table as it stood ([before], header included) into what has just arrived
/// ([after]). Rows match on [DataSource.matchColumn], so a badge follows its
/// team; a row with no match keeps what the source sent.
List<List<String>> keepColumns(
  List<List<String>> before,
  List<List<String>> after,
  DataSource source,
) {
  var kept = <int>[
    for (var i = 0; i < source.columns.length; i++)
      if (source.columns[i].keep) i,
  ];
  if (kept.isEmpty || before.length < 2 || after.length < 2) return after;

  var match = source.matchColumn;
  var out = [
    for (var row in after) [...row]
  ];

  // What identifies a row: its match column, else where it is.
  String key(List<List<String>> rows, int i) =>
      match != null && match < rows[i].length
          ? rows[i][match].trim().toLowerCase()
          : "#${i - 1}";
  var was = <String, List<String>>{
    for (var i = 1; i < before.length; i++)
      if (key(before, i).isNotEmpty) key(before, i): before[i],
  };

  for (var i = 1; i < out.length; i++) {
    var old = was[key(out, i)];
    if (old == null) continue;
    for (var c in kept) {
      if (c < out[i].length && c < old.length) out[i][c] = old[c];
    }
  }
  return out;
}

/// keepHeaders puts the sheet's existing column names back over the
/// source's: a table's style rules name their column by its heading, so
/// renamed headings would switch them off. New columns take the source's
/// name.
List<List<String>> keepHeaders(
  List<List<String>> before,
  List<List<String>> after,
) {
  if (before.isEmpty || after.isEmpty) return after;
  var was = before.first;
  var out = [
    for (var row in after) [...row]
  ];
  for (var c = 0; c < out.first.length && c < was.length; c++) {
    out.first[c] = was[c];
  }
  return out;
}

/// FetchedRows is a sheet's last refresh this sitting, kept so the mapping
/// controls can offer its fields and keep more or fewer of its rows without
/// asking the source again.
class FetchedRows {
  /// fields is every path that led to a value in the first record.
  final List<String> fields;

  /// rows is the mapped table, and raw the same rows with the dates still in
  /// them, for a chart choosing its points by date.
  final List<List<String>> rows;
  final List<List<String>> raw;

  const FetchedRows(this.fields, this.rows, this.raw);
}

/// rowsMissingFrom is what was asked for by name and did not come back,
/// matched on the loose key ("Bitcoin Cash" as bitcoin-cash). The message
/// names them, and the refresh keeps their rows.
List<String> rowsMissingFrom(
    List<String> wanted, List<List<String>> rows, int at,
    {String Function(String)? idOf}) {
  if (wanted.isEmpty) return const [];
  var key = idOf ?? asRowKey;
  var came = <String>{
    for (var row in rows)
      if (at < row.length) key(row[at]),
  };
  // Rows name the coin and the key is the id, nearly always one word; where
  // a source files it otherwise, this says so.
  return [
    for (var key in wanted)
      if (!came.contains(key)) key,
  ];
}

/// spareFields are the refresh's paths with no column, in offer order, so
/// the list and "the third spare one" agree.
List<String> spareFields(List<SourceColumn> columns, List<String> fields) => [
      for (var field in fields)
        if (!columns.any((c) => c.path == field || c.template == field)) field,
    ];

/// withSeriesBound is [source] and [link] with series [index] drawn from
/// the source's column [column]. Past the source's columns it is a new
/// field's column, added to the source and named after it; below zero is
/// typed, the series no longer drawn from the source. Null where [column]
/// names no spare field.
(DataSource, SheetLink)? withSeriesBound(DataSource source, SheetLink link,
    int index, int column, List<String> fields) {
  var at = column;
  if (at >= source.columns.length) {
    var spare = spareFields(source.columns, fields);
    var which = at - source.columns.length;
    if (which < 0 || which >= spare.length) return null;
    var path = spare[which];
    at = source.columns.length;
    source = source.copyWith(
        columns: [...source.columns, SourceColumn(header: path, path: path)]);
  }
  var p = at < 0 ? -1 : at - link.range.c0;
  var next = <int>[
    for (var (i, s) in link.series.indexed) i == index ? p : s,
    if (index >= link.series.length) p,
  ]..removeWhere((s) => s < 0);
  return (source, link.copyWith(series: next));
}
