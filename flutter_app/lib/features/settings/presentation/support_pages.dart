part of 'profile_screen.dart';

extension _SupportPages on ProfileScreen {
  void _openSupport(BuildContext context, {bool cause = false}) {
    final links = cause ? SupportLinks.load(news.repository.http) : null;
    var percent = 100;
    double? budget = 100;
    var selected = 0;
    final theme = quickiesTheme(Brightness.dark);
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => Theme(
      data: theme,
      child: Scaffold(body: StatefulBuilder(builder: (context, update) =>
        ListenableBuilder(listenable: billing, builder: (context, _) =>
          _panel(context, cause ? 'Support a Cause' : 'Support Quickies', [
            if (cause) ...[
              _block('Plan your support', [
                const Text('Starts at 100% Quickies. Adjust either share before paying. These are separate payments, never an automatic split.'),
                const SizedBox(height: 10),
                Wrap(alignment: WrapAlignment.spaceBetween, spacing: 8, children: [
                  Text('Quickies $percent%'),
                  Text('Charity ${100 - percent}%'),
                ]),
                Slider(value: percent.toDouble(), min: 0, max: 100, divisions: 100,
                  label: '$percent% Quickies',
                  onChanged: (v) => update(() => percent = v.round())),
                TextFormField(
                  initialValue: '100',
                  decoration: const InputDecoration(labelText: 'Planned budget (CAD)', isDense: true),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (text) => update(() {
                    final input = double.tryParse(text.trim().replaceAll(',', '.'));
                    budget = input != null && input > 0 && input <= 1000000 ? input : null;
                  }),
                ),
                const SizedBox(height: 8),
                if (budget case final double amount)
                  Text(allocationLabel(amount, percent))
                else
                  const Text('Enter a positive budget up to CAD 1,000,000.'),
              ]),
              if (regionalCauses[settings.country] case final local?)
                _block('Support a Cause · ${settings.country}', [
                  Text(local.$1),
                  const Text('Choose your donation on the charity’s website. Quickies receives none of it.'),
                  TextButton.icon(
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: const Text('Visit charity website'),
                    onPressed: () => _external(context, Uri.parse(local.$2)),
                  ),
                ]),
              _block('Canadian charities', [
                DropdownButtonHideUnderline(child: DropdownButton<int>(
                  isExpanded: true,
                  value: selected,
                  items: [
                    for (var i = 0; i < causes.length; i++)
                      DropdownMenuItem(value: i, child: Text(causes[i].$2,
                        maxLines: 2, overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (i) { if (i != null) update(() => selected = i); },
                )),
                Text(causes[selected].$3, style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                const Text('Choose the amount and currency again on the charity’s website. Check its fees, programs and receipt rules there. Quickies receives none of this donation.'),
                FutureBuilder<SupportLinks>(
                  future: links,
                  builder: (context, result) {
                    final url = result.data?.charity(selected);
                    return TextButton.icon(
                      icon: const Icon(Icons.open_in_new, size: 18),
                      label: Text(percent == 100 ? 'Set a charity share to donate' :
                          result.hasData && url == null ? 'Donation link unavailable' : 'Visit donation page'),
                      onPressed: percent == 100 || url == null ? null : () => _external(context, url),
                    );
                  },
                ),
              ]),
            ],
            if (percent > 0) _block('One-time support for Quickies', [
              Text(cause
                  ? 'Only the store amount you choose goes toward Quickies. It may differ from your plan. No part goes to charity.'
                  : 'Help keep Quickies independent. News, radio, podcasts and all other features stay free.'),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 4, children: [
                for (final amount in tipAmounts)
                  OutlinedButton(
                    onPressed: billing.canBuy && billing.products.containsKey(tipId(amount))
                        ? () => billing.buy(amount) : null,
                    child: Text(billing.products[tipId(amount)]?.price ??
                        (billing.configured ? 'Unavailable' : 'CAD \$$amount')),
                  ),
              ]),
              const SizedBox(height: 6),
              const Text('Developer support is not a charitable donation. Store fees and taxes may reduce the amount Quickies receives. Confirm the final price in your store.'),
              if (billing.status.isNotEmpty) Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Semantics(liveRegion: true, child: Text(billing.status,
                  style: const TextStyle(fontWeight: FontWeight.w600))),
              ),
              if (billing.configured) TextButton(
                onPressed: billing.busy ? null : billing.refresh,
                child: const Text('Check unfinished purchases'),
              ),
            ]),
            if (!cause) _block('Monthly support', [
              const Text('Not available for purchase. No recurring charge.'),
              const SizedBox(height: 8),
              for (final tier in const [('Bronze', '2.99'), ('Silver', '4.99'), ('Gold', '9.99')])
                Padding(padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Wrap(alignment: WrapAlignment.spaceBetween, spacing: 8, children: [
                    Text(tier.$1),
                    Text('CAD \$${tier.$2} / month'),
                  ])),
              if (billing.configured)
                TextButton(
                  onPressed: () => _external(context, Uri.parse(Platform.isIOS
                      ? 'https://apps.apple.com/account/subscriptions'
                      : 'https://play.google.com/store/account/subscriptions')),
                  child: const Text('Manage store subscriptions'),
                ),
            ]),
          ], back: true),
        ),
      )),
    )));
  }

  Widget _block(String heading, List<Widget> children) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(heading, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
      const SizedBox(height: 6),
      ...children,
    ]),
  );

  Future<void> _external(BuildContext context, Uri url) async {
    try {
      await platform.openLink(url);
    } on Exception {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open this link. Please try again.')));
      }
    }
  }

  Future<void> _shareApp(BuildContext context) async {
    final links = await SupportLinks.load(news.repository.http);
    if (!context.mounted) return;
    try {
      await platform.share('Quickies • News, radio and podcasts\n${links.shareUrl(Platform.isIOS)}');
    } on Exception {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Sharing is unavailable right now.')));
      }
    }
  }
}
