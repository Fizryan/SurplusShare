import 'package:flutter/foundation.dart';
import 'package:surplus_share/features/listing/domain/models/create_listing_input.dart';
import 'package:surplus_share/features/listing/domain/models/food_safety_declaration.dart';
import 'package:surplus_share/features/listing/domain/models/listing_channel.dart';
import 'package:surplus_share/features/listing/domain/models/pickup_window.dart';
import 'package:surplus_share/features/listing/domain/models/surplus_listing.dart';

/// Validated payload for editing an existing [SurplusListing].
///
/// Editing a listing updates future availability only; existing `Reservation`
/// records keep their immutable item snapshot and remain valid.
@immutable
class UpdateListingInput {
  const new({
    required this.title,
    required this.description,
    required this.channel,
    required this.originalPrice,
    required this.discountedPrice,
    required this.remainingQuantity,
    required this.pickupStart,
    required this.pickupEnd,
    this.discountFormat,
    this.imageKey,
    this.imageUrl,
    this.foodSafety,
  });

  final String title;
  final String description;
  final ListingChannel channel;
  final DiscountFormat? discountFormat;
  final int originalPrice;
  final int discountedPrice;
  final int remainingQuantity;
  final DateTime pickupStart;
  final DateTime pickupEnd;
  final String? imageKey;
  final String? imageUrl;
  final FoodSafetyDeclaration? foodSafety;

  PickupWindow get pickupWindow =>
      PickupWindow(start: pickupStart.toUtc(), end: pickupEnd.toUtc());

  String? validate({DateTime? now}) {
    if (title.trim().length < 3) {
      return 'Judul stok makanan minimal 3 karakter.';
    }
    if (description.trim().length < 5) {
      return 'Deskripsi stok makanan minimal 5 karakter.';
    }
    if (remainingQuantity < 0 || remainingQuantity > 500) {
      return 'Sisa stok harus berada di antara 0 hingga 500 porsi.';
    }

    final windowError = pickupWindow.validate(now: now);
    if (windowError != null) return windowError;

    if (foodSafety != null) {
      final safetyError = foodSafety!.validate(
        pickupWindow: pickupWindow,
        now: now,
      );
      if (safetyError != null) return safetyError;
    }

    switch (channel) {
      case ListingChannel.discount:
        if (originalPrice <= 0) {
          return 'Harga asli harus lebih dari 0.';
        }
        if (discountFormat == null) {
          return 'Format diskon (Flash Sale / Surprise Bag) wajib dipilih.';
        }
        if (discountedPrice < CreateListingInput.minDiscountedPrice) {
          return 'Harga diskon minimal Rp 2.000 agar dapat diproses '
              'pembayaran.';
        }
        if (discountedPrice >= originalPrice) {
          return 'Harga diskon harus lebih kecil dari harga asli.';
        }
        final percent = SurplusListing.calculateDiscountPercent(
          originalPrice: originalPrice,
          discountedPrice: discountedPrice,
        );
        if (percent < CreateListingInput.minDiscountPercent ||
            percent > CreateListingInput.maxDiscountPercent) {
          return 'Persentase diskon harus berada di antara '
              '${CreateListingInput.minDiscountPercent}% hingga '
              '${CreateListingInput.maxDiscountPercent}%.';
        }
      case ListingChannel.donation:
        if (originalPrice < 0) {
          return 'Harga asli tidak boleh negatif.';
        }
        if (discountedPrice != 0) {
          return 'Mode Donasi Gratis wajib memiliki harga 0.';
        }
        if (discountFormat != null) {
          return 'Mode Donasi Gratis tidak menggunakan format diskon.';
        }
    }

    return null;
  }
}
