import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/quickies_theme.dart';
import '../features/audio/presentation/playback_wave.dart';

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
    this.audioPlaying,
    this.playerBar,
    this.homeRevision = 0,
    this.guardExit = true,
    this.onTabChanged,
    this.onHomePressed,
    super.key,
  });

  // Reuse the live tab controls on a pushed Settings detail route.
  static Widget? detailNavigation(BuildContext context) =>
      context.findAncestorStateOfType<_TabShellState>()?._navigation(
        onLeave: () => Navigator.pop(context),
      );

  final Widget? playerBar;
  final Widget audio;
  final Widget news;
  final Widget profile;
  final ValueListenable<bool>? audioPlaying;
  final int homeRevision;
  final bool guardExit;
  final ValueChanged<QuickiesTab>? onTabChanged;
  final ValueChanged<bool>? onHomePressed;

  @override
  State<TabShell> createState() => _TabShellState();
}

class _TabShellState extends State<TabShell> {
  QuickiesTab _tab = QuickiesTab.news;
  @override
  void didUpdateWidget(TabShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.homeRevision != widget.homeRevision) _tab = QuickiesTab.news;
  }

  final Set<QuickiesTab> _opened = {QuickiesTab.news};
  bool _confirmingExit = false;

  Future<void> _confirmExit() async {
    if (_confirmingExit) return;
    _confirmingExit = true;
    try {
      final exit = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Exit Quickies?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Stay')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Exit')),
          ],
        ),
      );
      if (exit == true && mounted) await SystemNavigator.pop();
    } finally {
      _confirmingExit = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final shell = _buildShell(context);
    if (!widget.guardExit || defaultTargetPlatform != TargetPlatform.android) return shell;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _confirmExit();
      },
      child: shell,
    );
  }

  Widget _buildShell(BuildContext context) => Scaffold(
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
          if (_tab == QuickiesTab.audio && widget.playerBar != null) widget.playerBar!,
        ],
      ),
    ),
    bottomNavigationBar: _navigation(),
  );

  Widget _navigation({VoidCallback? onLeave}) => ColoredBox(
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
                        onLeave?.call();
                        final reselected = tab == _tab;
                        setState(() {
                          _opened.add(tab);
                          _tab = tab;
                        });
                        if (tab == QuickiesTab.news) {
                          widget.onHomePressed?.call(reselected);
                        }
                        widget.onTabChanged?.call(tab);
                      },
                      child: SizedBox(
                        height: 50,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            if (tab == QuickiesTab.audio &&
                                widget.audioPlaying != null)
                              ValueListenableBuilder<bool>(
                                valueListenable: widget.audioPlaying!,
                                child: Icon(
                                  tab == _tab ? tab.selectedIcon : tab.icon,
                                  color: tab == _tab
                                      ? Colors.white
                                      : QuickiesColors.muted,
                                ),
                                builder: (context, playing, child) =>
                                    playing ? const PlaybackWave() : child!,
                              )
                            else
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
    );
}

class MigrationScreen extends StatelessWidget {
  const MigrationScreen({required this.label, super.key});

  final String label;

  @override
  Widget build(BuildContext context) =>
      Center(child: Text(label, style: Theme.of(context).textTheme.titleLarge));
}
