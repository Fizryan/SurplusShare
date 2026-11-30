import 'package:flutter/foundation.dart';
import 'package:surplus_share/core/utils/formatters/app_formatters.dart';

@immutable
class DailyDonationQuota {
  const new({
    required this.userId,
    required this.dateKey,
    required this.dailyLimit,
    required this.usedToday,
  });

  factory fromJson(Map<String, dynamic> json, {String fallbackUserId = ''}) {
    final used =
        ((json['used'] ?? json['used_today'] ?? json['usedToday']) as num?)
            ?.toInt() ??
        0;
    final rawLimit = (json['daily_limit'] ?? json['dailyLimit']) as num?;
    final rawRemaining = json['remaining'] as num?;
    final dailyLimit = rawLimit != null
        ? rawLimit.toInt()
        : (rawRemaining != null
              ? used + rawRemaining.toInt()
              : specDailyDonationQuota);

    return DailyDonationQuota(
      userId: (json['user_id'] ?? json['userId']) as String? ?? fallbackUserId,
      dateKey:
          (json['day'] ?? json['date_key'] ?? json['dateKey']) as String? ?? '',
      dailyLimit: dailyLimit,
      usedToday: used,
    );
  }

  static const int specDailyDonationQuota = 30;

  final String userId;
  final String dateKey;
  final int dailyLimit;
  final int usedToday;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'user_id': userId,
    'date_key': dateKey,
    'daily_limit': dailyLimit,
    'used_today': usedToday,
  };

  int get remaining => (dailyLimit - usedToday).clamp(0, dailyLimit);
  bool get isExhausted => remaining == 0;

  bool canClaim(int quantity) => quantity > 0 && quantity <= remaining;

  DailyDonationQuota copyWith({int? dailyLimit, int? usedToday}) {
    return DailyDonationQuota(
      userId: userId,
      dateKey: dateKey,
      dailyLimit: dailyLimit ?? this.dailyLimit,
      usedToday: usedToday ?? this.usedToday,
    );
  }

  /// Returns a canonical UTC date key (`YYYY-MM-DD`) used for daily resets.
  static String dateKeyFor(DateTime dateTime) =>
      AppFormatters.formatUtcIsoDate(dateTime);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DailyDonationQuota &&
        other.userId == userId &&
        other.dateKey == dateKey &&
        other.dailyLimit == dailyLimit &&
        other.usedToday == usedToday;
  }

  @override
  int get hashCode => Object.hash(userId, dateKey, dailyLimit, usedToday);
}
