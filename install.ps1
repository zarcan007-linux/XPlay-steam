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
$BackendDir = Join-Path $PluginDir 'backend'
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

$XodusCli = Join-Path $BackendDir 'bin\xodus-cli.exe'
if (-not (Test-Path $XodusCli)) {
    $Cargo = Get-Command cargo -ErrorAction SilentlyContinue
    if (-not $Cargo) {
        Stop-Install 'Xodus CLI is missing. Install Rust/Cargo from https://rustup.rs, reopen PowerShell, and rerun this installer.'
    }
    if (-not (Get-Command protoc -ErrorAction SilentlyContinue)) {
        Stop-Install 'Xodus CLI builds require the Protocol Buffers compiler (protoc). Install protoc and rerun this installer; see the original Xodus build prerequisites.'
    }

    $XodusRevision = '4ba69362e263ac065151a8f5a7e6bcbe2865f4e0'
    $TempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
    New-Item -ItemType Directory -Path $TempRoot | Out-Null
    try {
        $Archive = Join-Path $TempRoot 'xodus.zip'
        Invoke-WebRequest "https://github.com/xodus-gaming/xodus/archive/$XodusRevision.zip" -OutFile $Archive
        Expand-Archive -LiteralPath $Archive -DestinationPath $TempRoot -Force
        $XodusSource = Join-Path $TempRoot "xodus-$XodusRevision"
        if (-not (Test-Path (Join-Path $XodusSource 'Cargo.toml'))) {
            Stop-Install 'The pinned original Xodus source archive is incomplete.'
        }
        Write-Host "Building the original Xodus CLI from commit $XodusRevision for Windows."
        & $Cargo.Source build --manifest-path (Join-Path $XodusSource 'Cargo.toml') --release --package xodus-cli
        if ($LASTEXITCODE -ne 0) {
            Stop-Install 'The Windows Xodus CLI build failed. Review Cargo output and upstream Windows build requirements.'
        }
        $BuiltCli = Join-Path $XodusSource 'target\release\xodus-cli.exe'
        if (-not (Test-Path $BuiltCli)) {
            Stop-Install 'Cargo completed without producing the expected xodus-cli.exe.'
        }
        New-Item -ItemType Directory -Path (Split-Path $XodusCli) -Force | Out-Null
        Copy-Item $BuiltCli $XodusCli -Force
    }
    finally {
        Remove-Item $TempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
if (-not (Test-Path $XodusCli)) {
    Stop-Install 'Xodus CLI installation verification failed.'
}

Write-Host "XPlay Steam installed at $PluginDir."
Write-Warning 'Windows support currently covers Xodus sign-in and package download/extraction. Xodus does not register extracted files as installed Windows games or expose its local run command on Windows.'
Write-Host 'Restart Steam to load the plugin.'
