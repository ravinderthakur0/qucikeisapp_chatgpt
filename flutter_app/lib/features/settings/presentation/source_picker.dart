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
  bool busy = false;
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
                onChange: () => setState(() => error = ''),
                onConfirm: save,
                busy: busy,
              ),
            ),
          ),
          if (error.isNotEmpty) Text(error),
        ],
      ),
    ),
  );
}

class SourcePicker extends StatefulWidget {
  const SourcePicker({
    super.key,
    this.news,
    this.audio,
    required this.platform,
    required this.onChange,
    this.onConfirm,
    this.busy = false,
  }) : assert((news == null) != (audio == null));
  final NewsChoices? news;
  final AudioChoices? audio;
  final PlatformServices platform;
  final VoidCallback onChange;
  final VoidCallback? onConfirm;
  final bool busy;
  @override
  State<SourcePicker> createState() => _SourcePickerState();
}

class _SourcePickerState extends State<SourcePicker> {
  String query = '', kind = 'radio', notice = '';
  bool loading = true, agreed = false;
  NewsChoices? get news => widget.news;
  AudioChoices? get audio => widget.audio;
  late final catalogue = CommunityCatalogue(
    news?.sources.http ?? audio!.radio.http,
    news?.sources.store ?? audio!.settings.store,
  );

  @override
  void initState() {
    super.initState();
    if (audio != null) unawaited(load());
  }

  Future<void> load() async {
    final draft = audio!;
    try {
      await draft.local();
      if (!mounted) return;
      setState(() {});
      final rows = await catalogue.audio().timeout(const Duration(seconds: 5));
      if (!mounted) return;
      if (rows != null) draft.reconcile(rows);
    } on Object {
      catalogue.offline = true;
    } finally {
      if (mounted) {
        setState(() => loading = false);
        widget.onChange();
      }
    }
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
      await widget.platform.openLink(
        Uri.parse(suffix.isEmpty ? communityHome : '$communityHome/$suffix'),
      );
    } on Object {
      if (mounted) setState(() => notice = 'Could not open GitHub.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final tint = setupTint(context);
    final ink = Theme.of(context).colorScheme.onSurface;
    final items =
        news?.options ??
        {
          for (final row in audio!.rows)
            if (row['kind'] == kind) urlOf(row): row,
        };
    String name(String key) =>
        (items[key]!['name'] ?? items[key]!['publisher'])! as String;
    final eligible = items.keys
        .where((k) => items[k]!['available'] != false)
        .toList();
    String detail(String key) {
      final row = items[key]!;
      if (row['custom'] == true) return 'Custom';
      if (news == null) return '';
      return [
        row['city'],
        row['province'],
        row['category'],
      ].whereType<String>().where((s) => s.isNotEmpty).join(' · ');
    }

    final keys =
        eligible
            .where(
              (key) =>
                  ('${name(key)} ${detail(key)}').toLowerCase().contains(query),
            )
            .toList()
          ..sort((a, b) {
            final preferred = news?.recommended;
            if (preferred != null &&
                preferred.contains(a) != preferred.contains(b)) {
              return preferred.contains(a) ? -1 : 1;
            }
            final order = name(a)
                .toLowerCase()
                .compareTo(name(b).toLowerCase());
            return order == 0 ? detail(a).compareTo(detail(b)) : order;
          });
    bool selected(String k) => news?.selected.contains(k) ?? audio!.selected(k);
    void toggle(String k, bool enabled) {
      if (news case final NewsChoices draft) {
        if (enabled) {
          draft.selected.add(k);
        } else {
          draft.selected.remove(k);
        }
      } else {
        audio!.toggle(items[k]!, enabled);
      }
    }

    final providers = audio == null
        ? const <String, String>{}
        : audioProviders[kind]!;
    final count =
        eligible.where(selected).length +
        providers.keys.where((key) => audio!.providers.contains(key)).length;
    final all = count == eligible.length + providers.length;
    void toggleAll(bool enable) {
      setState(() {
        for (final key in eligible) {
          toggle(key, enable);
        }
        if (!enable) {
          audio?.providers.removeAll(providers.keys);
        } else {
          audio?.providers.addAll(providers.keys);
        }
      });
      widget.onChange();
    }

    final small = Theme.of(context).textTheme.bodySmall;
    final unavailable = news?.offline ?? catalogue.offline;
    Widget choice(
      String label,
      bool enabled,
      bool active,
      VoidCallback tap, {
      String? detail,
    }) => ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      minTileHeight: 48,
      enabled: enabled,
      title: Text(
        label,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 16,
          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
      subtitle: detail == null ? null : Text(detail, style: small),
      leading: Icon(
        active ? Icons.check_circle_rounded : Icons.circle_outlined,
        color: active ? tint : ink.withValues(alpha: .32),
        size: 21,
      ),
      onTap: enabled ? tap : null,
    );
    final hasSelection = news?.selected.isNotEmpty ?? audio!.hasSelection;
    final ready = !widget.busy && (audio == null || !loading);
    final hadSelection =
        news?.saved.isNotEmpty ??
        (audio!.manual.isNotEmpty ||
            (audio!.settings.audioChoices['imports'] as List?)?.isNotEmpty ==
                true ||
            (audio!.settings.audioChoices['providers'] as List?)?.isNotEmpty ==
                true);
    final list = SetupGlass(
      child: Material(
        color: Colors.transparent,
        child: ListView.builder(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.all(12),
          itemCount: keys.length + 2,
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
                  else if (unavailable)
                    Text(
                      'Catalogue offline. Saved and custom sources are available.',
                      style: small,
                    )
                  else if (audio != null && loading)
                    Text('Checking community catalogue…', style: small),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('$count selected', style: small),
                      for (final enable in [true, false])
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: tint,
                            textStyle: small?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                          ),
                          onPressed:
                              (audio != null && loading) ||
                                  (enable ? all : count == 0)
                              ? null
                              : () => toggleAll(enable),
                          child: Text(enable ? 'Select All' : 'Deselect All'),
                        ),
                    ],
                  ),
                  if (widget.onConfirm != null) ...[
                    ExpansionTile(
                      dense: true,
                      tilePadding: EdgeInsets.zero,
                      childrenPadding: const EdgeInsets.only(bottom: 4),
                      title: Text(
                        'Source Information & Usage Terms',
                        style: small?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      children: [
                        Text(sourceTerms, style: small),
                        TextButton.icon(
                          onPressed: () => open(''),
                          icon: const Icon(Icons.open_in_new_rounded, size: 16),
                          label: const Text('GitHub community directory'),
                        ),
                      ],
                    ),
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      activeColor: tint,
                      title: Text(
                        'I have read and agree to the source usage terms.',
                        style: small,
                      ),
                      value: agreed,
                      onChanged: (value) =>
                          setState(() => agreed = value == true),
                    ),
                  ],
                  for (final provider in providers.entries)
                    if (provider.value.toLowerCase().contains(query))
                      choice(
                        provider.value,
                        true,
                        audio!.providers.contains(provider.key),
                        () {
                          setState(() {
                            if (!audio!.providers.add(provider.key)) {
                              audio!.providers.remove(provider.key);
                            }
                          });
                          widget.onChange();
                        },
                        detail: provider.key == kind
                            ? 'Search worldwide with Cloudflare'
                            : 'Optional search provider',
                      ),
                  if (keys.isEmpty &&
                      (news != null || !loading) &&
                      !providers.values.any(
                        (v) => v.toLowerCase().contains(query),
                      ))
                    const Text('No matching sources'),
                ],
              );
            }
            if (index <= keys.length) {
              final key = keys[index - 1];
              final active = selected(key);
              final subtitle = detail(key);
              return choice(name(key), true, active, () {
                setState(() => toggle(key, !active));
                widget.onChange();
              }, detail: subtitle.isEmpty ? null : subtitle);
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
    if (widget.onConfirm == null) return list;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: list),
        if (!hasSelection && ready)
          TextButton(
            onPressed: widget.onConfirm,
            child: Text(
              hadSelection ? 'Save empty selection' : 'Skip for now',
              style: TextStyle(color: tint),
            ),
          )
        else
          const SizedBox(height: 12),
        FilledButton(
          onPressed: ready && agreed && hasSelection ? widget.onConfirm : null,
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xffa71313),
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(52),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
          ),
          child: Text(widget.busy ? 'Preparing…' : 'Download Selected Sources'),
        ),
      ],
    );
  }
}

const sourceTerms = '''Quickies is an independent RSS reader and discovery platform that allows users to import publicly accessible third-party RSS feeds and streaming links from a community-maintained directory.

Quickies does not claim ownership of third-party content. Articles, images, trademarks, audio and other materials remain the property of their respective rights holders.

Public availability does not imply unrestricted permission to use, reproduce or redistribute content. Users should review applicable publisher terms before importing or using sources.

Sources are imported at the user's request. Quickies is not affiliated with or endorsed by the listed publishers unless expressly stated.

Sources may be removed or restricted in response to applicable legal requirements or valid rights-holder requests.''';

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
