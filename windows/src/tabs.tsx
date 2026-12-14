import { useEffect, useState } from 'react'
import { enable, disable, isEnabled } from '@tauri-apps/plugin-autostart'
import { call, set, useStore, KINDS, type Kind } from './store'
import { getLang, LANGS, locale, setLang, t, type Lang } from './i18n'
import { methodName, next as nextPrayer, times, type Place } from './salat'
import { Art, Card, Icon, Toggle, WeatherIcon, weatherWord } from './ui'
import { addAccount, openIncoming, reload, removeAccount, showPage } from './messages'
import { hm, left } from './App'
import { FocusCard, MediaCard, NoteCard, useBattery } from './extras'

const hijri = (d: Date) => {
  try { return new Intl.DateTimeFormat(getLang() === 'ar' ? 'ar-MA-u-ca-islamic-umalqura' : 'fr-MA-u-ca-islamic-umalqura', { day: 'numeric', month: 'long', year: 'numeric' }).format(d) } catch { return '' }
}

export function Home({ now }: { now: Date }) {
  const st = useStore()
  const [np, nd] = nextPrayer(st.place, now)
  const bat = useBattery()
  return (
    <div className="home">
      <Card className="hero">
        {bat && !(bat.level === 1 && bat.charging) && <span className="hero-bat num">{bat.charging ? '⚡' : ''}{Math.round(bat.level * 100)} %</span>}
        <div className="hero-time num">{hm(now)}</div>
        <div className="hero-date">{now.toLocaleDateString(locale(), { weekday: 'long', day: 'numeric', month: 'long' })}</div>
        <div className="hero-hijri">{hijri(now)}</div>
      </Card>
      <div className="col">
        {st.showSalat && (
          <Card className="tile">
            <Art name="d-prayer" size={61} />
            <div>
              <div className="muted small">{t('nextPrayer')}</div>
              <div className="tile-big">{t(np)} <span className="num">{hm(nd)}</span></div>
              <div className="rose small">{t('inTime')} {left(nd.getTime() - now.getTime())}</div>
            </div>
          </Card>
        )}
        {st.playing ? <MediaCard /> : st.weather && (
          <Card className="tile">
            <WeatherIcon code={st.weather.code} size={36} night={now.getHours() < 7 || now.getHours() > 18} />
            <div>
              <div className="muted small">{st.place.name}</div>
              <div className="tile-big"><span className="num">{st.weather.temp}°</span> {weatherWord(st.weather.code, getLang())}</div>
            </div>
          </Card>
        )}
      </div>
      <FocusCard now={now} />
      <Card className="recent">
        <div className="card-title">{t('recent')}</div>
        {st.feed.length === 0 && <div className="muted small">{t('noMessages')}</div>}
        {st.feed.slice(0, 4).map((m) => <FeedRow key={m.id} id={m.id} />)}
      </Card>
      <NoteCard />
    </div>
  )
}

function FeedRow({ id }: { id: string }) {
  const st = useStore()
  const m = st.feed.find((x) => x.id === id); if (!m) return null
  const a = st.accounts.find((x) => x.id === m.account)
  const k = a ? KINDS[a.kind] : KINDS.whatsapp
  return (
    <button className="feed-row" onClick={() => openIncoming(m)}>
      <i className="feed-dot" style={{ background: k.color }} />
      <span className="feed-who">{m.title}</span>
      <span className="feed-body">{m.body}</span>
      <span className="muted num small">{hm(new Date(m.at))}</span>
    </button>
  )
}

export function Messages() {
  const st = useStore()
  const [adding, setAdding] = useState(st.accounts.length === 0)
  const [confirm, setConfirm] = useState<string | null>(null)
  return (
    <div className="messages">
      <div className="accounts">
        {st.accounts.map((a) => {
          const k = KINDS[a.kind], n = st.unread[a.id] || 0
          return (
            <div key={a.id} className="acct">
              <button className="acct-main" onClick={() => showPage(a.id)} title={t('open')}>
                <span className="acct-art" style={{ background: k.color + '38' }}><Art name={k.art} size={41} /></span>
                <span className="acct-name">{a.name}</span>
                {n > 0 && <span className="badge num">{n}</span>}
              </button>
              <div className="acct-tools">
                <button className="mini" onClick={() => reload(a.id)} title={t('reload')}><Icon name="reload" size={14} /></button>
                <button className={`mini ${confirm === a.id ? 'danger' : ''}`} title={confirm === a.id ? t('removeAsk') : t('remove')}
                  onClick={() => { if (confirm === a.id) { removeAccount(a.id); setConfirm(null) } else { setConfirm(a.id); setTimeout(() => setConfirm(null), 4000) } }}>
                  <Icon name="trash" size={14} />
                </button>
              </div>
            </div>
          )
        })}
        <button className={`acct add ${adding ? 'on' : ''}`} onClick={() => setAdding(!adding)}><Icon name="plus" />{t('addAccount')}</button>
      </div>
      {confirm && <div className="note danger-note">{t('removeAsk')}</div>}
      {adding && <AddAccounts onDone={() => setAdding(false)} />}
      {!adding && (
        <Card className="feed">
          <div className="card-title">{t('recent')}</div>
          {st.feed.length === 0 && <div className="muted small">{st.accounts.length ? t('noMessages') : t('noAccounts')}</div>}
          <div className="feed-list">{st.feed.map((m) => <FeedRow key={m.id} id={m.id} />)}</div>
        </Card>
      )}
    </div>
  )
}

export function AddAccounts({ onDone }: { onDone?: () => void }) {
  return (
    <Card className="add-panel">
      <div className="muted small">{t('addHint')}</div>
      <div className="kinds">
        {(Object.keys(KINDS) as Kind[]).map((k) => (
          <button key={k} className="kind-btn" onClick={() => { addAccount(k); onDone?.() }}>
            <span className="acct-art" style={{ background: KINDS[k].color + '38' }}><Art name={KINDS[k].art} size={44} /></span>
            {KINDS[k].title}
          </button>
        ))}
      </div>
      <div className="muted small">{t('signInHint')}</div>
    </Card>
  )
}

export function Salat({ now }: { now: Date }) {
  const st = useStore()
  const list = times(now, st.place)
  const [np, nd] = nextPrayer(st.place, now)
  return (
    <div className="salat">
      <Card className="salat-next">
        <Art name="d-prayer" size={95} />
        <div>
          <div className="muted small">{t('nextPrayer')}</div>
          <div className="salat-big">{t(np)} <span className="num">{hm(nd)}</span></div>
          <div className="rose">{t('inTime')} {left(nd.getTime() - now.getTime())}</div>
        </div>
        <div className="grow" />
        <div className="muted small end-text"><Icon name="pin" size={13} /> {st.place.name}<br />{t('method')} : {methodName(st.place)}</div>
      </Card>
      <div className="salat-list">
        {list.map(([p, d]) => (
          <div key={p} className={`salat-row ${p === np && d.getTime() === nd.getTime() ? 'on' : ''} ${d < now ? 'past' : ''}`}>
            <span>{t(p)}</span><span className="num">{hm(d)}</span>
          </div>
        ))}
      </div>
    </div>
  )
}

export function CitySearch({ onPick }: { onPick?: (p: Place) => void }) {
  const st = useStore()
  const [q, setQ] = useState('')
  const [hits, setHits] = useState<Place[] | null>(null)
  const [busy, setBusy] = useState(false)
  useEffect(() => {
    if (q.trim().length < 2) { setHits(null); return }
    const id = setTimeout(async () => {
      setBusy(true)
      try {
        const lang = getLang() === 'ar' ? 'ar' : getLang() === 'en' ? 'en' : 'fr'
        const r = await fetch(`https://geocoding-api.open-meteo.com/v1/search?name=${encodeURIComponent(q.trim())}&count=6&language=${lang}`)
        const j = await r.json()
        setHits((j.results || []).map((x: any) => ({ name: x.name, lat: x.latitude, lng: x.longitude, cc: x.country_code, sub: [x.admin1, x.country].filter(Boolean).join(', ') })))
      } catch { setHits([]) }
      setBusy(false)
    }, 300)
    return () => clearTimeout(id)
  }, [q])
  return (
    <div className="city">
      <div className="city-now"><Icon name="pin" size={14} /> {st.place.name}</div>
      <input className="field" placeholder={t('cityHint')} value={q} onChange={(e) => setQ(e.target.value)} />
      {busy && <div className="muted small">{t('searching')}</div>}
      {hits && !busy && hits.length === 0 && <div className="muted small">{t('noCity')}</div>}
      {hits && hits.length > 0 && (
        <div className="hits">
          {hits.map((h: any, i) => (
            <button key={i} className="hit" onClick={() => { const p = { name: h.name, lat: h.lat, lng: h.lng, cc: h.cc }; set({ place: p }); setQ(''); setHits(null); onPick?.(p) }}>
              <b>{h.name}</b> <span className="muted small">{h.sub}</span>
            </button>
          ))}
        </div>
      )}
    </div>
  )
}

export function LangPicker() {
  const [, re] = useState(0)
  return (
    <div className="langs">
      {LANGS.map((l) => (
        <button key={l.id} className={`lang ${getLang() === l.id ? 'on' : ''}`} onClick={() => { setLang(l.id as Lang); set({}); re((x) => x + 1) }}>{l.name}</button>
      ))}
    </div>
  )
}

export function Settings() {
  const st = useStore()
  const [auto, setAuto] = useState(false)
  useEffect(() => { isEnabled().then(setAuto).catch(() => {}) }, [])
  return (
    <div className="settings">
      <Card>
        <div className="card-title">{t('language')}</div>
        <LangPicker />
        <div className="card-title" style={{ marginTop: 14 }}>{t('city')}</div>
        <CitySearch />
      </Card>
      <Card>
        <Row label={t('startup')}><Toggle on={auto} label={t('startup')} onChange={async (v) => { try { v ? await enable() : await disable(); setAuto(v) } catch { /* not allowed */ } }} /></Row>
        <Row label={t('spiritual')}><Toggle on={st.showSalat} label={t('spiritual')} onChange={(v) => set({ showSalat: v, tab: st.tab === 'salat' ? 'home' : st.tab })} /></Row>
        <Row label={t('economy')} hint={t('economyOn')}><Toggle on={st.economy} label={t('economy')} onChange={(v) => set({ economy: v })} /></Row>
        <Row label={t('smartCards')}><Toggle on={st.smartOn} label={t('smartCards')} onChange={(v) => set({ smartOn: v })} /></Row>
        {st.showSalat && <Row label={t('adhan')}><Toggle on={st.adhan} label={t('adhan')} onChange={(v) => set({ adhan: v })} /></Row>}
        {st.showSalat && <Row label={t('rappelsOn')}><Toggle on={st.rappels} label={t('rappelsOn')} onChange={(v) => set({ rappels: v })} /></Row>}
        <div className="shortcuts muted small"><b>{t('shortcuts')}</b><br />Ctrl+Shift+V — {t('clip')}<br />{t('scOpenIsland')}</div>
        <div className="settings-foot">
          <span className="muted small">{t('version')} 0.2.0</span>
          <button className="btn soft" onClick={() => call('quit')}><Icon name="power" size={14} />{t('quit')}</button>
        </div>
      </Card>
    </div>
  )
}
const Row = ({ label, hint, children }: { label: string; hint?: string; children: React.ReactNode }) => (
  <div className="row"><div><div className="semi">{label}</div>{hint && <div className="muted small">{hint}</div>}</div>{children}</div>
)
