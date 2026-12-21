part of '../canvas_controller.dart';

// The 3D Character Studio, which takes the page from the canvas: opening it
// for a character on the canvas or a new one, and what it kept written back
// to every copy when it closes. Part of CanvasController: its fields
// (studio3dOpen, studio3dElement) are in canvas_controller.dart.

extension CanvasStudio3d on CanvasController {
  /// studio3dDesign is the character the Studio opens with:
  /// [studio3dElement]'s, or null for a new one.
  CharacterDesign? get studio3dDesign {
    var id = studio3dElement;
    var e = id == null ? null : _elementAnywhere(id);
    return e is Character3dElement ? e.design : null;
  }

  /// openStudio3d gives the page to the Character Studio: to change
  /// [element], a 3D character on the canvas, or to make a new character.
  void openStudio3d({String? element}) {
    pause();
    studio3dElement = element;
    studio3dOpen.value = true;
  }

  /// studio3dPerformance is what [studio3dElement] does in its scene, for
  /// the Studio's Test step to try; null where it was opened for none.
  CharacterPerformance? get studio3dPerformance {
    var id = studio3dElement;
    var e = id == null ? null : _elementAnywhere(id);
    return e is Character3dElement ? e.performance : null;
  }

  /// closeStudio3d gives the page back to the canvas. With [kept], every
  /// copy of the character on the canvas, and the element it was opened
  /// for, is made as the Studio kept it; with [performance], that element
  /// does it in its scene as the Test step left it. One step to undo.
  void closeStudio3d(
      [CharacterDesign? kept, CharacterPerformance? performance]) {
    var opened = studio3dElement;
    studio3dElement = null;
    studio3dOpen.value = false;
    if (kept == null && performance == null) return;
    var before = _document;
    // Each copy of the character made as it now is where it is: in its own
    // scene or on the master. An element's id is only its scene's own (a
    // game may have a "vivi" in every scene), so a copy is never written
    // back by id alone. Only the one the Studio was opened for, on the
    // canvas being edited, takes [performance].
    var changed = false;
    List<CanvasElement> remade(List<CanvasElement> list, {required bool here}) {
      var out = <CanvasElement>[];
      for (var e in list) {
        if (e is! Character3dElement) {
          out.add(e);
          continue;
        }
        var mine = here && e.id == opened;
        if (!mine &&
            (kept == null || e.design.id.isEmpty || e.design.id != kept.id)) {
          out.add(e);
          continue;
        }
        var made = kept == null ? e : e.copyWith(design: kept);
        if (mine && performance != null) made = made.performing(performance);
        // Named for the character, unless it was named for itself.
        CanvasElement next = made;
        if (kept != null &&
            (e.base.name.isEmpty || e.base.name == e.design.name)) {
          next = made.rebase(made.base.copyWith(name: kept.name));
        }
        changed = true;
        out.add(next);
      }
      return out;
    }

    var doc = before.copyWith(elements: remade(before.elements, here: true));
    for (var (i, scene) in before.allScenes.indexed) {
      if (!before.editingMaster && i == before.at) continue;
      doc = doc.withScene(
          i, scene.copyWith(elements: remade(scene.elements, here: false)));
    }
    if (before.master case var m? when !before.editingMaster) {
      doc = doc.copyWith(
          master: m.copyWith(elements: remade(m.elements, here: false)));
    }
    if (!changed) return;
    // Made as any edit is, so it is one step to undo, and the Cast's members
    // follow: a copy made as the character now is takes its member along,
    // and the member every other copy.
    apply(doc);
  }

  /// _elementAnywhere is element [id] in this scene, the master, or another.
  CanvasElement? _elementAnywhere(String id) {
    var doc = _document;
    for (var e in [
      ...doc.elements,
      ...?doc.master?.elements,
      for (var sc in doc.allScenes) ...sc.elements,
    ]) {
      if (e.id == id) return e;
    }
    return null;
  }

  /// placeCharacter3d puts library character [design] in the scene, at
  /// [center] or in the middle, picked: one step to undo.
  void placeCharacter3d(CharacterDesign design, {Offset? center}) {
    var made = newElement(ElementKind.character3d, _document, center: center)
        as Character3dElement;
    addElement(made
        .copyWith(design: design)
        .rebase(made.base.copyWith(name: design.name)));
  }
}
