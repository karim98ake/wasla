import './style.css'
import gsap from 'gsap'
import { ScrollTrigger } from 'gsap/ScrollTrigger'
import Lenis from 'lenis'

gsap.registerPlugin(ScrollTrigger)
const reduce = matchMedia('(prefers-reduced-motion: reduce)').matches
document.documentElement.classList.add('js')

// ── the download button follows the visitor's system
const isWin = /Windows/i.test(navigator.userAgent)
const cta = document.getElementById('cta-main')
cta.textContent = isWin ? 'Télécharger pour Windows' : 'Télécharger pour Mac'
cta.href = isWin ? '/downloads/Wasla-windows-x64-setup.exe' : '/downloads/Wasla-mac-arm64.zip'
cta.setAttribute('download', '')
cta.prepend(document.querySelector(`.plat[data-os="${isWin ? 'win' : 'mac'}"] svg`).cloneNode(true))
document.querySelector(`.plat[data-os="${isWin ? 'win' : 'mac'}"]`).classList.add('me')

// ── once a download starts, show how to install it (macOS blocks the first launch)
document.querySelectorAll('a[href^="/downloads/"]').forEach((a) => a.addEventListener('click', () => {
  const os = a.getAttribute('href').endsWith('.exe') ? 'win' : 'mac'
  document.querySelector(`.plat[data-os="${os}"] details`).open = true
  if (a.closest('.plat')) return
  setTimeout(() => lenis ? lenis.scrollTo('#telecharger', { duration: 1.2 }) : document.getElementById('telecharger').scrollIntoView({ behavior: 'smooth' }), 400)
}))

// ── smooth scroll, driven by GSAP's clock
let lenis = null
if (!reduce) {
  lenis = new Lenis({ lerp: 0.09, smoothWheel: true })
  lenis.on('scroll', ScrollTrigger.update)
  gsap.ticker.add((t) => lenis.raf(t * 1000))
  gsap.ticker.lagSmoothing(0)
  document.querySelectorAll('a[href^="#"]').forEach((a) => a.addEventListener('click', (e) => {
    const id = a.getAttribute('href'); if (id.length < 2) return
    e.preventDefault(); lenis.scrollTo(id === '#top' ? 0 : id, { duration: 1.4 })
  }))
}

// ── the notch nav (N1): opens into the real Wasla panel, like the island on your screen
const nav = document.getElementById('nav')
const panel = nav.querySelector('.notch-panel')
const bar = nav.querySelector('.notch-bar')
const hero = document.getElementById('hero')
const hint = document.getElementById('notch-hint')
const touch = matchMedia('(hover: none)').matches
if (touch) hint.textContent = '↑ Touche wasla'
let open = false
let w0 = 0
const openNotch = (o, user = false) => {
  if (o === open || (o && nav.classList.contains('is-mini'))) return
  open = o
  hero.classList.toggle('is-open', o)
  nav.classList.toggle('is-open', o)
  gsap.killTweensOf([nav, panel, bar])
  if (o) {
    if (user) hint.classList.add('gone')
    const w = Math.min(880, innerWidth * 0.94)
    const h = (w - 20) * (1120 / 1800) + 20
    w0 = nav.offsetWidth
    gsap.set(nav, { width: w0 })
    gsap.to(nav, { width: w, height: h, borderBottomLeftRadius: 34, borderBottomRightRadius: 34, duration: reduce ? 0 : 0.62, ease: 'back.out(1.25)' })
    gsap.to(bar, { opacity: 0, duration: 0.15 })
    gsap.to(panel, { opacity: 1, duration: reduce ? 0 : 0.3, delay: reduce ? 0 : 0.16 })
  } else {
    gsap.to(panel, { opacity: 0, duration: 0.15 })
    gsap.to(nav, { width: w0, height: 56, borderBottomLeftRadius: 24, borderBottomRightRadius: 24, duration: reduce ? 0 : 0.45, ease: 'power3.inOut', onComplete: () => gsap.set(nav, { clearProps: 'width,height,borderBottomLeftRadius,borderBottomRightRadius' }) })
    gsap.to(bar, { opacity: 1, duration: 0.2, delay: reduce ? 0 : 0.3 })
  }
}
const brand = document.getElementById('notch-brand')
if (touch) {
  brand.addEventListener('click', (e) => { if (!nav.classList.contains('is-mini')) { e.preventDefault(); e.stopImmediatePropagation(); openNotch(!open, true) } }, true)
  document.addEventListener('click', (e) => { if (open && !nav.contains(e.target)) openNotch(false) })
} else {
  brand.addEventListener('mouseenter', () => openNotch(true, true))
  nav.addEventListener('mouseleave', () => openNotch(false))
}

// ── after the hero the notch shrinks to the app's pill: mark, the time, Télécharger
const clock = document.getElementById('clock')
const tick = () => { clock.textContent = new Date().toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' }) }
tick(); setInterval(tick, 15000)
ScrollTrigger.create({ trigger: hero, start: 'bottom 80px', onEnter: () => { openNotch(false); nav.classList.add('is-mini') }, onLeaveBack: () => nav.classList.remove('is-mini') })

// ── hero: the night settles, the notch drops, the title rises; then the notch opens once to show what it does
if (!reduce) {
  gsap.timeline({ defaults: { ease: 'expo.out' } })
    .from('.hero-bg', { scale: 1.08, duration: 2.4 }, 0)
    .from(nav, { yPercent: -110, duration: 1 }, 0.2)
    .from('.title .ln > span', { yPercent: 112, duration: 1.3, stagger: 0.09 }, 0.3)
    .from('.hero .eyebrow, .hero .row', { y: 18, opacity: 0, duration: 1.1, stagger: 0.08 }, 0.5)
    .from(hint, { opacity: 0, y: -8, duration: 0.8 }, 1.2)
  gsap.delayedCall(2.4, () => { if (scrollY < 40 && !open) { openNotch(true); gsap.delayedCall(2.8, () => { if (!nav.matches(':hover')) openNotch(false) }) } })
  gsap.to('.hero-bg', { yPercent: 6, ease: 'none', scrollTrigger: { trigger: hero, start: 'top top', end: 'bottom top', scrub: true } })
}

// ── statement: words light up as you read
const big = document.querySelector('.big')
const words = (el) => el.childNodes.forEach((n) => {
  if (n.nodeType === 3) {
    const frag = document.createDocumentFragment()
    n.textContent.split(/(\s+)/).forEach((w) => { if (!w) return; if (/^\s+$/.test(w)) frag.append(w); else { const s = document.createElement('span'); s.className = 'w'; s.textContent = w; frag.append(s) } })
    n.replaceWith(frag)
  } else if (n.nodeType === 1) words(n)
})
words(big); big.classList.remove('rv')
gsap.fromTo('.big .w', { opacity: 0.12 }, { opacity: 1, stagger: 0.05, ease: 'none', scrollTrigger: { trigger: '.statement', start: 'top 75%', end: 'bottom 55%', scrub: true } })

// ── sticky features: the screen follows the text you read
const feats = [...document.querySelectorAll('.feat')]
const setFeat = (i) => {
  feats.forEach((f, k) => f.classList.toggle('on', k === i))
  document.querySelectorAll('.screen .sky').forEach((e, k) => e.classList.toggle('on', k === i))
  document.querySelectorAll('.screen .ui').forEach((e, k) => e.classList.toggle('on', k === i))
  document.querySelectorAll('.progress i').forEach((e, k) => e.classList.toggle('on', k === i))
}
setFeat(0)
feats.forEach((f, i) => ScrollTrigger.create({ trigger: f, start: 'top 55%', end: 'bottom 55%', onToggle: (s) => s.isActive && setFeat(i) }))

// ── reveals
if (reduce) gsap.set('.rv', { opacity: 1, y: 0 })
else ScrollTrigger.batch('.rv', { start: 'top 88%', once: true, onEnter: (b) => gsap.to(b, { opacity: 1, y: 0, duration: 1.1, ease: 'expo.out', stagger: 0.08 }) })

// ── the Mac video plays only on screen
const mv = document.querySelector('.mac-screen video')
ScrollTrigger.create({ trigger: '.mac-frame', start: 'top 85%', end: 'bottom 15%', onToggle: (s) => (s.isActive ? mv.play().catch(() => {}) : mv.pause()) })
gsap.from('.mac-screen', { y: 80, scale: 0.94, ease: 'none', scrollTrigger: { trigger: '.mac-frame', start: 'top bottom', end: 'center center', scrub: true } })

// ── download: the lighthouse sky drifts
gsap.fromTo('.dl-frame .sky', { yPercent: -6, scale: 1.1 }, { yPercent: 0, scale: 1, ease: 'none', scrollTrigger: { trigger: '.dl-frame', start: 'top bottom', end: 'bottom bottom', scrub: true } })
gsap.from('.word', { yPercent: 40, ease: 'none', scrollTrigger: { trigger: '.foot', start: 'top bottom', end: 'bottom bottom', scrub: true } })

addEventListener('load', () => ScrollTrigger.refresh())
