import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/sheet_formula.dart'
    show generalNumber, serialOf;
import 'package:xml/xml.dart';

// sheet_files.dart reads a Calc, Excel or Sheets spreadsheet (CSV, XLSX,
// ODS) into the Data Studio's sheets -- values and formulas, which the
// canvas works out itself; not styles, charts or pictures -- and writes a
// sheet out as CSV. XLSX and ODS are zips of XML, read with archive and
// xml, packages the app already has.

/// ReadSheet is one sheet read from a file: its name and its cells, and
/// whether [cut] left some of the file's out to fit them in a sheet.
class ReadSheet {
  final String name;
  final List<List<String>> cells;
  final bool cut;
  const ReadSheet(this.name, this.cells, {this.cut = false});
}

/// readSheets reads the file [name] holding [bytes] by its ending -- CSV
/// (or TSV, or text), XLSX or ODS -- or throws a FormatException saying
/// why it can't. Each sheet is held to [_cap] rows and columns and to
/// DataSheet.maxCells, and says whether it was cut.
List<ReadSheet> readSheets(String name, List<int> bytes) {
  var lower = name.toLowerCase();
  var base =
      name.split(RegExp(r"[/\\]")).last.replaceAll(RegExp(r"\.[^.]+$"), "");
  if (lower.endsWith(".xlsx")) return _readXlsx(bytes);
  if (lower.endsWith(".ods")) return _readOds(bytes);
  var text = utf8.decode(bytes, allowMalformed: true);
  return [_sheetOf(base.isEmpty ? "Imported" : base, _readCsv(text))];
}

/// _cap is how many rows or columns a sheet read from a file may have: a
/// file can say a row repeats a million times.
const _cap = 5000;

/// _maxInflated is the most bytes an XLSX or ODS file is unpacked to, all
/// its parts together: a sheet holding DataSheet.maxCells takes about 60 MB
/// of spreadsheet XML, with room left for its words. A zip names its sizes
/// itself, and a few kilobytes can inflate to gigabytes.
const _maxInflated = 100 << 20;

/// _Rows are a sheet's rows as a file is read, and whether any was left
/// out: past [_cap] rows or columns, or past a sheet's cells.
class _Rows {
  final rows = <List<String>>[];
  var cut = false;
  var _cells = 0;

  /// full is whether no more rows go in.
  bool get full => rows.length >= _cap || _cells > DataSheet.maxCells;

  void add(List<String> row) {
    if (full) {
      cut = true;
      return;
    }
    if (row.length > _cap) {
      row = row.sublist(0, _cap);
      cut = true;
    }
    rows.add(row);
    _cells += row.length;
  }
}

/// _sheetOf is the sheet [rows] make, held to a sheet's cells.
ReadSheet _sheetOf(String name, _Rows rows) {
  var trimmed = _trimmed(rows.rows);
  var cells = DataSheet.capped(trimmed);
  return ReadSheet(name, cells, cut: rows.cut || !identical(cells, trimmed));
}

// ---------- CSV ----------

/// _readCsv reads [text]: comma-, semicolon- or tab-separated, as its first
/// line shows, with quoted cells ("a, b" and "say ""hi""") and either line
/// ending; a byte-order mark in front is passed over.
_Rows _readCsv(String text) {
  if (text.startsWith("﻿")) text = text.substring(1);
  var first = text.split("\n").first;
  int count(String c) => c.allMatches(first).length;
  var sep = [",", ";", "\t"].reduce((a, b) => count(b) > count(a) ? b : a);
  var rows = _Rows();
  var row = <String>[];
  var cell = StringBuffer();
  var quoted = false;
  void end() {
    // A row as wide as a sheet takes no more cells, however many follow.
    row.length < _cap ? row.add(cell.toString()) : rows.cut = true;
    cell.clear();
  }

  for (var i = 0; i < text.length; i++) {
    var ch = text[i];
    if (quoted) {
      if (ch == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        cell.write(ch);
      }
    } else if (ch == '"' && cell.isEmpty) {
      quoted = true;
    } else if (ch == sep) {
      end();
    } else if (ch == "\n" || ch == "\r") {
      if (ch == "\r" && i + 1 < text.length && text[i + 1] == "\n") i++;
      end();
      rows.add(row);
      row = [];
      if (rows.full) {
        if (text.substring(i + 1).trim().isNotEmpty) rows.cut = true;
        return rows;
      }
    } else {
      cell.write(ch);
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty) {
    end();
    rows.add(row);
  }
  return rows;
}

/// csvOf is [sheet] as CSV: each cell as it shows, quoted where it holds a
/// comma, a quote or a line break.
String csvOf(DataSheet sheet) {
  String quote(String v) =>
      v.contains(RegExp(r'[",\n\r]')) ? '"${v.replaceAll('"', '""')}"' : v;
  return [
    for (var r = 0; r < sheet.rowCount; r++)
      [
        for (var c = 0; c < sheet.cells[r].length; c++)
          quote(sheetShown(sheet, r, c))
      ].join(","),
  ].join("\n");
}

// ---------- XLSX ----------

/// _Unpacked is a zip's parts, each unpacked against what is left of
/// [_maxInflated] as it is asked for.
class _Unpacked {
  final Archive zip;
  var _left = _maxInflated;
  _Unpacked(this.zip);

  XmlDocument? xmlIn(String path) {
    var f = zip.findFile(path);
    if (f == null) return null;
    var bytes = _contentOf(f, _left);
    if (bytes == null) {
      throw const FormatException(
          "That file unpacks to more than a sheet can hold.");
    }
    _left -= bytes.length;
    return XmlDocument.parse(utf8.decode(bytes, allowMalformed: true));
  }
}

/// _readXlsx reads an Excel workbook: every sheet, its values and formulas.
List<ReadSheet> _readXlsx(List<int> bytes) {
  _Unpacked zip;
  try {
    zip = _Unpacked(ZipDecoder().decodeBytes(bytes));
  } catch (_) {
    throw const FormatException("That isn't an XLSX file.");
  }
  var book = zip.xmlIn("xl/workbook.xml");
  if (book == null) throw const FormatException("That isn't an XLSX file.");
  var rels = zip.xmlIn("xl/_rels/workbook.xml.rels");
  var targets = <String, String>{
    for (var r in rels?.findAllElements("Relationship") ?? <XmlElement>[])
      r.getAttribute("Id") ?? "": r.getAttribute("Target") ?? "",
  };
  var shared = [
    for (var si in zip.xmlIn("xl/sharedStrings.xml")?.findAllElements("si") ??
        <XmlElement>[])
      si.findAllElements("t").map((t) => t.innerText).join(),
  ];
  var out = <ReadSheet>[];
  for (var (i, s) in book.findAllElements("sheet").indexed) {
    var name = s.getAttribute("name") ?? "Sheet ${i + 1}";
    var id = s.getAttribute("r:id") ??
        s.attributes
            .where((a) => a.name.local == "id")
            .map((a) => a.value)
            .firstOrNull;
    var target = targets[id] ?? "worksheets/sheet${i + 1}.xml";
    var path = target.startsWith("/") ? target.substring(1) : "xl/$target";
    var doc = zip.xmlIn(path);
    if (doc == null) continue;
    var rows = _Rows();
    for (var row in doc.findAllElements("row")) {
      var r =
          (int.tryParse(row.getAttribute("r") ?? "") ?? rows.rows.length + 1) -
              1;
      if (r >= _cap || rows.full) {
        rows.cut = true;
        break;
      }
      var cells = <String>[];
      var next = 0;
      for (var cEl in row.findElements("c")) {
        var at = cellAt(cEl.getAttribute("r") ?? "");
        var col = at?.$2 ?? next;
        next = col + 1;
        if (col >= _cap) {
          rows.cut = true;
          continue;
        }
        var t = cEl.getAttribute("t") ?? "n";
        var f = cEl.getElement("f")?.innerText;
        var v = cEl.getElement("v")?.innerText ?? "";
        String raw;
        if (f != null && f.isNotEmpty) {
          raw = "=$f";
        } else {
          raw = switch (t) {
            "s" => _shared(shared, v),
            "b" => v == "1" ? "TRUE" : "FALSE",
            "inlineStr" =>
              cEl.findAllElements("t").map((x) => x.innerText).join(),
            _ => v,
          };
          // A typed word that would read as a formula stays a word.
          if (t != "n" && raw.startsWith("=")) raw = "'$raw";
        }
        while (cells.length < col) {
          cells.add("");
        }
        cells.add(raw);
      }
      while (rows.rows.length < r) {
        rows.add([]);
      }
      rows.add(cells);
    }
    out.add(_sheetOf(name, rows));
  }
  if (out.isEmpty) throw const FormatException("That workbook has no sheets.");
  return out;
}

/// _contentOf is [file]'s contents, no more than [left] bytes of them, or
/// null where there are more, or where it is packed some way other than
/// stored or deflated. The bytes are counted as they come, since the sizes
/// a zip names are its sender's word. Inflated in Dart (archive's Inflate):
/// a bundle's own reader (export/canvas_bundle.dart) uses the platform's
/// zlib, which the model may not import.
Uint8List? _contentOf(ArchiveFile file, int left) {
  var raw = file.rawContent;
  if (raw is! ZipFile || left < 0) return null;
  var packed = raw.getStream(decompress: false).toUint8List();
  switch (raw.compressionMethod) {
    case CompressionType.none:
      return packed.length <= left ? packed : null;
    case CompressionType.deflate:
      var out = _Capped(left);
      try {
        Inflate(packed, output: out);
      } on _TooBig {
        return null;
      }
      return out.getBytes();
    default:
      return null;
  }
}

/// _TooBig is a part that inflated past the room left for it.
class _TooBig implements Exception {}

/// _Capped gathers inflated bytes, refusing more than [cap] of them.
class _Capped extends OutputMemoryStream {
  final int cap;
  _Capped(this.cap);

  void _room(int n) {
    if (length + n > cap) throw _TooBig();
  }

  @override
  void writeByte(int value) {
    _room(1);
    super.writeByte(value);
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    _room(length ?? bytes.length);
    super.writeBytes(bytes, length: length);
  }

  @override
  void writeStream(InputStream stream) {
    _room(stream.length);
    super.writeStream(stream);
  }
}

String _shared(List<String> shared, String v) {
  var k = int.tryParse(v);
  return k != null && k >= 0 && k < shared.length ? shared[k] : "";
}

// ---------- ODS ----------

/// _readOds reads an OpenDocument spreadsheet (Calc's own): every sheet,
/// its values and formulas.
List<ReadSheet> _readOds(List<int> bytes) {
  _Unpacked zip;
  try {
    zip = _Unpacked(ZipDecoder().decodeBytes(bytes));
  } catch (_) {
    throw const FormatException("That isn't an ODS file.");
  }
  var content = zip.xmlIn("content.xml");
  if (content == null) throw const FormatException("That isn't an ODS file.");
  String? attr(XmlElement e, String local) => e.attributes
      .where((a) => a.name.local == local)
      .map((a) => a.value)
      .firstOrNull;
  var out = <ReadSheet>[];
  for (var table in content.descendants
      .whereType<XmlElement>()
      .where((e) => e.name.local == "table" && e.name.prefix == "table")) {
    var rows = _Rows();
    // Empty cells and rows are written once something follows them: a file
    // fills the rest of a row, and of the sheet, with one repeated empty.
    var emptyRows = 0;
    for (var row in table.descendants
        .whereType<XmlElement>()
        .where((e) => e.name.local == "table-row")) {
      var cells = <String>[];
      var emptyCells = 0;
      for (var cEl in row.children.whereType<XmlElement>().where((e) =>
          e.name.local == "table-cell" ||
          e.name.local == "covered-table-cell")) {
        var raw = _odsCell(cEl, attr);
        var times =
            int.tryParse(attr(cEl, "number-columns-repeated") ?? "") ?? 1;
        if (raw.isEmpty) {
          emptyCells = math.min(emptyCells + times, _cap);
          continue;
        }
        for (var k = 0; k < emptyCells + times; k++) {
          if (cells.length >= _cap) {
            rows.cut = true;
            break;
          }
          cells.add(k < emptyCells ? "" : raw);
        }
        emptyCells = 0;
      }
      var times = int.tryParse(attr(row, "number-rows-repeated") ?? "") ?? 1;
      if (cells.isEmpty) {
        emptyRows = math.min(emptyRows + times, _cap);
        continue;
      }
      for (var k = 0; k < emptyRows; k++) {
        rows.add([]);
      }
      emptyRows = 0;
      for (var k = 0; k < times; k++) {
        if (rows.full) {
          rows.cut = true;
          break;
        }
        rows.add([...cells]);
      }
    }
    out.add(_sheetOf(attr(table, "name") ?? "Sheet ${out.length + 1}", rows));
  }
  if (out.isEmpty) throw const FormatException("That file has no sheets.");
  return out;
}

String _odsCell(XmlElement c, String? Function(XmlElement, String) attr) {
  var formula = attr(c, "formula");
  if (formula != null && formula.isNotEmpty) return _odsFormula(formula);
  var type = attr(c, "value-type");
  switch (type) {
    case "float" || "percentage" || "currency":
      return attr(c, "value") ?? "";
    case "boolean":
      return attr(c, "boolean-value") == "true" ? "TRUE" : "FALSE";
    case "date":
      var d = DateTime.tryParse(attr(c, "date-value") ?? "");
      return d == null ? "" : generalNumber(serialOf(d));
  }
  var text = c.children
      .whereType<XmlElement>()
      .where((e) => e.name.local == "p")
      .map((p) => p.innerText)
      .join("\n");
  return text.startsWith("=") ? "'$text" : text;
}

/// _odsFormula is a Calc formula as ODS writes it -- "of:=SUM([.A1:.B2])"
/// -- as the canvas writes it: "=SUM(A1:B2)".
String _odsFormula(String f) {
  var s = f.replaceFirst(RegExp(r"^\w+:"), "");
  s = s.replaceAllMapped(
      RegExp(
          r"\[\$?[^\]]*?\.(\$?[A-Z]+\$?\d+)(?::\$?[^\]]*?\.(\$?[A-Z]+\$?\d+))?\]"),
      (m) => m.group(2) == null ? m.group(1)! : "${m.group(1)}:${m.group(2)}");
  s = s.replaceAll(";", ",");
  return s.startsWith("=") ? s : "=$s";
}

List<List<String>> _trimmed(List<List<String>> rows) {
  var out = [
    for (var r in rows)
      () {
        var n = r.length;
        while (n > 0 && r[n - 1].isEmpty) {
          n--;
        }
        return r.sublist(0, n);
      }(),
  ];
  while (out.isNotEmpty && out.last.isEmpty) {
    out.removeLast();
  }
  return out;
}
