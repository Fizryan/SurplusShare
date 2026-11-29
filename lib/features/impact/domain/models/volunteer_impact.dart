import 'package:flutter/foundation.dart';
import 'package:surplus_share/features/distribution/domain/models/distribution_task.dart';
import 'package:surplus_share/features/impact/domain/policy/impact_calculator.dart';

@immutable
class VolunteerLeaderboardEntry {
  const new({
    required this.volunteerId,
    required this.volunteerName,
    required this.deliveredTasks,
    required this.totalPortions,
    required this.foodSavedKg,
    required this.co2AvoidedKg,
  });

  final String volunteerId;
  final String volunteerName;
  final int deliveredTasks;
  final int totalPortions;
  final double foodSavedKg;
  final double co2AvoidedKg;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is VolunteerLeaderboardEntry &&
        other.volunteerId == volunteerId &&
        other.volunteerName == volunteerName &&
        other.deliveredTasks == deliveredTasks &&
        other.totalPortions == totalPortions &&
        other.foodSavedKg == foodSavedKg &&
        other.co2AvoidedKg == co2AvoidedKg;
  }

  @override
  int get hashCode => Object.hash(
    volunteerId,
    volunteerName,
    deliveredTasks,
    totalPortions,
    foodSavedKg,
    co2AvoidedKg,
  );
}

/// Pure aggregator computing volunteer impact rankings from delivered
/// distribution tasks using [ImpactCalculator] SSOT conversion constants.
abstract final class VolunteerImpactCalculator {
  static double _round2(double value) => (value * 100).round() / 100;

  static List<VolunteerLeaderboardEntry> buildLeaderboard(
    List<DistributionTask> tasks, {
    DateTime? periodStart,
    DateTime? periodEnd,
  }) {
    final startUtc = periodStart?.toUtc();
    final endUtc = periodEnd?.toUtc();
    final byVolunteer =
        <String, ({String name, int delivered, int portions})>{};

    for (final task in tasks) {
      if (task.status != DistributionStatus.delivered) continue;
      if (task.isSelfPickup) continue;
      final vid = task.volunteerId;
      if (vid == null || vid.isEmpty) continue;

      final timestamp = (task.deliveredAt ?? task.createdAt).toUtc();
      if (startUtc != null && timestamp.isBefore(startUtc)) continue;
      if (endUtc != null && !timestamp.isBefore(endUtc)) continue;

      final prev = byVolunteer[vid];
      byVolunteer[vid] = (
        name: task.volunteerName ?? prev?.name ?? 'Relawan Surplus Share',
        delivered: (prev?.delivered ?? 0) + 1,
        portions: (prev?.portions ?? 0) + task.portions,
      );
    }

    final entries =
        byVolunteer.entries.map((entry) {
          final foodKg = _round2(
            entry.value.portions * ImpactCalculator.defaultWeightPerPortionKg,
          );
          final co2Kg = _round2(foodKg * ImpactCalculator.co2KgPerKgFood);
          return VolunteerLeaderboardEntry(
            volunteerId: entry.key,
            volunteerName: entry.value.name,
            deliveredTasks: entry.value.delivered,
            totalPortions: entry.value.portions,
            foodSavedKg: foodKg,
            co2AvoidedKg: co2Kg,
          );
        }).toList()..sort((a, b) {
          final byPortions = b.totalPortions.compareTo(a.totalPortions);
          if (byPortions != 0) return byPortions;
          final byTasks = b.deliveredTasks.compareTo(a.deliveredTasks);
          if (byTasks != 0) return byTasks;
          return a.volunteerId.compareTo(b.volunteerId);
        });

    return List<VolunteerLeaderboardEntry>.unmodifiable(entries);
  }
}
