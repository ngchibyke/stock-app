import 'package:material_ui/material_ui.dart';

import 'springy.dart';
import 'wobble.dart';

/// Something that can be chosen: it squashes on touch and pops once when it
/// becomes [selected]. Used for chips and the bottom bar's icons.
class PopChip extends StatefulWidget {
  const PopChip({
    super.key,
    required this.selected,
    required this.child,
    this.strength = 0.08,
  });

  final bool selected;
  final Widget child;

  /// How far it grows at the top of the pop.
  final double strength;

  @override
  State<PopChip> createState() => _PopChipState();
}

class _PopChipState extends State<PopChip> {
  int _pops = 0;

  @override
  void didUpdateWidget(PopChip old) {
    super.didUpdateWidget(old);
    if (widget.selected && !old.selected) _pops++;
  }

  @override
  Widget build(BuildContext context) => Springy(
    child: Wobble(
      trigger: _pops,
      effect: WobbleEffect.pulse,
      strength: widget.strength,
      child: widget.child,
    ),
  );
}
