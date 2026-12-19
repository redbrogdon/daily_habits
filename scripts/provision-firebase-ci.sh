#!/usr/bin/env bash
#
# Idempotently provisions Google Cloud Workload Identity Federation (WIF),
# IAM roles, and GitHub Actions repository variables for Firebase CI/CD
# (Firebase App Distribution + Firebase Hosting).
#
# Safe to re-run whenever you change the deploy branch, add IAM roles, or
# bootstrap a new Firebase project / fork.
#
# Run `./scripts/provision-firebase-ci.sh --help` for options.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

# Defaults (auto-detected from repository config when available)
PROJECT_ID=""
GITHUB_REPO=""
BRANCHES="deploy"
GCLOUD_ACCOUNT=""
SA_NAME="github-app-distribution"
POOL_ID="github-actions-pool"
PROVIDER_ID="github-provider"
ANDROID_APP_ID=""
TESTER_GROUPS=""
IAM_ROLES="roles/firebaseappdistro.admin,roles/firebasehosting.admin"
SKIP_GITHUB=false
DRY_RUN=false

REQUIRED_APIS=(
  "iam.googleapis.com"
  "iamcredentials.googleapis.com"
  "sts.googleapis.com"
  "firebaseappdistribution.googleapis.com"
  "firebasehosting.googleapis.com"
)

REQUIRED_ANDROID_SECRETS=(
  "ANDROID_KEYSTORE_BASE64"
  "ANDROID_KEYSTORE_PASSWORD"
  "ANDROID_KEY_ALIAS"
  "ANDROID_KEY_PASSWORD"
)

usage() {
  cat <<'EOF'
Usage: ./scripts/provision-firebase-ci.sh [options]

Idempotently provisions GCP Workload Identity Federation (OIDC), service
account IAM roles, and GitHub Actions repository variables for Firebase
Hosting and Firebase App Distribution deploys.

Options:
  --project <PROJECT_ID>          GCP / Firebase project ID
                                  (default: read from .firebaserc)
  --repo <OWNER/REPO>             GitHub repository allowed to authenticate
                                  (default: parsed from git origin remote)
  --branch <BRANCH[,BRANCH...]>   Comma-separated branch name(s) allowed by WIF
                                  (default: deploy)
  --account <EMAIL>               gcloud account to authenticate commands with
                                  (default: active gcloud account)
  --sa-name <NAME>                Service account ID prefix
                                  (default: github-app-distribution)
  --pool-id <ID>                  Workload Identity Pool ID
                                  (default: github-actions-pool)
  --provider-id <ID>              Workload Identity OIDC Provider ID
                                  (default: github-provider)
  --roles <ROLE[,ROLE...]>        Comma-separated GCP project IAM roles
                                  (default: roles/firebaseappdistro.admin,roles/firebasehosting.admin)
  --android-app-id <APP_ID>       Firebase Android App ID for FIREBASE_ANDROID_APP_ID
                                  (default: read from apps/mobile/android/app/google-services.json)
  --tester-groups <GROUPS>        Optional Firebase App Distribution group alias(es)
                                  to store in FIREBASE_TESTER_GROUPS (e.g. internal)
  --skip-github                   Skip setting GitHub Actions variables & secret checks
  --dry-run                       Print commands without modifying GCP or GitHub
  -h, --help                      Show this help text

Examples:
  # Re-run with repo defaults (uses active gcloud account)
  ./scripts/provision-firebase-ci.sh

  # Specify gcloud account and update allowed branches to deploy + main
  ./scripts/provision-firebase-ci.sh --account brogdon@gmail.com --branch deploy,main

  # Preview every gcloud/gh command without applying changes
  ./scripts/provision-firebase-ci.sh --account brogdon@gmail.com --dry-run
EOF
}

die() {
  echo "ERROR: $*" >&2
  exit 1
}

log() {
  echo "==> $*"
}

print_cmd() {
  printf '+'
  for arg in "$@"; do
    printf ' %q' "$arg"
  done
  printf '\n'
}

run_cmd() {
  if [[ "$DRY_RUN" == true ]]; then
    print_cmd "$@"
  else
    "$@"
  fi
}

detect_project_from_firebaserc() {
  local firebaserc="${REPO_ROOT}/.firebaserc"
  if [[ -f "$firebaserc" ]] && command -v python3 >/dev/null 2>&1; then
    python3 -c '
import json, sys
try:
    with open(sys.argv[1], "r", encoding="utf-8") as f:
        data = json.load(f)
    print(data.get("projects", {}).get("default", ""))
except Exception:
    pass
' "$firebaserc"
  fi
}

detect_android_app_id() {
  local google_services="${REPO_ROOT}/apps/mobile/android/app/google-services.json"
  if [[ -f "$google_services" ]] && command -v python3 >/dev/null 2>&1; then
    python3 -c '
import json, sys
try:
    with open(sys.argv[1], "r", encoding="utf-8") as f:
        data = json.load(f)
    clients = data.get("client", [])
    if clients:
        print(clients[0].get("client_info", {}).get("mobilesdk_app_id", ""))
except Exception:
    pass
' "$google_services"
  fi
}

detect_github_repo() {
  local url
  url="$(git -C "$REPO_ROOT" remote get-url origin 2>/dev/null || true)"
  url="${url%.git}"
  if [[ "$url" =~ github\.com[:/]([A-Za-z0-9._-]+/[A-Za-z0-9._-]+)$ ]]; then
    echo "${BASH_REMATCH[1]}"
  fi
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --project)
      [[ $# -ge 2 ]] || die "--project requires a value"
      PROJECT_ID="$2"
      shift 2
      ;;
    --repo)
      [[ $# -ge 2 ]] || die "--repo requires a value"
      GITHUB_REPO="$2"
      shift 2
      ;;
    --branch)
      [[ $# -ge 2 ]] || die "--branch requires a value"
      BRANCHES="$2"
      shift 2
      ;;
    --account)
      [[ $# -ge 2 ]] || die "--account requires a value"
      GCLOUD_ACCOUNT="$2"
      shift 2
      ;;
    --sa-name)
      [[ $# -ge 2 ]] || die "--sa-name requires a value"
      SA_NAME="$2"
      shift 2
      ;;
    --pool-id)
      [[ $# -ge 2 ]] || die "--pool-id requires a value"
      POOL_ID="$2"
      shift 2
      ;;
    --provider-id)
      [[ $# -ge 2 ]] || die "--provider-id requires a value"
      PROVIDER_ID="$2"
      shift 2
      ;;
    --roles)
      [[ $# -ge 2 ]] || die "--roles requires a value"
      IAM_ROLES="$2"
      shift 2
      ;;
    --android-app-id)
      [[ $# -ge 2 ]] || die "--android-app-id requires a value"
      ANDROID_APP_ID="$2"
      shift 2
      ;;
    --tester-groups)
      [[ $# -ge 2 ]] || die "--tester-groups requires a value"
      TESTER_GROUPS="$2"
      shift 2
      ;;
    --skip-github)
      SKIP_GITHUB=true
      shift
      ;;
    --dry-run)
      DRY_RUN=true
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      die "Unknown argument: $1 (use --help for usage)"
      ;;
  esac
done

# Fill in auto-detected defaults
if [[ -z "$PROJECT_ID" ]]; then
  PROJECT_ID="$(detect_project_from_firebaserc)"
fi
if [[ -z "$GITHUB_REPO" ]]; then
  GITHUB_REPO="$(detect_github_repo)"
fi
if [[ -z "$ANDROID_APP_ID" ]]; then
  ANDROID_APP_ID="$(detect_android_app_id)"
fi

# Validate prerequisites and inputs
command -v gcloud >/dev/null 2>&1 || die "gcloud CLI is required (https://cloud.google.com/sdk/docs/install)"
if [[ "$SKIP_GITHUB" == false ]]; then
  command -v gh >/dev/null 2>&1 || die "gh CLI is required unless --skip-github is set (https://cli.github.com/)"
fi

[[ -n "$PROJECT_ID" ]] || die "Could not detect --project from .firebaserc; pass --project <PROJECT_ID>"
[[ "$GITHUB_REPO" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || die "Invalid --repo '$GITHUB_REPO'; expected OWNER/REPO"
[[ -n "$BRANCHES" ]] || die "--branch cannot be empty"

GCLOUD_BASE=(gcloud --project="$PROJECT_ID")
if [[ -n "$GCLOUD_ACCOUNT" ]]; then
  GCLOUD_BASE+=(--account="$GCLOUD_ACCOUNT")
fi

# Build CEL attribute condition for one or more branches
IFS=',' read -r -a BRANCH_ARRAY <<< "$BRANCHES"
CLEAN_BRANCHES=()
for raw_branch in "${BRANCH_ARRAY[@]}"; do
  branch="${raw_branch#refs/heads/}"
  [[ "$branch" =~ ^[A-Za-z0-9._/-]+$ ]] || die "Invalid branch name: '$raw_branch'"
  CLEAN_BRANCHES+=("$branch")
done
[[ ${#CLEAN_BRANCHES[@]} -gt 0 ]] || die "At least one branch must be provided"

if [[ ${#CLEAN_BRANCHES[@]} -eq 1 ]]; then
  ATTR_CONDITION="assertion.repository == '${GITHUB_REPO}' && assertion.ref == 'refs/heads/${CLEAN_BRANCHES[0]}'"
else
  REF_LIST=""
  for branch in "${CLEAN_BRANCHES[@]}"; do
    if [[ -n "$REF_LIST" ]]; then
      REF_LIST="${REF_LIST}, "
    fi
    REF_LIST="${REF_LIST}'refs/heads/${branch}'"
  done
  ATTR_CONDITION="assertion.repository == '${GITHUB_REPO}' && assertion.ref in [${REF_LIST}]"
fi

ATTR_MAPPING="google.subject=assertion.sub,attribute.actor=assertion.actor,attribute.repository=assertion.repository,attribute.ref=assertion.ref"
SA_EMAIL="${SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"

log "Resolving project number for ${PROJECT_ID}"
PROJECT_NUMBER="$("${GCLOUD_BASE[@]}" projects describe "$PROJECT_ID" --format='value(projectNumber)' 2>/dev/null || true)"
if [[ -z "$PROJECT_NUMBER" ]]; then
  if [[ "$DRY_RUN" == true ]]; then
    PROJECT_NUMBER="<PROJECT_NUMBER>"
    echo "NOTE: Could not query project number in dry-run mode; using placeholder ${PROJECT_NUMBER}"
  else
    die "Failed to describe GCP project '${PROJECT_ID}'. Check gcloud auth (--account) and project permissions."
  fi
fi

WIF_PROVIDER="projects/${PROJECT_NUMBER}/locations/global/workloadIdentityPools/${POOL_ID}/providers/${PROVIDER_ID}"
WIF_MEMBER="principalSet://iam.googleapis.com/projects/${PROJECT_NUMBER}/locations/global/workloadIdentityPools/${POOL_ID}/attribute.repository/${GITHUB_REPO}"

cat <<EOF

Provisioning Plan
  GCP Project:        ${PROJECT_ID} (${PROJECT_NUMBER})
  gcloud Account:     ${GCLOUD_ACCOUNT:-<active gcloud default>}
  GitHub Repository:  ${GITHUB_REPO}
  Allowed Branch(es): ${CLEAN_BRANCHES[*]}
  Service Account:    ${SA_EMAIL}
  IAM Roles:          ${IAM_ROLES}
  WIF Provider:       ${WIF_PROVIDER}
  WIF Condition:      ${ATTR_CONDITION}
  Android App ID:     ${ANDROID_APP_ID:-<not set>}
  Tester Groups:      ${TESTER_GROUPS:-<unchanged>}
  Update GitHub:      $([[ "$SKIP_GITHUB" == true ]] && echo "no" || echo "yes")
  Dry Run:            $([[ "$DRY_RUN" == true ]] && echo "yes" || echo "no")

EOF

# 1. Enable required GCP APIs
log "Enabling required Google Cloud APIs"
run_cmd "${GCLOUD_BASE[@]}" services enable "${REQUIRED_APIS[@]}"

# 2. Ensure service account exists
log "Ensuring service account ${SA_EMAIL} exists"
if "${GCLOUD_BASE[@]}" iam service-accounts describe "$SA_EMAIL" >/dev/null 2>&1; then
  echo "Service account already exists: ${SA_EMAIL}"
else
  run_cmd "${GCLOUD_BASE[@]}" iam service-accounts create "$SA_NAME" \
    --display-name="GitHub Actions Firebase Deploy"
fi

# 3. Grant project-level IAM roles
IFS=',' read -r -a ROLE_ARRAY <<< "$IAM_ROLES"
for role in "${ROLE_ARRAY[@]}"; do
  [[ -n "$role" ]] || continue
  log "Granting ${role} to ${SA_EMAIL}"
  run_cmd "${GCLOUD_BASE[@]}" projects add-iam-policy-binding "$PROJECT_ID" \
    --member="serviceAccount:${SA_EMAIL}" \
    --role="$role" \
    --condition=None \
    --quiet
done

# 4. Ensure Workload Identity Pool exists
log "Ensuring Workload Identity Pool ${POOL_ID} exists"
if "${GCLOUD_BASE[@]}" iam workload-identity-pools describe "$POOL_ID" --location=global >/dev/null 2>&1; then
  echo "Workload Identity Pool already exists: ${POOL_ID}"
else
  run_cmd "${GCLOUD_BASE[@]}" iam workload-identity-pools create "$POOL_ID" \
    --location=global \
    --display-name="GitHub Actions Pool"
fi

# 5. Create or update the GitHub OIDC Provider
log "Configuring Workload Identity OIDC Provider ${PROVIDER_ID}"
if "${GCLOUD_BASE[@]}" iam workload-identity-pools providers describe "$PROVIDER_ID" \
    --workload-identity-pool="$POOL_ID" \
    --location=global >/dev/null 2>&1; then
  run_cmd "${GCLOUD_BASE[@]}" iam workload-identity-pools providers update-oidc "$PROVIDER_ID" \
    --location=global \
    --workload-identity-pool="$POOL_ID" \
    --attribute-mapping="$ATTR_MAPPING" \
    --attribute-condition="$ATTR_CONDITION"
else
  run_cmd "${GCLOUD_BASE[@]}" iam workload-identity-pools providers create-oidc "$PROVIDER_ID" \
    --location=global \
    --workload-identity-pool="$POOL_ID" \
    --display-name="GitHub Actions OIDC Provider" \
    --issuer-uri="https://token.actions.githubusercontent.com" \
    --attribute-mapping="$ATTR_MAPPING" \
    --attribute-condition="$ATTR_CONDITION"
fi

# 6. Allow GitHub OIDC principals from this repo to impersonate the service account
log "Binding roles/iam.workloadIdentityUser on ${SA_EMAIL}"
run_cmd "${GCLOUD_BASE[@]}" iam service-accounts add-iam-policy-binding "$SA_EMAIL" \
  --role="roles/iam.workloadIdentityUser" \
  --member="$WIF_MEMBER" \
  --quiet

# 7. Configure GitHub Actions repository variables and verify signing secrets
if [[ "$SKIP_GITHUB" == false ]]; then
  log "Setting GitHub Actions repository variables on ${GITHUB_REPO}"
  run_cmd gh variable set GCP_WORKLOAD_IDENTITY_PROVIDER \
    --repo "$GITHUB_REPO" \
    --body "$WIF_PROVIDER"
  run_cmd gh variable set GCP_SERVICE_ACCOUNT \
    --repo "$GITHUB_REPO" \
    --body "$SA_EMAIL"

  if [[ -n "$ANDROID_APP_ID" ]]; then
    run_cmd gh variable set FIREBASE_ANDROID_APP_ID \
      --repo "$GITHUB_REPO" \
      --body "$ANDROID_APP_ID"
  fi

  if [[ -n "$TESTER_GROUPS" ]]; then
    run_cmd gh variable set FIREBASE_TESTER_GROUPS \
      --repo "$GITHUB_REPO" \
      --body "$TESTER_GROUPS"
  fi

  if [[ "$DRY_RUN" == false ]]; then
    log "Checking required Android signing secrets on ${GITHUB_REPO}"
    EXISTING_SECRETS="$(gh secret list --repo "$GITHUB_REPO" --json name --jq '.[].name' 2>/dev/null || true)"
    MISSING_SECRETS=()
    for secret in "${REQUIRED_ANDROID_SECRETS[@]}"; do
      if ! printf '%s\n' "$EXISTING_SECRETS" | grep -Fxq "$secret"; then
        MISSING_SECRETS+=("$secret")
      fi
    done

    if [[ ${#MISSING_SECRETS[@]} -gt 0 ]]; then
      echo "WARNING: Missing Android release signing secret(s): ${MISSING_SECRETS[*]}"
      echo "See docs/ci-and-deployment.md for keystore generation and secret upload commands."
    else
      echo "All required Android release signing secrets are present."
    fi
  fi
fi

log "Done."
