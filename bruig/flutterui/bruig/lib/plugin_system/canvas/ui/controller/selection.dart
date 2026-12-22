part of '../canvas_controller.dart';

// The selection: which elements are picked on the canvas, and which clips
// on the timeline, wherever they are. Picking something else is also how a
// drawing's editing ends (see vectors.dart). Part of CanvasController: its
// fields (_selection, _offCanvas, _backgroundSelected) are in
// canvas_controller.dart.

extension CanvasSelection on CanvasController {
  /// isOnlySelected is whether [id] is the one element selected.
  bool isOnlySelected(String id) =>
      _selection.length == 1 && _selection.first == id;

  /// selectAlone selects [id] alone unless it already is the one element
  /// selected, when it leaves the selection as it is: a press on a control
  /// of the element picked keeps what else selectOnly would clear.
  void selectAlone(String id) {
    if (!isOnlySelected(id)) selectOnly(id);
  }

  /// selectOnly selects [id] and nothing else: the background, clips on
  /// another canvas and a player in focus let go of, and a drawing being
  /// edited put down unless it is [id]. A sprite frame open beside the one
  /// drawn on becomes the one drawn on.
  void selectOnly(String id) {
    if (_selection.length == 1 &&
        _selection.first == id &&
        !_backgroundSelected &&
        _offCanvas.isEmpty) {
      return;
    }
    _backgroundSelected = false;
    _offCanvas = const {};
    _selection = {id};
    _leaveVectorIfUnpicked();
    _focusedPlayer = null;
    // One of several sprite frames open together, tapped: drawn on now.
    if (_panelState.frameEditsOthers.any((f) => f.vector == id)) {
      switchSpriteFrameEdit(id);
      return;
    }
    notifyListeners();
  }

  /// selectMany picks out a set at once, for the things that work on several
  /// -- the alignment tools, and a sweep over empty space.
  void selectMany(Set<String> ids) {
    _backgroundSelected = false;
    _offCanvas = const {};
    _selection = {...ids};
    _leaveVectorIfUnpicked();
    _focusedPlayer = null;
    notifyListeners();
  }

  /// toggleSelected adds [id] to the selection, or takes it out if it is
  /// in: Shift and a click on the canvas, a Layers row or a clip.
  void toggleSelected(String id) {
    _backgroundSelected = false;
    _selection = {..._selection};
    _selection.contains(id) ? _selection.remove(id) : _selection.add(id);
    _leaveVectorIfUnpicked();
    notifyListeners();
  }

  /// clipSelection is every clip picked on the timeline: the selection, and
  /// the clips picked on another canvas (another scene's, or the master's
  /// seen from a scene). Those are not in the selection, which is only ever
  /// the canvas in front of the reader, but are lit and moved with the rest.
  Set<String> get clipSelection =>
      _offCanvas.isEmpty ? _selection : {..._selection, ..._offCanvas};

  bool _onCanvas(String id) => _document.indexOf(id) >= 0;

  /// pickClip picks the clip [id] on the timeline, wherever it is -- or,
  /// with [toggle], adds it to what is picked or takes it out.
  void pickClip(String id, {bool toggle = false}) {
    if (_onCanvas(id)) {
      toggle ? toggleSelected(id) : selectOnly(id);
      return;
    }
    if (toggle) {
      var next = {..._offCanvas};
      if (!next.remove(id)) next.add(id);
      _offCanvas = next;
    } else {
      _backgroundSelected = false;
      _focusedPlayer = null;
      _selection = {};
      _offCanvas = {id};
    }
    notifyListeners();
  }

  /// pickedClip is the one clip picked on the timeline from another canvas
  /// -- the master's music, seen from a scene -- when it is the only thing
  /// picked, so its settings can be shown and changed from here.
  CanvasElement? get pickedClip {
    if (_selection.isNotEmpty || _offCanvas.length != 1) return null;
    var id = _offCanvas.single;
    CanvasElement? found;
    _everyElement(_document, (e, _) {
      if (e.id == id) found = e;
      return e;
    });
    return found;
  }

  /// replaceAnywhere changes element [next] wherever it is: here, on the
  /// master or in another scene.
  void replaceAnywhere(CanvasElement next, {bool transient = false}) {
    var doc = _replacedAnywhere(_document, next);
    if (doc == null) return;
    apply(doc, transient: transient);
  }

  /// pickClips picks [ids] on the timeline, wherever each is: a lanes box.
  void pickClips(Set<String> ids) {
    _backgroundSelected = false;
    _focusedPlayer = null;
    _selection = {
      for (var id in ids)
        if (_onCanvas(id)) id
    };
    _offCanvas = {
      for (var id in ids)
        if (!_onCanvas(id)) id
    };
    notifyListeners();
  }
}
