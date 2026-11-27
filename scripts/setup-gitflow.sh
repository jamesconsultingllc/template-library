#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 0 && $# != 2 ]]; then
  echo "Usage: bash scripts/setup-gitflow.sh [OWNER REPO]" >&2
  exit 1
fi

remote="$(git remote get-url origin)"
if [[ "$remote" =~ ^https?://([^/]+)/([^/]+)/([^/]+)/?$ ]]; then
  export GH_HOST="${BASH_REMATCH[1]}"
  owner="${BASH_REMATCH[2]}"
  repo="${BASH_REMATCH[3]}"
elif [[ "$remote" =~ ^ssh://([^@/]+@)?([^/:]+)(:[0-9]+)?/([^/]+)/([^/]+)/?$ ]]; then
  export GH_HOST="${BASH_REMATCH[2]}"
  owner="${BASH_REMATCH[4]}"
  repo="${BASH_REMATCH[5]}"
elif [[ "$remote" =~ ^([^@]+@)?([^:]+):([^/]+)/([^/]+)$ ]]; then
  export GH_HOST="${BASH_REMATCH[2]}"
  owner="${BASH_REMATCH[3]}"
  repo="${BASH_REMATCH[4]}"
else
  echo "Origin must be a GitHub HTTPS or SSH remote." >&2
  exit 1
fi
repo="${repo%.git}"
if [[ $# == 2 ]]; then
  if [[ "${1,,}" != "${owner,,}" || "${2,,}" != "${repo,,}" ]]; then
    echo "OWNER and REPO must match origin." >&2
    exit 1
  fi
fi
if [[ ! "$owner" =~ ^[A-Za-z0-9_.-]+$ || ! "$repo" =~ ^[A-Za-z0-9_.-]+$ ]]; then
  echo "Invalid owner or repository name." >&2
  exit 1
fi
repository="$owner/$repo"
heads="$(git ls-remote --heads origin refs/heads/main refs/heads/develop)"
if [[ "$heads" != *$'\trefs/heads/main'* ]]; then
  echo "Origin must have a main branch before GitFlow setup." >&2
  exit 1
fi
if [[ "$heads" != *$'\trefs/heads/develop'* ]]; then
  if git show-ref --verify --quiet refs/heads/develop; then
    echo "Using existing local develop branch."
  else
    git fetch origin main
    git branch develop refs/remotes/origin/main
    echo "Created develop from origin/main."
  fi
  git push origin refs/heads/develop:refs/heads/develop
  echo "Pushed develop to origin."
else
  echo "Origin develop already exists; left it unchanged."
fi

gh repo edit "$repository" --default-branch develop
echo "Set $repository default branch to develop."

errors="$(mktemp)"
trap 'rm -f -- "$errors"' EXIT
if ! rulesets="$(gh api "repos/$repository/rulesets?includes_parents=false" --paginate \
  --jq '.[] | [.id, .name] | @tsv' 2> "$errors")"; then
  # GitHub offers rulesets (and classic branch protection) on private
  # repositories only with GitHub Pro, Team or Enterprise. On the Free plan the
  # API refuses with this message; any other failure, such as missing admin
  # permission, still fails setup.
  if grep -q 'Upgrade to GitHub Pro' "$errors"; then
    echo "WARNING: $repository is private on GitHub Free, which has no rulesets or branch protection." >&2
    echo "WARNING: main and develop are NOT protected. GitFlow is enforced by convention only (see AGENTS.md)." >&2
    echo "WARNING: Re-run this script after upgrading the plan or making the repository public." >&2
    exit 0
  fi
  cat "$errors" >&2
  exit 1
fi
for branch in main develop; do
  name="gitflow-$branch"
  ruleset_id=""
  while IFS=$'\t' read -r id existing_name; do
    if [[ "$existing_name" == "$name" ]]; then
      if [[ -n "$ruleset_id" ]]; then
        echo "Multiple rulesets named $name; reconcile them before re-running." >&2
        exit 1
      fi
      ruleset_id="$id"
    fi
  done <<< "$rulesets"
  method=POST
  endpoint="repos/$repository/rulesets"
  action=Created
  if [[ -n "$ruleset_id" ]]; then
    method=PUT
    endpoint="$endpoint/$ruleset_id"
    action=Updated
  fi
  gh api --method "$method" "$endpoint" --input - > /dev/null <<JSON
{
  "name": "$name",
  "target": "branch",
  "enforcement": "active",
  "bypass_actors": [],
  "conditions": {
    "ref_name": { "include": ["refs/heads/$branch"], "exclude": [] }
  },
  "rules": [
    {
      "type": "pull_request",
      "parameters": {
        "required_approving_review_count": 0,
        "dismiss_stale_reviews_on_push": false,
        "require_code_owner_review": false,
        "require_last_push_approval": false,
        "required_review_thread_resolution": false
      }
    },
    {
      "type": "required_status_checks",
      "parameters": {
        "strict_required_status_checks_policy": true,
        "required_status_checks": [
          { "context": "Build, Test, Analyze (linux)" },
          { "context": "Build, Test, Analyze (macos)" },
          { "context": "Build, Test, Analyze (windows)" },
          { "context": "JetBrains InspectCode" }
        ]
      }
    },
    { "type": "non_fast_forward" },
    { "type": "deletion" }
  ]
}
JSON
  echo "$action $name ruleset: PRs and CI required; force pushes and deletion blocked."
done
