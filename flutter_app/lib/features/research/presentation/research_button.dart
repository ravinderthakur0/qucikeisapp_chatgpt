import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/platform/platform_services.dart';
import '../../news/domain/story_cluster.dart';
import '../data/research_prompt.dart';

class ResearchButton extends StatefulWidget {
  const ResearchButton({
    required this.story,
    required this.instructions,
    required this.platform,
    required this.visible,
    this.custom = '',
    this.remoteMaster = '',
    this.remoteMaster = '',
    this.providers = ResearchProvider.values,
    super.key,
  });

  final StoryCluster story;
  final ResearchInstructions instructions;
  final PlatformServices platform;
  final bool visible;
  final String custom;
  final String remoteMaster;
  final String remoteMaster;
  final List<ResearchProvider> providers;

  @override
  State<ResearchButton> createState() => _ResearchButtonState();
}

class _ResearchButtonState extends State<ResearchButton>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _phase;
  bool _pressed = false;
  bool _resumed = true;
  bool _motion = true;

  @override
  void initState() {
    super.initState();
    _phase = AnimationController(vsync: this, duration: const Duration(milliseconds: 4200));
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motion = !MediaQuery.disableAnimationsOf(context) && TickerMode.valuesOf(context).enabled;
    _updateMotion();
  }

  @override
  void didUpdateWidget(ResearchButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updateMotion();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    _updateMotion();
  }

  void _updateMotion() {
    if (widget.visible && _motion && _resumed) {
      if (!_phase.isAnimating) _phase.repeat();
    } else {
      _phase.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopupMenuButton<ResearchProvider>(
    tooltip: 'AI research',
    padding: EdgeInsets.zero,
    onOpened: () { HapticFeedback.selectionClick(); setState(() => _pressed = true); },
    onCanceled: () => setState(() => _pressed = false),
    onSelected: (ResearchProvider provider) async {
      setState(() => _pressed = false);
      try {
        await widget.instructions.launch(widget.platform, widget.story, provider,
          custom: widget.custom, remoteMaster: widget.remoteMaster, remoteMaster: widget.remoteMaster);
      } on Exception {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open the research provider.')));
        }
      }
    },
    child: SizedBox.square(
      dimension: 48,
      child: CustomPaint(painter: _ResearchOrb(_phase, pressed: _pressed)),
    ),
    itemBuilder: (_) => <PopupMenuEntry<ResearchProvider>>[
      for (final ResearchProvider provider in widget.providers)
        PopupMenuItem<ResearchProvider>(value: provider, child: Text(provider.label)),
    ],
  );
}

class _ResearchOrb extends CustomPainter {
  _ResearchOrb(this.phase, {required this.pressed}) : super(repaint: phase);

  final Animation<double> phase;
  final bool pressed;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = size.center(Offset.zero);
    final double radius = size.shortestSide * (pressed ? .31 : .36);
    final double moment = phase.value * math.pi * 2;
    final Rect gradient = Rect.fromCircle(center: center, radius: radius * 1.45);
    canvas.drawCircle(center, radius * 1.45, Paint()
      ..shader = const RadialGradient(colors: <Color>[
        Color(0x834eefff), Color(0x599b5cff), Color(0x00ff5ca8),
      ]).createShader(gradient));
    final Path shape = Path();
    for (int point = 0; point <= 54; point++) {
      final double angle = point * math.pi * 2 / 54;
      final double stretch = 1 + .12 * math.sin(3 * angle + moment) + .067 * math.cos(5 * angle - 2 * moment);
      final Offset offset = center + Offset(math.cos(angle), math.sin(angle)) * (radius * stretch);
      if (point == 0) {
        shape.moveTo(offset.dx, offset.dy);
      } else {
        shape.lineTo(offset.dx, offset.dy);
      }
    }
    shape.close();
    canvas.drawPath(shape, Paint()
      ..shader = SweepGradient(transform: GradientRotation(moment), colors: const <Color>[
        Color(0xff42e7ff), Color(0xff7b61ff), Color(0xffc458df), Color(0xff43e9ae), Color(0xff42e7ff),
      ]).createShader(gradient));
    canvas.drawPath(shape, Paint()
      ..shader = const RadialGradient(center: Alignment(-.42, -.49), colors: <Color>[
        Color(0xbff4ffff), Color(0x55e5faff), Color(0x10000000), Color(0x911d124d),
      ]).createShader(gradient));

    final double spark = radius * .43;
    final Path sparkle = Path()
      ..moveTo(center.dx, center.dy - spark)
      ..quadraticBezierTo(center.dx + spark * .20, center.dy - spark * .20, center.dx + spark, center.dy)
      ..quadraticBezierTo(center.dx + spark * .20, center.dy + spark * .20, center.dx, center.dy + spark)
      ..quadraticBezierTo(center.dx - spark * .20, center.dy + spark * .20, center.dx - spark, center.dy)
      ..quadraticBezierTo(center.dx - spark * .20, center.dy - spark * .20, center.dx, center.dy - spark)
      ..close();
    canvas.drawPath(sparkle, Paint()..color = const Color(0xfff8fcff));
  }

  @override
  bool shouldRepaint(_ResearchOrb oldDelegate) => pressed != oldDelegate.pressed || phase != oldDelegate.phase;
}
