//! Everything the island does on the PC besides the window: clipboard history, screenshots, file tools,
//! the music that plays (Windows media session), files for notes and PDFs.
use base64::Engine;
use serde::Serialize;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::Duration;
use tauri::{AppHandle, Emitter, Manager};

fn b64() -> base64::engine::GeneralPurpose { base64::engine::general_purpose::STANDARD }
fn stamp() -> String {
    let t = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap_or_default();
    format!("{}", t.as_millis())
}
/// Pictures\Wasla (screenshots), Documents\Wasla\… (notes).
pub fn out_dir(app: &AppHandle, kind: &str) -> PathBuf {
    let base = match kind {
        "shots" => app.path().picture_dir().map(|p| p.join("Wasla")),
        _ => app.path().document_dir().map(|p| p.join("Wasla").join(kind)),
    }
    .unwrap_or_else(|_| std::env::temp_dir().join("Wasla"));
    let _ = std::fs::create_dir_all(&base);
    base
}
/// `name.ext` → `name 2.ext` while it exists.
fn free(p: PathBuf) -> PathBuf {
    if !p.exists() { return p; }
    let stem = p.file_stem().and_then(|s| s.to_str()).unwrap_or("fichier").to_string();
    let ext = p.extension().and_then(|s| s.to_str()).map(|e| format!(".{e}")).unwrap_or_default();
    let dir = p.parent().map(Path::to_path_buf).unwrap_or_default();
    (2..).map(|i| dir.join(format!("{stem} {i}{ext}"))).find(|q| !q.exists()).unwrap()
}

// ---------- clipboard ----------
/// What we put on the clipboard ourselves (not added to the history again).
pub struct ClipSelf(pub Mutex<(String, u64)>);
fn img_key(w: usize, h: usize, b: &[u8]) -> u64 {
    let mut k = (w as u64) << 32 | h as u64;
    for (i, x) in b.iter().step_by((b.len() / 4096).max(1)).enumerate() { k = k.wrapping_mul(31).wrapping_add(*x as u64 ^ i as u64); }
    k
}
pub fn watch_clipboard(app: AppHandle) {
    std::thread::spawn(move || {
        let Ok(mut cb) = arboard::Clipboard::new() else { return };
        let (mut last_t, mut last_i) = (cb.get_text().unwrap_or_default(), 0u64);
        if let Ok(i) = cb.get_image() { last_i = img_key(i.width, i.height, &i.bytes); }
        loop {
            std::thread::sleep(Duration::from_millis(700));
            if let Ok(t) = cb.get_text() {
                if t != last_t {
                    last_t = t.clone();
                    let mine = app.state::<ClipSelf>().0.lock().unwrap().0 == t;
                    if !mine && !t.trim().is_empty() { let _ = app.emit_to("island", "clip", serde_json::json!({ "kind": "text", "text": t })); }
                    continue;
                }
            }
            if let Ok(i) = cb.get_image() {
                let k = img_key(i.width, i.height, &i.bytes);
                if k != last_i {
                    last_i = k;
                    if app.state::<ClipSelf>().0.lock().unwrap().1 == k { continue; }
                    let dir = app.path().app_data_dir().map(|d| d.join("clips")).unwrap_or_else(|_| std::env::temp_dir());
                    let _ = std::fs::create_dir_all(&dir);
                    let path = dir.join(format!("{}.png", stamp()));
                    if let Some(buf) = image::RgbaImage::from_raw(i.width as u32, i.height as u32, i.bytes.into_owned()) {
                        if buf.save(&path).is_ok() {
                            let _ = app.emit_to("island", "clip", serde_json::json!({ "kind": "image", "path": path, "w": i.width, "h": i.height }));
                        }
                    }
                }
            }
        }
    });
}
#[tauri::command]
pub fn clip_text(app: AppHandle, text: String) -> Result<(), String> {
    app.state::<ClipSelf>().0.lock().unwrap().0 = text.clone();
    arboard::Clipboard::new().and_then(|mut c| c.set_text(text)).map_err(|e| e.to_string())
}
#[tauri::command]
pub fn clip_image(app: AppHandle, path: String) -> Result<(), String> {
    let img = image::open(&path).map_err(|e| e.to_string())?.to_rgba8();
    let (w, h) = (img.width() as usize, img.height() as usize);
    let bytes = img.into_raw();
    app.state::<ClipSelf>().0.lock().unwrap().1 = img_key(w, h, &bytes);
    arboard::Clipboard::new()
        .and_then(|mut c| c.set_image(arboard::ImageData { width: w, height: h, bytes: bytes.into() }))
        .map_err(|e| e.to_string())
}

// ---------- screenshots ----------
#[tauri::command]
pub fn shot_screen(app: AppHandle) -> Result<String, String> {
    let (x, y) = app.cursor_position().map(|p| (p.x as i32, p.y as i32)).unwrap_or((0, 0));
    let m = xcap::Monitor::from_point(x, y).or_else(|_| xcap::Monitor::all().map_err(|e| e.to_string()).and_then(|v| v.into_iter().next().ok_or("no screen".into()))).map_err(|e| format!("{e}"))?;
    let img = m.capture_image().map_err(|e| e.to_string())?;
    let p = free(out_dir(&app, "shots").join(format!("Capture {}.png", stamp())));
    img.save(&p).map_err(|e| e.to_string())?;
    Ok(p.to_string_lossy().into())
}
/// The window in front (not Wasla's own).
#[tauri::command]
pub fn shot_window(app: AppHandle) -> Result<String, String> {
    let wins = xcap::Window::all().map_err(|e| e.to_string())?;
    let w = wins
        .into_iter()
        .filter(|w| w.pid().map(|p| p != std::process::id()).unwrap_or(true))
        .filter(|w| !w.is_minimized().unwrap_or(true) && w.width().unwrap_or(0) > 120 && w.height().unwrap_or(0) > 80)
        .next()
        .ok_or("no window")?;
    let img = w.capture_image().map_err(|e| e.to_string())?;
    let p = free(out_dir(&app, "shots").join(format!("Fenêtre {}.png", stamp())));
    img.save(&p).map_err(|e| e.to_string())?;
    Ok(p.to_string_lossy().into())
}

// ---------- files ----------
#[derive(Serialize)]
pub struct Info { path: String, name: String, size: u64, dir: bool, ext: String }
#[tauri::command]
pub fn file_info(paths: Vec<String>) -> Vec<Info> {
    paths.into_iter().filter_map(|p| {
        let m = std::fs::metadata(&p).ok()?;
        let pb = PathBuf::from(&p);
        Some(Info {
            name: pb.file_name()?.to_string_lossy().into(),
            ext: pb.extension().map(|e| e.to_string_lossy().to_lowercase()).unwrap_or_default(),
            size: m.len(), dir: m.is_dir(), path: p,
        })
    }).collect()
}
#[tauri::command]
pub fn read_b64(path: String) -> Result<String, String> { std::fs::read(&path).map(|b| b64().encode(b)).map_err(|e| e.to_string()) }
/// Writes next to `near` (or in Documents\Wasla\<kind>) under a free name; returns the path.
#[tauri::command]
pub fn write_b64(app: AppHandle, name: String, data: String, near: Option<String>, kind: Option<String>) -> Result<String, String> {
    let dir = near.and_then(|n| PathBuf::from(n).parent().map(Path::to_path_buf)).unwrap_or_else(|| out_dir(&app, kind.as_deref().unwrap_or("Fichiers")));
    let p = free(dir.join(name));
    std::fs::write(&p, b64().decode(data).map_err(|e| e.to_string())?).map_err(|e| e.to_string())?;
    Ok(p.to_string_lossy().into())
}
#[tauri::command]
pub fn list_dir(app: AppHandle, kind: String) -> Vec<String> {
    let mut v: Vec<_> = std::fs::read_dir(out_dir(&app, &kind)).map(|r| r.filter_map(|e| e.ok()).map(|e| e.path()).collect()).unwrap_or_default();
    v.sort_by_key(|p| std::fs::metadata(p).and_then(|m| m.modified()).ok());
    v.reverse();
    v.into_iter().map(|p| p.to_string_lossy().into_owned()).collect()
}
#[tauri::command]
pub fn delete_file(path: String) -> Result<(), String> { std::fs::remove_file(path).map_err(|e| e.to_string()) }

#[tauri::command]
pub fn rename_files(paths: Vec<String>, base: String, start: u32) -> Result<Vec<String>, String> {
    let mut out = vec![];
    for (i, p) in paths.iter().enumerate() {
        let pb = PathBuf::from(p);
        let ext = pb.extension().map(|e| format!(".{}", e.to_string_lossy())).unwrap_or_default();
        let to = free(pb.with_file_name(format!("{} {}{}", base.trim(), start as usize + i, ext)));
        std::fs::rename(&pb, &to).map_err(|e| e.to_string())?;
        out.push(to.to_string_lossy().into_owned());
    }
    Ok(out)
}
fn add_to_zip<W: std::io::Write + std::io::Seek>(z: &mut zip::ZipWriter<W>, path: &Path, name: &str) -> Result<(), String> {
    let o = zip::write::SimpleFileOptions::default().compression_method(zip::CompressionMethod::Deflated);
    if path.is_dir() {
        z.add_directory(format!("{name}/"), o).map_err(|e| e.to_string())?;
        for e in std::fs::read_dir(path).map_err(|e| e.to_string())?.flatten() {
            add_to_zip(z, &e.path(), &format!("{name}/{}", e.file_name().to_string_lossy()))?;
        }
    } else {
        z.start_file(name, o).map_err(|e| e.to_string())?;
        std::io::copy(&mut std::fs::File::open(path).map_err(|e| e.to_string())?, z).map_err(|e| e.to_string())?;
    }
    Ok(())
}
#[tauri::command]
pub fn zip_files(paths: Vec<String>) -> Result<String, String> {
    let first = PathBuf::from(paths.first().ok_or("no file")?);
    let stem = if paths.len() == 1 { first.file_stem().map(|s| s.to_string_lossy().into_owned()).unwrap_or("Archive".into()) } else { "Archive".into() };
    let out = free(first.with_file_name(format!("{stem}.zip")));
    let mut z = zip::ZipWriter::new(std::fs::File::create(&out).map_err(|e| e.to_string())?);
    for p in &paths { let pb = PathBuf::from(p); add_to_zip(&mut z, &pb, &pb.file_name().unwrap().to_string_lossy())?; }
    z.finish().map_err(|e| e.to_string())?;
    Ok(out.to_string_lossy().into())
}
#[tauri::command]
pub fn unzip_file(path: String) -> Result<String, String> {
    let pb = PathBuf::from(&path);
    let out = free(pb.with_extension(""));
    let mut a = zip::ZipArchive::new(std::fs::File::open(&pb).map_err(|e| e.to_string())?).map_err(|e| e.to_string())?;
    a.extract(&out).map_err(|e| e.to_string())?;
    Ok(out.to_string_lossy().into())
}
/// Images: to png/jpg/webp, optionally narrower (max width) — « Convertir », « Redimensionner », « Compresser ».
#[tauri::command]
pub async fn img_convert(paths: Vec<String>, fmt: String, max_w: Option<u32>, quality: Option<u8>) -> Result<Vec<String>, String> {
    let mut out = vec![];
    for p in paths {
        let mut img = image::open(&p).map_err(|e| format!("{p}: {e}"))?;
        if let Some(w) = max_w { if img.width() > w { img = img.resize(w, u32::MAX, image::imageops::FilterType::Lanczos3); } }
        let pb = PathBuf::from(&p);
        let suffix = if max_w.is_some() { " petit" } else if quality.is_some() { " léger" } else { "" };
        let to = free(pb.with_file_name(format!("{}{}.{}", pb.file_stem().unwrap().to_string_lossy(), suffix, fmt)));
        match fmt.as_str() {
            "jpg" => {
                let f = std::fs::File::create(&to).map_err(|e| e.to_string())?;
                let mut enc = image::codecs::jpeg::JpegEncoder::new_with_quality(std::io::BufWriter::new(f), quality.unwrap_or(85));
                enc.encode_image(&img.to_rgb8()).map_err(|e| e.to_string())?;
            }
            _ => img.save(&to).map_err(|e| e.to_string())?,
        }
        out.push(to.to_string_lossy().into_owned());
    }
    Ok(out)
}

// ---------- the music that plays (Windows media session) ----------
#[derive(Serialize, Default)]
pub struct Playing { title: String, artist: String, playing: bool, app: String, pos: f64, len: f64 }

#[cfg(windows)]
mod media {
    use super::Playing;
    use windows::Media::Control::{GlobalSystemMediaTransportControlsSessionManager as Mgr, GlobalSystemMediaTransportControlsSessionPlaybackStatus as St};
    /// WinRT needs COM on this (worker) thread.
    fn com() { unsafe { let _ = windows::Win32::System::Com::CoInitializeEx(None, windows::Win32::System::Com::COINIT_MULTITHREADED); } }
    pub fn now() -> Option<Playing> {
        com();
        let m = Mgr::RequestAsync().ok()?.get().ok()?;
        let s = m.GetCurrentSession().ok()?;
        let p = s.TryGetMediaPropertiesAsync().ok()?.get().ok()?;
        let info = s.GetPlaybackInfo().ok()?;
        let tl = s.GetTimelineProperties().ok()?;
        let secs = |t: windows::Foundation::TimeSpan| t.Duration as f64 / 1e7;
        Some(Playing {
            title: p.Title().map(|h| h.to_string()).unwrap_or_default(),
            artist: p.Artist().map(|h| h.to_string()).unwrap_or_default(),
            playing: info.PlaybackStatus().map(|x| x == St::Playing).unwrap_or(false),
            app: s.SourceAppUserModelId().map(|h| h.to_string()).unwrap_or_default(),
            pos: tl.Position().map(secs).unwrap_or(0.0),
            len: tl.EndTime().map(secs).unwrap_or(0.0),
        })
    }
    pub fn cmd(c: &str) -> Option<()> {
        com();
        let m = Mgr::RequestAsync().ok()?.get().ok()?;
        let s = m.GetCurrentSession().ok()?;
        let r = match c { "next" => s.TrySkipNextAsync(), "prev" => s.TrySkipPreviousAsync(), _ => s.TryTogglePlayPauseAsync() };
        r.ok()?.get().ok()?;
        Some(())
    }
}
#[tauri::command]
pub async fn media_now() -> Option<Playing> {
    #[cfg(windows)] { return media::now().filter(|p| !p.title.is_empty()); }
    #[allow(unreachable_code)] None
}
#[tauri::command]
pub async fn media_cmd(cmd: String) {
    #[cfg(windows)] { let _ = media::cmd(&cmd); }
    let _ = cmd;
}
