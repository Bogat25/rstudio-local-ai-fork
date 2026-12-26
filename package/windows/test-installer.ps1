param([string]$BuildRoot = 'D:\rstudio-build', [switch]$Offline, [string]$RHome = '', [string]$ToolsRoot = '')
Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
. (Join-Path $root 'rstudio.ps1') -BuildRoot $BuildRoot -Offline:$Offline -RHome $RHome -ToolsRoot $ToolsRoot
Initialize-Toolchain
Require-BuildTools
$pattern = if ($Offline) { 'R-IDE-Local-AI-*-offline-setup.exe' } else { 'R-IDE-Local-AI-*-setup.exe' }
$setups = @(Get-ChildItem -LiteralPath $InstallerDir -Filter $pattern |
    Where-Object { $Offline -or $_.Name -notlike '*-offline-setup.exe' } | Sort-Object LastWriteTimeUtc -Descending)
if (-not $setups.Count) { throw 'Build an installer first with .\rstudio installer.' }
$production = $setups[0]
$versionText = $production.BaseName.Substring('R-IDE-Local-AI-'.Length)
$versionText = $versionText.Substring(0,$versionText.Length - '-setup'.Length)
if ($Offline) { $versionText = $versionText.Substring(0,$versionText.Length - '-offline'.Length) }
$script:Version = $versionText
$versionInfo = Resolve-Version
$test = Join-Path $BuildRoot ('installer-test-' + [guid]::NewGuid().ToString('N'))
$app = Join-Path $test 'Application with spaces'
$identifier = [guid]::NewGuid().ToString('D')
$registry = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{' + $identifier + '}_is1'
New-Item -ItemType Directory -Path $test -Force | Out-Null
$null = Assert-ChildPath $test $BuildRoot
$compiler = Find-Inno
if (-not $compiler) { throw 'Installer checks need Inno Setup.' }
$elevated = [Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
Write-Host "Installer test caller elevated: $elevated"
# Use the production payload and packaging source with a separate identity.
# An installed RStudio and its registration are never replaced or removed.
$arguments = @("/DAppVersion=$versionText","/DNumericVersion=$($versionInfo.Numeric)",
    "/DAppIdValue={{$identifier}","/DAppNameValue=R IDE Local AI Test $identifier",
    "/DStageDir=$Stage","/DOutputDir=$test")
if ($Offline) {
    $arguments += Get-OfflineInstallerArguments -CacheDirectory $Cache -OutputDirectory $test -ModelDestination '{app}\work\data\local-assistant\models'
}
$arguments += Join-Path $root 'package\windows\rstudio-ai.iss'
Invoke-Logged $compiler $arguments $root 'installer-fixture'
$suffix = if ($Offline) { '-offline' } else { '' }
$setup = Join-Path $test ("R-IDE-Local-AI-$versionText$suffix-setup.exe")
$passed = 0
$succeeded = $false
function Check([string]$Name, [bool]$Condition) {
    if (-not $Condition) { throw "FAILED $Name" }
    $script:passed++
    Write-Host "PASS $Name"
}
function Run-Setup([string]$Label) {
    $log = Join-Path $test "$Label.log"
    Invoke-BoundedProcess $setup @(
        '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/NOICONS','/TASKS=',"/DIR=`"$app`"","/LOG=`"$log`"") 600 "$Label; log $log"
}
try {
    Run-Setup 'install'
    Test-Runtime $app
    Check 'runtime installs into a path containing spaces' $true
    Check 'per-user uninstall registration' (Test-Path -LiteralPath $registry)
    Check 'registered display version preserves the complete release' ((Get-ItemProperty -LiteralPath $registry -Name DisplayVersion).DisplayVersion -eq $versionText)
    Check 'installed product uses the R IDE Local AI name' ((Get-ItemProperty -LiteralPath $registry -Name DisplayName).DisplayName -like 'R IDE Local AI Test *')
    Check 'installer product metadata uses the R IDE Local AI name' ((Get-Item -LiteralPath $setup).VersionInfo.ProductName -like 'R IDE Local AI Test *')
    $setupVersion = (Get-Item -LiteralPath $setup).VersionInfo
    $numericVersion = '{0}.{1}.{2}.{3}' -f $setupVersion.FileMajorPart,$setupVersion.FileMinorPart,$setupVersion.FileBuildPart,$setupVersion.FilePrivatePart
    Check 'installer numeric metadata preserves the Windows revision' ([version]$numericVersion -eq [version]$versionInfo.Numeric)
    Check 'desktop executable product metadata uses the R IDE Local AI name' ((Get-Item -LiteralPath (Join-Path $app 'RStudio\rstudio.exe')).VersionInfo.ProductName -eq 'R IDE Local AI')
    if ($Offline) {
        Assert-InstalledModels -Directory (Join-Path $app 'work\data\local-assistant\models')
        Check 'both offline models match their size and SHA-256 pins' $true
        & python (Join-Path $root 'release\smoke-model.py') --server (Join-Path $app 'RStudio\resources\app\bin\local-assistant\llama\llama-server.exe') --models (Join-Path $app 'work\data\local-assistant\models') --log (Join-Path $test 'model-smoke.log')
        if ($LASTEXITCODE -ne 0) { throw 'Installed model inference failed.' }
    } else {
        Check 'slim installer excludes models' (@(Get-ChildItem -LiteralPath $app -Recurse -File -Filter '*.gguf*').Count -eq 0)
    }
    Invoke-Logged $Node @((Join-Path $root 'package\windows\test-runtime.cjs'),$app,$BuildRoot,'--installed-runtime') $root 'installed-runtime-test'
    Check 'installed launcher opens the IDE, bundled R, usable temp space and offline Chat' $true
    $work = Join-Path $app 'work'
    $prompt = Join-Path $app 'RStudio\resources\app\bin\local-assistant\system_prompt.txt'
    $settings = Join-Path $work 'data\local-assistant\settings.json'
    $notes = Join-Path $work 'data\local-assistant\context\coursework.txt'
    $history = Join-Path $work '.Rhistory'
    foreach ($f in $prompt,$settings,$notes,$history) { Set-Content -LiteralPath $f -Value 'user content' }
    $model = Join-Path $work 'data\local-assistant\models\test.gguf'
    $partial = "$model.part"
    foreach ($f in $model,$partial) { Set-Content -LiteralPath $f -Value 'test download' }
    Run-Setup 'upgrade'
    if ($Offline) { Assert-InstalledModels -Directory (Join-Path $app 'work\data\local-assistant\models') }
    foreach ($f in $prompt,$settings,$notes,$history,$model,$partial) {
        Check ('upgrade preserves ' + [IO.Path]::GetFileName($f)) (Test-Path -LiteralPath $f)
    }
    Check 'custom prompt contents survive upgrade' ((Get-Content -LiteralPath $prompt -Raw).Trim() -eq 'user content')
    foreach ($f in $settings,$notes,$history) {
        Check ('upgrade preserves contents of ' + [IO.Path]::GetFileName($f)) ((Get-Content -LiteralPath $f -Raw).Trim() -eq 'user content')
    }
    # Prove the bundled R can run without using the machine's R installation.
    $result = & (Join-Path $app 'R\bin\x64\Rscript.exe') --vanilla -e 'cat(as.character(getRversion()))'
    Check 'bundled R executes' ($LASTEXITCODE -eq 0 -and "$result" -match '^\d+\.\d+\.\d+$')
    $uninstall = Join-Path $app 'unins000.exe'
    $uninstallLog = Join-Path $test 'uninstall.log'
    Invoke-BoundedProcess $uninstall @('/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART',"/LOG=`"$uninstallLog`"") 120 "uninstall; log $uninstallLog"
    Check 'uninstall completes' $true
    Check 'uninstall removes program' (-not (Test-Path (Join-Path $app 'RStudio\rstudio.exe')))
    Check 'uninstall preserves custom model and partial file' ((Test-Path $model) -and (Test-Path $partial))
    Check 'uninstall removes owned default model' (-not (Test-Path (Join-Path $work 'data\local-assistant\models\Qwen3.5-4B-Q4_K_M.gguf')))
    foreach ($f in $settings,$notes,$history) { Check ('uninstall preserves ' + [IO.Path]::GetFileName($f)) (Test-Path -LiteralPath $f) }
    Check 'uninstall removes test registration' (-not (Test-Path -LiteralPath $registry))
    Write-Host "$passed installer checks passed."
    $succeeded = $true
} finally {
    # Undo only our isolated test installation if a check failed midway.
    $uninstall = Join-Path $app 'unins000.exe'
    if (Test-Path -LiteralPath $uninstall) {
        $cleanupLog = Join-Path $test 'cleanup-uninstall.log'
        Invoke-BoundedProcess $uninstall @('/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART',"/LOG=`"$cleanupLog`"") 120 "Test cleanup; retained $test for inspection; log $cleanupLog"
    }
    if (Test-Path -LiteralPath $registry) { throw "Test registration remains; retained $test for inspection." }
    if ($succeeded) { Remove-Generated $test }
    else { Write-Host "Installer failure logs retained in $test" }
}
