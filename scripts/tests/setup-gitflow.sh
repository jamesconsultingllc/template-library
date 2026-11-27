#!/usr/bin/env bash
set -euo pipefail
setup="$(cd "$(dirname "$0")/.." && pwd)/setup-gitflow.sh"
fixture="$(mktemp -d)"
trap 'rm -rf -- "$fixture"' EXIT
export fixture
export remote_url='git@github.com:example/template.git'
export expected_host=github.com
export develop_exists=false
export local_develop_exists=false
export main_exists=true

git() {
  printf '%s\n' "$*" >> "$fixture/git.log"
  case "$*" in
    'remote get-url origin') printf '%s\n' "$remote_url" ;;
    'ls-remote --heads origin refs/heads/main refs/heads/develop')
      if [[ "$main_exists" == true ]]; then printf 'abc\trefs/heads/main\n'; fi
      if [[ "$develop_exists" == true ]]; then printf 'def\trefs/heads/develop\n'; fi ;;
    'fetch origin main') ;;
    'show-ref --verify --quiet refs/heads/develop') [[ "$local_develop_exists" == true ]] ;;
    'branch develop refs/remotes/origin/main') ;;
    'push origin refs/heads/develop:refs/heads/develop') ;;
    *) echo "Unexpected git command: $*" >&2; return 1 ;;
  esac
}
gh() {
  [[ "${GH_HOST:-}" == "$expected_host" ]] || {
    echo "GitHub CLI must use origin's host." >&2
    return 1
  }
  printf '%s\n' "$*" >> "$fixture/gh.log"
  if [[ "${mock_failure:-}" == "$1" ]]; then return 1; fi
  if [[ "$1" == repo && "$2" == edit ]]; then return 0; fi
  [[ "$1" == api ]] || return 1
  shift
  if [[ "$1" == --method ]]; then
    method="$2"
    endpoint="$3"
    payload="$(cat)"
    export payload endpoint
    branch="$(python -c '
import json, os
p = json.loads(os.environ["payload"])
branch = p["name"].removeprefix("gitflow-")
assert branch in ("main", "develop")
assert p["target"] == "branch" and p["enforcement"] == "active"
assert p["bypass_actors"] == []
assert p["conditions"] == {"ref_name": {"include": ["refs/heads/" + branch], "exclude": []}}
rules = {r["type"]: r.get("parameters") for r in p["rules"]}
assert set(rules) == {"pull_request", "required_status_checks", "non_fast_forward", "deletion"}
assert rules["pull_request"]["required_approving_review_count"] == 0
checks = rules["required_status_checks"]["required_status_checks"]
assert {c["context"] for c in checks} == {
    "Build, Test, Analyze (linux)", "Build, Test, Analyze (macos)",
    "Build, Test, Analyze (windows)", "JetBrains InspectCode"}
assert rules["required_status_checks"]["strict_required_status_checks_policy"]
print(branch)
')"
    if [[ "$method" == POST ]]; then
      [[ ! -f "$fixture/$branch" ]] || return 1
      echo "$([[ "$branch" == main ]] && echo 101 || echo 102)" > "$fixture/$branch"
    elif [[ "$method" == PUT ]]; then
      [[ "$endpoint" == */"$(cat "$fixture/$branch")" ]] || return 1
    else
      return 1
    fi
  else
    [[ "$1" == 'repos/example/template/rulesets?includes_parents=false' ]] || return 1
    if [[ -n "${mock_list_error:-}" ]]; then
      printf '{"message":"%s","status":"403"}gh: %s (HTTP 403)\n' "$mock_list_error" "$mock_list_error" >&2
      return 1
    fi
    for branch in main develop; do
      if [[ -f "$fixture/$branch" ]]; then
        printf '%s\tgitflow-%s\n' "$(cat "$fixture/$branch")" "$branch"
      fi
    done
  fi
}
export -f git gh

if bash "$setup" example other; then
  echo 'Expected mismatched repository arguments to fail.' >&2
  exit 1
fi
[[ "$(cat "$fixture/git.log")" == 'remote get-url origin' ]]
[[ ! -s "$fixture/gh.log" ]]
if bash "$setup" other template; then
  echo 'Expected mismatched owner arguments to fail.' >&2
  exit 1
fi
[[ "$(wc -l < "$fixture/git.log")" == 2 ]]
[[ ! -s "$fixture/gh.log" ]]

bash "$setup"
grep -q '^branch develop refs/remotes/origin/main$' "$fixture/git.log"
grep -q '^push origin refs/heads/develop:refs/heads/develop$' "$fixture/git.log"
grep -q '^repo edit example/template --default-branch develop$' "$fixture/gh.log"
[[ "$(grep -c 'api --method POST' "$fixture/gh.log")" == 2 ]]

export develop_exists=true
bash "$setup" EXAMPLE TEMPLATE
[[ "$(grep -c 'api --method POST' "$fixture/gh.log")" == 2 ]]
[[ "$(grep -c 'api --method PUT' "$fixture/gh.log")" == 2 ]]
[[ "$(grep -c '^branch develop' "$fixture/git.log")" == 1 ]]
[[ "$(grep -c '^push origin' "$fixture/git.log")" == 1 ]]

export remote_url='https://github.com/example/template.git'
bash "$setup"
export remote_url='ssh://git@github.com/example/template.git'
bash "$setup"

export remote_url='https://github.example.com/example/template.git'
export expected_host=github.example.com
export GH_HOST=github.com
bash "$setup" example template
export remote_url='git@github.com:example/template.git'
export expected_host=github.com

export develop_exists=false
export local_develop_exists=true
bash "$setup" example template
[[ "$(grep -c '^branch develop' "$fixture/git.log")" == 1 ]]
[[ "$(grep -c '^push origin' "$fixture/git.log")" == 2 ]]
export develop_exists=true

if bash "$setup" only-owner; then
  echo 'Expected incomplete arguments to fail.' >&2
  exit 1
fi
export main_exists=false
if bash "$setup" example template; then
  echo 'Expected missing main to fail.' >&2
  exit 1
fi
export main_exists=true

# A private repository on GitHub Free: rulesets are refused, setup warns and succeeds.
writes="$(grep -c 'api --method' "$fixture/gh.log")"
export mock_list_error='Upgrade to GitHub Pro or make this repository public to enable this feature.'
bash "$setup" example template 2> "$fixture/stderr"
grep -q 'NOT protected' "$fixture/stderr"
[[ "$(grep -c 'api --method' "$fixture/gh.log")" == "$writes" ]]
# Any other refusal, such as missing admin permission, still fails.
export mock_list_error='Resource not accessible by integration'
if bash "$setup" example template 2> "$fixture/stderr"; then
  echo 'Expected a permission failure to fail setup.' >&2
  exit 1
fi
grep -q 'Resource not accessible' "$fixture/stderr"
unset mock_list_error

export mock_failure=api
if bash "$setup" example template; then
  echo 'Expected GitHub API failure to fail setup.' >&2
  exit 1
fi
echo 'GitFlow setup regressions passed.'
