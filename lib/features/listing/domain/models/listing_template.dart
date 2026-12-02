import 'package:flutter/foundation.dart';
import 'package:surplus_share/core/network/api_response_parser.dart';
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
    this.imageKey,
    this.allergens = const <FoodAllergen>{},
    this.hygienist = true,
    this.note,
  });

  factory fromJson(Map<String, dynamic> json) {
    final channelName = json['channel'] as String?;
    final formatName =
        (json['promoFormat'] ?? json['discount_format']) as String?;
    final halalName = (json['halal'] ?? json['halal_status']) as String?;
    final categoryName = json['category'] as String?;
    final rawAllergens = json['allergens'];
    final parsedAllergens = <FoodAllergen>{
      if (rawAllergens is Iterable)
        for (final entry in rawAllergens)
          if (entry is String) ?FoodAllergen.fromApiValue(entry),
    };

    return ListingTemplate(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] ?? json['name']) as String? ?? '',
      description: (json['description'] as String?) ?? '',
      channel: ListingChannel.fromApiValue(channelName),
      discountFormat: DiscountFormat.fromApiValue(formatName),
      originalPrice:
          ((json['originalPrice'] ?? json['original_price']) as num?)
              ?.toInt() ??
          0,
      discountedPrice:
          ((json['discountedPrice'] ?? json['discounted_price']) as num?)
              ?.toInt() ??
          0,
      defaultQuantity: (json['default_quantity'] as num?)?.toInt() ?? 5,
      pickupDurationHours:
          (json['pickup_duration_hours'] as num?)?.toInt() ?? 2,
      halalStatus: HalalStatus.fromApiValue(halalName),
      category: FoodCategory.fromApiValue(categoryName),
      imageUrl: ApiResponseParser.nonEmptyString(
        json['imageUrl'] ?? json['image_url'],
      ),
      imageKey: ApiResponseParser.nonEmptyString(
        json['imageKey'] ?? json['image_key'],
      ),
      allergens: Set<FoodAllergen>.unmodifiable(parsedAllergens),
      hygienist: json['hygienist'] as bool? ?? true,
      note: ApiResponseParser.nonEmptyString(json['note']),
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
  final String? imageKey;
  final Set<FoodAllergen> allergens;
  final bool hygienist;
  final String? note;

  /// Strict payload for `POST /api/v1/listing-templates`
  /// (`additionalProperties: false`).
  Map<String, dynamic> toCreateRequestJson() {
    final trimmedTitle = title.trim();
    final trimmedDesc = description.trim();
    final trimmedNote = note?.trim();
    return <String, dynamic>{
      'name': trimmedTitle,
      'title': trimmedTitle,
      'description': trimmedDesc,
      'channel': channel.apiValue,
      if (channel == ListingChannel.discount) ...<String, dynamic>{
        'promoFormat': (discountFormat ?? DiscountFormat.flashSale).apiValue,
        'originalPrice': originalPrice,
        'discountedPrice': discountedPrice,
      },
      'halal': halalStatus.apiValue,
      'category': category.apiValue,
      'allergens': [for (final allergen in allergens) allergen.apiValue],
      'hygienist': hygienist,
      if (trimmedNote != null && trimmedNote.isNotEmpty) 'note': trimmedNote,
      'imageKey': imageKey ?? '',
    };
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'description': description,
    'channel': channel.apiValue,
    'discount_format': discountFormat?.apiValue,
    'original_price': originalPrice,
    'discounted_price': discountedPrice,
    'default_quantity': defaultQuantity,
    'pickup_duration_hours': pickupDurationHours,
    'halal_status': halalStatus.apiValue,
    'category': category.apiValue,
    'image_url': imageUrl,
    'image_key': imageKey,
    'allergens': [for (final allergen in allergens) allergen.apiValue],
    'hygienist': hygienist,
    'note': note,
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
        other.imageUrl == imageUrl &&
        other.imageKey == imageKey &&
        setEquals(other.allergens, allergens) &&
        other.hygienist == hygienist &&
        other.note == note;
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
    imageKey,
    Object.hashAllUnordered(allergens),
    hygienist,
    note,
  );
}
