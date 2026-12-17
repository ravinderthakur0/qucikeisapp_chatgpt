import 'package:material_ui/material_ui.dart';

class GlassSurface extends StatelessWidget {
  const GlassSurface({
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 24,
    this.tint = const Color(0xff88b8e0),
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final Color base = dark ? const Color(0xff151920) : const Color(0xffeef1f7);
    final BorderRadius borderRadius = BorderRadius.circular(radius);
    return ClipRRect(
      borderRadius: borderRadius,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          border: Border.all(color: tint.withValues(alpha: dark ? .30 : .48)),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[
              Color.alphaBlend(tint.withValues(alpha: .16), base),
              base,
              Color.alphaBlend(const Color(0x20dca3ca), base),
            ],
          ),
        ),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}
