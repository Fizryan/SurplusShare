import 'package:flutter/foundation.dart';
import 'package:surplus_share/core/network/api_response_parser.dart';
import 'package:surplus_share/features/listing/domain/models/food_safety_declaration.dart';
import 'package:surplus_share/features/listing/domain/models/listing_channel.dart';
import 'package:surplus_share/features/listing/domain/models/pickup_window.dart';
import 'package:surplus_share/features/location/domain/models/geo_point.dart';

@immutable
class SurplusListing {
  const new({
    required this.id,
    required this.partnerId,
    required this.partnerName,
    required this.title,
    required this.description,
    required this.channel,
    required this.originalPrice,
    required this.discountedPrice,
    required this.totalQuantity,
    required this.remainingQuantity,
    required this.pickupWindow,
    required this.status,
    required this.createdAt,
    this.volunteerAllocatedPortions = 0,
    this.discountFormat,
    this.convertedToDonationAt,
    this.location,
    this.address,
    this.imageKey,
    this.imageUrl,
    this.foodSafety,
    this.ratingAvg,
    this.reviewCount = 0,
  });

  factory fromJson(Map<String, dynamic> json) {
    final channelName = json['channel'] as String?;
    final formatName =
        (json['promoFormat'] ?? json['discount_format']) as String?;
    final statusName = json['status'] as String?;
    final rawPartner = json['partner'];
    final partnerMap = rawPartner is Map
        ? Map<String, dynamic>.from(rawPartner)
        : null;
    final rawLocation = json['location'];
    final locationMap = rawLocation is Map
        ? Map<String, dynamic>.from(rawLocation)
        : null;
    final rawSafety = json['food_safety'];
    final rawConverted =
        (json['convertedAt'] ?? json['converted_to_donation_at']) as String?;

    final createdAt =
        DateTime.tryParse(
          (json['createdAt'] ?? json['created_at'])?.toString() ?? '',
        )?.toUtc() ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    final rawWindow = json['pickupWindow'] ?? json['pickup_window'];
    final rawSafeUntil = (json['safeUntil'] ?? json['safe_until'])?.toString();
    final pickupWindow = rawWindow is Map
        ? PickupWindow.fromJson(Map<String, dynamic>.from(rawWindow))
        : PickupWindow(
            start: createdAt,
            end:
                (rawSafeUntil != null
                    ? DateTime.tryParse(rawSafeUntil)?.toUtc()
                    : null) ??
                createdAt.add(const Duration(hours: 2)),
          );

    final remainingQty =
        ((json['remainingQty'] ?? json['remaining_quantity']) as num?)
            ?.toInt() ??
        0;
    final totalQty =
        ((json['totalQuantity'] ?? json['total_quantity']) as num?)?.toInt() ??
        remainingQty;

    final foodSafety = rawSafety is Map
        ? FoodSafetyDeclaration.fromJson(Map<String, dynamic>.from(rawSafety))
        : (rawSafeUntil != null ? FoodSafetyDeclaration.fromJson(json) : null);

    return SurplusListing(
      id: (json['id'] as String?) ?? '',
      partnerId:
          ((json['partnerId'] ?? json['partner_id'] ?? partnerMap?['id'])
              as String?) ??
          '',
      partnerName:
          (partnerMap?['name'] ?? json['partner_name'] ?? json['partnerName'])
              as String? ??
          '',
      title: (json['title'] as String?) ?? '',
      description: json['description'] as String? ?? '',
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
      totalQuantity: totalQty,
      remainingQuantity: remainingQty,
      volunteerAllocatedPortions:
          (json['volunteer_allocated_portions'] as num?)?.toInt() ?? 0,
      pickupWindow: pickupWindow,
      status: ListingStatus.fromApiValue(statusName),
      createdAt: createdAt,
      convertedToDonationAt: rawConverted == null
          ? null
          : DateTime.tryParse(rawConverted)?.toUtc(),
      location: locationMap != null ? GeoPoint.fromJson(locationMap) : null,
      address: (json['address'] ?? locationMap?['address']) as String?,
      imageKey: ApiResponseParser.nonEmptyString(
        json['imageKey'] ?? json['image_key'],
      ),
      imageUrl: ApiResponseParser.nonEmptyString(
        json['imageUrl'] ?? json['image_url'],
      ),
      foodSafety: foodSafety,
      ratingAvg: ((json['ratingAvg'] ?? json['rating_avg']) as num?)
          ?.toDouble(),
      reviewCount:
          ((json['reviewCount'] ?? json['review_count']) as num?)?.toInt() ?? 0,
    );
  }

  final String id;
  final String partnerId;
  final String partnerName;
  final String title;
  final String description;
  final ListingChannel channel;
  final DiscountFormat? discountFormat;
  final int originalPrice;
  final int discountedPrice;
  final int totalQuantity;
  final int remainingQuantity;
  final int volunteerAllocatedPortions;
  final PickupWindow pickupWindow;
  final ListingStatus status;
  final DateTime createdAt;
  final DateTime? convertedToDonationAt;
  final GeoPoint? location;
  final String? address;
  final String? imageKey;
  final String? imageUrl;
  final FoodSafetyDeclaration? foodSafety;
  final double? ratingAvg;
  final int reviewCount;

  DateTime get pickupStart => pickupWindow.start;
  DateTime get pickupEnd => pickupWindow.end;

  /// Single source of truth for discount percentage calculation.
  static int calculateDiscountPercent({
    required int originalPrice,
    required int discountedPrice,
  }) {
    if (originalPrice <= 0) return 0;
    return (((originalPrice - discountedPrice) * 100) / originalPrice).round();
  }

  /// Effective discount percentage (`100` for donation channel).
  int get discountPercent {
    if (channel == ListingChannel.donation) return 100;
    return calculateDiscountPercent(
      originalPrice: originalPrice,
      discountedPrice: discountedPrice,
    );
  }

  /// Automatically resolves to [ListingStatus.expired] once [pickupWindow]
  /// has passed, even before persisted status is reconciled.
  ListingStatus effectiveStatus({DateTime? now}) {
    if (status == ListingStatus.active && pickupWindow.isExpired(now: now)) {
      return ListingStatus.expired;
    }
    return status;
  }

  bool isAvailable({DateTime? now}) {
    return effectiveStatus(now: now) == ListingStatus.active &&
        remainingQuantity > 0;
  }

  bool canConvertToDonation({DateTime? now}) {
    return channel == ListingChannel.discount && isAvailable(now: now);
  }

  PickupCountdownSnapshot countdownSnapshot({
    DateTime? now,
    bool useLocalTime = true,
  }) {
    return pickupWindow.snapshot(now: now, useLocalTime: useLocalTime);
  }

  SurplusListing copyWith({
    String? title,
    String? description,
    ListingChannel? channel,
    DiscountFormat? discountFormat,
    bool clearDiscountFormat = false,
    int? originalPrice,
    int? discountedPrice,
    int? totalQuantity,
    int? remainingQuantity,
    int? volunteerAllocatedPortions,
    PickupWindow? pickupWindow,
    ListingStatus? status,
    DateTime? convertedToDonationAt,
    String? imageKey,
    String? imageUrl,
    FoodSafetyDeclaration? foodSafety,
    double? ratingAvg,
    int? reviewCount,
  }) {
    return SurplusListing(
      id: id,
      partnerId: partnerId,
      partnerName: partnerName,
      title: title ?? this.title,
      description: description ?? this.description,
      channel: channel ?? this.channel,
      discountFormat: clearDiscountFormat
          ? null
          : (discountFormat ?? this.discountFormat),
      originalPrice: originalPrice ?? this.originalPrice,
      discountedPrice: discountedPrice ?? this.discountedPrice,
      totalQuantity: totalQuantity ?? this.totalQuantity,
      remainingQuantity: remainingQuantity ?? this.remainingQuantity,
      volunteerAllocatedPortions:
          volunteerAllocatedPortions ?? this.volunteerAllocatedPortions,
      pickupWindow: pickupWindow ?? this.pickupWindow,
      status: status ?? this.status,
      createdAt: createdAt,
      convertedToDonationAt:
          convertedToDonationAt ?? this.convertedToDonationAt,
      location: location,
      address: address,
      imageKey: imageKey ?? this.imageKey,
      imageUrl: imageUrl ?? this.imageUrl,
      foodSafety: foodSafety ?? this.foodSafety,
      ratingAvg: ratingAvg ?? this.ratingAvg,
      reviewCount: reviewCount ?? this.reviewCount,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'partner_id': partnerId,
    'partner_name': partnerName,
    'title': title,
    'description': description,
    'channel': channel.name,
    'discount_format': discountFormat?.name,
    'original_price': originalPrice,
    'discounted_price': discountedPrice,
    'total_quantity': totalQuantity,
    'remaining_quantity': remainingQuantity,
    'volunteer_allocated_portions': volunteerAllocatedPortions,
    'pickup_window': pickupWindow.toJson(),
    'status': status.name,
    'created_at': createdAt.toUtc().toIso8601String(),
    'converted_to_donation_at': convertedToDonationAt
        ?.toUtc()
        .toIso8601String(),
    'location': location?.toJson(),
    'address': address,
    'image_key': imageKey,
    'image_url': imageUrl,
    'food_safety': foodSafety?.toJson(),
    'rating_avg': ratingAvg,
    'review_count': reviewCount,
  };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SurplusListing &&
        other.id == id &&
        other.partnerId == partnerId &&
        other.partnerName == partnerName &&
        other.title == title &&
        other.description == description &&
        other.channel == channel &&
        other.discountFormat == discountFormat &&
        other.originalPrice == originalPrice &&
        other.discountedPrice == discountedPrice &&
        other.totalQuantity == totalQuantity &&
        other.remainingQuantity == remainingQuantity &&
        other.volunteerAllocatedPortions == volunteerAllocatedPortions &&
        other.pickupWindow == pickupWindow &&
        other.status == status &&
        other.createdAt == createdAt &&
        other.convertedToDonationAt == convertedToDonationAt &&
        other.location == location &&
        other.address == address &&
        other.imageKey == imageKey &&
        other.imageUrl == imageUrl &&
        other.foodSafety == foodSafety &&
        other.ratingAvg == ratingAvg &&
        other.reviewCount == reviewCount;
  }

  @override
  int get hashCode => Object.hashAll([
    id,
    partnerId,
    partnerName,
    title,
    description,
    channel,
    discountFormat,
    originalPrice,
    discountedPrice,
    totalQuantity,
    remainingQuantity,
    volunteerAllocatedPortions,
    pickupWindow,
    status,
    createdAt,
    convertedToDonationAt,
    location,
    address,
    imageKey,
    imageUrl,
    foodSafety,
    ratingAvg,
    reviewCount,
  ]);
}
