#!/usr/bin/env node
// Film a web page into one labeled grid of frames. No dependencies: drives Chrome over its debugging protocol.
import { spawn } from 'node:child_process'
import { existsSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { homedir, tmpdir } from 'node:os'
import { join, resolve } from 'node:path'
import { pathToFileURL } from 'node:url'
import { parseArgs } from 'node:util'

const HELP = `usage: film.mjs <page>... [options]

One page: film it playing. Several pages: one still of each (for ?t=... freeze links).
A page is a URL or a file path, with an optional ?query.

  --out FILE          grid image to write (default film.png)
  --size WxH          viewport (default 1280x800; under 768 wide emulates a phone)
  --every MS          time between frames (default 500)
  --for MS            how long to film (default 8000)
  --wait MS           settle time after load (default 400)
  --click SELECTOR    click once before filming; repeat for a sequence
  --click-when SEL    click whenever it is visible and enabled while filming
  --cols N            frames per row (default fits about 1600px)
  --chrome PATH       browser to use (default: finds one)

Exits 1 when the page threw an error, a click had no target, or the page scrolls sideways.`

let opts
try {
  opts = parseArgs({
    allowPositionals: true,
    options: {
      out: { type: 'string', default: 'film.png' },
      size: { type: 'string', default: '1280x800' },
      every: { type: 'string', default: '500' },
      for: { type: 'string', default: '8000' },
      wait: { type: 'string', default: '400' },
      click: { type: 'string', multiple: true, default: [] },
      'click-when': { type: 'string' },
      cols: { type: 'string' },
      chrome: { type: 'string' },
      help: { type: 'boolean', short: 'h' },
    },
  })
} catch (e) {
  usage(e.message)
}
function usage(message) {
  console.error(`${message}\n\n${HELP}`)
  process.exit(2)
}
const { values: o, positionals: pages } = opts
if (o.help) {
  console.log(HELP)
  process.exit(0)
}
if (!pages.length) usage('no page given')
if (!/^\d+x\d+$/.test(o.size)) usage(`--size must look like 1280x800, got ${o.size}`)
const number = (name, min) => {
  const n = Number(o[name])
  if (!Number.isFinite(n) || n < min) usage(`--${name} must be a number of at least ${min}, got ${o[name]}`)
  return n
}
const every = number('every', 1)
const length = number('for', 0)
const wait = number('wait', 0)
if (o.cols !== undefined) number('cols', 1)
const [width, height] = o.size.split('x').map(Number)

function toUrl(page) {
  if (/^(https?|file|data):/.test(page)) return page
  const [, path, query] = page.match(/^([^?#]*)(.*)$/s)
  if (!existsSync(path)) usage(`no such file: ${path}`)
  return pathToFileURL(resolve(path)).href + query
}

function findChrome() {
  if (o.chrome) return o.chrome
  const found = []
  for (const cache of [join(homedir(), 'Library/Caches/ms-playwright'), join(homedir(), '.cache/ms-playwright')]) {
    if (!existsSync(cache)) continue
    for (const build of readdirSync(cache).filter((d) => d.startsWith('chromium_headless_shell-')).sort().reverse())
      for (const dir of readdirSync(join(cache, build)))
        for (const name of ['chrome-headless-shell', 'headless_shell']) found.push(join(cache, build, dir, name))
  }
  found.push(
    '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
    '/Applications/Chromium.app/Contents/MacOS/Chromium',
    '/usr/bin/google-chrome', '/usr/bin/chromium', '/usr/bin/chromium-browser', '/opt/pw-browsers/chromium',
  )
  return found.find((p) => existsSync(p)) ?? usage('no Chrome found, pass --chrome PATH')
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms))
const urls = pages.map(toUrl)
const chromePath = findChrome()
const profile = mkdtempSync(join(tmpdir(), 'film-'))
const chrome = spawn(chromePath, [
  '--headless', '--no-sandbox', '--hide-scrollbars', '--no-first-run', '--remote-debugging-port=0',
  `--user-data-dir=${profile}`, 'about:blank',
], { stdio: 'ignore' })
let launchError
chrome.on('error', (e) => { launchError = e })
const exited = new Promise((r) => { chrome.on('exit', r); chrome.on('error', r) })

async function connect() {
  const portFile = join(profile, 'DevToolsActivePort')
  for (let i = 0; i < 150; i++) {
    if (launchError) throw launchError
    if (existsSync(portFile)) {
      const port = readFileSync(portFile, 'utf8').split('\n')[0]
      const targets = port && await fetch(`http://127.0.0.1:${port}/json`).then((r) => r.json()).catch(() => null)
      const page = targets?.find((t) => t.type === 'page')
      if (page) return page.webSocketDebuggerUrl
    }
    await sleep(100)
  }
  throw new Error(`browser did not start: ${chromePath}`)
}

const problems = []
const note = (p) => { if (!problems.includes(p)) problems.push(p) }

async function main() {
  const ws = new WebSocket(await connect())
  await new Promise((ok, no) => { ws.onopen = ok; ws.onerror = () => no(new Error('could not talk to the browser')) })
  let id = 0
  let onLoad = () => {}
  const waiting = new Map()
  ws.onmessage = ({ data }) => {
    const m = JSON.parse(data)
    if (m.id) {
      const { ok, no } = waiting.get(m.id)
      waiting.delete(m.id)
      m.error ? no(new Error(m.error.message)) : ok(m.result)
    } else if (m.method === 'Page.loadEventFired') onLoad()
    else if (m.method === 'Runtime.exceptionThrown') {
      const d = m.params.exceptionDetails
      note(`script error: ${(d.exception?.description ?? d.text).split('\n')[0]}`)
    }
  }
  const send = (method, params = {}) => new Promise((ok, no) => {
    waiting.set(++id, { ok, no })
    ws.send(JSON.stringify({ id, method, params }))
  })
  const evaluate = async (expression) => (await send('Runtime.evaluate', { expression, returnByValue: true })).result.value
  const open = async (url) => {
    const loaded = new Promise((r) => { onLoad = r })
    const { errorText } = await send('Page.navigate', { url })
    if (errorText) throw new Error(`${url}: ${errorText}`)
    await Promise.race([loaded, sleep(15000)])
    await sleep(wait)
  }
  const shot = async () => (await send('Page.captureScreenshot', { format: 'png' })).data

  // A real mouse click at the element's center, so a covered or disabled control is caught.
  const find = (selector) => evaluate(`(() => {
    const e = document.querySelector(${JSON.stringify(selector)})
    if (!e) return { why: 'not on the page' }
    let r = e.getBoundingClientRect()
    if (!r.width || !r.height || !e.checkVisibility({ opacityProperty: true, visibilityProperty: true })) return { why: 'not visible' }
    if (e.disabled) return { why: 'disabled' }
    if (r.top < 0 || r.left < 0 || r.bottom > innerHeight || r.right > innerWidth) { e.scrollIntoView({ block: 'center', behavior: 'instant' }); r = e.getBoundingClientRect() }
    const x = r.left + r.width / 2, y = r.top + r.height / 2, top = document.elementFromPoint(x, y)
    if (!top || !(e.contains(top) || top.contains(e))) return { covered: true, why: 'covered by ' + (top ? '<' + top.tagName.toLowerCase() + (top.id ? ' id=' + top.id : '') + '>' : 'nothing clickable') }
    return { x, y }
  })()`)
  const press = async ({ x, y }) => {
    for (const type of ['mousePressed', 'mouseReleased'])
      await send('Input.dispatchMouseEvent', { type, x, y, button: 'left', clickCount: 1 })
  }

  await send('Page.enable')
  await send('Runtime.enable')
  await send('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: 1, mobile: width < 768 })

  const frames = []
  const checkWidth = async () => {
    const wide = await evaluate('document.documentElement.scrollWidth - innerWidth')
    if (wide > 0) note(`page scrolls sideways by ${wide}px at ${width} wide`)
  }
  const clicks = async () => {
    for (const selector of o.click) {
      const at = await find(selector)
      if (at.why) note(`could not click ${selector}: ${at.why}`)
      else await press(at)
      await sleep(50)
    }
  }

  if (urls.length > 1) {
    for (const [i, url] of urls.entries()) {
      await open(url)
      await clicks()
      frames.push({ label: pages[i].split('/').pop(), data: await shot() })
      await checkWidth()
    }
  } else {
    await open(urls[0])
    frames.push({ label: 'before', data: await shot() })
    await clicks()
    const start = Date.now()
    let presses = 0
    for (let n = 0; n * every <= length; n++) {
      await sleep(Math.max(0, start + n * every - Date.now()))
      const t = Date.now() - start
      let label = `${(t / 1000).toFixed(2)}s`
      const data = await shot()
      if (o['click-when']) {
        const at = await find(o['click-when'])
        if (at.covered) note(`could not click ${o['click-when']}: ${at.why}`)
        if (!at.why) {
          await press(at)
          presses++
          label += ' then click'
        }
      }
      frames.push({ label, data })
    }
    if (o['click-when'] && !presses) note(`never clicked ${o['click-when']}: it was never ready`)
    const late = Date.now() - start - length
    if (late > every) console.log(`note: capture ran ${late} ms behind, so frames are further apart than asked (labels show real times)`)
    await checkWidth()
  }

  const thumb = Math.min(width, width > height ? 480 : 260)
  const cols = Math.min(frames.length, o.cols ? Math.floor(Number(o.cols)) : Math.floor(1600 / (thumb + 8)))
  const esc = (s) => s.replace(/[&<]/g, (c) => ({ '&': '&amp;', '<': '&lt;' })[c])
  const sheet = join(profile, 'sheet.html')
  writeFileSync(sheet, `<!doctype html><meta charset=utf-8><style>body{margin:8px;background:#222;color:#fff;font:14px monospace;display:grid;grid-template-columns:repeat(${cols},${thumb}px);gap:8px}figure{margin:0}img{width:100%;display:block}figcaption{padding:3px 0;overflow-wrap:anywhere}</style>`
    + frames.map((f) => `<figure><figcaption>${esc(f.label)}</figcaption><img src="data:image/png;base64,${f.data}"></figure>`).join(''))
  const sheetWidth = cols * (thumb + 8) + 8
  await send('Emulation.setDeviceMetricsOverride', { width: sheetWidth, height: 800, deviceScaleFactor: 1, mobile: false })
  await open(pathToFileURL(sheet).href)
  const sheetHeight = await evaluate('document.body.offsetHeight + 16')
  const grid = await send('Page.captureScreenshot', {
    format: 'png', captureBeyondViewport: true, clip: { x: 0, y: 0, width: sheetWidth, height: sheetHeight, scale: 1 },
  })
  writeFileSync(o.out, Buffer.from(grid.data, 'base64'))
  console.log(`${frames.length} frames at ${o.size} -> ${resolve(o.out)}`)
  ws.close()
}

// Chrome's helper processes can write to the profile for a moment after Chrome exits, so a delete
// can fail with ENOTEMPTY. Keep trying, and never let cleanup hide what the film found.
async function removeProfile() {
  for (let tries = 1; ; tries++) {
    try {
      return rmSync(profile, { recursive: true, force: true })
    } catch (e) {
      if (tries === 30) return console.log(`note: could not delete ${profile}: ${e.code}`)
      await sleep(100)
    }
  }
}

let failed = false
try {
  await main()
} catch (e) {
  failed = true
  console.error(`film.mjs: ${e.message}`)
} finally {
  chrome.kill()
  await Promise.race([exited, sleep(3000)])
  await removeProfile()
}
for (const p of problems) console.log(`PROBLEM ${p}`)
process.exit(failed || problems.length ? 1 : 0)
