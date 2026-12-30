part of '../canvas_controller.dart';

// Part of CanvasController: the Data element's views (data_sheet.dart), a
// table or chart of a range of a sheet. Keeping each in step with its
// sheet is data_sync.dart's job, in apply.

extension CanvasDataViews on CanvasController {
  /// addDataView puts down a Data element showing [range] of sheet [id] as
  /// [kind] (a table or chart, labelled and drawn from its columns),
  /// selects it and returns it.
  CanvasElement addDataView(ElementKind kind, String id, CellRange range) {
    var made = newElement(kind, _document);
    made = withLink(made, _linkFor(made, SheetLink(id, range)));
    addElement(made);
    return _document.elementById(made.id) ?? made;
  }

  /// removeDataView takes Data element [id] out wherever it is: off the
  /// canvas edited as a delete is, else out of its scene or the Cast.
  void removeDataView(String id) {
    if (_document.elementById(id) != null) {
      deleteElement(id);
    } else {
      apply(viewRemoved(_document, id));
    }
  }

  /// showDataAs shows Data element [e] as [kind] (table or chart) in its
  /// place, of the same range; a chart is labelled by the range's first
  /// column of words and draws its columns of numbers. One undo step.
  void showDataAs(CanvasElement e, ElementKind kind) {
    if (e.kind == kind || !isDataView(e)) return;
    if (kind != ElementKind.table && kind != ElementKind.chart) return;
    var made = newElement(kind, _document).rebase(e.base);
    if (linkOf(e) case var link?) {
      made = withLink(made, _linkFor(made, link));
    }
    replaceElement(made);
  }

  /// showSheet points Data element [e] at sheet [id], all of what it holds.
  void showSheet(CanvasElement e, String id) {
    var sheet = sheetById(id);
    if (sheet == null || !isDataView(e)) return;
    replaceElement(withLink(e, _linkFor(e, SheetLink(id, sheet.used))));
  }

  /// showRange points Data element [e] at [range] of its sheet, as a new
  /// view would be: its row filter and order start again, since its
  /// columns are no longer the ones they named.
  void showRange(CanvasElement e, CellRange range) {
    var link = linkOf(e);
    if (link == null || !isDataView(e)) return;
    replaceElement(withLink(e, _linkFor(e, SheetLink(link.sheet, range))));
  }

  /// setLink is Data element [e] viewing its sheet as [next] says: which
  /// rows, columns, order and series. Every panel's change to a view is
  /// this, written onto the element as the document has it now, so a panel
  /// holding an older copy loses nothing changed since. [transient] as in
  /// replaceElement, for typing.
  void setLink(CanvasElement e, SheetLink next, {bool transient = false}) {
    if (!isDataView(e)) return;
    var now = _document.elementById(e.id) ?? e;
    replaceElement(withLink(now, next), transient: transient);
  }

  /// _linkFor is [link] as [e] views it: for a chart, which columns label
  /// it and which it draws.
  SheetLink _linkFor(CanvasElement e, SheetLink link) {
    var sheet = sheetById(link.sheet);
    if (e is! ChartElement || sheet == null) return link;
    var (labels, series) = chartColumnsOf(sheet, link.range);
    return link.copyWith(labels: labels, series: series);
  }
}
