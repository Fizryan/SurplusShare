import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/core/config/logger_config.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';

/// Shared widget rendering a listing food photo from either HTTPS URL or local
/// file path, with loading state, diagnostic logging, and 1-tap refresh retry
/// when a remote image fails to load.
class ListingPhotoView extends StatefulWidget {
  const new({
    required this.imageUrl,
    required this.height,
    this.width,
    this.borderRadius = AppRadius.md,
    this.fallbackIcon = Icons.fastfood_outlined,
    this.fit = BoxFit.cover,
    super.key,
  });

  final String imageUrl;
  final double height;
  final double? width;
  final double borderRadius;
  final IconData fallbackIcon;
  final BoxFit fit;

  @override
  State<ListingPhotoView> createState() => _ListingPhotoViewState();
}

class _ListingPhotoViewState extends State<ListingPhotoView> {
  int _retrySeed = 0;
  String? _loggedErrorKey;

  Future<void> _retryNetworkImage(
    String url, {
    int? cacheWidth,
    int? cacheHeight,
  }) async {
    final base = NetworkImage(url);
    final resized = ResizeImage.resizeIfNeeded(cacheWidth, cacheHeight, base);
    await resized.evict();
    await base.evict();
    if (!mounted) return;
    setState(() {
      _loggedErrorKey = null;
      _retrySeed++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheHeight = widget.height.isFinite
        ? (widget.height * dpr).round().clamp(1, 2048)
        : null;
    final cacheWidth = (widget.width != null && widget.width!.isFinite)
        ? (widget.width! * dpr).round().clamp(1, 2048)
        : null;
    final trimmed = widget.imageUrl.trim();
    final lower = trimmed.toLowerCase();
    final isNetwork =
        lower.startsWith('https://') || lower.startsWith('http://');

    Widget fallback(BuildContext _, Object error, StackTrace? _) {
      if (isNetwork) {
        final errorKey = '$trimmed#$_retrySeed';
        if (_loggedErrorKey != errorKey) {
          _loggedErrorKey = errorKey;
          LoggerConfig.logger.w(
            '[ListingPhotoView] Gagal memuat gambar dari $trimmed: $error',
          );
        }
      }
      final isCompact = widget.height < 96;
      return Container(
        width: widget.width,
        height: widget.height,
        color: colorScheme.surfaceContainerHighest,
        alignment: Alignment.center,
        child: isNetwork && !isCompact
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    widget.fallbackIcon,
                    size: 24,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  TextButton.icon(
                    key: const Key('listing_photo_retry_button'),
                    onPressed: () => unawaited(
                      _retryNetworkImage(
                        trimmed,
                        cacheWidth: cacheWidth,
                        cacheHeight: cacheHeight,
                      ),
                    ),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: Text(
                      'Muat ulang foto',
                      style: textTheme.labelSmall?.copyWith(
                        color: colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              )
            : Icon(widget.fallbackIcon, color: colorScheme.onSurfaceVariant),
      );
    }

    return ClipRRect(
      borderRadius: AppRadius.circular(widget.borderRadius),
      child: isNetwork
          ? Image.network(
              trimmed,
              key: ValueKey('net_${trimmed}_$_retrySeed'),
              width: widget.width,
              height: widget.height,
              cacheWidth: cacheWidth,
              cacheHeight: cacheHeight,
              fit: widget.fit,
              loadingBuilder: (context, child, loadingProgress) {
                if (loadingProgress == null) return child;
                final total = loadingProgress.expectedTotalBytes;
                final progress = total != null && total > 0
                    ? loadingProgress.cumulativeBytesLoaded / total
                    : null;
                return Container(
                  width: widget.width,
                  height: widget.height,
                  color: colorScheme.surfaceContainerHighest,
                  alignment: Alignment.center,
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      value: progress,
                      strokeWidth: 2,
                    ),
                  ),
                );
              },
              errorBuilder: fallback,
            )
          : Image.file(
              File(trimmed),
              width: widget.width,
              height: widget.height,
              cacheWidth: cacheWidth,
              cacheHeight: cacheHeight,
              fit: widget.fit,
              errorBuilder: fallback,
            ),
    );
  }
}
