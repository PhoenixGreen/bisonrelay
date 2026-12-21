import 'support/canvas_app.dart';
import 'support/canvas_sidebar_host.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/element_factory.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// canvas_element_sections_test.dart is every element's panel built the way
// a picture's is: sections that fold, each a stack of cards -- where it is
// first, the designs saved of its kind last -- and every one of them, open,
// inside an ordinary sidebar.

void main() {
  setUpAll(() => CanvasSection.openAll = true);
  tearDownAll(() => CanvasSection.openAll = false);

  /// narrow is the sidebar at its narrowest, where a control wider than its
  /// line has nowhere to go.
  const narrow = 300.0;

  /// pump puts [c]'s selection up in the Design sidebar, or with
  /// [settingsOnly], in one holding only the settings (half the building).
  Future<void> pump(WidgetTester tester, CanvasController c,
      {bool settingsOnly = false}) async {
    SharedPreferences.setMockInitialValues({});
    setTestScreen(tester, const Size(narrow, 9000));
    await tester.pumpWidget(
        canvasApp(settingsOnly ? settingsSidebar(c) : designSidebar(c)));
    await tester.pumpAndSettle();
  }

  /// titles is the sections' titles, down the panel -- the panel's own,
  /// not the folds inside them (a drawing's Drawing, in its Content).
  List<String> titles(WidgetTester tester) {
    var found = [
      for (var element in find.byType(CanvasSection).evaluate())
        if (find
            .ancestor(
                of: find.byWidget(element.widget),
                matching: find.byType(CanvasSection))
            .evaluate()
            .isEmpty)
          (
            tester.getTopLeft(find.byWidget(element.widget)).dy,
            (element.widget as CanvasSection).title,
          ),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    return [for (var (_, title) in found) title];
  }

  for (var kind in ElementKind.values) {
    if (kind == ElementKind.image) continue; // see canvas_panel_kit_test
    testWidgets("${kind.label} is sections of cards, open in a sidebar",
        semanticsEnabled: false, (tester) async {
      var document = const CanvasDocument();
      var element = newElement(kind, document);
      var c = CanvasController(document.addElement(element));
      addTearDown(c.dispose);
      c.selectOnly(element.id);
      await pump(tester, c, settingsOnly: true);

      var all = titles(tester);
      // Sections round the tasks a person does. Content left out where an
      // element has none of its own.
      expect(all.where((t) => t != "Content"),
          ["Look", "Layout", "Motion", "More"],
          reason: "$all");
      expect(all.length, greaterThanOrEqualTo(3),
          reason: "its own sections: $all");
      // No rule inside a section: a card is its own edge.
      expect(
          find.descendant(
              of: find.byType(CanvasSection),
              matching: find.byType(CanvasGroupRule)),
          findsNothing);
      expect(tester.takeException(), isNull,
          reason: "nothing overruns the sidebar with every section open");
      // A control wider than the line it is on is not something a wrapping
      // layout can fix: its right-hand edge is off the panel, a number
      // nobody can finish typing. A table that scrolls sideways is the one
      // place a control may start off the edge: it is scrolled to.
      // One walk of the tree for the controls, and one up from each.
      bool inSideways(Element control) {
        var found = false;
        control.visitAncestorElements((a) {
          var w = a.widget;
          found = w is Scrollable &&
              axisDirectionToAxis(w.axisDirection) == Axis.horizontal;
          return !found;
        });
        return found;
      }

      for (var type in const [
        CanvasNumberField,
        CanvasTextField,
        CanvasToggle,
        CanvasIconButton,
      ]) {
        for (var control in find.byType(type).evaluate()) {
          if (inSideways(control)) continue;
          var box = control.renderObject! as RenderBox;
          var rect = box.localToGlobal(Offset.zero) & box.size;
          expect(rect.right, lessThanOrEqualTo(narrow + 0.5),
              reason: "${kind.label}: a control runs off the panel: $rect");
        }
      }
    });
  }

  testWidgets("a camera's move goes on the timeline, opened", (tester) async {
    var document = const CanvasDocument(frames: 96, frameRate: 24);
    var cam = newElement(ElementKind.camera, document);
    var c = CanvasController(document.addElement(cam));
    addTearDown(c.dispose);
    c.selectOnly(cam.id);
    c.frame = 24;
    await pump(tester, c);
    var move = find.byKey(const ValueKey("cameraMove-Camera shake"));
    await tester.ensureVisible(move);
    await tester.tap(move);
    await tester.pumpAndSettle();
    var placed = c.document.elementById(cam.id)!.base.motion.placed.single;
    expect(placed.start, closeTo(1, 1e-9), reason: "at the playhead");
    expect((c.pickedPlacement, c.animationOpen), (placed.id, true));
  });

  testWidgets(
      "picked in turn in one sidebar, a text's and a shape's sections are "
      "each their own, headed and opened as that kind was left",
      semanticsEnabled: false, (tester) async {
    CanvasSection.openAll = false;
    addTearDown(() => CanvasSection.openAll = true);
    forgetPanelsForTest();
    forgetSectionsForTest();
    var document = const CanvasDocument();
    var text = newElement(ElementKind.text, document);
    var shape = newElement(ElementKind.shape, document);
    var c = CanvasController(document.addElement(text).addElement(shape));
    addTearDown(c.dispose);
    c.selectOnly(text.id);
    await pump(tester, c);

    Finder key(String k) => find.byKey(ValueKey(k));
    // Whose Motion the panel shows: its heading, its fold and whether its
    // body is out.
    void motionIs(String kind, {required bool open}) {
      var other = kind == "text" ? "shape" : "text";
      expect(key("section-$kind.motion"), findsOneWidget, reason: kind);
      expect(key("sectionFold-$kind.motion"), findsOneWidget, reason: kind);
      expect(
          key("sectionBody-$kind.motion"), open ? findsOneWidget : findsNothing,
          reason: "$kind's Motion ${open ? "open" : "shut"}");
      for (var part in ["section", "sectionFold", "sectionBody"]) {
        expect(key("$part-$other.motion"), findsNothing,
            reason: "nothing of $other's Motion under $kind's");
      }
    }

    motionIs("text", open: false);
    await tester.ensureVisible(key("section-text.motion"));
    await tester.tap(key("section-text.motion"));
    await tester.pumpAndSettle();
    motionIs("text", open: true);

    c.selectOnly(shape.id);
    await tester.pumpAndSettle();
    motionIs("shape", open: false);

    c.selectOnly(text.id);
    await tester.pumpAndSettle();
    motionIs("text", open: true);
  });

  testWidgets("the canvas's own background is sections too", (tester) async {
    var c = CanvasController(const CanvasDocument());
    addTearDown(c.dispose);
    await pump(tester, c);
    var all = titles(tester);
    expect(all, containsAllInOrder(["Pattern", "Presets"]));
    expect(all, contains("Picture"));
    expect(tester.takeException(), isNull);
  });
}
