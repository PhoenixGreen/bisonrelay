import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/data/data_studio_side.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_parts.dart';
import 'package:bruig/plugin_system/canvas/ui/studio_controls.dart';

import 'panel_controls.dart';

// studio_sweep.dart presses every control of one panel of the Data Studio
// once, as a person would, and says which did nothing (neither the
// document nor what the panel shows changed) and which threw. A press that changes the
// document is taken back by one undo, which must put it back exactly, so
// the panel is the same for the next. A control wired to nothing passes
// every model test there is; this is what finds one.

/// _moves are controls that take the panel somewhere else rather than
/// change a setting: a part's button, the trail of crumbs, the way up, and
/// those that open a gallery or a file; their own tests press them.
const _moves = [
  "chartsPart-",
  "tablePart-",
  "chartsCrumb",
  "tableDesignCrumb",
  "studioCrumb",
  "studioUp",
  "chartsSave-",
  "tableSave-",
  "chartsStyles",
  "tableStyles",
  "chartsHighlight-",
  "chartsNote-",
  "section-",
  "expander-",
  "more-",
];

/// _studioKeyed are the Studio kit's controls whose key is on the widget a
/// person presses.
bool _studioKeyed(Widget w) =>
    w is StudioPill ||
    w is StudioSwitchRow ||
    w is CanvasAddChip ||
    w is CanvasSwitch ||
    w is StudioTextField;

/// pressStudioControl presses [el] once, as a person would: the panel
/// kit's as pressControl does, the Studio kit's by their own callbacks.
/// False where it is shown off or is none of these.
Future<bool> pressStudioControl(WidgetTester tester, Element el) async {
  switch (el.widget) {
    case StudioSwitchRow s:
      s.onChanged(!s.value);
      return true;
    case CanvasAddChip a:
      a.onPressed();
      return true;
    case CanvasSwitch s:
      s.onChanged(!s.value);
      return true;
    case StudioPill p:
      if (p.onTap == null) return false;
      p.onTap!();
      return true;
    case StudioTextField f:
      if (f.onChanged case var changed?) {
        changed("Other words");
      } else {
        f.onCommit?.call("Other words");
      }
      return true;
  }
  return pressControl(tester, el);
}

/// _shown is the controls shown under the widget keyed [root], by id.
Map<String, FoundControl> _shown(String root) =>
    controlsShown({root: "panel"}, alsoKeyed: _studioKeyed)["panel"] ??
    const {};

/// sweepPanel presses each control under the widget keyed [root], except
/// those [leave] names (by id or the start of one), once each in turn, and
/// gives back what was wrong, by control: "does nothing", or what it threw.
/// [pressed] is given every control pressed. A press that takes the panel
/// away (an Add that opens what it added) is taken back, and [back] brings
/// the panel again.
Future<Map<String, String>> sweepPanel(
    WidgetTester tester, CanvasController c, String root,
    {List<String> leave = const [],
    List<String>? pressed,
    Future<void> Function()? back}) async {
  var done = <String>{};
  var wrong = <String, String>{};
  String doc() => jsonEncode(c.document.toJson());
  // A delete takes the part away, and the panel with it: pressed by its
  // own tests.
  bool left(String id) =>
      id.contains("Delete") ||
      [..._moves, ...leave].any((l) => id == l || id.startsWith(l));
  for (var round = 0; round < 400; round++) {
    var shown = _shown(root);
    var next = shown.entries
        .where((e) => !done.contains(e.key) && !left(e.key) && !e.value.held)
        .firstOrNull;
    if (next == null) break;
    done.add(next.key);
    var was = doc();
    var looked = shown.keys.join(",");
    if (!await pressStudioControl(tester, next.value.el)) continue;
    // Past the Studio's 400 ms that closes a run of live changes.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    if (tester.takeException() case var thrown?) {
      wrong[next.key] = "throws ${thrown.toString().split("\n").first}";
    }
    var changed = doc() != was;
    if (changed) {
      c.undo();
      await tester.pumpAndSettle();
      expect(doc(), was, reason: "one undo puts ${next.key} back");
    }
    if (find.byKey(ValueKey(root)).evaluate().isEmpty) {
      // Without a way back, the rest would go unpressed unseen.
      if (back == null) fail("${next.key} leaves $root: give a back");
      await back();
    } else if (!changed && _shown(root).keys.join(",") == looked) {
      wrong[next.key] ??= "does nothing";
    }
  }
  pressed?.addAll(done);
  return wrong;
}
