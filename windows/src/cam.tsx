// Caméra · Son: the camera as a mirror, the mic level, and voice notes (saved as .webm in Documents\Wasla).
import { useEffect, useRef, useState } from 'react'
import { convertFileSrc } from '@tauri-apps/api/core'
import { revealItemInDir } from '@tauri-apps/plugin-opener'
import { call } from './store'
import { t, locale } from './i18n'
import { Card, Icon } from './ui'

export function Cam() {
  const video = useRef<HTMLVideoElement>(null)
  const [cam, setCam] = useState<MediaStream | null>(null)
  const [err, setErr] = useState('')
  const [level, setLevel] = useState(0)
  const [rec, setRec] = useState<{ r: MediaRecorder; at: number } | null>(null)
  const [memos, setMemos] = useState<string[]>([])
  const [, tick] = useState(0)
  const reloadMemos = () => call<string[]>('list_dir', { kind: 'Notes vocales' }).then((r) => setMemos(r || []))
  useEffect(() => { reloadMemos() }, [])
  useEffect(() => () => { cam?.getTracks().forEach((x) => x.stop()) }, [cam])
  useEffect(() => { if (video.current && cam) video.current.srcObject = cam }, [cam])

  // mic level (only while this tab is open)
  useEffect(() => {
    let stop = false, stream: MediaStream | undefined, ctx: AudioContext | undefined
    navigator.mediaDevices?.getUserMedia({ audio: true }).then((s) => {
      if (stop) { s.getTracks().forEach((x) => x.stop()); return }
      stream = s; ctx = new AudioContext()
      const an = ctx.createAnalyser(); an.fftSize = 512; ctx.createMediaStreamSource(s).connect(an)
      const buf = new Uint8Array(an.fftSize)
      const loop = () => { if (stop) return; an.getByteTimeDomainData(buf); let m = 0; for (const v of buf) m = Math.max(m, Math.abs(v - 128)); setLevel(m / 128); requestAnimationFrame(loop) }
      loop()
    }).catch(() => {})
    return () => { stop = true; stream?.getTracks().forEach((x) => x.stop()); ctx?.close() }
  }, [])
  useEffect(() => { if (!rec) return; const i = setInterval(() => tick((x) => x + 1), 500); return () => clearInterval(i) }, [rec])

  const toggleCam = async () => {
    if (cam) { cam.getTracks().forEach((x) => x.stop()); setCam(null); return }
    try { setErr(''); setCam(await navigator.mediaDevices.getUserMedia({ video: { width: 1280, height: 720 } })) } catch { setErr(t('camDenied')) }
  }
  const memo = async () => {
    if (rec) { rec.r.stop(); setRec(null); return }
    const s = await navigator.mediaDevices.getUserMedia({ audio: true })
    const r = new MediaRecorder(s, { mimeType: 'audio/webm' }); const parts: Blob[] = []
    r.ondataavailable = (e) => parts.push(e.data)
    r.onstop = async () => {
      s.getTracks().forEach((x) => x.stop())
      const b = new Uint8Array(await new Blob(parts, { type: 'audio/webm' }).arrayBuffer())
      let str = ''; for (let i = 0; i < b.length; i += 0x8000) str += String.fromCharCode(...b.subarray(i, i + 0x8000))
      const name = `Note ${new Date().toLocaleString('fr-FR').replace(/[/:]/g, '-')}.webm`
      await call('write_b64', { name, data: btoa(str), kind: 'Notes vocales' }); reloadMemos()
    }
    r.start(); setRec({ r, at: Date.now() })
  }
  const clock = (ms: number) => { const s = Math.floor(ms / 1000); return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}` }
  return (
    <div className="camtab">
      <Card className="mirror">
        {cam ? <video ref={video} autoPlay muted playsInline /> : <div className="mirror-off muted">{err || t('camera')}</div>}
        <button className={`btn ${cam ? 'soft' : 'rose'} mirror-btn`} onClick={toggleCam}>{cam ? t('camOff') : t('camOn')}</button>
      </Card>
      <div className="col">
        <Card>
          <div className="card-title">{t('mic')}</div>
          <div className="meter"><i style={{ width: `${Math.min(100, level * 160)}%` }} /></div>
        </Card>
        <Card className="memos">
          <div className="memo-head">
            <span className="card-title">{t('memo')}</span>
            <button className={`btn ${rec ? 'danger' : 'rose'}`} onClick={memo}>{rec ? <><i className="rec-dot" />{clock(Date.now() - rec.at)} · {t('memoStop')}</> : <><Icon name="mic" size={14} />{t('memoStart')}</>}</button>
          </div>
          <div className="memo-list">
            {memos.length === 0 && <div className="muted small">{t('noMemo')}</div>}
            {memos.slice(0, 8).map((p) => (
              <div key={p} className="memo">
                <audio src={convertFileSrc(p)} controls preload="none" />
                <button className="mini" title={t('reveal')} onClick={() => revealItemInDir(p)}><Icon name="window" size={13} /></button>
                <button className="mini" title={t('remove')} onClick={async () => { await call('delete_file', { path: p }); reloadMemos() }}><Icon name="trash" size={13} /></button>
              </div>
            ))}
          </div>
          <div className="muted small">{t('memoHint')}</div>
        </Card>
      </div>
    </div>
  )
}
export const _l = locale
