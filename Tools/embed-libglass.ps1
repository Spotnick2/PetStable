<#
    embed-libglass.ps1 - Put LibGlass's shipped files in this checkout's Libs\LibGlass-1.0, where
    the packager puts them. Tools\deploy-addon.ps1 and the tests take the library from there.

    Which LibGlass (#77): the .pkgmeta pin, what the release ships. The shared Use-LibAt.ps1 -Pin
    -KeepSet -PassThru makes a clean cached copy at the pin (References\Tools; wow-dev-tools#79,
    #131), prints its commit, returns its path and sets nothing in the session. $env:LIBGLASS, when
    set, wins, so Use-LibAt.ps1 -Lib LibGlass -PR <n> -Run '<this script>' embeds that pull request.
    If the pin can't be resolved (no network for a pin not cached yet), nothing is embedded.

        pwsh Tools/embed-libglass.ps1                    # the pin
        pwsh Tools/embed-libglass.ps1 -SiblingLibs       # $env:LIBGLASS, else ..\LibGlass, as it is
        pwsh Tools/embed-libglass.ps1 -LibGlass <path>   # that checkout, as it is

    The checkout's own Tools\deploy.ps1 checks it, copies only the shipped files and prints its
    commit. What was embedded before is replaced whole. Libs\LibGlass-1.0.source.json records which
    LibGlass it is (Tools\LibGlassSource.ps1): this script, then every deploy-addon.ps1, says so and
    warns when it isn't the pin.
#>
param([string]$LibGlass, [switch]$SiblingLibs)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'LibGlassSource.ps1')
if ($LibGlass) {
    # A checkout named on purpose.
} elseif ($SiblingLibs) {
    $LibGlass = if ($env:LIBGLASS) { $env:LIBGLASS } else { Join-Path (Split-Path -Parent $root) 'LibGlass' }
} else {
    # Never the sibling silently: if Use-LibAt.ps1 doesn't return LibGlass, stop (GlassPanel#199).
    $useLibAt = 'C:\Projects\WoW\References\Tools\Use-LibAt.ps1'
    if (-not $env:LIBGLASS) { Write-Host 'LibGlass at its .pkgmeta pin (-SiblingLibs for the sibling checkout):' -ForegroundColor Cyan }
    $libs = $null
    try {
        $global:LASTEXITCODE = 0
        $libs = & $useLibAt -Repo $root -Pin -KeepSet -PassThru |
            Where-Object { $_ -is [Collections.IDictionary] } | Select-Object -Last 1
        if ($LASTEXITCODE -ne 0) { $libs = $null }
    } catch {
        Write-Host $_.Exception.Message -ForegroundColor Red
    }
    if (-not ($libs -and $libs['LIBGLASS'])) {
        throw "LibGlass's pin could not be resolved by $useLibAt; nothing was embedded (-SiblingLibs embeds the sibling checkout)."
    }
    $LibGlass = $libs['LIBGLASS']
}
if (-not (Test-Path -LiteralPath (Join-Path $LibGlass 'Tools\deploy.ps1') -PathType Leaf)) { throw "LibGlass checkout not found at $LibGlass" }
$source = (Resolve-Path -LiteralPath $LibGlass).ProviderPath
# Staged first: a checkout its deploy refuses leaves the embedded copy as it was.
$install = Join-Path $root ('.test-output\libglass-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $install -Force | Out-Null
try {
    & pwsh -NoProfile -File (Join-Path $source 'Tools\deploy.ps1') -Addon PetStable -AddOnsPath $install
    $staged = Join-Path $install 'PetStable\Libs\LibGlass-1.0'
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $staged)) { throw 'LibGlass deployment failed; the embedded copy was not touched.' }
    $state = Get-CheckoutState $source
    $state.files = Get-FolderHash $staged
    $embedded = Join-Path $root 'Libs\LibGlass-1.0'
    $record = "$embedded.source.json"
    New-Item -ItemType Directory -Path (Split-Path -Parent $embedded) -Force | Out-Null
    # The record goes first and comes back last: an embed that stops between leaves none, and
    # deploy-addon.ps1 then warns.
    if (Test-Path -LiteralPath $record) { Remove-Item -LiteralPath $record -Force }
    # Replaced, not merged: another LibGlass version's files must not stay beside this one's.
    if (Test-Path -LiteralPath $embedded) { Remove-Item -LiteralPath $embedded -Recurse -Force }
    Copy-Item -LiteralPath $staged -Destination $embedded -Recurse
    $state | ConvertTo-Json | Set-Content -LiteralPath $record
} finally {
    Remove-Item -LiteralPath $install -Recurse -Force
}
Write-Host 'Embedded in Libs\LibGlass-1.0, for deploys and tests until the next embed:'
Write-LibGlassSource $root
