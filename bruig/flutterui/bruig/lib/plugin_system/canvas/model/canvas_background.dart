import 'dart:ui' show Rect;

import 'package:bruig/plugin_system/canvas/model/backdrop.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/element_reading.dart';
import 'package:bruig/plugin_system/canvas/model/elements/audio_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/video_element.dart';
import 'package:bruig/plugin_system/canvas/model/parallax_scenery.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_spec.dart';
import 'package:bruig/plugin_system/canvas/model/colour_map.dart';
import 'package:bruig/plugin_system/canvas/model/stage_set.dart';

/// CanvasBackground is what is behind the whole document: a pattern, a
/// stage or parallax scenery (see [backdrop]), with any picture, drawing and
/// video over it. Each is kept while another is shown, so trying one loses
/// nothing.
class CanvasBackground {
  final ProceduralSpec spec;

  /// picture, video and sound are elements, so their controls and painters
  /// serve here too. Each is stretched to the page when drawn, whatever box
  /// it was saved with; the sound is never drawn.
  final ImageElement? picture;
  final VideoElement? video;
  final AudioElement? sound;

  /// drawing is a vector drawing between the picture and the video.
  final VectorElement? drawing;

  /// backdrop is whether the pattern, [stage] or [parallax] is drawn.
  final BackdropKind backdrop;

  /// stage is the 3D stage, where [backdrop] says so, its camera's keys on
  /// [stageTrack]. Shown, it goes by [backgroundStageId], which a character
  /// standing on it names.
  final StageSet? stage;
  final ElementTrack? stageTrack;

  /// parallax is the scenery, where [backdrop] says so, its camera's keys on
  /// [sceneryTrack]. Each keeps a track of its own, so keys set on one never
  /// move the other, and a file holding keys for both opens with both.
  final ParallaxScenery? parallax;
  final ElementTrack? sceneryTrack;

  const CanvasBackground({
    this.spec = const ProceduralSpec(),
    this.picture,
    this.video,
    this.sound,
    this.drawing,
    this.backdrop = BackdropKind.flat,
    this.stage,
    this.stageTrack,
    this.parallax,
    this.sceneryTrack,
  });

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = CanvasBackground();

  bool get isStage => backdrop == BackdropKind.stage;
  bool get isParallax => backdrop == BackdropKind.parallax;

  /// parallaxOn is the scenery filling a page of [rect]: none where none is
  /// set.
  Carried<ParallaxScenery> parallaxOn(Rect rect) =>
      Carried(backgroundParallaxId, parallax ?? const ParallaxScenery(),
          box: rect, track: sceneryTrack);

  /// stageOn is the stage filling a page of [rect], as the picture and
  /// video are: one as first made where none is set.
  Carried<StageSet> stageOn(Rect rect) =>
      Carried(backgroundStageId, stage ?? StageSet.initial,
          box: rect, track: stageTrack);

  /// withBackdrop is this background drawing [kind]: a stage or scenery it
  /// has kept is shown again, and one it never had starts as first made.
  CanvasBackground withBackdrop(BackdropKind kind) => copyWith(
      backdrop: kind,
      stage: kind == BackdropKind.stage ? stage ?? StageSet.initial : null,
      parallax: kind == BackdropKind.parallax
          ? parallax ?? ParallaxScenery.initial
          : null);

  ImageElement? get shownPicture {
    if (picture case var p? when p.hasImage) return p;
    return null;
  }

  bool get isImage => shownPicture != null;

  List<CanvasElement> get media => [
        if (video case var v? when !v.clip.isEmpty) v,
        if (sound case var a? when !a.clip.isEmpty) a,
      ];

  Set<String> get assetIds => {
        ...?shownPicture?.assetIds,
        ...?video?.assetIds,
        ...?drawing?.assetIds,
        ...?parallax?.assetIds,
      };

  Set<String> get mediaIds => {
        ...?video?.mediaIds,
        ...?sound?.mediaIds,
        ...?drawing?.mediaIds,
      };

  CanvasBackground copyWith({
    ProceduralSpec? spec,
    ImageElement? picture,
    VideoElement? video,
    AudioElement? sound,
    VectorElement? drawing,
    bool clearPicture = false,
    bool clearVideo = false,
    bool clearSound = false,
    bool clearDrawing = false,
    BackdropKind? backdrop,
    StageSet? stage,
    ElementTrack? stageTrack,
    ParallaxScenery? parallax,
    ElementTrack? sceneryTrack,
    bool clearSceneryTrack = false,
  }) =>
      CanvasBackground(
        backdrop: backdrop ?? this.backdrop,
        stage: stage ?? this.stage,
        stageTrack: stageTrack ?? this.stageTrack,
        parallax: parallax ?? this.parallax,
        sceneryTrack:
            clearSceneryTrack ? null : sceneryTrack ?? this.sceneryTrack,
        spec: spec ?? this.spec,
        picture: clearPicture ? null : picture ?? this.picture,
        video: clearVideo ? null : video ?? this.video,
        sound: clearSound ? null : sound ?? this.sound,
        drawing: clearDrawing ? null : drawing ?? this.drawing,
      );

  /// mapColours maps the pattern, the stage and the scenery, each shown only
  /// while it is the one drawn, and the picture (shown only with a picture
  /// in it), drawing, video and sound (never drawn) laid over them, each a
  /// whole element.
  CanvasBackground mapColours(ColourMap f) {
    var p = ColourPass(f);
    var spec = p.part(this.spec,
        (s) => s.mapColours(f.shownOnlyIf(backdrop == BackdropKind.flat)));
    var picture = p.partOrNone(this.picture,
        (e) => e.mapColours(f.shownOnlyIf(e.hasImage)) as ImageElement);
    var video =
        p.partOrNone(this.video, (e) => e.mapColours(f) as VideoElement);
    var sound = p.partOrNone(
        this.sound, (e) => e.mapColours(f.shownOnlyIf(false)) as AudioElement);
    var drawing =
        p.partOrNone(this.drawing, (e) => e.mapColours(f) as VectorElement);
    var stage =
        p.partOrNone(this.stage, (s) => s.mapColours(f.shownOnlyIf(isStage)));
    var parallax = p.partOrNone(
        this.parallax, (s) => s.mapColours(f.shownOnlyIf(isParallax)));
    if (!p.changed) return this;
    return copyWith(
      spec: spec,
      picture: picture,
      video: video,
      sound: sound,
      drawing: drawing,
      stage: stage,
      parallax: parallax,
    );
  }

  Map<String, dynamic> toJson() => {
        "spec": spec.toJson(),
        if (picture != null) "picture": picture!.toJson(),
        if (video != null) "video": video!.toJson(),
        if (sound != null) "sound": sound!.toJson(),
        if (drawing != null) "drawing": drawing!.toJson(),
        if (backdrop != _defaults.backdrop) "backdrop": backdrop.name,
        // As a Background element saves them, each track beside its own.
        if (stage != null) "stage": stage!.toJson(),
        if (stageTrack case var t? when !t.isEmpty) "stageTrack": t.toJson(),
        if (parallax != null) "parallax": parallax!.toJson(),
        if (sceneryTrack case var t? when !t.isEmpty)
          "sceneryTrack": t.toJson(),
      };

  factory CanvasBackground.fromJson(Map<String, dynamic> json) {
    // An element of the wrong kind under a key is left out.
    T? element<T>(Object? raw) {
      Object? read = raw is Map<String, dynamic> ? elementFromJson(raw) : null;
      return read is T ? read : null;
    }

    return CanvasBackground(
      spec: jsonSpec(json["spec"], ProceduralSpec.fromJson, _defaults.spec),
      picture: element<ImageElement>(json["picture"]),
      video: element<VideoElement>(json["video"]),
      sound: element<AudioElement>(json["sound"]),
      drawing: element<VectorElement>(json["drawing"]),
      backdrop: BackdropKind.fromName(jsonStr(json["backdrop"])),
      // An older file wrote each as a whole element, its settings among
      // the element's own fields and its keys on the element's track: read
      // alike, the track taken as this background's.
      stage: jsonSpec(json["stage"], StageSet.fromJson, null),
      stageTrack: _trackOf(json["stageTrack"], json["stage"]),
      parallax: jsonSpec(json["parallax"], ParallaxScenery.fromJson, null),
      sceneryTrack: _trackOf(json["sceneryTrack"], json["parallax"]),
    );
  }

  /// _trackOf reads a track saved beside its stage or scenery, or else one
  /// inside it, where an older file kept it.
  static ElementTrack? _trackOf(Object? beside, Object? old) {
    var json = beside ?? (old is Map ? old["track"] : null);
    return json is Map<String, dynamic> ? ElementTrack.fromJson(json) : null;
  }
}
