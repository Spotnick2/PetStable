param([string]$Lua = 'C:\Program Files (x86)\Lua\5.1\lua.exe')
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$testRoot = Join-Path $repoRoot ('.test-output\deploy-' + [guid]::NewGuid().ToString('N'))
$hostTools = Join-Path $testRoot 'host\Tools'
$addons = Join-Path $testRoot 'AddOns'
$previousHost = $env:FOREVERPROBE
try {
    New-Item -ItemType Directory -Path $hostTools,$addons -Force | Out-Null
    $env:FOREVERPROBE = Split-Path -Parent $hostTools
    $fakeDeploy = Join-Path $hostTools 'deploy.ps1'
    $received = Join-Path $testRoot 'received.json'
    $module = Join-Path $repoRoot 'Tools\PetStableProbe'
    # Each fake host records what it was given, then exits: ForeverProbe's own deploy.ps1 does the
    # copying (#75), so what the script must get right is the call and what it does with a failure.
    $record = "@{ AddOnsPath = `$AddOnsPath; Lua = `$Lua; Module = `$Module } | ConvertTo-Json | Set-Content -LiteralPath '$received'"
    $deploy = Join-Path $repoRoot 'Tools\deploy.ps1'
    Set-Content -LiteralPath $fakeDeploy -Value "param(`$AddOnsPath, `$Lua, `$Module)`n$record`nexit 0"
    & pwsh -NoProfile -File $deploy -AddOnsPath $addons -Lua $Lua *> $null
    if ($LASTEXITCODE -eq 0 -or (Test-Path -LiteralPath $received)) { throw 'Deployment must require -Probe.' }
    & pwsh -NoProfile -File $deploy -Probe -AddOnsPath $addons -Lua $Lua *> $null
    if ($LASTEXITCODE -ne 0) { throw 'Successful host deployment must succeed.' }
    if (-not (Test-Path -LiteralPath $received)) { throw 'Host did not run.' }
    $given = Get-Content -Raw -LiteralPath $received | ConvertFrom-Json
    if ($given.Module -ne $module) { throw "The host must be given the module, not '$($given.Module)'." }
    if ($given.AddOnsPath -ne $addons) { throw "The host must be given -AddOnsPath, not '$($given.AddOnsPath)'." }
    if ($given.Lua -ne $Lua) { throw "The host must be given -Lua, not '$($given.Lua)'." }
    Remove-Item -LiteralPath $received
    Set-Content -LiteralPath $fakeDeploy -Value "param(`$AddOnsPath, `$Lua, `$Module)`n$record`nexit 7"
    & pwsh -NoProfile -File $deploy -Probe -AddOnsPath $addons -Lua $Lua *> $null
    if ($LASTEXITCODE -eq 0) { throw 'Failed host deployment must fail the operation.' }
    if (-not (Test-Path -LiteralPath $received)) { throw 'The failing host did not run.' }
    Remove-Item -LiteralPath $received
    # A host from before ForeverProbe#47: given -Module anyway, it would deploy only itself and exit 0.
    Set-Content -LiteralPath $fakeDeploy -Value "param(`$AddOnsPath, `$Lua)`n$record`nexit 0"
    & pwsh -NoProfile -File $deploy -Probe -AddOnsPath $addons -Lua $Lua *> $null
    if ($LASTEXITCODE -eq 0 -or (Test-Path -LiteralPath $received)) { throw 'A host without -Module must be refused before it runs.' }
    Write-Host 'PASS: probe deployment opt-in, the call to the host, host failure, and a host without -Module'
    # The real host, when its checkout is there: the module arrives whole, its TOC stamped.
    $realHost = if ($previousHost) { $previousHost } else { Join-Path (Split-Path -Parent $repoRoot) 'ForeverProbe' }
    if (Test-Path -LiteralPath (Join-Path $realHost 'Tools\deploy.ps1')) {
        $env:FOREVERPROBE = $realHost
        & pwsh -NoProfile -File $deploy -Probe -AddOnsPath $addons -Lua $Lua
        if ($LASTEXITCODE -ne 0) { throw 'ForeverProbe refused PetStableProbe.' }
        $target = Join-Path $addons 'PetStableProbe'
        $scripts = @(Get-ChildItem -LiteralPath $module -Filter '*.lua' -File)
        if (-not $scripts.Count) { throw 'PetStableProbe has no Lua files.' }
        foreach ($file in $scripts) {
            $copy = Join-Path $target $file.Name
            if (-not (Test-Path -LiteralPath $copy)) { throw "Not deployed (missing from its TOC?): $($file.Name)" }
            if ((Get-FileHash -LiteralPath $file.FullName).Hash -ne (Get-FileHash -LiteralPath $copy).Hash) { throw "Deployed file differs: $($file.Name)" }
        }
        if ((Get-Content -LiteralPath (Join-Path $target 'PetStableProbe.toc') -Raw) -notmatch '(?m)^## X-FP-Commit: \S') { throw 'The deployed TOC must have ## X-FP-Commit.' }
        if (-not (Test-Path -LiteralPath (Join-Path $addons 'ForeverProbe\ForeverProbe.toc'))) { throw 'The host must be deployed with the module.' }
        Write-Host 'PASS: the real ForeverProbe deploys itself and the whole module'
    } else {
        Write-Host "SKIPPED: the real probe deployment (no ForeverProbe checkout at $realHost)" -ForegroundColor Yellow
    }
    $player = Join-Path $addons 'PetStable'
    $stale = Join-Path $player 'Libs\LibGlass-1.0\Media\of_another_version.tga'
    New-Item -ItemType File -Path $stale -Force | Out-Null
    & pwsh -NoProfile -File (Join-Path $repoRoot 'Tools\deploy-addon.ps1') -AddOnsPath $addons -Lua $Lua
    if ($LASTEXITCODE -ne 0) { throw 'Player addon deployment failed.' }
    if (Test-Path -LiteralPath $stale) { throw 'Another LibGlass version''s file must not stay in the deployed library.' }
    foreach ($name in @('Util.lua','Core.lua','Catalog.lua','CatalogData.lua','CatalogReference.lua','CatalogTeachers.lua','CatalogFamilies.lua','CatalogSpells.lua','Sightings.lua','PetState.lua','GuideData.lua','GuideModels.lua','GuideAppearances.lua','GuideUI.lua','UpgradesData.lua','UpgradesUI.lua','PetsUI.lua','Toast.lua','TargetButton.lua','TeacherAlert.lua','UI.lua','Libs\LibGlass-1.0\LibGlass.lua','Libs\LibGlass-1.0\Media\rim_thin.tga')) {
        if ((Get-FileHash -LiteralPath (Join-Path $repoRoot $name)).Hash -ne (Get-FileHash -LiteralPath (Join-Path $player $name)).Hash) {
            throw "Player deployment differs: $name"
        }
    }
    # The TOC is the one file that differs: only its version line, stamped dev.
    $tocSource = Get-Content -LiteralPath (Join-Path $repoRoot 'PetStable.toc') -Raw
    $tocDeployed = Get-Content -LiteralPath (Join-Path $player 'PetStable.toc') -Raw
    if ($tocDeployed -notmatch '(?m)^## Version: dev\r?$') { throw 'Deployed TOC must say ## Version: dev.' }
    if ($tocDeployed -ne ($tocSource -replace '## Version: @project-version@', '## Version: dev')) { throw 'Deployed TOC differs beyond its version line.' }
    if ((Get-Content -LiteralPath (Join-Path $repoRoot 'PetStable.toc') -Raw) -notmatch '@project-version@') { throw 'The repo TOC must keep the packager token.' }
    foreach ($excluded in @('Tools','tests','docs','PetStableProbe.lua','ForeverProbe.lua')) {
        if (Test-Path -LiteralPath (Join-Path $player $excluded)) { throw "Player addon must not include $excluded." }
    }
    # Load the deployed catalog using the actual TOC order, without any game/probe APIs.
    $catalogCheck = Join-Path $testRoot 'catalog.lua'
    Set-Content -LiteralPath $catalogCheck -Value @'
local root=arg[1]:gsub('\\','/')
local ns={}
local count=0
for line in io.lines(root..'/PetStable.toc') do
    if line:match('^Catalog.*%.lua$') or line:match('^Guide.*%.lua$') then
        assert(loadfile(root..'/'..line))('PetStable',ns)
        count=count+1
    end
end
assert(count==10 and ns.Catalog and ns.CatalogData and ns.CreateGuide)
local errors,conflicts=ns.Catalog.Validate(ns.CatalogData)
assert(#errors==0) -- Reference disagreements remain visible, not discarded.
local entries=ns.GuideData.Build(ns.CatalogData)
assert(#entries==808)
'@
    & $Lua $catalogCheck $player
    if ($LASTEXITCODE -ne 0) { throw 'Deployed catalog failed to load and validate.' }
    Write-Host 'PASS: player addon deployment includes embedded media and excludes probes'
} finally {
    $env:FOREVERPROBE = $previousHost
    if (Test-Path -LiteralPath $testRoot) {
        $resolved = (Resolve-Path -LiteralPath $testRoot).ProviderPath
        $allowed = [IO.Path]::GetFullPath((Join-Path $repoRoot '.test-output')) + [IO.Path]::DirectorySeparatorChar
        if (-not $resolved.StartsWith($allowed, [StringComparison]::OrdinalIgnoreCase)) { throw 'Refusing cleanup outside test directory.' }
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
