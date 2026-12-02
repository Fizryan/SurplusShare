import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/app/router/router_extensions.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';
import 'package:surplus_share/features/listing/presentation/widgets/listing_photo_view.dart';

/// Reusable horizontal gallery for KYC document photos backed by
/// [ListingPhotoView] (loading state, diagnostic log, 1-tap refresh retry)
/// with a full-screen zoomable viewer on tap.
class KycDocumentPreviewGallery extends StatelessWidget {
  const new({
    required this.imageUrls,
    this.itemHeight = 124,
    this.itemWidth = 176,
    super.key,
  });

  final List<String> imageUrls;
  final double itemHeight;
  final double itemWidth;

  Future<void> _openFullPreview(BuildContext context, String imageUrl) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: SafeArea(
          child: Stack(
            children: [
              Center(
                child: InteractiveViewer(
                  maxScale: 4,
                  child: ListingPhotoView(
                    imageUrl: imageUrl,
                    height: MediaQuery.sizeOf(dialogContext).height * 0.8,
                    width: MediaQuery.sizeOf(dialogContext).width,
                    borderRadius: 0,
                    fit: BoxFit.contain,
                    fallbackIcon: Icons.description_outlined,
                  ),
                ),
              ),
              Positioned(
                top: AppSpacing.md,
                right: AppSpacing.md,
                child: IconButton.filledTonal(
                  key: const Key('kyc_photo_preview_close'),
                  tooltip: 'Tutup pratinjau',
                  onPressed: () => dialogContext.safePop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (imageUrls.isEmpty) return const SizedBox.shrink();

    if (imageUrls.length == 1) {
      final url = imageUrls.first;
      return _KycPhotoTile(
        imageUrl: url,
        height: itemHeight,
        width: double.infinity,
        onTap: () => unawaited(_openFullPreview(context, url)),
      );
    }

    return SizedBox(
      height: itemHeight,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: imageUrls.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
        itemBuilder: (context, index) {
          final url = imageUrls[index];
          return _KycPhotoTile(
            imageUrl: url,
            height: itemHeight,
            width: itemWidth,
            onTap: () => unawaited(_openFullPreview(context, url)),
          );
        },
      ),
    );
  }
}

class _KycPhotoTile extends StatelessWidget {
  const new({
    required this.imageUrl,
    required this.height,
    required this.width,
    required this.onTap,
  });

  final String imageUrl;
  final double height;
  final double width;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Stack(
        children: [
          ListingPhotoView(
            imageUrl: imageUrl,
            height: height,
            width: width,
            fallbackIcon: Icons.description_outlined,
          ),
          Positioned(
            right: AppSpacing.xs,
            bottom: AppSpacing.xs,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xs,
                vertical: 3,
              ),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                borderRadius: AppRadius.circular(AppRadius.sm),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.zoom_in_rounded, size: 13, color: Colors.white),
                  SizedBox(width: 3),
                  Text(
                    'Perbesar',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
