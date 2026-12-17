import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/video_element.dart';
import 'package:bruig/plugin_system/canvas/model/media_clip.dart';
import 'package:bruig/plugin_system/canvas/render/video_painter.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/picking/image_picking.dart';
import 'package:bruig/plugin_system/canvas/ui/picking/media_picking.dart';
import 'package:bruig/plugin_system/canvas/ui/picking/recent_pictures.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/image_settings.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/media_timeline_settings.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/element_sections.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/box_group.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/placement_settings.dart';
import 'package:flutter/material.dart';
import 'package:bruig/plugin_system/canvas/ui/settings/panel_parts.dart'
    show panelRow, cell, CanvasQuickStrip, SettingsWrite;
import 'package:bruig/plugin_system/canvas/ui/settings/element_panel.dart';

// video_settings.dart is a Video element's settings, in the order one is set
// up: source, playback, the reader's controls, green screen, then the look.
// The look is the image element's own groups (see pictureLookGroups), so a
// video and a photograph are cut, cropped and graded by the same controls.

List<Widget> videoSettings(
  BuildContext context,
  CanvasController controller,
  VideoElement e,
  SettingsWrite write,
  VoidCallback begin,
  VoidCallback commit, {
  /// background is a backdrop's video: a file, not a link, with nothing on
  /// it to press and no box of its own.
  bool background = false,

  /// panel lays the sections out as every rebuilt element's are; see
  /// videoPanel.
  bool panel = false,
}) {
  var across = controller.document.editingMaster ||
      (background && controller.document.sharedBackdrop);
  void now(VideoElement next) {
    begin();
    write(next);
    commit();
  }

  var clip = e.clip;
  void clipNow(MediaClip next) => now(e.copyWith(clip: next));
  var list = clip.playlist;
  var show = controller.videoShow(e);
  var word = controller.document.kind;

  Future<void> add() async {
    var source = await pickCanvasVideo(context, controller);
    if (source == null) return;
    var current = controller.document.elementById(e.id);
    if (current is! VideoElement) return;
    var next = current.copyWith(
        link: "",
        clip: current.clip
            .copyWith(playlist: [...current.clip.playlist, source]));
    // The first file gives the box its shape, as a photograph does, rather
    // than being cropped or letterboxed into the box there was.
    if (current.clip.playlist.isEmpty &&
        source.width > 0 &&
        source.height > 0) {
      var inner = current.look.box.inner(current.bounds);
      var extra = current.height - inner.height;
      next = next.withBase(
              height: inner.width * source.height / source.width + extra)
          as VideoElement;
    }
    now(next);
  }

  void setSource(int i, MediaSource next) {
    var sources = [...list];
    sources[i] = next;
    write(e.copyWith(clip: clip.copyWith(playlist: sources)));
  }

  void move(int i, int by) {
    var j = i + by;
    if (j < 0 || j >= list.length) return;
    var sources = [...list];
    sources.insert(j, sources.removeAt(i));
    clipNow(clip.copyWith(playlist: sources));
  }

  // The look is the video's own picture. A crop trims the video's box with
  // it, so what is left stays where it was.
  void writeLook(PictureLook next) =>
      write(e.copyWith(look: e.look.withBaseLook(next)));

  var blendGroup = CanvasControlGroup(
      key: const ValueKey("videoBlendGroup"),
      label: "Blend",
      hideCaption: true,
      rule: false,
      children: [
        CanvasDropdown<LayerBlend>(
          key: const ValueKey("videoBlend"),
          label: "Laid on as",
          value: e.blend,
          width: 110,
          options: [for (var b in LayerBlend.values) (b, b.label)],
          onChanged: (v) => now(e.copyWith(blend: v)),
        ),
      ]);
  var videoGroup = CanvasControlGroup(
    label: "Video",
    hideCaption: true,
    rule: false,
    children: [
      CanvasIconButton(
        key: const ValueKey("videoAdd"),
        icon: Icons.video_library_outlined,
        tooltip: list.isEmpty ? "Add a video file" : "Add another file",
        onPressed: add,
      ),
      if (!e.isLink && !clip.isEmpty) ...[
        CanvasIconButton(
          key: const ValueKey("videoPlay"),
          icon: show.playing ? Icons.pause : Icons.play_arrow,
          tooltip: show.playing ? "Pause" : "Play",
          onPressed: () => controller.pressVideo(e, VideoPart.playPause),
        ),
        CanvasIconButton(
          icon: Icons.stop,
          tooltip: "Stop, and back to the poster",
          onPressed: () => controller.video.stop(e.id),
        ),
      ],
      if (!background)
        CanvasTextField(
          key: const ValueKey("videoLink"),
          label: "Or a link",
          value: e.link,
          hint: "https://youtube.com/…",
          width: 180,
          onChanged: (v) => write(e.copyWith(link: v.trim())),
          onCommit: commit,
        ),
      if (e.isLink) ...[
        CanvasNumberField(
          label: "Opens at",
          value: e.linkStart,
          min: 0,
          max: 36000,
          width: 62,
          onChanged: (v) => write(e.copyWith(linkStart: v)),
          onCommit: commit,
        ),
        const CanvasLineBreak(),
        CanvasIconButton(
          icon: Icons.add_photo_alternate_outlined,
          tooltip: "Choose a picture to show for it",
          onPressed: () async {
            var id = await pickCanvasImage(context);
            if (id != null) {
              now(e.copyWith(look: e.look.copyWith(assetId: id)));
            }
          },
        ),
        CanvasIconButton(
          icon: Icons.photo_library_outlined,
          tooltip: "Use a picture you have already added",
          onPressed: () async {
            var id = await showRecentPictures(context);
            if (id != null) {
              now(e.copyWith(look: e.look.copyWith(assetId: id)));
            }
          },
        ),
        CanvasHint(
            "A ${VideoHost.of(e.link).label} link shows a picture and opens "
            "the video when pressed, after asking. It is somebody else's "
            "video, so it cannot be keyed, trimmed or put into an export -- "
            "add the file for that."),
      ],
      if (!e.isLink && list.isEmpty)
        const CanvasHint(
            "Add a video file (ffmpeg reads it), or paste a link to a video "
            "on YouTube, Vimeo or anywhere else."),
      if (!e.isLink)
        for (var (i, source) in list.indexed) ...[
          const CanvasLineBreak(),
          CanvasChip(
            label: source.name.isEmpty ? "Video ${i + 1}" : source.name,
            onRemove: () =>
                clipNow(clip.copyWith(playlist: [...list]..removeAt(i))),
          ),
          CanvasNumberField(
            key: ValueKey("videoStart$i"),
            label: "Start",
            value: source.start,
            min: 0,
            max: source.length > 0 ? source.length : 36000,
            decimals: 1,
            width: 58,
            onChanged: (v) => setSource(i, source.copyWith(start: v)),
            onCommit: commit,
          ),
          CanvasNumberField(
            key: ValueKey("videoEnd$i"),
            label: "End",
            value: source.end > 0 ? source.end : source.length,
            min: 0,
            max: source.length > 0 ? source.length : 36000,
            decimals: 1,
            width: 58,
            onChanged: (v) => setSource(
                i,
                source.copyWith(
                    end: source.length > 0 && v >= source.length ? 0 : v)),
            onCommit: commit,
          ),
          if (list.length > 1) ...[
            CanvasIconButton(
              icon: Icons.arrow_upward,
              tooltip: "Play earlier",
              onPressed: i == 0 ? null : () => move(i, -1),
            ),
            CanvasIconButton(
              icon: Icons.arrow_downward,
              tooltip: "Play later",
              onPressed: i == list.length - 1 ? null : () => move(i, 1),
            ),
          ],
        ],
    ],
  );
  var playbackGroup = CanvasMoreGroup(
    label: "Playback",
    remember: "videoPlaybackMore",
    rule: false,
    tooltip: "Fades, and where it starts",
    row: [
      // In percent, as every volume is.
      CanvasNumberField(
        key: const ValueKey("videoVolume"),
        label: "Volume",
        value: clip.volume.clamp(0.0, 1.0) * 100,
        min: 0,
        max: 100,
        decimals: 0,
        suffix: "%",
        width: 72,
        onChanged: (v) =>
            write(e.copyWith(clip: clip.copyWith(volume: v / 100))),
        onCommit: commit,
      ),
      CanvasNumberField(
        key: const ValueKey("videoSpeed"),
        label: "Speed",
        value: clip.speed,
        min: 0.1,
        max: 4,
        decimals: 2,
        width: 58,
        onChanged: (v) => write(e.copyWith(clip: clip.copyWith(speed: v))),
        onCommit: commit,
      ),
      if (clip.silentAtSpeed)
        const CanvasHint("At any speed but 1 it plays without its sound."),
      CanvasDropdown<MediaLoop>(
        key: const ValueKey("videoLoop"),
        label: "Repeat",
        value: clip.loop,
        width: 130,
        options: [for (var l in MediaLoop.values) (l, l.label)],
        onChanged: (v) => clipNow(clip.copyWith(loop: v)),
      ),
      // On the timeline, the clip says when it starts and whether it carries
      // on, so those are not asked here.
      if (!clip.timed)
        CanvasToggle(
          key: const ValueKey("videoAutoplay"),
          label: "Start by itself",
          value: clip.autoplay,
          onChanged: (v) => clipNow(clip.copyWith(autoplay: v)),
        ),
      if (!clip.timed)
        const CanvasHint("In a video made of the canvas it plays from the "
            "start of its scene, without its controls. Put it on the "
            "timeline to choose when."),
      if (across && !clip.timed) ...[
        CanvasToggle(
          key: const ValueKey("videoAcross"),
          label: "Across ${word.many}",
          value: clip.acrossPages,
          onChanged: (v) => clipNow(clip.copyWith(acrossPages: v)),
        ),
        CanvasHint(clip.acrossPages
            ? "Keeps playing as the ${word.many} change."
            : "Stops when the ${word.one} changes."),
      ],
      const CanvasLineBreak(),
      ...timelineControls(controller, clip,
          key: "video",
          now: clipNow,
          write: (next) => write(e.copyWith(clip: next)),
          commit: commit),
    ],
    more: [
      CanvasNumberField(
        label: "Fade in",
        value: clip.fadeIn,
        min: 0,
        max: 60,
        decimals: 1,
        width: 58,
        onChanged: (v) => write(e.copyWith(clip: clip.copyWith(fadeIn: v))),
        onCommit: commit,
      ),
      CanvasNumberField(
        label: "Fade out",
        value: clip.fadeOut,
        min: 0,
        max: 60,
        decimals: 1,
        width: 58,
        onChanged: (v) => write(e.copyWith(clip: clip.copyWith(fadeOut: v))),
        onCommit: commit,
      ),
      CanvasToggle(
        label: "Start muted",
        value: clip.muted,
        onChanged: (v) => clipNow(clip.copyWith(muted: v)),
      ),
      const CanvasHint("Fades are seconds, and fade the picture and its "
          "sound together, at the start and end of each file."),
    ],
  );
  var readersGroup = CanvasControlGroup(
    label: "Reader's controls",
    rule: false,
    children: [
      for (var control in VideoControl.values)
        CanvasToggle(
          key: ValueKey("videoControl${control.name}"),
          label: control.label,
          value: e.has(control),
          onChanged: (on) => now(e.copyWith(controls: [
            for (var c in VideoControl.values)
              if (c == control ? on : e.has(c)) c,
          ])),
        ),
    ],
  );
  var greenGroup = CanvasControlGroup(
    label: "Green screen",
    rule: false,
    children: [
      CanvasToggle(
        key: const ValueKey("videoKey"),
        label: "Take out the screen",
        value: e.key.on,
        onChanged: (v) => now(e.copyWith(key: e.key.copyWith(on: v))),
      ),
      if (e.key.on) ...[
        CanvasColorButton(
          key: const ValueKey("videoKeyColour"),
          label: "Screen",
          color: e.key.color,
          onChanged: (c) => now(e.copyWith(key: e.key.copyWith(color: c))),
        ),
        CanvasIconButton(
          icon: Icons.circle,
          tooltip: "A green screen",
          onPressed: () => now(
              e.copyWith(key: e.key.copyWith(color: const Color(0xFF00B140)))),
        ),
        CanvasIconButton(
          icon: Icons.circle_outlined,
          tooltip: "A blue screen",
          onPressed: () => now(
              e.copyWith(key: e.key.copyWith(color: const Color(0xFF0047BB)))),
        ),
        const CanvasLineBreak(),
        for (var (label, value, apply)
            in <(String, double, ChromaKey Function(double))>[
          ("Tolerance", e.key.tolerance, (v) => e.key.copyWith(tolerance: v)),
          ("Softness", e.key.softness, (v) => e.key.copyWith(softness: v)),
          ("Spill", e.key.spill, (v) => e.key.copyWith(spill: v)),
        ])
          CanvasSlider(
            label: label,
            value: value,
            width: 72,
            onChanged: (v) {
              begin();
              write(e.copyWith(key: apply(v)));
            },
            onCommit: commit,
          ),
        const CanvasHint(
            "Tolerance is how much of the screen goes, softness how "
            "gently the edge falls away, and spill how much green is "
            "taken back out of what is left."),
      ],
    ],
  );
  var colourGroup = CanvasControlGroup(label: "Colour", rule: false, children: [
    CanvasDropdown<ImageFit>(
      label: "Fills its box",
      value: e.look.fit,
      width: 106,
      options: [for (var f in ImageFit.values) (f, f.label)],
      onChanged: (v) => now(e.copyWith(look: e.look.copyWith(fit: v))),
    ),
    CanvasNumberField(
      label: "Saturation",
      decimals: 2,
      width: 62,
      value: e.look.colours.saturation,
      min: 0,
      max: 3,
      onChanged: (v) {
        begin();
        write(e.copyWith(
            look: e.look.copyWith(
                colours: e.look.colours.copyWith(saturation: v))));
      },
      onCommit: commit,
    ),
    CanvasNumberField(
      label: "Brightness",
      decimals: 2,
      width: 62,
      value: e.look.colours.brightness,
      min: 0,
      max: 3,
      onChanged: (v) {
        begin();
        write(e.copyWith(
            look: e.look.copyWith(
                colours: e.look.colours.copyWith(brightness: v))));
      },
      onCommit: commit,
    ),
  ]);
  var lookGroups = pictureLookGroups(e.look.baseLook, writeLook, begin, commit,
      shown: true, cropTo: (c) => write(e.withPicture(e.picture.croppedTo(c))));
  // A backdrop's video: its groups only. Nothing under it to blend with,
  // no reader's controls, no box of its own and no arrival.
  if (background) {
    return [
      videoGroup,
      if (!e.isLink) playbackGroup,
      if (!e.isLink)
        placementGroup(controller, e, clip, clipNow,
            clipLive: (c) {
              begin();
              write(e.copyWith(clip: c));
            },
            commit: commit),
      if (!e.isLink) greenGroup,
      colourGroup,
      ...lookGroups,
    ];
  }
  var files = list.length;
  var videoSummary = e.isLink
      ? "A link"
      : files == 0
          ? "No video yet"
          : "$files file${files == 1 ? "" : "s"} · ${clip.loop.label}";
  // Where its sound is heard from; a link's is the site's own.
  Widget placementSection() => section(e, "placement",
      icon: Icons.surround_sound_outlined,
      title: "Placement",
      summary: placementSummary(clip.place),
      children: [
        placementGroup(controller, e, clip, clipNow,
            clipLive: (c) {
              begin();
              write(e.copyWith(clip: c));
            },
            commit: commit),
      ]);
  Widget controlsSection() => section(e, "controls",
      icon: Icons.tune,
      title: "Reader's controls",
      summary: e.controls.isEmpty
          ? "Nothing to press"
          : e.controls.map((c) => c.label).join(" · "),
      children: [readersGroup]);
  Widget edgesSection() => edgeMaskSection(
      e, e.edges, (m) => write(e.copyWith(edges: m)), begin, commit);
  Widget boxSection() => section(e, "box",
      icon: Icons.crop_square,
      title: "Background and border",
      summary: boxSummary(e.look.box),
      children: [
        boxGroup(
            e.look.box,
            (box) => write(e.copyWith(look: e.look.copyWith(box: box))),
            begin,
            commit,
            remember: "video",
            label: "Background and Border",
            fillLabel: "Background",
            rule: false),
      ]);
  var lookSummary = [
    e.look.fit.label,
    if (e.blend != LayerBlend.normal) e.blend.label,
    if (!e.isLink && e.key.on) "green screen out",
  ].join(" · ");

  // What plays and how in Content, with placement and the reader's buttons
  // folded under it; the picture's look in Look, with edges and box under
  // that.
  if (panel) {
    return [
      elementPanel(context, controller, e, write, begin, commit,
          quick: CanvasQuickStrip(key: const ValueKey("quickStrip"), children: [
            panelRow([
              if (!e.isLink)
                cell(
                    CanvasDropdown<MediaLoop>(
                      key: const ValueKey("quickVideoLoop"),
                      label: "Repeat",
                      value: clip.loop,
                      options: [for (var l in MediaLoop.values) (l, l.label)],
                      onChanged: (v) => clipNow(clip.copyWith(loop: v)),
                    ),
                    flex: 1,
                    min: 104),
              cell(
                  CanvasDropdown<ImageFit>(
                    key: const ValueKey("quickVideoFit"),
                    label: "Fills its box",
                    value: e.look.fit,
                    options: [for (var f in ImageFit.values) (f, f.label)],
                    onChanged: (v) =>
                        now(e.copyWith(look: e.look.copyWith(fit: v))),
                  ),
                  flex: 1,
                  min: 104),
            ]),
            if (!e.isLink) ...[
              const SizedBox(height: 8),
              panelRow([
                cell(
                    CanvasStepper(
                      key: const ValueKey("quickVideoVolume"),
                      label: "Volume",
                      value: clip.volume * 100,
                      min: 0,
                      max: 100,
                      decimals: 0,
                      step: 5,
                      suffix: "%",
                      fill: true,
                      onChanged: (v) {
                        begin();
                        write(e.copyWith(clip: clip.copyWith(volume: v / 100)));
                      },
                      onCommit: commit,
                    ),
                    width: 132),
              ]),
            ],
          ]),
          contentOpen: true,
          bits: [
            PanelBit(PanelSection.content, summary: videoSummary, children: [
              videoGroup,
              if (!e.isLink) playbackGroup,
              if (!e.isLink) placementSection(),
              if (!e.isLink && !clip.timed) controlsSection(),
            ]),
            PanelBit(PanelSection.look, summary: lookSummary, children: [
              blendGroup,
              colourGroup,
              if (!e.isLink) greenGroup,
              ...lookGroups,
              edgesSection(),
              boxSection(),
            ]),
          ]),
    ];
  }
  return [
    section(e, "video",
        icon: Icons.smart_display_outlined,
        title: "Video",
        summary: videoSummary,
        initiallyOpen: true,
        children: [
          videoGroup,
          if (!e.isLink) playbackGroup,
        ]),
    if (!e.isLink) placementSection(),
    if (!e.isLink && !clip.timed) controlsSection(),
    section(e, "look",
        icon: Icons.palette_outlined,
        title: "Look",
        summary: lookSummary,
        children: [
          blendGroup,
          colourGroup,
          if (!e.isLink) greenGroup,
          ...lookGroups,
        ]),
    edgesSection(),
    boxSection(),
    // How it comes in, loops and goes is the Chain's Motion view, not a
    // section here.
  ];
}
