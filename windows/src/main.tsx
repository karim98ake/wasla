import { createRoot } from 'react-dom/client'
import App from './App'
import { set, uid } from './store'
import './styles.css'

// Preview outside the app (a plain browser, for screenshots): ?preview=open&tab=home | toast | prayer | onboard
// Dev server only: the demo people and links never reach the installer.
const q = new URLSearchParams(location.search)
const pv = q.get('preview')
if (import.meta.env.DEV && pv && !('__TAURI_INTERNALS__' in window)) {
  document.body.style.background = q.get('bg') || '#cfd3dc'
  const acc = [{ id: 'a1', kind: 'whatsapp' as const, name: 'WhatsApp' }, { id: 'a2', kind: 'gmail' as const, name: 'Gmail' }]
  const feed = [
    { id: uid(), account: 'a1', nid: 'n1', title: 'Salma', body: 'Salam, wach l-commande dyal ghda wajda ?', at: Date.now() - 60e3 },
    { id: uid(), account: 'a2', nid: 'n2', title: 'Stripe', body: 'Your payout of $1,240.00 is on the way', at: Date.now() - 600e3 },
    { id: uid(), account: 'a1', nid: 'n3', title: 'Maman', body: 'Fin nta? 3ayet 3liya', at: Date.now() - 3600e3 },
  ]
  set({ onboarded: pv !== 'onboard', accounts: acc, feed, unread: { a1: 2 }, weather: { temp: 14, code: 2 },
    clips: [
      { id: uid(), kind: 'text', text: 'https://example.com/produit?utm_source=x', at: Date.now() - 60e3, pinned: true },
      { id: uid(), kind: 'text', text: 'Salam, l-commande ghadi twsel ghda m3a 10h', at: Date.now() - 120e3 },
      { id: uid(), kind: 'text', text: '+212 6 12 34 56 78', at: Date.now() - 300e3 },
      { id: uid(), kind: 'text', text: 'npm run tauri dev', at: Date.now() - 900e3 },
      { id: uid(), kind: 'text', text: '#FF2E8A', at: Date.now() - 1900e3 },
    ],
    tasks: [
      { id: uid(), title: 'Landing Wasla', project: 'Wasla', status: 'doing', at: Date.now() },
      { id: uid(), title: 'Tester la VM Windows', project: 'Wasla', status: 'todo', at: Date.now() },
      { id: uid(), title: 'Relancer le fournisseur', project: 'Store', status: 'todo', at: Date.now() },
      { id: uid(), title: 'Gmail: réponse depuis la carte', project: 'Wasla', status: 'done', at: Date.now(), doneAt: Date.now() },
    ],
    note: 'Appeler le fournisseur · 15h',
    playing: q.get('music') ? { title: 'Ya Rayah', artist: 'Dahmane El Harrachi', playing: true, app: 'Spotify', pos: 30, len: 240 } : null,
  })
  if (pv === 'smart') set({ smart: { kind: 'money', title: '250 USD', lines: ['≈ 2 312,5 MAD', '≈ 213,4 EUR', '≈ 187,9 GBP'], source: '250$', actions: [{ label: 'Copier', run: 'copy:x' }] } })
  if (pv === 'rappel') set({ rappel: { id: 'adhkar-sbah', kind: 'adhkar-sbah', title: 'Adhkar du matin', body: '' } })
  if (pv === 'reader') set({ open: true, tab: 'salat', reader: 'adhkar-sbah' })
  if (pv === 'open') set({ open: true, tab: (q.get('tab') as any) || 'home' })
  if (pv === 'toast') set({ toast: feed[0], pending: [feed[0]] })
  if (pv === 'prayer') set({ prayerCard: { prayer: 'asr', at: Date.now() } })
}
createRoot(document.getElementById('root')!).render(<App />)
