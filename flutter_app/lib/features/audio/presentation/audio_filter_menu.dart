import 'package:material_ui/material_ui.dart';

import '../domain/audio_filter_options.dart';

class AudioFilterMenu extends StatelessWidget {
  const AudioFilterMenu({
    required this.title,
    required this.selected,
    required this.groups,
    required this.onChanged,
    this.shortcuts = const <AudioChoice>[],
    super.key,
  });

  final String title;
  final String selected;
  final Map<String, List<AudioChoice>> groups;
  final List<AudioChoice> shortcuts;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final Iterable<AudioChoice> options = <AudioChoice>[...shortcuts, for (final List<AudioChoice> group in groups.values) ...group];
    final String label = options.where((AudioChoice option) => option.code == selected).firstOrNull?.label ?? title;
    final bool active = selected.isNotEmpty;
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.white,
        backgroundColor: active ? const Color(0xFF222222) : const Color(0xFF101012),
        side: BorderSide(color: active ? const Color(0xFFB80000) : const Color(0xFF343434)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        minimumSize: const Size(0, 34),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: () async {
        final String? result = await showModalBottomSheet<String>(
          context: context,
          isScrollControlled: true,
          builder: (BuildContext context) => SafeArea(
            child: FractionallySizedBox(
              heightFactor: .72,
              child: ListView(
                children: <Widget>[
                  ListTile(title: Text(title, style: Theme.of(context).textTheme.titleLarge)),
                  _option(context, const AudioChoice('', 'All')),
                  for (final AudioChoice item in shortcuts) _option(context, item),
                  for (final MapEntry<String, List<AudioChoice>> group in groups.entries)
                    ExpansionTile(
                      title: Text(group.key),
                      children: <Widget>[for (final AudioChoice item in group.value) _option(context, item)],
                    ),
                ],
              ),
            ),
          ),
        );
        if (result != null && context.mounted) onChanged(result);
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(label, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
          const SizedBox(width: 4),
          const Icon(Icons.arrow_drop_down, size: 18),
        ],
      ),
    );
  }

  Widget _option(BuildContext context, AudioChoice option) => ListTile(
    dense: true,
    title: Text(option.label),
    selected: option.code == selected,
    trailing: option.code == selected ? const Icon(Icons.check) : null,
    onTap: () => Navigator.pop(context, option.code),
  );
}
