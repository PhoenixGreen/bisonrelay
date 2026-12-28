part of '../canvas_controller.dart';

// Part of CanvasController: a whole page put in one data style and its
// data laid out in a grid (model/page_style.dart), each one undo step.

extension CanvasPageStyle on CanvasController {
  /// stylePage puts the page in [style] (page_style.dart): its charts and
  /// tables, its words by size, and its ground. One undo step.
  void stylePage(DataStyle style) {
    var before = _document.elements;
    var after = pageInStyle(before, style);
    var mine = _interaction == null;
    if (mine) beginInteraction();
    for (var (i, e) in after.indexed) {
      if (!identical(e, before[i])) replaceElement(e);
    }
    var bg = _document.background;
    setBackground(
        bg.copyWith(spec: bg.spec.copyWith(background: style.ground)));
    if (mine) endInteraction();
  }

  /// layOutPage arranges [views] over the page in [layout], filling it
  /// below where the first starts. One undo step.
  void layOutPage(List<CanvasElement> views, PageLayout layout) {
    if (views.isEmpty) return;
    var page = _document.size.size;
    var top = views.map((v) => v.base.y).reduce(math.min);
    var area = layoutArea(page, top);
    var gap = page.width * 0.025;
    var rects = layout == PageLayout.report
        ? reportLayoutRects([
            for (var v in views)
              v is ChartElement && v.type == ChartType.bigNumber
                  ? "figure"
                  : v is TableElement
                      ? "table"
                      : "chart"
          ], area, gap)
        : pageLayoutRects(views.length, layout, area, gap);
    // On a baseline grid of a sixtieth of the page's height.
    var unit = page.height / 60;
    rects = [for (var r in rects) snapToBaseline(r, unit)];
    var mine = _interaction == null;
    if (mine) beginInteraction();
    for (var (i, v) in views.indexed) {
      var r = rects[i];
      replaceElement(v.rebase(v.base
          .copyWith(x: r.left, y: r.top, width: r.width, height: r.height)));
    }
    if (mine) endInteraction();
  }
}
