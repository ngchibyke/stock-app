import 'package:material_ui/material_ui.dart';

/// A number that rolls to its next value: upward when it rises, downward when
/// it falls. Swaps at once with reduced motion.
class RollingNumber extends StatefulWidget {
  const RollingNumber({super.key, required this.value, this.style});

  final int value;
  final TextStyle? style;

  @override
  State<RollingNumber> createState() => _RollingNumberState();
}

class _RollingNumberState extends State<RollingNumber> {
  bool _rising = true;

  @override
  void didUpdateWidget(RollingNumber old) {
    super.didUpdateWidget(old);
    if (widget.value != old.value) _rising = widget.value > old.value;
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final text = Text(
      '${widget.value}',
      key: ValueKey(widget.value),
      textAlign: TextAlign.center,
      style: widget.style,
    );
    if (still) return text;
    return ClipRect(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        transitionBuilder: (child, a) {
          // The new number comes from one side; the old one leaves by the
          // other.
          final incoming = child.key == ValueKey(widget.value);
          final from = (incoming == _rising) ? 1.0 : -1.0;
          return SlideTransition(
            position: Tween(
              begin: Offset(0, from),
              end: Offset.zero,
            ).animate(a),
            child: FadeTransition(opacity: a, child: child),
          );
        },
        child: text,
      ),
    );
  }
}
