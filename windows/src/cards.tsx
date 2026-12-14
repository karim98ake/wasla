import { useEffect, useState } from 'react'
import { set, useStore, KINDS, type Incoming, type PrayerCard } from './store'
import { t } from './i18n'
import { Art, Icon } from './ui'
import { kindOf, next, openIncoming, reply, voice } from './messages'
import { hm } from './App'

const clock = (ms: number) => { const s = Math.floor(ms / 1000); return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}` }

/** A message: who, what, a reply box — and for WhatsApp the voice note. A click on the message opens it. */
export function MessageCard({ inc }: { inc: Incoming }) {
  const st = useStore()
  const a = kindOf(inc.account)
  const k = a ? KINDS[a.kind] : KINDS.whatsapp
  const [, tick] = useState(0)
  useEffect(() => { if (st.recording !== inc.id) return; const i = setInterval(() => tick((x) => x + 1), 500); return () => clearInterval(i) }, [st.recording, inc.id])
  const idx = st.pending.findIndex((p) => p.id === inc.id)
  return (
    <div className="msgcard" onMouseEnter={() => set({ hoverCard: true })} onMouseLeave={() => set({ hoverCard: false })}>
      <div className="msg-head" onClick={() => openIncoming(inc)} role="button" title={t('open')}>
        <div className="msg-art" style={{ background: k.color + '38' }}><Art name={k.art} size={34} /></div>
        <div className="msg-text">
          <div className="msg-meta">
            <span className="kind" style={{ background: k.color }}>{k.title}</span>
            {a && a.name !== k.title && <span style={{ color: k.color }} className="semi">{a.name}</span>}
            <span className="muted num">{hm(new Date(inc.at))}</span>
            {st.pending.length > 1 && idx >= 0 && <span className="muted num end">{idx + 1} / {st.pending.length}</span>}
          </div>
          <div className="msg-title">{inc.title}</div>
          <div className="msg-body">{inc.body}</div>
        </div>
      </div>
      {st.recording === inc.id ? (
        <div className="rec">
          <i className="rec-dot" /><span className="num">{clock(Date.now() - st.recordingSince)}</span>
          <span className="muted">{t('voiceRec')}</span>
          <span className="grow" />
          <button className="round" onClick={() => voice(inc, 'cancel')} aria-label="trash"><Icon name="trash" /></button>
          <button className="btn rose" onClick={() => voice(inc, 'send')}><Icon name="send" />{t('voiceSend')}</button>
        </div>
      ) : (
        <div className="reply">
          {a?.kind === 'whatsapp' && <button className="round" onClick={() => voice(inc, 'start')} aria-label="voice"><Icon name="mic" /></button>}
          <input
            className="field" placeholder={t('replyHere')} value={st.reply}
            onChange={(e) => set({ reply: e.target.value })}
            onKeyDown={(e) => { if (e.key === 'Enter') reply(inc, st.reply) }}
          />
          <button className="round rose" disabled={!st.reply.trim()} onClick={() => reply(inc, st.reply)} aria-label={t('voiceSend')}><Icon name="send" /></button>
          <button className="btn ghost" onClick={next}>{t('later')}</button>
          <button className="btn soft" onClick={() => openIncoming(inc)}>{t('open')}</button>
        </div>
      )}
    </div>
  )
}

export function PrayerCardView({ card }: { card: PrayerCard }) {
  return (
    <div className="prayercard" onClick={() => set({ prayerCard: null })} role="button">
      <Art name="d-prayer" size={44} />
      <div>
        <div className="muted small">{t('itsTime')}</div>
        <div className="prayer-name">{t(card.prayer)} <span className="num">{hm(new Date(card.at))}</span></div>
      </div>
      <button className="round" aria-label="close"><Icon name="close" /></button>
    </div>
  )
}
