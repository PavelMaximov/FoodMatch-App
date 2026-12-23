import 'package:food_match/l10n/app_localizations.dart';
import 'dart:async';

import 'package:animations/animations.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../../../core/animations/app_motion.dart';
import '../../../../core/theme/notification_theme.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/theme_extensions.dart';
import '../../../../core/utils/food_match_notifications.dart';
import '../../../../core/widgets/app_pending_overlay.dart';
import '../../../../core/widgets/food_match_loader.dart';
import '../../../../core/widgets/food_match_ripple.dart';
import '../../../../data/models/dish.dart';
import '../../../../data/models/user_profile.dart';
import '../../../../data/repositories/swipe_repository.dart';
import '../../../../data/services/api_service.dart';
import '../../../auth/logic/auth_provider.dart';
import '../../../couple/logic/couple_provider.dart';
import '../../../matches/logic/match_provider.dart';
import '../../logic/filter_scoring_service.dart';
import '../../logic/pre_swipe_provider.dart';
import '../../logic/swipe_provider.dart';
import 'previous_filter_choice_screen.dart';

enum PreSwipeFilterIntent { createNewSession, updateActiveSoloSession }

enum _WaitingOrigin { manualSteps, previousChoice }

class PreSwipeFilterScreen extends StatefulWidget {
  const PreSwipeFilterScreen({
    super.key,
    this.mode = 'paired',
    this.intent = PreSwipeFilterIntent.createNewSession,
    this.commitPairFilterChange = false,
  });

  final String mode;
  final PreSwipeFilterIntent intent;
  final bool commitPairFilterChange;

  @override
  State<PreSwipeFilterScreen> createState() => _PreSwipeFilterScreenState();
}

class _PreSwipeFilterScreenState extends State<PreSwipeFilterScreen> {
  int _flowGeneration = 0;
  int _step = 1;
  bool _isResolvingInitialFilterEntry = true;
  bool _showIntro = false;
  bool _showPreviousChoice = false;
  bool _loading = false;
  bool _waitingForPartner = false;
  bool _isPreparingSharedDeck = false;
  bool _hasStartedPrepareAfterBothConfirmed = false;
  bool _isApplyingFilters = false;
  bool _submitInFlight = false;
  bool _isGoingBack = false;
  bool _isReturningFromWaiting = false;
  _WaitingOrigin _waitingOrigin = _WaitingOrigin.manualSteps;
  String? _sharedDeckError;
  String? _pendingUserId;
  LastFilterPreset? _lastFilterPreset;
  late final CoupleProvider _coupleProvider;

  final Set<String> _cuisines = <String>{};
  final Set<String> _dishRegisters = <String>{};
  bool _includeCustomDishesFirst = false;
  final Set<String> _moods = <String>{};
  final Set<String> _blocked = <String>{};
  final Set<String> _diet = <String>{};
  Set<String> _favoriteCuisines = <String>{};
  List<Dish> _allDishes = <Dish>[];

  List<String> _cuisineOptions = <String>['Any'];

  final Map<String, Future<bool>> _filterIconAssetAvailability =
      <String, Future<bool>>{};

  static const Map<String, String> _filterIconNameOverrides = <String, String>{
    'Any': 'any',
    'everyday_staple': 'daily_meal',
    'home_classic': 'homestyle_dish',
    'celebration': 'celebration_menu',
    'restaurant_style': 'restaurant_style',
    'custom_dishes': 'custom_dishes',
    'Comfort': 'mood_comfort',
    'Healthy': 'mood_healthy',
    'Exotic': 'mood_exotic',
    'Indulgent': 'mood_indulgent',
    'Quick': 'mood_quick',
    'Light': 'mood_light',
    'Vegetarian': 'diet_vegetarian',
    'Vegan': 'diet_vegan',
    'no_meat': 'no_meat',
    'no_dairy': 'no_dairy',
    'no_spicy': 'no_spicy',
    'no_gluten': 'no_gluten',
    'no_nuts': 'no_nuts',
    'no_seafood': 'no_seafood',
  };

  Future<bool> _hasFilterIconAsset(String assetPath) =>
      _filterIconAssetAvailability.putIfAbsent(assetPath, () async {
        try {
          await rootBundle.load(assetPath);
          return true;
        } catch (_) {
          if (kDebugMode) {
            debugPrint(
              '[PreSwipeFilterScreen] Missing filter SVG asset: $assetPath',
            );
          }
          return false;
        }
      });

  String _filterIconAssetPath(String option) {
    final String normalized = option.trim();
    final String fileName =
        _filterIconNameOverrides[normalized] ??
        normalized.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');

    return 'assets/icons/filters/$fileName.svg';
  }

  static const List<String> _mealFormatOptions = <String>[
    'everyday_staple',
    'home_classic',
    'celebration',
    'restaurant_style',
    'custom_dishes',
  ];

  static const List<String> _exceptionOptions = <String>[
    'no_meat',
    'no_dairy',
    'no_spicy',
    'no_gluten',
    'no_nuts',
    'no_seafood',
  ];

  static const List<String> _exclusionOptions = <String>[
    'Any',
    'Vegetarian',
    'Vegan',
    'no_meat',
    'no_dairy',
    'no_spicy',
    'no_gluten',
    'no_nuts',
    'no_seafood',
  ];

  bool Function() _captureScope({bool includePairGeneration = false}) {
    final auth = context.read<AuthProvider>();
    final authVersion = auth.authBoundaryVersion;
    final generation = _flowGeneration;
    final pairId = _coupleProvider.currentCouple?.id;
    final pairGeneration = _coupleProvider.currentCouple?.lifecycleGeneration;
    return () =>
        mounted &&
        generation == _flowGeneration &&
        auth.authBoundaryVersion == authVersion &&
        (widget.mode != 'paired' ||
            (_coupleProvider.currentCouple?.id == pairId &&
                (!includePairGeneration ||
                    _coupleProvider.currentCouple?.lifecycleGeneration ==
                        pairGeneration)));
  }

  @override
  void initState() {
    super.initState();
    _coupleProvider = context.read<CoupleProvider>();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        return;
      }
      final isCurrent = _captureScope();
      final String? userId = context.read<AuthProvider>().currentUser?.id;
      UserProfile? profile;
      if (userId != null) {
        try {
          profile = await context.read<PreSwipeProvider>().loadProfile(userId);
        } catch (error) {
          debugPrint(
            '[PreSwipe] initial profile resolution failed ${error.runtimeType}',
          );
        }
        if (mounted && isCurrent()) {
          setState(() {
            _favoriteCuisines = profile?.favoriteCuisines.toSet() ?? <String>{};
            _showIntro =
                profile == null || profile.preSwipeFilterIntroSeenAt == null;
          });
        }
      }
      if (!mounted || !isCurrent()) {
        return;
      }

      if (widget.mode == 'paired') {
        _coupleProvider.startFilterStatePolling(reason: 'pre_swipe_init');
        await _coupleProvider.refreshFilterState(reason: 'pre_swipe_init');
      }
      if (!mounted || !isCurrent()) {
        return;
      }
      final LastFilterPreset? backendPreset =
          await _loadBackendLastFilterPreset();
      if (mounted && isCurrent()) {
        setState(() => _lastFilterPreset = backendPreset);
      }
      if (!mounted || !isCurrent()) {
        return;
      }
      if (widget.mode == 'paired' &&
          _coupleProvider.isMyChoicesConfirmed &&
          !_coupleProvider.bothConfirmed) {
        debugPrint('[PreSwipe] waiting for partner filters');
        setState(() {
          _showIntro = false;
          _waitingForPartner = true;
          _pendingUserId = userId;
          _isResolvingInitialFilterEntry = false;
        });
        _startWaitingPolling();
        return;
      }
      if (!mounted) return;
      final PreSwipeProvider preSwipeProvider = context
          .read<PreSwipeProvider>();
      List<Dish> dishes = <Dish>[];
      List<String> cuisines = <String>['Any'];
      try {
        dishes = await preSwipeProvider.loadDishes();
        cuisines = await preSwipeProvider.loadCuisineOptions();
      } catch (error) {
        debugPrint(
          '[PreSwipe] initial catalog resolution failed ${error.runtimeType}',
        );
      }
      if (!mounted || !isCurrent()) {
        return;
      }
      setState(() {
        _allDishes = dishes;
        _cuisineOptions = cuisines;
        if (!_showIntro &&
            _lastFilterPreset?.isMeaningful == true &&
            !_coupleProvider.isMyChoicesConfirmed) {
          _showPreviousChoice = true;
        }
        _isResolvingInitialFilterEntry = false;
      });
    });
  }

  Future<LastFilterPreset?> _loadBackendLastFilterPreset() async {
    try {
      final dynamic data = await context
          .read<SwipeRepository>()
          .getLastFilterPreset(widget.mode);
      final dynamic preset = data is Map<String, dynamic>
          ? data['preset']
          : null;
      if (preset is Map) {
        return LastFilterPreset.fromJson(Map<String, dynamic>.from(preset));
      }
    } catch (e) {
      debugPrint('[PreSwipe] backend last filter load failed ${e.runtimeType}');
    }
    return null;
  }

  Future<void> _saveBackendLastFilterPreset(int matchedLastTime) async {
    try {
      await context.read<SwipeRepository>().saveLastFilterPreset(
        mode: widget.mode,
        dishRegisters: _dishRegisters.toList(),
        includeCustomDishesFirst: _includeCustomDishesFirst,
        cuisines: _cuisines.toList(),
        moods: _moods.toList(),
        diet: _diet.toList(),
        exclusions: _blocked.toList(),
        matchedLastTime: matchedLastTime,
      );
    } catch (e) {
      debugPrint('[PreSwipe] backend last filter save failed ${e.runtimeType}');
    }
    _lastFilterPreset = LastFilterPreset(
      dishRegisters: _dishRegisters.toList(),
      includeCustomDishesFirst: _includeCustomDishesFirst,
      cuisines: _cuisines.toList(),
      moods: _moods.toList(),
      diet: _diet.toList(),
      exclusions: _blocked.toList(),
      matchedLastTime: matchedLastTime,
      usedAt: DateTime.now(),
    );
  }

  @override
  void dispose() {
    _flowGeneration++;
    if (widget.mode == 'paired') {
      _coupleProvider.stopFilterStatePolling(reason: 'pre_swipe_dispose');
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isResolvingInitialFilterEntry) {
      return Scaffold(
        backgroundColor: context.fmColors.background,
        body: const SafeArea(child: Center(child: FoodMatchLoader(size: 120))),
      );
    }

    if (_showIntro) {
      return PreSwipeIntroScreen(
        onClose: () => Navigator.of(context).pop(),
        onCustomize: _continueFromIntro,
      );
    }

    if (_showPreviousChoice && _lastFilterPreset != null) {
      return PreviousFilterChoiceScreen(
        preset: _lastFilterPreset!,
        onUsePreset: _usePreviousPreset,
        onChangeFilters: _startFreshFilters,
        onClose: () => Navigator.of(context).maybePop(),
      );
    }

    if (_sharedDeckError != null) {
      return _buildSharedDeckErrorScreen();
    }

    if (_waitingForPartner) {
      return Consumer<CoupleProvider>(
        builder: (BuildContext context, CoupleProvider coupleProvider, _) {
          _schedulePrepareIfBothConfirmed(coupleProvider);
          return _buildWaitingForPartnerScreen();
        },
      );
    }

    return Scaffold(
      backgroundColor: context.fmColors.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppDimensions.paddingM),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      key: const ValueKey('filter-step-progress'),
                      label: context.tr('Step {current} of {total}', {
                        'current': _step,
                        'total': 3,
                      }),
                      child: ExcludeSemantics(
                        child: Row(
                          children: List.generate(
                            3,
                            (index) => Expanded(
                              child: Padding(
                                padding: EdgeInsets.only(
                                  right: index == 2
                                      ? 0
                                      : AppDimensions.paddingS,
                                ),
                                child: AnimatedContainer(
                                  duration: AppMotion.durationFor(
                                    context,
                                    AppMotion.fast,
                                  ),
                                  height: AppDimensions.paddingXS,
                                  decoration: BoxDecoration(
                                    color: index < _step
                                        ? context.fmColors.primary
                                        : context.fmColors.divider,
                                    borderRadius: BorderRadius.circular(
                                      AppDimensions.radiusS,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppDimensions.paddingM),
                  IconButton(
                    onPressed: _loading
                        ? null
                        : () => Navigator.of(context).maybePop(),
                    icon: Icon(
                      Icons.close,
                      color: context.fmColors.textSecondary,
                    ),
                    tooltip: context.tr('Close filters'),
                  ),
                ],
              ),
              const SizedBox(height: AppDimensions.paddingS),
              Expanded(
                child: PageTransitionSwitcher(
                  duration: AppMotion.durationFor(context, AppMotion.normal),
                  reverse: _isGoingBack,
                  transitionBuilder:
                      (
                        Widget child,
                        Animation<double> animation,
                        Animation<double> secondaryAnimation,
                      ) {
                        return SharedAxisTransition(
                          animation: animation,
                          secondaryAnimation: secondaryAnimation,
                          transitionType: SharedAxisTransitionType.horizontal,
                          child: child,
                        );
                      },
                  child: ColoredBox(
                    color: context.fmColors.background,
                    child: KeyedSubtree(
                      key: ValueKey<int>(_step),
                      child: _buildStepContent(),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppDimensions.paddingS),
              Consumer<CoupleProvider>(
                builder:
                    (BuildContext context, CoupleProvider coupleProvider, _) {
                      return _FilterBottomPanel(
                        availability: context
                            .read<PreSwipeProvider>()
                            .buildAvailabilitySummary(
                              allDishes: _allDishes,
                              dishRegisters: _dishRegisters.toList(),
                              includeCustomDishesFirst:
                                  _includeCustomDishesFirst,
                              cuisines: _cuisines.toList(),
                              moods: _moods.toList(),
                              blocked: _blocked.toList(),
                              diet: _diet.toList(),
                              partnerChoices: widget.mode == 'paired'
                                  ? coupleProvider.partnerChoices
                                  : null,
                            ),
                        isLoading: _loading,
                        canGoBack: _step > 1,
                        primaryLabel: _step == 3 ? 'Confirm' : 'Continue',
                        onBack: _step == 1
                            ? null
                            : () => setState(() {
                                _isGoingBack = true;
                                _step--;
                              }),
                        onContinue: _loading || _submitInFlight ? null : _next,
                      );
                    },
              ),
            ],
          ),
        ),
      ),
    );
  }

  String get _title => _step == 1
      ? 'Meal type'
      : _step == 2
      ? 'Cuisine'
      : 'Exclusions';

  String get _subtitle => _step == 1
      ? "We'll prioritize dishes with this vibe."
      : _step == 2
      ? 'Pick the cuisine you want to see.'
      : "Choose ingredients you want to avoid. We'll remove dishes that contain them.";

  bool get _hasAvailableCustomDishes =>
      _allDishes.any((Dish dish) => dish.isCustom);

  bool get _hasMealTypeSelection =>
      _includeCustomDishesFirst || _dishRegisters.isNotEmpty;

  void _selectMealType(String option) {
    if (option == 'custom_dishes' && !_hasAvailableCustomDishes) return;
    if (option != 'custom_dishes' &&
        !_dishRegisters.contains(option) &&
        _dishRegisters.length >= 3) {
      FoodMatchNotifications.show(
        context,
        type: FoodMatchNotificationType.info,
        title: 'Category limit',
        message: 'Choose up to 3 categories.',
      );
      return;
    }
    setState(() {
      if (option == 'custom_dishes') {
        _includeCustomDishesFirst = true;
        _dishRegisters.clear();
      } else {
        _includeCustomDishesFirst = false;
        if (!_dishRegisters.remove(option)) _dishRegisters.add(option);
      }
    });
  }

  void _showNoCustomDishesNotice() {
    FoodMatchNotifications.show(
      context,
      type: FoodMatchNotificationType.info,
      title: 'No custom dishes yet',
      message: 'Add your own dishes first to use them here.',
    );
  }

  Widget _buildStepContent() {
    if (_step == 1) {
      return _buildTopAlignedScrollable(
        Column(
          children: _mealFormatOptions
              .map(
                (String option) => Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: SizedBox(
                    width: double.infinity,
                    child: _FilterOptionChip(
                      option: option,
                      label: _displayLabel(option),
                      assetPath: _filterIconAssetPath(option),
                      assetExists: _hasFilterIconAsset(
                        _filterIconAssetPath(option),
                      ),
                      selected: option == 'custom_dishes'
                          ? _includeCustomDishesFirst
                          : _dishRegisters.contains(option),
                      enabled:
                          option != 'custom_dishes' ||
                          _hasAvailableCustomDishes,
                      highlighted: false,
                      onTap: () => _selectMealType(option),
                      onDisabledTap: option == 'custom_dishes'
                          ? _showNoCustomDishesNotice
                          : null,
                    ),
                  ),
                ),
              )
              .toList(),
        ),
      );
    }

    if (_step == 2) {
      return _buildTopAlignedScrollable(
        _buildChipGrid(
          options: _cuisineOptions,
          showIcons: false,
          selected: _cuisines,
          onTap: _toggleCuisine,
          chipStates: context.read<PreSwipeProvider>().buildCuisineChipStates(
            _cuisineOptions,
            _allDishes,
          ),
          anyWhenEmpty: true,
        ),
      );
    }

    return _buildTopAlignedScrollable(
      _buildChipGrid(
        options: _exclusionOptions,
        selected: <String>{..._diet, ..._blocked},
        anyWhenEmpty: true,
        onTap: _toggleExclusion,
        chipStates: context.read<PreSwipeProvider>().buildExceptionChipStates(
          options: _exceptionOptions,
          allDishes: _allDishes,
          selectedCuisines: _cuisines.toList(),
        ),
      ),
    );
  }

  Widget _buildTopAlignedScrollable(Widget child) {
    final summary = <String>[
      if (_includeCustomDishesFirst)
        context.tr('Your custom dishes')
      else
        ..._dishRegisters.map((value) => context.tr(_displayLabel(value))),
      if (_step == 3)
        ..._cuisines.map((value) => context.tr(_displayLabel(value))),
    ].join(' · ');
    return SizedBox.expand(
      child: SingleChildScrollView(
        key: ValueKey('filter-content-$_step'),
        padding: const EdgeInsets.only(bottom: AppDimensions.paddingM),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.tr(_title),
              style: AppTextStyles.pageTitle.copyWith(
                color: context.fmColors.textPrimary,
              ),
            ),
            const SizedBox(height: AppDimensions.paddingS),
            Text(
              context.tr(_subtitle),
              style: AppTextStyles.bodyLarge.copyWith(
                color: context.fmColors.textSecondary,
                height: 1.35,
              ),
            ),
            const SizedBox(height: AppDimensions.paddingL),
            if (_step > 1 && summary.isNotEmpty) ...[
              Tooltip(
                message: summary,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppDimensions.paddingM,
                    vertical: AppDimensions.paddingS,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(
                      AppDimensions.radiusButton,
                    ),
                    border: Border.all(color: context.fmColors.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.adjust,
                        size: AppDimensions.iconSizeS,
                        color: context.fmColors.primary,
                      ),
                      const SizedBox(width: AppDimensions.paddingS),
                      Flexible(
                        child: Text(
                          summary,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.bodyMedium.copyWith(
                            color: context.fmColors.textSecondary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppDimensions.paddingM),
            ],
            child,
          ],
        ),
      ),
    );
  }

  Widget _buildChipGrid({
    required List<String> options,
    required Set<String> selected,
    required void Function(String) onTap,
    bool anyWhenEmpty = false,
    bool showIcons = true,
    List<FilterChipState> chipStates = const <FilterChipState>[],
  }) {
    return Wrap(
      alignment: WrapAlignment.start,
      runAlignment: WrapAlignment.start,
      spacing: 10,
      runSpacing: 10,
      children: options.map((String option) {
        final String assetPath = _filterIconAssetPath(option);
        final FilterChipState? chipState = _chipStateFor(option, chipStates);
        final bool isAny = option == 'Any';
        final bool isSelected = anyWhenEmpty && isAny
            ? selected.isEmpty
            : selected.contains(option);
        final bool isEnabled = chipState?.enabled ?? true;
        final bool highlighted =
            options == _cuisineOptions &&
            !_cuisines.contains(option) &&
            _favoriteCuisines.contains(option);

        return _FilterOptionChip(
          option: option,
          label: _chipLabel(option),
          assetPath: assetPath,
          assetExists: showIcons ? _hasFilterIconAsset(assetPath) : null,
          showIcon: showIcons,
          selected: isSelected,
          enabled: isEnabled,
          highlighted: highlighted,
          onTap: () => onTap(option),
        );
      }).toList(),
    );
  }

  FilterChipState? _chipStateFor(
    String option,
    List<FilterChipState> chipStates,
  ) {
    for (final FilterChipState chipState in chipStates) {
      if (chipState.value == option) {
        return chipState;
      }
    }
    return null;
  }

  String _chipLabel(String option) {
    return _displayLabel(option);
  }

  String _displayLabel(String value) {
    switch (value) {
      case 'no_meat':
        return 'No meat';
      case 'no_dairy':
        return 'No dairy';
      case 'no_spicy':
        return 'No spicy';
      case 'everyday_staple':
        return 'Daily meal';
      case 'home_classic':
        return 'Homestyle dish';
      case 'celebration':
        return 'Celebration menu';
      case 'restaurant_style':
        return 'Restaurant style';
      case 'custom_dishes':
        return 'Your custom dishes';
      case 'no_gluten':
        return 'No gluten';
      case 'no_nuts':
        return 'No nuts';
      case 'no_seafood':
        return 'No seafood';
      default:
        return formatOptionLabel(value);
    }
  }

  void _toggleCuisine(String value) {
    setState(() {
      if (value == 'Any') {
        _cuisines.clear();
        return;
      }

      if (_cuisines.contains(value)) {
        _cuisines.remove(value);
      } else if (_cuisines.length < 3) {
        _cuisines.add(value);
      }
    });
  }

  void _toggleExclusion(String value) {
    setState(() {
      if (value == 'Any') {
        _diet.clear();
        _blocked.clear();
        return;
      }
      if (value == 'Vegetarian' || value == 'Vegan') {
        _diet
          ..clear()
          ..add(value);
      } else if (!_blocked.remove(value)) {
        _blocked.add(value);
      }
    });
  }

  Future<void> _continueFromIntro() async {
    final String? userId = context.read<AuthProvider>().currentUser?.id;
    if (userId != null) {
      await context.read<PreSwipeProvider>().markIntroSeen(userId);
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _showIntro = false;
      // Completing the intro is a first-run action; never redirect that action
      // into a stale/default previous-preset document.
      _showPreviousChoice = false;
    });
  }

  void _startFreshFilters() {
    setState(() {
      _showPreviousChoice = false;
      _step = 1;
      _dishRegisters.clear();
      _includeCustomDishesFirst = false;
      _cuisines.clear();
      _moods.clear();
      _blocked.clear();
      _diet.clear();
    });
  }

  Future<void> _usePreviousPreset() async {
    final LastFilterPreset? preset = _lastFilterPreset;
    if (preset == null) {
      _startFreshFilters();
      return;
    }
    setState(() {
      _waitingOrigin = _WaitingOrigin.previousChoice;
      _showPreviousChoice = false;
      _dishRegisters
        ..clear()
        ..addAll(preset.dishRegisters.take(3));
      _includeCustomDishesFirst = preset.includeCustomDishesFirst;
      _cuisines
        ..clear()
        ..addAll(preset.cuisines);
      _moods
        ..clear()
        ..addAll(preset.moods);
      _blocked
        ..clear()
        ..addAll(preset.exclusions);
      _diet
        ..clear()
        ..addAll(preset.diet);
    });
    await _confirmCurrentFilters();
  }

  Future<void> _next() async {
    if (_submitInFlight) return;
    if (_step == 1 && !_hasMealTypeSelection) {
      FoodMatchNotifications.show(
        context,
        type: FoodMatchNotificationType.info,
        title: 'Category required',
        message: 'Choose at least one category.',
      );
      return;
    }
    if (_step < 3) {
      setState(() {
        _isGoingBack = false;
        _step++;
      });
      return;
    }
    _waitingOrigin = _WaitingOrigin.manualSteps;
    setState(() => _submitInFlight = true);
    try {
      await _confirmCurrentFilters();
    } finally {
      if (mounted) setState(() => _submitInFlight = false);
    }
  }

  Future<void> _confirmCurrentFilters() async {
    final isCurrent = _captureScope();
    try {
      await context.read<PendingOverlayController>().run<void>(
        message: widget.mode == 'solo'
            ? 'Preparing your deck...'
            : 'Applying filters...',
        operation: _confirmCurrentFiltersOperation,
      );
    } on TimeoutException {
      if (!mounted || !isCurrent()) return;
      _flowGeneration++;
      context.read<PreSwipeProvider>().clearDraft();
      if (widget.mode == 'paired') {
        _coupleProvider.resumeFilterStatePollingAfterDeckPrepare(
          succeeded: false,
        );
      }
      setState(() {
        _isPreparingSharedDeck = false;
        _hasStartedPrepareAfterBothConfirmed = false;
        _loading = false;
        _isApplyingFilters = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('Something went wrong. Please try again.')),
        ),
      );
    } catch (error) {
      debugPrint('[PreSwipe] filter confirmation failed ${error.runtimeType}');
      if (!mounted || !isCurrent()) return;
      setState(() {
        _loading = false;
        _isApplyingFilters = false;
        _isPreparingSharedDeck = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              widget.mode == 'paired'
                  ? 'Could not save your filters. Please try again.'
                  : 'Could not create your session. Please try again.',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _confirmCurrentFiltersOperation() async {
    final isCurrent = _captureScope();
    if (_isApplyingFilters) {
      debugPrint('[PreFilterSubmit] ignored reason=already_in_flight');
      return;
    }
    debugPrint(
      '[PreFilterSubmit] start mode=${widget.mode} '
      'origin=${_waitingOrigin.name} selectedMode=${widget.mode} '
      'includeCustomDishesFirst=$_includeCustomDishesFirst '
      'dishRegisters=${_dishRegisters.toList()} '
      'cuisines=${_cuisines.toList()} exclusions=${_blocked.length}',
    );
    final PreSwipeProvider preSwipeProvider = context.read<PreSwipeProvider>();
    final CoupleProvider coupleProvider = context.read<CoupleProvider>();
    final int matchedLastTime = preSwipeProvider.countMatchingDishes(
      allDishes: _allDishes,
      dishRegisters: _dishRegisters.toList(),
      includeCustomDishesFirst: _includeCustomDishesFirst,
      cuisines: _cuisines.toList(),
      moods: _moods.toList(),
      blocked: _blocked.toList(),
      diet: _diet.toList(),
      partnerChoices: widget.mode == 'paired'
          ? coupleProvider.partnerChoices
          : null,
    );

    setState(() {
      _loading = true;
      _isApplyingFilters = true;
    });
    if (widget.mode == 'solo') {
      debugPrint(
        '[PreFilterSubmit] calling='
        '${widget.intent == PreSwipeFilterIntent.updateActiveSoloSession ? 'solo_update_active_filter' : 'solo_create_session'}',
      );
      final SwipeProvider swipeProvider = context.read<SwipeProvider>();
      final bool shouldUpdateActiveSession =
          widget.intent == PreSwipeFilterIntent.updateActiveSoloSession;
      final bool ready = shouldUpdateActiveSession
          ? await swipeProvider.rebuildActiveSoloSessionFilters(
              dishRegisters: _dishRegisters.toList(),
              includeCustomDishesFirst: _includeCustomDishesFirst,
              cuisines: _cuisines.toList(),
              moods: _moods.toList(),
              blocked: _blocked.toList(),
              diet: _diet.toList(),
            )
          : await swipeProvider.createSoloSession(
              dishRegisters: _dishRegisters.toList(),
              includeCustomDishesFirst: _includeCustomDishesFirst,
              cuisines: _cuisines.toList(),
              moods: _moods.toList(),
              blocked: _blocked.toList(),
              diet: _diet.toList(),
            );
      if (!mounted || !isCurrent()) return;
      if (ready) {
        debugPrint(
          '[PreFilterSubmit] success sessionId='
          '${swipeProvider.activeSoloSessionId ?? 'none'} '
          'deckCount=${swipeProvider.deck.length}',
        );
        context.read<MatchProvider>().setSoloSession(
          swipeProvider.activeSoloSessionId,
        );
        await _saveBackendLastFilterPreset(matchedLastTime);
        if (!mounted || !isCurrent()) return;
        debugPrint('[PreFilterSubmit] navigating=swipes');
        Navigator.pop(
          context,
          PreparedPoolResult(
            dishes: swipeProvider.deck,
            seenDishIds: <String>{},
            usedFallback: false,
            relaxed: false,
            messages: const <String>[],
          ),
        );
      } else {
        debugPrint(
          '[PreFilterSubmit] error=${swipeProvider.error ?? 'solo_not_ready'}',
        );
        setState(() {
          _loading = false;
          _isApplyingFilters = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.copy.error(
                swipeProvider.error ??
                    'Could not update filters. You can go back to your current deck.',
              ),
            ),
          ),
        );
      }
      return;
    }
    final AuthProvider authProvider = context.read<AuthProvider>();
    String? userId = authProvider.currentUser?.id;
    if (userId == null && authProvider.isAuthenticated) {
      debugPrint('[PreFilterSubmit] resolving authenticated user');
      await authProvider.loadUser();
      if (!mounted || !isCurrent()) return;
      userId = authProvider.currentUser?.id;
    }
    if (userId == null) {
      debugPrint('[PreFilterSubmit] error=authenticated_user_unavailable');
      throw StateError('Authenticated user is unavailable.');
    }
    debugPrint('[PreFilterSubmit] calling=pair_confirm_filters');
    await preSwipeProvider.saveAndConfirmChoices(
      isCurrent: isCurrent,
      userId: userId,
      coupleProvider: coupleProvider,
      dishRegisters: _dishRegisters.toList(),
      includeCustomDishesFirst: _includeCustomDishesFirst,
      cuisines: _cuisines.toList(),
      moods: _moods.toList(),
      blocked: _blocked.toList(),
      diet: _diet.toList(),
    );
    if (!mounted || !isCurrent()) return;
    await _saveBackendLastFilterPreset(matchedLastTime);
    if (!mounted || !isCurrent()) return;
    if (widget.commitPairFilterChange) {
      final bool committed = await coupleProvider.commitPairFilterChange();
      if (!committed) {
        if (!mounted || !isCurrent()) return;
        setState(() {
          _loading = false;
          _isApplyingFilters = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.copy.error(
                coupleProvider.error ?? 'Could not apply filter changes.',
              ),
            ),
          ),
        );
        return;
      }
    }

    if (!mounted || !isCurrent()) {
      return;
    }
    await coupleProvider.refreshFilterState(reason: 'after_confirm_filters');

    if (!mounted || !isCurrent()) {
      return;
    }

    if (!coupleProvider.bothConfirmed) {
      debugPrint('[PreSwipe] waiting for partner filters');
      setState(() {
        _loading = false;
        _isApplyingFilters = false;
        _waitingForPartner = true;
        _pendingUserId = userId;
        _sharedDeckError = null;
        _hasStartedPrepareAfterBothConfirmed = false;
      });
      _startWaitingPolling();
      return;
    }

    _pendingUserId = userId;
    await _prepareSharedDeck(userId);
  }

  Widget _buildSharedDeckErrorScreen() {
    return Scaffold(
      backgroundColor: context.fmColors.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  Icons.sync_problem,
                  size: 64,
                  color: context.fmColors.primary,
                ),
                const SizedBox(height: 18),
                Text(
                  context.tr('Shared deck unavailable'),
                  textAlign: TextAlign.center,
                  style: GoogleFonts.fredoka(
                    fontWeight: FontWeight.w700,
                    fontSize: 30,
                    color: context.fmColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  context.copy.error(
                    _sharedDeckError ??
                        'Could not load the shared deck. Please try again.',
                  ),
                  textAlign: TextAlign.center,
                  style: GoogleFonts.nunito(
                    fontSize: 16,
                    color: context.fmColors.textSecondary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 22),
                FilledButton(
                  onPressed: _isPreparingSharedDeck || _pendingUserId == null
                      ? null
                      : () {
                          final String userId = _pendingUserId!;
                          setState(() => _sharedDeckError = null);
                          _prepareSharedDeck(userId);
                        },
                  child: Text(context.tr('Retry')),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: Text(context.tr('Back')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWaitingForPartnerScreen() {
    final CoupleProvider coupleProvider = context.read<CoupleProvider>();
    final bool needsSession = !coupleProvider.hasCouple;
    final bool waitingForJoin =
        coupleProvider.hasCouple && !coupleProvider.hasPartner;
    final bool preparingDeck = _isPreparingSharedDeck;
    final String title = needsSession
        ? 'Create or join a session'
        : waitingForJoin
        ? 'Waiting for your partner to join'
        : preparingDeck
        ? 'Preparing your shared deck'
        : 'Waiting for partner choices';
    final String description =
        coupleProvider.syncMessage ??
        (needsSession
            ? 'Start a couple session to swipe together.'
            : waitingForJoin
            ? 'Share your invite code. We’ll start when your partner joins.'
            : preparingDeck
            ? 'Both filter sets are ready. We’re preparing your shared deck now.'
            : 'Your choices are saved. We’ll start swiping when your partner finishes their filters.');

    return Scaffold(
      backgroundColor: context.fmColors.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
          child: Column(
            children: <Widget>[
              const Spacer(flex: 1),
              Image.asset(
                'assets/media/Waiting_for_partner.png',
                height: 240,
                fit: BoxFit.contain,
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: Text(
                  context.tr(title),
                  textAlign: TextAlign.center,
                  style: GoogleFonts.fredoka(
                    fontWeight: FontWeight.w700,
                    fontSize: 34,
                    color: context.fmColors.textPrimary,
                    height: 1.12,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 340),
                child: Text(
                  context.tr(description),
                  textAlign: TextAlign.center,
                  style: GoogleFonts.nunito(
                    fontSize: 16,
                    color: context.fmColors.textSecondary,
                    height: 1.38,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const FoodMatchLoader(size: 144),
              const SizedBox(height: 6),
              TextButton(
                onPressed: _isPreparingSharedDeck || _isReturningFromWaiting
                    ? null
                    : _returnFromWaitingToFilters,
                child: Text(context.tr('Back to session settings')),
              ),
              const Spacer(flex: 2),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _returnFromWaitingToFilters() async {
    if (_isReturningFromWaiting || _isPreparingSharedDeck) return;
    _flowGeneration++;
    context.read<PreSwipeProvider>().clearDraft();
    final isCurrent = _captureScope();
    setState(() {
      _hasStartedPrepareAfterBothConfirmed = false;
      _isReturningFromWaiting = true;
    });
    try {
      await _coupleProvider.saveMyChoices(
        dishRegisters: _dishRegisters.toList(),
        includeCustomDishesFirst: _includeCustomDishesFirst,
        cuisines: _cuisines.toList(),
        moods: const <String>[],
        diet: _diet.toList(),
        exclusions: _blocked.toList(),
      );
      if (!mounted || !isCurrent()) return;
      _coupleProvider.stopFilterStatePolling(reason: 'waiting_back_to_filters');
      setState(() {
        _waitingForPartner = false;
        _hasStartedPrepareAfterBothConfirmed = false;
        _showPreviousChoice =
            _waitingOrigin == _WaitingOrigin.previousChoice &&
            _lastFilterPreset?.isMeaningful == true;
        _step = _showPreviousChoice ? 1 : 3;
        _isGoingBack = true;
      });
    } catch (_) {
      if (!mounted || !isCurrent()) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr('Could not reopen filters. Please try again.'),
          ),
        ),
      );
    } finally {
      if (isCurrent()) setState(() => _isReturningFromWaiting = false);
    }
  }

  void _startWaitingPolling() {
    _coupleProvider.startFilterStatePolling(reason: 'waiting_partner_choices');
  }

  void _schedulePrepareIfBothConfirmed(CoupleProvider coupleProvider) {
    if (!coupleProvider.bothConfirmed ||
        _isReturningFromWaiting ||
        _isPreparingSharedDeck ||
        _hasStartedPrepareAfterBothConfirmed) {
      return;
    }
    final String? userId = _pendingUserId;
    if (userId == null || userId.isEmpty) {
      return;
    }

    _hasStartedPrepareAfterBothConfirmed = true;
    final isCurrent = _captureScope(includePairGeneration: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !isCurrent() ||
          !_waitingForPartner ||
          _isPreparingSharedDeck ||
          _isReturningFromWaiting ||
          !coupleProvider.bothConfirmed) {
        return;
      }
      debugPrint('[PreSwipe] both confirmed, preparing shared deck');
      _prepareSharedDeck(userId);
    });
  }

  Future<void> _prepareSharedDeck(String userId) async {
    final flowGeneration = _flowGeneration;
    final isCurrent = _captureScope(includePairGeneration: true);
    if (_isPreparingSharedDeck) {
      return;
    }
    final CoupleProvider currentCoupleProvider = context.read<CoupleProvider>();
    if (!currentCoupleProvider.bothConfirmed) {
      debugPrint('[Deck] prepare skipped: filters not ready');
      setState(() => _waitingForPartner = true);
      _startWaitingPolling();
      return;
    }

    setState(() {
      _loading = true;
      _isPreparingSharedDeck = true;
      _sharedDeckError = null;
    });

    final PreSwipeProvider preSwipeProvider = context.read<PreSwipeProvider>();
    final CoupleProvider coupleProvider = context.read<CoupleProvider>();
    PreparedPoolResult result;
    try {
      if (!coupleProvider.bothConfirmed) {
        debugPrint('[Deck] prepare skipped: filters not ready');
        throw const _FiltersNotReadyException();
      }
      coupleProvider.pauseFilterStatePollingForDeckPrepare();
      var deckPrepareSucceeded = false;
      try {
        result = await preSwipeProvider.preparePairDeckWithRetry(
          isCurrent: isCurrent,
        );
        if (!mounted || !isCurrent()) return;
        if (result.status == PreparedDeckStatus.cancelled) {
          setState(() {
            _loading = false;
            _isApplyingFilters = false;
            _isPreparingSharedDeck = false;
            _hasStartedPrepareAfterBothConfirmed = false;
          });
          return;
        }
        deckPrepareSucceeded = true;
      } finally {
        if (mounted && !isCurrent() && flowGeneration == _flowGeneration) {
          setState(() {
            _loading = false;
            _isApplyingFilters = false;
            _isPreparingSharedDeck = false;
            _waitingForPartner = false;
            _pendingUserId = null;
            _sharedDeckError =
                'Your session changed. Go back and reopen filters.';
          });
        }
        if (mounted && isCurrent()) {
          if (deckPrepareSucceeded) {
            coupleProvider.stopFilterStatePolling(reason: 'pair_deck_ready');
          } else {
            coupleProvider.resumeFilterStatePollingAfterDeckPrepare(
              succeeded: false,
            );
          }
        }
      }
    } catch (e) {
      if (!mounted || !isCurrent()) return;
      if (e is ApiException && e.code == 'PAIR_WAITING_FOR_PARTNER_FILTERS') {
        debugPrint(
          '[PairFilterChange] waiting for partner filters generation=${coupleProvider.currentCouple?.lifecycleGeneration ?? 0}',
        );
        if (!mounted || !isCurrent()) return;
        setState(() {
          _loading = false;
          _isApplyingFilters = false;
          _isPreparingSharedDeck = false;
          _waitingForPartner = true;
          _hasStartedPrepareAfterBothConfirmed = false;
          _sharedDeckError = null;
        });
        _startWaitingPolling();
        return;
      }
      if (e is ApiException && e.code == 'PAIR_SESSION_NEEDS_RESYNC') {
        debugPrint(
          '[PairLifecycle] deckPrepare blocked -> PAIR_SESSION_NEEDS_RESYNC',
        );
        coupleProvider.markPairNeedsResyncFromDeckError();
        if (mounted && isCurrent()) {
          Navigator.pop(context);
        }
        return;
      }
      debugPrint(
        '[PairDeck] canonical prepare blocked without fallback ${e.runtimeType}',
      );
      if (!mounted || !isCurrent()) {
        return;
      }
      setState(() {
        _loading = false;
        _isApplyingFilters = false;
        _isPreparingSharedDeck = false;
        _waitingForPartner = false;
        _hasStartedPrepareAfterBothConfirmed = false;
        _sharedDeckError = 'Could not load the shared deck. Please try again.';
      });
      return;
    }

    if (!mounted || !isCurrent()) {
      return;
    }
    setState(() {
      _loading = false;
      _isApplyingFilters = false;
      _waitingForPartner = false;
      _isPreparingSharedDeck = false;
    });

    final List<String> deckMessages = <String>[...result.messages];
    if (result.preparedDeckMeta?.expansionApplied == true) {
      deckMessages
        ..removeWhere((String message) => message.contains('expanded'))
        ..add('Few matches — we expanded your selection.');
    }
    for (final String message in deckMessages) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.tr(message))));
    }

    if (result.dishes.isEmpty) {
      debugPrint('[PreFilterSubmit] error=pair_deck_empty');
      Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const _EmptyPoolScreen()));
      return;
    }

    debugPrint(
      '[PreFilterSubmit] success sessionId='
      '${coupleProvider.currentCouple?.id ?? 'none'} '
      'deckCount=${result.dishes.length}',
    );
    debugPrint('[PreFilterSubmit] navigating=swipes');
    Navigator.pop(context, result);
  }
}

String formatOptionLabel(String value) {
  final Set<String> uppercaseWords = <String>{'eu', 'uk', 'usa', 'us'};
  return value
      .trim()
      .replaceAll('_', ' ')
      .split(RegExp(r'\s+'))
      .where((String word) => word.isNotEmpty)
      .map((String word) {
        final String lower = word.toLowerCase();
        if (uppercaseWords.contains(lower)) {
          return lower.toUpperCase();
        }
        return lower[0].toUpperCase() + lower.substring(1);
      })
      .join(' ');
}

class PreSwipeIntroScreen extends StatelessWidget {
  const PreSwipeIntroScreen({
    super.key,
    required this.onClose,
    required this.onCustomize,
  });

  final VoidCallback onClose;
  final VoidCallback onCustomize;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.fmColors.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            children: <Widget>[
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  onPressed: onClose,
                  icon: Icon(
                    Icons.close,
                    size: 24,
                    color: context.fmColors.textSecondary,
                  ),
                  padding: EdgeInsets.zero,
                  alignment: Alignment.centerRight,
                ),
              ),
              const Spacer(),
              Image.asset(
                'assets/media/pre_swipe_intro.png',
                width: 270,
                height: 270,
              ),
              const SizedBox(height: 13),
              Text(
                context.tr('Let’s tune your food vibe.'),
                textAlign: TextAlign.center,
                style: GoogleFonts.fredoka(
                  fontWeight: FontWeight.w700,
                  fontSize: 38,
                  color: context.fmColors.textPrimary,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                context.tr(
                  'FoodMatch has a large dish database. A few quick filters help us build a deck that feels closer to what you actually want today.',
                ),
                textAlign: TextAlign.center,
                style: GoogleFonts.nunito(
                  fontSize: 17,
                  height: 1.45,
                  color: context.fmColors.textSecondary,
                ),
              ),
              const Spacer(),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: onCustomize,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: context.fmColors.buttonPrimaryBackground,
                    foregroundColor: context.fmColors.buttonPrimaryText,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: Text(
                    context.tr('Customize my feed'),
                    style: GoogleFonts.nunito(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilterOptionChip extends StatelessWidget {
  const _FilterOptionChip({
    required this.option,
    required this.assetPath,
    required this.assetExists,
    required this.label,
    required this.selected,
    required this.enabled,
    required this.highlighted,
    required this.onTap,
    this.onDisabledTap,
    this.showIcon = true,
  });

  final bool showIcon;
  final String option;
  final String assetPath;
  final Future<bool>? assetExists;
  final String label;
  final bool selected;
  final bool enabled;
  final bool highlighted;
  final VoidCallback onTap;
  final VoidCallback? onDisabledTap;

  @override
  Widget build(BuildContext context) {
    final Color borderColor = !enabled
        ? context.fmColors.divider
        : selected
        ? context.fmColors.primary
        : highlighted
        ? context.fmColors.success
        : context.fmColors.border;
    final Color textColor = selected
        ? context.fmColors.buttonPrimaryText
        : enabled
        ? context.fmColors.textPrimary
        : context.fmColors.textMuted;

    return FoodMatchRipple(
      onTap: enabled ? onTap : onDisabledTap,
      enabled: enabled || onDisabledTap != null,
      borderRadius: BorderRadius.circular(AppDimensions.radiusButton),
      rippleColor: context.fmColors.neutralRipple,
      child: AnimatedContainer(
        constraints: const BoxConstraints(
          minHeight: AppDimensions.buttonHeight,
        ),
        duration: AppMotion.durationFor(context, AppMotion.fast),
        padding: const EdgeInsets.symmetric(
          horizontal: AppDimensions.paddingM,
          vertical: AppDimensions.paddingS,
        ),
        decoration: BoxDecoration(
          color: selected
              ? context.fmColors.primary
              : enabled
              ? context.fmColors.chipBackground
              : context.fmColors.cardElevated,
          borderRadius: BorderRadius.circular(AppDimensions.radiusButton),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (selected)
              Icon(Icons.check, size: AppDimensions.iconSizeS, color: textColor)
            else if (showIcon)
              FutureBuilder<bool>(
                future: assetExists,
                builder: (BuildContext context, AsyncSnapshot<bool> snapshot) {
                  final bool showSvg = snapshot.data == true;
                  if (showSvg) {
                    return SvgPicture.asset(
                      assetPath,
                      width: AppDimensions.iconSizeS,
                      height: AppDimensions.iconSizeS,
                      colorFilter: ColorFilter.mode(
                        enabled
                            ? context.fmColors.textSecondary
                            : context.fmColors.textMuted,
                        BlendMode.srcIn,
                      ),
                      placeholderBuilder: (_) => Icon(
                        Icons.restaurant_menu,
                        size: AppDimensions.iconSizeS,
                        color: enabled
                            ? context.fmColors.textSecondary
                            : context.fmColors.textMuted,
                      ),
                    );
                  }

                  return Icon(
                    Icons.restaurant_menu,
                    size: AppDimensions.iconSizeS,
                    color: enabled
                        ? context.fmColors.textSecondary
                        : context.fmColors.textMuted,
                  );
                },
              ),
            if (selected || showIcon)
              const SizedBox(width: AppDimensions.paddingS),
            Flexible(
              child: Text(
                context.tr(label),
                style: AppTextStyles.bodyLarge.copyWith(
                  color: textColor,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterBottomPanel extends StatelessWidget {
  const _FilterBottomPanel({
    required this.availability,
    required this.isLoading,
    required this.canGoBack,
    required this.primaryLabel,
    required this.onBack,
    required this.onContinue,
  });

  final FilterAvailabilitySummary availability;
  final bool isLoading;
  final bool canGoBack;
  final String primaryLabel;
  final VoidCallback? onBack;
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context) {
    final colors = context.fmColors;
    return Row(
      key: const ValueKey('filter-actions'),
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: canGoBack && !isLoading ? onBack : null,
            style: OutlinedButton.styleFrom(
              foregroundColor: colors.primary,
              disabledForegroundColor: colors.textMuted,
              side: BorderSide(
                color: canGoBack && !isLoading ? colors.primary : colors.border,
              ),
              minimumSize: const Size(0, AppDimensions.buttonHeight),
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimensions.paddingS,
                vertical: AppDimensions.paddingM,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppDimensions.radiusButton),
              ),
            ),
            child: Text(context.tr('Back'), textAlign: TextAlign.center),
          ),
        ),
        const SizedBox(width: AppDimensions.paddingS),
        Expanded(
          flex: 2,
          child: ElevatedButton(
            key: const ValueKey('filter-continue'),
            onPressed: isLoading ? null : onContinue,
            style: ElevatedButton.styleFrom(
              backgroundColor: colors.buttonPrimaryBackground,
              foregroundColor: colors.buttonPrimaryText,
              minimumSize: const Size(0, AppDimensions.buttonHeight),
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimensions.paddingS,
                vertical: AppDimensions.paddingM,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppDimensions.radiusButton),
              ),
            ),
            child: isLoading
                ? Semantics(
                    label: context.tr('Finding your perfect dinner...'),
                    child: SizedBox(
                      width: AppDimensions.iconSizeS,
                      height: AppDimensions.iconSizeS,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.textMuted,
                      ),
                    ),
                  )
                : Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppDimensions.paddingXS,
                    children: [
                      Text(context.tr(primaryLabel)),
                      Text(
                        '· ${context.copy.count('dishes', availability.availableCount)}',
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: colors.buttonPrimaryText,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}

class _EmptyPoolScreen extends StatelessWidget {
  const _EmptyPoolScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Text(
                context.tr('No dishes found'),
                style: GoogleFonts.nunito(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              Text(context.tr('Try resetting filters to widen your options.')),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () => Navigator.of(context).pop(),
                style: ElevatedButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(36),
                  ),
                ),
                child: Text(context.tr('Reset filters')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FiltersNotReadyException implements Exception {
  const _FiltersNotReadyException();
}
