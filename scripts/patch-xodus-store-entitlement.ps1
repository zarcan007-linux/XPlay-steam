param(
    [Parameter(Mandatory = $true)]
    [string]$XodusRoot
)

$ErrorActionPreference = 'Stop'

function Replace-Once([string]$Path, [string]$Old, [string]$New) {
    $Content = [System.IO.File]::ReadAllText($Path).Replace("`r`n", "`n")
    $Old = $Old.Replace("`r`n", "`n")
    $New = $New.Replace("`r`n", "`n")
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
$PackagePath = Join-Path $XodusRoot 'crates\xodus-cli\src\package.rs'
$EntitlementPath = Join-Path $XodusRoot 'crates\xodus-cli\src\commands\entitlement.rs'
$PatchPath = Join-Path $PSScriptRoot '..\patches\xodus-store-entitlement.rs'

foreach ($Path in @($CommandsPath, $MainPath, $PackagePath, $PatchPath)) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Required Xodus source file is missing: $Path"
    }
}

$CommandsOld = @'
pub mod download;
'@
$CommandsNew = @'
pub mod download;
pub mod entitlement;
'@
Replace-Once $CommandsPath $CommandsOld $CommandsNew

$PackageOld = @'
pub async fn get_packages(
'@
$PackageNew = @'
pub async fn get_content_id_for_product(
    client: &reqwest::Client,
    product: String,
    market: Option<String>,
) -> Result<String, Box<dyn std::error::Error>> {
    let displaycatalog = find_products_by_id(
        client,
        product,
        market.unwrap_or("neutral".to_owned()),
        vec!["en".to_string(), "neutral".to_string()],
    )
    .await?;

    for availability in &displaycatalog.product.display_sku_availabilities {
        for package in &availability.sku.properties.packages {
            if package
                .platform_dependencies
                .iter()
                .any(|dependency| dependency.platform_name == "Windows.Desktop")
            {
                return package.content_id.clone().ok_or_else(|| {
                    Box::new(std::io::Error::other("Windows package ContentId not found"))
                        as Box<dyn std::error::Error>
                });
            }
        }
    }

    Err(Box::new(std::io::Error::other(
        "Windows.Desktop package not found",
    )))
}

pub async fn get_packages(
'@
Replace-Once $PackagePath $PackageOld $PackageNew

$CommandVariantOld = @'
    Login,
'@
$CommandVariantNew = @'
    /// Verify Xbox package access and the associated game license
    Entitlement {
        product: String,
        #[arg(short, long)]
        market: Option<String>,
    },
    Login,
'@
Replace-Once $MainPath $CommandVariantOld $CommandVariantNew

$CommandDispatchOld = @'
        SubCommand::Login => commands::login::run(&client, &tokens).await,
'@
$CommandDispatchNew = @'
        SubCommand::Entitlement { product, market } => {
            commands::entitlement::run(&client, &tokens, product, market).await
        }
        SubCommand::Login => commands::login::run(&client, &tokens).await,
'@
Replace-Once $MainPath $CommandDispatchOld $CommandDispatchNew

if (-not (Test-Path -LiteralPath $EntitlementPath)) {
    Copy-Item -LiteralPath $PatchPath -Destination $EntitlementPath
}
elseif ((Get-FileHash -LiteralPath $EntitlementPath -Algorithm SHA256).Hash -ne
    (Get-FileHash -LiteralPath $PatchPath -Algorithm SHA256).Hash) {
    throw "Xodus entitlement module already exists with different contents: $EntitlementPath"
}

Write-Host 'Applied non-interactive Xbox entitlement verification to the pinned Xodus source.'
