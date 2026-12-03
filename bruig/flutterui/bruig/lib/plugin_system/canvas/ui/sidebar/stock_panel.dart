import 'dart:async';
import 'dart:ui' as ui;
import 'dart:io';

import 'package:bruig/models/snackbar.dart';
import 'package:bruig/plugin_system/canvas/canvas_preferences.dart';
import 'package:bruig/plugin_system/canvas/export/video_export.dart'
    show ffmpegPath;
import 'package:bruig/plugin_system/canvas/media/audio_engine.dart';
import 'package:bruig/plugin_system/canvas/media/ffmpeg_video.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_library.dart';
import 'package:bruig/plugin_system/canvas/storage/canvas_network.dart';
import 'package:bruig/plugin_system/canvas/storage/stock/stock_client.dart';
import 'package:bruig/plugin_system/canvas/storage/stock/stock_library.dart';
import 'package:bruig/plugin_system/canvas/storage/stock/stock_sources.dart';
import 'package:bruig/plugin_system/canvas/ui/picking/asset_elements.dart';
import 'package:bruig/plugin_system/canvas/ui/picking/asset_placing.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:bruig/plugin_system/canvas/ui/controls.dart';
import 'package:bruig/plugin_system/canvas/ui/picking/character_browser.dart';
import 'package:bruig/plugin_system/canvas/ui/picking/kaykit_browser.dart';
import 'package:bruig/plugin_system/canvas/ui/picking/kenney_browser.dart';
import 'package:bruig/plugin_system/canvas/ui/picking/stock_import.dart';
import 'package:bruig/theming_system/theme_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';
import 'package:bruig/plugin_system/canvas/ui/sidebar/assets_panel.dart';
import 'package:bruig/plugin_system/canvas/ui/pointer_drag_scroll.dart';

// stock_panel.dart is the Stock section of the Assets sidebar: search the
// libraries of StockSource (some need a key of the user's own), or browse
// Kenney's sprites, KayKit's characters and those drawn here; preview, and
// use what fits. Nothing connects until somebody searches, so the app does
// not tell those sites whenever it is opened; after a search, a filter change
// searches again. A
// result is a preview until it is used (clicked, dragged, or added with its +);
// then it is fetched, stored and credited: see stock_import.dart.

/// _previewMaxBytes bounds a preview. Jamendo's is the whole track as a
/// stream, a few megabytes; anything far past that is not a preview.
const _previewMaxBytes = 48 * 1024 * 1024;

class StockPanel extends StatefulWidget {
  final CanvasController controller;
  const StockPanel({required this.controller, super.key});

  /// videoFrames decodes a video preview: ffmpeg, unless a test says otherwise.
  static FrameSource videoFrames = FfmpegFrames(ffmpegPath);

  @override
  State<StockPanel> createState() => _StockPanelState();
}

class _StockPanelState extends State<StockPanel> {
  /// _library is the library shown: a source to search, or a browser
  /// (kenney_browser.dart, character_browser.dart, kaykit_browser.dart).
  /// Kept in the preferences, as are each source's filters.
  late StockLibrary _library;
  final TextEditingController _search = TextEditingController();
  final TextEditingController _key = TextEditingController();
  final TextEditingController _secret = TextEditingController();

  bool? _proxied;
  bool? _hasKey;
  bool _editingKey = false;

  /// _licenceOpen is whether the licence button's panel is showing.
  bool _licenceOpen = false;

  /// _query is the last search made, or null before the first, which
  /// decides whether changing a filter searches again.
  StockQuery? _query;
  StockPage? _last;
  List<StockItem> _items = const [];
  bool _loading = false;
  String? _problem;

  /// _busy is the results being fetched right now, by key.
  final Set<String> _busy = {};

  late final _Previewer _previewer =
      _Previewer(widget.controller.audio.engine, () {
    if (mounted) setState(() {});
  });

  late final _VideoPreviewer _watching = _VideoPreviewer(() {
    if (mounted) setState(() {});
  });

  @override
  void initState() {
    super.initState();
    _library =
        Provider.of<CanvasPreferences>(context, listen: false).stockLibrary;
    _restore();
  }

  /// A hidden tab plays nothing: the sidebar turns its tickers off, and the
  /// previews (timers and a decoder, not tickers) stop with them.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.valuesOf(context).enabled) {
      _previewer.stop();
      _watching.stop();
    }
  }

  @override
  void dispose() {
    _previewer.dispose();
    _watching.dispose();
    _search.dispose();
    _key.dispose();
    _secret.dispose();
    super.dispose();
  }

  /// _restore finds out what is not kept with the preferences: whether a
  /// proxy is set, and whether the library has its key.
  Future<void> _restore() async {
    var library = _library;
    var proxied = await networkIsProxied();
    var hasKey = switch (library) {
      StockSourceLibrary(:var source) => await StockKeys.has(source),
      StockBrowserLibrary() => null,
    };
    if (!mounted) return;
    setState(() {
      _proxied = proxied;
      // Another library chosen meanwhile has asked about its own key.
      if (library == _library) _hasKey = hasKey;
    });
  }

  /// _gate is whether this panel may reach the libraries now, worked out
  /// here alone. With [listen], for build, the panel is redrawn when
  /// fetching is turned on or off.
  _StockGate _gate({bool listen = false}) => _StockGate(
      allowFetching:
          Provider.of<CanvasPreferences>(context, listen: listen).allowFetching,
      proxied: _proxied);

  /// _source is the library being searched, or null while a browser shows.
  StockSource? get _source => switch (_library) {
        StockSourceLibrary(:var source) => source,
        StockBrowserLibrary() => null,
      };

  Future<void> _choose(StockLibrary library) async {
    if (library == _library) return;
    _previewer.stop();
    context.read<CanvasPreferences>().stockLibrary = library;
    switch (library) {
      case StockBrowserLibrary():
        // What the last source found is kept, for coming back to it.
        setState(() => _library = library);
      case StockSourceLibrary(:var source):
        var hasKey = await StockKeys.has(source);
        if (!mounted) return;
        // Back from a browser to the source last searched, its results (or
        // the search on its way) are still its own.
        var same = source == _query?.source && (_last != null || _loading);
        setState(() {
          _library = library;
          _hasKey = hasKey;
          _editingKey = false;
          if (!same) {
            _items = const [];
            _last = null;
            _problem = null;
            // A search still on its way was for the library left: its
            // answer is set aside when it comes (see _run), so nothing is
            // waited for.
            _loading = false;
          }
        });
        if (!same && _query != null && hasKey) unawaited(_run());
    }
  }

  void _setFilter(StockSource source, String id, String value) {
    var prefs = context.read<CanvasPreferences>();
    setState(() => prefs.setStockFilter(source, id, value));
    if (_query != null && _hasKey == true) _run();
  }

  Future<void> _saveKey(StockSource source) async {
    var key = _key.text.trim();
    var secret = _secret.text.trim();
    if (key.isEmpty || (source.needsSecret && secret.isEmpty)) return;
    await StockKeys.save(source, key, secret);
    _key.clear();
    _secret.clear();
    if (!mounted) return;
    setState(() {
      _hasKey = true;
      _editingKey = false;
    });
  }

  Future<void> _forgetKey(StockSource source) async {
    await StockKeys.forget(source);
    if (!mounted) return;
    setState(() {
      _hasKey = false;
      _editingKey = false;
      _items = const [];
      _last = null;
    });
  }

  /// _run searches afresh, or with [more] fetches the next page.
  Future<void> _run({bool more = false}) async {
    var source = _source;
    if (source == null) return;
    var prefs = context.read<CanvasPreferences>();
    var last = _last;
    var q = more && _query != null && last != null
        ? _query!.next(last)
        : StockQuery(source,
            text: _search.text, filters: {...?prefs.stockFilters[source]});
    if (!more) _previewer.stop();
    setState(() {
      _query = q;
      _loading = true;
      _problem = null;
      if (!more) _items = const [];
    });
    var gate = _gate();
    var page = await StockClient.instance.search(q,
        allowFetching: gate.allowFetching, proxied: gate.mayBeProxied);
    // Dropped if another search has begun, or another source been chosen.
    // Kept while a browser shows, for coming back to the source.
    if (!mounted || _query != q) return;
    if (_source case var shown? when shown != q.source) return;
    setState(() {
      _loading = false;
      _last = page;
      if (page.worked) {
        // A site's pages can overlap, and each tile is keyed by its item, so
        // one shown twice would throw: what is showing is not added again.
        var shown = {for (var i in _items) i.key};
        _items = [
          ..._items,
          for (var i in page.items)
            if (shown.add(i.key)) i,
        ];
        if (_items.isEmpty) _problem = "Nothing found.";
      } else {
        _problem = page.problem;
      }
    });
  }

  Future<LibraryAsset?> _fetch(StockItem item) async {
    if (_busy.contains(item.key)) return null;
    setState(() => _busy.add(item.key));
    try {
      return await fetchStockItem(context, widget.controller, item);
    } finally {
      if (mounted) setState(() => _busy.remove(item.key));
    }
  }

  Future<void> _use(StockItem item) async {
    var asset = await _fetch(item);
    if (asset == null) return;
    await placeAsset(widget.controller, asset);
  }

  Future<void> _add(StockItem item) async {
    var snacks = SnackBarModel.of(context);
    var asset = await _fetch(item);
    if (asset != null) snacks.success("${asset.name} is in the library.");
  }

  Future<void> _watch(StockItem item) async {
    _previewer.stop();
    var problem = await _watching.toggle(item, _gate());
    if (problem != null && mounted) SnackBarModel.of(context).error(problem);
  }

  Future<void> _listen(StockItem item) async {
    _watching.stop();
    var ok = await _previewer.toggle(item, _gate());
    if (!ok && mounted) {
      SnackBarModel.of(context)
          .error("The preview of ${item.title} could not be played.");
    }
  }

  @override
  Widget build(BuildContext context) {
    var gate = _gate(listen: true);
    var library = _libraryPicker();
    StockSource source;
    switch (_library) {
      case StockBrowserLibrary(:var browser):
        return _BrowserView(
            library: library, browser: browser, controller: widget.controller);
      case StockSourceLibrary(source: var searched):
        source = searched;
    }

    // The two gates, for the libraries searched over the network only: the
    // browsers above fetch nothing, or gate their own downloads. Say why
    // there is no search, not a box saying no, under the Library row so
    // another library can still be chosen.
    if (!gate.allowFetching) return _FetchingOff(library: library);
    if (gate.proxied != false) {
      return _Proxied(library: library, proxied: gate.proxied);
    }

    var theme = ThemeNotifier.of(context);
    var muted = TextStyle(fontSize: 11, color: theme.colors.onSurfaceVariant);
    // The licence choice is behind the licence button rather than among
    // the filters: it is set once, not changed every search.
    var filters = [
      for (var f in filtersFor(source))
        if (!f.isLicence) f,
    ];
    var chosen = Provider.of<CanvasPreferences>(context, listen: false)
            .stockFilters[source] ??
        const {};
    return ListView(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
      children: [
        _libraryRow(library, source),
        if (_licenceOpen) _licencePanel(theme, muted, source, chosen),
        if (_hasKey == false || _editingKey)
          ..._keyForm(theme, muted, source)
        else if (_hasKey == true) ...[
          const SizedBox(height: 6),
          _searchRow(source),
          if (filters.isNotEmpty) const SizedBox(height: 6),
          _Filters(
              filters: filters,
              chosen: chosen,
              onChanged: (id, value) => _setFilter(source, id, value)),
          const SizedBox(height: 6),
          if (_problem != null)
            _Note(key: const ValueKey("stockProblem"), _problem!),
          ..._results(source, theme),
          if (_loading || _last?.more == true) _moreButton(),
        ],
      ],
    );
  }

  /// _libraryPicker is the Library dropdown: the libraries to search, and
  /// those browsed instead (no key, no search: Kenney's packs, say, picked
  /// and their sprites seen). A CanvasDropdown itself, not wrapped, so the
  /// row it is put in can let it grow.
  CanvasDropdown<StockLibrary> _libraryPicker() => CanvasDropdown<StockLibrary>(
        key: const ValueKey("stockSource"),
        label: "Library",
        value: _library,
        width: 160,
        options: [for (var l in StockLibrary.all) (l, l.label)],
        onChanged: _choose,
      );

  /// _libraryRow is the Library dropdown above a searched library, with the
  /// key's buttons once there is a key, and the licence button.
  Widget _libraryRow(CanvasDropdown<StockLibrary> library, StockSource source) {
    var keyed = _hasKey == true && !_editingKey;
    return CanvasWrap(children: [
      library,
      if (keyed) ...[
        CanvasIconButton(
          key: const ValueKey("stockChangeKey"),
          icon: Icons.key,
          tooltip: "Change the ${source.from} key",
          onPressed: () => setState(() => _editingKey = true),
        ),
        CanvasIconButton(
          key: const ValueKey("stockForgetKey"),
          icon: Icons.key_off,
          tooltip: "Forget the ${source.from} key",
          onPressed: () => _forgetKey(source),
        ),
      ],
      CanvasIconButton(
        key: const ValueKey("stockLicence"),
        icon: Icons.copyright_outlined,
        tooltip: "Licence",
        active: _licenceOpen,
        onPressed: () => setState(() => _licenceOpen = !_licenceOpen),
      ),
    ]);
  }

  Widget _searchRow(StockSource source) => Row(children: [
        Expanded(
          child: TextField(
            key: const ValueKey("stockSearch"),
            controller: _search,
            style: const TextStyle(fontSize: 13),
            decoration: InputDecoration(
              isDense: true,
              hintText: "Search ${source.label}",
              prefixIcon: const Icon(Icons.search, size: 18),
              prefixIconConstraints:
                  const BoxConstraints(minWidth: 32, minHeight: 32),
            ),
            onSubmitted: (_) => _run(),
          ),
        ),
        CanvasIconButton(
          key: const ValueKey("stockGo"),
          icon: Icons.arrow_forward,
          tooltip: "Search",
          tight: true,
          onPressed: _loading ? null : () => _run(),
        ),
      ]);

  /// _results is what the search found: pictures and videos as tiles side
  /// by side, sounds as rows.
  List<Widget> _results(StockSource source, ThemeNotifier theme) =>
      source.kind != AssetKind.audio
          ? [
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (var item in _items) _draggable(item, _tile(item, theme)),
              ]),
            ]
          : [for (var item in _items) _draggable(item, _row(item, theme))];

  /// _moreButton is the next page asked for, or the spinner while a page
  /// is coming.
  Widget _moreButton() => _loading
      ? const Padding(
          padding: EdgeInsets.all(12),
          child: Center(
              child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))),
        )
      : Center(
          child: TextButton(
            key: const ValueKey("stockMore"),
            onPressed: () => _run(more: true),
            child: const Text("More"),
          ),
        );

  /// _licencePanel is what the licence button opens: the library's licence
  /// choice, if any, and what its licences ask of those using a result.
  Widget _licencePanel(ThemeNotifier theme, TextStyle muted, StockSource source,
      Map<String, String> chosen) {
    var licence = [
      for (var f in filtersFor(source))
        if (f.isLicence) f,
    ];
    return Container(
      key: const ValueKey("stockLicencePanel"),
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: theme.colors.outlineVariant),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (var f in licence)
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (var (value, label) in f.options)
              _Pill(
                key: ValueKey("stockLicence-${f.id}-$value"),
                label: label,
                on: (chosen[f.id] ?? f.options.first.$1) == value,
                onTap: () => _setFilter(source, f.id, value),
              ),
          ]),
        if (licence.isNotEmpty) const SizedBox(height: 6),
        Text(source.terms, style: muted),
      ]),
    );
  }

  List<Widget> _keyForm(
          ThemeNotifier theme, TextStyle muted, StockSource source) =>
      [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: SelectableText(
            "${source.from} needs a key of your own, free from "
            "${source.keyPage}${source.needsSecret ? " (a key and a secret)" : ""}. "
            "It is kept on this computer, never in a canvas.",
            style: muted,
          ),
        ),
        TextField(
          key: const ValueKey("stockKey"),
          controller: _key,
          obscureText: true,
          style: const TextStyle(fontSize: 13),
          decoration: const InputDecoration(isDense: true, hintText: "Key"),
          onSubmitted: (_) => _saveKey(source),
        ),
        if (source.needsSecret)
          TextField(
            key: const ValueKey("stockSecret"),
            controller: _secret,
            obscureText: true,
            style: const TextStyle(fontSize: 13),
            decoration:
                const InputDecoration(isDense: true, hintText: "Secret"),
            onSubmitted: (_) => _saveKey(source),
          ),
        Row(children: [
          TextButton(
            key: const ValueKey("stockSaveKey"),
            onPressed: () => _saveKey(source),
            child: const Text("Save key"),
          ),
          if (_editingKey)
            TextButton(
              onPressed: () => setState(() => _editingKey = false),
              child: const Text("Cancel"),
            ),
        ]),
      ];

  Widget _draggable(StockItem item, Widget body) => PanelTileDraggable<PendingAsset>(
        key: ValueKey("stock-${item.key}"),
        data: PendingAsset(kind: item.kind, fetch: () => _fetch(item)),
        dragAnchorStrategy: pointerDragAnchorStrategy,
        feedback: Material(
          color: Colors.transparent,
          child: Opacity(
            opacity: 0.8,
            child: SizedBox(
                width: 96,
                height: 72,
                child: _Thumb(item: item, width: 96, height: 72)),
          ),
        ),
        childWhenDragging: Opacity(opacity: 0.35, child: body),
        child: Material(
          // Its own Material inside the list: the sidebar's would let the
          // highlight spill over other sections and stay put on scroll.
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => _use(item),
            child: body,
          ),
        ),
      );

  Widget _tile(StockItem item, ThemeNotifier theme) => _Hover(
        builder: (over) => SizedBox(
          width: 96,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Stack(children: [
              // Playing, the preview in place of the still.
              if (_watching.playing == item.key && _watching.frame != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(
                    key: ValueKey("stockWatching-${item.key}"),
                    width: 96,
                    height: 72,
                    child: RawImage(image: _watching.frame, fit: BoxFit.cover),
                  ),
                )
              else
                _Thumb(item: item, width: 96, height: 72),
              if (item.length > 0)
                Positioned(
                    left: 4, bottom: 4, child: _Badge(clipLength(item.length))),
              // A video can be watched first: a small copy, then thrown away.
              if (item.kind == AssetKind.video && item.preview.isNotEmpty)
                Positioned(
                  right: 3,
                  bottom: 3,
                  child: _watching.loading == item.key
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : InkResponse(
                          key: ValueKey("stockWatch-${item.key}"),
                          radius: 12,
                          onTap: () => _watch(item),
                          child: Icon(
                              _watching.playing == item.key
                                  ? Icons.stop_circle
                                  : Icons.play_circle,
                              size: 20,
                              color: const Color(0xEEFFFFFF)),
                        ),
                ),
              if (over || _busy.contains(item.key))
                Positioned(right: 2, top: 2, child: _addButton(item, theme)),
            ]),
            const SizedBox(height: 2),
            Text(item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: theme.colors.onSurface)),
            if (item.author.isNotEmpty)
              Text(item.author,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 10, color: theme.colors.onSurfaceVariant)),
          ]),
        ),
      );

  Widget _row(StockItem item, ThemeNotifier theme) {
    var playing = _previewer.playing == item.key;
    var fetching = _previewer.loading == item.key;
    return _Hover(
      builder: (over) => SizedBox(
        height: 40,
        child: Row(children: [
          SizedBox(
            width: 32,
            child: fetching
                ? const Center(
                    child: SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2)))
                : InkResponse(
                    key: ValueKey("stockPlay-${item.key}"),
                    radius: 16,
                    onTap: () => _listen(item),
                    child: Icon(playing ? Icons.stop_circle : Icons.play_circle,
                        size: 22, color: theme.colors.primary),
                  ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 12, color: theme.colors.onSurface)),
                  Text(
                      [item.author, item.license]
                          .where((s) => s.isNotEmpty)
                          .join(" · "),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 10, color: theme.colors.onSurfaceVariant)),
                ]),
          ),
          if (item.length > 0)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: Text(clipLength(item.length),
                  style: TextStyle(
                      fontSize: 11, color: theme.colors.onSurfaceVariant)),
            ),
          SizedBox(
            width: 28,
            child: over || _busy.contains(item.key)
                ? _addButton(item, theme)
                : null,
          ),
        ]),
      ),
    );
  }

  Widget _addButton(StockItem item, ThemeNotifier theme) {
    var busy = _busy.contains(item.key);
    return InkResponse(
      key: ValueKey("stockAdd-${item.key}"),
      onTap: busy ? null : () => _add(item),
      radius: 14,
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: theme.colors.surface.withValues(alpha: 0.85),
          shape: BoxShape.circle,
        ),
        child: busy
            ? const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2))
            : Icon(Icons.add, size: 14, color: theme.colors.onSurface),
      ),
    );
  }
}

/// _StockGate is what stands between the panel and the libraries searched
/// over the network: fetching must be allowed, and no proxy set, since the
/// requests do not go through it. Whether there is a proxy is not known
/// until the panel has asked.
class _StockGate {
  final bool allowFetching;

  /// proxied is whether a proxy is set, or null until that is known.
  final bool? proxied;

  const _StockGate({required this.allowFetching, required this.proxied});

  /// mayBeProxied is what a request is told: until it is known that there
  /// is no proxy, there may be one.
  bool get mayBeProxied => proxied ?? true;
}

/// _Note is a line of explanation in the panel's small, quiet type.
class _Note extends StatelessWidget {
  final String text;
  const _Note(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    var theme = ThemeNotifier.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Text(text,
          style: TextStyle(fontSize: 11, color: theme.colors.onSurfaceVariant)),
    );
  }
}

/// _BrowserView is a library browsed rather than searched, under the
/// Library row.
class _BrowserView extends StatelessWidget {
  final CanvasDropdown<StockLibrary> library;
  final StockBrowser browser;
  final CanvasController controller;
  const _BrowserView(
      {required this.library, required this.browser, required this.controller});

  @override
  Widget build(BuildContext context) =>
      ListView(padding: const EdgeInsets.fromLTRB(8, 6, 8, 8), children: [
        CanvasWrap(children: [library]),
        const SizedBox(height: 6),
        switch (browser) {
          StockBrowser.kenney => KenneyBrowser(controller: controller),
          StockBrowser.characters => CharacterBrowser(controller: controller),
          StockBrowser.kayKit => KayKitBrowser(controller: controller),
        },
      ]);
}

/// _FetchingOff is the page in place of a search while fetching is off:
/// what turning it on means, and the switch.
class _FetchingOff extends StatelessWidget {
  final CanvasDropdown<StockLibrary> library;
  const _FetchingOff({required this.library});

  @override
  Widget build(BuildContext context) =>
      ListView(padding: const EdgeInsets.all(8), children: [
        CanvasWrap(children: [library]),
        const _Note(
            key: ValueKey("stockOff"),
            "Searching Pixabay, the Noun Project, Freesound and Jamendo "
            "connects to them directly -- not through the proxy in Settings "
            "> Network -- so they see your connection. Nothing is sent until "
            "you search, and nothing is downloaded until you use a result. "
            "Each needs a free key of your own."),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: const ValueKey("stockAllowFetching"),
            onPressed: () =>
                context.read<CanvasPreferences>().allowFetching = true,
            child: const Text("Allow fetching"),
          ),
        ),
        const _Note("The same switch is in Settings > Plugins > Canvas, as "
            "\"${CanvasPreferences.allowFetchingLabel}\"."),
      ]);
}

/// _Proxied is the page in place of a search while a proxy is set, saying
/// why; until it is known whether one is, the Library row alone.
class _Proxied extends StatelessWidget {
  final CanvasDropdown<StockLibrary> library;
  final bool? proxied;
  const _Proxied({required this.library, required this.proxied});

  @override
  Widget build(BuildContext context) =>
      ListView(padding: const EdgeInsets.all(8), children: [
        CanvasWrap(children: [library]),
        if (proxied == true)
          _Note(
              key: const ValueKey("stockProxied"),
              StockClient.refusal(allowFetching: true, proxied: true)!),
      ]);
}

/// _Filters is a searched library's filters other than its licence choice,
/// each showing the value [chosen] for it, or its default.
class _Filters extends StatelessWidget {
  final List<StockFilter> filters;
  final Map<String, String> chosen;
  final void Function(String id, String value) onChanged;
  const _Filters(
      {required this.filters, required this.chosen, required this.onChanged});

  @override
  Widget build(BuildContext context) => CanvasWrap(children: [
        for (var f in filters)
          CanvasDropdown<String>(
            key: ValueKey("stockFilter-${f.id}"),
            label: f.label,
            value: f.options.any((o) => o.$1 == chosen[f.id])
                ? chosen[f.id]!
                : f.options.first.$1,
            width: 110,
            options: f.options,
            onChanged: (v) => onChanged(f.id, v),
          ),
      ]);
}

/// _Pill is one choice of a few, pressed to choose it.
class _Pill extends StatelessWidget {
  final String label;
  final bool on;
  final VoidCallback onTap;
  const _Pill(
      {required this.label, required this.on, required this.onTap, super.key});

  @override
  Widget build(BuildContext context) {
    var theme = ThemeNotifier.of(context);
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: on ? theme.colors.secondaryContainer : null,
            border: Border.all(
                color: on ? theme.colors.primary : theme.colors.outlineVariant),
          ),
          child: Text(label,
              style: TextStyle(
                  fontSize: 11,
                  color: on
                      ? theme.colors.onSecondaryContainer
                      : theme.colors.onSurface)),
        ),
      ),
    );
  }
}

/// _Hover is whether the pointer is over [builder]'s widget, without a Tooltip,
/// which crashes inside a Draggable's row as its overlay is torn down.
class _Hover extends StatefulWidget {
  final Widget Function(bool over) builder;
  const _Hover({required this.builder});

  @override
  State<_Hover> createState() => _HoverState();
}

class _HoverState extends State<_Hover> {
  bool _over = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
        onEnter: (_) => setState(() => _over = true),
        onExit: (_) => setState(() => _over = false),
        child: widget.builder(_over),
      );
}

/// _Thumb is a result's picture, from the library's own server: shown, not
/// kept. A sound with nothing to show is its note.
class _Thumb extends StatelessWidget {
  final StockItem item;
  final double width;
  final double height;
  const _Thumb({required this.item, required this.width, required this.height});

  @override
  Widget build(BuildContext context) {
    var theme = ThemeNotifier.of(context);
    Widget blank() => Icon(
        item.kind == AssetKind.audio
            ? Icons.music_note_outlined
            : Icons.image_outlined,
        size: height * 0.4,
        color: theme.colors.onSurfaceVariant);
    var url = item.thumb;
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Container(
        width: width,
        height: height,
        color: theme.colors.surfaceContainerHighest,
        child: url.isEmpty
            ? blank()
            // A drawing by its path: Iconify's addresses go on past it.
            : (Uri.tryParse(url)?.path ?? url).toLowerCase().endsWith(".svg")
                ? SvgPicture.network(url,
                    fit: BoxFit.contain,
                    // Iconify's are drawn in black, to take a fill once
                    // used; here, in the panel's own ink, to be seen.
                    colorFilter: item.source == StockSource.iconify
                        ? ColorFilter.mode(
                            theme.colors.onSurface, BlendMode.srcIn)
                        : null,
                    placeholderBuilder: (_) => blank())
                : Image(
                    image: StockClient.instance.thumbnail(url),
                    // Icons are drawings on nothing, and would be cropped.
                    fit: item.source == StockSource.nounProject
                        ? BoxFit.contain
                        : BoxFit.cover,
                    gaplessPlayback: true,
                    errorBuilder: (_, __, ___) => blank(),
                  ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final String text;
  const _Badge(this.text);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        decoration: BoxDecoration(
          color: const Color(0xAA000000),
          borderRadius: BorderRadius.circular(3),
        ),
        child: Text(text,
            style: const TextStyle(fontSize: 10, color: Color(0xFFFFFFFF))),
      );
}

/// _Previewer plays one stock sound at a time, fetched to a temporary file
/// (the player reads files), forgotten when the sidebar closes.
class _Previewer {
  final AudioEngine engine;
  final VoidCallback changed;
  _Previewer(this.engine, this.changed);

  /// playing and loading are the item keys being heard and being fetched.
  String? playing;
  String? loading;

  AudioTrack? _track;
  AudioVoice? _voice;
  Timer? _watch;
  Directory? _dir;

  /// _gone is the panel gone: a preview still fetching gives way, rather
  /// than playing with nothing on screen to stop it.
  bool _gone = false;

  /// toggle stops [item] if playing, or plays it; false when it could not.
  Future<bool> toggle(StockItem item, _StockGate gate) async {
    if (playing == item.key) {
      stop();
      return true;
    }
    stop();
    loading = item.key;
    changed();
    try {
      _dir ??= await Directory.systemTemp.createTemp("canvas-stock-preview");
      var file = File(path.join(_dir!.path, "${fileNameFor(item.key)}.mp3"));
      if (!await file.exists()) {
        var got = await StockClient.instance.download(item.preview, file,
            maxBytes: _previewMaxBytes,
            allowFetching: gate.allowFetching,
            proxied: gate.mayBeProxied);
        if (!got) return false;
      }
      // Another preview asked for while this one was fetching wins.
      if (loading != item.key || _gone) return true;
      if (!await engine.start()) return false;
      var track = await engine.open(file.path);
      if (track == null) return false;
      if (loading != item.key || _gone) {
        engine.close(track);
        return true;
      }
      _track = track;
      _voice = engine.play(track, volume: 1);
      playing = item.key;
      _watch = Timer.periodic(const Duration(milliseconds: 250), (_) {
        var v = _voice;
        if (v == null || !engine.alive(v)) stop();
      });
      return true;
    } finally {
      if (loading == item.key) loading = null;
      changed();
    }
  }

  void stop() {
    _watch?.cancel();
    _watch = null;
    var voice = _voice, track = _track;
    _voice = null;
    _track = null;
    if (voice != null) engine.stop(voice);
    if (track != null) engine.close(track);
    var was = playing != null || loading != null;
    playing = null;
    loading = null;
    if (was) changed();
  }

  void dispose() {
    _gone = true;
    loading = null;
    _watch?.cancel();
    var voice = _voice, track = _track;
    if (voice != null) engine.stop(voice);
    if (track != null) engine.close(track);
    var dir = _dir;
    if (dir != null) {
      dir.delete(recursive: true).catchError((_) => dir);
    }
  }
}

/// _VideoPreviewer plays one stock video at a time, small and silent, in its
/// result's tile: the smallest rendition fetched to a temporary file, its
/// frames decoded as shown. Forgotten when the sidebar closes.
class _VideoPreviewer {
  final VoidCallback changed;
  _VideoPreviewer(this.changed);

  /// playing and loading are the item keys being watched and being fetched.
  String? playing;
  String? loading;

  /// frame is what is on screen now.
  ui.Image? frame;

  FrameReader? _reader;
  Directory? _dir;

  /// _run goes up with every start and stop, so a preview still fetching or
  /// decoding when another is asked for knows to give way.
  int _run = 0;

  /// toggle stops [item] if playing, or plays it, answering why not if not.
  Future<String?> toggle(StockItem item, _StockGate gate) async {
    if (playing == item.key || loading == item.key) {
      stop();
      return null;
    }
    stop();
    var run = _run;
    loading = item.key;
    changed();
    try {
      _dir ??= await Directory.systemTemp.createTemp("canvas-stock-video");
      var file = File(path.join(_dir!.path, "${fileNameFor(item.key)}.mp4"));
      if (!await file.exists()) {
        var got = await StockClient.instance.download(item.preview, file,
            maxBytes: _previewMaxBytes,
            allowFetching: gate.allowFetching,
            proxied: gate.mayBeProxied);
        if (!got) return "The preview of ${item.title} could not be fetched.";
      }
      if (run != _run) return null;
      // Twice the tile, for retina, and even each way for the decoder's scaler.
      var w = 192;
      var h = item.width > 0 && item.height > 0
          ? ((w * item.height / item.width).round() ~/ 2) * 2
          : 108;
      var reader = await StockPanel.videoFrames
          .open(file.path, from: 0, width: w, height: h, fps: 12);
      if (reader == null) {
        return "Watching a video needs ffmpeg, which reads it frame by frame.";
      }
      if (run != _run) {
        reader.close();
        return null;
      }
      _reader = reader;
      playing = item.key;
      loading = null;
      changed();
      unawaited(_show(run, reader));
      return null;
    } finally {
      if (run == _run && loading == item.key) {
        loading = null;
        changed();
      }
    }
  }

  /// _show puts each frame up at its moment, and stops at the end.
  Future<void> _show(int run, FrameReader reader) async {
    var clock = Stopwatch()..start();
    while (run == _run) {
      var next = await reader.next();
      if (next == null || run != _run) {
        next?.image.dispose();
        break;
      }
      var wait = (next.time * 1000).round() - clock.elapsedMilliseconds;
      if (wait > 0) await _sleep(wait);
      if (run != _run) {
        next.image.dispose();
        break;
      }
      frame?.dispose();
      frame = next.image;
      changed();
    }
    if (run == _run) stop();
  }

  // _tick and _asleep are the wait in progress, for _wake to cut short.
  Timer? _tick;
  Completer<void>? _asleep;

  /// _sleep waits [ms], cut short by a stop, so nothing waits on after.
  Future<void> _sleep(int ms) {
    var done = Completer<void>();
    _asleep = done;
    _tick = Timer(Duration(milliseconds: ms), () {
      if (!done.isCompleted) done.complete();
    });
    return done.future;
  }

  void _wake() {
    _tick?.cancel();
    _tick = null;
    var asleep = _asleep;
    _asleep = null;
    if (asleep != null && !asleep.isCompleted) asleep.complete();
  }

  void stop() {
    _run++;
    _wake();
    _reader?.close();
    _reader = null;
    var was = playing != null || loading != null;
    playing = null;
    loading = null;
    frame?.dispose();
    frame = null;
    if (was) changed();
  }

  void dispose() {
    _run++;
    _wake();
    _reader?.close();
    frame?.dispose();
    var dir = _dir;
    if (dir != null) dir.delete(recursive: true).catchError((_) => dir);
  }
}
