import 'package:material_ui/material_ui.dart';

import '../../../core/platform/platform_services.dart';
import '../data/travel_repository.dart';

class TravelCard extends StatefulWidget {
  const TravelCard({
    required this.repository,
    required this.location,
    required this.platform,
    super.key,
  });

  final TravelRepository repository;
  final LocationReading location;
  final PlatformServices platform;

  @override
  State<TravelCard> createState() => _TravelCardState();
}

class _TravelCardState extends State<TravelCard> {
  Future<List<TravelUpdate>>? _updates;
  bool _visible = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible && !_visible) {
      _updates = widget.repository.updates(widget.location);
    }
    _visible = visible;
  }

  @override
  void didUpdateWidget(TravelCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_visible &&
        (oldWidget.location.latitude != widget.location.latitude ||
            oldWidget.location.longitude != widget.location.longitude)) {
      _updates = widget.repository.updates(widget.location);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<TravelUpdate>>(
    future: _updates,
    builder: (context, snapshot) {
      final rows = snapshot.data ?? [];
      if (!_visible || rows.isEmpty) return const SizedBox.shrink();
      final dates = MaterialLocalizations.of(context);
      return ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: const Text('Travel & Transit'),
        subtitle: const Text('View Local Updates'),
        onExpansionChanged: (expanded) {
          if (expanded) {
            setState(
              () => _updates = widget.repository.updates(widget.location),
            );
          }
        },
        children: [
          for (final row in rows)
            if (row.arrival?.isAfter(DateTime.now()) ?? true)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  row.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  [
                    row.detail,
                    if (row.detail != row.source) row.source,
                  ].where((value) => value.isNotEmpty).join(' · '),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: switch (row.arrival) {
                  final arrival? => Text(
                    dates.formatTimeOfDay(TimeOfDay.fromDateTime(arrival)),
                  ),
                  null => const Icon(Icons.open_in_new, size: 16),
                },
                onTap: row.link == null
                    ? null
                    : () => widget.platform.openLink(row.link!),
              ),
        ],
      );
    },
  );
}
