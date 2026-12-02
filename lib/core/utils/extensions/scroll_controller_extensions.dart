import 'package:material_ui/material_ui.dart';

/// Shared smooth scroll-to-top helper used when re-tapping active navigation
/// tabs across screens.
extension ScrollControllerX on ScrollController {
  void scrollToTop() {
    if (!hasClients) return;
    animateTo(
      0,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }
}
