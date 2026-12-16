# Wasla for Windows

The island of your screen, for Windows: a pill at the top centre that opens on hover — Accueil, Messages
(WhatsApp, Gmail, Outlook, Meta… with replies from the card), Salat and Réglages. Tauri 2 (Rust + WebView2).

- `npm run tauri dev` — run it (on a Mac too, for the interface).
- `http://localhost:5420/?preview=open&tab=home` (after `npm run dev`) — the interface in a browser, no app:
  `preview=closed | open&tab=home|messages|clip|files|tools|cam|tasks|salat|settings | reader | smart | toast | prayer | rappel | onboard`.
- Every push to `main` that touches `windows/` builds the installer on GitHub Actions (Windows): the run's
  artifact **Wasla-Windows** holds `Wasla_x.y.z_x64-setup.exe` and the `.msi`. A second job runs `cargo audit`
  and `npm audit`.

The account pages share `src-tauri/bridge/notify.js` with the Mac app (`mac/Resources/Bridge/notify.js`).
