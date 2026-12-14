// Home extras: Focus timer, quick note, the music playing (Windows media session), battery.
import { useEffect, useState } from 'react'
import { call, get, set, useStore, type Playing } from './store'
import { t } from './i18n'
import { Art, Card } from './ui'

export function startMedia() {
  const poll = async () => { const p = await call<Playing | null>('media_now'); const old = get().playing; if (JSON.stringify(p ?? null) !== JSON.stringify(old)) set({ playing: p ?? null }) }
  poll(); window.setInterval(poll, 3000)
}
export const media = (cmd: 'toggle' | 'next' | 'prev') => call('media_cmd', { cmd }).then(() => setTimeout(() => call<Playing | null>('media_now').then((p) => set({ playing: p ?? null })), 400))

/** Focus ends: a sound and a word in the island. */
export function tickFocus() {
  const st = get()
  if (st.focusEnds && Date.now() >= st.focusEnds) {
    set({ focusEnds: null, focusLeft: null, status: '✓ ' + t('focusDone') })
    window.setTimeout(() => set({ status: null }), 6000)
    try { const c = new AudioContext(), o = c.createOscillator(), g = c.createGain(); o.connect(g); g.connect(c.destination); o.frequency.value = 880; g.gain.setValueAtTime(0.2, c.currentTime); g.gain.exponentialRampToValueAtTime(0.001, c.currentTime + 1.2); o.start(); o.stop(c.currentTime + 1.2) } catch { /* no sound */ }
  }
}

export function FocusCard({ now }: { now: Date }) {
  const st = useStore()
  const left = st.focusEnds ? st.focusEnds - now.getTime() : st.focusLeft ?? st.focusMin * 60e3
  const s = Math.max(0, Math.round(left / 1000))
  const running = !!st.focusEnds
  const pct = 1 - left / (st.focusMin * 60e3)
  return (
    <Card className="focus">
      <div className="focus-ring" style={{ background: `conic-gradient(var(--rose) ${pct * 360}deg, var(--line) 0)` }}>
        <span className="num">{String(Math.floor(s / 60)).padStart(2, '0')}:{String(s % 60).padStart(2, '0')}</span>
      </div>
      <div className="focus-side">
        <div className="semi">{t('focus')}</div>
        {!running && st.focusLeft === null && (
          <div className="seg small-seg">{[15, 25, 45, 60].map((m) => <button key={m} className={st.focusMin === m ? 'on' : ''} onClick={() => set({ focusMin: m })}>{m}</button>)}</div>
        )}
        <div className="focus-btns">
          {running
            ? <button className="btn soft" onClick={() => set({ focusLeft: st.focusEnds! - Date.now(), focusEnds: null })}>{t('pause')}</button>
            : <button className="btn rose" onClick={() => set({ focusEnds: Date.now() + (st.focusLeft ?? st.focusMin * 60e3), focusLeft: null })}>{t('start')}</button>}
          {(running || st.focusLeft !== null) && <button className="btn ghost" onClick={() => set({ focusEnds: null, focusLeft: null })}>{t('reset')}</button>}
        </div>
      </div>
    </Card>
  )
}

export function NoteCard() {
  const st = useStore()
  return (
    <Card className="note-card">
      <div className="card-title">{t('quickNote')}</div>
      <textarea className="note-area" placeholder={t('noteHint')} value={st.note} onChange={(e) => set({ note: e.target.value })} />
    </Card>
  )
}

export function MediaCard() {
  const st = useStore()
  const p = st.playing
  if (!p) return null
  return (
    <Card className="media">
      <Art name="d-music" size={68} />
      <div className="media-text">
        <div className="muted small">{t('nowPlaying')}</div>
        <div className="semi ellipsis">{p.title}</div>
        <div className="muted small ellipsis">{p.artist}</div>
      </div>
      <div className="media-btns">
        <button className="mini" onClick={() => media('prev')} aria-label="prev">⏮</button>
        <button className="round rose" onClick={() => media('toggle')} aria-label="play">{p.playing ? '❚❚' : '▶'}</button>
        <button className="mini" onClick={() => media('next')} aria-label="next">⏭</button>
      </div>
    </Card>
  )
}

export function useBattery() {
  const [b, setB] = useState<{ level: number; charging: boolean } | null>(null)
  useEffect(() => {
    const nav = navigator as any
    if (!nav.getBattery) return
    nav.getBattery().then((bat: any) => {
      const up = () => setB(bat.level === 1 && bat.charging && !bat.dischargingTime ? { level: 1, charging: true } : { level: bat.level, charging: bat.charging })
      up(); bat.addEventListener('levelchange', up); bat.addEventListener('chargingchange', up)
    })
  }, [])
  return b
}
