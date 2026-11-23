#!/usr/bin/env bash
# Prints the repository's solution file (relative path) for CI workflows.
#
# Resolution order:
#   1. $SOLUTION, when set (repository variable `SOLUTION` in the workflows).
#   2. The single *.sln or *.slnx under src/.
#   3. The single *.sln or *.slnx at the repository root.
#
# Fails when none or more than one is found, so a workflow never guesses.
# With --optional, finding none prints nothing and succeeds: used by the
# build-test and inspection jobs so the template repository itself, which has
# no solution yet, still passes CI.
set -euo pipefail

optional=false
if [ "${1:-}" = "--optional" ]; then
  optional=true
fi

if [ -n "${SOLUTION:-}" ]; then
  if [ ! -f "$SOLUTION" ]; then
    echo "::error::SOLUTION is set to '$SOLUTION' but that file does not exist." >&2
    exit 1
  fi
  printf '%s\n' "$SOLUTION"
  exit 0
fi

for dir in src .; do
  [ -d "$dir" ] || continue
  # A plain read loop rather than mapfile: macOS runners ship Bash 3.2.
  count=0
  first=''
  names=''
  while IFS= read -r path; do
    [ -n "$path" ] || continue
    count=$((count + 1))
    [ "$count" -eq 1 ] && first="$path"
    names="$names ${path#./}"
  done <<EOF_LIST
$(find "$dir" -maxdepth 1 -type f \( -name '*.sln' -o -name '*.slnx' \) | sort)
EOF_LIST
  if [ "$count" -eq 1 ]; then
    printf '%s\n' "${first#./}"
    exit 0
  fi
  if [ "$count" -gt 1 ]; then
    echo "::error::More than one solution file in '$dir':$names. Set the SOLUTION repository variable." >&2
    exit 1
  fi
done

if [ "$optional" = true ]; then
  # Skip only while the repository has no projects at all (the template
  # itself). Projects without a findable solution must fail, or build, test
  # and inspection would pass without checking any code.
  if [ -z "$(find . -path ./.git -prune -o -type f \( -name '*.csproj' -o -name '*.fsproj' -o -name '*.vbproj' \) -print 2>/dev/null | head -n 1)" ]; then
    echo "::notice::No .sln or .slnx and no projects in this repository; skipping." >&2
    exit 0
  fi
  echo "::error::Projects exist but no .sln or .slnx was found under src/ or the repository root. Add one or set the SOLUTION repository variable." >&2
  exit 1
fi
echo "::error::No .sln or .slnx found under src/ or the repository root." >&2
exit 1
