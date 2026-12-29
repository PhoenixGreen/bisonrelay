import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leak_tracker_flutter_testing/leak_tracker_flutter_testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bruig/plugin_system/canvas/canvas_preferences.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/background_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/sidebar_layout.dart';
import 'package:bruig/plugin_system/canvas/render/picture_shaders.dart';
import 'package:bruig/plugin_system/canvas/render/render_caches.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/screen/canvas_screen.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/adjustment_settings.dart'
    show forgetHistograms;
import 'package:bruig/plugin_system/canvas/ui/settings/panel_kit.dart';

import 'canvas_app.dart';
import 'canvas_audio_fake.dart';
import 'canvas_sidebar_host.dart';
import 'element_samples.dart';

// leak_workloads.dart is what the leak tests do under Flutter's leak
// tracker (canvas_leaks_editor_test.dart, canvas_leaks_settings_test.dart):
// nothing a workload made may be left undisposed -- painters, notifiers,
// pictures. A check found 3,114 text painters a session dropped undisposed,
// three of the controller's notifiers never disposed, and caches that kept
// every sound the clip editor opened.
//
// Each file runs its workload once untracked first (setUpLeakTests), so
// what lives as long as the app (the preset stores, a few module-level
// notifiers) is made then and not counted; the render caches, which keep
// painters on purpose, are emptied before a tracked test ends. Each runs
// alone (test_bundles/generate.dart): leak tracking, once on, is on for the
// whole process.
//
// Where each leak was made is not recorded, which costs as long again as
// the workload: set LEAK_TRACES to anything to have a leak found say where.

/// slowYet names the samples left out of the page until they play at a
/// usable speed, each with why.
const slowYet = <String, String>{};

/// leaksYet names the samples left out of the page while drawing them
/// leaves something undisposed, each with what.
const leaksYet = <String, String>{};

/// everything is a page with one of every kind of element, its sorts and
/// filled-in versions; not the 3D character, whose scene a test cannot make.
/// A picture of layers is drawn at a quarter of its size: its layers are
/// worked out a pixel at a time, which at its own size takes seconds a
/// frame, and the same code runs whatever the size. A filled background is
/// drawn at a quarter of the page for the same reason: its glow, blur and
/// layers are worked over every pixel of every frame. With [onePerKind],
/// only the first sample of each kind, or with [asUsed] too, the last: the
/// one filled in, where a kind has one. With it, the ids of the elements the
/// editor picks: the first of each kind and each filled in, since the other
/// sorts of a kind (each chart, each synth module) show what the first does
/// when picked.
(CanvasDocument, Set<String>) everything(
    {bool onePerKind = false, bool asUsed = false}) {
  var doc = const CanvasDocument(frames: 96, frameRate: 24);
  var k = 0;
  var kinds = <ElementKind>{};
  var picked = <String>{};
  var filled = filledSamples();
  var samples = [...elementSamples(), ...filled];
  for (var (i, (name, e)) in (asUsed ? samples.reversed : samples).indexed) {
    if (e.kind == ElementKind.character3d) continue;
    if (slowYet.containsKey(name) || leaksYet.containsKey(name)) continue;
    var first = kinds.add(e.kind);
    if (onePerKind && !first) continue;
    var side = (e is ImageElement && e.stack.length > 1) ||
            (e is BackgroundElement && e.spec.layers.isNotEmpty)
        ? 0.25
        : 1.0;
    var id = "e${k++}";
    if (first || !asUsed && i >= samples.length - filled.length) {
      picked.add(id);
    }
    doc = doc.addElement(e.rebase(e.base.copyWith(
        id: id,
        x: 40.0 + (k % 8) * 150,
        y: 40.0 + (k ~/ 8) * 120,
        width: e.base.width * side,
        height: e.base.height * side)));
  }
  return (doc, picked);
}

/// editor opens the whole editor, picks elements in turn (see [everything]),
/// plays a second, undoes and redoes, and shuts it. Each frame draws the
/// whole page, so picking costs as the samples times those picked; with
/// [onePerKind] (see [everything]) a sixth as long.
Future<void> editor(WidgetTester tester, {bool onePerKind = false}) async {
  SharedPreferences.setMockInitialValues({});
  CanvasScreen.framedForTest = (page) => page;
  setTestScreen(tester, const Size(1600, 1000));
  var (page, picked) = everything(onePerKind: onePerKind);
  var controller = CanvasController(page, audioEngine: FakeEngine({}));
  var prefs = CanvasPreferences()
    ..timeline = true
    ..sidebars = const SidebarLayout(mode: SidebarMode.hidden);
  await tester.pumpWidget(canvasApp(const CanvasScreen(), prefs: prefs, extra: [
    ChangeNotifierProvider<CanvasController>.value(value: controller),
  ]));
  await tester.pump(const Duration(milliseconds: 500));
  for (var e in controller.document.elements) {
    if (!picked.contains(e.id)) continue;
    controller.selectOnly(e.id);
    await tester.pump(const Duration(milliseconds: 16));
  }
  controller.play();
  for (var i = 0; i < 24; i++) {
    await tester.pump(const Duration(milliseconds: 42));
  }
  controller.pause();
  controller.undo();
  controller.redo();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  controller.dispose();
  prefs.dispose();
  CanvasScreen.framedForTest = null;
  clearRenderCaches();
}

/// settings opens every element's settings, every section open, in turn,
/// with a picture's shaders loaded, so its Actions' tiles draw its
/// adjustments and textures as the editor would. Without [layeredActions],
/// a picture of layers shows its Actions shut: each of their tiles draws the
/// whole picture, and a plain picture's show them made and let go of all
/// the same. With [onePerKind], one element of each kind, the one filled
/// in where there is one (see [everything]).
Future<void> settings(WidgetTester tester,
    {bool layeredActions = true, bool onePerKind = false}) async {
  await tester
      .runAsync(() => Future.wait([for (var s in pictureShaders) s.load()]));
  SharedPreferences.setMockInitialValues({});
  CanvasSection.openAll = true;
  var controller = CanvasController(
      everything(onePerKind: onePerKind, asUsed: onePerKind).$1,
      audioEngine: FakeEngine({}));
  await pumpCanvasApp(tester, designSidebar(controller),
      size: const Size(420, 1000));
  for (var e in controller.document.elements) {
    controller.selectOnly(e.id);
    if (!layeredActions && e is ImageElement && e.stack.length > 1) {
      // Laid out, not yet painted: shut before a tile is drawn.
      await tester.pump(null, EnginePhase.layout);
      tester
          .widget<InkWell>(find.byKey(const ValueKey("section-image.actions")))
          .onTap!();
    }
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  controller.dispose();
  CanvasSection.openAll = false;
  clearRenderCaches();
  // The tiles and histograms outlast the panel on purpose; they go with the
  // Canvas page, which this workload never shows.
  TileSnapshot.letGo();
  forgetHistograms();
}

/// setUpLeakTests turns the leak tracker on and makes two tests: [warm]
/// run untracked, then [workload] tracked, named [tracked].
void setUpLeakTests(
    {required WidgetTesterCallback warm,
    required String tracked,
    required WidgetTesterCallback workload}) {
  LeakTesting.enable();
  var all = LeakTesting.settings.withTrackedAll();
  if (Platform.environment["LEAK_TRACES"]?.isNotEmpty ?? false) {
    all = all.withCreationStackTrace();
  }
  // No test here reads semantics.
  testWidgets(
      "first, untracked: what lasts the app's life is made",
      experimentalLeakTesting: LeakTesting.settings.withIgnoredAll(),
      semanticsEnabled: false,
      warm);
  testWidgets(
      tracked, experimentalLeakTesting: all, semanticsEnabled: false, workload);
}
