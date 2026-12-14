// The island: a pill at the top centre of the screen. The pointer on it opens it (tabs: Accueil, Messages,
// Salat, Réglages); a message or a prayer shows as a card in its place. Same rules as the Mac notch app.
import { useEffect, useLayoutEffect, useRef, useState } from 'react'
import { listen } from '@tauri-apps/api/event'
import { call, get, set, useStore, type Tab } from './store'
import { getLang, t, locale } from './i18n'
import { next as nextPrayer, times } from './salat'
import { Art, Lockup, Mark, WeatherIcon } from './ui'
import { MessageCard, PrayerCardView } from './cards'
import { Home, Messages, Salat, Settings } from './tabs'
import { Onboarding } from './onboarding'
import { startAccounts } from './messages'

// ---- pointer: open on hover, close when it leaves (cards never open the island) ----
let openTimer: number | undefined, closeTimer: number | undefined
let armed = true
const cardUp = () => { const s = get(); return !!(s.toast || s.prayerCard) || !s.onboarded }
function pointerIn() {
  clearTimeout(closeTimer)
  if (get().open || cardUp() || !armed) return
  clearTimeout(openTimer)
  openTimer = window.setTimeout(() => set({ open: true }), 120)
}
function pointerOut() {
  clearTimeout(openTimer)
  if (!cardUp()) armed = true
  set({ hoverCard: false })
  if (!get().open) return
  const typing = document.activeElement instanceof HTMLInputElement
  clearTimeout(closeTimer)
  closeTimer = window.setTimeout(() => set({ open: false }), typing ? 1200 : 350)
}
export const go = (tab: Tab) => { clearTimeout(closeTimer); set({ tab, open: true }) }

function useClock(ms = 1000) {
  const [now, setNow] = useState(() => new Date())
  useEffect(() => { const i = setInterval(() => setNow(new Date()), ms); return () => clearInterval(i) }, [ms])
  return now
}
export const hm = (d: Date) => d.toLocaleTimeString(locale(), { hour: '2-digit', minute: '2-digit', hour12: false })
export function left(ms: number) {
  const m = Math.max(0, Math.round(ms / 60000)), h = Math.floor(m / 60)
  return h ? `${h} h ${String(m % 60).padStart(2, '0')}` : `${m} min`
}

async function fetchWeather() {
  const p = get().place
  try {
    const r = await fetch(`https://api.open-meteo.com/v1/forecast?latitude=${p.lat}&longitude=${p.lng}&current=temperature_2m,weather_code`)
    const j = await r.json()
    set({ weather: { temp: Math.round(j.current.temperature_2m), code: j.current.weather_code } })
  } catch { /* offline: no weather shown */ }
}

export default function App() {
  const st = useStore()
  const now = useClock()
  const ref = useRef<HTMLDivElement>(null)
  const lang = getLang()

  useEffect(() => {
    startAccounts()
    fetchWeather()
    const w = setInterval(fetchWeather, 20 * 60e3)
    const u1 = listen<boolean>('pointer', ({ payload }) => (payload ? pointerIn() : pointerOut()))
    const u2 = listen<string>('open', ({ payload }) => { call('island_focus'); go((payload as Tab) || 'home') })
    const esc = (e: KeyboardEvent) => { if (e.key === 'Escape') set({ open: false }) }
    window.addEventListener('keydown', esc)
    return () => { clearInterval(w); u1.then((f) => f()); u2.then((f) => f()); window.removeEventListener('keydown', esc) }
  }, [])
  useEffect(() => { fetchWeather() }, [st.place.lat, st.place.lng])

  // a card coming up disarms hover-open until the pointer has left once
  const card = !!(st.toast || st.prayerCard)
  useEffect(() => { if (card) { armed = false; clearTimeout(openTimer) } }, [card])

  // the prayer card, at the prayer's minute (kept 90 s)
  const fired = useRef('')
  useEffect(() => {
    if (!st.showSalat) return
    for (const [p, d] of times(now, st.place)) {
      if (p === 'shuruq') continue
      const key = p + d.toDateString()
      if (now >= d && now.getTime() - d.getTime() < 60e3 && fired.current !== key) {
        fired.current = key
        set({ prayerCard: { prayer: p, at: d.getTime() } })
        window.setTimeout(() => set({ prayerCard: null }), 90e3)
      }
    }
  }, [now, st.showSalat, st.place])

  // the island's rectangle goes to the app, which lets clicks through everywhere else
  useLayoutEffect(() => {
    const el = ref.current; if (!el) return
    let last = ''
    const send = () => {
      const r = el.getBoundingClientRect()
      const k = [r.x, r.y, r.width, r.height].map(Math.round).join(',')
      if (k !== last) { last = k; call('set_hit', { x: r.x, y: r.y, w: r.width, h: r.height }) }
    }
    const ro = new ResizeObserver(send); ro.observe(el); send()
    return () => ro.disconnect()
  }, [])

  const [np, nd] = nextPrayer(st.place, now)
  const unread = Object.values(st.unread).reduce((a, b) => a + b, 0)
  const mode = !st.onboarded ? 'onboard' : st.open ? 'open' : st.toast ? 'toast' : st.prayerCard ? 'prayer' : 'closed'

  return (
    <div className={`stage ${lang === 'ar' ? 'rtl' : ''}`} dir={lang === 'ar' ? 'rtl' : 'ltr'}>
      <div
        ref={ref}
        className={`island m-${mode}`}
        onClick={() => { if (mode === 'closed') set({ open: true }) }}
        onMouseEnter={() => { if (card) set({ hoverCard: true }) }}
      >
        {mode === 'closed' && (
          <div className="pill">
            <Mark size={13} color="var(--rose)" />
            <span className="pill-time num">{hm(now)}</span>
            {unread > 0
              ? <span className="pill-badge num">{unread > 99 ? '99+' : unread}</span>
              : st.showSalat ? <span className="pill-next"><span>{t(np)}</span> <span className="num">{hm(nd)}</span></span>
              : st.weather ? <span className="pill-next num">{st.weather.temp}°</span> : <span />}
          </div>
        )}
        {mode === 'toast' && st.toast && <MessageCard inc={st.toast} />}
        {mode === 'prayer' && st.prayerCard && <PrayerCardView card={st.prayerCard} />}
        {mode === 'onboard' && <Onboarding />}
        {mode === 'open' && (
          <div className="panel">
            <header className="bar">
              <nav className="tabs">
                {(['home', 'messages', 'salat', 'settings'] as Tab[]).filter((x) => x !== 'salat' || st.showSalat).map((x) => (
                  <button key={x} className={`tab ${st.tab === x ? 'on' : ''}`} onClick={() => set({ tab: x })} title={t(x)}>
                    <Art name={{ home: 'd-home', messages: 'd-msg', salat: 'd-prayer', settings: 'd-settings' }[x]} size={26} />
                    {st.tab === x && <span>{t(x)}</span>}
                    {x === 'messages' && unread > 0 && st.tab !== x && <i className="dot" />}
                  </button>
                ))}
              </nav>
              <div className="bar-right">
                {st.weather && <span className="chip"><WeatherIcon code={st.weather.code} night={now.getHours() < 7 || now.getHours() > 18} /><b className="num">{st.weather.temp}°</b> {st.place.name}</span>}
                {st.showSalat && <span className="chip"><Art name="d-prayer" size={18} />{t(np)} <b className="num">{hm(nd)}</b></span>}
                <Lockup size={15} />
              </div>
            </header>
            <main className="content">
              {st.tab === 'home' && <Home now={now} />}
              {st.tab === 'messages' && <Messages />}
              {st.tab === 'salat' && <Salat now={now} />}
              {st.tab === 'settings' && <Settings />}
            </main>
          </div>
        )}
        {st.status && <div className="status">{st.status}</div>}
      </div>
    </div>
  )
}
