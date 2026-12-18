import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../../core/platform/platform_services.dart';
import '../../settings/data/reader_settings.dart';

class MarketTileItem {
  const MarketTileItem({
    required this.symbol,
    required this.name,
    this.price = '',
    this.change = '',
    this.isPositive = false,
    this.spark = const [],
  });

  final String symbol;
  final String name;
  final String price;
  final String change;
  final bool isPositive;
  final List<double> spark;
}

const _kCatalog = [
  MarketTileItem(symbol: 'TSX', name: 'S&P/TSX Composite'),
  MarketTileItem(symbol: 'SPX', name: 'S&P 500'),
  MarketTileItem(symbol: 'MSFT', name: 'Microsoft'),
  MarketTileItem(symbol: 'AAPL', name: 'Apple'),
  MarketTileItem(symbol: 'NVDA', name: 'NVIDIA'),
  MarketTileItem(symbol: 'AMZN', name: 'Amazon'),
  MarketTileItem(symbol: 'GOOG', name: 'Alphabet'),
  MarketTileItem(symbol: 'BTC', name: 'Bitcoin'),
  MarketTileItem(symbol: 'CAD', name: 'USD/CAD'),
];

class MarketsCard extends StatefulWidget {
  const MarketsCard({
    required this.settings,
    required this.platform,
    super.key,
  });
  final ReaderSettings settings;
  final PlatformServices platform;
  @override
  State<MarketsCard> createState() => _MarketsCardState();
}

class _MarketsCardState extends State<MarketsCard> {
  static const _maxTiles = 5;
  late final _items = [
    ..._kCatalog.take(2),
    for (final symbol in widget.settings.marketSymbols)
      ..._kCatalog.skip(2).where((item) => item.symbol == symbol),
  ];
  void _save() {
    widget.settings.setMarketSymbols(_items.skip(2).map((item) => item.symbol));
  }

  void _open(MarketTileItem item) {
    final ticker = switch (item.symbol) {
      'TSX' => '^GSPTSE',
      'SPX' => '^GSPC',
      'CAD' => 'CAD=X',
      'BTC' => 'BTC-USD',
      _ => item.symbol,
    };
    widget.platform.openLink(Uri.https('finance.yahoo.com', '/quote/$ticker/'));
  }

  int get _columns => _items.length <= 4 ? 2 : 3;

  void _removeItem(MarketTileItem item) {
    if (_items.length <= 1) return;
    setState(() => _items.removeWhere((e) => e.symbol == item.symbol));
    _save();
  }

  Future<void> _openSearchPopup() async {
    final MarketTileItem? picked = await showDialog<MarketTileItem>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      builder: (_) => _GlassSearchDialog(
        catalog: _kCatalog,
        selectedSymbols: _items.map((e) => e.symbol).toSet(),
        canAddMore: _items.length < _maxTiles,
      ),
    );
    if (!mounted || picked == null || _items.length >= _maxTiles) return;
    if (_items.any((e) => e.symbol == picked.symbol)) return;
    setState(() => _items.add(picked));
    _save();
  }

  @override
  Widget build(BuildContext context) {
    final bool isHeatmap = _columns == 3;

    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[
              Colors.white.withValues(alpha: 0.14),
              const Color(0xFF141D30).withValues(alpha: 0.82),
            ],
          ),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.20),
            width: 1.1,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Text(
                  'Markets',
                  style: TextStyle(
                    color: Color(0xFF93C5FD),
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                InkWell(
                  onTap: _items.length < _maxTiles ? _openSearchPopup : null,
                  borderRadius: BorderRadius.circular(999),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      Icons.add_rounded,
                      size: 20,
                      color: _items.length < _maxTiles
                          ? Colors.white70
                          : Colors.white24,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (BuildContext context, BoxConstraints c) {
                const double gap = 8;
                final double tileW =
                    (c.maxWidth - gap * (_columns - 1)) / _columns;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: <Widget>[
                    for (final MarketTileItem item in _items)
                      SizedBox(
                        width: tileW,
                        child: InkWell(
                          onTap: () => _open(item),
                          child: isHeatmap
                              ? _HeatmapTile(
                                  item: item,
                                  onRemove: !_kCatalog.take(2).contains(item)
                                      ? () => _removeItem(item)
                                      : null,
                                )
                              : _TwoColGlassTile(
                                  item: item,
                                  onRemove: !_kCatalog.take(2).contains(item)
                                      ? () => _removeItem(item)
                                      : null,
                                ),
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 10),
            const Text(
              'Tap an instrument to open Yahoo Finance.',
              style: TextStyle(color: Colors.white70, fontSize: 10.5),
            ),
          ],
        ),
      ),
    );
  }
}

class _TwoColGlassTile extends StatelessWidget {
  const _TwoColGlassTile({required this.item, this.onRemove});

  final MarketTileItem item;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final Color accent = item.change.isEmpty
        ? const Color(0xff93c5fd)
        : item.isPositive
        ? const Color(0xFF34D399)
        : const Color(0xFFF87171);

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: const Color(0xFF060911).withValues(alpha: 0.86),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Flexible(
                child: Text(
                  item.symbol,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Spacer(),
              if (item.spark.length > 1)
                SizedBox(
                  width: 44,
                  height: 18,
                  child: CustomPaint(
                    painter: _Sparkline(values: item.spark, color: accent),
                  ),
                ),
              if (onRemove != null)
                InkWell(
                  onTap: onRemove,
                  borderRadius: BorderRadius.circular(999),
                  child: const Padding(
                    padding: EdgeInsets.only(left: 6),
                    child: Icon(Icons.close, size: 15, color: Colors.white54),
                  ),
                ),
            ],
          ),
          Text(
            item.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white54, fontSize: 11.5),
          ),
          if (item.price.isNotEmpty)
            Text(
              item.price,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w700,
                fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          const SizedBox(height: 2),
          Text(
            item.change.isEmpty ? 'View ↗' : item.change,
            style: TextStyle(
              color: accent,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeatmapTile extends StatelessWidget {
  const _HeatmapTile({required this.item, this.onRemove});

  final MarketTileItem item;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final Color accent = item.change.isEmpty
        ? const Color(0xff93c5fd)
        : item.isPositive
        ? const Color(0xFF34D399)
        : const Color(0xFFF87171);

    return Container(
      padding: const EdgeInsets.fromLTRB(9, 8, 7, 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: accent.withValues(alpha: 0.16),
        border: Border.all(color: accent.withValues(alpha: 0.30)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  item.symbol,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (onRemove != null)
                InkWell(
                  onTap: onRemove,
                  child: const Icon(
                    Icons.close,
                    size: 13,
                    color: Colors.white60,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            item.price.isEmpty ? item.name : item.price,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            item.change.isEmpty ? 'View ↗' : item.change,
            style: TextStyle(
              color: accent,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _GlassSearchDialog extends StatefulWidget {
  const _GlassSearchDialog({
    required this.catalog,
    required this.selectedSymbols,
    required this.canAddMore,
  });

  final List<MarketTileItem> catalog;
  final Set<String> selectedSymbols;
  final bool canAddMore;

  @override
  State<_GlassSearchDialog> createState() => _GlassSearchDialogState();
}

class _GlassSearchDialogState extends State<_GlassSearchDialog> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final String q = _query.trim().toLowerCase();
    final List<MarketTileItem> results = q.isEmpty
        ? widget.catalog
        : widget.catalog
              .where(
                (e) =>
                    e.symbol.toLowerCase().contains(q) ||
                    e.name.toLowerCase().contains(q),
              )
              .toList();

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 40),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              color: const Color(0xFF0B111E).withValues(alpha: 0.90),
              border: Border.all(color: Colors.white.withValues(alpha: 0.20)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                TextField(
                  autofocus: true,
                  onChanged: (v) => setState(() => _query = v),
                  style: const TextStyle(color: Colors.white, fontSize: 13.5),
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(Icons.search, size: 18),
                    hintText: 'Search ticker...',
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.06),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight:
                        (MediaQuery.sizeOf(context).height -
                                MediaQuery.viewInsetsOf(context).bottom -
                                190)
                            .clamp(50.0, 260.0),
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: results.length,
                      separatorBuilder: (_, _) => Divider(
                        height: 1,
                        color: Colors.white.withValues(alpha: 0.08),
                      ),
                      itemBuilder: (_, int i) {
                        final MarketTileItem item = results[i];
                        final bool alreadyAdded = widget.selectedSymbols
                            .contains(item.symbol);
                        return ListTile(
                          dense: true,
                          title: Text(
                            '${item.symbol} · ${item.name}',
                            style: const TextStyle(color: Colors.white),
                          ),
                          trailing: Icon(
                            alreadyAdded
                                ? Icons.check_circle
                                : Icons.add_circle_outline,
                            color: alreadyAdded
                                ? const Color(0xFF34D399)
                                : Colors.white70,
                          ),
                          onTap: (!alreadyAdded && widget.canAddMore)
                              ? () => Navigator.of(context).pop(item)
                              : null,
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Sparkline extends CustomPainter {
  const _Sparkline({required this.values, required this.color});

  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    double minV = values.first;
    double maxV = values.first;
    for (final double v in values) {
      if (v < minV) minV = v;
      if (v > maxV) maxV = v;
    }
    final double span = (maxV - minV).abs() < 1e-6 ? 1.0 : (maxV - minV);
    final Path path = Path();
    for (int i = 0; i < values.length; i++) {
      final double x = (i / (values.length - 1)) * size.width;
      final double y = size.height - ((values[i] - minV) / span) * size.height;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _Sparkline old) =>
      old.values != values || old.color != color;
}
