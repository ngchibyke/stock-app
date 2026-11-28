import 'package:material_ui/material_ui.dart';

import 'pop_chip.dart';

/// A bottom-bar tab whose icon bounces when it is chosen. Both of the bar's
/// icon slots get the same kind of widget, so its state lives on when they
/// swap.
NavigationDestination popDestination({
  required bool chosen,
  required IconData outlined,
  required IconData filled,
  required String label,
}) {
  final icon = PopChip(
    selected: chosen,
    strength: 0.25,
    child: Icon(chosen ? filled : outlined),
  );
  return NavigationDestination(icon: icon, selectedIcon: icon, label: label);
}
