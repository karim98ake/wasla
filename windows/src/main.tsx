import { createRoot } from 'react-dom/client'
import App from './App'
import { set, uid } from './store'
import './styles.css'

// Preview outside the app (a plain browser, for screenshots): ?preview=open&tab=home | toast | prayer | onboard
const q = new URLSearchParams(location.search)
const pv = q.get('preview')
if (pv && !('__TAURI_INTERNALS__' in window)) {
  document.body.style.background = q.get('bg') || '#cfd3dc'
  const acc = [{ id: 'a1', kind: 'whatsapp' as const, name: 'WhatsApp' }, { id: 'a2', kind: 'gmail' as const, name: 'Gmail' }]
  const feed = [
    { id: uid(), account: 'a1', nid: 'n1', title: 'Yassine', body: 'Salam, wach l-commande dyal ghda wajda ?', at: Date.now() - 60e3 },
    { id: uid(), account: 'a2', nid: 'n2', title: 'Stripe', body: 'Your payout of $1,240.00 is on the way', at: Date.now() - 600e3 },
    { id: uid(), account: 'a1', nid: 'n3', title: 'Maman', body: 'Fin nta? 3ayet 3liya', at: Date.now() - 3600e3 },
  ]
  set({ onboarded: pv !== 'onboard', accounts: acc, feed, unread: { a1: 2 }, weather: { temp: 14, code: 2 } })
  if (pv === 'open') set({ open: true, tab: (q.get('tab') as any) || 'home' })
  if (pv === 'toast') set({ toast: feed[0], pending: [feed[0]] })
  if (pv === 'prayer') set({ prayerCard: { prayer: 'asr', at: Date.now() } })
}
createRoot(document.getElementById('root')!).render(<App />)
