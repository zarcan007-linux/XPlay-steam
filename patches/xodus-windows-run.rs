// SPDX-License-Identifier: GPL-3.0-or-later
// Windows-native run support for the pinned Xodus CLI source.

use std::collections::HashMap;
use std::path::{Component, Path, PathBuf};
use std::process::ExitCode;

use msixvc::xvd::{SegmentFile, XvdFile};
use tokio::fs::{File, OpenOptions};
use tokio::io::AsyncWriteExt;
use tokio::process::Command;
use xodus::tokens::TokenManager;

use crate::license::get_license;

fn safe_relative_path(value: &str) -> Option<PathBuf> {
    if value.contains(':') || value.contains('\0') {
        return None;
    }
    let normalized = value.replace('\\', "/");
    let path = Path::new(&normalized);
    if path.as_os_str().is_empty()
        || path.is_absolute()
        || path
            .components()
            .any(|component| !matches!(component, Component::Normal(_)))
    {
        return None;
    }
    Some(path.to_owned())
}

fn package_relative_path(value: &str) -> Option<PathBuf> {
    let relative = value.trim_start_matches(|character| character == '\\' || character == '/');
    safe_relative_path(relative)
}

pub async fn run(
    client: &reqwest::Client,
    tokens: &TokenManager,
    source: String,
    exe: String,
    market: Option<String>,
) -> ExitCode {
    let Some(exe_relative) = safe_relative_path(&exe) else {
        eprintln!("The executable must be a package-relative path without parent traversal");
        return ExitCode::FAILURE;
    };

    let out = Path::new(&source);
    let out_absolute = match std::fs::canonicalize(out) {
        Ok(path) => path,
        Err(err) => {
            eprintln!("Could not access the game directory: {err}");
            return ExitCode::FAILURE;
        }
    };
    let package_path = out_absolute.join(".xodus-streaming.msixvc");
    let mut package = match File::open(&package_path).await {
        Ok(file) => file,
        Err(err) => {
            eprintln!("Could not open {}: {err}", package_path.display());
            return ExitCode::FAILURE;
        }
    };
    let xvd = match XvdFile::parse(&mut package).await {
        Ok(xvd) => xvd,
        Err(err) => {
            eprintln!("Could not parse the Xodus package metadata: {err}");
            return ExitCode::FAILURE;
        }
    };

    let files = match xvd.parse_user_package_files(&mut package).await {
        Ok(files) => files,
        Err(err) => {
            eprintln!("Could not read the package file table: {err}");
            return ExitCode::FAILURE;
        }
    };
    let mut encrypted_files: HashMap<String, SegmentFile> = HashMap::new();
    for (name, entry) in &files {
        if name == "SegmentMetadata.bin" {
            match xvd.parse_segment_metadata(&mut package, entry).await {
                Ok(entries) => encrypted_files = entries,
                Err(err) => {
                    eprintln!("Could not read encrypted package metadata: {err}");
                    return ExitCode::FAILURE;
                }
            }
        }
    }
    if encrypted_files.is_empty() {
        match xvd.parse_ntfs_segment_metadata(&mut package, false).await {
            Ok(entries) => encrypted_files = entries,
            Err(err) => {
                eprintln!("Could not read package filesystem metadata: {err}");
                return ExitCode::FAILURE;
            }
        }
    }

    let license = get_license(
        client,
        tokens,
        xvd.content_id().to_string(),
        market.unwrap_or_else(|| "neutral".to_owned()),
    )
    .await;
    let (key, game_license) = match license {
        Ok(license) => license,
        Err(err) => {
            eprintln!("{err}");
            return ExitCode::FAILURE;
        }
    };
    if game_license.content_keys.len() != 1 {
        eprintln!(
            "Expected one entitled content key, received {}",
            game_license.content_keys.len()
        );
        return ExitCode::FAILURE;
    }
    let Some((_, content_key)) = game_license.content_keys.into_iter().next() else {
        eprintln!("The Xbox license did not contain a content key");
        return ExitCode::FAILURE;
    };
    let full_key = match content_key.unpack(&key) {
        Ok(key) => key,
        Err(_) => {
            eprintln!("Could not unlock the entitled game content");
            return ExitCode::FAILURE;
        }
    };

    for (name, entry) in encrypted_files
        .iter()
        .filter(|(_, file)| file.keep_encrypted)
    {
        let Some(relative) = package_relative_path(name) else {
            eprintln!("The package contains an unsafe path: {name}");
            return ExitCode::FAILURE;
        };
        let target = out_absolute.join(relative);
        let temp_path = target.with_file_name(format!(".xplay-{}.tmp", uuid::Uuid::new_v4()));
        let mut decrypted_file = match OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(&temp_path)
            .await
        {
            Ok(file) => file,
            Err(err) => {
                eprintln!("Could not create temporary decrypted file: {err}");
                return ExitCode::FAILURE;
            }
        };
        if let Err(err) = xvd
            .extract_file_decrypted_xvd(&mut package, &mut decrypted_file, entry, *full_key)
            .await
        {
            eprintln!("Could not decrypt entitled game file {name}: {err}");
            drop(decrypted_file);
            let _ = tokio::fs::remove_file(&temp_path).await;
            return ExitCode::FAILURE;
        }
        if let Err(err) = decrypted_file.flush().await {
            eprintln!("Could not flush decrypted game file {name}: {err}");
            drop(decrypted_file);
            let _ = tokio::fs::remove_file(&temp_path).await;
            return ExitCode::FAILURE;
        }
        drop(decrypted_file);

        let backup_path =
            target.with_file_name(format!(".xplay-{}.encrypted", uuid::Uuid::new_v4()));
        if let Err(err) = tokio::fs::rename(&target, &backup_path).await {
            eprintln!(
                "Could not preserve the encrypted game file {}: {err}",
                target.display()
            );
            let _ = tokio::fs::remove_file(&temp_path).await;
            return ExitCode::FAILURE;
        }
        if let Err(err) = tokio::fs::rename(&temp_path, &target).await {
            eprintln!(
                "Could not install decrypted game file {}: {err}",
                target.display()
            );
            let _ = tokio::fs::rename(&backup_path, &target).await;
            let _ = tokio::fs::remove_file(&temp_path).await;
            return ExitCode::FAILURE;
        }
        if let Err(err) = tokio::fs::remove_file(&backup_path).await {
            eprintln!(
                "Could not remove the encrypted temporary file {}: {err}",
                backup_path.display()
            );
            return ExitCode::FAILURE;
        }
    }

    let executable = out_absolute.join(exe_relative);
    if !executable.is_file() {
        eprintln!(
            "The selected executable does not exist: {}",
            executable.display()
        );
        return ExitCode::FAILURE;
    }
    let mut child = match Command::new(&executable).current_dir(&out_absolute).spawn() {
        Ok(child) => child,
        Err(err) => {
            eprintln!("Could not launch {}: {err}", executable.display());
            return ExitCode::FAILURE;
        }
    };
    match child.wait().await {
        Ok(status) => ExitCode::from(status.code().unwrap_or(1).clamp(0, 255) as u8),
        Err(err) => {
            eprintln!("Could not wait for the game process: {err}");
            ExitCode::FAILURE
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{package_relative_path, safe_relative_path};

    #[test]
    fn accepts_package_relative_windows_paths() {
        assert!(safe_relative_path(r"Game\Binaries\Game.exe").is_some());
        assert_eq!(
            package_relative_path(r"\Game\Binaries\Game.exe").unwrap(),
            std::path::PathBuf::from("Game/Binaries/Game.exe")
        );
    }

    #[test]
    fn rejects_paths_that_escape_or_select_an_alternate_stream() {
        assert!(safe_relative_path(r"..\outside.exe").is_none());
        assert!(safe_relative_path(r"C:\outside.exe").is_none());
        assert!(safe_relative_path(r"\outside.exe").is_none());
        assert!(safe_relative_path(r"game.exe:stream").is_none());
        assert!(package_relative_path(r"\..\outside.exe").is_none());
    }
}
