// Read the laid-out HTML deck in headless Chrome and write what build.js needs:
//   build/layout.json  text blocks, rectangles, tables, figures and charts of every slide, in px (1280 x 720)
//   build/fig-*.png    each drawing that stays a picture, at 3x, transparent background
//   build/notes.json   speaker notes per slide, from notes.html
// Usage: node extract.mjs   (CHROME= to pick the browser)
import { spawn } from 'node:child_process';
import { writeFileSync, mkdirSync, mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const out = join(here, 'build'); rmSync(out, { recursive: true, force: true }); mkdirSync(out);
const CHROME = process.env.CHROME || '/usr/bin/google-chrome-stable';
const prof = mkdtempSync(join(tmpdir(), 'deck-chrome-'));
const port = 9300 + Math.floor(Math.random() * 500);
const ch = spawn(CHROME, ['--headless=new', '--disable-gpu', '--hide-scrollbars', `--remote-debugging-port=${port}`, `--user-data-dir=${prof}`, 'about:blank'], { stdio: 'ignore' });
const sleep = ms => new Promise(r => setTimeout(r, ms));
let tgt;
for (let i = 0; i < 100 && !tgt; i++) { await sleep(150); try { tgt = (await (await fetch(`http://127.0.0.1:${port}/json`)).json()).find(t => t.type === 'page'); } catch { /* not up yet */ } }
const ws = new WebSocket(tgt.webSocketDebuggerUrl); await new Promise(r => { ws.onopen = r; });
let id = 0; const pend = {};
ws.onmessage = m => { const d = JSON.parse(m.data); if (pend[d.id]) { pend[d.id](d); delete pend[d.id]; } };
const cmd = (method, params = {}) => new Promise((res, rej) => { pend[++id] = d => d.error ? rej(new Error(method + ': ' + d.error.message)) : res(d.result); ws.send(JSON.stringify({ id, method, params })); });
const evaluate = async expr => { const r = await cmd('Runtime.evaluate', { expression: expr, returnByValue: true, awaitPromise: true }); if (r.exceptionDetails) throw new Error(JSON.stringify(r.exceptionDetails)); return r.result.value; };
const load = async url => { await cmd('Page.navigate', { url }); for (let i = 0; i < 100; i++) { await sleep(100); if (await evaluate('document.readyState') === 'complete') break; } await evaluate('document.fonts.ready.then(() => 1)'); };

await cmd('Page.enable'); await cmd('Runtime.enable');
await cmd('Emulation.setDeviceMetricsOverride', { width: 1400, height: 900, deviceScaleFactor: 3, mobile: false });
await load(pathToFileURL(join(here, '..', 'slides.html')).href + '?still');

// Runs in the page: one entry per slide.
const layout = await evaluate(`(() => {
  const NATIVE = ['ratios', 'sources', 'headers', 'csum'];   // drawn again as PowerPoint charts by build.js
  const hex = c => { const m = c.match(/\\d+(\\.\\d+)?/g); if (!m || (m.length > 3 && +m[3] === 0)) return null; return m.slice(0, 3).map(v => (+v).toString(16).padStart(2, '0')).join('').toUpperCase(); };
  const fam = f => { const a = f.split(',')[0].replace(/["']/g, '').trim().toLowerCase(); return /mono|consolas|menlo/.test(a) ? 'mono' : /georgia|times|^serif$/.test(a) ? 'serif' : 'sans'; };
  const inSvg = e => !!e.closest('svg');
  return [...document.querySelectorAll('.slide')].map((slide, si) => {
    const S = slide.getBoundingClientRect();
    const rel = r => ({ x: r.left - S.left, y: r.top - S.top, w: r.width, h: r.height });
    const figs = [], items = [];
    // Figures: containers of an svg (or the byte grids), skipped by the text walk.
    slide.querySelectorAll('[data-page], div[id]').forEach(d => {
      if (!d.querySelector(':scope > svg')) return;
      let u = d.querySelector(':scope > svg').getBoundingClientRect(), L = u.left, T = u.top, R = u.right, B = u.bottom;
      d.querySelectorAll('svg *').forEach(c => { const r = c.getBoundingClientRect(); if (r.width || r.height) { L = Math.min(L, r.left); T = Math.min(T, r.top); R = Math.max(R, r.right); B = Math.max(B, r.bottom); } });
      const box = rel({ left: L - 2, top: T - 2, width: R - L + 4, height: B - T + 4 });
      const nat = NATIVE.includes(d.id);
      figs.push(d); d.dataset.fig = (d.id || 'page') + '-' + (si + 1);
      items.push(nat ? { type: 'chart', id: d.id, ...rel(d.querySelector('svg').getBoundingClientRect()) } : { type: 'figure', id: (d.id || 'page') + '-' + (si + 1), ...box, abs: { x: L - 2 + scrollX, y: T - 2 + scrollY, w: R - L + 4, h: B - T + 4 } });
    });
    const skip = e => figs.some(f => f.contains(e)) || inSvg(e);
    // Coloured boxes without text: legend squares, ...
    slide.querySelectorAll('*').forEach(e => {
      if (skip(e) || e === slide || e.closest('table')) return;
      const cs = getComputedStyle(e), bg = hex(cs.backgroundColor);
      if (bg && !e.textContent.trim()) items.push({ type: 'rect', fill: bg, ...rel(e.getBoundingClientRect()) });
    });
    const isInline = e => ['inline', 'inline-block'].includes(getComputedStyle(e).display) || e.tagName === 'BR';
    // Runs of one block.
    const runsOf = root => {
      const runs = []; let lastTop = null;
      const walk = n => {
        if (n.nodeType === 3) {
          const cs = getComputedStyle(n.parentElement);
          const st = { bold: +cs.fontWeight >= 600, italic: cs.fontStyle === 'italic', color: hex(cs.color), size: parseFloat(cs.fontSize), font: fam(cs.fontFamily) };
          // keep the browser's line breaks: a word lower than the previous one starts a new line
          const rg = document.createRange();
          for (const m of n.textContent.matchAll(/\\S+|\\s+/g)) {
            if (!m[0].trim()) { runs.push({ text: m[0].includes('\\u00a0') ? '\\u00a0' : ' ', ...st }); continue; }
            rg.setStart(n, m.index); rg.setEnd(n, m.index + m[0].length);
            const r = rg.getClientRects()[0];
            if (r && lastTop != null && r.top > lastTop) runs.push({ br: true });   // starts below the middle of the previous word
            if (r) lastTop = r.top + r.height * 0.6;
            runs.push({ text: m[0], ...st });
          }
        } else if (n.nodeType === 1) {
          if (n.tagName === 'BR') { runs.push({ br: true }); lastTop = null; return; }
          if (getComputedStyle(n).display === 'none') return;
          if (n !== root && !isInline(n)) return;
          n.childNodes.forEach(walk);
          if (n !== root && n.textContent.trim() && parseFloat(getComputedStyle(n).marginRight) > 6) runs.push({ text: '\u00a0\u00a0', ...(runs.filter(r => !r.br).pop() || {}), text: '\u00a0\u00a0' });
        }
      };
      root.childNodes.forEach(walk);
      // trim the ends of each line
      const lines = [[]]; runs.forEach(r => r.br ? lines.push([]) : lines[lines.length - 1].push(r));
      lines.forEach(l => { if (l.length) { l[0].text = l[0].text.replace(/^ +/, ''); l[l.length - 1].text = l[l.length - 1].text.replace(/ +$/, ''); } });
      return lines.map(l => l.filter(r => r.text));
    };
    const textBox = el => {
      const rg = document.createRange(); let L = 1e9, T = 1e9, R = -1e9, B = -1e9;
      const tw = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
      while (tw.nextNode()) { if (!tw.currentNode.textContent.trim()) continue; let p = tw.currentNode.parentElement; while (p !== el && isInline(p)) p = p.parentElement; if (p !== el) continue; rg.selectNodeContents(tw.currentNode); for (const r of rg.getClientRects()) { L = Math.min(L, r.left); T = Math.min(T, r.top); R = Math.max(R, r.right); B = Math.max(B, r.bottom); } }
      return rel({ left: L, top: T, width: R - L, height: B - T });
    };
    // Text blocks: a block whose children are all inline, with text.
    slide.querySelectorAll('*').forEach(e => {
      if (skip(e) || e.closest('table') || isInline(e) || !e.textContent.trim()) return;
      if (![...e.childNodes].some(n => n.nodeType === 3 ? n.textContent.trim() : isInline(n) && n.textContent.trim())) return;
      const cs = getComputedStyle(e);
      const box = textBox(e);
      items.push({ type: 'text', ...box, align: cs.textAlign === 'right' ? 'right' : cs.textAlign === 'center' ? 'center' : 'left', lh: parseFloat(cs.lineHeight) || parseFloat(cs.fontSize) * 1.2, title: e.tagName === 'H2' || e.tagName === 'H1', lines: runsOf(e) });
    });
    // Tables
    slide.querySelectorAll('table').forEach(t => {
      const rows = [...t.rows].map(r => [...r.cells].map(c => ({ ...rel(c.getBoundingClientRect()), head: c.tagName === 'TH', lines: runsOf(c) })));
      items.push({ type: 'table', ...rel(t.getBoundingClientRect()), rows });
    });
    return { n: si + 1, backup: slide.classList.contains('backup'), items };
  });
})()`);

// Pictures: only the figure visible, transparent background.
await cmd('Emulation.setDefaultBackgroundColorOverride', { color: { r: 0, g: 0, b: 0, a: 0 } });
await evaluate(`(() => { const s = document.createElement('style'); s.textContent = 'html,body,.slide{background:transparent !important}'; document.head.appendChild(s); })()`);
for (const sl of layout) {
  for (const it of sl.items.filter(i => i.type === 'figure')) {
    await evaluate(`document.body.style.visibility = 'hidden'; document.querySelectorAll('[data-fig]').forEach(f => { f.style.visibility = f.dataset.fig === '${it.id}' ? 'visible' : 'hidden'; }); 1`);
    if (!it.abs || !(it.abs.w > 0)) { console.error('bad clip', it); continue; }
    const r = await cmd('Page.captureScreenshot', { format: 'png', captureBeyondViewport: true, clip: { x: it.abs.x, y: it.abs.y, width: it.abs.w, height: it.abs.h, scale: 1 } });
    writeFileSync(join(out, `fig-${it.id}.png`), Buffer.from(r.data, 'base64'));
    it.file = `fig-${it.id}.png`; delete it.abs;
  }
}
writeFileSync(join(out, 'layout.json'), JSON.stringify(layout, null, 1));

// Speaker notes: text of each "Slide N" page of notes.html.
await cmd('Emulation.setDeviceMetricsOverride', { width: 900, height: 900, deviceScaleFactor: 1, mobile: false });
await load(pathToFileURL(join(here, '..', 'notes.html')).href);
const notes = await evaluate(`(() => {
  const o = {};
  document.querySelectorAll('h2').forEach(h => {
    const m = h.textContent.match(/^Slide (\\d+)/); if (!m) return;
    const page = h.closest('.page') || h.parentElement;
    o[m[1]] = page.innerText.replace(/\\n{3,}/g, '\\n\\n').trim();
  });
  // Q&A per person, for the backup slides
  document.querySelectorAll('h2').forEach(h => {
    const m = h.textContent.match(/^(Amine|Haythem|Nils)/); if (!m) return;
    let t = h.innerText + '\\n', e = h.nextElementSibling;
    while (e && e.tagName !== 'H2') { t += e.innerText + '\\n'; e = e.nextElementSibling; }
    o['qa-' + m[1]] = t.trim();
  });
  return o;
})()`);
writeFileSync(join(out, 'notes.json'), JSON.stringify(notes, null, 1));
ws.close(); ch.kill(); rmSync(prof, { recursive: true, force: true });
console.log('slides', layout.length, 'figures', layout.flatMap(s => s.items).filter(i => i.type === 'figure').length, 'notes', Object.keys(notes).length);
