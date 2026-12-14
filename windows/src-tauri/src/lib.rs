//! Wasla for Windows: the island (one transparent, always-on-top window at the top of the screen) and the
//! « Messages » accounts (one web view each, its own storage folder, the shared notify.js bridge).
mod feats;
use serde_json::json;
use std::sync::{Arc, Mutex};
use std::time::Duration;
use tauri::{
    menu::{Menu, MenuItem},
    tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent},
    AppHandle, Emitter, Manager, PhysicalPosition, WebviewUrl, WebviewWindow, WebviewWindowBuilder,
};

const BRIDGE: &str = concat!(include_str!("../bridge/shim.js"), "\n", include_str!("../bridge/notify.js"));
/// Plain Edge on Windows: WhatsApp Web and Google sign-in accept it (a web view's own agent is refused by some).
const UA: &str = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36 Edg/131.0.0.0";
/// Sign-in pages and popups on these domains stay inside the account's page; every other link opens in the browser.
const OWN: &[&str] = &[
    "whatsapp.com", "whatsapp.net", "facebook.com", "fbcdn.net", "instagram.com", "messenger.com", "google.com",
    "gstatic.com", "googleusercontent.com", "office.com", "live.com", "microsoft.com", "microsoftonline.com",
    "outlook.com", "office365.com", "msauth.net", "msftauth.net",
];

fn is_own(u: &url::Url) -> bool {
    if !matches!(u.scheme(), "https" | "http") { return true; }       // about:, blob:, data:…
    let h = u.host_str().unwrap_or("");
    OWN.iter().any(|d| h == *d || h.ends_with(&format!(".{d}")))
}

/// The island's shape in its window (CSS pixels), sent by the page each time it changes.
#[derive(Default)]
struct Hit(Mutex<(f64, f64, f64, f64)>);

#[tauri::command]
fn bridge(window: WebviewWindow, msg: serde_json::Value) {
    let id = window.label().trim_start_matches("acct-").to_string();
    let _ = window.app_handle().emit_to("island", "bridge", json!({ "account": id, "msg": msg }));
}

#[tauri::command]
fn set_hit(hit: tauri::State<Hit>, x: f64, y: f64, w: f64, h: f64) { *hit.0.lock().unwrap() = (x, y, w, h); }

#[tauri::command]
fn island_focus(app: AppHandle) { if let Some(w) = app.get_webview_window("island") { let _ = w.set_focus(); } }

#[tauri::command]
fn quit(app: AppHandle) { app.exit(0) }

/// Creates the account's page (hidden) if it isn't there yet.
#[tauri::command]
async fn acct_open(app: AppHandle, id: String, url: String, title: String) -> Result<(), String> {
    let label = format!("acct-{id}");
    if app.get_webview_window(&label).is_some() { return Ok(()); }
    let dir = app.path().app_data_dir().map_err(|e| e.to_string())?.join("accounts").join(&id);
    let opener = app.clone();
    let b = WebviewWindowBuilder::new(&app, &label, WebviewUrl::External(url.parse().map_err(|e| format!("{e}"))?))
        .title(format!("{title} — Wasla"))
        .inner_size(1180.0, 820.0)
        .min_inner_size(720.0, 520.0)
        .visible(false)
        .center()
        .initialization_script(BRIDGE)
        .user_agent(UA)
        .data_directory(dir)
        .background_throttling(tauri::utils::config::BackgroundThrottlingPolicy::Disabled)
        // WebView2's « allow the microphone? » bubble would open on a hidden window and never be seen:
        // the accounts' own pages get the mic (voice notes), the rest keeps asking.
        .on_permission_request(|_, kind| match kind {
            tauri::webview::PermissionKind::Microphone => tauri::webview::PermissionResponse::Allow,
            _ => tauri::webview::PermissionResponse::Default,
        })
        .on_navigation(move |u| {
            if is_own(u) { return true; }
            let _ = tauri_plugin_opener::OpenerExt::opener(&opener).open_url(u.as_str(), None::<&str>);
            false
        });
    let w = b.build().map_err(|e| e.to_string())?;
    // closing the window only hides it: the page keeps running so its messages keep coming
    let w2 = w.clone();
    w.on_window_event(move |e| {
        if let tauri::WindowEvent::CloseRequested { api, .. } = e { api.prevent_close(); let _ = w2.hide(); }
    });
    Ok(())
}

#[tauri::command]
async fn acct_show(app: AppHandle, id: String) {
    if let Some(w) = app.get_webview_window(&format!("acct-{id}")) {
        let _ = w.show(); let _ = w.unminimize(); let _ = w.set_focus();
    }
}

#[tauri::command]
fn acct_eval(app: AppHandle, id: String, js: String) -> Result<(), String> {
    let w = app.get_webview_window(&format!("acct-{id}")).ok_or("no-page")?;
    w.eval(&js).map_err(|e| e.to_string())
}

#[tauri::command]
fn acct_reload(app: AppHandle, id: String, url: String) -> Result<(), String> {
    let w = app.get_webview_window(&format!("acct-{id}")).ok_or("no-page")?;
    w.navigate(url.parse().map_err(|e| format!("{e}"))?).map_err(|e| e.to_string())
}

/// Deletes the account: its window and its storage folder (sign-in, cookies).
#[tauri::command]
fn acct_remove(app: AppHandle, id: String) {
    if let Some(w) = app.get_webview_window(&format!("acct-{id}")) { let _ = w.destroy(); }
    if let Ok(d) = app.path().app_data_dir() {
        let dir = d.join("accounts").join(&id);
        // the web view lets go of its files a moment after it closes
        std::thread::spawn(move || for _ in 0..10 {
            std::thread::sleep(Duration::from_millis(600));
            if std::fs::remove_dir_all(&dir).is_ok() || !dir.exists() { break; }
        });
    }
}

/// Top centre of the main screen.
fn place(w: &WebviewWindow) {
    let Ok(Some(m)) = w.primary_monitor() else { return };
    let Ok(s) = w.outer_size() else { return };
    let x = m.position().x + (m.size().width as i32 - s.width as i32) / 2;
    let _ = w.set_position(PhysicalPosition::new(x, m.position().y));
}

/// The window lets clicks through everywhere but on the island: the pointer is checked here, and the page is
/// told when it comes in or goes out (it opens and closes the island itself).
fn watch_pointer(app: AppHandle) {
    std::thread::spawn(move || {
        let mut last = None;
        loop {
            std::thread::sleep(Duration::from_millis(40));
            let Some(w) = app.get_webview_window("island") else { continue };
            let (Ok(c), Ok(p), Ok(k)) = (app.cursor_position(), w.outer_position(), w.scale_factor()) else { continue };
            let (x, y) = ((c.x - p.x as f64) / k, (c.y - p.y as f64) / k);
            let (hx, hy, hw, hh) = *app.state::<Hit>().0.lock().unwrap();
            let inside = hw > 0.0 && x >= hx - 4.0 && x <= hx + hw + 4.0 && y >= hy - 4.0 && y <= hy + hh + 4.0;
            if last != Some(inside) {
                let _ = w.set_ignore_cursor_events(!inside);
                let _ = w.emit("pointer", inside);
                last = Some(inside);
            }
        }
    });
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    let shown = Arc::new(Mutex::new(false));
    tauri::Builder::default()
        .plugin(tauri_plugin_single_instance::init(|app, _, _| { let _ = app.emit_to("island", "open", "home"); }))
        .plugin(tauri_plugin_autostart::init(tauri_plugin_autostart::MacosLauncher::LaunchAgent, None))
        .plugin(tauri_plugin_opener::init())
        .plugin(tauri_plugin_dialog::init())
        .plugin(
            tauri_plugin_global_shortcut::Builder::new()
                .with_shortcuts(["ctrl+shift+v", "ctrl+shift+space"]).expect("shortcuts")
                .with_handler(|app, sc, e| {
                    if e.state() != tauri_plugin_global_shortcut::ShortcutState::Pressed { return; }
                    let tab = if sc.matches(tauri_plugin_global_shortcut::Modifiers::CONTROL | tauri_plugin_global_shortcut::Modifiers::SHIFT, tauri_plugin_global_shortcut::Code::KeyV) { "clip" } else { "home" };
                    if let Some(w) = app.get_webview_window("island") { let _ = w.set_focus(); }
                    let _ = app.emit_to("island", "open", tab);
                })
                .build(),
        )
        .manage(Hit::default())
        .manage(feats::ClipSelf(std::sync::Mutex::new((String::new(), 0))))
        .invoke_handler(tauri::generate_handler![
            bridge, set_hit, island_focus, quit, acct_open, acct_show, acct_eval, acct_reload, acct_remove,
            feats::clip_text, feats::clip_image, feats::shot_screen, feats::shot_window, feats::file_info, feats::read_b64,
            feats::write_b64, feats::list_dir, feats::delete_file, feats::rename_files, feats::zip_files, feats::unzip_file,
            feats::img_convert, feats::media_now, feats::media_cmd
        ])
        .setup(move |app| {
            let w = app.get_webview_window("island").expect("island window");
            place(&w);
            let _ = w.set_ignore_cursor_events(true);
            let _ = w.show();
            *shown.lock().unwrap() = true;
            // the screen changed (resolution, second screen): back to the top centre
            let w2 = w.clone();
            w.on_window_event(move |e| if let tauri::WindowEvent::ScaleFactorChanged { .. } = e { place(&w2) });
            watch_pointer(app.handle().clone());
            feats::watch_clipboard(app.handle().clone());

            let open = MenuItem::with_id(app, "open", "Ouvrir Wasla", true, None::<&str>)?;
            let settings = MenuItem::with_id(app, "settings", "Réglages", true, None::<&str>)?;
            let quit = MenuItem::with_id(app, "quit", "Quitter", true, None::<&str>)?;
            let menu = Menu::with_items(app, &[&open, &settings, &quit])?;
            TrayIconBuilder::with_id("wasla")
                .icon(app.default_window_icon().unwrap().clone())
                .tooltip("Wasla")
                .menu(&menu)
                .show_menu_on_left_click(false)
                .on_menu_event(|app, e| match e.id.as_ref() {
                    "open" => { let _ = app.emit_to("island", "open", "home"); }
                    "settings" => { let _ = app.emit_to("island", "open", "settings"); }
                    "quit" => app.exit(0),
                    _ => {}
                })
                .on_tray_icon_event(|t, e| {
                    if let TrayIconEvent::Click { button: MouseButton::Left, button_state: MouseButtonState::Up, .. } = e {
                        let _ = t.app_handle().emit_to("island", "open", "home");
                    }
                })
                .build(app)?;
            Ok(())
        })
        .run(tauri::generate_context!())
        .expect("error while running Wasla");
}
