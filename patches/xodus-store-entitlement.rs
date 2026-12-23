// SPDX-License-Identifier: GPL-3.0-or-later
// Non-interactive Xbox package and license verification for the pinned Xodus CLI.

use std::process::ExitCode;

use uuid::Uuid;
use xodus::tokens::TokenManager;

use crate::license::get_license;
use crate::package::{get_content_id_for_product, get_packages};

pub async fn run(
    client: &reqwest::Client,
    tokens: &TokenManager,
    product: String,
    market: Option<String>,
) -> ExitCode {
    let market = market.unwrap_or_else(|| "neutral".to_owned());
    let content_id = if Uuid::try_parse(&product).is_ok() {
        product
    } else {
        match get_content_id_for_product(client, product, Some(market.clone())).await {
            Ok(content_id) => content_id,
            Err(error) => {
                eprintln!("Could not resolve a Windows Xbox package: {error}");
                return ExitCode::FAILURE;
            }
        }
    };

    if let Err(error) = get_packages(client, tokens, content_id.clone()).await {
        eprintln!("Xbox package access was not confirmed: {error}");
        return ExitCode::FAILURE;
    }

    let (device_key, license) =
        match get_license(client, tokens, content_id.clone(), market).await {
            Ok(license) => license,
            Err(error) => {
                eprintln!("Could not obtain an Xbox game license: {error}");
                return ExitCode::FAILURE;
            }
        };
    if license.content_keys.len() != 1 {
        eprintln!(
            "Expected one entitled content key, received {}",
            license.content_keys.len()
        );
        return ExitCode::FAILURE;
    }
    let Some((_, content_key)) = license.content_keys.into_iter().next() else {
        eprintln!("The Xbox license did not contain a content key");
        return ExitCode::FAILURE;
    };
    if content_key.unpack(&device_key).is_err() {
        eprintln!("The Xbox license content key could not be unlocked");
        return ExitCode::FAILURE;
    }

    println!("Xbox package access and license verified for content ID {content_id}.");
    ExitCode::SUCCESS
}
