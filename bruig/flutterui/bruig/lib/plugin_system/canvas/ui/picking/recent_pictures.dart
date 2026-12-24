import 'package:bruig/components/text.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_library.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/picking/image_picking.dart';
import 'package:bruig/plugin_system/canvas/ui/sidebar/assets_panel.dart';
import 'package:bruig/theming_system/theme_manager.dart';
import 'package:flutter/material.dart';

// recent_pictures.dart is "use one already added": the Library's pictures,
// or its drawings, for putting one on a second canvas without finding the
// file again. Listed from the Library and not from the stores, which also
// hold what nobody added, such as a video's poster frame and the pictures
// that came inside a canvas somebody shared. A picture's name is a hash of
// its contents, so both elements share the one file.

/// showRecentPictures opens the picker and returns the chosen picture's id,
/// or null. [drawings] shows the Library's drawings instead of its pictures;
/// [both] offers the two, side by side under a switch, for what can show
/// either (a text's picture piece draws a vector as well as a picture).
Future<String?> showRecentPictures(BuildContext context,
        {bool drawings = false, bool both = false}) =>
    showDialog<String>(
      context: context,
      builder: (context) =>
          _RecentPicturesDialog(drawings: drawings, both: both),
    );

/// libraryChooser is the button that chooses one of the pictures (or, with
/// [drawings], the drawings) already added, handing its id to [onPicked];
/// nothing happens when the dialog closes without one.
Widget libraryChooser(BuildContext context, ValueChanged<String> onPicked,
        {Key? key,
        bool drawings = false,
        IconData icon = Icons.photo_library_outlined}) =>
    CanvasIconButton(
      key: key,
      icon: icon,
      tooltip:
          "Use a ${drawings ? "drawing" : "picture"} you have already added",
      onPressed: () async {
        var id = await showRecentPictures(context, drawings: drawings);
        if (id != null) onPicked(id);
      },
    );

/// pictureChoosers is a picture's two sources side by side: a file
/// ([fromFile], any picture file where null), as an icon or, with
/// [fileLabel], a labelled button; and those already added (see
/// [libraryChooser]). Each hands the chosen id to [onPicked], which reads
/// what it writes into afresh, since the dialog may have been open a while.
List<Widget> pictureChoosers(
  BuildContext context,
  ValueChanged<String> onPicked, {
  Key? fileKey,
  Key? libraryKey,
  IconData fileIcon = Icons.add_photo_alternate,
  String fileTooltip = "Choose a picture from a file",
  String? fileLabel,
  bool drawings = false,
  Future<String?> Function()? fromFile,
}) {
  Future<void> file() async {
    var id = await (fromFile ?? () => pickCanvasImage(context))();
    if (id != null) onPicked(id);
  }

  return [
    if (fileLabel == null)
      CanvasIconButton(
          key: fileKey, icon: fileIcon, tooltip: fileTooltip, onPressed: file)
    else
      CanvasTextButton(
          key: fileKey, icon: fileIcon, label: fileLabel, onPressed: file),
    libraryChooser(context, onPicked, key: libraryKey, drawings: drawings),
  ];
}

class _RecentPicturesDialog extends StatefulWidget {
  final bool drawings;
  final bool both;
  const _RecentPicturesDialog({required this.drawings, this.both = false});

  @override
  State<_RecentPicturesDialog> createState() => _RecentPicturesDialogState();
}

class _RecentPicturesDialogState extends State<_RecentPicturesDialog> {
  /// _assets is the Library's pictures or drawings, newest first; null while
  /// being read.
  List<LibraryAsset>? _assets;

  /// _drawings is which of the two shows: as asked, or as switched to.
  late bool _drawings = widget.drawings;

  @override
  void initState() {
    super.initState();
    _read();
  }

  void _read() {
    var drawings = _drawings;
    CanvasLibrary.list(kind: drawings ? AssetKind.vector : AssetKind.picture)
        .then((assets) {
      if (mounted && drawings == _drawings) setState(() => _assets = assets);
    });
  }

  void _show(bool drawings) {
    if (drawings == _drawings) return;
    setState(() {
      _drawings = drawings;
      _assets = null;
    });
    _read();
  }

  @override
  Widget build(BuildContext context) {
    var theme = ThemeNotifier.of(context);
    var assets = _assets;

    var drawings = _drawings;
    return AlertDialog(
      title: widget.both
          ? Row(children: [
              const Expanded(child: Txt.L("Added to the Library")),
              SegmentedButton<bool>(
                key: const ValueKey("recentPicturesKind"),
                segments: const [
                  ButtonSegment(value: false, label: Text("Pictures")),
                  ButtonSegment(value: true, label: Text("Vectors")),
                ],
                selected: {drawings},
                showSelectedIcon: false,
                onSelectionChanged: (s) => _show(s.first),
              ),
            ])
          : Txt.L(
              drawings ? "Drawings you have added" : "Pictures you have added"),
      content: SizedBox(
        width: 520,
        height: 360,
        child: assets == null
            ? const Center(child: CircularProgressIndicator())
            : assets.isEmpty
                ? Center(
                    child: Txt.S(drawings
                        ? "No drawings yet. Add one and it will be here for "
                            "the next canvas."
                        : "No pictures yet. Add one and it will be here for "
                            "the next canvas."))
                : GridView.builder(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 4,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                    ),
                    itemCount: assets.length,
                    itemBuilder: (context, i) => _Thumbnail(
                      asset: assets[i],
                      onTap: () => Navigator.of(context).pop(assets[i].id),
                    ),
                  ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Txt.S("Cancel"),
        ),
      ],
      backgroundColor: theme.colors.surfaceContainerHigh,
    );
  }
}

class _Thumbnail extends StatelessWidget {
  final LibraryAsset asset;
  final VoidCallback onTap;

  const _Thumbnail({required this.asset, required this.onTap});

  @override
  Widget build(BuildContext context) {
    var theme = ThemeNotifier.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Column(children: [
        Expanded(
          child: Container(
            width: double.infinity,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: theme.colors.outlineVariant),
              color: theme.colors.surfaceContainerLow,
            ),
            clipBehavior: Clip.antiAlias,
            // Decoded small, as the Assets panel's tiles are: a tile is 120
            // pixels, and a picture at full size is tens of megabytes a tile.
            child: AssetThumb(key: ValueKey(asset.id), id: asset.id),
          ),
        ),
        // Named as the Library names it, since two pictures can look alike
        // at this size.
        Text(asset.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: theme.colors.onSurface)),
      ]),
    );
  }
}
