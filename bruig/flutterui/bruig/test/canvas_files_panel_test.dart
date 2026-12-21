import 'dart:io';

import 'support/canvas_app.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/canvas_preferences.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_storage.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/sidebar/files_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Every one of these pumps a widget over real files, which needs the
// runAsync/pump cycle in [idle] rather than pumpAndSettle: testWidgets runs in
// a fake-async zone, a dart:io future completes on the real loop, and its
// continuation is a microtask in the fake one -- so each step of an I/O chain
// needs one turn of each. pumpAndSettle on its own hangs forever on the
// panel's loading spinner, with no error at all.
//
// canvas_files_panel_test.dart is about the Files sidebar being the same thing
// as the post library's, which is what it is meant to look like: a list of the
// reader's own documents, the things you can do to one on its row, and the
// things that make new ones along the bottom.
//
// The one that matters most is the row button. A Tooltip anywhere inside a
// reorderable row is an overlay that gets re-attached mid-layout when the row
// moves, and the sidebar is replaced by a red error box -- a crash the post
// library has already been through once. There is a test here that nothing in
// a row owns one.

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp("canvas_files_panel_test");
    CanvasStorage.rootOverride = root.path;
    // The panel remembers which folder it is in, which goes through the
    // preference store.
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() async {
    CanvasStorage.rootOverride = null;
    if (await root.exists()) await root.delete(recursive: true);
  });

  /// idle turns the real event loop and the fake one alternately, which is
  /// what a widget test over real file I/O needs (see the note at the top),
  /// until the panel's listing has come and a few turns more for what
  /// follows from it.
  Future<void> idle(WidgetTester tester) async {
    await pumpUntil(tester,
        () => find.byType(CircularProgressIndicator).evaluate().isEmpty);
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 4)));
      await tester.pump();
    }
  }

  Future<CanvasController> pump(
    WidgetTester tester, {
    List<String> canvases = const [],
    List<String> folders = const [],
    CanvasController? controller,
    void Function(String folder, String name)? onNew,
    CanvasPreferences? prefs,
    double? height,
  }) async {
    // Written on the real loop: this is a real directory.
    await tester.runAsync(() async {
      for (var folder in folders) {
        await CanvasStorage.createFolder(folder);
      }
      for (var name in canvases) {
        await CanvasStorage.save("", name, CanvasDocument(title: name));
      }
    });

    var it = controller ?? CanvasController(const CanvasDocument());
    addTearDown(it.dispose);

    setTestScreen(tester, const Size(420, 900));

    await tester.pumpWidget(canvasApp(
        SizedBox(
            width: 300,
            height: height,
            child: CanvasFilesPanel(
                controller: it,
                onOpen: (f, n) async {},
                onPublish: (f, n) {},
                onNew: (f, n) async => onNew?.call(f, n))),
        prefs: prefs ?? CanvasPreferences()));
    await idle(tester);
    return it;
  }

  testWidgets("a saved canvas offers Save now beside Open", (tester) async {
    // The autosave is three seconds of quiet away and leaving the canvas
    // saves it, but both of those are invisible. A button that says the work
    // is on disk is worth more than being told that it will be.
    // Disposed by pump, which takes ownership of whatever it is handed.
    var controller = CanvasController(const CanvasDocument(title: "Plan"));
    controller.folder = "";
    controller.name = "Plan";

    await pump(tester, canvases: ["Plan"], controller: controller);
    expect(byTip("Saved"), findsOneWidget,
        reason: "nothing to write yet, and it says so");
    expect(byTip("Save now"), findsNothing);

    controller.apply(const CanvasDocument(title: "Plan", frames: 40));
    await pumpUntil(tester, () => byTip("Save now").evaluate().isNotEmpty);
    expect(byTip("Save now"), findsOneWidget);

    await tester.tap(byTip("Save now"));
    await pumpUntil(tester, () => !controller.dirty);
    await pumpUntil(tester, () => byTip("Saved").evaluate().isNotEmpty);
    expect(controller.dirty, isFalse);
    expect(byTip("Saved"), findsOneWidget);
  });

  testWidgets("and a canvas with no file of its own offers Save canvas",
      (tester) async {
    // Which is Save As: there is nowhere to write to yet, so the press has a
    // question to ask before it can do anything.
    await pump(tester);
    expect(find.text("Save canvas"), findsOneWidget);
    expect(byTip("Save now"), findsNothing);
    expect(byTip("Saved"), findsNothing);
  });

  testWidgets("the folder you were in is where you come back to",
      (tester) async {
    // Being put at the top of the library every time is being made to walk
    // back into the folder you were working in. The writing library has
    // behaved this way for a while.
    var prefs = CanvasPreferences();
    addTearDown(prefs.dispose);
    await pump(tester, folders: ["Season"], prefs: prefs);

    await tester.tap(find.text("Season"));
    await idle(tester);
    expect(prefs.filesFolder, "Season");
    expect(find.byIcon(Icons.arrow_back), findsOneWidget);

    // A fresh panel, the way the sidebar builds one when the tab has been
    // away long enough to be thrown out. Pumped over something else first, or
    // the same State is kept and never asked the question.
    await tester.pumpWidget(const SizedBox());
    await idle(tester);
    await pump(tester, folders: ["Season"], prefs: prefs);
    expect(find.byIcon(Icons.arrow_back), findsOneWidget,
        reason: "opened inside the folder it was left in");

    // And out again, which is also remembered.
    await tester.tap(find.byIcon(Icons.arrow_back));
    await idle(tester);
    expect(prefs.filesFolder, "");
  });

  testWidgets("a folder that has gone since is not somewhere to be stuck",
      (tester) async {
    // Renamed or deleted from another window, or from this one before it was
    // remembered. An empty listing is not proof on its own, so the top level
    // is asked whether the folder is still there.
    var prefs = CanvasPreferences();
    addTearDown(prefs.dispose);
    prefs.filesFolder = "Gone";
    await pump(tester,
        folders: ["Season"], canvases: ["Match plan"], prefs: prefs);

    expect(find.byIcon(Icons.arrow_back), findsNothing);
    expect(find.text("Season"), findsOneWidget,
        reason: "the top of the library, not an empty folder");
    expect(prefs.filesFolder, "");
  });

  testWidgets("the things that make something new are along the bottom",
      (tester) async {
    // A saved canvas is open, so the first chip is the one that makes another.
    // With an unsaved one it is Save instead -- see below.
    var saved = CanvasController(const CanvasDocument());
    saved.name = "Match plan";
    await pump(tester, canvases: ["Match plan"], controller: saved);

    expect(find.text("New canvas"), findsOneWidget);
    // Icons only, so they are found by what they say on hover rather than by
    // a label they do not carry.
    expect(byTip("New folder"), findsOneWidget);
    expect(byTip("Open a canvas from a file"), findsOneWidget);

    // They are below the list, which is the thing somebody came here to read.
    var list = tester.getBottomLeft(find.text("Match plan")).dy;
    expect(tester.getTopLeft(find.text("New canvas")).dy, greaterThan(list));
  });

  testWidgets("squeezed short, it keeps its buttons and never overflows",
      (tester) async {
    // A short panel (the panel stack lets it go to 80 px) once overflowed
    // by 7 px: the folder row and the buttons alone are taller than that.
    for (var height in [60.0, 80.0, 120.0, 159.0]) {
      var c = CanvasController(const CanvasDocument());
      c.name = "Plan";
      // A fresh panel each time (the same State would keep its folder).
      await tester.pumpWidget(const SizedBox());
      await idle(tester);
      // Inside a folder, so the folder row is there too.
      var prefs = CanvasPreferences()..filesFolder = "Season";
      addTearDown(prefs.dispose);
      await pump(tester,
          canvases: ["Plan"],
          folders: ["Season"],
          controller: c,
          height: height,
          prefs: prefs);
      expect(tester.takeException(), isNull, reason: "at $height px");
      expect(find.byIcon(Icons.arrow_back), findsOneWidget,
          reason: "the way out of the folder stays at $height px");
      expect(find.byType(ReorderableListView), findsNothing,
          reason: "no room for the list at $height px");
      expect(find.text("New canvas"), findsOneWidget,
          reason: "the buttons stay at $height px");
    }
    var c = CanvasController(const CanvasDocument());
    c.name = "Plan";
    await tester.pumpWidget(const SizedBox());
    await idle(tester);
    // At the top of the library, where "Plan" is: the panels above left
    // "Season" remembered.
    var top = CanvasPreferences()..filesFolder = "";
    addTearDown(top.dispose);
    await pump(tester,
        canvases: ["Plan"], controller: c, height: 220, prefs: top);
    expect(tester.takeException(), isNull);
    expect(find.byType(ReorderableListView), findsOneWidget,
        reason: "with room, the list is back");
  });

  testWidgets("the toolbar that was above the list is gone", (tester) async {
    // Save, Save as and Refresh between them: a canvas saves itself, Duplicate
    // is Save as, and a listing that reads the directory every time it is
    // shown has nothing to refresh from.
    await pump(tester, canvases: ["Match plan"]);
    expect(find.text("Save"), findsNothing);
    expect(byTip("Save as a new canvas"), findsNothing);
    expect(byTip("Refresh the list"), findsNothing);
    // New folder is still here, but at the bottom with the rest of the
    // things that make something: the toolbar it used to sit on is gone.
    expect(tester.getTopLeft(byTip("New folder")).dy,
        greaterThan(tester.getBottomLeft(find.text("Match plan")).dy));
  });

  testWidgets("a canvas with nowhere to save itself is offered a Save",
      (tester) async {
    // The one case autosave cannot cover: a canvas started from a preset has
    // never been saved, so there is no file for it to write itself to.
    var element =
        ShapeElement(const ElementBase(id: "s", width: 10, height: 10));
    var unsaved = CanvasController(const CanvasDocument().addElement(element));
    unsaved.beginInteraction();
    unsaved.replaceElement(element.withBase(x: 20));
    unsaved.endInteraction();

    expect(unsaved.name, isNull);
    expect(unsaved.dirty, isTrue);

    await pump(tester, controller: unsaved);
    // In place of New canvas, not beside it: a canvas with no file behind it
    // has one thing that needs doing, and it is not making another canvas.
    expect(find.text("Save canvas"), findsOneWidget);
    expect(find.text("New canvas"), findsNothing);
  });

  testWidgets("the Save chip is only there when there is no file to save to",
      (tester) async {
    var saved = CanvasController(const CanvasDocument());
    saved.name = "Match plan";
    await pump(tester, canvases: ["Match plan"], controller: saved);
    expect(find.text("Save canvas"), findsNothing,
        reason: "a named canvas saves itself");
    expect(find.text("New canvas"), findsOneWidget);
  });

  testWidgets("a row's button is vertical, and owns no overlay",
      (tester) async {
    await pump(tester, canvases: ["Match plan", "Team sheet"]);

    expect(find.byIcon(Icons.more_vert), findsNWidgets(2));
    expect(find.byIcon(Icons.more_horiz), findsNothing);

    // The crash guard. A Tooltip inside a reorderable row is an OverlayPortal
    // whose child is re-attached mid-layout when the row moves, and the
    // framework refuses -- see files_panel's own note, and the post library's.
    expect(
        find.descendant(
            of: find.byType(ReorderableListView),
            matching: find.byType(Tooltip)),
        findsNothing);
  });

  testWidgets("the list says how to move a row, once", (tester) async {
    await pump(tester, canvases: ["Match plan", "Team sheet"]);
    expect(find.textContaining("press and hold", findRichText: true),
        findsNothing);
    expect(find.text("Press and hold a row's ⋮ to move it"), findsOneWidget);
  });

  testWidgets("one canvas is not worth explaining a reorder for",
      (tester) async {
    await pump(tester, canvases: ["Match plan"]);
    expect(find.text("Press and hold a row's ⋮ to move it"), findsNothing);
  });

  testWidgets("the row menu opens on a tap and offers the row's actions",
      (tester) async {
    await pump(tester, canvases: ["Match plan"]);
    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();

    for (var item in ["Publish…", "Duplicate", "Rename…", "Delete"]) {
      expect(find.text(item), findsOneWidget, reason: item);
    }
  });

  testWidgets(
      "the open canvas deleted is still held, as work never saved, and not "
      "written back", (tester) async {
    // Rename and move told the editor where its canvas had gone; delete
    // told it nothing, so the next save wrote the deleted file back.
    var c = CanvasController(const CanvasDocument(title: "A"));
    await tester.runAsync(() => c.saveAs("", "A"));
    await pump(tester, controller: c);
    expect(find.text("A"), findsWidgets);

    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text("Delete"));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Delete").last);
    await idle(tester);
    expect(await tester.runAsync(() => CanvasStorage.exists("", "A")), isFalse);

    c.apply(const CanvasDocument(title: "A", frames: 40));
    await tester.runAsync(() => c.save());
    expect(await tester.runAsync(() => CanvasStorage.exists("", "A")), isFalse,
        reason: "not written back by the next save");
    expect([c.folder, c.name], [null, null],
        reason: "it has nowhere to be saved now");
    expect(c.dirty, isTrue, reason: "what is open is on disk nowhere");
    expect(c.document.frames, 40, reason: "the work itself is kept");
  });

  testWidgets("a folder is offered only what a folder can do", (tester) async {
    await pump(tester, folders: ["Plans"]);
    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();

    expect(find.text("Delete"), findsOneWidget);
    expect(find.text("Rename…"), findsOneWidget,
        reason: "a folder can be renamed, with everything in it");
    expect(find.text("Duplicate"), findsNothing,
        reason: "there is no duplicating a folder here");
  });

  testWidgets("a folder can be moved like anything else", (tester) async {
    // Folders were listed first and left there. They are listed first only
    // until somebody says otherwise, and dragging one is exactly that.
    await pump(tester, canvases: ["Match plan"], folders: ["Plans"]);

    var list =
        tester.widget<ReorderableListView>(find.byType(ReorderableListView));
    expect(list.itemCount, 2);

    // Both rows carry a drag listener, the folder included.
    expect(find.byType(ReorderableDelayedDragStartListener), findsNWidgets(2));
  });

  testWidgets("the order that comes back names folders apart from canvases",
      (tester) async {
    // A folder and a canvas can share a name. In the order file they must not
    // share a line, or one takes the other's place.
    var folder = const CanvasEntry(name: "Plans", folder: "", isFolder: true);
    var document =
        const CanvasEntry(name: "Plans", folder: "", isFolder: false);
    expect(CanvasStorage.orderKeyFor(folder),
        isNot(CanvasStorage.orderKeyFor(document)));
    expect(CanvasStorage.orderKeyFor(document), "Plans",
        reason: "a bare name has always meant a canvas, and still does");
  });

  test("a folder is renamed with everything in it", () async {
    await CanvasStorage.createFolder("Plans");
    await CanvasStorage.save(
        "Plans", "Match plan", const CanvasDocument(title: "Match plan"));

    expect(await CanvasStorage.renameFolder("Plans", "Season"), isTrue);
    expect(await CanvasStorage.load("Season", "Match plan"), isNotNull,
        reason: "what was in it came too");
    expect(await CanvasStorage.load("Plans", "Match plan"), isNull);
  });

  test("a folder is not renamed onto one that exists", () async {
    // It would merge the two with no way back.
    await CanvasStorage.createFolder("Plans");
    await CanvasStorage.createFolder("Season");
    expect(await CanvasStorage.renameFolder("Plans", "Season"), isFalse);
    expect(await CanvasStorage.list(""), hasLength(2));
  });

  group("moving a canvas", () {
    test("it lands in the folder it was sent to", () async {
      await CanvasStorage.createFolder("Plans");
      await CanvasStorage.save(
          "", "Match plan", const CanvasDocument(title: "Match plan"));

      expect(await CanvasStorage.move("", "Match plan", "Plans"), isTrue);
      expect(await CanvasStorage.load("Plans", "Match plan"), isNotNull);
      expect(await CanvasStorage.load("", "Match plan"), isNull);
    });

    test("and comes back out again", () async {
      await CanvasStorage.createFolder("Plans");
      await CanvasStorage.save("Plans", "Match plan", const CanvasDocument());

      expect(await CanvasStorage.move("Plans", "Match plan", ""), isTrue);
      expect(await CanvasStorage.load("", "Match plan"), isNotNull);
    });

    test("it will not write over one already there", () async {
      // The only way a move can destroy anything, and there is nothing to undo
      // it with.
      await CanvasStorage.createFolder("Plans");
      await CanvasStorage.save(
          "", "Match plan", const CanvasDocument(title: "mine"));
      await CanvasStorage.save(
          "Plans", "Match plan", const CanvasDocument(title: "theirs"));

      expect(await CanvasStorage.move("", "Match plan", "Plans"), isFalse);
      expect((await CanvasStorage.load("Plans", "Match plan"))!.title, "theirs",
          reason: "the one that was there is untouched");
      expect(await CanvasStorage.load("", "Match plan"), isNotNull,
          reason: "and so is the one that stayed");
    });

    test("moving somewhere it already is does nothing and says so", () async {
      await CanvasStorage.save("", "Match plan", const CanvasDocument());
      expect(await CanvasStorage.move("", "Match plan", ""), isTrue);
      expect(await CanvasStorage.load("", "Match plan"), isNotNull);
    });

    test("the folders offered are the ones that exist", () async {
      await CanvasStorage.createFolder("Plans");
      await CanvasStorage.createFolder("Archive");
      await CanvasStorage.save("", "Match plan", const CanvasDocument());

      expect(await CanvasStorage.folderNames(), ["Archive", "Plans"],
          reason: "and not the loose canvases beside them");
    });

    testWidgets("a canvas is offered somewhere to go", (tester) async {
      await pump(tester, canvases: ["Match plan"], folders: ["Plans"]);
      // The last row: folders are listed before canvases until somebody drags
      // one, so the first button belongs to the folder.
      await tester.tap(find.byIcon(Icons.more_vert).last);
      await tester.pumpAndSettle();
      expect(find.text("Move to…"), findsOneWidget);
    });

    testWidgets("a folder is not: the library is one level deep",
        (tester) async {
      await pump(tester, folders: ["Plans"]);
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      expect(find.text("Move to…"), findsNothing);
    });
  });
}
