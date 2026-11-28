import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

enum WobbleEffect {
  /// A swing about the centre, for icons.
  shake,

  /// A swell, for badges and chips.
  pulse,

  /// A side to side shiver, for wide things such as fields.
  shiver,
}

/// Plays one short shake or pulse when [trigger] changes from one value to
/// another. Nothing moves for the first value, while it is null, or with
/// reduced motion.
class Wobble extends StatefulWidget {
  const Wobble({
    super.key,
    required this.trigger,
    required this.child,
    this.effect = WobbleEffect.shake,
    this.strength = 0.3,
  });

  final int? trigger;
  final Widget child;
  final WobbleEffect effect;

  /// How far a pulse grows at its peak.
  final double strength;

  @override
  State<Wobble> createState() => _WobbleState();
}

class _WobbleState extends State<Wobble> with SingleTickerProviderStateMixin {
  late final AnimationController _play = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 450),
  );

  @override
  void didUpdateWidget(Wobble old) {
    super.didUpdateWidget(old);
    final changed =
        old.trigger != null &&
        widget.trigger != null &&
        old.trigger != widget.trigger;
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (changed && !still) _play.forward(from: 0);
  }

  @override
  void dispose() {
    _play.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _play,
    child: widget.child,
    builder: (_, child) {
      // At rest (t is 0 or 1) the transform is the identity.
      final t = _play.isAnimating ? _play.value : 0.0;
      final transform = switch (widget.effect) {
        WobbleEffect.shake => Matrix4.rotationZ(
          math.sin(t * math.pi * 4) * 0.25 * (1 - t),
        ),
        WobbleEffect.pulse => () {
          final s = 1 + widget.strength * math.sin(math.pi * t);
          return Matrix4.diagonal3Values(s, s, 1);
        }(),
        WobbleEffect.shiver => Matrix4.translationValues(
          math.sin(t * math.pi * 6) * 8 * (1 - t),
          0,
          0,
        ),
      };
      return Transform(
        key: const Key('wobble'),
        alignment: Alignment.center,
        transform: transform,
        child: child,
      );
    },
  );
}
