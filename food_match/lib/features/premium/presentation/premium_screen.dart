import 'package:food_match/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../domain/premium_purchase.dart';
import '../logic/premium_purchase_coordinator.dart';
import '../logic/premium_provider.dart';
import '../../../core/theme/theme_extensions.dart';
import '../../../core/theme/notification_theme.dart';
import '../../../core/utils/food_match_notifications.dart';
import '../domain/premium_entry_point.dart';
import 'premium_plan_presentation.dart';
import 'store_access.dart';
import 'widgets/compact_premium_widgets.dart';
import 'widgets/premium_food_background.dart';

class PremiumScreen extends StatefulWidget {
  const PremiumScreen({
    super.key,
    this.entryPoint = PremiumEntryPoint.overview,
    this.purchaseCoordinator,
  });
  final PremiumEntryPoint entryPoint;
  final PremiumPurchaseCoordinator? purchaseCoordinator;
  @override
  State<PremiumScreen> createState() => _PremiumScreenState();
}

class _PremiumScreenState extends State<PremiumScreen> {
  PremiumPlanSelection _selection = PremiumPlanSelection.yearly;

  late final _coordinator =
      widget.purchaseCoordinator ?? context.purchaseCoordinator;
  late final PremiumPurchaseController _purchases = PremiumPurchaseController(
    coordinator: _coordinator,
    refreshEntitlements: () => context.read<PremiumProvider>().forceRefresh(),
  );
  List<PremiumPlanPresentation> _plans = const [];
  bool _loading = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (_connected) _loadProducts();
  }

  bool get _connected =>
      _coordinator.availability == StoreAvailability.available;

  Future<void> _loadProducts() async {
    if (_loading || !_connected) return;
    setState(() => _loading = true);
    try {
      final products = await _coordinator.loadProducts().timeout(
        const Duration(seconds: 15),
      );
      if (!mounted) return;
      _plans = PremiumPlanPresentation.available(products);
      if (_plans.isNotEmpty) _selection = _plans.last.selection;
    } catch (_) {
      _plans = const [];
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _operate({bool restore = false}) async {
    if (_busy || !_connected || _plans.isEmpty) return;
    _purchases.selection = _plans
        .firstWhere((p) => p.selection == _selection)
        .storeProduct
        .product;
    setState(() => _busy = true);
    final result = await (restore
        ? _purchases.restore()
        : _purchases.purchase());
    if (!mounted) return;
    setState(() => _busy = false);
    if (result.message == null) return;
    FoodMatchNotifications.show(
      context,
      type: result.state == PurchaseFlowState.error
          ? FoodMatchNotificationType.error
          : FoodMatchNotificationType.info,
      title: context.copy.error(result.message!),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_plans.isEmpty) {
      return Scaffold(
        backgroundColor: context.fmColors.background,
        appBar: AppBar(title: Text(context.tr('FoodMatch Premium'))),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: _loading
                ? const CircularProgressIndicator()
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        context.tr(
                          'Subscriptions are unavailable. Please try again later.',
                        ),
                        textAlign: TextAlign.center,
                      ),
                      if (_connected)
                        TextButton(
                          onPressed: _loadProducts,
                          child: Text(context.tr('Retry')),
                        ),
                    ],
                  ),
          ),
        ),
      );
    }
    return _buildPlans(context);
  }

  Widget _buildPlans(BuildContext context) => Scaffold(
    backgroundColor: context.fmColors.background,
    body: Stack(
      fit: StackFit.expand,
      children: [
        const PremiumFoodBackground(),
        SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
              final compact = constraints.maxHeight < 820;
              final dense =
                  constraints.maxWidth < 380 &&
                  scale > 1.1 &&
                  constraints.maxHeight < 800;
              final fallback =
                  constraints.maxHeight < 640 ||
                  (scale > 1.3 && constraints.maxHeight < 800) ||
                  scale > 1.6;
              final content = Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  mainAxisSize: fallback ? MainAxisSize.min : MainAxisSize.max,
                  spacing: compact ? (scale > 1.1 ? 2 : 10) : 16,
                  children: [
                    PremiumHero(
                      crownHeight: dense ? 48 : (compact ? 110 : 120),
                      compact: dense,
                    ),
                    PremiumBenefitsCard(compact: dense),
                    PremiumPlansSection(
                      selection: _selection,
                      plans: _plans,
                      onSelected: (value) {
                        if (!_busy) setState(() => _selection = value);
                      },
                    ),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        key: const ValueKey('premium-cta'),
                        onPressed: _busy ? null : () => _operate(),
                        style: FilledButton.styleFrom(
                          backgroundColor:
                              context.fmColors.buttonPrimaryBackground,
                          foregroundColor: context.fmColors.buttonPrimaryText,
                          minimumSize: const Size(44, 48),
                          textStyle: premiumText(
                            context,
                            17,
                            weight: FontWeight.w800,
                          ),
                          shape: const StadiumBorder(),
                        ),
                        child: Text(
                          _plans
                              .firstWhere(
                                (plan) => plan.selection == _selection,
                              )
                              .localizedCta(context.copy),
                        ),
                      ),
                    ),
                    PremiumFooter(
                      onRestore: _busy ? null : () => _operate(restore: true),
                    ),
                  ],
                ),
              );
              return Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: fallback
                      ? SingleChildScrollView(
                          key: const ValueKey('premium-accessibility-scroll'),
                          child: content,
                        )
                      : SizedBox(height: constraints.maxHeight, child: content),
                ),
              );
            },
          ),
        ),
      ],
    ),
  );
}
