import 'dart:async';
import 'dart:convert';

import 'package:bruig/plugin_system/canvas/model/elements/character3d_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/object3d_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/stage_element.dart';
import 'package:bruig/plugin_system/canvas/render/model3d/model_scene.dart';
import 'package:bruig/plugin_system/canvas/render/stage/stage_scene.dart';
import 'package:bruig/plugin_system/canvas/render/vrm/character3d_painter.dart';
import 'package:bruig/plugin_system/canvas/render/vrm/vrm_character.dart';
import 'package:bruig/plugin_system/canvas/render/vrm/vrm_gpu.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_media.dart';
import 'package:flutter/foundation.dart';

// scene_store_3d.dart keeps the 3D scenes a canvas draws: a character's, an
// object's and a stage's, one for each element, each drawn by Flutter GPU.
// The picture store (image_store.dart) hands them to the painters with its
// pictures, so a painter asks one source for everything; they are kept
// here, apart, as they are made and let go of differently.

/// _Work is what the store is reading or making: whether 3D can be drawn
/// here at all, an object's model or a character.
enum _Work { gpu, model, character }

/// _findingGpu is the one piece of work finding out whether 3D can be drawn.
const _findingGpu = (_Work.gpu, "");

class SceneStore3d {
  /// onChange is told when there is more to draw, after the frame being
  /// painted.
  final VoidCallback onChange;

  SceneStore3d({required this.onChange});

  /// _pending is what is being read or made, for an export to wait on: 3D
  /// itself being found out, or an element's object or character.
  final Set<(_Work, String)> _pending = {};

  /// busy is whether anything is being read or made.
  bool get busy => _pending.isNotEmpty;

  bool _disposed = false;

  /// _gpu is whether 3D can be drawn here: null until found out.
  bool? _gpu;

  /// noGpu is whether this app cannot draw in 3D at all.
  bool get noGpu => _gpu == false;

  /// _gpuKnown is whether 3D can be drawn here, finding out first if need
  /// be and telling [onChange] once it is known.
  bool _gpuKnown() {
    if (_gpu == null) {
      if (_pending.add(_findingGpu)) {
        flutterGpuReady().then((ok) {
          _gpu = ok;
          _pending.remove(_findingGpu);
          if (!_disposed) onChange();
        });
      }
      return false;
    }
    return _gpu!;
  }

  // The 3D characters: a scene per element drawn (a body read, shaped and
  // dressed), kept until more than [_mostCharacters] are, when the one drawn
  // longest ago goes.
  final Map<String, (CharacterScene, String)> _characters = {};
  static const int _mostCharacters = 8;

  // The 3D objects: a scene per element, model read once, [_mostModels] kept.
  final Map<String, (ModelScene, String)> _models = {};
  static const int _mostModels = 12;

  // The 3D stages' sets, a scene per stage, [_mostStages] kept: each holds
  // its own GPU memory, and a canvas opened after another may name others.
  final Map<String, StageScene> _stages = {};
  static const int _mostStages = 8;

  /// stage is [stage]'s set, or null while 3D is being found out or where
  /// it cannot be drawn.
  StageScene? stage(StageElement stage) {
    if (!_gpuKnown()) return null;
    var held = _stages.remove(stage.id);
    if (held == null && _stages.length >= _mostStages) {
      _stages.remove(_stages.keys.first)!.dispose();
    }
    return _stages[stage.id] = held ?? StageScene();
  }

  /// model is [e]'s object, read once this frame is done; null where it
  /// has none or 3D cannot be drawn.
  ModelScene? model(Object3dElement e) {
    if (e.assetId.isEmpty || !_gpuKnown()) return null;
    var held = _models.remove(e.id);
    if (held != null && held.$2 == e.assetId) {
      _models[e.id] = held;
      return held.$1;
    }
    held?.$1.dispose();
    if (_models.length >= _mostModels) {
      _models.remove(_models.keys.first)!.$1.dispose();
    }
    var scene = ModelScene()..addListener(_sceneChanged);
    _models[e.id] = (scene, e.assetId);
    // Pending from now, so an export waits; read once this frame is done.
    var key = (_Work.model, e.id);
    _pending.add(key);
    var id = e.assetId;
    scheduleMicrotask(() async {
      try {
        var bytes = await CanvasMedia.load(MediaKind.model, id);
        if (bytes == null) {
          scene.error = "This model is not in the library.";
        } else if (!_disposed) {
          await scene.load(Uint8List.fromList(bytes));
        }
      } finally {
        _pending.remove(key);
        if (!_disposed) onChange();
      }
    });
    return scene;
  }

  /// _wornKey is what [e] wears, as a key: its design and quick change, not
  /// every point of its sculpting written out at every paint.
  static String _wornKey(Character3dElement e) {
    var wearing = e.performance.wearing;
    if (_wornKeys[e.design] case (var w, var key) when w == wearing) {
      return key;
    }
    var key = jsonEncode(e.worn.toJson()..remove("updated"));
    _wornKeys[e.design] = (wearing, key);
    return key;
  }

  static final Expando<(String, String)> _wornKeys = Expando();

  /// character is [e]'s character, dressed as it is now; null while 3D is
  /// being found out or where it cannot be drawn.
  CharacterScene? character(Character3dElement e) {
    if (!_gpuKnown()) return null;
    final worn = e.worn;
    var key = _wornKey(e);
    var held = _characters.remove(e.id);
    var scene = held?.$1;
    if (scene == null) {
      if (_characters.length >= _mostCharacters) {
        var oldest = _characters.keys.first;
        _characters.remove(oldest)!.$1.dispose();
      }
      scene = CharacterScene(loadDecal: loadDecalPicture, paper: false)
        ..addListener(_sceneChanged);
    }
    _characters[e.id] = (scene, key);
    if (held?.$2 != key) {
      // Pending from now, for an export to wait for; started after the frame,
      // since starting notifies listeners and nothing may be rebuilt mid-paint.
      _pending.add((_Work.character, e.id));
      var first = held == null, design = worn;
      scheduleMicrotask(() {
        if (_disposed) return;
        scene!.showDesign(design);
        _readyCharacter(e.id, scene, first: first);
      });
    }
    return scene;
  }

  bool _news = false;

  /// _sceneChanged passes on a scene's news after the frame being painted,
  /// and once however much of it there was.
  void _sceneChanged() {
    if (_news || _disposed) return;
    _news = true;
    scheduleMicrotask(() {
      _news = false;
      if (!_disposed) onChange();
    });
  }

  /// _readyCharacter is pending until [scene] has everything it was asked
  /// for -- what an export waits for -- and then draws it again.
  Future<void> _readyCharacter(String id, CharacterScene scene,
      {required bool first}) async {
    var key = (_Work.character, id);
    _pending.add(key);
    try {
      // One turn for the change to start: a body asked for is not loading
      // until its file is being read, so ready() would pass too early.
      await Future<void>.delayed(Duration.zero);
      await scene.ready();
      if (first && !_disposed) scene.settle();
    } finally {
      _pending.remove(key);
      if (!_disposed) onChange();
    }
  }

  /// clear lets go of every scene, staying usable.
  void clear() {
    for (var (scene, _) in _characters.values) {
      scene.dispose();
    }
    _characters.clear();
    for (var (scene, _) in _models.values) {
      scene.dispose();
    }
    _models.clear();
    for (var stage in _stages.values) {
      stage.dispose();
    }
    _stages.clear();
  }

  void dispose() {
    _disposed = true;
    clear();
  }
}
