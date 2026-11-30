import 'package:intl/intl.dart';
import 'package:surplus_share/core/permission/app_role.dart';
import 'package:surplus_share/features/kyc/domain/models/recipient_category.dart';
import 'package:surplus_share/features/listing/domain/models/food_safety_declaration.dart';

/// Single Source of Truth for Indonesian domain labels, currency & WIB (UTC+7)
/// time formatting.
abstract final class AppFormatters {
  static const Duration wibOffset = Duration(hours: 7);

  static final NumberFormat _rupiah = NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp ',
    decimalDigits: 0,
  );
  static final DateFormat _wibDate = DateFormat('yyyy-MM-dd');
  static final DateFormat _wibTime = DateFormat('HH:mm');
  static final DateFormat _wibDateTime = DateFormat('yyyy-MM-dd HH:mm');

  static String formatRupiah(int amount) => _rupiah.format(amount);

  /// Converts any [DateTime] to Jakarta Western Indonesian Time (UTC+7).
  static DateTime toWib(DateTime dt) => dt.toUtc().add(wibOffset);

  static String formatWibDate(DateTime dt) => _wibDate.format(toWib(dt));

  static String formatWibTime(DateTime dt) =>
      '${_wibTime.format(toWib(dt))} WIB';

  static String formatWibDateTime(DateTime dt) =>
      '${_wibDateTime.format(toWib(dt))} WIB';

  static String halalLabel(HalalStatus status) => switch (status) {
    HalalStatus.halalCertified => 'Halal MUI',
    HalalStatus.halalFriendly => 'Halal Friendly',
    HalalStatus.nonHalal => 'Non-Halal',
  };

  static String foodCategoryLabel(FoodCategory category) => switch (category) {
    FoodCategory.readyToEat => 'Siap Saji',
    FoodCategory.bakery => 'Bakery',
    FoodCategory.rawIngredients => 'Bahan Mentah',
    FoodCategory.beverages => 'Minuman',
  };

  static String allergenLabel(FoodAllergen allergen) => switch (allergen) {
    FoodAllergen.peanuts => 'Kacang',
    FoodAllergen.dairy => 'Susu',
    FoodAllergen.seafood => 'Seafood',
    FoodAllergen.eggs => 'Telur',
    FoodAllergen.gluten => 'Gluten',
    FoodAllergen.soy => 'Kedelai',
  };

  static String recipientCategoryLabel(RecipientCategory category) =>
      switch (category) {
        RecipientCategory.orphanage => 'Panti Asuhan',
        RecipientCategory.socialFoundation => 'Yayasan Sosial',
        RecipientCategory.distributionVolunteer => 'Relawan Distribusi',
      };

  static String kycStatusLabel(KycStatus status) => switch (status) {
    KycStatus.unverified => 'Belum Terverifikasi',
    KycStatus.pending => 'Menunggu Review',
    KycStatus.approved => 'Terverifikasi',
    KycStatus.rejected => 'Ditolak',
  };

  static String roleLabel(AppRole role) => switch (role) {
    AppRole.consumer => 'Konsumen',
    AppRole.verifiedRecipient => 'Penerima Donasi',
    AppRole.donorPartner => 'Mitra Donatur',
    AppRole.volunteer => 'Relawan',
    AppRole.admin => 'Admin',
  };

  /// Formats a [DateTime] into a canonical UTC `YYYY-MM-DD` date string
  /// matching Backend SPEC query parameters and daily quota keys.
  static String formatUtcIsoDate(DateTime dateTime) {
    final utc = dateTime.toUtc();
    final y = utc.year.toString().padLeft(4, '0');
    final m = utc.month.toString().padLeft(2, '0');
    final d = utc.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }
}
