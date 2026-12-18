// One small store for the whole app (settings, island state, messages), read with useStore().
import { useSyncExternalStore } from 'react'
import { invoke } from '@tauri-apps/api/core'
import type { Place } from './salat'
import { RABAT } from './salat'

export type Tab = 'home' | 'messages' | 'clip' | 'files' | 'tools' | 'cam' | 'tasks' | 'salat' | 'settings'
export type Kind = 'whatsapp' | 'business' | 'facebook' | 'instagram' | 'gmail' | 'outlook'
export interface Account { id: string; kind: Kind; name: string }
export interface Incoming { id: string; account: string; nid: string; title: string; body: string; at: number }
export interface PrayerCard { prayer: string; at: number }
export interface Clip { id: string; kind: 'text' | 'image'; text?: string; path?: string; w?: number; h?: number; at: number; pinned?: boolean }
export interface Task { id: string; title: string; project: string; status: 'todo' | 'doing' | 'done'; at: number; doneAt?: number }
export interface SmartCard { kind: string; title: string; lines: string[]; source: string; qr?: string; actions: { label: string; run: string }[] }
export interface Rappel { id: string; kind: 'adhkar-sbah' | 'adhkar-masa' | 'quran'; title: string; body: string }
export interface Playing { title: string; artist: string; playing: boolean; app: string; pos: number; len: number }

export const KINDS: Record<Kind, { title: string; url: string; color: string; art: string }> = {
  whatsapp: { title: 'WhatsApp', url: 'https://web.whatsapp.com', color: '#25D366', art: 'd-msg' },
  business: { title: 'Meta Business', url: 'https://business.facebook.com/latest/inbox/all', color: '#1877F2', art: 'd-msg' },
  facebook: { title: 'Facebook', url: 'https://www.facebook.com/messages', color: '#1877F2', art: 'd-msg' },
  instagram: { title: 'Instagram', url: 'https://www.instagram.com/direct/inbox/', color: '#E1306C', art: 'd-msg' },
  gmail: { title: 'Gmail', url: 'https://accounts.google.com/ServiceLogin?service=mail&continue=https%3A%2F%2Fmail.google.com%2Fmail%2Fu%2F0%2F%23inbox', color: '#EA4335', art: 'd-mail' },
  outlook: { title: 'Outlook', url: 'https://outlook.office.com/mail/', color: '#0078D4', art: 'd-mail' },
}

const load = <T,>(k: string, d: T): T => { try { const v = localStorage.getItem(k); return v ? (JSON.parse(v) as T) : d } catch { return d } }

export interface State {
  open: boolean
  tab: Tab
  onboarded: boolean
  place: Place
  showSalat: boolean
  economy: boolean
  accounts: Account[]
  unread: Record<string, number>
  feed: Incoming[]
  pending: Incoming[]
  toast: Incoming | null
  reply: string
  status: string | null
  recording: string | null       // the toast id whose voice note is recording
  recordingSince: number
  prayerCard: PrayerCard | null
  weather: { temp: number; code: number } | null
  hoverCard: boolean             // the pointer is on a card: keep it
  clips: Clip[]
  shelf: string[]                // files parked in the tray
  tasks: Task[]
  note: string
  focusMin: number
  focusEnds: number | null
  focusLeft: number | null      // paused: ms left
  khatma: number                // next Quran page (1…604)
  adhan: boolean
  /** His own adhan for Dohr…Isha (a copy in Documents\Wasla\Adhan) when adhanMine; Fajr keeps Afasy. */
  adhanMine: boolean
  adhanFile: string
  rappels: boolean
  done: Record<string, string>  // rappel id + day → 'done'
  smart: SmartCard | null
  smartOn: boolean
  rappel: Rappel | null
  reader: 'adhkar-sbah' | 'adhkar-masa' | null
  playing: Playing | null
  busy: Record<string, string>  // a long job → its words
}

let s: State = {
  open: false,
  tab: 'home',
  onboarded: load('w.onboarded', false),
  place: load('w.place', RABAT),
  showSalat: load('w.showSalat', true),
  economy: load('w.economy', true),
  accounts: load('w.accounts', [] as Account[]),
  unread: {},
  feed: [],
  pending: [],
  toast: null,
  reply: '',
  status: null,
  recording: null,
  recordingSince: 0,
  prayerCard: null,
  weather: null,
  hoverCard: false,
  clips: load('w.clips', [] as Clip[]),
  shelf: load('w.shelf', [] as string[]),
  tasks: load('w.tasks', [] as Task[]),
  note: load('w.note', ''),
  focusMin: load('w.focusMin', 25),
  focusEnds: null,
  focusLeft: null,
  khatma: load('w.khatma', 1),
  adhan: load('w.adhan', true),
  adhanMine: load('w.adhanMine', false),
  adhanFile: load('w.adhanFile', ''),
  rappels: load('w.rappels', true),
  done: load('w.done', {} as Record<string, string>),
  smart: null,
  smartOn: load('w.smartOn', true),
  rappel: null,
  reader: null,
  playing: null,
  busy: {},
}
const subs = new Set<() => void>()
const SAVED: (keyof State)[] = ['onboarded', 'place', 'showSalat', 'economy', 'accounts', 'clips', 'shelf', 'tasks', 'note', 'focusMin', 'khatma', 'adhan', 'adhanMine', 'adhanFile', 'rappels', 'done', 'smartOn']
export function set(p: Partial<State>) {
  s = { ...s, ...p }
  for (const k of SAVED) if (k in p) localStorage.setItem('w.' + k, JSON.stringify(s[k]))
  subs.forEach((f) => f())
}
export const get = () => s
export function useStore(): State {
  return useSyncExternalStore((f) => { subs.add(f); return () => subs.delete(f) }, () => s)
}
export const call = <T = unknown,>(cmd: string, args?: Record<string, unknown>) => invoke<T>(cmd, args).catch((e) => { console.warn(cmd, e); return undefined as T })
export const uid = () => Math.random().toString(36).slice(2, 10) + Date.now().toString(36).slice(-4)

/** Running inside the app (not the browser preview). */
export const inApp = '__TAURI_INTERNALS__' in window
