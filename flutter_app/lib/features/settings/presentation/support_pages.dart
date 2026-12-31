part of 'profile_screen.dart';

extension _SupportPages on ProfileScreen {
  void _openSupport(BuildContext context, {bool cause = false}) {
    if (cause) {
      final navigation = TabShell.detailNavigation(context);
      Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => _CausePage(open: _external, navigation: navigation)),
      );
      return;
    }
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
                builder: (context, _) => _panel(context, 'Support Quickies', [
                  _block('Help keep Quickies independent.', [
                    if (SupportStore.mode == 'sandbox' &&
                        billing.products.isNotEmpty)
                      const Text(
                        'Sandbox testing only. Cancel if the store shows a real charge.',
                      ),
                    if (billing.products.isNotEmpty) ...[
                      TipChoices(
                        prices: {
                          for (final n in tipAmounts)
                            if (billing.products[tipId(n)] case final p?)
                              n: p.price,
                        },
                        selected: amount,
                        onSelected: billing.canBuy
                            ? (n) => update(() => amount = n)
                            : null,
                      ),
                      FilledButton(
                        onPressed:
                            billing.canBuy &&
                                billing.products.containsKey(tipId(amount ?? 0))
                            ? () => billing.buy(amount!)
                            : null,
                        child: const Text('Support Quickies'),
                      ),
                    ],
                    if (!billing.configured ||
                        billing.status == tipsUnavailable) ...[
                      const Text(tipsUnavailable),
                      FilledButton.icon(
                        onPressed: () => _shareApp(context),
                        icon: const Icon(Icons.share_outlined),
                        label: const Text('Share Quickies'),
                      ),
                    ] else if (billing.status.isNotEmpty)
                      Semantics(liveRegion: true, child: Text(billing.status)),
                    if (billing.configured)
                      TextButton(
                        onPressed: billing.busy ? null : billing.refresh,
                        child: Text(
                          billing.status == tipsUnavailable
                              ? 'Try again'
                              : 'Check unfinished purchases',
                        ),
                      ),
                  ]),
                ], back: true),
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

class _CausePage extends StatelessWidget {
  const _CausePage({required this.open, required this.navigation});
  final Widget? navigation;
  final Future<void> Function(BuildContext, Uri) open;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Scaffold(
      bottomNavigationBar: navigation,
      appBar: AppBar(
        title: const Text('Support a Cause'),
        backgroundColor: theme.scaffoldBackgroundColor,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 580),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
              children: [
                Icon(
                  Icons.volunteer_activism_outlined,
                  color: setupTint(context),
                  size: 32,
                ),
                const SizedBox(height: 10),
                Text(
                  'Small acts. Big impact.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall,
                ),
                const SizedBox(height: 6),
                Text(
                  'Choose a cause close to your heart.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: muted),
                ),
                const SizedBox(height: 20),
                for (var i = 0; i < _causeCards.length; i += 2)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 10,
                        children: [
                          for (final cause in _causeCards.skip(i).take(2))
                            Expanded(child: _card(context, cause)),
                        ],
                      ),
                    ),
                  ),
                const Divider(height: 28),
                Text(
                  "Quickies does not collect or process donations. All donations are made directly through the organization's official website.",
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(BuildContext context, _Cause cause) => SetupGlass(
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: () => _showCause(context, cause),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(cause.icon, color: _accent(context, cause), size: 26),
              const SizedBox(height: 9),
              Text(
                cause.label,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Color _accent(BuildContext context, _Cause cause) =>
      Theme.of(context).brightness == Brightness.dark
      ? cause.color
      : Color.lerp(cause.color, Colors.black, .43)!;

  void _showCause(BuildContext context, _Cause cause) {
    showDialog<void>(
      context: context,
      builder: (sheet) {
        final theme = Theme.of(sheet);
        final muted = theme.colorScheme.onSurface.withValues(alpha: .68);
        return Dialog(
          backgroundColor: theme.scaffoldBackgroundColor,
          surfaceTintColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
          clipBehavior: Clip.antiAlias,
          child: SetupGlass(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(cause.icon, color: _accent(sheet, cause), size: 26),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(cause.name, style: theme.textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700)),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.pop(sheet),
                        icon: const Icon(Icons.close_rounded, size: 20),
                      ),
                    ],
                  ),
                  const Divider(height: 22),
                  Text(cause.label, style: theme.textTheme.labelLarge
                      ?.copyWith(color: _accent(sheet, cause))),
                  const SizedBox(height: 6),
                  Text(cause.description),
                  const SizedBox(height: 10),
                  Text(
                    'Donations may support the organization’s wider work.',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: QuickiesColors.red,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(46),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    onPressed: () => open(sheet, Uri.parse(cause.url)),
                    icon: const Icon(Icons.open_in_new, size: 17),
                    label: const Text('Visit Official Website'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Cause {
  const _Cause(
    this.label,
    this.name,
    this.description,
    this.url,
    this.icon,
    this.color,
  );
  final String label, name, description, url;
  final IconData icon;
  final Color color;
}

const _causeCards = [
  _Cause(
    "Children’s Education",
    'Save the Children',
    'Helps children access education, healthcare and protection worldwide.',
    'https://www.savethechildren.net/donate/donate-now-save-lives-sr',
    Icons.school_outlined,
    Color(0xff9fc5f5),
  ),
  _Cause(
    'Girls in Need',
    'Plan International',
    'Promotes girls’ education and equality and works to prevent child marriage and exploitation.',
    'https://plan-international.org/',
    Icons.favorite_border,
    Color(0xffe6a8ca),
  ),
  _Cause(
    'Sexual Assault Survivors',
    'International Justice Mission',
    'Helps survivors of sexual violence access justice, protection and recovery services.',
    'https://www.ijm.org/give',
    Icons.verified_user_outlined,
    Color(0xffc5a9ed),
  ),
  _Cause(
    'Sex Trafficking Survivors',
    'Hope for Justice',
    'Works to prevent trafficking and helps survivors recover and regain independence.',
    'https://hopeforjustice.org/donate/',
    Icons.health_and_safety_outlined,
    Color(0xffefb995),
  ),
  _Cause(
    'Human Trafficking Survivors',
    'International Justice Mission',
    'Works against human trafficking and forced labour and supports survivors in rebuilding their lives.',
    'https://www.ijm.org/give',
    Icons.volunteer_activism_outlined,
    Color(0xff89d0c6),
  ),
  _Cause(
    'Poverty & Homelessness',
    'The Salvation Army',
    'Provides food, shelter and essential assistance to people experiencing poverty and homelessness.',
    'https://www.salvationarmy.org/donate',
    Icons.home_outlined,
    Color(0xffe8cd8b),
  ),
  _Cause(
    'Hunger Relief',
    'World Food Programme',
    'Provides food and nutritional assistance to people facing hunger and malnutrition.',
    'https://www.wfp.org/support-us',
    Icons.restaurant_outlined,
    Color(0xffe9af89),
  ),
  _Cause(
    "Children’s Health",
    'UNICEF',
    'Improves access to healthcare, vaccinations, nutrition and clean water for children.',
    'https://help.unicef.org/en/donate-keep-children-healthy',
    Icons.monitor_heart_outlined,
    Color(0xfff19dac),
  ),
  _Cause(
    'Domestic Abuse Survivors',
    'UN Women Australia',
    'Supports efforts to end violence against women and improve access to safety and services.',
    'https://unwomen.org.au/get-involved/donate/end-violence-against-women-and-girls/',
    Icons.shield_outlined,
    Color(0xffa9b5ed),
  ),
  _Cause(
    'Orphans & Vulnerable Children',
    'SOS Children’s Villages',
    'Supports children without parental care or at risk of losing it through family-based care and education.',
    'https://www.soschildrensvillages.ca/donate/donate-today',
    Icons.child_care_outlined,
    Color(0xffa0d6b7),
  ),
  _Cause(
    'Disability Support',
    'Humanity & Inclusion',
    'Supports people with disabilities through rehabilitation, accessibility and inclusive education.',
    'https://www.hi.org/',
    Icons.accessible_forward,
    Color(0xff9ac6e9),
  ),
  _Cause(
    'Animal Welfare',
    'World Animal Protection',
    'Works to protect animals from cruelty and exploitation worldwide.',
    'https://www.worldanimalprotection.org/support-us/donate',
    Icons.pets_outlined,
    Color(0xffd9c3a5),
  ),
];

class TipChoices extends StatelessWidget {
  const TipChoices({
    super.key,
    required this.prices,
    required this.selected,
    required this.onSelected,
  });
  final Map<int, String> prices;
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
