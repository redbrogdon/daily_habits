# UX Specification: Habit Icons & Colors

- **Feature Slug:** `habit-icons-colors`
- **Status:** `Implemented (Merged to main)`
- **Target Clients:** `apps/mobile/` (`Flutter` — iOS & Android primary; macOS & Web for local testing)
- **Companion Contract:** [`contract.md`](./contract.md)
- **Locked Design System:** [`docs/design-system.md`](../../design-system.md) (`Nordic Calm` theme & `lib/ui/core/ui/` catalog)
- **Baseline MVP UX Spec:** [`docs/specs/daily-habits-mvp/ux.md`](../daily-habits-mvp/ux.md)

---

## 1. Problem Statement & User Stories

### Primary User Goal
Let Daily Habits users personalize each habit with a meaningful category icon and a calm, harmonious Nordic color so routines are faster to scan at a glance across Today, History, Manage, and Habit Detail—without introducing visual clutter, compromising WCAG 2.1 AA contrast in Light or Dark mode, or breaking existing on-device habits.

### User Stories & Acceptance Criteria

- **US-1 (Choose Icon & Color on Create Habit):** As a user creating a new habit (e.g., eating a healthy breakfast, taking medication, exercising, or finishing paperwork), I want to pick from a curated set of everyday icons and calm colors with a live preview so that my habit feels personal and immediately recognizable.
  - *Given* the user opens `/habits/new`, *When* the form initializes, *Then* the icon defaults to `General` (`HabitIcon.general`) and the color defaults to `Pine` (`HabitColor.pine`), and a live preview card at the top of the form displays the `HabitIconBadge`, placeholder `"Your habit"`, and `"General · Pine"` caption.
  - *Given* the user types `"Morning walk"`, taps the `Walk` icon, and taps the `Ocean` color swatch, *When* each selection is tapped, *Then* the live preview card updates immediately to show the `Walk` icon in `Ocean` tones alongside `"Morning walk"` and `"Walk · Ocean"`, the form marks itself dirty (`isDirty == true`), and saving persists `icon: 'walk'` and `color: 'ocean'`.

- **US-2 (Edit Existing Habit Icon & Color with Unsaved-Changes Guard):** As a user refining my existing habits, I want to change a habit's icon or color later and be warned if I try to leave without saving.
  - *Given* the user opens `/habits/:habitId/edit` for a habit saved with `Medication` + `Rose`, *When* the form hydrates, *Then* the live preview card, `HabitIconPicker`, and `HabitColorPicker` pre-select `Medication` and `Rose`, and `isDirty` starts `false`.
  - *Given* the user changes only the icon or color and taps Cancel (`Icons.close`) or navigates back, *When* dismissal is attempted, *Then* `showAppConfirmDialog` prompts `"Discard changes?"` before discarding the unsaved appearance change.
  - *Given* the user saves the updated icon/color, *When* the form closes, *Then* Today (`/`), History (`/history`), Manage (`/manage`), and Habit Detail (`/habits/:habitId`) immediately reflect the updated icon and color without requiring an app restart.

- **US-3 (Seamless Legacy Habit Defaults):** As an existing Daily Habits user upgrading the app, I want my previously created habits to continue working seamlessly with a native look until I choose to customize them.
  - *Given* an existing on-device `v1` habit JSON record has no `"icon"` or `"color"` keys, *When* the app loads, *Then* it renders seamlessly using `HabitIcon.general` (`Icons.star_rounded`) and `HabitColor.pine` (matching Nordic Calm's exact `primary` tokens), with zero migration dialogs or data loss.

- **US-4 (Fast Visual Scanning on Today Without Cluttering Check-In Ergonomics):** As a busy user checking off my daily list on `/`, I want each habit card to display its icon badge and subtle color accents while keeping one-tap check-in, drag handles, and Move Up/Down reordering effortless.
  - *Given* active habits with distinct icons and colors appear on `/`, *When* the user views Today, *Then* each card shows a circular `48x48dp` `HabitCheckInToggle` (filling with the habit's `accent` / `onAccent` when completed), a rounded-square `HabitIconBadge` beside the title, and habit-colored `completed`/`pending` dots in `HabitMiniSevenDayDots`, while `DailyProgressCard` remains on semantic theme `primary` tokens and `missed` dots remain on `error` tokens.
  - *Given* the user taps a habit's check-in toggle, *When* completion toggles, *Then* the toggle animates smoothly to/from the habit's `accent` fill (honoring reduced motion), with the same auto-dismissing `"Undo"` `SnackBar` (`persist: false`, `4s`).

- **US-5 (Habit Identity Across History, Manage, and Habit Detail):** As a user reviewing my streaks or organizing habits, I want each habit's icon and color to stay consistent across filter chips, calendars, day summaries, management rows, and detail views—while archived habits stay unmistakably muted.
  - *Given* the user views `/history`, *When* `"All habits"` is selected, *Then* the 7-day strip and monthly calendar remain on semantic theme `primary` tokens while each row in the Selected Day Summary displays its habit's `HabitIconBadge` and habit-colored `HabitCheckInToggle`.
  - *Given* the user selects a specific habit chip (showing that habit's icon) on `/history` or opens `/habits/:habitId`, *When* the single-habit 7-day strip and monthly calendar render, *Then* `completed` and `pending` cells (plus the `Done` and `Today` legend items) tint with that habit's `HabitColorTokens`, while `missed` cells stay on `scheme.errorContainer`/`scheme.error` and `selectedDate` uses a high-contrast `2px` `scheme.onSurface` outline.
  - *Given* the user views `/manage?filter=archived` or opens an archived habit on `/habits/:habitId`, *When* the archived habit renders, *Then* its `HabitIconBadge` renders in its `muted: true` neutral surface treatment (never opacity fading) alongside an explicit `"Archived"` badge or archived read-only banner so archived status is unmistakable.

- **US-6 (Accessible, Color-Blind-Safe Selection):** As a user with color vision deficiency, low vision, or using a screen reader / keyboard, I want every icon and color choice to have non-color visual cues, explicit text labels, `48x48dp` touch targets, and zero clipping at `200%` text scale.
  - *Given* the user interacts with `HabitColorPicker`, *When* any swatch is selected, *Then* selection is communicated simultaneously via an inner `Icons.check` glyph (`onAccent`), a `2px` `scheme.onSurface` outer selection ring separated by a surface gap, visible `"Color · <Name>"` header text, and `Semantics(button: true, selected: true, label: '<Name> color')`.

---

## 2. Information Architecture & Routing

This feature introduces **zero new routes**. Icon and color selection lives directly inside the existing Create/Edit Habit routes, and the chosen appearance propagates across all existing screens and the debug-only workbench:

| Screen / View | Route Constant & Path | Auth Guard | Icon & Color UX Role | Back / Exit Behavior |
| :--- | :--- | :--- | :--- | :--- |
| **Today Checklist** | `Routes.home` = `/` | None (Offline Local-Only) | Displays `HabitIconBadge`, habit-colored `HabitCheckInToggle`, and habit-colored `HabitMiniSevenDayDots` on scheduled and unscheduled habit cards. `DailyProgressCard` stays on theme `primary`. | Unchanged (root tab). |
| **History & Streaks** | `Routes.history` = `/history` | None (Offline Local-Only) | Habit filter chips show `habit.icon`; single-habit calendar + legend tint with `selectedHabit.color` (`All habits` stays theme `primary`); `_DaySummaryHabitRow` shows small `HabitIconBadge` + habit-colored toggle. | Unchanged. |
| **Manage Habits** | `Routes.manage` = `/manage?filter=active\|archived` | None (Offline Local-Only) | Active rows display `HabitIconBadge(size: medium)`; archived rows display `HabitIconBadge(size: medium, muted: true)` + explicit `AppStatusBadge(label: 'Archived')`. | Unchanged. |
| **Habit Detail** | `Routes.habitDetailPattern` = `/habits/:habitId` | None (Offline Local-Only) | Overview header shows `HabitIconBadge(size: large, muted: habit.isArchived)` beside wrapped title; single-habit 7-day strip, monthly calendar, and legend tint with `habit.color`. | Unchanged. |
| **Create Habit** | `Routes.habitNew` = `/habits/new` | None (Offline Local-Only) | Adds Live Preview card + inline `HabitIconPicker` + inline `HabitColorPicker` defaulting to `HabitIcon.general` + `HabitColor.pine`. | Pops to caller (fallback `/`); prompts `"Discard changes?"` if icon, color, or any other field changed. |
| **Edit Habit** | `Routes.habitEditPattern` = `/habits/:habitId/edit` | None (Offline Local-Only) | Hydrates saved `habit.icon` and `habit.color` into Live Preview card and inline pickers; changing either marks form dirty. | Pops to caller (fallback `/habits/:habitId` or `/`); prompts `"Discard changes?"` if dirty. |
| **Design System Workbench** | `Routes.designSystem` = `/dev/design-system` | `kDebugMode` only | Adds a `"Habit Appearance"` catalog section showcasing `HabitIconBadge` (sizes + muted), `HabitIconPicker`, `HabitColorPicker`, and WCAG contrast verification across Light & Dark modes. | Unchanged (pops to `/`). |

---

## 3. Curated Icon Catalog & Color Palette

### 3.1 Curated `HabitIcon` Catalog (12 Choices)

Pure Dart domain enum `HabitIcon` lives in `apps/mobile/lib/domain/models/habit_appearance.dart` (zero Flutter imports); its UI glyph & label mapping (`HabitIconPresentation` extension) lives in `apps/mobile/lib/ui/core/themes/habit_appearance_tokens.dart` (aligned verbatim with [`contract.md`](./contract.md)).

- **Canonical Default:** `HabitIcon.general` (`storageKey: 'general'`, `Icons.star_rounded`).
- **Deliberate Anti-Collision Choice:** The default icon intentionally avoids `Icons.check_circle*` so the rounded-square habit badge never visually collides with the adjacent circular `HabitCheckInToggle` checkmark button.
- **Glyph Style:** Consistent Material `*_rounded` glyphs render crisply at `18dp`–`24dp` inside tonal Nordic Calm badges across iOS, Android, macOS, and Web with zero third-party icon packs.

| Order | Domain Enum | `storageKey` | Accessible Label | Material `IconData` | Everyday Habit Categories Covered |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 1 *(default)* | `HabitIcon.general` | `'general'` | `"General"` | `Icons.star_rounded` | Default / legacy habits, custom daily goals |
| 2 | `HabitIcon.diet` | `'diet'` | `"Diet"` | `Icons.restaurant_rounded` | Healthy breakfast, balanced meals, cooking, nutrition |
| 3 | `HabitIcon.hydration` | `'hydration'` | `"Hydration"` | `Icons.water_drop_rounded` | Drinking water, electrolytes, tea |
| 4 | `HabitIcon.exercise` | `'exercise'` | `"Exercise"` | `Icons.fitness_center_rounded` | Strength training, stretching, gym workouts |
| 5 | `HabitIcon.walk` | `'walk'` | `"Walk"` | `Icons.directions_walk_rounded` | Daily walk, step count, outdoor movement |
| 6 | `HabitIcon.medication` | `'medication'` | `"Medication"` | `Icons.medication_rounded` | Prescriptions, vitamins, supplements |
| 7 | `HabitIcon.sleep` | `'sleep'` | `"Sleep"` | `Icons.bedtime_rounded` | Bedtime routine, lights out, sleep hygiene |
| 8 | `HabitIcon.mindfulness` | `'mindfulness'` | `"Mindfulness"` | `Icons.self_improvement_rounded` | Meditation, breathwork, journaling, quiet time |
| 9 | `HabitIcon.reading` | `'reading'` | `"Reading"` | `Icons.menu_book_rounded` | Reading books, study, language learning |
| 10 | `HabitIcon.paperwork` | `'paperwork'` | `"Paperwork"` | `Icons.description_rounded` | Bills, forms, inbox zero, admin tasks |
| 11 | `HabitIcon.finance` | `'finance'` | `"Finance"` | `Icons.savings_rounded` | Budget check-in, saving, expense logging |
| 12 | `HabitIcon.home` | `'home'` | `"Home"` | `Icons.home_rounded` | Tidying, dishes, watering plants, home chores |

---

### 3.2 Curated `HabitColor` Palette (10 Nordic Calm Choices — WCAG 2.1 AA Verified)

Pure Dart domain enum `HabitColor` lives in `apps/mobile/lib/domain/models/habit_appearance.dart`; its brightness-aware `HabitColorTokens` (`accent`, `onAccent`, `container`, `onContainer`) live in the theme layer (`apps/mobile/lib/ui/core/themes/habit_color_palette.dart`).

> **Zero-Raw-Hex Mandate Preserved:** Feature screens (`today/`, `history/`, `manage/`, `habit_detail/`) **never** embed raw hex color literals. They resolve `HabitColorTokens` exclusively via `habitColorTokensFor(context, habit.color)` / `HabitColorPalette.resolve(habit.color, Theme.of(context).brightness)`.

- **Canonical Default:** `HabitColor.pine` (`storageKey: 'pine'`) — matches Nordic Calm's exact `primary` / `primaryContainer` tokens in both Light and Dark modes so existing/migrated habits look 100% identical to MVP!
- **Secondary Match:** `HabitColor.slate` (`storageKey: 'slate'`) — matches Nordic Calm's exact `secondary` / `secondaryContainer` tokens.
- **Mechanical WCAG 2.1 AA Verification (Enforced in Unit Tests):** Every single color passes far above WCAG 2.1 AA in BOTH Light (`surface: #F2F6F8`, `surfaceContainerLow: #EAF0F3`, `surfaceContainer: #E1E9EE`) and Dark (`surface: #11191E`, `surfaceContainerLow: #182229`, `surfaceContainer: #202B33`) modes:
  - `onAccent` over `accent`: **`>= 6.43:1`** (WCAG AA requires `>= 4.5:1`)
  - `onContainer` over `container`: **`>= 8.62:1`** (WCAG AA requires `>= 4.5:1`)
  - `accent` over `surface` & `surfaceContainerLow` (cards): **`>= 5.59:1`** (WCAG 1.4.11 requires `>= 3.0:1`)
  - `accent` over `container` (pending calendar borders & rings): **`>= 5.08:1`** (WCAG 1.4.11 requires `>= 3.0:1`)

| Order | Enum / `storageKey` | Accessible Name | Light `accent` / `onAccent` | Light `container` / `onContainer` | Dark `accent` / `onAccent` | Dark `container` / `onContainer` |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| 1 *(default)* | `HabitColor.pine` / `'pine'` | `"Pine"` | `#2A5D52` / `#FFFFFF` | `#D3E8E2` / `#10342C` | `#9CD4C5` / `#0B2B24` | `#1D463D` / `#D8F3EB` |
| 2 | `HabitColor.teal` / `'teal'` | `"Teal"` | `#13616C` / `#FFFFFF` | `#CCEAEF` / `#09343B` | `#86D2DC` / `#072C32` | `#17454D` / `#D2F2F7` |
| 3 | `HabitColor.ocean` / `'ocean'` | `"Ocean"` | `#1E588A` / `#FFFFFF` | `#D4E7F7` / `#0D2F4D` | `#93C8F5` / `#092742` | `#193E61` / `#D8EEFF` |
| 4 | `HabitColor.indigo` / `'indigo'` | `"Indigo"` | `#444B8F` / `#FFFFFF` | `#DFE2FA` / `#1E2352` | `#B6BDF5` / `#171C47` | `#30366B` / `#E4E7FF` |
| 5 | `HabitColor.plum` / `'plum'` | `"Plum"` | `#6B437A` / `#FFFFFF` | `#EDE0F3` / `#391D45` | `#D7B4E6` / `#2E1338` | `#4E2E5C` / `#F2E4FA` |
| 6 | `HabitColor.rose` / `'rose'` | `"Rose"` | `#99354F` / `#FFFFFF` | `#F9DCE3` / `#521526` | `#F2A6B8` / `#450E1E` | `#6B2236` / `#FFE2E9` |
| 7 | `HabitColor.terracotta` / `'terracotta'` | `"Terracotta"` | `#9C4426` / `#FFFFFF` | `#FADFD6` / `#541E0B` | `#F4AE95` / `#471808` | `#6B2D17` / `#FFE5DC` |
| 8 | `HabitColor.amber` / `'amber'` | `"Amber"` | `#7F540E` / `#FFFFFF` | `#F6E7C6` / `#422900` | `#E6C17A` / `#362100` | `#54390B` / `#FAECD0` |
| 9 | `HabitColor.olive` / `'olive'` | `"Olive"` | `#4B6128` / `#FFFFFF` | `#DFEBCC` / `#23320D` | `#B8CF93` / `#1D2B08` | `#36471C` / `#E4F2CE` |
| 10 | `HabitColor.slate` / `'slate'` | `"Slate"` | `#435B6B` / `#FFFFFF` | `#D9E6EF` / `#1B2F3B` | `#B4CCD9` / `#132632` | `#29404F` / `#DCEBF5` |

### 3.3 Semantic Color Boundary Rule (Restrained Nordic Calm Tinting)
To keep the UI calm, scannable, and semantically unambiguous (especially when a user picks `Rose` or `Terracotta`):
- **Habit color applies ONLY to:**
  1. `HabitIconBadge` (`container` fill + `onContainer` glyph)
  2. Completed `HabitCheckInToggle` (`accent` fill + `onAccent` checkmark; unchecked stays neutral `surfaceContainerLowest` + `scheme.outline` border)
  3. `HabitMiniSevenDayDots` `completed` (`accent`) and `pending` (`container` + `accent` border) dots
  4. Single-habit `HabitSevenDayStripCard` and `HabitMonthCalendarCard` `completed` (`accent`/`onAccent`), `pending` (`container`/`onContainer` + `1.5px` `accent` border), and their matching `Done` / `Today` legend swatches
  5. Selected tile highlight in `HabitIconPicker` and live preview accent dot in `HabitFormScreen`
- **Habit color NEVER overrides:**
  - `DailyProgressCard` progress bar or percentages (`scheme.primary` / `scheme.primaryContainer`)
  - Aggregate `"All habits"` calendar cells (`scheme.primary` / `scheme.primaryContainer`)
  - Missed-day calendar cells & dots (`scheme.errorContainer` / `scheme.error` / `scheme.onErrorContainer`)
  - Validation errors, destructive buttons, warning/archived banners, or card backgrounds (`scheme.surfaceContainerLow`)
  - `selectedDate` calendar selection ring (`2px` `scheme.onSurface`, guaranteeing `>= 14.07:1` Light / `>= 14.18:1` Dark contrast on every single one of the 10 colors, including `Slate`!)

---

## 4. Reusable Component Catalog & Screen Blueprints

### 4.1 New & Updated Reusable Primitives (`lib/ui/core/ui/` & `lib/ui/shared/`)

Builders must add the three new appearance primitives to `apps/mobile/lib/ui/core/ui/app_habit_appearance.dart`, register them in `/dev/design-system` (`DesignSystemWorkbenchScreen`), and update `docs/design-system.md`:

1. **`HabitIconBadge`** (`apps/mobile/lib/ui/core/ui/app_habit_appearance.dart`):
   - Props: `required HabitIcon icon`, `required HabitColor color`, `HabitIconBadgeSize size = HabitIconBadgeSize.medium`, `bool muted = false`.
   - Sizes:
     - `HabitIconBadgeSize.small`: `32x32dp` container, `18dp` icon, `BorderRadius.circular(tokens.radiusSm)` (`8px`). Used in History `_DaySummaryHabitRow` (and narrow-compact `200%`-scale reflow).
     - `HabitIconBadgeSize.medium`: `40x40dp` container, `22dp` icon, `BorderRadius.circular(tokens.radiusSm)` (`8px`). Used in Today `_TodayHabitCard` and Manage habit cards.
     - `HabitIconBadgeSize.large`: `48x48dp` container, `26dp` icon, `BorderRadius.circular(tokens.radiusMd)` (`14px`). Used in Habit Form Live Preview and Habit Detail `_HabitOverviewCard`.
   - Active styling (`muted == false`): `container` background fill, `onContainer` icon foreground, subtle `1px` `accent.withValues(alpha: 0.22)` hairline border (or `tokens.borderWidth` `scheme.outline` when preset uses explicit borders).
   - Archived/muted styling (`muted == true`): `scheme.surfaceContainerHigh` background fill, `scheme.onSurfaceVariant` icon foreground, `1px` `scheme.outlineVariant` border — crisp WCAG AA contrast with zero `Opacity` fading.
   - Semantics: Always wrapped in `ExcludeSemantics` because parent interactive cards and headers announce full context (and the live preview card announces `"<Icon> icon, <Color> color"` explicitly).

2. **`HabitIconPicker`** (`apps/mobile/lib/ui/core/ui/app_habit_appearance.dart`):
   - Props: `required HabitIcon selectedIcon`, `required HabitColor activeColor`, `required ValueChanged<HabitIcon>? onSelected` (`null` disables during form submission).
   - Header: `Semantics(header: true)` displaying `"Icon"` (`titleSmall`) paired with `"· ${selectedIcon.label}"` (`bodyMedium`, `onSurfaceVariant`) in a wrapping `Wrap` (`"Icon · <Label>"`) so it never clips at `200%` text scaling.
   - Layout: Responsive `Wrap(spacing: tokens.spacingUnit, runSpacing: tokens.spacingUnit)` of all 12 `HabitIcon.values` tiles (each minimum `48x48dp` interactive hit target, `BorderRadius.circular(tokens.radiusMd)`).
   - Visual States:
     - **Selected:** Filled with `activeColorTokens.container`, `2px` `activeColorTokens.accent` border, `24dp` icon in `activeColorTokens.onContainer`.
     - **Unselected:** Filled with `scheme.surfaceContainerLowest`, `1px` `scheme.outline` resting border (WCAG 1.4.11 `>= 3:1`), `24dp` icon in `scheme.onSurfaceVariant`.
     - **Disabled (`onSelected == null`):** Muted `scheme.surfaceContainerHighest` fill and `onSurface.withValues(alpha: 0.38)` icon.
   - Semantics & Tooltip: Outer `Semantics(container: true, label: 'Choose habit icon')`; each tile wraps `InkWell` inside `Semantics(container: true, button: true, selected: isSelected, enabled: enabled, label: '${icon.label} icon')` with `Tooltip(message: icon.label)` and `ExcludeSemantics` inside `InkWell.child`.

3. **`HabitColorPicker`** (`apps/mobile/lib/ui/core/ui/app_habit_appearance.dart`):
   - Props: `required HabitColor selectedColor`, `required ValueChanged<HabitColor>? onSelected` (`null` disables during form submission).
   - Header: `Semantics(header: true)` displaying `"Color"` (`titleSmall`) paired with `"· ${selectedColor.label}"` (`bodyMedium`, `onSurfaceVariant`) in a wrapping `Wrap` (`"Color · <Label>"`).
   - Layout: Responsive `Wrap(spacing: tokens.spacingUnit * 0.75, runSpacing: tokens.spacingUnit * 0.75)` of all 10 `HabitColor.values` swatches, each enforcing a strict **`48x48dp`** hit area (fits cleanly as a 5×2 grid even on `320px`-wide phones!).
   - Visual States (Zero Reliance on Color Alone):
     - **Unselected:** Centered `34x34dp` circle filled with `tokens.accent`, crisp `1px` `scheme.outline.withValues(alpha: 0.35)` edge definition inside the `48x48dp` `InkWell(customBorder: CircleBorder())`.
     - **Selected:** Centered `42x42dp` outer ring (`2px` `scheme.onSurface` border with `2dp` transparent gap against the surface) framing the `34x34dp` `tokens.accent` circle with a centered `18dp` `Icons.check` in `tokens.onAccent`.
     - **Disabled (`onSelected == null`):** Reduced saturation / `onSurface.withValues(alpha: 0.38)` check glyph and non-interactive `onTap: null`.
   - Semantics & Tooltip: Outer `Semantics(container: true, label: 'Choose habit color')`; each swatch wraps `InkWell` inside `Semantics(container: true, button: true, selected: isSelected, enabled: enabled, label: '${color.label} color')` with `Tooltip(message: color.label)` and `ExcludeSemantics` inside `InkWell.child`.

4. **Shared Habit Widget Updates (`apps/mobile/lib/ui/shared/`):**
   - **`HabitCheckInToggle` (`habit_checkin_toggle.dart`):** Add optional `HabitColorTokens? accentTokens`. When `isCompleted == true`, uses `accentTokens?.accent ?? scheme.primary` for fill & border and `accentTokens?.onAccent ?? scheme.onPrimary` for `Icons.check`. Unchecked state stays unchanged (`surfaceContainerLowest` + `scheme.outline`).
   - **`HabitMiniSevenDayDots` (`habit_calendar_widgets.dart`):** Add optional `HabitColorTokens? accentTokens`. `HabitDayState.completed` uses `(accentTokens?.accent ?? scheme.primary)`, `HabitDayState.pending` uses `(accentTokens?.container ?? scheme.primaryContainer, accentTokens?.accent ?? scheme.primary)`. `missed`, `notScheduled`, `beforeCreated`, and `future` stay strictly on theme tokens.
   - **`HabitSevenDayStripCard` & `HabitMonthCalendarCard` (`habit_calendar_widgets.dart`):**
     - When `habit != null` (single-habit mode), resolve `HabitColorTokens` for `habit!.color` and apply to `completed` (`accent`/`onAccent`), `pending` (`container`/`onContainer` + `1.5px` `accent` border), and `_CalendarLegendRow` (`Done` and `Today` swatches).
     - When `habit == null` (`All habits` aggregate mode), keep all cells and legend items on theme `scheme.primary` / `scheme.primaryContainer`.
     - Update `isSelected` border ring in `_SevenDayCell` and `_MonthDayCell` from `scheme.secondary` to **`BorderSide(color: scheme.onSurface, width: 2)`** so selected dates maintain `>= 14.07:1` Light / `>= 14.18:1` Dark contrast regardless of which of the 10 habit colors (including `Slate`) is active.

---

### 4.2 Screen Blueprint: Create & Edit Habit Form (`/habits/new`, `/habits/:habitId/edit`)

Remains a dedicated full-screen route (centered max-width `600dp` on Medium, `640dp` inside `AppCard` on Expanded `>= 840px`) with deterministic keyboard focus order:

1. **Live Habit Preview Card (`_HabitAppearancePreviewCard` — `AppCard(elevated: true)`):**
   - Positioned at the top of the form body so the user sees immediate visual feedback while typing a title or choosing an icon/color.
   - Anatomy:
     - Leading `HabitIconBadge(icon: vm.icon, color: vm.color, size: HabitIconBadgeSize.large)` (`48x48dp`).
     - Center `Expanded` column:
       - Live habit title (`titleMedium`, max 2 lines ellipsis): shows trimmed `vm.title` in `scheme.onSurface` when non-empty, or `"Your habit"` in `scheme.onSurfaceVariant` when blank.
       - Caption (`bodySmall` in `scheme.onSurfaceVariant`): `"${vm.icon.label} · ${vm.color.label}"` (e.g., `"Medication · Teal"`).
     - Trailing decorative accent preview check badge (`28x28dp` circle filled with `colorTokens.accent` + `16dp` `Icons.check` in `colorTokens.onAccent`, hidden on ultra-narrow `< 280px` width or `>= 200%` text scaling if space is tight) so users preview both the soft `container` badge and the full `accent` check-in color live.
   - Semantics: Single merged `Semantics(container: true, liveRegion: false, label: 'Preview: ${displayTitle}, ${vm.icon.label} icon, ${vm.color.label} color')` with `ExcludeSemantics` inside so assistive tech reads one concise preview summary without redundant fragments.
2. **`Habit name` (`AppTextField`):** Unchanged behavior (`autofocus: !viewModel.isEditMode` so keyboard input starts immediately on Create without forcing users past the preview card).
3. **`Note (optional)` (`AppTextField`):** Unchanged behavior.
4. **Icon Section (`HabitIconPicker`):**
   - Placed directly below `Note` (spaced `tokens.spacingUnit * 2`), inline without requiring a modal sheet.
   - Tapping any icon updates `vm.setIcon(next)` immediately, refreshes the Live Preview card, updates `HabitIconPicker`'s `"Icon · <Label>"` subtitle, and sets `isDirty = true`.
5. **Color Section (`HabitColorPicker`):**
   - Placed directly below `Icon` (spaced `tokens.spacingUnit * 2`), inline without requiring a modal sheet.
   - Tapping any color updates `vm.setColor(next)` immediately, refreshes BOTH the Live Preview card AND the selected tile highlight in `HabitIconPicker`, updates `"Color · <Name>"`, and sets `isDirty = true`.
6. **`Schedule` (`AppChoiceChips<HabitFrequency>` + `_WeekdayPickerRow`):** Unchanged behavior.
7. **`Daily reminder` (`_ReminderSectionCard`):** Unchanged behavior.
8. **`_FormActionsFooter` (`Save habit` / `Save changes` + `Cancel`):** Unchanged behavior; disables icon & color pickers while `vm.isSubmitting == true`.

---

### 4.3 Screen Blueprint: Today Checklist (`/`)

- **`_DailyProgressCard`:** Strictly unchanged — stays on Nordic Calm `scheme.primary` / `scheme.primaryContainer` and `AppStatusTone.success` because it tracks overall daily progress across all habits.
- **`_TodayHabitCard` (used for both scheduled habits and expanded `_UnscheduledTodaySection` cards):**
  - Strictly separated sibling interactive targets preserved:
    1. **Leading `HabitCheckInToggle` (`48x48dp`):** Passes `accentTokens: habitColorTokensFor(context, habit.color)`. Unchecked = neutral `surfaceContainerLowest` circle with `scheme.outline` border; checked = habit's `accent` circle with `onAccent` checkmark.
    2. **Center Tappable Content (`InkWell` -> `/habits/:habitId`):**
       - Horizontal row inside padded card body:
         - Leading `HabitIconBadge(icon: habit.icon, color: habit.color, size: HabitIconBadgeSize.medium)` (`40x40dp`, top-aligned with title row so multi-line titles wrap cleanly beside it without stretching the badge).
         - `SizedBox(width: tokens.spacingUnit * 1.25)`.
         - `Expanded` content column: habit title (`titleMedium`, max 2 lines ellipsis; `onSurfaceVariant` when completed — no `"Done"` chip), optional 1-line note snippet, optional schedule caption (unscheduled section), and metadata `Wrap` containing `_StreakPill`, `_ReminderPill`, and `HabitMiniSevenDayDots(days: streak.last7Days, accentTokens: colorTokens)`.
       - Note for `200%` text scaling on narrow `320px` screens: when `viewportWidth < 360` AND `scaledFont >= 24`, stack `HabitIconBadge(size: small)` inline above or keep it `32x32dp` beside the title so the habit title retains generous horizontal reading room with zero `RenderFlex` overflow.
    3. **Trailing Subtle Drag Handle (`ReorderableDragStartListener`, `48x48dp`):** Unchanged (shown when `scheduledTodayHabits.length > 1`, wrapped in `ExcludeSemantics`).
    4. **Accessible Reorder Controls (`Move up` / `Move down`):** Unchanged (toggled via Today AppBar `Icons.swap_vert` button).
- **Card Semantics:** Keep `cardLabel` concise and natural; do not spam `"star icon, pine color"` on every habit check-in swipe (visual categorization is supplementary; habit title + completion + streak + reminder + 7-day summary remain primary).

---

### 4.4 Screen Blueprint: History & Streaks (`/history`)

- **Habit Scope Filter (`AppChoiceChips<String?>`):**
  - `"All habits"` (`value: null`, `icon: null`) stays text-only to visually anchor the aggregate scope.
  - Each active habit chip uses existing `AppChoiceOption<String?>(value: habit.id, label: habit.title, icon: habit.icon.iconData)` so users immediately recognize each habit by icon + name in the filter bar.
- **7-Day Quick Strip (`HabitSevenDayStripCard`) & Monthly Calendar (`HabitMonthCalendarCard`):**
  - When `viewModel.selectedHabit == null` (`All habits`): stays strictly on Nordic Calm `scheme.primary` / `scheme.primaryContainer` (aggregate ratio view).
  - When `viewModel.selectedHabit != null` (single habit): passes `habit: viewModel.selectedHabit`, tinting `completed`, `pending`, and the `Done`/`Today` legend swatches with `selectedHabit.color`. `missed` remains on `scheme.errorContainer` / `scheme.error`.
  - `selectedDate` uses a crisp `2px` `scheme.onSurface` border ring across both aggregate and single-habit modes.
- **Selected Day Summary (`_DaySummaryHabitRow` & `_OtherDayHabitsDisclosure`):**
  - Leading `HabitCheckInToggle` receives `accentTokens: habitColorTokensFor(context, habit.color)`.
  - Inside the tappable row body, displays `HabitIconBadge(icon: habit.icon, color: habit.color, size: HabitIconBadgeSize.small)` (`32x32dp`) to the left of the title/schedule column, separated by `tokens.spacingUnit`.

---

### 4.5 Screen Blueprint: Manage Habits (`/manage`)

- **Active Habit Cards (`_ManageActiveHabitCard`):**
  - Leading drag handle (when `canReorder`) remains unchanged.
  - Inside the tappable card body, places `HabitIconBadge(icon: habit.icon, color: habit.color, size: HabitIconBadgeSize.medium)` (`40x40dp`) to the left of the title/metadata/streak column (`CrossAxisAlignment.start`), separated by `tokens.spacingUnit * 1.25`.
  - Trailing/bottom action bar (`Move up`, `Move down`, `Edit`, `Archive`) remains unchanged.
- **Archived Habit Cards (`_ManageArchivedHabitCard`):**
  - Displays `HabitIconBadge(icon: habit.icon, color: habit.color, size: HabitIconBadgeSize.medium, muted: true)` so the user still remembers the habit's category glyph while its neutral gray-slate surface (`surfaceContainerHigh` + `onSurfaceVariant` + `1px` `outlineVariant` border) visually distinguishes it from active habits without reducing opacity below WCAG AA.
  - Renders an explicit `AppStatusBadge(label: 'Archived', icon: Icons.archive_outlined, tone: AppStatusTone.neutral)` in a wrapping metadata row beside `"Best: <N>d"` so archived status is unmistakable visually and semantically.
  - `Restore` and `Delete` actions remain unchanged.

---

### 4.6 Screen Blueprint: Habit Detail (`/habits/:habitId`)

- **Overview Card (`_HabitOverviewCard`):**
  - Header pairs `HabitIconBadge(icon: habit.icon, color: habit.color, size: HabitIconBadgeSize.large, muted: habit.isArchived)` (`48x48dp`) beside the wrapped `headlineSmall` habit title (`Row(crossAxisAlignment: CrossAxisAlignment.start)` + `Expanded(child: Semantics(header: true, child: Text(habit.title)))`).
  - Full note and `AppKeyValueRow` metadata (`Schedule`, `Reminder`, `Started`) remain unchanged below the header.
- **Archived Read-Only Banner (`_ArchivedReadOnlyBanner`):** Unchanged (`warningContainer` / `onWarningContainer` with `"Restore habit"` CTA).
- **Streak & Performance Metrics Grid (`_HabitMetricsGrid`):** Unchanged neutral `AppCard` tiles for calm readability.
- **Interactive 7-Day Strip & Monthly Calendar:** Automatically tint `completed`, `pending`, and the `Done`/`Today` legend items with `habit.color` (preserving `scheme.errorContainer`/`scheme.error` for `missed` days). Even when archived (read-only), the historical calendar retains `habit.color` so historical check-ins stay clearly legible while the muted header badge, warning banner, and disabled cells make read-only status unmistakable.

---

### 4.7 Validation, Legacy Fallback & Error Mapping

- **Zero New `DomainErrorCode`s Required:** `HabitIcon` and `HabitColor` are closed typed enums with valid defaults (`HabitIcon.general`, `HabitColor.pine`), so users cannot submit an invalid icon or color from the UI.
- **Legacy `v1` Storage Upgrade:** Existing `dh_v1_habits` records omitting `"icon"` or `"color"` decode seamlessly to `HabitIcon.general` and `HabitColor.pine` on load and write canonical `"icon"` + `"color"` strings on subsequent saves.
- **Corrupted / Tampered Storage Fail-Closed Alignment:** Per [`contract.md`](./contract.md), an explicit `null`, non-string, or unknown string value for `"icon"` or `"color"` throws `FormatException` and triggers the existing non-destructive `STORAGE_CORRUPTED` recovery view (`Retry loading` + confirmed `Reset local data`).

---

## 5. Exhaustive Screen State Matrix

Every screen affected by Habit Icons & Colors explicitly covers all five UX states:

| Screen / Component | 1. Initial / Loading | 2. Empty / First-Run | 3. Populated (Happy Path) | 4. Validation / Storage Error | 5. Offline / Degraded |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Create / Edit Habit Form (`/habits/new`, `/habits/:id/edit`)** | Edit mode hydrating: `AppSkeletonCard(lineCount: 4, showAvatar: true, semanticLabel: 'Loading habit form')`. Create mode renders immediately with zero spinner. | Create mode opens with Live Preview (`"Your habit"`, `General · Pine`), blank title/note, `General` icon selected, `Pine` color selected, `Every day`, reminder `Off`. | Live Preview updates synchronously on every keystroke, icon tap, or color tap; pickers disable cleanly (`onSelected: null`) while `isSubmitting == true`; saving persists and pops. | Inline field errors (`title`, `note`, `weekdays`, `reminder`) preserve the user's chosen `icon` and `color` without resetting them. Unknown `:habitId` renders `HABIT_NOT_FOUND` `AppEmptyStateCard`. `STORAGE_WRITE_FAILED` / `STORAGE_CAPACITY_EXCEEDED` shows `AppErrorBanner` while keeping form selections intact. | Strictly local-first: zero offline banners; icon & color selection and persistence work 100% identically offline. |
| **Today Checklist (`/`)** | Existing `AppSkeletonCard(showAvatar: true)` placeholders (already mirror icon badge + toggle anatomy). | First-run `"Start your daily rhythm"` and All-archived `"No active habits"` `AppEmptyStateCard`s unchanged. | Each scheduled & unscheduled card shows `HabitIconBadge`, habit-colored `HabitCheckInToggle`, and habit-colored `HabitMiniSevenDayDots`; drag & Move Up/Down reordering preserve each habit's icon/color. | `STORAGE_CORRUPTED` recovery view & `STORAGE_READ_FAILED` retryable `AppErrorBanner` unchanged; `STORAGE_WRITE_FAILED` preserves prior snapshot + `SnackBar`. | Strictly local-first: zero offline/local-only banners. |
| **History & Streaks (`/history`)** | Existing metric + calendar `AppSkeletonCard`s unchanged. | When 0 active habits exist: `"Your history starts today"` `AppEmptyStateCard` unchanged. | Filter chips show each habit's icon; `"All habits"` calendar uses theme `primary`; single-habit calendar & legend tint with `selectedHabit.color`; Day Summary rows show small `HabitIconBadge` + habit-colored toggle. | `STORAGE_CORRUPTED` / `STORAGE_READ_FAILED` recovery views; future dates remain disabled (`VALIDATION_FUTURE_DATE_NOT_ALLOWED`). | Strictly local-first: full multi-year calendar & appearance rendering works offline. |
| **Manage Habits (`/manage`)** | Existing 4 `AppSkeletonCard(lineCount: 2, showAvatar: true)` placeholders (upgraded to `showAvatar: true` to match leading `HabitIconBadge`). | `"No active habits yet"`, `"No archived habits"`, and `"No matching habits"` (search) `AppEmptyStateCard`s unchanged. | Active rows show `HabitIconBadge(medium)` + full color; archived rows show `HabitIconBadge(medium, muted: true)` + `"Archived"` `AppStatusBadge`. Reordering & search preserve appearance cleanly. | `STORAGE_CORRUPTED` / `STORAGE_READ_FAILED` recovery views; mutation failures show `SnackBar` with prior state intact. | Strictly local-first: zero offline banners. |
| **Habit Detail (`/habits/:habitId`)** | Existing overview + stats + calendar `AppSkeletonCard`s (`showAvatar: true` on overview skeleton). | Unknown `:habitId` renders `HABIT_NOT_FOUND` `AppEmptyStateCard` with `"Back to Today"` CTA. | Overview header displays large `HabitIconBadge` (`muted` when archived); 7-day strip, monthly calendar, and legend tint with `habit.color`; archived banner disables date edits. | `STORAGE_CORRUPTED` / `STORAGE_READ_FAILED` recovery views; failed toggle/archive shows `SnackBar`. | Strictly local-first: zero offline banners. |

---

## 6. Responsive Layout & Breakpoints

All screens honor the locked `AppAdaptiveScaffold` breakpoints (`< 600px`, `600px–839px`, `>= 840px`) and reflow cleanly down to **`320px` minimum viewport width at `200%` text scaling**:

- **Compact (`< 600px` — Mobile Portrait, including `320px` minimum width):**
  - **Habit Form (`HabitIconPicker` & `HabitColorPicker`):**
    - `HabitIconPicker` (`12` × `48x48dp` tiles, `spacing: 9.5dp`): wraps naturally into `5 + 5 + 2` (on `320px` with `16dp` side padding -> `288dp` inner width: `5*48 + 4*9.5 = 278dp <= 288dp`) or `6 × 2` on `390px+` phones (`6*48 + 5*9.5 = 335.5dp`).
    - `HabitColorPicker` (`10` × `48x48dp` swatches, `spacing: 7dp`): fits cleanly as a symmetric **`5 × 2` grid** even at `320px` width (`5*48 + 4*7 = 268dp <= 288dp`)!
    - Live Preview card uses `Expanded` text column beside the `48x48dp` badge; hides the trailing decorative check circle if available width `< 280px` or `scaledFont >= 24` so the live title never squeezes or overflows.
  - **Today / Manage / History / Detail Cards:** `HabitIconBadge` scales down from `40dp` to `32dp` on narrow compact viewports (`< 360px`) when `scaledFont >= 24` (`>= ~170%`–`200%` scale) so habit titles retain maximum wrapping width.
- **Medium (`600px – 839px` — Tablet / Foldable):**
  - `NavigationRail` shell preserved.
  - **Habit Form:** Centered `maxWidth: 600dp` scroll column; `HabitIconPicker` flows cleanly in `6 × 2` (`12` icons) and `HabitColorPicker` in a single `10 × 1` row (`10*48 + 9*7 = 543dp <= 568dp`) or `5 × 2` wrap.
  - **Today / Manage / Detail / History:** Centered `maxWidth: 680dp–720dp` containers; `HabitIconBadge` uses full `medium` (`40dp`) / `large` (`48dp`) sizes.
- **Expanded (`>= 840px` — Desktop / Wide Web):**
  - Persistent `NavigationRail` (`extended: width >= 1024px`).
  - **Habit Form:** Centered `maxWidth: 640dp` inside a padded `AppCard`; `HabitIconPicker` (`6 × 2`) and `HabitColorPicker` (`10 × 1`) sit spaciously beneath `Note` with generous breathing room.
  - **History & Habit Detail:** Existing 2-pane master-detail split (`calendarPane` + `daySummaryPane`; `overviewColumn` + `calendarColumn`) preserved with full icon & color integration in both panes.

---

## 7. Design Tokens, Theme Parity (Light & Dark) & Motion

- **Theme Parity:** Every `HabitColor` defines dedicated, hand-tuned Light and Dark `HabitColorTokens` (`accent`, `onAccent`, `container`, `onContainer`) in `apps/mobile/lib/ui/core/themes/habit_color_palette.dart`, automatically switching when the OS or workbench toggles `Brightness.light` / `Brightness.dark`.
- **Corner Geometry & Borders:**
  - `HabitIconBadge` uses `tokens.radiusSm` (`8px` for `small`/`medium`) and `tokens.radiusMd` (`14px` for `large`)—visually distinct from the circular `HabitCheckInToggle` and circular `HabitColorPicker` swatches.
  - `HabitIconPicker` tiles use `tokens.radiusMd` (`14px`) with `1px` `scheme.outline` resting borders (`>= 3:1` WCAG 1.4.11) and `2px` `activeColorTokens.accent` selected borders.
  - `HabitColorPicker` swatches use circular geometry (`CircleBorder`) with `2px` `scheme.onSurface` selected outer rings.
- **Typography & Hierarchy:**
  - Picker section headers use `titleSmall` for the section name (`"Icon"`, `"Color"`) and `bodyMedium` (`onSurfaceVariant`) for the live selection readout (`"· Diet"`, `"· Terracotta"`).
  - Live Preview title uses `titleMedium`; subtitle uses `bodySmall` (`onSurfaceVariant`).
- **Motion & Reduced Motion:**
  - Transitions on `HabitIconBadge`, `HabitIconPicker` tile selection, `HabitColorPicker` ring/checkmark reveal, and `HabitCheckInToggle` color fill use `tokens.motionFast` (`160ms`) and `tokens.motionCurve` (`Curves.easeInOutCubic`).
  - **Mandatory Reduced-Motion Compliance:** Every `AnimatedContainer` / `AnimatedSwitcher` checks `MediaQuery.disableAnimationsOf(context)` and snaps with `Duration.zero` when system reduced motion is enabled.

---

## 8. Accessibility Checklist (WCAG 2.1 Level AA)

- **Semantics & Landmarks:**
  - `HabitIconPicker` group: `Semantics(container: true, label: 'Choose habit icon')`; each tile: `Semantics(container: true, button: true, selected: isSelected, enabled: enabled, label: '${icon.label} icon')` wrapping `InkWell` with `ExcludeSemantics` strictly inside `InkWell.child`.
  - `HabitColorPicker` group: `Semantics(container: true, label: 'Choose habit color')`; each swatch: `Semantics(container: true, button: true, selected: isSelected, enabled: enabled, label: '${color.label} color')` wrapping `InkWell` with `ExcludeSemantics` strictly inside `InkWell.child`.
  - `_HabitAppearancePreviewCard`: single `Semantics(container: true, label: 'Preview: $displayTitle, ${icon.label} icon, ${color.label} color')` with `ExcludeSemantics` inside so screen readers announce one clean preview block.
  - `HabitIconBadge`: wrapped in `ExcludeSemantics` inside habit cards/rows/headers so assistive tech never reads decorative icon noise on top of structured card labels.
  - `Manage` archived cards include `"archived"` in both the visible `AppStatusBadge(label: 'Archived')` and card semantic label (`'View archived habit ...'`).
- **Keyboard & Focus Order (Create/Edit Habit Form):**
  - Deterministic top-to-bottom Tab sequence: AppBar Cancel (`Icons.close`) -> `Habit name` (`autofocus` on Create) -> `Note (optional)` -> `HabitIconPicker` (12 focusable tiles in reading order, Enter/Space selects) -> `HabitColorPicker` (10 focusable swatches in reading order, Enter/Space selects) -> `Schedule` chips -> `Daily reminder` switch & time button -> `Save` / `Cancel` footer buttons.
  - Focus highlights remain clearly visible on all 12 icon tiles and 10 color swatches via Material `InkWell` focus overlay + rounded/circular `borderRadius` / `customBorder`.
- **Touch Target Minimums:**
  - Every `HabitIconPicker` tile enforces `constraints: BoxConstraints(minWidth: 48, minHeight: 48)`.
  - Every `HabitColorPicker` swatch enforces `SizedBox(width: 48, height: 48)` hit area around the centered `34dp` / `42dp` visual swatch.
  - `HabitCheckInToggle` preserves its `48x48dp` circular hit target.
- **Contrast & Non-Color Cues:**
  - All 10 colors mechanically tested in `test/ui/core/themes/habit_color_palette_test.dart` for `>= 4.5:1` (`onAccent`/`accent`, `onContainer`/`container`) and `>= 3.0:1` (`accent` vs `surface`, `surfaceContainerLow`, `surfaceContainer`, and `container`) in BOTH Light and Dark modes (actual minimums: `6.43:1` text, `5.08:1` non-text).
  - Color selection NEVER relies on hue alone: combines inner checkmark (`Icons.check`), `2px` `scheme.onSurface` outer ring, `"Color · <Name>"` visible text header, `Tooltip`, and `Semantics(selected: true)`.
  - Calendar `selectedDate` ring uses `2px` `scheme.onSurface` (`>= 14.07:1` Light / `>= 14.18:1` Dark) so selection never blends into any habit color.
  - Archived habits never use reduced `Opacity` widgets; they pair neutral AA `surfaceContainerHigh`/`onSurfaceVariant` badges with explicit `"Archived"` text and icon.
- **Text Scaling Reflow (`200%` at `320px` Width):**
  - Picker headers (`"Icon · <Label>"`, `"Color · <Name>"`) use `Wrap` so long scaled labels wrap cleanly onto a second line.
  - Icon and color pickers use `Wrap` of fixed `48x48dp` visual controls with zero unclipped text inside tiles, guaranteeing zero `RenderFlex` overflow at `200%` text scaling on `320px` viewports.
  - All updated screens (`HabitFormScreen`, `TodayScreen`, `HistoryScreen`, `ManageScreen`, `HabitDetailScreen`) must pass the existing `screen_matrix_harness` across `320px`–`1280px` × `1.0x`/`2.0x` text scale × Light/Dark modes with zero overflow exceptions.

---

## 9. Resolved Design Decisions

- All icon categories (12), color swatches (10, Nordic Calm-harmonized & WCAG 2.1 AA verified), inline picker ergonomics, cross-screen tinting boundaries, archived neutral styling, and zero-loss `v1` defaults are aligned with [`contract.md`](./contract.md).
