import 'package:flutter/widgets.dart';

import 'package:bruig/plugin_system/canvas/ui/stage/stage_transform.dart';

/// StageScroll is the stage's two scroll views, which scroll a page bigger
/// than its window, and the view they show kept in step with
/// CanvasController.pan. The stage owns one and disposes it.
class StageScroll {
  /// down scrolls the page up and down.
  final ScrollController down = _Following();

  /// across scrolls the page from side to side.
  final ScrollController across = _Following();

  bool _syncing = false;

  /// syncing is set while the scroll views are moved to follow the view, so
  /// a listener on them does not take the move for a scroll by hand.
  bool get syncing => _syncing;

  /// scrolled is how far the page is scrolled, across and down; zero for a
  /// view not yet laid out.
  Offset get scrolled => Offset(
      across.hasClients ? across.offset : 0, down.hasClients ? down.offset : 0);

  /// startAt is where a scroll view made from now starts: where the view
  /// has it, not the top, so one that comes as a zoom leaves the fit does
  /// not draw a frame scrolled to the corner.
  void startAt(Offset to) {
    (across as _Following).next = to.dx;
    (down as _Following).next = to.dy;
  }

  /// jumpExactly scrolls to [to] as it is, not held to the range the views
  /// have now: for a page about to be laid out at another size, whose range
  /// is not yet theirs. Before the frame is built, so the frame is drawn
  /// there -- a jump after it drew one frame at the new size and the old
  /// scroll, and a pinch flickered (the owner). A view that does not move is left
  /// alone; one moved is told, so it is drawn again.
  void jumpExactly(Offset to) {
    startAt(to);
    _syncing = true;
    for (var (c, at) in [(across, to.dx), (down, to.dy)]) {
      if (!c.hasClients) continue;
      var p = c.position;
      if (p.hasPixels && (p.pixels - at).abs() > 0.5) p.jumpTo(at);
    }
    _syncing = false;
  }

  /// jumpTo scrolls to [to] at once, as near as each view's range allows,
  /// leaving a view alone that is within half a pixel of it already.
  void jumpTo(Offset to) {
    _syncing = true;
    if (across.hasClients && (across.offset - to.dx).abs() > 0.5) {
      across.jumpTo(to.dx.clamp(0.0, across.position.maxScrollExtent));
    }
    if (down.hasClients && (down.offset - to.dy).abs() > 0.5) {
      down.jumpTo(to.dy.clamp(0.0, down.position.maxScrollExtent));
    }
    _syncing = false;
  }

  /// panOf is the view as CanvasController.pan holds it, the page laid out
  /// as [view] says and scrolled as it is now.
  Offset panOf(StageTransform view) => view.panAt(scrolled);

  /// moveTo scrolls as near the view at [pan] as the page can be scrolled
  /// in [view], and gives back the pan that scroll makes.
  Offset moveTo(StageTransform view, Offset pan) {
    var to = view.scrollFor(pan);
    jumpTo(to);
    return view.panScrolledTo(to);
  }

  /// dispose lets go of the scroll controllers.
  void dispose() {
    down.dispose();
    across.dispose();
  }
}

/// _Following is a scroll controller whose views start where the view has
/// it ([next]), not at the top.
class _Following extends ScrollController {
  double next = 0;

  @override
  double get initialScrollOffset => next;
}
