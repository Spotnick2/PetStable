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
    # No luac.exe beside -Lua: ForeverProbe would skip its syntax check and deploy anyway.
    Set-Content -LiteralPath $fakeDeploy -Value "param(`$AddOnsPath, `$Lua, `$Module)`n$record`nexit 0"
    & pwsh -NoProfile -File $deploy -Probe -AddOnsPath $addons -Lua (Join-Path $testRoot 'no-compiler\lua.exe') *> $null
    if ($LASTEXITCODE -eq 0 -or (Test-Path -LiteralPath $received)) { throw 'A missing luac.exe must stop the deployment before the host runs.' }
    Write-Host 'PASS: probe deployment opt-in, the call to the host, host failure, a host without -Module, and no luac'
    # The real host, when its checkout is there: the module arrives whole, its TOC stamped with this
    # repo's commit. From a copy, since its deploy deletes luac.out in its own folder and a test
    # writes nothing in another repo. Its lint is skipped there: it reads ..\References.
    $realHost = if ($previousHost) { $previousHost } else { Join-Path (Split-Path -Parent $repoRoot) 'ForeverProbe' }
    if (Test-Path -LiteralPath (Join-Path $realHost 'Tools\deploy.ps1')) {
        $env:FOREVERPROBE = Join-Path $testRoot 'real-host'
        New-Item -ItemType Directory -Path $env:FOREVERPROBE | Out-Null
        Get-ChildItem -LiteralPath $realHost -Force | Where-Object { $_.Name -ne '.git' } | Copy-Item -Destination $env:FOREVERPROBE -Recurse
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
        $commit = git -C $repoRoot rev-parse --short HEAD
        if ((Get-Content -LiteralPath (Join-Path $target 'PetStableProbe.toc') -Raw) -notmatch "(?m)^## X-FP-Commit: $commit") { throw "The deployed TOC must have this repo's commit in ## X-FP-Commit." }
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

    # Which LibGlass is embedded (#77): embed-libglass.ps1 records it, deploy-addon.ps1 says it. Run
    # in a copy of this repo's deploy files, with a fake LibGlass checkout, so the developer's Libs\
    # is never touched. Choosing the pin (Use-LibAt.ps1) is outside this test.
    $repo = Join-Path $testRoot 'repo\PetStable' # the addon's folder name: deployed onto itself below
    $fake = Join-Path $testRoot 'FakeGlass'
    New-Item -ItemType Directory -Path (Join-Path $repo 'Tools'),(Join-Path $fake 'Tools') | Out-Null
    Copy-Item -Path (Join-Path $repoRoot 'Tools\*.ps1') -Destination (Join-Path $repo 'Tools')
    Copy-Item -Path (Join-Path $repoRoot '*.lua'),(Join-Path $repoRoot 'PetStable.toc') -Destination $repo
    $record = Join-Path $repo 'Libs\LibGlass-1.0.source.json'
    $library = Join-Path $repo 'Libs\LibGlass-1.0'
    function Set-Pin([string]$Pin) {
        # Another external first, with another pin: only LibGlass's counts.
        Set-Content -LiteralPath (Join-Path $repo '.pkgmeta') -Value "externals:`n  Libs/Other-1.0:`n    url: https://example.invalid/Other`n    tag: r1`n  Libs/LibGlass-1.0:`n    url: https://example.invalid/LibGlass`n    $Pin`nignore:`n  - Tools"
    }
    function Invoke-FakeGit { git -C $fake -c user.name=test -c user.email=test@example.invalid -c commit.gpgsign=false -c tag.gpgsign=false -c core.autocrlf=false @args 2>&1 | Out-Null; if ($LASTEXITCODE -ne 0) { throw "git $args failed in the fake LibGlass" } }
    function Invoke-Embed { $out = (& pwsh -NoProfile -File (Join-Path $repo 'Tools\embed-libglass.ps1') -LibGlass $fake *>&1 | Out-String) -replace '\s+', ' '; @{ Code = $LASTEXITCODE; Text = $out } }
    # One deploy: it always succeeds, its library is the embedded one with nothing beside it, and it
    # says $expected, with a warning or without one.
    function Assert-Source([string]$case, [bool]$warns, [string]$expected) {
        $folder = Join-Path $testRoot ('source-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $folder | Out-Null
        $out = (& pwsh -NoProfile -File (Join-Path $repo 'Tools\deploy-addon.ps1') -AddOnsPath $folder -Lua $Lua *>&1 | Out-String) -replace '\s+', ' '
        if ($LASTEXITCODE -ne 0) { throw "${case}: the deploy must not be refused: $out" }
        if ($out.Contains('WARNING') -ne $warns) { throw "${case}: $(if ($warns) { 'a warning is missing' } else { 'no warning expected' }): $out" }
        if (-not $out.Contains($expected)) { throw "${case}: the deploy must say '$expected': $out" }
        $deployed = Join-Path $folder 'PetStable\Libs'
        if ((@(Get-ChildItem -LiteralPath $deployed).Name -join ',') -ne 'LibGlass-1.0') { throw "${case}: only the library's folder is deployed." }
        if ((Get-Content -Raw (Join-Path $deployed 'LibGlass-1.0\LibGlass.lua')) -ne (Get-Content -Raw (Join-Path $library 'LibGlass.lua'))) { throw "${case}: the embedded library must be the one deployed." }
    }
    Set-Content -LiteralPath (Join-Path $fake 'Tools\deploy.ps1') -Value @"
param(`$Addon, `$AddOnsPath)
`$to = Join-Path `$AddOnsPath "`$Addon\Libs\LibGlass-1.0"
New-Item -ItemType Directory -Path `$to | Out-Null
Copy-Item -Path (Join-Path (Split-Path -Parent `$PSScriptRoot) 'LibGlass*') -Destination `$to
if (Test-Path -LiteralPath '$testRoot\refuse') { exit 1 }
"@
    Set-Content -LiteralPath (Join-Path $fake 'LibGlass-1.0.xml') -Value '<Ui/>'
    Set-Content -LiteralPath (Join-Path $fake 'LibGlass.lua') -Value '-- r1'
    Invoke-FakeGit init --quiet
    Invoke-FakeGit add .
    Invoke-FakeGit commit --quiet -m r1
    Invoke-FakeGit tag r1
    $r1 = (git -C $fake rev-parse HEAD).Trim()
    # The pin, by tag and by commit, however the checkout was chosen.
    Set-Pin 'tag: r1'
    $embed = Invoke-Embed
    if ($embed.Code -ne 0) { throw "The embed failed: $($embed.Text)" }
    if ($embed.Text.Contains('WARNING') -or -not $embed.Text.Contains("LibGlass $($r1.Substring(0, 7)) (r1), the .pkgmeta pin (r1)")) { throw "The embed must say it is the pin: $($embed.Text)" }
    Assert-Source 'the pin by tag' $false "LibGlass $($r1.Substring(0, 7)) (r1), the .pkgmeta pin (r1)"
    Set-Pin "commit: $r1"
    Assert-Source 'the pin by commit' $false "LibGlass $($r1.Substring(0, 7)) (r1), the .pkgmeta pin ($r1)"
    # Two tags on the commit, with git set to print tags in columns, several on a line.
    Set-Pin 'tag: r1'
    Invoke-FakeGit tag alias
    $env:GIT_CONFIG_COUNT = '1'; $env:GIT_CONFIG_KEY_0 = 'column.tag'; $env:GIT_CONFIG_VALUE_0 = 'always'
    try { $embed = Invoke-Embed } finally { Remove-Item Env:GIT_CONFIG_COUNT, Env:GIT_CONFIG_KEY_0, Env:GIT_CONFIG_VALUE_0 }
    if ($embed.Code -ne 0) { throw "The embed failed: $($embed.Text)" }
    Assert-Source 'two tags on the pin' $false "LibGlass $($r1.Substring(0, 7)) (alias, r1), the .pkgmeta pin (r1)"
    Invoke-FakeGit tag -d alias
    if ((Invoke-Embed).Code -ne 0) { throw 'Embedding the pin again must succeed.' }
    # The pin moved after the embed.
    Set-Pin 'tag: r2'
    Assert-Source 'an embed from before a pin bump' $true "LibGlass $($r1.Substring(0, 7)) (r1) isn't the .pkgmeta pin (r2)"
    Set-Pin "commit: $('0' * 40)"
    Assert-Source 'another commit pinned' $true "isn't the .pkgmeta pin"
    # The pinned commit with local edits, then a later commit.
    Set-Pin 'tag: r1'
    Set-Content -LiteralPath (Join-Path $fake 'LibGlass.lua') -Value '-- local work'
    $embed = Invoke-Embed
    if ($embed.Code -ne 0 -or -not $embed.Text.Contains('WARNING')) { throw "The embed must warn about local edits, and go on: $($embed.Text)" }
    Assert-Source 'local edits' $true "LibGlass $($r1.Substring(0, 7)) (r1) with uncommitted changes isn't the .pkgmeta pin (r1)"
    Invoke-FakeGit commit --quiet -a -m work
    $work = (git -C $fake rev-parse HEAD).Trim()
    if ((Invoke-Embed).Code -ne 0) { throw 'An embed off the pin must succeed.' }
    Assert-Source 'another commit' $true "LibGlass $($work.Substring(0, 7)) isn't the .pkgmeta pin (r1)"
    # An embed the library's deploy fails, some files staged, leaves the last one and its record.
    Set-Content -LiteralPath (Join-Path $testRoot 'refuse') -Value ''
    if ((Invoke-Embed).Code -eq 0) { throw 'A refused embed must fail.' }
    Assert-Source 'a refused embed' $true "LibGlass $($work.Substring(0, 7)) isn't the .pkgmeta pin (r1)"
    Remove-Item -LiteralPath (Join-Path $testRoot 'refuse')
    # A library changed since its embed, one with no record, and one whose embed stopped halfway.
    Invoke-FakeGit checkout --quiet r1
    if ((Invoke-Embed).Code -ne 0) { throw 'Embedding the pin again must succeed.' }
    Assert-Source 'the pin again' $false 'the .pkgmeta pin (r1)'
    Add-Content -LiteralPath (Join-Path $library 'LibGlass.lua') -Value '-- by hand'
    Assert-Source 'a library changed by hand' $true 'its files changed since the embed'
    if ((Invoke-Embed).Code -ne 0 -or -not (Test-Path -LiteralPath $record)) { throw 'An embed must leave its record.' }
    $open = [IO.File]::Open((Join-Path $library 'LibGlass.lua'), 'Open', 'Read', 'None')
    try { $embed = Invoke-Embed } finally { $open.Dispose() }
    if ($embed.Code -eq 0) { throw 'An embed that cannot replace the library must fail.' }
    if (Test-Path -LiteralPath $record) { throw 'An embed that stopped halfway must leave no record.' }
    if ((Invoke-Embed).Code -ne 0) { throw 'An embed after a failed one must succeed.' }
    Remove-Item -LiteralPath $record
    Assert-Source 'no record' $true 'no record of its embed'
    # The checkout is the deployed addon, by its path or through a junction: refused, the library kept.
    if ((Invoke-Embed).Code -ne 0) { throw 'Embedding again must succeed.' }
    $linked = Join-Path $testRoot 'linked'
    New-Item -ItemType Directory -Path $linked | Out-Null
    New-Item -ItemType Junction -Path (Join-Path $linked 'PetStable') -Target $repo | Out-Null
    try {
        foreach ($folder in (Split-Path -Parent $repo), $linked) {
            $before = @(Get-ChildItem -LiteralPath $repo -Recurse -File -Force | ForEach-Object { $_.FullName + (Get-FileHash -LiteralPath $_.FullName).Hash }) -join '|'
            $out = (& pwsh -NoProfile -File (Join-Path $repo 'Tools\deploy-addon.ps1') -AddOnsPath $folder -Lua $Lua *>&1 | Out-String) -replace '\s+', ' '
            if ($LASTEXITCODE -eq 0 -or -not $out.Contains('is this checkout')) { throw "Deploying the checkout onto itself must be refused: $out" }
            $after = @(Get-ChildItem -LiteralPath $repo -Recurse -File -Force | ForEach-Object { $_.FullName + (Get-FileHash -LiteralPath $_.FullName).Hash }) -join '|'
            if ($before -ne $after) { throw "A refused deploy must leave the checkout as it was ($folder)." }
        }
    } finally { [IO.Directory]::Delete((Join-Path $linked 'PetStable')) } # the junction alone
    # A copy that isn't a git checkout of its own: the commit of the repo around it isn't its commit.
    Rename-Item -LiteralPath (Join-Path $fake '.git') -NewName 'not-git'
    if ((Invoke-Embed).Code -ne 0) { throw 'Embedding a plain folder must succeed.' }
    Assert-Source 'not a git checkout' $true 'LibGlass at no known commit'
    Write-Host 'PASS: the embedded LibGlass is recorded, said on every deploy, and warned about when it is not the pin'
} finally {
    $env:FOREVERPROBE = $previousHost
    if (Test-Path -LiteralPath $testRoot) {
        $resolved = (Resolve-Path -LiteralPath $testRoot).ProviderPath
        $allowed = [IO.Path]::GetFullPath((Join-Path $repoRoot '.test-output')) + [IO.Path]::DirectorySeparatorChar
        if (-not $resolved.StartsWith($allowed, [StringComparison]::OrdinalIgnoreCase)) { throw 'Refusing cleanup outside test directory.' }
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
