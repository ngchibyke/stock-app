import 'package:material_ui/material_ui.dart';

/// [showDialog] with a popup that springs into view. Only fades with reduced
/// motion. Tapping outside it closes it.
Future<T?> showSpringDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  return Navigator.of(context, rootNavigator: true).push<T>(
    _SpringRoute<T>(
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (context, _, _) =>
          SafeArea(child: Builder(builder: builder)),
      transitionBuilder: (context, animation, _, child) {
        final faded = FadeTransition(opacity: animation, child: child);
        if (still) return faded;
        return ScaleTransition(
          key: const Key('spring-dialog-scale'),
          scale: Tween<double>(begin: 0.9, end: 1).animate(
            CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutBack,
              // Leaving is a plain shrink, with no overshoot.
              reverseCurve: Curves.easeIn,
            ),
          ),
          child: faded,
        );
      },
    ),
  );
}

/// Springs in over 220 ms but leaves as quickly as a stock popup, so it is
/// never in the way of the next tap.
class _SpringRoute<T> extends RawDialogRoute<T> {
  _SpringRoute({
    required super.pageBuilder,
    super.barrierDismissible,
    super.barrierLabel,
    super.barrierColor,
    super.transitionDuration,
    super.transitionBuilder,
  });

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 150);
}
