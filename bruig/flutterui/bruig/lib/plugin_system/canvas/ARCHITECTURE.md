# The Canvas: how it is built

The Canvas is Bison Relay's section for composing pictures, charts,
animations, video, music, books and games, and for turning one into something
to publish or send. This is the map: what the parts are, the rules between
them, and where to look first when changing something.

`canvas.dart` is the entry point. Code elsewhere in the app imports it and
nothing beneath it. The whole section sits behind a switch in Settings
(`canvas_preferences.dart`): it is app code that can be turned off, not a
plugin in the sense of `lib/plugin_system`'s capabilities.

## Layers

| Folder | Holds | May import |
|---|---|---|
| `model/` | The document: its scenes, elements, motion, sheets, settings. Data and the rules on it, read and written as JSON. | Dart, `dart:ui`, `flutter/foundation` and `flutter/painting`. Nothing else here. |
| `imaging/` | Pictures' pixels worked on as plain bytes: a background taken out (`background_removal.dart`), a subject cut out (`segmentation.dart`), an edge matted and its colours cleaned (`matting.dart`), where a picture's ink is for words to wrap round (`ink_rows.dart`). Pure functions on plain values, run on another isolate through `compute`, since each is seconds of loops on a large picture. | `model/`; no disk, no widgets. |
| `render/` | A document and a frame number, drawn into a `ui.Canvas`; a 3D stage's drawing, view and staging in `render/stage3d/` (see Backgrounds). | `model/`; `imaging/`; `storage/` for the stores it reads pictures from. No widgets. |
| `media/` | Sound, speech, MIDI, video and code runs, live. `media/mix/` is the mix engine the editor and an export share. | `model/`, `storage/`. |
| `storage/` | Documents, pictures, media and presets on disk; the network. | `model/`. |
| `export/` | A document into files (PNG, GIF, video, audio, PDF, SVG, EPUB) and bundles to send. | `model/`, `render/`, `media/`, `storage/`. No widgets. |
| `presets/` | Built-in canvases, element presets, background looks. | `model/`. |
| `ui/` | The page: screen, controller, stage, timeline, panels. | Everything. |

The rule that matters most: `render/` and `export/` know nothing of widgets,
a `BuildContext` or the app's theme. The stage on screen and the exported
file are drawn by the same code (`paintCanvasDocument`, in
`render/scene_renderer.dart`), so what is exported is what was seen, whatever
the reader's theme.

`test/canvas_layers_test.dart` holds the code to this table, and to the rule
that the app outside imports `canvas.dart` and nothing beneath it. The
imports that break the table today are listed in that test, each with its
reason, as debts to pay off; nothing may be added to the list without one.

### `ui/`

| Folder | What |
|---|---|
| (top) | `canvas_controller.dart` and what every part uses: `controls.dart`, `canvas_dialogs.dart`, `element_factory.dart`, `element_settings.dart`, `canvas_align.dart` (lining chosen elements or a picture's layers up with each other), presets, studio colours. |
| `controller/` | The controller's own parts, as `extension` files (see below). |
| `stage/` | The canvas being edited. `canvas_stage.dart` holds its state, lifecycle and build; its keys are a line each of the page's table in `stage_keys.dart` (see Keys, below); what it does is in parts by concern: `stage_coordinates` (the view made from the controller and layout, and the selection's box), `stage_hit_testing` (what is under the pointer), `stage_press` (every press, editing or playing, as a list of steps), `stage_synth_controls` (a synth module's keys, knobs, screens, jacks and cables, and the gestures on them), `stage_code_controls` (a Code or Run panel's controls, the gestures on them, and the editor and live preview over them), `stage_element_controls` (the other elements' controls: counter and its loose pieces, chart key, a chart's placed labels and a table's column rules as drawn and taken, video, speaker, metronome, a play task's steps, a flow link dropped), `stage_gesture` (what the pointer is doing, as one value from press to release: see Gestures on the stage, below), `stage_pending_click` (the clicks that ride on a press, made if it is let go where it began), `stage_drag` (a move, resize, slant or turn, from its start; a chart's label, a table's column rule, an anchor and the held marker's note dragged), `stage_release`, `stage_vector_tools` (a press on a drawing being edited, with each tool), `stage_vector_gestures` (every drag on a drawing being edited: its points, the box that picks them, the corner and thickness tools, its knife, its shapes' box, its shapes moved, sized, turned or drawn, its brushes, its pen and pencil, and a bone taken: see Gestures on the stage), `stage_path_points` (a selected path's points and handles: which is under the pointer, and one dragged), `stage_picture_tools`, `stage_framing` (a picture reframed inside its frame), `stage_guides` (guides taken, pulled from a ruler, moved and dropped), `stage_marks` (the background removal's marking stroke: its preview and commit), `stage_team_players` (a team's players pressed and dragged), `stage_3d_view` (a 3D stage's gizmo, and the view steered: scrolled, pinched, zoomed, a stage's camera orbited or panned, scenery panned), `stage_text_pieces`, `stage_layouts`. Like `stage_keys.dart`, fourteen libraries beside it do not import it (`test/canvas_layers_test.dart` holds all fifteen to that): `stage_hit_test.dart`, what is at a point of the document now; `picked_parts.dart`, the parts picked inside one element, which the keys act on too; `stage_transform.dart`, where the page sits in the window and how a stage point becomes a document point; `stage_scroll.dart`, the scroll views kept in step with the controller's pan; `in_place_edit.dart`, the one thing open for typing on the page (a text, a cell or a counter's Set field); `stage_rulers.dart`, the rulers: their strips, the gap between their numbers, and their drawing, in the painter or in a layer of their own over a page that scrolls; `stage_painter_inputs.dart`, what the painter draws from (see Adding a mark to the stage, below); and the seven libraries the painter draws with, one for each subject of the stage, each function given the values it reads: `stage_paint_page.dart`, the page (its shadow, the document with its facing leaf, a transition being watched or a game's change of scene, a held marker's label, a game's level, and the shade, border and hint round the page); `stage_paint_selection.dart`, the selection (its box, handles and turn knob, each element of several, a reused element's copies, the motion trail, the whole chain under a join, its anchors, and the move through the scene's camera they are drawn with); `stage_paint_elements.dart`, the marks on elements (every element's box, cameras, touch areas, text flow links and grips, a chart's labels, a table's column rules, a Layout's lines, knobs and numbers, a path's points); `stage_paint_tools.dart`, the tool in hand (a drawing's points, shape box and mirror lines, a picture's layers and warp grid, a picture being reframed, the knife, the caret, the marquee); `stage_paint_marks.dart`, the marking brush; `stage_paint_guides.dart`, the grid, guides and snap lines; and `stage_paint_kit.dart`, the pieces they are all drawn from (the handle blue `stageBlue`, a square handle, a round knob, a dashed line, a line dark under light, a rectangle or line put on screen). `canvas_stage_painter.dart` is the painter itself: the order these are drawn in. `stage_geometry.dart` is the sizes and places of what is grabbed, which the painter and the hit-testing share, and the steps a turn takes with Shift. |
| `screen/` | The editor around the stage: settings bar, dock, play bar, publishing, the file player. |
| `timeline/` | Rows, channels, scenes, markers, keys, automation. |
| `mixer/` | The mixer, its strips and devices, the clip slots. |
| `sound/` | Clip editor, piano roll, instruments, pitch, speech. |
| `motion/` | Motion clips, the Chain, curves, the animation panel. |
| `data/` | The Data Studio (its Sheet, Table and Charts tabs and their side panels), the element panels' data editors (`chart_data_editor`, `table_data_editor`, and the frame round them, `data_editor_shell`), a sheet's refresh and Connect (`data_connect`), and any element saved as SVG or PDF (`data_save_as.dart`). See The Data Studio and the data panels. |
| `code/` | The Code element's editor, studio and live preview. |
| `character/` | Character Studio's panels. |
| `drawing/` | Pictures, vectors, sprites, tiles. |
| `picking/` | Bringing files, assets and stock in. |
| `score/`, `game/` | The score studio; games while they are played. |
| `settings/` | Each element's settings panel, built from `panel_kit.dart` (a table's and a chart's, with their data sections, in `table_settings`, `chart_settings`, `data_source_settings` and `data_view_settings`); a background's pattern panel in `settings/background/`. |
| `sidebar/` | The sidebars: files, assets, presets, layers and the rest. |

## The document

`CanvasDocument` (`model/canvas_document.dart`) is immutable. Beside it are
its scene (`canvas_scene.dart`, with `scene_transition.dart` and
`scene_camera.dart`), its background (`canvas_background.dart`) and what
every element shares (`canvas_element.dart`). It holds:

- its **scenes** (`CanvasScene`), each with elements, a background, a length
  and a transition, and an optional **master** scene whose elements show
  over every scene;
- the **elements** (`model/elements/`), one class for each `ElementKind`,
  each with an `ElementBase` (place, size, turn, name, motion) and its own
  fields;
- **sheets** (`DataSheet`) that tables and charts view, vector shapes
  bind cells of, and other sheets are made from, each holding its own
  source: see Data;
- the **session** (clip slots), cast, cues, scores and audio settings.

Every change makes a new document. The controller applies it and keeps the
old one for undo.

What looks for what refers to an element, a sheet or a Cast member walks
every element at once: `everyElement` reads them (the canvas edited, the
other scenes, the master and the Cast) and `withEveryList` changes them,
keeping each list it leaves alone. A walk of its own passes one over: a
view of a sheet left in the Cast would bring the sheet back on opening.
What follows a sheet's rows and columns as they move is under Keeping in
step, in Data.

### Saved form

A document is JSON (`toJson`, `CanvasDocument.fromJson`, `elementFromJson`).
Reading never refuses a document. Every field has a fallback for a missing
or mistyped value (`jsonString`, `jsonInt`, `jsonSpec`, `jsonEnum`...),
so an older build reads a newer file as well as it can and a newer build
reads an older one. `canvasFormatVersion` is written but is never used to refuse a file.
An enum is saved by its name (`jsonEnum`), but a rule's comparison
(`CompareOp`, shared by a chart's highlights and a table's styles) is saved
as its symbol, ">=" and the like; `CompareOp.fromSymbol` reads any other
as "at least". A chart's way is saved by a name several types share
("bars"), read against its type: see Charts.

A document can come from somebody else, so reading also bounds it: numbers
must be finite (`finiteJson`); sizes, counts and lengths are clamped; a scene
holds at most `maxSceneElements` elements, a document `maxScenes` scenes, an
element's words `maxTextLength` characters, a canvas `DataSheet.maxSheets`
sheets, a sheet `DataSheet.maxCells` cells and a canvas's sheets
`DataSheet.maxDocumentCells` between them (held to however a sheet is
written, and a formula's bounds, are in Data). Strings are cut as they are read: any to
`maxTextLength`, an id (`jsonId`) to 200 characters, a name, label, title or
font (`jsonLabel`) to 1,000; lists to a count of their own (a chart's
points, a tile map's layers, a sheet's colour rules, a list of a sheet's
columns, `jsonColumns`). A length in design units goes through
`jsonLength` (to `maxDesignLength` either way), and a fraction or a place
through `jsonIn`, which keeps a NaN fallback ("not placed yet") that a
clamp would turn into its top. A chart's limits are in Charts. Add a
limit like these to any new field a received file could make
huge, and read it through these helpers, never with a cast that throws.

The readers and the limits on one field are in `model/json_read.dart`
(`jsonString`, `jsonList`, `maxTextLength`...); the limits on a whole canvas
(scenes, elements, frames) and on what one picture holds (its layers,
effects, strokes, mask marks, removal strokes, a mark's points, a curve's
points) are in `model/canvas_limits.dart`. What a picture is made of, how
its layers and looks are saved, and every limit on one received are in
Pictures, below.

A drawing (`VectorElement`) and an imported `.svg` have limits of their
own, as a whole as well as list by list: see What is bounded on reading
one, under Drawings (Vector).

A generated background (`ProceduralSpec`), wherever it is held, is read by
one reader with limits of its own: see Backgrounds.

A fade (`GradientSpec`, in `lib/components/paint_spec.dart`, shared by every
kind with a colour that fades) is read through `json_read.dart` too: its
places and handles nought to one, its angle within `GradientSpec.maxAngle`,
and its colours past the second to `GradientSpec.maxStops`.
`test/paint_spec_test.dart` and the reading sweep (`fullDrawing`'s fill
fade) hold these.

Three things about the saved form that are easy to get wrong:

- **A default is also what a file means by leaving the field out.** `toJson`
  leaves out a field that holds its default, and `fromJson` puts the default
  back. So changing a default changes every canvas already saved with it.
  A chart writes fifteen of its settings even at their defaults, as every
  chart saved so far holds them (see Charts); reading one still puts the
  default back where it is missing.
- **A document of one scene is saved without a scene list.** Its elements,
  length and actions go at the top level and its name, hold and transition
  under `"scene"`. With a scene list, nothing of a scene is at the top. Which settings that form can carry is worked out from
  what the scene writes (`CanvasDocument._plain`), so a setting added to
  `CanvasScene` makes a scene list by itself; `test/canvas_document_test.dart`
  holds every scene setting to coming back.
- **An element is read by kind in one place**, `elementFromJson`
  (`model/element_reading.dart`). A new kind is added to its switch.

`test/canvas_element_reading_test.dart` holds every kind to this, from the
samples in `test/support/element_samples.dart` (every kind, each synth
module, each chart type, and as used: `filledSamples`, among them a picture,
a drawing, a background, a chart and a table with every part of one in use,
`fullChart` and `fullTable`): read
back as written, a wrong type at any key never throws, a 2 MB string or
400,000-entry list at any key comes back bounded. The kinds not yet
bounded so (a sound, a video, a Code element and a Code task) are
named in that test's `unboundedYet`, held only to the keys their samples
write until they are. A new kind, or a new sort of one, belongs in those samples. A
sample a sweep still finds wrong is named, with what is wrong, in that
test's `samplesFailingYet`, and skipped there until it is put right. Each
chart type writes the keys a new chart does, so a received file's sizes
are tried on the chart as first added and on `fullChart`, not on each type
again (`sortsTriedAsFirstAdded`).

### Colours

Each thing in the document that holds colours says which they are, in its
`mapColours` (an element's own in `mapOwnColours`): every colour it holds
is put through one function (`ColourMap`, `model/colour_map.dart`), told
whether it shows as things stand (an outline's colour while the outline has
no width does not). Where nothing comes back changed the very same object is
answered, all the way up to the document, so the controller's identity
checks see no edit. Three features use it (`model/canvas_palette.dart`):

- **Replace everywhere** (`CanvasController.replaceColour`) is
  `apply(document.mapColours(replacing(from, to)))`: every colour with
  `from`'s red, green and blue, shown or not, fully clear or not, becomes
  `to`'s, keeping its own opacity. It reaches Design-keyed colours, a copy's
  own Design value and a 3D character's colours. A colour that is nowhere
  leaves the document identical, and no undo step is made.
- **The colours in use** (`canvasColoursOf`, for a table matched to the
  canvas by `tableInColours`, beside `tableInStyle` in
  `model/data_styles.dart`) counts only colours that show, against the
  backdrop drawn behind the current scene (its own, where it has one).
- **The colours counted** (`colourUsesOf`, offered outside as
  `CanvasScripting.colourUses`) are how often each colour that shows is
  used, the elements' apart from the backdrops', for Creative AI's style
  profile. The Canvas says which numbers are colours; the profile decides
  what to make of them, so it keeps no list of colour keys of its own.

A generated background says shown only what its style and kind draw: see
Backgrounds.

Left alone on purpose, each with its reason at the field: a video's chroma
key and a picture's removal key (they must match the footage), a drawing's
handle colour, an element's row colour and a terrain's swatch (the
editor's), an eraser's paint (a mask). `test/canvas_colour_map_test.dart`
holds the visitor to reaching every colour of a fixture with one of each
(`test/support/colour_rich.dart`); `test/canvas_colour_coverage_test.dart`
maps every colour of every sample, built-in canvas and look (and, with
`CANVAS_LIBRARY` naming a folder, every canvas in it) to a sentinel and
fails on any colour-shaped number left as it was that is not on its short
list of known non-colours.

### Adding an element kind

Eight places, in this order. Four are asked for by the compiler (a `switch`
with no default), as is one method of the class (it is abstract); the rest
are not, and are marked.

1. **Its name**: a value of `ElementKind` (`model/canvas_element.dart`).
   The name is saved, so it is never changed afterwards.
2. **Its class**: `model/elements/<kind>_element.dart`, a `CanvasElement`
   with `kind`, `rebase`, `props` (its own fields as saved), `fromJson` and
   `copyWith`. If it keeps pictures or media, it lists them in `assetIds`
   and `mediaIds`, or the stores' tidy-up deletes them. *Not asked for.*
   Its colours, in `mapOwnColours` (`model/colour_map.dart`): every colour
   of its own fields, and of the specs it holds, put through the function
   and told whether it shows, the element itself coming back where none
   changed; one with no colour answers itself. A number that looks like a
   colour and is not (a packed word, a hash), or a colour that is the
   editor's or must match footage, is left out, with the reason at the
   field. *Asked for: the method is abstract;
   `test/canvas_colour_coverage_test.dart` says if a field is missed.*
3. **Reading it**: a case in `elementFromJson`
   (`model/element_reading.dart`).
4. **Making one**: its starting size in `defaultSizeFor` and a new one in
   `newElement` (`ui/element_factory.dart`).
5. **Drawing it**: a painter in `render/`, and a case in `paintElement`
   (`render/scene_renderer.dart`). *Not asked for: without the case it is
   simply not drawn.*
6. **Its settings**: a case in `elementSettings`
   (`ui/element_settings.dart`) and its panel in
   `ui/settings/<kind>_settings.dart`, built from the panel kit
   (`ui/settings/README.md`).
7. **Its icon**, in `iconForKind` (`ui/element_factory.dart`), and what
   the Add panel offers for it, in `addOffersFor` (`ui/element_offers.dart`):
   usually the kind itself, or nothing, with a comment saying how it is made
   instead. Where it stands in the grid is `_gridOrder` in the same file,
   the one list kept by hand; the Add panel's tests in
   `test/canvas_editor_layers_test.dart` fail if a kind that offers
   something is missing from it.
8. **Tests.** `elementSamples` (`test/support/element_samples.dart`) makes
   one of every kind through the factory, so the round trip, the hostile
   reading and the panel sweep cover it without being told. Add tests for
   what is its own.

As it needs them: what a press on it does, editing or playing
(`ui/stage/stage_press.dart`), the colours it offers the Chain
(`model/design_device.dart`), and anything it keeps while the canvas is open
(a part of the controller, forgotten in `_forgetDocument`).

### Motion

An element moves by **motion clips** (`MotionClip`, `model/motion.dart`).
They are placed on its timeline and can be layered, looped and shared
between copies. Keyframes made on the Chain's Keyframes card live in the
element's own track and are kept as keyframes. `render/motion_document.dart`
works out where everything is at a frame (`motionTimesOf`). An element's
arrival and exit are its own clips (`model/own_motion.dart`).

**Arrivals** are three types over one: an element's (`ElementAnimation`) and
a text's (`TextAnimation`) are both an `Arrival` (`model/elements/arrival.dart`),
which holds what they share (the preset in and out, direction and strength,
size, cut, curve, length, loop) and turns a preset's motion by them
(`specFor`, which everything that moves the thing reads). A part of a text's
words (`TextPartAnimation`) holds a whole `TextAnimation` beside its own
timing. So a setting both kinds have goes in `Arrival`, a text's alone in
`TextAnimation`, and parts get either with nothing more written, except a
key in the part's `toJson` if a part should keep it.

### Text: how a paragraph is laid out

A text's words are laid out in one place: `layOutWords`
(`render/paint_util_words.dart`) makes a `LaidOutWords` from everything
that decides where a glyph goes: the words (it applies the case), the type
(`TextSpec`), the width to wrap in, the parts, the scale, the pass (letters,
outline, or shadow and glow) and, for a fade, the box. It answers its size,
its lines, the boxes of a range of characters, the character at a point, how
many characters fit in a height, and draws itself. Laid-out paragraphs are
kept in one cache keyed by those inputs, the oldest let go first past
`_layoutCap`: more than a table draws (`maxDrawnCells`) with the page's
other words beside it, since a table read in order every frame past the
cap finds none of its cells and lays every one out again.

**The rule:** whatever draws or measures a text's words asks
`layOutWords`, and the parts are a required argument (an empty list where
there are none), so a site that leaves them out does not compile. Labels
with no parts (a chart's title, a cell, a button) use `layoutText` and
`paintTextInBox`, which are `layOutWords` with none.

**Type is chosen from one list of each.** A face dropdown offers
`fontOptions` (`ui/settings/type_parts.dart`): `canvasFonts`, after the face
set where a received canvas names one not among them. A weight dropdown
offers `fontWeights` (`model/text_spec.dart`), or `fontWeightsAmong` it for
a few, and every weight is drawn through `fontWeightOf`: the text, a
drawing's words and text, a table's cells and a chart's notes all name and
draw a weight alike. A weight is written in words by `fontWeightName`; the
Data Studio's few are `studioWeights` (`ui/data/data_studio_side.dart`),
which keeps the weight already set among them, and its colours are
`StudioInk`'s there.

**Which way a text's words are set** is decided in one place,
`TextElement.wordsSetIn` (`model/elements/text_element.dart`), which answers a
`WordsSet`: on a line, wrapped, in columns, in a box, in that order of
precedence (a line counts only while the line it names is on the page). A
text keeps the fields of every arrangement it has been given, so one taken off
its line gets its columns back; only the answer changes. Beside it, the
questions that cut across say what rules them out: `fittedIn`, `flowsOnIn`,
`showsPiecesIn`, `bodySlotIn`, `wordsFromDocument`. The painter, the flow, the
stage's clicks and handles, the editor, the panel and the EPUB maker ask these
rather than the fields, and `switch` over the answer with no default. A new
way of setting words is a case in `WordsSet` and its place in `wordsSetIn`;
the compiler then names every reader that must say what it does.

**The four ways words are set** share the styled words (`partRuns`, then
`partStyle` for each run) and the measure; each owns only how lines are
placed:

- *In a box* (`paintWordsInBox`): one layout at the box's width, placed by
  its vertical alignment.
- *In columns* (`paintTextInColumns`): one layout at a column's width, its
  whole lines packed into the columns (`columnRuns`).
- *Round something in the way* (`layoutWrapped`, `text_wrap.dart`): its
  own line breaking, since each line has runs of different widths between
  the obstacles; each candidate line is a layout of its words with their
  parts, and a line is as tall as the tallest thing on it, its runs on one
  baseline.
- *On a line* (`placeTextOnPath`): a letter at a time along the curve, each
  laid out by `layOutGlyph` in the part over it, cut from words already in
  their case (a letter alone cannot be title-cased).

A fade runs across the element's box in all four: the shader is drawn where
the canvas is, so one laid out over the box gives the columns, or the
wrapped lines, one fade between them; on a line it is laid over the letters
once drawn, across their box.

**The measuring sites** ask the same layout: Fit to box (`fitFontSize`),
what a chained box passes on (`_consumed`, `text_flow.dart`), a slotted
block's size (`_sizeOfText`, `text_items.dart`), the selection box of words
on a line (`visualBoundsOf`), the animator's pieces and the scramble
(`text_animator.dart`), and the parts' marks. The editor over the stage
styles its words with `partRuns` and `partStyle`, so its caret is where the
glyph is drawn.

**Adding something a part can change**: the field on `TextPart`, and one
line in `partStyle` (and in `_sizingOf` beside it, if it changes the words'
size). Every way of setting words, the measures and the editor then have
it.

### A shape's outline

A shape's outline is worked out in one place, `shapeOutline`
(`render/paint_util_shapes.dart`): its kind's path in its box, a square or a
circle drawn in the square in the middle of the box (`shapeBox`). A picture
cut to a shape is cut to `frameOutline` beside it, by the same rule (see
Pictures). The painter fills and strokes it, a loop runs round it, wrapped
words go round it (`text_wrap.dart`) and the stage presses it (`StageHitTest.contains`).
Wrapped words lay it on the page where it is drawn on the frame
(`ElementPlace.placePath`, by its `placeOnPage`); the press takes the point back into the box through
where `paintElement` lays the shape out on the frame (`ElementPlace.unplace`)
and asks the outline as it rests. A press counts inside the
outline, filled or not, or within a line's slack of its edge (a distance on
the page, so shorter in the box by as much as the place stretches it:
`ElementPlace.stretch`), and on the
half of a thick outline that lies outside the box; the selection box and
its handles stay the box, and a selected shape is moved from anywhere in
that box, as a bowed line is.

What a kind of shape is (drawn square, has points, has corners given a
bubble's body, how far in its label is set, which way its front end points)
is asked of `ShapeKind`, each a switch with no default, so a new kind has to
answer them all. A speech bubble is drawn inside its box whatever its tail
does: the body gives up room on the tail's side for the tail or a thought's
whole trail, and a cloud's lumps reach the body's edge and no further.

A kind is chosen through `ShapeElement.withKind`, wherever it is chosen (the
tiles, the quick strip, a game's stand-ins): a square or a circle makes its
box square on its shorter side, about its middle, so what is drawn is the
whole box. Its kind then keeps it square (`keepsAspectByKind`, part of
`CanvasElement.keepsAspect`, which the stage's handles and the size fields
ask), and nothing saved says so: whether the person holds the proportions
(`lockAspect`) stays theirs through any change of kind. A resize held only
by the kind leaves the outline, corners, padding and words their size; one
the person holds (`lockAspect`, or Shift on a shape not held) scales them,
as on any element. So on a square or a circle the panel's lock always shows
it held, and is that choice instead: "Inside stays" or "Inside scales",
said in its icon, tooltip and the words beside it, and pressed to set or
clear `lockAspect`. Shift cannot let a square or a circle go, so on one it
turns that scaling over instead. A canvas saved with an oblong square or
circle reads and draws as it was: only choosing squares a box. A colour or a fade given to an outline
with no width gives it one (`withOutline`), from the panel and the Colour
panel alike. On another page shape a shape's words, outline, corners and
padding are sized with the page (`scaledBy`), as a text's type is; what its
kind draws is a share of its box.

### A stroke

A line and a path are one stroke along their curve, and say so by
extending `StrokedElement` (`model/elements/stroke.dart`): its colour or
fade, width, cap, what is drawn on each end (`LineEnd`), the ends' size and
the dash. The parts are held one by one, so a line or a path can still be
written `const` with them named; `stroke` gathers them as a `StrokeSpec`
and `withStroke` lays one down. Each element keeps its own defaults (a line
white, 4 wide, flat, with no ends; a path yellow, 3 wide, round, with an
arrow at its end), and saves its stroke under the same keys
(`StrokeSpec.toJson`, read back by `StrokeSpec.fromJson` with those
defaults; `test/canvas_stroke_saved_form_test.dart` holds both to the
saved form key by key). What reads a stroke (the Design table, the Colour
panel, the selection box, the press) asks a `StrokedElement`, never which
of the two it is.

One painter draws it, `paintStroke` (`render/paint_util_stroke.dart`): the
body with its cap, dash and fade, cut back under each end, and the ends at
their size in the body's own paint, so a faded stroke's ends are the colour
it has there. `drawnStroke` is the stroke as drawn: a closed path has no
ends, so its selection box makes no room for them. The size of every end
is in `EndShape`, which the drawing and the cut-back both read: an end's
`LineEnd.cover` is how far back its own ink reaches along the stroke's
middle (a hollow end's back edge, a solid end's a hair inside it), and
`StrokeSpec.cutBack` stops the stroke there, less what a round or square
cap reaches past the cut. How far a mark reaches is never kept beside its
sizes: it is measured on the mark as drawn (`EndMark.ink`, the outline round
everything it inks, a hollow mark's edge pushed out to where its mitred
corners meet and a bar's line its edge's width; `EndMark.reach`, how far
that goes from the tip), and the selection box (`visualBoundsOf`), the
press and words wrapped beside the stroke all take it.
`test/canvas_stroke_ends_test.dart` draws every
end at several widths, sizes and caps and holds the stroke to meeting it
with no gap and showing through no hollow one, a path's ends to a
line's, and every inked pixel of every end, level and sloping, to lying
inside the selection box and being pressed.

A stroke's fade is laid over the stroke as drawn, the curve's bounds grown
by half its width, so it runs across the thickness of a level or upright
stroke as well as along it.

How far each of its numbers can be set is said once, in `StrokeRange`: the
range its panel offers, what the Chain's Design table writes within, and
what a received stroke is read within. Its controls are built once too
(`ui/settings/stroke_controls.dart`), each by one function that a line's
and a path's panels use in the quick strip and in Look alike, writing
through `withStroke`; a stroke that draws no ends (`drawsEnds`, false on a
closed path) is offered only its cap. On another page shape its width and
dash are sized with the page (`scaledBy`); the ends follow the width.

### A line's and a path's curve

Where a stroke's curve is has one answer. `StrokedElement.curve` is the
line the stroke runs along in its box, before it is laid on the page: what
`paintStroke` strokes once `paintElement` has laid the canvas out.
`curvePoints` is that walked into points. `bowedBy` gives a line the bow a
pose keys.

Where `paintElement` lays any element out on a frame is an `ElementPlace`
(`model/canvas_element.dart`, made by `CanvasElement.placedBy` from a pose):
the pose's move, a squash along its travel, the element's own turn and slant
about its middle (`BoxFrame`), the pose's turn and size about its anchor,
and a moving loop's turn and size; and, for one docked in a Layout's
cell, the way the layout's motion carries the cell on that frame
(`carriedBy`: the layout's place on the frame taken relative to its place
at rest, laid on after everything else). The painter lays the canvas out by its
`applyTo`; `place` takes a point of the box to the page by the same steps
in the same order and `unplace` brings one back, so nothing can ask where a
part of the element is drawn and get anything but where the painter put it
(`test/canvas_stroke_on_page_test.dart` holds `applyTo` and `place` to each
other). `placeOnPage` (`render/motion_document.dart`) is an element as the
painter lays it out on a frame: the pose it is drawn in (keys, clips,
devices, loop and Design), the element with its Design's settings on it,
and the place that pose lays its box on the page (a page number mirrored
onto a left-hand page in the box it is drawn in), for the element or one of
its copies. `paintElement` lays its canvas out by it, so it is the one
statement of where an element is drawn; `placeAt` is its place. The stage
asks at every pointer move and paint, so the answer is kept for the
element, the document, the frame and the copy (not while slots play, nor
for an element following a sound). `curvePlaced` is
a stroke's points laid on the page by a place.

Something asked about from inside a pose (a Look at's or a Spring's target,
the camera a Look at faces, the path Follow path rides) is one round deeper
(`_asking`, one count for every such question, since one can ask another:
a Look at's target riding a path that looks back at it). Past a few rounds
the answer is cut short (a target's resting middle, a path's keys alone),
and an answer any part of which was cut short is kept, by `placeOnPage` and
by a device chain's poses (`_pulled`), only where it was asked from outside
any pose and handed back only there: asked from inside one, the same
question is cut a round sooner. An answer worked out whole is the same
however deep it is asked, and is kept wherever.

`strokeOnPage` (`render/scene_renderer_shapes.dart`) is a stroke as drawn on
a frame of a document: bowed and placed by its `placeOnPage`, with its curve
on the page; `curveOfElement` is that curve. What asks where a stroke is
asks it: the selection box (`visualBoundsOf`, its room for the stroke as
wide as the pose draws it), the press (`StageHitTest.contains`), text set on
a line, the Follow path device and words wrapped beside it. Its curve is
kept beside the answer `placeOnPage` keeps, while that hands back the same
one. A loop runs round `curvePoints` bowed by the painter's pose, inside the
frame the painter has already laid out.

`test/canvas_element_on_page_test.dart` holds every other kind to the same:
a filled shape, a picture and a text drawn part-way through each motion,
pressed on their ink and boxed round it, copies pressed each, and a drag at
a moved frame moving what is drawn as far as the pointer. The press
(`StageHitTest.contains`) takes the point back through the place
`placeOnPage` lays the element out by and asks the element as it rests:
inside the box it is drawn in, a shape inside its outline. An element
moved by nothing but its own keys (`movesAtAll`) is placed by its keys'
pose, which is what `placeOnPage` would find, with no whole pose worked out
at every move of the pointer (`StageHitTest.placed`). An element reused is
pressed copy by copy, each by its own place, never by a box round them all;
`StageHitTest.copyAt` is that press, and also says which copy a press picks.
A stroke, text on a line, a camera's frame, a team on a pitch and something
standing on a 3D stage (its quad through the stage's view) keep presses of
their own. A played canvas's click (`canvas_file_player.dart`) is the same
press, a camera there taken anywhere in what it frames.

An element's own parts are laid out in its box and drawn there before the
box is laid on the page, so a press on one (a counter's buttons and loose
words, a chart's key and placed labels, a table's cells and column rules,
a Code panel's tabs, dividers and playbar, a Run panel's button, a
speaker's and a video's controls, a sheet's playbar, an instrument's keys,
a metronome's buttons, a play, code or synth task's steps, a text's
pieces) takes the point into that box first: `StageHitTest.inBox` is the
point through the place `placed` lays the element out by, with that
layout, and the part's rectangle is laid out in `on.box` as the painter
lays it out. A drag on a part (a column rule, a label, a loose word, a
volume or a seek) measures its travel there too, so a rule on a turned
table goes as far along the table as the pointer goes, and under a size
the parts are not laid out in a sized box but sized with the drawing. The
marks over parts (a chart's label boxes, a table's rule grips: `partsPlace`
in the painter's inputs; a text's flow links) are laid on the page by the
same place, and a picked picture piece's box is its square laid on the page
by it (`_pieceBox`, by `ElementPlace.boxOnPage`), its own turn added. The
text editor, a table's cell editor and a counter's Set field are laid out
at the rectangle they edit in the box and laid over the page by the place
as one matrix (`ElementPlace.matrix`, made a matrix of the stage's points
by `_onStage`), so the field sits on the words or the cell as drawn,
turned, slanted, sized and moved with them (text on a line keeps its own
box, turned about its middle). A Code panel's open editor and a Run
panel's live preview are still laid upright where the panel's box is moved
and sized to (`StageHitTest.posed`). `test/canvas_parts_on_page_test.dart`
holds each part to it under each motion.

A picture's own tools work in its box the same way (see Pictures). A
sprite being painted and a tile map being painted take the pointer into
their resting box (`_ownBoxPoint`), where their pixels and cells are
worked out, so their sessions (`sprite_painting.dart`,
`tile_painting.dart`) only ever see points of that box.
`test/canvas_picture_tools_on_page_test.dart` holds a picture's tools, its
mask view, and these, under each motion.

A drawing's own tools work in its box too: see Where its tools work,
under Drawings (Vector).

A lone element's selection box, or one picked copy's, is its own box laid on
the page by that place (`_placedBox`, by `ElementPlace.boxOnPage`): a box
and a turn and slant about its middle, which is what any place makes of a
rectangle, squashed or turned after a slant as well. So its handles, its
turn knob, the middle a press leaves to a move (`_insideCore`), a text's
flow grips and the press inside a shape's box that takes hold of it are on
the element as drawn, turned about any anchor, swung or spun by its loop;
the box's painter and the press on a handle both read `_selectionBounds` and
`_frameOfSelection`. A line's or a path's, text on a line's, a camera's and
a staged element's keep their own boxes.

Every other outline, box and edge the stage draws, snaps to or selects by
is the same box laid on the page by the same place: its four corners there
(`ElementPlace.corners`), or the upright box round them where an upright
one is needed (`ElementPlace.reach`), each copy of an element reused by its
own. `placesItsBox` (`render/scene_renderer_shapes.dart`) says which
elements are drawn so: not a line or a path, text on a line, something on
a 3D stage, a camera or a team on a pitch, which keep the answers they had.
`StageHitTest.outlines` is an element's outline as drawn, `reaches` and
`reach` the upright boxes round it, and `meets` whether it overlaps a box.
Each of several selected and every element with all bounds shown is
outlined by it (`outlinesOnPage`, `paintChosenBoxes`, `paintKeptBoxes`),
each copy is ringed turned as it is drawn (`paintCopies`), several selected
are boxed round their reaches (`_drawnReach`), a marquee takes what its
outline overlaps (`_selectWithin`), and a move snaps to the others'
reaches by the dragged elements' (`_otherBounds`, `_seenBounds`). Align and
spread line up the reaches too (`reachOnPage`, the same box for the
controller, `_drawnBox`), so what is drawn on the frame lines up, and
write through `_moved`: a pose where a drag would pose, else the rest. A
depth-blurred element's layer under the Camera's lens is bounded by its
reach grown by the blur (`_Lens.on`), so a turned one's ends are softened,
not cut off.

A move drag writes each element's value at the press plus the travel
(`CanvasController.moveOrigin`, then `movedTo`): its rest, its keys' move
where the drag poses it, or where it stands on a 3D stage. Never where it
is drawn, which holds whatever else moves it on the frame (a clip, a
device, a loop, a size about its anchor) and written back would add it
twice; so what is drawn follows the pointer exactly.

A resize, slant or turn of a lone element works from it as the painter laid
it out at the press (`_BoxStart.placed`, from `_lonePlaced`), on a frame
where more than its own turn and slant place it (its keys, a clip, a
device or its loop move, turn, size or squash it): the handle and the
pointer are taken back into its box through that place (`unplace`), its
resting box is changed there, and it is moved so what is held is drawn
where it was, since a place moves with its box. A resize
(`_resizeAsDrawn`) keeps the corner or side opposite where it is drawn and
draws the one pulled under the pointer; squashed, or stretched unevenly by
a loop, the box still grows along its own sides, so the side pulled moves
further on the page than the box grows. A slant (`_skewAsDrawn`) keeps the
side opposite and takes the side held along the one line a slant can: of
the element's two slants, the one that carries it further, so a side its
loop has spun upright leans along itself. A turn (`_turnAsDrawn`) sweeps
the element about its anchor as drawn, which stays there; under a squash
the angle is swept as it was before the squash. Each writes the resting
box, size, slant or turn, never a pose. An element as it rests, turned or
slanted or neither, is resized, slanted and turned by the arithmetic it
always was (`turnedTo` keeps its anchor where its turn and slant draw it).
One copy of several is sized and turned by its own values about its
anchor as that copy is drawn (`_beginCopyBox`). A page number drawn mirrored
across the page is resized where it is drawn the same way, its rest written
back across the page (`_restOfDrawn`).

Several selected, where any is drawn other than upright where it rests
(turned or slanted, or moved, turned, sized or squashed on the frame, or a
mirrored page number), are worked on as the painter laid each out at the
press (`_BoxStart.several`, from `_severalPlaced`), round the upright box
round them as drawn, which the handles are on (`severalBox`). A resize
(`_resizeSeveralAsDrawn`) lays the stretch that takes that box to where it
is pulled on each: its middle as drawn goes where the stretch puts it, and
its box grows by as much as the stretch lengthens its sides as drawn, so a
turned one keeps its turn; held in proportion, as several are, that is the
group exactly grown about the corner or side held. A turn
(`_turnSeveralAsDrawn`) swings them as one round the box's middle at the
press: each is turned by the angle swept, and its anchor as drawn is
carried round that middle. Each writes its resting box and turn through its
own place, never a pose. Several upright and still, and any selection
holding something that keeps a box of its own or is reused, are sized by
their resting boxes as they always were, and swing round the middle of the
box their handles were on at the press, each turned about its anchor and
carried round (`_swung`). With Shift, several step the angle swept, not
each one's turn, so the group keeps its shape.

The anchor's mark is drawn, and pressed, where the place draws the anchor
(`_anchorDrawn`), and a drag puts it under the pointer through the place
(`CanvasElement.anchorDrawnAt`). What is drawn on that frame does not
move: where a pose's or a loop's turn or size is about the anchor, the
resting box moves to make up for it, so on every other frame the element
rests, and is turned and sized by its keys from, somewhere else by as
much.

A lone line's or path's selection box is the box round its curve as drawn on
the frame, so the stage lays it out upright (`_boxIsDrawn`), not turned and
slanted a second time. A straight line's ends are at two of that box's
corners, and its corner handles move them (`_applyLineEnd`): the end goes
under the pointer and the other stays where it is drawn, the line's resting
ends laid so through the place it is drawn by (`LineElement.withEndsDrawnAt`).
A line's panel reads and sets it the same way, as it is drawn at rest:
`length` and `angle` are between where its ends are drawn (not its box's
`start` and `end`), and
`withLength`, `withAngle`, `level` and `plumb` keep where its start is drawn,
so Level makes a turned line level on the page.
A bowed line's or a path's corner handles resize its box. A handle drawn on
the box's edge is pressed before the inside of the box, whose press takes
hold of a stroke to move it. A path shows its points, not its box.

A path's point or handle on the page is `PathElement.gripOnPage`, and
`fractionAt` the way back from the page to the fraction of the box a point
keeps, both by the place the path is drawn by on the frame: the stage's
marks (`paintPathControls`, given `StageElementMarks.pathPlace`), the press
and the drag (`stage_path_points.dart`) use the two, so a path's points are
drawn, taken and moved where the curve is, turned, slanted or moved by its
motion. An end or a point dragged on a frame where the stroke moves is moved,
not posed: it lands under the pointer on that frame and the motion is left
as it is, while the whole stroke dragged is posed or moved as any element is
(`CanvasController.movedTo`). A follower's baked place (`positionAtFrame`)
is on the page, on the path as it rests. The press takes what is drawn on
the ends where it is drawn: `strokeEndMarks` (`render/paint_util_stroke.dart`)
is the outline of each end, which `paintStroke` draws by, and the outline
round its ink (`EndMark.ink`), which the press takes.

Words wrapped beside anything go round it where it is drawn on the frame
(`wrapObstacles`, by `placeOnPage`): a shape by its outline laid on the page
by its place; a picture by its box where the box shows of itself (a fill, a
pattern, a border), and otherwise by what is inside its padding, cut to the
shape it is cut to (`frameOutline`) and, where it is drawn upright and its
ink is read, to its ink; any other kind by its box's corners laid so
(`ElementPlace.corners`), each copy of one reused where that copy is, and
one docked in a layout where the layout carries it. Upright and at rest an
element is its box, as it always was. Words wrapped beside a line or a path
go round its stroke as drawn on the
frame (`_inkOfStroke`, `text_wrap.dart`): its curve with half its width either
side, and the outline round each end mark's ink (`EndMark.ink`), as runs of points with a reach that
`WrapShape.spanIn` measures each band of words against, as a square brush,
never less than the ink.

A path is made of `CubicSegment`s (`model/cubic_segment.dart`): a piece is
evaluated, split (`insertAfter`) and walked there, and distance along any
run of points is `PointsAlong`, which the path's follower and the Follow
path device share. Whether a handle is pulled out of its point is
`PathNode.hasIn` and `hasOut`.

A drawing's runs are made of them too. `VectorSegment`
(`model/vector_geometry.dart`) is a `CubicSegment` that is straight, and as
far along as its parameter says, where neither end pulls a handle out; the
knife (`model/vector_cut.dart`), a point added to a run, a corner rounded,
the stretch nearest a press and how far a shape truly reaches
(`shapeExtent`, through each piece's `turns`) all work with it. Beside it is
`simplified`, the one thinning of a run of points (Douglas-Peucker), which
the knife's line, an outline traced into paths (`render/vector_paths.dart`,
a closed one split at the point furthest from its start) and a pencil
stroke (each point's width counting too) share. `kappa` is in
`cubic_segment.dart`, so a circle drawn and a circle imported from SVG have
the same handles. The shape tool's shapes are model arithmetic over points
(`model/vector_shapes.dart`): its polygon and star are `regularPoints`
stretched to fill the box, and every arrowhead's barbs (the arrow shape, a
drawing's line ends, a line's ends, a chart's arrow note and a dumbbell
chart's arrows) are `arrowBarbs` (`model/outline_points.dart`), each with
its own length and spread. A chart draws its heads through
`paintArrowHead`, stroked or filled, and a callout's or an arrow note's
line through `paintNoteLine` (both `render/chart_notes.dart`), on the kinds
with axes and without.

A path's follower is baked into its keys (`CanvasController.applyPathFollow`).
`followTrack` writes the follower's place on every frame of the run, and on
every frame it has a key of its own, and keeps what else it has keyed as it
plays: a key of its own keeps its turn, size, fade, channels and easing, and
a key added between takes them as its keys give them there. Unlinking
(`clearPathFollow`) is `ownTrack`: the fewest keys that play as all of them
do on every frame in everything but place, with no place. So a key of the
follower's own that lies on the way between two others but eases to the
next its own way stays, as the frames after it show; one the bake added
eases straight to a key a frame on and has no frames between. A key that
held nothing but a place goes, whoever keyed it, since a place keyed by hand
and a place baked over it are one value on one key.

The run is timed by the nodes' frames, from the first to the last. Round a
closed path it goes on over the closing piece, back to the first node, in as
many frames as the piece before it took (`closingFrames`; the run ends on
`endFrame`), so nothing more is saved for it; it is baked no further than
the scene's last frame. A node added half-way round the closing piece
(`insertAfter` on the last node) is timed half-way through it, and leaves
the run ending where it did, to a frame where that piece's frames are odd.
The run's Start and End fields and "Space the points evenly" share the run
out with the closing piece as one of its pieces (`spreadRun`).

### A layout's frame

Where a Layout's cells fall in its own box has one answer,
`layoutGeometry` (`model/layout_geometry.dart`): its cells, and the Panels
cuts or Grid lines the stage grabs, from one walk of the tree, kept for the
layout and the box (an `Expando`, so the painter, each docked element and
the stage ask it every frame for nothing). The pieces of it others need are
public there and asked, never copied: a cut's gutter (`cutGutter`), the
point it turns about (`cutPivot`), a Free cell's rectangle
(`freeCellRect`). A Free cell's triangle, diamond, hexagon and star are the
shape element's corners (`model/outline_points.dart`, which `shapePath`
draws by too), a cell keeping its own numbers where they differ: its
hexagon has a corner at each side, and its star is cut less deep.

Where that is on the page on a frame is a `LayoutFrame`: the geometry laid
out by the `ElementPlace` the painter draws the layout by there
(`layoutFrameAt`, `render/layout_painter.dart`), so a cell is wherever the
layout is drawn, turned, slanted, and moved, turned or sized by its keys,
clips and devices. `toPage` and `pathOnPage` take a point or an outline
there and `fromPage` brings a point back (`ElementPlace.placePath`, held to
`applyTo` by `test/canvas_stroke_on_page_test.dart`). A docked element is
clipped to its cell through it (`dockClip`, given the layout's place on the
frame it is drawn on), and the element itself is drawn in its cell's
place: `placeOnPage` carries it as the layout is carried on that frame
from where it rests (`_dockCarry`, `ElementPlace.carriedBy`), on top of
its own motion, so whatever moves, turns, sizes or squashes the layout
takes what is docked in it the same way, and its press, box, handles,
outlines and tools follow, since they ask the same answer. A drag of it
on such a frame writes its own rest, the travel taken back through the
carry (`uncarry`, `uncarryWay`; `withCarryOf` for a place worked out
afresh), and so does an arrow's nudge (`_nudgeOf` in
`controller/element_editing.dart`), so what is drawn goes the way the arrow
points. A layout hidden, or an element let out over its cell's edge, is
carried all the same. Panel mode's outlines are the cells on the frame the
page is read at, everything arrived (`settledFrameOf`); and the stage's
marks, presses and drags are on and taken back through the layout's frame
on the playhead (`stage_layouts.dart`), a picked Free cell's selection box
included (`LayoutFrame.freeCellBox`, by `ElementPlace.boxOnPage`: its box
at the size it is drawn, with the turn and slant it is drawn with).
`layoutsSynced` moves a docked element's resting box when the layout's
resting box moves; the carry is only the motion on the frame, so the two
never add up.

How far a Layout's numbers go is said once, in `LayoutRange`
(`model/elements/layout_element.dart`): its gutters, margin and a cut's own
gutter, and where a cut crosses its box and how far it tilts; the panel and
the stage's drags offer that range, and what is read or kept is held to ten
times it, as a stroke's is. A cell is drawn with one border width all round
(the widest of its sides, where a saved one holds them apart), one radius,
its fill, picture and fade, cut to its outline; its panel offers no more
(`BoxParts.outline`). The edits that make a layout's cells afresh in
another mode or on other tracks are the model's (`layoutInMode`,
`LayoutElement.withTracks`), so the panel writes them as any panel writes.

A dock is a `LayoutDock` (layout id, cell id), saved as it always was, one
string `"layout:cell"` in `ElementBase.dock`, read on demand by
`ElementBase.docked` so a base stays `const`. The edits that change which
cells there are live on `LayoutElement` (`split`, `removeCell`,
`addCell`), each keeping every other cell with its id; removing a Panels
cell puts its neighbour's subtree in its parent's place and docks what was
in it in the cell that met it. Whatever makes a layout's cells afresh (a
preset, a cell removed) lets go of what was docked in a cell that is gone,
where it is: `layoutsSynced` does it on every change, and moves only what
is docked in a cell the layout has.

### A counter's mode

A counter is one of five things, `CounterMode`
(`model/elements/counter_element.dart`): a count set by keyframes, a run
(counting once started), the time of day, one of a game's counts, or the
number of its page. It is not saved: `CounterElement.mode` answers it from
the fields that are (`keyed`, saved as `"live"` the other way round, and
`source`; a page number and a game's count are so whatever `keyed` says),
so a file reads and writes as it always has. The table over `CounterMode`
says which field means anything in which mode, and the mode answers the
small questions: `buttonsAct` (only a run's Start, Reset and Set do
anything, so only a run's are offered, drawn and pressed; a counter saved
with buttons in another mode keeps them), `countsEnds` (From and To are a
keyed count's or a run's ends). The number shown is `shownValue`, which
the renderer, the stage and the panel ask. The painter, the clock
(`CounterClock`), the controller's `counterValue`, the stage and the panel
switch over the mode with no default, so a sixth mode is a case there and
the compiler names every reader.

From and To are set through `withEnds`: a keyed count's first and last
count keys move with them while they still hold the old ends (a new
counter's count is laid out from From to To by `_withCountLaidOut`), and a
key changed by hand to another number stays. A clock is kept going while
its canvas is shown (`CounterClock.keepClocks`), whatever `running` says.
A run set to start running starts as the canvas opens, for the scene
shown, and for any other scene once it is turned to (`CounterClock.turned`,
from the controller's one way of turning the scene); one started, stopped
or set before is left as it was.

Where a counter's pieces are is worked out once, by `counterLaidOut`
(`render/counter_painter.dart`): the room its number has, the fit, its
buttons, and where the letters of its loose words are. The painter draws
from it and the stage presses by it, so the two cannot differ; a piece is a
`CounterPiece` (`CounterWords`, `CounterButtonPiece`), placed by
`withPieceAt`. Its number and words are one line of runs, measured for the
fit by the same call that draws them (`layOutRuns`, beside
`paintRunsInBox`), so a case or a gap cannot be measured one way and drawn
another. A mirrored page number on a left-hand page is drawn across the
page (`CounterElement.drawnBox`); the renderer (`placeOnPage`, the box it
lays the element out in), the selection box and the press all ask it; a
move drag takes it the way the pointer goes, a resize holds the side drawn
opposite, and an arrow nudges what is drawn the way it points. A loose piece
dragged keeps the distance from the pointer it was taken at
(`_counterPieceGrab`), so it does not jump its middle to the pointer.

### A camera, a metronome and a button

A scene is framed by one of two things. A Camera element shown on it
(`cameraOf`, or `cameraAmong` for a scene's elements: the first shown in the
scene's order; a second is drawn on the canvas but frames nothing) takes
over. The stage draws the one that frames as a viewfinder with its name on
a filled tab, and any other shown thin, without its corners, its tab dark
and saying it is not in use (`paintCameras`; `cameraTab` makes room for the
words, and the press uses the same tab). The panel of one not in use names
the one that is, with a button that moves it just ahead of that one in the
order: a Camera is never drawn in the picture, so nothing on the page
changes but which frames; else the scene's own slow move
(`SceneCamera`, named by `CameraMove`, both in `model/scene_camera.dart`),
set on the scene's Camera card. `sceneFraming` (`render/motion_document.dart`)
is that rule, and the scene's chain asks the same question: while a Camera
frames the scene its card says so in place of the slow move's controls,
which come back, as they were set, when the Camera is hidden or taken away.
On a 3D stage the Camera is the stage's camera instead: `isStageScene` says
whether a scene is one, and `stageCameraOf` beside it is where its
stage's camera stands, which a new Camera starts from. Played, exported
or looked through, each scene drawn is seen through its own Camera
(`cameraDirecting`, `render/camera_3d.dart`), handed to the drawing and to
the press alike (see Backgrounds, How it is drawn); editing, the stage is
seen through its own camera. What
a Camera keys of its lens (focus, blur, vignette and how far it turns to its
aim) are `KeyframeChannel`s, keyed through `ElementTrack.withValueKey`, the
one way every panel's ◆ keys a value: a new key there pins nothing else.
How soft a Camera's blur goes is `CameraElement.maxBlur`, which its panel
offers; `readBlur`, a little over three times it, is the most one is kept,
keyed or drawn with, since a blur costs more the wider it is.

Whether a metronome is going is the editor's, not the document's
(`controller/metronomes.dart`). How it swings is handed to the renderer as
a live counter's value is (`paintCanvasDocument`'s `metronomeShow`, from the
stage's `StageLive`), so an export, and anything drawn without the editor,
draws it at rest. The swing is taken from where its click has been heard to
(`AudioRuntime.metronomeHeard`), held on its first beat while the sound gets
ready, and timed by the clock alone where there is no sound. A change of its
tempo or of its beats in a bar goes on from the beat it is on
(`setMetronome`); its colours are written as any element's are and leave it
going as it was. Its beats in a bar are one list, `metronomeBeats`, which
the panel offers and its beats button steps through.

A chart eased to new numbers after an edit or a refresh is the editor's
too: the controller holds its glides (`ChartGlides`,
`render/chart_glides.dart`, one per open canvas, emptied when another
opens) and hands them to `paintCanvasDocument` (`chartGlides`, from the
stage's `StageLive`), so an export draws the numbers themselves. A glide
goes when its chart is taken out (`ChartGlides.keepOnly`), and moves on
frame by frame, never by a timer.

A button's painter is `render/scene_renderer_button.dart`. What it does is
`controller/button_actions.dart`, whose head is the table of each action in
the editor and in a book, and where the two differ; its controls
(`ui/settings/button_action_controls.dart`) are shared with a game
element's press.

## Pictures

A picture element is the Canvas's largest single subject: a photograph
with its background taken out, its colours, a mask, a warp, a frame and an
outline, and over it a stack of layers (other pictures, colours,
adjustments, textures, paint and retouching), each with its own effects.
This section is the map of it; read it before changing any of it.

### What a picture is

The element is `ImageElement` (`model/elements/image_element.dart`), and
a file for each thing it is made of, which that file exports: the
background taken out (`BackgroundRemoval`, `image_removal.dart`), its
colours (`PictureColours`, `picture_colours.dart`: the named filter,
saturation, brightness, tint, and an overlay with its blend), its outline
(`image_outline.dart`), its fit, crop, framing and drift
(`image_framing.dart`), its warp (`image_warp.dart`) and its mask
(`image_mask.dart`).

Everything one picture draws is a `PictureLook`
(`model/elements/picture_look.dart`): its file, fit, removal, colours,
crop, framing, warp, frame, outline, mask, retouching, and its place and
turn in the frame. The element's own picture is `ImageElement.baseLook`,
and a picture layer holds one, so both are drawn by the one painter
(`_paintPicture`). A look is saved under a whole picture element's keys, as
it always has been, but only what a picture draws is read and kept, and it
is compared as a value (`==`), which is what the caches key on.

The layers are `image_layers.dart`. An `ImageLayer` is what every kind
has as a layer (name, showing, lock, blend, opacity, clipping, effects,
loop and cue) and its `LayerContent`, one sealed sort a kind, so a layer
read from a file keeps what its kind draws and nothing else:

- `BaseContent`, the element's own picture: only where it sits and whether
  it is mirrored, since the picture and its mask are the element's.
- `PictureContent`, another picture: a `PictureLook` and its mirroring.
- `FramedContent`, a layer over the whole frame with a mask of its own in
  fractions of the frame: `FillContent` (a colour or a fade),
  `AdjustmentContent`, `TextureContent` and `PaintContent` (paint and
  retouching strokes).

A picture whose only layer is an untouched base (`ImageLayer.plain`) is not
`layered`, and is drawn without the layer machinery; `stack` is its layers
bottom to top, the base always among them. Which picture and which mask a
layer has is asked of `lookOf` and `maskOf` (the base's mask is the
element's, a picture layer's its look's, a framed layer's its own) and
changed through `withLook` and `withMask`, never worked out where it is
needed. A mask is a recipe, not pixels: a subject found in the picture,
stored as a picture of its own, and the marks over it.

A picture's panel (`ui/settings/image_sections.dart`, with the groups it
shares in `image_settings.dart`) edits the picked picture as its
`PictureLook`, read with `lookOf` and written back with `withLook`, the
base's and a picture layer's by the one path. Its colours are one
`PictureColours`, the tint among them: the Colour section's reset is
`const PictureColours()`, and Hold to compare (`original`) takes them all
off. Saturation and brightness go as far as `PictureColours.maxTone`, in the
panel and in a received file alike. The shared groups
(`pictureLookGroups`, `cropControls`, `pictureSourceButtons`,
`pictureRemovalGroup`) are handed a look and where to write it; a backdrop's
picture and a video hand them their own picture's look. Two changes move
the picture's place as well as its look, so they are asked of the model
with the layer: a crop (`withCrop`), which trims the place so what is left
stays where it was however the picture is turned (`croppedPlace`), and a
new picture (`withPictureFile`), whose place takes the proportions of what
its crop shows (`PictureLook.shownOf`), as Cover frame, Inside frame and
Own shape do.

A photograph's subject is taken out by the mask tools (lasso, subject, mask
brush), on any layer. The background removal's own brush is only the
learning method's marks (`MarkBrush.markBackground` and `markSubject`,
the controller's `markBrush`, `ui/controller/brushwork.dart`): a mark is held (`holdStroke`) so its size
can be tuned against its preview, then kept as a hint. A picture saved with
removal strokes (rubbed out, put back or cut around: `RemovalStroke`'s
`keep`, `snap` and `fill`) still reads and cuts with them, and the panel
takes them back or clears them; nothing makes new ones.

Retouching across the whole frame (a retouching tool on Every layer, or on
a layer with no picture of its own) goes on the picture's Retouch layer, at
the top of the stack, where it works on everything under it, made if
missing (`retouchLayerForFrame`). The layer is known by a mark on its paint
(`PaintContent.isRetouchLayer`), not by its name, so a layer a person names
Retouch stays theirs; a file with no mark (an older build's) knows it by
its name (`_retouchLayerName`), and the mark is saved only where the name
would say otherwise.

A locked layer is held while the others are worked on: it is not picked,
moved, sized or painted on the canvas, and it is not deleted
(`removeImageLayer` refuses it, so Backspace leaves it and its bins are
shown off) until it is unlocked.

Where layers sit is `layer_space.dart` (`LayerSpace`, `contentRectOf`,
`keptInPlace`); which layer a press lands on is `layerAt`, beside the
element's press in `ui/stage/stage_hit_test.dart`, since a layer cut to a
shape is pressed by its outline (`frameOutline`), as the element is; how
they arrive one at a time
`layer_timing.dart`. Every mark a round brush makes (paint and retouching,
a mask's marks, a background removal's strokes and learning marks) is a
`BrushPath`
(`image_strokes.dart`): its points, pressure, size, hardness and strength,
read by one `BrushPath.readJson`, each kind keeping its own keys and
defaults, which are saved. An adjustment's, an effect's and a texture's
numbers are a `ParamValues` (`image_adjustment.dart`), which keeps only
the keys its kind's `AdjustParam`s name, each within its range: what it
keeps is what is drawn and saved, so a setting left over from the kind a
layer was before goes too. An adjustment's on-or-off settings are
`AdjustSwitch`es, listed on their `AdjustKind` and saved among its numbers.
An adjustment's reset (`ImageAdjustment.reset`) puts its numbers and curves
back and keeps what was chosen: its kind, colour, gradient and colour
table.

The panel asks the model what it shows rather than keeping lists of its
own: an adjustment's switches are its kind's `switches`, a layer kind's
name is `LayerKind.label` and a layer's `layerName`, whether a layer is a
picture is `ImageLayer.isPicture` (and whether it has a place of its own
in the frame `placedIn`), and a tool's section, icon, short name and needs
are fields of `ImageTool` (`ui/controller/image_tools.dart`), from which
each section's shelf (`maskTools`, `framedMaskTools`, `retouchTools`,
`paintTools`) is taken in the order the tools are listed. That file holds
the panel's tools and nothing else (the Position and Frame shelves'
`PositionTool` and `FrameTool`, `ToolSection`, `MaskView`): plain values
the panel lays out, the controller holds as the tool in hand, and the
stage asks of a press. The names a picture's panel remembers what is open
by are `ImageMemory`'s, in `image_sections.dart`, each written once: a
person's open and shut sections are kept under them, so they do not
change.

The stack changed as a whole is the model's (`model/elements/layer_stack.dart`):
a layer added, taken out, copied (with a fresh id, made as every new
layer's is, `newElementId`) or moved up and down, the bottom layer's clip
taken off where nothing is under it, and picture layers moved, lined up
and spread in the frame. Which way to line them up is the editor's
(`CanvasAlign`), handed in as how far a layer moves.

A look carried to another picture, kept as an action, sent as a `.braction`
file (`model/image_action_file.dart`), written as steps
(`model/image_steps.dart`) or read from a Lightroom preset
(`model/lightroom_preset.dart`) is a `LookAction`
(`model/elements/look_actions.dart`): the steps under and over the picture
(a layer of a look's kinds, or a copy of the picture it is laid on, which
comes with all its settings as a layer) and what it does to the picture
itself. It holds what it saves: made from a picture, it is read back from
its own JSON. A saved look is that JSON in a `SavedPreset`
(`SavedPreset.action`).

### How it is drawn

The painter is two parts of `render/scene_renderer.dart`:
`scene_renderer_image.dart` (the picture) and
`scene_renderer_image_layers.dart` (the stack). In order:

1. `paintElement` sets the clock a picture's drift and its layers' loops
   go by (`_imageClock`), and plays its arrival: as a whole, or a layer at
   a time (`_layerByLayer`) where its layers are given turns.
2. `_paintImage` draws the box's fill, then the picture, then the box's
   border over it. A drift on the whole picture cuts it to its frame where
   it stands and then zooms or pans it, its adjustments rasterised and
   moved rather than filtered where they land (`adjustSteadily`).
3. Without layers the picture is cut to its frame (`_clipToFrame`) and
   drawn. With layers (`_paintLayered`) the stack is drawn into one layer
   of its own, so a layer's blend blends with the layers under it, cut to
   the frame, or with room round what it draws past the frame where it
   does not clip. `_paintStack` splits the stack at its topmost layer that
   works on everything under it (an adjustment clipped to nothing, or a
   paint layer that retouches): what is under is recorded and drawn
   through it, and the same is done to what is under. `_paintGroups`
   draws the rest a layer at a time, each with its effects
   (`paintWithEffects`) and its frame mask, and the layers clipped to it
   each cut back to its shape (`_paintClipped`). Layers that loop or
   arrive on their own are drawn each through the adjustments over it
   (`_throughAdjustments`), so it moves already adjusted.
4. `_paintPicture`, for the base and every picture layer: a warped picture
   is drawn flat once and laid through the warp's mesh (`_paintWarped`);
   the flat picture (`_paintPictureFlat`) is an outside band or glow
   behind it, the picture with its colours (one colour matrix,
   `lookMatrix` in `render/image_look.dart`), retouching, tint and overlay
   (`_paintColoured`), all cut by its mask (`paintMaskLayer`) and its edge
   colours cleaned where its mask asks, then an inside or centred band
   over it (`_paintOutline`).

Where a picture's pixels land in its frame is `placeImage`
(`render/image_placement.dart`), shared by the painter, the brushes, the
wrap, the mask and the edge cleaning. The rest of the drawing is a file a
subject in `render/`: `adjust_painter.dart` (adjustments, through
`shaders/adjust.frag`), `layer_effects.dart` (effects, and texture layers
through `shaders/texture.frag`), `brush_painter.dart` (a round brush's
dabs, and paint layers), `retouch_painter.dart` (retouching, kept as
pixels stroke by stroke), `image_mask_painter.dart` (a mask as pixels) and
`edge_cleaning.dart`. The shaders are loaded once by
`render/picture_shaders.dart` (`pictureShaders`); until one has come, what
needs it is drawn without it and the stage draws again when its `ready`
turns, and every export waits for them all (`loadExportShaders`).

A picture cut to a shape is cut to `frameOutline`
(`render/paint_util_shapes.dart`), by the rule a shape's outline follows
(see A shape's outline), so a picture cut to a circle is a circle whatever
its box. The painter, the press (`StageHitTest`, where the picture
`cutsToFrame` and its box draws nothing of itself), the words wrapped round
it and its mask view all ask it. What a picture draws past its frame comes
from one answer each: a paint stroke's reach (`strokeReach`, which the
brush lays it down in too), an effect's (`EffectKind.reach`), and an
outline's (`_outlineRoom`). A picture of layers that does not clip grows
its frame round what is drawn past it (`grownToFit`, round
`contentRectOf`), keeping every layer where it is seen however the picture
is turned and slanted. Every way a box takes a picture's proportions is
`fittedToPicture`, told what of the box it holds (`BoxHolds`).

### Where its tools work

A picture's own tools work in its box as an element's own parts do
(above). `LayerSpace`
(`model/elements/layer_space.dart`) is a layer's rectangle in the box and
the place that lays the box on the page: the stage builds it from
`placed`, so a layer's outline, handles and knob, a press on a layer
(`layerAt`, `ui/stage/stage_hit_test.dart`), the warp grid's points and a drag of them (`warpSpace`, and an
arrow's nudge, from `placeOnPage` at the controller's frame), a brush's, a
mask's or a retouch's dab (`LayerPicture`, `image_masking.dart`) all land
on the pixel drawn under the pointer, and the mask view (`paintMaskView`)
lies on the picture, however the frame moves, turns, slants, sizes,
squashes or spins the picture. Turned and slanted as it rests and no more,
it works about the box's middle by that turn and slant alone, so a picture
at rest gives the very same numbers either way; with no frame (the model's
own tests) it is `LayerSpace.atRest`. Reframing measures the drag in the
box (`_applyFraming`), and the faint whole picture behind it is laid on by
the same place (`StageFraming.place`), as a learning mark's held preview
is (`StageMarkBrush.preview`, where `LayerPicture` draws the base); the
mark takes each point through the base's `LayerPicture`, so it lands on
the base however it is placed or mirrored in its frame. A brush's ring, given in box units, is drawn
grown by the place's `stretch`. `test/canvas_picture_tools_on_page_test.dart`
holds each tool, and the mask view, to it under each motion (and a sprite's
and a tile map's painting, which work in their resting box: see above).

### What is kept, and against what

- **Decoded pictures**: `CanvasImageStore` (`render/image_store.dart`)
  decodes each file once, at most 4096 pixels on its longer side, and
  keeps it under its asset, or under `BackgroundRemoval.cacheKey` (which
  every stroke and hint goes into) with its background taken out: up to
  640 MB, the least recently asked for let go of first, but never one
  asked for in the last four seconds. A removal starts from the decode
  held, one at a time for a picture with only the newest asked for
  waiting. Drawings (256) and where each picture's ink is (512) are kept
  beside them. What is loading or has failed is kept by what it brings
  and its key (`_Load`), so nothing that failed is asked for every frame.
  It also hands over pictures with their edges cleaned (`EdgeCleaner`,
  `render/edge_cleaning.dart`: the latest cleaning for each picture drawn,
  an element or its layer, kept while a newer one is made) and the 3D
  scenes `SceneStore3d` keeps (`render/scene_store_3d.dart`). `loading`,
  which an export waits on (`drawWhenLoaded`), is true while any of those
  is under way; it does not count the shaders, which an export loads
  first. `release`, when the page is left, lets go of all of it, and what
  was still loading for that page is dropped as it comes.
- **Rasters**: every raster made of a picture (a warp, an adjustment, an
  effect drawn as copies, retouching) is sized by `rasterSize`
  (`render/raster_cache.dart`): at the canvas's scale, never past 4096
  pixels a side or 16 megapixels however large what is drawn. Those kept
  are in the `RasterCache` under a name (element and layer ids, never a
  position, so a picture moved keeps them) and the values they were drawn
  from, compared by `==`: the layers under (`layersFrom`, with the base's
  whole `PictureLook`, warp included, where the base is among them), a warp's
  flat picture against its look without the warp or its place
  (`unwarpedLook`), so a grid point moved lays the same pixels through a
  new mesh, and a layer drawn alone against where the frame sits in its
  room (`_frameInRoom`). A loop moves where a layer is drawn, not what it
  shows, so a picture that plays works its adjustments out once. Nothing
  drawn under an adjustment is kept while a picture it needs is still
  loading (`_Watched` counts what was not there); one that is not coming
  (its file missing) does not stop it being kept, or such a picture would
  be adjusted afresh every frame.
- **Each painter's own**: a paint layer's settled strokes as one picture
  (24 layers), a mask's recording and its pixels (16 masks each, by the
  mask's identity, since a new mark makes a new mask), the blurs
  sharpening reads (4), curve and colour-table strips and filters (6
  each), and pictures made with no name to keep them by (8 each).
  `clearRenderCaches` (`render/render_caches.dart`) lets go of every one.
- **The panel's**: an Actions tile (and every other picture tile) is drawn
  once into a picture of its own (`TileSnapshot`,
  `ui/settings/panel_kit_tiles.dart`), on a canvas in pixels
  (`pixelCanvas`) so what it rasterises is made at the tile's size, and
  kept by what it is drawn from (`drawnFrom`): for an action, the picture's
  layers and look as they draw (`layersFrom`), its size, turn, slant,
  opacity and blend, whether it is shown and cut to its frame, whether its
  file is here, whether the action replaces
  the look, and which picture shaders have come, so a layer added or a
  colour changed draws them again and a move or a panel built afresh does
  not. While a control is dragged they wait and are drawn once as it ends
  (`TileSnapshot.holding`). They outlast the panel, and are let go of with
  the Canvas page (`TileSnapshot.letGo`), when the system is short of
  memory, or oldest first past 240. A levels layer's histogram
  (`histogramOf`, `ui/settings/adjustment_settings.dart`) is kept, done or
  under way, by what is under the layer (its size and `layersFrom`), so the
  base's colours, crop or mask changed count it again; let go of with the
  page too (`forgetHistograms`).

### What runs off the main thread

`imaging/` is pixel work on plain bytes, importing only `model/`
(`test/canvas_layers_test.dart` holds it to that): a background taken out
and a learning mark's preview (`background_removal.dart`), a subject cut
out (`segmentation.dart`), an edge matted and its colours cleaned
(`matting.dart`), and where a picture's ink is (`ink_rows.dart`). Each is
seconds of loops on a large picture, so each runs on another isolate
through `compute`, from `render/picture_removal.dart` (pictures to bytes
and back), `render/edge_cleaning.dart`, `render/image_silhouette.dart` and
`ui/drawing/image_masking.dart`. What comes back for a page already left
is dropped (the store's and the edge cleaner's `_round`), as a subject cut
or a refining is when another canvas has been opened meanwhile
(`_stillOn`). The three mask jobs (`findSubject`, `quickSelect`,
`refineEdge`, `ui/controller/pictures.dart`) are one job (`_maskJob`):
saying it is busy, making the new subject, keeping it as a file and laying
it into the mask of the picture as it is when it lands. A mask picture
decoded for a job (`decodeMask`, or `_maskImageOf` where the store does not
hold it, which says so with `owned`) is let go of when the job is done.

An `.svg` longer than `svgInPlaceLength` is read on another isolate
(`importSvgAsync`, `model/svg_import.dart`): below that it reads in less
than a frame, which is about what starting an isolate costs. What comes back
is plain values; only a file that declares no box has its shapes measured
after, on the UI isolate, since a dart:ui `Path` cannot be made on another.
Every caller re-checks what it reads into once the answer lands (`_stillOn`,
or the element looked up again), as the page may have changed meanwhile.

### Limits on a received picture

A received picture is bounded as a whole as well as field by field, all in
`model/canvas_limits.dart` unless named: 256 layers read
(`maxPictureLayers`) and 48 brought by an action (`maxImageLayers`); 16
effects a layer (`maxLayerEffects`); 20,000 strokes and mask marks
(`maxStrokes`, `maxMaskMarks`); 2,000 removal strokes and hints
(`maxRemovalStrokes`); 100,000 points a mark (`maxMarkPoints`), and a mark
cut off once its line has gone 200 frame-widths (`image_strokes.dart`); 64
curve points (`maxCurvePoints`); names of 80 characters
(`maxLookNameLength`); a colour table of 25 points a side (`maxCubeSize`,
`model/colour_cube.dart`); a layer's place and a warp's points within a
thousand frames of it (`image_layers.dart`, `image_warp.dart`); every
number through `ParamValues`; and every raster through `rasterSize`.
`test/canvas_received_limits_test.dart` holds these, and the reading
sweeps hold `fullPicture` among `filledSamples`, a picture with every part
in use.

### Adding a kind

The compiler asks for some places and not others. Each recipe below says
which; do the ones it does not ask for first.

**An adjustment** (`AdjustKind`, `model/elements/image_adjustment.dart`):

1. The value: its label, a `mode` number not yet used, its `AdjustParam`s
   (key, label, range, default; read, clamped and saved by `ParamValues`
   with nothing else to do) and any `AdjustSwitch`es (each given its
   toggle by the panel, with nothing else to do). Saved by its name.
2. `neighbours`, if it reads the pixels round each one (its sizes are then
   thousandths of the frame's shorter side), and `usesColour`, if a colour
   sets it. Not asked.
3. Its numbers for the shader: a case in `_uniforms`
   (`render/adjust_painter.dart`). Asked.
4. Its branch for its `mode` in `shaders/adjust.frag`. Not asked: the test
   that every kind changes a picture (`canvas_image_filters_test.dart`)
   fails until it is there.
5. The panel (`ui/settings/adjustment_settings.dart`,
   `image_sections.dart`): its icon in `_adjustIcon` (asked), its tile,
   its numbers' rows and its switches' toggles (from the value, nothing to
   do), and any control of its own, such as a curve or a ramp (not asked). The scripting reference
   (`imageReference`) lists it from the value.

**An effect** (`EffectKind`, `model/elements/image_effects.dart`):

1. The value: its label and `AdjustParam`s; `usesColour` and
   `_startColour` if a colour sets it (not asked).
2. How far it draws past the layer: `reach` (asked).
3. How it is drawn: the switch in `paintWithEffects`
   (`render/layer_effects.dart`) that sorts it under the layer, blurring
   it, into copies of it, or over it (asked); then its drawing there (for
   copies, a case in `_copiesOf`, asked).
4. Its icon in `_effectIcon` (`ui/settings/image_sections.dart`, asked).
   `test/canvas_image_pictures_test.dart` keeps a picture of every
   effect: run it to keep the new one.

**A texture** (`TextureKind`, `model/elements/image_effects.dart`):

1. The value: its label, a `mode` number not yet used, the blend it is
   laid on in, and no more than `textureNumbers` (four) `AdjustParam`s,
   since that is all `paintTexture` hands the shader.
2. `_startColour` (asked); `usesColour` and `usesSecond` (not asked).
3. Its branch for its `mode` in `shaders/texture.frag`. Not asked: the
   test that every texture kind draws on a picture
   (`canvas_image_effects_test.dart`) fails until it is there.
4. The panel's tiles draw it from the value.

**A setting of a picture** (a field of `PictureLook`, or of
`PictureColours` for a colour):

1. The field, with its default, in the constructor, `copyWith`, `==` and
   `hashCode` (none asked).
2. How it is saved: `pictureJson` and `PictureLook.fromJson` (or
   `PictureColours`'s `toJson` parts and `fromJson`), left out at its
   default so an untouched picture saves as it did (not asked). The
   element's own picture carries it through `ImageElement.baseLook` and
   `withBaseLook`, and its field there if it is not a colour (not asked).
3. Its drawing in `_paintPicture` (`render/scene_renderer_image.dart`), and
   `mapColours` if it is a colour (not asked).
4. The panel: a control in its section of `image_sections.dart` that edits
   the look and writes it with `_writeLook` (so the base and a picture layer
   are alike), counted in the section's changes and undone by its reset;
   then its row in `test/support/image_sections_sweep.dart`, which fails
   until it has one (not asked).

**A picture tool** (`ImageTool`, `ui/controller/image_tools.dart`): one
entry, with its label, letter, short name, icon, section and what it
needs (`settingsOnly`, `readsPixels`, `ringed`, `framedToo`); its tile
joins its section's shelf where it is listed, its letter the shortcuts,
and the stage marks the mask or lays strokes by its section (nothing
asked). Then what a press with it does: its case in `_pressMask` or the
brush's (`ui/stage/stage_picture_tools.dart`), and its settings under the
shelf (`maskToolSettings` or `brushToolSettings`); neither is asked.

**A layer kind** (`LayerKind` and a `LayerContent`,
`model/elements/image_layers.dart`):

1. The `LayerKind` value, and a content class: under `FramedContent` if
   it lies over the whole frame with a mask of its own (then `framed` and
   the mask's places come with it), with its `kind` and `mapColours`
   (asked).
2. In `image_layers.dart`: the `ImageLayer` factory's switch and
   `fromJson`'s (asked); `copyWith`'s switch on the content (asked), and
   `masked`'s and `placed`'s (asked, unless it is framed, when they need
   nothing); `toJson`, which writes each content's own key with
   `if (content case ...)` (not asked); a getter for what it holds, if a
   panel or painter reads it of any layer (not asked); a factory to make a
   new one (not asked); `layerName` (asked).
3. In `layer_space.dart`: `contentRectOf`, how far it draws (asked), and
   `keptInPlace`, how it keeps its place when the frame grows (asked).
4. In the painter (`scene_renderer_image_layers.dart`): `_paintLayer`, how
   it is drawn (asked), and `_paintLayered`'s `anything`, whether it has
   something to show (asked). If, like an adjustment, it works on what is
   under it, `_paintStack`, `_topOverAll` and `_paintGroups` must learn so
   (not asked).
5. Actions: `stepLabel` (`model/image_action_file.dart`, asked), and
   `_lookKinds` (`look_actions.dart`) if a look may carry it (not asked).
6. The panel: the layer list's thumbnail (its switch in
   `image_layer_settings.dart`, asked; its label is the kind's), the menu
   that adds a layer (a `_LayerAdd` naming the kind, and its case in
   `_addImageLayerOf`, asked once the value is there; not asked before),
   and, for a framed kind, its own section in `image_sections.dart`'s
   `own()` (asked: a switch on `FramedContent`).
7. `fullPicture` in `test/support/element_samples.dart`, so the reading
   sweeps and the kept pictures see it, and the kind's keys in
   `canvas_image_layers_test.dart`'s "a received layer keeps only what its
   kind draws" (not asked: that test fails until it is there).

**A drawing tool**, a drawing's shape kind or a tint kind: see Recipes,
under Drawings (Vector).

## Drawings (Vector)

Read this first for anything about the Vector element: what a drawing is,
where its code is, what is bounded when one is received, what is kept
between frames, and how to add a shape kind, a tool or a tint kind.

### What a drawing is

A drawing is a `VectorElement` (`model/elements/vector_element.dart`). Until
it is edited it is a reference to an `.svg` in the Vectors store
(`assetId`), drawn as the file draws it, fitted to its box (`fit`), cropped
(`crop`) and given one colour at most (`tint`). Opened with a tool it is
taken apart (`takeApart`, `ui/drawing/vector_editing.dart`, which reads the
file through `CanvasMedia`) into its own list of `VectorShape`s over a
`viewBox`; `edited` is whether it has that list, and Revert drops it.

A shape is runs (`VectorPath`, closed or open, each of `VectorNode`s: a
point, its two handles, its own width, end and corner) painted with a fill
and a line (colours or fades, width, ends, corners, a dash, arrowheads).
Beside its paint it may carry:

- **groups**: a shape with `combine` set joins the shape before it, by an
  operator (`VectorCombine`); a run of them is drawn as one outline in the
  first one's colours (`vectorDrawn`, `model/vector_drawn.dart`). A
  **layer row** in the Layers list is one group, or several side by side
  sharing a `layer` key, merged and each keeping its own colours
  (`layerRows`, `model/vector_groups.dart`).
- **tints and rub-outs** (`VectorTint`): brush strokes laid over the shape
  and kept as strokes, shown on its line, its fill or both, or taken off it.
- **a repeat** (`VectorRepeat`: copies in rows, each coming in after the
  last) and **a bind** (`VectorBind`: stretched by a sheet's cell), laid out
  in `vectorShown`.
- **text**: live text (`VectorText`), set in a font's outlines
  (`model/vector_text.dart`) and still retypeable until its points are
  edited; and **words** on the shape (`VectorLabel`), set in a font and
  scaled with the drawing.
- **a connector** (`VectorConnect`, `model/elements/vector_connect.dart`): a
  line that names the two shapes it joins and is routed between them as
  they move (`routeConnectors`).
- **a bone and weights**: tied to one of the drawing's bones, whole, or
  pulled point by point by painted weights; the skeleton, pose, pins and
  named poses are the element's (`model/bones.dart`), and what is shown is
  posed (`posedShapes`, `shownDrawing`).
- its own name, a cue (when it comes in: `model/vector_timing.dart`), its
  own animation, and hidden or locked.

### Where its code is

The model, which imports no ui or render file: the element and its records
(`vector_element.dart`), connectors (`vector_connect.dart`) and one drawing
placed inside another (`vector_place.dart`), all in `model/elements/`; and
in `model/`, its runs' arithmetic (`vector_geometry.dart`; see A line's
and a path's curve), the shape tool's shapes (`vector_shapes.dart`), what it draws worked out
once per list of shapes (`vector_drawn.dart`: each shape's outline, its
repeats and bound sizes, a combined run's outline, how far a shape reaches
and the box fitted to it all in `boxedToDrawing`), its points edited in its
own units (`vector_points.dart`: picks, moved, lined up, added, cornered,
taken out, copied and pasted, their handles and widths), its shapes a group
at a time (`vector_groups.dart`: groups, layer rows, merges and duplicates,
combining, a group's box and its eight handles), when its shapes come in
(`vector_timing.dart`), tint and eraser strokes (`vector_tints.dart`), the
knife (`vector_cut.dart`), brushes and pen samples (`vector_brush.dart`),
text (`vector_text.dart`), SVG in and out (`svg_import.dart`,
`vector_svg.dart`) and where its units lie on the page (`vector_space.dart`).

The controller: `ui/controller/vectors.dart` is drawings alone, its state in
`_VectorState` (below); the selection, which is also how editing ends
(picking anything else, Shift-clicking the drawing out, a sweep), is
`selection.dart`. A sprite or tile map painted on the canvas
(`paint_sessions.dart`) and the 3D Character Studio (`studio3d.dart`) sit
beside them but are not drawings.

The tools: what is under the pointer, a point or handle dragged, the pencil
stroke made a shape (`pencilShape`) and a file taken apart are
`ui/drawing/vector_editing.dart`, with `VectorTool`. A press on a drawing
being edited is `_pressVector` (`ui/stage/stage_vector_tools.dart`): a
switch on the tool in hand, each tool's press its own method, and what the
rest leave to Select points in `_pressAsSelect`. Every drag a press begins
is a `StageGesture` case in `ui/stage/stage_vector_gestures.dart`: a point
or handle (`_PointDrag`), the box that picks points (`_PointsBox`, which let
go still is a click: on a shape it picks the shape, off the drawing it ends
the editing and does what the click would have), the corner tool's drag
(`_CornerDrag`, begun only once rounding has opened its undo step), the
knife (`_KnifeLine`), the shapes' box (`_ItemsBox`), five cases of a sealed
`_DrawingDrag`, each step worked from the drawing as the press found it
(picked points moved together, a line's thickness, which a still click off
every point lets go of, picked shapes moved, sized or turned, a shape
drawn, the shape drawn moved or sized), three of a sealed `_BrushDrag` (a
tint, shadow or highlight stroke, which pressed off the drawing waits for
the brush to move and let go still ends the editing; the eraser's rub-out;
whole lines taken out by the eraser or the pen's eraser button), two of a
sealed `_PenDrag` (the pen's new point with its handles pulled out, and a
pencil stroke, joined on release to the filled shape picked in its colour),
and a bone taken (`_BoneGrab`: turned, reaching or moved in Pose, a joint
or bone moved in Rig, the weight brush in Paint; a press let go still is a
tap, which makes a chain, picks a bone or dabs, and is not made when the
press is cancelled). Escape puts the drawing back as the press found it;
the system taking the pointer keeps what a brush or the pencil painted, as
a release does.

The panel: `ui/settings/vector_settings.dart` (the drawing, its crop, the
tool shelf with each tool's settings, one function a tool, and the picked
shape's paint, ends, words, repeat and data) and
`ui/settings/vector_layers.dart` (the Layers list and strip). Over the
canvas, the pill and the quick tools (`vector_tool_hint.dart`,
`vector_quick_bar.dart`, in `ui/drawing/`); on the timeline, a lane a shape
(`ui/timeline/vector_timeline.dart`).

The painter, `render/vector_painter.dart`, only paints: a drawing's shapes
in order, a shape's line drawn as an area where its points' widths vary
(`vectorLinePath`), a dash cut into at most `maxDashPieces`. The points,
handles and boxes of the drawing being edited are drawn by the stage
(`paintVectorEditing`, `ui/stage/stage_paint_tools.dart`). A drawing whose
skeleton is being built is drawn at rest, since bones are built on the rest
pose: the stage names it in its painter's inputs (`StageLive.atRest`) and
paints through `withVectorAtRest`, so only that stage, and only while it
paints, draws it unposed; an export, a thumbnail or another stage draws it
posed. `export/vector_canvas.dart`, `vector_export.dart` and
`vector_writers.dart` are another thing of the same name: a `Canvas` that
records what is painted on it as shapes and words, so a chart or a table
can be exported as SVG or PDF.

**Where its tools work.** `VectorSpace` (`model/vector_space.dart`) is a
drawing's units fitted into its box and the place that lays the box on the
page: the stage builds it from `placed` (`_vectorSpace`), and every edit
that takes a point of the page (what a press takes hold of, a point or
handle dragged, the pen, pencil, eraser, tint, corner, knife, shapes and
text tools, the boxes that pick points or shapes, the quick fill) takes
that space and, given none, works where the drawing rests
(`VectorSpace.atRest`). So a drawing's points, handles and outlines (laid
out by `VectorSpace.applyTo` from the place and box in the painter's inputs)
and every tool land where it is drawn, however the frame moves, turns,
slants, sizes, squashes or spins it. Turned as it rests and no more, it is
worked about the box's middle by that turn alone, so a drawing at rest
gives the very same numbers either way. A reach asked on the page (a
handle's, a brush's width, a paste's step, a corner's size, a new text's
size) is turned into the drawing's units by `unitsPer`, which is shrunk by
the place's `stretch`, so that it is that reach as drawn; the controller
asks through `vectorSpaceOf`, at its own frame. A sprite's frame opened on
the canvas to draw on (`editSpriteFrame`, `drawNewSpriteFrame`, and drawings
made a part's frames by `framesFromDrawings`) is laid over the sprite where
the painter draws it (`_spriteOnFrame`, `_overSprite`: the part's box laid
on the page by `ElementPlace.boxOnPage`, so turned and slanted with it) and
taken back into the sprite's box when saved (`_backOnSprite`, and
`_restUnder` for a body made to fit what was drawn); a sprite moved and no
more keeps the arithmetic it always had. A walk is keyed from the keys'
place alone (`_placeAt`). `test/canvas_vector_tools_on_page_test.dart`
holds each tool and the sprite frame to it under each motion. The bar over
the canvas while a sprite's frames are open (`SpriteFrameEditBar`) is
`ui/drawing/sprite_frame_bar.dart`, beside the painting of a sprite's
pixels; it shows a drawn frame's tools with the drawing's own quick tools
and pills (`ToolHintPill`, `vector_tool_hint.dart`).

**What the tools keep** (`_VectorState`, `ui/controller/vectors.dart`) is
of two kinds. Its own fields are settings: the tool in hand and what the
person chose for each tool, kept from one drawing to the next (named in
`canvas_forget_document_test`'s `_outlivesACanvas`). What is in hand while
one drawing is edited (what is picked, the pen's last point, a chain of
bones under way, a corner being made, typing) is `_VectorHand`, its `hand`,
made anew when the drawing's editing ends (`_resetVectorEditing`), so a
field added there is let go of without being listed. A new field goes on
the side it belongs to; one in hand is named in `_VectorHand.sameAs`, which
`test/canvas_vector_hand_test.dart` holds.

### What is bounded on reading one

A drawing may come from someone else (a shared canvas, a paste, a preset, a
script), and a shape, a run and a point are each drawn on every frame, so
it is bounded as a whole as well as list by list. Its limits are in
`model/canvas_limits.dart`: 50,000 shapes (`maxDrawingShapes`), 20,000 runs
a shape (`maxShapeRuns`), 20,000 tints and as many rub-outs a shape
(`maxShapeTints`), a brush mark's 100,000 points a run or a tint, and
2,000,000 points between them all (`maxDrawingPoints`, counted in
`vector_element.dart` as each list is looked at, kept or not, a run and a
stroke counting one each; a shape's painted weights count against it too).
Its points, handles, steps, widths and bones lie within
`maxDrawingCoordinate` of nought in its own units, since those come from
its file rather than the page; a dash has at most `maxDashLengths` lengths,
none shorter than `minDashLength`. Bones, pins and named poses are in
`bones.dart` (`maxBones`, `maxBoneIdLength`, `maxBoneTurn`); a shape's name
and layer, and the names a connector joins, are kept whole or not at all,
since others find the shape by them. The painter adds a limit of its own: a
dashed line is cut into no more than `maxDashPieces`
(`render/vector_painter.dart`) and the rest drawn unbroken, so a dash at the
floor on the longest line still paints in a moment.
`test/canvas_vector_received_test.dart` holds these.

An imported `.svg` (`model/svg_import.dart`) is held to the same limits as
it is read, so a file read in is a drawing that reads back whole: its
structure by depth, visits, shapes and href hops, every number it makes
within `maxDrawingCoordinate` (a number such as "1e999" reads as infinity,
and transforms inside transforms can multiply any number past reach),
opacities nought to one, a dash as the drawing's own reader bounds it, a
run to a brush mark's points, a shape to `maxShapeRuns` runs, and the whole
to `maxDrawingPoints`, counted in the importer by the same rule as the
reader (a path's points are made from its text, so the count stops the
path's own reader part way). What it cuts is named in `SvgImport.dropped`,
so the person is told. A file over `svgInPlaceLength` is read on another
isolate (`importSvgAsync`); `svgViewBox` reads a drawing's box from its
first tag alone, for what needs only its proportions. The writer
(`vectorSvg`) writes what the importer reads, so a drawing saved as a
sprite's frame or exported comes back the same, its dashes included.
`test/canvas_vector_import_test.dart` holds these.

### What is kept between frames

Shapes are never changed in place, so what is worked out from one is kept
against it in an `Expando` and let go of with it: a shape's outline
(`vectorShapePath`) and its line as an area (`vectorLinePath`); a list of
shapes' repeats and binds laid out (`vectorShown`), combined runs
(`vectorDrawn`) and connectors routed (`routeConnectors`); a drawing posed
(`posedShapes`, `shownDrawing`). A drawing not yet edited is its file, read
once and kept by the picture store (`resolveVector`; see What is kept,
under Pictures). A font's outlines are kept by `FontFiles`, a failed load
forgotten so it is tried again. The Layers list's whole-drawing tile
repaints only when what it shows changes (a tint or crop does; a move does
not).

### Recipes

**A shape kind** (`VectorShapeKind`, `model/vector_shapes.dart`): a value
with its label, and its points in `_paths`, a switch the compiler asks for.
Whether it is a line rather than an area (`lined`), is drawn from end to
end (`fromEnds`) or kept square (`even`) default to an area in a box: say
otherwise there if it is (not asked). Its tile and icon in the shape tool's
row (`_shapeToolSettings`, `ui/settings/vector_settings.dart`: not asked;
the panel sweep's `_shapeToolRows` makes a row for every value, so the
shape tool's state fails until the tile is there), and any setting of its
own beside the sides, depth and corners there. It is drawn as ordinary
points, so nothing is saved of the kind and no reader changes; the panel
keys kept for the shape tool's state change by its key.

**A tool** (`VectorTool`, `ui/drawing/vector_editing.dart`): one value, with
its label, short name (its tile) and letter; it sits on the panel's shelf
where it is written among the others, and its letter is taken up by
`stage_keys.dart` from the value (`canvas_stage_keys_test` holds that no two
letters clash). Asked by the compiler: whether it shows the drawing's
points, is a brush (its outline follows the pointer) and paints tint
strokes (`showsPoints`, `isBrush`, `paintsTint`), its icon and line
(`vectorToolIcon`, `vectorToolLine`, `vector_tool_hint.dart`), its hint
(`_toolHint`) and its settings (`_toolSettings`, both in
`vector_settings.dart`; a tool with none returns an empty list). Not asked:
what a press with it does (a case in `_pressVector`, whose `default` leaves
it to Select points), its drag as a `StageGesture` case in
`stage_vector_gestures.dart` (see Gestures on the stage), whatever it keeps
(on `_VectorState` or `_VectorHand`, above), its quick tools over the
canvas (`_settings` in `vector_quick_bar.dart`, which gives none by
default, and `_tools` there if it is on the bar), and its state in
`test/support/vector_sections_sweep.dart`, which fails on any control it
shows without a row. `canvas_vector_choices_test` holds the shelf's order
and the brushes by name, so a brush added is named there.

**A tint kind** (a brush that paints tint strokes, as shadow and highlight
are): a `VectorTool` value as above, with `paintsTint` and `isBrush` true;
the compiler then asks for it in the tint case of `_toolSettings` (the
three brushes share one row, `_tintSettings`), and the press and drag come
free: `_pressVector`'s `paintsTint` case begins a `_TintStroke`. What the
stroke is painted in is its shade: `_shade` (`stage_vector_tools.dart`)
gives each tool's (0 the tint's own colour, below nought a shadow, above a
highlight) and `shadeOf` (`model/vector_tints.dart`) makes the colour from
the shape's own, by sign alone today, so a third shade needs a value there
and a branch in `shadeOf` (neither asked: the shade is a number). A shade
other than nought halves the brush's softness, as cel shading is drawn.
Nothing new is saved: a stroke keeps the colour it was painted in
(`VectorTint.paint`), so no reader changes.

## Backgrounds

A generated background is a recipe, not a picture: it weighs nothing in a
saved document, redraws sharp at any size, and a shuffle is one number
changing. The same recipe is a canvas's or scene's background, a Background
element, a scenery layer, and a text's or box's pattern fill.

### What a background is

`ProceduralSpec` (`model/procedural_spec.dart`) is the recipe: the style
(`ProceduralStyle`, saved by name, the dropdown listing styles under their
`StyleFamily`), the base colour and its fade, the main colour and the
accent each with a fade, the five controls every style reads (density,
scale, intensity, variation, seed), the rotation, the movement (speed,
runs, rests and a seamless loop) and then its parts, each in a file of its
own:

- `EffectsSpec` (`procedural_effects.dart`): what is done to the pattern
  once drawn, opacity, glow, blur, focus, keeping clear, grain, scan lines
  and the colour grade;
- `LightSpec` (`procedural_light.dart`): one light thrown over the whole;
- `MetalSpec` (`procedural_metal.dart`): the Metal style's roughness, rust,
  damage and shine;
- `RingSpec` (`procedural_rings.dart`): the Rings style's rings and the
  icons they carry, kept typed for the icons' lists;
- `params`: every other style's own settings, a value per id, from one
  table per style (`paramsOf`, `procedural_style_params.dart`) of
  `StyleParam`s (`procedural_params.dart`). A choice setting's answers are
  an enum (`procedural_choices.dart`), each value carrying its label; it is
  saved as the value's index, so each enum's order is its saved form, and
  the drawing reads it with `choiceOf`. A setting is shown only where the
  choices it depends on have one of its answers (`StyleParam.onlyWhen`,
  `ProceduralSpec.shows`). What index 0 draws, and each setting's
  `initial`, are what every file that leaves the setting out means;
- `layers`: up to three `BackgroundLayer`s (`procedural_layers.dart`), each
  a whole recipe laid over the pattern with an opacity and a blend. A layer
  draws its own pattern with its own rotation, fades and finish (opacity,
  blur, glow, focus, clear), and its base only when it is plain; its light,
  grain, scan lines, grade and vignette are the background's, and it keeps
  the background's clock at its own speed. A layer's own layers are
  dropped.

A pitch's camera is a `PitchCamera` (`model/pitch_camera.dart`): its
settings, its zoom (the pattern's Size against the default,
`relativeScale`), and each View's five shots. A pitch under a View other
than Flat writes its camera whole (`pitchSavedCamera`): a camera read
without a tilt is the View's own (`pitchCameraParams`), so one left out as
nought would come back tilted. The palettes a background takes in one go
are `Palettes` (`procedural_palettes.dart`); `backgroundPalettes` is their
order in the dropdown. A background's first choice, a pattern, a 3D stage
or parallax scenery, is `BackdropKind` (`model/backdrop.dart`), made by
`withBackdrop` on whichever carries it (`CanvasBackground`,
`BackgroundElement`): a stage or scenery it has kept is shown again, and
one it never had starts as `StageSet.initial` or
`ParallaxScenery.initial` (the first of the looks, `greenHills`). A carrier
showing scenery it has none of draws none.

The stage and the scenery are plain settings, not elements: `StageSet`
(`model/stage_set.dart`: camera, floor, wall, sky, light; the camera a
`StageCamera`, `model/stage_camera.dart`, with its keyed channels and the
panel's named shots) and
`ParallaxScenery` (`model/parallax_scenery.dart`: camera and layers), each
with its `==` over every field. Neither has a box, an id or a track of its
own; its carrier lends all three as a `Carried` (`model/backdrop.dart`):
`BackgroundElement.staged` and `parallaxed` lend the element's id, box and
track, `CanvasBackground.stageOn` and `parallaxOn` the page and the ids
`backgroundStageId` (which a character standing on the canvas's stage
names in its spot) and `backgroundParallaxId`. A camera on a frame is read
from the carrier's track (`StageSet.cameraAt(track, frame)`,
`ParallaxScenery.cameraAt(track, frame)`, or `cameraAt(frame)` on a
`Carried`): always the stage's own, a Camera element directing it being
the drawing's to work out (below), and the controller writes an edit back by the carrier's id,
settings and keys together (`putBackdrop`). A Background element keys both
on its own track; the canvas's background keeps a track for each
(`stageTrack`, `sceneryTrack`), so keys set on one never move the other. Both save their stage and scenery in one short form,
`StageSet.toJson` and `ParallaxScenery.toJson`, the canvas background's
tracks beside them; its reader also reads an older file's stage or scenery
written as a whole element, taking that element's track as the
background's. A saved element of kind "stage" or "parallax", which no
build put on the page, opens as a placeholder shape like any kind this
build does not know.

A recipe is told apart by its `identity`, its saved form written out once
and remembered against it: its `==`, the kept pictures' keys
(`ProceduralCache`, the scenery layers, the panel's thumbnails) and the lit
surfaces' colour grids all use it. A scenery layer is told apart the same
way (`ParallaxLayer.identity`, its `==`), as the panel's looks and the
drawn scenery's paths are kept. `toJson` writes only what differs from the default, a style's
own sub-spec (`rings`, `metal`, `sport`) only under that style, and only
the style's own `params`. The enums' `fromName` and the parts' `fromJson`
are used only in their own files, as every saved enum and part in the
Canvas is read but the Data enums (`ReshapeKind`, `Aggregate`,
`CellFormatKind`, `SheetRuleKind`, `DataKind`, `DataShape`) and some of
the chart's and the type's (`ChartLineStyle`, `ChartBackdropGrow`,
`ChartReach`, `LegendPlacement`, `NumberStyle`, `TextCase`,
`TextFillKind`, `ChartType`, `PictoShape`, `ChartStepsFollow`) and the
table's (`TableGrid`, `TableTurn`, `TableMatch`, `TableCellKind`), which
have no `fromName` and are read through `jsonEnum`, and their menus offer
the values themselves.

Whether a pattern moves is said by its style and, where its kinds differ,
its kind (`ProceduralSpec.moves`, an exhaustive switch): crosshatch, evenly
lit dots, halftone ink across or from the middle, and spray, splash and
watercolour never read the time. A background moves (`isMoving`) when it is
animated and its pattern, a visible layer's or its grain moves; the panel
offers the movement wherever one could (`canMove`, or grain on).

A background says shown only what its style and kind draw
(`ProceduralSpec.mapColours`): a plain pattern neither its main colour nor
its accent, a metal its accent only where it rusts, carbon fibre and
leather no accent (paper's is its odd fleck); a layer its base and fade
only when it is plain, and never its light, which is the background's.

### What is bounded on reading one

One reader reads a recipe wherever it is held. It keeps at most
`maxBackgroundLayers` layers, a Rings set's icons to `maxRingIcons` and
each icon's other pictures to `maxRingPicks` (`canvas_limits.dart`; a ring
set is drawn a stamp per icon per place, so these hold the worst paint to a
fraction of a second), and its pictures' names as ids. Its `params` are
only those some style has (`styleParamIds`), looked up by name, so a map of
any size costs no more. Every number is held to the panel's range: the
ranges are one table, `Amounts` (`model/procedural_params.dart`), read by
both the readers (`Amount.read`) and the panel's number fields, beside the
unit's floor (the least of `Amounts.scale`) and a Background element's corners
(`BackgroundElement.cornerRadiusMost`). The pattern's Size, rotation and
speed, and a light's size, are read over a wider range than the panel
offers (`Amounts.keptScale` and the others beside each), so a value typed
elsewhere is kept.

A 3D stage's camera has its ranges on `StageCamera` (`pitchRange`,
`distanceRange`, `lensRange`, the aim's three, and `yawRange`, ten times the
turn its panel's Orbit offers, `orbitRange`) and its floor on `StageSet`
(`sizeRange`), each held by `copyWith` and the reader and offered by the
panel, whose resets are the camera and stage as made.

Parallax scenery has its own table, `ParallaxAmounts`
(`model/parallax_scenery.dart`): the camera, its zoom and each
layer's numbers, which its `copyWith` holds every edit and every read to
and its panel offers; a layer's name is read as a label and its picture as
an id. A layer whose place still overflows is not drawn rather than
throwing (`_tileRange` in `render/parallax_painter.dart`). Where an element
stands on a 3D stage (`StageSpot`, `model/stage_spot.dart`) is held in its
`copyWith` too: across and nearer to a hundred metres, its facing to ten
turns, its stage's id as an id.

### How it is drawn

`paintProcedural` (`render/procedural/generators.dart`, one library in
parts by subject) is one function of the rectangle, the recipe, the time
and a `ProceduralDetail`, with no state and no `Random()` (`noise.dart`
is the randomness, a pure function of a seed and a place), so a background
is the same picture everywhere. The library itself holds the pattern's
clock (`_patternClock`: rests, runs; `paintProcedural` the seamless loop),
the order a frame is drawn in (`_paintOnce`: grade, base, pattern, layers,
light, vignette, scan lines, grain) and one pattern's drawing
(`_patternLayer`: grown for a turn, dispatched by style in `_drawStyle`,
turned and faded through its fades, laid through its effects). The parts:

- `effects.dart`: the finish over the whole (grade, masks, scan lines,
  grain, vignette);
- `lighting.dart`: the light thrown over it (`LightSpec`);
- `glow.dart`: the Gradient & light family;
- `tech.dart`: the Grids & tech family but the blockchain;
- `organic.dart`: contours, terrain, flames and embers;
- `graphic.dart`: halftone, speed lines, hatching and every splatter;
- `rings.dart`: rings and their icons;
- `metals.dart`: the lit surfaces' lattice, its lighting, and every Metal
  finish (`_BrushedSheet` and `_FinishSheet`, each finish a method);
- `surfaces.dart`: the Surface style (`_SurfaceGround`, each kind a
  method).

Beside the library, not parts of it: `blockchain.dart` (the Blockchain
style, one function per mode), `pitch.dart` and its parts (the Sports
pitch), `noise.dart`, and `procedural_kit.dart`, what the painters share
(a faded colour, a pulse of light, smoothstep, colour packing, a cube's
faces, and `laidOutText`, the one cache of laid-out text, each laid out at
the rounded size it is kept under).

The lit surfaces (Metal and Surface) work out a height and a colour at
every point of a lattice and light it across the heights: they share the
lattice's scale (`_latticeScale`) and its lighting (`_shadeEach`); brushed
metal lights its own colours, so only the other finishes and the surfaces
go through `_shadeLattice`. A lattice point's result is filled into one
object the kind's method writes and the loop reads, not returned as a
record, which costs about a tenth of the lattice's time.

The canvas's background and a Background element are drawn alike: a stage
or scenery on the frame the time falls on (`_paintStageOrScenery`), else
the pattern from its kept picture where there is one
(`_paintKeptPattern`, `render/scene_renderer_backdrop.dart`). An element is
never shown another pattern's picture of its size while its own is made
(two panels the same size would flash each other's), and while a gesture
drafts it stretches its latest; the page is never resized by a gesture.

How a 3D stage and scenery are drawn, and what stands on a stage, is in
3D stage and scenery, below.

`ProceduralDetail` is how finely the lit surfaces are worked out: the
editor's by default, a thumbnail's coarser, an export's at its own pixels.
An export draws the whole document through the renderer, which hands no
detail down, so it runs inside `atDetail`, whose detail is the default
while it runs; whether a slow move is drawn at an export's exact pixels is
the export's own word (`exporting` on `paintCanvasDocument`).

### What is kept

The editor's stage keeps each still background as a picture
(`ProceduralCache`, `render/procedural_cache.dart`, one per editor): up to six, for a page
turn's leaves, keyed by identity, size and which of its pictures have
arrived, with no moment, since only a still one is kept and it is the same
at any. A background that moves (`isMoving`) is drawn every frame. A kept
picture is made at the pixels it is shown at (the stage's zoom times the
screen's pixel ratio, set on the cache by the stage), in steps of half a
power of two and at most a 4K screen's pixels; a zoom still changing is
shown the one it had, stretched, and a new one is made once the zoom has
held for 200 ms, when the old one goes. An export keeps its own
(`ProceduralCache.export`, held by `ExportBackdrop` and let go of when the
export ends): each still Background element made once, before the first
frame, at the export's pixels and detail, as the document's background is.

Kept across canvases, and let go of with the renderer's other caches
(`clearRenderCaches`): the lit surfaces' colour grids (`clearLattices`, up
to four, one up to 33 MB at an export's 4K), the laid-out texts
(`clearLaidOutText`), the ledger's written-out lines
(`clearLedgerLines`), the scenery's still pattern tiles and drawn paths
(`clearParallaxPatterns`: `_patterns`, `_drawn`) and a 3D stage's floor shadings drawn where 3D
cannot be (`clearStageFloors`, up to six, by pattern and size: the floor's
own texture without its colour, multiplied into it as it is laid through
the camera, so the stage panel's Floor tiles each show their floor). Kept
for the app's life and never let go of: the style list's thumbnail
recipes (`_styleThumbs`, `background_thumb.dart`), one small recipe a
style.

### Its panels

`backdropSettings` (`ui/settings/backdrop_settings.dart`) is a background's
first choice and the settings of whichever it is, for the canvas's
background (`ui/settings/canvas_background_settings.dart`, shown with
nothing selected) and a Background element
(`ui/settings/background_element_settings.dart`) alike; each picks a kind
with its carrier's `withBackdrop` and says where an edit goes. Its first
section, whatever the kind, is `backdropTopSection`: keyed and remembered
alike so it stays open across a change of kind, titled by what it holds.
The stage's and the scenery's panels (`stage_settings.dart`,
`parallax_settings.dart`) share the camera's keying (`cameraKeyGroup`,
`ui/settings/panel_parts.dart`); the scenery's and the pattern's layer
lists share their rows (`LayerRow`, `ui/settings/panel_kit.dart`); a
picture chosen for a ring icon, a scenery layer or the canvas's picture or
drawing comes from `pictureChoosers` (`ui/picking/recent_pictures.dart`).
A pattern's settings are `ProceduralSettings`
(`ui/settings/background/background_settings.dart`), one library in parts
by subject: the library holds the panel and the layer list over it
(`_Layered`); `background_sections.dart` which section each group goes in
(`_groups`, by `_PatternSection`) and the sections drawn;
`background_groups.dart` the groups every pattern has (style, looks,
colours, amount, the style's own settings, movement) and the style, look
and palette choosers the fills and the scenery share;
`background_rings.dart` the Rings style's groups and a ring icon's slot
and drift; `background_effects.dart` the effects, symbols, metal and the
light; and `background_panel_kit.dart` what they are built with (an edit
written at once or as a drag, a number held to its range, a style's own
setting as its control). Every fold is remembered under the panel's
own name (`rememberAs`), so the canvas's background, a Background element
and a layer each keep theirs. A style's own settings are drawn from its
`paramsOf` table, so a new setting needs no panel code; a camera's numbers
for fine work fold away by a flag on the setting (`StyleParam.fine`), and
a view's choice brings the camera's controls (`StyleParam.camera`). The looks are
`presets/background_looks.dart`, drawn small by `background_thumb.dart`; a
pitch camera's shots and saved views are `ui/settings/pitch_views.dart`.

### 3D stage and scenery

What they are is under What a background is: settings (`StageSet`,
`ParallaxScenery`) a carrier holds beside its pattern, chosen by
`BackdropKind` through `withBackdrop`, and lent an id, a box and a track as
a `Carried`.

**How a stage is drawn.** `paintStage`
(`render/stage3d/stage3d_painter.dart`) draws the set through the camera it
is handed: in 3D where the picture source keeps stages
(`CanvasStageSource`, a scene a stage, `stage3d_scene.dart`: the floor from
`floorTexture`, the wall from `wallTexture`), else as a sketch (`_sketch`:
sky and wall in their colours, the floor's texture laid through the camera
by `_layFloor`); then the light's colour over the whole (`_light`). Where a
stage point lands on the page is `StageView` (`stage3d_view.dart`).

**How an element stands on it.** Its `StageSpot` (`model/stage_spot.dart`,
on its base) names the stage by id and says where and how it stands
(`SpotStand`). A frame's `Staging` (`stage3d_staging.dart`) is where
everything standing on a stage is on that frame: the stages by id, made
once (`stageNamed` asks the same rule once), and each element's `Staged`
(its corners, box, depth, foot, shadow and the matrix a flat is drawn
through; `_character` or `_flat`), worked out once and asked again by the
drawing, the order things are drawn in (`Staging.inOrder`: each stage's
figures just after it, furthest first), the editor's marks over the page
(the painter's own `Staging`) and a press (`StageHitTest.staging`), so a
press lands where a figure is drawn whichever camera sees it. `stagedIn`
is one answer asked away from a frame being drawn. `paintElement`
(`render/scene_renderer.dart`) draws it, under the light's tint
(`lightFilter`): its shadow (`Staged.shadow`, pushed by
`StageLight.shadowSlant`), then a flat through `Staged.matrix`, or a 3D
character or model through its own scene, handed the `Staged`. Stage
metres are a `StagePoint` record (`x`, `y`, `z`), with the arithmetic on it
(`StageMetres`, `stage3d_view.dart`) and `inScene`, the point in a 3D
scene's mirrored coordinates; where one is seen on the page is a
`SeenPoint`.

**Keys and the Camera.** A stage's camera is keyed on its carrier's track,
a channel a setting (`cameraChannel`); an element's spot on the element's
own track (`StageSpot.channels`, read back by `spotAt`); scenery's camera
on its carrier's track. A stage is seen through a `StageCameraOf`: its own
camera (`ownCamera`), or, where the page is played, exported or looked
through, what its scene's Camera makes of it (`cameraDirecting`,
`render/camera_3d.dart`). Whoever draws a frame works that out from the
document and hands it on: `paintCanvasDocument`'s `stageCamera`, to
`paintStage` for the stage and into the frame's `Staging`.

**How scenery scrolls.** `paintParallax` (`render/parallax_painter.dart`)
draws each shown layer moved by `layerShift` (the camera times the layer's
share, plus its drift, which `loopedDrift` evens to whole tiles a timeline
loop), grown about the page's middle by `layerZoom`, and tiled over what is
seen (`_tileRange`: not drawn past 4096 tiles, or where a number
overflows). A drawn kind is paths made once a look and tile size
(`_sceneryOf`; `_scenery`, a function a `SceneryKind`); a picture or a
pattern is an image laid tile by tile with unsmoothed edges, so tiles meet
without a seam (`_drawTiled`). A still pattern's tile is made at the pixels
it is seen at (the canvas's scale and the screen's ratio, up to the next
quarter of a doubling) and its `ProceduralDetail`, and kept while a page
drawn lately uses it (`_patterns`, `_pages`: the canvas and each layer's
row in the panel); a moving one is made once a frame.

**Panels.** `stage_settings.dart` (camera: shots, where it is, what it
looks at, keys; set; light; each tile drawn from the stage itself, a
shot's without the stage's camera, so orbiting it draws only the floors
and lights again) and `parallax_settings.dart` (layers, scenes, camera, and
the picked layer's look, picture or pattern, depth and placing), both
under `backdropSettings`.

**Adding a floor pattern.**

1. A value of `FloorPattern` with its label (saved by name).
2. Its shading in `floorTexture` (`stage3d_scene.dart`, asked): the 3D
   set and the sketch both lay it.
3. Its pictures: `backdropStates` draws a stage on each floor; make them
   (`BACKGROUND_PICTURES`) and the panel keys (`PANEL_KEYS`).

**Adding a light.**

1. A value of `StageLight` with its label, tint and strength (saved by
   name).
2. Its `shadowSlant` where it is not the default, and `shadows` where it
   throws none.
3. Its pictures, as for a floor (`backdropStates` draws each light).

**Adding a scenery kind.**

1. A value of `SceneryKind` with its label (saved by name); say in `drawn`
   and `silhouette` what it is.
2. Its drawing, a function of the layer and the tile, and its case in
   `_scenery` (asked).
3. A new layer's settings in `parallaxLayerStart`
   (`presets/parallax_looks.dart`, asked).
4. Its Look help and colour labels in `_LayerEdit.look`
   (`parallax_settings.dart`; a wildcard covers it until then).
5. Its pictures (`backdropStates` draws each kind) and panel keys.

### Its tests

- **Read back.** `fullBackground` in `test/support/element_samples.dart`
  is a Background with every part in use (rings with icons and picks,
  three layers, light, effects, params, fades), among `filledSamples`, so
  the reading sweep holds it to coming back bounded; `fullStage` and
  `fullScenery` beside it are a 3D stage and scenery with every setting
  (a keyed camera; a layer of every kind), and `fullSpot` a shape standing
  on that stage.
- **What it draws.** `test/support/background_states.dart` is every style
  once for each answer to each of its choices, and (`backdropStates`) a
  stage on each floor and in each light and scenery of each kind.
  `canvas_background_sweep_drawn_test.dart` draws each style's (something
  over its base, quickly) and holds it to moving exactly when `moves` says;
  `canvas_background_pictures_test.dart` keeps each picture to the byte in
  the folder `BACKGROUND_PICTURES` names.
- **Its panel.** `test/support/background_panel_sweep.dart` presses every
  control of a Background element in every style (and every answer that
  shows a setting hidden by another), `fullBackground` with each layer
  picked, the canvas's own background, and a stage's and scenery's
  controls on both (each scenery layer picked): where each control writes is
  said by its key, as places in the saved form, so a control added to a
  background's panel fails it until `_landsOf` knows it; each state also
  checks that every setting its style should show is shown. It runs a few
  families to a file (`canvas_background_sweep_panel_light_test.dart` and
  so on, by `backgroundSweepPart`). `canvas_background_panel_keys_test.dart`
  keeps what each style's panel shows (`PANEL_KEYS`), in the same folder as
  `canvas_panel_keys_test.dart`; unset, it builds only the states the sweep
  does not put up.

### Adding a style

In order; the compiler asks for those marked so.

1. A value of `ProceduralStyle` with its label (saved by name, so anywhere
   in the list; the dropdown shows it under its family in list order).
2. Its family, in `family` (asked).
3. Whether it moves, in `moves`, by kind where its kinds differ (asked);
   the drawn sweep fails if it says wrongly.
4. Its own settings, in `paramsOf` (asked): a table of `StyleParam`s in
   `procedural_style_params.dart`, an enum in `procedural_choices.dart` for
   each choice (order saved), or `const []`.
5. Its drawing, a function of the rectangle, the recipe and the time, in a
   part by its subject, and its case in `_drawStyle` (asked).
6. How badly it compresses, in the export's `_backgroundWeight`
   (`export/canvas_export.dart`, asked).
7. Its looks, in `_single()` (`presets/background_looks.dart`, not asked:
   a style with none shows no Looks section, and a new one starts plain);
   `canvas_background_foundation_test` holds each look to a name of its own
   and its own style.
8. What it shows of its colours, in `_showsForeground` and `_showsAccent`
   (`procedural_spec.dart`, not asked: a wildcard says it draws both).
9. A typed sub-spec of its own, if it must have one: written in `toJson`
   only under its style, read in `_fromJson`, bounded there, and mapped in
   `mapColours` (none asked).
10. Its states in the drawn sweep and pictures come from its choices
    (`backgroundStates`), and its panel's from the panel sweep; make the
    pictures (`BACKGROUND_PICTURES`) and panel keys (`PANEL_KEYS`) for it.

## Data

What a table or chart shows lives in the canvas's **sheets**, as a Calc
workbook keeps it; the elements only view them, so a league table and a
chart of its points cannot disagree. The model is `model/data_sheet.dart`
(sheets, cells, formats, colour rules, links), `model/sheet_formula.dart`
(formulas), `model/sheet_reshape.dart` (sheets made from others),
`model/sheet_files.dart` (CSV, XLSX and ODS in, CSV out),
`model/data_source.dart` (where numbers come from),
`model/data_source_interval.dart` (a source's reading taken once a
period, `SourceInterval`), `model/presets/data_presets.dart` (sources
already mapped),
`model/data_sync.dart` (keeping everything in step) and
`model/data_styles.dart` (a table's or chart's whole style at once).
Fetching is `storage/canvas_data.dart`; the controller's side is
`ui/controller/data_sheets.dart` and `ui/controller/data_views.dart`; the
Data Studio, where sheets are edited, is `ui/data/`.

### What a sheet is, and what views it

A `DataSheet` is immutable: its cells as typed (raw text, rows ragged, a
missing cell empty), cell and column number formats (`CellFormat`), colour
rules (`SheetRule`), a spotlight, its grid's size, its source and, where it
is made from another, its recipe. What a cell holds is worked out, never
saved: `sheetValue` (a number, text, TRUE/FALSE, a `SheetError` or blank),
`sheetShown` (as its format writes it) and `sheetPlain` (its value as
General writes it, which a made sheet reads). A sheet never changes, so
its worked-out values are kept with it (`_SheetCalc`), as are its `used`
block, its `columnCount` and its colour rules' numbers.

Three things view a sheet:

- **tables and charts**, through `SheetView` (`TableElement`,
  `ChartElement`). Each holds a `SheetLink`: the sheet, the range it shows
  (first row the headings), a chart's label and series columns, and how
  its rows are read: filtered, sorted by a column and up to two more that
  break its ties (`sortBy`, `thenBy`), a table's first column kept in its
  place while they move (`numbering`), and cut to a top (`viewRows`), or as
  only a chart reads them, grouped, one date at a time, coloured or split
  by a column, binned (`SheetLink.charted`, `_Charted`). `linkOf`,
  `withLink` and `isDataView` reach every viewing kind; how each kind is
  made from its sheet is `_viewFromSheet`, and how it writes back
  `_sheetWithView`. A chart's view (`chartDataOf`) is what is saved of it
  and what is worked out from the sheet with it: see Charts;
- **a drawing's shapes**, each following one cell (`VectorBind`,
  `boundValue`);
- **other sheets made from it** (`SheetMade`: long, wide, group or join,
  made by `reshaped` and remade by `sheetsMade` whenever their source
  changes).

### Formulas

A cell typed "=…" is parsed (`parseFormula`, cached) and worked out
(`evaluateFormula`) against its sheet's values, as Calc does: blanks are 0
in sums and "" in text, a sum passes over a range's text, an error is the
formula's (`SheetError`, written with Calc's codes), and dates are day
numbers. Each function is one handler in a table by group (`_groups`), and
its name is listed in `formulaFunctions`.

Its bounds: a formula is at most 8,192 characters; every range it reads is
clipped to the sheet's cells (`CellRange.clippedTo`), and it reads at most
`DataSheet.maxCells` of them; a chain of formulas reading formulas is
worked out in steps of 500 (`_SheetCalc`), so no chain runs out of stack
and a cell comes to the same whichever is read first; a formula reading
itself is `#CYCLE!`, and anything else that throws is `#NUM!`. A sheet's
values are worked out afresh each quarter hour (`formulaQuarter`), so
TODAY() turns at midnight.

### Where data comes from

- **Typed or pasted** in the Data Studio (`setSheetCells`,
  `pasteSheetCells`).
- **A file read in** (`readSheets`, run off the UI thread by the Studio's
  import; `addReadSheets`). A zip is unpacked against a byte budget.
- **A source** (`DataSource`): a JSON file or a web address, mapped into
  columns (`SourceColumn`), often from a recipe (`DataPreset`). A source
  lives on its sheet only, and there is one way to fetch into it,
  `_fetchInto` (`ui/data/data_connect.dart`), which a Refresh
  (`_refreshSheet`, asking about the file or host first,
  `_confirmSource`) and Connect both go through: `fetchSheetRows`
  (`storage/canvas_data.dart`, with `SheetFetched`) reads it (`loadData`, which is `loadJson` then `mapData`; a preset's second
  request; `collectPictures`; the rows the source keeps) and
  `receiveFetched` puts the rows in (`receiveSheet`: `sheetFromSource`,
  growing the views that showed the whole sheet, `viewsRegrown`), keeping
  what came for the panels' "most points" and interval (`fetchedFor`).
  The rows go in even when the panel that asked has gone, but not into
  another canvas opened meanwhile. A large answer is decoded off the UI
  thread; a view's order is its own, so a refresh keeps it. A source an older file kept on
  a table or chart moves onto its sheet as the file opens (`ownSourcesIn`,
  `sourcesAdopted`), and so does an order an older file kept on a table,
  onto its view (`ownSortsIn`, `sortsAdopted`: its levels the view's
  `sortBy` and `thenBy`, its pinned first column `numbering`), after the
  tables without a sheet are given one (`dataAdopted`). An element or
  scene preset is read without its canvas, so its tables' orders go onto
  their views as it is built (`withOwnSort`), a table with no sheet given
  a view of none; `dataAdopted` keeps a view's order as it gives a table
  its sheet, as it does for a table pasted from another canvas.

Every writer, these and a made sheet, holds a sheet to
`DataSheet.maxCells` through `DataSheet.capped`; an import says so where
it cut. A canvas holds at most `DataSheet.maxSheets` sheets: a file read
with more keeps the first (`DataSheet.listFromJson`), counting the rest
(`CanvasDocument.sheetsLeftOut`, which the controller takes as it opens
the document and the Studio says once, `takeSheetsLeftOut`); an import
takes only the room left (`addReadSheets`); a sheet added by hand, made
from another or connected into a new one is refused in the same words
(`sheetsFull`, `DataSheet.fullSays`); and a table or chart without a
sheet keeps drawing its own data once none is left (`dataAdopted`), its
panel offering no way to the Studio (`studioOpener`).
What a fetch needs from this machine (the fetching switch, no proxy, the
host or file agreed to) is in Security.

### The Data Studio: work sized by the screen

The Studio and the data panels are built for what is shown, never for
the whole of a sheet or of a canvas's sheets, as a received canvas can
hold a thousand sheets and a sheet two million cells:

- **Per document, once.** Which elements view each sheet
  (`viewsBySheet`, which `viewsOf` reads), what uses each
  (`sheetUses`, over the same elements: the master page's and the Cast's
  too) and the sheets in the finder's order (`sheetsInOrder`)
  are kept with the document, which never changes. The sheet tabs and the
  finder's list are built as they scroll into view.
- **A menu of many** (`studioDrop`, every Studio tab's and Connect's, and
  the table's and chart's Sheet menu) offers its first `menuMost` choices and
  a box to type in that finds the rest (`FindingMenu`,
  `ui/data/data_studio_side.dart`).
- **Kept by sheet and range.** The selection's totals (`_Totals`, a big
  one read a slice a frame), Connect's reading of its answer (`_Reading`)
  and the reshape preview (`reshapedFromFirst`, from the first rows that
  hold 100,000 cells, with its column guesses from the first 200 rows) are
  worked out again only when the sheet or the range changes. A refresh
  lights only the cells drawn.
- **The Charts tab** reads what its first `menuMost` columns hold
  (`_read`), each from its first rows (`_factRows`), kept with the sheet;
  its stage alone is drawn again as the preview plays or numbers glide
  (`_stageMoves`). A gallery card and a style's thumbnail draw a chart's
  first `_thumbRows` categories (`firstOf`); the design picked is made
  from them all.
- **The Table tab** finds a part under the pointer by searching its
  rows' and columns' running edges (`_Geom`), and gives tabs only to the
  rows the table draws (`tableRowsDrawn`).
- **A panel's cell editor** (`TableDataEditor`, `ChartDataEditor`) holds
  the first `editorRowsMost` rows, built as they scroll into its box, and
  says where the rest are, with a button to the Studio
  (`CanvasDataEditorShell.rows`). Text typed there replaces those rows and
  keeps the rest.
- **A chart's Slices** are offered only where its way draws them
  (`coloursDrawn`), the first eight.

### Keeping in step

Every change passes through `sheetsMade` and then `dataSynced` in `apply`.
A sheet that changed remakes every view of it, everywhere; a view whose own
data changed (a typed cell, its editor) writes into its sheet
(`_sheetWithView`, or through the rows it shows where it sorts or filters,
`_mappedBack`), reaching every other view; a view with no sheet is given
one made from its own data (`dataAdopted`); bound shapes take their cells'
numbers (`_vectorsBound`). Most edits touch no data, and that is seen
without building anything (`_viewsUntouched`). A file opening remakes its
views from their sheets (`dataRefreshed`), since a table's colour-rule
looks are not saved.

Rows and columns put in or taken out of a sheet, or a column moved
(`columnMoved`, as a source's columns are reordered), are one change
(`_Change`) that moves in one pass every view's range and the columns it
names (`SheetLink.mapColumns`), each bound shape's cell, each made sheet's
columns (`SheetMade.mapColumns`), the sheet's own formulas, formats and
colour rules, and its source's columns (`DataSource.withColumnsShifted`,
`DataSource.withColumnMoved`); a new field naming a column joins one of
these. A sheet taken out takes every view of it with it, wherever it is
(`sheetsRemoved`): one left in the Cast would bring it back on opening.

### What is saved where

- A sheet saves its typed cells, formats, colour rules, source, spotlight,
  grid size, recipe and folder (`DataSheet.toJson`); a source's columns
  under short keys.
- A table or chart saves its link (`sheet`) and what it last showed (a
  table's rows, a chart's `ChartData`), remade from the sheet as the file
  opens (a chart's: see Charts).
- Never in the document: API keys (`CanvasApiKeys`, kept on this machine),
  and the files and hosts agreed to (`dataFiles`, `dataHosts`). A picture a
  source names is stored as an asset (`img:` and its id), remembered by its
  address (`CanvasPictureCache`).
- Read from older files only, and moved as they open: an element's own
  source. A chart's old table link (`fromTable`), its arrival's length
  and a highlight's `named` are read by nothing and dropped on saving.

### Recipes

**A formula function.** One entry in its group of `_groups`
(`model/sheet_formula.dart`): its name and a handler given the evaluator
and its arguments unworked, working out only those it needs (`_numAt`,
`_textAt`, `_valueAt`, `_grid`), checking their count (`_arity`) and
failing with a `SheetError` (`_fail`). It is then in `formulaFunctions`, and
`canvas_sheet_formula_test` works it out on ones; add a row of what Calc
gives to that file's table.

**A source preset.** A `DataPreset` in `model/presets/data_presets.dart`:
the address for each choice, the path to the rows, its columns and match
column, whether tables or charts are offered it, a chart's columns, the
fields a record carries; `derive` where one request cannot answer. Add it
to `dataPresets`.

**An import format.** A reader in `model/sheet_files.dart` gathering rows
through `_Rows` (which stops at `_cap` and marks the cut) into `_sheetOf`,
a zip opened through `_opened` (its parts unpacked against the budget,
`_Unpacked`); `readSheets` picks it by the file's ending. Add the ending to
the Studio's picker (`_import`, `ui/data/data_studio.dart`).

**A `SheetLink` field.** The field and its default; `copyWith`; `toJson`
only away from the default and `fromJson` through the readers in
`model/json_read.dart`; `==` and `hashCode`. A column it names goes in
`SheetLink.mapColumns`, so it follows its column. Where it changes which
rows show, `plain` and `charted` say so, and `viewRows` or `_Charted` reads
it. Set it in `fullLink` (`test/support/data_samples.dart`), so the round
trip and the reading sweeps see it, and give it its control: the element
panel's `dataRowsGroup` (`ui/settings/data_view_settings.dart`), the
Charts tab's slots or the Table tab's Rows, each writing through
`setLink`.

## Charts

A chart is an element (`ChartElement`, `model/elements/chart_element.dart`)
that views a sheet (see Data) and draws what it reads from scratch on a
`ui.Canvas`, like every element, so it exports at any size, animates and
turns the same way. The model is the chart files under `model/` and
`model/elements/`; the drawing is `render/chart_*.dart`; the Charts tab of
the Data Studio is `ui/data/charts_*.dart` and `ui/data/data_charts_design.dart`,
and the element's own panel `ui/settings/chart_settings.dart`. What is
picked on the tab's stage is a `_ChartPick`: the whole chart, a part, a
series, a mark, a note or a highlight. The Charts and Table tabs share the
Studio's kit (`ui/data/data_studio_side.dart`): `StudioWriter`, which
makes a change one undo step and a run of them (a drag, typing) one;
`FittedElementPainter` for every card and preview; the gallery's grid
and pills (`studioCardGrid`, `studioUsePills`); the Style and Save
sections; and its controls (`studioDrop`, `studioText`, `studioSeg`).

### What a chart is made of

- **Its settings**, on `ChartElement` itself: type, titles and their
  boxes (`ChartLabel`, and `ChartBody`, the chart's own place in its box
  once a floating label is dragged out), grid, axes and their labels, the
  key (`showLegend`, and the rest of it in `ChartLegend`,
  `chart_legend.dart`), how numbers are written (`ChartNumbers`,
  `chart_numbers.dart`), its colours, three type sizes, bars, points and
  lines, and the card behind it (`box`).
- **Its numbers**, in two parts (`model/elements/chart_data.dart`):
  `ChartData`, what is saved (its categories, `ChartSeries` each with its
  values and its own drawing settings, and which rows are estimates); and
  `ChartReading`, what its sheet says of them beyond the numbers (each
  category's colour, the small charts of a split, the date shown, where
  each category sits part-way through play...), worked out each time the
  sheet is read and never saved. `ChartShown` is the pair; the element
  holds the reading as `ChartElement.reading` and is given both by
  `withShown`.
- **Its design** (`ChartDesign`, `chart_design.dart`): how its marks are
  drawn beyond its type, each switch off unless a design or the Charts tab
  turns it on, and `mode`, the way it is drawn (below).
- **Highlights, notes and steps** (`model/elements/chart_highlight.dart`):
  a `ChartHighlight` lights marks by name, by rank or by a rule
  (`ChartReach`, `CompareOp`), worked into the reading by `marksOf`; a
  `ChartNote` is a line, band, label, callout, arrow or bracket
  (`ChartNoteKind`); a `ChartStep` is one part of a chart told in steps,
  its own title, highlights, notes and date. The step being worked on is
  the chart's own fields (`stepAt`; `asStep` and `showingStep` turn one
  into the other, and `stepOf` reads any step as it stands), and what moves
  the chart between steps is `follow` (`ChartStepsFollow`).
- **Its animation** (`ChartAnimation`, `chart_animation.dart`): how it
  arrives and leaves (`ChartAnimationPreset`, `ChartEase`), staggered by
  `staggeredProgress`, which text shares; its timing is the element's
  arrival on the timeline, so it holds no length of its own.
- **Live words** (`liveWords`, `model/chart_words.dart`): anything in
  braces in its title, description or a note is worked out from the
  numbers drawn, one handler a pattern.

### Types, and where each is listed and drawn

`ChartType` (`model/elements/chart_type.dart`) is every type: its saved
name, its label (the one word for it everywhere it is shown), and its
`ChartFamily`, which says which painters draw it and whether it has axes
(`hasAxes`). `paintChart` (`render/chart_painter.dart`) draws the card,
titles and key, and hands the plot to `paintChartPicture`
(`render/chart_ways.dart`), the one table from a type and its way to what
draws it: `paintCartesian` (`render/chart_cartesian.dart`, with its parts
`chart_bars.dart` and `chart_lines.dart`) for every axes type and way;
else `_byType` for a type drawn one way and `_byWay` for a way, each a
painter in the file named for what it draws:

| File (`render/`) | Draws |
|---|---|
| `chart_round.dart` | pie and donut, waffle, radial bars, radar |
| `chart_gauge.dart` | the gauge, as an arc or a needle |
| `chart_pictogram.dart` | icons, in a row, in rows or one big |
| `chart_flows.dart` | sankey, funnel |
| `chart_shares.dart` | treemap, share bar |
| `chart_bubbles.dart` | packed bubbles, a row, clusters |
| `chart_compare.dart` | bullet, slope, lollipop |
| `chart_differences.dart` | diverging, dumbbell, waterfall, pyramid |
| `chart_cells.dart` | heatmap, tile map |
| `chart_dots.dart` | beeswarm, parliament |
| `chart_big_number.dart` | the big number |
| `chart_timeline.dart` | every timeline way (the rarer shapes in its part `chart_timeline_shapes.dart`) |
| `chart_analysis.dart` | box plot, bump, marimekko |

Where one painter draws several ways, `_byWay` tells it which. Both
switches name every type and every way with no default, so one added
does not compile until it has its painter.
The few ways read outside the table: `paintChart` reshapes the data of
an area of shares and a sized scatter before drawing (so the key lists
what is drawn), and `paintCartesian` reads `ChartElement.way` for a
candle's look and an area's solid shares. A split chart
(`ChartReading.panels`) is drawn as its small charts instead, each
arriving as the chart does.

A type drawn more than one way lists its ways as `ChartWay` values beside
it: each with the name saved in the design's `mode` (`saved`, which
several types share: "bars"), its words in the panel, and the colours it
draws. `ChartWay.of` reads a mode against the chart's type, a name the
type does not know, or none, as its first way; `ChartElement.way` is the
way a chart is drawn. Which of its own colours a chart draws
(`ChartType.coloursDrawn`: the series', by category or up and down,
`ChartColourKind`) is what the colour panel offers and what a colour count
treats as seen (`mapOwnColours`). Its key lists only those
(`ChartType.keyShows`, `ChartElement.keyShows`, a `ChartKeyShows`): the
categories where they are coloured apart (but on axes, which name them),
else the series, else what up and down mean, else nothing (a mono
candle, a lone big number), so the key never adds a colour the marks
lack.

The gallery lists every type once, as a `ChartKind` in `chartKinds`
(`model/chart_presets.dart`; `test/canvas_chart_presets_test.dart` holds it
to `ChartType.values`); `test/canvas_chart_type_test.dart` holds every way
to drawing its own picture, and the colours a way says it draws to those
its painter and its key read.

Three tests walk every way of every type (`ChartWay.values`, through the
types that own them), so a way added is in all three without a list to
grow. `test/canvas_chart_pictures_test.dart` keeps each way's picture to
the byte in the folder `CHART_PICTURES` names, on a plain sample of its
type, on `fullChart` made that type (title, key, notes, highlights and an
empty cell in each series) and on the plain sample half arrived, and
compares with what is kept there; unset, it only checks that every way is
walked under a name of its own. It is the proof that a change meant only
to move or tidy the painters draws what they drew before.
`test/canvas_chart_hostile_test.dart` draws every way from numbers no one
designs for (an empty cell, ±1.7e308, ten thousand categories, a count of
five million, a dotted line a millionth wide, every event on one date past
2^53, two categories too close for a double to step between) and holds
each draw to not throwing within a time budget, as a chart is painted
every frame; its ten thousand categories leave the heavy ways to
`test/canvas_chart_cost_test.dart`, which holds each way whose layout
grows with the data to a budget (`heavyWays`: at the fewest categories
where the budget is three times its cost and below what it cost when
worked out every frame), from data of its own each try, a box plot and a
violin drawn again from ten thousand values to a frame's budget, and every
way drawn a second time to working nothing out again (`keptMadeForTest`).
`test/canvas_chart_marks_test.dart`
holds the marks to what the data, key and notes say: an empty cell leaves
the others drawn, the key's colours and press targets are the marks', a
note stays on its mark, and a way draws what its panel offers. A check
that does not pass yet is skipped in its file, with the reason and the
step of work that will make it pass.

### Drawing every frame: numbers, gaps and data-sized work

A painter runs every frame, so anything sized by the data belongs in
the reading or is kept by the data (below), never worked out per paint.
It reads its numbers through `render/chart_common.dart` and leaves alone
what the data alone decides:

- **Values and gaps.** An empty cell is `missingValue` (NaN).
  `chartValue` reads one value as it is, and the ways that draw positions
  (bars, lines, areas, candles, dots, timelines) leave a gap at NaN.
  `chartSizes` reads a series as sizes, what shares, slices, tiles, icons
  and round charts are drawn from: each value's magnitude, an empty cell
  0 (a share of nothing there), and numbers whose total would overflow
  scaled alike by a power of two (`chartDown`). `waffleCells` takes an
  empty cell or a number past counting as a share of nothing.
- **Extreme numbers.** A scale divides through `chartSpan` (ends that
  meet widened, by one or by as little as moves a number past 2^53),
  `chartPadded` and `chartAlong`, worked in halves so ends either side of
  ±1.7e308 still place; a span whose difference overflows is ruled at its
  two ends on axes (`_niceRange`) and not at all on a timeline (`_step`),
  as no round step fits it. Ticks are counted
  (`chartSteps`), never stepped until past the end. A dash and its gap
  are at least a pixel together (`_dashed`), and a series width below 0.1
  reads as unset (`ChartSeries.widthOn`). Counts drawn one per unit are
  bounded: a parliament draws at most `mostSeats` seats (shares scaled
  past that, `_parliamentSeats`, and its panel says so), pictogram rows as
  many icons in all.
- **Work sized by the data** is worked out once a reading and kept on
  the `ChartData` (or `ChartSeries`) with `keptBy`, never per paint: a
  sankey's nodes and columns (`_SankeyNodes`), bubble packs
  (`_bubblePack`, its neighbours found by a grid), a beeswarm's places
  (`_swarm`), a parliament's seats, a box plot's values in order and a
  violin's shape (`_Spreads`), the timeline's events (`_events`) and
  whether they are dates, whether a series is whole numbers
  (`formatSeries`), and the reshaped data of a sized scatter and an area
  of shares (`_sizedScatter`, `_areaShares`, which `paintChart` draws in
  place of the chart's own). These are kept by the data rather than made
  in `chartDataOf`, as a chart typed in by hand is never read from a
  sheet. A new reading is new data, so nothing kept outlives it.
  `LabelPlacer` files what is placed by the squares of a grid, so a label
  is held only to its neighbours.

### One of each: what every painter shares

The painters agree because they ask `render/chart_common.dart` rather
than keep a copy each:

- **An item's colour** is `itemColour`, for its marks, its key swatch
  (`legendEntriesForTest` shows the key's lines), its morph (where the key
  lists categories; else the bar's or series' colour its mark is drawn
  in) and the colour panels' slice swatches alike: the reading's own colour (a highlight, a
  colour-by), else a colour the way draws by meaning (up or down, a
  shade), else the slice colours, and past those the rule its marks have
  always drawn with, by way: the first series' colour for the infographic
  types' second ways, series by series on a round chart or parliament of
  several, the palette otherwise. Words on a fill take `inkOn` (one dark,
  `darkInk`, or white: in `model/data_styles.dart`, shared with tables),
  or `inkOver` where the fill may be too faint
  to carry them.
- **Writing.** `ChartElement.words` is a `ChartWords` kept by the
  element: the label and value types for each alignment and size made
  once (`label`, `figure`), so the layout cache finds each by identity;
  values written as their series writes them (`format`, `formatSeries`;
  -1 for the chart's own, a stack's total); a muted ink (`quiet`); a box
  written in (`ChartWords.write`), widths and the room kept for names
  (`nameRoom`). Words a painter places itself (notes, a line's name at
  its end, the date while playing, a split chart's panel names) are a
  `ChartText`: laid out by `layoutText` like any label, so the type's
  spacing, case and outline hold.
- **Arrival.** `sliceProgress` is how far one item has come, its size and
  its fade (a slice, a candle, an infographic's item; bars and lines,
  which arrive a series at a time, work theirs from each series' own
  reveal); `chartShowing` is how much of the chart, and `notesArrived` the
  notes, which follow the marks.
- **Years.** A number from 1000 to 3000 reads as a year or a date through
  one (`inYears`, `isYear`, `yearsWords` in `model/decimal_dates.dart`),
  for the timelines and for the presets that ask whether a sheet is
  years.
- **A bar's width** is its slot times `ChartElement.barShare`, the gap
  held to its range however it was set.
- **Where things are drawn.** Each painter notes its parts as it draws
  (`notePart`: the title, the key, the plot, each mark and note), which
  costs nothing unless someone is gathering them. Every painter must
  note its marks, each with its series and category: the Charts tab,
  the notes bound to marks, a morph and a camera's aim find marks only
  this way. Six ways note none yet (radial arcs, filled radar, the
  gauge's arc, pictogram icons and both sankeys), and
  `test/canvas_chart_marks_test.dart` holds every other way to noting
  some, so a way added that notes none fails it. `chartPartsOf` paints a
  chart to find them, for the Charts tab, a morph, a camera's aim and the
  notes bound to marks; it gathers round one paint only (`partsWhile`), so
  a paint that throws leaves no one collecting, and `gatheringParts` says
  whether the key's block is worth measuring. The key's press targets
  (`chartLegendRects`) are measured by the same walk over the stacked
  title and description that the paint takes, live words and all.
- **A setting's range** is `ChartRange`'s (`model/elements/chart_element.dart`,
  each a `SetRange` from `model/canvas_limits.dart`): the element panel,
  the Charts tab and the series editor's sliders all take it, so a value
  set in one is never out of reach in another.
- **A type change** is `ChartElement.withType`, from the quick strip,
  Drawn as, the Studio's Kind and its checks alike: the first series
  follows the chart's drawing again, its numbers and estimates kept. A
  series that draws itself its own way says so by `hasOwnDrawing`.
- **A slice's colour** is set by `withSliceColour` (bars' colour on a bar
  chart, else the item's), from the Slices list and the colour panel.

### What is saved, and what is remade

`ChartElement.props` writes its type, the settings, `ChartData` (what the chart last
showed, so a file opened without its sheet still draws) and its `sheet`
link; `ChartElement.fromJson` reads them through `model/json_read.dart`.
It writes fifteen settings even at their defaults (grid, axes, key
and values switches, its grid, axis, rise and fall colours, its three type
specs, bar gap and corner, hole and line weight), as every chart saved so
far holds them; reading puts the default back where one is missing all
the same. Both axes' labels off is written as the one key every build
reads (`noAxisLabels`).

What a received chart is read with is bounded: at most
`ChartData.maxChartPoints` points to a series, as many numbers across its
series as a sheet has cells (whole series only), `maxChartMarkings`
highlights, notes and steps (each step's too), names through `jsonLabel`,
lengths through `jsonLength` and label sizes to the type's own limit; its
step worked on is clamped to its steps. `fullChart`
(`test/support/chart_samples.dart`) sets every field away from its default
for the round trip and the reading sweeps.

On opening, every chart is read again from its sheet (`dataRefreshed`,
`chartDataOf`): its `ChartData` and a new `ChartReading`. The reading is
never saved and never put through a colour change: it is remade from the
sheet, whose colours are.

### How a preset works

The Charts tab's gallery is `chartKinds`: a `ChartKind` per type, with the
questions it answers (`ChartQuestion`), what it suits (`DesignUse`), how
it would read the ticked columns (`reads`, a `SheetLink` or null, with
`columnsWanted` saying what it wants instead), how well it suits them (its
fit, judged by `kindFit` on a `Ticked`, a `KindFit` with its reason in
plain words), and its starting designs (`ChartPreset`). The ticked columns
are a `Picks` (`picksFrom`), sorted into numbers, dates and names by what
each column holds (`sheetColumnKinds`, `model/data_sync.dart`), each
column read from the sheet once between all the kinds; `bestKind` is the
one the gallery puts first.

`presetChart` makes a kind's preset from the ticked columns: a new chart
reading them, the preset's `apply` laying its design on it (layout,
labels, emphasis, notes, grid and motion; never the data, colours or
words, so a style, `model/data_styles.dart`, mixes with any preset), then
any `ChartModifier` chips that fit (`ChartModifier.fits`), and the data
read again. A preset that draws its kind another way sets the design's
mode from a `ChartWay`. A preset's `needs` says what the ticked columns
lack ("a date column"), and its card can't be started.

### Playing, steps and glides

`chartShownAt` (`model/chart_story.dart`) is a chart on a frame: on its
step, by the timeline's marks (`stepByMarks`), the scenes it is in
(`stepByScenes`), the narration (`narrationStarts`) or the words said
(`wordStarts`); or part-way through its dates or steps at its own pace
(`chartPlaying`, `model/chart_play.dart`). The renderer and a camera aimed
at a chart (`render/camera_aim.dart`) both call it, so they agree. Part-way
between two readings, `chartBlend` gives each number and place between its
two, eased by `easeBetween`.

None of that changes between frames, so it is worked out once: where a
document's narration lines and words start is kept with the document, and
a chart's dates and last few readings of its sheet are kept by that sheet
and that chart, so an edit to any of them works them out afresh and
nothing is kept past what it was made from. A chart's data keeps its
candles' four series (`ChartData.ohlcAt`) and whether a log axis can show
it (`ChartElement.logs`) the same way.

In the editor, a chart eased to new numbers after an edit or a refresh is
`ChartGlides` (`render/chart_glides.dart`): see The editor.

### Recipes

**A chart type.**
1. A value of `ChartType` (`model/elements/chart_type.dart`): its saved
   name (never changed afterwards), label and `ChartFamily`; the colours
   it draws if it has one way, else its ways as `ChartWay` values, each
   with its saved name, words and colours (which also say what its key
   lists). Its facts there as they apply (`isBar`, `isLinear`,
   `usesSmooth`).
2. Its drawing: a painter for it, or one for each way, in the
   `render/` file named for what it draws (the table in Types above; a new
   file where that one would pass about 1,200 lines); then its case in `_byType`
   (`render/chart_ways.dart`), or a case for each way in `_byWay` there,
   neither of which compiles until it has them. An axes type is drawn by
   `paintCartesian` (`render/chart_cartesian.dart`) and goes in neither.
   Each painter notes its marks (`notePart`) with the category each
   stands for (an arc by its outline, `arcBand`), and works out nothing sized by the data per paint (see
   Drawing every frame).
3. Its gallery card: a `ChartKind` in `chartKinds`
   (`model/chart_presets.dart`), with `reads`, `columnsWanted`, at least
   one `ChartPreset`, and a fit where some columns suit it badly.
4. Tests: `test/canvas_chart_presets_test.dart` fails until it has a
   kind, and `test/canvas_chart_type_test.dart` until each of its ways
   draws apart and draws the colours it says; `elementSamples` makes one
   of every type.

**A chart way.**
1. A value of `ChartWay` (`model/elements/chart_type.dart`) beside its
   type's others: its type, the name saved in the design's `mode` (never
   changed afterwards), its words in the panel and the colours it draws.
   A type's first way is what a mode it does not know reads as.
2. Its painter in the type's file (the table in Types above), or a way
   of an existing painter told which; its case in `_byWay`
   (`render/chart_ways.dart`), which does not compile until it has one.
   It notes its marks and keeps its data-sized work as a type's do.
3. Tests: none to list it in. `test/canvas_chart_type_test.dart` fails
   until it draws apart from its type's first way and draws the colours
   it says; `test/canvas_chart_pictures_test.dart`,
   `test/canvas_chart_hostile_test.dart` and
   `test/canvas_chart_marks_test.dart` walk it with the rest; its pictures
   are kept the first time the chart pictures are drawn with it.

**A preset.** A `ChartPreset` in its kind's `presets`
(`model/chart_presets.dart`): its name, what it says, what it suits
(`DesignUse`), and its `apply`, usually the plain look (`_plain`) with the
chart's own fields set, a way through `_mode`, an arrival through
`_arrive`; `needs` where it wants a column the kind does not, and `plays`
where it moves by itself. `test/canvas_chart_presets_test.dart` builds and
draws every preset in every style.

**A design setting.** A field of `ChartDesign`
(`model/elements/chart_design.dart`): the field and its default, the
constructor, `any`, `copyWith`, `toJson` (only when on), `fromJson`, `==`
and `hashCode`. Its painter reads it from `ChartElement.design`; its
control is in the Charts tab: `_designParts` (`ui/data/charts_part_panels.dart`)
for how the marks are drawn, `_kindParts` (`ui/data/charts_motion_panels.dart`)
for a setting only some kinds have, or the whole chart's strip
(`_wholeChartQuick`, `ui/data/charts_panel.dart`); set it in `fullChart`.

**A highlight or animation option.** A highlight's: a field of
`ChartHighlight` (`model/elements/chart_highlight.dart`): the constructor,
`copyWith`, `toJson`, `fromJson` through the readers, `==` and
`hashCode`, `mapColours` if it is a colour; how it picks marks in
`marksOf` and `litOf`; its control in `ui/data/charts_part_panels.dart`;
set it in `fullChart`. A new reach is a value of `ChartReach` and a case
in each of those. An animation's: a value of `ChartAnimationPreset` (its
label, whether it `staggers` or `scrambles`, where it suits) drawn where
the painters read the arrival (`progressAt`); or a field of
`ChartAnimation` (constructor, `copyWith`, `toJson`, `fromJson`) with its
control in the Chain's Motion view (`ui/settings/element_panel.dart`,
`ui/motion/own_style.dart`).

**A chart field.** All in `model/elements/chart_element.dart`, in order:
the field with its comment, its default in the constructor, a `copyWith`
parameter, `_copy`'s parameter and body (copyWith's and `rebase`'s one
body), `props` (away from the default), `ChartElement.fromJson` through
`model/json_read.dart` with a limit where a received file could make it
huge, and `mapOwnColours` if it is a colour (saying whether it shows).
Where a step carries it, `asStep` and `showingStep`. Then its control
(the picked part's panel in `ui/data/charts_part_panels.dart`, the whole
chart's in `ui/data/charts_panel.dart`, or the element panel,
`ui/settings/chart_settings.dart`) and `fullChart`;
`test/canvas_chart_received_test.dart` fails if `copyWith` cannot change
it or the round trip loses it.

## Tables

A table (`TableElement`, `model/elements/table_element.dart`) is a grid of
strings that views a sheet (see Data) and is drawn from scratch on a
`ui.Canvas` every frame, like every element, so it exports at any size,
animates and turns the same way. The model is `table_element.dart`, the
gallery `model/table_presets.dart` and the Table tab's words
`model/table_design.dart`; the drawing is `render/table_painter.dart`, its
arrival a row or column at a time `paintTableInTurn`
(`render/scene_renderer_in_turn.dart`); the Table tab of the Data Studio is
`ui/data/table_*.dart` and `ui/data/data_table_design.dart`, and the
element's own panel `ui/settings/table_settings.dart`.

### What a table is made of

- **Its cells** (`rows`), as its view of its sheet (`sheet`, a `SheetLink`)
  shows them: in the view's order (`sortBy`, `thenBy`, a first column kept
  in place by `numbering`), header first where `headerRow` is on. A cell
  naming a picture (`TableElement.pictureCell`, `pictureIn`) draws it.
- **Its settings**, on `TableElement` itself: header row and column, the
  two type specs, fills and fades, stripes, grid, outline, padding (one
  figure or a side each), corners, column shares, the header's height,
  which headers are hidden, the arrival and its `TableTurn`, groups
  (`groupRows`), cards (`cards`, `picked`, `ribbon`), and `dataStyle`, the
  name of the data style last given (`model/data_styles.dart`).
- **How its columns are drawn** (`columnKinds`): words, or a
  `TableCellKind` (a small line, ticks, part-filled circles, up or down,
  repeats as one, shaded by size).
- **Its rules** (`TableRule`): which cells look different, and how. A rule
  reaches a column (a heading or a range), rows (a range), rows followed
  by what they say (`keys` in `keyColumn`) or by a number (`TableWhen`), and
  words in the cell (`match`, found as `TableMatch` says); its `look` is a
  `TableCellStyle`. A rule a design made says so (`fromDesign`).
- **What its sheet's colour rules make of each cell** (`sheetLooks`, a
  `SheetCellLook` a cell): made with its rows (`model/data_sync.dart`).

### What is saved, and what is worked out

`TableElement.props` writes the cells as its view showed them (so a file
opened without its sheet still draws), the settings, kinds and rules, and
the `sheet` link; `TableElement.fromJson` reads them through
`model/json_read.dart`. It writes thirteen settings even at their defaults
(header row, both specs, both fills, stripes and their fill, grid, its
width and colour, padding, corners, the header's height): the table's first
saved form wrote them all, and every reader there has been falls back to
the same defaults, so they stay only so a table saves as it always has. A
look leaves out every field at its default (`TableCellStyle.toJson`); a
rule's look is saved as "style", and the table's data style as "style" on
the table.

Never saved: `sheetLooks`, remade from the sheet; and the order, which is
the view's. On opening, every table is made again from its sheet
(`dataRefreshed`); an older file's own order (a table's "sort") moves onto
its view as it opens (`ownSortsIn`, `sortsAdopted`), and a table placed
from an element or scene preset, read without its canvas, has it put on
its view as the preset is built (`withOwnSort`, from `ElementPreset.build`
and `SavedPreset.buildScene`); `dataAdopted` keeps a view's order as it
gives the table its sheet.

### How it is drawn

`paintTable` draws a plain table in parts, each a function of its own over
one `_Frame` (the table as given, as drawn at its words' fit, and the rows
and columns drawn): `_paintFills` (the cells' fill, the header's, the
stripes, which stop at merged cells, and the header column's; a fade runs
across the whole table), `_paintBands` (each rule with no words to look
for, as one box round all it reaches), `_paintCells`, `_paintGrid` (each
line in pieces where a merged cell or a heading crosses it) and, outside
the clip, `_paintOutline`. A cell (`_paintCell`) is drawn by the first of
its ways that draws it: `_paintMerged` (a run of one value as one tall
cell), a heat column's shade (`_paintHeat`), only its sheet's colours in a
row too thin to write in (`_paintSheetLook`), its kind (`paintCellKind`),
`_paintPicture`, and last `_paintWords`: its rules' look and its sheet's
colours, then chips under the words (`_paintChips`), then a bar a line
where kept back (`_paintRedacted`), a slot a letter on a fixed pitch
(`_paintSlots`), styled runs where rules name words (`_paintRuns`), or the
words plain. A heading across the table is `_paintGroupRow`.

Where a row is too short or a word too wide for its column, the words, the
room round them and the looks' sizes shrink together (`_textFit`, never
below a quarter; `tableTextFit`), and the table is drawn as scaled by that
(`_laidOut`'s `drawn`), its lines and corners kept.

Cards (`_paintCards`) draw each column after the first as a card of its
own: the plain table's own cells, cut to the card and moved to it, the
picked card raised in the accent under its ribbon (`_paintRibbon`). Gaps
come out of the cards' widths, so a click finds the same cell as in the
plain table (`tableRowHeights` gives the first row the room over it).

Everything that depends only on the table and its size is kept with it,
by `keptBy` as a chart's is: which rules reach which columns and rows, its
group rows, merged runs and heat ranges (`_TableCells`); its column widths,
row heights, text fit and the table scaled to that fit (`_laidOut`); its
edges and its banded rules' boxes where it is drawn (`_edgesOf`); what the
rules make of each cell, the first time it is drawn; and a card table's
lowered table and layout. A changed table is a new element, so nothing
kept outlives it. Where a table's columns and rows fall
(`tableColumnWidths`, `tableRowHeights`) is the one calculation the stage's
parts, the Table tab's design view and an arrival in turn share.

- **A band of it can be drawn alone**: `paintTable`'s `band` is a stretch
  of rows or columns, and only the cells it crosses (and their neighbours,
  for a clip's part-pixel edge) are drawn. An arrival a row or a column at
  a time (`paintTableInTurn`, `TableTurn`) draws each band so, clipped to
  it, the rows past those drawn coming in as one; a card table draws each
  card's own column so.
- **It draws at most `maxDrawnCells` cells.** The rows past them keep
  their room, undrawn, and its panel says how many are drawn
  (`tableRowsDrawn`). A row under two pixels tall gets its colours only, no
  words or marks; a cell's text is cut to what its box could ever show
  before it is laid out (`_seen`).

### What a received table is bounded to

Its rows as a sheet's cells are read (`DataSheet.cellsFromJson`: at most
`DataSheet.maxCells`, a list or object in a cell reading as empty), its
lists to a sheet's columns or their own limits (rules, a rule's keys),
its lengths through `jsonLength`, its header's height to a
range about the panel's, its kinds to columns a sheet could have, and its
names through `jsonLabel`. `fullTable` (`test/support/table_samples.dart`)
sets every field away from its default, every look field in its rules,
for the round trip and the reading sweeps.

### One of each

So a table reads and draws a thing one way:

- **A cell is read** as a number by `tableNumber` (a real minus or a
  plus, a currency sign, thousands commas, a percent sign; finite only)
  and as yes or no by `tableYesNo`: heat, rise and fall, ticks, circles,
  sparks (`tableListParts`), a rule's number condition, the designs and
  the Table tab's words all go through them, and a view's sort reads a
  cell's words through it (`viewRows`). A sheet's own numbers are
  `cellNumber`'s (`model/tabular_text.dart`), which formulas and charts
  share.
- **A rule reaches a cell** by `TableRule.reaches` (its rows by
  `reachesRow`, its place and what the row says; its column by
  `matchesColumn`, a heading found by `TableElement.columnByName`). The
  painter keeps each rule's columns (`columnsOf`) and rows; the words
  layer asks the same questions.
- **Rules lay their looks over each other** by `TableCellStyle._over`,
  later over earlier, and a look types words by `TableCellStyle.on`: about
  the whole cell, its type, places and spacing; about a word, its colour,
  size and weight.
- **A header's cell** is `isHeaderCell` (the header row, `isHeaderRow`,
  or the header column): drawn, measured and fitted in `headerSpec`. The
  part a row is in is `TablePart.ofRow` (`model/table_design.dart`), and a
  rule's name in both panels is `ruleName` there.
- **A setting's range** is `TableRange`'s (`model/elements/table_element.dart`),
  read by the element panel and the Table tab alike; how columns are
  sized is a `ColumnSizing` (`columnSizing`, `sizingsOffered`,
  `withColumnSizing`), offered by both with the same words.
- **Ink on a fill** is `inkOn`, as a chart's is; the rise, draw, fall and
  heat colours a data style may replace are `tableRise`, `tableDraw`,
  `tableFall` and `tableHeat`, and the gold is `highlightColour`.

### The words layer and the gallery

The Table tab says what a table's rules do in words (`table_design.dart`):
what was clicked, as a `TablePart` (the table, its header, a column, a
row, a cell or a rule); what a rule reaches (`ruleCells`, `ruleReach`),
what to call it (`ruleName`, from its reach and look) and why it does
nothing (`ruleIdle`); its rules grouped as the tab lists them
(`ruleGroups`); and what a new rule could reach from a click
(`reachOptions`: `_shiftOptions` for rows picked with shift, else
`_cellOptions`, `_rowOptions` or `_columnOptions`), each a `ReachOption`
whose rule starts with `lookFor`'s look. A rule that follows rows by what
they say follows the column naming them (`keyColumnOf`).

The gallery (`tableKinds`, a `TableKind` each, `_leagueKind` and the
rest) holds each kind's designs (`TablePreset`). A design is a `_Design`:
every field a design sets, each at what a table has under no design until
the design says otherwise, laid over the table whole by `_laid` (through
`presetTable`), so the next design leaves nothing of the last. A design's
own rules are flagged (`TableRule.fromDesign`, saved as `"design": true`;
an older file's are known by the "Design: " their names began with), so
the next design replaces them and only them; the user's own rules, the
cells and the style's colours stay. A design reads the table's columns
through `TableShape` (numbers, yes and no, results, lists, changes, steps
of 0 to 4, the first row's name), never the names column (`keyColumnOf`),
and its `needs` says what the table lacks for it.

### Its tests

`test/canvas_table_pictures_test.dart` keeps, in the folder
`TABLE_PICTURES` names, every design on a league in one style (each
named by its kind and its place in it, so a design put in before others
renames their pictures), every kind over values each can and cannot read,
cards, each grid, each turn half arrived and `fullTable`.
`test/canvas_table_hostile_test.dart` draws the tables no one designs for
(see Tests) and `test/canvas_table_cost_test.dart` holds a table drawn
again to laying out no paragraph and working nothing out, and its heavy
cases to a budget. `test/canvas_element_reading_test.dart` holds
`fullTable` to writing every key a table, its rules and their looks read,
each setting away from a new table's, and to reading back as it was
written; `test/canvas_table_cells_test.dart` holds every look field to
being laid by a rule and every length to growing as the table is scaled;
`test/canvas_table_design_test.dart` builds and draws every design in
every style, holds a design over another to leaving nothing of the first,
no two designs to making the same table, every part of a look to being
put in words, and every setting of `fullTable` to being dressed by a style
and the canvas's colours or carried by them. `test/canvas_table_panel_test.dart`
is the table's settings in the sidebar, the Data Studio's Table tab is in
`canvas_table_design_test.dart` with every control of its panels pressed by
its `_sweeps`, and a view's sort and the old tables'
own orders are `test/canvas_table_sort_test.dart`.

### Recipes

**A look field** (what a rule may change about a cell). All in
`model/elements/table_element.dart` but the last three:
1. The field on `TableCellStyle` with its comment, its "leave it alone"
   default in the constructor.
2. `_over`: how it lays over an earlier rule's, and whether only a rule
   about the whole cell may set it (`test/canvas_table_cells_test.dart`,
   "a rule about the whole cell lays every field of its look", fails
   without it).
3. `copyWith`; `toJson` (only away from its default) and `fromJson`
   through `model/json_read.dart`, bounded; `mapColours` if it is a colour,
   `_scaledBy` if it is a length. Forgotten, they fail in turn: the
   scaling test in `canvas_table_cells_test.dart` ("scaled, every length
   ...", for a length's `copyWith` too), "the full table writes every key
   ..." and "reads back as it was written" in
   `canvas_element_reading_test.dart`, and the colour sweeps in
   `canvas_colour_map_test.dart` and `canvas_colour_coverage_test.dart`.
4. Where it is drawn: `on` (and `changesType`) if it types the words,
   else the painter's part that draws it (`_paintStyleBox`, `_slotsIn`,
   `_paintSlots`, `_paintWords`). Its picture is kept the next time the
   table pictures are drawn with it.
5. The words layer (`model/table_design.dart`): `_lookShows` if it shows
   on its own, `_lookWords` to name it. Forgotten, "every part of a look
   is put in words ..." (`canvas_table_design_test.dart`) fails, unless
   it is listed there as changing nothing alone.
6. Its control in the Table tab (`ui/data/table_style_panel.dart`) and in
   the element panel's rule editor (`_TableRuleBits`,
   `ui/settings/table_settings.dart`), and the first rule of `fullTable`
   set to it.

**A table field.** All in `model/elements/table_element.dart`, in order:
the field with its comment; its default in the constructor; a parameter of
`copyWith` (the one body, which `rebase` uses too); `props` (away from the
default); `TableElement.fromJson` through `model/json_read.dart` with a
limit where a received file could make it huge; `scaledBy` if it is a
length; `mapOwnColours` if it is a colour (saying whether it shows). Then
`_Design` and `_laid` (`model/table_presets.dart`) if a design sets it,
`tableInStyle` and `tableInColours` (`model/data_styles.dart`) if a style
dresses it; its control (`ui/settings/table_settings.dart` or
`ui/data/table_whole_panel.dart`); and `fullTable`. Forgotten:
`fullTable` or a `copyWith` body fails "the full table writes every key
..." (`canvas_element_reading_test.dart`), `props` the same test,
`fromJson` "reads back as it was written", `scaledBy` "scaled, every
length ..." (`canvas_table_cells_test.dart`), `mapOwnColours` the colour
sweeps; `_laid` fails only where the field was what set two designs apart
("no two designs ...", `canvas_table_design_test.dart`), and a new
setting fails "a style and the canvas's colours dress ..." (the same file)
until it is listed there as dressed or carried.

**A rule reach.** A field of `TableRule`: the constructor, `copyWith`,
`toJson` and `fromJson` (bounded; "the full table writes every key ..."
and the round trip fail without them), `readsRows` if it reads what a row
says, and its test in `reachesRow` or `matchesColumn` (and `columnsOf`,
which must pick the same columns); the painter keeps what it reaches
through those, so it needs nothing of its own. Then its words in
`ruleReach`, `ruleName` and `ruleGroups` (`model/table_design.dart`), an
offer in `reachOptions`' parts where a click could start one, its control
in the Table tab's What it reaches (`_styleReachSection` and `_whenPart`,
`ui/data/table_style_panel.dart`), and a rule of `fullTable` using it.

**A cell kind.** A value of `TableCellKind` (its label; its saved name
never changed afterwards), and its case in `paintCellKind`'s switch,
which has no default, so it does not compile until it has its painter: a
`_paint…` function in `render/table_painter.dart` that returns whether it
could read the cell (else the cell is written as words). A kind drawn with
its column rather than its cell (as merge and heat are) returns false
there and is drawn in `_paintCell`, its column-wide work kept in
`_TableCells`; `_textFit` leaves out every kind but heat. The Table tab
lists `TableCellKind.values`, and `canvas_table_pictures_test.dart` and
`canvas_table_hostile_test.dart` walk them, so it is in all three without
a list to grow; put it in `fullTable`'s kinds, and in a design through
`_drawn` and a `TableShape` test where one suits it.

**A preset.** A `TablePreset` in its kind's list (`_leagueKind` and the
rest, `model/table_presets.dart`): its name, what it says, what it suits
(`DesignUse`), and its design, a `_Design` from the table and its
`TableShape`, usually built from the helpers there (`_boldLast`, `_right`,
`_lit`, `_form`, `_top`, `_underHeader`, `_drawn`); `needs` where it wants
a column the kind does not. A new kind is a `TableKind` in `tableKinds`.
`canvas_table_design_test.dart` builds and draws it in every style and
fails if it makes what another design makes; its picture is kept the next
time the table pictures are drawn (put at the end of its kind, or the
pictures after it are renamed).

## The Data Studio and the data panels

A table and a chart each have two panels. The **element panel** (the
sidebar beside the canvas, `ui/settings/`) holds every setting in folds,
built from `panel_kit.dart` as every element's is. The **Data Studio**
(`ui/data/`, the whole page) gives the sheet, the table and the chart room:
its Sheet tab is a spreadsheet, and its Table and Charts tabs draw the
element large and click a part of it to say what the side panel is about.
A setting a person tunes while looking at the drawing goes in the Studio;
one that only says what the element is, in the element panel; some are in
both (see the recipes below).

### The files

`ui/data/`:

- `data_studio.dart`: the Studio itself: tools, name box and formula bar,
  the sheet tabs, the grid, the status bar, and the side panel for the
  element picked.
- `data_studio_side.dart`: the Studio kit, which every Studio side panel
  is built from (below).
- `data_grid.dart`: the Sheet tab's grid: only the cells in view painted,
  Calc's keys, copy and paste as tab-separated text.
- `data_sheet_find.dart`: the finder for many sheets, what uses each
  sheet (`sheetUses`), and the tabs' order.
- `data_reshape.dart`: "A new sheet from this one" (long, wide, grouped,
  joined) and, on a made sheet, where it comes from.
- `data_connect.dart`: Connect's four steps, the sheet's source card, and
  the one fetch both it and a Refresh go through (`_fetchInto`).
- `data_save_as.dart`: an element saved as SVG or PDF.
- `data_style_picker.dart`: the Style row, the element drawn in each style.
- `data_charts_design.dart`: the Charts tab: its state, what can be picked
  (`_ChartPick`), the preview and steps, and the stage's painter. Seven
  `part` files hold the rest as extensions of `ChartsDesignState`:
  - `charts_board.dart`: the left column (columns and charts) and the
    board of every view of the sheet;
  - `charts_slots_stage.dart`: the slots along the top and the stage;
  - `charts_gallery.dart`: the gallery of kinds and their designs;
  - `charts_checks.dart`: what makes the chart hard to read, each with a
    fix;
  - `charts_panel.dart`: the side panel, picked by what is picked, and the
    whole chart's panel;
  - `charts_part_panels.dart`: a panel for each part: title, description,
    key, plot, axes, a series, a mark, a highlight;
  - `charts_motion_panels.dart`: motion, the settings only some kinds
    have, and a note's panel.
- `data_table_design.dart`: the Table tab: its state, `_Geom` (where each
  row, column and tab is, searched by running edges) and the stage's
  painter. Six `part` files of `_TableDesignState`:
  - `table_stage.dart`: the stage and pointing at its parts;
  - `table_gallery.dart`: the gallery of table designs;
  - `table_panel.dart`: the side panel, a new style's panel, and the
    controls they share;
  - `table_whole_panel.dart`: the table as a whole: look, data, rows,
    columns;
  - `table_style_panel.dart`: a style: what it reaches, its look, its
    lines;
  - `table_part_panels.dart`: a header, a column, a row and a cell picked.
- `chart_data_editor.dart`, `table_data_editor.dart`: a chart's numbers
  and a table's cells in the element panel, as a grid or as text.
- `data_editor_shell.dart`: the frame round them: text or grid, the
  height dragged to, and the line to the Studio past `editorRowsMost`.

`ui/settings/`:

- `chart_settings.dart`: a chart's element panel (`_ChartBits`, a
  function per section).
- `table_settings.dart`: a table's element panel (`_TableBits`) and each
  rule's fold (`_TableRuleBits`).
- `data_source_settings.dart`: where a table's or chart's numbers come
  from: preset, columns, Refresh (`_Target` holding what differs between
  the two).
- `data_view_settings.dart`: the top of a Data element's panel (table or
  chart, which sheet, the way to the Studio) and its rows
  (`dataRowsGroup`: sort, filter, top).

### The Studio kit

Every Studio side panel is a `StudioSide`: a `StudioSideHeader` (what is
being changed, and the way back up), a strip of what is changed most, then
`studioSection`s that fold and say while shut what is set in them. Inside
a section: `studioGroup` and `studioRow` to lay out, `studioSeg` (a few
choices), `studioDrop` (many, its first `menuMost` offered and the rest
found by typing, `FindingMenu`), `studioStepper` (a number),
`studioText`/`StudioTextField` (words, kept while the panel rebuilds),
`StudioSwitchRow`, `StudioColourField`, `studioButtons`, and `StudioItem`
(a row naming a style, a highlight or a note). It is the canvas panel's
own kit inside `CanvasDense`, so the two panels look alike; use it for
anything in a Studio tab, and `panel_kit.dart` for the element panel.

A Studio control writes through the tab's `StudioWriter`: `set` is one
undo step, `live` merges a run of writes (a drag, typing) into one that
ends 400 ms after the last.

### What is picked

The Charts tab's stage draws the chart as the canvas does, and the
painter notes where it put each part (`chartPartsOf`); a click picks the
part noted there, writing over a mark and a mark over the plot (`_rank`). What is picked is a
`_ChartPick`, a sealed class: the whole chart, a part (title, key, plot,
labels), a series, one mark, a note or a highlight. Each has its panel's
key and its `up` (a mark's series, else the whole chart), which the
header's trail and Esc follow; `_panel` switches on it, so a new kind of
pick fails to compile until it has a panel. The Table tab does the same
with `TablePart` (`model/table_design.dart`) and `_Geom`.

### Its bounds

A received canvas can hold a thousand sheets of two million cells each
(see The Data Studio: work sized by the screen), so the Studio and the
panels are sized by what is shown:

- `DataSheet.maxSheets` (1,000) sheets in a canvas; more are left out on
  reading and counted.
- `menuMost` (200) choices in a menu before it asks for typing.
- `editorRowsMost` (200) rows in an element panel's data editor; the rest
  are edited in the Studio.
- The first 200 rows decide what a column holds, for the Charts tab
  (`_factRows`) and the reshape's guesses (`_guessRows`); a style's or a
  gallery card's thumbnail draws the first 200 categories (`_thumbRows`).

Each is a number past which a person would scroll or search anyway, and
under which the work stays a frame's worth.

### Recipes

**A Studio control.** In the panel for what it is about
(`charts_part_panels.dart` for a chart's part, `table_style_panel.dart`
for a style, and so on), in the section named for it, a kit control with
an id or a `ValueKey` that names it (`charts<Name>`, `table<Name>`), its
bounds from `ChartRange` or `TableRange`, writing through `_write.set`
(or `_write.live` while dragging). Say what it is set to in its section's
summary. Find it by its key in `canvas_studio_charts_test.dart` or
`canvas_table_design_test.dart`, and change it there.

**A panel control.** In `_ChartBits` or `_TableBits`, in the section's
function, a `panel_kit.dart` control with a `ValueKey`, its bounds from
`ChartRange` or `TableRange`, writing `write(e.copyWith(...))` between
`begin` and `commit` (or `now`, one undo step). Test it in
`canvas_chart_panel_test.dart` or `canvas_table_panel_test.dart`. The
panel keys (`PANEL_KEYS`, `canvas_panel_keys_test.dart`) change by that
key alone: keep them again and check that nothing else moved.

**One field set from two panels.** One field in the model and one range
for its bounds (`ChartRange` or `TableRange`, named for the field), used
by both controls; each writes the same `copyWith`, so neither can set what
the other cannot show. Test both, each in its own panel's test, and
change both labels together.

## The editor

`CanvasController` (`ui/canvas_controller.dart`) is the editing session. One
lives for the app's lifetime (`main.dart` provides it), so leaving the page
must stop anything it set running. It is a `ChangeNotifier`. Its behaviour is
in `extension` parts under `ui/controller/` (scenes, keyframes, mixer,
session, game, code runs and so on). A feature's own state sits at the end of
its part, in a small class the controller holds one of (`_VectorState` in
`vectors.dart`, `_PlaybackState` in `playback.dart`...); the class itself
keeps what several parts share, its statics and its overrides. A change goes
through `apply` or one of the helpers built on it (`replaceElement`,
`addElement`...), which records undo and notifies; the Character Studio's
Done (`closeStudio3d`) is one such change, so it is one step to undo like
any other.

A part holds one subject, and is named for it: `playback.dart` is the
player and nothing else; the zoom is with the rest of the view
(`view_settings.dart`), the mixer's layout has a part of its own
(`mixer_layout.dart`), the timeline's row folds and following the playhead
are with its lanes (`lanes.dart`), and what a button element does is
`button_actions.dart`, whose head is the one table of what each action does
in the editor and in a published book, and where the two differ. The
selection (on the canvas and the timeline's clips, wherever they are) is
`selection.dart`; a sprite or tile map painted on the canvas is
`paint_sessions.dart`; the 3D Character Studio opened and closed is
`studio3d.dart`; a picture's layers retimed (`retimeLayers`) is with the
pictures, and `vectors.dart` is drawings alone. What needs
nothing of the controller is a library beside the parts rather than a part,
handed what it reads and what to tell: `view_types.dart`;
`counter_clock.dart`, the counters' clock (a run's count, and a clock
kept going while shown), which the controller holds one of (`counters.dart`
is the controller's side of it: a game's counts);
`playhead_on.dart`, what the playhead is on (below); and `image_tools.dart`,
a picture's tools (see Pictures).
`test/canvas_layers_test.dart` holds those four to not importing the
controller.

**Playing.** Whether anything plays is the timer's (`playing`: `_playback`
is running). What plays is one value, `_playheadOn`, a sealed `PlayheadOn`
(`controller/playhead_on.dart`) whose cases each hold what that activity
needs: `OnTimeline`, the scene's own timeline, playing or stopped (a canvas
opens on one); `OnRun`, a frame of the run of every scene, which plays to
the run's end as the document has it then; `OnJoin`, a frame of a join's
transition watched, to its end, with the scene to go back to (a playhead
put by hand off the transition ends the watching where it was put); and
`OnSlots`, the clip slots alone on their own clock. The first three are
`Showing`, what the canvas shows; the slots play only while the timer runs,
always over the scene, as they start by ending a join watched or a frame of
the run held, and the scene shows on `pause`. A range a play stops at (a button's Play to
frame, a lesson, a sheet's bars) is the timer's, beside it in
`_PlaybackState.rangeEnd`, and `pause` lets go of it. A change, an undo or
a redo that shortens the run lets go of a frame of the run held past its
end. The questions asked of it are named once, in `playback.dart`:
`timelinePlaying` (the timer runs for anything but the slots alone: Play
shows as pressed), `canvasLive` (playing, or a game on its own timer: what
a slot's launch asks), `showingScene` (no frame of the run) and `_runHeld` (a frame of the run that stopping, or moving the
playhead by hand, lets go of). The scene is turned in one place,
`_turnScene` (`scenes.dart`), for a turn by hand, by every scene playing
and by a join going back; the sounds on the page follow it there, and each
caller holds the frame to the scene before it tells the timeline's media
and the mix where the playhead is. A new kind of playing is a new case: the
compiler then lists every `switch` over the value that has to say what it
does.

Two rules for whatever is added to it:

- **State about the open canvas is forgotten in `_forgetDocument`**
  (`controller/saving.dart`). The session outlives the canvas, so a field
  that names one of its elements, scenes, sheets or devices is met by the
  next canvas unless it is cleared there. `test/canvas_forget_document_test.dart`
  holds this: it reads the controller and its parts, collects every field
  that can change (each one not final, and each final collection,
  `ValueNotifier` or holder class, with the fields of each holder), and
  fails for any that `load`, `_forgetDocument`, a holder's own
  `forgetDocument` or one of the methods it names in `_lettingGo` does not
  assign, clear or make anew. A new field is therefore one of two things:
  the canvas's, and let go of there (a holder that is wholly the canvas's,
  such as `_InstrumentState`, is made anew, which covers any field added to
  it later); or the person's or the run's, a view setting, a tool, an
  engine or a cache keyed by what it holds, and named in the test's
  `_outlivesACanvas` with why. What is held live (keys, metronomes, a voice
  heard alone) is let go of in `_letGoOfLive`, which leaving the page calls
  too.
- **A job that waits writes only to the canvas it began on.** One that
  awaits something slow (a voice, a file, a render, a disk write) and then
  changes the document or the controller takes `_loads` as it starts and
  asks `_stillOn` before it writes; if another canvas has opened, it drops
  what it brought and leaves any busy mark alone (`_forgetDocument` has
  already cleared it). `runCode` (`controller/code_runs.dart`) is the
  pattern. A render written only onto something that still sounds the same
  (`renderParts`, a clip's warp) is keyed by what it holds and needs no
  guard.
- **Working out a new document is the model's job.** A function of the
  document (`castAdded`, `layoutsSynced`) lives in `model/`, where the quick
  model tests reach it, and the controller's part calls it and `apply`.
  `controller/cast.dart` is the pattern.

**Big widgets in parts.** A `State` class that outgrew one file keeps its
fields, lifecycle and `build` in its own file and puts its behaviour in
`part` files beside it, each an `extension` on the class: the stage, the
charts and table designers (`data/charts_*`, `data/table_*`), the mixer's
desk and device chain, the piano roll, the clip editor, the channels, the
Speech device (whose sections take one `_SpeechView` worked out per build). The
class overrides `setState` so its parts may call it, and keeps any method
used as a listener: an extension's tear-off is a new closure each time, so
`removeListener` would not find it.

**Collections by topic.** A file of many small widgets or functions keeps
what the rest is built round, and its topics are parts beside it, named
after it: `controls.dart` (controls_layout, _groups, _fields, _buttons,
_pickers), `settings/panel_kit.dart`, `settings/text_settings.dart`,
`sound/instrument_editor.dart`, the mixer (`canvas_mixer_*`,
`mixer_plugins_*`, `mixer_devices_*`), `render/scene_renderer.dart`,
`render/paint_util.dart`, `render/procedural/pitch.dart` and
`export/epub_layers.dart`. Code that imports the file still sees all of it.

**Listening.** Most widgets listen to the controller. Some things notify it
many times a second: the steps of a gesture (a drag, typing on the canvas:
`apply(transient: true)` between `beginInteraction` and `endInteraction`),
frames of play, and what moves by itself (a game's steps, a video's frames,
a live counter's ticks: `_notifyStep`). A widget that shows none of them
listens to `controller.chrome` instead, which passes over them all and hears
the notification at the gesture's end or when play stops: the settings band,
the page, the dock, the play bar. A widget that
shows only the playhead follows `playheadMoved` (the play bar's readout, the
timeline's ruler and line).

An element's settings panel goes one step further while a pointer is held
in a gesture (a drag on the canvas, a number scrubbed): the section the
pointer went down in is built as usual, and so, for a drag on the canvas,
is any section that `followsStage` (Layout); the rest keep what they built
(`PanelHold`, `ui/settings/panel_kit_hold.dart`). When the pointer lifts,
or anything happens that is not a gesture's step, the whole panel is built
again, so no control is left holding the element as it was.
`test/canvas_panel_hold_test.dart` holds this to a budget.
`test/canvas_rebuild_budget_test.dart` counts
what the whole editor builds for each, and fails when something goes back to
being rebuilt by them.

Widgets read the controller and call it; they do not change the document
themselves. Settings panels are built from `ui/settings/panel_kit.dart` and
`element_panel.dart` (`CanvasSection`, `elementPanel`, rows and steppers), so
every element's panel looks and behaves alike; `ui/settings/README.md` says
how a panel is laid out.

Drawing is cached where it is expensive: procedural backgrounds
(`ProceduralCache`), rasterised elements during a gesture (`RasterCache`) and
pictures (`CanvasImageStore`, `render/image_store.dart`); what a picture's
store and caches keep, and against what, is in Pictures.

What a generated background keeps between frames is in Backgrounds.

### Keys

Every key the Canvas page answers is a line of `canvasShortcuts` in
`ui/stage/stage_keys.dart`: its keys and modifiers, when it applies, what it
does in words, and the doing of it. Three handlers hand their keys to
`canvasKey`, each saying where the keyboard is: the canvas
(`canvas_stage.dart`), the play bar and timeline (`transportKey`,
`screen/play_bar.dart`), and a scope round the whole page
(`CanvasPageKeys`, `screen/page_keys.dart`), which hears what the others
leave and brings the keyboard back to the page when it is pressed.

- **`reach`** is how far out a line is heard: `canvas` only while the canvas
  has the keyboard, `transport` only while the play bar or timeline has it,
  `page` anywhere on the page. The canvas's and transport's lines come
  before the page's, so they have the first say. A key that does the same
  wherever the keyboard is (copy, cut, paste, undo, redo) is one `page`
  line, not one per handler, so that it is held and modified the same
  everywhere. Space, which plays or pauses, is two lines: a `transport`
  line that takes it with any modifier, as the play bar and timeline take
  the arrows (so Flutter does not spend them moving the focus between the
  bar's buttons), and a `page` line without Command for everywhere else.
- **`when`** is whether the line applies now, read from the controller. The
  first line that fits the key, the modifiers held, the reach and `when` is
  the one done; the rest are not tried. A key with several meanings
  (Escape, Delete, the arrows) is several lines, the most particular first,
  and a line whose `when` is `always` ends its key's run.
- **`held`** is what holding the key down does: `again` on each repeat (the
  arrows), `taken` once with the repeats swallowed (Space, so no focused
  button gets them), or `once` with the repeats left to whatever is further
  out.

To add a key, add a line where it belongs in that order;
`test/canvas_stage_keys_test.dart` fails if it can never be reached behind
an earlier line, or if a tool's letter is missing. A tool's letter is not
written in the table: it is the tool's own `key` (`ImageTool`, `StageTool`,
`VectorTool`), and the table makes a line for each.

Two things take the keyboard for themselves before the table: a field being
typed in, the text editor on the canvas among them
(`ui/stage/canvas_text_editor.dart`; see `isTypingInAField` in
`ui/controls.dart`), and a running game, which has every key
(`CanvasController.gameKey` in `ui/controller/game.dart`). While a gesture
is under way on the canvas (`gestureUnderWay`: a drag of the selection, a
stroke, a marquee) the canvas hands its keys to `gestureKey` instead, and no
line of the table is done, since each would act on a document the gesture
is still changing; a key a line would answer is taken, so the page does not
do it either. Escape alone acts: it cancels the gesture
(`_cancelGesture`), the document put back as the gesture found it
(`CanvasController.revertInteraction`) so its undo step closes on nothing,
and the rest of the press is not heard. Panels with
focus of their own (the piano roll, the curves, the Data Studio, the keys
strip and others) answer their own keys before the page's.

### Gestures on the stage

What the pointer is doing on the stage, from the press that begins it to
its release or cancel, is a `StageGesture` (`ui/stage/stage_gesture.dart`):
a sealed type, one case per kind of gesture, each holding what it needs
while it runs. The State holds one, `_gesture`; `_onPointerMove` hands each
move to it and `_onPointerUp` hands it the release or the cancel. Ending it
clears it and, when its `opensUndoStep` says it began an undo step, closes
that step after the gesture has done what it does on finishing, so nothing
is left set and no undo step is left open.

To add one, write a case in `stage_gesture.dart` holding the gesture's
state, and set `_gesture` to it in the press step that begins it (in
`stage_press.dart` or a tool's part), calling `beginInteraction` there if
it is a change. The compiler then asks for the rest: `opensUndoStep`,
`waitsToTravel` (whether it waits for the press to go the drag threshold,
so a click does not move what it lands on), `move`, `release` (told
whether the press travelled, and whether it ended as a click: it never
travelled and was let go within the click slop of where it began, so a
press that travels and comes back is not a click) and `cancel` (the
system took the pointer: nothing it does on finishing is done). These five have no defaults on purpose: every
kind states them, even as `{}` or `false`, so a new one cannot forget to
say whether it opens an undo step, waits to travel, or does anything on
release or cancel. A
case's methods are short: they call the State's methods that do the work,
with what the gesture holds. What only a gesture shows (the box's snap
mark, a retouching stroke) is held on the case and read from `_gesture` by
`_stagePainter`, so nothing is left to tidy away. Ending a gesture rebuilds
the stage, so its cursor and those marks go with it. `endsRelease`, false unless a case says
otherwise, skips the rest of `_onPointerUp`, which is all for the kinds
still on `_DragMode`. `cursor`, null
unless a case says otherwise, is the pointer's look while it runs, shown
over the tools' own. `takesAll`, false unless a
case says otherwise, hands it every move and the release at the very top
of the two handlers, before anything of the stage's own (the hover, the
brush ring, the resets): for a press that is not on the page as it is
drawn, the held marker's note over it or a live preview. A press that
turns out partway to be something else hands its gesture over with
`_handOver`, which keeps the undo step open for the one that takes over: a
chart key's entry held long enough becomes a drag of the key.

The selection's box moved, resized, slanted or turned is four cases of one
sealed `_BoxDrag`, sharing where the selection was when it was pressed
(`_BoxStart`, from `_beginTransform`). A press on a selected element's
controls (a button, a video's or speaker's controls, a sheet, a counter's
button, a chart's key, an instrument's key, a Code panel's code, a copy)
begins a move that carries a `PendingClick` (`stage_pending_click.dart`),
made on release if the press ends as a click and dropped otherwise; a case
says what makes it, what it does, and what it lets go of when the press
travels or ends without it. To add a control that clicks on release and
moves on a drag, write a case there and hand it to the `_BoxMove` its press
step begins. A gesture that carries clicks (the box moved, a chart's placed
label, a counter's loose piece) takes `_CarriesClicks`, which settles them
in turn as it ends. Within one press, a click armed by an earlier step for
the move a later one begins rides on the press's own value (`_Press.click`),
as a Code panel's code does on its copies dragged (`_CopiesDrag`).

An element's own controls are cases beside their subject: a synth module's
key held, knob turned, screen dragged and cable carried in
`stage_synth_controls.dart`; a Code panel's playbar scrubbed, divider
dragged and tab carried, and a press left to a live preview, in
`stage_code_controls.dart`; a counter's loose piece in
`stage_element_controls.dart`; a text's picture piece moved, sized or
turned by its own box in `stage_text_pieces.dart` (three cases of one sealed
`_PieceDrag`, sharing the piece and its middle as the press found them); a
Layout's cut moved, tilted or widened, a Grid line moved, and a picked Free
cell moved, sized or turned in `stage_layouts.dart` (seven cases of one
sealed `_LayoutDrag`, sharing the layout and the press as it found them,
each step changing the layout as the document has it then, so a cell taken
out with Delete partway stays out); a
team's player in `stage_team_players.dart`; the marking stroke in
`stage_marks.dart`; a 3D stage's camera orbited
or panned, parallax scenery panned and the gizmo dragged in
`stage_3d_view.dart`; and a drawing's tools' drags (its points, the box
that picks them, the corner, thickness and knife tools, its shapes moved,
sized or drawn, its brushes, pen and pencil, and a bone taken) in
`stage_vector_gestures.dart`: see Where its code is, under Drawings
(Vector). A chart's label, a table's column rule, the held
marker's note, a reused element's copies moved, sized or turned, and a
sprite or tile map painted are in `stage_gesture.dart`.

Not every kind is a case yet. The rest still run through the State's
`_DragMode _mode` and the fields read under it: begun in their press steps,
stepped in the `switch` in `stage_drag.dart`, and ended by the branches
and the hand-kept lists of modes in `stage_release.dart`, which close
their undo steps. These are the picture tools and warp, in their own
parts. So both
exist for now: a press sets one or the other, never both. A press that
opens a Run panel's preview live is neither: `_liveTapPending` replays its
tap into the app on release.

### Snapping

One `Snapper` (`model/canvas_snap.dart`) is what a drag lands on: the
page's edges and middle, the grid while it is shown (its lines from
`gridLines`, which the painter draws, so a grid too fine to draw is not
snapped to), the shown guides, and, with Other elements on, the sides and
middles of what is not dragged. Which parts of the dragged thing may land
are `SnapTo`'s switches in `CanvasGuides` (`model/canvas_guides.dart`):
edges (and so corners), centres, and whether other elements count. A
gesture that snaps makes its `Snapper` once, at the press: the box drags
hold it on `_BoxStart` (`_beginTransform`, with the other elements' boxes
from `_otherBounds`), and `_GuideDrag` holds one that leaves the dragged
guide out. Each step asks it with the reach from `_snapReach`
(`stage_drag.dart`), the one place the screen-pixel `snapWithin` is turned
into document units and Alt is read: null while Alt is held, which frees
the drag. It answers with the nudge to add and the lines caught
(`SnapLines`), which `_BoxDrag` holds as the mark `_stagePainter` draws.

What snaps: a move of the selection's box, by the box it is seen in
(each element by the upright box round it as drawn on the frame, and the
others' the same: see `StageHitTest.reaches`); a
resize, by the dragged edge alone, upright boxes only; a guide dragged; a
single line's end, to level, upright and diagonal (`snapLineAngle`); and on
a 3D stage, with Snap on a 3D stage, an element moved across the floor
(`movedTo`, told `free` while Alt is held) and the gizmo's moves and
turns. Alt frees every one of them. Nothing else snaps: slanting, turning
(Shift steps it, see `steppedTurn`), copies, path points, chart labels,
table columns, anchors, Layout cells and cuts, picture layers, text
pieces, the marker's note and keyboard nudges land where they are put. A
drawing's handles turn in steps under a switch of their own
(`vectorHandleSnap`), apart from all this.

To add something to snap to: its lines go in `Snapper._allLines` (or
`_addTheirs`, for something read from the other elements' boxes), from
what the constructor is given; anything the stage must hand it is a new
argument to `Snapper(...)` at its two calls, `_beginTransform` and
`_guideSnapper`. A switch for it is a field on `SnapTo` with its
`copyWith`, `toJson` (written only when it differs from the default) and
`fromJson`, and a value in `SnapTarget`, which the guides panel and the
settings bar's snap menu both list, so neither needs touching.
`test/canvas_snapping_test.dart` drags on a real stage; the arithmetic is
tested in `test/canvas_guides_test.dart` and `test/canvas_align_test.dart`.

### Adding a mark to the stage

`StagePainter` (`ui/stage/canvas_stage_painter.dart`) draws from one record,
`StageInputs`, of nine values, each a record of its own in
`stage_painter_inputs.dart`: the transform (`StageTransform`), the page
shown and how it plays (`StageShown`), what is live (`StageLive`), the
selection's marks, the marks on elements, the tool's marks, the retouching
brush, the guides with the snap lines and rulers, and the text being typed
into. `_stagePainter` in `canvas_stage.dart` makes it from one short
builder per value, written after it (`_shownOnStage`, `_liveOnStage`,
`_selectionMarks`, `_elementMarks`, `_toolMarks`, `_markBrushInputs`,
`_guideMarks`). `shouldRepaint` compares the whole record, so nothing in it
can be left out of the comparison.

To add a mark:

1. Give it a field, with its doc comment, in the value whose subject it is:
   set by the same part of the stage and read by the same part of the
   paint. A record compares field by field, so it is compared with nothing
   more written. A list or set goes in as an `EqualList` or `EqualSet`,
   compared by what it holds. What cannot be compared (a closure, a list
   grown in place) goes in as a `NotCompared`, beside a tick, revision or
   length that changes whenever its answers do, said in the doc. A class
   without equality of its own is compared by identity, which repaints at
   every build that makes it afresh: say so in its doc, as
   `StageToolMarks.layers` does, or make it a record.
2. Set it in that value's builder. The compiler asks for it there and in
   `make` in `test/canvas_stage_painter_inputs_test.dart`, which gives every
   field through `pick`: give the new one through `pick` too, so the test
   changes it alone and expects the stage to repaint.
3. Draw it in a function of its subject's library, given the canvas and
   the values it reads, as the functions there are (`paintGuideMarks(canvas,
   guides, docSize, scale, origin)`): `stage_paint_page.dart` for the page
   and what is drawn with it, `stage_paint_selection.dart` for the
   selection, `stage_paint_elements.dart` for a mark on elements,
   `stage_paint_tools.dart` for a tool's marks, `stage_paint_marks.dart`
   for the marking brush, `stage_paint_guides.dart` for the grid, guides
   and snap lines. Draw its handles, knobs, dashes and outlines with the
   pieces in `stage_paint_kit.dart`. Call it from the painter
   (`canvas_stage_painter.dart`) where it should stack: `_paint` for the page,
   `_paintMarks` for what goes over it, `_paintHelpers` for what shows only
   with helpers on. `test/canvas_stage_pictures_test.dart` keeps a picture
   of the stage in each state that reaches the paint; give it a state for
   the new mark, and run it before and after moving any painting code.
4. If it can be pressed, its hit test uses the geometry it is drawn with:
   the sizes and places go in `stage_geometry.dart`, called by both the
   painter and the press, as `stageHandleAt` is for the selection's
   handles, `tableColumnGrips` for a table's column rules and
   `shapeTurnKnob` for a shape's turn knob.

## Preferences

`CanvasPreferences` (`canvas_preferences.dart`) is what is remembered about
the app on this machine, as against what is saved in a canvas: whether the
feature is on, the canvas last open, how the panels were left, and the
rulers along the stage (`CanvasRulers`, in `model/canvas_rulers.dart`: which
edges, and whether they show), and how the mixer and the Slots panel are laid
out (`MixerLayout`, in `model/mixer_layout.dart`: the bands, the returns, the
cue columns, the slots' size, the rail, each limit on them held by the value
itself). The rulers and the mixer's layout are the person's, so a canvas sent
to somebody does not change them for them, while which mixer strips are
narrow is the canvas's own view; the grid, the guides and the
snap switches are the canvas's, saved in its `CanvasGuides`. What the
controller holds of these (the frame, the rulers, the cues, the mixer, the
play bar's snapping, scrubbing and place, the panels) is handed to it as
the page opens and written back as it changes, in one list in
`ui/screen/kept_view.dart`. A data editor's text or grid (by kind) and
each element's height in it are one value, `DataEditorKept` by kind
(`dataEditor`, `setDataEditor`), its heights kept only for the elements of
the canvas open (`keepDataEditorsOf`, as `kept_view.dart` writes); the
editors' keys from before it are read into it once, and left as they were.
To add one, declare a `_Saved` value in `canvas_preferences.dart`, give it
a getter and a setter, and add it to `_saved`; one the controller holds is
also handed over and written back in `kept_view.dart`. `test/canvas_preferences_test.dart` holds each key and the form it
is stored in, since changing either loses what somebody had set.

## On disk

Everything lives under the library root (`CanvasStorage`), the user's Canvas
folder:

- **Documents**: `CanvasStorage`, one level of folders. Names go through
  `sanitizeName`.
- **Pictures**: `CanvasAssets`, stored under ids made from their contents
  (`idMatches` checks a received one).
- **Media**: `CanvasMedia`, for sound, video, vectors and 3D models, each kind
  in its own folder with a size limit.
- **The Assets library**: `CanvasLibrary`, `assets.json` beside the canvases.
  What is added there stays until removed there. `CanvasLibrary.tidy`, run
  after saves, deletes stored files that no saved canvas, open canvas or
  library asset uses, and never one newer than `sweepGrace`.
- **Presets**: the preset stores under `storage/`.

Writes are made whole or not at all (a `.part` file renamed into place, or
`writeWhole`), so a crash leaves the old file as it was.

**The Writing library is not the Canvas's.** A text or a Speech device reads
its words from a Writing document, and a canvas can be published into the
library as a picture to embed; both go through `WritingLibrary`
(`storage/writing_library.dart`): list the documents, read one, publish a
picture, remove one. The app hands the Canvas one at start
(`WritingLibrary.use` in `main.dart`, with `PostStorageLibrary` in
`lib/models/canvas_writing_library.dart`, which knows the library's storage);
with none handed, as in a test that hands none, nothing is read and the
picker says there is no library. `test/plugin_system_layering_test.dart`
fails on a Canvas file that reaches into the library's storage itself.

## Sound and code

- **Sound.** `AudioEngine` (`media/audio_engine.dart`) is the output stream,
  SoLoud underneath. Mixing, effects and automation are Dart (`media/mix/`),
  and the same graph renders an export. Speech engines (Kokoro, Qwen,
  ElevenLabs, espeak) are under `media/`.
- **Code runs** (`media/code_run_host.dart`, `media/code_dart_runner.dart`):
  - web pages run in a hidden browser;
  - Python (Pyodide) and Go (Yaegi, built by `tools/yaegi_wasm`) run from a
    loopback server;
  - Dart runs on an isolate;
  - Flutter apps are built with flutter_eval (a patched copy in
    `third_party/`, see `PATCHES.md`).

## Sharing

A canvas is sent as a **bundle** (`export/canvas_bundle.dart`): a zip of
`canvas.json` and the pictures and media it uses, stored, not compressed.
`packCanvas` writes one; `unpackCanvasFile` reads one on an isolate it kills
after `unpackLimit`. A plain `.bcanvas` of JSON is read too.

## Security

Treat every received canvas, and every file a canvas names, as written by
somebody hostile. The rules below and where they are kept:

- **Reading a document is bounded.** See "Saved form" above.
- **Bundles.** Each entry is inflated against a byte budget (`_contentOf`),
  never trusting the sizes the zip claims. Only the last segment of an
  entry's name is used, and ids are checked before they become paths.
  `_received` drops what a received canvas must not bring: links to the
  reader's own text documents, and its Run panels' DartPad switch.
- **The network.**
  - Every fetch goes through `canvasGet` and `readCapped`
    (`storage/canvas_network.dart`): https only, headers only to the host
    they are for, size and time limits.
  - Nothing is fetched while the fetching switch is off, and nothing while a
    proxy is set, since the fetch would not go through it.
  - A data source's host is asked about before the first fetch from it
    (`dataHosts`): by the interface, before it reads, in `_confirmSource`
    (from `_refreshSheet`, which every refresh of a sheet goes through;
    Connect asks only about the sheet's own arrived path, a path or host
    typed or picked there being the user's own, `_mayRead`); `loadJson` itself does not ask, as it
    does check `dataFiles`. The pictures a response names come from
    whatever hosts it names, unasked, at most 200 a refresh
    (`collectPictures`).
  - A spreadsheet file (XLSX, ODS) is unpacked against a byte budget, as a
    bundle is (`readSheets`).
- **Local files.**
  - A data source reads only a file picked here or agreed to when asked
    (`dataFiles`, checked in `loadJson` itself; both are a `SavedSet`).
  - A map's, tileset's or sprite sheet's notes name only files near them
    (`nearFile`, `storage/tiled_maps.dart`).
  - Store ids match strict patterns before becoming paths.
- **Other programs.** ffmpeg reads stored media through `ffmpegInput`
  (`-protocol_whitelist file`). No shell is used anywhere, and no argument
  comes from a document unchecked.
- **Links.** Opened only through `webLink` (http, https and mailto), after
  asking.
- **Code.**
  - Nothing runs that was not asked for with Run on this machine: a received
    Run panel's live preview opens only once it has been run here.
  - Pages are `sealed` (`model/code_runners.dart`): a Content-Security-Policy
    first, with no network but the loopback run server. Browsers use
    `sealedSettings` and `stayOnPage`.
  - A Flutter app's calls stop after `flutterOpLimit` steps (the patched
    dart_eval's `Runtime.opLimit`).
  - A Dart run stops after `runLimit`, or past `dartMemoryLimit` more memory.
  - Output is capped (`maxCodeLogs`, `_maxCodeLogLength`).
  - A task card's own patterns are counted on a killable isolate
    (`PatternCounts`), never in a painter.

## Tests

- **Where they are.** `test/*_test.dart`. Shared helpers are in
  `test/support/`.
- **A widget under test** goes inside `canvasApp` / `pumpCanvasApp`
  (`test/support/canvas_app.dart`): the theme, snack bar and Canvas
  preferences every screen has, a MaterialApp and a Scaffold.
  - Set the screen with `setTestScreen` and the text size with
    `setTestTextScale`.
  - Wait for real I/O with `pumpUntil`, not a fixed count of pumps.
- **Disk.** A test that touches disk points `CanvasStorage.rootOverride` at a
  temporary folder, and deletes it with `deleteTempDir`.
- **Sound.** Audio uses `FakeEngine` (`test/support/canvas_audio_fake.dart`).
- **The whole suite** runs as bundles: `sh test_bundles/run.sh`.
  - `test_bundles/generate.dart` shares the files into 16 bundles by how long
    each took (`timings.json`). Run it after adding or removing a test file;
    `test_bundles_cover_test.dart` fails until you do.
  - Files that change the process for good (fonts registered, a decoder
    loaded) are listed in `generate.dart` to run alone.
  - Each file in a bundle starts from `betweenFiles` (`test_bundles/reset.dart`).
    Anything a file can leave behind for the next belongs there.
- **While working**, `sh test_bundles/quick.sh` runs the model tests alone
  (every file with no widget test, one compile) in about half a minute.
  The whole suite is still the check before committing.
- **Text sizes.** Panels are checked across text sizes (0.65× to 1.5×; the
  author runs a larger one than the default), so a layout that only fits at
  one size fails a test. `sweepSizes` (`test/support/canvas_app.dart`) lays
  one pumped tree out at each size in turn, far cheaper than a test for
  each.
- **What a panel shows.** `canvas_panel_keys_test.dart` keeps every key and
  every piece of text each kind's settings show, every section open, in the
  folder `PANEL_KEYS` names, and compares with what is kept there; unset,
  each state is only built. `canvas_stroke_panel_keys_test.dart` keeps a
  shape's, a line's and a path's states beyond the samples in the same
  folder. A text's states are `canvas_text_panel_keys_test.dart`'s
  (`TEXT_PANEL`).
- **A picture's panel.** `test/support/image_sections_sweep.dart` presses
  every control of every section of `fullPicture`, with each kind of layer
  picked and each tool in hand, once, and checks it writes where its row in
  the table says (the look, the layer, the mask, the element, or only what
  is in hand), as one undo step. A control added to a picture's section
  fails it until it has a row. It runs a few kinds of layer to a file:
  `canvas_image_sweep_base_test.dart`, `canvas_image_sweep_picture_test.dart`,
  `canvas_image_sweep_layers_test.dart` (fill, texture, paint) and
  `canvas_image_sweep_adjustments_test.dart`.
  `canvas_picture_panel_keys_test.dart` keeps what the same states show, in
  the same folder as `canvas_panel_keys_test.dart`; unset, it builds
  nothing, the sweep putting up the same states.
- **A drawing's panel.** `test/support/vector_sections_sweep.dart` does the
  same for `fullDrawing`, a drawing with every part of one in use: each tool
  in hand, nothing in hand, a shape picked, the words picked, and the
  bones' three jobs. Its table says where each control writes (the drawing,
  only what is in hand, or nothing, being off or held), and a state lists
  what it shows beside the state it grows from, so a control added to the
  quick strip, the layers, the content or the crop fails it until it has a
  row. It runs a few groups of states to a file:
  `canvas_vector_sweep_points_test.dart`, `canvas_vector_sweep_shapes_test.dart`,
  `canvas_vector_sweep_tools_test.dart` and `canvas_vector_sweep_text_test.dart`
  (also nothing in hand, and the bones). `canvas_vector_panel_keys_test.dart`
  keeps what the same states show (`vectorPanelStates`), in the same folder
  as `canvas_panel_keys_test.dart`. Both find and press controls through
  `test/support/panel_controls.dart`.
- **The Data Studio's panels.** `pumpDataStudio` (`test/support/data_studio.dart`)
  opens the Studio on a sheet or a view, at a tab, a screen size and a text
  size. `sweepPanel` (`test/support/studio_sweep.dart`) presses every
  control under one of the Studio's side panels once, undoing each change,
  and names a control that changes neither the document nor what the panel
  shows, or throws; a control that takes the panel away needs a way back
  given, or the sweep fails. `canvas_studio_charts_test.dart` sweeps the
  Charts tab's panels and `canvas_table_design_test.dart` the Table tab's;
  `canvas_data_studio_test.dart` presses the sheet's own tools as well as
  the grid. `canvas_chart_panel_test.dart` is a chart's element panel
  controls the other chart tests leave alone, and each series' own drawing
  settings. `canvas_data_hostile_test.dart` times the
  Studio and the data panels on the most a received canvas may hold, and
  `canvas_data_cost_test.dart` counts what they build for data larger than
  the screen.
- **A background's panel and pictures**: see Backgrounds.
- **A chart's pictures, and the hostile numbers every way is drawn from**:
  see Charts.
- **A table's pictures and hostile tables.** `fullTable`
  (`test/support/table_samples.dart`) is a table with every field away from
  its default. `canvas_table_pictures_test.dart` keeps, in the folder
  `TABLE_PICTURES` names, every design in `tableKinds` on a league in one
  data style, every way of drawing a cell (`TableCellKind`) over values
  each can and cannot read, cards, each `TableGrid`, each `TableTurn` half
  arrived, and `fullTable`; unset, it only checks each has a name of its
  own. `canvas_table_hostile_test.dart` draws ten thousand rows, a 2 MB
  cell, numbers past a double's range, ten thousand rules, cards and each
  turn at ten thousand rows, each inside a budget. Painter tests that need
  a picture store use `HeldPictures` (`test/support/held_pictures.dart`).

## Writing the code

- **Never hand a torn-off extension method to something that compares it.**
  A method of an `extension` torn off (`_gameKey` passed without calling
  it) is a new closure every time, never equal to the last. So
  `removeListener(_x)`, `removeHandler(_x)` and `if (hook == _x)` silently
  fail when `_x` lives in one of the controller's or a widget's parts. Make
  the closure once, in a field of the class (`late final _gameKeyHook =
  _gameKey;`), and hand that out and compare against it. Listeners on a
  `State` stay methods of the class itself.

- **Comments say what and why**, never who asked or when: that is in the
  commit history, and in a comment it goes stale. Keep the comments that say
  why something must be so (the security notes, "off the UI isolate because...").
  They are the most valuable lines in the plugin.
- **New code belongs in its layer.** A widget in `render/` or `export/`, or a
  widget import in `model/`, is a wrong turn.
- **Run the analyser** (`flutter analyze lib/plugin_system/canvas test`) and
  the whole suite before committing.
