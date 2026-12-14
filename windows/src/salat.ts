// Prayer times computed on the PC, no internet: the PrayTimes.org algorithm, ported from the Mac app
// (Salat.swift) with the same per-country methods and the Moroccan ministry's precaution minutes.
export type Prayer = 'fajr' | 'shuruq' | 'dhuhr' | 'asr' | 'maghrib' | 'isha'
export const PRAYERS: Prayer[] = ['fajr', 'shuruq', 'dhuhr', 'asr', 'maghrib', 'isha']
export interface Place { name: string; lat: number; lng: number; cc: string }
export const RABAT: Place = { name: 'Rabat', lat: 34.0209, lng: -6.8416, cc: 'MA' }

interface Method { name: string; fajr: number; isha: number; ishaMinutes?: number; moroccan?: boolean }
const ADJUST: Record<Prayer, number> = { fajr: -55 / 60, shuruq: -215 / 60, dhuhr: 4.5, asr: -10 / 60, maghrib: 3.5, isha: -0.5 }

export function method(cc: string): Method {
  switch (cc) {
    case 'MA': return { name: 'Maroc (Habous)', fajr: 19, isha: 17, moroccan: true }
    case 'SA': case 'YE': return { name: 'Umm al-Qura', fajr: 18.5, isha: 0, ishaMinutes: 90 }
    case 'QA': return { name: 'Qatar', fajr: 18, isha: 0, ishaMinutes: 90 }
    case 'AE': return { name: 'Dubaï', fajr: 18.2, isha: 18.2 }
    case 'KW': return { name: 'Koweït', fajr: 18, isha: 17.5 }
    case 'US': case 'CA': return { name: 'ISNA', fajr: 15, isha: 15 }
    case 'FR': return { name: 'UOIF', fajr: 12, isha: 12 }
    case 'EG': case 'SD': case 'LY': return { name: 'Égypte', fajr: 19.5, isha: 17.5 }
    case 'TR': return { name: 'Diyanet', fajr: 18, isha: 17 }
    case 'PK': case 'IN': case 'BD': case 'AF': return { name: 'Karachi', fajr: 18, isha: 18 }
    case 'DZ': return { name: 'Algérie', fajr: 18, isha: 17 }
    case 'TN': return { name: 'Tunisie', fajr: 18, isha: 18 }
    case 'SG': case 'MY': case 'ID': case 'BN': return { name: 'MUIS / JAKIM', fajr: 20, isha: 18 }
    default: return { name: 'Ligue islamique mondiale', fajr: 18, isha: 17 }
  }
}

const rad = (d: number) => (d * Math.PI) / 180, deg = (r: number) => (r * 180) / Math.PI
const dsin = (d: number) => Math.sin(rad(d)), dcos = (d: number) => Math.cos(rad(d)), dtan = (d: number) => Math.tan(rad(d))
const fix = (a: number, b: number) => { const r = a % b; return r < 0 ? r + b : r }
function julian(y: number, m: number, d: number) {
  if (m <= 2) { y -= 1; m += 12 }
  const a = Math.floor(y / 100), b = 2 - a + Math.floor(a / 4)
  return Math.floor(365.25 * (y + 4716)) + Math.floor(30.6001 * (m + 1)) + d + b - 1524.5
}

export function times(day: Date, p: Place): [Prayer, Date][] {
  const m = method(p.cc)
  const start = new Date(day.getFullYear(), day.getMonth(), day.getDate())
  const noon = new Date(start.getTime() + 12 * 3600e3)
  const tz = -noon.getTimezoneOffset() / 60
  const jd = julian(start.getFullYear(), start.getMonth() + 1, start.getDate()) - p.lng / (15 * 24)
  const sun = (t: number) => {
    const d = jd + t - 2451545.0
    const g = fix(357.529 + 0.98560028 * d, 360), q = fix(280.459 + 0.98564736 * d, 360)
    const l = fix(q + 1.915 * dsin(g) + 0.020 * dsin(2 * g), 360)
    const e = 23.439 - 0.00000036 * d
    const ra = deg(Math.atan2(dcos(e) * dsin(l), dcos(l))) / 15
    return { decl: deg(Math.asin(dsin(e) * dsin(l))), eqt: q / 15 - fix(ra, 24) }
  }
  const midDay = (t: number) => fix(12 - sun(t).eqt, 24)
  const angleTime = (angle: number, t: number, ccw = false) => {
    const decl = sun(t).decl
    const x = (-dsin(angle) - dsin(decl) * dsin(p.lat)) / (dcos(decl) * dcos(p.lat))
    const tt = deg(Math.acos(Math.max(-1, Math.min(1, x)))) / 15
    return midDay(t) + (ccw ? -tt : tt)
  }
  const asr = (t: number) => { const decl = sun(t).decl; return angleTime(-deg(Math.atan(1 / (1 + dtan(Math.abs(p.lat - decl))))), t) }
  const g = [5, 6, 12, 13, 18, 18].map((x) => x / 24)
  let h = [angleTime(m.fajr, g[0], true), angleTime(0.833, g[1], true), midDay(g[2]), asr(g[3]), angleTime(0.833, g[4]), angleTime(m.isha, g[5])]
  if (m.ishaMinutes) h[5] = h[4] + m.ishaMinutes / 60
  h = h.map((x) => x + tz - p.lng / 15)
  return PRAYERS.map((pr, i) => {
    const extra = m.moroccan ? ADJUST[pr] : pr === 'dhuhr' || pr === 'maghrib' ? 1 : 0
    const secs = (h[i] * 60 + extra) * 60
    return [pr, new Date(start.getTime() + Math.ceil(secs / 60) * 60e3)]
  })
}

/** The next of the five prayers from now (tomorrow's Fajr after Isha). */
export function next(p: Place, now = new Date()): [Prayer, Date] {
  const today = times(now, p).filter(([x]) => x !== 'shuruq')
  const n = today.find(([, d]) => d > now)
  if (n) return n
  return times(new Date(now.getTime() + 86400e3), p)[0]
}
export const methodName = (p: Place) => method(p.cc).name
