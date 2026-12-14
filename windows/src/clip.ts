// Clipboard history (the PC's clipboard, watched in Rust) and the smart cards shown when something is copied:
// a link (clean its tracking, QR), a phone number (WhatsApp, call), an e-mail, a sum, a colour, an amount.
import { listen } from '@tauri-apps/api/event'
import { openUrl } from '@tauri-apps/plugin-opener'
import qrcode from 'qrcode-generator'
import { call, get, set, uid, type Clip, type SmartCard } from './store'
import { getLang, t } from './i18n'

let smartTimer: number | undefined

export function startClipboard() {
  listen<{ kind: 'text' | 'image'; text?: string; path?: string; w?: number; h?: number }>('clip', ({ payload: p }) => {
    const st = get()
    let clips = st.clips
    if (p.kind === 'text') {
      const old = clips.find((c) => c.kind === 'text' && c.text === p.text)
      clips = clips.filter((c) => c !== old)
      clips = [{ id: uid(), kind: 'text', text: p.text, at: Date.now(), pinned: old?.pinned }, ...clips]
      if (st.smartOn) smart(p.text!)
    } else {
      clips = [{ id: uid(), kind: 'image', path: p.path, w: p.w, h: p.h, at: Date.now() }, ...clips]
    }
    // keep every pinned one, 150 others, 30 pictures
    let pics = 0, n = 0
    clips = clips.filter((c) => c.pinned || (c.kind === 'image' ? ++pics <= 30 : true) && ++n <= 150)
    set({ clips })
  })
}

export async function copyClip(c: Clip) {
  if (c.kind === 'text') await call('clip_text', { text: c.text })
  else await call('clip_image', { path: c.path })
  set({ clips: [{ ...c, at: Date.now() }, ...get().clips.filter((x) => x.id !== c.id)], status: '✓ ' + t('copied') })
  window.setTimeout(() => set({ status: null }), 1500)
}
export const copyText = async (text: string) => {
  await call('clip_text', { text })
  set({ status: '✓ ' + t('copied') }); window.setTimeout(() => set({ status: null }), 1500)
}
export const togglePin = (id: string) => set({ clips: get().clips.map((c) => (c.id === id ? { ...c, pinned: !c.pinned } : c)) })
export const removeClip = (id: string) => set({ clips: get().clips.filter((c) => c.id !== id) })
export const clearClips = () => set({ clips: get().clips.filter((c) => c.pinned) })

// ---------- smart cards ----------
function show(card: SmartCard) {
  if (get().open || get().toast) return           // never over the open island or a message
  set({ smart: card })
  clearTimeout(smartTimer)
  const hide = () => { if (get().hoverCard) { smartTimer = window.setTimeout(hide, 3000) } else set({ smart: null }) }
  smartTimer = window.setTimeout(hide, 8000)
}
export const dismissSmart = () => { clearTimeout(smartTimer); set({ smart: null }) }
export async function runAction(a: string) {
  const i = a.indexOf(':'), kind = a.slice(0, i), arg = a.slice(i + 1)
  if (kind === 'open') await openUrl(arg)
  else if (kind === 'copy') await copyText(arg)
  dismissSmart()
}
const qr = (s: string) => { const q = qrcode(0, 'M'); q.addData(s); q.make(); return q.createDataURL(4, 1) }

const TRACK = /^(utm_|fbclid$|gclid$|igshid$|si$|ref$|mc_cid$|mc_eid$|yclid$|_hsenc$|_hsmi$)/
const CUR: Record<string, string> = { '$': 'USD', usd: 'USD', '€': 'EUR', eur: 'EUR', '£': 'GBP', gbp: 'GBP', mad: 'MAD', dh: 'MAD', dhs: 'MAD', dirham: 'MAD', dirhams: 'MAD' }
let rates: { at: number; r: Record<string, number> } | null = null

export async function smart(raw: string) {
  const s = raw.trim()
  if (!s || s.length > 500 || s.includes('\n')) return
  // link
  if (/^https?:\/\/\S+$/i.test(s)) {
    try {
      const u = new URL(s)
      const keys = [...u.searchParams.keys()]
      const kept = keys.filter((k) => !TRACK.test(k))
      let clean: string | null = null
      if (kept.length !== keys.length) { const c = new URL(s); keys.forEach((k) => { if (TRACK.test(k)) c.searchParams.delete(k) }); clean = c.toString() }
      const actions = [{ label: t('scOpen'), run: 'open:' + s }]
      if (clean) actions.push({ label: t('scClean'), run: 'copy:' + clean })
      show({ kind: 'link', title: u.host.replace(/^www\./, ''), lines: [clean ? t('scTracking') : s], source: s, qr: qr(clean || s), actions })
    } catch { /* not a URL */ }
    return
  }
  // e-mail
  if (/^[\w.+-]+@[\w-]+\.[\w.-]+$/.test(s)) { show({ kind: 'email', title: s, lines: [t('scEmail')], source: s, actions: [{ label: t('scMail'), run: 'open:mailto:' + s }] }); return }
  // phone
  const digits = s.replace(/[^\d+]/g, '')
  if (/^\+?[\d\s().-]{9,20}$/.test(s) && digits.replace('+', '').length >= 9) {
    let wa = digits.replace('+', '')
    if (wa.startsWith('0') && wa.length === 10) wa = '212' + wa.slice(1)       // a Moroccan 06… number
    show({ kind: 'phone', title: s, lines: [t('scPhone')], source: s, actions: [{ label: t('scWhatsApp'), run: 'open:https://wa.me/' + wa }, { label: t('scCall'), run: 'open:tel:' + digits }] })
    return
  }
  // colour
  const hex = s.match(/^#?([0-9a-f]{6}|[0-9a-f]{3})$/i)
  if (hex && /[a-f]/i.test(hex[1]) || /^#[0-9a-f]{3,6}$/i.test(s)) {
    let h = (hex ? hex[1] : s.slice(1)); if (h.length === 3) h = h.split('').map((x) => x + x).join('')
    const n = parseInt(h, 16), rgb = `rgb(${n >> 16}, ${(n >> 8) & 255}, ${n & 255})`
    show({ kind: 'color', title: '#' + h.toUpperCase(), lines: [rgb], source: '#' + h, actions: [{ label: 'RGB', run: 'copy:' + rgb }, { label: 'HEX', run: 'copy:#' + h.toUpperCase() }] })
    return
  }
  // a date is not a sum
  if (/^\d{1,4}[-/.]\d{1,2}[-/.]\d{1,4}$/.test(s)) return
  // a sum: digits and at least one operator
  if (/^[\d\s.,+\-*/×x÷%()^]+$/.test(s) && /\d\s*[+\-*/×x÷^%]\s*[\d(]/.test(s)) {
    try {
      const expr = s.replace(/,/g, '.').replace(/[×x]/g, '*').replace(/÷/g, '/').replace(/\^/g, '**').replace(/(\d+(?:\.\d+)?)%/g, '($1/100)')
      const v = Function(`"use strict";return (${expr})`)() as number
      if (Number.isFinite(v)) {
        const r = String(Math.round(v * 1e6) / 1e6)
        show({ kind: 'math', title: '= ' + r.replace('.', getLang() === 'en' ? '.' : ','), lines: [s], source: s, actions: [{ label: t('scCopyResult'), run: 'copy:' + r }] })
      }
    } catch { /* not a sum */ }
    return
  }
  // an amount with its currency
  const m = s.match(/^(?:(\$|€|£)\s*([\d\s.,]+)|([\d\s.,]+)\s*(\$|€|£|usd|eur|gbp|mad|dhs?|dirhams?))$/i)
  if (m) {
    const sym = (m[1] || m[4]).toLowerCase(), amount = parseFloat((m[2] || m[3]).replace(/\s/g, '').replace(/,(\d{1,2})$/, '.$1').replace(/,/g, ''))
    const from = CUR[sym]; if (!from || !Number.isFinite(amount)) return
    try {
      if (!rates || Date.now() - rates.at > 6 * 3600e3) {
        const j = await (await fetch('https://open.er-api.com/v6/latest/USD')).json()
        rates = { at: Date.now(), r: j.rates }
      }
      const toList = ['MAD', 'EUR', 'USD', 'GBP'].filter((x) => x !== from).slice(0, 3)
      const lines = toList.map((to) => `≈ ${(amount / rates!.r[from] * rates!.r[to]).toLocaleString('fr-FR', { maximumFractionDigits: 2 })} ${to}`)
      show({ kind: 'money', title: `${amount.toLocaleString('fr-FR')} ${from}`, lines, source: s, actions: [{ label: t('scCopy'), run: 'copy:' + lines[0].replace('≈ ', '') }] })
    } catch { /* offline */ }
  }
}
