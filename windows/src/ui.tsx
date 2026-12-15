import type { CSSProperties, ReactNode } from 'react'
import { HugeiconsIcon, type IconSvgElement } from '@hugeicons/react'
import { ICONS, LANG_GLYPH } from './icons'

// The pictures go through Vite (hashed files in /assets, like the code): served the same way on every platform.
const ART = import.meta.glob('./art/*.{png,jpg}', { eager: true, query: '?url', import: 'default' }) as Record<string, string>
export const art = (name: string) => ART[`./art/${name}.png`] ?? ART[`./art/${name}.jpg`] ?? ''

/** An icon by its d-* name: a Hugeicons line glyph in the text colour; pictures (backgrounds, logos) stay images.
 *  `size` is the old picture box; the line glyph reads right at 60 % of it. */
export const Art = ({ name, size = 28, style }: { name: string; size?: number; style?: CSSProperties }) => {
  const ic = (ICONS as Record<string, IconSvgElement>)[name]
  const g = Math.max(14, Math.round(size * 0.6))
  if (ic) return <HugeiconsIcon icon={ic} size={g} color="currentColor" strokeWidth={1.6} style={{ flex: 'none', ...style }} />
  if (LANG_GLYPH[name]) return <span className="lang-glyph" style={{ width: g, height: g, fontSize: g * 0.5, ...style }}>{LANG_GLYPH[name]}</span>
  return <img src={art(name)} width={size} height={size} alt="" draggable={false} style={{ objectFit: 'contain', ...style }} />
}

/** The Wasla mark: two point-symmetric hooks (same geometry as the brand kit). */
const HOOK = 'M125 0H252A70 70 0 0 1 322 70V100A21 21 0 0 1 301 121H191A75 75 0 0 0 116 196V237A8 8 0 0 1 108 245H100A100 100 0 0 1 0 145V125A125 125 0 0 1 125 0Z'
export const Mark = ({ size = 18, color = 'currentColor' }: { size?: number; color?: string }) => (
  <svg width={size * 475 / 345} height={size} viewBox="0 0 475 345" aria-hidden>
    <path d={HOOK} fill={color} />
    <path d={HOOK} fill={color} transform="rotate(180 237 172.5)" />
  </svg>
)
export const Lockup = ({ size = 18 }: { size?: number }) => (
  <span className="lockup" style={{ fontSize: size, gap: size * 0.4 }}>
    <Mark size={size * 0.82} color="var(--rose)" /><span>wasla</span>
  </span>
)

export const Toggle = ({ on, onChange, label }: { on: boolean; onChange: (v: boolean) => void; label: string }) => (
  <button className={`toggle ${on ? 'on' : ''}`} role="switch" aria-checked={on} aria-label={label} onClick={() => onChange(!on)}>
    <span />
  </button>
)

export const Card = ({ children, className = '', style }: { children: ReactNode; className?: string; style?: CSSProperties }) => (
  <div className={`card ${className}`} style={style}>{children}</div>
)

/** Small line icons (stroke), for buttons. */
const P: Record<string, string> = {
  send: 'M4 12l16-8-6 16-2.5-6.5L4 12z',
  mic: 'M12 3a3 3 0 0 1 3 3v6a3 3 0 0 1-6 0V6a3 3 0 0 1 3-3zM5 11a7 7 0 0 0 14 0M12 18v3',
  trash: 'M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13',
  close: 'M6 6l12 12M18 6L6 18',
  reload: 'M20 11a8 8 0 1 0-2.3 5.7M20 4v7h-7',
  window: 'M3 5h18v14H3zM3 9h18',
  plus: 'M12 5v14M5 12h14',
  pin: 'M12 21s-7-6.2-7-11.5A7 7 0 0 1 19 9.5C19 14.8 12 21 12 21zM12 12a2.5 2.5 0 1 0 0-5 2.5 2.5 0 0 0 0 5z',
  power: 'M12 3v8M6.3 6.3a8 8 0 1 0 11.4 0',
  chevron: 'M9 6l6 6-6 6',
  back: 'M15 6l-6 6 6 6',
}
export const Icon = ({ name, size = 16 }: { name: keyof typeof P | string; size?: number }) => (
  <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2} strokeLinecap="round" strokeLinejoin="round" aria-hidden>
    <path d={P[name]} />
  </svg>
)

/** Weather: open-meteo code → a word and a small drawn icon. */
export function weatherWord(code: number, lang: string) {
  const fr = code === 0 ? 'Dégagé' : code <= 3 ? 'Nuageux' : code <= 48 ? 'Brouillard' : code <= 67 ? 'Pluie' : code <= 77 ? 'Neige' : code <= 82 ? 'Averses' : 'Orage'
  const en: Record<string, string> = { Dégagé: 'Clear', Nuageux: 'Cloudy', Brouillard: 'Fog', Pluie: 'Rain', Neige: 'Snow', Averses: 'Showers', Orage: 'Storm' }
  const ar: Record<string, string> = { Dégagé: 'صافٍ', Nuageux: 'غائم', Brouillard: 'ضباب', Pluie: 'مطر', Neige: 'ثلج', Averses: 'زخات', Orage: 'عاصفة' }
  const dar: Record<string, string> = { Dégagé: 'Saḥi', Nuageux: 'Ghiyam', Brouillard: 'Dbab', Pluie: 'Chta', Neige: 'Tlj', Averses: 'Chta', Orage: 'Ra3d' }
  return lang === 'en' ? en[fr] : lang === 'ar' ? ar[fr] : lang === 'dar' ? dar[fr] : fr
}
export const WeatherIcon = ({ code, size = 18, night = false }: { code: number; size?: number; night?: boolean }) => {
  const sun = night
    ? <path d="M20 14.5A8 8 0 1 1 9.5 4a6.5 6.5 0 0 0 10.5 10.5z" fill="#FFD27A" />
    : <g><circle cx="12" cy="12" r="5" fill="#FFB547" /><g stroke="#FFB547" strokeWidth="2" strokeLinecap="round">{[0, 45, 90, 135, 180, 225, 270, 315].map((a) => <line key={a} x1="12" y1="2.5" x2="12" y2="4.5" transform={`rotate(${a} 12 12)`} />)}</g></g>
  const cloud = <path d="M7 19h10a4 4 0 0 0 .5-8A6 6 0 0 0 6 11.5 3.8 3.8 0 0 0 7 19z" fill="#E6E3EE" />
  const rain = <g stroke="#5B8CFF" strokeWidth="2" strokeLinecap="round"><line x1="9" y1="21" x2="8" y2="23" /><line x1="13" y1="21" x2="12" y2="23" /><line x1="17" y1="21" x2="16" y2="23" /></g>
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" aria-hidden>
      {code === 0 && sun}
      {code > 0 && code <= 3 && <g transform="translate(-3 -3) scale(.8)">{sun}</g>}
      {code > 0 && <g transform={code <= 3 ? 'translate(2 1)' : ''}>{cloud}</g>}
      {code >= 51 && code < 99 && rain}
    </svg>
  )
}
