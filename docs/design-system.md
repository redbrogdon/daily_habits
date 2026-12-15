# Design System & Component Catalog — Daily Habits

- **Status:** `Locked (Approved via /dev/design-system Workbench)`
- **Selected Direction:** `Nordic Calm` (cool mist surfaces, muted pine and Nordic slate accents, airy 9.5px spacing rhythm, gentle tonal elevation, equal Light & Dark parity)
- **Client Path:** `apps/mobile/`
- **Dev Workbench Route:** `/dev/design-system` *(debug builds only, guarded by `if (kDebugMode)`)*

> **Guidelines for Contributors:** Every screen in `apps/mobile/` should consume semantic tokens from the theme layer (`Theme.of(context).colorScheme`, `Theme.of(context).textTheme`, `AppDesignTokens.of(context)`, `AppSemanticColors.of(context)`) and compose UI from the shared component catalog below. Avoid hardcoding raw hex colors, arbitrary border radii, or duplicating primitive buttons/inputs/cards inside feature directories. When a genuinely reusable new primitive is needed, add it to `lib/ui/core/ui/` and register it in `/dev/design-system` and this file.

---

## 1. Visual Identity & Structural Axes

- **Aesthetic Summary:** Calm Scandinavian utility — cool mist daylight canvas and deep fjord-slate night surfaces paired with muted pine primary actions, crisp WCAG 2.1 AA contrast, generous `48x48dp` touch targets for quick morning/evening check-ins, and zero visual clutter.
- **Corner Geometry:** Small `8px` | Medium `14px` | Large `20px` | Buttons `14px` | Pill `999px`
- **Depth & Borders:** `0px` card borders with subtle `1dp` tonal elevation (`surfaceContainerLow` / `surfaceContainer` steps); interactive inputs and controls always use `1px` `ColorScheme.outline` resting borders to satisfy WCAG 1.4.11 (`>= 3:1`).
- **Spacing & Density:** Base unit `9.5px` (`airy` ~1.19x rhythm)
- **Motion:** Fast `160ms` | Standard `240ms` | Curve `Curves.easeInOutCubic` (honors system reduced-motion)

---

## 2. Semantic Color Tokens (WCAG 2.1 AA Verified)

All foreground/background pairs are mechanically verified in `test/ui/core/themes/theme_presets_test.dart` (`>= 4.5:1` for text & CTA roles; `>= 3.0:1` for `outline` non-text UI boundaries).

| Semantic Role | Light Mode | Dark Mode | Usage |
| :--- | :--- | :--- | :--- |
| `surface` | `#F2F6F8` | `#11191E` | Primary page canvas |
| `surfaceContainerLowest` | `#FFFFFF` | `#0C1216` | Filled text inputs and highest-contrast inset panels |
| `surfaceContainerLow` | `#EAF0F3` | `#182229` | Primary cards (`AppCard`) |
| `surfaceContainer` | `#E1E9EE` | `#202B33` | Secondary containers, filter bars, skeletons |
| `surfaceContainerHigh` | `#D7E1E7` | `#293640` | Elevated chips and nested highlights |
| `onSurface` (Primary Text) | `#172229` | `#EBF1F5` | Headings and primary body copy (`>= 4.5:1`) |
| `onSurfaceVariant` (Muted) | `#465560` | `#B3C2CC` | Supporting metadata, reminder timestamps, subtitles (`>= 4.5:1`) |
| `primary` / `onPrimary` | `#2A5D52` / `#FFFFFF` | `#9CD4C5` / `#0B2B24` | Primary CTAs, active check-ins, selected states |
| `primaryContainer` / `onPrimaryContainer` | `#D3E8E2` / `#10342C` | `#1D463D` / `#D8F3EB` | Tonal highlights, progress tracks, active badges |
| `secondary` / `onSecondary` | `#435B6B` / `#FFFFFF` | `#B4CCD9` / `#132632` | Secondary actions, streak indicators |
| `secondaryContainer` / `onSecondaryContainer` | `#D9E6EF` / `#1B2F3B` | `#29404F` / `#DCEBF5` | Tonal chips, secondary buttons, navigation indicators |
| `outline` | `#5F707B` | `#8396A3` | Resting input borders, checkbox/control outlines (`>= 3:1`) |
| `outlineVariant` | `#B5C4CE` | `#3B4A54` | Decorative hairline dividers only |
| `error` / `onError` | `#A8242C` / `#FFFFFF` | `#FFA8AF` / `#4C0A11` | Validation errors, destructive buttons |
| `errorContainer` / `onErrorContainer` | `#FCDDE0` / `#5D0E14` | `#6B161E` / `#FFE5E8` | Error banners and destructive alert surfaces |
| `successContainer` / `onSuccessContainer` (`AppSemanticColors`) | `#D2ECE3` / `#123F32` | `#183D32` / `#ABE8D3` | Completed habit status badges & streak celebrations |
| `warningContainer` / `onWarningContainer` (`AppSemanticColors`) | `#F4E9CA` / `#4F3804` | `#423410` / `#F2D897` | Reminder / offline / attention banners |

---

## 3. Typography Hierarchy

Uses platform-native system humanist sans-serif (`SF Pro` on iOS/macOS, `Roboto` on Android) with Nordic Calm weight and tracking overrides applied in `DesignThemePreset.buildThemeData`:

| Role | Family | Size / Line Height | Weight / Tracking | Usage |
| :--- | :--- | :--- | :--- | :--- |
| `display` / `headline` | Platform System Sans | Material 3 (`headlineMedium` `28sp`, `headlineSmall` `24sp`) | `w600` / `-0.1` | Screen titles, daily progress summaries, empty-state headers |
| `titleLarge` / `titleMedium` | Platform System Sans | Material 3 (`22sp` / `16sp`) | `w600` / `-0.05` (large) | Card headers, modal titles, habit names |
| `bodyLarge` / `bodyMedium` | Platform System Sans | Material 3 (`16sp` / `14sp`) | `w400` / `0` | Primary reading copy, habit notes, form inputs |
| `labelLarge` / `labelMedium` | Platform System Sans | Material 3 (`14sp` / `12sp`) | `w500`–`w600` | Buttons, status badges, streak counts, reminder times |

---

## 4. Reusable Component Catalog Inventory

Screens should import and compose these shared components rather than recreating ad-hoc equivalents:

| Category | Component / Widget | Path | Supported Variants & States |
| :--- | :--- | :--- | :--- |
| **Theme & Tokens** | `AppTheme`, `AppDesignTokens`, `AppSemanticColors`, `DesignThemePreset`, `wcagContrastRatio`, `HabitColorTokens`, `HabitColorPalette`, `HabitIconPresentation`, `HabitColorPresentation` | `apps/mobile/lib/ui/core/themes/app_theme.dart`, `design_tokens.dart`, `theme_presets.dart`, `habit_color_palette.dart`, `habit_appearance_tokens.dart` | Locked `Nordic Calm` default (Light/Dark), radii, spacing, motion, semantic status tones, 10 WCAG 2.1 AA Light/Dark habit color palettes (`pine`–`slate`), 12 rounded Material habit icon mappings (`general`–`home`), 10 dev-only workbench presets |
| **Habit Appearance** | `HabitIconBadge` (`HabitIconBadgeSize`), `HabitIconPicker`, `HabitColorPicker` | `apps/mobile/lib/ui/core/ui/app_habit_appearance.dart` | `small`/`medium`/`large` rounded-square badges, non-opacity `muted: true` archived treatment, 12-icon & 10-color inline pickers with `48x48dp` targets, non-color selection rings/checkmarks, reduced-motion, and WCAG 2.1 AA semantics |
| **Buttons** | `AppButton` (`AppButtonVariant`), `AppIconButton` | `apps/mobile/lib/ui/core/ui/app_buttons.dart` | `primary`, `secondary`, `outline`, `ghost`, `destructive`, `isLoading`, `disabled`, `48x48dp` min targets |
| **Inputs** | `AppTextField`, `AppSearchBar`, `AppChoiceChips` (`AppChoiceOption<T>`) | `apps/mobile/lib/ui/core/ui/app_inputs.dart` | Label, helper text, inline error, prefix/suffix, `maxLength`, `textCapitalization`, `onFieldSubmitted`, `autofocus`, `focusNode`, clear action, `scheme.outline` borders, accessible filter chips |
| **Cards & Surfaces** | `AppCard`, `AppStatusBadge` (`AppStatusTone`), `AppKeyValueRow` | `apps/mobile/lib/ui/core/ui/app_surfaces.dart` | Static or interactive tappable card (proper `Semantics` outside `InkWell`, `ExcludeSemantics` inside), `success`/`warning`/`error`/`neutral` badges, 200%-text reflow rows |
| **Feedback & Modals** | `AppSkeletonCard`, `AppEmptyStateCard`, `AppErrorBanner`, `AppOfflineBanner`, `showAppSnackBar`, `showAppConfirmDialog`, `showAppModalSheet`, `popOwnModalRoute` | `apps/mobile/lib/ui/core/ui/app_feedback_states.dart` | Loading skeleton, empty CTA card, retryable error banner, offline banner, auto-dismissing `persist: false` (`4s`) SnackBar helper, route-scoped modal open/pop guards (`callerRoute.isCurrent` & `!route.isFirst`) |
| **Navigation Shell** | `AppAdaptiveScaffold`, `AppAdaptiveNavigationPreview` (`AppNavigationDestination`) | `apps/mobile/lib/ui/core/ui/app_navigation_shell.dart` | Full-screen & preview responsive switch between `<600px` `NavigationBar`, `600–1023px` labeled `NavigationRail`, and `>=1024px` extended `NavigationRail` with rail leading actions and `outlineVariant` hairline dividers |
| **Dev Workbench** | `DesignSystemWorkbenchScreen`, `LauncherIconConceptsGrid` | `apps/mobile/lib/ui/core/workbench/design_system_workbench_screen.dart`, `launcher_icon_concepts.dart` | Debug-only (`/dev/design-system`), 10 themes, 10 vector icon concepts, interactive Habit Appearance catalog showcase, state/scale/viewport/platform inspector |

---

## 5. App Launcher Icon

- **Selected Concept:** `Sunrise Check Ring — Flat Pine` (Candidate 1: minimalist Scandinavian muted pine backdrop with crisp white open momentum arc, centered checkmark, and soft layered sage rings inside the inner 60% safe zone)
- **Adaptive / Maskable Backdrop:** `#2A5D52` *(auto-sampled uniform flat pine edge-to-edge canvas; synced to `web/manifest.json` `background_color` and `theme_color`)*
- **Exported Platform Targets (43 launcher icon files + Android monochrome notification icon):**
  - **Android:** `apps/mobile/android/app/src/main/res/mipmap-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi}/ic_launcher.png`, `ic_launcher_foreground.png`, `ic_launcher_background.png`, `mipmap-anydpi-v26/ic_launcher.xml`, and `drawable/ic_stat_daily_habits.xml` (24×24dp monochrome status-bar icon)
  - **iOS:** 15 opaque RGB PNGs in `apps/mobile/ios/Runner/Assets.xcassets/AppIcon.appiconset/`
  - **macOS:** 7 HIG squircle PNGs in `apps/mobile/macos/Runner/Assets.xcassets/AppIcon.appiconset/`
  - **Web:** `apps/mobile/web/favicon.png`, `apps/mobile/web/icons/Icon-{192,512}.png`, and `apps/mobile/web/icons/Icon-maskable-{192,512}.png`
