# CI/CD & Firebase Deployment Infrastructure

This document describes the automated CI and Firebase deployment pipeline for **Daily Habits**, the Google Cloud Workload Identity Federation (WIF) and IAM configuration backing it, and how to re-provision or update it using [`scripts/provision-firebase-ci.sh`](../scripts/provision-firebase-ci.sh).

## Overview

Two GitHub Actions workflows power verification and deployment:

| Workflow | Trigger | Purpose |
| --- | --- | --- |
| [`.github/workflows/ci.yml`](../.github/workflows/ci.yml) | Pull requests and pushes to `main` | Runs `dart format`, `flutter analyze --fatal-warnings`, `flutter test`, and release/no-codesign builds for Web, Android, and iOS. |
| [`.github/workflows/deploy.yml`](../.github/workflows/deploy.yml) | Pushes to `deploy` (and manual `workflow_dispatch` on `deploy`) | Runs two parallel jobs: **Build & Deploy Web to Firebase Hosting** (`deploy-web`) and **Build & Upload Android APK** (`distribute-android`). |

### Keyless Authentication (Workload Identity Federation)

`deploy.yml` authenticates to Google Cloud using **Workload Identity Federation (WIF)** via `google-github-actions/auth@v2` (`id-token: write`, `create_credentials_file: true`). No static Google Cloud service account JSON key is stored in GitHub. Instead:

1. GitHub mints a short-lived OIDC JWT containing claims (`repository`, `ref`, `actor`, `sub`).
2. Google Cloud verifies the token against the repository's Workload Identity Pool Provider (`github-provider`) and checks its **attribute condition**.
3. If the token matches the repository and allowed branch (`refs/heads/deploy`), Google Cloud exchanges it for short-lived credentials impersonating the CI service account (`github-app-distribution@daily-habits-97f8b.iam.gserviceaccount.com`) and exports `GOOGLE_APPLICATION_CREDENTIALS` for `firebase-tools`.

---

## Google Cloud & Firebase Resources

All resources live in Firebase / GCP project **`daily-habits-97f8b`** (project number **`313570217363`**).

### Enabled APIs

- `iam.googleapis.com`
- `iamcredentials.googleapis.com`
- `sts.googleapis.com`
- `firebaseappdistribution.googleapis.com`
- `firebasehosting.googleapis.com`

### Registered Firebase Apps (Config Files Only)

No runtime Firebase SDKs are bundled in the Flutter app. The checked-in config files exist for CLI/App Distribution identification:

- **Android:** `dev.redbrogdon.dailyhabits` — App ID `1:313570217363:android:2804a98c49943c0716ec66` (`apps/mobile/android/app/google-services.json`)
- **iOS:** `dev.redbrogdon.dailyhabits` — App ID `1:313570217363:ios:8fb70432ffd6935516ec66` (`apps/mobile/ios/Runner/GoogleService-Info.plist`)
- **Web Hosting:** `https://daily-habits-97f8b.web.app` (`firebase.json`)

### Service Account & IAM Roles

- **Service Account:** `github-app-distribution@daily-habits-97f8b.iam.gserviceaccount.com`
- **Project-level IAM roles:**
  - `roles/firebaseappdistro.admin` — upload and distribute Android APKs to Firebase App Distribution.
  - `roles/firebasehosting.admin` — deploy Flutter Web builds to Firebase Hosting.
- **Service account impersonation binding:**
  - Role: `roles/iam.workloadIdentityUser`
  - Member: `principalSet://iam.googleapis.com/projects/313570217363/locations/global/workloadIdentityPools/github-actions-pool/attribute.repository/redbrogdon/daily_habits`

### Workload Identity Pool & OIDC Provider

- **Pool ID:** `github-actions-pool` (`location: global`)
- **Provider ID:** `github-provider`
- **Full Provider Resource Name:**
  `projects/313570217363/locations/global/workloadIdentityPools/github-actions-pool/providers/github-provider`
- **Issuer URI:** `https://token.actions.githubusercontent.com`
- **Attribute Mapping:**
  - `google.subject=assertion.sub`
  - `attribute.actor=assertion.actor`
  - `attribute.repository=assertion.repository`
  - `attribute.ref=assertion.ref`
- **Attribute Condition:**
  ```cel
  assertion.repository == 'redbrogdon/daily_habits' && assertion.ref == 'refs/heads/deploy'
  ```

> **Important:** Because the attribute condition restricts OIDC token exchange to `refs/heads/deploy`, workflows running on other branches (including pull requests and `main`) cannot impersonate the deployment service account. If you ever rename or add a deployment branch, re-run [`scripts/provision-firebase-ci.sh`](../scripts/provision-firebase-ci.sh) with `--branch <branch>`.

---

## GitHub Actions Configuration

### Repository Variables (`Settings → Secrets and variables → Actions → Variables`)

Managed automatically by [`scripts/provision-firebase-ci.sh`](../scripts/provision-firebase-ci.sh):

| Variable | Value / Purpose |
| --- | --- |
| `GCP_WORKLOAD_IDENTITY_PROVIDER` | `projects/313570217363/locations/global/workloadIdentityPools/github-actions-pool/providers/github-provider` |
| `GCP_SERVICE_ACCOUNT` | `github-app-distribution@daily-habits-97f8b.iam.gserviceaccount.com` |
| `FIREBASE_ANDROID_APP_ID` | `1:313570217363:android:2804a98c49943c0716ec66` |
| `FIREBASE_TESTER_GROUPS` | Optional Firebase App Distribution group alias(es), e.g. `internal`. When set, CI passes `--groups` so testers in those groups automatically receive new releases and email notifications. |

### Repository Secrets (`Settings → Secrets and variables → Actions → Secrets`)

Required for consistent Android release signing so testers can install updates in-place without wiping local habit data:

| Secret | Purpose |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | Base64-encoded PKCS12 release keystore (`.jks`, single line with no newlines). |
| `ANDROID_KEYSTORE_PASSWORD` | Keystore password. |
| `ANDROID_KEY_ALIAS` | Key alias inside the keystore (e.g. `upload`). |
| `ANDROID_KEY_PASSWORD` | Key password. |

`apps/mobile/android/app/build.gradle.kts` reads signing credentials from `ANDROID_KEYSTORE_*` environment variables (used in CI) or an untracked `apps/mobile/android/key.properties` file (for local signed builds), falling back to debug signing when neither is configured.

---

## Provisioning Script (`scripts/provision-firebase-ci.sh`)

[`scripts/provision-firebase-ci.sh`](../scripts/provision-firebase-ci.sh) idempotently creates or updates all GCP APIs, the CI service account, project IAM roles, the Workload Identity Pool and OIDC Provider, the impersonation binding, and GitHub Actions repository variables. It also checks whether all four Android signing secrets are present on the repository.

### Prerequisites

- Authenticated Google Cloud CLI (`gcloud auth login` with permissions on the target project)
- Authenticated GitHub CLI (`gh auth login` with repo admin/variables permissions, unless using `--skip-github`)

### Common Usage

```bash
# Preview every gcloud and gh command without making changes
./scripts/provision-firebase-ci.sh --account brogdon@gmail.com --dry-run

# Re-apply current defaults (project from .firebaserc, repo from git origin, branch: deploy)
./scripts/provision-firebase-ci.sh --account brogdon@gmail.com

# Allow multiple branches (e.g., deploy and main) to authenticate via WIF
./scripts/provision-firebase-ci.sh --account brogdon@gmail.com --branch deploy,main

# Also set/update the Firebase App Distribution tester group variable
./scripts/provision-firebase-ci.sh --account brogdon@gmail.com --tester-groups internal

# Bootstrap a brand-new Firebase project or fork
./scripts/provision-firebase-ci.sh \
  --account you@example.com \
  --project my-new-project-id \
  --repo my-org/my-repo \
  --branch deploy \
  --android-app-id 1:1234567890:android:abcdef123456
```

Run `./scripts/provision-firebase-ci.sh --help` for the complete flag reference.

### One-Time Android Keystore Setup (For a New Project / Fresh Environment)

Keystore generation is intentionally kept separate from the idempotent provisioning script so existing signing keys are never accidentally overwritten:

```bash
# 1. Generate a new PKCS12 keystore outside the repository
mkdir -p ~/.config/daily-habits && chmod 700 ~/.config/daily-habits
keytool -genkeypair \
  -keystore ~/.config/daily-habits/upload-keystore.jks \
  -storetype PKCS12 -keyalg RSA -keysize 2048 -validity 10000 \
  -alias upload \
  -dname "CN=Daily Habits, OU=Mobile, O=dev.redbrogdon, C=US"
chmod 600 ~/.config/daily-habits/upload-keystore.jks

# 2. Upload signing secrets to GitHub Actions (avoid passing passwords on the CLI history)
base64 < ~/.config/daily-habits/upload-keystore.jks | tr -d '\n' \
  | gh secret set ANDROID_KEYSTORE_BASE64 --repo redbrogdon/daily_habits
gh secret set ANDROID_KEY_ALIAS --repo redbrogdon/daily_habits --body "upload"
gh secret set ANDROID_KEYSTORE_PASSWORD --repo redbrogdon/daily_habits
gh secret set ANDROID_KEY_PASSWORD --repo redbrogdon/daily_habits
```

Store a backup of `upload-keystore.jks` and its passwords in a password manager; losing the keystore prevents in-place upgrades over existing Android installs.

---

## Troubleshooting

### `unauthorized_client`: `The given credential is rejected by the attribute condition.`
- **Cause:** The workflow ran from a branch (or repository) not allowed by `github-provider`'s WIF `attributeCondition` (for example, triggering `deploy.yml` from `deploy` while the provider only allowed `refs/heads/main`).
- **Fix:** Re-run the provisioning script with the target branch(es):
  ```bash
  ./scripts/provision-firebase-ci.sh --account brogdon@gmail.com --branch deploy
  ```

### `HTTP Error: 403, The caller does not have permission` during Firebase Hosting or App Distribution deploy
- **Cause:** The CI service account (`github-app-distribution@daily-habits-97f8b.iam.gserviceaccount.com`) is missing either `roles/firebasehosting.admin` or `roles/firebaseappdistro.admin`, or the corresponding Firebase service hasn't been initialized in the Firebase Console yet.
- **Fix:** Re-run `./scripts/provision-firebase-ci.sh --account brogdon@gmail.com` to ensure both IAM roles and APIs are configured, and confirm Firebase Hosting and App Distribution have been enabled once in the Firebase Console for `daily-habits-97f8b`.

### Android testers cannot install an update over an existing build
- **Cause:** The APK was signed with a different certificate (e.g., an ephemeral debug keystore instead of the release keystore).
- **Fix:** Confirm all four `ANDROID_KEYSTORE_*` secrets are populated in GitHub Actions and match the original release keystore.
