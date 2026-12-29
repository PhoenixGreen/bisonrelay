import 'package:flutter/painting.dart';

import 'package:bruig/components/paint_spec.dart';
import 'package:bruig/plugin_system/canvas/model/backdrop.dart';
import 'package:bruig/plugin_system/canvas/model/bones.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_animation.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/colour_cube.dart';
import 'package:bruig/plugin_system/canvas/model/edge_mask.dart';
import 'package:bruig/plugin_system/canvas/model/elements/background_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/button_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/camera_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/chart_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/code_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/counter_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_animation.dart';
import 'package:bruig/plugin_system/canvas/model/elements/element_loop.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_adjustment.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_effects.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_layers.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_mask.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_strokes.dart';
import 'package:bruig/plugin_system/canvas/model/elements/layout_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/line_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/metronome_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/path_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/play_task_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/player_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/stroke.dart';
import 'package:bruig/plugin_system/canvas/model/elements/synth_module_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/table_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_animation.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_item.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_parts.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_connect.dart';
import 'package:bruig/plugin_system/canvas/model/elements/vector_element.dart';
import 'package:bruig/plugin_system/canvas/model/parallax_scenery.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_effects.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_layers.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_light.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_rings.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_spec.dart';
import 'package:bruig/plugin_system/canvas/model/stage_camera.dart';
import 'package:bruig/plugin_system/canvas/model/stage_set.dart';
import 'package:bruig/plugin_system/canvas/model/stage_spot.dart';
import 'package:bruig/plugin_system/canvas/model/synth_patch.dart';
import 'package:bruig/plugin_system/canvas/model/text_document.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/ui/element_factory.dart';

import 'chart_samples.dart';
import 'table_samples.dart';

// element_samples.dart is one of every kind in the Add menu, for tests that
// should hold of every element: read back as written, survive a hostile
// file, draw, open a panel. A kind with sorts of its own (each synth module,
// each chart type) is here once for each sort.

/// elementSamples are (name, element) pairs: every ElementKind as it is
/// first added, then the sorts.
List<(String, CanvasElement)> elementSamples() {
  var doc = const CanvasDocument(frames: 96, frameRate: 24);
  var base = <(String, CanvasElement)>[
    for (var kind in ElementKind.values) (kind.label, newElement(kind, doc)),
  ];
  var chart = newElement(ElementKind.chart, doc) as ChartElement;
  var synth = newElement(ElementKind.synth, doc) as SynthModuleElement;
  return [
    ...base,
    for (var t in ChartType.values)
      if (t != chart.type) ("Chart: ${t.label}", chart.copyWith(type: t)),
    for (var m in SynthModuleKind.values)
      if (m != synth.module)
        ("Synth module: ${m.label}", SynthModuleElement(synth.base, module: m)),
  ];
}

/// filledSamples are elements as they are after use rather than as first
/// added: a panel that lists one row per player, column, series or file
/// overruns at twelve long-named ones, not at the three it starts with.
List<(String, CanvasElement)> filledSamples() {
  var doc = const CanvasDocument(frames: 96, frameRate: 24);
  const long = "Wolverhampton Wanderers Reserves";
  var team = newElement(ElementKind.player, doc) as TeamElement;
  var players = [
    for (var (i, p) in team.players.indexed)
      p.copyWith(
        number: "${i + 10}",
        name: "$long $i",
        captain: i == 0,
        highlight: i.isEven,
        locked: i % 3 == 0,
        hidden: i % 4 == 1,
        photo: i == 2 ? "photo-asset" : null,
      ),
  ];
  var table = newElement(ElementKind.table, doc) as TableElement;
  var chart = newElement(ElementKind.chart, doc) as ChartElement;
  var code = newElement(ElementKind.code, doc) as CodeElement;
  var text = newElement(ElementKind.text, doc) as TextElement;
  var task = newElement(ElementKind.playTask, doc) as PlayTaskElement;
  var stage = fullStage(doc);
  return [
    ("Team, filled", team.copyWith(players: players)),
    (
      "Table, filled",
      table.copyWith(rows: [
        [for (var c = 0; c < 9; c++) "$long column $c"],
        for (var r = 0; r < 14; r++)
          [for (var c = 0; c < 9; c++) "${r * c} $long"],
      ])
    ),
    ("Table, every part used", fullTable(table)),
    (
      "Chart, filled",
      chart.copyWith(
          data: ChartData(
        categories: [for (var i = 0; i < 16; i++) "$long $i"],
        series: [
          for (var s = 0; s < 10; s++)
            ChartSeries(
                name: "$long series $s",
                color: Color(0xFF000000 + s * 0x151515),
                values: [for (var i = 0; i < 16; i++) (i * s % 7).toDouble()]),
        ],
      ))
    ),
    ("Chart, every part used", fullChart(chart)),
    (
      "Code, filled",
      code.copyWith(files: [
        for (var i = 0; i < 8; i++)
          CodeFile(
              id: "f$i",
              name: "a_very_long_file_name_for_testing_$i.dart",
              text: "void main() {}\n" * 40),
      ])
    ),
    ("Text, filled", text.copyWith(text: "$long " * 60)),
    ("Text, every part used", fullText(text)),
    ...fullStrokes(doc),
    ...fullParts(doc),
    ("Image, every part used", fullPicture(doc)),
    ("Vector, every part used", fullDrawing(doc)),
    ("Background, every part used", fullBackground(doc)),
    ("Background, a 3D stage with every setting", stage),
    ("Background, scenery with every layer", fullScenery(doc)),
    ("Shape, standing on a 3D stage", fullSpot(doc, stage)),
    (
      "Play task, filled",
      task.copyWith(text: "$long " * 4, checks: [
        for (var (i, k) in PlayCheckKind.values.indexed)
          PlayCheck(k, "$long step $i " * 3,
              steps: "C2 C3+E3+G3 F#4 Bb5", count: 3, percent: 90),
      ])
    ),
  ];
}

/// fullStrokes are a shape, a line and a path with every field set away
/// from what a new one has: a speech bubble, a star, a labelled shape with
/// its own corners and padding, painted and faded; a line with both ends, a
/// dash, a bow and a fade, flipped; an open and a closed path with handles,
/// timed points, ends, a dash, a fade and a follower. A received file may
/// hold any of it, and a panel must open on all of it.
List<(String, CanvasElement)> fullStrokes(CanvasDocument doc) {
  var shape = newElement(ElementKind.shape, doc) as ShapeElement;
  var line = newElement(ElementKind.line, doc) as LineElement;
  var path = newElement(ElementKind.path, doc) as PathElement;
  const fade = GradientSpec(to: Color(0xFFE53935), angle: 30);
  var openPath = path.copyWith(
    nodes: PathElement.defaultNodes(frames: doc.frames),
    color: const Color(0xFF66BB6A),
    fade: fade,
    strokeWidth: 5,
    cap: LineStrokeCap.square,
    startEnd: LineEnd.circle,
    endEnd: LineEnd.openArrow,
    endSize: 1.8,
    dash: 9,
    follow: const PathFollow(elementId: "a-follower"),
  );
  return [
    (
      "Shape, speech bubble with every field set",
      shape.copyWith(
          shape: ShapeKind.speechBubble,
          bubble: const SpeechBubbleSpec(
              body: BubbleBody.cloud,
              tail: BubbleTail.curved,
              tailAngle: 200,
              tailLength: 0.8,
              tailWidth: 0.5,
              curl: -0.7)),
    ),
    (
      "Shape, star",
      shape.copyWith(shape: ShapeKind.star, points: 7, innerRatio: 0.6),
    ),
    (
      "Shape, every part used",
      shape.copyWith(
        text: "A label in the shape",
        textSpec: const TextSpec(fontSize: 20, weight: 600, letterSpacing: 1),
        padding: 6,
        padL: 4,
        padT: 10,
        padR: 14,
        padB: 8,
        cornerRadius: 12,
        radTL: 2,
        radTR: 8,
        radBR: 16,
        radBL: 24,
        painted: const TextFill(
            kind: TextFillKind.pattern,
            pattern: ProceduralSpec(style: ProceduralStyle.crosshatch),
            zoom: 1.5),
        fillFade: fade,
        strokeWidth: 3,
        strokeColor: const Color(0xFFFFA726),
        strokeFade: const GradientSpec(to: Color(0xFF3D7EFF), angle: 90),
      ),
    ),
    (
      "Line, every part used",
      line.copyWith(
        color: const Color(0xFFFFA726),
        fade: fade,
        strokeWidth: 6,
        cap: LineStrokeCap.round,
        startEnd: LineEnd.arrow,
        endEnd: LineEnd.hollowDiamond,
        endSize: 1.6,
        dash: 10,
        curvature: 0.3,
        flipped: true,
      ),
    ),
    ("Path, open, every part used", openPath),
    (
      "Path, closed, every part used",
      openPath.copyWith(
          closed: true,
          guide: true,
          follow: const PathFollow(elementId: "a-team", playerIndex: 2)),
    ),
  ];
}

/// fullParts are a counter, a button, a camera, a Layout and a metronome
/// with what a new one leaves out set: a counter in each mode that writes
/// its keys (a run with every part used, a game's count with buttons, a
/// clock, a page number), a button with each kind of target (a sound, a
/// scene, a link), a camera aimed and focused on a stage, a Layout of each
/// mode with its reading order set, and a metronome away from its
/// defaults. A received file may hold any of it, and a panel must open on
/// all of it.
List<(String, CanvasElement)> fullParts(CanvasDocument doc) {
  var counter = newElement(ElementKind.counter, doc) as CounterElement;
  var button = newElement(ElementKind.button, doc) as ButtonElement;
  var camera = newElement(ElementKind.camera, doc) as CameraElement;
  var layout = newElement(ElementKind.layout, doc) as LayoutElement;
  var metronome = newElement(ElementKind.metronome, doc) as MetronomeElement;
  const fade = GradientSpec(to: Color(0xFFE53935), angle: 30);
  const animation = ElementAnimation(
      preset: ElementAnimationPreset.fadeUp,
      exit: ElementAnimationPreset.slideLeft);
  var everyCounterPart = counter.copyWith(
    from: -12.5,
    to: 2500,
    decimals: 2,
    separator: CounterSeparator.space,
    before: "About ",
    after: " kilograms",
    gap: 0.75,
    loose: true,
    beforeAt: const Offset(-0.4, -0.3),
    afterAt: const Offset(0.4, 0.35),
    numberStyle: "Big figures",
    wordStyle: "Small words",
    box: const BoxSpec(
        fill: Color(0xFF223344),
        fillFade: fade,
        borderWidth: 2,
        borderRadius: 10,
        padding: 6,
        padL: 12),
    fit: false,
    keyed: false,
    source: CounterSource.run,
    rate: 2.5,
    loop: true,
    running: true,
    buttons: CounterButton.values,
    buttonSpec: const TextSpec(fontSize: 11, weight: 700),
    buttonBox: const BoxSpec(fill: Color(0xFF3D7EFF), borderRadius: 3),
    looseButtons: true,
    buttonAt: const [Offset(-0.3, 0.4), Offset(0, 0.4), Offset(0.3, 0.4)],
    buttonSize: const Size(0.25, 0.2),
    animation: animation,
  );
  var cells = [
    for (var i = 0; i < 5; i++) LayoutCell(id: "cell$i", name: "Panel $i"),
  ];
  return [
    ("Counter, live, every part used", everyCounterPart),
    (
      "Counter, a game count with buttons",
      counter.copyWith(
          keyed: false,
          source: CounterSource.game,
          gameCount: "coins",
          buttons: const [CounterButton.reset, CounterButton.input]),
    ),
    (
      "Counter, a clock",
      counter.copyWith(
          keyed: false,
          source: CounterSource.clock,
          separator: CounterSeparator.hours),
    ),
    (
      "Counter, a page number",
      counter.copyWith(source: CounterSource.page, mirrored: true),
    ),
    (
      "Button, plays a sound",
      button.copyWith(
        label: "Play the theme",
        textSpec: const TextSpec(fontSize: 18, textCase: TextCase.upper),
        box: const BoxSpec(
            fill: Color(0xFF66BB6A),
            fillFade: fade,
            borderWidth: 2,
            borderColor: Color(0xFF111111),
            borderRadius: 12,
            painted: TextFill(
                kind: TextFillKind.pattern,
                pattern: ProceduralSpec(style: ProceduralStyle.crosshatch))),
        hoverFill: const Color(0xFF81C784),
        hoverTextColor: const Color(0xFF111111),
        action: const ButtonAction(
            kind: ButtonActionKind.toggleSound, elementId: "a-sound"),
        animation: animation,
      ),
    ),
    (
      "Button, goes to a scene",
      button.copyWith(
          action: const ButtonAction(
              kind: ButtonActionKind.goToScene, elementId: "scene-two")),
    ),
    (
      "Button, opens a link",
      button.copyWith(
          action: const ButtonAction(
              kind: ButtonActionKind.openLink,
              url: "https://example.com/a/page?with=a&query")),
    ),
    (
      "Button, plays to a frame",
      button.copyWith(
          action: const ButtonAction(
              kind: ButtonActionKind.playToFrame, frame: 72)),
    ),
    (
      "Camera, aimed and focused, on a stage",
      camera
          .withView(const StageCamera(
              yaw: 30, pitch: 20, distance: 9, lens: 50, tx: 1, ty: 2, tz: -3))
          .copyWith(
            focus: -0.4,
            focusOn: "a-shape",
            blur: 12,
            parallax: 0.5,
            vignette: 0.6,
            vignetteSoft: 0.3,
            motionBlur: 0.4,
            aim: "a-chart",
            aimAt: "item:Arsenal",
            aimFill: 0.8,
          ),
    ),
    (
      "Layout, five panels beside a cut neighbour",
      layout.copyWith(
        mode: LayoutMode.panels,
        // The first cell's neighbour is itself cut, and so is one below.
        root: const LayoutNode.cut(
          vertical: false,
          at: 0.35,
          tilt: 4,
          a: LayoutNode.leaf("cell0"),
          b: LayoutNode.cut(
            vertical: true,
            at: 0.4,
            gutter: 30,
            a: LayoutNode.cut(
                vertical: false,
                at: 0.5,
                a: LayoutNode.leaf("cell1"),
                b: LayoutNode.leaf("cell2")),
            b: LayoutNode.cut(
                vertical: false,
                at: 0.6,
                tilt: -8,
                a: LayoutNode.leaf("cell3"),
                b: LayoutNode.leaf("cell4")),
          ),
        ),
        cells: [
          ...cells.take(2),
          cells[2].copyWith(
              style: const BoxSpec(fill: Color(0xFFFFA726), borderWidth: 6)),
          ...cells.skip(3),
        ],
        gutter: 18,
        rowGutter: 12,
        margin: 8,
        gutterColor: const Color(0xFFFFFFFF),
        order: const ["cell3", "cell0", "cell1"],
        unread: const ["cell4"],
      ),
    ),
    (
      "Layout, a grid with spans",
      layout.copyWith(
        mode: LayoutMode.grid,
        columns: const [1, 2, 1],
        rows: const [2, 1],
        cells: [
          cells[0].copyWith(colSpan: 2),
          cells[1].copyWith(col: 2, rowSpan: 2),
          cells[2].copyWith(row: 1),
          cells[3].copyWith(col: 1, row: 1),
        ],
        cellStyle: const BoxSpec(
            fill: Color(0x22FFFFFF), borderRadius: 18, borderWidth: 1.5),
        order: const ["cell2", "cell0"],
      ),
    ),
    (
      "Layout, free cells shaped and turned",
      layout.copyWith(
        mode: LayoutMode.free,
        cells: [
          for (var (i, shape) in LayoutCellShape.values.indexed)
            LayoutCell(
                id: "free$i",
                name: "Frame $i",
                x: 0.05 + i * 0.15,
                y: 0.1 + i * 0.1,
                width: 0.2,
                height: 0.25,
                turn: -30 + i * 12,
                shape: shape,
                style: i.isEven
                    ? null
                    : const BoxSpec(
                        fill: Color(0xFF3D7EFF),
                        borderWidth: 3,
                        borderRadius: 6)),
        ],
        order: const ["free3", "free1"],
        unread: const ["free5"],
      ),
    ),
    (
      "Metronome, away from its defaults",
      metronome.copyWith(
          bpm: 72,
          beats: 7,
          body: const Color(0xFF2E5E4E),
          accent: const Color(0xFF64B5F6)),
    ),
  ];
}

/// fullText is [text] with every part of a text in use: pieces of words and
/// a picture, parts with marks and an arrival, its own marks, columns, wrap,
/// a document, an arrival of its own and a line to ride. Nonsense together
/// (a line wins over the box), but a received file may hold all of it.
TextElement fullText(TextElement text) => text.copyWith(
      text: "Spend or burn the ledger's own words",
      // No outline, shadow or glow: those are read as looks (text_looks.dart).
      textSpec: const TextSpec(letterSpacing: 2, lineHeight: 1.4),
      box: const BoxSpec(
          fill: Color(0x33000000),
          borderWidth: 2,
          borderRadius: 8,
          padding: 12,
          padL: 20),
      items: const [
        TextItem(
            id: "kicker",
            text: "LEDGER",
            name: "Kicker",
            gap: 12,
            side: 4,
            box: BoxSpec(fill: Color(0xFF223344), borderRadius: 4)),
        TextItem(
            id: "badge",
            slot: TextSlot.bottomRight,
            icon: TextIcon(
                assetId: "badge-asset",
                size: 48,
                underline: PartUnderline(width: 2))),
      ],
      parts: const [
        TextPart(
            from: 1,
            to: 2,
            weight: 800,
            scale: 1.5,
            family: "Oswald",
            outlineWidth: 1,
            highlight: PartHighlight(radius: 3),
            underline: PartUnderline(away: 4),
            animation: TextPartAnimation(
                arrival: TextAnimation(preset: TextAnimationPreset.highlight),
                offset: 6)),
      ],
      highlight: const PartHighlight(padLeft: 6),
      underline: const PartUnderline(width: 2),
      columns: const TextColumns(
          count: 2, gap: 30, ruleStyle: ColumnRuleStyle.solid),
      wrap: const TextWrap(on: true, gap: 16),
      document: const TextDocumentRef(folder: "notes", name: "ledger.md"),
      documentParts: const [TextPart(from: 3, to: 3, italic: true)],
      animation: const TextAnimation(
          preset: TextAnimationPreset.words,
          draw: TextDrawSpec(padLeft: 4, radius: 2)),
      style: "Heading",
      flowTo: "next-box",
      curve: const TextOnCurve(elementId: "a-line", spacing: 2, offset: 0.2),
    );

/// fullPicture is a picture with every part of one in use: a layer of each
/// kind (a colour under the picture, the rest over it, so a sweep that
/// tries a list's first few entries meets a layer that is not the base), a
/// mask with marks of each kind and a found subject, paint and
/// retouching strokes, a warp, the background taken out by example with
/// brush strokes and hints, effects, adjustments with curves, a mixer, a
/// gradient map and a colour table read in, a texture, an outline, an
/// overlay and a frame. A received file may hold any of it, and a panel
/// must open on all of it.
ImageElement fullPicture(CanvasDocument doc) {
  var image = newElement(ElementKind.image, doc) as ImageElement;
  const orange = Color(0xFFFFA726), blue = Color(0xFF3D7EFF);
  const brush = StrokeMark(
    kind: StrokeKind.paint,
    points: [Offset(0.2, 0.3), Offset(0.5, 0.4), Offset(0.8, 0.35)],
    pressure: [0.2, 0.8, 0.5],
    tilt: [Offset(0.1, -0.2), Offset(0.3, 0), Offset(-0.1, 0.4)],
    radius: 0.04,
    hardness: 0.8,
    strength: 0.9,
    colour: orange,
    tip: BrushTip(roundness: 0.5, angle: 30, scatter: 0.4, grain: 0.3),
  );
  const marks = [
    MaskMark(
        kind: MaskMarkKind.brush,
        points: [Offset(0.1, 0.1), Offset(0.3, 0.2)],
        pressure: [0.4, 0.9],
        radius: 0.05,
        hardness: 0.3,
        strength: 0.7),
    MaskMark(
        kind: MaskMarkKind.lasso,
        hide: false,
        points: [Offset(0.6, 0.6), Offset(0.9, 0.6), Offset(0.75, 0.9)]),
    MaskMark(
        kind: MaskMarkKind.fade,
        points: [Offset(0.5, 0.5), Offset(0.9, 0.9)],
        radial: true,
        strength: 0.5),
  ];
  const mask = ImageMask(
      subject: "subject-asset",
      marks: marks,
      refine: MaskRefine(
          shift: 2, smooth: 3, feather: 4, contrast: 0.5, decontaminate: 0.6),
      invert: true);
  var warp = ImageWarp.even(3, 2);
  warp = warp.withPoints([
    for (var (i, p) in warp.points.indexed)
      i == 5 ? p + const Offset(0.08, -0.05) : p
  ]);
  const removal = BackgroundRemoval(
    mode: RemovalMode.learn,
    keyColor: Color(0xFF00FF00),
    tolerance: 0.3,
    softness: 0.1,
    edge: 0.2,
    threshold: 0.6,
    invert: true,
    strokes: [
      RemovalStroke(
          points: [Offset(0.1, 0.1), Offset(0.2, 0.15)],
          radius: 0.06,
          keep: true,
          hardness: 0.5,
          snap: 0.3,
          fill: true,
          fillInside: true),
    ],
    hints: [
      RemovalStroke(points: [Offset(0.05, 0.9)], radius: 0.04, keep: false),
      RemovalStroke(points: [Offset(0.5, 0.5)], radius: 0.04, keep: true),
    ],
  );
  var look = PictureLook(
      place: const Rect.fromLTWH(500, 100, 400, 300),
      turn: 15,
      assetId: "layer-picture",
      fit: ImageFit.contain,
      colours: const PictureColours(tint: blue),
      frame: ShapeKind.hexagon,
      warp: warp,
      mask: const ImageMask(marks: marks),
      outline: const ImageOutline(color: orange, width: 2),
      retouch: const [
        StrokeMark(
            kind: StrokeKind.heal, points: [Offset(0.4, 0.4)], radius: 0.03),
      ]);
  return image.copyWith(
    assetId: "picture-asset",
    fit: ImageFit.cover,
    box: const BoxSpec(
        padding: 6, borderWidth: 2, borderColor: blue, borderRadius: 8),
    removal: removal,
    colours: const PictureColours(
        filter: ImageFilterPreset.warm,
        saturation: 1.3,
        brightness: 0.9,
        tint: Color(0x40FF0000),
        overlay: blue,
        blend: OverlayBlend.softLight),
    crop: const ImageCrop(left: 0.05, top: 0.1, right: 0.95, bottom: 0.9),
    framing: const ImageFraming(x: 0.3, y: 0.7, zoom: 1.5),
    warp: warp,
    frame: ShapeKind.star,
    outline: const ImageOutline(
        color: orange, width: 4, style: OutlineStyle.glow, feather: 0.5),
    animation: const ElementAnimation(preset: ElementAnimationPreset.fadeUp),
    mask: mask,
    retouch: const [
      StrokeMark(
          kind: StrokeKind.clone,
          points: [Offset(0.3, 0.3), Offset(0.35, 0.32)],
          source: Offset(0.1, -0.05)),
      StrokeMark(
          kind: StrokeKind.dodge, points: [Offset(0.6, 0.6)], strength: 0.4),
    ],
    scaleContent: true,
    clip: true,
    layers: [
      ImageLayer(
          id: "fill",
          kind: LayerKind.fill,
          blend: LayerBlend.overlay,
          opacity: 0.5,
          fill: const PaintSpec(orange,
              gradient: GradientSpec(to: blue, angle: 45)),
          mask: const ImageMask(marks: marks),
          clip: true),
      ImageLayer.base.copyWith(
          name: "The photograph",
          basePlace: const Rect.fromLTWH(-50, 20, 1100, 950),
          flipX: true,
          opacity: 0.9,
          blend: LayerBlend.multiply,
          cueLength: 12,
          effects: const [
            LayerEffect(kind: EffectKind.dropShadow, colour: blue),
            LayerEffect(kind: EffectKind.blur, values: {"amount": 12}),
          ]),
      ImageLayer(
          id: "picture",
          kind: LayerKind.picture,
          name: "A placed picture",
          look: look,
          flipY: true,
          loop: const ElementLoop(preset: LoopPreset.float, cycle: 36),
          cue: VectorCue.gap,
          cueGap: -4,
          effects: const [
            LayerEffect(kind: EffectKind.outerGlow, values: {"size": 40}),
            LayerEffect(kind: EffectKind.motionBlur, on: false),
          ]),
      ImageLayer(
          id: "paint",
          kind: LayerKind.paint,
          locked: true,
          strokes: const [
            brush,
            StrokeMark(
                kind: StrokeKind.erase,
                points: [Offset(0.5, 0.4)],
                radius: 0.02),
          ],
          mask: const ImageMask(marks: marks)),
      ImageLayer(
          id: "curves",
          kind: LayerKind.adjustment,
          adjust: const ImageAdjustment(kind: AdjustKind.curves).withCurve(
              CurveChannel.red,
              const [Offset(0, 0.1), Offset(0.5, 0.6), Offset(1, 0.9)])),
      ImageLayer(
          id: "mixer",
          kind: LayerKind.adjustment,
          adjust: const ImageAdjustment(
              kind: AdjustKind.colourMixer,
              values: {"orangeSat": -0.5, "blueHue": 20})),
      ImageLayer(
          id: "gradient-map",
          kind: LayerKind.adjustment,
          adjust: const ImageAdjustment(
              kind: AdjustKind.gradientMap,
              fade: PaintSpec(Color(0xFF14213D),
                  gradient: GradientSpec(to: orange)))),
      ImageLayer(
          id: "table",
          kind: LayerKind.adjustment,
          adjust: ImageAdjustment(
              kind: AdjustKind.colourTable,
              cube: ColourCube.identity(3),
              tableName: "A table read in",
              values: const {"amount": 0.7})),
      ImageLayer(
          id: "texture",
          kind: LayerKind.texture,
          blend: LayerBlend.screen,
          texture: const TextureSpec(
              kind: TextureKind.lightLeak,
              values: {"size": 0.7},
              colour: orange,
              second: blue,
              seed: 7)),
      ImageLayer(
          id: "retouch-under",
          kind: LayerKind.paint,
          visible: false,
          strokes: const [
            StrokeMark(
                kind: StrokeKind.sharpen,
                points: [Offset(0.4, 0.6), Offset(0.45, 0.62)]),
            StrokeMark(kind: StrokeKind.smudge, points: [Offset(0.7, 0.2)]),
          ]),
    ],
  );
}

/// fullDrawing is a drawing taken apart with every record a drawing can
/// hold: a box filled with a fade and lined with a dash, merged into one
/// layer with an open curve whose points have handles, widths and their
/// own ends and corners; tints and rub-outs; words on the box, which is
/// repeated and sized from a sheet; a shape that is still text; a head
/// with a hole cut by a second shape combined into it; a connector from
/// the box to the head; hidden, locked words alone; bones posed, pinned
/// and kept as a named pose; a crop, a fit and a tint over the whole. A
/// received file may hold any of it, and a panel must open on all of it.
VectorElement fullDrawing(CanvasDocument doc) {
  var drawing = newElement(ElementKind.vector, doc) as VectorElement;
  const red = Color(0xFFE53935), blue = Color(0xFF3D7EFF);
  const ink = Color(0xFF202124), orange = Color(0xFFFFA726);
  const box = VectorPath([
    VectorNode(20, 20),
    VectorNode(120, 20),
    VectorNode(120, 90),
    VectorNode(20, 90),
  ], closed: true);
  const curve = VectorPath([
    VectorNode(20, 120,
        outX: 30,
        outY: -20,
        smooth: true,
        mirrored: true,
        cap: StrokeCap.round),
    VectorNode(100, 140,
        inX: -20,
        inY: -10,
        outX: 30,
        outY: 15,
        smooth: true,
        width: 2,
        join: StrokeJoin.round),
    VectorNode(170, 120, inX: -30, inY: 20, width: 0.5),
  ]);
  const words = [
    VectorPath([VectorNode(30, 170), VectorNode(40, 190), VectorNode(50, 170)]),
    VectorPath([VectorNode(60, 170), VectorNode(60, 190)], part: 1),
  ];
  const head = VectorPath([
    VectorNode(150, 20, outX: 17, inX: -17, smooth: true),
    VectorNode(180, 50, inY: -17, outY: 17, smooth: true),
    VectorNode(150, 80, inX: 17, outX: -17, smooth: true),
    VectorNode(120, 50, inY: 17, outY: -17, smooth: true),
  ], closed: true);
  const hole = VectorPath([
    VectorNode(140, 40),
    VectorNode(160, 40),
    VectorNode(150, 60),
  ], closed: true);
  const pose = BonePose(turns: {"b2": 20}, moves: {"b1": Offset(2, -3)});
  return drawing.copyWith(
    assetId: "drawing.svg",
    viewBox: const Rect.fromLTWH(0, 0, 200, 200),
    fit: VectorFit.cover,
    handleColor: const Color(0xFFFF00FF),
    handleSize: 10,
    tint: const Color(0x80FFA726),
    crop: const ImageCrop(left: 0.05, top: 0.05, right: 0.95, bottom: 0.95),
    animation: const ElementAnimation(preset: ElementAnimationPreset.fadeUp),
    bones: const [
      VectorBone(
          id: "b1", name: "Spine", x: 100, y: 180, angle: -90, length: 60),
      VectorBone(
          id: "b2",
          name: "Neck",
          parent: "b1",
          x: 100,
          y: 120,
          angle: -60,
          length: 40,
          minTurn: -45,
          maxTurn: 45,
          smooth: true,
          flip: true),
    ],
    pose: pose,
    pins: const {"b2"},
    poses: const {
      "Wave": BonePose(turns: {"b2": -30})
    },
    shapes: [
      VectorShape(
        paths: const [box],
        name: "Body",
        layer: "torso",
        fill: orange,
        // Every field of a fade set, and colours past the second, so the
        // reading sweeps hold a received gradient to its ranges and its
        // count.
        fillFade: const GradientSpec(
            start: 0.1,
            to: red,
            end: 0.6,
            toBias: 0.3,
            angle: 30,
            more: [GradientStop(blue, 0.8, bias: 0.7), GradientStop(ink, 1)]),
        stroke: ink,
        strokeWidth: 3,
        cap: StrokeCap.square,
        join: StrokeJoin.bevel,
        dash: const [6, 3],
        tints: const [
          VectorTint(
              points: [Offset(30, 30), Offset(60, 40), Offset(90, 35)],
              paint: PaintSpec(red, gradient: GradientSpec(to: blue)),
              width: 12,
              soft: 0.25,
              line: false),
        ],
        label: const VectorLabel(
            text: "Total",
            family: "Bebas Neue",
            size: 18,
            weight: 700,
            align: TextAlign.center,
            at: Offset(20, 40),
            width: 100,
            spacing: 1,
            leading: 1.5,
            color: Color(0xFFFFFFFF)),
        repeat: const VectorRepeat(
            count: 3,
            columns: 2,
            step: Offset(110, 5),
            rowStep: 80,
            colours: [red, blue],
            each: 6),
        bind: const VectorBind(
            sheet: "s1", cell: "B2", max: 50, vertical: true, value: 20),
        bone: "b1",
        boneByHand: true,
        weights: const {
          "b1": {0: 1, 1: 0.5},
          "b2": {2: 0.25},
        },
        cue: VectorCue.gap,
        cueGap: 6,
      ),
      VectorShape(
        paths: const [curve],
        layer: "torso",
        stroke: blue,
        strokeFade: const GradientSpec(to: ink),
        strokeWidth: 4,
        cap: StrokeCap.round,
        join: StrokeJoin.round,
        headStart: VectorHead.dot,
        headEnd: VectorHead.arrow,
        headSize: 3,
        erasures: const [
          VectorTint(
              points: [Offset(100, 140)],
              paint: PaintSpec(Color(0xFF000000)),
              width: 8,
              fill: false,
              erase: true),
        ],
        cue: VectorCue.after,
        cueLength: 8,
        animation: const ElementAnimation(
            preset: ElementAnimationPreset.fadeIn,
            exit: ElementAnimationPreset.fadeUp),
        owns: const {ShapeAnimationPart.arriving, ShapeAnimationPart.leaving},
        origin: "svg",
      ),
      VectorShape(
        paths: words,
        fill: ink,
        text: VectorText(
            text: "Hi",
            weight: 700,
            italic: true,
            size: 24,
            spacing: 0.1,
            leading: 1.25,
            align: VectorTextAlign.centre,
            origin: const Offset(30, 190),
            fromFirst: const Offset(0, 20),
            signature: pathSignature(words)),
        cue: VectorCue.at,
        cueAt: 5,
      ),
      const VectorShape(
          paths: [head], name: "Head", fill: blue, evenOdd: true, bone: "b2"),
      const VectorShape(
          paths: [hole], fill: red, combine: VectorCombine.subtract),
      const VectorShape(
        paths: [],
        name: "Link",
        stroke: ink,
        strokeWidth: 2,
        headEnd: VectorHead.arrow,
        label: VectorLabel(text: "Yes", size: 10),
        connect: VectorConnect(
            from: "Body", to: "Head", route: ConnectRoute.elbow, gap: 4),
      ),
      const VectorShape(
          paths: [],
          name: "Title",
          fill: ink,
          hidden: true,
          locked: true,
          label: VectorLabel(text: "Hidden words", size: 12)),
    ],
  );
}

/// fullBackground is a Background element whose pattern holds every record
/// a background can: the Rings style with an icon in the middle and a set
/// round a ring (each with its ring, place, count, turn, every drift and
/// other pictures to pick from), three layers each with a style, settings,
/// effects and fades of its own, a light, every effect, fades on all three
/// colours, its own characters, corners and an edge. Rings has no settings
/// of its own, so the style settings are the layers'. A received file may
/// hold any of it, and a panel must open on all of it.
BackgroundElement fullBackground(CanvasDocument doc) {
  var e = newElement(ElementKind.background, doc) as BackgroundElement;
  const fade = GradientSpec(to: Color(0xFF3D7EFF), angle: 90);
  const radial = GradientSpec(to: Color(0xFFFFA726), radial: true);
  const effects = EffectsSpec(
    opacity: 0.9,
    grain: 0.3,
    grainSize: 2,
    grainMoves: false,
    glow: 0.5,
    glowSize: 0.6,
    blur: 0.1,
    scanlines: 0.4,
    scanlineSize: 6,
    focus: 0.5,
    focusX: 0.3,
    focusY: 0.6,
    focusSize: 0.5,
    clear: ClearArea.centre,
    clearSize: 0.3,
    clearSoftness: 0.4,
    clearAmount: 0.8,
    hue: 20,
    saturation: 0.2,
    contrast: 0.1,
    brightness: -0.1,
  );
  ProceduralSpec layer(ProceduralStyle style, Map<String, double> params) =>
      ProceduralSpec(
        style: style,
        seed: 7,
        background: const Color(0xFF101820),
        foreground: const Color(0xFF2FE08A),
        accent: const Color(0xFFE53935),
        gradient: fade,
        foregroundFade: radial,
        accentFade: fade,
        rotation: 15,
        animated: true,
        speed: 0.5,
        effects: const EffectsSpec(
            opacity: 0.8,
            glow: 0.3,
            blur: 0.2,
            focus: 0.4,
            clear: ClearArea.band),
        params: params,
      );
  return e.copyWith(
    cornerRadius: 24,
    mask: const EdgeMask(feather: 0.2),
    spec: ProceduralSpec(
      style: ProceduralStyle.rings,
      seed: 12,
      background: const Color(0xFF0B0F14),
      foreground: const Color(0xFF2FE08A),
      accent: const Color(0xFFDFFFF0),
      gradient: fade,
      foregroundFade: radial,
      accentFade: fade,
      density: 0.7,
      intensity: 0.9,
      rotation: 30,
      glyphs: "01",
      animated: true,
      speed: 1.5,
      loopFrames: 48,
      loopBlend: 0.4,
      pauseAt: 12,
      pauseFor: 6,
      pauseEase: 3,
      vignette: 0.4,
      light: const LightSpec(
          on: true,
          color: Color(0xFFFFF2D0),
          brightness: 1.2,
          size: 0.6,
          falloff: 0.5,
          x: 0.2,
          y: 0.4,
          direction: 120,
          reach: 0.5),
      effects: effects,
      rings: const RingSpec(
        count: 8,
        width: 0.01,
        from: 0.1,
        to: 1.2,
        centreX: 0.4,
        centreY: 0.6,
        inward: true,
        spacing: 0.6,
        spacingJitter: 0.2,
        widthJitter: 0.3,
        colorJitter: 0.4,
        accentEvery: 3,
        buildUp: false,
        fadeIn: 0.2,
        fadeOut: 0.4,
        edge: RingEdge.hard,
        noise: 0.1,
        glitch: 0.2,
        distortion: 0.3,
        grunge: 0.4,
        icons: [
          RingIcon(
            asset: "ring-crest",
            ring: 0,
            size: 0.8,
            tinted: true,
            tint: Color(0xFFFFD54F),
            turn: 10,
            opacity: 0.7,
            smallest: 0.1,
            largest: 0.5,
            holdIn: true,
            holdOut: true,
            firstRunOnly: true,
          ),
          RingIcon(
            asset: "ring-ball",
            ring: 3,
            place: RingIconPlace.around,
            count: 9,
            size: 0.3,
            turn: -20,
            driftWhen: RingDrift(least: -0.1, most: 0.2),
            driftWhere: RingDrift(least: -0.3, most: 0.3),
            driftSize: RingDrift(least: -0.2, most: 0.5),
            driftTurn: RingDrift(least: -45, most: 90),
            driftFade: RingDrift(least: 0.4, most: 0.9),
            also: [
              RingPick(asset: "ring-boot", weight: 2),
              RingPick(asset: "ring-flag"),
            ],
            weight: 3,
          ),
        ],
      ),
      layers: [
        BackgroundLayer(
            spec: layer(ProceduralStyle.dotGrid,
                {"dotShape": 2, "dotSize": 0.2, "shading": 3}),
            opacity: 0.6,
            blend: LayerBlend.screen),
        BackgroundLayer(
            spec: layer(ProceduralStyle.rain, {"mode": 0, "trail": 2})
                .copyWith(glyphs: "ABC"),
            opacity: 0.4,
            blend: LayerBlend.multiply),
        BackgroundLayer(
            spec: layer(ProceduralStyle.blockchain,
                {"mode": 1, "nodeShape": 2, "linkReach": 0.3}),
            opacity: 0.5,
            visible: false),
      ],
    ),
  );
}

/// fullStage is a Background element showing a 3D stage with every setting
/// away from a new one's: its camera swung round, raised, nearer, on a
/// longer lens and aimed off the middle, and keyed from the Wide shot to
/// the Close-up; a tiled floor of its own size and colour, no back wall
/// (its colour kept for when one is put back), its own sky, and a light
/// that throws long shadows. No Camera element directs it. A received file
/// may hold any of it, and a panel must open on all of it.
BackgroundElement fullStage(CanvasDocument doc) {
  var e = newElement(ElementKind.background, doc) as BackgroundElement;
  const camera = StageCamera(
      yaw: 35, pitch: 22, distance: 9, lens: 50, tx: 1.5, ty: 0.5, tz: -2);
  var keyed = e.withBase(
      track: ElementTrack([
    Keyframe(frame: 0, values: cameraShots.first.camera.channels),
    Keyframe(
        frame: 48,
        values: cameraShots[2].camera.copyWith(tx: -1, tz: 1).channels),
  ])) as BackgroundElement;
  return keyed.copyWith(
    backdrop: BackdropKind.stage,
    stage: const StageSet(
        camera: camera,
        floor: Color(0xFF7A8C5E),
        pattern: FloorPattern.tiles,
        size: 9,
        wall: false,
        wallColor: Color(0xFF8D6E63),
        sky: Color(0xFF1B2A6B),
        light: StageLight.goldenHour),
  );
}

/// fullScenery is a Background element showing parallax scenery with one
/// layer of every kind, a second picture and a second pattern (one still,
/// one moving), each with every setting away from a new layer's: a long
/// name, its own colours, height, amount and seed, scroll, drift (free on
/// some), repeat, offset, size, anchor and fade, one of them hidden; its
/// camera moved and zoomed. A received file may hold any of it, and a
/// panel must open on all of it.
BackgroundElement fullScenery(CanvasDocument doc) {
  var e = newElement(ElementKind.background, doc) as BackgroundElement;
  const long = "Wolverhampton Wanderers Reserves";
  // A picture, a pattern and the hidden one first: a reading sweep looks
  // into the first few entries of a list.
  var kinds = [
    SceneryKind.picture,
    SceneryKind.pattern,
    for (var k in SceneryKind.values)
      if (k.drawn) k,
    SceneryKind.picture,
    SceneryKind.pattern,
  ];
  var layers = [
    for (var (i, kind) in kinds.indexed)
      ParallaxLayer(
        name: "$long ${kind.label} $i",
        kind: kind,
        color: Color(0xFF203040 + i * 0x0B0907),
        color2: Color(0xFFF0E0C0 - i * 0x070B09),
        height: 0.2 + i * 0.05,
        amount: 0.15 + i * 0.07,
        seed: 3 + i,
        assetId: kind == SceneryKind.picture ? "scenery-picture-$i" : "",
        // The last a moving pattern, the one before a still one.
        spec: kind != SceneryKind.pattern
            ? const ProceduralSpec()
            : i == kinds.length - 1
                ? const ProceduralSpec(
                    style: ProceduralStyle.starfield, seed: 5, animated: true)
                : const ProceduralSpec(style: ProceduralStyle.dotGrid, seed: 5),
        scrollX: 0.1 + i * 0.12,
        scrollY: -0.2 + i * 0.05,
        repeatX: i % 3 != 1,
        repeatY: i.isOdd,
        autoX: 6.0 * (i - 4) + 3,
        autoY: i.isEven ? 2.5 : -1.5,
        loopDrift: i % 4 != 2,
        offset: Offset(i * 11.0, -i * 3.0),
        size: 0.6 + i * 0.15,
        anchor: LayerAnchor.values[i % LayerAnchor.values.length],
        opacity: 0.55 + i * 0.04,
        visible: i != 3,
      ),
  ];
  return e.withParallax(ParallaxScenery(
      camera: const ParallaxCamera(x: 340, y: -60, zoom: 1.6), layers: layers));
}

/// fullSpot is a shape standing on [stage] (fullStage's) with every
/// setting of its spot away from a new one's: across, nearer, lifted,
/// taller, turned, and hung on the back wall.
ShapeElement fullSpot(CanvasDocument doc, BackgroundElement stage) {
  var shape = newElement(ElementKind.shape, doc) as ShapeElement;
  return shape.withBase(
      spot: StageSpot(stage.id,
          x: 1.5,
          z: -2,
          lift: 0.4,
          height: 2.2,
          facing: 30,
          stand: SpotStand.wall)) as ShapeElement;
}
