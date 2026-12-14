// Tâches: a small board (À faire · En cours · Fait), per project, with the day's report to copy.
import { useState } from 'react'
import { get, set, uid, useStore, type Task } from './store'
import { t } from './i18n'
import { Icon } from './ui'
import { copyText } from './clip'

const COLS: Task['status'][] = ['todo', 'doing', 'done']
const word = { todo: 'todo', doing: 'doing', done: 'doneCol' } as const

export function Tasks() {
  const st = useStore()
  const [title, setTitle] = useState('')
  const [project, setProject] = useState(() => localStorage.getItem('w.project') || '')
  const [filter, setFilter] = useState<string | null>(null)
  const projects = [...new Set(st.tasks.map((x) => x.project).filter(Boolean))]
  const add = () => {
    if (!title.trim()) return
    localStorage.setItem('w.project', project)
    set({ tasks: [{ id: uid(), title: title.trim(), project: project.trim(), status: 'todo', at: Date.now() }, ...get().tasks] }); setTitle('')
  }
  const move = (x: Task, d: number) => {
    const s = COLS[Math.max(0, Math.min(2, COLS.indexOf(x.status) + d))]
    set({ tasks: get().tasks.map((y) => (y.id === x.id ? { ...y, status: s, doneAt: s === 'done' ? Date.now() : undefined } : y)) })
  }
  const today = new Date().toDateString()
  const report = () => {
    const done = st.tasks.filter((x) => x.doneAt && new Date(x.doneAt).toDateString() === today)
    const doing = st.tasks.filter((x) => x.status === 'doing')
    const line = (x: Task) => `- ${x.project ? `[${x.project}] ` : ''}${x.title}`
    copyText(`${t('report')} — ${new Date().toLocaleDateString('fr-FR')}\n\n${t('doneCol')} :\n${done.map(line).join('\n') || '-'}\n\n${t('doing')} :\n${doing.map(line).join('\n') || '-'}`)
  }
  const [drag, setDrag] = useState<string | null>(null)
  return (
    <div className="tasks">
      <div className="task-add">
        <input className="field" placeholder={t('newTask')} value={title} onChange={(e) => setTitle(e.target.value)} onKeyDown={(e) => e.key === 'Enter' && add()} />
        <input className="field proj" placeholder={t('project')} value={project} list="projects" onChange={(e) => setProject(e.target.value)} onKeyDown={(e) => e.key === 'Enter' && add()} />
        <datalist id="projects">{projects.map((p) => <option key={p} value={p} />)}</datalist>
        <button className="round rose" onClick={add} aria-label="+"><Icon name="plus" /></button>
        <button className="btn soft" onClick={report}>{t('report')}</button>
      </div>
      {projects.length > 0 && (
        <div className="langs">
          <button className={`lang ${filter === null ? 'on' : ''}`} onClick={() => setFilter(null)}>•</button>
          {projects.map((p) => <button key={p} className={`lang ${filter === p ? 'on' : ''}`} onClick={() => setFilter(filter === p ? null : p)}>{p}</button>)}
        </div>
      )}
      <div className="board">
        {COLS.map((c) => {
          const list = st.tasks.filter((x) => x.status === c && (!filter || x.project === filter))
          return (
            <div key={c} className={`column ${c}`} onDragOver={(e) => e.preventDefault()} onDrop={() => { const x = st.tasks.find((y) => y.id === drag); if (x) move(x, COLS.indexOf(c) - COLS.indexOf(x.status)) }}>
              <div className="col-head"><span className="semi">{t(word[c])}</span><span className="muted num small">{list.length}</span></div>
              <div className="col-list">
                {list.map((x) => (
                  <div key={x.id} className="task" draggable onDragStart={() => setDrag(x.id)}>
                    {x.project && <span className="task-proj">{x.project}</span>}
                    <span className="task-title">{x.title}</span>
                    <div className="task-tools">
                      {c !== 'todo' && <button className="mini" onClick={() => move(x, -1)}><Icon name="back" size={13} /></button>}
                      {c !== 'done' && <button className="mini" onClick={() => move(x, 1)}><Icon name="chevron" size={13} /></button>}
                      <button className="mini" onClick={() => set({ tasks: get().tasks.filter((y) => y.id !== x.id) })}><Icon name="trash" size={13} /></button>
                    </div>
                  </div>
                ))}
              </div>
            </div>
          )
        })}
      </div>
    </div>
  )
}
