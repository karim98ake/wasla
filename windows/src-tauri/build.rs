fn main() {
    // `bridge` is the one command the account pages (WhatsApp Web, Gmail…) may call: it gets its own
    // permission so the remote capability can grant it and nothing else.
    tauri_build::try_build(
        tauri_build::Attributes::new().app_manifest(tauri_build::AppManifest::new().commands(&[
            "bridge", "acct_open", "acct_show", "acct_eval", "acct_reload", "acct_remove", "set_hit", "island_focus", "quit",
            "clip_text", "clip_image", "shot_screen", "shot_window", "file_info", "read_b64", "write_b64", "list_dir",
            "delete_file", "rename_files", "zip_files", "unzip_file", "img_convert", "media_now", "media_cmd",
        ])),
    )
    .expect("failed to run tauri-build");
}
