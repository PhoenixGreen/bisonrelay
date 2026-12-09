import 'support/canvas_app.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_loop.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_animation.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_element.dart';
import 'package:bruig/plugin_system/canvas/model/emphasis.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart';
import 'package:bruig/plugin_system/canvas/model/motion_devices.dart'
    show MotionPhase;
import 'package:bruig/plugin_system/canvas/model/own_motion.dart';
import 'package:bruig/plugin_system/canvas/ui/motion/animation_panel.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/mixer/mixer_plugins.dart'
    show ChainGroupColour;
import 'package:bruig/plugin_system/canvas/ui/motion/motion_cards.dart'
    show StudioDrop;
import 'package:bruig/plugin_system/canvas/ui/motion/own_style.dart';
import 'package:bruig/plugin_system/canvas/ui/motion/preset_pair.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_own_tabs_test.dart is the Motion clips card's Arrive, Loop and
// Leave (the owner, 2026-11-12: "you should probably be able to toggle between
// the 3 presets"), and the cards after it marked as the picked one's.

CanvasController make() {
  var c =
      CanvasController(CanvasDocument(frames: 240, frameRate: 24, elements: [
    TextElement(const ElementBase(id: "t", width: 400, height: 120),
        text: "Who sees your records?"),
  ]));
  c.selectOnly("t");
  return c;
}

TextElement text(CanvasController c) =>
    c.document.elementById("t") as TextElement;

Future<CanvasController> show(WidgetTester tester, CanvasController c) async {
  addTearDown(c.dispose);
  setTestScreen(tester, const Size(3200, 600));
  await tester.pumpWidget(canvasApp(ListenableBuilder(
      listenable: c,
      builder: (context, _) => AnimationPanel(controller: c, height: 520))));
  await tester.pumpAndSettle();
  return c;
}

void main() {
  test("the settings panel's new leaving is the one the Chain shows", () {
    var c = make();
    addTearDown(c.dispose);
    c.applyTextAnimation(text(c), TextAnimationPreset.fadeIn);
    expect(c.ownTabOf(text(c)), MotionKind.arrive);
    c.applyTextExit(text(c), TextAnimationPreset.fadeIn);
    var (leave, _) = ownClipOf(text(c), MotionKind.leave)!;
    expect(c.pickedMotion, leave.id);
    expect(c.ownTabOf(text(c)), MotionKind.leave);
  });

  testWidgets("set up from the tabs: an arrival, then a leaving",
      (tester) async {
    var c = await show(tester, make());
    expect(find.byKey(const ValueKey("ownTabs")), findsOneWidget);
    expect(c.ownTabOf(text(c)), MotionKind.arrive,
        reason: "nothing yet: its arrival, to set up");
    expect(find.byKey(const ValueKey("ownTabPresetFamily")), findsOneWidget);
    tester
        .widget<StudioDrop<String>>(
            find.byKey(const ValueKey("ownTabPresetFamily")))
        .onChanged("Slide");
    await tester.pumpAndSettle();
    expect(text(c).animation.preset.family, TextAnimationFamily.slide);
    tester
        .widget<StudioDrop<TextAnimationPreset>>(
            find.byKey(const ValueKey("ownTabPreset")))
        .onChanged(TextAnimationPreset.slideUp);
    await tester.pumpAndSettle();
    expect(ownClipOf(text(c), MotionKind.arrive), isNotNull);
    expect(find.byKey(const ValueKey("motionZone-Arrive · Slide up")),
        findsOneWidget);
    // The leaving, from its tab: None, so its Preset to set it up.
    await tester.tap(find.byKey(const ValueKey("ownTab-leave")));
    await tester.pumpAndSettle();
    expect(c.ownTabOf(text(c)), MotionKind.leave);
    expect(find.byKey(const ValueKey("motionTimingCard")), findsNothing,
        reason: "no clip yet: not the arrival's cards");
    tester
        .widget<StudioDrop<String>>(
            find.byKey(const ValueKey("ownTabPresetFamily")))
        .onChanged("Fade");
    await tester.pumpAndSettle();
    var (leave, _) = ownClipOf(text(c), MotionKind.leave)!;
    expect(c.pickedMotion, leave.id);
    expect(
        find.byKey(ValueKey("motionZone-Leave · "
            "${c.ownPresetLabel(text(c), MotionKind.leave)}")),
        findsOneWidget);
    // Back to the arrival: its cards again.
    await tester.tap(find.byKey(const ValueKey("ownTab-arrive")));
    await tester.pumpAndSettle();
    var (arrive, _) = ownClipOf(text(c), MotionKind.arrive)!;
    expect(c.pickedMotion, arrive.id);
    expect(find.byKey(const ValueKey("motionTimingCard")), findsOneWidget);
    expect(
        find.ancestor(
            of: find.byKey(const ValueKey("motionTimingCard")),
            matching: find.byType(ChainGroupColour)),
        findsOneWidget,
        reason: "the arrival's, in its colour");
    expect(tester.takeException(), isNull);
  });

  testWidgets("the loop: its preset and its style, with no clip",
      (tester) async {
    var c = await show(tester, make());
    await tester.tap(find.byKey(const ValueKey("ownTab-loop")));
    await tester.pumpAndSettle();
    tester
        .widget<StudioDrop<String>>(
            find.byKey(const ValueKey("ownTabPresetFamily")))
        .onChanged("Motion");
    await tester.pumpAndSettle();
    tester
        .widget<StudioDrop<LoopPreset>>(
            find.byKey(const ValueKey("ownTabPreset")))
        .onChanged(LoopPreset.float);
    await tester.pumpAndSettle();
    expect(text(c).animation.loop.preset, LoopPreset.float);
    expect(
        find.byKey(const ValueKey("motionZone-Loop · Float")), findsOneWidget);
    expect(find.byKey(const ValueKey("ownStyleCard")), findsOneWidget);
    // Taken away: its tab says None.
    tester
        .widget<StudioDrop<String>>(
            find.byKey(const ValueKey("ownTabPresetFamily")))
        .onChanged("");
    await tester.pumpAndSettle();
    expect(c.ownPresetLabel(text(c), MotionKind.loop), "None");
    expect(find.byKey(const ValueKey("ownStyleCard")), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets("emphases: a fourth tab, adding them at the playhead",
      (tester) async {
    var c = await show(tester, make());
    expect(find.byKey(const ValueKey("ownTab-emphasis")), findsOneWidget);
    expect(c.ownPresetLabel(text(c), MotionKind.emphasis), "None");
    await tester.tap(find.byKey(const ValueKey("ownTab-emphasis")));
    await tester.pumpAndSettle();
    expect(c.ownTabOf(text(c)), MotionKind.emphasis);
    c.frame = 48;
    tester
        .widget<StudioDrop<EmphasisPreset?>>(
            find.byKey(const ValueKey("ownTabEmphasis")))
        .onChanged(EmphasisPreset.pulse);
    await tester.pumpAndSettle();
    var all = c.emphasesOf(text(c));
    expect(all, hasLength(1));
    expect(all.single.$2.start, closeTo(2, 1e-9), reason: "at the playhead");
    expect(c.pickedMotion, all.single.$1.id, reason: "picked to set");
    expect(c.ownTabOf(text(c)), MotionKind.emphasis);
    expect(c.ownPresetLabel(text(c), MotionKind.emphasis), "Pulse");
    c.frame = 96;
    tester
        .widget<StudioDrop<EmphasisPreset?>>(
            find.byKey(const ValueKey("ownTabEmphasis")))
        .onChanged(EmphasisPreset.glow);
    await tester.pumpAndSettle();
    expect(c.ownPresetLabel(text(c), MotionKind.emphasis), "2 of them");
    expect(tester.takeException(), isNull);
  });

  test("a family picked: the first of it, or as it is where it is one", () {
    var pair = PresetPair(textPresetOptions(), TextAnimationPreset.slideUp,
        TextAnimationPreset.none);
    expect(pair.family, "Slide");
    expect(pair.kinds.every((o) => o.family == "Slide"), isTrue);
    expect(pair.inFamily("Slide"), TextAnimationPreset.slideUp);
    expect(pair.inFamily("Fade").family, TextAnimationFamily.fade);
    expect(pair.inFamily(""), TextAnimationPreset.none);
    expect(pair.families.length, lessThan(pair.options.length),
        reason: "a shorter list");
  });

  // the owner, 2026-11-12: an own preset in a card or two; the rest behind More.
  testWidgets(
      "an own arrival: its launch and place behind More; its clip's "
      "settings behind Clip settings", (tester) async {
    var c = make();
    c.applyTextAnimation(text(c), TextAnimationPreset.fadeIn);
    await show(tester, c);
    expect(find.byKey(const ValueKey("motionTimingCard")), findsOneWidget);
    expect(find.byKey(const ValueKey("motionLaunchCard")), findsNothing);
    expect(find.byKey(const ValueKey("motionClipsPack")), findsNothing);
    await tester.tap(find.byKey(const ValueKey("chainGroupMore")));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey("motionLaunchCard")), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey("motionClipsMore")));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey("motionClipsPack")), findsOneWidget);
    // Shut again for the next.
    await tester.ensureVisible(find.byKey(const ValueKey("chainGroupMore")));
    await tester.tap(find.byKey(const ValueKey("chainGroupMore")));
    c.toggleClipSettings("t");
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  // the owner, 2026-11-12: the filter works across the whole Chain.
  testWidgets("the filter turns the tabs, and a tab the filter",
      (tester) async {
    var c = make();
    c.applyTextAnimation(text(c), TextAnimationPreset.fadeIn);
    c.applyTextExit(text(c), TextAnimationPreset.fadeIn);
    addTearDown(() => c.chainPhase = null);
    await show(tester, c);
    c.showPhase("t", MotionPhase.arrive);
    await tester.pumpAndSettle();
    expect(c.ownTabOf(text(c)), MotionKind.arrive);
    expect(find.byKey(const ValueKey("motionTimingCard")), findsOneWidget);
    c.showPhase("t", MotionPhase.leave);
    await tester.pumpAndSettle();
    expect(c.ownTabOf(text(c)), MotionKind.leave);
    // A tab picked with a filter on: the filter follows.
    await tester.tap(find.byKey(const ValueKey("ownTab-arrive")));
    await tester.pumpAndSettle();
    expect(c.chainPhase, MotionPhase.arrive);
    // Independent: not the preset's cards.
    c.showPhase("t", MotionPhase.free);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey("motionTimingCard")), findsNothing);
    c.showPhase("t", null);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey("motionTimingCard")), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
