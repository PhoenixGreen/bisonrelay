import 'dart:math' as math;

import 'package:bruig/components/text.dart';
import 'package:bruig/plugin_system/canvas/model/motion.dart'
    show ClipPin, PinKind, markerKey;
import 'package:bruig/plugin_system/canvas/render/motion_document.dart'
    show cueMarkerKey, cuesInScene;
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/motion/motion_editing.dart';
import 'package:flutter/material.dart';

// stagger_section.dart is what can be done to several elements at once that
// none of them can do alone: arrive one after another, or one each on the
// words that name them; leave together at the end of a beat.

/// CanvasStaggerSection staggers the arrivals of what is selected.
class CanvasStaggerSection extends StatefulWidget {
  final CanvasController controller;
  const CanvasStaggerSection({required this.controller, super.key});

  @override
  State<CanvasStaggerSection> createState() => _CanvasStaggerSectionState();
}

class _CanvasStaggerSectionState extends State<CanvasStaggerSection> {
  double _gap = 6;
  bool _downwards = false;

  @override
  Widget build(BuildContext context) {
    var controller = widget.controller;
    var count = controller.selection.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Txt.S("$count elements selected. Choose one to change its settings."),
        const SizedBox(height: canvasGroupGap),
        CanvasControlGroup(
          key: const ValueKey("stagger"),
          label: "Arrive one after another",
          children: [
            CanvasNumberField(
              key: const ValueKey("staggerGap"),
              label: "Frames apart",
              value: _gap,
              min: 0,
              max: 600,
              width: 58,
              onChanged: (v) => setState(() => _gap = v),
            ),
            CanvasDropdown<bool>(
              key: const ValueKey("staggerOrder"),
              label: "In order",
              value: _downwards,
              width: 116,
              options: const [
                (false, "Left to right"),
                (true, "Top to bottom"),
              ],
              onChanged: (v) => setState(() => _downwards = v),
            ),
            CanvasIconButton(
              key: const ValueKey("staggerApply"),
              icon: Icons.stacked_line_chart,
              tooltip: "Stagger their arrivals",
              onPressed: () => controller.staggerArrivals(
                  controller.selection.toList(), _gap.round(),
                  downwards: _downwards),
            ),
            const CanvasHint(
                "Each keeps its own animation; only when it starts moves. The "
                "first in order keeps its timing."),
          ],
        ),
        if (controller.words.isNotEmpty) ...[
          const SizedBox(height: canvasGroupGap),
          CanvasControlGroup(
            key: const ValueKey("arriveOnWords"),
            label: "Arrive on words",
            children: [
              _find(controller),
              CanvasDropdown<int>(
                key: const ValueKey("arriveOnWordsFrom"),
                label: "One each, from",
                value: -1,
                width: 180,
                options: _wordOptions(controller),
                onChanged: (i) {
                  if (i < 0) return;
                  controller.arriveOnWords(controller.selection.toList(), i,
                      downwards: _downwards);
                  controller.wordQuery = "";
                },
              ),
              const CanvasHint(
                  "In the order above, each arrives on the next word said, "
                  "tied to it: drag a word's cue and its element follows."),
            ],
          ),
        ],
        const SizedBox(height: canvasGroupGap),
        CanvasControlGroup(
          key: const ValueKey("leaveTogether"),
          label: "Leave together",
          children: [
            CanvasDropdown<String>(
              key: const ValueKey("leaveTogetherAt"),
              label: "At",
              value: "",
              width: 180,
              options: [
                ("", "Pick a marker or word…"),
                ("+here", "A new beat marker at the playhead"),
                for (var a in controller.document.actions)
                  (
                    markerKey(a),
                    "Marker ${a.label.isEmpty ? a.frame + 1 : a.label}"
                  ),
                for (var (cue, _) in cuesInScene(controller.document))
                  (
                    cueMarkerKey(cue.id),
                    "On “${cue.name.isEmpty ? cue.id : cue.name}”"
                  ),
              ],
              onChanged: (v) {
                if (v.isEmpty) return;
                controller.beginInteraction();
                if (v == "+here") {
                  var n = controller.document.actions.length + 1;
                  v = controller.addMarker(controller.frame, label: "Beat $n");
                }
                controller.leaveTogether(controller.selection.toList(),
                    ClipPin(PinKind.marker, target: v));
                controller.endInteraction();
              },
            ),
            if (controller.words.isNotEmpty)
              CanvasDropdown<int>(
                key: const ValueKey("leaveTogetherWord"),
                label: "On a word",
                value: -1,
                width: 180,
                options: _wordOptions(controller),
                onChanged: (i) {
                  if (i < 0) return;
                  controller.leaveOnWord(
                      controller.selection.toList(), controller.words[i]);
                  controller.wordQuery = "";
                },
              ),
            const CanvasHint(
                "A beat's exits in one go: each starts leaving there, pinned "
                "to it, so moving the marker or cue moves them all. One with "
                "no way out of its own fades."),
          ],
        ),
      ],
    );
  }

  Widget _find(CanvasController c) => CanvasTextField(
        key: const ValueKey("staggerWordFind"),
        label: "Find a word",
        value: c.wordQuery,
        width: 140,
        onChanged: (v) => setState(() => c.wordQuery = v),
      );

  /// _wordOptions are the words to pick from: those matching what is
  /// looked for, in context, or the first 200 said.
  List<(int, String)> _wordOptions(CanvasController c) {
    var q = c.wordQuery;
    var shown = q.isEmpty ? c.words.take(200) : c.wordsMatching(q, most: 60);
    var rate = math.max(1, c.document.frameRate);
    return [
      (-1, q.isNotEmpty && shown.isEmpty ? "Not said" : "Pick a word…"),
      for (var w in shown)
        (
          c.words.indexOf(w),
          "${q.isEmpty ? w.text : c.wordInContext(w)} · "
              "${(w.frame / rate).toStringAsFixed(1)}s"
        ),
    ];
  }
}
