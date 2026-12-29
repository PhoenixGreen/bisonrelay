
import 'package:bruig/plugin_system/canvas/export/vector_canvas.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/data_sheet.dart';
import 'package:bruig/plugin_system/canvas/model/data_sync.dart';
import 'package:bruig/plugin_system/canvas/model/decimal_dates.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/render/chart_painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_timeline_dates_test.dart is dates on a timeline
// (decimal_dates.dart): a sheet's "2026-06-15" read as a year and how far
// through it, written back as a date, a short span ticked by the month and
// the gaps said in months and days -- not "2026.45". From the owner's crypto
// video report, 2026-12-09: "dates on the timeline".

void main() {
  group("a date as a year and how far through it", () {
    test("read from a cell, and back", () {
      expect(isoDateYear("2026-01-01"), 2026);
      expect(isoDateYear("2026-07-02")!, closeTo(2026.5, 0.01));
      expect(isoDateYear("2026-06"), isoDateYear("2026-06-01"));
      expect(isoDateYear("16 Aug"), isNull);
      expect(isoDateYear("2026-13-01"), isNull);
      expect(dateOfYear(isoDateYear("2024-02-29")!), DateTime.utc(2024, 2, 29),
          reason: "a leap day comes back");
    });

    test("written as a date, a month, a gap", () {
      expect(writeDate(isoDateYear("2026-06-15")!), "15 Jun 2026");
      expect(writeDate(isoDateYear("2026-06")!), "Jun 2026");
      expect(writeDate(2030), "2030", reason: "a year given alone");
      expect(monthLabel(isoDateYear("2027-01")!), "2027");
      expect(monthLabel(isoDateYear("2027-03")!), "Mar");
      expect(gapWords(10 / 365.25), "10 days");
      expect(gapWords(0.25), "3 mo");
      expect(gapWords(2.25), "2 yrs 3 mo");
      expect(gapWords(1), "1 yr");
    });

    test("a year is a whole number from 1000 to 3000, its gaps in years", () {
      expect([isYear(2030), isYear(2026.5), isYear(30), isYear(1e16)],
          [true, false, false, false]);
      expect(inYears(2026.5), isTrue, reason: "a date through the year");
      expect([yearsWords(0), yearsWords(1), yearsWords(12)],
          ["same year", "1 yr", "12 yrs"]);
    });

    test("a short span ticked by the month, from the first whole one", () {
      var ticks = monthStarts(
          isoDateYear("2026-01-15")!, isoDateYear("2026-06-20")!, 1);
      expect(ticks.map(monthLabel), ["Feb", "Mar", "Apr", "May", "Jun"]);
      var quarters = monthStarts(2026, 2027, 3);
      expect(quarters.map(monthLabel), ["2026", "Apr", "Jul", "Oct", "2027"]);
    });
  });

  test("a sheet's dates chart as dates, and its words stay gaps", () {
    var sheet = DataSheet(id: "s", cells: const [
      ["Event", "When"],
      ["Advisory", "2026-03-10"],
      ["Deadline", "2026-09"],
      ["Unknown", "soon"],
    ]);
    var data = chartDataOf(
        sheet,
        const SheetLink("s", CellRange(0, 0, 3, 1), labels: 0, series: [1]),
        const ChartData(),
        type: ChartType.timeline).data;
    expect(data.valueAt(0, 0), isoDateYear("2026-03-10"));
    expect(data.valueAt(0, 1), isoDateYear("2026-09-01"));
    expect(data.valueAt(0, 2).isNaN, isTrue);
  });

  test("a timeline of dates writes them as dates, a year as the year", () {
    var chart = ChartElement(
      const ElementBase(id: "c", width: 600, height: 240),
      type: ChartType.timeline,
      data: ChartData(categories: const [
        "Advisory",
        "Deadline"
      ], series: [
        ChartSeries(
            name: "When",
            color: const Color(0xFF3366CC),
            values: [isoDateYear("2026-03-10")!, 2030])
      ]),
    );
    // Drawn on the vector exporter's canvas, which keeps the words.
    var canvas = VectorCanvas(const Size(600, 240));
    paintChart(canvas, const Rect.fromLTWH(0, 0, 600, 240), chart);
    var words = [
      for (var op in canvas.ops)
        if (op is VText) op.text
    ];
    expect(words, contains("10 Mar 2026"));
    expect(words, contains("2030"));
    expect(words.any((w) => w.contains("2026.")), isFalse,
        reason: "not a decimal year");
  });
}
