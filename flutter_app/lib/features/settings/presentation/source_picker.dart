import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/platform/platform_services.dart';
import '../../news/data/news_sources.dart';
import '../data/community_catalogue.dart';
import '../data/source_choices.dart';
import '../data/reader_settings.dart';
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
  int page = 0;
  void back() {
    if (!busy) Navigator.pop(context);
  }

  String error = '';
  Future<void> save() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await widget.choices.save(kind: audioKinds.keys.elementAt(page));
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
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      body: SetupCanvas(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  BackButton(onPressed: back),
                  Expanded(
                    child: Text(
                      'Audio Sources',
                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -.8,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  for (final (i, title) in audioKinds.values.indexed)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: TextButton(
                          onPressed: busy || page == i
                              ? null
                              : () => setState(() {
                                  page = i;
                                  error = '';
                                }),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            foregroundColor: Theme.of(context)
                                .colorScheme
                                .onSurface,
                            disabledForegroundColor: setupTint(context),
                            backgroundColor: page == i
                                ? setupTint(context).withValues(alpha: .14)
                                : null,
                          ),
                          child: FittedBox(
                            child: Text(
                              title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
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
                  key: ValueKey(page),
                  kind: audioKinds.keys.elementAt(page),
                  audio: widget.choices,
                  platform: widget.platform,
                  onChange: () => setState(() => error = ''),
                  managing: true,
                  onConfirm: save,
                  busy: busy,
                ),
              ),
            ),
            if (error.isNotEmpty) Text(error),
          ],
        ),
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
    this.kind = 'radio',
    this.embedded = false,
    this.managing = false,
    this.busy = false,
  }) : assert((news == null) != (audio == null));
  final NewsChoices? news;
  final String kind;
  final AudioChoices? audio;
  final PlatformServices platform;
  final VoidCallback onChange;
  final VoidCallback? onConfirm;
  final bool managing, busy, embedded;
  @override
  State<SourcePicker> createState() => _SourcePickerState();
}

class _SourcePickerState extends State<SourcePicker> {
  String query = '', notice = '';
  String get kind => widget.kind;
  final expanded = <String>{};
  bool otherExpanded = false;

  String progress = 'Checking community catalogue…';
  bool loading = true, agreed = false, accepting = false;
  ReaderSettings get settings => news?.settings ?? audio!.settings;

  Future<void> confirm() async {
    if (accepting || widget.busy) return;
    if (!settings.sourceTermsAccepted) {
      if (!agreed) return;
      setState(() => accepting = true);
      try {
        await settings.acceptSourceTerms();
      } catch (_) {
        if (mounted) {
          setState(
            () => notice = 'Could not save your agreement. Please try again.',
          );
        }
        return;
      } finally {
        if (mounted) setState(() => accepting = false);
      }
    }
    if (mounted) widget.onConfirm?.call();
  }

  NewsChoices? get news => widget.news;
  AudioChoices? get audio => widget.audio;
  late final catalogue = CommunityCatalogue(
    news?.sources.http ?? audio!.radio.http,
    news?.sources.store ?? audio!.settings.store,
  );

  @override
  void initState() {
    super.initState();
    if (widget.embedded) {
      loading = false;
    } else if (audio != null) {
      unawaited(load());
    }
  }

  Future<void> load() async {
    final draft = audio!;
    try {
      await draft.local();
      _audioRows = null;
      if (!mounted) return;
      setState(() {});
      final rows = await catalogue.audio(kind, () => !mounted, (loaded, total) {
        if (mounted && (loaded == 1 || loaded % 5 == 0)) {
          setState(() => progress = 'Loading sources · $loaded/$total');
        }
      });
      if (!mounted) return;
      if (rows != null) {
        _audioRows = null;
        _labels.clear();
        _searchWords.clear();
        draft.reconcile(rows, kind: kind, partial: catalogue.partialAudio);
        if (catalogue.partialAudio) {
          notice = 'Some sources could not load. Saved choices are kept.';
        }
      }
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
        _audioRows = null;
      }
      query = '';
      search.clear();
    });
    widget.onChange();
  }

  Map<String, SourceRow>? _audioRows;
  final _labels = <String, String>{};
  final _searchWords = <String, String>{};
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

  Future<void> information(SourceRow row, String title, String detail) async {
    Uri? link = sourceUri(row['url']);
    if (link == null && news != null && row['pack'] is String) {
      final feeds = await catalogue.feeds(news!.country, (
        id: row['pack']! as String,
        name: title,
      ));
      final match = feeds
          ?.where((r) => news!.keyFor(r) == news!.keyFor(row))
          .firstOrNull;
      link = sourceUri(match?['url']);
    }
    if (!mounted) return;
    final uri = link;
    final tint = setupTint(context);
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(
          title,
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (detail.isNotEmpty)
                Text(detail, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 12),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: .07),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: SelectableText(
                    uri?.toString() ?? 'Link unavailable offline.',
                    style: TextStyle(fontSize: 14, color: tint),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (uri != null)
            TextButton.icon(
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: const Text('Open link'),
              onPressed: () async {
                try {
                  await widget.platform.openLink(uri);
                } on Object {
                  if (mounted) {
                    setState(() => notice = 'Unable to open this source.');
                  }
                }
              },
            ),
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tint = setupTint(context);
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onSurface;
    final small = theme.textTheme.bodySmall;
    final filters = audio?.radio.filters;
    final items = news != null
        ? {
            for (final entry in news!.options.entries)
              if (news!.includes(entry.value)) entry.key: entry.value,
          }
        : (_audioRows ??= {
            for (final row in audio!.rows)
              if (row['kind'] == kind) urlOf(row): row,
          });
    String name(String key) =>
        (items[key]!['name'] ?? items[key]!['publisher'])! as String;
    bool selected(String key) =>
        news?.selected.contains(key) ?? audio!.selected(key);
    void toggle(Iterable<String> keys, bool value) {
      setState(() {
        if (news != null) {
          if (value) {
            news!.selected.addAll(keys);
          } else {
            news!.selected.removeAll(keys);
          }
        } else {
          for (final key in keys) {
            audio!.toggle(items[key]!, value);
          }
        }
      });
      widget.onChange();
    }

    final countries = <String, String>{}, languages = <String, String>{};
    String country(SourceRow r) {
      final code = r['country'] as String? ?? '';
      return countries.putIfAbsent(
        code,
        () => filters?.countryLabel(code) ?? code,
      );
    }

    String language(SourceRow r) {
      final code = r['language'] as String? ?? '';
      return languages.putIfAbsent(
        code,
        () => filters?.languageLabel(code) ?? code,
      );
    }

    String detail(SourceRow row) {
      if (row['custom'] == true) return 'Custom';
      return (news != null
              ? [row['city'], row['province'], row['category']]
              : [country(row), language(row), row['category']])
          .whereType<String>()
          .where((s) => s.isNotEmpty)
          .join(' · ');
    }

    String group(SourceRow r, bool optional) {
      if (r['custom'] == true) return 'Custom sources';
      if (news != null) {
        if (optional) return r['province']! as String;
        if (r['category'] == 'Local') {
          return 'Local News';
        }
        final category = r['category'] as String? ?? 'National';
        return const {'National', 'World', 'Trending'}.contains(category)
            ? 'National & world'
            : category;
      }
      final label = switch (kind) {
        'radio' =>
          country(r) == 'UN' || country(r).isEmpty
              ? 'Other Countries'
              : country(r),
        'brief' => language(r),
        _ => r['category'] as String? ?? '',
      };
      return label.isEmpty ? 'More sources' : label;
    }

    final main = <String, List<String>>{}, extra = <String, List<String>>{};
    final primary = <String>[];
    int count = 0;
    for (final entry in items.entries) {
      final row = entry.value;
      if (row['available'] == false) continue;
      final optional =
          news != null && row['custom'] != true && !news!.nearby(row);
      if (!optional) primary.add(entry.key);
      if (selected(entry.key)) count++;
      final label = _labels[entry.key] ??= group(row, optional);
      if (query.isNotEmpty &&
          !(_searchWords[entry.key] ??= [
            name(entry.key),
            label,
            detail(row),
            row['publisher'],
          ].join(' ').toLowerCase()).contains(query)) {
        continue;
      }
      (optional ? extra : main).putIfAbsent(label, () => []).add(entry.key);
    }
    final ready = !accepting && !widget.busy && (audio == null || !loading);
    final all = primary.isNotEmpty && primary.every(selected);
    final rows = <Widget Function()>[];
    Widget entryTile(String key) {
      final row = items[key]!, active = selected(key);
      final label = name(key), subtitle = detail(row);
      return ListTile(
        dense: true,
        minTileHeight: 48,
        horizontalTitleGap: 8,
        minLeadingWidth: 22,
        contentPadding: const EdgeInsets.only(left: 6),
        leading: Icon(
          active ? Icons.check_circle_rounded : Icons.circle_outlined,
          color: active ? tint : ink.withValues(alpha: .38),
          size: 21,
        ),
        title: Text(
          label,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 15,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        subtitle: subtitle.isEmpty
            ? null
            : Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: small,
              ),
        trailing: IconButton(
          tooltip: 'Source information',
          icon: Icon(Icons.info_outline_rounded, size: 19, color: tint),
          onPressed: () => information(row, label, subtitle),
        ),
        onTap: () => toggle([key], !active),
      );
    }

    void addGroups(Map<String, List<String>> groups, {bool optional = false}) {
      int rank(String label) => label == 'Local News'
          ? 0
          : label == 'National & world'
          ? 1
          : 2;
      final labels = groups.keys.toList()
        ..sort(
          (a, b) => rank(a) != rank(b)
              ? rank(a).compareTo(rank(b))
              : a.toLowerCase().compareTo(b.toLowerCase()),
        );
      for (final label in labels) {
        final keys = groups[label]!;
        final id = '$optional:$label';
        final n = keys.where(selected).length;
        final show = expanded.contains(id) || query.isNotEmpty;
        if (query.isEmpty) {
          rows.add(
            () => ListTile(
              contentPadding: EdgeInsets.zero,
              minLeadingWidth: 28,
              horizontalTitleGap: 6,
              dense: true,
              minTileHeight: 42,
              visualDensity: VisualDensity.compact,
              leading: IconButton(
                tooltip: n == keys.length ? 'Deselect $label' : 'Select $label',
                onPressed: () => toggle(keys, n != keys.length),
                icon: Icon(
                  n == 0
                      ? Icons.circle_outlined
                      : n == keys.length
                      ? Icons.check_circle_rounded
                      : Icons.remove_circle_outline_rounded,
                  color: n == 0 ? ink.withValues(alpha: .38) : tint,
                  size: 21,
                ),
              ),
              title: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$n/${keys.length}',
                    style: small?.copyWith(color: n > 0 ? tint : null),
                  ),
                  Icon(
                    show
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 20,
                  ),
                ],
              ),
              onTap: () => setState(() {
                if (!expanded.add(id)) expanded.remove(id);
              }),
            ),
          );
        }
        if (show) {
          if (query.isEmpty) {
            keys.sort(
              (a, b) => name(a).toLowerCase().compareTo(name(b).toLowerCase()),
            );
          }
          for (final key in keys) {
            rows.add(() => entryTile(key));
          }
        }
      }
    }

    addGroups(main);
    if (extra.isNotEmpty) {
      final label = switch (news!.country) {
        'US' || 'IN' || 'AU' => 'Other states',
        'CA' => 'Other provinces',
        _ => 'Other regions',
      };
      rows.add(
        () => ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
          ),
          subtitle: Text(
            'Optional. Add more anytime in Settings.',
            style: small,
          ),
          trailing: Icon(
            otherExpanded || query.isNotEmpty
                ? Icons.expand_less_rounded
                : Icons.expand_more_rounded,
          ),
          onTap: () => setState(() => otherExpanded = !otherExpanded),
        ),
      );
      if (otherExpanded || query.isNotEmpty) addGroups(extra, optional: true);
    }
    final description = news != null
        ? [
            rssCountries[news!.country],
            news!.selection.province,
            ...news!.selection.cities,
          ].whereType<String>().join(' · ')
        : switch (kind) {
            'radio' => 'Find a live station anywhere in the world.',
            'brief' => 'Catch up in minutes, in your language.',
            _ => 'Choose the shows you want to follow.',
          };
    final list = SetupGlass(
      child: Material(
        color: Colors.transparent,
        child: ListView.builder(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.all(12),
          itemCount: rows.length + 2,
          itemBuilder: (context, i) {
            if (i == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    description,
                    style: small,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: search,
                          onChanged: (s) =>
                              setState(() => query = s.trim().toLowerCase()),
                          decoration: InputDecoration(
                            hintText: 'Search sources',
                            isDense: true,
                            prefixIcon: const Icon(Icons.search_rounded),
                            filled: true,
                            fillColor: ink.withValues(alpha: .055),
                            border: OutlineInputBorder(
                              borderSide: BorderSide.none,
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: news != null
                            ? 'Add Custom RSS Feed'
                            : 'Add Custom Audio Source',
                        icon: Icon(
                          Icons.add_circle_outline_rounded,
                          color: tint,
                        ),
                        onPressed: custom,
                      ),
                    ],
                  ),
                  if (notice.isNotEmpty)
                    Text(notice, style: small)
                  else if (news?.offline ?? catalogue.offline)
                    Text(
                      'Catalogue offline. Saved and custom sources are available.',
                      style: small,
                    )
                  else if (audio != null && loading)
                    Text(progress, style: small),
                  if (!widget.embedded)
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: tint,
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                          ),
                          onPressed: !ready || primary.isEmpty && count == 0
                              ? null
                              : () => toggle(
                                  all || primary.isEmpty ? items.keys : primary,
                                  !all && primary.isNotEmpty,
                                ),
                          icon: Icon(
                            all
                                ? Icons.check_box_rounded
                                : count > 0
                                ? Icons.indeterminate_check_box_rounded
                                : Icons.check_box_outline_blank_rounded,
                            size: 20,
                          ),
                          label: Text(
                            all || primary.isEmpty && count > 0
                                ? 'Deselect All'
                                : 'Select All',
                            style: small?.copyWith(
                              color: tint,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          '$count selected',
                          style: small?.copyWith(
                            color: tint,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  if (!widget.embedded)
                    Text(
                      news != null
                          ? count == 0
                                ? 'Choose at least one feed or add your own with +.'
                                : 'Choose several feeds per interest for more stories.'
                          : count == 0
                          ? 'Choose sources now or add them later in Settings.'
                          : 'Select more sources for a wider choice.',
                      style: small?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  if (widget.onConfirm != null &&
                      !settings.sourceTermsAccepted) ...[
                    _Terms(
                      platform: widget.platform,
                      agreed: agreed,
                      onChanged: accepting
                          ? null
                          : (v) => setState(() => agreed = v == true),
                    ),
                  ],
                  if (rows.isEmpty && ready) const Text('No matching sources'),
                ],
              );
            }
            if (i <= rows.length) return rows[i - 1]();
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
    final hasSelection = count > 0;
    final hadSelection =
        news?.saved.isNotEmpty ??
        (audio!.settings.audioChoices['imports'] is List &&
            (audio!.settings.audioChoices['imports'] as List)
                .whereType<SourceRow>()
                .any((r) => r['kind'] == kind));
    if (widget.onConfirm == null) return list;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: list),
        if (!hasSelection &&
            !widget.managing &&
            !accepting &&
            (audio != null ||
                (items.isEmpty &&
                    news!.options.isEmpty &&
                    !news!.settings.setupComplete)) &&
            (ready || audio != null && !hadSelection && !widget.busy))
          TextButton(
            onPressed: widget.onConfirm,
            child: Text(
              news != null
                  ? 'Continue without news'
                  : hadSelection
                  ? 'Save empty selection'
                  : 'Skip for now',
              style: TextStyle(color: tint),
            ),
          )
        else
          const SizedBox(height: 12),
        FilledButton(
          onPressed:
              ready &&
                  (((agreed || settings.sourceTermsAccepted) && hasSelection) ||
                      (widget.managing && !hasSelection && hadSelection))
              ? (hasSelection ? confirm : widget.onConfirm)
              : null,
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xffa71313),
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(52),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
          ),
          child: Text(
            widget.busy
                ? 'Preparing…'
                : widget.managing
                ? 'Save Changes'
                : 'Download Selected Sources',
          ),
        ),
      ],
    );
  }
}

class _Terms extends StatelessWidget {
  const _Terms({
    required this.platform,
    required this.agreed,
    required this.onChanged,
  });
  final PlatformServices platform;
  final bool agreed;
  final ValueChanged<bool?>? onChanged;
  @override
  Widget build(BuildContext context) {
    final tint = setupTint(context);
    final small = Theme.of(context).textTheme.bodySmall;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 6),
        ExpansionTile(
          dense: true,
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 4),
          title: Text(
            'Source Terms & Conditions',
            style: small?.copyWith(fontWeight: FontWeight.w700),
          ),
          visualDensity: VisualDensity.compact,
          children: [
            Text(sourceTerms, style: small),
            TextButton.icon(
              onPressed: () => platform
                  .openLink(Uri.parse(communityHome))
                  .catchError((_) {}),
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: const Text('GitHub community directory'),
            ),
          ],
        ),
        CheckboxListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          visualDensity: VisualDensity.compact,
          controlAffinity: ListTileControlAffinity.leading,
          activeColor: tint,
          title: Text(
            'I agree to the source terms for all four services.',
            style: small,
          ),
          value: agreed,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

const sourceTerms = '''These terms apply to RSS news feeds, radio stations, news briefs and podcasts, including custom sources. You decide which sources to import. You can change your selections in Settings. Agreeing does not select any source.

Quickies is an independent RSS reader and discovery platform that allows users to import publicly accessible third-party RSS feeds and streaming links from a community-maintained directory.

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

class ContentSources extends StatefulWidget {
  const ContentSources({
    super.key,
    required this.news,
    required this.audio,
    required this.platform,
    required this.onChange,
    required this.onConfirm,
    required this.busy,
  });
  final NewsChoices news;
  final AudioChoices audio;
  final PlatformServices platform;
  final VoidCallback onChange, onConfirm;
  final bool busy;

  @override
  State<ContentSources> createState() => _ContentSourcesState();
}

class _ContentSourcesState extends State<ContentSources> {
  static const titles = {
    'news': 'News Sources',
    'radio': 'Radio Stations',
    'brief': 'News Briefs',
    'podcast': 'Podcasts',
  };
  static const icons = [
    Icons.newspaper_rounded,
    Icons.radio_rounded,
    Icons.headphones_rounded,
    Icons.mic_rounded,
  ];
  final totals = <String, int>{}, counts = <String, int>{};
  final partial = <String>{};
  String? expanded;
  String progress = 'Checking saved sources…';
  bool agreed = false, accepting = false, localReady = false;
  bool reminded = false;
  String error = '';
  NewsChoices get news => widget.news;
  AudioChoices get audio => widget.audio;
  Iterable<String> get feeds =>
      news.eligible.where((k) => news.includes(news.options[k]!));
  Iterable<SourceRow> get sounds =>
      audio.rows.where((r) => r['available'] != false);

  void count(String kind) {
    if (kind == 'news') {
      totals[kind] = feeds.length;
      counts[kind] = feeds.where(news.selected.contains).length;
    } else {
      int n = 0, picked = 0;
      for (final row in sounds) {
        if (row['kind'] != kind) continue;
        n++;
        if (audio.selected(urlOf(row))) picked++;
      }
      totals[kind] = n;
      counts[kind] = picked;
    }
  }

  @override
  void initState() {
    super.initState();
    count('news');
    if (news.offline) partial.add('news');
    unawaited(load());
  }

  Future<void> load() async {
    final directory = CommunityCatalogue(
      audio.radio.http,
      audio.settings.store,
    );
    try {
      await audio.local();
    } catch (_) {
      partial.addAll(audioKinds.keys);
    }
    if (!mounted) return;
    localReady = true;
    // Keep the catalogue's four-worker limit across all audio sections.
    for (final kind in audioKinds.keys) {
      if (!mounted) return;
      final label = titles[kind]!;
      setState(() => progress = 'Loading $label…');
      try {
        final rows = await directory.audio(kind, () => !mounted, (done, total) {
          if (mounted) {
            setState(() => progress = '$label · $done of $total packs checked');
          }
        });
        if (!mounted) return;
        if (rows == null || directory.partialAudio) partial.add(kind);
        if (rows != null) {
          audio.reconcile(rows, kind: kind, partial: directory.partialAudio);
        }
      } catch (_) {
        partial.add(kind);
      }
      if (!mounted) return;
      count(kind);
    }
    setState(() => progress = '');
  }

  void selectAll(bool enable) {
    if (enable) {
      news.selected.addAll(feeds);
    } else {
      news.selected.removeAll(feeds.toList());
    }
    for (final row in sounds) {
      audio.toggle(row, enable);
    }
    setState(() {
      for (final k in titles.keys) {
        counts[k] = enable ? totals[k]! : 0;
      }
    });
    widget.onChange();
  }

  Future<void> confirm() async {
    if (accepting || widget.busy) return;
    if (!news.settings.sourceTermsAccepted) {
      if (!agreed) return;
      setState(() => accepting = true);
      try {
        await news.settings.acceptSourceTerms();
      } catch (_) {
        if (mounted) {
          setState(() => error = 'Could not save your agreement. Try again.');
        }
        return;
      } finally {
        if (mounted) setState(() => accepting = false);
      }
    }
    if (mounted) widget.onConfirm();
  }

  @override
  Widget build(BuildContext context) {
    final tint = setupTint(context);
    final small = Theme.of(context).textTheme.bodySmall;
    final total = totals.values.fold(0, (a, b) => a + b);
    final selected = counts.values.fold(0, (a, b) => a + b);
    final all = total > 0 && total == selected;
    final loading = progress.isNotEmpty;
    final busy = widget.busy || accepting;
    final ready = localReady && !busy &&
        (agreed || news.settings.sourceTermsAccepted);
    final sparse = !all && (selected == 0 || titles.keys.any((kind) {
      final available = totals[kind];
      return available == null || counts[kind]! < available.clamp(0, 10);
    }));
    final showHint = reminded && sparse && !busy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SetupGlass(
            child: Material(
              color: Colors.transparent,
              child: ListView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      TextButton.icon(
                        onPressed: loading || busy || total == 0
                            ? null
                            : () => selectAll(!all),
                        style: TextButton.styleFrom(foregroundColor: tint),
                        icon: Icon(
                          all
                              ? Icons.check_circle_rounded
                              : selected > 0
                              ? Icons.remove_circle_outline_rounded
                              : Icons.circle_outlined,
                          size: 21,
                        ),
                        label: Text(all ? 'Deselect All' : 'Select All'),
                      ),
                      Text('$selected selected', style: small),
                    ],
                  ),
                  Text(
                    'Choose more sources for variety, or tap Select All.',
                    style: small,
                  ),
                  if (loading || busy) ...[
                    const SizedBox(height: 6),
                    const LinearProgressIndicator(minHeight: 2),
                    Text(
                      busy ? 'Preparing $selected selected sources…' : progress,
                      style: small,
                    ),
                  ],
                  for (final (i, k) in titles.keys.indexed) ...[
                    const Divider(height: 6),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      horizontalTitleGap: 10,
                      leading: Icon(icons[i], color: tint, size: 22),
                      title: Text(
                        titles[k]!,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        totals.containsKey(k)
                            ? "${counts[k]} of ${totals[k]} selected${partial.contains(k) ? ' · limited' : ''}"
                            : 'Loading…',
                        style: small,
                      ),
                      trailing: Icon(
                        expanded == k
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                      ),
                      onTap: !totals.containsKey(k) || busy
                          ? null
                          : () => setState(
                              () => expanded = expanded == k ? null : k,
                            ),
                    ),
                    if (expanded == k)
                      SizedBox(
                        height: 340,
                        child: SourcePicker(
                          key: ValueKey(k),
                          embedded: true,
                          kind: k,
                          news: k == 'news' ? news : null,
                          audio: k == 'news' ? null : audio,
                          platform: widget.platform,
                          onChange: () {
                            setState(() => count(k));
                            widget.onChange();
                          },
                        ),
                      ),
                  ],
                  if (!news.settings.sourceTermsAccepted)
                    _Terms(
                      platform: widget.platform,
                      agreed: agreed,
                      onChanged: busy
                          ? null
                          : (v) => setState(() => agreed = v == true),
                    ),
                  if (error.isNotEmpty) Text(error),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (showHint)
          Semantics(
            liveRegion: true,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: const Color(0x25ffb300),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                selected == 0
                    ? 'No sources selected. You can add them later in Settings.'
                    : 'Add more for variety. Sections without sources will be empty.',
                style: small?.copyWith(
                  color: Theme.of(context).brightness == Brightness.dark
                      ? const Color(0xffffd680)
                      : const Color(0xff794700),
                ),
              ),
            ),
          ),
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.0, end: reminded ? 1.0 : 0.0),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 300),
          builder: (context, t, child) => Transform.translate(
            offset: Offset(shake.transform(t), 0),
            child: child,
          ),
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xffa71313),
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(52),
            ),
            onPressed: !ready
                ? null
                : sparse && !reminded
                ? () => setState(() => reminded = true)
                : confirm,
            child: Text(
              busy
                  ? 'Preparing…'
                  : !showHint
                  ? 'Download Selected Sources'
                  : selected == 0
                  ? 'Continue without sources'
                  : 'Continue with selection',
            ),
          ),
        ),
      ],
    );
  }

  static final shake = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 0.0, end: -4.0), weight: 1),
    TweenSequenceItem(tween: Tween(begin: -4.0, end: 4.0), weight: 2),
    TweenSequenceItem(tween: Tween(begin: 4.0, end: 0.0), weight: 1),
  ]);
}
