import { useState } from 'react'
import { convertFileSrc } from '@tauri-apps/api/core'
import { useStore } from './store'
import { t } from './i18n'
import { Card, Icon } from './ui'
import { clearClips, copyClip, removeClip, togglePin } from './clip'
import { hm } from './App'

export function ClipTab() {
  const st = useStore()
  const [q, setQ] = useState('')
  const list = st.clips
    .filter((c) => !q || (c.text || '').toLowerCase().includes(q.toLowerCase()))
    .sort((a, b) => Number(!!b.pinned) - Number(!!a.pinned))
  return (
    <div className="cliptab">
      <div className="clip-bar">
        <input className="field" placeholder={t('search')} value={q} onChange={(e) => setQ(e.target.value)} autoFocus />
        <span className="muted small">{t('clipHint')}</span>
        <button className="btn ghost" onClick={clearClips}><Icon name="trash" size={14} />{t('clearAll')}</button>
      </div>
      {list.length === 0 ? <Card><div className="muted">{t('noClips')}</div></Card> : (
        <div className="clip-grid">
          {list.map((c) => (
            <div key={c.id} className={`clip ${c.pinned ? 'pinned' : ''}`}>
              <button className="clip-main" onClick={() => copyClip(c)} title={t('copied')}>
                {c.kind === 'image'
                  ? <img src={convertFileSrc(c.path!)} alt="" />
                  : <span className="clip-text">{c.text}</span>}
              </button>
              <div className="clip-foot">
                <span className="muted small num">{c.kind === 'image' ? `${c.w}×${c.h}` : hm(new Date(c.at))}</span>
                <button className={`mini ${c.pinned ? 'rose' : ''}`} title={t('pin')} onClick={() => togglePin(c.id)}><Icon name="pin" size={13} /></button>
                <button className="mini" title={t('remove')} onClick={() => removeClip(c.id)}><Icon name="close" size={13} /></button>
              </div>
            </div>
          ))}
        </div>
      )}
    </div>
  )
}
