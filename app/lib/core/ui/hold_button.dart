import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';
import 'springy.dart';

/// A control for destructive actions: it must be held for [duration] while a
/// red fill sweeps across. Letting go early cancels and shows [hint].
///
/// People using a screen reader, switch access or a keyboard cannot be asked to
/// hold, so for them activating it calls [onAssistive], which should ask for
/// confirmation. Null callbacks disable it.
class HoldButton extends StatefulWidget {
  const HoldButton({
    super.key,
    required this.semanticLabel,
    required this.hint,
    required this.onHeld,
    required this.onAssistive,
    required this.child,
    this.radius = Tokens.radius,
  });

  final String semanticLabel;
  final String hint;
  final VoidCallback? onHeld;
  final VoidCallback? onAssistive;
  final Widget child;
  final double radius;

  static const Duration duration = Duration(milliseconds: 800);

  @override
  State<HoldButton> createState() => _HoldButtonState();
}

class _HoldButtonState extends State<HoldButton>
    with SingleTickerProviderStateMixin {
  // The hold is a safeguard, not decoration: it keeps its full length when the
  // system asks for animations to be reduced.
  late final AnimationController _fill =
      AnimationController(
        vsync: this,
        duration: HoldButton.duration,
        animationBehavior: AnimationBehavior.preserve,
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed) _complete();
      });

  bool _holding = false;

  bool get _enabled => widget.onHeld != null;

  void _start() {
    _holding = true;
    _fill.forward(from: 0);
  }

  void _complete() {
    if (!_holding) return;
    _holding = false;
    HapticFeedback.mediumImpact();
    _fill.value = 0;
    widget.onHeld?.call();
  }

  void _letGo({required bool hint}) {
    if (!_holding) return;
    _holding = false;
    _fill.animateBack(
      0,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
    if (hint) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(widget.hint)));
    }
  }

  @override
  void didUpdateWidget(HoldButton old) {
    super.didUpdateWidget(old);
    // A hold belongs to the thing it started on: if the button now stands for
    // something else, or can no longer be used, the hold is over.
    final changed = old.semanticLabel != widget.semanticLabel;
    if ((!_enabled || changed) && _holding) {
      _holding = false;
      _fill.value = 0;
    }
  }

  @override
  void dispose() {
    _fill.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final assistive = MediaQuery.accessibleNavigationOf(context);
    final ask = _enabled ? widget.onAssistive : null;
    final canHold = _enabled && !assistive;
    return MergeSemantics(
      child: Semantics(
        button: true,
        enabled: _enabled,
        label: widget.semanticLabel,
        excludeSemantics: true,
        onTap: ask,
        child: FocusableActionDetector(
          enabled: _enabled,
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                ask?.call();
                return null;
              },
            ),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTapDown: canHold ? (_) => _start() : null,
            onTapUp: canHold ? (_) => _letGo(hint: true) : null,
            onTapCancel: canHold ? () => _letGo(hint: false) : null,
            onTap: assistive ? ask : (canHold ? () {} : null),
            child: Springy(
              enabled: _enabled,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(widget.radius),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned.fill(
                      child: AnimatedBuilder(
                        animation: _fill,
                        builder: (context, _) => FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: _fill.value,
                          child: ColoredBox(
                            color: context.tokens.bad.withValues(alpha: 0.22),
                          ),
                        ),
                      ),
                    ),
                    ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: Tokens.minTap,
                        minHeight: Tokens.minTap,
                      ),
                      child: Center(
                        widthFactor: 1,
                        heightFactor: 1,
                        child: widget.child,
                      ),
                    ),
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
