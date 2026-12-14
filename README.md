# Wasla — وصلة

The island of your screen. One repository for every version:

| Folder | What | Run |
|---|---|---|
| [`mac/`](mac) | macOS app (SwiftUI + AppKit), lives in the notch | `mac/scripts/run.sh` |
| [`windows/`](windows) | Windows app (Tauri 2, Rust + WebView2), a pill at the top of the screen | `cd windows && npm run tauri dev` · installer built by GitHub Actions |
| `landing/` | landing page — next | |

Both apps share the Messages bridge: `mac/Resources/Bridge/notify.js` and `windows/src-tauri/bridge/notify.js`
are the same file (keep them in step). The brand kit lives in `brand-kits` (project « Wasla »).
