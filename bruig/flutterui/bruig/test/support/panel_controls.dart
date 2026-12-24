import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:bruig/plugin_system/canvas/ui/stage/orbit_pad.dart';

// panel_controls.dart is how a panel sweep finds the controls a panel shows,
// section by section, and presses one as a person would. Shared by the
// drawing's sweep (vector_sections_sweep.dart) and the background's
// (background_panel_sweep.dart).

/// _atomic are the controls whose insides are theirs: a stepper's arrows, a
/// segmented choice's options, a tile grid's tiles.
bool _atomic(Widget w) =>
    w is CanvasToggle ||
    w is CanvasStepper ||
    w is CanvasNumberField ||
    w is CanvasDropdown ||
    w is CanvasTiles ||
    w is CanvasSegmented ||
    w is CanvasColorButton ||
    w is CanvasTextButton ||
    w is CanvasIconButton ||
    w is CanvasTextField ||
    w is CanvasSlider;

/// _unswept are keyed taps that are not settings: a section's head and its
/// fold, a "more" group's button, a tool's tile (its shelf is the control).
const _unswept = [
  "section-",
  "sectionFold-",
  "tilesFold-",
  "vectorTool-",
  "expander-",
  "more-",
];

String _typeName(Widget w) => w.runtimeType.toString().split("<").first;

String _wordsOf(Widget w) {
  var d = w as dynamic;
  String words = "";
  try {
    words = d.label as String;
  } catch (_) {}
  if (words.isEmpty) {
    try {
      words = d.tooltip as String;
    } catch (_) {}
  }
  return words;
}

/// controlId is what a sweep calls the control [w]: its key, or
/// "~Type:words" for one with none.
String controlId(Widget w) {
  var key = w.key is ValueKey<String> ? (w.key as ValueKey<String>).value : "";
  return key.isNotEmpty ? key : "~${_typeName(w)}:${_wordsOf(w)}";
}

/// FoundControl is a control shown, and whether something over it lets no
/// press through (a tool's settings shown faint until points are picked).
typedef FoundControl = ({Element el, bool held});

/// controlsShown are the controls shown in each section, by section and id,
/// found in one walk of what is shown. [sectionNames] are the sections
/// looked in, by their widgets' keys; a section inside another is in both.
/// [alsoKeyed] picks out keyed widgets of other kinds that are controls too
/// (a pad dragged), taken whole like the controls above.
Map<String, Map<String, FoundControl>> controlsShown(
    Map<String, String> sectionNames,
    {bool Function(Widget w)? alsoKeyed}) {
  var found = <String, Map<String, FoundControl>>{};
  var inside = <Map<String, FoundControl>>[];
  var held = 0;
  void visit(Element el) {
    var w = el.widget;
    var key =
        w.key is ValueKey<String> ? (w.key as ValueKey<String>).value : "";
    if (sectionNames[key] case var s? when !found.containsKey(s)) {
      var controls = found[s] = {};
      inside.add(controls);
      el.visitChildren(visit);
      inside.removeLast();
      return;
    }
    if (w is IgnorePointer && w.ignoring) {
      held++;
      el.visitChildren(visit);
      held--;
      return;
    }
    if (inside.isEmpty) {
      // As a finder looks: only what is on stage.
      el.debugVisitOnstageChildren(visit);
      return;
    }
    String? id;
    var leaf = false;
    if (_atomic(w) || key.isNotEmpty && (alsoKeyed?.call(w) ?? false)) {
      id = controlId(w);
      leaf = true;
    } else if (w is CanvasToolTiles) {
      id = controlId(w);
    } else if ((w is InkWell || w is Listener) &&
        key.isNotEmpty &&
        !_unswept.any(key.startsWith)) {
      // A layer's row is pressed to pick it, and holds buttons of its own.
      id = key;
    }
    if (id != null) {
      for (var controls in inside) {
        controls[id] = (el: el, held: held > 0);
      }
    }
    if (!leaf) el.visitChildren(visit);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(visit);
  return found;
}

/// _next is a number a step from [value] within [min] and [max].
double _next(double value, double min, double max, double step) {
  var up = value + step;
  return up <= max ? up : value - step;
}

/// pressControl presses the control at [el] once, as a person would: a
/// toggle toggled, a choice changed, a number stepped, a button pressed.
/// False if it is shown off.
Future<bool> pressControl(WidgetTester tester, Element el) async {
  var w = el.widget;
  var d = w as dynamic;
  switch (w) {
    case CanvasToggle t:
      t.onChanged(!t.value);
    case CanvasStepper s:
      var step = s.step ?? math.pow(10, -s.decimals).toDouble();
      s.onChanged(_next(s.value, s.min, s.max, step));
      s.onCommit?.call();
    case CanvasNumberField f:
      var step = math.max(math.pow(10, -f.decimals).toDouble(),
          (f.max - f.min).clamp(0, 1000) / 20);
      f.onChanged(_next(f.value, f.min, f.max, step));
      f.onCommit?.call();
    case CanvasSlider f:
      f.onChanged(_next(f.value, f.min, f.max, (f.max - f.min) / 20));
      f.onCommit?.call();
    case CanvasDropdown _:
      // By place, not by value: null is an option in a dropdown of choices
      // that may be none.
      var values = [for (var o in d.options as List) (o as dynamic).$1];
      var at = values.indexWhere((v) => v != d.value);
      if (at < 0) return false;
      d.onChanged(values[at]);
    case CanvasTiles _:
      var values = [for (var t in d.tiles as List) (t as dynamic).value];
      var other = values.firstWhere((v) => !(d.selected(v) as bool),
          orElse: () => null);
      if (other == null) return false;
      d.onPick(other);
    case CanvasSegmented _:
      var other = (d.options as List)
          .map((o) => (o as dynamic).$1)
          .firstWhere((v) => v != d.value, orElse: () => null);
      if (other == null) return false;
      d.onChanged(other);
    case CanvasToolTiles _:
      var other = (d.tools as List)
          .map((t) => (t as dynamic).$1)
          .firstWhere((v) => v != d.active, orElse: () => null);
      d.onPick(other);
    case CanvasColorButton b:
      b.onChanged(const Color(0xFF2A9D8F));
    case CanvasTextButton b:
      if (b.onPressed == null) return false;
      b.onPressed!();
    case CanvasIconButton b:
      if (b.onPressed == null) return false;
      b.onPressed!();
    case CanvasTextField f:
      f.onChanged("Another");
      f.onCommit?.call();
    case InkWell i:
      if (i.onTap == null) return false;
      i.onTap!();
    case GestureDetector g:
      // A pad: dragged a little way, as a hand does.
      if (g.onPanStart == null) return false;
      await _drag(tester, el);
    case CanvasOrbitPad _:
      await _drag(tester, el);
    default:
      return false;
  }
  return true;
}

/// _drag drags what is at [el] from its middle a little way, as a hand
/// does.
Future<void> _drag(WidgetTester tester, Element el) async {
  var box = el.renderObject! as RenderBox;
  var middle = box.localToGlobal(box.size.center(Offset.zero));
  var gesture = await tester.startGesture(middle);
  await gesture.moveTo(middle + const Offset(20, 0));
  await gesture.moveTo(middle + const Offset(30, 10));
  await gesture.up();
}
