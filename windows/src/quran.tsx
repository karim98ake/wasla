// Salat · Quran: the day's prayer times, the khatma page (KFGQPC Warsh text and font, unchanged) and the
// adhkar reader (Seen-Arabic DB, MIT) — one dhikr at a time, tap to count.
import { useEffect, useState } from 'react'
import { set, useStore } from './store'
import { t } from './i18n'
import { methodName, next as nextPrayer, times } from './salat'
import { Art, Card, Icon, Toggle } from './ui'
import { hm, left } from './App'
import { adhanPlaying, markDone, pickAdhanFile, playAdhan, stopAdhan } from './rappels'
import warshUrl from './quran-data/warsh.json?url'
import adhkarUrl from './quran-data/adhkar.json?url'

interface Aya { sura_no: number; sura_name_ar: string; aya_no: number; aya_text: string; page: string }
interface Dhikr { order: number; content: string; count: number; count_description: string; fadl: string; type: number }
let ayas: Aya[] | null = null, adhkar: Dhikr[] | null = null
const loadQuran = async (): Promise<Aya[]> => (ayas ??= await (await fetch(warshUrl)).json())
const loadAdhkar = async (): Promise<Dhikr[]> => (adhkar ??= await (await fetch(adhkarUrl)).json())

export function SalatQuran({ now }: { now: Date }) {
  const st = useStore()
  if (st.reader) return <AdhkarReader which={st.reader} />
  const list = times(now, st.place)
  const [np, nd] = nextPrayer(st.place, now)
  return (
    <div className="sq">
      <div className="sq-left">
        <Card className="salat-next">
          <Art name="d-prayer" size={78} />
          <div>
            <div className="muted small">{t('nextPrayer')}</div>
            <div className="salat-big">{t(np)} <span className="num">{hm(nd)}</span></div>
            <div className="rose small">{t('inTime')} {left(nd.getTime() - now.getTime())}</div>
          </div>
        </Card>
        <div className="salat-list">
          {list.map(([p, d]) => (
            <div key={p} className={`salat-row ${p === np && d.getTime() === nd.getTime() ? 'on' : ''} ${d < now ? 'past' : ''}`}>
              <span>{t(p)}</span><span className="num">{hm(d)}</span>
            </div>
          ))}
        </div>
        <div className="muted small sq-meta"><Icon name="pin" size={12} /> {st.place.name} · {t('method')} : {methodName(st.place)}</div>
        <div className="sq-adhkar">
          <button className="btn soft" onClick={() => set({ reader: 'adhkar-sbah' })}>☀ {t('adhkarSbah')}</button>
          <button className="btn soft" onClick={() => set({ reader: 'adhkar-masa' })}>☾ {t('adhkarMasa')}</button>
        </div>
        <div className="sq-toggles">
          <label><Toggle on={st.adhan} label={t('adhan')} onChange={(v) => set({ adhan: v })} /> {t('adhan')}</label>
          <div className="sq-voice" title={t('adhanVoice')}>
            <div className="seg small-seg">
              <button className={st.adhanMine ? '' : 'on'} onClick={() => set({ adhanMine: false })}>Mokhtar Hadj Slimane</button>
              {/* his file: picks one the first time, then switches to it; picks again once it is on */}
              <button className={st.adhanMine ? 'on' : ''} title={(st.adhanFile ? fileName(st.adhanFile) + ' — ' : '') + t('adhanPick')}
                onClick={() => (st.adhanMine || !st.adhanFile ? pickAdhanFile() : set({ adhanMine: true }))}>
                {st.adhanFile ? fileName(st.adhanFile) : t('adhanMine')}
              </button>
            </div>
            <button className="sq-listen" aria-label={t('adhanListen')} title={t('adhanListen')} onClick={() => (adhanPlaying() ? stopAdhan() : playAdhan(false, true))}>▶</button>
          </div>
          <label><Toggle on={st.rappels} label={t('rappelsOn')} onChange={(v) => set({ rappels: v })} /> {t('rappelsOn')}</label>
        </div>
      </div>
      <QuranPage />
    </div>
  )
}

export function QuranPage() {
  const st = useStore()
  const [list, setList] = useState<Aya[] | null>(null)
  const p = st.khatma
  useEffect(() => { loadQuran().then((all) => setList(all.filter((a) => Number(a.page) === p))) }, [p])
  const go = (n: number) => set({ khatma: ((n - 1 + 604) % 604) + 1 })
  return (
    <Card className="mushaf">
      <div className="mushaf-top">
        <span className="semi">{t('khatma')}</span>
        <span className="muted small num">{t('page')} {p} / 604</span>
        <div className="mushaf-bar"><i style={{ width: `${(p / 604) * 100}%` }} /></div>
      </div>
      <div className="mushaf-text" dir="rtl">
        {list === null ? <span className="muted">…</span> : list.map((a) => (
          <span key={a.sura_no + ':' + a.aya_no}>
            {a.aya_no === 1 && <span className="sura">{a.sura_name_ar.trim()}</span>}
            {a.aya_text}{' '}
          </span>
        ))}
      </div>
      <div className="mushaf-foot">
        <button className="btn ghost" onClick={() => go(p - 1)}><Icon name="back" size={14} /></button>
        <button className="btn rose" onClick={() => go(p + 1)}>{t('plusPage')}</button>
      </div>
    </Card>
  )
}

export function AdhkarReader({ which }: { which: 'adhkar-sbah' | 'adhkar-masa' }) {
  const [list, setList] = useState<Dhikr[] | null>(null)
  const [i, setI] = useState(0)
  const [n, setN] = useState(0)
  useEffect(() => { loadAdhkar().then((all) => setList(all.filter((d) => d.type === 0 || d.type === (which === 'adhkar-sbah' ? 1 : 2)).sort((a, b) => a.order - b.order))) }, [which])
  if (!list) return <div className="muted">…</div>
  const d = list[i]
  const end = i >= list.length
  const tap = () => {
    if (!d) return
    if (n + 1 >= d.count) { setI(i + 1); setN(0) } else setN(n + 1)
  }
  return (
    <div className="reader">
      <div className="reader-top">
        <button className="btn ghost" onClick={() => set({ reader: null })}><Icon name="back" size={14} />{t('back')}</button>
        <span className="semi">{t(which === 'adhkar-sbah' ? 'adhkarSbah' : 'adhkarMasa')}</span>
        <span className="muted small num">{Math.min(i + 1, list.length)} / {list.length}</span>
      </div>
      {end ? (
        <div className="reader-end">
          <div className="reader-done">{t('taqabbal')}</div>
          <button className="btn rose" onClick={() => { markDone(which); set({ reader: null }) }}>{t('markDone')}</button>
        </div>
      ) : (
        <button className="reader-card" onClick={tap} dir="rtl">
          <div className="reader-text">{d.content}</div>
          {d.fadl && <div className="reader-fadl">{d.fadl}</div>}
          <div className="reader-count" dir="ltr">
            <span className="num">{n} / {d.count}</span>
            <span className="muted small">{t('tapCount')}</span>
          </div>
        </button>
      )}
    </div>
  )
}

const fileName = (p: string) => p.split(/[\\/]/).pop()!.replace(/\.[^.]+$/, '')
