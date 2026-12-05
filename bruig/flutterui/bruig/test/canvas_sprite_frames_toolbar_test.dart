import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/sprite_element.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'support/canvas_app.dart';
import 'support/canvas_sidebar_host.dart';

// canvas_sprite_frames_toolbar_test.dart: a drawn part's Frames toolbar --
// edit, pick several, copy, delete, move, backdrop, more -- fits a narrow
// panel at the owner's larger text sizes, wrapping rather than running off it.

void main() {
  for (var scale in [1.0, 1.3, 1.5]) {
    testWidgets("frames toolbar fits at $scale", (tester) async {
      SharedPreferences.setMockInitialValues({});
      CanvasSection.openAll = true;
      addTearDown(() => CanvasSection.openAll = false);
      var c = CanvasController(CanvasDocument(frames: 24).addElement(
          const SpriteElement(ElementBase(id: "s", width: 100, height: 120),
              vectorFrames: ["a", "b", "c"],
              sheetW: 100,
              sheetH: 120,
              actions: [
                SpriteAction("idle", frames: {
                  SpriteFacing.front: [0]
                })
              ],
              action: "idle")));
      addTearDown(c.dispose);
      c.selectOnly("s");
      c.pickSpriteFrame("s", 1);
      setTestScreen(tester, const Size(900, 5000));
      await tester.pumpWidget(canvasApp(MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: SizedBox(width: 300, child: designSidebar(c)))));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey("spriteFramesSeveral")), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
