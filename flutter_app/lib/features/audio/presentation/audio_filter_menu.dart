import 'package:material_ui/material_ui.dart';

import '../../../core/theme/quickies_theme.dart';
import '../domain/audio_filter_options.dart';

class AudioFilterMenu extends StatelessWidget {
  const AudioFilterMenu({
    required this.selected,
    required this.onChanged,
    this.options = AudioFilterOptions.audioLanguages,
    this.title = 'Language',
    super.key,
  });

  final String title;
  final String selected;
  final List<AudioChoice> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final String selectedLabel =
        options
            .where((AudioChoice option) => option.code == selected)
            .firstOrNull
            ?.label ??
        'All';
    final bool active = selected.isNotEmpty;
    final String buttonText = active ? selectedLabel : '$title: All';

    return PopupMenuButton<String>(
      initialValue: selected,
      tooltip: title,
      position: PopupMenuPosition.under,
      offset: const Offset(0, 6),
      color: const Color(0xFF151518),
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      constraints: const BoxConstraints(
        minWidth: 172,
        maxWidth: 210,
        maxHeight: 280,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFF343434)),
      ),
      onSelected: onChanged,
      itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
        for (final AudioChoice option in options)
          PopupMenuItem<String>(
            value: option.code,
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    option.label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: option.code == selected
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: option.code == selected
                          ? Colors.white
                          : const Color(0xFFD0D5DD),
                    ),
                  ),
                ),
                if (option.code == selected)
                  const Icon(Icons.check, size: 16, color: QuickiesColors.red),
              ],
            ),
          ),
      ],
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF222222) : const Color(0xFF101012),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: active ? QuickiesColors.red : const Color(0xFF343434),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              buttonText,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, color: Colors.white),
            ),
            const SizedBox(width: 4),
            const Icon(Icons.arrow_drop_down, size: 18, color: Colors.white),
          ],
        ),
      ),
    );
  }
}
