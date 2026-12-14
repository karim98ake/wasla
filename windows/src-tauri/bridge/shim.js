// Wasla (Tauri) — runs before notify.js in every account page: how the page hands things to the app.
(function () {
  if (window.__islandPost) return;
  window.__islandPost = function (m) {
    try { window.__TAURI_INTERNALS__.invoke("bridge", { msg: m }); } catch (e) {}
  };
  // The app runs page code with a request id and gets the answer back the same way.
  window.__waslaRun = async function (req, f) {
    let v;
    try { v = await f(); } catch (e) { v = "error: " + (e && e.message ? e.message : e); }
    window.__islandPost({ type: "result", req: req, value: v === undefined ? null : v });
  };
})();
