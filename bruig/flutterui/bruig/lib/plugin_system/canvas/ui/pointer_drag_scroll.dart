import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

// pointer_drag_scroll.dart lets a mouse held down -- which is what one finger
// and the pen are on a pen display -- scroll the lists under it, up and down
// or across, as a finger scrolls a phone's.
//
// Not by letting the scroll views take mouse drags (ScrollBehavior's
// dragDevices): Flutter starts a mouse's drag at one pixel, so a click that
// moved a pixel -- a pen's always does -- became a scroll, and the button
// pressed never heard it (the owner: the vector tools took two clicks). Here a
// drag starts only once the pointer has gone as far as a click may wobble
// ([_slop], a finger's touch slop), and anything under the pointer that
// drags of its own (a tile, a slider, a handle) still takes it first.

/// _slop is how far a mouse goes before its press is a scroll, not a click.
const double _slop = kTouchSlop;

/// PointerDragScroll scrolls the scroll view under a mouse drag in [child],
/// the nearest one that runs the way the drag goes.
class PointerDragScroll extends StatelessWidget {
  final Widget child;
  const PointerDragScroll({required this.child, super.key});

  @override
  Widget build(BuildContext context) {
    // Each run its own way, so a sideways drag in an up-and-down panel finds
    // the row it is on, and the other way finds the panel. Each knows its
    // list as the pointer goes down, and where nothing under it can scroll
    // its way, keeps out of the way of whatever else the press is for.
    void handle(
        DragGestureRecognizer r, Axis axis, ScrollPosition? Function() target) {
      r
        ..onUpdate = (d) {
          var p = target();
          if (p == null) return;
          var by = axis == Axis.vertical ? d.delta.dy : d.delta.dx;
          // Reversed views (a list grown from the bottom) the other way.
          if (axisDirectionIsReversed(p.axisDirection)) by = -by;
          p.pointerScroll(-by);
        }
        ..onEnd = (d) {
          var p = target();
          if (p is! ScrollPositionWithSingleContext) return;
          var v = axis == Axis.vertical
              ? d.velocity.pixelsPerSecond.dy
              : d.velocity.pixelsPerSecond.dx;
          if (axisDirectionIsReversed(p.axisDirection)) v = -v;
          p.goBallistic(-v);
        };
    }

    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      gestures: {
        _MouseDragDown: GestureRecognizerFactoryWithHandlers<_MouseDragDown>(
            _MouseDragDown.new, (r) {
          r.find = (at) => _scrollUnder(context, at, Axis.vertical);
          handle(r, Axis.vertical, () => r.target);
        }),
        _MouseDragAcross:
            GestureRecognizerFactoryWithHandlers<_MouseDragAcross>(
                _MouseDragAcross.new, (r) {
          r.find = (at) => _scrollUnder(context, at, Axis.horizontal);
          handle(r, Axis.horizontal, () => r.target);
        }),
      },
      child: child,
    );
  }
}

/// _scrollUnder is the scroll position of the innermost list in [context]
/// whose box holds [global], that runs along [axis] and has somewhere to go.
///
/// Found among the widgets, not by hit testing: a list's viewport is only hit
/// where one of its children is, so a press in a gap between tiles found
/// none (the owner: the sidebar would not scroll up and down).
ScrollPosition? _scrollUnder(BuildContext context, Offset global, Axis axis) {
  // What the press is on: a list laid out but not shown (a panel behind
  // another) is not.
  var hit = HitTestResult();
  WidgetsBinding.instance.hitTestInView(hit, global, View.of(context).viewId);
  var under = {for (var entry in hit.path) entry.target};
  ScrollPosition? found;
  void visit(Element e) {
    if (e is StatefulElement && e.state is ScrollableState) {
      var box = e.renderObject;
      if (box is! RenderBox || !box.attached || !box.hasSize) return;
      if (!under.contains(box)) return;
      var s = e.state as ScrollableState;
      // Deeper ones are visited later, so the innermost that fits wins.
      if (axisDirectionToAxis(s.axisDirection) == axis && _moves(s.position)) {
        found = s.position;
      }
    }
    e.visitChildElements(visit);
  }

  if (context is Element) context.visitChildElements(visit);
  return found;
}

/// _moves is whether [p] has anywhere to scroll to, by hand: a list that
/// shows all it holds is passed by for the one round it.
bool _moves(ScrollPosition p) =>
    p.hasContentDimensions &&
    p.maxScrollExtent > p.minScrollExtent &&
    p.physics.shouldAcceptUserOffset(p);

/// _MouseDragDown and _MouseDragAcross are a mouse's drag up and down, and
/// across, begun only past [_slop], and only where [find] gives a list under
/// the press to scroll ([target]). The same twice: Flutter's drag
/// recognizers are sealed, so cannot share a mixin.
class _MouseDragDown extends VerticalDragGestureRecognizer {
  _MouseDragDown() : super(supportedDevices: {PointerDeviceKind.mouse});

  ScrollPosition? Function(Offset global)? find;
  ScrollPosition? target;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    var found = find?.call(event.position);
    if (found == null) return;
    target = found;
    super.addAllowedPointer(event);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(
          PointerDeviceKind kind, double? touchSlop) =>
      globalDistanceMoved.abs() > _slop;
}

class _MouseDragAcross extends HorizontalDragGestureRecognizer {
  _MouseDragAcross() : super(supportedDevices: {PointerDeviceKind.mouse});

  ScrollPosition? Function(Offset global)? find;
  ScrollPosition? target;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    var found = find?.call(event.position);
    if (found == null) return;
    target = found;
    super.addAllowedPointer(event);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(
          PointerDeviceKind kind, double? touchSlop) =>
      globalDistanceMoved.abs() > _slop;
}

/// PanelTileDraggable is a tile dragged out of a sidebar list (onto the
/// canvas, a channel): dragged out by going sideways first, so an up and
/// down drag on a list of them scrolls the list -- on a pen display one
/// finger is a mouse, and Flutter's own Draggable took any mouse drag at a
/// pixel. Gone far enough any way with nothing else taking it, it is the
/// tile's still.
class PanelTileDraggable<T extends Object> extends Draggable<T> {
  const PanelTileDraggable({
    super.key,
    required super.child,
    required super.feedback,
    super.data,
    super.childWhenDragging,
    super.dragAnchorStrategy,
    super.onDragStarted,
    super.onDragEnd,
  });

  @override
  MultiDragGestureRecognizer createRecognizer(
          GestureMultiDragStartCallback onStart) =>
      _SidewaysFirst(allowedButtonsFilter: allowedButtonsFilter)
        ..onStart = onStart;
}

class _SidewaysFirst extends MultiDragGestureRecognizer {
  _SidewaysFirst({super.allowedButtonsFilter}) : super(debugOwner: null);

  @override
  MultiDragPointerState createNewPointerState(PointerDownEvent event) =>
      _SidewaysFirstState(event.position, event.kind, gestureSettings);

  @override
  String get debugDescription => "sideways-first drag";
}

class _SidewaysFirstState extends MultiDragPointerState {
  _SidewaysFirstState(super.initialPosition, super.kind, super.gestureSettings);

  @override
  void checkForResolutionAfterMove() {
    var d = pendingDelta!;
    var slop = kind == PointerDeviceKind.mouse
        ? 6.0
        : computeHitSlop(kind, gestureSettings);
    if (d.dx.abs() > slop && d.dx.abs() > d.dy.abs()) {
      resolve(GestureDisposition.accepted);
    } else if (d.distance > _slop * 2) {
      resolve(GestureDisposition.accepted);
    }
  }

  @override
  void accepted(GestureMultiDragStartCallback starter) =>
      starter(initialPosition);
}
