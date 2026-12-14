// Reminders in their time, from the prayer times (same windows as the Mac app's Rappels.swift):
// adhkar of the morning Fajr+10 → Dohr, of the evening Asr+15 → Maghrib+30 (again every 45 min, 3 times, until
// marked done), the Quran every hour Fajr+30 → Isha+60. And the adhan at each prayer.
import { get, set, type Rappel } from './store'
import { times } from './salat'
import { t } from './i18n'
import adhanUrl from './audio/adhan.mp3?url'
import fajrUrl from './audio/adhan-fajr.mp3?url'

const audio = new Audio()
export const stopAdhan = () => { audio.pause(); audio.currentTime = 0 }
export function playAdhan(fajr: boolean) {
  if (!get().adhan) return
  audio.src = fajr ? fajrUrl : adhanUrl
  audio.play().catch(() => {})
}
export const adhanPlaying = () => !audio.paused

const dayKey = (d = new Date()) => d.toLocaleDateString('en-CA')
const shown = new Map<string, { n: number; at: number }>()
let lastQuranHour = -1

export function markDone(id: string) {
  set({ done: { ...get().done, [id + '@' + dayKey()]: 'done' }, rappel: get().rappel?.id === id ? null : get().rappel })
}
export const isDone = (id: string) => get().done[id + '@' + dayKey()] === 'done'

/** Called every 30 s. */
export function tickRappels(now = new Date()) {
  const st = get()
  if (!st.showSalat || !st.rappels || st.rappel) return
  const tt = Object.fromEntries(times(now, st.place)) as Record<string, Date>
  const m = (d: Date, min: number) => d.getTime() + min * 60e3
  const ts = now.getTime()
  const offer = (r: Rappel, repeat: boolean) => {
    if (isDone(r.id)) return
    const k = r.id + '@' + dayKey(now), s = shown.get(k)
    if (s && (!repeat || s.n >= 3 || ts - s.at < 45 * 60e3)) return
    shown.set(k, { n: (s?.n ?? 0) + 1, at: ts })
    set({ rappel: r })
  }
  if (ts >= m(tt.fajr, 10) && ts < tt.dhuhr.getTime()) offer({ id: 'adhkar-sbah', kind: 'adhkar-sbah', title: t('adhkarSbah'), body: '' }, true)
  else if (ts >= m(tt.asr, 15) && ts < m(tt.maghrib, 30)) offer({ id: 'adhkar-masa', kind: 'adhkar-masa', title: t('adhkarMasa'), body: '' }, true)
  if (!get().rappel && ts >= m(tt.fajr, 30) && ts < m(tt.isha, 60) && now.getMinutes() < 2 && now.getHours() !== lastQuranHour) {
    lastQuranHour = now.getHours()
    set({ rappel: { id: 'quran-' + now.getHours(), kind: 'quran', title: t('quranRappel'), body: `${t('page')} ${st.khatma} / 604` } })
  }
}
