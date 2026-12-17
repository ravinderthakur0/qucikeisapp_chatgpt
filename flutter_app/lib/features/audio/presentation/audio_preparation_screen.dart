import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/quickies_theme.dart';
import '../data/audio_preparation.dart';

class AudioPreparationScreen extends StatefulWidget {
  const AudioPreparationScreen({
    required this.controller,
    super.key,
  });

  final AudioPreparationController controller;

  @override
  State<AudioPreparationScreen> createState() => _AudioPreparationScreenState();
}

class _AudioPreparationScreenState extends State<AudioPreparationScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _wave = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  void _syncAnimation() {
    final bool reduce = MediaQuery.disableAnimationsOf(context) || widget.controller.error != null;
    if (reduce) {
      if (_wave.isAnimating) _wave.stop();
    } else if (!_wave.isAnimating) {
      _wave.repeat();
    }
  }

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (BuildContext context, Widget? _) {
      final AudioPreparationController prep = widget.controller;
      final bool hasError = prep.error != null;
      return ColoredBox(
        color: QuickiesColors.chrome,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 20),
              padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
              decoration: BoxDecoration(
                color: QuickiesColors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: QuickiesColors.border),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  SizedBox(
                    height: 44,
                    child: AnimatedBuilder(
                      animation: _wave,
                      builder: (BuildContext context, Widget? _) => _AudioWaveBars(
                        phase: hasError ? 0.25 : _wave.value,
                        active: !hasError,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Quickies Audio',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      letterSpacing: 0.2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    hasError ? prep.error! : prep.status,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    prep.subtitle,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.35,
                      color: QuickiesColors.muted,
                    ),
                  ),
                  const SizedBox(height: 18),
                  if (!hasError) ...<Widget>[
                    TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: 0.0, end: prep.progress),
                      duration: const Duration(milliseconds: 260),
                      builder: (BuildContext context, double animatedValue, Widget? _) {
                        final int animatedPct = (animatedValue * 100).round().clamp(0, 100);
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: animatedValue > 0 ? animatedValue : null,
                                minHeight: 5,
                                backgroundColor: const Color(0xFF202026),
                                color: QuickiesColors.red,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '$animatedPct%',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: QuickiesColors.muted,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ] else
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: QuickiesColors.red,
                        foregroundColor: Colors.white,
                        shape: const StadiumBorder(),
                      ),
                      onPressed: prep.retry,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('Try again'),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _AudioWaveBars extends StatelessWidget {
  const _AudioWaveBars({
    required this.phase,
    required this.active,
  });

  final double phase;
  final bool active;

  @override
  Widget build(BuildContext context) {
    const int barCount = 9;
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: List<Widget>.generate(barCount, (int i) {
        final double offset = (i / barCount) * math.pi * 2;
        final double wave = active ? (0.35 + 0.65 * ((math.sin(phase * math.pi * 2 + offset) + 1) / 2)) : 0.3;
        final double height = 10 + (28 * wave);
        final bool center = (i - 4).abs() <= 1;
        return Container(
          width: 4,
          height: height,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(
            color: center ? QuickiesColors.active : QuickiesColors.red,
            borderRadius: BorderRadius.circular(3),
          ),
        );
      }),
    );
  }
}
