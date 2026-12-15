import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../themes/design_tokens.dart';

/// Reusable labeled text input styled with semantic theme tokens.
///
/// Resting borders inherit `ColorScheme.outline` (`>= 3:1` WCAG 1.4.11), and
/// helper/error labels allow multi-line wrapping at `200%` text scaling.
final class const AppTextField({
  /// Visible floating field label.
  required final String label,

  /// Optional controller managing the input text.
  final TextEditingController? controller,

  /// Optional initial value when [controller] is omitted.
  final String? initialValue,

  /// Placeholder hint displayed when the field is empty.
  final String? hintText,

  /// Supportive guidance displayed below the field when no error is active.
  final String? helperText,

  /// Validation error message replacing [helperText] and switching border tone.
  final String? errorText,

  /// Optional leading widget (e.g., an [Icon]).
  final Widget? prefixIcon,

  /// Optional trailing widget (e.g., a clear button or status icon).
  final Widget? suffixIcon,

  /// Whether user input is currently enabled.
  final bool enabled = true,

  /// Callback fired when input text changes.
  final ValueChanged<String>? onChanged,

  /// Soft keyboard action button configuration.
  final TextInputAction? textInputAction,

  /// Maximum number of visible text lines.
  final int maxLines = 1,

  /// Optional maximum character count enforced by the input field.
  final int? maxLength,

  /// Text capitalization behavior for soft keyboards.
  final TextCapitalization textCapitalization = TextCapitalization.none,

  /// Callback fired when the user submits the field via keyboard action.
  final ValueChanged<String>? onFieldSubmitted,

  /// Whether this field automatically requests keyboard focus when mounted.
  final bool autofocus = false,

  /// Optional focus node for programmatic focus control and error recovery.
  final FocusNode? focusNode,
  super.key,
}) extends StatelessWidget {
  /// Creates an [AppTextField].
  this;

  @override
  Widget build(BuildContext context) {
    final InputDecoration decoration = InputDecoration(
      labelText: label,
      hintText: hintText,
      helperText: helperText,
      helperMaxLines: 3,
      errorText: errorText,
      errorMaxLines: 3,
      prefixIcon: prefixIcon,
      suffixIcon: suffixIcon,
    );

    return TextFormField(
      controller: controller,
      focusNode: focusNode,
      initialValue: controller == null ? initialValue : null,
      enabled: enabled,
      onChanged: onChanged,
      onFieldSubmitted: onFieldSubmitted,
      textInputAction: textInputAction,
      textCapitalization: textCapitalization,
      maxLines: maxLines,
      maxLength: maxLength,
      autofocus: autofocus,
      decoration: decoration,
    );
  }
}

/// Reusable search and filter input with optional `48x48dp` clear action.
final class const AppSearchBar({
  /// Placeholder prompt describing what can be searched.
  required final String hintText,

  /// Optional controller tracking the query text.
  final TextEditingController? controller,

  /// Callback fired whenever the search query updates.
  final ValueChanged<String>? onChanged,

  /// Callback invoked when the clear icon button is tapped.
  final VoidCallback? onClear,

  /// Whether the search bar accepts input.
  final bool enabled = true,

  /// Displays the trailing clear button when `true`.
  final bool showClearButton = false,
  super.key,
}) extends StatelessWidget {
  /// Creates an [AppSearchBar].
  this;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final double strokeWidth = math.max(1.0, tokens.borderWidth);
    final double radius = tokens.radiusButton >= 999 ? 999 : tokens.radiusMd;

    final OutlineInputBorder restingBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: BorderSide(color: scheme.outline, width: strokeWidth),
    );
    final OutlineInputBorder focusedBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: BorderSide(
        color: scheme.primary,
        width: math.max(2.0, tokens.borderWidth),
      ),
    );

    return TextField(
      controller: controller,
      enabled: enabled,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: hintText,
        prefixIcon: const Icon(Icons.search),
        suffixIcon: showClearButton && enabled
            ? IconButton(
                tooltip: 'Clear search',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: onClear,
                icon: const Icon(Icons.close),
              )
            : null,
        border: restingBorder,
        enabledBorder: restingBorder,
        focusedBorder: focusedBorder,
      ),
    );
  }
}

/// Option descriptor rendered inside [AppChoiceChips].
@immutable
final class const AppChoiceOption<T>({
  /// Strongly typed value returned when this chip is chosen.
  required final T value,

  /// Concise visible label for the chip.
  required final String label,

  /// Optional leading icon displayed before [label].
  final IconData? icon,
}) {
  /// Creates an [AppChoiceOption].
  this;
}

/// Wrapping single-selection choice chips with WCAG 1.4.11 resting borders.
final class const AppChoiceChips<T>({
  /// Ordered choices presented to the user.
  required final List<AppChoiceOption<T>> options,

  /// Currently active option value.
  required final T selectedValue,

  /// Callback invoked when a choice is selected; pass `null` to disable.
  required final ValueChanged<T>? onSelected,

  /// Optional semantic label describing the group of options.
  final String? semanticGroupLabel,
  super.key,
}) extends StatelessWidget {
  /// Creates an [AppChoiceChips] selector.
  this;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final double strokeWidth = math.max(1.0, tokens.borderWidth);

    final Widget chips = Wrap(
      spacing: tokens.spacingUnit,
      runSpacing: tokens.spacingUnit,
      children: <Widget>[
        for (final AppChoiceOption<T> option in options)
          ChoiceChip(
            materialTapTargetSize: MaterialTapTargetSize.padded,
            selected: option.value == selectedValue,
            avatar: option.icon != null ? Icon(option.icon, size: 18) : null,
            label: Text(option.label),
            side: BorderSide(
              color: option.value == selectedValue
                  ? scheme.primary
                  : scheme.outline,
              width: strokeWidth,
            ),
            onSelected: onSelected == null
                ? null
                : (bool selected) {
                    if (selected) {
                      onSelected!(option.value);
                    }
                  },
          ),
      ],
    );

    if (semanticGroupLabel == null) {
      return chips;
    }

    return Semantics(label: semanticGroupLabel, container: true, child: chips);
  }
}
