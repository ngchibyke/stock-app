import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// Squashes [child] while a finger is on it and springs back with a small
/// overshoot. It only watches the pointer, so it never competes with the
/// child's own tap or a surrounding scroll. Still with reduced motion.
class Springy extends StatefulWidget {
  const Springy({super.key, required this.child, this.enabled = true});

  final Widget child;
  final bool enabled;

  @override
  State<Springy> createState() => _SpringyState();
}

class _SpringyState extends State<Springy> {
  /// Where the finger went down; null while nothing is pressing.
  Offset? _from;

  void _set(Offset? from) {
    if (mounted && _from != from) setState(() => _from = from);
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    // A stock button that cannot be used does not move.
    final usable = switch (widget.child) {
      final ButtonStyleButton b => b.enabled,
      final IconButton b => b.onPressed != null,
      final FloatingActionButton b => b.onPressed != null,
      _ => true,
    };
    final pressed = _from != null && widget.enabled && usable && !still;
    return Listener(
      onPointerDown: (e) => _set(e.position),
      onPointerMove: (e) {
        final from = _from;
        if (from != null && (e.position - from).distance > kTouchSlop) {
          _set(null);
        }
      },
      onPointerUp: (_) => _set(null),
      onPointerCancel: (_) => _set(null),
      child: AnimatedScale(
        scale: pressed ? 0.96 : 1,
        duration: still
            ? Duration.zero
            : Duration(milliseconds: pressed ? 90 : 300),
        curve: pressed ? Curves.easeOut : Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}
