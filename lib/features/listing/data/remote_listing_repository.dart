import 'package:dio/dio.dart';
import 'package:fpdart/fpdart.dart';
import 'package:surplus_share/core/network/api_endpoints.dart';
import 'package:surplus_share/core/network/api_response_parser.dart';
import 'package:surplus_share/features/listing/data/listing_repository.dart';
import 'package:surplus_share/features/listing/domain/models/create_listing_input.dart';
import 'package:surplus_share/features/listing/domain/models/food_safety_declaration.dart';
import 'package:surplus_share/features/listing/domain/models/listing_channel.dart';
import 'package:surplus_share/features/listing/domain/models/listing_failure.dart';
import 'package:surplus_share/features/listing/domain/models/surplus_listing.dart';
import 'package:surplus_share/features/listing/domain/models/update_listing_input.dart';

class RemoteListingRepository implements ListingRepository {
  const new({required this._dio});

  final Dio _dio;

  @override
  Future<Either<ListingFailure, List<SurplusListing>>> getListings({
    ListingChannel? channel,
    FoodCategory? category,
    HalalStatus? halal,
    Set<FoodAllergen>? allergens,
    bool? hygienist,
    String? query,
    String? sort,
    int? page,
    int? limit,
  }) async {
    try {
      final params = <String, dynamic>{
        if (channel != null) 'channel': channel.apiValue,
        if (category != null) 'category': category.apiValue,
        if (halal != null) 'halal': halal.apiValue,
        if (allergens != null && allergens.isNotEmpty)
          'allergens': allergens.map((a) => a.apiValue).join(','),
        if (hygienist != null) 'hygienist': hygienist.toString(),
        if (query != null && query.trim().isNotEmpty) 'q': query.trim(),
        if (sort != null && sort.trim().isNotEmpty) 'sort': sort.trim(),
        'page': ?page,
        'limit': ?limit,
      };
      final response = await _dio.get<dynamic>(
        ApiEndpoints.listings,
        queryParameters: params.isEmpty ? null : params,
      );
      final rawList = ApiResponseParser.unwrapList(response.data);
      return right(
        List<SurplusListing>.unmodifiable([
          for (final json in rawList) SurplusListing.fromJson(json),
        ]),
      );
    } on DioException catch (e) {
      return left(_mapError(e));
    } on Object catch (e) {
      return left(ListingValidationFailure(e.toString()));
    }
  }

  @override
  Future<Either<ListingFailure, List<SurplusListing>>> getMyListings() async {
    try {
      final response = await _dio.get<dynamic>(ApiEndpoints.myListings);
      final rawList = ApiResponseParser.unwrapList(response.data);
      return right(
        List<SurplusListing>.unmodifiable([
          for (final json in rawList) SurplusListing.fromJson(json),
        ]),
      );
    } on DioException catch (e) {
      return left(_mapError(e));
    } on Object catch (e) {
      return left(ListingValidationFailure(e.toString()));
    }
  }

  @override
  Future<Either<ListingFailure, SurplusListing>> getListingById(
    String id,
  ) async {
    try {
      final response = await _dio.get<dynamic>(ApiEndpoints.listingById(id));
      return right(
        SurplusListing.fromJson(ApiResponseParser.unwrapMap(response.data)),
      );
    } on DioException catch (e) {
      return left(_mapError(e));
    } on Object catch (e) {
      return left(ListingValidationFailure(e.toString()));
    }
  }

  @override
  Future<Either<ListingFailure, SurplusListing>> createListing(
    CreateListingInput input,
  ) async {
    try {
      final safety = input.foodSafety;
      final safeUntil = (safety?.safeUntil ?? input.pickupEnd)
          .toUtc()
          .toIso8601String();
      final effectiveImageKey = _resolveImageKey(
        input.imageKey,
        input.imageUrl,
      );
      final isDiscount = input.channel == ListingChannel.discount;

      final payload = <String, dynamic>{
        'name': input.title.trim(),
        'title': input.title.trim(),
        'description': input.description.trim(),
        'channel': input.channel.apiValue,
        if (isDiscount) ...<String, dynamic>{
          if (input.discountFormat != null)
            'promoFormat': input.discountFormat!.apiValue,
          'originalPrice': input.originalPrice,
          'discountedPrice': input.discountedPrice,
        },
        'remainingQty': input.quantity,
        'safeUntil': safeUntil,
        'halal': (safety?.halalStatus ?? HalalStatus.halalFriendly).apiValue,
        'category': (safety?.category ?? FoodCategory.readyToEat).apiValue,
        'allergens': [
          for (final a in safety?.allergens ?? const <FoodAllergen>{})
            a.apiValue,
        ],
        'hygienist': safety?.hygieneConfirmed ?? true,
        if (safety?.storageNote != null &&
            safety!.storageNote!.trim().isNotEmpty)
          'note': safety.storageNote!.trim(),
        if (effectiveImageKey != null && effectiveImageKey.isNotEmpty)
          'imageKey': effectiveImageKey,
      };

      final response = await _dio.post<dynamic>(
        ApiEndpoints.listings,
        data: payload,
      );
      return right(
        SurplusListing.fromJson(ApiResponseParser.unwrapMap(response.data)),
      );
    } on DioException catch (e) {
      return left(_mapError(e));
    } on Object catch (e) {
      return left(ListingValidationFailure(e.toString()));
    }
  }

  @override
  Future<Either<ListingFailure, SurplusListing>> convertToDonation({
    required String listingId,
  }) {
    return _postSingle(ApiEndpoints.convertListingToDonation(listingId));
  }

  @override
  Future<Either<ListingFailure, SurplusListing>> claimStock({
    required String listingId,
    required int quantity,
  }) async {
    // Stock decrement is handled atomically by POST /reservations on backend.
    return left(
      const ListingValidationFailure(
        'Pengurangan stok dilakukan otomatis melalui endpoint reservasi.',
      ),
    );
  }

  @override
  Future<Either<ListingFailure, SurplusListing>> releaseStock({
    required String listingId,
    required int quantity,
  }) async {
    // Stock restoration is handled atomically by cancel/expiry on backend.
    return left(
      const ListingValidationFailure(
        'Pengembalian stok dilakukan otomatis saat pembatalan/kedaluwarsa.',
      ),
    );
  }

  @override
  Future<Either<ListingFailure, SurplusListing>> closeListing({
    required String listingId,
  }) {
    return _postSingle(ApiEndpoints.closeListing(listingId));
  }

  @override
  Future<Either<ListingFailure, SurplusListing>> allocateVolunteerPortions({
    required String listingId,
    required int portions,
  }) async {
    // Allocation to volunteers is handled by POST /distributions on backend.
    return left(
      const ListingValidationFailure(
        'Alokasi relawan dilakukan melalui endpoint distribusi.',
      ),
    );
  }

  @override
  Future<Either<ListingFailure, SurplusListing>> updateListing({
    required String listingId,
    required UpdateListingInput input,
  }) async {
    try {
      final safety = input.foodSafety;
      final safeUntil = (safety?.safeUntil ?? input.pickupEnd)
          .toUtc()
          .toIso8601String();
      final effectiveImageKey = _resolveImageKey(
        input.imageKey,
        input.imageUrl,
      );
      final isDiscount = input.channel == ListingChannel.discount;

      final payload = <String, dynamic>{
        'title': input.title.trim(),
        'description': input.description.trim(),
        if (isDiscount) ...<String, dynamic>{
          if (input.discountFormat != null)
            'promoFormat': input.discountFormat!.apiValue,
          'originalPrice': input.originalPrice,
          'discountedPrice': input.discountedPrice,
        },
        'remainingQty': input.remainingQuantity,
        'safeUntil': safeUntil,
        if (safety != null) ...<String, dynamic>{
          'halal': safety.halalStatus.apiValue,
          'category': safety.category.apiValue,
          'allergens': [for (final a in safety.allergens) a.apiValue],
          'hygienist': safety.hygieneConfirmed,
          if (safety.storageNote != null &&
              safety.storageNote!.trim().isNotEmpty)
            'note': safety.storageNote!.trim(),
        },
        if (effectiveImageKey != null && effectiveImageKey.isNotEmpty)
          'imageKey': effectiveImageKey,
      };

      final response = await _dio.patch<dynamic>(
        ApiEndpoints.listingById(listingId),
        data: payload,
      );
      return right(
        SurplusListing.fromJson(ApiResponseParser.unwrapMap(response.data)),
      );
    } on DioException catch (e) {
      return left(_mapError(e));
    } on Object catch (e) {
      return left(ListingValidationFailure(e.toString()));
    }
  }

  @override
  Future<Either<ListingFailure, Unit>> deleteListing({
    required String listingId,
  }) async {
    // Backend SPEC soft-closes listings via POST /listings/:id/close.
    final result = await closeListing(listingId: listingId);
    return result.map((_) => unit);
  }

  Future<Either<ListingFailure, SurplusListing>> _postSingle(
    String path, {
    Map<String, dynamic>? data,
  }) async {
    try {
      final response = await _dio.post<dynamic>(path, data: data);
      return right(
        SurplusListing.fromJson(ApiResponseParser.unwrapMap(response.data)),
      );
    } on DioException catch (e) {
      return left(_mapError(e));
    } on Object catch (e) {
      return left(ListingValidationFailure(e.toString()));
    }
  }

  /// Returns a valid R2 object key while rejecting HTTP(S) URLs so editing a
  /// listing without re-uploading a photo never corrupts `imageKey`.
  static String? _resolveImageKey(String? imageKey, String? imageUrl) {
    final key = imageKey?.trim();
    if (key != null && key.isNotEmpty) return key;
    final candidate = imageUrl?.trim();
    if (candidate == null || candidate.isEmpty) return null;
    if (candidate.startsWith('http://') || candidate.startsWith('https://')) {
      return null;
    }
    return candidate;
  }

  ListingFailure _mapError(DioException e) {
    final status = e.response?.statusCode;
    final code = ApiResponseParser.extractErrorCode(e);
    final message = ApiResponseParser.extractErrorMessage(
      e,
      'Gagal memproses permintaan listing.',
    );

    if (status == 401 || status == 403) {
      return ListingPermissionDeniedFailure(message);
    }
    if (status == 404) return ListingNotFoundFailure(message);
    if (code == 'LISTING_EXPIRED') return ListingExpiredFailure(message);
    if (status == 409 || code == 'INSUFFICIENT_STOCK') {
      return InsufficientStockFailure(message);
    }
    return ListingValidationFailure(message);
  }
}
