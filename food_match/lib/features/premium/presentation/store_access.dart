import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../domain/premium_purchase.dart';
import '../logic/premium_purchase_coordinator.dart';

/// Both the sales screen and its entry points use the same store adapter.
extension StoreAccess on BuildContext {
  PremiumPurchaseCoordinator get purchaseCoordinator =>
      read<PremiumPurchaseCoordinator?>() ??
      const UnavailablePremiumPurchaseCoordinator();

  bool get storeOffersEnabled =>
      purchaseCoordinator.availability == StoreAvailability.available;
}
