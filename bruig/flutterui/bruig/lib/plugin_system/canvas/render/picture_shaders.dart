import 'dart:ui' as ui;

import 'package:bruig/plugin_system/canvas/presets/film_tables.dart';
import 'package:flutter/foundation.dart';

// picture_shaders.dart loads the shaders a picture is drawn with: its
// adjustment layers, its texture layers and the retouching brush's sharpen
// and heal. Each is read from the app's assets once, in the background;
// until one has come, what needs it is drawn without it, and its [ready]
// tells the stage to draw again. An export waits for them all
// (loadExportShaders).

/// _ShaderAsset is one shader, read from [path] once and kept.
class _ShaderAsset {
  /// path is the shader's asset, as the app's pubspec names it.
  final String path;

  /// _what names the shader in the message logged when it cannot be read.
  final String _what;

  /// alongWith is read with the shader, for a shader that is no use without
  /// it, so that [ready] says both have come.
  final Future<void> Function()? alongWith;

  _ShaderAsset(this.path, this._what, {this.alongWith});

  ui.FragmentProgram? _program;
  bool _unloadable = false;

  /// program is the shader, or null until it has loaded (or where it
  /// cannot be).
  ui.FragmentProgram? get program => _program;

  /// ready turns true when the shader has loaded.
  final ValueNotifier<bool> ready = ValueNotifier(false);

  /// load reads the shader, once; safe to call again and again.
  Future<void> load() async {
    // The program, not the loading, is kept: a load begun where it never
    // finishes (a finished test's clock) would leave later waits hanging.
    if (_program != null || _unloadable) return;
    try {
      _program = await ui.FragmentProgram.fromAsset(path);
      await alongWith?.call();
      ready.value = true;
    } catch (exception) {
      _unloadable = true;
      debugPrint("The $_what shader did not load: $exception");
    }
  }

  /// forgetForTest puts the shader back as it is before it has loaded, for
  /// a test of what is drawn meanwhile.
  @visibleForTesting
  void forgetForTest() {
    _program = null;
    _unloadable = false;
    ready.value = false;
  }
}

/// adjustShader draws an adjustment layer (adjust_painter.dart), with the
/// film tables its colour-table kind reads.
final adjustShader = _ShaderAsset("shaders/adjust.frag", "adjustment",
    alongWith: FilmTables.load);

/// textureShader draws a texture layer (layer_effects.dart).
final textureShader = _ShaderAsset("shaders/texture.frag", "texture");

/// sharpenShader is the sharpening brush's (retouch_painter.dart).
final sharpenShader = _ShaderAsset("shaders/sharpen.frag", "sharpening");

/// healShader is the healing brush's (retouch_painter.dart, heal.frag).
final healShader = _ShaderAsset("shaders/heal.frag", "healing");

/// pictureShaders is every shader a picture is drawn with.
final pictureShaders = [adjustShader, textureShader, sharpenShader, healShader];
