<#
    LibGlassSource.ps1 - Which LibGlass is embedded in Libs\LibGlass-1.0, and is it the .pkgmeta
    pin? Dot-sourced by embed-libglass.ps1, which writes the record, and deploy-addon.ps1 (#77).

    The record is Libs\LibGlass-1.0.source.json, beside the library: git-ignored, never deployed
    (deploy-addon.ps1 copies the library's folder only) and never packaged (the packager leaves out
    every file git doesn't track). It holds the checkout's path, commit and tags, whether it had
    uncommitted changes, and a hash of the embedded files. A library that no longer has that hash
    isn't the one the record describes.
#>

# The library's pin in .pkgmeta, as the packager reads it: { Kind = tag or commit; Value }, or $null.
function Get-LibGlassPin([string]$Root) {
    $inside = $false
    foreach ($line in Get-Content -LiteralPath (Join-Path $Root '.pkgmeta')) {
        if ($line -match '^\s{0,2}[^\s#]') { $inside = $line -match '^  Libs/LibGlass-1\.0:\s*$'; continue }
        if ($inside -and $line -match '^\s{4,}(tag|commit):\s*(\S+)\s*$') { return @{ Kind = $Matches[1]; Value = $Matches[2] } }
    }
}

# One hash for a folder: each file's relative path and content.
function Get-FolderHash([string]$Dir) {
    $full = (Resolve-Path -LiteralPath $Dir).ProviderPath
    $lines = @(Get-ChildItem -LiteralPath $full -Recurse -File -Force |
        ForEach-Object { $_.FullName.Substring($full.Length).Replace('\', '/') + ' ' + (Get-FileHash -LiteralPath $_.FullName).Hash })
    [Array]::Sort($lines, [StringComparer]::Ordinal)
    $bytes = [Text.Encoding]::UTF8.GetBytes($lines -join "`n")
    [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes))
}

# What a checkout is now. The commit is $null when the folder isn't the top of a git checkout (git
# would answer for a repo around it).
function Get-CheckoutState([string]$Dir) {
    $state = [ordered]@{ source = $Dir; commit = $null; tags = @(); dirty = $false }
    $prefix = git -C $Dir rev-parse --show-prefix 2>$null
    if ($LASTEXITCODE -eq 0 -and -not $prefix) {
        $commit = git -C $Dir rev-parse --verify --quiet HEAD 2>$null
        if ($LASTEXITCODE -eq 0) {
            $state.commit = "$commit"
            # for-each-ref, not git tag: one name per line, whatever column.tag says.
            $state.tags = @(git -C $Dir for-each-ref --points-at HEAD '--format=%(refname:strip=2)' refs/tags)
            $state.dirty = [bool](git -C $Dir status --porcelain)
        }
    }
    $state
}

# Says which LibGlass is embedded, and warns when it isn't the pin .pkgmeta has now, or when nothing
# says. It never stops the caller: deploying a library's pull request on purpose must work.
function Write-LibGlassSource([string]$Root) {
    $back = 'Tools/embed-libglass.ps1 with no argument, and LIBGLASS not set, embeds the pin.'
    $pin = Get-LibGlassPin $Root
    $pinName = if ($pin) { "the .pkgmeta pin ($($pin.Value))" } else { 'a .pkgmeta pin (it has none)' }
    $record = $null
    try { $record = Get-Content -Raw -LiteralPath (Join-Path $Root 'Libs\LibGlass-1.0.source.json') -ErrorAction Stop | ConvertFrom-Json } catch { }
    if (-not $record -or $record.files -ne (Get-FolderHash (Join-Path $Root 'Libs\LibGlass-1.0'))) {
        $why = if ($record) { 'its files changed since the embed' } else { 'no record of its embed' }
        Write-Host "WARNING: unknown LibGlass in Libs\LibGlass-1.0 ($why): it may not be $pinName. $back" -ForegroundColor Yellow
        return
    }
    $name = if ($record.commit) { $record.commit.Substring(0, 7) } else { 'at no known commit' }
    if ($record.tags) { $name += " ($($record.tags -join ', '))" }
    if ($record.dirty) { $name += ' with uncommitted changes' }
    $isPin = $pin -and $record.commit -and -not $record.dirty -and
        $(if ($pin.Kind -eq 'tag') { @($record.tags) -ccontains $pin.Value } else { $record.commit -eq $pin.Value })
    if ($isPin) {
        Write-Host "LibGlass $name, $pinName, from $($record.source)"
    } else {
        Write-Host "WARNING: LibGlass $name isn't $pinName. It came from $($record.source). $back" -ForegroundColor Yellow
    }
}
