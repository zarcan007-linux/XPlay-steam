$ErrorActionPreference = 'Stop'
$script:ProjectDownloadRoot = $null

function Stop-Install([string]$Message) {
    if ($script:ProjectDownloadRoot -and (Test-Path $script:ProjectDownloadRoot)) {
        Remove-Item $script:ProjectDownloadRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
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

$GamingServices = Get-AppxPackage -Name 'Microsoft.GamingServices' |
    Where-Object { $_.Status -eq 'Ok' } |
    Select-Object -First 1
if (-not $GamingServices) {
    $Winget = Get-Command winget.exe -ErrorAction SilentlyContinue
    if (-not $Winget) {
        Stop-Install 'Microsoft Gaming Services is missing and winget is unavailable. Install Microsoft App Installer/winget, then rerun this script.'
    }

    Write-Host 'Microsoft Gaming Services is missing. Installing only its Microsoft Store package.'
    & $Winget.Source install --id 9MWPM2CQNLHN --source msstore --exact --accept-source-agreements --accept-package-agreements
    if ($LASTEXITCODE -ne 0) {
        Stop-Install "Microsoft Gaming Services installation failed with winget exit code $LASTEXITCODE."
    }

    $GamingServices = Get-AppxPackage -Name 'Microsoft.GamingServices' |
        Where-Object { $_.Status -eq 'Ok' } |
        Select-Object -First 1
    if (-not $GamingServices) {
        Stop-Install 'winget reported success, but Microsoft Gaming Services is not registered for this user. Restart Windows and rerun the installer.'
    }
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

$ProjectRoot = $PSScriptRoot
if (-not $ProjectRoot -or -not (Test-Path (Join-Path $ProjectRoot 'plugin.json'))) {
    $script:ProjectDownloadRoot = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
    New-Item -ItemType Directory -Path $script:ProjectDownloadRoot | Out-Null
    $ProjectArchive = Join-Path $script:ProjectDownloadRoot 'xplay-steam.zip'
    try {
        Invoke-WebRequest 'https://github.com/zarcan007-linux/XPlay-steam/archive/refs/heads/main.zip' -OutFile $ProjectArchive
        Expand-Archive -LiteralPath $ProjectArchive -DestinationPath $script:ProjectDownloadRoot -Force
    }
    catch {
        Stop-Install "Could not download the XPlay Steam installer payload: $($_.Exception.Message)"
    }
    $ProjectRoot = Join-Path $script:ProjectDownloadRoot 'XPlay-steam-main'
    if (-not (Test-Path (Join-Path $ProjectRoot 'plugin.json'))) {
        Stop-Install 'The downloaded XPlay Steam source archive is missing plugin files.'
    }
}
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
$XodusCliReady = $false
if (Test-Path $XodusCli) {
    $RunHelp = (& $XodusCli run --help 2>&1 | Out-String)
    $RunHelpExitCode = $LASTEXITCODE
    $XodusCliReady = $RunHelpExitCode -eq 0 -and $RunHelp -match '--exe' -and $RunHelp -notmatch '<WINE>'
}
if (-not $XodusCliReady) {
    $Cargo = Get-Command cargo -ErrorAction SilentlyContinue
    if (-not $Cargo) {
        Stop-Install 'Xodus CLI is missing. Install Rust/Cargo from https://rustup.rs, reopen PowerShell, and rerun this installer.'
    }
    if (-not (Get-Command protoc -ErrorAction SilentlyContinue)) {
        Stop-Install 'Xodus CLI builds require the Protocol Buffers compiler (protoc). Install protoc and rerun this installer; see the original Xodus build prerequisites.'
    }
    $VcpkgRoot = @($env:VCPKG_ROOT, $env:VCPKG_INSTALLATION_ROOT) |
        Where-Object { $_ -and (Test-Path (Join-Path $_ 'vcpkg.exe')) } |
        Select-Object -First 1
    if (-not $VcpkgRoot) {
        $VcpkgCommand = Get-Command vcpkg.exe -ErrorAction SilentlyContinue
        if ($VcpkgCommand) {
            $VcpkgRoot = Split-Path $VcpkgCommand.Source
        }
    }
    if (-not $VcpkgRoot -or -not (Test-Path (Join-Path $VcpkgRoot 'vcpkg.exe'))) {
        Stop-Install 'Xodus CLI builds require Microsoft vcpkg. Install vcpkg and set VCPKG_ROOT, then rerun this installer.'
    }
    $env:VCPKG_ROOT = $VcpkgRoot
    $env:VCPKGRS_TRIPLET = 'x64-windows-static-md'
    $OpenSslHeader = Join-Path $VcpkgRoot 'installed\x64-windows-static-md\include\openssl\opensslv.h'
    if (-not (Test-Path $OpenSslHeader)) {
        Write-Host 'Installing the OpenSSL build dependency through vcpkg.'
        & (Join-Path $VcpkgRoot 'vcpkg.exe') install openssl:x64-windows-static-md
        if ($LASTEXITCODE -ne 0) {
            Stop-Install "vcpkg failed to install OpenSSL with exit code $LASTEXITCODE."
        }
    }
    if (-not (Test-Path $OpenSslHeader)) {
        Stop-Install 'vcpkg reported success, but the OpenSSL headers are still missing.'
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
        & (Join-Path $ProjectRoot 'scripts\patch-xodus-windows-run.ps1') -XodusRoot $XodusSource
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
$RunHelp = (& $XodusCli run --help 2>&1 | Out-String)
if ($LASTEXITCODE -ne 0 -or $RunHelp -notmatch '--exe' -or $RunHelp -match '<WINE>') {
    Stop-Install 'Xodus CLI verification failed: the patched native Windows run command is unavailable.'
}

Write-Host "XPlay Steam installed at $PluginDir."
Write-Host 'Microsoft Gaming Services is present.'
Write-Warning 'Windows game launch decrypts entitled encrypted package files into the selected game directory. Games requiring Windows package identity or additional Gaming Services registration may still fail.'
Write-Host 'Restart Steam to load the plugin.'
if ($script:ProjectDownloadRoot) {
    Remove-Item $script:ProjectDownloadRoot -Recurse -Force -ErrorAction SilentlyContinue
}
