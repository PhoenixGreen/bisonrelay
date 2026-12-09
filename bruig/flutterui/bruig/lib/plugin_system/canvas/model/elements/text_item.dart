import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_parts.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/model/colour_map.dart';

// text_item.dart is the extra pieces (items) a text element carries besides
// its paragraph: words or pictures held to a slot of its box, so a card's
// number, title and small print are one element. Unlike a part (TextPart,
// a run of the element's own sentence), an item stands on its own.

/// TextSlot is where an item sits in the box, three across by three down.
/// Slots rather than coordinates, so items stay held to their edge when the
/// box is resized.
enum TextSlot {
  topLeft("Top left"),
  topCentre("Top centre"),
  topRight("Top right"),
  middleLeft("Middle left"),
  middleCentre("Middle"),
  middleRight("Middle right"),
  bottomLeft("Bottom left"),
  bottomCentre("Bottom centre"),
  bottomRight("Bottom right");

  final String label;
  const TextSlot(this.label);

  static TextSlot fromName(String? name) =>
      values.firstWhere((s) => s.name == name, orElse: () => TextSlot.topLeft);

  /// across and down are the slot's horizontal and vertical alignment.
  TextAlignSpec get across => switch (this) {
        TextSlot.topLeft ||
        TextSlot.middleLeft ||
        TextSlot.bottomLeft =>
          TextAlignSpec.left,
        TextSlot.topCentre ||
        TextSlot.middleCentre ||
        TextSlot.bottomCentre =>
          TextAlignSpec.center,
        _ => TextAlignSpec.right,
      };

  VerticalAlignSpec get down => switch (this) {
        TextSlot.topLeft ||
        TextSlot.topCentre ||
        TextSlot.topRight =>
          VerticalAlignSpec.top,
        TextSlot.middleLeft ||
        TextSlot.middleCentre ||
        TextSlot.middleRight =>
          VerticalAlignSpec.middle,
        _ => VerticalAlignSpec.bottom,
      };
}

/// TextBeside is what a piece is held to: a slot of the box (as made), or
/// the element's own words, beside them -- an icon before a label, a kicker
/// above a title -- wherever the words fall in the box.
enum TextBeside {
  box("A slot of the box"),
  before("Before the words"),
  after("After the words"),
  above("Above the words"),
  below("Below the words");

  final String label;
  const TextBeside(this.label);

  static TextBeside fromName(String? name) =>
      values.firstWhere((b) => b.name == name, orElse: () => box);
}

/// PieceTiming is when a piece arrives or leaves on its own, apart from
/// its text: [seconds] into the scene, or on marker [on] (a word's cue,
/// MotionTimes.markers; [seconds] where it is gone), so a kicker can sit
/// on its own word and a piece leave before the rest.
class PieceTiming {
  final double seconds;
  final String on;
  const PieceTiming({this.seconds = 0, this.on = ""});

  Map<String, dynamic> toJson() => {
        "s": seconds,
        if (on.isNotEmpty) "on": on,
      };

  static PieceTiming? fromJson(Object? json) => json is Map
      ? PieceTiming(
          seconds: jsonDouble(json["s"], 0).clamp(0.0, 36000.0),
          on: jsonStr(json["on"]) ?? "")
      : null;

  @override
  bool operator ==(Object other) =>
      other is PieceTiming && other.seconds == seconds && other.on == on;

  @override
  int get hashCode => Object.hash(seconds, on);
}

final String _plainBox = jsonEncode(const BoxSpec(padding: 0).toJson());

/// TextItem is one extra piece of a text element: its words or picture, how
/// it is set, and which of the nine slots it is in.
class TextItem {
  /// id survives edits, so the on-canvas editor keeps hold of the right item
  /// across rebuilds and reorders.
  final String id;

  final String text;

  /// name is what the panel calls this piece, or empty to show [says].
  final String name;

  /// spec is this piece's own setting, not overrides of the element's. The
  /// slot decides alignment, so [TextSpec.align] and
  /// [TextSpec.verticalAlign] are not read (see textItemRects).
  final TextSpec spec;

  final TextSlot slot;

  final TextIcon? icon;

  /// gap is the room in design units between this piece and the one before
  /// it in its slot's stack, or for the first piece the box edge its slot
  /// holds it to. A slot's pieces keep exactly their gaps however the box is
  /// resized; pieces in different slots move apart as it grows.
  final double gap;

  /// box is drawn behind this piece (see BoxSpec); by default transparent,
  /// unpadded.
  final BoxSpec box;

  /// side is the room kept from the edge its slot holds it to sideways
  /// (rightwards for left or middle slots); negative moves it the other way.
  final double side;

  /// down moves the piece down (up, negative) from where its slot puts it,
  /// leaving the rest of its slot's stack where it was: a picture dragged
  /// on the canvas. [side] is the sideways move.
  final double down;

  /// hidden leaves the piece out of the drawing while it keeps its place.
  final bool hidden;

  /// locked is a piece the canvas will not open for typing.
  final bool locked;

  /// beside holds it to the element's own words rather than to [slot]: its
  /// [gap] the room between them, [side] and [down] its nudges.
  final TextBeside beside;

  /// arrives and leaves are when it comes and goes on its own, or null to
  /// come and go with its text.
  final PieceTiming? arrives;
  final PieceTiming? leaves;

  const TextItem({
    required this.id,
    this.text = "",
    this.name = "",
    this.spec = const TextSpec(),
    this.slot = TextSlot.topLeft,
    this.icon,
    this.box = const BoxSpec(padding: 0),
    this.gap = 0,
    this.side = 0,
    this.down = 0,
    this.hidden = false,
    this.locked = false,
    this.beside = TextBeside.box,
    this.arrives,
    this.leaves,
  });

  /// _defaults is one as made: what a saved one means by leaving a
  /// field out.
  static const _defaults = TextItem(id: "");

  bool get isIcon => icon != null;

  /// freshIcon is a new picture piece awaiting a picture.
  factory TextItem.freshIcon(TextSlot slot) => TextItem(
        id: newElementId(),
        slot: slot,
        icon: const TextIcon(size: 48),
      );

  /// fresh is a new item in [slot], in [like]'s face at a smaller regular
  /// weight, since an added piece usually belongs with the element's type.
  factory TextItem.fresh(TextSlot slot, TextSpec like) => TextItem(
        id: newElementId(),
        text: "Text",
        slot: slot,
        spec: like.copyWith(
          fontSize: (like.fontSize * 0.55).clamp(8.0, 400.0),
          weight: 400,
        ),
      );

  TextItem copyWith({
    String? text,
    String? name,
    TextSpec? spec,
    TextSlot? slot,
    TextIcon? icon,
    BoxSpec? box,
    double? gap,
    double? side,
    double? down,
    bool? hidden,
    bool? locked,
    TextBeside? beside,
    PieceTiming? arrives,
    bool clearArrives = false,
    PieceTiming? leaves,
    bool clearLeaves = false,
  }) =>
      TextItem(
        id: id,
        text: text ?? this.text,
        name: name ?? this.name,
        spec: spec ?? this.spec,
        slot: slot ?? this.slot,
        icon: icon ?? this.icon,
        box: box ?? this.box,
        gap: gap ?? this.gap,
        side: side ?? this.side,
        down: down ?? this.down,
        hidden: hidden ?? this.hidden,
        locked: locked ?? this.locked,
        beside: beside ?? this.beside,
        arrives: clearArrives ? null : arrives ?? this.arrives,
        leaves: clearLeaves ? null : leaves ?? this.leaves,
      );

  /// mapColours maps its type, picture and box; all hidden while the piece
  /// is (it is saved all the same).
  TextItem mapColours(ColourMap f) {
    var g = f.shownOnlyIf(!hidden);
    var p = ColourPass(g);
    var spec = p.part(this.spec, (s) => s.mapColours(g));
    var icon = p.partOrNone(this.icon, (i) => i.mapColours(g));
    var box = p.part(this.box, (b) => b.mapColours(g));
    if (!p.changed) return this;
    return copyWith(spec: spec, icon: icon, box: box);
  }

  /// movedBy is this piece pushed [by] on the page, in an element drawn
  /// turned [turn] degrees: counted in the element's own frame, so it goes
  /// the way it was pushed, and leftwards from a slot held to the right.
  TextItem movedBy(Offset by, double turn) {
    var r = turn * math.pi / 180;
    var c = math.cos(r), s = math.sin(r);
    var across = slot.across == TextAlignSpec.right ? -1 : 1;
    return copyWith(
        side: side + (by.dx * c + by.dy * s) * across,
        down: down + (-by.dx * s + by.dy * c));
  }

  /// scaledBy scales its type, picture (its box and underline too), box and
  /// spacing; slot and text stay.
  TextItem scaledBy(double by) => copyWith(
        spec: spec.scaledBy(by),
        icon: icon?.copyWith(
            size: icon!.size * by,
            outlineWidth: icon!.outlineWidth * by,
            box: icon!.box.scaledBy(by),
            underline: icon!.underline?.scaledBy(by)),
        box: box.scaledBy(by),
        gap: gap * by,
        side: side * by,
        down: down * by,
      );

  /// says is what the panel calls this item: its name, "Picture", its first
  /// line cut short, or its slot when it has no words yet.
  String get says {
    if (name.trim().isNotEmpty) return name.trim();
    if (isIcon) return "Picture";
    var one = text.trim().split("\n").first.trim();
    if (one.isEmpty) return slot.label;
    return one.length <= 18 ? one : "${one.substring(0, 17)}…";
  }

  Map<String, dynamic> toJson() => {
        "id": id,
        if (text.isNotEmpty) "t": text,
        if (name.isNotEmpty) "name": name,
        "slot": slot.name,
        if (gap != _defaults.gap) "gap": gap,
        if (side != _defaults.side) "side": side,
        if (down != _defaults.down) "dn": down,
        if (icon != null) "icon": icon!.toJson(),
        if (jsonEncode(box.toJson()) != _plainBox) "box": box.toJson(),
        "spec": spec.toJson(),
        if (hidden) "hid": true,
        if (locked) "lock": true,
        if (beside != TextBeside.box) "beside": beside.name,
        if (arrives != null) "in": arrives!.toJson(),
        if (leaves != null) "out": leaves!.toJson(),
      };

  factory TextItem.fromJson(Map<String, dynamic> json) => TextItem(
        id: switch (jsonId(json["id"], "")) {
          "" => newElementId(),
          var id => id,
        },
        text: jsonString(json["t"], _defaults.text),
        name: jsonLabel(json["name"], _defaults.name),
        slot: TextSlot.fromName(jsonStr(json["slot"])),
        gap: jsonLength(json["gap"], 0, signed: true),
        // As far as a page is wide, as a picture may be dragged right across
        // its box.
        side: jsonLength(json["side"], 0, signed: true),
        down: jsonLength(json["dn"], 0, signed: true),
        box: json["box"] is Map<String, dynamic>
            ? BoxSpec.fromJson((json["box"] as Map).cast<String, dynamic>())
            : const BoxSpec(padding: 0),
        icon: json["icon"] is Map<String, dynamic>
            ? TextIcon.fromJson((json["icon"] as Map).cast<String, dynamic>())
            : null,
        spec: json["spec"] is Map<String, dynamic>
            ? TextSpec.fromJson((json["spec"] as Map).cast<String, dynamic>())
            : const TextSpec(),
        hidden: json["hid"] == true,
        locked: json["lock"] == true,
        beside: TextBeside.fromName(jsonStr(json["beside"])),
        arrives: PieceTiming.fromJson(json["in"]),
        leaves: PieceTiming.fromJson(json["out"]),
      );
}
