import 'package:material_ui/material_ui.dart';

import '../../domain/logic/habit_validator.dart';
import '../../domain/logic/streak_calculator.dart';
import '../../domain/models/daily_progress_summary.dart';
import '../../domain/models/habit.dart';
import '../../domain/models/habit_streak_summary.dart';
import '../../domain/models/local_date.dart';
import '../core/themes/design_tokens.dart';
import '../core/themes/habit_color_palette.dart';
import '../core/ui/app_buttons.dart';
import '../core/ui/app_surfaces.dart';
import 'habit_formatters.dart';

/// Compact decorative 7-day dot strip rendered inside a habit card.
///
/// Always wrapped in [ExcludeSemantics] because the enclosing card announces a
/// concise summary (`"Last 7 days: X of Y scheduled completed"`).
final class const HabitMiniSevenDayDots({
  /// Ordered 7-day statuses `[today - 6, ..., today]`.
  required final List<HabitDayStatus> days,

  /// Optional habit-specific color tokens tinting `completed` and `pending`
  /// dots only (`missed` always remains on semantic `error` tokens).
  final HabitColorTokens? accentTokens,
  super.key,
}) extends StatelessWidget {
  /// Creates a [HabitMiniSevenDayDots] indicator row.
  this;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (int i = 0; i < days.length; i++) ...<Widget>[
            _MiniDayDot(
              state: days[i].state,
              scheme: scheme,
              accentTokens: accentTokens,
            ),
            if (i < days.length - 1) const SizedBox(width: 4),
          ],
        ],
      ),
    );
  }
}

final class const _MiniDayDot({
  required final HabitDayState state,
  required final ColorScheme scheme,
  required final HabitColorTokens? accentTokens,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final Color accent = accentTokens?.accent ?? scheme.primary;
    final Color container = accentTokens?.container ?? scheme.primaryContainer;
    final (Color fill, Color? border) = switch (state) {
      HabitDayState.completed => (accent, accent),
      HabitDayState.pending => (container, accent),
      HabitDayState.missed => (scheme.errorContainer, scheme.error),
      HabitDayState.notScheduled => (scheme.surfaceContainerHigh, null),
      HabitDayState.beforeCreated => (scheme.surfaceContainer, null),
      HabitDayState.future => (scheme.surfaceContainer, null),
    };

    return Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: fill,
        border: border == null ? null : Border.all(color: border, width: 1),
      ),
    );
  }
}

/// Interactive 7-day quick strip displaying `[today - 6, ..., today]`.
///
/// Works in single-habit mode (when [habit] is non-null) or aggregate mode
/// across [allActiveHabits] (when [habit] is `null`).
final class const HabitSevenDayStripCard({
  /// Local calendar date representing today.
  required final LocalDate today,

  /// Completion lookup map (`date -> completed habit IDs`).
  required final Map<LocalDate, Set<String>> completionsByDate,

  /// Optional currently selected date highlighted with a selection ring.
  final LocalDate? selectedDate,

  /// Single habit scope; when `null`, computes aggregate status across
  /// [allActiveHabits].
  final Habit? habit,

  /// Active habits used when [habit] is `null`.
  final List<Habit> allActiveHabits = const <Habit>[],

  /// Active habit IDs explicitly skipped on [today] (treated immediately as
  /// missed in single-habit and aggregate calendar visuals).
  final Set<String> skippedTodayHabitIds = const <String>{},

  /// Callback invoked when a day cell is tapped; pass `null` for read-only.
  final ValueChanged<LocalDate>? onDayTap,

  /// Optional heading shown above the 7-day row.
  final String title = 'Last 7 days',
  super.key,
}) extends StatelessWidget {
  /// Creates a [HabitSevenDayStripCard].
  this;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final List<LocalDate> dates = List<LocalDate>.generate(
      7,
      (int i) => today.addDays(i - 6),
      growable: false,
    );
    final Set<LocalDate>? singleCompleted = habit == null
        ? null
        : _completedDatesFor(habit!.id, completionsByDate);
    final HabitColorTokens? accentTokens = habit == null
        ? null
        : habitColorTokensFor(context, habit!.color);
    final double chromePad = tokens.spacingUnit * 1.5;

    return AppCard(
      padding: EdgeInsets.symmetric(vertical: chromePad),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double gridHorizontalPad = ((constraints.maxWidth - 336) / 2)
              .clamp(0.0, chromePad);

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: EdgeInsets.symmetric(horizontal: chromePad),
                child: Semantics(
                  header: true,
                  child: Text(title, style: theme.textTheme.titleSmall),
                ),
              ),
              SizedBox(height: tokens.spacingUnit * 1.25),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: gridHorizontalPad),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      for (final LocalDate date in dates)
                        Expanded(
                          child: _SevenDayCell(
                            date: date,
                            today: today,
                            isSelected: selectedDate == date,
                            habit: habit,
                            accentTokens: accentTokens,
                            singleCompletedDates: singleCompleted,
                            allActiveHabits: allActiveHabits,
                            completionsByDate: completionsByDate,
                            skippedTodayHabitIds: skippedTodayHabitIds,
                            onTap: onDayTap == null || date.isAfter(today)
                                ? null
                                : () => onDayTap!(date),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

final class const _SevenDayCell({
  required final LocalDate date,
  required final LocalDate today,
  required final bool isSelected,
  required final Habit? habit,
  required final HabitColorTokens? accentTokens,
  required final Set<LocalDate>? singleCompletedDates,
  required final List<Habit> allActiveHabits,
  required final Map<LocalDate, Set<String>> completionsByDate,
  required final Set<String> skippedTodayHabitIds,
  required final VoidCallback? onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    final _CellVisual visual = habit != null
        ? _visualForHabitState(
            state: StreakCalculator.classifyDay(
              habit: habit!,
              date: date,
              completedDates: singleCompletedDates ?? const <LocalDate>{},
              today: today,
              isSkippedToday: skippedTodayHabitIds.contains(habit!.id),
            ),
            date: date,
            today: today,
            scheme: scheme,
            accentTokens: accentTokens,
          )
        : _visualForAggregate(
            date: date,
            today: today,
            activeHabits: allActiveHabits,
            completionsByDate: completionsByDate,
            skippedTodayHabitIds: skippedTodayHabitIds,
            scheme: scheme,
          );

    final BorderRadius radius = BorderRadius.circular(tokens.radiusSm);
    final BorderSide effectiveBorder = isSelected
        ? BorderSide(color: scheme.onSurface, width: 2)
        : visual.borderSide;
    final String selectedSuffix = isSelected ? ', selected' : '';
    final String label =
        '${formatAccessibleDate(date)}, ${visual.semanticStatus}$selectedSuffix';

    return Semantics(
      container: true,
      button: onTap != null,
      enabled: onTap != null,
      selected: isSelected,
      label: label,
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: visual.backgroundColor,
                  borderRadius: radius,
                  border: effectiveBorder == BorderSide.none
                      ? null
                      : Border.fromBorderSide(effectiveBorder),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 54),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 2,
                      vertical: 6,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            formatWeekdayShort(date.weekday),
                            maxLines: 1,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: visual.foregroundColor,
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '${date.day}',
                            maxLines: 1,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: visual.foregroundColor,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        _CellGlyph(
                          glyph: visual.glyph,
                          color: visual.foregroundColor,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Monday-first (`Mon`–`Sun`) interactive monthly calendar card.
///
/// Supports single-habit [HabitDayState] rendering (when [habit] is non-null)
/// and aggregate all-habits rendering (when [habit] is `null`). Prevents
/// navigating past [today]'s current month or earlier than `2000-01`.
final class const HabitMonthCalendarCard({
  /// Displayed calendar year (e.g., `2026`).
  required final int displayedYear,

  /// Displayed calendar month (`1..12`).
  required final int displayedMonth,

  /// Today's local calendar date.
  required final LocalDate today,

  /// Completion map (`date -> completed habit IDs`).
  required final Map<LocalDate, Set<String>> completionsByDate,

  /// Callback navigating to the previous month.
  required final VoidCallback onPreviousMonth,

  /// Callback navigating to the next month.
  required final VoidCallback onNextMonth,

  /// Optional highlighted selected date (used on History screen).
  final LocalDate? selectedDate,

  /// Single habit scope; when `null`, computes aggregate status across
  /// [allActiveHabits].
  final Habit? habit,

  /// Active habits used when [habit] is `null`.
  final List<Habit> allActiveHabits = const <Habit>[],

  /// Active habit IDs explicitly skipped on [today] (treated immediately as
  /// missed in single-habit and aggregate calendar visuals).
  final Set<String> skippedTodayHabitIds = const <String>{},

  /// Callback invoked when a non-future day cell is tapped; pass `null` when
  /// read-only (e.g., archived habits).
  final ValueChanged<LocalDate>? onDayTap,

  /// Optional calm footer caption (e.g., archived hint or new-habit hint).
  final String? footerHint,
  super.key,
}) extends StatelessWidget {
  /// Creates a [HabitMonthCalendarCard].
  this;

  bool get _canGoPrevious =>
      displayedYear > kMinCompletionYear ||
      (displayedYear == kMinCompletionYear && displayedMonth > 1);

  bool get _canGoNext =>
      displayedYear < today.year ||
      (displayedYear == today.year && displayedMonth < today.month);

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    final int daysInMonth = LocalDate.daysInMonth(
      displayedYear,
      displayedMonth,
    );
    final LocalDate firstOfMonth = LocalDate(
      year: displayedYear,
      month: displayedMonth,
      day: 1,
    );
    // Monday-first leading blanks: ISO weekday 1 (Mon) -> 0 blanks .. 7 (Sun) -> 6 blanks.
    final int leadingBlanks = firstOfMonth.weekday - 1;
    final int totalCells = leadingBlanks + daysInMonth;
    final int rowCount = (totalCells / 7).ceil();
    final Set<LocalDate>? singleCompleted = habit == null
        ? null
        : _completedDatesFor(habit!.id, completionsByDate);
    final HabitColorTokens? accentTokens = habit == null
        ? null
        : habitColorTokensFor(context, habit!.color);
    final double chromePad = tokens.spacingUnit * 1.5;

    return AppCard(
      padding: EdgeInsets.symmetric(vertical: chromePad),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double gridHorizontalPad = ((constraints.maxWidth - 336) / 2)
              .clamp(0.0, chromePad);

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: EdgeInsets.symmetric(horizontal: chromePad),
                child: Row(
                  children: <Widget>[
                    AppIconButton(
                      icon: Icons.chevron_left,
                      tooltip: 'Previous month',
                      onPressed: _canGoPrevious ? onPreviousMonth : null,
                    ),
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          formatMonthYear(displayedYear, displayedMonth),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                    ),
                    AppIconButton(
                      icon: Icons.chevron_right,
                      tooltip: 'Next month',
                      onPressed: _canGoNext ? onNextMonth : null,
                    ),
                  ],
                ),
              ),
              SizedBox(height: tokens.spacingUnit),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: gridHorizontalPad),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        for (int isoWeekday = 1; isoWeekday <= 7; isoWeekday++)
                          Expanded(
                            child: Semantics(
                              label: formatWeekdayFull(isoWeekday),
                              child: ExcludeSemantics(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 4,
                                  ),
                                  child: Text(
                                    formatWeekdayLetter(isoWeekday),
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.labelMedium
                                        ?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                          fontWeight: FontWeight.w600,
                                        ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    SizedBox(height: tokens.spacingUnit * 0.5),
                    for (int row = 0; row < rowCount; row++) ...<Widget>[
                      Row(
                        children: <Widget>[
                          for (int col = 0; col < 7; col++)
                            Expanded(
                              child: _CalendarGridSlot(
                                dayNumber: row * 7 + col - leadingBlanks + 1,
                                daysInMonth: daysInMonth,
                                year: displayedYear,
                                month: displayedMonth,
                                today: today,
                                selectedDate: selectedDate,
                                habit: habit,
                                accentTokens: accentTokens,
                                singleCompletedDates: singleCompleted,
                                allActiveHabits: allActiveHabits,
                                completionsByDate: completionsByDate,
                                skippedTodayHabitIds: skippedTodayHabitIds,
                                onDayTap: onDayTap,
                              ),
                            ),
                        ],
                      ),
                      if (row < rowCount - 1) const SizedBox(height: 4),
                    ],
                  ],
                ),
              ),
              SizedBox(height: tokens.spacingUnit * 1.5),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: chromePad),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _CalendarLegendRow(accentTokens: accentTokens),
                    if (footerHint != null) ...<Widget>[
                      SizedBox(height: tokens.spacingUnit),
                      Text(
                        footerHint!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

final class const _CalendarGridSlot({
  required final int dayNumber,
  required final int daysInMonth,
  required final int year,
  required final int month,
  required final LocalDate today,
  required final LocalDate? selectedDate,
  required final Habit? habit,
  required final HabitColorTokens? accentTokens,
  required final Set<LocalDate>? singleCompletedDates,
  required final List<Habit> allActiveHabits,
  required final Map<LocalDate, Set<String>> completionsByDate,
  required final Set<String> skippedTodayHabitIds,
  required final ValueChanged<LocalDate>? onDayTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    if (dayNumber < 1 || dayNumber > daysInMonth) {
      return const SizedBox(height: 48);
    }

    final LocalDate date = LocalDate(year: year, month: month, day: dayNumber);
    final bool isFuture = date.isAfter(today);
    final bool canTap =
        onDayTap != null && !isFuture && date.year >= kMinCompletionYear;

    return _MonthDayCell(
      date: date,
      today: today,
      isSelected: selectedDate == date,
      habit: habit,
      accentTokens: accentTokens,
      singleCompletedDates: singleCompletedDates,
      allActiveHabits: allActiveHabits,
      completionsByDate: completionsByDate,
      skippedTodayHabitIds: skippedTodayHabitIds,
      onTap: canTap ? () => onDayTap!(date) : null,
    );
  }
}

final class const _MonthDayCell({
  required final LocalDate date,
  required final LocalDate today,
  required final bool isSelected,
  required final Habit? habit,
  required final HabitColorTokens? accentTokens,
  required final Set<LocalDate>? singleCompletedDates,
  required final List<Habit> allActiveHabits,
  required final Map<LocalDate, Set<String>> completionsByDate,
  required final Set<String> skippedTodayHabitIds,
  required final VoidCallback? onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    final _CellVisual visual = habit != null
        ? _visualForHabitState(
            state: StreakCalculator.classifyDay(
              habit: habit!,
              date: date,
              completedDates: singleCompletedDates ?? const <LocalDate>{},
              today: today,
              isSkippedToday: skippedTodayHabitIds.contains(habit!.id),
            ),
            date: date,
            today: today,
            scheme: scheme,
            accentTokens: accentTokens,
          )
        : _visualForAggregate(
            date: date,
            today: today,
            activeHabits: allActiveHabits,
            completionsByDate: completionsByDate,
            skippedTodayHabitIds: skippedTodayHabitIds,
            scheme: scheme,
          );

    final BorderRadius radius = BorderRadius.circular(tokens.radiusSm);
    final BorderSide effectiveBorder = isSelected
        ? BorderSide(color: scheme.onSurface, width: 2)
        : visual.borderSide;
    final String selectedSuffix = isSelected ? ', selected' : '';
    final String label =
        '${formatAccessibleDate(date)}, ${visual.semanticStatus}$selectedSuffix';

    return Semantics(
      container: true,
      button: onTap != null,
      enabled: onTap != null,
      selected: isSelected,
      label: label,
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: visual.backgroundColor,
                  borderRadius: radius,
                  border: effectiveBorder == BorderSide.none
                      ? null
                      : Border.fromBorderSide(effectiveBorder),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 2,
                      vertical: 4,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '${date.day}',
                            maxLines: 1,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: visual.foregroundColor,
                              fontWeight: date == today || isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        _CellGlyph(
                          glyph: visual.glyph,
                          color: visual.foregroundColor,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final class const _CalendarLegendRow({
  required final HabitColorTokens? accentTokens,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final Color doneFill = accentTokens?.accent ?? scheme.primary;
    final Color doneIcon = accentTokens?.onAccent ?? scheme.onPrimary;
    final Color todayFill = accentTokens?.container ?? scheme.primaryContainer;
    final Color todayIcon =
        accentTokens?.onContainer ?? scheme.onPrimaryContainer;

    return Wrap(
      spacing: tokens.spacingUnit * 1.5,
      runSpacing: tokens.spacingUnit * 0.75,
      children: <Widget>[
        _LegendItem(
          label: 'Done',
          fillColor: doneFill,
          borderColor: doneFill,
          iconColor: doneIcon,
          icon: Icons.check,
        ),
        _LegendItem(
          label: 'Today',
          fillColor: todayFill,
          borderColor: doneFill,
          iconColor: todayIcon,
          icon: Icons.radio_button_unchecked,
        ),
        _LegendItem(
          label: 'Missed',
          fillColor: scheme.errorContainer,
          borderColor: scheme.error,
          iconColor: scheme.onErrorContainer,
          icon: Icons.remove,
        ),
        _LegendItem(
          label: 'Rest day',
          fillColor: scheme.surfaceContainer,
          borderColor: scheme.outline,
          iconColor: scheme.onSurfaceVariant,
          icon: null,
        ),
      ],
    );
  }
}

final class const _LegendItem({
  required final String label,
  required final Color fillColor,
  required final Color borderColor,
  required final Color iconColor,
  required final IconData? icon,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(
            color: fillColor,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: borderColor, width: 1),
          ),
          child: icon == null ? null : Icon(icon, size: 11, color: iconColor),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            softWrap: true,
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

enum _CellGlyphKind { check, dot, dash, ring, none }

final class const _CellGlyph({
  required final _CellGlyphKind glyph,
  required final Color color,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final Widget indicator = switch (glyph) {
      _CellGlyphKind.check => Icon(Icons.check, size: 12, color: color),
      _CellGlyphKind.dot => Container(
        width: 6,
        height: 6,
        decoration: BoxDecoration(shape: BoxShape.circle, color: color),
      ),
      _CellGlyphKind.dash => Container(
        width: 8,
        height: 2,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(1),
          color: color,
        ),
      ),
      _CellGlyphKind.ring => Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: color, width: 1.5),
        ),
      ),
      _CellGlyphKind.none => const SizedBox.shrink(),
    };

    // Uniform 12x12 slot keeps every day cell identical in height across
    // completed (check), missed (dash), partial (dot), and pending (ring).
    return SizedBox(width: 12, height: 12, child: Center(child: indicator));
  }
}

final class const _CellVisual({
  required final Color backgroundColor,
  required final Color foregroundColor,
  required final BorderSide borderSide,
  required final _CellGlyphKind glyph,
  required final String semanticStatus,
});

_CellVisual _visualForHabitState({
  required HabitDayState state,
  required LocalDate date,
  required LocalDate today,
  required ColorScheme scheme,
  HabitColorTokens? accentTokens,
}) {
  final bool isToday = date == today;
  final Color completedBg = accentTokens?.accent ?? scheme.primary;
  final Color completedFg = accentTokens?.onAccent ?? scheme.onPrimary;
  final Color pendingBg = accentTokens?.container ?? scheme.primaryContainer;
  final Color pendingFg =
      accentTokens?.onContainer ?? scheme.onPrimaryContainer;
  return switch (state) {
    HabitDayState.completed => _CellVisual(
      backgroundColor: completedBg,
      foregroundColor: completedFg,
      borderSide: BorderSide.none,
      glyph: _CellGlyphKind.check,
      semanticStatus: isToday ? 'today, completed' : 'completed',
    ),
    HabitDayState.pending => _CellVisual(
      backgroundColor: pendingBg,
      foregroundColor: pendingFg,
      borderSide: BorderSide(color: completedBg, width: 1.5),
      glyph: _CellGlyphKind.ring,
      semanticStatus: 'today, not yet completed',
    ),
    HabitDayState.missed => _CellVisual(
      backgroundColor: scheme.errorContainer,
      foregroundColor: scheme.onErrorContainer,
      borderSide: BorderSide(color: scheme.error, width: 1),
      glyph: _CellGlyphKind.dash,
      semanticStatus: isToday ? 'today, missed' : 'missed',
    ),
    HabitDayState.notScheduled => _CellVisual(
      backgroundColor: scheme.surfaceContainer,
      foregroundColor: scheme.onSurfaceVariant,
      borderSide: BorderSide.none,
      glyph: _CellGlyphKind.none,
      semanticStatus: isToday ? 'today, rest day' : 'rest day',
    ),
    HabitDayState.beforeCreated => _CellVisual(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurfaceVariant,
      borderSide: BorderSide.none,
      glyph: _CellGlyphKind.none,
      semanticStatus: 'before habit started',
    ),
    HabitDayState.future => _CellVisual(
      backgroundColor: Colors.transparent,
      foregroundColor: scheme.onSurface.withValues(alpha: 0.38),
      borderSide: BorderSide.none,
      glyph: _CellGlyphKind.none,
      semanticStatus: 'future date, unavailable',
    ),
  };
}

_CellVisual _visualForAggregate({
  required LocalDate date,
  required LocalDate today,
  required List<Habit> activeHabits,
  required Map<LocalDate, Set<String>> completionsByDate,
  required Set<String> skippedTodayHabitIds,
  required ColorScheme scheme,
}) {
  if (date.isAfter(today)) {
    return _CellVisual(
      backgroundColor: Colors.transparent,
      foregroundColor: scheme.onSurface.withValues(alpha: 0.38),
      borderSide: BorderSide.none,
      glyph: _CellGlyphKind.none,
      semanticStatus: 'future date, unavailable',
    );
  }

  final Set<String> doneIds = completionsByDate[date] ?? const <String>{};
  final DailyProgressSummary summary = StreakCalculator.summarizeDay(
    habits: activeHabits,
    completedHabitIds: doneIds,
    date: date,
  );
  final bool isToday = date == today;

  if (summary.isRestDay) {
    if (summary.bonusCompletedCount > 0) {
      return _CellVisual(
        backgroundColor: scheme.primaryContainer,
        foregroundColor: scheme.onPrimaryContainer,
        borderSide: BorderSide(color: scheme.primary, width: 1.5),
        glyph: _CellGlyphKind.dot,
        semanticStatus: isToday
            ? 'today, rest day, ${summary.bonusCompletedCount} bonus completed'
            : 'rest day, ${summary.bonusCompletedCount} bonus completed',
      );
    }
    return _CellVisual(
      backgroundColor: scheme.surfaceContainer,
      foregroundColor: scheme.onSurfaceVariant,
      borderSide: BorderSide.none,
      glyph: _CellGlyphKind.none,
      semanticStatus: isToday ? 'today, rest day' : 'rest day',
    );
  }

  if (summary.completedScheduledCount == summary.scheduledCount) {
    return _CellVisual(
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
      borderSide: BorderSide.none,
      glyph: _CellGlyphKind.check,
      semanticStatus: isToday
          ? 'today, all ${summary.scheduledCount} habits completed'
          : 'all ${summary.scheduledCount} habits completed',
    );
  }

  if (summary.completedScheduledCount > 0 || summary.bonusCompletedCount > 0) {
    return _CellVisual(
      backgroundColor: scheme.primaryContainer,
      foregroundColor: scheme.onPrimaryContainer,
      borderSide: BorderSide(color: scheme.primary, width: 1.5),
      glyph: _CellGlyphKind.dot,
      semanticStatus: isToday
          ? 'today, ${summary.completedScheduledCount} of '
                '${summary.scheduledCount} completed'
          : '${summary.completedScheduledCount} of '
                '${summary.scheduledCount} completed',
    );
  }

  if (isToday) {
    final bool allScheduledSkippedToday = activeHabits
        .where((Habit h) => !h.isArchived && h.schedule.isScheduledOn(date))
        .every((Habit h) => skippedTodayHabitIds.contains(h.id));
    if (allScheduledSkippedToday) {
      return _CellVisual(
        backgroundColor: scheme.errorContainer,
        foregroundColor: scheme.onErrorContainer,
        borderSide: BorderSide(color: scheme.error, width: 1),
        glyph: _CellGlyphKind.dash,
        semanticStatus:
            'today, 0 of ${summary.scheduledCount} completed, missed',
      );
    }
    return _CellVisual(
      backgroundColor: scheme.primaryContainer,
      foregroundColor: scheme.onPrimaryContainer,
      borderSide: BorderSide(color: scheme.primary, width: 1.5),
      glyph: _CellGlyphKind.ring,
      semanticStatus: 'today, 0 of ${summary.scheduledCount} completed',
    );
  }

  // Only mark past days as missed if at least one scheduled habit already
  // existed on that date.
  final bool anyExistedOnDate = activeHabits.any(
    (Habit h) =>
        h.schedule.isScheduledOn(date) && !date.isBefore(h.createdLocalDate),
  );
  if (!anyExistedOnDate) {
    return _CellVisual(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurfaceVariant,
      borderSide: BorderSide.none,
      glyph: _CellGlyphKind.none,
      semanticStatus: 'no habits tracked yet',
    );
  }

  return _CellVisual(
    backgroundColor: scheme.errorContainer,
    foregroundColor: scheme.onErrorContainer,
    borderSide: BorderSide(color: scheme.error, width: 1),
    glyph: _CellGlyphKind.dash,
    semanticStatus: '0 of ${summary.scheduledCount} completed, missed',
  );
}

Set<LocalDate> _completedDatesFor(
  String habitId,
  Map<LocalDate, Set<String>> completionsByDate,
) {
  final Set<LocalDate> dates = <LocalDate>{};
  for (final MapEntry<LocalDate, Set<String>> entry
      in completionsByDate.entries) {
    if (entry.value.contains(habitId)) {
      dates.add(entry.key);
    }
  }
  return dates;
}
