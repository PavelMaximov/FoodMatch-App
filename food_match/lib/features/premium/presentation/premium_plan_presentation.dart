import '../../../l10n/app_localizations.dart';
import '../domain/premium_purchase.dart';

enum PremiumPlanSelection { monthly, yearly }

/// A plan is displayable only when the store supplied its price.
class PremiumPlanPresentation {
  const PremiumPlanPresentation._(this.storeProduct, this.savings);

  final PremiumStoreProduct storeProduct;
  final int? savings;

  bool get _monthly => storeProduct.product == PremiumProduct.monthly;
  PremiumPlanSelection get selection =>
      _monthly ? PremiumPlanSelection.monthly : PremiumPlanSelection.yearly;
  String get title => _monthly ? 'Monthly' : 'Yearly';
  String get price => storeProduct.localizedPrice;
  String get suffix => _monthly ? '/ month' : '/ year';

  String localizedDetail(AppLocalizations copy) {
    final intro = storeProduct.introOffer;
    if (intro != null && intro.eligible == true) {
      return copy.text('plan.offer', {
        'period': intro.period,
        'price': intro.localizedPrice,
      });
    }
    return copy.text('Cancel any time');
  }

  String localizedCta(AppLocalizations copy) {
    final hasOffer = storeProduct.introOffer?.eligible == true;
    return copy.text(hasOffer ? 'plan.offerCta' : 'plan.cta', {
      'plan': copy.text(title),
    });
  }

  static List<PremiumPlanPresentation> available(
    List<PremiumStoreProduct> products,
  ) {
    final valid = {
      for (final p in products)
        if (p.availability == StoreAvailability.available &&
            p.localizedPrice.trim().isNotEmpty &&
            p.productId.trim().isNotEmpty &&
            p.rawPrice.isFinite &&
            p.rawPrice > 0)
          p.product: p,
    };
    final month = valid[PremiumProduct.monthly];
    final year = valid[PremiumProduct.yearly];
    int? savings;
    if (month != null &&
        year != null &&
        month.provider == year.provider &&
        month.currencyCode.isNotEmpty &&
        month.currencyCode == year.currencyCode &&
        month.billingPeriod == 'P1M' &&
        year.billingPeriod == 'P1Y') {
      final percent = 100 * (1 - year.rawPrice / (12 * month.rawPrice));
      if (percent >= 1 && percent < 100) savings = percent.floor();
    }
    return [
      if (month != null) PremiumPlanPresentation._(month, null),
      if (year != null) PremiumPlanPresentation._(year, savings),
    ];
  }
}
