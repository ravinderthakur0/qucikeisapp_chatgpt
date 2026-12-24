import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/quickies_theme.dart';

class PlaybackWave extends StatefulWidget {
  const PlaybackWave({this.wide = false, super.key});
  final bool wide;

  @override
  State<PlaybackWave> createState() => PlaybackWaveState();
}

class PlaybackWaveState extends State<PlaybackWave>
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
        (!widget.wide || !MediaQuery.disableAnimationsOf(context)) &&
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
        size: widget.wide ? const Size(double.infinity, 54) : const Size.square(24),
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
    if (size.width > 32) {
      final count = (size.width / 5).floor();
      final cycle = phase.value * math.pi * 2;
      paint.strokeWidth = 2.6;
      for (var i = 0; i < count; i++) {
        final x = (i + .5) * size.width / count;
        final envelope = .55 + .45 * math.sin(i * .41 - cycle);
        final level = (.2 + .8 * math.sin(i * 1.73 + cycle).abs()) * envelope;
        final dy = 3 + level * 20;
        paint.color = Color.lerp(const Color(0xff852329), const Color(0xffff4149), level)!;
        canvas.drawLine(Offset(x, size.height / 2 - dy), Offset(x, size.height / 2 + dy), paint);
      }
      return;
    }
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
