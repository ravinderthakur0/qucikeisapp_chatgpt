import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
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
    this.audioPlaying,
    this.homeRevision = 0,
    this.guardExit = true,
    this.onTabChanged,
    this.onHomePressed,
    super.key,
  });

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
                                    playing ? const _PlaybackWave() : child!,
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

class _PlaybackWave extends StatefulWidget {
  const _PlaybackWave();

  @override
  State<_PlaybackWave> createState() => _PlaybackWaveState();
}

class _PlaybackWaveState extends State<_PlaybackWave>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
    animationBehavior: AnimationBehavior.preserve,
  );
  bool _animate = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateMotion();
  }

  void _updateMotion() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _animate =
        TickerMode.valuesOf(context).enabled &&
        (lifecycle == null || lifecycle == AppLifecycleState.resumed);
    if (_animate) {
      if (!_motion.isAnimating) _motion.repeat();
    } else {
      _motion.stop();
      _motion.value = 0;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _updateMotion();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Audio playing',
    child: RepaintBoundary(
      child: CustomPaint(
        size: const Size.square(24),
        painter: _WavePainter(_motion),
      ),
    ),
  );
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.phase) : super(repaint: phase);
  final Animation<double> phase;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = QuickiesColors.red
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final path = Path();
    for (var i = 0; i <= 24; i++) {
      final t = i / 24;
      final y =
          size.height / 2 +
          7 *
              math.sin(math.pi * t) *
              math.sin(4 * math.pi * t - 2 * math.pi * phase.value);
      final x = 2 + (size.width - 4) * t;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_WavePainter oldDelegate) => phase != oldDelegate.phase;
}
