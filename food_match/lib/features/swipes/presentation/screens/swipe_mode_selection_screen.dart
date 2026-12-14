import 'package:flutter/material.dart';
import 'package:food_match/l10n/app_localizations.dart';

import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/theme/theme_extensions.dart';

enum SwipeModeChoice { solo, paired }

class SwipeModeSelectionScreen extends StatefulWidget {
  const SwipeModeSelectionScreen({
    super.key,
    required this.onSolo,
    required this.onPairUp,
    this.notice,
  });

  final String? notice;
  final VoidCallback onSolo;
  final VoidCallback onPairUp;

  @override
  State<SwipeModeSelectionScreen> createState() =>
      _SwipeModeSelectionScreenState();
}

class _SwipeModeSelectionScreenState extends State<SwipeModeSelectionScreen> {
  SwipeModeChoice _selected = SwipeModeChoice.solo;

  @override
  Widget build(BuildContext context) {
    final colors = context.fmColors;
    final text = Theme.of(context).textTheme;
    final notice =
        widget.notice ==
            'Your previous shared session has ended. Choose a new mode.'
        ? 'Your previous shared session has ended.'
        : widget.notice;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compactHeight = constraints.maxHeight < 400;
        final hint = Text(
          context.tr('You can switch modes anytime from Session settings.'),
          textAlign: TextAlign.center,
          style: text.bodyMedium?.copyWith(color: colors.textMuted),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: SingleChildScrollView(
                key: const ValueKey('mode-selection-content'),
                padding: const EdgeInsets.all(AppDimensions.paddingM),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (notice != null) ...[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.info_outline,
                            size: AppDimensions.iconSizeS,
                            color: colors.textMuted,
                          ),
                          const SizedBox(width: AppDimensions.paddingS),
                          Expanded(
                            child: Text(
                              context.tr(notice),
                              style: text.bodyMedium?.copyWith(
                                color: colors.textMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppDimensions.paddingM),
                    ],
                    Text(
                      context.tr('How do you want to swipe?'),
                      style: text.headlineMedium?.copyWith(height: 1.1),
                    ),
                    const SizedBox(height: AppDimensions.paddingL),
                    _ModeCard(
                      key: const ValueKey('mode-solo'),
                      selected: _selected == SwipeModeChoice.solo,
                      icon: Icons.person_outline_rounded,
                      title: 'Solo',
                      subtitle:
                          'Swipe on your own. Likes are saved to your list.',
                      onTap: () =>
                          setState(() => _selected = SwipeModeChoice.solo),
                    ),
                    const SizedBox(height: AppDimensions.paddingM),
                    _ModeCard(
                      key: const ValueKey('mode-paired'),
                      selected: _selected == SwipeModeChoice.paired,
                      icon: Icons.people_outline_rounded,
                      title: 'Pair up',
                      badge: '2 people',
                      subtitle:
                          'Swipe with a partner and find shared favorites.',
                      info:
                          'Share your invite code. A dish becomes a match when you both swipe right.',
                      onTap: () =>
                          setState(() => _selected = SwipeModeChoice.paired),
                    ),
                    if (compactHeight) ...[
                      const SizedBox(height: AppDimensions.paddingM),
                      hint,
                    ],
                  ],
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppDimensions.paddingM,
                  AppDimensions.paddingS,
                  AppDimensions.paddingM,
                  AppDimensions.paddingM,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: AppDimensions.buttonHeight,
                      ),
                      child: ElevatedButton(
                        key: const ValueKey('mode-continue'),
                        onPressed: _selected == SwipeModeChoice.solo
                            ? widget.onSolo
                            : widget.onPairUp,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: colors.buttonPrimaryBackground,
                          foregroundColor: colors.buttonPrimaryText,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppDimensions.paddingM,
                            vertical: AppDimensions.paddingM,
                          ),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              AppDimensions.radiusButton,
                            ),
                          ),
                          textStyle: AppTextStyles.button.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        child: Text(
                          context.tr(
                            _selected == SwipeModeChoice.solo
                                ? 'Continue with Solo'
                                : 'Continue with Pair up',
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                    if (!compactHeight) ...[
                      const SizedBox(height: AppDimensions.paddingS),
                      hint,
                    ],
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ModeCard extends StatelessWidget {
  const _ModeCard({
    super.key,
    required this.selected,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.badge,
    this.info,
  });

  final bool selected;
  final IconData icon;
  final String title;
  final String subtitle;
  final String? badge;
  final String? info;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.fmColors;
    final text = Theme.of(context).textTheme;
    final radius = BorderRadius.circular(AppDimensions.radiusXL);
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: Material(
        color: colors.card,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: selected ? colors.primary : colors.border,
            width: 2,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          splashColor: colors.primaryRipple,
          child: Padding(
            padding: const EdgeInsets.all(AppDimensions.paddingM),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Container(
                      width: AppDimensions.buttonHeight,
                      height: AppDimensions.buttonHeight,
                      decoration: BoxDecoration(
                        color: colors.primarySoft,
                        borderRadius: BorderRadius.circular(
                          AppDimensions.radiusL,
                        ),
                      ),
                      child: Icon(
                        icon,
                        color: colors.primary,
                        size: AppDimensions.iconSizeM,
                      ),
                    ),
                    const SizedBox(width: AppDimensions.paddingM),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: AppDimensions.paddingS,
                            runSpacing: AppDimensions.paddingXS,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                context.tr(title),
                                style: text.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: colors.textPrimary,
                                ),
                              ),
                              if (badge != null)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppDimensions.paddingS,
                                    vertical: AppDimensions.paddingXS,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.primarySoft,
                                    borderRadius: BorderRadius.circular(
                                      AppDimensions.radiusButton,
                                    ),
                                  ),
                                  child: Text(
                                    context.tr(badge!),
                                    style: text.bodySmall?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      color: colors.primary,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: AppDimensions.paddingXS),
                          Text(
                            context.tr(subtitle),
                            style: text.bodyMedium?.copyWith(
                              height: 1.35,
                              color: colors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppDimensions.paddingS),
                    ExcludeSemantics(
                      child: Icon(
                        selected
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        color: selected ? colors.primary : colors.textMuted,
                        size: AppDimensions.iconSizeM,
                      ),
                    ),
                  ],
                ),
                if (selected && info != null) ...[
                  const SizedBox(height: AppDimensions.paddingM),
                  Divider(height: 1, color: colors.divider),
                  const SizedBox(height: AppDimensions.paddingM),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.info_outline,
                        size: AppDimensions.iconSizeS,
                        color: colors.primary,
                      ),
                      const SizedBox(width: AppDimensions.paddingS),
                      Expanded(
                        child: Text(
                          context.tr(info!),
                          style: text.bodyMedium?.copyWith(
                            height: 1.35,
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
