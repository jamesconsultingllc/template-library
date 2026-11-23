$ErrorActionPreference = 'Stop'
$hook = (Resolve-Path "$PSScriptRoot/../precommit-inspect.ps1").Path
$fixture = New-TemporaryFile
Remove-Item -LiteralPath $fixture.FullName
$root = New-Item -ItemType Directory -Path $fixture.FullName
Push-Location $root
try {
    git init -q
    git config core.hooksPath .no-hooks
    git config diff.noprefix true
    'base' | Set-Content Example.cs
    'original' | Set-Content Local.txt
    'solution' | Set-Content Fixture.sln
    git add -- Example.cs Local.txt Fixture.sln
    git -c commit.gpgsign=false -c user.name=Fixture -c user.email=fixture@example.invalid commit -qm base
    git update-index --assume-unchanged Local.txt
    'private edit' | Set-Content Local.txt
    'staged' | Set-Content Example.cs
    git add -- Example.cs
    'unstaged' | Set-Content Example.cs
    'untracked' | Set-Content Untracked.cs

    $script:observed = [System.Collections.Generic.List[string]]::new()
    function jb {
        $observed.Add((Get-Location).Path)
        $out = ($args -like '--output=*') -replace '^--output=', ''
        if ((Get-Content Example.cs) -ne 'staged' -or (Get-Content Local.txt) -ne 'original' -or
            (Test-Path Untracked.cs) -or (Get-Content (Join-Path $root 'Example.cs')) -ne 'unstaged') {
            throw 'Inspection must read the index without disturbing the working tree.'
        }
        $report = @{ runs = @(@{ results = @() }) }
        $report | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $out
        $global:LASTEXITCODE = 0
    }
    & $hook -SkipAutoInstall
    if ($LASTEXITCODE -ne 0 -or $observed.Count -ne 1 -or (Test-Path -LiteralPath $observed[0]) -or
        (git show :Example.cs) -ne 'staged' -or
        (Get-Content Example.cs) -ne 'unstaged' -or (Get-Content Local.txt) -ne 'private edit' -or
        (Get-Content Untracked.cs) -ne 'untracked') { throw 'The hook changed the checkout or the index.' }
} finally {
    Pop-Location
    Remove-Item -LiteralPath $root.FullName -Recurse -Force
}
