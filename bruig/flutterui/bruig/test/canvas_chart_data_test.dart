import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'dart:ui' show Color;

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_chart_data_test.dart is about the quick-entry box, and what a
// chart works out once from its numbers rather than on every frame.
//
// Pasting a table in and getting a chart is the fastest path this feature has,
// and it works by sniffing rather than asking -- which separator, and whether
// the first row is a header. Sniffing is the right call for the speed, and it
// is also exactly the kind of thing that quietly guesses wrong, so the guesses
// are pinned here.

void main() {
  test("a tab separated table with a header", () {
    var data = ChartData.parse("\tSales\tCosts\n"
        "Q1\t10\t4\n"
        "Q2\t20\t9\n");
    expect(data.categories, ["Q1", "Q2"]);
    expect(data.series.length, 2);
    expect(data.series[0].name, "Sales");
    expect(data.series[0].values, [10.0, 20.0]);
    expect(data.series[1].name, "Costs");
    expect(data.series[1].values, [4.0, 9.0]);
  });

  test("commas work too", () {
    var data = ChartData.parse(",Sales\nQ1,10\nQ2,20");
    expect(data.categories, ["Q1", "Q2"]);
    expect(data.series.single.values, [10.0, 20.0]);
  });

  test("runs of spaces work, so a table typed by hand parses", () {
    var data = ChartData.parse("Name    Sales\nQ1      10\nQ2      20");
    expect(data.categories, ["Q1", "Q2"]);
    expect(data.series.single.name, "Sales");
    expect(data.series.single.values, [10.0, 20.0]);
  });

  test("a first row of numbers is data, not a header", () {
    // The header is sniffed by whether the cells after the first parse as
    // numbers. A table with no header must not lose its first row.
    var data = ChartData.parse("Q1\t10\nQ2\t20");
    expect(data.categories, ["Q1", "Q2"]);
    expect(data.series.single.values, [10.0, 20.0]);
    expect(data.series.single.name, "Series 1");
  });

  test("a figure written with separators is that figure", () {
    // Typed or pasted the way people write numbers. Refused, 222,203 charted
    // as a nought -- which looks like the chart being wrong rather than the
    // typing. Tab separated, because a comma is the other thing a comma
    // means here and a CSV must still split on it.
    var data = ChartData.parse("\tSupply\nJan\t222,203\nFeb\t1,000,000");
    expect(data.series.single.values, [222203.0, 1000000.0]);
  });

  test("and a first row of them is still data, not a header", () {
    // The header is sniffed by whether the cells after the first look like
    // numbers, and "1,000" has to look like one or a table of round figures
    // loses its first row.
    var data = ChartData.parse("Jan\t1,000\nFeb\t2,000");
    expect(data.categories, ["Jan", "Feb"]);
    expect(data.series.single.values, [1000.0, 2000.0]);
    expect(data.series.single.name, "Series 1");
  });

  test("percentages and blanks do not throw", () {
    var data = ChartData.parse("\tShare\nA\t40%\nB\t\nC\tnonsense");
    expect(data.valueAt(0, 0), 40.0);
    // A cell with nothing in it is a cell nobody filled in, and the chart
    // leaves a hole there. A cell with something unreadable in it is still a
    // nought: that is a typo in a number, not an absence.
    expect(data.hasValueAt(0, 1), isFalse);
    expect(data.valueAt(0, 2), 0.0);
  });

  test("ragged rows are a gap, not an error", () {
    var data = ChartData.parse("\tOne\tTwo\nA\t1\t2\nB\t3");
    // Literally a gap now: the row ran out, so there is no reading there and
    // the chart draws nothing rather than a bar of no height.
    expect(data.hasValueAt(1, 1), isFalse);
    expect(data.valueAt(0, 1), 3);
  });

  test("valueAt is safe outside the data", () {
    var data = ChartData.parse("\tOne\nA\t1");
    expect(data.valueAt(9, 0), 0);
    expect(data.valueAt(0, 9), 0);
    expect(data.valueAt(-1, -1), 0);
  });

  test("blank lines and stray whitespace are ignored", () {
    var data = ChartData.parse("\n\n\tOne\n\n  A\t1  \n\nB\t2\n\n");
    expect(data.categories, ["A", "B"]);
    expect(data.series.single.values, [1.0, 2.0]);
  });

  test("nothing in, nothing out", () {
    for (var text in ["", "   \n  "]) {
      var data = ChartData.parse(text);
      expect(data.categories, isEmpty);
      expect(data.series, isEmpty);
    }
  });

  test("asText and parse round trip", () {
    // The round trip is the whole feature of the entry box: what it shows is
    // what it will read back, so editing the text edits the chart.
    var original = ChartData.parse("\tSales\tCosts\nQ1\t10\t4.5\nQ2\t20\t9");
    var again = ChartData.parse(original.asText());

    expect(again.categories, original.categories);
    expect(again.series.length, original.series.length);
    for (var i = 0; i < original.series.length; i++) {
      expect(again.series[i].name, original.series[i].name);
      expect(again.series[i].values, original.series[i].values);
    }
  });

  test("whole numbers come back without a decimal point", () {
    // 10.0 printed as "10.0" would be read back fine but looks wrong in the
    // box, and every value in a typical table is a whole number.
    var text = ChartData.parse("\tOne\nA\t10\nB\t2.5").asText();
    expect(text, contains("10"));
    expect(text, isNot(contains("10.0")));
    expect(text, contains("2.5"));
  });

  group("worked out once from the numbers", () {
    List<double> values(int n, int seed) =>
        [for (var i = 0; i < n; i++) 1.0 + (i * seed) % 97];
    // The fastest of three tries: a busy machine slows one try, not all.
    Duration timed(int n, void Function() f) {
      f();
      Duration? best;
      for (var t = 0; t < 3; t++) {
        var clock = Stopwatch()..start();
        for (var i = 0; i < n; i++) {
          f();
        }
        if (best == null || clock.elapsed < best) best = clock.elapsed;
      }
      return best!;
    }

    test("whether a log axis can show the numbers: once, not per value", () {
      var e = ChartElement(const ElementBase(id: "l"),
          type: ChartType.line,
          logScale: true,
          data: ChartData(categories: [
            for (var i = 0; i < 1000; i++) "$i"
          ], series: [
            for (var s = 0; s < 10; s++)
              ChartSeries(
                  name: "$s",
                  color: const Color(0xFF000000),
                  values: values(1000, s + 3))
          ]));
      expect(e.logs, isTrue);
      // The axis asks for each of its 10,000 values: 17 us a time.
      expect(timed(10000, () => e.logs),
          lessThan(const Duration(milliseconds: 20)));
      var below = e.copyWith(
          data: e.data.copyWith(series: [
        e.data.series.first.copyWith(values: [-1, 5])
      ]));
      expect(below.logs, isFalse, reason: "new numbers are looked at anew");
    });

    test("a candle chart finds its four series once, however long their names",
        () {
      var long = "x" * 1000;
      var data = ChartData(categories: [
        for (var i = 0; i < 2000; i++) "$i"
      ], series: [
        for (var (i, n) in ["Close", "Open", "Low", "High"].indexed)
          ChartSeries(
              name: "$long $n",
              color: const Color(0xFF000000),
              values: values(2000, i + 2))
      ]);
      var first = data.ohlcAt(0)!;
      expect([
        first.open,
        first.high,
        first.low,
        first.close
      ], [
        data.valueAt(1, 0),
        data.valueAt(3, 0),
        data.valueAt(2, 0),
        data.valueAt(0, 0)
      ], reason: "matched by name");
      // A frame draws every candle, and matched the names for each.
      expect(
          timed(10, () {
            for (var i = 0; i < 2000; i++) {
              data.ohlcAt(i);
            }
          }),
          lessThan(const Duration(milliseconds: 20)));
    });

    test("two designs compare by their settings, without writing them out", () {
      const a = ChartDesign(track: true, mode: "gap"),
          b = ChartDesign(track: true, mode: "gap");
      expect(a == b && a.hashCode == b.hashCode, isTrue);
      expect(a == const ChartDesign(track: true), isFalse);
      expect(a == const ChartDesign(track: true, mode: "gap", even: true),
          isFalse);
      // Drawn and compared on each frame: a microsecond each, written out.
      expect(timed(100000, () => a == b),
          lessThan(const Duration(milliseconds: 50)));
    });
  });
}
