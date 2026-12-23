param(
    [Parameter(Mandatory = $true)]
    [string]$XodusRoot
)

$ErrorActionPreference = 'Stop'

function Replace-Once([string]$Path, [string]$Old, [string]$New) {
    $Content = [System.IO.File]::ReadAllText($Path).Replace("`r`n", "`n")
    if ($Content.Contains($New)) {
        return
    }
    if (-not $Content.Contains($Old)) {
        throw "Expected Xodus source anchor was not found in $Path."
    }
    if ([regex]::Matches($Content, [regex]::Escape($Old)).Count -ne 1) {
        throw "Expected exactly one Xodus source anchor in $Path."
    }
    $Content = $Content.Replace($Old, $New)
    [System.IO.File]::WriteAllText($Path, $Content, [System.Text.UTF8Encoding]::new($false))
}

$XodusRoot = (Resolve-Path -LiteralPath $XodusRoot).Path
$CommandsPath = Join-Path $XodusRoot 'crates\xodus-cli\src\commands.rs'
$MainPath = Join-Path $XodusRoot 'crates\xodus-cli\src\main.rs'
$XvdPath = Join-Path $XodusRoot 'crates\msixvc\src\xvd.rs'
$WindowsRunPath = Join-Path $XodusRoot 'crates\xodus-cli\src\commands\windows_run.rs'
$PatchPath = Join-Path $PSScriptRoot '..\patches\xodus-windows-run.rs'

foreach ($Path in @($CommandsPath, $MainPath, $XvdPath, $PatchPath)) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Required Xodus source file is missing: $Path"
    }
}

$CommandsOld = @'
#[cfg(unix)]
pub mod run;
'@
$CommandsOld = $CommandsOld.Replace("`r`n", "`n")
$CommandsNew = @'
#[cfg(unix)]
pub mod run;
#[cfg(windows)]
pub mod windows_run;
'@
$CommandsNew = $CommandsNew.Replace("`r`n", "`n")
Replace-Once $CommandsPath $CommandsOld $CommandsNew

$RunVariantOld = @'
    #[cfg(unix)]
    /// Run a Game with xodus wine
    Run {
        source: String,
        wine: String,
        #[arg(short, long)]
        exe: Option<String>,
        #[arg(short, long)]
        market: Option<String>,
    },
'@
$RunVariantOld = $RunVariantOld.Replace("`r`n", "`n")
$RunVariantNew = @'
    #[cfg(unix)]
    /// Run a Game with xodus wine
    Run {
        source: String,
        wine: String,
        #[arg(short, long)]
        exe: Option<String>,
        #[arg(short, long)]
        market: Option<String>,
    },
    #[cfg(windows)]
    /// Run a locally downloaded Windows game using its Xbox license
    Run {
        source: String,
        #[arg(long)]
        exe: String,
        #[arg(short, long)]
        market: Option<String>,
    },
'@
$RunVariantNew = $RunVariantNew.Replace("`r`n", "`n")
Replace-Once $MainPath $RunVariantOld $RunVariantNew

$RunMatchOld = @'
        #[cfg(unix)]
        SubCommand::Run {
            source,
            wine,
            exe,
            market,
        } => commands::run::run(&client, &tokens, source, wine, exe, market).await,
'@
$RunMatchOld = $RunMatchOld.Replace("`r`n", "`n")
$RunMatchNew = @'
        #[cfg(unix)]
        SubCommand::Run {
            source,
            wine,
            exe,
            market,
        } => commands::run::run(&client, &tokens, source, wine, exe, market).await,
        #[cfg(windows)]
        SubCommand::Run {
            source,
            exe,
            market,
        } => commands::windows_run::run(&client, &tokens, source, exe, market).await,
'@
$RunMatchNew = $RunMatchNew.Replace("`r`n", "`n")
Replace-Once $MainPath $RunMatchOld $RunMatchNew

$ExtractMethodOld = @'
        self.extract_file_ex(i, out, sfile, full_key, progress, false)
            .await
    }

    // Reader points to file content
'@
$ExtractMethodOld = $ExtractMethodOld.Replace("`r`n", "`n")
$ExtractMethodNew = @'
        self.extract_file_ex(i, out, sfile, full_key, progress, false)
            .await
    }

    pub async fn extract_file_decrypted_xvd<Writer, Reader>(
        &self,
        i: &mut Reader,
        out: &mut Writer,
        sfile: &SegmentFile,
        full_key: [u8; 32],
    ) -> Result<(), Box<dyn std::error::Error>>
    where
        Reader: AsyncRead + AsyncSeek + Unpin,
        Writer: AsyncWrite + Unpin,
    {
        i.seek(std::io::SeekFrom::Start(sfile.offset)).await?;
        self.extract_file_ex(i, out, sfile, full_key, |_, _| {}, true)
            .await
    }

    // Reader points to file content
'@
$ExtractMethodNew = $ExtractMethodNew.Replace("`r`n", "`n")
Replace-Once $XvdPath $ExtractMethodOld $ExtractMethodNew

if (-not (Test-Path -LiteralPath $WindowsRunPath)) {
    Copy-Item -LiteralPath $PatchPath -Destination $WindowsRunPath
}
elseif ((Get-FileHash -LiteralPath $WindowsRunPath -Algorithm SHA256).Hash -ne
    (Get-FileHash -LiteralPath $PatchPath -Algorithm SHA256).Hash) {
    throw "Xodus Windows run module already exists with different contents: $WindowsRunPath"
}

Write-Host 'Applied XPlay Steam Windows run support to the pinned Xodus source.'
