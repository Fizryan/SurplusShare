import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';

/// Shared widget rendering a listing food photo from either HTTPS URL or local
/// file path, with safe fallback on error.
class ListingPhotoView extends StatelessWidget {
  const new({
    required this.imageUrl,
    required this.height,
    this.width,
    this.borderRadius = AppRadius.md,
    this.fallbackIcon = Icons.fastfood_outlined,
    super.key,
  });

  final String imageUrl;
  final double height;
  final double? width;
  final double borderRadius;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheHeight = (height * dpr).round().clamp(1, 2048);
    final cacheWidth = (width != null && width!.isFinite)
        ? (width! * dpr).round().clamp(1, 2048)
        : null;
    final trimmed = imageUrl.trim();
    final isNetwork = trimmed.toLowerCase().startsWith('http');

    Widget fallback(BuildContext _, Object _, StackTrace? _) {
      return Container(
        width: width,
        height: height,
        color: colorScheme.surfaceContainerHighest,
        alignment: Alignment.center,
        child: Icon(fallbackIcon, color: colorScheme.onSurfaceVariant),
      );
    }

    return ClipRRect(
      borderRadius: AppRadius.circular(borderRadius),
      child: isNetwork
          ? Image.network(
              trimmed,
              width: width,
              height: height,
              cacheWidth: cacheWidth,
              cacheHeight: cacheHeight,
              fit: BoxFit.cover,
              errorBuilder: fallback,
            )
          : Image.file(
              File(trimmed),
              width: width,
              height: height,
              cacheWidth: cacheWidth,
              cacheHeight: cacheHeight,
              fit: BoxFit.cover,
              errorBuilder: fallback,
            ),
    );
  }
}
