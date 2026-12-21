import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

Color setupTint(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xffff655d)
    : const Color(0xffa71313);

class SetupCanvas extends StatelessWidget {
  const SetupCanvas({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(.94, -.85),
          radius: 1.05,
          colors: [
            dark ? const Color(0xff4b161c) : const Color(0xffffdeda),
            dark ? const Color(0xff0b0b0e) : const Color(0xfff4f4f8),
          ],
        ),
      ),
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500, maxHeight: 750),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class SetupGlass extends StatelessWidget {
  const SetupGlass({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? Colors.white : Colors.black;
    final radius = BorderRadius.circular(26);
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: ink.withValues(alpha: .11)),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withValues(alpha: dark ? .11 : .86),
                Colors.white.withValues(alpha: dark ? .04 : .52),
              ],
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

class SetupHeader extends StatelessWidget {
  const SetupHeader({
    this.step,
    this.busy = false,
    this.back,
    super.key,
  });
  final int? step;
  final bool busy;
  final VoidCallback? back;
  @override
  Widget build(BuildContext context) {
    final tint = setupTint(context);
    final ink = Theme.of(context).brightness == Brightness.dark
        ? Colors.white
        : Colors.black;
    final line = ink.withValues(alpha: .11);
    return Column(
      children: [
        Row(
          children: [
            if (back != null)
              IconButton(
                onPressed: busy ? null : back,
                tooltip: 'Back',
                icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
              ),
            const Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Quickies',
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 22,
                      letterSpacing: -1,
                    ),
                  ),
                ),
              ),
            ),
            if (step case final int current)
              Text(
                'STEP ${current + 1} OF 4',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                  fontSize: 11,
                  color: ink.withValues(alpha: .66),
                ),
              ),
          ],
        ),
        if (step case final int current) ...[
          const SizedBox(height: 14),
          Row(
            spacing: 5,
            children: [
              for (int i = 0; i < 4; i++)
                Expanded(
                  child: Container(
                    height: 3,
                    decoration: BoxDecoration(
                      color: i <= current ? tint : line,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
