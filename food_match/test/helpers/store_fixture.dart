import 'package:food_match/features/premium/domain/premium_purchase.dart';
import 'package:food_match/features/premium/logic/premium_purchase_coordinator.dart';

class StoreFixture implements PremiumPurchaseCoordinator {
  const StoreFixture({this.german = false});
  final bool german;

  @override
  StoreAvailability get availability => StoreAvailability.available;

  @override
  Future<List<PremiumStoreProduct>> loadProducts() async => [
    PremiumStoreProduct(
      product: PremiumProduct.monthly,
      productId: 'test.monthly',
      provider: StoreProvider.apple,
      localizedPrice: german ? '3,99 €' : '€3.99',
      currencyCode: 'EUR',
      rawPrice: 3.99,
      billingPeriod: 'P1M',
      availability: StoreAvailability.available,
    ),
    PremiumStoreProduct(
      product: PremiumProduct.yearly,
      productId: 'test.yearly',
      provider: StoreProvider.apple,
      localizedPrice: german ? '29,99 €' : '€29.99',
      currencyCode: 'EUR',
      rawPrice: 29.99,
      billingPeriod: 'P1Y',
      availability: StoreAvailability.available,
    ),
  ];

  @override
  Future<PremiumPurchaseResult> purchase(PremiumProduct product) async =>
      PremiumPurchaseResult.notConfigured;
  @override
  Future<PremiumPurchaseResult> restore() async =>
      PremiumPurchaseResult.notConfigured;
}
