import 'package:flutter/foundation.dart';
import 'package:surplus_share/features/listing/domain/models/food_safety_declaration.dart';
import 'package:surplus_share/features/listing/domain/models/listing_channel.dart';

/// Reusable partner menu template for 1-tap recurring surplus uploads.
@immutable
class ListingTemplate {
  const new({
    required this.id,
    required this.title,
    required this.description,
    required this.channel,
    required this.originalPrice,
    required this.discountedPrice,
    required this.defaultQuantity,
    required this.pickupDurationHours,
    required this.halalStatus,
    required this.category,
    this.discountFormat,
    this.imageUrl,
  });

  factory fromJson(Map<String, dynamic> json) {
    final channelName = json['channel'] as String?;
    final formatName = json['discount_format'] as String?;
    final halalName = json['halal_status'] as String?;
    final categoryName = json['category'] as String?;
    return ListingTemplate(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      description: (json['description'] as String?) ?? '',
      channel: ListingChannel.values.firstWhere(
        (v) => v.name == channelName,
        orElse: () => ListingChannel.discount,
      ),
      discountFormat: formatName == null
          ? null
          : DiscountFormat.values.firstWhere(
              (v) => v.name == formatName,
              orElse: () => DiscountFormat.flashSale,
            ),
      originalPrice: (json['original_price'] as num?)?.toInt() ?? 0,
      discountedPrice: (json['discounted_price'] as num?)?.toInt() ?? 0,
      defaultQuantity: (json['default_quantity'] as num?)?.toInt() ?? 5,
      pickupDurationHours:
          (json['pickup_duration_hours'] as num?)?.toInt() ?? 2,
      halalStatus: HalalStatus.values.firstWhere(
        (v) => v.name == halalName,
        orElse: () => HalalStatus.halalCertified,
      ),
      category: FoodCategory.values.firstWhere(
        (v) => v.name == categoryName,
        orElse: () => FoodCategory.readyToEat,
      ),
      imageUrl: json['image_url'] as String?,
    );
  }

  final String id;
  final String title;
  final String description;
  final ListingChannel channel;
  final DiscountFormat? discountFormat;
  final int originalPrice;
  final int discountedPrice;
  final int defaultQuantity;
  final int pickupDurationHours;
  final HalalStatus halalStatus;
  final FoodCategory category;
  final String? imageUrl;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'description': description,
    'channel': channel.name,
    'discount_format': discountFormat?.name,
    'original_price': originalPrice,
    'discounted_price': discountedPrice,
    'default_quantity': defaultQuantity,
    'pickup_duration_hours': pickupDurationHours,
    'halal_status': halalStatus.name,
    'category': category.name,
    'image_url': imageUrl,
  };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ListingTemplate &&
        other.id == id &&
        other.title == title &&
        other.description == description &&
        other.channel == channel &&
        other.discountFormat == discountFormat &&
        other.originalPrice == originalPrice &&
        other.discountedPrice == discountedPrice &&
        other.defaultQuantity == defaultQuantity &&
        other.pickupDurationHours == pickupDurationHours &&
        other.halalStatus == halalStatus &&
        other.category == category &&
        other.imageUrl == imageUrl;
  }

  @override
  int get hashCode => Object.hash(
    id,
    title,
    description,
    channel,
    discountFormat,
    originalPrice,
    discountedPrice,
    defaultQuantity,
    pickupDurationHours,
    halalStatus,
    category,
    imageUrl,
  );
}
