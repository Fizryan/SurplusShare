import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:fpdart/fpdart.dart';
import 'package:surplus_share/core/network/api_endpoints.dart';
import 'package:surplus_share/core/network/api_response_parser.dart';

@immutable
class VolunteerLeaderboardItem {
  const new({
    required this.rank,
    required this.volunteerId,
    required this.name,
    required this.deliveredItems,
    this.imageUrl,
  });

  factory fromJson(Map<String, dynamic> json) {
    return VolunteerLeaderboardItem(
      rank: (json['rank'] as num?)?.toInt() ?? 0,
      volunteerId:
          (json['volunteerId'] ?? json['volunteer_id'])?.toString() ?? '',
      name: (json['name'] as String?)?.trim() ?? 'Relawan',
      imageUrl: ApiResponseParser.nonEmptyString(
        json['imageUrl'] ?? json['image_url'],
      ),
      deliveredItems:
          ((json['deliveredItems'] ?? json['delivered_items']) as num?)
              ?.toInt() ??
          0,
    );
  }

  final int rank;
  final String volunteerId;
  final String name;
  final String? imageUrl;
  final int deliveredItems;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is VolunteerLeaderboardItem &&
        other.rank == rank &&
        other.volunteerId == volunteerId &&
        other.name == name &&
        other.imageUrl == imageUrl &&
        other.deliveredItems == deliveredItems;
  }

  @override
  int get hashCode =>
      Object.hash(rank, volunteerId, name, imageUrl, deliveredItems);
}

@immutable
class PartnerLeaderboardItem {
  const new({
    required this.rank,
    required this.partnerId,
    required this.name,
    required this.soldItems,
    required this.donatedItems,
    required this.totalItems,
    this.imageUrl,
  });

  factory fromJson(Map<String, dynamic> json) {
    return PartnerLeaderboardItem(
      rank: (json['rank'] as num?)?.toInt() ?? 0,
      partnerId: (json['partnerId'] ?? json['partner_id'])?.toString() ?? '',
      name: (json['name'] as String?)?.trim() ?? 'Mitra',
      imageUrl: ApiResponseParser.nonEmptyString(
        json['imageUrl'] ?? json['image_url'],
      ),
      soldItems:
          ((json['soldItems'] ?? json['sold_items']) as num?)?.toInt() ?? 0,
      donatedItems:
          ((json['donatedItems'] ?? json['donated_items']) as num?)?.toInt() ??
          0,
      totalItems:
          ((json['totalItems'] ?? json['total_items']) as num?)?.toInt() ?? 0,
    );
  }

  final int rank;
  final String partnerId;
  final String name;
  final String? imageUrl;
  final int soldItems;
  final int donatedItems;
  final int totalItems;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PartnerLeaderboardItem &&
        other.rank == rank &&
        other.partnerId == partnerId &&
        other.name == name &&
        other.imageUrl == imageUrl &&
        other.soldItems == soldItems &&
        other.donatedItems == donatedItems &&
        other.totalItems == totalItems;
  }

  @override
  int get hashCode => Object.hash(
    rank,
    partnerId,
    name,
    imageUrl,
    soldItems,
    donatedItems,
    totalItems,
  );
}

@immutable
class ConsumerLeaderboardItem {
  const new({
    required this.rank,
    required this.consumerId,
    required this.name,
    required this.boughtItems,
    this.imageUrl,
  });

  factory fromJson(Map<String, dynamic> json) {
    return ConsumerLeaderboardItem(
      rank: (json['rank'] as num?)?.toInt() ?? 0,
      consumerId: (json['consumerId'] ?? json['consumer_id'])?.toString() ?? '',
      name: (json['name'] as String?)?.trim() ?? 'Konsumen',
      imageUrl: ApiResponseParser.nonEmptyString(
        json['imageUrl'] ?? json['image_url'],
      ),
      boughtItems:
          ((json['boughtItems'] ?? json['bought_items']) as num?)?.toInt() ?? 0,
    );
  }

  final int rank;
  final String consumerId;
  final String name;
  final String? imageUrl;
  final int boughtItems;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ConsumerLeaderboardItem &&
        other.rank == rank &&
        other.consumerId == consumerId &&
        other.name == name &&
        other.imageUrl == imageUrl &&
        other.boughtItems == boughtItems;
  }

  @override
  int get hashCode =>
      Object.hash(rank, consumerId, name, imageUrl, boughtItems);
}

@immutable
class LeaderboardSnapshot {
  const new({
    this.volunteers = const <VolunteerLeaderboardItem>[],
    this.partners = const <PartnerLeaderboardItem>[],
    this.consumers = const <ConsumerLeaderboardItem>[],
  });

  final List<VolunteerLeaderboardItem> volunteers;
  final List<PartnerLeaderboardItem> partners;
  final List<ConsumerLeaderboardItem> consumers;

  bool get isEmpty =>
      volunteers.isEmpty && partners.isEmpty && consumers.isEmpty;
}

/// Remote repository for `/api/v1/leaderboards/{volunteers|partners|consumers}`.
class RemoteLeaderboardRepository {
  const new({required this._dio});

  final Dio _dio;

  Future<Either<String, List<VolunteerLeaderboardItem>>>
  fetchVolunteers() async {
    try {
      final response = await _dio.get<dynamic>(
        ApiEndpoints.leaderboardVolunteers,
      );
      return right(
        List<VolunteerLeaderboardItem>.unmodifiable([
          for (final json in ApiResponseParser.unwrapList(response.data))
            VolunteerLeaderboardItem.fromJson(json),
        ]),
      );
    } on DioException catch (e) {
      return left(
        ApiResponseParser.extractErrorMessage(
          e,
          'Gagal memuat papan peringkat relawan.',
        ),
      );
    } on Object {
      return left('Gagal memproses papan peringkat relawan.');
    }
  }

  Future<Either<String, List<PartnerLeaderboardItem>>> fetchPartners() async {
    try {
      final response = await _dio.get<dynamic>(
        ApiEndpoints.leaderboardPartners,
      );
      return right(
        List<PartnerLeaderboardItem>.unmodifiable([
          for (final json in ApiResponseParser.unwrapList(response.data))
            PartnerLeaderboardItem.fromJson(json),
        ]),
      );
    } on DioException catch (e) {
      return left(
        ApiResponseParser.extractErrorMessage(
          e,
          'Gagal memuat papan peringkat mitra.',
        ),
      );
    } on Object {
      return left('Gagal memproses papan peringkat mitra.');
    }
  }

  Future<Either<String, List<ConsumerLeaderboardItem>>> fetchConsumers() async {
    try {
      final response = await _dio.get<dynamic>(
        ApiEndpoints.leaderboardConsumers,
      );
      return right(
        List<ConsumerLeaderboardItem>.unmodifiable([
          for (final json in ApiResponseParser.unwrapList(response.data))
            ConsumerLeaderboardItem.fromJson(json),
        ]),
      );
    } on DioException catch (e) {
      return left(
        ApiResponseParser.extractErrorMessage(
          e,
          'Gagal memuat papan peringkat konsumen.',
        ),
      );
    } on Object {
      return left('Gagal memproses papan peringkat konsumen.');
    }
  }

  Future<LeaderboardSnapshot> fetchAll() async {
    final (volunteersRes, partnersRes, consumersRes) = await (
      fetchVolunteers(),
      fetchPartners(),
      fetchConsumers(),
    ).wait;
    return LeaderboardSnapshot(
      volunteers: volunteersRes.fold(
        (_) => const <VolunteerLeaderboardItem>[],
        (list) => list,
      ),
      partners: partnersRes.fold(
        (_) => const <PartnerLeaderboardItem>[],
        (list) => list,
      ),
      consumers: consumersRes.fold(
        (_) => const <ConsumerLeaderboardItem>[],
        (list) => list,
      ),
    );
  }
}
