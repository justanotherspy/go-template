#!/usr/bin/env bash
# Apply this repository's GitHub settings: the settings a template cannot carry
# in files, kept here as code so a generated repository gets the same hardening.
#
#   scripts/repo-settings.sh [--dry-run] [owner/repo]
#
# Needs the GitHub CLI signed in as a repository admin. Without owner/repo it
# acts on the repository of the current checkout's origin remote. Every step is
# idempotent, so it is safe to run again after changing a ruleset file. A step
# GitHub refuses (a feature the plan does not offer, say) is reported and the
# rest still run; the script exits 1 if any step failed.
#
# What it sets:
#   - the rulesets in .github/rulesets/*.json (created, or updated by name)
#   - merge settings: squash only, PR title as the commit title, auto-merge on
#     (Renovate uses it), head branches deleted after merge
#   - immutable releases (a published release's assets and tag never change)
#   - private vulnerability reporting, Dependabot alerts (Renovate reads them;
#     Dependabot's own update PRs stay off: Renovate is the only updater)
#   - secret scanning, push protection and non-provider patterns (validity
#     checks have no repository API: turn them on in Settings, Code security)
#   - Actions: read-only default token, no PR approval by Actions, and every
#     action pinned to a full commit SHA (the allowed-actions policy is kept)
#   - the `release` environment: the owner as required reviewer, deployable
#     from v* tags only (the Homebrew cask job runs in it)
set -euo pipefail

DRY_RUN=0
REPO=""
for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=1 ;;
    -h | --help)
      sed -n '2,/^[^#]/{/^#/p;}' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    */*) REPO="$arg" ;;
    *)
      echo "unknown argument: $arg (see --help)" >&2
      exit 2
      ;;
  esac
done

cd "$(dirname "$0")/.."

command -v gh >/dev/null || { echo "the GitHub CLI (gh) is required" >&2; exit 1; }
command -v jq >/dev/null || { echo "jq is required" >&2; exit 1; }

if [ -z "$REPO" ]; then
  # {owner}/{repo} is filled in by gh from the current checkout's remote.
  REPO=$(gh api 'repos/{owner}/{repo}' --jq .full_name)
fi
echo "Repository: $REPO$([ "$DRY_RUN" = 1 ] && echo ' (dry run: nothing is changed)')"

failures=0
step() { printf '\n== %s\n' "$*"; }
ok() { printf '   ok: %s\n' "$*"; }
fail() {
  printf '   FAILED: %s\n' "$*" >&2
  failures=$((failures + 1))
}

# api METHOD PATH [gh api args...]: a write, skipped in a dry run.
api() {
  local method=$1 path=$2
  shift 2
  if [ "$DRY_RUN" = 1 ]; then
    printf '   would %s %s\n' "$method" "$path"
    return 0
  fi
  gh api --method "$method" "$path" "$@" >/dev/null
}

step "Rulesets"
existing=$(gh api "repos/$REPO/rulesets?per_page=100" --jq '.[] | select(.source_type == "Repository") | "\(.id)\t\(.name)"')
for file in .github/rulesets/*.json; do
  name=$(jq -r .name "$file")
  id=$(printf '%s\n' "$existing" | awk -F'\t' -v n="$name" '$2 == n {print $1; exit}')
  if [ -n "$id" ]; then
    if api PUT "repos/$REPO/rulesets/$id" --input "$file"; then ok "updated \"$name\" ($file)"; else fail "update \"$name\""; fi
  else
    if api POST "repos/$REPO/rulesets" --input "$file"; then ok "created \"$name\" ($file)"; else fail "create \"$name\""; fi
  fi
done

step "Merge settings"
if api PATCH "repos/$REPO" \
  -F allow_squash_merge=true -F allow_merge_commit=false -F allow_rebase_merge=false \
  -f squash_merge_commit_title=PR_TITLE -f squash_merge_commit_message=PR_BODY \
  -F allow_auto_merge=true -F delete_branch_on_merge=true -F allow_update_branch=true; then
  ok "squash only, auto-merge on, branches deleted after merge"
else
  fail "merge settings"
fi

step "Releases"
if api PUT "repos/$REPO/immutable-releases"; then ok "immutable releases on"; else fail "immutable releases"; fi

step "Vulnerability reporting and alerts"
if api PUT "repos/$REPO/private-vulnerability-reporting"; then ok "private vulnerability reporting on"; else fail "private vulnerability reporting"; fi
if api PUT "repos/$REPO/vulnerability-alerts"; then ok "Dependabot alerts on"; else fail "Dependabot alerts"; fi
if api DELETE "repos/$REPO/automated-security-fixes"; then ok "Dependabot security update PRs off (Renovate handles updates)"; else fail "Dependabot security updates"; fi

step "Secret scanning"
for feature in secret_scanning secret_scanning_push_protection secret_scanning_non_provider_patterns; do
  body=$(jq -n --arg f "$feature" '{security_and_analysis: {($f): {status: "enabled"}}}')
  if printf '%s' "$body" | api PATCH "repos/$REPO" --input -; then ok "$feature on"; else fail "$feature (not offered on every plan)"; fi
done

step "Actions"
if api PUT "repos/$REPO/actions/permissions/workflow" \
  -f default_workflow_permissions=read -F can_approve_pull_request_reviews=false; then
  ok "default GITHUB_TOKEN is read-only; Actions cannot approve or create pull requests"
else
  fail "workflow token permissions"
fi
# The PUT takes allowed_actions too: send the current policy back unchanged.
if ! allowed=$(gh api "repos/$REPO/actions/permissions" --jq '.allowed_actions // "all"'); then
  fail "SHA pinning policy (could not read the current Actions policy)"
elif api PUT "repos/$REPO/actions/permissions" -F enabled=true -f allowed_actions="$allowed" -F sha_pinning_required=true; then
  ok "actions must be pinned to a full commit SHA (allowed actions: $allowed)"
else
  fail "SHA pinning policy"
fi

step "Release environment"
owner_id=$(gh api "repos/$REPO" --jq .owner.id)
owner_type=$(gh api "repos/$REPO" --jq .owner.type)
if [ "$owner_type" = Organization ]; then
  # An organization cannot review; the admin running this script does.
  reviewer=$(gh api user --jq '{type: "User", id: .id}')
else
  reviewer=$(jq -n --argjson id "$owner_id" '{type: "User", id: $id}')
fi
env_body=$(jq -n --argjson r "$reviewer" '{
  reviewers: [$r],
  prevent_self_review: false,
  deployment_branch_policy: {protected_branches: false, custom_branch_policies: true}
}')
if printf '%s' "$env_body" | api PUT "repos/$REPO/environments/release" --input -; then
  ok "release environment with a required reviewer"
  policies=$(gh api "repos/$REPO/environments/release/deployment-branch-policies" --jq '.branch_policies[] | "\(.type):\(.name)"' 2>/dev/null || true)
  if grep -qx 'tag:v\*' <<<"$policies"; then
    ok "deployable from v* tags (already set)"
  elif api POST "repos/$REPO/environments/release/deployment-branch-policies" -f name='v*' -f type=tag; then
    ok "deployable from v* tags"
  else
    fail "release environment tag policy"
  fi
else
  fail "release environment"
fi

echo
if [ "$DRY_RUN" = 1 ]; then
  echo "Dry run: nothing was changed."
  [ "$failures" -eq 0 ] || exit 1
  exit 0
fi
if [ "$failures" -gt 0 ]; then
  echo "$failures step(s) failed; see above. Everything else is applied."
  exit 1
fi
echo "Done. To publish the Homebrew cask, also set the HOMEBREW_TAP variable (see docs/releasing.md)."
