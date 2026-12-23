import 'package:flutter/material.dart';
import '../../l10n/app_localizations.dart';

/// Keep the actual filter and preset values. Only collapse the long tail
/// of the public catalogue, never infer popularity from someone's favorites.
class CuisineChoices extends StatefulWidget {
  const CuisineChoices({
    super.key,
    required this.options,
    required this.selected,
    required this.builder,
  });
  final List<String> options;
  final Set<String> selected;
  final Widget Function(List<String>) builder;

  @override
  State<CuisineChoices> createState() => _CuisineChoicesState();
}

class _CuisineChoicesState extends State<CuisineChoices> {
  // Public catalogue cuisines with fewer than three recipes (December 2026).
  static const _additional = {
    'austrian',
    'british',
    'central asian',
    'hawaiian',
    'hungarian',
    'italian american',
    'romanian',
    'spanish',
    'vietnamese',
  };
  bool expanded = false;

  @override
  Widget build(BuildContext context) {
    final visible = widget.options
        .where(
          (value) =>
              widget.selected.contains(value) ||
              !_additional.contains(value.toLowerCase().replaceAll('_', ' ')),
        )
        .toList();
    if (visible.length == widget.options.length ||
        visible.every((value) => value == 'Any')) {
      return widget.builder(widget.options);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        widget.builder(expanded ? widget.options : visible),
        TextButton.icon(
          onPressed: () => setState(() => expanded = !expanded),
          icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
          label: Text(
            context.tr(expanded ? 'Show fewer cuisines' : 'More cuisines'),
          ),
        ),
      ],
    );
  }
}
