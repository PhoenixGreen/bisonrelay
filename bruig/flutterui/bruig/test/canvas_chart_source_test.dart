import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/data_source.dart';
import 'package:bruig/plugin_system/canvas/model/data_sync.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_numbers.dart';
import 'package:bruig/plugin_system/canvas/model/presets/data_presets.dart';

// canvas_chart_source_test.dart is a chart drawing numbers its sheet
// fetched.
//
// The fixtures are cut down from the real responses -- dcrdata's chart
// endpoint and CoinGecko's market chart -- rather than invented, because the
// shape of the answer is the whole of the mapping. Both were checked against
// the live APIs while this was written; what is pinned here is what they
// actually send, so a preset that stops matching one of them fails here
// rather than on somebody's canvas.

/// _drawn is the chart a sheet of [rows] draws, labelled by column
/// [labels] with a series from each of [series], looking as [was].
ChartData _drawn(List<List<String>> rows, List<int> series,
    {int labels = 0, List<ChartSeries> was = const []}) {
  var width = rows.fold(1, (n, r) => n > r.length ? n : r.length);
  return chartDataOf(
          DataSheet(id: "s", name: "S", cells: rows),
          SheetLink("s", CellRange.of(rows.length, width),
              labels: labels, series: series),
          ChartData(series: was))
      .data;
}

void main() {
  // dcrdata answers with parallel arrays: an array of timestamps and an array
  // of values, the same length, named for what they hold.
  var dcrdata = jsonEncode({
    "t": [1454889600, 1454976000, 1455062400, 1455148800],
    "supply": [
      168720623595120,
      169504574718296,
      170288525841472,
      171072476964648
    ],
    "axis": "time",
    "bin": "day",
  });

  // CoinGecko answers with a list of two-element arrays: when, and what.
  var gecko = jsonEncode({
    "prices": [
      [1786233600000, 12.866159254844426],
      [1786320000000, 12.881773733164675],
      [1786406400000, 12.73139693227813],
    ],
  });

  group("parallel arrays", () {
    test("become rows, one per index", () {
      var source = dcrdataChart.applyTo(const DataSource(), "coin-supply");
      var rows = rowsFromJson(jsonDecode(dcrdata), source);

      expect(rows.first, ["Date", "Coin supply (DCR)"]);
      expect(rows.length, 5, reason: "a header and four days");
      // In DCR rather than in atoms, which is what the chain counts in.
      expect(rows[1][1], "1687206.2359512");
    });

    test("the shortest array decides how many rows there are", () {
      // These are read while they are being written: dcrdata's timestamps
      // arrive one ahead of the value it is still counting, and a chart whose
      // last point pairs today with an empty value has a spike in it that
      // nothing on the chain ever did.
      var source = dcrdataChart.applyTo(const DataSource(), "coin-supply");
      var short = jsonEncode({
        "t": [1454889600, 1454976000, 1455062400],
        "supply": [168720623595120, 169504574718296],
      });
      expect(rowsFromJson(jsonDecode(short), source).length, 3);
    });

    test("a missing array is no rows rather than half of them", () {
      var source = dcrdataChart
          .applyTo(const DataSource(), "coin-supply")
          .copyWith(columns: const [
        SourceColumn(header: "Date", path: "t"),
        SourceColumn(header: "Nope", path: "notthere"),
      ]);
      expect(rowsFromJson(jsonDecode(dcrdata), source), isEmpty);
    });

    test("a record-shaped source is unaffected", () {
      // The two shapes share a function, so the ordinary path has to be shown
      // still to work.
      var source = const DataSource(
        kind: DataKind.url,
        path: "https://example.test/x",
        rowsPath: "teams",
        columns: [SourceColumn(header: "Team", path: "name")],
      );
      var rows = rowsFromJson(
          jsonDecode('{"teams":[{"name":"Hull City"},{"name":"Leeds"}]}'),
          source);
      expect(rows, [
        ["Team"],
        ["Hull City"],
        ["Leeds"],
      ]);
    });
  });

  group("timestamps", () {
    test("seconds and milliseconds are told apart by size", () {
      const year = DataSource(
          columns: [SourceColumn(header: "Year", path: "t", date: "yyyy")]);
      var rows = rowsFromJson([
        for (var t in [1454889600, 1786233600000, "2026-06-08T00:00:00Z"])
          {"t": t},
        {"t": "nonsense"},
        {"t": null},
      ], year);
      expect([
        for (var r in rows.skip(1)) r.single
      ], [
        "2016",
        "2026",
        "2026",
        "nonsense",
        ""
      ], reason: "what is no date is left as it came");
    });

    test("a date column is written out rather than left as a number", () {
      var source = coinGeckoPrice.applyTo(const DataSource(), "decred");
      var rows = rowsFromJson(jsonDecode(gecko), source);
      expect(rows.first, ["Date", "Price (USD)"]);
      expect(rows[1][0], isNot(contains("1786")),
          reason: "a chart labelled 1786233600000 is a chart nobody can read");
      expect(rows[1][1], startsWith("12.86"));
    });
  });

  group("thinning", () {
    // The rows a source keeping [most] of [n] keeps, under its header.
    List<List<String>> thinTo(int n, int most) => DataSource(most: most).kept([
          ["N"],
          for (var i = 0; i < n; i++) ["$i"]
        ], const []).sublist(1);

    test("leaves a short series alone", () {
      expect(thinTo(50, 120).length, 50);
      expect(thinTo(50, 0).length, 50);
    });

    test("keeps the ends", () {
      // The last point especially: a price chart that stops three weeks ago
      // because the arithmetic happened to land there is quietly wrong about
      // today.
      var thinned = thinTo(3864, 120);
      expect(thinned.length, 120);
      expect(thinned.first.first, "0");
      expect(thinned.last.first, "3863");
    });

    test("and spreads the rest evenly", () {
      var thinned = thinTo(1000, 10);
      expect([for (var r in thinned) int.parse(r.first)],
          [0, 111, 222, 333, 444, 555, 666, 777, 888, 999]);
    });
  });

  group("mapping rows onto a chart", () {
    test("the header names the series", () {
      var source = dcrdataChart.applyTo(const DataSource(), "ticket-price");
      var rows = rowsFromJson(
          jsonDecode(jsonEncode({
            "t": [1454889600, 1454976000],
            "price": [200000000, 210000000],
          })),
          source);

      var data = _drawn(rows, const [1]);
      expect(data.series.single.name, "Ticket price (DCR)");
      expect(data.series.single.values, [2, 2.1]);
      expect(data.categories.length, 2);
    });

    test("more than one value column is more than one series", () {
      var rows = [
        ["Coin", "Price", "Market cap"],
        ["Decred", "16", "230"],
        ["Bitcoin", "79477", "1595937"],
      ];
      var data = _drawn(rows, const [1, 2]);
      expect([for (var s in data.series) s.name], ["Price", "Market cap"]);
      expect(data.categories, ["Decred", "Bitcoin"]);
      expect(data.series[1].values, [230, 1595937]);
    });

    test("a column of words charts as gaps rather than failing", () {
      var rows = [
        ["Coin", "Symbol"],
        ["Decred", "dcr"],
      ];
      var data = _drawn(rows, const [1]);
      expect(data.series.single.values.single.isNaN, isTrue);
    });

    test("a refresh keeps what was decided about how a series looks", () {
      // A refresh brings new values; it is not somebody asking for their
      // colours back. Built from the rows alone, every refresh put the
      // palette's colour back, forgot a series told to draw as a line over
      // the bars, and forgot how its figures were written -- three settings
      // quietly undoing themselves twice a week.
      var rows = [
        ["Coin", "Price", "Market cap"],
        ["Decred", "16", "230"],
      ];
      var was = [
        const ChartSeries(name: "Price", color: Color(0xFFAA0000), values: [1]),
        const ChartSeries(
            name: "Market cap",
            color: Color(0xFF00AA00),
            values: [2],
            type: ChartType.line,
            numbers: ChartNumbers(style: NumberStyle.millions)),
      ];

      var data = _drawn(rows, const [1, 2], was: was);

      expect(data.series[0].color, const Color(0xFFAA0000));
      expect(data.series[1].type, ChartType.line,
          reason: "the line over the bars is still a line");
      expect(data.series[1].numbers?.style, NumberStyle.millions);
      // The values are the new ones, and the name still comes from the
      // column -- which is the whole point of mapping one.
      expect(data.series[1].values, [230]);
      expect(data.series[1].name, "Market cap");
    });

    test("and a series that was not there yet takes the palette's colour", () {
      var rows = [
        ["Coin", "Price", "Market cap"],
        ["Decred", "16", "230"],
      ];
      var data = _drawn(rows, const [
        1,
        2
      ], was: [
        const ChartSeries(name: "Price", color: Color(0xFFAA0000), values: [1]),
      ]);
      expect(data.series[0].color, const Color(0xFFAA0000));
      expect(data.series[1].color, chartPalette[1]);
      expect(data.series[1].type, isNull);
    });

    test("nothing chosen is no chart, not an empty one with axes", () {
      expect(
          _drawn([
            ["a"],
            ["1"]
          ], const []).series,
          isEmpty);
    });
  });

  group("the presets themselves", () {
    test("dcrdata picks its columns from the series chosen", () {
      // Every series has its values in an array named after itself, so the
      // choice has to decide the mapping and not only the address.
      var supply = dcrdataChart.applyTo(const DataSource(), "coin-supply");
      var price = dcrdataChart.applyTo(const DataSource(), "ticket-price");

      expect(supply.columns[1].path, "supply");
      expect(price.columns[1].path, "price");
      expect(supply.shape, DataShape.columns);
      expect(supply.path, contains("coin-supply"));
      expect(price.columns[1].divide, 1e8, reason: "the chain counts atoms");
    });

    test("a chart source and a table source are offered different recipes", () {
      // Four thousand daily figures is a chart and is not a table; a league
      // table is a table, and a chart of it comes from the table beside it.
      var forCharts = [for (var p in presetsFor(chart: true)) p.id];
      var forTables = [for (var p in presetsFor(chart: false)) p.id];

      expect(forCharts, contains(dcrdataChart.id));
      expect(forCharts, isNot(contains(footballData.id)));
      expect(forTables, contains(footballData.id));
      expect(forTables, isNot(contains(dcrdataChart.id)));
      expect(forTables, contains(coinGeckoMarkets.id),
          reason: "a handful of coins is a table as readily as a chart");
    });

    test(
        "every preset can be found again by the id it saves, and has a "
        "choice to start on", () {
      for (var preset in dataPresets) {
        expect(presetById(preset.id)?.label, preset.label);
        expect(preset.choices, isNotEmpty, reason: preset.id);
        expect(preset.choiceOf(const DataSource()), preset.choices.first.$1);
        if (preset.choiceFromRows) expect(preset.rowNoun, isNotEmpty);
      }
    });

    test("a chart preset's source survives being saved and read back", () {
      var back = DataSource.fromJson(
          dcrdataChart.applyTo(const DataSource(), "ticket-price").toJson());

      expect(back.preset, dcrdataChart.id);
      expect(back.shape, DataShape.columns);
      expect(back.columns[1].divide, 1e8);
      expect(back.columns[0].date, isNotEmpty);
      expect(back.most, dcrdataChart.chartPoints,
          reason: "a daily series since 2016 is thinned to be drawn");
    });
  });

  group("moving a column", () {
    // The order of the columns is the order of the table, so moving one is a
    // thing people want -- and everything that refers to a column by number
    // has to be carried across with it, or a chart that was drawing the price
    // starts drawing the date and nothing says so.

    test("an index follows the column it points at", () {
      // The column being moved goes where it was sent.
      expect(movedIndex(1, 1, 3), 3);
      expect(movedIndex(4, 4, 0), 0);
      // The ones it moves past shuffle up or down by one.
      expect(movedIndex(2, 1, 3), 1);
      expect(movedIndex(3, 1, 3), 2);
      expect(movedIndex(0, 1, 3), 0, reason: "before both, so untouched");
      expect(movedIndex(4, 1, 3), 4, reason: "after both, so untouched");
      // And the other way.
      expect(movedIndex(1, 3, 1), 2);
      expect(movedIndex(2, 3, 1), 3);
      expect(movedIndex(0, 3, 1), 0);
    });

    test("and closes up behind a removed one", () {
      expect(indexAfterRemoval(0, 2), 0);
      expect(indexAfterRemoval(3, 2), 2);
      expect(indexAfterRemoval(2, 2), isNull,
          reason: "it was the one that went");
    });

    test("the source carries its own references", () {
      var source = const DataSource(columns: [
        SourceColumn(header: "Date", path: "t"),
        SourceColumn(header: "Team", path: "team"),
        SourceColumn(header: "Points", path: "points"),
      ], matchColumn: 1);

      var moved = source.withColumnMoved(1, 2);
      expect(
          [for (var c in moved.columns) c.header], ["Date", "Points", "Team"]);
      expect(moved.matchColumn, 2, reason: "still the team's column");

      var without = source.withoutColumn(0);
      expect([for (var c in without.columns) c.header], ["Team", "Points"]);
      expect(without.matchColumn, 0);
      expect(source.withoutColumn(1).matchColumn, isNull,
          reason: "what identified a row has gone, so nothing does");
    });

    test("a chart goes on drawing the columns it was drawing", () {
      // A source's column moved or taken out moves or takes out its sheet's
      // column, and the chart's labels and series follow theirs.
      var sheet = DataSheet(
          id: "s",
          name: "S",
          cells: const [
            ["Date", "A", "B", "C"],
            ["1 Jan", "1", "2", "3"],
          ],
          source: const DataSource(kind: DataKind.url, path: "x", columns: [
            SourceColumn(header: "Date"),
            SourceColumn(header: "A"),
            SourceColumn(header: "B"),
            SourceColumn(header: "C"),
          ]));
      CanvasDocument drawing(int labels, List<int> series) =>
          CanvasDocument(sheets: [
            sheet
          ], elements: [
            ChartElement(const ElementBase(id: "c"),
                sheet:
                    SheetLink("s", sheet.used, labels: labels, series: series)),
          ]);
      SheetLink linkIn(CanvasDocument doc) => linkOf(doc.elements.single)!;

      var moved = columnMoved(drawing(0, [1, 3]), "s", 3, 1);
      expect(linkIn(moved).labels, 0);
      expect(linkIn(moved).series, [2, 1],
          reason: "the same two columns, at their new numbers");
      expect([for (var c in moved.sheets.single.source.columns) c.header],
          ["Date", "C", "A", "B"]);
      expect(moved.sheets.single.cells.first, ["Date", "C", "A", "B"]);

      var gone = columnsDeleted(drawing(0, [1, 3]), "s", 1, 1);
      expect(linkIn(gone).series, [2],
          reason: "one series went with its column");

      var axisGone = columnsDeleted(drawing(2, [3]), "s", 2, 1);
      expect(linkIn(axisGone).labels, 0,
          reason: "the axis fell back rather than pointing past the end");
      expect(linkIn(axisGone).series, [2]);
    });

    test("moving nothing anywhere silly is left alone", () {
      var source = const DataSource(columns: [
        SourceColumn(header: "A"),
        SourceColumn(header: "B"),
      ]);
      expect(source.withColumnMoved(0, 0).columns.length, 2);
      expect(source.withColumnMoved(0, 5).columns.first.header, "A");
      expect(source.withColumnMoved(-1, 1).columns.first.header, "A");
      expect(source.withoutColumn(7).columns.length, 2);
    });
  });
}
