import 'package:material_ui/material_ui.dart';

import '../data/economy_repository.dart';

class EconomyCard extends StatefulWidget {
  const EconomyCard({required this.repository, super.key});
  final EconomyRepository repository;

  @override
  State<EconomyCard> createState() => _EconomyCardState();
}

class _EconomyCardState extends State<EconomyCard> {
  late Future<List<EconomyReading>> _readings;
  bool _visible = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible && !_visible) _readings = widget.repository.read();
    _visible = visible;
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    return FutureBuilder<List<EconomyReading>>(
      future: _readings,
      builder: (context, snapshot) {
        final rows = snapshot.data ?? [];
        if (rows.isEmpty) return const SizedBox.shrink();
        final dates = MaterialLocalizations.of(context);
        return ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Economy at a Glance'),
          subtitle: const Text('Selected Canadian economic indicators'),
          children: [
            for (final row in rows)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text('${row.label}  ${row.value}'),
                subtitle: Text(
                  '${row.context} · ${row.context.startsWith('Statistics Canada') ? dates.formatMonthYear(row.period) : dates.formatShortDate(row.period)}',
                ),
              ),
          ],
        );
      },
    );
  }
}
