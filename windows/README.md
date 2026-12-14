# Wasla for Windows

The island of your screen, for Windows: a pill at the top centre that opens on hover — Accueil, Messages
(WhatsApp, Gmail, Outlook, Meta… with replies from the card), Salat and Réglages. Tauri 2 (Rust + WebView2).

- `npm run tauri dev` — run it (on a Mac too, for the interface).
- `http://localhost:5420/?preview=open&tab=home` (after `npm run dev`) — the interface in a browser, no app:
  `preview=closed | open&tab=home|messages|salat|settings | toast | prayer | onboard`.
- Every push to `main` builds the installer on GitHub Actions (Windows): the run's artifact **Wasla-Windows**
  holds `Wasla_x.y.z_x64-setup.exe` and the `.msi`.

The account pages share `src-tauri/bridge/notify.js` with the Mac app (`island/Resources/Bridge/notify.js`).
