param(
    [Parameter(Mandatory)][ValidateSet('YouTube', 'Instagram')][string]$App,
    [Parameter(Mandatory)][string]$InputPath,
    [string]$ToolsPath = (Join-Path $PSScriptRoot 'tools'),
    [string]$OutputPath = (Join-Path $PSScriptRoot 'build'),
    [switch]$Standalone
)

$ErrorActionPreference = 'Stop'
$InputPath = (Resolve-Path -LiteralPath $InputPath).Path
$ToolsPath = (Resolve-Path -LiteralPath $ToolsPath).Path
$OutputPath = [System.IO.Path]::GetFullPath($OutputPath)

function Invoke-Checked {
    param([string]$Program, [string[]]$Arguments)
    & $Program @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Program exited with code $LASTEXITCODE" }
}

function Require-Hash {
    param([string]$Path, [string]$Expected)
    if ((Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -ne $Expected) {
        throw "Unexpected SHA-256 for $Path"
    }
}

$reseam = Join-Path $ToolsPath 'reseam.exe'
$bundle = Join-Path $ToolsPath 'official.reseam'
$signer = Join-Path $ToolsPath 'uber-apk-signer.jar'
if ($Standalone) {
    if ($App -ne 'Instagram') { throw '-Standalone is only needed for Instagram' }
    $apkEditor = Join-Path $ToolsPath 'APKEditor.jar'
    Require-Hash $apkEditor 'a9cd40df818845456be6d696de6110c89edf4b0a0580cb83438ed6b25a366e67'
}
Require-Hash $reseam '3d7d996a7e4d41806f86edf51934ab2d7a97fcff99ca5bafb47809f096ee4783'
Require-Hash $bundle '02e304edb55bd884c985276de549eaf67222523afe827a4cada9d900ad6d295f'
Require-Hash $signer 'e1299fd6fcf4da527dd53735b56127e8ea922a321128123b9c32d619bba1d835'
$java = if ($env:JAVA_HOME) { Join-Path $env:JAVA_HOME 'bin/java.exe' } else { 'java' }
$javaLibraries = Join-Path $ToolsPath '*'
$verify = @('-cp', $signer, 'com.android.apksigner.ApkSignerTool', 'verify')
$common = @('--bundle', $bundle, '--trust', '556c1b22f4e03398212ba10fe6a31db252df49f599b938d24a9f2b6baec41a1d', '--ignore-versions', '--preset', 'none')

if ($App -eq 'YouTube') {
    $base = $InputPath
    $package = 'com.google.android.youtube'
    $deviceSigner = '5aad2bee6db95d17e05a08d7d1e64c10a1511879154483916b6ae6c7fd9cb0c6'
    $version = '21.40.163'
    $name = 'YouTune'
    $output = Join-Path $OutputPath 'youtube'
    $result = Join-Path $output "$name.apk"
    $options = @('--output', $result)
    foreach ($stem in 'YouBube', 'YouTune') {
        $key = Join-Path $output "$stem.pk8"
        $cert = Join-Path $output "$stem.der"
        $hasKey = Test-Path -LiteralPath $key -PathType Leaf
        $hasCert = Test-Path -LiteralPath $cert -PathType Leaf
        if ($hasKey -ne $hasCert) { throw "Incomplete signing pair for $stem" }
        if ($hasKey) {
            $options += @('--key', $key, '--cert', $cert)
            break
        }
    }
    $patches = @('gms.gmsCoreSupport', 'hide.hideShortsComponents', 'hide.hideLayoutComponents',
        'layout.changeStartPage', 'shorts.playShortsAsVideos', 'shorts.disableResumingShortsOnStartup',
        'layout.navigationButtons', 'core.settingsEntry', 'misc.spoofVideoStreams', 'layout.customBranding')
    $options += @('--option', 'app.reseam.patches.youtube.gms.gmsCoreSupport.packageName=app.reseam.android.youtube',
        '--option', 'app.reseam.patches.youtube.gms.gmsCoreSupport.gmsCoreVendorGroupId=app.reseam',
        '--option', "app.reseam.patches.youtube.layout.customBranding.customName=$name")
    $splitFiles = @()
} else {
    $base = Join-Path $InputPath 'base.apk'
    $package = 'com.instagram.android'
    $deviceSigner = '3a10c50c18ba937506c2875e9047be74f8fd8b86fae2ff9feaa50a81fcb4c014'
    $version = '458.0.0.58.163'
    $name = 'Instaglam'
    $output = Join-Path $OutputPath 'instagram'
    $options = @('--output-dir', $output)
    $patches = @('customization.cloneInstagram', 'explore.hideExploreGrid', 'feed.followingFeed',
        'navigation.customizeNavigationBar', 'reels.disableReelsSwiping')
    $options += @('--option', 'app.reseam.patches.instagram.customization.cloneInstagram.packageName=app.reseam.android.instagram',
        '--option', "app.reseam.patches.instagram.customization.cloneInstagram.appName=$name")
    $splitFiles = @(Get-ChildItem -LiteralPath $InputPath -File -Filter 'split_*.apk')
    if (!$splitFiles.Count) { throw 'Expected base.apk and its split APKs' }
    foreach ($split in $splitFiles) { $options += @('--split', $split.FullName) }
}

$metadata = Invoke-Checked $reseam @('info', $base)
if (($metadata -join "`n") -notmatch "(?m)^\s*package:\s+$([regex]::Escape($package))\s*$" -or
    ($metadata -join "`n") -notmatch "(?m)^\s*version:\s+$([regex]::Escape($version))\s*$") {
    throw "Expected $package $version"
}
foreach ($file in @($base) + @($splitFiles | ForEach-Object FullName)) {
    $certificates = Invoke-Checked $java ($verify + @('--min-sdk-version', '33', '--print-certs', $file))
    if (($certificates -join "`n") -notmatch "(?m)^Signer .*certificate SHA-256 digest: ${deviceSigner}\s*$") {
        throw "Unexpected publisher signature for $file"
    }
}

New-Item -ItemType Directory -Force $output | Out-Null
$arguments = @('patch', $base) + $common + $options
$prefix = "app.reseam.patches.$($App.ToLowerInvariant())"
foreach ($patch in $patches) { $arguments += @('--enable', "$prefix.$patch") }
Invoke-Checked $reseam $arguments

if ($App -eq 'Instagram') {
    $work = Join-Path $OutputPath "instagram-work-$([guid]::NewGuid().ToString('N'))"
    New-Item -ItemType Directory $work | Out-Null
    $patchedBase = Join-Path $output 'base.apk'
    $current = $patchedBase
    foreach ($job in @(
        @{ Dex = 'classes5.dex'; Edit = 'block_reel_refresh.py'; Mode = @('smali'); Class = 'instagram/features/clips/viewer/ui/ClipsSwipeRefreshLayout.smali' },
        @{ Dex = 'classes37.dex'; Edit = 'friends_only_swipe.py'; Mode = @(); Class = 'app/reseam/instagram/reels/ReelsSwiping.smali' }
    )) {
        $smali = Join-Path $work ($job.Dex + '-smali')
        $dex = Join-Path $work $job.Dex
        $rebuilt = Join-Path $work ($job.Dex + '.apk')
        Invoke-Checked $java @('-cp', $javaLibraries, 'org.jf.baksmali.Main', 'd', '-j', '6', "$current/$($job.Dex)", '-o', $smali)
        Invoke-Checked 'python' (@((Join-Path $PSScriptRoot $job.Edit)) + $job.Mode + @((Join-Path $smali $job.Class)))
        Invoke-Checked $java @('-cp', $javaLibraries, 'org.jf.smali.Main', 'a', '-j', '6', $smali, '-o', $dex)
        Invoke-Checked 'python' @((Join-Path $PSScriptRoot 'block_reel_refresh.py'), 'apk', $current, $dex, $rebuilt)
        $current = $rebuilt
    }
    $signed = Join-Path $work 'base.apk'
    Invoke-Checked $java @('-cp', $signer, 'com.android.apksigner.ApkSignerTool', 'sign',
        '--key', (Join-Path $output 'reseam.pk8'), '--cert', (Join-Path $output 'reseam.der'), '--out', $signed, $current)
    Invoke-Checked $java ($verify + @($signed))
    Copy-Item -LiteralPath $signed -Destination $patchedBase -Force
    $result = $patchedBase
}

$expectedPackage = "app.reseam.android.$($App.ToLowerInvariant())"
$resultInfo = Invoke-Checked $reseam @('info', $result)
$resultInfo
if (($resultInfo -join "`n") -notmatch "(?m)^\s*package:\s+$([regex]::Escape($expectedPackage))\s*$" -or
    ($resultInfo -join "`n") -notmatch "(?m)^\s*label:\s+$([regex]::Escape($name))\s*$") {
    throw 'Unexpected output package or name'
}
foreach ($file in Get-ChildItem -LiteralPath $output -Filter '*.apk') {
    # Split manifests may omit minSdkVersion, which is declared in the base.
    Invoke-Checked $java ($verify + @('--min-sdk-version', '28', $file.FullName))
}

if ($Standalone) {
    $unsigned = Join-Path $work 'standalone-unsigned.apk'
    $standaloneDirectory = Join-Path $OutputPath 'instagram-standalone'
    New-Item -ItemType Directory -Force $standaloneDirectory | Out-Null
    $standaloneApk = Join-Path $standaloneDirectory 'Instaglam.apk'
    Invoke-Checked $java @('-jar', $apkEditor, 'm', '-i', $output, '-o', $unsigned,
        '-extractNativeLibs', 'true', '-validate-modules')
    Invoke-Checked $java @('-cp', $signer, 'com.android.apksigner.ApkSignerTool', 'sign',
        '--key', (Join-Path $output 'reseam.pk8'), '--cert', (Join-Path $output 'reseam.der'),
        '--out', $standaloneApk, $unsigned)
    Invoke-Checked $java ($verify + @($standaloneApk))
    Invoke-Checked $reseam @('info', $standaloneApk)
}
