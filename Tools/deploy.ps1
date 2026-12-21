<#
    deploy.ps1 - Deploy the developer probe, PetStableProbe, into the Forever AddOns folder.
    (The addon has its own Tools\deploy-addon.ps1.)

    PetStableProbe is a ForeverProbe module, so ForeverProbe's own deploy.ps1 -Module does it
    (#75), from its checkout ($env:FOREVERPROBE, else ..\ForeverProbe): the host, then the module,
    after checking it (its TOC's files, luac -p, the ForeverProbe dependency). A refused module
    copies nothing, the host included. The module's globals are linted (warnings only), its copied
    TOC gets ## X-FP-Commit, and files its TOC no longer lists are removed there.

        pwsh Tools/deploy.ps1 -Probe
        pwsh Tools/deploy.ps1 -Probe -AddOnsPath 'D:\WoW\Interface\AddOns'
#>
param(
    [switch]$Probe,
    [string]$AddOnsPath = 'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns',
    [string]$Lua = 'C:\Program Files (x86)\Lua\5.1\lua.exe'
)
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
if (-not $Probe) { throw 'This deploys only the developer probe: use -Probe explicitly (the addon is Tools/deploy-addon.ps1).' }
if (-not (Test-Path -LiteralPath $AddOnsPath -PathType Container)) { throw "AddOns directory not found: $AddOnsPath" }
$hostRoot = if ($env:FOREVERPROBE) { $env:FOREVERPROBE } else { Join-Path (Split-Path -Parent $repoRoot) 'ForeverProbe' }
$hostDeploy = Join-Path $hostRoot 'Tools\deploy.ps1'
if (-not (Test-Path -LiteralPath $hostDeploy -PathType Leaf)) { throw "ForeverProbe checkout not found at $hostRoot" }
# A checkout from before ForeverProbe#47 has no -Module: a script without that parameter can take
# the argument as a stray one, deploy only the host and exit 0.
if (-not (Get-Command -Name $hostDeploy).Parameters.ContainsKey('Module')) {
    throw "ForeverProbe at $hostRoot has no deploy.ps1 -Module (ForeverProbe#47): update that checkout."
}
# Without luac.exe, ForeverProbe skips the syntax check and deploys anyway. This repo requires it.
$luac = Join-Path (Split-Path -Parent $Lua) 'luac.exe'
if (-not (Test-Path -LiteralPath $luac -PathType Leaf)) { throw "luac.exe not found at ${luac}: the probe's syntax can't be checked, so nothing was deployed." }
& pwsh -NoProfile -File $hostDeploy -AddOnsPath $AddOnsPath -Lua $Lua -Module (Join-Path $repoRoot 'Tools\PetStableProbe')
if ($LASTEXITCODE -ne 0) { throw "ForeverProbe's deploy refused or failed (above); PetStableProbe was not deployed." }
Write-Host 'In game: /reload, then /fp steps ps discover for creature observations.'
Write-Host 'If a procedure is already running, use /fp steps show to resume it instead of starting another.'
