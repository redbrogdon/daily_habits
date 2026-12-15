# System & API Contract: `Habit Icons & Colors`

- **Feature Slug:** `habit-icons-colors`
- **Status:** `Implemented (Merged to main)`
- **Impacted Components:** `apps/mobile/` *(strictly single-app local-only topology; zero new top-level workspace packages, services, agents, or Firebase directories)*
- **Companion UX Spec:** [`ux.md`](./ux.md)
- **Companion Schema:** `N/A` *(strictly local-only Flutter client; all domain models live inside `apps/mobile/lib/domain/models/`)*
- **Baseline MVP Contract:** [`docs/specs/daily-habits-mvp/contract.md`](../daily-habits-mvp/contract.md)

---

## 1. Architecture & Boundary Decision Record (ADR)

### 1.1 Compute & Persistence Split
- **Local-Only On-Device Persistence (`apps/mobile/`):**
  - Reaffirms strictly **Local-Only On-Device** persistence via `LocalStorageService` (`SharedPreferencesAsync` + versioned `StorageEnvelope` JSON documents) inside `apps/mobile/`.
  - Habit appearance (`icon` and `color`) is stored directly on each `Habit` record inside the existing `dh_v1_habits` catalog key, remaining on **`schemaVersion: 1` (`kHabitSchemaVersion = 1`)** for zero-loss, zero-migration-dialog in-place upgrades on existing devices.
  - **Zero New Third-Party Dependencies:** Uses Flutter's built-in Material rounded icons (`Icons.*_rounded` via `package:material_ui/material_ui.dart`) and hand-tuned, WCAG 2.1 AA-verified `Color` tokens in the theme layer. No icon-pack plugins, color-picker packages, or codegen packages are added to `apps/mobile/pubspec.yaml`.
  - **Future Migration Path:** Persisting stable semantic string keys (`'diet'`, `'pine'`, etc.) rather than Flutter icon codepoints or raw ARGB hex integers keeps `dh_v1_habits` platform-agnostic and forward-compatible with future JSON export/import or cloud sync backends.
- **Firebase Client Essentials:** `N/A` *(zero Firebase Auth, App Check, Firestore, Storage, Hosting, or Firebase AI Logic)*.
- **Serverless Backend (`services/<name>/`):** `N/A` *(zero Cloud Run services or server compute)*.
- **AI Agent (`agents/<name>/`):** `N/A` *(zero Google ADK agents)*.

### 1.2 Clean MVVM Layer Separation
Daily Habits strictly separates pure domain representation from Flutter UI presentation:

```text
apps/mobile/lib/
├── domain/
│   └── models/
│       ├── habit_appearance.dart           # NEW: Pure Dart HabitIcon (12) & HabitColor (10) enums (ZERO Flutter/material_ui imports)
│       └── habit.dart                      # UPDATED: Adds icon & color fields to Habit and HabitDraft + strict v1 JSON handling
├── data/
│   └── repositories/
│       ├── habit_repository.dart           # SIGNATURE UNCHANGED (doc comment updated for icon & color)
│       ├── local_habit_repository.dart     # UPDATED: Persists draft.icon & draft.color on createHabit / updateHabit
│       └── fake_habit_repository.dart      # UPDATED: Mirrors LocalHabitRepository icon & color create/update behavior
└── ui/
    ├── core/
    │   ├── themes/
    │   │   ├── habit_color_palette.dart    # NEW: HabitColorTokens, HabitColorPalette (Light/Dark WCAG AA), habitColorTokensFor()
    │   │   └── habit_appearance_tokens.dart # NEW: HabitIconPresentation (iconData, label) & HabitColorPresentation (label, tokensFor)
    │   ├── ui/
    │   │   └── app_habit_appearance.dart   # NEW: HabitIconBadge, HabitIconBadgeSize, HabitIconPicker, HabitColorPicker
    │   └── workbench/
    │       └── design_system_workbench_screen.dart # UPDATED: Registers Habit Appearance catalog section
    ├── shared/
    │   ├── habit_checkin_toggle.dart       # UPDATED: Optional accentTokens for habit-colored checked state
    │   └── habit_calendar_widgets.dart     # UPDATED: Optional habit tinting + 2px scheme.onSurface selectedDate ring
    ├── habit_detail/
    │   ├── view_models/habit_form_view_model.dart # UPDATED: icon, color, setIcon, setColor, isDirty, hydration, draft build
    │   └── widgets/{habit_form_screen.dart, habit_detail_screen.dart} # UPDATED
    ├── today/widgets/today_screen.dart     # UPDATED: HabitIconBadge + habit-colored toggle & 7-day dots
    ├── history/widgets/history_screen.dart # UPDATED: Filter chip icons, single-habit calendar tint, day summary badge/toggle
    └── manage/widgets/manage_screen.dart   # UPDATED: Active & muted Archived HabitIconBadge + Archived badge
```

- **Strict Domain Purity Rule:** `apps/mobile/lib/domain/models/habit_appearance.dart` and `apps/mobile/lib/domain/models/habit.dart` MUST NOT import `dart:ui`, `package:flutter/*`, or `package:material_ui/*`. All `IconData`, `Color`, `Brightness`, and `BuildContext` mappings live exclusively under `apps/mobile/lib/ui/core/themes/`.
- **Zero-Raw-Hex Feature Rule:** Feature screens (`ui/today/`, `ui/history/`, `ui/manage/`, `ui/habit_detail/`) and shared widgets (`ui/shared/`) MUST NEVER hardcode hex colors. They resolve `HabitColorTokens` strictly through `habitColorTokensFor(context, habit.color)` or `HabitColorPalette.resolve(color, brightness)`.

### 1.3 Local Development, Background Isolate & Upgrade Strategy
- **Local Runs:** Identical to MVP (`flutter run --dart-define-from-file=config/dev.json` on iOS, Android, macOS, and Web; zero `dart:io` imports anywhere in `lib/`).
- **Physical Android In-Place Upgrades:** Continue using `flutter build apk --release --dart-define-from-file=config/dev.json` + `adb -s <device-id> install -r ...` so existing `SharedPreferences` `dh_v1_habits` payloads are preserved and upgraded lazily on first save.
- **Background Notification Isolate Compatibility (`flutter_local_notification_service.dart`):**
  - When a user taps `"Mark done"` on a delivered OS reminder notification without opening the app, `handleBackgroundNotificationResponse` instantiates a fresh `LocalHabitRepository(storage: SharedPreferencesLocalStorageService())` and calls `repository.load()`.
  - Because `dh_v1_habits` remains on `schemaVersion: 1` and `Habit.fromJson` seamlessly defaults omitted `"icon"` / `"color"` keys to `HabitIcon.general` / `HabitColor.pine`, background `"Mark done"` actions succeed identically whether `dh_v1_habits` contains pre-upgrade MVP records (10 keys), upgraded records (12 keys), or a mix of both—without needing any foreground migration pass or UI/Flutter icon dependencies in the decode path.
  - Because `HabitIcon` and `HabitColor` live in pure Dart with zero `IconData`/`Color` imports, the background isolate decode path pulls in zero extra UI runtime overhead.

---

## 2. Authentication, Authorization & Trust Boundary

- **Required Client Headers (HTTP / SSE):** `N/A` *(strictly local-only; zero network transport)*.
- **Identity & Tenant Scoping:** `N/A` *(single-device personal app)*.
- **On-Device Trust Boundary (Untrusted Persistence Hardening):**
  - All bytes decoded from `dh_v1_habits` remain treated as **untrusted external input**, protected by `LocalStorageService`'s pre-`jsonDecode` `512 KiB` UTF-8 byte cap and `assertAllowedJsonKeys` prototype-pollution guard (`__proto__`, `constructor`, `prototype`).
  - **Fail-Closed Appearance Validation on Read:**
    - **Omitted Key (Legacy `v1` Upgrade):** If `'icon'` is absent from a `Habit` JSON object (`!json.containsKey('icon')`), default to `HabitIcon.defaultValue` (`HabitIcon.general`). If `'color'` is absent (`!json.containsKey('color')`), default to `HabitColor.defaultValue` (`HabitColor.pine`).
    - **Present Key with Invalid Type, Explicit `null`, or Unknown Value:** If `'icon'` or `'color'` IS present in `json` and its value is `null`, a non-`String` (`int`, `bool`, `List`, `Map`), an empty string, has leading/trailing whitespace, wrong casing (e.g., `'Pine'`), or an unrecognized identifier (e.g., `'rainbow'`, `'icon_999'`), `Habit.fromJson` MUST throw `FormatException`.
    - **Non-Destructive Quarantine:** Throwing `FormatException` causes `LocalHabitRepository._decodeHabitsEnvelope` to return `null`, isolating `dh_v1_habits` into `StorageHealthCorrupted` (`DomainErrorCode.storageCorrupted`) without overwriting stored bytes—preserving the existing fail-closed corruption recovery protocol (`Retry loading` or user-confirmed `Reset local data` with forensic quarantine backup).
  - **Why Reject Unknown Enum Strings Instead of Silently Falling Back?** Accepting arbitrary untrusted strings silently would mask tampered or future-incompatible payloads and risk silently clobbering a user's customized icons/colors on the next write.

---

## 3A. Cloud Firestore & Storage Schema (For `firebase-rules-specialist`)

`N/A` — Strictly local-only on-device persistence (see **Section 3B**). No `firebase/` rules or indexes are created.

---

## 3B. On-Device Local Persistence Schema (`dh_v1_habits` Amendment)

### 3B.1 Key Partitioning & Updated Capacity Budget
All storage keys (`dh_v1_habits`, `dh_v1_completions_YYYY_MM`, `dh_v1_settings`, `dh_corrupt_backup_*`) and `kHabitSchemaVersion = 1` remain **unchanged**. Only the per-habit JSON object inside `dh_v1_habits` adds two bounded canonical enum fields (`"icon"` and `"color"`):

| Storage Key | Schema Version | Per-Habit Incremental Size | Worst-Case Payload Math (`200` Habits) | Safety Cap |
| :--- | :--- | :--- | :--- | :--- |
| `dh_v1_habits` | `1` *(unchanged)* | `<= 41` B (`"icon":"mindfulness","color":"terracotta"`) | `200` habits × ~`465` B (max 80-char title + 240-char note + schedule + reminder + icon + color) ≈ **`93 KiB`** | `512 KiB` (~**`5.5x` headroom**) |
| `dh_v1_completions_YYYY_MM` | `1` *(unchanged)* | `0` B *(stores only `habitId`s)* | ~`149 KiB` per month | `512 KiB` (~`3.4x` headroom) |
| `dh_v1_settings` | `1` *(unchanged)* | `0` B | `< 512 B` | `512 KiB` |

### 3B.2 Updated `dh_v1_habits` JSON Shape
```json
{
  "schemaVersion": 1,
  "updatedAtIso": "2026-12-04T18:15:00.000Z",
  "payload": {
    "habits": [
      {
        "id": "hab_m4k2p8q1_a7f3c9b2",
        "title": "Eat a healthy breakfast",
        "note": "Oatmeal, fruit, and water before coffee.",
        "icon": "diet",
        "color": "olive",
        "schedule": {
          "frequency": "daily",
          "weekdays": []
        },
        "reminder": {
          "hour": 8,
          "minute": 0
        },
        "sortOrder": 0,
        "isArchived": false,
        "createdAtIso": "2026-11-01T13:00:00.000Z",
        "updatedAtIso": "2026-12-04T18:15:00.000Z",
        "archivedAtIso": null
      }
    ]
  }
}
```

### 3B.3 Added Field Validation Matrix (`habits[]` inside `dh_v1_habits`)
All 10 existing fields (`id`, `title`, `note`, `schedule`, `reminder`, `sortOrder`, `isArchived`, `createdAtIso`, `updatedAtIso`, `archivedAtIso`) plus optional legacy-read-only `timeOfDay` preserve their exact MVP validation rules verbatim. The two new canonical fields are:

| Field | JSON Type | Required on Read? | Always Written by `toJson()`? | Mutable on Update? | Validation & Bounds | On Violation (Read) |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `habits[].icon` | `string` | **No** *(absent -> `HabitIcon.general`)* | **Yes** | Yes | Exact match in `HabitIcon.values.map((e) => e.storageKey)` (`12` lowercase snake/alpha keys, max `11` chars). Explicit `null`, non-`string`, or unknown key rejected. | `FormatException` -> `STORAGE_CORRUPTED` |
| `habits[].color` | `string` | **No** *(absent -> `HabitColor.pine`)* | **Yes** | Yes | Exact match in `HabitColor.values.map((e) => e.storageKey)` (`10` lowercase keys, max `10` chars). Explicit `null`, non-`string`, or unknown key rejected. | `FormatException` -> `STORAGE_CORRUPTED` |

- **`_habitAllowedKeys` (12 Canonical Keys):** `{'id', 'title', 'note', 'icon', 'color', 'schedule', 'reminder', 'sortOrder', 'isArchived', 'createdAtIso', 'updatedAtIso', 'archivedAtIso'}`.
- **`_habitLegacyOptionalKeys` (1 Read-Only Legacy Key):** `{'timeOfDay'}` *(preserved verbatim from MVP; still omitted by `toJson()`)*.
- **Prototype-Pollution Protection:** `assertAllowedJsonKeys(json, _habitAllowedKeys, optionalKeys: _habitLegacyOptionalKeys, objectName: 'Habit')` remains the first check in `Habit.fromJson`.

---

## 4. HTTP / Streaming API Contract (`services/<name>/`)

`N/A` — Strictly local-only Flutter client; zero HTTP/SSE endpoints.

---

## 5. ADK Agent Contract (`agents/<name>/`)

`N/A` — No AI agent in scope.

---

## 6. Dart 3.14 Domain Models, Theme Tokens, Repository & ViewModel Contracts

All new and updated public classes MUST use Dart 3.14 immutable `final class` / `final class const` primary constructors (with `///` docs on every public declaring parameter and documented `this;` constructor body), exhaustive `switch` expressions, explicit public types, value equality (`==`/`hashCode`), and zero code generation.

### 6.1 Pure Dart Appearance Enums (`apps/mobile/lib/domain/models/habit_appearance.dart`)

> **Import Constraint:** Zero `dart:ui`, `package:flutter/*`, or `package:material_ui/*` imports permitted in this file.

```dart
/// Curated semantic icon identifier persisted on a [Habit].
///
/// Visual Material `IconData` glyphs and localized display labels are mapped in
/// `lib/ui/core/themes/habit_appearance_tokens.dart` so the domain layer stays
/// strictly pure Dart.
enum HabitIcon {
  /// Neutral default icon used for general habits and legacy v1 records.
  general(storageKey: 'general'),

  /// Meals, healthy breakfast, cooking, and nutrition habits.
  diet(storageKey: 'diet'),

  /// Water, tea, and daily hydration habits.
  hydration(storageKey: 'hydration'),

  /// Strength training, stretching, and structured workouts.
  exercise(storageKey: 'exercise'),

  /// Daily walk, step count, running, and outdoor movement.
  walk(storageKey: 'walk'),

  /// Prescriptions, vitamins, and supplements.
  medication(storageKey: 'medication'),

  /// Bedtime routines, wind-down, and sleep hygiene.
  sleep(storageKey: 'sleep'),

  /// Meditation, breathwork, journaling, and quiet reflection.
  mindfulness(storageKey: 'mindfulness'),

  /// Books, study, and daily learning.
  reading(storageKey: 'reading'),

  /// Bills, forms, inbox cleanup, and administrative paperwork.
  paperwork(storageKey: 'paperwork'),

  /// Budgeting, saving, and expense check-ins.
  finance(storageKey: 'finance'),

  /// Tidying, dishes, plant care, and household chores.
  home(storageKey: 'home');

  /// Creates a [HabitIcon] with its canonical persisted [storageKey].
  const HabitIcon({required this.storageKey});

  /// Canonical default icon for new habits and legacy v1 records missing `icon`.
  static const HabitIcon defaultValue = HabitIcon.general;

  /// Stable lowercase string persisted in `dh_v1_habits`.
  final String storageKey;

  /// Parses [value] into a [HabitIcon], or returns `null` if unrecognized.
  static HabitIcon? tryFromStorageKey(String value) {
    for (final HabitIcon icon in HabitIcon.values) {
      if (icon.storageKey == value) {
        return icon;
      }
    }
    return null;
  }

  /// Strictly parses [value] into a [HabitIcon], throwing [FormatException]
  /// when [value] does not match any canonical [storageKey].
  static HabitIcon fromStorageKey(String value) {
    final HabitIcon? parsed = tryFromStorageKey(value);
    if (parsed == null) {
      throw FormatException('Unknown HabitIcon storageKey: "$value".');
    }
    return parsed;
  }
}

/// Curated semantic color identifier persisted on a [Habit].
///
/// Light and Dark WCAG 2.1 AA [Color] tokens are resolved in
/// `lib/ui/core/themes/habit_color_palette.dart` so persisted records remain
/// theme-adaptive and domain code remains pure Dart.
enum HabitColor {
  /// Default muted pine matching Nordic Calm's primary accent.
  pine(storageKey: 'pine'),

  /// Cool glacial sea-teal.
  teal(storageKey: 'teal'),

  /// Crisp fjord ocean blue.
  ocean(storageKey: 'ocean'),

  /// Deep dusk blue-violet.
  indigo(storageKey: 'indigo'),

  /// Nordic heather plum.
  plum(storageKey: 'plum'),

  /// Muted berry rose.
  rose(storageKey: 'rose'),

  /// Warm Nordic clay terracotta.
  terracotta(storageKey: 'terracotta'),

  /// Warm honey ochre amber.
  amber(storageKey: 'amber'),

  /// Botanical moss olive green.
  olive(storageKey: 'olive'),

  /// Calm Nordic slate matching Nordic Calm's secondary accent.
  slate(storageKey: 'slate');

  /// Creates a [HabitColor] with its canonical persisted [storageKey].
  const HabitColor({required this.storageKey});

  /// Canonical default color for new habits and legacy v1 records missing `color`.
  static const HabitColor defaultValue = HabitColor.pine;

  /// Stable lowercase string persisted in `dh_v1_habits`.
  final String storageKey;

  /// Parses [value] into a [HabitColor], or returns `null` if unrecognized.
  static HabitColor? tryFromStorageKey(String value) {
    for (final HabitColor color in HabitColor.values) {
      if (color.storageKey == value) {
        return color;
      }
    }
    return null;
  }

  /// Strictly parses [value] into a [HabitColor], throwing [FormatException]
  /// when [value] does not match any canonical [storageKey].
  static HabitColor fromStorageKey(String value) {
    final HabitColor? parsed = tryFromStorageKey(value);
    if (parsed == null) {
      throw FormatException('Unknown HabitColor storageKey: "$value".');
    }
    return parsed;
  }
}
```

### 6.2 Updated `Habit` & `HabitDraft` Contracts (`apps/mobile/lib/domain/models/habit.dart`)

- **`Habit` Constructor & Defaults:**
  ```dart
  final class const Habit({
    required final String id,
    required final String title,
    required final String note,
    /// Curated visual icon identifying this habit category.
    final HabitIcon icon = HabitIcon.defaultValue,
    /// Curated Nordic Calm color palette token for this habit.
    final HabitColor color = HabitColor.defaultValue,
    required final HabitSchedule schedule,
    required final HabitReminder? reminder,
    required final int sortOrder,
    required final bool isArchived,
    required final DateTime createdAt,
    required final DateTime updatedAt,
    required final DateTime? archivedAt,
  })
  ```
  *(Providing `= HabitIcon.defaultValue` and `= HabitColor.defaultValue` preserves source compatibility across existing test fixtures while guaranteeing every `Habit` instance always carries non-null canonical appearance values.)*
- **`Habit.copyWith`:** Adds optional `HabitIcon? icon` and `HabitColor? color` named parameters, falling back to `this.icon` / `this.color` when omitted.
- **`Habit.==` and `Habit.hashCode`:** MUST include both `icon` and `color` (12 total fields fit natively inside `Object.hash(...)`).
- **`Habit.toJson()`:** Always emits all **12** canonical keys, including `'icon': icon.storageKey` and `'color': color.storageKey`, and continues omitting legacy `'timeOfDay'`.
- **`Habit.fromJson(Map<String, Object?> json)`:**
  1. Calls `assertAllowedJsonKeys(json, _habitAllowedKeys, optionalKeys: _habitLegacyOptionalKeys, objectName: 'Habit')`.
  2. Preserves legacy `timeOfDay` guard verbatim.
  3. Parses optional `icon` via `_parseOptionalHabitIcon(json)`:
     ```dart
     HabitIcon _parseOptionalHabitIcon(Map<String, Object?> json) {
       if (!json.containsKey('icon')) {
         return HabitIcon.defaultValue;
       }
       final Object? rawIcon = json['icon'];
       if (rawIcon is! String) {
         throw const FormatException('Habit icon must be a String when present.');
       }
       return HabitIcon.fromStorageKey(rawIcon);
     }
     ```
  4. Parses optional `color` via `_parseOptionalHabitColor(json)`:
     ```dart
     HabitColor _parseOptionalHabitColor(Map<String, Object?> json) {
       if (!json.containsKey('color')) {
         return HabitColor.defaultValue;
       }
       final Object? rawColor = json['color'];
       if (rawColor is! String) {
         throw const FormatException('Habit color must be a String when present.');
       }
       return HabitColor.fromStorageKey(rawColor);
     }
     ```
- **`HabitDraft` Constructor & Defaults:**
  ```dart
  final class const HabitDraft({
    required final String title,
    final String note = '',
    /// Curated visual icon chosen for the habit.
    final HabitIcon icon = HabitIcon.defaultValue,
    /// Curated color chosen for the habit.
    final HabitColor color = HabitColor.defaultValue,
    final HabitSchedule schedule = const HabitSchedule.daily(),
    final HabitReminder? reminder,
  }) {
    /// Creates a [HabitDraft].
    this;
  }
  ```

### 6.3 Repository, Validator & Error Code Contracts
- **`HabitRepository` (`lib/data/repositories/habit_repository.dart`):**
  - **Zero signature changes:** `createHabit(HabitDraft draft)` and `updateHabit({required String habitId, required HabitDraft draft})` remain 100% signature-compatible because `icon` and `color` travel inside `HabitDraft`.
  - Update the doc comment on `updateHabit` to list `icon` and `color` alongside `title`, `note`, `schedule`, `reminder`.
- **`LocalHabitRepository` (`lib/data/repositories/local_habit_repository.dart`):**
  - `createHabit(HabitDraft draft)`: passes `icon: draft.icon, color: draft.color` into `Habit(...)`.
  - `updateHabit(...)`: passes `icon: draft.icon, color: draft.color` into `existing.copyWith(...)`.
  - `archiveHabit`, `unarchiveHabit`, `reorderActiveHabits`: preserve `existing.icon` and `existing.color` automatically via `copyWith`.
- **`FakeHabitRepository` (`lib/data/repositories/fake_habit_repository.dart`):**
  - `createHabit(HabitDraft draft)`: passes `icon: draft.icon, color: draft.color` into `Habit(...)`.
  - `updateHabit(...)`: passes `icon: draft.icon, color: draft.color` into `existing.copyWith(...)`.
- **`HabitValidator` & `DomainErrorCode`:**
  - **Zero new `DomainErrorCode` values required.** Because `HabitDraft.icon` (`HabitIcon`) and `HabitDraft.color` (`HabitColor`) are non-nullable closed Dart enums, invalid draft values are unrepresentable at compile time. Storage-level decoding violations map cleanly to existing `DomainErrorCode.storageCorrupted`.

### 6.4 UI Presentation & WCAG 2.1 AA Color Palette Contract (`apps/mobile/lib/ui/core/themes/`)

#### 6.4.1 `HabitColorTokens` & `HabitColorPalette` (`lib/ui/core/themes/habit_color_palette.dart`)
```dart
/// Brightness-specific WCAG 2.1 AA color tokens for a [HabitColor].
@immutable
final class const HabitColorTokens({
  /// High-contrast primary accent used for completed check-ins, completed
  /// calendar cells, pending borders, and swatch fills (`>= 3.0:1` against
  /// Nordic Calm surfaces & containers).
  required final Color accent,

  /// Foreground glyph/text color rendered over [accent] (`>= 4.5:1`).
  required final Color onAccent,

  /// Soft tonal container fill used for [HabitIconBadge] and pending day cells.
  required final Color container,

  /// Foreground icon/text color rendered over [container] (`>= 4.5:1`).
  required final Color onContainer,
}) {
  /// Creates an immutable [HabitColorTokens] bundle.
  this;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is HabitColorTokens &&
          accent == other.accent &&
          onAccent == other.onAccent &&
          container == other.container &&
          onContainer == other.onContainer);

  @override
  int get hashCode => Object.hash(accent, onAccent, container, onContainer);
}

/// Resolves brightness-aware WCAG 2.1 AA [HabitColorTokens] for every
/// [HabitColor] in the curated Nordic Calm palette.
abstract final class HabitColorPalette {
  /// Returns the [HabitColorTokens] for [color] in [brightness].
  static HabitColorTokens resolve(HabitColor color, Brightness brightness);
}

/// Resolves [HabitColorTokens] for [color] using the ambient [ThemeData]
/// brightness from [context].
HabitColorTokens habitColorTokensFor(BuildContext context, HabitColor color) {
  return HabitColorPalette.resolve(color, Theme.of(context).brightness);
}
```

#### 6.4.2 Locked Hex Values & Mathematically Verified WCAG 2.1 AA Contrast Matrix
Verified using the exact `wcagContrastRatio` formula in `apps/mobile/lib/ui/core/themes/design_tokens.dart` against locked **Nordic Calm** surfaces:
- **Light Surfaces:** `surface: #F2F6F8`, `surfaceContainerLow: #EAF0F3`, `surfaceContainer: #E1E9EE`, `onSurface: #172229`
- **Dark Surfaces:** `surface: #11191E`, `surfaceContainerLow: #182229`, `surfaceContainer: #202B33`, `onSurface: #EBF1F5`

| `HabitColor` | Light `accent` / `onAccent` | Light `container` / `onContainer` | Light Verified Ratios (`oa/a` \| `oc/c` \| `a/surf` \| `a/card` \| `a/c`) | Dark `accent` / `onAccent` | Dark `container` / `onContainer` | Dark Verified Ratios (`oa/a` \| `oc/c` \| `a/surf` \| `a/card` \| `a/c`) |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `pine` *(default)* | `#2A5D52` / `#FFFFFF` | `#D3E8E2` / `#10342C` | `7.54` \| `10.59` \| `6.93` \| `6.55` \| `5.89` | `#9CD4C5` / `#0B2B24` | `#1D463D` / `#D8F3EB` | `9.12` \| `8.99` \| `10.69` \| `9.72` \| `6.33` |
| `teal` | `#13616C` / `#FFFFFF` | `#CCEAEF` / `#09343B` | `7.11` \| `10.59` \| `6.54` \| `6.18` \| `5.61` | `#86D2DC` / `#072C32` | `#17454D` / `#D2F2F7` | `8.67` \| `8.92` \| `10.38` \| `9.44` \| `6.15` |
| `ocean` | `#1E588A` / `#FFFFFF` | `#D4E7F7` / `#0D2F4D` | `7.45` \| `10.83` \| `6.85` \| `6.48` \| `5.88` | `#93C8F5` / `#092742` | `#193E61` / `#D8EEFF` | `8.56` \| `9.25` \| `10.00` \| `9.10` \| `6.21` |
| `indigo` | `#444B8F` / `#FFFFFF` | `#DFE2FA` / `#1E2352` | `7.93` \| `11.57` \| `7.29` \| `6.89` \| `6.19` | `#B6BDF5` / `#171C47` | `#30366B` / `#E4E7FF` | `8.96` \| `9.20` \| `9.81` \| `8.92` \| `6.21` |
| `plum` | `#6B437A` / `#FFFFFF` | `#EDE0F3` / `#391D45` | `7.75` \| `11.53` \| `7.13` \| `6.74` \| `6.11` | `#D7B4E6` / `#2E1338` | `#4E2E5C` / `#F2E4FA` | `9.13` \| `9.23` \| `9.78` \| `8.90` \| `6.18` |
| `rose` | `#99354F` / `#FFFFFF` | `#F9DCE3` / `#521526` | `7.06` \| `10.96` \| `6.49` \| `6.13` \| `5.50` | `#F2A6B8` / `#450E1E` | `#6B2236` / `#FFE2E9` | `8.18` \| `9.07` \| `9.24` \| `8.40` \| `5.73` |
| `terracotta` | `#9C4426` / `#FFFFFF` | `#FADFD6` / `#541E0B` | `6.43` \| `10.58` \| `5.91` \| `5.59` \| `5.08` | `#F4AE95` / `#471808` | `#6B2D17` / `#FFE5DC` | `8.08` \| `8.69` \| `9.59` \| `8.72` \| `5.63` |
| `amber` | `#7F540E` / `#FFFFFF` | `#F6E7C6` / `#422900` | `6.61` \| `11.08` \| `6.08` \| `5.75` \| `5.40` | `#E6C17A` / `#362100` | `#54390B` / `#FAECD0` | `8.93` \| `9.14` \| `10.39` \| `9.44` \| `6.24` |
| `olive` | `#4B6128` / `#FFFFFF` | `#DFEBCC` / `#23320D` | `6.91` \| `11.02` \| `6.35` \| `6.01` \| `5.56` | `#B8CF93` / `#1D2B08` | `#36471C` / `#E4F2CE` | `8.84` \| `8.62` \| `10.48` \| `9.53` \| `5.97` |
| `slate` | `#435B6B` / `#FFFFFF` | `#D9E6EF` / `#1B2F3B` | `7.12` \| `10.89` \| `6.55` \| `6.19` \| `5.60` | `#B4CCD9` / `#132632` | `#29404F` / `#DCEBF5` | `9.31` \| `8.89` \| `10.65` \| `9.68` \| `6.48` |

- **Verified Global Minimums Across All 20 (Color × Brightness) Combinations:**
  - `wcagContrastRatio(onAccent, accent)` >= **`6.43:1`** *(mandatory test threshold: `>= 4.5`)*
  - `wcagContrastRatio(onContainer, container)` >= **`8.62:1`** *(mandatory test threshold: `>= 4.5`)*
  - `wcagContrastRatio(accent, surface)` >= **`5.91:1`** *(mandatory test threshold: `>= 3.0`)*
  - `wcagContrastRatio(accent, surfaceContainerLow)` >= **`5.59:1`** *(mandatory test threshold: `>= 3.0`)*
  - `wcagContrastRatio(accent, surfaceContainer)` >= **`5.23:1`** *(mandatory test threshold: `>= 3.0`)*
  - `wcagContrastRatio(accent, container)` >= **`5.08:1`** *(mandatory test threshold: `>= 3.0` — verifies pending calendar borders/rings)*
  - `HabitColor.pine` MUST equal `AppTheme.defaultPreset.lightScheme.primary` / `darkScheme.primary` (and matching container pairs); `HabitColor.slate` MUST equal `secondary` (and matching container pairs).

#### 6.4.3 Icon Glyph & Accessible Label Extensions (`lib/ui/core/themes/habit_appearance_tokens.dart`)
```dart
/// UI glyph and accessible label mapping for [HabitIcon].
extension HabitIconPresentation on HabitIcon {
  /// Material rounded [IconData] glyph rendered for this habit icon.
  IconData get iconData => switch (this) {
    HabitIcon.general => Icons.star_rounded,
    HabitIcon.diet => Icons.restaurant_rounded,
    HabitIcon.hydration => Icons.water_drop_rounded,
    HabitIcon.exercise => Icons.fitness_center_rounded,
    HabitIcon.walk => Icons.directions_walk_rounded,
    HabitIcon.medication => Icons.medication_rounded,
    HabitIcon.sleep => Icons.bedtime_rounded,
    HabitIcon.mindfulness => Icons.self_improvement_rounded,
    HabitIcon.reading => Icons.menu_book_rounded,
    HabitIcon.paperwork => Icons.description_rounded,
    HabitIcon.finance => Icons.savings_rounded,
    HabitIcon.home => Icons.home_rounded,
  };

  /// Concise human-readable and screen-reader label for this icon.
  String get label => switch (this) {
    HabitIcon.general => 'General',
    HabitIcon.diet => 'Diet',
    HabitIcon.hydration => 'Hydration',
    HabitIcon.exercise => 'Exercise',
    HabitIcon.walk => 'Walk',
    HabitIcon.medication => 'Medication',
    HabitIcon.sleep => 'Sleep',
    HabitIcon.mindfulness => 'Mindfulness',
    HabitIcon.reading => 'Reading',
    HabitIcon.paperwork => 'Paperwork',
    HabitIcon.finance => 'Finance',
    HabitIcon.home => 'Home',
  };
}

/// UI accessible label and token lookup helpers for [HabitColor].
extension HabitColorPresentation on HabitColor {
  /// Concise human-readable and screen-reader color name.
  String get label => switch (this) {
    HabitColor.pine => 'Pine',
    HabitColor.teal => 'Teal',
    HabitColor.ocean => 'Ocean',
    HabitColor.indigo => 'Indigo',
    HabitColor.plum => 'Plum',
    HabitColor.rose => 'Rose',
    HabitColor.terracotta => 'Terracotta',
    HabitColor.amber => 'Amber',
    HabitColor.olive => 'Olive',
    HabitColor.slate => 'Slate',
  };

  /// Resolves [HabitColorTokens] for [brightness].
  HabitColorTokens tokensFor(Brightness brightness) =>
      HabitColorPalette.resolve(this, brightness);
}
```

### 6.5 ViewModel & Widget Contract Updates

#### 6.5.1 `HabitFormViewModel` (`apps/mobile/lib/ui/habit_detail/view_models/habit_form_view_model.dart`)
- **State Fields & Getters:**
  - `HabitIcon _icon = HabitIcon.defaultValue;` exposed via `HabitIcon get icon => _icon;`
  - `HabitColor _color = HabitColor.defaultValue;` exposed via `HabitColor get color => _color;`
- **Mutators:**
  - `void setIcon(HabitIcon next)`: no-op if `_disposed || _icon == next`; otherwise sets `_icon = next`, `_isDirty = true`, `_generalError = null`, and calls `notifyListeners()`.
  - `void setColor(HabitColor next)`: no-op if `_disposed || _color == next`; otherwise sets `_color = next`, `_isDirty = true`, `_generalError = null`, and calls `notifyListeners()`.
- **Hydration & Draft Construction:**
  - `_hydrateFromSnapshot()` (edit mode): hydrates `_icon = existing.icon` and `_color = existing.color` while keeping `_isDirty == false`.
  - `_buildDraft()`: passes `icon: _icon` and `color: _color` into `HabitDraft(...)`.
  - Validation or persistence errors MUST NOT reset `_icon` or `_color`.
  - Successful `submit()` resets `_isDirty = false` as before.

#### 6.5.2 Reusable Primitives & Shared Widget API Signatures
1. **`apps/mobile/lib/ui/core/ui/app_habit_appearance.dart`:**
   - `enum HabitIconBadgeSize { small, medium, large }` (`32dp`/`18dp`, `40dp`/`22dp`, `48dp`/`26dp`)
   - `HabitIconBadge({required HabitIcon icon, required HabitColor color, HabitIconBadgeSize size = HabitIconBadgeSize.medium, bool muted = false, super.key})`
   - `HabitIconPicker({required HabitIcon selectedIcon, required HabitColor activeColor, required ValueChanged<HabitIcon>? onSelected, super.key})`
   - `HabitColorPicker({required HabitColor selectedColor, required ValueChanged<HabitColor>? onSelected, super.key})`
2. **`apps/mobile/lib/ui/shared/habit_checkin_toggle.dart`:**
   - `HabitCheckInToggle`: adds optional `final HabitColorTokens? accentTokens;` (defaults to `null`, falling back to `scheme.primary` / `scheme.onPrimary` when checked).
3. **`apps/mobile/lib/ui/shared/habit_calendar_widgets.dart`:**
   - `HabitMiniSevenDayDots`: adds optional `final HabitColorTokens? accentTokens;` (tints `completed` and `pending` only; `missed` stays on `scheme.errorContainer` / `scheme.error`).
   - `HabitSevenDayStripCard` & `HabitMonthCalendarCard`: resolve `HabitColorTokens?` automatically from `habit?.color` when `habit != null`, tinting `completed`, `pending`, and the `Done` / `Today` legend items while preserving `scheme.primary` in aggregate (`habit == null`) mode and `scheme.errorContainer` / `scheme.error` for `missed`. Update `isSelected` cell border to `BorderSide(color: scheme.onSurface, width: 2)`.
4. **Design System Catalog & Docs:**
   - Register `HabitIconBadge`, `HabitIconPicker`, and `HabitColorPicker` inside `DesignSystemWorkbenchScreen` (`/dev/design-system`) and document them in `docs/design-system.md`.

---

## 7. Required Verification & Test Matrix Plan

Automated tests cover all six verification layers below and pass `dart format --output=none --set-exit-if-changed .`, `flutter analyze --fatal-warnings`, `flutter test`, and `flutter build web --no-pub`:

| Test Suite / Path | Required Assertions & Coverage |
| :--- | :--- |
| **1. Domain Serialization, Legacy Upgrade & Corruption Hardening** (`test/domain/models/habit_appearance_test.dart`, `test/data/repositories/local_habit_repository_test.dart`, `test/security/security_hardening_test.dart`) | - All 12 `HabitIcon` and 10 `HabitColor` values have unique, lowercase `storageKey`s and round-trip cleanly via `tryFromStorageKey` / `fromStorageKey`.<br>- `Habit.toJson()` always emits all 12 keys (`icon`, `color` included; legacy `timeOfDay` omitted).<br>- Legacy `v1` payload omitting `icon`, `color`, or both decodes cleanly to `HabitIcon.general` + `HabitColor.pine` (including when combined with legacy `timeOfDay`).<br>- Re-saving a legacy habit upgrades its persisted JSON on disk to include `"icon"` and `"color"` while keeping `schemaVersion: 1`.<br>- Explicit `"icon": null`, `"color": null`, non-string values (`123`, `true`, `[]`, `{}`), unknown keys (`"rainbow"`, `"Pine"`, `" diet"`), and prototype keys (`"__proto__"`, `"constructor"`) throw `FormatException` and transition `LocalHabitRepository` into fail-closed `StorageHealthCorrupted` without overwriting raw bytes.<br>- `Habit` value equality (`==`/`hashCode`) and `copyWith` distinguish icon and color changes.<br>- Worst-case `200` habits with longest keys (`mindfulness` + `terracotta`, 80-char title, 240-char note) stay well below `512 KiB`. |
| **2. Theme Palette & WCAG 2.1 AA Mechanical Contrast Matrix** (`test/ui/core/themes/habit_color_palette_test.dart`) | - Every `HabitIcon` maps to a distinct `IconData` and non-empty unique `label`.<br>- Every `HabitColor` maps to a distinct `accent` color (Light & Dark) and non-empty unique `label`.<br>- `HabitColor.pine` matches Nordic Calm `primary`/`onPrimary`/`primaryContainer`/`onPrimaryContainer` in Light and Dark; `HabitColor.slate` matches `secondary` pairs.<br>- For **all 10 colors × Light & Dark** against Nordic Calm `surface`, `surfaceContainerLow`, and `surfaceContainer`:<br>  - `wcagContrastRatio(onAccent, accent) >= 4.5`<br>  - `wcagContrastRatio(onContainer, container) >= 4.5`<br>  - `wcagContrastRatio(accent, surface) >= 3.0`<br>  - `wcagContrastRatio(accent, surfaceContainerLow) >= 3.0`<br>  - `wcagContrastRatio(accent, surfaceContainer) >= 3.0`<br>  - `wcagContrastRatio(accent, container) >= 3.0` |
| **3. Notification Background Isolate Compatibility** (`test/data/services/reminder_notification_service_test.dart`) | - `completeHabitFromNotificationAction` / `enqueueBackgroundNotificationAction` succeeds on `dh_v1_habits` containing: (a) pre-upgrade legacy `v1` records without `icon`/`color`, (b) upgraded `v1` records with custom `icon`/`color`, and (c) mixed catalogs—recording today's completion without altering or corrupting `dh_v1_habits`.<br>- Corrupted `icon`/`color` in `dh_v1_habits` causes background action to fail closed (`Ok(false)`) without mutating storage. |
| **4. `HabitFormViewModel` & Feature Screen Flows** (`test/ui/qa_adversarial_flows_test.dart`, `test/ui/habit_appearance_flows_test.dart`) | - Create mode defaults to `HabitIcon.general` + `HabitColor.pine`, `isDirty == false`; live preview updates on title/icon/color changes; selecting icon or color sets `isDirty == true` and triggers `"Discard changes?"` guard on close.<br>- Validation errors (empty title, empty weekdays) preserve selected icon & color.<br>- Edit mode hydrates saved icon/color with `isDirty == false`, persists edits, and updates Today, History, Manage, and Habit Detail reactively.<br>- Today renders `HabitIconBadge`, habit-colored checked `HabitCheckInToggle`, and habit-colored `HabitMiniSevenDayDots` while keeping `DailyProgressCard` on `scheme.primary`.<br>- History filter chips show icons; `"All habits"` calendar stays `scheme.primary`; single-habit calendar tints with `selectedHabit.color`; Day Summary rows show small badges + habit-colored toggles.<br>- Manage active rows show colored badges; archived rows show `muted: true` neutral badges + `"Archived"` status badge.<br>- Habit Detail header shows large badge (`muted` when archived) and single-habit calendar tints with `habit.color` (keeping `missed` on `scheme.errorContainer`/`scheme.error`). |
| **5. Accessibility, Semantics & Responsive Matrix** (`test/ui/accessibility_and_layout_hardening_test.dart`, `test/ui/screens_matrix_test.dart`) | - Every `HabitIconPicker` tile and `HabitColorPicker` swatch meets `>= 48x48dp` hit target size and exposes `Semantics(button: true, selected: ..., label: ...)` with zero redundant inner text.<br>- Selected color swatch renders both `Icons.check` and `2px` `scheme.onSurface` ring (non-color cues).<br>- Reduced-motion (`MediaQueryData(disableAnimations: true)`) transitions cleanly.<br>- All updated screens pass `screen_matrix_harness` across `320px`–`1280px` × `1.0x`/`2.0x` text scale × Light/Dark with zero `RenderFlex` overflows or exceptions. |
| **6. Design System Workbench Catalog** (`test/ui/core/workbench/design_system_workbench_screen_test.dart`) | - Verifies `/dev/design-system` renders the new `"Habit Appearance"` section showcasing `HabitIconBadge` (sizes + muted), `HabitIconPicker`, and `HabitColorPicker` cleanly in Light and Dark modes. |

---

## 8. Amendment Log

| Date | Summary of Change |
| :--- | :--- |
| `2026-12-04` | Initial `habit-icons-colors` contract aligned with `ux.md` (12 pure-Dart `HabitIcon`s, 10 WCAG 2.1 AA-verified `HabitColor`s, zero-loss `v1` persistence, background isolate verification, and full test matrix). |
| `2026-12-04` | UI polish: uniform `scheme.primary` / `onPrimary` `HabitCheckInToggle`, removed Today inline drag handles (keeping AppBar reorder mode), hid notes on Today cards, showed Today streak chip only when `currentStreak > 6`, moved Today `HabitCheckInToggle` to the trailing right edge separated from `HabitIconBadge`, and enforced uniform `12x12` `_CellGlyph` slot + `IntrinsicHeight` on `HabitSevenDayStripCard`. |
