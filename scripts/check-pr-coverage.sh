#!/usr/bin/env bash
# Compare the tested PR merge against its base, not the checkout's working tree.
set -euo pipefail
base="${1:?expected PR base commit}"
results="${2:?expected test results directory}"
patch="$(mktemp)"
trap 'rm -f -- "$patch"' EXIT
git diff --no-color --no-ext-diff --diff-filter=ACMR "$base" HEAD -- \
  '*.cs' ':(exclude,icase,glob)**/tests/**' > "$patch"
if [[ ! -s "$patch" ]]; then
  echo "No changed library C# files to check."
  exit 0
fi

shopt -s globstar nullglob
reports=("$results"/**/coverage.cobertura.xml)
if (( ${#reports[@]} == 0 )); then
  echo "No Coverlet Cobertura report for changed C# files." >&2
  exit 1
fi
diff-cover "${reports[@]}" --diff-file="$patch" --fail-under=90
