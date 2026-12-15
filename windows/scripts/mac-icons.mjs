// Draws the Mac copies of the icon table (src/icons.ts) as black-on-clear PNGs.
// SwiftUI shows them as template images, so they take the text colour like on Windows.
// Run: node scripts/mac-icons.mjs  (after changing src/icons.ts)
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs'
import { execFileSync } from 'node:child_process'
import * as free from '@hugeicons/core-free-icons'

const src = readFileSync(new URL('../src/icons.ts', import.meta.url), 'utf8')
const table = [...src.matchAll(/'(d-[a-z-]+)': (\w+),/g)].map((m) => [m[1], m[2]])
const out = new URL('../../mac/Resources/Art/h/', import.meta.url).pathname
mkdirSync(out, { recursive: true })
const kebab = (k) => k.replace(/[A-Z]/g, (c) => '-' + c.toLowerCase())
const PX = 96 // 3× a 32-pt icon: sharp on Retina at every size the island uses

for (const [name, icon] of table) {
  const parts = free[icon].map(([tag, attrs]) => {
    const a = Object.entries(attrs).filter(([k]) => k !== 'key')
      .map(([k, v]) => `${kebab(k)}="${String(v).replace('currentColor', '#000')}"`).join(' ')
    return `<${tag} ${a}/>`
  }).join('')
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${PX}" height="${PX}" viewBox="0 0 24 24" fill="none">${parts}</svg>`
  const tmp = `${out}${name}.svg`
  writeFileSync(tmp, svg)
  execFileSync('magick', ['-background', 'none', '-density', '384', tmp, '-resize', `${PX}x${PX}`, `${out}${name}.png`])
  execFileSync('rm', [tmp])
}
console.log(`${table.length} icons → ${out}`)
