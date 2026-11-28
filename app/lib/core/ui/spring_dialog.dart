import 'package:material_ui/material_ui.dart';

/// [showDialog] with a popup that springs into view. Only fades with reduced
/// motion. Tapping outside it closes it.
Future<T?> showSpringDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (context, _, _) => SafeArea(child: Builder(builder: builder)),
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
  );
}
