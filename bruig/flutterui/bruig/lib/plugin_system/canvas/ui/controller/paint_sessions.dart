part of '../canvas_controller.dart';

// A Sprite element's frames, or a Tile map, painted on the canvas: the one
// session of each that may be open, started and stopped here. The painting
// itself is ui/drawing/sprite_painting.dart and tile_painting.dart. Part of
// CanvasController: its fields are in canvas_controller.dart.

extension CanvasPaintSessions on CanvasController {
  /// spritePaint is the Sprite element being painted frame by frame on the
  /// canvas (see sprite_painting.dart).
  SpritePaintSession? get spritePaint => _spritePaint;

  /// paintSprite starts painting Sprite element [id] on the canvas, or with
  /// null stops; any session open before is let go of, and the painter
  /// shows the session's frame in place of the element's.
  void paintSprite(String? id) {
    if (_spritePaint?.id == id) return;
    _spritePaint?.removeListener(notifyListeners);
    _spritePaint?.dispose();
    _spritePaint = id == null
        ? null
        : (SpritePaintSession(this, id)..addListener(notifyListeners));
    spritePaintingOf = _spritePaint == null
        ? null
        : (e) => e.id == _spritePaint?.id ? _spritePaint!.view(e) : null;
    notifyListeners();
  }

  /// tilePaint is the Tile map being painted on the canvas (see
  /// tile_painting.dart).
  TilePaintSession? get tilePaint => _tilePaint;

  /// paintTiles starts painting Tile map [id] on the canvas, or with null
  /// stops; any session open before is let go of, and the painter shows
  /// the session's map in place of the element's.
  void paintTiles(String? id) {
    if (_tilePaint?.id == id) return;
    _tilePaint?.removeListener(notifyListeners);
    _tilePaint?.dispose();
    _tilePaint = id == null
        ? null
        : (TilePaintSession(this, id)..addListener(notifyListeners));
    tileMapEditingOf = _tilePaint == null
        ? null
        : (e) => e.id == _tilePaint?.id ? _tilePaint!.view(e) : null;
    notifyListeners();
  }
}
