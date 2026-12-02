abstract final class ApiEndpoints {
  static const googleAuth = '/auth/google';
  static const logout = '/auth/logout';
  static const me = '/me';
  static const halalCertificate = '/me/halal-certificate';

  static const listings = '/listings';
  static const presignListingImage = '/listings/images/presign';
  static String listingById(String id) => '/listings/$id';
  static String convertListingToDonation(String id) => '/listings/$id/convert';
  static String closeListing(String id) => '/listings/$id/close';

  static const listingTemplates = '/listing-templates';
  static String listingTemplateById(String id) => '/listing-templates/$id';

  static const myPinnedLocation = '/me/location';
  static const partnerLocations = '/partners/locations';
  static const verifiedRecipientLocations = '/recipients/locations';

  static const distributions = '/distributions';
  static const myDistributions = '/distributions/mine';
  static const incomingDistributions = '/distributions/incoming';
  static const ownDistributions = '/distributions/own';
  static String acceptDistribution(String id) => '/distributions/$id/accept';
  static String pickupDistribution(String id) => '/distributions/$id/pickup';
  static String deliverDistribution(String id) => '/distributions/$id/deliver';
  static String cancelDistribution(String id) => '/distributions/$id/cancel';

  static const kyc = '/kyc';
  static const myKyc = '/kyc/mine';
  static const presignKycDocument = '/kyc/documents/presign';
  static String kycDocuments(String id) => '/kyc/$id/documents';
  static String approveKyc(String id) => '/kyc/$id/approve';
  static String rejectKyc(String id) => '/kyc/$id/reject';
  static const myDailyQuota = '/me/donation-quota';

  static const reservations = '/reservations';
  static const partnerReservations = '/reservations/partner';
  static String reservationById(String id) => '/reservations/$id';
  static String payReservation(String id) => '/reservations/$id/pay';
  static String cancelReservation(String id) => '/reservations/$id/cancel';
  static String reservationPin(String id) => '/reservations/$id/pin';
  static String validateReservationPin(String id) =>
      '/reservations/$id/validate';
  static String unlockReservationPin(String id) => '/reservations/$id/unlock';
  static String reservationReview(String id) => '/reservations/$id/review';
  static String distributionReview(String id) => '/distributions/$id/review';
  static String listingReviews(String id) => '/listings/$id/reviews';
  static const myReviews = '/reviews';
  static const partnerReviews = '/reviews/partner';
  static String partnerRating(String id) => '/partners/$id/rating';

  static const partnerReceipts = '/receipts/partner';

  static const leaderboardVolunteers = '/leaderboards/volunteers';
  static const leaderboardPartners = '/leaderboards/partners';
  static const leaderboardConsumers = '/leaderboards/consumers';

  static const favorites = '/favorites';
  static String favoriteByPartnerId(String partnerId) =>
      '/favorites/$partnerId';

  static const notificationDevices = '/me/notification-devices';
  static String notificationDeviceById(String id) =>
      '/me/notification-devices/$id';
  static const lastKnownLocation = '/me/last-known-location';

  static const csrReport = '/csr/report';

  static const users = '/admin/users';
  static String userRole(String id) => '/admin/users/$id/role';
}
