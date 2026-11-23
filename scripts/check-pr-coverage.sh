#!/usr/bin/env bash
# Compare the tested PR merge against its base, not the checkout's working tree.
set -euo pipefail
base="${1:?expected PR base commit}"
results="${2:?expected test results directory}"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
patch="$work/changes.diff"
scope=(
  '*.cs'
  ':(exclude,icase,glob)**/tests/**'
  ':(exclude,icase,glob)**/*Tests/**'
  ':(exclude,icase,glob)**/*Benchmarks/**'
  ':(exclude,icase,glob)**/*Benchmark/**'
  ':(exclude,icase,glob)**/samples/**'
  ':(exclude,icase,glob)**/*Samples/**'
  ':(exclude,icase,glob)**/*Sample/**'
)
git diff --no-color --no-ext-diff --diff-filter=ACMR "$base" HEAD -- "${scope[@]}" > "$patch"
if [[ ! -s "$patch" ]]; then
  echo "No changed library C# files to check."
  exit 0
fi

shopt -s globstar nullglob
reports=("$results"/**/coverage.cobertura.xml)
git diff --name-only -z --diff-filter=ACMR "$base" HEAD -- "${scope[@]}" |
  python "$(dirname "$0")/merge-pr-coverage.py" "$work/merged.xml" "${reports[@]}"
diff-cover "$work/merged.xml" --diff-file="$patch" --fail-under=90
