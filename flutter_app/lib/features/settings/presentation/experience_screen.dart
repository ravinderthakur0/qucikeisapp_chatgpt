import 'package:material_ui/material_ui.dart';

import '../data/experience_preparation.dart';
import 'setup_glass.dart';

const topicMessages = {
  'Trending': 'Catching up on what everyone’s talking about.',
  'Local': 'Bringing your neighbourhood closer.',
  'National': 'Following the stories shaping your country.',
  'World': 'Bringing the world a little closer.',
  'Politics': 'Following decisions that affect you.',
  'Business': 'Keep up with a changing economy.',
  'Sports': 'Never miss the moments that matter.',
  'Tech': 'Discover what tomorrow looks like.',
  'Entertainment': 'Finding new releases and familiar faces.',
  'Lifestyle': 'Gathering ideas for everyday life.',
  'Health': 'Following developments in health and care.',
  'Science': 'Exploring the latest discoveries.',
  'Environment': 'One planet. A world of stories.',
  'Education': 'Keeping up with schools and learning.',
  'Immigration': 'Tracking changes across borders.',
  'Crime': 'Following public safety and justice.',
};

class ExperienceScreen extends StatefulWidget {
  const ExperienceScreen({
    required this.progress,
    required this.onComplete,
    required this.onRetry,
    this.radioPreview,
    this.onBack,
    this.onRestore,
    this.onEnterEarly,
    this.onToggle,
    this.idle = false,
    this.canStop = false,
    super.key,
  });
  final ExperiencePreparation progress;
  final VoidCallback onComplete;
  final VoidCallback onRetry;
  final Widget? radioPreview;
  final VoidCallback? onBack;
  final VoidCallback? onRestore;
  final VoidCallback? onEnterEarly;
  final VoidCallback? onToggle;
  final bool idle, canStop;
  @override
  State<ExperienceScreen> createState() => _ExperienceScreenState();
}

class _ExperienceScreenState extends State<ExperienceScreen>
    with TickerProviderStateMixin {
  late final pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  late final welcome = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1250),
  );
  static const _fadeStart = .76;
  final expanded = <int, bool>{};
  bool _entering = false;

  @override
  void initState() {
    super.initState();
    widget.progress.addListener(_changed);
    welcome.addStatusListener((status) {
      if (_entering && status == AnimationStatus.completed && mounted) {
        widget.onComplete();
      }
    });
    if (widget.progress.ready) welcome.animateTo(_fadeStart);
  }

  @override
  void didUpdateWidget(ExperienceScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.progress == widget.progress) return;
    oldWidget.progress.removeListener(_changed);
    widget.progress.addListener(_changed);
    expanded.clear();
    _entering = false;
    welcome.reset();
    if (widget.idle) {
      pulse.stop();
    } else if (!MediaQuery.disableAnimationsOf(context)) {
      pulse.repeat(reverse: true);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.idle || MediaQuery.disableAnimationsOf(context)) {
      pulse.stop();
    } else if (!pulse.isAnimating && !widget.progress.ready) {
      pulse.repeat(reverse: true);
    }
  }

  void _changed() {
    if (widget.progress.ready) {
      pulse.stop();
      welcome.animateTo(_fadeStart);
    }
    if (widget.progress.failed) pulse.stop();
    setState(() {});
  }

  void _enter() {
    if (_entering) return;
    _entering = true;
    welcome.forward();
  }

  @override
  void dispose() {
    widget.progress.removeListener(_changed);
    pulse.dispose();
    welcome.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.progress;
    final manual = widget.onBack != null;
    final canExplore = !manual && !p.ready && !p.failed &&
        p.cards >= 6 && widget.onEnterEarly != null;
    final buttonStyle = FilledButton.styleFrom(
      backgroundColor: const Color(0xFFA71313),
      foregroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    );
    if (widget.idle) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) widget.onBack?.call();
        },
        child: Scaffold(body: SetupCanvas(child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SetupHeader(back: widget.onBack),
            Expanded(child: Center(child: SingleChildScrollView(child: Column(
              children: [
                Icon(Icons.refresh_rounded, size: 52, color: setupTint(context)),
                const SizedBox(height: 18),
                const Text('Check for new stories', textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 26)),
                const SizedBox(height: 12),
                const Text('Refresh your selected feeds while you keep reading.',
                  textAlign: TextAlign.center),
                const SizedBox(height: 22),
                FilledButton(style: buttonStyle, onPressed: widget.onToggle,
                  child: const Text('Refresh Feed')),
              ],
            )))),
          ],
        ))),
      );
    }
    final tint = setupTint(context);
    final percent = (p.fraction * 100).floor();
    final active = p.topics.entries.where((e) => e.value.active > 0);
    final summary = p.total == 0
        ? (p.topics.isEmpty
              ? 'No interests selected'
              : p.planned
              ? 'No matching sources'
              : p.newsDone
              ? 'Checking for updates in the background'
              : 'Finding your sources')
        : '${p.processed} of ${p.total} feeds checked';
    Widget stage(
      int id,
      String label,
      bool done,
      String detail, {
      List<Widget> items = const [],
    }) {
      final open = expanded[id] ?? (id == 0 && !done);
      final running = !done && (id != 3 || p.finishing);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            minTileHeight: 52,
            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
            leading: SizedBox.square(
              dimension: 20,
              child: done
                  ? Icon(Icons.check_circle_rounded, color: tint, size: 20)
                  : running
                  ? CircularProgressIndicator(strokeWidth: 2, color: tint)
                  : const Icon(Icons.circle_outlined, size: 19),
            ),
            title: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
            ),
            trailing: Icon(
              open ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
              size: 19,
            ),
            onTap: () => setState(() => expanded[id] = !open),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 210),
            alignment: Alignment.topCenter,
            child: open || id == 0
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          detail,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (open) ...items,
                      ],
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      );
    }

    final entries = expanded[0] == true
        ? [
            ...active,
            ...p.topics.entries.where(
              (e) => e.value.active == 0 && !e.value.complete,
            ),
          ]
        : active.toList();
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) widget.onBack?.call();
      },
      child: FadeTransition(
        opacity: Tween<double>(begin: 1, end: 0).animate(
          welcome.drive(
            CurveTween(curve: const Interval(_fadeStart, 1, curve: Curves.easeOut)),
          ),
        ),
        child: Scaffold(
          body: SetupCanvas(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SetupHeader(step: manual ? null : 4, back: widget.onBack),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.only(top: 18, bottom: 8),
                    children: [
                      Center(
                        child: RepaintBoundary(
                          child: AnimatedBuilder(
                            animation: Listenable.merge([pulse, welcome]),
                            builder: (context, _) {
                              final t = Curves.easeOut.transform(pulse.value);
                              final ring = Curves.easeOut.transform(
                                (welcome.value * 2).clamp(0.0, 1.0),
                              );
                              return SizedBox.square(
                                dimension: 82,
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    for (final size in [54.0, 66.0])
                                      Transform.scale(
                                        scale: 1 + .1 * t + .36 * ring,
                                        child: Container(
                                          width: size,
                                          height: size,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: tint.withValues(
                                                alpha: (1 - ring) * .28,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    Transform.scale(
                                      scale: 1 + .09 * t,
                                      child: Container(
                                        width: 46,
                                        height: 46,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: tint.withValues(alpha: .14),
                                          boxShadow: [
                                            BoxShadow(
                                              color: tint.withValues(
                                                alpha: .14,
                                              ),
                                              blurRadius: 18,
                                            ),
                                          ],
                                        ),
                                        child: AnimatedSwitcher(
                                          duration: const Duration(
                                            milliseconds: 280,
                                          ),
                                          child: Icon(
                                            p.ready
                                                ? Icons.done_rounded
                                                : Icons.auto_awesome_rounded,
                                            key: ValueKey(p.ready),
                                            color: tint,
                                            size: 26,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 240),
                        child: Text(
                          manual ? (p.ready ? 'Refresh complete' : p.failed ? 'Refresh interrupted' : 'Refreshing your feed') : p.ready ? 'Welcome to Quickies.' : 'Making it yours.',
                          key: ValueKey(p.ready),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 30,
                            letterSpacing: -1,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        manual
                            ? p.ready
                                ? p.refreshResult
                                : 'You can continue using Quickies while your feed updates.'
                            : canExplore
                                ? 'Your first stories are ready. The remaining feeds will update in the background.'
                                : 'Good things are coming together.',
                        textAlign: TextAlign.center,
                      ),
                      if (manual || canExplore || p.ready || p.failed)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: FilledButton(
                            style: buttonStyle,
                            onPressed: widget.canStop && !p.ready
                                ? widget.onToggle
                                : manual
                                ? widget.onBack
                                : p.ready ? _enter : p.failed ? widget.onRetry : widget.onEnterEarly,
                            child: Text(widget.canStop && !p.ready
                                ? 'Stop refresh'
                                : manual
                                ? 'Back to Quickies'
                                : p.ready ? 'Get Started' : p.failed ? 'Retry setup' : 'Explore Quickies'),
                          ),
                        ),
                      if (p.failed && widget.onRestore != null)
                        TextButton(onPressed: widget.onRestore, child: const Text('Restore previous settings')),
                      if (manual && p.failed)
                        TextButton(onPressed: widget.onRetry, child: const Text('Retry refresh')),
                      if (!manual && widget.radioPreview != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: widget.radioPreview,
                        ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 20,
                          horizontal: 6,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: FadeTransition(
                                opacity: pulse.isAnimating && !p.failed && !p.ready
                                    ? Tween<double>(begin: .72, end: 1).animate(pulse)
                                    : const AlwaysStoppedAnimation(1.0),
                                child: LinearProgressIndicator(
                                  value: p.fraction == 0 && pulse.isAnimating ? null : p.fraction,
                                  color: tint,
                                  minHeight: 5,
                                  borderRadius: BorderRadius.circular(8),
                                  backgroundColor: tint.withValues(alpha: .14),
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 52,
                              child: Text(
                                '$percent%',
                                textAlign: TextAlign.end,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      SetupGlass(
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            children: [
                              stage(
                                0,
                                'Personalized News',
                                p.newsDone,
                                p.newsDone && p.processed < p.total
                                    ? '$summary · Continuing in the background'
                                    : summary,
                                items: [
                                  if (p.completedTopics > 0)
                                    Text('${p.completedTopics} topics checked'),
                                  for (final entry in entries)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 10),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  entry.key,
                                                  style: const TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                              Text(
                                                entry.value.total > 0
                                                    ? '${entry.value.done}/${entry.value.total}'
                                                    : p.planned
                                                    ? 'Unavailable'
                                                    : 'Queued',
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .bodySmall,
                                              ),
                                            ],
                                          ),
                                          if (entry.value.active > 0) ...[
                                            Text(
                                              topicMessages[entry.key] ??
                                                  'Finding the latest stories.',
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall,
                                            ),
                                            const SizedBox(height: 5),
                                            LinearProgressIndicator(
                                              value: entry.value.total == 0
                                                  ? null
                                                  : entry.value.done /
                                                        entry.value.total,
                                              color: tint,
                                              minHeight: 2,
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                              if (!manual) ...[
                                const Divider(height: 1),
                                stage(
                                  1,
                                  'Local Radio',
                                  p.radioDone,
                                  p.radioDone
                                      ? '${p.stations} stations ready'
                                      : 'Preparing selected stations.',
                                ),
                                const Divider(height: 1),
                                stage(
                                  2,
                                  'Popular Podcasts and News Briefs',
                                  p.spokenDone,
                                  p.spokenDone
                                      ? '${p.shows} shows and briefings ready'
                                      : 'Preparing shows and artwork.',
                                ),
                                const Divider(height: 1),
                                stage(
                                  3,
                                  'Final Touches',
                                  p.ready,
                                  'Dashboard, weather and your first stories.',
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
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
