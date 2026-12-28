import 'package:quickies/core/data/technical_log.dart';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart' show listEquals;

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
    this.saveInstructions,
    this.custom = '',
    this.remoteMaster = '',
    this.providers = ResearchProvider.values,
    super.key,
  });

  final StoryCluster story;
  final ResearchInstructions instructions;
  final PlatformServices platform;
  final bool visible;
  final Future<void> Function(String)? saveInstructions;
  final String custom;
  final String remoteMaster;
  final List<ResearchProvider> providers;

  @override
  State<ResearchButton> createState() => _ResearchButtonState();
}

enum AiProviderKind { chatgpt, perplexity, grok }

class AiProviderItem {
  final AiProviderKind kind;
  final String label;
  final Color accent;

  const AiProviderItem({
    required this.kind,
    required this.label,
    required this.accent,
  });
}

const List<AiProviderItem> _kProviders = [
  AiProviderItem(
    kind: AiProviderKind.chatgpt,
    label: 'ChatGPT',
    accent: Color(0xFF34D399),
  ),
  AiProviderItem(
    kind: AiProviderKind.perplexity,
    label: 'Perplexity',
    accent: Color(0xFF38BDF8),
  ),
  AiProviderItem(
    kind: AiProviderKind.grok,
    label: 'Grok',
    accent: Color(0xFFF8FAFC),
  ),
];

class _ResearchButtonState extends State<ResearchButton> {
  RawDialogRoute<String>? _popup;
  void _close() {
    final route = _popup;
    if (route == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (route.isActive) route.navigator?.removeRoute(route);
    });
  }

  @override
  void didUpdateWidget(ResearchButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.visible ||
        oldWidget.story.id != widget.story.id ||
        !listEquals(oldWidget.providers, widget.providers)) {
      _close();
    }
  }

  @override
  void dispose() {
    _close();
    super.dispose();
  }

  Future<void> _research(BuildContext context) async {
    final TextEditingController text = TextEditingController(
      text: widget.custom,
    );
    final String? value = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Research instructions'),
        content: TextField(
          controller: text,
          maxLines: 5,
          maxLength: 4000,
          decoration: const InputDecoration(
            labelText: 'Your additional instructions',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, text.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    text.dispose();
    if (value != null) await widget.saveInstructions?.call(value);
  }

  Future<void> _open() async {
    if (!widget.visible || _popup != null) return;
    final story = widget.story;
    final box = context.findRenderObject()! as RenderBox;
    final anchor = box.localToGlobal(box.size.centerRight(Offset.zero));
    final options = _kProviders
        .where((item) => widget.providers.any((p) => p.label == item.label))
        .toList();
    final size = MediaQuery.sizeOf(context);
    final safe = MediaQuery.paddingOf(context);
    final width = math.min(260.0, size.width - 32);
    final route = RawDialogRoute<String>(
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.black.withValues(alpha: .35),
      transitionDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 280),
      transitionBuilder: (context, animation, secondary, child) =>
          FadeTransition(
            opacity: animation.drive(CurveTween(curve: Curves.easeOut)),
            child: child,
          ),
      pageBuilder: (context, animation, secondary) => Stack(
        children: [
          Positioned(
            right: (size.width - anchor.dx).clamp(
              16.0,
              math.max(16.0, size.width - width - 16),
            ),
            bottom: math
                .max(safe.bottom + 8, size.height - anchor.dy + 34)
                .clamp(0.0, size.height * .55),
            child: ScaleTransition(
              scale: animation.drive(CurveTween(curve: Curves.easeOutBack)),
              alignment: const Alignment(.82, 1),
              child: Material(
                type: MaterialType.transparency,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: math.max(80, size.height * .45 - safe.top - 8),
                  ),
                  child: SingleChildScrollView(
                    child: _GlassAiPad(
                      maxWidth: width,
                      editable:widget.saveInstructions!=null,providers: options,
                      onPromptTap: (label) => Navigator.pop(context, label),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    _popup = route;
    final label = await Navigator.of(context, rootNavigator: true).push(route);
    _popup = null;
    if (!mounted ||
        !widget.visible ||
        widget.story.id != story.id ||
        label == null) {
      return;
    }
    if(label=='edit'){await _research(context);return;}
    final provider = widget.providers
        .where((p) => p.label == label)
        .firstOrNull;
    if (provider == null) return;
    try {
      await tech.run(Op.insights, () => widget.instructions.launch(
        widget.platform,
        story,
        provider,
        custom: widget.custom,
        remoteMaster: widget.remoteMaster,
      ));
    } on Exception {
      return;
    }
  }

  @override
  Widget build(BuildContext context) => widget.providers.isEmpty
      ? const SizedBox.shrink()
      : _AiInsightsCapsule(onTap: widget.visible ? _open : null);
}

class _GlassAiPad extends StatelessWidget {
  final bool editable;
  final double maxWidth;
  final List<AiProviderItem> providers;
  final ValueChanged<String> onPromptTap;

  const _GlassAiPad({
    required this.editable,required this.maxWidth,
    required this.providers,
    required this.onPromptTap,
  });

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(minWidth: 180, maxWidth: maxWidth),
      child: IntrinsicWidth(
        child: CustomPaint(
          foregroundPainter: _GlassBubbleBorderPainter(),
          child: ClipPath(
            clipper: _GlassBubbleClipper(),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Colors.white.withValues(alpha: 0.16),
                      const Color(0xFF283B5C).withValues(alpha: 0.56),
                      const Color(0xFF121A2B).withValues(alpha: 0.78),
                      const Color(0xFF1E4C6B).withValues(alpha: 0.62),
                    ],
                    stops: const [0.0, 0.28, 0.72, 1.0],
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < providers.length; i++) ...[
                      if (i > 0) const SizedBox(height: 10),
                      _ProviderPill(
                        item: providers[i],
                        onTap: () => onPromptTap(providers[i].label),
                      ),
                    ],
                    if(editable) TextButton(onPressed:()=>onPromptTap('edit'),child:const Text('Research instructions',style:TextStyle(color:Colors.white))),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProviderPill extends StatelessWidget {
  final AiProviderItem item;
  final VoidCallback onTap;

  const _ProviderPill({required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(15),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.white.withValues(alpha: 0.16),
              Colors.white.withValues(alpha: 0.06),
            ],
          ),
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: Colors.white.withValues(alpha: 0.24)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _BrandLogo(kind: item.kind, color: item.accent, size: 19),
            const SizedBox(width: 10),
            Text(
              item.label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BrandLogo extends StatelessWidget {
  final AiProviderKind kind;
  final Color color;
  final double size;

  const _BrandLogo({
    required this.kind,
    required this.color,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _BrandMarkPainter(kind: kind, color: color),
      ),
    );
  }
}

class _BrandMarkPainter extends CustomPainter {
  final AiProviderKind kind;
  final Color color;

  const _BrandMarkPainter({required this.kind, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w / 2;
    final cy = h / 2;

    switch (kind) {
      case AiProviderKind.chatgpt:
        final paint = Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round;

        const r = 5.1;
        for (var i = 0; i < 6; i++) {
          final angle = (i * math.pi / 3) - (math.pi / 6);
          canvas.drawCircle(
            Offset(cx + math.cos(angle) * r, cy + math.sin(angle) * r),
            4.0,
            paint,
          );
        }

      case AiProviderKind.perplexity:
        final paint = Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.55
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;

        canvas.drawLine(Offset(cx, 1.5), Offset(cx, h - 1.5), paint);
        canvas.drawLine(Offset(3, 3), Offset(w - 3, h - 3), paint);
        canvas.drawLine(Offset(w - 3, 3), Offset(3, h - 3), paint);

        final diamond = Path()
          ..moveTo(cx, 2.5)
          ..lineTo(w - 3.5, cy * 0.72)
          ..lineTo(w - 3.5, h - 2.5)
          ..lineTo(cx, cy * 1.38)
          ..lineTo(3.5, h - 2.5)
          ..lineTo(3.5, cy * 0.72)
          ..close();
        canvas.drawPath(diamond, paint);

      case AiProviderKind.grok:
        final paint = Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.85
          ..strokeCap = StrokeCap.round;

        canvas.drawCircle(Offset(cx, cy), w * 0.42, paint);
        canvas.drawLine(
          Offset(w * 0.24, h * 0.78),
          Offset(w * 0.78, h * 0.22),
          paint,
        );
        canvas.drawLine(
          Offset(w * 0.56, h * 0.78),
          Offset(w * 0.78, h * 0.56),
          paint,
        );
    }
  }

  @override
  bool shouldRepaint(covariant _BrandMarkPainter oldDelegate) =>
      oldDelegate.kind != kind || oldDelegate.color != color;
}

class _AiInsightsCapsule extends StatelessWidget {
  const _AiInsightsCapsule({required this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    const shape = StadiumBorder(
      side: BorderSide(color: Color(0x99FFFFFF)),
    );
    return Semantics(
      button: true,
      child: InkWell(
        customBorder: shape,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: DecoratedBox(
              decoration: const ShapeDecoration(
                shape: shape,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  stops: [0, .26, .55, .76, 1],
                  colors: [
                    Color(0xFFB24936),
                    Color(0xFFD22538),
                    Color(0xFFAD163A),
                    Color(0xFF9C2E74),
                    Color(0xFF3D54A4),
                  ],
                ),
              ),
              child: DecoratedBox(
                decoration: const ShapeDecoration(
                  shape: StadiumBorder(),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x38FFFFFF), Color(0x14000000)],
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const _FourPointSparkle(size: 17),
                        const SizedBox(width: 6),
                        Text(
                          'AI Insights',
                          maxLines: 1,
                          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FourPointSparkle extends StatelessWidget {
  final double size;
  const _FourPointSparkle({required this.size});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(size: Size(size, size), painter: _SparklePainter());
  }
}

class _SparklePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;
    final w = size.width;
    final h = size.height;
    final cx = w / 2;
    final cy = h / 2;
    final path = Path()
      ..moveTo(cx, 0)
      ..quadraticBezierTo(cx, cy, w, cy)
      ..quadraticBezierTo(cx, cy, cx, h)
      ..quadraticBezierTo(cx, cy, 0, cy)
      ..quadraticBezierTo(cx, cy, cx, 0)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

Path _buildBubblePath(Size size) {
  const r = 22.0;
  const tailHeight = 12.0;
  const tailWidth = 22.0;
  final bottomY = size.height - tailHeight;
  final tailCenterX = math.max(r + tailWidth / 2, size.width - 34.0);
  return Path()
    ..moveTo(r, 0)
    ..lineTo(size.width - r, 0)
    ..quadraticBezierTo(size.width, 0, size.width, r)
    ..lineTo(size.width, bottomY - r)
    ..quadraticBezierTo(size.width, bottomY, size.width - r, bottomY)
    ..lineTo(tailCenterX + tailWidth / 2, bottomY)
    ..quadraticBezierTo(tailCenterX + 4, bottomY, tailCenterX, size.height)
    ..quadraticBezierTo(
      tailCenterX - 4,
      bottomY,
      tailCenterX - tailWidth / 2,
      bottomY,
    )
    ..lineTo(r, bottomY)
    ..quadraticBezierTo(0, bottomY, 0, bottomY - r)
    ..lineTo(0, r)
    ..quadraticBezierTo(0, 0, r, 0)
    ..close();
}

class _GlassBubbleClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) => _buildBubblePath(size);

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

class _GlassBubbleBorderPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final path = _buildBubblePath(size);
    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: 0.72),
          const Color(0xFF93C5FD).withValues(alpha: 0.35),
          const Color(0xFF38BDF8).withValues(alpha: 0.78),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(path, borderPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
