import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/data_source.dart';
import 'package:bruig/plugin_system/canvas/model/data_source_interval.dart';
import 'package:bruig/plugin_system/canvas/model/data_sync.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_numbers.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/model/presets/data_presets.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_assets.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_data.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_picture_cache.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_storage.dart';

import 'support/canvas_store_age.dart';

// canvas_data_source_test.dart is about numbers arriving from somewhere else
// and becoming a table, a chart drawing what its sheet fetched, and a chart
// taking a reading on the dates it was asked for.
//
// Two things are worth pinning down. The mapping, because an API that changes
// shape or a record missing a field has to give a blank cell rather than a
// broken canvas. And the refusals: fetching is off unless it has been turned
// on, and it is refused outright when a proxy is configured -- a request from
// here would not go through it, and quietly not going through somebody's Tor
// proxy is the worst thing this feature could do.

/// _failingYet are the tests here of what the app does not do yet, each
/// with what is wrong and when it is put right: skipped until then.
const _failingYet = <String, String>{};

// The fetched fixtures are cut down from the real responses -- dcrdata's
// chart endpoint and CoinGecko's market chart -- rather than invented,
// because the shape of the answer is the whole of the mapping. What is
// pinned here is what they actually send, so a preset that stops matching
// one of them fails here rather than on somebody's canvas.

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

// Thinning a series evenly gives a readable chart and a meaningless axis: the
// points land wherever the arithmetic put them, so a ten-year chart is read
// against "Mar 17, Nov 19, Jul 22". One a year, on a date chosen, gives an
// axis that says 2017, 2018, 2019 and readings that can be compared with each
// other -- which is the whole of what this is for, and all of it is in where
// the marks fall.

/// _kept is the rows [source] keeps of header-first [rows], read on the
/// dates in [raw]: what a refresh puts in the sheet a chart draws.
List<List<String>> _kept(DataSource source, List<List<String>> rows,
        [List<List<String>> raw = const []]) =>
    source.kept(rows, raw).skip(1).toList();

/// _dated is a source of a date column and a number column, keeping its
/// rows at [interval] or thinned to [most].
DataSource _dated(
        {SourceInterval interval = const SourceInterval(), int most = 0}) =>
    DataSource(columns: const [
      SourceColumn(header: "Date", path: "t", date: "d/M/y"),
      SourceColumn(header: "Value", path: "v"),
    ], interval: interval, most: most);

void main() {
  // The shape football-data.org actually answers with.
  Map<String, dynamic> standings() => {
        "standings": [
          {
            "type": "TOTAL",
            "table": [
              {
                "position": 1,
                "team": {"shortName": "Man City", "crest": "https://x/mc.png"},
                "playedGames": 2,
                "won": 2,
                "draw": 0,
                "lost": 0,
                "goalsFor": 6,
                "goalsAgainst": 2,
                "goalDifference": 4,
                "points": 6,
              },
              {
                "position": 2,
                "team": {"shortName": "Arsenal", "crest": "https://x/ar.png"},
                "playedGames": 2,
                "won": 2,
                "draw": 0,
                "lost": 0,
                "goalsFor": 4,
                "goalsAgainst": 0,
                "goalDifference": 4,
                "points": 6,
              },
            ],
          },
          {"type": "HOME", "table": []},
        ],
      };

  group("the mapping", () {
    test("a preset turns the answer into a league table", () {
      var source = footballData.applyTo(const DataSource(), "PL");
      var rows = rowsFromJson(standings(), source);

      // Pos and Badge are named -- the mapping and the order refer to them by
      // name -- and hidden on the canvas. See TableElement.hiddenHeaders.
      expect(rows.first, [
        "Pos",
        "Badge",
        "Team",
        "Played",
        "Won",
        "Drawn",
        "Lost",
        "For",
        "Against",
        "GD",
        "Points",
        "Custom form"
      ]);
      expect(rows[1][2], "Man City");
      expect(rows[1][10], "6", reason: "points");
      // No form in this sample, so the guide is all dashes -- padded rather
      // than empty, so the column lines up whatever a club has played.
      expect(rows[1].last, "— — — — — | —");
      expect(rows[2][2], "Arsenal");
      expect(rows.length, 3, reason: "the header and two teams");
    });

    test("whole numbers do not arrive as 6.0", () {
      // A points column reading 6.0 all the way down is a table nobody keeps.
      var source = footballData.applyTo(const DataSource(), "PL");
      var rows = rowsFromJson(standings(), source);
      for (var cell in rows[1].skip(3)) {
        expect(cell, isNot(contains(".")));
      }
    });

    test("it takes the first standings, not the empty home one", () {
      var source = footballData.applyTo(const DataSource(), "PL");
      expect(source.rowsPath, "standings.0.table");
      expect(rowsFromJson(standings(), source).length, 3);
    });

    test("a missing field is a blank cell, not a broken table", () {
      var json = standings();
      (json["standings"][0]["table"][1]["team"] as Map).remove("shortName");
      var rows =
          rowsFromJson(json, footballData.applyTo(const DataSource(), "PL"));
      expect(rows[2][2], "");
      expect(rows[2][10], "6", reason: "the rest of the row still arrived");
    });

    test("a path that leads nowhere gives no rows at all", () {
      // Refused rather than half a table: replacing good rows with rubbish is
      // worse than replacing nothing.
      var source = const DataSource(
          kind: DataKind.file,
          path: "x",
          rowsPath: "nothing.here",
          columns: [SourceColumn(header: "A", path: "a")]);
      expect(rowsFromJson(standings(), source), isEmpty);
    });

    test("a plain list of records needs no path", () {
      var source = const DataSource(kind: DataKind.file, path: "x", columns: [
        SourceColumn(header: "Name", path: "name"),
        SourceColumn(header: "Score", path: "score"),
      ]);
      var rows = rowsFromJson([
        {"name": "Hull", "score": 3},
      ], source);
      expect(rows, [
        ["Name", "Score"],
        ["Hull", "3"],
      ]);
    });

    test("a path walks lists as well as maps", () {
      expect(
          valueAtPath({
            "a": [
              {"b": 7}
            ]
          }, "a.0.b"),
          7);
      expect(valueAtPath({"a": []}, "a.3.b"), isNull);
      expect(valueAtPath({"a": 1}, "a.b"), isNull);
    });
  });

  group("the rows saying what to ask for", () {
    // The coin comparison offers three fixed baskets, and what somebody wants
    // is their own coins. Turned on, a refresh reads the match column and
    // asks for those -- so adding a row is how a coin is added and deleting
    // one is how it goes, which is the same gesture as editing any table.

    test("a cell becomes something an address can ask for", () {
      expect(asRowKey("Decred"), "decred");
      expect(asRowKey("  Bitcoin  "), "bitcoin");
      expect(asRowKey("Bitcoin Cash"), "bitcoin-cash");
      expect(asRowKey("Avalanche"), "avalanche");
      // Punctuation goes, and nothing is left dangling on the end.
      expect(asRowKey("USD Coin (USDC)"), "usd-coin-usdc");
      // Nothing left hanging off the end: the pattern that took trailing
      // dashes off asked for a dash and a dollar sign, so it never did.
      expect(asRowKey("Hull City."), "hull-city");
      expect(asRowKey("Rangers - "), "rangers");
      expect(asRowKey(""), "");
      expect(asRowKey("   "), "");
    });

    test("and the preset builds an address out of them", () {
      var wanted = ["Decred", "Solana", "Monero"].map(asRowKey).join(",");
      var address = coinGeckoMarkets.address(wanted);
      expect(address, contains("ids=decred,solana,monero"));
    });

    test("only where the choice is a list of rows", () {
      // A competition is one thing and a chain's series is one thing: there
      // is no list in the table to read either off.
      expect(coinGeckoMarkets.choiceFromRows, isTrue);
      expect(footballData.choiceFromRows, isFalse);
    });

    test("and a source remembers that it is the rows that decide", () {
      var source = coinGeckoMarkets
          .applyTo(const DataSource(), coinGeckoMarkets.choices.first.$1)
          .copyWith(fromRows: true);
      expect(DataSource.fromJson(source.toJson()).fromRows, isTrue);
      // Off by default, so every document saved until now opens as it was.
      expect(const DataSource().fromRows, isFalse);
      expect(const DataSource().toJson().containsKey("fromRows"), isFalse);
    });
  });

  group("a row the source did not send", () {
    // Kept, not cut out. It is almost always a name spelled some other way --
    // BNB is filed as binancecoin -- and the row is where somebody would go
    // to correct it. Deleted by the refresh, the typing goes with it and
    // there is nothing left to fix: the way to add a coin becomes the way to
    // lose one.
    test("is the one that was asked for and did not come back", () {
      var came = [
        ["Coin", "Price"],
        ["Decred", "18.4"],
        ["Bitcoin", "67000"],
      ];
      expect(rowsMissingFrom(const ["decred", "bitcoin", "blahcoin"], came, 0),
          ["blahcoin"]);
      expect(rowsMissingFrom(const ["decred", "bitcoin"], came, 0), isEmpty);
    });

    test("and is matched the same loose way it was asked for", () {
      // Asked for as bitcoin-cash and sent back as "Bitcoin Cash", which is
      // the same coin: the key is what both are put through.
      var came = [
        ["Coin"],
        ["Bitcoin Cash"],
      ];
      expect(rowsMissingFrom(const ["bitcoin-cash"], came, 0), isEmpty);
    });

    test("nothing is missing where nothing was asked for by name", () {
      // Every source but the ones whose rows say what to fetch: there is no
      // list of names to check against.
      expect(
          rowsMissingFrom(const [], const [
            ["Coin"]
          ], 0),
          isEmpty);
    });

    test("and the match column is the one the source uses", () {
      var came = [
        ["Pos", "Coin"],
        ["1", "Decred"],
      ];
      expect(rowsMissingFrom(const ["decred"], came, 1), isEmpty);
      expect(rowsMissingFrom(const ["decred"], came, 0), ["decred"],
          reason: "looking in the wrong column finds nothing, as it should");
    });
  });

  group("the names a source knows", () {
    // Offered as somebody types a row, so connecting to a source is not a
    // guessing game about spelling. Not every name there is -- CoinGecko has
    // thousands, and a list of thousands is a worse way to find one than
    // typing it -- so anything off the list can still be typed.
    test("a preset with rows for choices carries them", () {
      expect(coinGeckoMarkets.rowNames, isNotEmpty);
      expect(coinGeckoMarkets.rowNames, contains("Decred"));
      expect(coinGeckoMarkets.rowNames, contains("Bitcoin Cash"));
    });

    test("and every one of them is a name the refresh can ask for", () {
      // The row holds the name somebody reads; the address wants the
      // identifier the source files it under. Checking only that the name
      // keys to *something* was not enough: XRP keyed to xrp, which
      // CoinGecko has never heard of -- it files that coin as ripple. So
      // every suggested name must map to an id the source actually has.
      // Two names keying to one id would ask for one coin twice and the
      // other never.
      var asked = <String, String>{};
      for (var name in coinGeckoMarkets.rowNames) {
        var id = coinGeckoMarkets.idFor(name);
        expect(id, isNotEmpty, reason: name);
        expect(asked[id], isNull,
            reason: "$name would be asked for as \"$id\", as ${asked[id]} is");
        asked[id] = name;
      }
    });

    test("and the built-in list is only what is offered before asking", () {
      // It is short and it was written by hand, so it is both incomplete and
      // occasionally wrong -- Firo is filed under the name it had before it
      // was Firo. The source's own list replaces it; see CanvasRowNames.
      expect(coinGeckoMarkets.namesAddress, isNotEmpty,
          reason: "there is somewhere to ask");
      expect(coinGeckoMarkets.idFor("Firo"), "zcoin");
      expect(coinGeckoMarkets.idFor("Horizen"), "zencash");
    });

    test("the awkward ones are asked for by their identifier", () {
      // The whole reason the mapping exists. Typed by hand these come back
      // empty; chosen from the list they are asked for correctly.
      expect(coinGeckoMarkets.idFor("XRP"), "ripple");
      expect(coinGeckoMarkets.idFor("BNB"), "binancecoin");
      expect(coinGeckoMarkets.idFor("Avalanche"), "avalanche-2");
      // And the many that need no mapping are still just their name.
      expect(coinGeckoMarkets.idFor("Decred"), "decred");
      expect(coinGeckoMarkets.idFor("DigiByte"), "digibyte");
      expect(coinGeckoMarkets.idFor("Bitcoin Cash"), "bitcoin-cash");
      // Anything off the list is taken as typed, which is what lets somebody
      // ask for a coin the list has never heard of.
      expect(coinGeckoMarkets.idFor("Something Else"), "something-else");
    });

    test("a row that came back is matched through the same mapping", () {
      // Asked for as ripple and sent back as "XRP": without the mapping on
      // both sides it would look like the coin never arrived, and be
      // reported missing beside a row that is plainly there.
      var came = [
        ["Coin"],
        ["XRP"],
      ];
      expect(
          rowsMissingFrom(const ["ripple"], came, 0,
              idOf: coinGeckoMarkets.idFor),
          isEmpty);
      expect(rowsMissingFrom(const ["ripple"], came, 0), ["ripple"],
          reason: "and without it, it looks missing");
    });

    test("a source with no list of rows offers none", () {
      // A competition is one thing, not a list of rows, so there is nothing
      // to suggest while typing one.
      expect(footballData.rowNames, isEmpty);
      expect(coinGeckoPrice.rowNames, isEmpty);
    });
  });

  group("reading a file", () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp("canvas_data_test");
      // Read only once allowed, as the picker allows one (see dataFiles).
      SharedPreferences.setMockInitialValues({});
    });
    tearDown(() => dir.delete(recursive: true));

    test("a file becomes rows, with no connection made", () async {
      var file = File("${dir.path}/table.json");
      await file.writeAsString(jsonEncode(standings()));
      await dataFiles.allow(file.path);

      var source = footballData
          .applyTo(const DataSource(), "PL")
          .copyWith(kind: DataKind.file, path: file.path);
      // allowFetching stays false throughout: a file must never need it.
      var result = await loadData(source);
      expect(result.worked, isTrue, reason: result.problem);
      expect(result.rows!.length, 3);
    });

    test("a missing file says so", () async {
      await dataFiles.allow("/nowhere/at/all.json");
      var result = await loadData(const DataSource(
          kind: DataKind.file,
          path: "/nowhere/at/all.json",
          columns: [SourceColumn(header: "A", path: "a")]));
      expect(result.worked, isFalse);
      expect(result.problem, contains("no file"));
    });

    test("a folder, or anything but a file, is not read", () async {
      await dataFiles.allow(dir.path);
      var result = await loadData(DataSource(
          kind: DataKind.file,
          path: dir.path,
          columns: const [SourceColumn(header: "A", path: "a")]));
      expect(result.problem, contains("not a file"));
    });

    // Whoever asks: a path that came inside a canvas reads nothing until it
    // is allowed.
    test("a file not allowed is not read, by anything", () async {
      var file = File("${dir.path}/secret.json")..writeAsStringSync("[]");
      var result =
          await loadJson(DataSource(kind: DataKind.file, path: file.path));
      expect(result.worked, isFalse);
      expect(result.problem, contains("not been allowed"));
    });

    test("only hosts named here, or agreed to, are fetched from", () async {
      SharedPreferences.setMockInitialValues({});
      expect(await dataHosts.allowed("https://evil.example/x.json"), isFalse);
      await dataHosts.allow("https://api.football-data.org/v4/competitions");
      expect(await dataHosts.allowed("https://API.football-data.org/other"),
          isTrue,
          reason: "by host, whatever the path");
      expect(await dataHosts.allowed("https://football-data.org.evil.example/"),
          isFalse);
      expect(await dataHosts.allowed("not an address"), isFalse);
      // A second agreed to, the first still kept (files are kept alike).
      await dataHosts.allow("https://api.coingecko.com/api/v3");
      expect(await dataHosts.allowed("https://api.coingecko.com/x"), isTrue);
      expect(await dataHosts.allowed("https://api.football-data.org/"), isTrue);
    });

    // Past a megabyte an answer is decoded off the UI thread (a 10 MB one
    // stood the app still for about 100 ms): it arrives whole all the same.
    // Not timed here, as a loaded machine would make that guess at random.
    test("a file past a megabyte is decoded apart, and arrives whole",
        () async {
      var file = File("${dir.path}/large.json");
      await file.writeAsString(jsonEncode([
        for (var i = 0; i < 24000; i++)
          {"club": "Club $i", "pts": i, "form": "WDL"}
      ]));
      expect(await file.length(), greaterThan(1 << 20));
      await dataFiles.allow(file.path);
      var result =
          await loadJson(DataSource(kind: DataKind.file, path: file.path));
      expect((result.json as List).length, 24000);
      expect((result.json as List).last,
          {"club": "Club 23999", "pts": 23999, "form": "WDL"});
    });

    test("a file that is not JSON says that instead", () async {
      var file = File("${dir.path}/notjson.json");
      await file.writeAsString("Hull City, 6 points");
      await dataFiles.allow(file.path);
      var result = await loadData(DataSource(
          kind: DataKind.file,
          path: file.path,
          columns: const [SourceColumn(header: "A", path: "a")]));
      expect(result.worked, isFalse);
      expect(result.problem, contains("not JSON"));
    });
  });

  group("what stops a fetch", () {
    var source = footballData.applyTo(const DataSource(), "PL");

    test("it is off unless it has been turned on", () async {
      var result = await loadData(source);
      expect(result.worked, isFalse);
      expect(result.problem, contains("switched off"));
    });

    test("a configured proxy refuses it rather than going round it", () async {
      // The one that matters. Somebody who has pointed this app at Tor has
      // said how they want it to reach the network; a request from the canvas
      // would not go that way, so it is not made.
      var result = await loadData(source, allowFetching: true, proxied: true);
      expect(result.worked, isFalse);
      expect(result.problem, contains("proxy"));
    });

    test("pictures are not collected either", () async {
      // Collecting crests is a request each, so it is behind the same switch.
      var rows = [
        ["", "Team"],
        ["https://x/mc.png", "Man City"],
      ];
      expect(
          await collectPictures(
              rows,
              const DataSource(columns: [
                SourceColumn(picture: true),
                SourceColumn(header: "Team"),
              ])),
          rows);
    });
  });

  test("a key is never written into the document", () {
    // A canvas is a thing people send each other. The address and the mapping
    // travel with it; the key is the user's and stays on their machine.
    var sheet = DataSheet(
        id: "s",
        name: "S",
        cells: const [
          ["a"]
        ],
        source: footballData.applyTo(const DataSource(), "ELC"));
    var element = TableElement(const ElementBase(id: "t"),
        rows: const [
          ["a"]
        ],
        sheet: SheetLink("s", sheet.used));
    var encoded = CanvasDocument(sheets: [sheet], elements: [element]).encode();
    expect(encoded, contains("football-data.org"));
    expect(encoded.toLowerCase(), isNot(contains("x-auth-token")));
    expect(encoded.toLowerCase(), isNot(contains("\"key\"")));

    var back = CanvasDocument.decode(encoded)!.sheets.single.source;
    expect(back.host, "api.football-data.org");
    expect(back.columns.length, footballData.columns.length);
  });

  test("a source matched by position saves as it always has", () {
    // A file has always left "match" out for by position, and an older one
    // may say it as -1: both read as by position (null) and are written
    // again without it; a column reads and writes as itself.
    var old =
        DataSource.fromJson({"kind": "file", "where": "a.json", "match": -1});
    expect(old.matchColumn, isNull, reason: "an older file's -1");
    expect(old.toJson().containsKey("match"), isFalse);
    expect(DataSource.fromJson({"kind": "file", "where": "a.json"}).matchColumn,
        isNull);
    var set =
        DataSource.fromJson({"kind": "file", "where": "a.json", "match": 2});
    expect(set.matchColumn, 2);
    expect(set.toJson()["match"], 2);
    expect(DataSource.fromJson(set.toJson()).matchColumn, 2);
    expect(set.copyWith(matchColumn: null).matchColumn, isNull,
        reason: "copyWith lets it go");
    expect(set.copyWith(most: 3).matchColumn, 2, reason: "and keeps it");
  });

  group("keeping your own columns", () {
    // A table whose numbers come from an API and whose badges were chosen by
    // hand. Without this a refresh is all or nothing: stale numbers, or the
    // hand-made column wiped twice a week.
    var source = const DataSource(
      kind: DataKind.file,
      path: "x",
      matchColumn: 1,
      columns: [
        SourceColumn(header: "Pos", path: "position"),
        SourceColumn(header: "Team", path: "team"),
        SourceColumn(header: "Badge", path: "crest", picture: true, keep: true),
        SourceColumn(header: "Points", path: "points"),
      ],
    );

    List<List<String>> before() => [
          ["Pos", "Team", "Badge", "Points"],
          ["1", "Hull City", "img:mine-hull", "6"],
          ["2", "Arsenal", "img:mine-arsenal", "4"],
        ];

    test("a kept column survives the refresh", () {
      var after = [
        ["Pos", "Team", "Badge", "Points"],
        ["1", "Hull City", "", "9"],
        ["2", "Arsenal", "", "7"],
      ];
      var merged = keepColumns(before(), after, source);
      expect(merged[1][2], "img:mine-hull");
      expect(merged[1][3], "9", reason: "the numbers still came through");
    });

    test("a badge follows its team up the table", () {
      // The one that matters. Arsenal has climbed above Hull; kept by row
      // number, Arsenal would be wearing Hull's badge.
      var after = [
        ["Pos", "Team", "Badge", "Points"],
        ["1", "Arsenal", "", "9"],
        ["2", "Hull City", "", "7"],
      ];
      var merged = keepColumns(before(), after, source);
      expect(merged[1][1], "Arsenal");
      expect(merged[1][2], "img:mine-arsenal");
      expect(merged[2][2], "img:mine-hull");
    });

    test("a club that was not there before gets nothing, not somebody else's",
        () {
      var after = [
        ["Pos", "Team", "Badge", "Points"],
        ["1", "Leeds", "", "9"],
      ];
      expect(keepColumns(before(), after, source)[1][2], "");
    });

    test("matching by position is still available for a fixed list", () {
      var byPosition = source.copyWith(matchColumn: null);
      var after = [
        ["Pos", "Team", "Badge", "Points"],
        ["1", "Arsenal", "", "9"],
      ];
      expect(keepColumns(before(), after, byPosition)[1][2], "img:mine-hull",
          reason: "the first row keeps the first row's picture");
    });

    test("nothing marked keep leaves the new rows exactly as they came", () {
      var plain = source.copyWith(columns: [
        for (var c in source.columns) c.copyWith(keep: false),
      ]);
      var after = [
        ["Pos", "Team", "Badge", "Points"],
        ["1", "Hull City", "", "9"],
      ];
      expect(identical(keepColumns(before(), after, plain), after), isTrue);
    });
  });

  test("a hidden heading keeps its name and is not drawn", () {
    // A column of badges needs a name for the mapping and the order to refer
    // to, and wants nothing written over the badges.
    var table = TableElement(
      const ElementBase(id: "t"),
      headerRow: true,
      rows: const [
        ["Pos", "Badge", "Team"],
        ["1", "img:x", "Hull City"],
      ],
      hiddenHeaders: const [1],
    );

    expect(table.header[1], "Badge", reason: "the name is still there");
    expect(table.shows(0, 1), isFalse, reason: "and is not drawn");
    expect(table.shows(0, 2), isTrue);
    expect(table.shows(1, 1), isTrue,
        reason: "only the header is hidden, not the column");

    var back =
        CanvasDocument.decode(CanvasDocument(elements: [table]).encode())!
            .elements
            .first;
    expect((back as TableElement).hiddenHeaders, [1]);
  });

  test("the football preset names its badge column and hides it", () {
    expect(footballData.hiddenHeaders, [0, 1]);
    expect(footballData.columns[1].header, "Badge");
    expect(footballData.columns[1].keep, isTrue,
        reason: "badges chosen by hand survive a refresh");
    expect(footballData.matchColumn, 2);
    expect(footballData.columns[footballData.matchColumn!].header, "Team",
        reason: "rows are matched by the club, not by their position");
  });

  group("what a refresh must not break", () {
    // A table somebody has set up: their own column names, their own rules
    // written against those names, their own badges.
    List<List<String>> mine() => [
          ["Pos", "Crest", "Club", "Points"],
          ["1", "img:mine-hull", "Hull City", "6"],
          ["2", "img:mine-arsenal", "Arsenal", "4"],
        ];

    var source = const DataSource(
      kind: DataKind.file,
      path: "x",
      matchColumn: 2,
      columns: [
        SourceColumn(header: "Position", path: "position"),
        SourceColumn(header: "Badge", path: "crest", picture: true, keep: true),
        SourceColumn(header: "Team", path: "team"),
        SourceColumn(header: "Pts", path: "points"),
      ],
    );

    test("the reader's column names survive it", () {
      // Rules pick their cells out by column name, so a refresh that renamed
      // the headers switched every rule off -- the crest column's padding
      // among them. The reader named these columns; the source did not.
      var arrived = [
        ["Position", "Badge", "Team", "Pts"],
        ["1", "", "Hull City", "9"],
      ];
      var merged = keepHeaders(mine(), arrived);
      expect(merged.first, ["Pos", "Crest", "Club", "Points"]);
      expect(merged[1][3], "9", reason: "the numbers still arrived");
    });

    test("a column the table did not have takes the source's name", () {
      var arrived = [
        ["Position", "Badge", "Team", "Pts", "Form"],
        ["1", "", "Hull City", "9", "WWD"],
      ];
      expect(keepHeaders(mine(), arrived).first.last, "Form");
    });

    test("names and badges both survive together", () {
      // The two merges run one after the other on a refresh, and neither may
      // undo the other.
      var arrived = [
        ["Position", "Badge", "Team", "Pts"],
        ["1", "", "Arsenal", "9"],
        ["2", "", "Hull City", "7"],
      ];
      var merged = keepColumns(mine(), arrived, source);
      merged = keepHeaders(mine(), merged);
      expect(merged.first, ["Pos", "Crest", "Club", "Points"]);
      expect(merged[1][1], "img:mine-arsenal",
          reason: "Arsenal has climbed and brought its badge");
      expect(merged[2][1], "img:mine-hull");
    });
  });

  group("a form guide", () {
    // football-data.org sends "D,W,W,W,W" -- oldest first, and fewer than
    // five early in a season. As a cell that reads "D,W,W,W,W", which is not
    // what anybody wants to look at.
    const column =
        SourceColumn(header: "Form", path: "form", spread: 5, divider: "|");

    List<List<String>> rowsFor(String form) => rowsFromJson([
          {"form": form},
        ], const DataSource(kind: DataKind.file, path: "x", columns: [column]));

    test("five results are laid out with the last marked off", () {
      expect(rowsFor("D,W,W,W,W")[1].single, "D W W W | W");
    });

    test("a short season is padded on the left", () {
      // So the most recent game is in the same place in every row whatever a
      // club has played, which is the whole reason the column lines up.
      expect(rowsFor("W,L")[1].single, "— — — W | L");
      expect(rowsFor("")[1].single, "— — — — | —");
    });

    test("more than five keeps the newest", () {
      expect(rowsFor("L,L,W,D,W,W")[1].single, "L W D W | W");
    });

    test("without a spread the value is left exactly as it came", () {
      var plain = rowsFromJson(
          [
            {"form": "D,W,W"},
          ],
          const DataSource(kind: DataKind.file, path: "x", columns: [
            SourceColumn(header: "Form", path: "form"),
          ]));
      expect(plain[1].single, "D,W,W");
    });

    test("the preset asks for one, and knows what else the API sends", () {
      expect(footballData.columns.last.path, "form");
      expect(footballData.columns.last.spread, 6);
      expect(footballData.columns.last.divider, "|");

      // Every field a standings record carries, so the mapping is a list
      // before anything has been fetched. Taken from the published response.
      for (var field in ["form", "team.tla", "team.name", "goalDifference"]) {
        expect(footballData.fields, contains(field), reason: field);
      }
      for (var column in footballData.columns) {
        expect(footballData.fields, contains(column.path),
            reason: "the preset maps ${column.path}");
      }
    });
  });

  group("the picture cache", () {
    // The store is content-addressed, so a crest fetched twice is one file --
    // but it is also two requests, and a league table is twenty crests that
    // have not changed since last week. On a rate-limited free tier that is
    // most of the allowance spent on pictures nobody needed.
    late Directory root;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      root = await Directory.systemTemp.createTemp("canvas_picture_cache");
      CanvasStorage.rootOverride = root.path;
    });

    tearDown(() async {
      CanvasStorage.rootOverride = null;
      if (await root.exists()) await root.delete(recursive: true);
    });

    test("a remembered crest is not asked for again", () async {
      var id = (await CanvasAssets.save(List.filled(64, 3, growable: false)))!;
      await CanvasPictureCache.remember("https://crests/65.png", id);

      expect(await CanvasPictureCache.known("https://crests/65.png"), id);
      expect(await CanvasPictureCache.known("https://crests/64.png"), isNull,
          reason: "a different crest is a different question");
    });

    test("a swept picture is forgotten rather than handed back", () async {
      // The store drops pictures no canvas refers to. An entry pointing at
      // one of those would hand back an id that draws a grey placeholder,
      // which is worse than fetching again.
      var id = (await CanvasAssets.save(List.filled(64, 7)))!;
      await CanvasPictureCache.remember("https://crests/70.png", id);
      await ageStores();
      await CanvasAssets.sweep(await CanvasStorage.liveAssetIds());

      expect(await CanvasAssets.exists(id), isFalse);
      expect(await CanvasPictureCache.known("https://crests/70.png"), isNull);
    });

    test("the cache holds no bytes, only the name of a file", () async {
      // It is an optimisation and nothing else: everything in it is checked
      // against the store before it is trusted, which is what makes it safe
      // to throw away.
      var id = (await CanvasAssets.save(List.filled(64, 9)))!;
      await CanvasPictureCache.remember("https://crests/1.png", id);
      var prefs = await SharedPreferences.getInstance();
      var saved = [
        for (var key in prefs.getKeys())
          if (key.startsWith("canvasPicture:")) prefs.getString(key),
      ];
      expect(saved, [id]);
    });
  });

  group("a chart's series", () {
    // A switch per mapped column asked the question the wrong way round: the
    // series were numbered somewhere else, and nothing could be drawn that
    // the mapping had not already been given a column for. The list is now
    // the chart's series, and every field the refresh found is on offer
    // against each one.
    const mapped = [
      SourceColumn(header: "Coin", path: "name"),
      SourceColumn(header: "Price (USD)", path: "current_price"),
      SourceColumn(header: "Market cap", path: "market_cap"),
    ];

    test("offers every field, not only the columns already mapped", () {
      var spare = spareFields(mapped,
          const ["name", "current_price", "market_cap", "ath", "total_volume"]);
      expect(spare, ["ath", "total_volume"],
          reason: "the ones with no column yet, in the order they are shown");
    });

    test("and numbers them past the end of the mapping", () {
      // Which is what says both "this field" and "the column it will become",
      // so one dropdown can offer both without two kinds of value in it.
      var spare = spareFields(mapped, const ["ath", "total_volume"]);
      expect(mapped.length + spare.indexOf("total_volume"), 4);
    });

    test("the whole of what the source carries, before any refresh", () {
      // The preset says what a record holds, so the list is everything the
      // endpoint has rather than the handful mapped as columns -- and it is
      // there the moment the preset is chosen, with nothing fetched yet.
      var mappedPaths = [for (var c in coinGeckoMarkets.columns) c.path];
      expect(mappedPaths.length, lessThan(coinGeckoMarkets.fields.length));
      for (var path in mappedPaths) {
        expect(coinGeckoMarkets.fields, contains(path),
            reason: "every mapped column is one of the known fields");
      }
      // The figures somebody actually asks a comparison for.
      for (var field in [
        "ath",
        "atl",
        "max_supply",
        "fully_diluted_valuation",
        "market_cap_change_percentage_24h",
      ]) {
        expect(coinGeckoMarkets.fields, contains(field));
      }
      expect(spareFields(coinGeckoMarkets.columns, coinGeckoMarkets.fields),
          contains("ath"),
          reason: "and the unmapped ones are what a series can be pointed at");
    });

    test("a field already mapped is not offered twice", () {
      expect(spareFields(mapped, const ["current_price"]), isEmpty);
      // Matched on the path rather than the header, since a column can be
      // renamed and still be the same field.
      expect(
          spareFields(const [SourceColumn(header: "Anything", path: "ath")],
              const ["ath"]),
          isEmpty);
    });
  });

  group("which fields the mapping offers", () {
    // Reported: a column mapped to the form guide was marked "not in the
    // data". The key is in every record football-data.org sends; its value is
    // null until a club has played, and a null field was being left out of
    // the list altogether.
    Future<DataResult> read(Map<String, dynamic> record) async {
      var dir = await Directory.systemTemp.createTemp("canvas_fields_test");
      addTearDown(() => dir.delete(recursive: true));
      var file = File("${dir.path}/one.json");
      await file.writeAsString(jsonEncode([record]));
      SharedPreferences.setMockInitialValues({});
      await dataFiles.allow(file.path);
      return loadData(DataSource(
          kind: DataKind.file,
          path: file.path,
          columns: const [SourceColumn(header: "A", path: "position")]));
    }

    test("a field that is there but empty is still a field", () async {
      var result = await read({"position": 1, "form": null});
      expect(result.worked, isTrue, reason: result.problem);
      expect(result.fields, contains("form"),
          reason: "the key is there; it is empty, which is a different thing");
    });

    test("an empty list is a field rather than nothing", () async {
      var result = await read({"position": 1, "matches": []});
      expect(result.fields, contains("matches"));
    });

    test("nested fields still come back by their full path", () async {
      var result = await read({
        "position": 1,
        "team": {"shortName": "Hull City", "crest": null},
      });
      expect(result.fields, contains("team.shortName"));
      expect(result.fields, contains("team.crest"),
          reason: "a club with no badge on file has not lost the field");
    });

    test("a null form still lays out as a padded guide", () async {
      // The other half of the same report: the column has to keep working,
      // not just stay in the list.
      var rows = rowsFromJson(
          [
            {"form": null},
          ],
          const DataSource(kind: DataKind.file, path: "x", columns: [
            SourceColumn(header: "Form", path: "form", spread: 5, divider: "|"),
          ]));
      expect(rows[1].single, "— — — — | —");
    });
  });

  group("a custom field", () {
    // A column that builds its cell instead of taking one. Substitution and
    // nothing else: a column that needs arithmetic is a column that wants the
    // figures in it and a rule on the table to say how they look.
    List<List<String>> rowsWith(String template) => rowsFromJson(
            [
              {
                "position": 1,
                "points": 6,
                "goalsFor": 6,
                "goalsAgainst": 2,
                "team": {"tla": "MCI", "shortName": "Man City"},
              },
            ],
            DataSource(kind: DataKind.file, path: "x", columns: [
              SourceColumn(header: "Custom", template: template),
            ]));

    test("a field in braces is replaced by what is there", () {
      expect(rowsWith("{team.tla} ({points})")[1].single, "MCI (6)");
    });

    test("everything outside the braces is written as it stands", () {
      // Which is how a column gets a dash, a unit or a word.
      expect(rowsWith("{goalsFor}–{goalsAgainst}")[1].single, "6–2");
      expect(rowsWith("Played {position} — {points} pts")[1].single,
          "Played 1 — 6 pts");
    });

    test("a path that leads nowhere is empty, not braces", () {
      // A cell reading "{team.nickname}" tells whoever reads it nothing they can
      // act on; the field list beside the box is where a typo is caught.
      expect(rowsWith("{team.nickname}")[1].single, "");
      expect(rowsWith("[{nothing}]")[1].single, "[]");
    });

    test("a template wins over a path, so the two cannot disagree", () {
      var rows = rowsFromJson(
          [
            {"a": "from the path", "b": "from the template"},
          ],
          const DataSource(kind: DataKind.file, path: "x", columns: [
            SourceColumn(header: "C", path: "a", template: "{b}"),
          ]));
      expect(rows[1].single, "from the template");
    });
  });

  group("the form guide grows a game at a time", () {
    // Six slots, the newest always in the last one, so a column of these
    // lines up down the table whatever each club has played.
    String guide(String form) => spreadValue(form,
        const SourceColumn(header: "Custom form", spread: 6, divider: "|"));

    test("it starts empty and fills from the right", () {
      expect(guide(""), "— — — — — | —");
      expect(guide("W"), "— — — — — | W");
      expect(guide("W,L"), "— — — — W | L");
      expect(guide("W,L,D"), "— — — W L | D");
    });

    test("a full guide is six games", () {
      expect(guide("W,L,D,W,W,L"), "W L D W W | L");
    });

    test("a seventh game pushes the oldest out", () {
      expect(guide("D,W,L,D,W,W,L"), "W L D W W | L");
    });

    test("the preset asks for six of them", () {
      expect(footballData.columns.last.header, "Custom form");
      expect(footballData.columns.last.spread, 6);
      expect(footballData.columns.last.divider, "|");
    });
  });

  // A received date of any size: a cell left as the source sent it rather
  // than a refresh that throws.
  var name = "a date far past the calendar is read without throwing";
  test(name, () {
    const when = DataSource(
        columns: [SourceColumn(header: "When", path: "t", date: "yyyy")]);
    for (var t in <Object>[1e20, "1e20", -1e20]) {
      expect(
          () => rowsFromJson([
                {"t": t}
              ], when),
          returnsNormally,
          reason: "$t");
    }
  }, skip: _failingYet[name]);

  // What dcrdata's series are read from is offered as Available: every
  // series' field, so a column can be pointed at any of them.
  test("dcrdata offers the field of every series it charts", () {
    for (var (name, _) in dcrdataChart.choices) {
      var field = dcrdataChart.columnsFor!(name).last.path;
      expect(dcrdataChart.fields, contains(field), reason: name);
    }
  });

  // A coin listed under two ids is offered twice, and asked for under
  // whichever comes first: a name and the same name with "Network" or
  // "Token" after it are one coin.
  name = "the coins offered name each coin once";
  test(name, () {
    String coin(String name) =>
        name.toLowerCase().replaceAll(RegExp(r" (network|token)$"), "").trim();
    var seen = <String, String>{};
    var twice = <String>[];
    for (var name in coinGeckoMarkets.rowNames) {
      var id = coinGeckoMarkets.idFor(name);
      if (seen[coin(name)] case var other?) twice.add("$other and $id");
      seen[coin(name)] = id;
    }
    expect(twice, isEmpty);
  }, skip: _failingYet[name]);

  test("a source's rows are held to a sheet's cells", () {
    const one = DataSource(columns: [SourceColumn(header: "N", path: "n")]);
    var rows = rowsFromJson(List.filled(2100000, {"n": 1}), one);
    expect(rows.length, lessThanOrEqualTo(2000000));
  });

  // Each picture a response names is a request, one after another, to a
  // host the response chose: a refresh asks for a few hundred at most.
  test("pictures are asked for at no more than 200 addresses a refresh",
      () async {
    SharedPreferences.setMockInitialValues({});
    var say = debugPrint;
    debugPrint = (_, {wrapWidth}) {};
    addTearDown(() => debugPrint = say);
    // A widget test earlier in a bundle leaves flutter_test's stand-in
    // network, which answers without connecting: this one wants the real.
    var overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = overrides);
    var server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    var asked = 0;
    server.listen((socket) {
      asked++;
      socket.destroy();
    });
    var rows = [
      ["Crest"],
      for (var i = 0; i < 250; i++) ["https://127.0.0.1:${server.port}/$i.png"],
    ];
    var out = await collectPictures(
        rows, const DataSource(columns: [SourceColumn(picture: true)]),
        allowFetching: true);
    expect(asked, inInclusiveRange(1, 200));
    expect(out.last, rows.last, reason: "past them, the address stays");
  });

  group("a source kept on an element moves onto a sheet as the file opens", () {
    // A table or a chart once kept a source of its own beside its sheet's.
    // A file saved then opens with the source on a sheet the element views,
    // showing what it showed, and is saved again without the element's.

    /// ownSource is a source as an element saved it, every field
    /// DataSource.toJson wrote set away from its default.
    Map<String, dynamic> ownSource([String where = "https://example.org/a"]) =>
        {
          "kind": "url",
          "where": where,
          "rows": "standings.0.table",
          "cols": [
            {"h": "Club", "p": "team.name", "keep": true},
            {"h": "Pts", "p": "points", "div10": 10.5},
            {"h": "Date", "p": "t", "date": "d MMM"},
          ],
          "match": 0,
          "shape": "columns",
          "preset": "football-data.org",
          "at": "2024-08-16T12:30:00.000Z",
          "fromRows": true,
        };

    Map<String, dynamic> withOwn(CanvasElement e, Map<String, dynamic> source,
            [Map<String, dynamic>? map]) =>
        {...e.toJson(), "source": source, if (map != null) "fromSource": map};

    /// withoutOwn is [json] with every element's own source taken out: the
    /// same canvas as it showed, to compare with.
    Object? withoutOwn(Object? json) => switch (json) {
          Map m => {
              for (var MapEntry(:key, :value) in m.entries)
                if (key != "source" || !m.containsKey("kind"))
                  if (key != "fromSource") key: withoutOwn(value),
            },
          List l => [for (var v in l) withoutOwn(v)],
          _ => json,
        };

    CanvasDocument read(Object json) => CanvasDocument.fromJson(
        jsonDecode(jsonEncode(json)) as Map<String, dynamic>);

    DataSheet sheetOf(CanvasDocument doc, CanvasElement e) =>
        doc.sheets.singleWhere((s) => s.id == linkOf(e)!.sheet);

    String shown(CanvasElement e) => switch (e) {
          TableElement t => jsonEncode(t.rows),
          ChartElement c => jsonEncode(c.data.toJson()),
          _ => "",
        };

    /// sameAsShown is that every element of [doc] shows what the same file
    /// read without the elements' sources shows, and saves no source.
    void sameAsShown(CanvasDocument doc, Map<String, dynamic> json) {
      var before = {
        for (var e in read(withoutOwn(json)!).everyElement()) e.id: shown(e)
      };
      for (var e in doc.everyElement()) {
        expect(shown(e), before[e.id], reason: "${e.id} shows what it did");
        expect(e.toJson().keys, isNot(contains("source")),
            reason: "${e.id} saves no source of its own");
        expect(e.toJson().keys, isNot(contains("fromSource")));
      }
    }

    var rows = const [
      ["Club", "Pts", "Date"],
      ["Arsenal", "4.6", "16 Aug"],
      ["Chelsea", "4", "17 Aug"],
    ];

    test("a table's is its sheet's, every field kept", () {
      var table = TableElement(const ElementBase(id: "t"), rows: rows);
      var json = {
        "elements": [withOwn(table, ownSource())]
      };
      var doc = read(json);
      var t = doc.elements.single;
      expect(
          jsonEncode(sheetOf(doc, t).source.toJson()), jsonEncode(ownSource()));
      sameAsShown(doc, json);
    });

    test("a chart's is its sheet's, the columns it drew where it views", () {
      // A chart drew the source's columns as its own mapping said: the
      // dates (the third) along the axis, the points (the second) as its
      // series, the most points and the readings kept. On the sheet, its
      // labels and series are the sheet's columns those arrive in, and the
      // thinning is the source's.
      var chart = ChartElement(const ElementBase(id: "c"),
          data: ChartData.parse("Date\tPts\n16 Aug\t4.6\n17 Aug\t4"));
      var interval =
          const SourceInterval(unit: IntervalUnit.year, month: 2, day: 7);
      var json = {
        "elements": [
          withOwn(chart, ownSource(), {
            "cat": 2,
            "vals": [1],
            "max": 120,
            "interval": interval.toJson(),
          })
        ]
      };
      var doc = read(json);
      var c = doc.elements.single;
      var link = linkOf(c)!;
      var source = sheetOf(doc, c).source;
      String pathAt(int p) => source.columns[link.range.c0 + p].path;
      expect(pathAt(link.labels), "t");
      expect([for (var s in link.series) pathAt(s)], ["points"]);
      expect({for (var col in source.columns) col.path},
          containsAll(["team.name", "points", "t"]),
          reason: "the columns it did not draw are still fetched");
      expect(source.columns[source.matchColumn!].path, "team.name",
          reason: "rows are still matched by the club");
      expect(source.most, 120);
      expect(
          jsonEncode(source.interval.toJson()), jsonEncode(interval.toJson()));
      var rest = {...source.toJson()}
        ..remove("cols")
        ..remove("match")
        ..remove("most")
        ..remove("interval");
      var was = ownSource()
        ..remove("cols")
        ..remove("match");
      expect(jsonEncode(rest), jsonEncode(was));
      sameAsShown(doc, json);
    });

    test("a chart's matching a column it never had matches by position", () {
      var chart = ChartElement(const ElementBase(id: "c"),
          data: ChartData.parse("Date\tPts\n16 Aug\t4.6\n17 Aug\t4"));
      var json = {
        "elements": [
          withOwn(chart, {
            ...ownSource(),
            "match": 9
          }, {
            "cat": 2,
            "vals": [1],
          })
        ]
      };
      var doc = read(json);
      expect(sheetOf(doc, doc.elements.single).source.matchColumn, isNull);
    });

    test("an element's own wins over the sheet it views: it refreshed it", () {
      // Its own source was what each of its refreshes read, so it keeps
      // reading that, on a sheet of its own; the sheet it viewed keeps its
      // own source for whatever else views it.
      var sheet = DataSheet(
          id: "s",
          name: "S",
          cells: rows,
          source: DataSource.fromJson(ownSource("https://example.org/b")));
      var table = TableElement(const ElementBase(id: "t"),
          rows: rows, sheet: SheetLink("s", sheet.used));
      var json = {
        "sheets": [sheet.toJson()],
        "elements": [withOwn(table, ownSource())]
      };
      var doc = read(json);
      var t = doc.elements.single;
      expect(sheetOf(doc, t).source.path, "https://example.org/a");
      expect(doc.sheets.singleWhere((s) => s.id == "s").source.path,
          "https://example.org/b");
      sameAsShown(doc, json);
    });

    test("two views of one sheet share it, unless their sources differ", () {
      var sheet = DataSheet(id: "s", name: "S", cells: rows);
      TableElement view(String id) => TableElement(ElementBase(id: id),
          rows: rows, sheet: SheetLink("s", sheet.used));
      var same = {
        "sheets": [sheet.toJson()],
        "elements": [
          withOwn(view("a"), ownSource()),
          withOwn(view("b"), ownSource()),
        ]
      };
      var doc = read(same);
      expect(doc.sheets, hasLength(1));
      expect(doc.sheets.single.source.path, "https://example.org/a");
      expect([for (var e in doc.elements) linkOf(e)!.sheet], ["s", "s"]);
      sameAsShown(doc, same);

      var differ = {
        "sheets": [sheet.toJson()],
        "elements": [
          withOwn(view("a"), ownSource()),
          withOwn(view("b"), ownSource("https://example.org/b")),
        ]
      };
      doc = read(differ);
      expect([for (var e in doc.elements) sheetOf(doc, e).source.path],
          ["https://example.org/a", "https://example.org/b"]);
      sameAsShown(doc, differ);
    });

    test("in another scene, on the master and in the Cast alike", () {
      TableElement table(String id) =>
          TableElement(ElementBase(id: id), rows: rows);
      Map<String, dynamic> own(String id) =>
          withOwn(table(id), ownSource("https://example.org/$id"));
      var json = {
        "scenes": [
          {
            "id": "one",
            "elements": [own("here")]
          },
          {
            "id": "two",
            "elements": [own("there")]
          },
        ],
        "master": {
          "id": "master",
          "elements": [own("over")]
        },
        "masterOn": true,
        "cast": [own("member")],
      };
      var doc = read(json);
      var seen = {
        for (var e in doc.everyElement()) e.id: sheetOf(doc, e).source.path
      };
      expect(seen, {
        for (var id in ["here", "there", "over", "member"])
          id: "https://example.org/$id"
      });
      sameAsShown(doc, json);
    });
  });
  _chartSource();
  _readingsOnDates();
}

/// _chartSource is a chart drawing numbers its sheet fetched.
void _chartSource() {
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

/// _readingsOnDates is a chart taking a reading on the dates it was asked
/// for.
void _readingsOnDates() {
  /// daily is a date for every day between two years, which is the shape of
  /// every chain series there is.
  List<DateTime?> daily(DateTime from, DateTime to) {
    var out = <DateTime?>[];
    for (var at = from; !at.isAfter(to); at = at.add(const Duration(days: 1))) {
      out.add(at);
    }
    return out;
  }

  group("where the marks fall", () {
    test("a yearly reading lands on the date it was given", () {
      // The case this was built for: one a year on the seventh of February.
      const interval = SourceInterval(
          unit: IntervalUnit.year, month: DateTime.february, day: 7);
      var marks = interval.marks(DateTime(2020, 5, 1), DateTime(2024, 3, 1));

      expect([
        for (var m in marks) "${m.year}-${m.month}-${m.day}"
      ], [
        "2020-2-7",
        "2021-2-7",
        "2022-2-7",
        "2023-2-7",
        "2024-2-7",
      ]);
    });

    test("and the first one is not inside the series", () {
      // Walked back from the anchor, so a series starting a fortnight after
      // it still has a reading near its beginning rather than losing its
      // first year.
      const interval = SourceInterval(
          unit: IntervalUnit.year, month: DateTime.february, day: 7);
      var marks = interval.marks(DateTime(2020, 2, 21), DateTime(2021, 6, 1));
      expect(marks.first.year, 2020);
      expect(marks.first.month, 2);
    });

    test("every other year is every other year", () {
      // Phased on the anchor's own year rather than on whichever year the
      // data starts in, so the same setting gives the same years whatever
      // range is fetched. The first mark is a step before the series begins
      // -- see below -- and is dropped for want of a row near it.
      const interval =
          SourceInterval(unit: IntervalUnit.year, every: 2, month: 6, day: 1);
      var marks = interval.marks(DateTime(2016, 1, 1), DateTime(2024, 1, 1));
      expect([for (var m in marks) m.year], [2014, 2016, 2018, 2020, 2022]);
      expect(marks.every((m) => m.month == 6 && m.day == 1), isTrue);
    });

    test("an anniversary does not walk through the calendar", () {
      // Stepped through the year number rather than by adding 365 days, which
      // loses a day every fourth year.
      const interval =
          SourceInterval(unit: IntervalUnit.year, month: 3, day: 1);
      var marks = interval.marks(DateTime(2016, 1, 1), DateTime(2030, 1, 1));
      for (var mark in marks) {
        expect([mark.month, mark.day], [3, 1], reason: "$mark");
      }
    });

    test("the 31st of a short month is its last day, not the 1st of the next",
        () {
      const interval = SourceInterval(unit: IntervalUnit.month, day: 31);
      var marks = interval.marks(DateTime(2021, 1, 1), DateTime(2021, 5, 1));
      var february = marks.firstWhere((m) => m.month == 2);
      expect(february.day, 28);
      expect(marks.every((m) => m.day >= 28), isTrue,
          reason: "$marks — none of them should have slipped into the next "
              "month");
    });

    test("a weekly reading lands on the weekday asked for", () {
      const interval =
          SourceInterval(unit: IntervalUnit.week, weekday: DateTime.friday);
      var marks = interval.marks(DateTime(2026, 1, 5), DateTime(2026, 2, 1));
      expect(marks.every((m) => m.weekday == DateTime.friday), isTrue,
          reason: "$marks");
    });

    test("quarters sit on the quarter, not three months from the data", () {
      const interval = SourceInterval(unit: IntervalUnit.quarter, day: 1);
      var marks = interval.marks(DateTime(2024, 2, 14), DateTime(2024, 12, 31));
      expect([for (var m in marks) m.month], [1, 4, 7, 10]);
    });

    test("no unit, no marks", () {
      expect(const SourceInterval().marks(DateTime(2020), DateTime(2024)),
          isEmpty);
      expect(
          const SourceInterval(unit: IntervalUnit.year)
              .marks(DateTime(2024), DateTime(2020)),
          isEmpty,
          reason: "a series that ends before it starts");
    });
  });

  group("which rows stand for them", () {
    test("the row nearest each reading", () {
      var when = daily(DateTime(2020, 1, 1), DateTime(2023, 12, 31));
      var picked = pickAtIntervals(
          when,
          const SourceInterval(
              unit: IntervalUnit.year, month: DateTime.february, day: 7));

      expect(picked.length, 4, reason: "four years in the series");
      for (var i in picked) {
        expect(when[i]!.month, 2);
        expect(when[i]!.day, 7, reason: "the reading is on the day asked for");
      }
    });

    test("nothing is drawn where the data has a gap", () {
      // A chart that draws a point for a year it has no figures for is a
      // chart telling a lie about the gap.
      var when = <DateTime?>[
        DateTime(2020, 2, 7),
        DateTime(2021, 2, 7),
        // Nothing at all for two years.
        DateTime(2024, 2, 7),
      ];
      var picked = pickAtIntervals(
          when,
          const SourceInterval(
              unit: IntervalUnit.year, month: DateTime.february, day: 7));
      expect(picked, [0, 1, 2]);
    });

    test("and no row stands for two readings", () {
      // A series that stops half way through has fewer readings, not the same
      // one over and over.
      var when = daily(DateTime(2020, 1, 1), DateTime(2020, 3, 1));
      var picked = pickAtIntervals(when,
          const SourceInterval(unit: IntervalUnit.year, month: 6, day: 1));
      expect(picked.length, lessThanOrEqualTo(1));
      expect(picked.toSet().length, picked.length);
    });

    test("rows out of date order, or a date given twice, pick the same days",
        () {
      // A file's rows need not be in date order, and a day can appear twice;
      // the first of two equally near rows is the one that stands.
      var when = <DateTime?>[
        DateTime(2021, 2, 9),
        null,
        DateTime(2020, 2, 5),
        DateTime(2021, 2, 5),
        DateTime(2020, 2, 9),
        DateTime(2022, 2, 7),
        DateTime(2022, 2, 7),
      ];
      var picked = pickAtIntervals(
          when,
          const SourceInterval(
              unit: IntervalUnit.year, month: DateTime.february, day: 7));
      expect(picked, [0, 2, 5]);
    });

    test("no interval keeps every row", () {
      var when = daily(DateTime(2020, 1, 1), DateTime(2020, 1, 10));
      expect(pickAtIntervals(when, const SourceInterval()).length, when.length);
    });

    test("rows with no date at all fall back to keeping them", () {
      var picked = pickAtIntervals(
          const [null, null], const SourceInterval(unit: IntervalUnit.year));
      expect(picked, [0, 1]);
    });
  });

  group("through to the chart", () {
    /// A year of daily readings, as the mapping would produce them: the cells
    /// formatted for the eye, and the raw rows with the times still in them.
    (List<List<String>>, List<List<String>>) series() {
      var rows = <List<String>>[
        ["Date", "Supply"]
      ];
      var raw = <List<String>>[
        ["Date", "Supply"]
      ];
      for (var at = DateTime(2020, 1, 1);
          at.isBefore(DateTime(2024, 1, 1));
          at = at.add(const Duration(days: 1))) {
        rows.add(["${at.day}/${at.month}/${at.year}", "${at.year}"]);
        raw.add([at.toIso8601String(), "${at.year}"]);
      }
      return (rows, raw);
    }

    test("one reading a year, on the day asked for", () {
      var (rows, raw) = series();
      var kept = _kept(
          _dated(
              interval: const SourceInterval(
                  unit: IntervalUnit.year, month: DateTime.february, day: 7)),
          rows,
          raw);
      expect([for (var r in kept) r[0]],
          ["7/2/2020", "7/2/2021", "7/2/2022", "7/2/2023"]);
      expect([for (var r in kept) r[1]], ["2020", "2021", "2022", "2023"]);
    });

    test("and it replaces the thinning rather than joining it", () {
      // Two answers to the same question. Both applied, a set of yearly
      // readings would be thinned to every third year and still labelled as
      // though it were yearly.
      var (rows, raw) = series();
      var source = _dated(
          most: 2,
          interval:
              const SourceInterval(unit: IntervalUnit.year, month: 2, day: 7));
      expect(_kept(source, rows, raw).length, 4);
    });

    test("without the dates it thins instead", () {
      // Which is what happens on a canvas opened this morning: the raw rows
      // are this sitting's, so a chart that has not been refreshed falls back
      // rather than drawing nothing.
      var (rows, _) = series();
      var source = _dated(
          most: 12,
          interval:
              const SourceInterval(unit: IntervalUnit.year, month: 2, day: 7));
      expect(_kept(source, rows).length, 12);
    });

    test("dates are read out of the unformatted rows", () {
      // The formatted cell has lost them: "Feb 26" has no day in it, and a
      // two-digit year does not parse back to anything anybody means.
      // Kept to one where it thins, so the first row kept says the dates
      // were read.
      var yearly = _dated(
          most: 1,
          interval:
              const SourceInterval(unit: IntervalUnit.year, month: 2, day: 7));
      const rows = [
        ["Date", "Value"],
        ["Feb 16", "1"],
        ["Feb 26", "2"],
      ];
      List<List<String>> raw(String a, String b) => [
            ["Date", "Value"],
            [a, "1"],
            [b, "2"],
          ];
      expect(_kept(yearly, rows, raw("not a date", "nor this")), [rows.last],
          reason: "no date to read: thinned");
      expect(_kept(yearly, rows, raw("1454889600", "2026-02-07T00:00:00Z")),
          rows.skip(1),
          reason: "seconds and a written date both read");
    });

    test("the source's keeping survives being saved and read back", () {
      var source = _dated(
          most: 120,
          interval: const SourceInterval(
              unit: IntervalUnit.year, every: 2, month: 2, day: 7));
      var back = DataSource.fromJson(source.toJson());
      expect(back.most, 120);
      expect(back.interval.unit, IntervalUnit.year);
      expect(back.interval.every, 2);
      expect(back.interval.month, 2);
      expect(back.interval.day, 7);
      // One saved before readings existed takes every point.
      expect(
          DataSource.fromJson(const {"kind": "url", "where": "x"}).interval.on,
          isFalse);
    });
  });

  group("the raw rows the loader keeps", () {
    test("a date column arrives twice: written out, and as it came", () {
      var source = const DataSource(
        shape: DataShape.columns,
        columns: [
          SourceColumn(header: "Date", path: "t", date: "MMM yy"),
          SourceColumn(header: "Supply", path: "supply", divide: 1e8),
        ],
      );
      var json = {
        "t": [1454889600, 1454976000],
        "supply": [100000000, 200000000],
      };

      var rows = rowsFromJson(json, source);
      var raw = rowsFromJson(json, source, raw: true);

      expect(rows[1][0], isNot(contains("1454")),
          reason: "the cells the reader sees are the formatted ones");
      expect(raw[1][0], "1454889600",
          reason: "and the raw ones still have the time in them");
      // Everything else is untouched: the scaling is not a formatting choice.
      expect(raw[1][1], rows[1][1]);
    });
  });

  group("what a reading is made of", () {
    /// Two years of one transaction a day, so a yearly total is a number
    /// anybody can check: 366 and 365.
    (List<List<String>>, List<List<String>>) perDay() {
      var rows = <List<String>>[
        ["Date", "Transactions"]
      ];
      var raw = <List<String>>[
        ["Date", "Transactions"]
      ];
      for (var at = DateTime(2020, 1, 1);
          at.isBefore(DateTime(2022, 1, 1));
          at = at.add(const Duration(days: 1))) {
        rows.add(["${at.day}/${at.month}/${at.year}", "1"]);
        raw.add([at.toIso8601String(), "1"]);
      }
      return (rows, raw);
    }

    test("a year of transactions added up is the year's transactions", () {
      // The case this exists for. One a day, so the total is the number of
      // days in the year.
      var (rows, raw) = perDay();
      var kept = _kept(
          _dated(
              interval: const SourceInterval(
                  unit: IntervalUnit.year, how: IntervalPick.total)),
          rows,
          raw);

      expect([for (var r in kept) r[1]], ["366", "365"],
          reason: "2020 was a leap year");
      expect([for (var r in kept) r[0]], ["1/1/2020", "1/1/2021"]);
    });

    test("and the same series averaged is one a day", () {
      // Which is what the seconds between blocks would want: adding those up
      // over a year is a number that means nothing.
      var (rows, raw) = perDay();
      var kept = _kept(
          _dated(
              interval: const SourceInterval(
                  unit: IntervalUnit.year, how: IntervalPick.mean)),
          rows,
          raw);
      expect([for (var r in kept) r[1]], ["1", "1"]);
    });

    test("the highest and the lowest are the period's own", () {
      var rows = <List<String>>[
        ["Date", "Rate"],
        ["1 Jan", "5"],
        ["2 Jan", "9"],
        ["3 Jan", "1"],
      ];
      var raw = [
        rows.first,
        for (var d = 1; d <= 3; d++) [DateTime(2020, 1, d).toIso8601String()],
      ];
      String at(IntervalPick how) => _kept(
              _dated(
                  interval: SourceInterval(unit: IntervalUnit.year, how: how)),
              rows,
              raw)
          .single[1];

      expect(at(IntervalPick.high), "9");
      expect(at(IntervalPick.low), "1");
      expect(at(IntervalPick.total), "15");
    });

    test("a period runs from its own mark, not around it", () {
      // A reading *on* the seventh of February is the row nearest it from
      // either side; a year *added up* from the seventh of February is the
      // rows from that date until the next one. The sixth of February belongs
      // to the year before.
      var when = <DateTime?>[
        DateTime(2020, 2, 6),
        DateTime(2020, 2, 7),
        DateTime(2020, 2, 8),
      ];
      var groups = groupAtIntervals(
          when,
          const SourceInterval(
              unit: IntervalUnit.year, month: DateTime.february, day: 7));

      expect(groups.length, 2);
      expect(groups.first.rows, [0], reason: "the sixth is last year's");
      expect(groups.last.rows, [1, 2]);
    });

    test("a period with nothing in it is not drawn as zero", () {
      // A bar of nothing for a year says the chain stopped, which is a
      // different claim from having no figures.
      var when = <DateTime?>[
        DateTime(2020, 6, 1),
        DateTime(2023, 6, 1),
      ];
      var groups = groupAtIntervals(when,
          const SourceInterval(unit: IntervalUnit.year, month: 6, day: 1));
      expect(groups.length, 2);
      expect([
        for (var g in groups) g.rows
      ], [
        [0],
        [1]
      ]);
    });

    test("combining nothing is nothing rather than an error", () {
      expect(IntervalPick.total.of(const []), 0);
      expect(IntervalPick.mean.of(const []), 0);
      expect(IntervalPick.nearest.of(const [4, 9]), 4);
    });

    test("it survives being saved and read back", () {
      var interval = const SourceInterval(
          unit: IntervalUnit.year, how: IntervalPick.total);
      expect(
          SourceInterval.fromJson(interval.toJson()).how, IntervalPick.total);
      // An older chart, saved before there was a choice, takes the reading on
      // the date -- which is what it was doing.
      expect(SourceInterval.fromJson(const {"unit": "year"}).how,
          IntervalPick.nearest);
    });
  });
}
