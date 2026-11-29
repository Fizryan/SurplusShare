import 'package:flutter/foundation.dart';
import 'package:surplus_share/features/reservation/domain/models/reservation.dart';
import 'package:surplus_share/features/reservation/domain/models/reservation_status.dart';

@immutable
class PickupReminderEvent {
  const new({
    required this.reservationId,
    required this.orderCode,
    required this.title,
    required this.body,
    required this.minutesRemaining,
    required this.pickupEnd,
  });

  final String reservationId;
  final String orderCode;
  final String title;
  final String body;
  final int minutesRemaining;
  final DateTime pickupEnd;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PickupReminderEvent &&
        other.reservationId == reservationId &&
        other.orderCode == orderCode &&
        other.title == title &&
        other.body == body &&
        other.minutesRemaining == minutesRemaining &&
        other.pickupEnd == pickupEnd;
  }

  @override
  int get hashCode => Object.hash(
    reservationId,
    orderCode,
    title,
    body,
    minutesRemaining,
    pickupEnd,
  );
}

/// Pure policy determining which active reservations need an H-30 pickup
/// reminder to reduce no-shows.
abstract final class PickupReminderPolicy {
  static const Duration defaultLeadTime = Duration(minutes: 30);

  static List<PickupReminderEvent> findDueReminders({
    required List<Reservation> reservations,
    required String? currentUserId,
    required DateTime now,
    Set<String> alreadyRemindedIds = const {},
    Duration leadTime = defaultLeadTime,
  }) {
    if (currentUserId == null || currentUserId.isEmpty) return const [];

    final nowUtc = now.toUtc();
    final due = <PickupReminderEvent>[];
    for (final reservation in reservations) {
      if (reservation.customerId != currentUserId) continue;
      if (alreadyRemindedIds.contains(reservation.id)) continue;
      if (reservation.effectiveStatus(now: nowUtc) !=
          ReservationStatus.confirmed) {
        continue;
      }

      final endUtc = reservation.pickupWindow.end.toUtc();
      final remaining = endUtc.difference(nowUtc);
      if (remaining > Duration.zero && remaining <= leadTime) {
        final maxMins = leadTime.inMinutes < 1 ? 1 : leadTime.inMinutes;
        final mins = (remaining.inSeconds / 60).ceil().clamp(1, maxMins);
        due.add(
          PickupReminderEvent(
            reservationId: reservation.id,
            orderCode: reservation.orderCode,
            title: 'Pengingat Ambil #${reservation.orderCode}',
            body:
                '${reservation.listingTitle} — tersisa $mins menit sebelum '
                'jendela ambil berakhir.',
            minutesRemaining: mins,
            pickupEnd: endUtc,
          ),
        );
      }
    }
    return List<PickupReminderEvent>.unmodifiable(due);
  }
}
