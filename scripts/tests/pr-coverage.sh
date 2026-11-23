#!/usr/bin/env bash
set -euo pipefail
gate="$(cd "$(dirname "$0")/.." && pwd)/check-pr-coverage.sh"
fixture="$(mktemp -d)"
trap 'rm -rf -- "$fixture"' EXIT
cd "$fixture"
git init -q
git config commit.gpgsign false
git config core.hooksPath .no-hooks
git -c user.name=Test -c user.email=test@example.invalid commit --allow-empty -qm base
base="$(git rev-parse HEAD)"
mkdir -p 'src/My Library' reports/net10 reports/net11
echo docs > README.md
git add .
git -c user.name=Test -c user.email=test@example.invalid commit -qm docs
bash "$gate" "$base" reports

for path in \
  benchmarks/Example.cs \
  benchmark/Example.cs \
  src/MyLib.Benchmarks/Example.cs \
  samples/Example.cs \
  src/MyLib.Samples/Example.cs \
  src/MyLib.Tests/Example.cs; do
  mkdir -p "$(dirname "$path")"
  echo 'int Example() => 1;' > "$path"
  git add -- "$path"
  git -c user.name=Test -c user.email=test@example.invalid commit -qm non-library
  bash "$gate" "$base" reports
done

for i in {1..10}; do echo "int Method$i() => $i;"; done > 'src/My Library/Example.cs'
git add src
git -c user.name=Test -c user.email=test@example.invalid commit -qm library
expect_failure() {
  if bash "$gate" "$base" reports; then
    echo "Unexpected coverage pass: $1" >&2
    exit 1
  fi
}
expect_failure 'no coverage report'

report() {
  {
    echo '<coverage><packages><package><classes><class filename="src/My Library/Example.cs"><lines>'
    for i in {1..10}; do
      if (( i >= $2 && i <= $3 )); then hits=1; else hits=0; fi
      printf '<line number="%d" hits="%d"/>\n' "$i" "$hits"
    done
    echo '</lines></class></classes></package></packages></coverage>'
  } > "reports/$1/coverage.cobertura.xml"
}
report net10 1 8
expect_failure '80% changed-line coverage'
sed 's|src/My Library/Example.cs|src/Unrelated.cs|' reports/net10/coverage.cobertura.xml > reports/net11/coverage.cobertura.xml
rm reports/net10/coverage.cobertura.xml
expect_failure 'only an unrelated source is present'
report net10 1 8
sed '/number="9"/d; /number="10"/d' reports/net10/coverage.cobertura.xml > reports/net11/coverage.cobertura.xml
expect_failure 'two uncovered lines exist only on net10'
report net11 9 9
bash "$gate" "$base" reports  # 9 distinct lines across both reports, exactly 90%.

echo 'public interface IMarker {}' > 'src/IMarker.cs'
echo 'src/IMarker.cs coverage-non-instrumentable' > .gitattributes
git add .gitattributes src/IMarker.cs
git -c user.name=Test -c user.email=test@example.invalid commit -qm marker
bash "$gate" "$base" reports
