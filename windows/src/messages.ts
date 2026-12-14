// « Messages »: each account is a hidden web page with notify.js; its notifications come here as cards
// with a reply box. Same behaviour as the Mac app (Messages.swift).
import { listen } from '@tauri-apps/api/event'
import { invoke } from '@tauri-apps/api/core'
import { call, get, set, uid, KINDS, type Account, type Incoming, type Kind } from './store'
import { t } from './i18n'

const waiting = new Map<string, (v: unknown) => void>()
const loadedAt = new Map<string, number>()
let hideTimer: number | undefined

/** Runs code in an account's page and gets its answer (the page posts it back with the request id). */
export function run(account: string, code: string, timeout = 20000): Promise<unknown> {
  const req = uid()
  return new Promise((resolve) => {
    const timer = window.setTimeout(() => { waiting.delete(req); resolve('timeout') }, timeout)
    waiting.set(req, (v) => { clearTimeout(timer); resolve(v) })
    call('acct_eval', { id: account, js: `window.__waslaRun(${JSON.stringify(req)}, () => (${code}))` }).then((r) => {
      if (r === undefined) { /* eval failed or page missing: the timeout answers */ }
    })
  })
}
const J = JSON.stringify

export function startAccounts() {
  for (const a of get().accounts) openPage(a)
  listen<{ account: string; msg: any }>('bridge', ({ payload: { account, msg } }) => {
    if (!msg || typeof msg !== 'object') return
    if (msg.type === 'notify') {
      const inc: Incoming = { id: uid(), account, nid: String(msg.id), title: String(msg.title || ''), body: String(msg.body || ''), at: Date.now() }
      set({ feed: [inc, ...get().feed].slice(0, 60) })
      show(inc)
    } else if (msg.type === 'unread') {
      set({ unread: { ...get().unread, [account]: Number(msg.n) || 0 } })
    } else if (msg.type === 'result') {
      waiting.get(String(msg.req))?.(msg.value)
      waiting.delete(String(msg.req))
    } else if (msg.type === 'ready') {
      loadedAt.set(account, loadedAt.get(account) ?? Date.now())
    }
  })
  // Économie: a hidden page that has run for 3 h is reloaded (WhatsApp Web grows to 1 GB+ over a day).
  window.setInterval(() => {
    if (!get().economy) return
    for (const a of get().accounts) {
      const since = loadedAt.get(a.id) ?? Date.now()
      const busy = get().toast?.account === a.id || get().recording
      if (!busy && Date.now() - since > 3 * 3600e3) { reload(a.id); }
    }
  }, 5 * 60e3)
}

async function openPage(a: Account) {
  loadedAt.set(a.id, Date.now())
  try { await invoke('acct_open', { id: a.id, url: KINDS[a.kind].url, title: a.name }); return true }
  catch (e) { set({ status: `${a.name} : ${e}` }); window.setTimeout(() => set({ status: null }), 8000); return false }
}

export async function addAccount(kind: Kind) {
  const same = get().accounts.filter((a) => a.kind === kind).length
  const a: Account = { id: uid(), kind, name: KINDS[kind].title + (same ? ` ${same + 1}` : '') }
  set({ accounts: [...get().accounts, a], open: false })
  if (await openPage(a)) await call('acct_show', { id: a.id })
}
export function removeAccount(id: string) {
  set({ accounts: get().accounts.filter((a) => a.id !== id), feed: get().feed.filter((m) => m.account !== id) })
  call('acct_remove', { id })
}
export function reload(id: string) {
  const a = get().accounts.find((x) => x.id === id); if (!a) return
  loadedAt.set(id, Date.now())
  call('acct_reload', { id, url: KINDS[a.kind].url })
}
export const showPage = (id: string) => call('acct_show', { id })

function show(inc: Incoming) {
  const pending = [...get().pending, inc]
  if (get().toast) { set({ pending }); return }
  set({ pending, toast: inc, reply: '' })
  scheduleHide(9)
}
export function scheduleHide(sec: number) {
  clearTimeout(hideTimer)
  hideTimer = window.setTimeout(() => {
    const st = get()
    if (st.hoverCard || st.reply.trim() || st.recording) { scheduleHide(4); return }
    set({ toast: null, pending: [] })
  }, sec * 1000)
}
/** « Plus tard »: the next waiting message, or close. */
export function next() {
  const st = get()
  const pending = st.toast ? st.pending.filter((p) => p.id !== st.toast!.id) : st.pending
  set({ pending, toast: pending[0] ?? null, reply: '' })
  if (pending[0]) scheduleHide(9)
}
function flash(text: string) { set({ status: text }); window.setTimeout(() => { if (get().status === text) set({ status: null }) }, 3000) }

export async function reply(inc: Incoming, text: string) {
  const body = text.trim(); if (!body) return
  const r = await run(inc.account, `window.__island.reply(${J(inc.nid)}, ${J(body)})`)
  if (r === 'sent') { flash('✓ ' + t('sent')); next() }
  else { flash(t('notSent')); set({ toast: null, pending: [] }); showPage(inc.account) }
}
/** Opens that conversation / mail in its page, in its own window. */
export function openIncoming(inc: Incoming) {
  set({ toast: null, pending: [], open: false })
  run(inc.account, `window.__island.open(${J(inc.nid)})`, 4000)
  showPage(inc.account)
}
export async function voice(inc: Incoming, action: 'start' | 'send' | 'cancel') {
  const r = await run(inc.account, `window.__island.voice(${J(action === 'start' ? inc.nid : '')}, ${J(action)})`)
  if (action === 'start') {
    if (r === 'recording') set({ recording: inc.id, recordingSince: Date.now() })
    else flash(t('voiceFail'))
  } else {
    set({ recording: null })
    if (action === 'send' && r === 'sent') { flash('✓ ' + t('sent')); next() }
  }
}
export const kindOf = (id: string) => get().accounts.find((a) => a.id === id)
