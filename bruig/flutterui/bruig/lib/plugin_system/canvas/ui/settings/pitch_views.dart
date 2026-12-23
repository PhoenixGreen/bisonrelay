import 'package:bruig/plugin_system/canvas/model/pitch_camera.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_choices.dart';
import 'package:bruig/plugin_system/canvas/model/procedural_spec.dart';
import 'package:bruig/plugin_system/canvas/storage/saved_preset_store.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:flutter/material.dart';

// pitch_views.dart is a pitch camera's shots and saved views: the five
// usual camera places for each View, and kept ones.

/// pitchShotDropdown is the five shots [spec]'s View offers, the current
/// one picked, or Custom once the camera moves off them.
Widget pitchShotDropdown(
    ProceduralSpec spec, ValueChanged<ProceduralSpec> onChanged) {
  var view = spec.choiceOf(PitchView.values, "view");
  var shots = view.shots;
  var now = view.shotOf(spec);
  return CanvasDropdown<int>(
    key: const ValueKey("pitchShot"),
    label: "Shot",
    value: now,
    width: 128,
    options: [
      if (now < 0) (-1, "Custom"),
      for (var (i, (:name, camera: _)) in shots.indexed) (i, name),
    ],
    onChanged: (i) {
      if (i < 0) return;
      onChanged(shots[i].camera.on(spec));
    },
  );
}

/// PitchSavedViews keeps cameras: the current one saved under a name, and
/// any saved one restored. Saved views are shared by every pitch.
class PitchSavedViews extends StatefulWidget {
  final ProceduralSpec spec;
  final ValueChanged<ProceduralSpec> onChanged;

  const PitchSavedViews(
      {super.key, required this.spec, required this.onChanged});

  @override
  State<PitchSavedViews> createState() => _PitchSavedViewsState();
}

class _PitchSavedViewsState extends State<PitchSavedViews> {
  final store = SavedPresetStore.pitchViews;
  String? _name;

  @override
  void initState() {
    super.initState();
    store.load();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          var camera = PitchCamera.of(widget.spec);
          var saved = store.presets;
          var current = saved
              .where((p) => PitchCamera.read(p.data, camera).near(camera))
              .firstOrNull;
          var name = _name ?? current?.name ?? "View ${saved.length + 1}";
          return CanvasWrap(children: [
            CanvasDropdown<String>(
              key: const ValueKey("pitchSavedView"),
              label: "Saved views",
              value: current?.id ?? "",
              width: 128,
              options: [
                if (current == null) ("", saved.isEmpty ? "None yet" : "—"),
                for (var p in saved) (p.id, p.name),
              ],
              onChanged: (id) {
                var p = saved.where((p) => p.id == id).firstOrNull;
                if (p == null) return;
                setState(() => _name = null);
                widget.onChanged(
                    PitchCamera.read(p.data, camera).on(widget.spec));
              },
            ),
            CanvasTextField(
              key: const ValueKey("pitchViewName"),
              label: "Name",
              value: name,
              width: 96,
              onChanged: (v) => setState(() => _name = v),
            ),
            CanvasIconButton(
              key: const ValueKey("pitchSaveView"),
              icon: Icons.bookmark_add_outlined,
              tooltip: "Save view",
              onPressed: name.trim().isEmpty
                  ? null
                  : () async {
                      // The same name again overwrites that view.
                      for (var p in saved.where((p) => p.name == name.trim())) {
                        await store.remove(p);
                      }
                      await store.save(name, camera.toMap());
                      if (mounted) setState(() => _name = null);
                    },
            ),
            if (current != null)
              CanvasIconButton(
                key: const ValueKey("pitchDeleteView"),
                icon: Icons.delete_outline,
                tooltip: "Delete view",
                onPressed: () async {
                  await store.remove(current);
                  if (mounted) setState(() => _name = null);
                },
              ),
          ]);
        },
      );
}
