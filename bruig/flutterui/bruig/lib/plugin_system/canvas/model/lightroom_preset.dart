import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/painting.dart' show HSLColor;

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_limits.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_adjustment.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_effects.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_layers.dart';
import 'package:bruig/plugin_system/canvas/model/elements/look_actions.dart';

// lightroom_preset.dart reads a Lightroom (or Camera Raw) preset -- an .xmp
// file of "crs:" settings -- as an image action: each setting it has onto
// the adjustment that does the same, in Lightroom's order. What has no
// counterpart here (lens corrections, masks, a raw file's sharpening) is
// named, not guessed at.
//
// Read as text with patterns, never as XML with entities, so a file cannot
// make the reader fetch or expand anything.

/// maxPresetBytes is the largest preset file read; they are a few kilobytes.
const int maxPresetBytes = 2 * 1024 * 1024;

/// LightroomPreset is a preset read in: its name, the action, and the
/// settings it had that the action does not.
class LightroomPreset {
  final String name;
  final LookAction action;
  final List<String> left;
  const LightroomPreset(this.name, this.action, this.left);
}

/// _bookkeeping are settings that say how a preset is kept, not what it
/// does; never named as left out.
const _bookkeeping = {
  "PresetType",
  "Cluster",
  "UUID",
  "SupportsAmount",
  "SupportsAmount2",
  "SupportsColor",
  "SupportsMonochrome",
  "SupportsHighDynamicRange",
  "SupportsNormalDynamicRange",
  "SupportsSceneReferred",
  "SupportsOutputReferred",
  "CameraModelRestriction",
  "Copyright",
  "ContactInfo",
  "Version",
  "ProcessVersion",
  "HasSettings",
  "Name",
  "ShortName",
  "SortName",
  "Group",
  "Description",
  "RequiresRGBTables",
  "ToneCurveName2012",
  "CameraProfile",
  "LookTable",
  "ProfileName",
  "HasCrop",
  "AlreadyApplied",
  "WhiteBalance",
  "OverrideLookVignette",
  "Look",
  "Amount",
  "ToneMapStrength",
  "ToneCurveName",
};

const _bands = [
  ("Red", "red"),
  ("Orange", "orange"),
  ("Yellow", "yellow"),
  ("Green", "green"),
  ("Aqua", "aqua"),
  ("Blue", "blue"),
  ("Purple", "purple"),
  ("Magenta", "magenta"),
];

/// _Reading is a preset's settings as they are read onto layers: each one
/// noted as it is read, so what is named as left out is exactly what was
/// not.
class _Reading {
  final String text;
  final Map<String, String> settings;
  final read = <String>{};
  final layers = <ImageLayer>[];

  _Reading(this.text, this.settings);

  double n(String key) {
    read.add(key);
    return double.tryParse((settings[key] ?? "").replaceAll("+", "")) ?? 0;
  }

  bool has(String key) => n(key) != 0;

  /// given is [key]'s number, or [otherwise] where the preset has none.
  double given(String key, double otherwise) =>
      settings.containsKey(key) ? n(key) : otherwise;

  /// adjust adds an adjustment of [kind] with [values], unless every one is
  /// nought (a channel mixer's noughts mean something).
  void adjust(AdjustKind kind, Map<String, double> values) {
    var kept = {
      for (var e in values.entries)
        if (e.value != 0 || kind == AdjustKind.channelMixer) e.key: e.value
    };
    if (kept.isEmpty) return;
    var a = ImageAdjustment(kind: kind);
    for (var e in kept.entries) {
      a = a.withValue(e.key, e.value);
    }
    layers.add(ImageLayer.adjusting(kind).copyWith(adjust: a));
  }
}

/// readLightroomPreset is the preset in [text], or why there is none.
/// [fallback] names it when it has no name of its own.
(LightroomPreset?, String?) readLightroomPreset(String text, String fallback) {
  if (!text.contains("crs:")) {
    return (null, "That is not a Lightroom preset.");
  }
  var settings = <String, String>{};
  for (var m in RegExp(r'crs:(\w+)="([^"]*)"').allMatches(text)) {
    settings[m.group(1)!] = m.group(2)!;
  }
  for (var m in RegExp(r"<crs:(\w+)>([^<]*)</crs:\1>").allMatches(text)) {
    settings[m.group(1)!] = m.group(2)!.trim();
  }

  var name = RegExp(r"<crs:Name>\s*<rdf:Alt>\s*<rdf:li[^>]*>([^<]*)</rdf:li>")
          .firstMatch(text)
          ?.group(1)
          ?.trim() ??
      "";
  if (name.isEmpty) name = fallback;
  if (name.length > maxLookNameLength) {
    name = name.substring(0, maxLookNameLength);
  }

  // In Lightroom's order.
  var r = _Reading(text, settings);
  r.read.add("ConvertToGrayscale");
  if ((settings["ConvertToGrayscale"] ?? "").toLowerCase() == "true") {
    r.layers.add(ImageLayer.adjusting(AdjustKind.blackWhite));
  }
  _whiteBalance(r);
  _toneLayers(r);
  _presence(r);
  _colourMixer(r);
  _colourGrade(r);
  _grainAndVignette(r);

  var left = _leftOut(r);
  if (r.layers.isEmpty) {
    return (null, "Nothing in that preset can be done here.");
  }
  const stand = ImageElement(
      ElementBase(id: "stand-in", width: 1000, height: 1000),
      assetId: "stand-in");
  return (
    LightroomPreset(name,
        LookAction.of(stand.withLayers([ImageLayer.base, ...r.layers])), left),
    null
  );
}

/// _whiteBalance is the warmth and tint: Incremental for a JPEG's preset; a
/// raw one's is in kelvin, read from daylight.
void _whiteBalance(_Reading r) {
  var warmth = r.has("IncrementalTemperature")
      ? r.n("IncrementalTemperature") / 100
      : r.has("Temperature")
          ? (r.n("Temperature") - 5500) / 3000
          : 0.0;
  var tint = r.has("IncrementalTint")
      ? r.n("IncrementalTint") / 100
      : r.n("Tint") / 150;
  r.adjust(AdjustKind.temperature, {
    "warmth": warmth.clamp(-1.0, 1.0),
    // Lightroom's tint runs green to magenta; ours magenta to green.
    "tint": (-tint).clamp(-1.0, 1.0),
  });
}

/// _toneLayers are exposure, contrast, the shadows and highlights, and the
/// tone curves.
void _toneLayers(_Reading r) {
  r.adjust(AdjustKind.exposure, {"stops": r.n("Exposure2012")});
  r.adjust(
      AdjustKind.brightness, {"contrast": r.n("Contrast2012") / 100 * 0.35});
  r.adjust(AdjustKind.shadowsHighlights, {
    "shadows": math.max(0.0, r.n("Shadows2012")) / 100,
    "highlights": math.max(0.0, -r.n("Highlights2012")) / 100,
  });
  // What recovery cannot do -- deeper shadows, brighter highlights, the
  // white and black points -- as a gentle curve.
  var b = r.n("Blacks2012") / 100, w = r.n("Whites2012") / 100;
  var s = math.min(0.0, r.n("Shadows2012")) / 100;
  var h = math.max(0.0, r.n("Highlights2012")) / 100;
  if (b != 0 || w != 0 || s != 0 || h != 0) {
    r.layers.add(ImageLayer.adjusting(AdjustKind.curves).copyWith(
        adjust: const ImageAdjustment(kind: AdjustKind.curves)
            .withCurve(CurveChannel.rgb, [
      Offset(0, math.max(0.0, b * 0.1)),
      Offset(0.06, (0.06 + b * 0.06).clamp(0.0, 1.0)),
      Offset(0.25, (0.25 + s * 0.08).clamp(0.0, 1.0)),
      Offset(0.75, (0.75 + h * 0.08).clamp(0.0, 1.0)),
      Offset(0.94, (0.94 + w * 0.06).clamp(0.0, 1.0)),
      Offset(1, math.min(1.0, 1 + w * 0.1)),
    ])));
  }
  r.read.addAll(_curves(r.text, r.layers));
}

/// _presence is clarity and haze, vibrance and saturation.
void _presence(_Reading r) {
  r.adjust(AdjustKind.clarity, {
    "clarity": r.n("Clarity2012") / 100,
    "dehaze": r.n("Dehaze") / 100,
  });
  r.adjust(AdjustKind.vibrance, {
    "vibrance": r.n("Vibrance") / 100,
    "saturation": r.n("Saturation") / 100,
  });
}

/// _colourMixer is each band's hue, saturation and lightness.
void _colourMixer(_Reading r) {
  r.adjust(AdjustKind.colourMixer, {
    for (var (lr, ours) in _bands) ...{
      "${ours}Hue": r.n("HueAdjustment$lr") / 100,
      "${ours}Sat": r.n("SaturationAdjustment$lr") / 100,
      "${ours}Lum": r.n("LuminanceAdjustment$lr") / 100,
    }
  });
}

/// _colourGrade is split toning, or colour grading's wheels: a hue and how
/// much of it in the shadows, midtones and highlights.
void _colourGrade(_Reading r) {
  (double, double, double) push(double hue, double amount) {
    var c = HSLColor.fromAHSL(1, hue % 360, 1, 0.5).toColor();
    var mean = (c.r + c.g + c.b) / 3;
    var k = amount / 100 * 1.6;
    return ((c.r - mean) * k, (c.g - mean) * k, (c.b - mean) * k);
  }

  var shadows = push(
      r.n(r.has("SplitToningShadowHue")
          ? "SplitToningShadowHue"
          : "ColorGradeShadowHue"),
      r.n(r.has("SplitToningShadowSaturation")
          ? "SplitToningShadowSaturation"
          : "ColorGradeShadowSat"));
  var mids = push(r.n("ColorGradeMidtoneHue"), r.n("ColorGradeMidtoneSat"));
  var highs = push(
      r.n(r.has("SplitToningHighlightHue")
          ? "SplitToningHighlightHue"
          : "ColorGradeHighlightHue"),
      r.n(r.has("SplitToningHighlightSaturation")
          ? "SplitToningHighlightSaturation"
          : "ColorGradeHighlightSat"));
  r.adjust(AdjustKind.colourBalance, {
    "shadowsRed": shadows.$1,
    "shadowsGreen": shadows.$2,
    "shadowsBlue": shadows.$3,
    "midsRed": mids.$1,
    "midsGreen": mids.$2,
    "midsBlue": mids.$3,
    "highsRed": highs.$1,
    "highsGreen": highs.$2,
    "highsBlue": highs.$3,
  });
}

/// _grainAndVignette are the grain and the vignette, each over the picture.
void _grainAndVignette(_Reading r) {
  // A grain's size, and a vignette's shape, do nothing without an amount,
  // in Lightroom as here: read, they are not named as left out.
  r.read.addAll(const {
    "GrainSize",
    "PostCropVignetteMidpoint",
    "PostCropVignetteFeather"
  });
  if (r.has("GrainAmount")) {
    var grain = ImageLayer.texturing(TextureKind.grain);
    r.layers.add(grain.copyWith(
        texture: grain.texture.copyWith(values: {
      "amount": (r.n("GrainAmount") / 100).clamp(0.0, 1.0),
      "size": 1 + r.given("GrainSize", 25) / 100 * 3,
    })));
  }
  if (r.has("PostCropVignetteAmount")) {
    var amount = r.n("PostCropVignetteAmount") / 100;
    var vignette = ImageLayer.texturing(TextureKind.vignette);
    r.layers.add(vignette.copyWith(
      opacity: amount.abs().clamp(0.0, 1.0),
      // Lightroom's lighter vignette is white, screened.
      blend: amount > 0 ? LayerBlend.screen : null,
      texture: vignette.texture.copyWith(
        colour: amount > 0 ? const Color(0xFFFFFFFF) : null,
        values: {
          "radius": r.given("PostCropVignetteMidpoint", 50) / 100,
          "softness": r.given("PostCropVignetteFeather", 50) / 100,
        },
      ),
    ));
  }
}

/// _leftOut names, in words and in order, every setting the preset has that
/// was not read and does something.
List<String> _leftOut(_Reading r) => <String>{
      for (var e in r.settings.entries)
        if (!r.read.contains(e.key) &&
            !_bookkeeping.contains(e.key) &&
            e.value.isNotEmpty &&
            e.value != "0" &&
            e.value != "+0" &&
            e.value.toLowerCase() != "false")
          _plain(e.key)
    }.toList()
      ..sort();

/// _curves adds the preset's tone curves to [layers]: the whole curve and
/// each channel's, 0 to 255 in the file. It is the settings it read.
Set<String> _curves(String text, List<ImageLayer> layers) {
  var read = <String>{};
  var a = const ImageAdjustment(kind: AdjustKind.curves);
  var any = false;
  for (var (suffix, channel) in [
    ("", CurveChannel.rgb),
    ("Red", CurveChannel.red),
    ("Green", CurveChannel.green),
    ("Blue", CurveChannel.blue),
  ]) {
    var block = RegExp(
            "<crs:ToneCurvePV2012$suffix>(.*?)</crs:ToneCurvePV2012$suffix>",
            dotAll: true)
        .firstMatch(text)
        ?.group(1);
    read.add("ToneCurvePV2012$suffix");
    if (block == null) continue;
    // A point that is not two numbers ("1.2.3") is skipped, not the curve.
    var points = <Offset>[
      for (var m in RegExp(r"<rdf:li>\s*([\d.]+)\s*,\s*([\d.]+)\s*</rdf:li>")
          .allMatches(block)
          .take(maxCurvePoints))
        if ((double.tryParse(m.group(1)!), double.tryParse(m.group(2)!))
            case (var x?, var y?))
          Offset(x / 255, y / 255)
    ];
    var straight = points.every((p) => (p.dx - p.dy).abs() < 1e-6);
    if (points.length < 2 || straight) continue;
    a = a.withCurve(channel, points);
    any = true;
  }
  if (any) {
    layers.add(ImageLayer.adjusting(AdjustKind.curves).copyWith(adjust: a));
  }
  return read;
}

/// _plain is a setting's name in words: "LensProfileEnable" is "lens
/// profile enable".
String _plain(String key) => key
    .replaceAll(RegExp(r"2012$"), "")
    .replaceAllMapped(RegExp(r"(?<=[a-z])(?=[A-Z])"), (_) => " ")
    .toLowerCase();
