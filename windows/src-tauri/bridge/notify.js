// Island bridge, injected into every « Messages » account page (WhatsApp Web, Meta Business Suite, Gmail…).
// Plain JS, no platform code, so the Windows version (WebView2) can inject the same file.
// Idea from MultiZap (MIT, github.com/victorandraad/MultiZap): web pages in an embedded web view get no
// Web Notifications, so we stand in for them and hand each one to the app.
(function () {
  if (window.__island) return;
  const post = (m) => {
    try {
      if (window.__islandPost) window.__islandPost(m);                       // Wasla for Windows (Tauri)
      else if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.island) window.webkit.messageHandlers.island.postMessage(m);
      else if (window.chrome && window.chrome.webview) window.chrome.webview.postMessage(m);
    } catch (e) {}
  };
  const shown = new Map();
  let seq = 0;
  let lastReal = 0;   // when the page itself last sent a notification

  class IslandNotification extends EventTarget {
    constructor(title, options) {
      super();
      options = options || {};
      this.title = String(title || "");
      this.body = String(options.body || "");
      this.tag = options.tag || "";
      this.icon = options.icon || "";
      this.data = options.data;
      this.onclick = null; this.onclose = null; this.onshow = null; this.onerror = null;
      this.__id = "n" + (++seq);
      if (!options.__mail) lastReal = Date.now();
      shown.set(this.__id, this);
      if (shown.size > 60) shown.delete(shown.keys().next().value);
      post({ type: "notify", id: this.__id, title: this.title, body: this.body, tag: String(this.tag), icon: typeof this.icon === "string" ? this.icon : "" });
      setTimeout(() => { if (this.onshow) try { this.onshow(new Event("show")); } catch (e) {} }, 0);
    }
    close() { if (this.onclose) try { this.onclose(new Event("close")); } catch (e) {} }
    static get permission() { return "granted"; }
    static requestPermission(cb) { if (cb) cb("granted"); return Promise.resolve("granted"); }
    static get maxActions() { return 0; }
  }
  window.Notification = IslandNotification;
  try {
    if (window.ServiceWorkerRegistration) {
      ServiceWorkerRegistration.prototype.showNotification = function (title, options) { new IslandNotification(title, options); return Promise.resolve(); };
      ServiceWorkerRegistration.prototype.getNotifications = function () { return Promise.resolve([]); };
    }
    if (navigator.permissions && navigator.permissions.query) {
      const q = navigator.permissions.query.bind(navigator.permissions);
      navigator.permissions.query = (d) => (d && d.name === "notifications") ? Promise.resolve({ state: "granted", onchange: null }) : q(d);
    }
  } catch (e) {}

  // Mail pages (Gmail, Outlook) only send Web Notifications when « desktop notifications » is switched on in
  // their own settings, which is off by default. So when the unread count goes up, read the newest unread
  // row from the list and stand in for the notification ourselves.
  const mailRows = new Set();
  const isGmail = /mail\.google\.com$/.test(location.host);
  const isOutlook = /outlook\.(office|live)\.com$|outlook\.office365\.com$/.test(location.host);
  const txt = (el) => (el && el.textContent || "").replace(/\s+/g, " ").trim();
  const newestMail = () => {
    if (isGmail) {
      const row = document.querySelector("tr.zE");          // Gmail: unread rows carry the class zE
      if (!row) return null;
      const who = row.querySelector("span[email]");
      const tid = row.querySelector("[data-legacy-thread-id]")?.getAttribute("data-legacy-thread-id") || "";
      return { row, tid, key: (row.id || "") + txt(row).slice(0, 80), title: (who && (who.getAttribute("name") || txt(who))) || txt(row.querySelector(".yW")) || "Gmail",
               body: [txt(row.querySelector(".bog")), txt(row.querySelector(".y2")).replace(/^[-–—\s]+/, "")].filter(Boolean).join(" — ") };
    }
    if (isOutlook) {
      const row = document.querySelector('[role="option"][aria-label*="Unread"], [role="option"][aria-label*="Non lu"]');
      if (!row) return null;
      const label = row.getAttribute("aria-label") || txt(row);
      return { row, key: label.slice(0, 120), title: "Outlook", body: label.replace(/^(Unread|Non lu)\s*/i, "").slice(0, 160) };
    }
    return null;
  };

  // Unread count from the tab title: "(3) WhatsApp", "Inbox (12) - …".
  let last = -1;
  setInterval(() => {
    const m = document.title.match(/\((\d+)\)/);
    const n = m ? parseInt(m[1], 10) : 0;
    if (n !== last) {
      const grew = last >= 0 && n > last;
      last = n; post({ type: "unread", n: n });
      if (grew && (isGmail || isOutlook)) setTimeout(() => {
        if (Date.now() - lastReal < 8000) return;            // the page already sent its own notification
        const mail = newestMail();
        if (!mail || mailRows.has(mail.key)) return;
        mailRows.add(mail.key);
        const note = new IslandNotification(mail.title, { body: mail.body, tag: "mail", __mail: true });
        // open that mail straight away: by its thread id (the row may have been re-drawn since), else the row
        note.onclick = () => {
          try {
            if (isGmail && mail.tid) location.hash = "#inbox/" + mail.tid;
            else if (mail.row.isConnected) mail.row.click();
            else { const r = newestMail(); if (r) r.row.click(); }
          } catch (e) {}
        };
      }, 900);
    }
    // remember what is already unread at load, so only new mail makes a card
    if (last >= 0 && mailRows.size === 0 && (isGmail || isOutlook)) { const m0 = newestMail(); if (m0) mailRows.add(m0.key); }
  }, 1500);

  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  const click = (id) => {
    const n = shown.get(id);
    if (!n) return false;
    const ev = new Event("click");
    try { if (n.onclick) n.onclick(ev); n.dispatchEvent(ev); } catch (e) {}
    return true;
  };

  window.__island = {
    // Opens the conversation a notification came from (the page's own click handler).
    open: (id) => click(id),
    // Opens the conversation, types the text in its box and sends it. WhatsApp Web first; other sites get
    // the text typed and Enter pressed in the focused box.
    reply: async (id, text) => {
      if (!click(id)) return "no-notification";
      if (isGmail) return gmailReply(text);
      for (let i = 0; i < 20; i++) {
        await sleep(150);
        const box = document.querySelector('footer [contenteditable="true"]') || document.querySelector('[contenteditable="true"][role="textbox"]');
        if (box) {
          box.focus();
          document.execCommand("insertText", false, text);
          await sleep(250);
          const send = document.querySelector('button[aria-label="Send"], button[aria-label="Envoyer"], [data-icon="send"], [data-icon="wds-ic-send-filled"]');
          if (send) (send.closest("button") || send).click();
          else box.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", code: "Enter", keyCode: 13, which: 13, bubbles: true }));
          return "sent";
        }
      }
      return "no-box";
    },
  };
  // Gmail: the click opened the mail; press « Répondre », type in the body, press « Envoyer ».
  const visible = (e) => e && e.offsetParent !== null;
  const pick = (sels) => { for (const s of sels) for (const e of document.querySelectorAll(s)) if (visible(e)) return e; return null; };
  const G_REPLY = ['span.ams.bkH', '[role="link"].ams.bkH', 'div[role="button"][aria-label="Reply"]', 'div[role="button"][aria-label="Répondre"]',
                   '[data-tooltip="Reply"]', '[data-tooltip="Répondre"]', '[aria-label="Reply"]', '[aria-label="Répondre"]'];
  const G_BODY = ['div[aria-label="Message Body"][contenteditable="true"]', 'div[aria-label="Corps du message"][contenteditable="true"]',
                  'div[g_editable="true"][contenteditable="true"]', 'div.Am.aiL[contenteditable="true"]', 'div.editable[contenteditable="true"]'];
  const G_SEND = ['div[role="button"].T-I.aoO', 'div[role="button"][data-tooltip^="Send"]', 'div[role="button"][data-tooltip^="Envoyer"]',
                  'div[role="button"][aria-label^="Send"]', 'div[role="button"][aria-label^="Envoyer"]'];
  const gmailReply = async (text) => {
    let body = null;
    for (let i = 0; i < 40 && !body; i++) {
      await sleep(200);
      body = pick(G_BODY);
      if (!body) { const r = pick(G_REPLY); if (r) { r.click(); await sleep(500); body = pick(G_BODY); } }
    }
    if (!body) return "no-box";
    body.focus();
    document.execCommand("insertText", false, text);
    await sleep(400);
    const send = pick(G_SEND);
    if (send) {
      for (const t of ["mousedown", "mouseup", "click"]) send.dispatchEvent(new MouseEvent(t, { bubbles: true, cancelable: true, view: window }));
    } else {
      body.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", code: "Enter", keyCode: 13, which: 13, metaKey: true, bubbles: true }));
    }
    await sleep(800);
    return pick(G_BODY) === body && body.isConnected && visible(body) && (body.innerText || "").includes(text) ? "not-sent" : "sent";
  };
  // Voice notes: WhatsApp Web's own mic button in the open conversation (the page records and sends).
  const firstOf = (sels) => { for (const s of sels) { const e = document.querySelector(s); if (e) return e.closest("button") || e.closest('[role="button"]') || e; } return null; };
  const MIC = ['button[aria-label="Voice message"]', 'button[aria-label="Message vocal"]', '[aria-label="Voice message"]', '[aria-label="Message vocal"]', '[data-icon="ptt"]', '[data-icon="mic-outlined"]', '[data-icon="wds-ic-mic"]', '[data-icon="audio-download"]'];
  const SEND = ['button[aria-label="Send"]', 'button[aria-label="Envoyer"]', '[aria-label="Send"]', '[aria-label="Envoyer"]', '[data-icon="send"]', '[data-icon="wds-ic-send-filled"]'];
  const DEL = ['button[aria-label="Delete"]', 'button[aria-label="Supprimer"]', '[aria-label="Cancel"]', '[data-icon="delete"]', '[data-icon="wds-ic-delete"]', '[data-icon="x-alt"]'];
  window.__island.voice = async (id, action) => {
    if (action === "start") {
      if (id) click(id);
      for (let i = 0; i < 20; i++) { await sleep(150); const m = firstOf(MIC); if (m) { m.click(); return "recording"; } }
      return "no-mic";
    }
    const b = firstOf(action === "send" ? SEND : DEL);
    if (b) { b.click(); return action === "send" ? "sent" : "cancelled"; }
    // not found: say what the bar holds, so the log shows the new label
    const bar = [...document.querySelectorAll("footer button, footer [role=button], footer [data-icon]")].map((e) => e.getAttribute("aria-label") || e.getAttribute("data-icon")).filter(Boolean);
    return "no-button " + bar.slice(0, 12).join("|");
  };
  post({ type: "ready", url: location.host });
})();
