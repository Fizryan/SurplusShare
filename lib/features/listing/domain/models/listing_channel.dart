enum ListingChannel {
  discount,
  donation;

  String get apiValue => name;

  static ListingChannel fromApiValue(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    return normalized == 'donation'
        ? ListingChannel.donation
        : ListingChannel.discount;
  }
}

enum DiscountFormat {
  flashSale('flashsale'),
  surpriseBag('surprisebag');

  new(this.apiValue);

  final String apiValue;

  static DiscountFormat? fromApiValue(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) return null;
    return switch (normalized) {
      'flashsale' || 'flash_sale' => DiscountFormat.flashSale,
      'surprisebag' || 'surprise_bag' => DiscountFormat.surpriseBag,
      _ => DiscountFormat.flashSale,
    };
  }
}

enum ListingStatus {
  active('active'),
  soldOut('soldout'),
  expired('expired'),
  closed('closed');

  new(this.apiValue);

  final String apiValue;

  static ListingStatus fromApiValue(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    return switch (normalized) {
      'soldout' || 'sold_out' => ListingStatus.soldOut,
      'expired' => ListingStatus.expired,
      'closed' => ListingStatus.closed,
      _ => ListingStatus.active,
    };
  }
}
