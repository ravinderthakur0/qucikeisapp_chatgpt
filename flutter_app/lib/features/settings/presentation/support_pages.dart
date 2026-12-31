part of 'profile_screen.dart';

extension _SupportPages on ProfileScreen {
  void _openSupport(BuildContext context, {bool cause = false}) {
    final links = cause ? SupportLinks.load(news.repository.http) : null;
    final local = regionalCauses[settings.country];
    var selected = local == null ? 0 : -1;
    int? amount;
    final theme = quickiesTheme(Brightness.dark);
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => Theme(
          data: theme,
          child: Scaffold(
            body: StatefulBuilder(
              builder: (context, update) => ListenableBuilder(
                listenable: billing,
                builder: (context, _) => _panel(
                  context,
                  cause ? 'Support a Cause' : 'Support Quickies',
                  [
                    if (cause)
                      _block('Choose a charity', [
                        DropdownButton<int>(
                          isExpanded: true,
                          value: selected,
                          items: [
                            if (local != null)
                              DropdownMenuItem(
                                value: -1,
                                child: Text(local.$1),
                              ),
                            for (var i = 0; i < causes.length; i++)
                              DropdownMenuItem(
                                value: i,
                                child: Text(causes[i].$3),
                              ),
                          ],
                          onChanged: (value) {
                            if (value != null) update(() => selected = value);
                          },
                        ),
                        const Text(
                          'Your donation goes directly to the charity.',
                        ),
                        FutureBuilder<SupportLinks>(
                          future: links,
                          builder: (context, result) {
                            final url = selected < 0
                                ? Uri.parse(local!.$2)
                                : result.data?.charity(selected);
                            return FilledButton.icon(
                              onPressed: url == null
                                  ? null
                                  : () => _external(context, url),
                              icon: const Icon(Icons.open_in_new, size: 16),
                              label: Text(
                                'Donate on ${selected < 0 ? local!.$1 : causes[selected].$3} website',
                              ),
                            );
                          },
                        ),
                      ])
                    else
                      _block('Help keep Quickies independent.', [
                        if (SupportStore.mode == 'sandbox' && billing.products.isNotEmpty)
                          const Text(
                            'Sandbox testing only. Cancel if the store shows a real charge.',
                          ),
                        if (billing.products.isNotEmpty) ...[
                          TipChoices(
                            prices: {for(final n in tipAmounts)
                              if (billing.products[tipId(n)] case final p?) n:p.price},
                            selected: amount,
                            onSelected: billing.canBuy ? (n) => update(() => amount = n) : null,
                          ),
                          FilledButton(
                            onPressed:
                                billing.canBuy &&
                                    billing.products.containsKey(
                                      tipId(amount ?? 0),
                                    )
                                ? () => billing.buy(amount!)
                                : null,
                            child: const Text('Support Quickies'),
                          ),
                        ],
                        if (!billing.configured || billing.status == tipsUnavailable) ...[
                          const Text(tipsUnavailable),
                          FilledButton.icon(
                            onPressed: () => _shareApp(context),
                            icon: const Icon(Icons.share_outlined),
                            label: const Text('Share Quickies'),
                          ),
                        ] else if (billing.status.isNotEmpty)
                          Semantics(
                            liveRegion: true,
                            child: Text(billing.status),
                          ),
                        if (billing.configured)
                          TextButton(
                            onPressed: billing.busy ? null : billing.refresh,
                            child: Text(billing.status == tipsUnavailable ? 'Try again' : 'Check unfinished purchases'),
                          ),
                      ]),
                  ],
                  back: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _block(String heading, List<Widget> children) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          heading,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        ...children,
      ],
    ),
  );

  Future<void> _external(BuildContext context, Uri url) async {
    try {
      await platform.openLink(url);
    } on Exception {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not open this link. Please try again.'),
          ),
        );
      }
    }
  }

  Future<void> _shareApp(BuildContext context) async {
    final links = await SupportLinks.load(news.repository.http);
    if (!context.mounted) return;
    try {
      await platform.share(
        'Quickies • News, radio and podcasts\n${links.shareUrl(Platform.isIOS)}',
      );
    } on Exception {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Sharing is unavailable right now.')),
        );
      }
    }
  }
}


class TipChoices extends StatelessWidget {
  const TipChoices({super.key,required this.prices,required this.selected,required this.onSelected});
  final Map<int,String> prices;
  final int? selected;
  final ValueChanged<int>? onSelected;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 4,
    children: [
      for (final n in tipAmounts)
        if (prices[n] case final price?)
          ChoiceChip(
            label: Text(price),
            selected: selected == n,
            onSelected: onSelected == null ? null : (_) => onSelected!(n),
          ),
    ],
  );
}
