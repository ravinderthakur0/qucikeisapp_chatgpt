import 'package:material_ui/material_ui.dart';

import '../core/theme/quickies_theme.dart';

enum QuickiesTab {
  audio('Audio', Icons.radio_outlined, Icons.radio),
  news('My Feed', Icons.home_outlined, Icons.home),
  profile('Profile', Icons.person_outline, Icons.person);

  const QuickiesTab(this.label, this.icon, this.selectedIcon);

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

class TabShell extends StatefulWidget {
  const TabShell({
    required this.audio,
    required this.news,
    required this.profile,
    this.miniPlayer,
    this.onTabChanged,
    super.key,
  });

  final Widget audio;
  final Widget news;
  final Widget profile;
  final Widget? miniPlayer;
  final ValueChanged<QuickiesTab>? onTabChanged;

  @override
  State<TabShell> createState() => _TabShellState();
}

class _TabShellState extends State<TabShell> {
  QuickiesTab _tab = QuickiesTab.news;
  final Set<QuickiesTab> _opened = {QuickiesTab.news};

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: QuickiesColors.chrome,
    body: SafeArea(
      bottom: false,
      child: Column(
        children: <Widget>[
          Expanded(
            child: IndexedStack(
              index: _tab.index,
              children: <Widget>[
                for (final (tab, child) in [
                  (QuickiesTab.audio, widget.audio),
                  (QuickiesTab.news, widget.news),
                  (QuickiesTab.profile, widget.profile),
                ])
                  TickerMode(
                    enabled: tab == _tab,
                    child: _opened.contains(tab)
                        ? child
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
          ),
          if (widget.miniPlayer case final Widget player) player,
        ],
      ),
    ),
    bottomNavigationBar: ColoredBox(
      color: QuickiesColors.chrome,
      child: SafeArea(
        top: false,
        child: Container(
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: QuickiesColors.border)),
          ),
          child: Row(
            children: <Widget>[
              for (final QuickiesTab tab in QuickiesTab.values)
                Expanded(
                  child: Semantics(
                    label: tab.label,
                    button: true,
                    selected: tab == _tab,
                    child: InkWell(
                      onTap: () {
                        setState(() {
                          _opened.add(tab);
                          _tab = tab;
                        });
                        widget.onTabChanged?.call(tab);
                      },
                      child: SizedBox(
                        height: 50,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            Icon(
                              tab == _tab ? tab.selectedIcon : tab.icon,
                              color: tab == _tab
                                  ? Colors.white
                                  : QuickiesColors.muted,
                            ),
                            const SizedBox(height: 3),
                            Container(
                              width: 15,
                              height: 2,
                              color: tab == _tab
                                  ? QuickiesColors.red
                                  : Colors.transparent,
                            ),
                          ],
                        ),
                      ),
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

class MigrationScreen extends StatelessWidget {
  const MigrationScreen({required this.label, super.key});

  final String label;

  @override
  Widget build(BuildContext context) =>
      Center(child: Text(label, style: Theme.of(context).textTheme.titleLarge));
}
