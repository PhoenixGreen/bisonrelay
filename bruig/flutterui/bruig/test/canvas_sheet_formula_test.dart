import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/sheet_formula.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_sheet_formula_test.dart is the Data element's formulas: each row
// a formula and what LibreOffice Calc works it out to, over a small sheet.
//
//   A        B    C             D
//   10       10   Arsenal       1
//   20       20   Aston Villa   2
//   x        30   Chelsea       3
//   (blank)  x

const _cells = <String, Object?>{
  "A1": 10.0, "A2": 20.0, "A3": "x", //
  "B1": 10.0, "B2": 20.0, "B3": 30.0, "B4": "x",
  "C1": "Arsenal", "C2": "Aston Villa", "C3": "Chelsea",
  "D1": 1.0, "D2": 2.0, "D3": 3.0,
};

Object? cell(int r, int c) => _cells["${String.fromCharCode(65 + c)}${r + 1}"];

Object? calc(String f) {
  var node = parseFormula(f);
  if (node == null) return SheetError.syntax;
  return evaluateFormula(node, cell);
}

String shown(Object? v) => switch (v) {
      double d => generalNumber(d),
      bool b => b ? "TRUE" : "FALSE",
      SheetError e => e.code,
      null => "",
      _ => "$v",
    };

/// _failingYet are the tests here of what the app does not do yet, each
/// with what is wrong and when it is put right: skipped until then.
const _failingYet = <String, String>{};

void main() {
  test("what Calc works each formula out to", () {
    const table = <String, String>{
      // Arithmetic and its order.
      "1+2*3": "7", "(1+2)*3": "9", "-2^2": "4", "2^3^2": "64",
      "10/4": "2.5", "1/0": "#DIV/0!", "5%": "0.05", "0.1+0.2": "0.3",
      "\"a\"&\"b\"": "ab", "1&2": "12", "3>2": "TRUE", "\"a\"=\"A\"": "TRUE",
      // Blanks, text and errors in sums.
      "SUM(A1:A4)": "30", "AVERAGE(A1:A4)": "15", "COUNT(A1:A4)": "2",
      "COUNTA(A1:A4)": "3", "A3+1": "#VALUE!", "A4+1": "1",
      "MAX(A1:A4)": "20", "MIN(A1:A4)": "10", "SUM(B1:B4)": "60",
      "PRODUCT(2,3,4)": "24", "MEDIAN(10,20,30,40)": "25",
      "SUM(1/0,2)": "#DIV/0!", "COUNTBLANK(A1:A4)": "1",
      // Logic.
      "IF(A1>15,\"big\",\"small\")": "small", "IF(A2>15,\"big\")": "big",
      "IFERROR(1/0,\"none\")": "none", "AND(TRUE,1)": "TRUE",
      "OR(FALSE,0)": "FALSE", "NOT(1)": "FALSE",
      "IFS(A1>15,\"a\",A1>5,\"b\")": "b", "ISBLANK(A4)": "TRUE",
      "ISNUMBER(A1)": "TRUE", "ISTEXT(A3)": "TRUE",
      // Rounding.
      "ROUND(2.675,2)": "2.68", "ROUND(-2.5,0)": "-3",
      "ROUNDDOWN(2.79,1)": "2.7", "ROUNDUP(2.71,1)": "2.8",
      "ROUND(1234.5,-2)": "1200", "MOD(-3,2)": "1", "INT(-2.5)": "-3",
      "ABS(-4)": "4", "SQRT(16)": "4", "SQRT(-1)": "#NUM!",
      "POWER(2,10)": "1024",
      // Conditions.
      "COUNTIF(B1:B4,\">15\")": "2", "SUMIF(B1:B4,\">15\")": "50",
      "COUNTIF(C1:C3,\"Ars*\")": "1", "COUNTIF(C1:C3,\"a*\")": "2",
      "SUMIF(C1:C3,\"Chelsea\",D1:D3)": "3",
      "AVERAGEIF(B1:B4,\"<>20\")": "20",
      "COUNTIFS(B1:B3,\">5\",D1:D3,\"<3\")": "2",
      "SUMIFS(D1:D3,B1:B3,\">15\")": "5",
      // Looking up.
      "VLOOKUP(\"Chelsea\",C1:D3,2,FALSE)": "3",
      "VLOOKUP(\"Spurs\",C1:D3,2,FALSE)": "#N/A",
      "VLOOKUP(25,B1:D3,3)": "2",
      "XLOOKUP(\"Arsenal\",C1:C3,D1:D3)": "1",
      "XLOOKUP(\"Spurs\",C1:C3,D1:D3,\"-\")": "-",
      "MATCH(\"Chelsea\",C1:C3,0)": "3", "INDEX(D1:D3,2)": "2",
      "INDEX(C1:D3,3,2)": "3", "RANK(20,B1:B3)": "2",
      "RANK(20,B1:B3,1)": "2", "PERCENTILE(B1:B3,0.5)": "20",
      "PERCENTILE(B1:B3,0.25)": "15",
      // Words.
      "LEFT(\"Arsenal\",3)": "Ars", "RIGHT(\"Arsenal\",2)": "al",
      "MID(\"Arsenal\",2,3)": "rse", "LEN(C2)": "11",
      "UPPER(\"dcr\")": "DCR", "TRIM(\"  a   b \")": "a b",
      "CONCAT(\"a\",1,TRUE)": "a1TRUE",
      "TEXT(1234.5,\"#,##0.00\")": "1,234.50",
      "TEXT(0.256,\"0.0%\")": "25.6%", "TEXT(14.2,\"\$0.00\")": "\$14.20",
      "VALUE(\"1,240\")": "1240",
      // Dates as day numbers.
      "DATE(2026,11,15)": "46341",
      "TEXT(DATE(2026,11,15),\"dd/mm/yyyy\")": "15/11/2026",
      "TEXT(DATE(2026,11,15),\"d mmm yyyy\")": "15 Nov 2026",
      "YEAR(DATE(2026,11,15))": "2026", "MONTH(46341)": "11",
      "EOMONTH(DATE(2026,11,15),0)": "46356",
      "EOMONTH(DATE(2026,11,15),1)": "46387",
      // Mistakes.
      "NOSUCH(1)": "#NAME?", "1+": "#ERR!", "SUM(": "#ERR!",
    };
    for (var MapEntry(key: f, value: want) in table.entries) {
      expect(shown(calc(f)), want, reason: "=$f");
    }
  });

  test("every function in the list works out, on ones, to a value", () {
    var names = [for (var g in formulaFunctions.values) ...g];
    expect(names, hasLength(names.toSet().length), reason: "each listed once");
    expect(names, containsAll(["SUM", "IF", "ROUND", "VLOOKUP", "TEXT"]));
    for (var name in names) {
      // Some count of ones from none to four is every function's own.
      var works = [
        for (var n = 0; n <= 4; n++)
          calc("$name(${List.filled(n, "1").join(",")})"),
      ].any((v) => v is! SheetError);
      expect(works, isTrue, reason: name);
    }
  });

  test(r"references copied move; $ ones stay", () {
    expect(shiftedFormula(r"=A1+$B$2+A$3+$C4", 1, 1), r"=B2+$B$2+B$3+$C5");
    expect(shiftedFormula("=SUM(A1:A5)", 2, 0), "=SUM(A3:A7)");
    expect(shiftedFormula("=A1", -1, 0), "=#REF!");
    expect(shiftedFormula('="A1"&A1', 1, 0), '="A1"&A2',
        reason: "words in quotes are words");
  });

  test("rows put in or taken out: references follow, ranges grow and shrink",
      () {
    expect(movedFormula("=SUM(A1:A5)", 2, 1), "=SUM(A1:A6)");
    expect(movedFormula("=A3+B1", 2, 1), "=A4+B1");
    expect(movedFormula(r"=$A$3", 2, 1), r"=$A$4", reason: r"$ follows too");
    expect(movedFormula("=SUM(A1:A5)", 2, -1), "=SUM(A1:A4)");
    expect(movedFormula("=SUM(A3:A5)", 2, -1), "=SUM(A3:A4)",
        reason: "its first row taken out: it starts at the next");
    expect(movedFormula("=A3", 2, -1), "=#REF!");
    expect(movedFormula("=SUM(A3:A4)", 2, -2), "=SUM(#REF!)");
    expect(movedFormula("=B1+D1", 1, -1, columns: true), "=#REF!+C1");
    expect(movedFormula("=SUM(LOG10(A1))", 0, 1), "=SUM(LOG10(A2))",
        reason: "a function's name isn't a reference");
  });

  // A received canvas's sheet is worked out as it opens, so a range or a
  // formula can't ask for more than a sheet holds (review 2026-11-17).
  group("limits a received sheet cannot pass", () {
    test("a cell past the last row or column is no cell", () {
      expect(cellAt("A1048576"), (1048575, 0));
      expect(cellAt("A1048577"), isNull);
      expect(cellAt("XFD1"), (0, 16383));
      expect(cellAt("XFE1"), isNull);
      expect(cellAt("A99999999999999999999"), isNull);
      expect(CellRange.parse("A1:ZZZ99999999"), isNull);
    });

    // With no sheet to clip it to, a range is read whole: past what a sheet
    // holds, the formula is an error rather than a long wait.
    test("a formula reading more cells than a sheet holds is an error, quickly",
        () {
      var w = Stopwatch()..start();
      var v = evaluateFormula(parseFormula("SUM(A1:XFD1048576)")!, (r, c) => 1);
      expect(v, SheetError.ref);
      expect(w.elapsed, lessThan(const Duration(seconds: 1)));
    });

    test("what would throw is the formula's error, not the canvas's", () {
      Object? of(String f) => evaluateFormula(parseFormula(f)!, (r, c) => null);
      expect(of('LEFT("a",1e309)'), isA<SheetError>());
      expect(() => of("DATE(1000000000,1,1)"), returnsNormally);
      expect(parseFormula("(" * 9000), isNull,
          reason: "longer than any sheet's");
      expect(of('TEXT(1.5,"0.${"0" * 25}")'), "1.5",
          reason: "more places than a number has, written as General");
    });

    // Worked out by recursion, a chain thousands long would run out of
    // stack; read from its far end, worked out again for every cell, it
    // would take the square of its length.
    test("a long chain of formulas is worked out to its end, once, quickly",
        () {
      var sheet = DataSheet(id: "s", cells: [
        for (var i = 0; i < 20000; i++) [i == 19999 ? "1" : "=A${i + 2}+1"],
      ]);
      var w = Stopwatch()..start();
      expect(sheetValue(sheet, 0, 0), 20000);
      for (var r = 1; r < 20000; r++) {
        sheetValue(sheet, r, 0);
      }
      expect(w.elapsed, lessThan(const Duration(seconds: 2)));
    });

    test("a long chain coming round to itself is a cycle, not a hang", () {
      // As long as a step of the working out, one past it, and longer.
      for (var n in [500, 501, 1200]) {
        var sheet = DataSheet(id: "s", cells: [
          for (var i = 0; i < n; i++) [i == n - 1 ? "=A1" : "=A${i + 2}"],
        ]);
        expect(sheetValue(sheet, 0, 0), SheetError.cycle, reason: "$n");
        expect(sheetValue(sheet, n - 2, 0), SheetError.cycle, reason: "$n");
      }
    });

    test(
        "a canvas's sheets each hold a sheet's cells, and twice that between them",
        () {
      // The first is past a sheet's cells, the second fits whole.
      List<List<String>> rows(int n) =>
          [for (var i = 0; i < n; i++) List.filled(1000, "x")];
      var doc = CanvasDocument.fromJson({
        "sheets": [
          for (var (i, n) in [3000, 1500, 1500, 1500].indexed)
            {"id": "s$i", "cells": rows(n)},
        ],
      });
      int cells(DataSheet s) => s.cells.fold(0, (n, r) => n + r.length);
      for (var s in doc.sheets) {
        expect(cells(s), lessThanOrEqualTo(DataSheet.maxCells));
      }
      expect(doc.sheets.fold(0, (n, s) => n + cells(s)),
          lessThanOrEqualTo(DataSheet.maxDocumentCells));
    });
  });

  var name =
      "a huge number or Infinity, formatted with decimals, shows without throwing";
  test(name, () {
    for (var (typed, format) in const [
      ("1e21", CellFormat(CellFormatKind.number, decimals: 2)),
      ("1e21", CellFormat(CellFormatKind.money, decimals: 2)),
      ("1e21", CellFormat(CellFormatKind.general, decimals: 2)),
      ("1e19", CellFormat(CellFormatKind.percent, decimals: 1)),
      ("Infinity", CellFormat(CellFormatKind.number, decimals: 2)),
    ]) {
      var sheet = DataSheet(id: "s", cells: [
        [typed]
      ], formats: {
        "A1": format
      });
      var reason = "$typed as ${format.kind.name}";
      expect(() => sheetShown(sheet, 0, 0), returnsNormally, reason: reason);
      expect(sheetShown(sheet, 0, 0).length, lessThan(40), reason: reason);
    }
  }, skip: _failingYet[name]);

  // Calc writes a number too big or small for ten figures as 1E+21 or
  // 1E-12, which reads back as that number.
  test("General writes an exponent once, and it reads back", () {
    for (var (v, written) in [(1e21, "1E+21"), (1.5e-12, "1.5E-12")]) {
      expect(generalNumber(v), written);
      var sheet = DataSheet(id: "s", cells: [
        [written]
      ]);
      expect(sheetValue(sheet, 0, 0), v, reason: written);
    }
  });

  name = "COUNTIF counts no error cell";
  test(name, () {
    var sheet = DataSheet(id: "s", cells: const [
      ["5"],
      ["=1/0"],
      ["5"],
      ["=COUNTIF(A1:A3,5)"],
    ]);
    expect(sheetValue(sheet, 3, 0), 2);
  }, skip: _failingYet[name]);

  // A formula reading a formula... is worked out by recursion, cut off past
  // a depth: what is worked out under the cut must not stay.
  name = "a chain past the limit comes to the same values whichever cell is "
      "read first";
  test(name, () {
    List<List<String>> chain() => [
          ["1"],
          for (var i = 1; i < 600; i++) ["=A$i+1"],
        ];
    var fromTop = DataSheet(id: "s", cells: chain());
    var top = [for (var r = 0; r < 600; r++) sheetValue(fromTop, r, 0)];
    var fromBottom = DataSheet(id: "s", cells: chain());
    sheetValue(fromBottom, 599, 0);
    var bottom = [for (var r = 0; r < 600; r++) sheetValue(fromBottom, r, 0)];
    expect(bottom, top);
  }, skip: _failingYet[name]);

  name = "a formula reading far past its sheet adds up the sheet, quickly";
  test(name, () {
    var sheet = DataSheet(id: "s", cells: const [
      ["=SUM(B1:XFD100000)", "2"],
      ["=SUM(B1:K100000)", "4"],
    ]);
    var w = Stopwatch()..start();
    var all = sheetValue(sheet, 0, 0), million = sheetValue(sheet, 1, 0);
    w.stop();
    expect((all, million), (6, 6));
    expect(w.elapsed, lessThan(const Duration(seconds: 1)));
  }, skip: _failingYet[name]);

  // Clipped to its sheet, a range still has the cells it names: those past
  // the sheet's last are blanks, counted and looked up as Calc does.
  test("a range past its sheet's last cell reads blanks there", () {
    var sheet = DataSheet(id: "s", cells: const [
      ["1", "=COUNTBLANK(A1:A10)", "=INDEX(A1:A10,7)", "=COUNTIF(A1:B10,\"\")"],
      [
        "2",
        "=MATCH(2,A1:A10,0)",
        "=VLOOKUP(1,A1:B10,2,FALSE)",
        "=COUNTA(A1:Z99)"
      ],
    ]);
    String at(int r, int c) => sheetShown(sheet, r, c);
    expect([at(0, 1), at(0, 2), at(0, 3)], ["8", "", "16"]);
    expect([at(1, 1), at(1, 2), at(1, 3)], ["2", "8", "7"]);
  });

  test("TODAY() turns with the day, on the same sheet", () {
    addTearDown(() => formulaNow = DateTime.now);
    var sheet = DataSheet(id: "s", cells: const [
      ["=TODAY()"]
    ]);
    formulaNow = () => DateTime(2026, 11, 15, 23, 50);
    expect(sheetValue(sheet, 0, 0), 46341);
    formulaNow = () => DateTime(2026, 11, 16, 0, 10);
    expect(sheetValue(sheet, 0, 0), 46342);
  });
}
