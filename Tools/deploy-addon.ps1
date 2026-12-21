<#
    deploy-addon.ps1 - Copy PetStable, with the LibGlass that embed-libglass.ps1 last put in
    Libs\LibGlass-1.0, into the Forever AddOns folder. It says which LibGlass that is, and warns when
    it isn't the pin .pkgmeta has now, or when there is no record of it (#77). It only warns, so a
    library's pull request can be deployed on purpose. A checkout that is itself the deployed addon
    (in the AddOns folder, or linked from it) is refused: it would replace its own files.
#>
param([string]$AddOnsPath = 'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns',
    [string]$Lua = 'C:\Program Files (x86)\Lua\5.1\lua.exe')
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$lib = Join-Path $root 'Libs\LibGlass-1.0'
if (-not (Test-Path -LiteralPath (Join-Path $lib 'LibGlass-1.0.xml'))) { throw 'Run Tools/embed-libglass.ps1 first.' }
$luac = Join-Path (Split-Path -Parent $Lua) 'luac.exe'
foreach ($name in @('Util.lua','Core.lua','Catalog.lua','CatalogData.lua','CatalogReference.lua','CatalogTeachers.lua','CatalogFamilies.lua','CatalogSpells.lua','Sightings.lua','PetState.lua','GuideData.lua','GuideModels.lua','GuideAppearances.lua','GuideUI.lua','UpgradesData.lua','UpgradesUI.lua','PetsUI.lua','Toast.lua','TargetButton.lua','TeacherAlert.lua','UI.lua')) {
    & $luac -p (Join-Path $root $name)
    if ($LASTEXITCODE -ne 0) { throw "Invalid Lua: $name" }
}
if (-not (Test-Path -LiteralPath $AddOnsPath)) { throw 'AddOns directory does not exist.' }
$dest = Join-Path $AddOnsPath 'PetStable'
$libDest = Join-Path $dest 'Libs\LibGlass-1.0'
# The library deployed before is deleted below: never when it's the one to copy. A file put in one
# folder shows up in the other when they are the same, whatever the paths or links say.
if (Test-Path -LiteralPath $libDest) {
    $name = 'same-folder-' + [guid]::NewGuid().ToString('N')
    $mark = Join-Path $libDest $name
    New-Item -ItemType File -Path $mark | Out-Null
    try { $same = Test-Path -LiteralPath (Join-Path $lib $name) } finally { Remove-Item -LiteralPath $mark -Force }
    if ($same) { throw "$dest is this checkout: there is nothing to deploy." }
}
. (Join-Path $PSScriptRoot 'LibGlassSource.ps1')
Write-LibGlassSource $root
New-Item -ItemType Directory -Path (Join-Path $dest 'Libs') -Force | Out-Null
# Replaced, not merged: another LibGlass version's files must not stay beside this one's (#77).
if (Test-Path -LiteralPath $libDest) { Remove-Item -LiteralPath $libDest -Recurse -Force }
Copy-Item -LiteralPath $lib -Destination $libDest -Recurse
foreach ($name in @('Util.lua','Core.lua','Catalog.lua','CatalogData.lua','CatalogReference.lua','CatalogTeachers.lua','CatalogFamilies.lua','CatalogSpells.lua','Sightings.lua','PetState.lua','GuideData.lua','GuideModels.lua','GuideAppearances.lua','GuideUI.lua','UpgradesData.lua','UpgradesUI.lua','PetsUI.lua','Toast.lua','TargetButton.lua','TeacherAlert.lua','UI.lua')) {
    Copy-Item -LiteralPath (Join-Path $root $name) -Destination (Join-Path $dest $name) -Force
}
# The repo TOC keeps the packager token; the deployed copy says dev, so the client never shows the token.
(Get-Content -LiteralPath (Join-Path $root 'PetStable.toc') -Raw) -replace '## Version: @project-version@', '## Version: dev' |
    Set-Content -LiteralPath (Join-Path $dest 'PetStable.toc') -NoNewline
Write-Host 'Deployed PetStable. In game: /reload, then /petstable.'
