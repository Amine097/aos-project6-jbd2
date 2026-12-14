// Build ../slides.pptx from the HTML deck.
//   node extract.mjs && node build.js
// Text, tables and bar charts are native PowerPoint objects; the drawings (byte grids, diagrams,
// distributions) are pictures rendered by extract.mjs at 3x. Entrance animations start on their own.
const fs = require('fs'), path = require('path'), vm = require('vm');
const pptxgen = require('pptxgenjs');
const JSZip = require('jszip');

const B = path.join(__dirname, 'build');
const layout = JSON.parse(fs.readFileSync(path.join(B, 'layout.json'), 'utf8'));
const notes = JSON.parse(fs.readFileSync(path.join(B, 'notes.json'), 'utf8'));
const ctx = {}; vm.createContext(ctx);
vm.runInContext(fs.readFileSync(path.join(__dirname, '..', 'data.js'), 'utf8') + '\nthis.DATA = DATA;', ctx);
const DATA = ctx.DATA;
const OUT = path.join(__dirname, '..', 'slides.pptx');

const COL = { ink: '16202E', soft: '556070', blue: '2F62A8', mid: '7FA3D3', light: 'B9CCE6', red: 'D8371F', paper: 'F7F8F9', hair: 'D5DBE3' };
const FONT = { serif: 'Georgia', sans: 'Arial', mono: 'Consolas' };
const IN = px => +(px / 96).toFixed(4);           // the HTML slide is 1280 x 720 px = 13.333 x 7.5 in
const PT = px => +(px * 0.75).toFixed(1);

const pres = new pptxgen();
pres.layout = 'LAYOUT_WIDE';
pres.title = 'The journal reprints the whole page to fix one word';
pres.author = 'Amine, Haythem, Nils';
pres.subject = 'CS-477 Project 6: ext4 journal write overhead';
pres.theme = { headFontFace: FONT.serif, bodyFontFace: FONT.sans };
pres.defineSlideMaster({
  title: 'CONTENT', background: { color: COL.paper },
  objects: [{ placeholder: { options: { name: 'title', type: 'title', x: IN(64), y: IN(48), w: IN(1152), h: IN(60), fontFace: FONT.serif, fontSize: 31.5, bold: true, color: COL.ink, margin: 0, valign: 'top' }, text: '' } }]
});
pres.defineSlideMaster({ title: 'PLAIN', background: { color: COL.paper }, objects: [] });

// Runs of one text block -> pptxgenjs text array; one paragraph per rendered line.
const toRuns = lines => {
  const out = [];
  lines.forEach((line, li) => {
    const merged = [];
    line.forEach(r => { const p = merged[merged.length - 1]; if (p && p.bold === r.bold && p.color === r.color && p.size === r.size && p.font === r.font && p.italic === r.italic) p.text += r.text; else merged.push({ ...r }); });
    if (!merged.length) merged.push({ text: ' ', size: 16, font: 'sans', color: COL.ink });
    merged.forEach((r, k) => out.push({ text: r.text, options: { bold: r.bold, italic: r.italic, color: r.color || COL.ink, fontSize: PT(r.size), fontFace: FONT[r.font], breakLine: k === merged.length - 1 && li < lines.length - 1 } }));
  });
  return out;
};
const maxSize = lines => Math.max(...lines.flat().map(r => r.size || 16));

let shapeNames = [];  // per slide, in drawing order: [name, kind]
const named = (kind, n) => { const name = `${kind}-${shapeNames.length + 1}`; shapeNames.push([name, kind, n]); return name; };

function addText(s, it, isTitle) {
  if (!it.lines.flat().length) return;
  const single = it.lines.length === 1;
  it.lines = it.lines.filter((l, i) => l.length || i === it.lines.length - 1);
  const slack = it.w * 0.08 + 6;                     // PowerPoint fonts may run a little wider
  let x = it.x, w = it.w + slack;
  if (it.align === 'right') x -= slack; else if (it.align === 'center') x -= slack / 2;
  const opts = { x: IN(x), y: IN(it.y), w: IN(w), h: IN(Math.max(it.h, it.lh)), margin: 0, valign: 'top', align: it.align, wrap: false, isTextBox: true,
    lineSpacing: PT(it.lh), fit: 'none', objectName: named(it.y > 690 ? 'foot' : 'text') };
  if (isTitle) { delete opts.x; delete opts.y; delete opts.w; delete opts.h; delete opts.isTextBox; opts.placeholder = 'title'; }
  s.addText(toRuns(it.lines), opts);
}

function addTable(s, it) {
  const rows = it.rows.map(r => r.map(c => ({ text: toRuns(c.lines), options: { valign: 'top', fill: { color: COL.paper }, margin: [IN(13) * 72, IN(18) * 72, IN(13) * 72, 0],
    border: [{ type: 'none' }, { type: 'none' }, { type: 'solid', pt: 0.75, color: COL.hair }, { type: 'none' }] } })));
  const colW = it.rows[0].map(c => IN(c.w));
  s.addTable(rows, { x: IN(it.x), y: IN(it.y), w: IN(it.w), colW, rowH: it.rows.map(r => IN(r[0].h)), objectName: named('table') });
}

// Bar charts drawn natively. Region = where the HTML drew them.
const W = DATA.workloads.filter(w => w.totals);
const lbl = { catAxisLabelColor: COL.ink, catAxisLabelFontFace: FONT.sans, catAxisLabelFontSize: 15, catAxisLineShow: true, catAxisLineColor: COL.soft,
  valAxisHidden: true, valGridLine: { style: 'none' }, catGridLine: { style: 'none' }, showLegend: false, barDir: 'bar', catAxisOrientation: 'maxMin',
  dataLabelFontFace: FONT.sans, dataLabelFontBold: true, dataLabelColor: COL.ink, plotArea: { fill: { color: COL.paper } } };
function addChart(s, it) {
  const box = { x: IN(it.x), y: IN(it.y), w: IN(it.w), h: IN(it.h) };
  if (it.id === 'ratios') {
    s.addChart(pres.ChartType.bar, [{ name: 'logged / needed', labels: W.map(w => w.label), values: W.map(w => +(w.totals.logged_bytes / w.totals.needed_bytes).toFixed(1)) }],
      { ...box, ...lbl, chartColors: [COL.blue], barGapWidthPct: 160, showValue: true, dataLabelPosition: 'outEnd', dataLabelFontSize: 18, dataLabelFormatCode: '0"×"', catAxisLabelFontSize: 15, objectName: named('chart') });
  } else if (it.id === 'headers') {
    const a = W.map(w => +(w.totals.logged_bytes / w.totals.needed_bytes).toFixed(1));
    const b = W.map(w => { const t = w.totals; return +(t.logged_bytes / (t.needed_bytes + 4 * (t.known_runs + t.new_runs))).toFixed(1); });
    s.addChart(pres.ChartType.bar, [{ name: 'our lower bound', labels: W.map(w => w.label), values: a }, { name: 'plus 4 bytes per run', labels: W.map(w => w.label), values: b }],
      { ...box, ...lbl, chartColors: [COL.blue, COL.mid], barGapWidthPct: 60, barOverlapPct: -5, showValue: true, dataLabelPosition: 'outEnd', dataLabelFontSize: 13, dataLabelFormatCode: '[>=10]0"×";0.0"×"', catAxisLabelFontSize: 14, objectName: named('chart') });
  } else if (it.id === 'csum') {
    // two bars only: plain shapes, as in the HTML (x in px inside the 1152 x 150 drawing)
    const c = DATA.checksums, w = 700, ox = it.x, oy = it.y;
    s.addShape(pres.ShapeType.line, { x: IN(ox + 250), y: IN(oy), w: 0, h: IN(140), line: { color: COL.soft, width: 1 }, objectName: named('rect') });
    [['with ext4 checksums', c.needed_on], ['without', c.needed_off]].forEach(([t, v], i) => {
      const l = v / c.needed_on * w, y = oy + 12 + i * 70;
      s.addText(t, { x: IN(ox), y: IN(y - 4), w: IN(230), h: IN(32), align: 'right', valign: 'middle', fontFace: FONT.sans, fontSize: 15, color: COL.ink, margin: 0, isTextBox: true, objectName: named('text') });
      s.addShape(pres.ShapeType.rect, { x: IN(ox + 250), y: IN(y), w: IN(l), h: IN(24), fill: { color: COL.red }, line: { type: 'none' }, objectName: named('chart-bar') });
      s.addText(Math.round(v / 1000) + ' KB needed', { x: IN(ox + 250 + l + 14), y: IN(y - 4), w: IN(200), h: IN(32), valign: 'middle', bold: true, fontFace: FONT.sans, fontSize: 15.8, color: COL.ink, margin: 0, isTextBox: true, objectName: named('text') });
    });
  } else if (it.id === 'sources') {
    const parts = W.map(w => { const t = w.totals, K = 4096, p = [t.needed_bytes, t.meta_blocks * K - t.needed_bytes, (t.desc_blocks + t.revoke_blocks) * K, t.commit_blocks * K], S = p.reduce((x, y) => x + y, 0); return p.map(v => v / S); });
    const names = ['needed', 'unchanged part of metadata blocks', 'descriptor and revoke blocks', 'commit blocks'];
    s.addChart(pres.ChartType.bar, names.map((n, k) => ({ name: n, labels: W.map(w => w.label), values: parts.map(p => +p[k].toFixed(4)) })),
      { ...box, ...lbl, barGrouping: 'percentStacked', chartColors: [COL.red, COL.blue, COL.mid, COL.light], barGapWidthPct: 90, showValue: true, dataLabelPosition: 'ctr', dataLabelFontSize: 14, dataLabelFormatCode: '0%', catAxisLabelFontSize: 15, objectName: named('chart-sources') });
  }
}

const label = n => n <= 14 ? String(n) : 'B' + (n - 14);
layout.forEach(sl => {
  const titleIt = sl.items.find(i => i.type === 'text' && i.title);
  const useMaster = titleIt && titleIt.y < 80 && titleIt.lines.length <= 2 && Math.abs(titleIt.x - 64) < 200;
  if (sl.n === 1) pres.addSection({ title: 'Talk' });
  if (sl.n === 15) pres.addSection({ title: 'Backup' });
  const s = pres.addSlide({ masterName: useMaster ? 'CONTENT' : 'PLAIN', sectionTitle: sl.n <= 14 ? 'Talk' : 'Backup' });
  shapeNames = [];
  if (sl.backup) {
    const w = titleIt.x - 16 - 64;
    s.addText('Backup', { x: IN(64), y: IN(54), w: IN(w), h: IN(28), fill: { color: COL.soft }, color: 'FFFFFF', bold: true, fontFace: FONT.sans, fontSize: 12.8, align: 'center', valign: 'middle', margin: 0, isTextBox: true, objectName: named('badge') });
  }
  // Order: title, then top to bottom, footer last.
  const items = [...sl.items].sort((a, b) => (b.title ? 1 : 0) - (a.title ? 1 : 0) || a.y - b.y || a.x - b.x);
  items.forEach(it => {
    if (it.type === 'text') {
      if (useMaster && it === titleIt) {
        if (sl.backup) { s.addText(toRuns(titleIt.lines), { x: IN(titleIt.x), y: IN(titleIt.y), w: IN(1216 - titleIt.x), h: IN(titleIt.h), margin: 0, valign: 'top', fit: 'none', wrap: false, isTextBox: true, objectName: named('title') }); }
        else addText(s, it, true);
      } else addText(s, it, false);
    } else if (it.type === 'rect') s.addShape(pres.ShapeType.rect, { x: IN(it.x), y: IN(it.y), w: IN(it.w), h: IN(it.h), fill: { color: it.fill }, line: { type: 'none' }, objectName: named('rect') });
    else if (it.type === 'figure') s.addImage({ path: path.join(B, it.file), x: IN(it.x), y: IN(it.y), w: IN(it.w), h: IN(it.h), altText: `Figure of slide ${label(sl.n)}`, objectName: named('figure') });
    else if (it.type === 'table') addTable(s, it);
    else if (it.type === 'chart') addChart(s, it);
  });
  const n = sl.n <= 14 ? notes[String(sl.n)] : notes['qa-' + ((sl.n === 18) ? 'Haythem' : 'Amine')];
  if (n) s.addNotes(n);
  sl.shapes = shapeNames;
});

// ---------- post-processing: animations, chart label tweaks ----------
function timing(entries) {
  // entries: [{ spid, kind }] ; all start on their own, one after another, quickly.
  let id = 3; const nid = () => ++id;
  const eff = (e, i) => {
    const wipe = e.kind.startsWith('chart'), delay = i === 0 ? 0 : Math.min(150 + i * 120, 1800);
    const preset = wipe ? 'presetID="22" presetClass="entr" presetSubtype="8"' : 'presetID="10" presetClass="entr" presetSubtype="0"';
    const filter = wipe ? 'wipe(left)' : 'fade';
    const dur = wipe ? 900 : 500;
    return `<p:par><p:cTn id="${nid()}" ${preset} fill="hold" grpId="0" nodeType="withEffect"><p:stCondLst><p:cond delay="${delay}"/></p:stCondLst><p:childTnLst>` +
      `<p:set><p:cBhvr><p:cTn id="${nid()}" dur="1" fill="hold"><p:stCondLst><p:cond delay="0"/></p:stCondLst></p:cTn><p:tgtEl><p:spTgt spid="${e.spid}"/></p:tgtEl><p:attrNameLst><p:attrName>style.visibility</p:attrName></p:attrNameLst></p:cBhvr><p:to><p:strVal val="visible"/></p:to></p:set>` +
      `<p:animEffect transition="in" filter="${filter}"><p:cBhvr><p:cTn id="${nid()}" dur="${dur}"/><p:tgtEl><p:spTgt spid="${e.spid}"/></p:tgtEl></p:cBhvr></p:animEffect></p:childTnLst></p:cTn></p:par>`;
  };
  const body = entries.map(eff).join('');
  const bld = entries.map(e => (e.kind === 'chart' || e.kind === 'chart-sources') ? `<p:bldGraphic spid="${e.spid}" grpId="0"><p:bldAsOne/></p:bldGraphic>` : e.kind === 'figure' ? '' : `<p:bldP spid="${e.spid}" grpId="0"${e.kind === 'rect' || e.kind === 'badge' || e.kind === 'chart-bar' ? ' animBg="1"' : ''}/>`).join('');
  return `<p:timing><p:tnLst><p:par><p:cTn id="1" dur="indefinite" restart="never" nodeType="tmRoot"><p:childTnLst>` +
    `<p:seq concurrent="1" nextAc="seek"><p:cTn id="2" dur="indefinite" nodeType="mainSeq"><p:childTnLst>` +
    `<p:par><p:cTn id="3" fill="hold"><p:stCondLst><p:cond delay="indefinite"/><p:cond evt="onBegin" delay="0"><p:tn val="2"/></p:cond></p:stCondLst><p:childTnLst>` +
    `<p:par><p:cTn id="${nid()}" fill="hold"><p:stCondLst><p:cond delay="0"/></p:stCondLst><p:childTnLst>${body}</p:childTnLst></p:cTn></p:par>` +
    `</p:childTnLst></p:cTn></p:par></p:childTnLst></p:cTn><p:prevCondLst><p:cond evt="onPrev" delay="0"><p:tgtEl><p:sldTgt/></p:tgtEl></p:cond></p:prevCondLst>` +
    `<p:nextCondLst><p:cond evt="onNext" delay="0"><p:tgtEl><p:sldTgt/></p:tgtEl></p:cond></p:nextCondLst></p:seq></p:childTnLst></p:cTn></p:par></p:tnLst>` +
    (bld ? `<p:bldLst>${bld}</p:bldLst>` : '') + `</p:timing>`;
}

(async () => {
  await pres.writeFile({ fileName: OUT });
  const zip = await JSZip.loadAsync(fs.readFileSync(OUT));
  for (const sl of layout) {
    const f = `ppt/slides/slide${sl.n}.xml`;
    let x = await zip.file(f).async('string');
    // map object names -> shape ids
    const ids = {};
    for (const m of x.matchAll(/<p:cNvPr id="(\d+)" name="([^"]+)"/g)) ids[m[2]] = m[1];
    const entries = sl.shapes.filter(([, kind]) => kind !== 'foot').map(([name, kind]) => ({ spid: ids[name], kind })).filter(e => e.spid);
    if (entries.length && !x.includes('<p:timing>')) {
      x = x.includes('<p:extLst>') && x.lastIndexOf('<p:extLst>') > x.lastIndexOf('</p:cSld>') ? x.replace(/(<p:extLst>(?![\s\S]*<p:extLst>))/, timing(entries) + '$1') : x.replace('</p:sld>', timing(entries) + '</p:sld>');
    }
    zip.file(f, x);
  }
  // Slide 13 chart: hide labels on thin segments, white labels on the dark blue series.
  const W2 = DATA.workloads.filter(w => w.totals);
  const parts = W2.map(w => { const t = w.totals, K = 4096, p = [t.needed_bytes, t.meta_blocks * K - t.needed_bytes, (t.desc_blocks + t.revoke_blocks) * K, t.commit_blocks * K], S = p.reduce((a, b) => a + b, 0); return p.map(v => v / S); });
  for (const f of Object.keys(zip.files).filter(f => /ppt\/charts\/chart\d+\.xml$/.test(f))) {
    let x = await zip.file(f).async('string');
    // pptxgenjs writes one-level categories as multiLvlStrRef: PowerPoint shows them, but other viewers
    // (phones, Google Slides, Keynote) fall back to 1, 2, 3... Write a plain strRef instead.
    x = x.replace(/<c:multiLvlStrRef>\s*(<c:f>[^<]*<\/c:f>)\s*<c:multiLvlStrCache>\s*(<c:ptCount val="\d+"\/>)\s*<c:lvl>([\s\S]*?)<\/c:lvl>\s*<\/c:multiLvlStrCache>\s*<\/c:multiLvlStrRef>/g,
      '<c:strRef>$1<c:strCache>$2$3</c:strCache></c:strRef>');
    zip.file(f, x);
    if (!x.includes('unchanged part of metadata blocks')) continue;
    let k = -1;
    x = x.replace(/<c:ser>[\s\S]*?<\/c:ser>/g, ser => {
      k++;
      const del = parts.map((p, i) => p[k] < 0.07 ? `<c:dLbl><c:idx val="${i}"/><c:delete val="1"/></c:dLbl>` : '').join('');
      ser = ser.replace(/<c:dLbls>/, '<c:dLbls>' + del);
      if (k === 1) ser = ser.replace(/(<c:dLbls>[\s\S]*?<a:solidFill><a:srgbClr val=")[0-9A-Fa-f]{6}/, '$1FFFFFF');
      return ser;
    });
    zip.file(f, x);
  }
  // re-pack without folder entries (cloud services choke on them)
  const z2 = new JSZip();
  for (const [name, f] of Object.entries(zip.files)) if (!f.dir) z2.file(name, await f.async('uint8array'), { createFolders: false });
  fs.writeFileSync(OUT, await z2.generateAsync({ type: 'nodebuffer', compression: 'DEFLATE' }));
  console.log('wrote', OUT);
})();
