import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/data_source.dart';
import 'package:bruig/plugin_system/canvas/model/data_source_interval.dart';
import 'package:bruig/plugin_system/canvas/model/data_sync.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/model/presets/data_presets.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_assets.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_data.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_picture_cache.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_storage.dart';

import 'support/canvas_store_age.dart';

// canvas_data_source_test.dart is about numbers arriving from somewhere else
// and becoming a table.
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
    // is allowed (security review, 2026-11-17).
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
    // travel with it; the key is the reader's and stays on their machine.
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
      // A cell reading "{team.nickname}" tells the reader nothing they can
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
}
