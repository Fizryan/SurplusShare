import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';

/// Shared Open & Share PDF action button pair for CSR reports and Volunteer
/// certificates so error handling and styling remain SSOT.
class PdfExportActionsRow extends StatelessWidget {
  const new({
    required this.onOpen,
    required this.onShare,
    this.openButtonKey,
    this.shareButtonKey,
    super.key,
  });

  final Future<void> Function() onOpen;
  final Future<void> Function() onShare;
  final Key? openButtonKey;
  final Key? shareButtonKey;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        OutlinedButton.icon(
          key: openButtonKey,
          onPressed: () => unawaited(onOpen()),
          icon: const Icon(Icons.open_in_new_rounded, size: 18),
          label: const Text('Buka PDF'),
        ),
        OutlinedButton.icon(
          key: shareButtonKey,
          onPressed: () => unawaited(onShare()),
          icon: const Icon(Icons.share_rounded, size: 18),
          label: const Text('Bagikan PDF'),
        ),
      ],
    );
  }
}
