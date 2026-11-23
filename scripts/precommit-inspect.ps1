#!/usr/bin/env pwsh
<#
.SYNOPSIS
    Pre-commit quality gate: runs JetBrains InspectCode on staged .cs files.

.DESCRIPTION
    Fails the commit when any warning-level Rider/Roslyn inspection fires in
    a staged file. Note-level suggestions are ignored.

    Tool resolution (in order):
      1. If `.config/dotnet-tools.json` exists and `dotnet` is on PATH, the
         script runs `dotnet tool restore` and invokes `dotnet jb` — i.e.
         the manifest-pinned local tool. This is the preferred path in
         this repo and keeps every developer + CI on the same version.
      2. Otherwise, falls back to a globally-installed `jb` (legacy).
      3. If neither is available and `dotnet` is on PATH, performs a one-
         time `dotnet tool install -g JetBrains.ReSharper.GlobalTools`
         (only when no manifest is present). Pass `-SkipAutoInstall` to
         disable that fallback install. `-SkipAutoInstall` does NOT skip
         the manifest-based `dotnet tool restore` — that path always
         runs when a manifest is present.

    Bypass in an emergency with: git commit --no-verify

    One-time setup per machine (after cloning a repo that ships this script):
        pwsh scripts/setup-hooks.ps1
#>
[CmdletBinding()]
param(
    [string]   $Solution,
    [string[]] $IgnoredRules    = @(),
    [switch]   $SkipAutoInstall
)

$ErrorActionPreference = 'Stop'

$repoRootRaw = & git rev-parse --show-toplevel 2>$null
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($repoRootRaw)) {
    Write-Warning "pre-commit: not inside a git repo; skipping inspection."
    exit 0
}
$repoRoot = $repoRootRaw.Trim()
Set-Location $repoRoot

if (-not $Solution) {
    # Auto-detect: prefer src/*.sln or src/*.slnx (the canonical layout in
    # this org); only fall back to the repo root when src/ has none. Using a
    # flat sort+first across both folders would let a stray root solution win
    # even when src/ has one, which is the opposite of what we want. .slnx is
    # the default solution format from the .NET 10 SDK on.
    $isSolution     = { $_.Extension -in '.sln', '.slnx' }
    $srcCandidates  = @(Get-ChildItem -Path 'src' -File -ErrorAction SilentlyContinue | Where-Object $isSolution)
    $rootCandidates = @(Get-ChildItem -Path '.'   -File -ErrorAction SilentlyContinue | Where-Object $isSolution)
    if ($srcCandidates.Count -gt 0) {
        $candidates = @($srcCandidates | Sort-Object FullName)
    } else {
        $candidates = @($rootCandidates | Sort-Object FullName)
    }
    if ($candidates.Count -eq 0) {
        Write-Warning "pre-commit: no .sln or .slnx found under src/ or repo root; skipping inspection."
        exit 0
    }
    if ($candidates.Count -gt 1) {
        Write-Warning "pre-commit: multiple solution files found, using $($candidates[0].FullName)."
        Write-Warning "  Pass -Solution <path> explicitly to override."
    }
    $Solution = (Resolve-Path $candidates[0].FullName -Relative)
}

# Use NUL-delimited output (`-z`) so a staged path containing a newline
# survives intact instead of being split into two bogus entries. Git
# permits CR/LF in path names. We then reject any path containing CR/LF
# explicitly before further processing — the rest of the script (include
# mask, staged-set membership, error messages) cannot represent CR/LF
# safely, so fail closed in that case.
#
# We MUST capture git's stdout as raw bytes, not via `&` invocation:
# PowerShell's native-command capture is line-oriented and splits on
# newlines before we can split on NUL, so a `\n` inside a single staged
# path would corrupt the array (one logical path becomes two array
# entries) and the CR/LF check below would not see it. Redirect to a
# temp file via `Start-Process`, then read the file as bytes — that
# preserves NUL terminators and embedded newlines verbatim.
$diffTempFile = Join-Path ([IO.Path]::GetTempPath()) "precommit-inspect-diff-$([Guid]::NewGuid()).bin"
try {
    $proc = Start-Process -FilePath 'git' `
        -ArgumentList @('diff','--cached','-z','--name-only','--diff-filter=ACMR') `
        -NoNewWindow -Wait -PassThru `
        -RedirectStandardOutput $diffTempFile
    if ($proc.ExitCode -ne 0) {
        Write-Host "pre-commit: 'git diff --cached -z' failed (exit $($proc.ExitCode)); skipping inspection." -ForegroundColor Red
        exit 1
    }
    $bytes = if (Test-Path $diffTempFile) { [System.IO.File]::ReadAllBytes($diffTempFile) } else { [byte[]]@() }
} finally {
    if (Test-Path $diffTempFile) { Remove-Item $diffTempFile -Force -ErrorAction SilentlyContinue }
}
$diffText = if ($bytes.Length -gt 0) { [System.Text.Encoding]::UTF8.GetString($bytes) } else { '' }
# `-z` is terminator-style (trailing NUL after every record), so the last
# split element is the empty string; drop empties.
$stagedRaw = if ($diffText) { $diffText -split "`0" | Where-Object { $_ -ne '' } } else { @() }
$stagedFiles = @($stagedRaw | Where-Object { $_ -like '*.cs' })

$badNewline = @($stagedFiles | Where-Object { $_ -match "[`r`n]" })
if ($badNewline.Count -gt 0) {
    Write-Host ""
    Write-Host "pre-commit: refusing to inspect — staged filename contains CR/LF, which cannot be safely represented in the include mask:" -ForegroundColor Red
    $badNewline | ForEach-Object {
        # Render the offending path as a literal escape so the CR/LF doesn't
        # corrupt the terminal output itself.
        $escaped = ($_ -replace "`r",'\r') -replace "`n",'\n'
        Write-Host "  $escaped" -ForegroundColor Red
    }
    Write-Host ""
    Write-Host "  Rename the file (or commit it under a different name) and re-stage." -ForegroundColor Yellow
    Write-Host "  Bypass in an emergency with: git commit --no-verify" -ForegroundColor Yellow
    exit 1
}

if (-not $stagedFiles) {
    Write-Host "pre-commit: no staged .cs files - skipping inspection." -ForegroundColor DarkGray
    exit 0
}

# Use case-sensitive comparisons on POSIX filesystems (Linux/macOS) where
# Foo.cs and foo.cs are distinct files. Windows/NTFS is case-insensitive.
$pathComparer = if ($IsWindows) { [StringComparer]::OrdinalIgnoreCase } else { [StringComparer]::Ordinal }

function Ensure-Jb {
    # Prefer the manifest-pinned local tool (`dotnet jb`) over a globally-
    # installed `jb`, so the gate runs the exact version recorded in
    # .config/dotnet-tools.json. Returns a hashtable describing how to invoke
    # the tool: @{ Command = 'dotnet'|'jb'; Prefix = @('jb') | @() }.
    #
    # When a manifest is present the manifest pin is authoritative. If
    # `dotnet` is missing or `dotnet tool restore` fails, we MUST return
    # $null instead of falling through to a globally-installed `jb` —
    # otherwise the gate would silently run a different (likely newer)
    # InspectCode build than CI, defeating the pin. The fail-soft branch
    # below (which fires on $null return) surfaces the error so the
    # developer can fix it deliberately.
    $manifest = Join-Path $repoRoot '.config/dotnet-tools.json'
    if (Test-Path $manifest) {
        if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) {
            Write-Warning "pre-commit: '.config/dotnet-tools.json' exists but 'dotnet' is not on PATH; not falling back to global jb (manifest pin takes precedence)."
            Write-Warning "  Install the .NET SDK from https://aka.ms/dotnet/download and retry."
            return $null
        }
        if (-not $script:JbRestored) {
            & dotnet tool restore 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) {
                Write-Warning "pre-commit: 'dotnet tool restore' failed; not falling back to global jb (manifest pin takes precedence)."
                return $null
            }
            $script:JbRestored = $true
        }
        return @{ Command = 'dotnet'; Prefix = @('jb') }
    }

    # No manifest — fall back to a globally-installed `jb` (legacy / user choice).
    if (Get-Command jb -ErrorAction SilentlyContinue) {
        return @{ Command = 'jb'; Prefix = @() }
    }
    $toolsDir = if ($IsWindows) {
        Join-Path $env:USERPROFILE '.dotnet\tools'
    } else {
        Join-Path $HOME '.dotnet/tools'
    }
    $jbBin = Join-Path $toolsDir $(if ($IsWindows) { 'jb.exe' } else { 'jb' })
    if (Test-Path $jbBin) {
        $env:PATH = "$toolsDir$([IO.Path]::PathSeparator)$env:PATH"
        if (Get-Command jb -ErrorAction SilentlyContinue) {
            return @{ Command = 'jb'; Prefix = @() }
        }
    }
    return $null
}

$jb = Ensure-Jb
if ($null -eq $jb) {
    if ($SkipAutoInstall) {
        Write-Warning "pre-commit: 'jb' not available and -SkipAutoInstall set; skipping inspection."
        exit 0
    }
    if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) {
        Write-Warning "pre-commit: neither 'jb' nor 'dotnet' on PATH; skipping inspection."
        Write-Warning "Install the .NET SDK and run 'dotnet tool restore' from the repo root to enable."
        exit 0
    }

    # If a manifest exists, the pinned tool is the source of truth. Falling
    # back to a global install would silently swap the developer onto a
    # different (likely newer) InspectCode build than CI, defeating the
    # whole point of pinning. Fail-soft (skip) and surface the restore
    # error so the developer can fix it deliberately.
    $manifest = Join-Path $repoRoot '.config/dotnet-tools.json'
    if (Test-Path $manifest) {
        Write-Warning "pre-commit: tool manifest exists at .config/dotnet-tools.json but 'dotnet tool restore' failed."
        Write-Warning "  Not falling back to a global install — that would diverge from the pinned version used by CI."
        Write-Warning "  Run manually to diagnose: dotnet tool restore"
        Write-Warning "  Bypass in an emergency with: git commit --no-verify"
        exit 0
    }

    # No manifest + dotnet present — last-resort one-time global install.
    # The manifest path above is the preferred path; this branch only fires
    # in repos that haven't (yet) added .config/dotnet-tools.json.
    Write-Host "pre-commit: 'jb' not found and no tool manifest; installing JetBrains.ReSharper.GlobalTools (one-time)..." -ForegroundColor Yellow
    & dotnet tool install -g JetBrains.ReSharper.GlobalTools 2>&1 | Out-Host
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "pre-commit: auto-install failed; skipping inspection."
        Write-Warning "Run manually: dotnet tool install -g JetBrains.ReSharper.GlobalTools"
        exit 0
    }
    $jb = Ensure-Jb
    if ($null -eq $jb) {
        Write-Warning "pre-commit: 'jb' still not available after install; skipping inspection."
        Write-Warning "Add `$HOME/.dotnet/tools (or %USERPROFILE%\.dotnet\tools) to PATH and retry."
        exit 0
    }
    Write-Host "pre-commit: jb installed." -ForegroundColor Green
}

Write-Host "pre-commit: inspecting $($stagedFiles.Count) staged .cs file(s)..." -ForegroundColor Cyan

# The hook must inspect the exact content being committed (the index), not
# the working tree. If a developer has unstaged edits in a staged file, a
# working-tree inspection would either fail the commit on code that is not
# being committed, or — worse — pass after an unstaged fix while committing
# the still-broken staged version.
#
# So save unstaged changes to tracked files as a binary patch, make the
# working tree match the index for the inspection, then re-apply the patch.
# This replaces `git stash --keep-index`, whose pop can conflict on a line
# that is both staged and edited again, leaving conflict markers and an
# unmerged index. The index is never touched, and if the patch can't be
# re-applied the commit is aborted with the patch file kept for recovery.
# Untracked files are left in place.

# Helper invoked before every `exit` below and from the `finally` block.
# Re-applies the saved unstaged changes. Idempotent. If the patch doesn't
# apply cleanly, the commit is aborted and the patch file is kept, so no work
# is lost.
function Restore-WorkingTree {
    if (-not $script:stashed) { return }
    $script:stashed = $false
    & git apply --binary --whitespace=nowarn -- $script:patchPath 2>$null | Out-Null
    if ($LASTEXITCODE -ne 0) {
        Write-Host ""
        Write-Host "pre-commit: could not re-apply your unstaged changes; the commit is aborted." -ForegroundColor Red
        Write-Host "  They are saved in: $($script:patchPath)" -ForegroundColor Yellow
        Write-Host "  Restore them with: git apply --binary `"$($script:patchPath)`"" -ForegroundColor Yellow
        exit 1
    }
    Remove-Item $script:patchPath -Force -ErrorAction SilentlyContinue
}

$script:patchPath = $null
$script:stashed = $false
$patchPath = Join-Path ([IO.Path]::GetTempPath()) "precommit-inspect-$([Guid]::NewGuid()).patch"
& git diff --binary --no-color --no-ext-diff "--output=$patchPath" 2>$null | Out-Null
if ($LASTEXITCODE -ne 0) {
    Remove-Item $patchPath -Force -ErrorAction SilentlyContinue
    Write-Warning "pre-commit: could not save unstaged changes (git diff exit $LASTEXITCODE); skipping inspection."
    Write-Warning "  Bypass in an emergency with: git commit --no-verify"
    exit 0
}
if ((Test-Path $patchPath) -and (Get-Item $patchPath).Length -gt 0) {
    $script:patchPath = $patchPath
    & git checkout --quiet -- . 2>$null | Out-Null
    $checkoutExit = $LASTEXITCODE
    $script:stashed = $true
    if ($checkoutExit -ne 0) {
        # Put back whatever was reset, then skip: inspecting a half-reset
        # tree could judge code that isn't being committed.
        Restore-WorkingTree
        Write-Warning "pre-commit: could not reset the working tree to the index (exit $checkoutExit); skipping inspection."
        exit 0
    }
} else {
    Remove-Item $patchPath -Force -ErrorAction SilentlyContinue
}

$reportPath = Join-Path ([IO.Path]::GetTempPath()) "precommit-inspect-$([Guid]::NewGuid()).sarif"
# Mirror to $script: so Remove-Report (which references $script:reportPath) can
# actually find and delete the temp SARIF file on every exit path. Without this
# the function's $script:reportPath would be $null and the temp file would leak.
$script:reportPath = $reportPath


# Everything from here on runs with the developer's unstaged work set aside.
# The explicit Restore-WorkingTree / Remove-Report calls before each `exit`
# handle the expected paths; this try/finally also re-applies it when a
# terminating error or an interrupted inspection (Ctrl+C) ends the script
# early. Restore-WorkingTree is idempotent, so running it twice is safe.
try {

# --include uses file-name wildcards; we use **/<leaf> so patterns match the
# solution layout. The mask is semicolon-delimited and InspectCode interprets
# `*`, `?`, `[`, `]` as wildcard metacharacters. A basename containing any of
# these would either split into bogus masks (`;`) or be interpreted as a
# pattern rather than a literal — so InspectCode could end up inspecting a
# *different* file that happens to match the pattern and skip the staged one,
# letting warnings through. Git permits all of these characters in path
# names; fail closed (don't try to be clever) when a staged basename
# contains one we can't escape.
$badSep = @($stagedFiles | Where-Object { (Split-Path $_ -Leaf) -match '[;*?\[\]]' })
if ($badSep.Count -gt 0) {
    Restore-WorkingTree
    Write-Host ""
    Write-Host "pre-commit: refusing to inspect — staged filename contains InspectCode --include metacharacters (;, *, ?, [, ]):" -ForegroundColor Red
    $badSep | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
    Write-Host ""
    Write-Host "  Rename the file (or commit it under a different name) and re-stage." -ForegroundColor Yellow
    Write-Host "  Bypass in an emergency with: git commit --no-verify" -ForegroundColor Yellow
    exit 1
}
# De-duplicate leaf basenames with the same comparer used for $stagedSet
# ($pathComparer). PowerShell's default `Sort-Object -Unique` is case-
# insensitive on every platform, but on POSIX filesystems Foo.cs and foo.cs
# are distinct files — using the default comparer there would collapse the
# two leaves into one mask and silently skip one of the files.
$leafSet = [System.Collections.Generic.HashSet[string]]::new($pathComparer)
$includeMaskParts = New-Object System.Collections.Generic.List[string]
foreach ($f in $stagedFiles) {
    $leaf = Split-Path $f -Leaf
    if ($leafSet.Add($leaf)) {
        [void]$includeMaskParts.Add("**/$leaf")
    }
}
$includeMask = $includeMaskParts -join ';'

$jbArgs = @(
    'inspectcode',
    $Solution,
    "--output=$reportPath",
    # InspectCode defaults to XML regardless of output filename — the .sarif
    # extension does NOT auto-select format. Without --format=Sarif the
    # downstream ConvertFrom-Json parse blows up on XML output.
    '--format=Sarif',
    "--include=$includeMask",
    '--no-build',
    # Report absolute paths: by default InspectCode reports paths relative to
    # the solution, which don't match the repo-relative staged files when the
    # solution lives under src/. Normalize-SarifUri strips the repo root.
    '--absolute-paths',
    '--verbosity=WARN'
)

$sw = [Diagnostics.Stopwatch]::StartNew()
$invokeArgs = $jb.Prefix + $jbArgs
& $jb.Command @invokeArgs | Out-Null
$jbExit = $LASTEXITCODE
$sw.Stop()
Write-Host "pre-commit: inspection finished in $([int]$sw.Elapsed.TotalSeconds)s." -ForegroundColor DarkGray

# Helper so the temp SARIF file is removed on every exit path — success,
# parse error, jb failure, or missing report. PowerShell `exit` skips
# enclosing `finally` blocks, so we explicitly cleanup before each `exit`.
# Also re-applies any unstaged changes saved earlier, since every
# `Remove-Report` site is downstream of that point.
function Remove-Report {
    if ($script:reportPath -and (Test-Path $script:reportPath)) {
        Remove-Item $script:reportPath -Force -ErrorAction SilentlyContinue
    }
    Restore-WorkingTree
}

# Build a copy/paste-safe rerun command. Quote any arg that contains whitespace
# or shell metacharacters so the temp SARIF path (and any other surprising
# value) round-trips correctly.
function Format-ShellArg {
    param([Parameter(Mandatory)][string]$Value)
    # Quote any value containing whitespace or shell metacharacters so the
    # temp SARIF path (and other surprising values) round-trip correctly.
    # Build the metachar list in a char-class via [regex] to avoid quote-
    # escaping headaches inside a PowerShell string literal.
    $needsQuoting = [regex]::IsMatch($Value, '[\s"\\$`!()*?\[\]{}|<>;&#~'']')
    if (-not $needsQuoting) { return $Value }
    # Prefer single quotes; if the value contains one, fall back to double
    # quoting with backtick-escaped specials.
    if ($Value -notmatch "'") { return "'" + $Value + "'" }
    return '"' + ($Value -replace '([\\"`$])','`$1') + '"'
}
$rerunParts = @($jb.Command) + $jb.Prefix + $jbArgs
$rerunCmd = ($rerunParts | ForEach-Object { Format-ShellArg $_ }) -join ' '

if ($jbExit -ne 0) {
    Remove-Report
    Write-Host "" -ForegroundColor Red
    Write-Host "pre-commit: '$($jb.Command) $($jb.Prefix -join ' ') inspectcode' exited with code $jbExit (restore/build/tool failure)." -ForegroundColor Red
    Write-Host "  Re-run manually to see the full output:" -ForegroundColor Yellow
    Write-Host "    $rerunCmd" -ForegroundColor Yellow
    Write-Host "  Bypass with: git commit --no-verify" -ForegroundColor Yellow
    exit 1
}

if (-not (Test-Path $reportPath)) {
    # No report produced — nothing to clean up, but call Remove-Report for
    # symmetry in case a partial file exists.
    Remove-Report
    Write-Host "pre-commit: 'jb inspectcode' returned 0 but produced no report at $reportPath." -ForegroundColor Red
    Write-Host "  This usually means the include mask matched no files in the solution." -ForegroundColor Yellow
    Write-Host "  Bypass with: git commit --no-verify" -ForegroundColor Yellow
    exit 1
}

$stagedSet = [System.Collections.Generic.HashSet[string]]::new($pathComparer)
$stagedFiles | ForEach-Object { [void]$stagedSet.Add(($_ -replace '\\', '/')) }

try {
    $sarif = Get-Content $reportPath -Raw | ConvertFrom-Json
} catch {
    Remove-Report
    Write-Host "pre-commit: failed to parse SARIF report at ${reportPath}: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
Remove-Report

# Normalize IgnoredRules: trim, drop empties, and split on commas in case a
# single comma-separated string was passed (e.g., `-IgnoredRules "IDE0005, CA1822"`).
# Without this, callers passing a CSV value would never match because the leading
# space (or the bare comma) would prevent equality with SARIF rule IDs.
$ignoredRulesNormalized = @(
    $IgnoredRules |
        Where-Object { $_ -ne $null } |
        ForEach-Object { $_ -split ',' } |
        ForEach-Object { $_.Trim() } |
        Where-Object   { $_ -ne '' }
)

$results = @($sarif.runs[0].results | Where-Object {
        $_.level -in @('warning', 'error') -and
        $_.ruleId -notin $ignoredRulesNormalized
    })

# SARIF artifactLocation.uri can be:
#   - repo-relative POSIX path (the common case from `jb inspectcode`)
#   - absolute path (Windows or POSIX)
#   - file:// or file:/// URI
#   - './'-prefixed repo-relative path
# Normalize all of these to repo-relative POSIX before set membership, otherwise
# real violations in staged files would silently fall through and the gate would
# pass commits it should block.
$repoRootPosix = ($repoRoot -replace '\\', '/').TrimEnd('/')
function Normalize-SarifUri {
    param([Parameter(Mandatory)][string]$Uri)
    $u = $Uri
    # file:// URIs need [System.Uri] parsing to handle Windows-form
    # `file:///C:/repo/...` correctly. A naive `^file:/{2,3}` -> '/'
    # replace would yield '/C:/repo/...' which would never match
    # $repoRootPosix on Windows. [System.Uri].LocalPath also handles
    # percent-decoding for us.
    if ($u -match '^file:') {
        try {
            $u = ([System.Uri]$u).LocalPath
        } catch {
            $u = $u -replace '^file:/{2,3}', ''
            $u = [System.Uri]::UnescapeDataString($u)
        }
    } else {
        # Non-file SARIF URIs are still URIs — relative paths containing
        # spaces or other URI-reserved characters are percent-encoded
        # (e.g. `src/My%20File.cs`). The staged set stores raw git paths,
        # so without decoding here those findings would never match and
        # the gate would let blocking warnings through.
        try {
            $u = [System.Uri]::UnescapeDataString($u)
        } catch {
            # Leave $u as-is on the (very unlikely) decode failure;
            # downstream membership check just won't match.
        }
    }
    $u = $u -replace '\\', '/'
    if ($u -like './*') { $u = $u.Substring(2) }
    # Absolute path inside the repo root → strip prefix (case-insensitive on Windows).
    $cmp = if ($IsWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
    if ($u.StartsWith("$repoRootPosix/", $cmp)) { $u = $u.Substring($repoRootPosix.Length + 1) }
    return $u.TrimStart('/')
}

# Only fail for issues in files that were actually staged (filename-wildcard
# include may match same-named files in other folders).
$failures = @($results | Where-Object {
        $uri = Normalize-SarifUri $_.locations[0].physicalLocation.artifactLocation.uri
        $stagedSet.Contains($uri)
    })

if ($failures.Count -eq 0) {
    Restore-WorkingTree
    Write-Host "pre-commit: no blocking issues in staged files. ✔" -ForegroundColor Green
    exit 0
}

Write-Host ""
Write-Host "pre-commit: $($failures.Count) blocking issue(s) in staged files:" -ForegroundColor Red
Write-Host ""

$failures | Sort-Object { $_.locations[0].physicalLocation.artifactLocation.uri } | ForEach-Object {
    $loc = $_.locations[0].physicalLocation
    $file = $loc.artifactLocation.uri
    $line = $loc.region.startLine
    "  {0}:{1}  [{2}]  {3}" -f $file, $line, $_.ruleId, $_.message.text
} | Write-Host

Write-Host ""
Write-Host "Fix the issues above and re-stage, or bypass with: git commit --no-verify" -ForegroundColor Yellow
Restore-WorkingTree
exit 1
}
finally {
    if ($script:reportPath -and (Test-Path $script:reportPath)) {
        Remove-Item $script:reportPath -Force -ErrorAction SilentlyContinue
    }
    Restore-WorkingTree
}
