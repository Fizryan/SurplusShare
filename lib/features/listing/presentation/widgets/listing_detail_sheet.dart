import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/app/router/router_extensions.dart';
import 'package:surplus_share/core/di/global_provider.dart';
import 'package:surplus_share/core/shared/widgets/app_status_chip.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';
import 'package:surplus_share/core/utils/external_map_launcher.dart';
import 'package:surplus_share/core/utils/formatters/app_formatters.dart';
import 'package:surplus_share/features/feedback/presentation/provider/feedback_provider.dart';
import 'package:surplus_share/features/listing/domain/models/food_safety_declaration.dart';
import 'package:surplus_share/features/listing/domain/models/listing_channel.dart';
import 'package:surplus_share/features/listing/domain/models/surplus_listing.dart';
import 'package:surplus_share/features/listing/presentation/widgets/listing_photo_view.dart';
import 'package:surplus_share/features/location/domain/models/geo_point.dart';

/// Bottom sheet displaying full surplus listing details: zoomable photo,
/// price/savings, remaining stock, Halal MUI certificate, food category,
/// allergen warning chips, pickup window, description, Google Maps, and CTA.
class ListingDetailSheet extends ConsumerWidget {
  const new({required this.listing, this.onAction, super.key});

  final SurplusListing listing;
  final VoidCallback? onAction;

  static Future<void> openStoreMap(WidgetRef ref, GeoPoint location) async {
    final snack = ref.read(snackbarServiceProvider);
    final opened = await ExternalMapLauncher.openPin(location);
    if (!opened) {
      snack.showError('Tidak dapat membuka Google Maps.');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final isDonation = listing.channel == ListingChannel.donation;
    final safety = listing.foodSafety;
    final normalPriceLabel = AppFormatters.formatRupiah(listing.originalPrice);
    final hasImage =
        listing.imageUrl != null && listing.imageUrl!.trim().isNotEmpty;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.xs,
          AppSpacing.lg,
          AppSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (hasImage)
              Stack(
                children: [
                  ClipRRect(
                    borderRadius: AppRadius.circular(AppRadius.lg),
                    child: InteractiveViewer(
                      maxScale: 3,
                      child: ListingPhotoView(
                        imageUrl: listing.imageUrl!,
                        height: 210,
                        width: double.infinity,
                        borderRadius: 0,
                      ),
                    ),
                  ),
                  Positioned(
                    top: AppSpacing.sm,
                    right: AppSpacing.sm,
                    child: IconButton.filledTonal(
                      key: const Key('listing_detail_close_button'),
                      tooltip: 'Tutup detail',
                      onPressed: () => context.safePop(),
                      icon: const Icon(Icons.close_rounded, size: 18),
                    ),
                  ),
                  Positioned(
                    left: AppSpacing.sm,
                    bottom: AppSpacing.sm,
                    child: AppStatusChip(
                      label: isDonation ? 'Donasi Gratis' : 'Diskon Surplus',
                      icon: isDonation
                          ? Icons.volunteer_activism_outlined
                          : Icons.local_offer_outlined,
                      tone: isDonation
                          ? AppChipTone.secondary
                          : AppChipTone.primary,
                    ),
                  ),
                ],
              )
            else
              Row(
                children: [
                  AppStatusChip(
                    label: isDonation ? 'Donasi Gratis' : 'Diskon Surplus',
                    icon: isDonation
                        ? Icons.volunteer_activism_outlined
                        : Icons.local_offer_outlined,
                    tone: isDonation
                        ? AppChipTone.secondary
                        : AppChipTone.primary,
                  ),
                  const Spacer(),
                  IconButton(
                    key: const Key('listing_detail_close_button'),
                    tooltip: 'Tutup detail',
                    onPressed: () => context.safePop(),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
            const SizedBox(height: AppSpacing.md),
            Text(
              listing.title,
              style: textTheme.titleLarge?.copyWith(
                color: colorScheme.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Row(
              children: [
                Icon(
                  Icons.storefront_outlined,
                  size: 16,
                  color: colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    listing.partnerName,
                    style: textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
            if (listing.address != null &&
                listing.address!.trim().isNotEmpty) ...[
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.place_outlined,
                    size: 16,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      listing.address!,
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerLow,
                borderRadius: AppRadius.circular(AppRadius.md),
                border: Border.all(color: colorScheme.outlineVariant),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isDonation
                              ? 'Gratis (Donasi)'
                              : AppFormatters.formatRupiah(
                                  listing.discountedPrice,
                                ),
                          style: textTheme.titleMedium?.copyWith(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (!isDonation && listing.originalPrice > 0)
                          Text(
                            'Normal $normalPriceLabel • '
                            'Hemat ${listing.discountPercent}%',
                            style: textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  AppStatusChip(
                    label: 'Sisa ${listing.remainingQuantity} porsi',
                    icon: Icons.inventory_2_outlined,
                    tone: listing.remainingQuantity > 0
                        ? AppChipTone.primary
                        : AppChipTone.error,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            if (safety != null) ...[
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  AppStatusChip(
                    label:
                        safety.halalStatus == HalalStatus.halalCertified &&
                            safety.halalCertificateCode != null &&
                            safety.halalCertificateCode!.isNotEmpty
                        ? 'Halal MUI • ${safety.halalCertificateCode}'
                        : AppFormatters.halalLabel(safety.halalStatus),
                    icon: safety.halalStatus.isHalal
                        ? Icons.verified_outlined
                        : Icons.info_outline_rounded,
                    tone: safety.halalStatus.isHalal
                        ? AppChipTone.primary
                        : AppChipTone.error,
                  ),
                  AppStatusChip(
                    label: AppFormatters.foodCategoryLabel(safety.category),
                  ),
                  AppStatusChip(
                    label:
                        'Aman s/d '
                        '${AppFormatters.formatWibTime(safety.safeUntil)}',
                    icon: Icons.health_and_safety_outlined,
                  ),
                  for (final allergen in safety.allergens)
                    AppStatusChip(
                      label:
                          'Alergen: ${AppFormatters.allergenLabel(allergen)}',
                      icon: Icons.warning_amber_rounded,
                      tone: AppChipTone.tertiary,
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            Row(
              children: [
                Icon(
                  Icons.schedule_rounded,
                  size: 16,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    'Jendela ambil: '
                    '${listing.pickupWindow.formatWindowRange()}',
                    style: textTheme.labelMedium?.copyWith(
                      color: colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            if (listing.description.trim().isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              Text(
                'Deskripsi',
                style: textTheme.labelLarge?.copyWith(
                  color: colorScheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                listing.description,
                style: textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            _ListingReviewsSection(
              listingId: listing.id,
              partnerId: listing.partnerId,
            ),
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                if (listing.location != null) ...[
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('listing_detail_maps_button'),
                      onPressed: () => ListingDetailSheet.openStoreMap(
                        ref,
                        listing.location!,
                      ),
                      icon: const Icon(Icons.directions_outlined, size: 18),
                      label: const Text('Google Maps'),
                    ),
                  ),
                  if (onAction != null) const SizedBox(width: AppSpacing.sm),
                ],
                if (onAction != null)
                  Expanded(
                    child: FilledButton(
                      key: const Key('listing_detail_action_button'),
                      onPressed: () {
                        context.safePop();
                        onAction!();
                      },
                      child: Text(
                        isDonation ? 'Klaim Donasi' : 'Pesan Sekarang',
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ListingReviewsSection extends ConsumerWidget {
  const new({required this.listingId, required this.partnerId});

  final String listingId;
  final String partnerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ratingAsync = ref.watch(partnerRatingProvider(partnerId));
    final reviewsAsync = ref.watch(listingReviewsProvider(listingId));
    final rating = ratingAsync.asData?.value;
    final reviews = reviewsAsync.asData?.value ?? const [];

    if ((rating == null || rating.reviewCount == 0) && reviews.isEmpty) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.star_rounded, size: 18, color: Colors.amber.shade700),
              const SizedBox(width: AppSpacing.xs),
              Text(
                rating != null && rating.ratingAvg != null
                    ? 'Rating Mitra ${rating.ratingAvg!.toStringAsFixed(1)} '
                          '(${rating.reviewCount} ulasan)'
                    : 'Ulasan Paket (${reviews.length})',
                style: textTheme.labelLarge?.copyWith(
                  color: colorScheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          for (final review in reviews.take(3))
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(
                review.comment != null && review.comment!.trim().isNotEmpty
                    ? '★ ${review.rating} • ${review.comment!.trim()}'
                    : '★ ${review.rating}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
