import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/platform/platform_services.dart';
import '../../news/data/news_sources.dart';
import '../data/community_catalogue.dart';
import '../data/source_choices.dart';
import 'setup_glass.dart';

class AudioSourcesPage extends StatefulWidget {
  const AudioSourcesPage({
    super.key,
    required this.choices,
    required this.platform,
  });
  final AudioChoices choices;
  final PlatformServices platform;
  @override
  State<AudioSourcesPage> createState() => _AudioSourcesPageState();
}

class _AudioSourcesPageState extends State<AudioSourcesPage> {
  bool busy = false, ready = false;
  String error = '';
  Future<void> save() async {
    setState(() => busy = true);
    try {
      await widget.choices.save();
      if (mounted) Navigator.pop(context);
    } on Object {
      if (mounted) {
        setState(() {
          error = 'Could not save. Please try again.';
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SetupCanvas(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                BackButton(),
                Expanded(
                  child: Text(
                    'Audio Sources',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -.8,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: IgnorePointer(
              ignoring: busy,
              child: SourcePicker(
                audio: widget.choices,
                platform: widget.platform,
                onChange: () => setState(() => ready = true),
              ),
            ),
          ),
          if (error.isNotEmpty) Text(error),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: busy || !ready ? null : save,
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xffa71313),
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(52),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            child: Text(busy ? 'Saving…' : 'Import & save'),
          ),
        ],
      ),
    ),
  );
}

class SourcePicker extends StatefulWidget {
  const SourcePicker({
    super.key,
    this.news,
    this.onImporting,
    this.audio,
    required this.platform,
    required this.onChange,
  }) : assert((news == null) != (audio == null));
  final NewsChoices? news;
  final ValueChanged<bool>? onImporting;
  final AudioChoices? audio;
  final PlatformServices platform;
  final VoidCallback onChange;
  @override
  State<SourcePicker> createState() => _SourcePickerState();
}

class _SourcePickerState extends State<SourcePicker> {
  String query = '', kind = 'radio', notice = '';
  bool loading = true;
  final packs = <String, PublisherPack>{};
  final requested = <String>{};
  final checking = <String>{}, checked = <String>{};
  NewsChoices? get news => widget.news;
  AudioChoices? get audio => widget.audio;
  late final catalogue = CommunityCatalogue(
    news?.sources.http ?? audio!.radio.http,
    news?.sources.store ?? audio!.settings.store,
  );

  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  Future<void> load() async {
    try {
      if (audio case final AudioChoices a) {
        await a.local();
        if (!mounted) return;
        widget.onChange();
        setState(() {});
        final rows = await catalogue.audio();
        if (!mounted) return;
        if (rows != null) a.reconcile(rows);
      } else {
        final draft = news!;
        final index = await catalogue.publishers(draft.country);
        if (!mounted) return;
        if (index != null) {
          for (final pack in index) {
            packs[pack.name.toLowerCase()] = pack;
          }
          final prior = draft.extras.values
              .map((r) => r['pack'])
              .whereType<String>()
              .toSet();
          for (final id in prior) {
            final pack = index.where((p) => p.id == id).firstOrNull;
            if (pack == null) {
              draft.reconcile(id, []);
              continue;
            }
            await check(pack, select: false);
            if (!mounted) return;
          }
        }
      }
    } on Object {
      catalogue.offline = true;
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> check(PublisherPack pack, {required bool select}) async {
    if (select) {
      requested.add(pack.id);
      widget.onImporting?.call(true);
    }
    if (!checking.add(pack.id)) return;
    setState(() => notice = '');
    final draft = news!;
    final rows = await catalogue.feeds(draft.country, pack);
    if (!mounted) return;
    setState(() {
      checking.remove(pack.id);
      final shouldSelect = requested.remove(pack.id);
      widget.onImporting?.call(requested.isNotEmpty);
      if (rows == null) {
        notice = 'Community feeds unavailable. Try again later.';
        return;
      }
      checked.add(pack.id);
      draft.reconcile(pack.id, rows);
      final matches = draft.eligible.where((r) => r['pack'] == pack.id);
      if (shouldSelect) {
        draft.selected.addAll(matches.map(urlOf));
        if (matches.isEmpty) {
          notice = 'No additional approved feeds for this region.';
        }
      }
    });
    widget.onChange();
  }

  Future<void> custom() async {
    final row = await showDialog<SourceRow>(
      context: context,
      builder: (_) => _CustomSource(
        kind: news == null ? kind : null,
        selection: news?.selection,
      ),
    );
    if (!mounted || row == null) return;
    final url = urlOf(row);
    setState(() {
      notice = '';
      if (news case final NewsChoices draft) {
        if (!draft.add(row)) {
          notice = 'Already listed or unavailable.';
          return;
        }
        draft.selected.add(url);
      } else {
        final a = audio!;
        if (!a.allowed(Uri.parse(url)) || a.rows.any((r) => urlOf(r) == url)) {
          notice = 'Already listed or unavailable.';
          return;
        }
        a.toggle(row, true);
      }
      query = '';
      search.clear();
    });
    widget.onChange();
  }

  final search = TextEditingController();
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> open(String suffix) async {
    try {
      await widget.platform.openLink(Uri.parse('$communityHome/$suffix'));
    } on Object {
      if (mounted) setState(() => notice = 'Could not open GitHub.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final tint = setupTint(context);
    final ink = Theme.of(context).colorScheme.onSurface;
    final groups = <String, List<SourceRow>>{};
    final names = <String, String>{};
    void group(String key, String name, SourceRow row) {
      if (!name.toLowerCase().contains(query)) return;
      names[key] = name;
      groups.putIfAbsent(key, () => []).add(row);
    }

    if (news case final NewsChoices draft) {
      for (final row in draft.eligible) {
        final label = draft.publisher(row);
        group(
          row['custom'] == true ? urlOf(row) : label.toLowerCase(),
          label,
          row,
        );
      }
    } else {
      for (final row in audio!.rows.where((r) => r['kind'] == kind)) {
        group(urlOf(row), row['name']! as String, row);
      }
    }
    final keys = groups.keys.toList()
      ..sort(
        (a, b) => names[a]!.toLowerCase().compareTo(names[b]!.toLowerCase()),
      );
    bool selected(String key) => news == null
        ? audio!.selected(key)
        : groups[key]!.every((r) => news!.selected.contains(urlOf(r)));
    void toggle(String key, bool enable) {
      if (news case final NewsChoices draft) {
        final urls = groups[key]!.map(urlOf);
        if (enable) {
          draft.selected.addAll(urls);
        } else {
          draft.selected.removeAll(urls);
          requested.remove(packs[key]?.id);
          widget.onImporting?.call(requested.isNotEmpty);
        }
      } else {
        audio!.toggle(groups[key]!.first, enable);
      }
    }

    final count = keys.where(selected).length;
    final pending = packs.entries
        .where(
          (e) =>
              !groups.containsKey(e.key) &&
              e.key.contains(query) &&
              !checked.contains(e.value.id),
        )
        .map((e) => e.value)
        .toList();
    final small = Theme.of(context).textTheme.bodySmall;
    Widget download(PublisherPack pack) => IconButton(
      tooltip: 'Import eligible community feeds',
      icon: Icon(
        checking.contains(pack.id)
            ? Icons.hourglass_top_rounded
            : Icons.cloud_download_outlined,
        size: 20,
        color: tint,
      ),
      onPressed: checking.contains(pack.id)
          ? null
          : () => check(pack, select: true),
    );
    return SetupGlass(
      child: Material(
        color: Colors.transparent,
        child: ListView.builder(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.all(12),
          itemCount: keys.length + pending.length + 3,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (audio != null)
                    Wrap(
                      spacing: 5,
                      children: [
                        for (final entry in audioKinds.entries)
                          ChoiceChip(
                            label: Text(
                              entry.value,
                              style: const TextStyle(fontSize: 12),
                            ),
                            selected: kind == entry.key,
                            showCheckmark: false,
                            selectedColor: tint.withValues(alpha: .14),
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => setState(() => kind = entry.key),
                          ),
                      ],
                    ),
                  TextField(
                    controller: search,
                    onChanged: (s) =>
                        setState(() => query = s.trim().toLowerCase()),
                    decoration: InputDecoration(
                      hintText: news == null
                          ? 'Search sources'
                          : 'Search publishers',
                      prefixIcon: const Icon(Icons.search_rounded),
                      filled: true,
                      fillColor: ink.withValues(alpha: .055),
                      border: OutlineInputBorder(
                        borderSide: BorderSide.none,
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: custom,
                    icon: Icon(Icons.add, color: tint),
                    label: Text(
                      news == null
                          ? 'Add Custom Audio Source'
                          : 'Add Custom RSS Feed',
                      style: TextStyle(color: tint),
                    ),
                  ),
                  if (notice.isNotEmpty)
                    Text(notice, style: small)
                  else if (catalogue.offline)
                    Text(
                      'Community catalogue unavailable. Showing saved and built-in sources.',
                      style: small,
                    )
                  else if (loading)
                    Text('Checking community catalogue…', style: small),
                  Row(
                    children: [
                      Expanded(child: Text('$count selected')),
                      TextButton(
                        onPressed: keys.isEmpty
                            ? null
                            : () {
                                setState(() {
                                  for (final k in keys) {
                                    toggle(k, count != keys.length);
                                  }
                                });
                                widget.onChange();
                              },
                        child: Text(
                          count == keys.length && keys.isNotEmpty
                              ? 'Clear all'
                              : 'Select all',
                          style: TextStyle(color: tint),
                        ),
                      ),
                    ],
                  ),
                  if (keys.isEmpty && pending.isEmpty && !loading)
                    const Text('No matching sources'),
                ],
              );
            }
            if (index <= keys.length) {
              final k = keys[index - 1];
              final active = selected(k);
              final pack = packs[k];
              final rows = groups[k]!;
              final extra = rows.first['custom'] == true
                  ? 'Custom'
                  : rows.first['community'] == true
                  ? 'Community'
                  : null;
              return ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                minTileHeight: 50,
                title: Text(
                  names[k]!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                subtitle: news == null
                    ? extra == null
                          ? null
                          : Text(extra)
                    : Text(
                        rows.length == 1 ? '1 feed' : '${rows.length} feeds',
                      ),
                leading: Icon(
                  active ? Icons.check_circle_rounded : Icons.circle_outlined,
                  color: active ? tint : ink.withValues(alpha: .32),
                  size: 21,
                ),
                trailing: pack != null && !checked.contains(pack.id)
                    ? download(pack)
                    : null,
                onTap: () {
                  setState(() => toggle(k, !active));
                  widget.onChange();
                  if (!active && pack != null && !checked.contains(pack.id)) {
                    unawaited(check(pack, select: true));
                  }
                },
              );
            }
            if (index == keys.length + 1) {
              return pending.isEmpty
                  ? const SizedBox.shrink()
                  : const Padding(
                      padding: EdgeInsets.symmetric(vertical: 10),
                      child: Text(
                        'Community · Check regional availability',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    );
            }
            if (index < keys.length + pending.length + 2) {
              final pack = pending[index - keys.length - 2];
              return ListTile(
                dense: true,
                title: Text(pack.name),
                trailing: download(pack),
                onTap: () => check(pack, select: true),
              );
            }
            return Wrap(
              alignment: WrapAlignment.center,
              children: [
                for (final link in const {
                  'Discussions': 'discussions',
                  'Suggest a source': 'issues/new?template=suggest-feed.yml',
                  'Request removal': 'issues/new?template=removal-request.yml',
                }.entries)
                  TextButton(
                    onPressed: () => open(link.value),
                    child: Text(link.key, style: TextStyle(color: tint)),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _CustomSource extends StatefulWidget {
  const _CustomSource({this.kind, this.selection});
  final String? kind;
  final NewsSelection? selection;
  @override
  State<_CustomSource> createState() => _CustomSourceState();
}

class _CustomSourceState extends State<_CustomSource> {
  String name = '', url = '', topic = 'National';
  bool invalid = false;
  @override
  Widget build(BuildContext context) {
    final place = widget.selection;
    return AlertDialog(
      title: Text(
        place == null ? audioKinds[widget.kind]! : 'Add Custom RSS Feed',
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              onChanged: (s) => name = s,
              decoration: const InputDecoration(labelText: 'Name'),
              maxLength: 140,
            ),
            TextField(
              onChanged: (s) => url = s,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                labelText: widget.kind == 'radio'
                    ? 'HTTPS stream URL'
                    : 'HTTPS RSS URL',
              ),
            ),
            if (place != null)
              DropdownButton<String>(
                isExpanded: true,
                value: topic,
                items: [
                  for (final t in rssInterests)
                    DropdownMenuItem(value: t, child: Text(t)),
                ],
                onChanged: (v) => setState(() => topic = v!),
              ),
            const Text('Use a public source you have permission to access.'),
            if (invalid)
              const Text(
                'Enter a name and public HTTPS URL without credentials.',
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () {
            final uri = sourceUri(url.trim());
            if (uri == null || sourceName(name) == null) {
              setState(() => invalid = true);
              return;
            }
            Navigator.pop(context, <String, Object?>{
              'url': uri.toString(),
              'custom': true,
              if (place != null) ...{
                'publisher': name.trim(),
                'category': topic,
                'country': place.country,
                'province': topic == 'Local' ? place.province : '',
                'city': '',
                'grade': 'B',
                'low': false,
              } else ...{
                'name': name.trim(),
                'kind': widget.kind,
              },
            });
          },
          child: const Text('Add'),
        ),
      ],
    );
  }
}
