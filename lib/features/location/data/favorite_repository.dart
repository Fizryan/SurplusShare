import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fpdart/fpdart.dart';
import 'package:surplus_share/core/auth/provider/auth_provider.dart';
import 'package:surplus_share/core/network/api_endpoints.dart';
import 'package:surplus_share/core/network/api_response_parser.dart';

@immutable
class FavoritePartner {
  const new({
    required this.id,
    required this.partnerId,
    this.partnerName,
    this.partnerImage,
    this.locationLat,
    this.locationLng,
    this.locationAddress,
  });

  factory fromJson(Map<String, dynamic> json) {
    return FavoritePartner(
      id: json['id'] as String? ?? '',
      partnerId: (json['partnerId'] ?? json['partner_id']) as String? ?? '',
      partnerName: json['partnerName'] as String?,
      partnerImage: json['partnerImage'] as String?,
      locationLat: (json['locationLat'] as num?)?.toDouble(),
      locationLng: (json['locationLng'] as num?)?.toDouble(),
      locationAddress: json['locationAddress'] as String?,
    );
  }

  final String id;
  final String partnerId;
  final String? partnerName;
  final String? partnerImage;
  final double? locationLat;
  final double? locationLng;
  final String? locationAddress;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is FavoritePartner &&
        other.id == id &&
        other.partnerId == partnerId &&
        other.partnerName == partnerName &&
        other.partnerImage == partnerImage &&
        other.locationLat == locationLat &&
        other.locationLng == locationLng &&
        other.locationAddress == locationAddress;
  }

  @override
  int get hashCode => Object.hash(
    id,
    partnerId,
    partnerName,
    partnerImage,
    locationLat,
    locationLng,
    locationAddress,
  );
}

abstract interface class FavoriteRepository {
  Future<Either<String, List<FavoritePartner>>> getFavorites();

  Future<Either<String, FavoritePartner>> addFavorite(String partnerId);

  Future<Either<String, void>> removeFavorite(String partnerId);
}

final class InMemoryFavoriteRepository implements FavoriteRepository {
  final Map<String, FavoritePartner> _items = <String, FavoritePartner>{};

  @override
  Future<Either<String, List<FavoritePartner>>> getFavorites() async {
    return Right(List<FavoritePartner>.unmodifiable(_items.values));
  }

  @override
  Future<Either<String, FavoritePartner>> addFavorite(String partnerId) async {
    final fav = FavoritePartner(id: 'fav-$partnerId', partnerId: partnerId);
    _items[partnerId] = fav;
    return Right(fav);
  }

  @override
  Future<Either<String, void>> removeFavorite(String partnerId) async {
    _items.remove(partnerId);
    return const Right(null);
  }
}

final class RemoteFavoriteRepository implements FavoriteRepository {
  const new(this._dio);

  final Dio _dio;

  @override
  Future<Either<String, List<FavoritePartner>>> getFavorites() async {
    try {
      final response = await _dio.get<dynamic>(ApiEndpoints.favorites);
      final rawList = ApiResponseParser.unwrapList(response.data);
      return Right(
        List<FavoritePartner>.unmodifiable([
          for (final item in rawList) FavoritePartner.fromJson(item),
        ]),
      );
    } on DioException catch (e) {
      return Left(
        ApiResponseParser.extractErrorMessage(
          e,
          'Gagal memuat daftar mitra favorit.',
        ),
      );
    } on Object catch (e) {
      return Left(e.toString());
    }
  }

  @override
  Future<Either<String, FavoritePartner>> addFavorite(String partnerId) async {
    try {
      final response = await _dio.post<dynamic>(
        ApiEndpoints.favorites,
        data: <String, dynamic>{'partnerId': partnerId},
      );
      return Right(
        FavoritePartner.fromJson(ApiResponseParser.unwrapMap(response.data)),
      );
    } on DioException catch (e) {
      return Left(
        ApiResponseParser.extractErrorMessage(
          e,
          'Gagal menambahkan mitra favorit.',
        ),
      );
    } on Object catch (e) {
      return Left(e.toString());
    }
  }

  @override
  Future<Either<String, void>> removeFavorite(String partnerId) async {
    try {
      await _dio.delete<dynamic>(ApiEndpoints.favoriteByPartnerId(partnerId));
      return const Right(null);
    } on DioException catch (e) {
      return Left(
        ApiResponseParser.extractErrorMessage(
          e,
          'Gagal menghapus mitra favorit.',
        ),
      );
    } on Object catch (e) {
      return Left(e.toString());
    }
  }
}

final favoriteRepositoryProvider = Provider<FavoriteRepository>((ref) {
  final config = ref.watch(apiConfigProvider);
  if (config.isDemoMode) {
    return InMemoryFavoriteRepository();
  }
  return RemoteFavoriteRepository(ref.watch(authenticatedDioProvider));
});
