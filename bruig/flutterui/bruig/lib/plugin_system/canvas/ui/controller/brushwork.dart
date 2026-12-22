part of '../canvas_controller.dart';

// The brush that marks a picture's background for the learning method: the
// mark held before it is kept, and the brush's size. Part of
// CanvasController: its fields and lifecycle are in canvas_controller.dart.

extension CanvasBrushwork on CanvasController {
  /// markBrush is the marking brush in hand. A mode rather than a modifier
  /// key, since marking takes a run of strokes.
  MarkBrush get markBrush => _markBrush;

  set markBrush(MarkBrush value) {
    if (_markBrush == value) return;
    _markBrush = value;
    notifyListeners();
  }

  @visibleForTesting
  List<Offset>? get pendingStroke => _pendingStroke;

  String? get pendingPicture => _pendingPicture;

  @visibleForTesting
  bool get pendingKeeps => _pendingKeeps;

  bool get hasPendingStroke =>
      _pendingStroke != null && _pendingStroke!.isNotEmpty;

  /// holdStroke keeps a freshly drawn mark back for adjustment; [keeps] is
  /// whether it marks the subject rather than the background.
  void holdStroke(String pictureId, List<Offset> points,
      {required bool keeps}) {
    if (points.isEmpty) return;
    _pendingPicture = pictureId;
    _pendingStroke = List.unmodifiable(points);
    _pendingKeeps = keeps;
    notifyListeners();
  }

  void discardStroke() {
    if (_pendingStroke == null) return;
    _pendingStroke = null;
    _pendingPicture = null;
    notifyListeners();
  }

  /// applyStroke adds the held mark to its picture's hints, brush as it is.
  void applyStroke() {
    var id = _pendingPicture;
    var stroke = pendingAsStroke();
    if (id == null || stroke == null) return;

    var picture = _document.elementById(id);
    if (picture is! ImageElement) {
      discardStroke();
      return;
    }

    replaceElement(picture.copyWith(
        removal: picture.removal
            .copyWith(hints: [...picture.removal.hints, stroke])));
    discardStroke();
  }

  /// pendingAsStroke is the held mark as it would be kept now: the preview.
  /// A hint is a sample, not a mark on the picture, so it is taken exactly
  /// where drawn: softened or clinging, it would collect colours not
  /// pointed at.
  RemovalStroke? pendingAsStroke() {
    var points = _pendingStroke;
    if (points == null || points.isEmpty) return null;
    return RemovalStroke(
        points: points, radius: _brushSize, keep: _pendingKeeps, hardness: 1);
  }

  /// brushSize is the brush's radius as a fraction of the picture's shorter
  /// side, as a stroke is stored, so it is independent of zoom.
  double get brushSize => _brushSize;

  set brushSize(double value) {
    var next = value.clamp(0.005, 0.6);
    if (next == _brushSize) return;
    _brushSize = next;
    notifyListeners();
  }
}
