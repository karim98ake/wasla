// Fichiers (captures + the tray) and Outils (files, images, PDF) — the Mac app's Files/Tools tabs, on Windows.
import { useEffect, useState } from 'react'
import { convertFileSrc } from '@tauri-apps/api/core'
import { getCurrentWebview } from '@tauri-apps/api/webview'
import { open as pick } from '@tauri-apps/plugin-dialog'
import { openPath, openUrl, revealItemInDir } from '@tauri-apps/plugin-opener'
import { PDFDocument } from 'pdf-lib'
import { call, get, set, useStore } from './store'
import { t } from './i18n'
import { Art, Card, Icon } from './ui'
import { copyText } from './clip'

interface Info { path: string; name: string; size: number; dir: boolean; ext: string }
const IMG = ['png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp', 'tif', 'tiff', 'ico']
const size = (b: number) => b < 1024 ? `${b} o` : b < 1048576 ? `${(b / 1024).toFixed(0)} Ko` : `${(b / 1048576).toFixed(1)} Mo`
const artFor = (i: Info) => i.dir ? 'd-folder' : IMG.includes(i.ext) ? 'd-image' : i.ext === 'pdf' ? 'd-pdf' : ['mp4', 'mov', 'mkv', 'webm', 'avi'].includes(i.ext) ? 'd-video' : ['mp3', 'wav', 'm4a', 'ogg'].includes(i.ext) ? 'd-audio' : i.ext === 'zip' ? 'd-zip' : 'd-notes'

export const park = (paths: string[]) => set({ shelf: [...paths.filter((p) => !get().shelf.includes(p)), ...get().shelf].slice(0, 40) })
const flash = (s: string) => { set({ status: s }); window.setTimeout(() => { if (get().status === s) set({ status: null }) }, 2500) }

/** Files dropped on the island go to the tray (and open the Files tab). */
export function startDrops() {
  getCurrentWebview().onDragDropEvent((e) => {
    if (e.payload.type === 'drop' && e.payload.paths.length) { park(e.payload.paths); set({ open: true, tab: get().tab === 'tools' ? 'tools' : 'files' }) }
  })
}

function useInfos(paths: string[]) {
  const [infos, setInfos] = useState<Info[]>([])
  useEffect(() => { if (!paths.length) { setInfos([]); return } call<Info[]>('file_info', { paths }).then((r) => setInfos(r || [])) }, [paths.join('|')])
  return infos
}

async function shot(kind: 'area' | 'window' | 'screen') {
  if (kind === 'area') { set({ open: false }); await openUrl('ms-screenclip:'); return }   // the copied picture lands in the clipboard history
  set({ open: false })
  await new Promise((r) => setTimeout(r, 450))                                            // the island out of the picture
  const p = await call<string>(kind === 'window' ? 'shot_window' : 'shot_screen')
  if (!p) { flash(t('shotFail')); return }
  park([p]); await call('clip_image', { path: p }); flash('✓ ' + t('shotSaved'))
}

export function Files() {
  const st = useStore()
  const infos = useInfos(st.shelf)
  const choose = async () => { const r = await pick({ multiple: true }); if (r) park(Array.isArray(r) ? r : [r]) }
  return (
    <div className="files">
      <Card className="capture">
        <div className="card-title">{t('capture')}</div>
        <div className="cap-grid">
          {(['area', 'window', 'screen'] as const).map((k) => (
            <button key={k} className="cap" onClick={() => shot(k)}>
              <Art name={{ area: 'd-area', window: 'd-window', screen: 'd-screen' }[k]} size={68} /><span>{t(k)}</span>
            </button>
          ))}
        </div>
        <button className="rec-btn" onClick={() => { set({ open: false }); openUrl('ms-screenclip:') }}>
          <i className="rec-dot" /> {t('recordScreen')} <span className="muted small">{t('recordHint')}</span>
        </button>
        <button className="link-row muted small" onClick={async () => { const r = await call<string[]>('list_dir', { kind: 'shots' }); if (r?.[0]) revealItemInDir(r[0]) }}>
          <Icon name="window" size={13} /> Images\Wasla
        </button>
      </Card>
      <Card className="tray">
        <div className="tray-head"><span className="card-title">{t('tray')} <span className="muted num">{st.shelf.length}</span></span>
          <button className="btn soft" onClick={choose}><Icon name="plus" size={14} />{t('choose')}</button></div>
        {infos.length === 0 ? (
          <button className="drop" onClick={choose}>
            <Art name="d-files" size={110} />
            <b>{t('dropHere')}</b><span className="muted small">{t('dropHint')}</span>
          </button>
        ) : (
          <div className="tray-list">
            {infos.map((i) => (
              <div key={i.path} className="file-row">
                <button className="file-main" onDoubleClick={() => openPath(i.path)} onClick={() => openPath(i.path)} title={i.path}>
                  {IMG.includes(i.ext) ? <img className="thumb" src={convertFileSrc(i.path)} alt="" /> : <Art name={artFor(i)} size={51} />}
                  <span className="file-name">{i.name}</span><span className="muted small num">{i.dir ? '' : size(i.size)}</span>
                </button>
                <button className="mini" title={t('reveal')} onClick={() => revealItemInDir(i.path)}><Icon name="window" size={14} /></button>
                <button className="mini" title={t('remove')} onClick={() => set({ shelf: get().shelf.filter((p) => p !== i.path) })}><Icon name="close" size={14} /></button>
              </div>
            ))}
          </div>
        )}
      </Card>
    </div>
  )
}

// ---------- tools ----------
type Cat = 'files' | 'images' | 'pdf' | 'media'
interface Tool { id: string; cat: Cat; art: string; word: string; accept?: string[] }
const TOOLS: Tool[] = [
  { id: 'rename', cat: 'files', art: 'd-rename', word: 'tRename' }, { id: 'zip', cat: 'files', art: 'd-zip', word: 'tZip' },
  { id: 'unzip', cat: 'files', art: 'd-folder', word: 'tUnzip', accept: ['zip'] }, { id: 'paths', cat: 'files', art: 'd-clip', word: 'tPaths' },
  { id: 'img-convert', cat: 'images', art: 'd-image', word: 'tImgConvert', accept: IMG }, { id: 'img-resize', cat: 'images', art: 'd-resize', word: 'tResize', accept: IMG },
  { id: 'img-compress', cat: 'images', art: 'd-compress', word: 'tCompress', accept: IMG },
  { id: 'img-pdf', cat: 'pdf', art: 'd-pdf', word: 'tImgPdf', accept: ['png', 'jpg', 'jpeg'] }, { id: 'pdf-merge', cat: 'pdf', art: 'd-merge', word: 'tPdfMerge', accept: ['pdf'] },
]
const CATS: { id: Cat; art: string; word: string }[] = [
  { id: 'files', art: 'd-folder', word: 'cFiles' }, { id: 'images', art: 'd-image', word: 'cImages' }, { id: 'pdf', art: 'd-pdf', word: 'cPdf' }, { id: 'media', art: 'd-video', word: 'cMedia' },
]
const b64 = (u8: Uint8Array) => { let s = ''; for (let i = 0; i < u8.length; i += 0x8000) s += String.fromCharCode(...u8.subarray(i, i + 0x8000)); return btoa(s) }
const bytes = async (p: string) => Uint8Array.from(atob((await call<string>('read_b64', { path: p })) || ''), (c) => c.charCodeAt(0))

export function Tools() {
  const st = useStore()
  const [cat, setCat] = useState<Cat>('files')
  const [tool, setTool] = useState<Tool | null>(null)
  const [inputs, setInputs] = useState<string[]>([])
  const [out, setOut] = useState<string[]>([])
  const [busy, setBusy] = useState(false)
  const [base, setBase] = useState('Fichier'), [startAt, setStartAt] = useState(1)
  const [fmt, setFmt] = useState('webp'), [maxW, setMaxW] = useState(1600)
  const infos = useInfos(inputs)
  useEffect(() => { setInputs([]); setOut([]) }, [tool?.id])
  const ok = (i: Info) => !tool?.accept || tool.accept.includes(i.ext)
  const usable = infos.filter(ok).map((i) => i.path)
  const choose = async () => { const r = await pick({ multiple: tool?.id !== 'unzip', filters: tool?.accept ? [{ name: t(tool.word), extensions: tool.accept }] : undefined }); if (r) setInputs([...new Set([...inputs, ...(Array.isArray(r) ? r : [r])])]) }

  async function run() {
    if (!tool || !usable.length) return
    setBusy(true); setOut([])
    try {
      let r: string[] = []
      switch (tool.id) {
        case 'rename': r = (await call<string[]>('rename_files', { paths: usable, base: base || 'Fichier', start: startAt })) || []; break
        case 'zip': r = [await call<string>('zip_files', { paths: usable })]; break
        case 'unzip': r = await Promise.all(usable.map((p) => call<string>('unzip_file', { path: p }))); break
        case 'paths': await copyText(usable.join('\n')); r = []; break
        case 'img-convert': r = (await call<string[]>('img_convert', { paths: usable, fmt })) || []; break
        case 'img-resize': r = (await call<string[]>('img_convert', { paths: usable, fmt: fmt === 'webp' ? 'jpg' : fmt, maxW })) || []; break
        case 'img-compress': r = (await call<string[]>('img_convert', { paths: usable, fmt: 'jpg', quality: 70 })) || []; break
        case 'img-pdf': {
          const doc = await PDFDocument.create()
          for (const p of usable) {
            const b = await bytes(p)
            const img = /\.png$/i.test(p) ? await doc.embedPng(b) : await doc.embedJpg(b)
            const page = doc.addPage([img.width, img.height]); page.drawImage(img, { x: 0, y: 0, width: img.width, height: img.height })
          }
          r = [await call<string>('write_b64', { name: 'Images.pdf', data: b64(await doc.save()), near: usable[0] })]; break
        }
        case 'pdf-merge': {
          const doc = await PDFDocument.create()
          for (const p of usable) { const src = await PDFDocument.load(await bytes(p)); (await doc.copyPages(src, src.getPageIndices())).forEach((pg) => doc.addPage(pg)) }
          r = [await call<string>('write_b64', { name: 'Fusion.pdf', data: b64(await doc.save()), near: usable[0] })]; break
        }
      }
      setOut(r.filter(Boolean)); if (tool.id === 'rename') setInputs(r.filter(Boolean))
    } catch (e) { set({ status: String(e) }); window.setTimeout(() => set({ status: null }), 4000) }
    setBusy(false)
  }

  return (
    <div className="tools">
      <div className="cats">
        {CATS.map((c) => (
          <button key={c.id} className={`cat ${cat === c.id ? 'on' : ''}`} onClick={() => { setCat(c.id); setTool(null) }}>
            <Art name={c.art} size={41} />{t(c.word)}
          </button>
        ))}
      </div>
      {cat === 'media' ? <Card><div className="muted">{t('mediaSoon')}</div></Card> : !tool ? (
        <div className="tool-grid">
          {TOOLS.filter((x) => x.cat === cat).map((x) => (
            <button key={x.id} className="tool" onClick={() => setTool(x)}><Art name={x.art} size={88} /><span>{t(x.word)}</span></button>
          ))}
        </div>
      ) : (
        <Card className="tool-run">
          <div className="tool-head">
            <button className="btn ghost" onClick={() => setTool(null)}><Icon name="back" size={14} />{t('back')}</button>
            <Art name={tool.art} size={44} /><span className="semi">{t(tool.word)}</span>
          </div>
          <div className="tool-body">
            <div className="tool-inputs">
              <div className="tool-actions">
                <button className="btn soft" onClick={choose}><Icon name="plus" size={14} />{t('choose')}</button>
                {st.shelf.length > 0 && <button className="btn soft" onClick={() => setInputs([...new Set([...inputs, ...st.shelf])])}>{t('fromTray')} ({st.shelf.length})</button>}
              </div>
              {infos.map((i) => (
                <div key={i.path} className={`file-row ${ok(i) ? '' : 'off'}`}>
                  <span className="file-main"><Art name={artFor(i)} size={37} /><span className="file-name">{i.name}</span></span>
                  <button className="mini" onClick={() => setInputs(inputs.filter((p) => p !== i.path))}><Icon name="close" size={13} /></button>
                </div>
              ))}
            </div>
            <div className="tool-opts">
              {tool.id === 'rename' && <><label>{t('baseName')}<input className="field" value={base} onChange={(e) => setBase(e.target.value)} /></label>
                <label>{t('startAt')}<input className="field num" type="number" value={startAt} onChange={(e) => setStartAt(+e.target.value || 1)} /></label></>}
              {(tool.id === 'img-convert' || tool.id === 'img-resize') && <label>{t('format')}<div className="seg">{(tool.id === 'img-convert' ? ['webp', 'png', 'jpg'] : ['jpg', 'png']).map((f) => <button key={f} className={fmt === f ? 'on' : ''} onClick={() => setFmt(f)}>{f.toUpperCase()}</button>)}</div></label>}
              {tool.id === 'img-resize' && <label>{t('maxWidth')}<div className="seg">{[800, 1200, 1600, 2400].map((w) => <button key={w} className={maxW === w ? 'on' : ''} onClick={() => setMaxW(w)}>{w}</button>)}</div></label>}
              <button className="btn rose" disabled={busy || !usable.length} onClick={run}>{busy ? t('working') : t('run')}</button>
              {out.length > 0 && (
                <div className="tool-out">
                  <div className="green small semi">✓ {t('doneFiles')}</div>
                  {out.map((p) => <button key={p} className="link-row small" onClick={() => revealItemInDir(p)}><Icon name="window" size={12} />{p.split(/[\\/]/).pop()}</button>)}
                </div>
              )}
            </div>
          </div>
        </Card>
      )}
    </div>
  )
}
