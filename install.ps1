$ErrorActionPreference = 'Stop'

function Stop-Install([string]$Message) {
    Write-Error "install.ps1: $Message"
    exit 1
}

$SteamRoots = @()
foreach ($Key in @(
    'HKCU:\Software\Valve\Steam',
    'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam',
    'HKLM:\SOFTWARE\Valve\Steam'
)) {
    if (Test-Path $Key) {
        $Properties = Get-ItemProperty $Key -ErrorAction SilentlyContinue
        $Value = $Properties.SteamPath
        if (-not $Value) {
            $Value = $Properties.InstallPath
        }
        if ($Value) {
            $SteamRoots += $Value.Replace('/', '\')
        }
    }
}
$SteamRoot = $SteamRoots | Where-Object { Test-Path (Join-Path $_ 'steam.exe') } | Select-Object -First 1
if (-not $SteamRoot) {
    Stop-Install 'Steam was not detected in the standard registry locations. Install Steam and launch it once.'
}

$PluginRoot = Join-Path $SteamRoot 'millennium\plugins'
$PluginDir = Join-Path $PluginRoot 'xplay-steam'
$MillenniumDll = Join-Path $SteamRoot 'millennium\lib\millennium.dll'
$Shim = Join-Path $SteamRoot 'wsock32.dll'

if (-not (Test-Path $MillenniumDll) -or -not (Test-Path $Shim)) {
    Write-Host 'Millennium is missing. Installing its latest official Windows release package.'
    $Release = Invoke-RestMethod 'https://api.github.com/repos/SteamClientHomebrew/Millennium/releases/latest'
    $Tag = $Release.tag_name
    $AssetName = "millennium-$Tag-windows-x86_64.zip"
    $ChecksumName = "millennium-$Tag-windows-x86_64.sha256"
    $Assets = @{}
    foreach ($Asset in $Release.assets) {
        $Assets[$Asset.name] = $Asset.browser_download_url
    }
    if (-not $Assets.ContainsKey($AssetName) -or -not $Assets.ContainsKey($ChecksumName)) {
        Stop-Install "The official Millennium release $Tag does not contain the expected Windows archive and checksum."
    }

    $TempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
    New-Item -ItemType Directory -Path $TempRoot | Out-Null
    try {
        $Archive = Join-Path $TempRoot $AssetName
        $ChecksumFile = Join-Path $TempRoot $ChecksumName
        Invoke-WebRequest $Assets[$AssetName] -OutFile $Archive
        Invoke-WebRequest $Assets[$ChecksumName] -OutFile $ChecksumFile
        $ExpectedHash = ((Get-Content $ChecksumFile -Raw).Trim() -split '\s+')[0].ToUpperInvariant()
        $ActualHash = (Get-FileHash $Archive -Algorithm SHA256).Hash
        if ($ExpectedHash -notmatch '^[A-F0-9]{64}$' -or $ActualHash -ne $ExpectedHash) {
            Stop-Install 'Millennium archive checksum verification failed.'
        }
        Expand-Archive -LiteralPath $Archive -DestinationPath $TempRoot -Force
        $ExtractedRoot = Join-Path $TempRoot 'millennium'
        if (-not (Test-Path (Join-Path $TempRoot 'wsock32.dll')) -or
            -not (Test-Path (Join-Path $ExtractedRoot 'lib\millennium.dll'))) {
            Stop-Install 'The official Millennium archive did not contain the expected install files.'
        }
        Copy-Item (Join-Path $TempRoot 'wsock32.dll') $Shim -Force
        New-Item -ItemType Directory -Path (Split-Path $MillenniumDll) -Force | Out-Null
        $MillenniumDirectory = Join-Path $SteamRoot 'millennium'
        New-Item -ItemType Directory -Path $MillenniumDirectory -Force | Out-Null
        Get-ChildItem -LiteralPath $ExtractedRoot -Force | ForEach-Object {
            Copy-Item $_.FullName $MillenniumDirectory -Recurse -Force
        }
    }
    finally {
        Remove-Item $TempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
    if (-not (Test-Path $MillenniumDll) -or -not (Test-Path $Shim)) {
        Stop-Install 'Millennium installation did not create its expected Steam runtime files.'
    }
}

$ProjectRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$Bundle = Join-Path $ProjectRoot '.millennium\Dist\index.js'
if (-not (Test-Path $Bundle)) {
    $Node = Get-Command node -ErrorAction SilentlyContinue
    if (-not $Node) {
        Stop-Install 'The frontend bundle is missing and Node.js is unavailable to build it.'
    }
    & node (Join-Path $ProjectRoot 'scripts\build.mjs')
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $Bundle)) {
        Stop-Install 'The frontend build failed.'
    }
}

New-Item -ItemType Directory -Path (Join-Path $PluginDir 'backend') -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $PluginDir '.millennium\Dist') -Force | Out-Null
Copy-Item (Join-Path $ProjectRoot 'plugin.json') (Join-Path $PluginDir 'plugin.json') -Force
Copy-Item (Join-Path $ProjectRoot 'backend\main.lua') (Join-Path $PluginDir 'backend\main.lua') -Force
Copy-Item $Bundle (Join-Path $PluginDir '.millennium\Dist\index.js') -Force

foreach ($RequiredFile in @(
    (Join-Path $PluginDir 'plugin.json'),
    (Join-Path $PluginDir 'backend\main.lua'),
    (Join-Path $PluginDir '.millennium\Dist\index.js')
)) {
    if (-not (Test-Path $RequiredFile)) {
        Stop-Install "Plugin verification failed: $RequiredFile was not installed."
    }
}

Write-Host "XPlay Steam installed at $PluginDir."
Write-Warning 'Xodus game operations are disabled on Windows because upstream Xodus does not document a supported Windows install/launch path.'
Write-Host 'Restart Steam to load the plugin.'
