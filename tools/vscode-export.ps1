<#
.SYNOPSIS
    Captures the VS Code setup of THIS machine into the repo (configs/vscode).
.DESCRIPTION
    Copies settings.json, keybindings.json, snippets and the extension list. Files that are already
    links (managed by the repo) are skipped. Review with `git diff`, then commit.
#>
$ErrorActionPreference = "Stop"
. (Join-Path (Join-Path (Split-Path $PSScriptRoot -Parent) "lib") "common.ps1")

$dest    = Join-Path $script:ConfigDir "vscode"
$userDir = Get-VSCodeUserDir
New-Item -ItemType Directory -Path (Join-Path $dest "snippets") -Force | Out-Null

function Copy-FromVSCode($From, $To) {
    $item = Get-Item $From -Force -ErrorAction SilentlyContinue
    if (-not $item) { Write-Info "No $(Split-Path $From -Leaf) found in $userDir, skipping."; return }
    if ($item.LinkType -eq "SymbolicLink") { Write-Info "Skipping $($item.Name): already a link (managed by the repo)."; return }
    Copy-Item $From $To -Force
    Write-Info "Captured $($item.Name)"
}

Write-Headline "Capturing VS Code settings from $userDir"
Copy-FromVSCode (Join-Path $userDir "settings.json")    (Join-Path $dest "settings.json")
Copy-FromVSCode (Join-Path $userDir "keybindings.json") (Join-Path $dest "keybindings.json")

$snippets = Join-Path $userDir "snippets"
if (Test-Path $snippets) {
    Get-ChildItem $snippets -File | Where-Object { $_.Extension -in ".json", ".code-snippets" } | ForEach-Object {
        Copy-FromVSCode $_.FullName (Join-Path (Join-Path $dest "snippets") $_.Name)
    }
}

$cli = Find-VSCodeCli
if ($cli) {
    $ErrorActionPreference = "Continue"
    $extensions = @(& $cli --list-extensions 2>$null | Where-Object { $_ } | Sort-Object { $_.ToLower() })
    if ($LASTEXITCODE -ne 0) { throw "Could not list the installed extensions." }

    # Extensions shipped as .vsix (configs/vscode/vsix) are not on the Marketplace: keep them out of the list
    $localIds = @()
    $vsixDir = Join-Path $dest "vsix"
    if (Test-Path $vsixDir) {
        foreach ($vsix in Get-ChildItem $vsixDir -Filter "*.vsix" -File) {
            $id = Get-VsixExtensionId $vsix.FullName
            $localIds += $id.ToLower()
            Write-Info "Not listing $id (shipped as $($vsix.Name))"
        }
    }
    $extensions = @($extensions | Where-Object { $localIds -notcontains $_.ToLower() })
    $lines = @(
        "# VS Code extensions - one ID (publisher.name) per line, '#' starts a comment.",
        "# Installed by install.sh / install.ps1; pin a version with publisher.name@1.2.3.",
        "# Regenerated from the installed extensions by tools/vscode-export.sh"
    ) + $extensions
    # UTF-8 without BOM and LF endings, like the rest of the repo
    [IO.File]::WriteAllText((Join-Path $dest "extensions.txt"), (($lines -join "`n") + "`n"), (New-Object Text.UTF8Encoding($false)))
    Write-Info "Captured $($extensions.Count) extension(s)"
} else {
    Write-Warn "VS Code CLI ('code') not found - extension list not updated."
}

Write-Headline "Done. Review with 'git diff' and commit when happy."
