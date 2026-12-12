part of 'scene_renderer.dart';

// A picture made of layers: the stack drawn back to front through its
// adjustments, clipping groups, masks and the mask view, and each layer with
// its effects. Part of scene_renderer.dart.

/// _paintLayered draws a picture of layers into its frame [inner]. The
/// frame's shape clips the composite, drawn in a layer of its own so a
/// layer's blend mode blends with the layers below, not the canvas.
void _paintLayered(
    ui.Canvas canvas, Rect inner, ImageElement e, CanvasImageSource? images,
    {_LayerArrive? arrive}) {
  var stack = e.stack;
  // Nothing in it at all is an empty picture, and says so. An adjustment
  // alone has nothing to adjust.
  var anything = stack.any((l) => switch (l.kind) {
        LayerKind.base => e.hasImage,
        LayerKind.picture => l.look?.hasImage ?? false,
        LayerKind.fill || LayerKind.texture => true,
        LayerKind.paint => l.strokes.isNotEmpty,
        LayerKind.adjustment => false,
      });
  if (!anything) {
    _imagePlaceholder(canvas, inner, e);
    return;
  }

  canvas.save();
  Rect room;
  if (!e.clip) {
    // Nothing cut: what runs past the frame (a layer dragged out, a stroke,
    // a shadow) is drawn where it is. See ImageElement.grownToFit.
    room = inner
        .expandToInclude(contentRectOf(e, inner) ?? inner)
        .inflate(math.max(_outlineRoom(e.outline), _effectsReach(e, inner)));
  } else {
    _clipToFrame(canvas, inner, e);
    room = inner.inflate(_outlineRoom(e.outline));
  }
  canvas.saveLayer(room, Paint());
  var watched = _Watched(images);
  _paintStack(canvas, inner, e, stack, watched, room, arrive);
  canvas.restore();
  canvas.restore();
}

Paint _over(ImageLayer layer) => Paint()
  ..blendMode = layer.blend.flutter
  ..color = Color.fromRGBO(0, 0, 0, layer.opacity);

ui.Picture _record(void Function(ui.Canvas) draw) {
  var recorder = ui.PictureRecorder();
  draw(ui.Canvas(recorder));
  return recorder.endRecording();
}

/// _paintStack draws [stack], back to front, split at its topmost layer
/// working on everything under it (an adjustment, or a paint layer
/// retouching): what is under is drawn as itself and again through that
/// layer (at its opacity and blend), then what is over. The part under is
/// drawn the same way.
void _paintStack(ui.Canvas canvas, Rect inner, ImageElement e,
    List<ImageLayer> stack, _Watched images, Rect room, _LayerArrive? arrive) {
  // Layers arriving in turn or looping on their own: each is drawn with the
  // adjustments over it worked in, so it arrives or moves already adjusted.
  if (arrive != null || stack.any((l) => l.visible && l.loop.on)) {
    _paintGroups(canvas, inner, e, stack, images, room, arrive,
        adjustEach: true);
    return;
  }
  var at = _topOverAll(stack);
  if (at < 0) {
    _paintGroups(canvas, inner, e, stack, images, room, arrive);
    return;
  }
  var misses = images.misses;
  var below = recordedFor(
      canvas,
      (c) =>
          _paintStack(c, inner, e, stack.sublist(0, at), images, room, arrive));
  // What is under it changes frame by frame while layers arrive, so the
  // adjusted picture is not kept then.
  var complete = images.misses == misses && arrive == null;
  // What is under is drawn as it is only where it shows through the adjusted
  // picture (part strength, blended, masked, arriving); else it is skipped.
  var top = stack[at];
  var covers = !top.retouchesUnder &&
      top.opacity >= 1 &&
      top.blend == LayerBlend.normal &&
      !top.mask.active &&
      arrive == null &&
      adjustShader.ready.value;
  if (!covers) canvas.drawPicture(below);
  canvas.saveLayer(room, _over(top));
  _arriving(canvas, arrive, top, room, () {
    if (top.retouchesUnder) {
      // The clone, heal or dodge works on everything under the layer as one
      // picture, across the whole frame, with the layer's own paint over
      // that.
      paintRetouchUnder(canvas, inner, below, top.strokes,
          key: complete ? "${e.id}|${top.id}|under" : null,
          from: layersFrom(e, stack.sublist(0, at)));
      paintPaintLayer(canvas, inner, top.strokes, "${e.id}|${top.id}");
    } else {
      paintAdjusted(canvas, room, top.adjust, below,
          // Kept only once everything under it has loaded: kept earlier, the
          // picture that arrived late would never be adjusted.
          key: complete ? "${e.id}|${top.id}|$at" : null,
          from: layersFrom(e, stack.sublist(0, at)));
    }
    _frameMasked(canvas, inner, top);
  });
  canvas.restore();
  below.dispose();
  _paintGroups(canvas, inner, e, stack.sublist(at + 1), images, room, arrive);
}

/// _topOverAll is where in [stack] the topmost visible layer is that works
/// on everything under it, or -1. A clipped adjustment changes only the
/// layer it is clipped to, and is drawn with it (see _paintGroups); a paint
/// layer retouching what is under it works on everything under it, as an
/// adjustment does.
int _topOverAll(List<ImageLayer> stack) {
  for (var i = stack.length - 1; i >= 0; i--) {
    var l = stack[i];
    if (l.visible &&
        (l.kind == LayerKind.adjustment && !(l.clip && i > 0) ||
            l.retouchesUnder)) {
      return i;
    }
  }
  return -1;
}

/// _arriving draws [draw] for [layer] at its arrival turn, if any.
void _arriving(ui.Canvas canvas, _LayerArrive? arrive, ImageLayer layer,
    Rect box, void Function() draw) {
  if (arrive == null) return draw();
  var was = _arrivingCanvas;
  _arrivingCanvas = canvas;
  try {
    arrive(layer, box, draw);
  } finally {
    _arrivingCanvas = was;
  }
}

/// renderUnder is the layers of [e] below [layerId] as a [w] x [h] picture,
/// for an adjustment's histogram; null where there is no such layer.
Future<ui.Image?> renderUnder(ImageElement e, String layerId,
    CanvasImageSource? images, int w, int h) async {
  var stack = e.stack;
  var at = stack.indexWhere((l) => l.id == layerId);
  if (at < 0) return null;
  var inner = e.box.inner(e.bounds);
  if (inner.width <= 0 || inner.height <= 0) return null;
  var picture = _record((c) {
    c.scale(w / inner.width, h / inner.height);
    c.translate(-inner.left, -inner.top);
    c.clipRect(inner);
    _paintStack(
        c, inner, e, stack.sublist(0, at), _Watched(images), inner, null);
  });
  try {
    return await picture.toImage(w, h);
  } finally {
    picture.dispose();
  }
}

/// _frameMasked cuts what has just been drawn of [layer] in the current
/// layer back to its frame mask -- see ImageLayer.mask -- where it has one.
void _frameMasked(ui.Canvas canvas, Rect inner, ImageLayer layer) {
  if (!layer.framed || !layer.mask.active) return;
  var size = Size(inner.width, inner.height);
  paintMaskLayer(canvas, layer.mask, size, null,
      placeImage(size, inner, ImageFit.stretch));
}

/// _layerBox is a picture layer's place in [inner]; the frame for others.
Rect _layerBox(Rect inner, ImageLayer layer) =>
    layer.kind == LayerKind.picture ? layerRect(inner, layer.place) : inner;

/// _paintGroups draws [stack], which holds no layer working on everything
/// under it, a layer and the layers clipped to it at a time. With
/// [adjustEach], each layer is drawn through the adjustments over it that
/// are clipped to nothing, which then draw nothing of their own.
void _paintGroups(ui.Canvas canvas, Rect inner, ImageElement e,
    List<ImageLayer> stack, _Watched images, Rect room, _LayerArrive? arrive,
    {bool adjustEach = false}) {
  var i = 0;
  while (i < stack.length) {
    var layer = stack[i];
    // Worked into each layer instead, an adjustment over everything under
    // it draws nothing of its own -- see _paintStack.
    if (adjustEach &&
        layer.kind == LayerKind.adjustment &&
        !(layer.clip && i > 0)) {
      i++;
      continue;
    }
    // The layers clipped to this one, which go wherever it goes.
    var j = i + 1;
    while (j < stack.length && stack[j].clip) {
      j++;
    }
    // A clipped layer at the bottom has nothing to clip to: drawn plainly.
    if (layer.visible) {
      canvas.saveLayer(room, _over(layer));
      var over = !adjustEach
          ? const <ImageLayer>[]
          : [
              for (var (k, l) in stack.indexed)
                if (k > i &&
                    l.visible &&
                    l.kind == LayerKind.adjustment &&
                    !l.clip)
                  l
            ];
      _paintGroupBottom(canvas, inner, e, layer, over, images, room, arrive);
      _paintClipped(
          canvas,
          inner,
          e,
          layer,
          [
            for (var c in stack.sublist(i + 1, j))
              if (c.visible) c
          ],
          images,
          room,
          arrive);
      canvas.restore();
    }
    i = j;
  }
}

/// _paintGroupBottom draws [layer], the bottom of a group, with its
/// effects, frame mask, arrival and loop, and through the adjustments
/// [over] it, nearest first, where it moves on its own.
void _paintGroupBottom(
    ui.Canvas canvas,
    Rect inner,
    ImageElement e,
    ImageLayer layer,
    List<ImageLayer> over,
    _Watched images,
    Rect room,
    _LayerArrive? arrive) {
  var box = _layerBox(inner, layer);
  _arriving(canvas, arrive, layer, box, () {
    _layerLooped(canvas, layer, box, Object.hash(e.id, layer.id), () {
      void dressed(ui.Canvas c) {
        _paintDressed(c, inner, e, layer, images, room);
        _frameMasked(c, inner, layer);
      }

      if (over.isEmpty) {
        dressed(canvas);
      } else {
        _throughAdjustments(
            canvas,
            inner,
            room,
            over,
            images,
            "${e.id}|${layer.id}|each",
            [
              _frameInRoom(inner, room),
              ...layersFrom(e, [layer])
            ],
            dressed);
      }
    });
  });
}

/// _paintClipped draws [clipped], the visible layers clipped to [layer],
/// each cut back to [layer]'s shape before it is blended down. Clipped, an
/// adjustment changes the one layer it is clipped to -- as the layers
/// clipped under the adjustment have left it, effects and all, so two of
/// them stack as two over a whole picture do. [sofar] is that: the layer
/// and what is clipped to it up to here, kept only while an adjustment is
/// still to come.
void _paintClipped(
    ui.Canvas canvas,
    Rect inner,
    ImageElement e,
    ImageLayer layer,
    List<ImageLayer> clipped,
    _Watched images,
    Rect room,
    _LayerArrive? arrive) {
  var adjustments = clipped.where((c) => c.kind == LayerKind.adjustment).length;
  var misses = images.misses;
  var sofar = adjustments == 0
      ? null
      : recordedFor(canvas, (r) {
          _paintDressed(r, inner, e, layer, images, room);
          _frameMasked(r, inner, layer);
        });
  for (var (n, c) in clipped.indexed) {
    var under = sofar;
    // The clipped layer itself, before it is cut and blended down.
    void itself(ui.Canvas k) {
      if (c.kind == LayerKind.adjustment) {
        paintAdjusted(k, room, c.adjust, under!,
            key: images.misses == misses && arrive == null
                ? "${e.id}|${c.id}|clip"
                : null,
            from: layersFrom(e, [layer, ...clipped.take(n)]));
      } else {
        _paintDressed(k, inner, e, c, images, room);
      }
      _frameMasked(k, inner, c);
    }

    // Cut back to the layer it is clipped to: its own shape, drawn again
    // as a mask over the clipped layer before it is blended down.
    void cut(ui.Canvas k) {
      k.saveLayer(room, Paint()..blendMode = BlendMode.dstIn);
      _paintLayer(k, inner, e, layer, images);
      _frameMasked(k, inner, layer);
      k.restore();
    }

    canvas.saveLayer(room, _over(c));
    _arriving(
        canvas,
        arrive,
        c,
        c.kind == LayerKind.adjustment ? room : _layerBox(inner, c),
        () => itself(canvas));
    cut(canvas);
    canvas.restore();

    if (c.kind == LayerKind.adjustment) adjustments--;
    if (adjustments > 0) {
      sofar = recordedFor(canvas, (r) {
        r.drawPicture(under!);
        r.saveLayer(room, _over(c));
        itself(r);
        cut(r);
        r.restore();
      });
      under!.dispose();
    }
  }
  sofar?.dispose();
}

/// _frameInRoom is where the frame [inner] sits in [room], what a layer
/// drawn into the room as pixels is kept against with the layer itself: the
/// room grows round every layer, so another moved can move it. To a
/// sixty-fourth of a unit, so a picture moved keeps what it had.
Rect _frameInRoom(Rect inner, Rect room) {
  double n(double v) => (v * 64).roundToDouble() / 64;
  return Rect.fromLTWH(n(inner.left - room.left), n(inner.top - room.top),
      n(inner.width), n(inner.height));
}

/// _paintDressed draws [layer] with its effects (shadows, glows, blurs).
void _paintDressed(ui.Canvas canvas, Rect inner, ImageElement e,
    ImageLayer layer, _Watched images, Rect room) {
  if (!layer.effects.any((f) => f.on)) {
    _paintLayer(canvas, inner, e, layer, images);
    return;
  }
  var misses = images.misses;
  var content =
      recordedFor(canvas, (r) => _paintLayer(r, inner, e, layer, images));
  paintWithEffects(canvas, room, math.min(inner.width, inner.height) / 1000,
      layer.effects, content,
      key: images.misses == misses ? "${e.id}|${layer.id}|fx" : null,
      from: layersFrom(e, [layer]),
      lightening: layer.blend.lightens ? layer.blend.flutter : null);
  content.dispose();
}

/// _Watched is a picture source that counts what it could not hand over
/// yet, so an adjustment drawn over a picture still loading is not kept. A
/// picture not on its way (its file missing or unreadable) is not counted:
/// what is drawn without it is kept, or a received canvas missing a picture
/// would be adjusted afresh every frame.
class _Watched extends CanvasImageSource implements CleansEdges {
  final CanvasImageSource? source;
  int misses = 0;
  _Watched(this.source);

  @override
  ui.Image? resolve(String assetId, BackgroundRemoval removal) {
    var image = source?.resolve(assetId, removal);
    var s = source;
    var coming = s is TellsWhatIsComing
        ? (s as TellsWhatIsComing).coming(assetId, removal)
        : s?.loading ?? false;
    if (image == null && coming) {
      misses++;
      CanvasPerf.count("miss $assetId");
    }
    return image;
  }

  @override
  CanvasVector? resolveVector(String assetId) => source?.resolveVector(assetId);

  @override
  ImageSilhouette? resolveOutline(String assetId, BackgroundRemoval removal) =>
      source?.resolveOutline(assetId, removal);

  @override
  bool get loading => source?.loading ?? false;

  @override
  ui.Image? cleaned(PictureLook look, ui.Image picture, {String? owner}) {
    var s = source;
    if (s is CleansEdges) {
      var image = (s as CleansEdges).cleaned(look, picture, owner: owner);
      if (image == null) {
        misses++;
        CanvasPerf.count("miss cleaned ${look.assetId}");
      }
      return image;
    }
    return null;
  }
}

/// paintMaskView draws the mask of [e]'s layer [layerId] where the picture
/// is drawn, in document units: what it hides in translucent red
/// ([overlay]), or the mask alone in black and white. See MaskView. The
/// picture's box is [box] laid on the page by [place], where the painter
/// draws it on the frame shown (see LayerSpace); without them, where it
/// rests. Cut to the picture's frame as the picture is.
void paintMaskView(
    ui.Canvas canvas, ImageElement e, String layerId, CanvasImageSource? images,
    {required bool overlay, ElementPlace? place, Rect? box}) {
  var layer = e.layerById(layerId);
  if (layer == null) return;
  if (place == null || box == null) {
    place = e.placedBy(Keyframe.rest);
    box = e.bounds;
  }
  var inner = e.box.inner(box);
  if (inner.width <= 0 || inner.height <= 0) return;
  if (layer.framed) {
    // A layer over the whole frame, its mask across the frame.
    var size = Size(inner.width, inner.height);
    canvas.save();
    place.applyTo(canvas);
    if (e.cutsToFrame) _clipToFrame(canvas, inner, e);
    _drawMaskView(canvas, layer.mask, size, null,
        placeImage(size, inner, ImageFit.stretch),
        overlay: overlay);
    canvas.restore();
    return;
  }
  var look = lookOf(e, layerId);
  if (look == null || !look.hasImage) return;
  var image = images?.resolve(look.assetId, look.removal);
  if (image == null) return;
  var size = Size(image.width.toDouble(), image.height.toDouble());
  var subject = look.mask.subject.isEmpty
      ? null
      : images?.resolve(look.mask.subject, const BackgroundRemoval());

  canvas.save();
  place.applyTo(canvas);
  if (layer.isBase && e.cutsToFrame) _clipToFrame(canvas, inner, e);
  var rect = layerRect(inner, layer.place);
  if (!layer.isBase || layer.flipX || layer.flipY) {
    canvas.translate(rect.center.dx, rect.center.dy);
    if (layer.turn != 0) canvas.rotate(layer.turn * math.pi / 180);
    if (layer.flipX || layer.flipY) {
      canvas.scale(layer.flipX ? -1 : 1, layer.flipY ? -1 : 1);
    }
    canvas.translate(-rect.center.dx, -rect.center.dy);
  }
  if (!layer.isBase) {
    if (look.frame case var frame?) canvas.clipPath(frameOutline(frame, rect));
  }
  _drawMaskView(canvas, look.mask, size, subject,
      placeImage(size, rect, look.fit, crop: look.crop, framing: look.framing),
      overlay: overlay);
  canvas.restore();
}

/// _drawMaskView draws [mask] over [placement]'s rectangle, [subject] the
/// picture it was found in: what it hides in translucent red ([overlay]),
/// or the mask alone in black and white.
void _drawMaskView(ui.Canvas canvas, ImageMask mask, Size size,
    ui.Image? subject, ImagePlacement placement,
    {required bool overlay}) {
  var dst = placement.dst;
  canvas.saveLayer(dst, Paint());
  if (overlay) {
    canvas.drawRect(dst, Paint()..color = const Color(0x88FF2020));
    if (!mask.empty) {
      paintMaskLayer(canvas, mask, size, subject, placement,
          blend: BlendMode.dstOut);
    } else {
      canvas.drawRect(dst, Paint()..blendMode = BlendMode.clear);
    }
  } else {
    canvas.drawRect(dst, Paint()..color = const Color(0xFF000000));
    canvas.saveLayer(dst, Paint());
    canvas.drawRect(dst, Paint()..color = const Color(0xFFFFFFFF));
    if (!mask.empty) {
      paintMaskLayer(canvas, mask, size, subject, placement);
    }
    canvas.restore();
  }
  canvas.restore();
}

/// _paintLayer draws one layer of [e], with blend and opacity the caller's.
void _paintLayer(ui.Canvas canvas, Rect inner, ImageElement e, ImageLayer layer,
    CanvasImageSource? images) {
  switch (layer.kind) {
    case LayerKind.base:
      var image = e.hasImage ? images?.resolve(e.assetId, e.removal) : null;
      // In its own place: the frame, until it is moved or sized on its own
      // -- mirrored there, where it is flipped.
      if (image != null) {
        var rect = layerRect(inner, layer.place);
        var flipped = layer.flipX || layer.flipY;
        if (flipped) {
          canvas.save();
          canvas.translate(rect.center.dx, rect.center.dy);
          canvas.scale(layer.flipX ? -1 : 1, layer.flipY ? -1 : 1);
          canvas.translate(-rect.center.dx, -rect.center.dy);
        }
        _paintPicture(canvas, rect, e.baseLook, image, images, owner: e.id);
        if (flipped) canvas.restore();
      }
    case LayerKind.fill:
      canvas.drawRect(inner, layer.fill.into(Paint(), inner));
    case LayerKind.adjustment:
      // Drawn by what is under it -- see _paintStack.
      break;
    case LayerKind.texture:
      paintTexture(canvas, inner, layer.texture);
    case LayerKind.paint:
      paintPaintLayer(canvas, inner, layer.strokes, "${e.id}|${layer.id}");
    case LayerKind.picture:
      var look = layer.look;
      if (look == null || !look.hasImage) return;
      var image = images?.resolve(look.assetId, look.removal);
      if (image == null) return;
      var rect = layerRect(inner, layer.place);
      if (rect.width <= 0 || rect.height <= 0) return;
      canvas.save();
      canvas.translate(rect.center.dx, rect.center.dy);
      if (layer.turn != 0) canvas.rotate(layer.turn * math.pi / 180);
      if (layer.flipX || layer.flipY) {
        canvas.scale(layer.flipX ? -1 : 1, layer.flipY ? -1 : 1);
      }
      canvas.translate(-rect.center.dx, -rect.center.dy);
      if (look.frame case var frame?) {
        canvas.clipPath(frameOutline(frame, rect));
      }
      _paintPicture(canvas, rect, look, image, images,
          owner: "${e.id}|${layer.id}");
      canvas.restore();
  }
}
