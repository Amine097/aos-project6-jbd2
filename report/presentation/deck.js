// Drawings and charts. All numbers come from data.js.
(function () {
  const C = { blue: '#2f62a8', wash: '#dfe8f4', mid: '#7fa3d3', red: '#d8371f', ink: '#16202e', soft: '#556070', hair: '#d5dbe3', green: '#1e7f4f', paper: '#f7f8f9' };
  const $ = s => document.querySelector(s);
  const esc = s => String(s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
  const sum = a => a.reduce((x, y) => x + y, 0);
  const bytes = v => v < 1000 ? Math.round(v) + ' B' : v < 1e6 ? (v < 1e4 ? (v / 1e3).toFixed(1) : Math.round(v / 1e3)) + ' KB' : (v < 1e7 ? (v / 1e6).toFixed(1) : Math.round(v / 1e6)) + ' MB';
  const times = v => (v < 10 ? v.toFixed(1) : Math.round(v)) + '×';
  const T = (x, y, s, o = {}) => `<text x="${x}" y="${y}" font-size="${o.size || 19}" text-anchor="${o.a || 'start'}" ${o.w ? `font-weight="${o.w}"` : ''} class="${o.c || ''}" ${o.fill ? `style="fill:${o.fill}"` : ''}>${esc(s)}</text>`;
  const R = (x, y, w, h, f, tip, r = 0) => `<rect x="${x}" y="${y}" width="${Math.max(w, 0)}" height="${h}" fill="${f}" rx="${r}" ${tip ? `data-tip="${esc(tip)}"` : ''}/>`;
  const L = (x1, y1, x2, y2, c = C.hair, w = 1) => `<line x1="${x1}" y1="${y1}" x2="${x2}" y2="${y2}" stroke="${c}" stroke-width="${w}"/>`;
  const svg = (el, w, h, s) => { el.innerHTML = `<svg width="${w}" height="${h}" viewBox="0 0 ${w} ${h}">${s}</svg>`; };
  const pend = (x, y, w, h, who) => `<rect x="${x}" y="${y}" width="${w}" height="${h}" fill="#fff3dc" stroke="#a8620a" stroke-width="2" stroke-dasharray="7 5"/>` +
    `<text x="${x + w / 2}" y="${y + h / 2 + 6}" font-size="18" font-weight="700" text-anchor="middle" style="fill:#7a4500">DATA PENDING${who ? ' · ' + esc(who) : ''}</text>`;

  const W = Object.fromEntries(DATA.workloads.map(w => [w.id, w]));
  const f1 = W.fsync1.totals;

  // Text figures: <span data-v="name">
  const V = {
    logged_commit: (f1.logged_bytes / f1.transactions / 1024).toFixed(0) + ' KiB',
    needed_commit: Math.round(f1.needed_bytes / f1.transactions) + ' B',
    ratio1: times(f1.logged_bytes / f1.needed_bytes),
    per_block: Math.round(f1.known_changed_bytes / f1.known_blocks),
    min_ratio: times(Math.min(...DATA.commits.map(c => c.dist.min_ratio), DATA.commits_other ? DATA.commits_other.min_ratio : Infinity)),
    executed: DATA.xfstests.selected - DATA.xfstests.skipped,
    passed: DATA.xfstests.selected - DATA.xfstests.skipped - DATA.xfstests.failed,
    failed: DATA.xfstests.failed, skipped: DATA.xfstests.skipped
  };
  document.querySelectorAll('[data-v]').forEach(e => { e.textContent = V[e.dataset.v]; });

  // One 4 KiB page, one square per byte. red = number of changed bytes, in a few short runs.
  // The run positions are only an illustration (the slide says so); the count is measured.
  function page(el, px, onlyRed) {
    const n = V.per_block, c = px / 64, starts = [388, 1292, 1300, 2650, 3404];
    const hot = new Set(); let left = n;
    starts.forEach((s, i) => { const k = Math.ceil(left / (starts.length - i)); for (let j = 0; j < k; j++) hot.add(s + j); left -= k; });
    let d = '', h = '';
    for (let i = 0; i < 4096; i++) {
      const p = `M${((i % 64) * c).toFixed(2)} ${(Math.floor(i / 64) * c).toFixed(2)}h${(c - 1).toFixed(2)}v${(c - 1).toFixed(2)}h-${(c - 1).toFixed(2)}z`;
      if (hot.has(i)) h += p; else d += p;
    }
    svg(el, px, px, `<path d="${d}" fill="${onlyRed ? '#e9edf2' : '#b9cce6'}"/><path d="${h}" fill="${C.red}"/>`);
  }
  document.querySelectorAll('[data-page]').forEach(e => page(e, +e.dataset.page, e.hasAttribute('data-onlyred')));

  // 16 x 16 cells: small page icons. hot = list of cells.
  const mini = (x, y, s, hot = [], base = '#b9cce6') => {
    const c = s / 16, g = s > 70 ? 1.5 : 1; let d = '', h = '';
    for (let i = 0; i < 256; i++) {
      const p = `M${(x + (i % 16) * c).toFixed(1)} ${(y + Math.floor(i / 16) * c).toFixed(1)}h${(c - g).toFixed(1)}v${(c - g).toFixed(1)}h-${(c - g).toFixed(1)}z`;
      if (hot.includes(i)) h += p; else d += p;
    }
    return `<path d="${d}" fill="${base}"/>` + (h ? `<path d="${h}" fill="${C.red}"/>` : '');
  };
  const arrow = (x1, y1, x2, y2, c = C.ink) => {
    const a = Math.atan2(y2 - y1, x2 - x1), q = 11, p = t => `${(x2 - q * Math.cos(a + t)).toFixed(1)},${(y2 - q * Math.sin(a + t)).toFixed(1)}`;
    return L(x1, y1, x2 - 6 * Math.cos(a), y2 - 6 * Math.sin(a), c, 2.5) + `<polygon points="${x2},${y2} ${p(.45)} ${p(-.45)}" fill="${c}"/>`;
  };

  // 2. One commit, areas to scale
  (function () {
    const s = 177, g = 18, n = 6, names = ['metadata', 'metadata', 'metadata', 'metadata', 'descriptor', 'commit'];
    let o = '';
    names.forEach((t, i) => { const x = i * (s + g); o += R(x, 0, s, s, i < 4 ? C.blue : C.mid) + T(x + s / 2, s + 28, t, { a: 'middle', c: 'soft' }); });
    const side = Math.sqrt(s * s * n * f1.needed_bytes / f1.logged_bytes);
    o += R(0, 272, side, side, C.red);
    svg($('#scale'), 1152, 310, o);
  })();

  // 3. Timeline
  (function () {
    let o = '';
    const lane = (y, n) => T(0, y + 34, n, { size: 26, w: 700, c: 'serif' });
    const bar = (x, y, w, t, f, tc) => R(x, y, w, 54, f) + T(x + 18, y + 34, t, { size: 20, w: 600, fill: tc });
    o += lane(150, 'T') + bar(90, 150, 480, 'running: handles change blocks', C.wash, C.blue) + bar(574, 150, 506, 'committing: blocks go to the log', C.blue, '#fff');
    o += lane(330, 'T+1') + bar(574, 330, 506, 'running', C.wash, C.blue);
    const pin = (x, n, t, f, col) => `${L(x, 130, x, 150, col, 3)}<circle cx="${x}" cy="114" r="17" fill="${col}"/>` + T(x, 121, n, { a: 'middle', w: 700, fill: '#fff' }) + T(x, 54, t, { a: 'middle', w: 700, size: 23 }) + T(x, 81, f, { a: 'middle', c: 'mono soft', size: 17 });
    o += pin(250, '1', 'Pre-image: block joins T', 'do_get_write_access()', C.ink);
    o += pin(850, '2', 'Post-image: block goes to the log', 'jbd2_journal_write_metadata_buffer()', C.red);
    // frozen copy
    o += arrow(704, 328, 704, 208, C.red);
    o += R(724, 232, 356, 70, '#fbe4df') + T(738, 260, 'T+1 wants a block T has not logged yet', { w: 600, size: 18 }) + T(738, 286, 'jbd2 freezes a copy: T logs the copy', { size: 18 });
    o += `<circle cx="704" cy="357" r="17" fill="${C.ink}"/>` + T(704, 364, '1', { a: 'middle', w: 700, fill: '#fff' }) + T(732, 364, 'pre-image for T+1', { w: 600, size: 18 });
    svg($('#timeline'), 1152, 400, o);
  })();

  // 4. Missing pictures
  (function () {
    let o = '';
    const y = 60, s = 190, m = y + s / 2;
    o += T(0, 24, 'New block: no pre-image', { size: 27, w: 700, c: 'serif' });
    o += mini(0, y, s, [], '#e2e7ed') + T(s / 2, y + s + 30, 'zeroes', { a: 'middle', c: 'soft' }) + arrow(s + 22, m, s + 88, m) + mini(s + 110, y, s, [0, 1, 2, 3, 16, 17]) + T(s + 110 + s / 2, y + s + 30, 'what is logged', { a: 'middle', c: 'soft' });
    o += T(0, y + s + 96, 'Compare with an empty page', { size: 25, w: 600 });
    const x = 640;
    o += T(x, 24, 'Freed block: no post-image', { size: 27, w: 700, c: 'serif' });
    o += mini(x, y, s) + T(x + s / 2, y + s + 30, 'block to free', { a: 'middle', c: 'soft' }) + arrow(x + s + 22, m, x + s + 88, m);
    o += `<rect x="${x + s + 110}" y="${m - 29}" width="210" height="58" fill="none" stroke="${C.red}" stroke-width="3"/>` + T(x + s + 215, m + 8, 'revoke: 8 B', { a: 'middle', size: 24, w: 700, fill: C.red }) + T(x + s + 215, y + s + 30, 'only a revoke record', { a: 'middle', c: 'soft' });
    o += T(x, y + s + 96, 'Count the revoke record', { size: 25, w: 600 });
    svg($('#missing'), 1152, 380, o);
  })();

  // 5. System
  (function () {
    let o = '';
    const col = (x, t) => T(x, 20, t, { size: 27, w: 700, c: 'serif' });
    o += col(0, 'Collect') + col(420, 'Add up') + col(840, 'Read');
    o += mini(0, 60, 120, [], '#b9cce6') + T(60, 208, 'pre-image', { a: 'middle', c: 'soft' }) + mini(160, 60, 120, [37, 38, 139]) + T(220, 208, 'post-image', { a: 'middle', c: 'soft' });
    o += arrow(302, 120, 400, 120);
    const box = (x, y, w, a, b) => R(x, y, w, 72, C.wash) + T(x + 18, y + 31, a, { w: 600, size: 20 }) + T(x + 18, y + 56, b, { c: 'soft', size: 17 });
    o += box(420, 46, 290, 'per transaction', 'blocks, changed bytes, runs') + arrow(565, 120, 565, 152) + box(420, 156, 290, 'per journal', 'totals since the last reset');
    const rd = (y, a, b) => T(840, y, a, { c: 'mono', size: 20, w: 700 }) + T(840, y + 27, b, { c: 'soft', size: 18 });
    o += arrow(712, 82, 818, 82) + arrow(712, 192, 818, 192);
    o += rd(62, 'jbd2_delta_block', 'tracepoint, one line per block') + rd(124, 'jbd2_delta_commit', 'tracepoint, one line per commit') + rd(192, '/proc/fs/jbd2/<dev>/delta', 'totals, write to reset');
    o += L(0, 290, 1152, 290);
    o += T(0, 340, 'Off switch at run time', { w: 700, size: 22 }) + T(0, 370, 'delta_stats = 0', { c: 'mono soft' });
    o += T(420, 340, 'Off switch at build time', { w: 700, size: 22 }) + T(420, 370, 'CONFIG_JBD2_DELTA_STATS=n', { c: 'mono soft' });
    o += T(840, 340, 'Three patches on 7.1', { w: 700, size: 22 }) + T(840, 370, '705 lines added, 0 removed', { c: 'soft' });
    svg($('#system'), 1152, 400, o);
  })();

  // 6. We read, jbd2 writes
  (function () {
    let o = '';
    o += mini(0, 50, 140, [37, 38, 139]) + T(70, 220, 'block in memory', { a: 'middle', c: 'soft' });
    o += L(160, 120, 826, 120, C.blue, 10) + `<polygon points="850,120 822,102 822,138" fill="${C.blue}"/>`;
    o += T(490, 100, 'jbd2 writes it: same path as before', { a: 'middle', w: 700, size: 22 });
    o += R(866, 64, 270, 112, C.blue) + T(1001, 128, 'journal on disk', { a: 'middle', w: 700, size: 23, fill: '#fff' });
    o += `<path d="M300 126 C300 210 350 222 440 222" fill="none" stroke="${C.red}" stroke-width="3"/><polygon points="456,222 440,213 440,231" fill="${C.red}"/>`;
    o += `<rect x="462" y="188" width="300" height="68" fill="#fbe4df"/>` + T(612, 229, 'we copy and compare', { a: 'middle', w: 700, size: 22 });
    svg($('#readonly'), 1152, 280, o);
  })();

  // 7. One dot per executed xfstest
  (function () {
    const n = V.executed, cols = 29, p = 22; let o = '';
    for (let i = 0; i < n; i++) {
      const x = (i % cols) * p + 9, y = Math.floor(i / cols) * p + 9, bad = i >= n - V.failed;
      o += bad ? `<circle cx="${x}" cy="${y}" r="7" fill="${C.paper}" stroke="#a8620a" stroke-width="3.5" data-tip="fails, and fails on vanilla too"/>` : `<circle cx="${x}" cy="${y}" r="7.5" fill="${C.green}"/>`;
    }
    svg($('#dots'), cols * p, Math.ceil(n / cols) * p, o);
    const v = DATA.xfstests.vanilla_full, e = $('#vanillafull');
    if (v) { e.className = ''; e.innerHTML = `<b>Rerun on the same machine, both kernels:</b> the same ${v.same_failures_both_kernels} tests fail, 3 runs out of 3`; }
  })();

  // 8. Per-commit distribution: cumulative share of commits, log x
  (function () {
    const w = 350, h = 250, lo = 1, hi = 7, X = v => (Math.log10(Math.max(v, 10)) - lo) / (hi - lo) * w, Y = q => h - q / 100 * h;
    let o = '';
    DATA.commits.forEach((c, k) => {
      const x0 = 46 + k * 384, y0 = 46; let g = '';
      [0, 50, 100].forEach(q => { g += L(0, Y(q), w, Y(q)); if (!k) g += T(-10, Y(q) + 6, q + '%', { a: 'end', c: 'soft', size: 16 }); });
      [[10, '10 B'], [1e3, '1 KB'], [1e5, '100 KB'], [1e7, '10 MB']].forEach(([v, t], i) => { g += L(X(v), h, X(v), h + 6, C.soft) + T(X(v), h + 26, t, { a: i == 3 ? 'end' : i == 0 ? 'start' : 'middle', c: 'soft', size: 16 }); });
      [['needed', C.red], ['logged', C.blue]].forEach(([s, col]) => {
        const v = c.dist[s]; let d = `M${X(v[0])} ${h}`;
        v.forEach((b, q) => { d += `L${X(b).toFixed(1)} ${Y(q).toFixed(1)}`; });
        g += `<path d="${d}" fill="none" stroke="${col}" stroke-width="3" stroke-linejoin="round"/>`;
        const m = X(v[50]);
        g += `<circle cx="${m}" cy="${Y(50)}" r="7" fill="${col}" stroke="${C.paper}" stroke-width="2" data-tip="${s === 'needed' ? 'needed' : 'logged'}, median commit: ${bytes(v[50])}"/>`;
        g += T(m + (s === 'needed' ? -12 : 13), Y(50) + (s === 'needed' ? -12 : 25), bytes(v[50]), { a: s === 'needed' ? 'end' : 'start', w: 700, size: 20 });
      });
      o += `<g transform="translate(${x0} ${y0})">${T(0, -20, c.label, { size: 21, w: 700 })}${g}</g>`;
    });
    svg($('#cdf'), 1170, 340, o);
  })();

  // 9. Perturbation: capture off / on, one dot per run, bar at the median
  (function () {
    const P = DATA.perturbation, ready = P.metrics.some(m => m.off && m.on), w = 252; let o = '';
    const med = a => { const s = [...a].sort((x, y) => x - y), n = s.length; return n % 2 ? s[(n - 1) / 2] : (s[n / 2 - 1] + s[n / 2]) / 2; };
    P.metrics.forEach((m, k) => {
      const x = k * 300, h = 270; let g = T(0, 20, m.label, { size: 21, w: 700 });
      if (!m.off || !m.on) g += pend(0, 44, w, h, 'Haythem');
      else {
        // Zoomed axis: from just below the smallest run to just above the largest, with labelled ticks.
        const all = [...m.off, ...m.on], mn = Math.min(...all), mx = Math.max(...all), pad = (mx - mn) * 0.1 || 1;
        const lo = mn - pad, hi = mx + pad * 2.6, Y = v => 44 + h - (v - lo) / (hi - lo) * h, num = v => v >= 100 ? Math.round(v) : +v.toPrecision(3);
        const raw = (hi - lo) / 4, mag = 10 ** Math.floor(Math.log10(raw)), step = [1, 2, 2.5, 5, 10].map(f => f * mag).find(f => f >= raw);
        for (let t = Math.ceil(lo / step) * step; t <= hi; t += step) {
          g += L(0, Y(t), w, Y(t), C.hair) + T(w + 8, Y(t) + 5, +t.toPrecision(4) + '', { size: 15, c: 'soft' });
        }
        g += L(0, 44 + h, w, 44 + h, C.soft);
        const d = (med(m.on) / med(m.off) - 1) * 100;
        g += T(126, 44 + h + 64, (d >= 0 ? '+' : '−') + Math.abs(d).toFixed(1) + ' % median', { a: 'middle', w: 700, size: 21, fill: d > 0 ? C.red : C.ink });
        [[m.off, 62, C.mid, 'off'], [m.on, 190, C.red, 'on']].forEach(([a, cx, col, t]) => {
          g += L(cx - 40, Y(med(a)), cx + 40, Y(med(a)), C.ink, 3);
          const dx = Math.min(12, 96 / Math.max(1, a.length - 1)), r = a.length > 8 ? 4.5 : 6;
          a.forEach((v, i) => { g += `<circle cx="${cx + (i - (a.length - 1) / 2) * dx}" cy="${Y(v)}" r="${r}" fill="${col}" stroke="${C.paper}" stroke-width="2" data-tip="capture ${t}, run ${i + 1}: ${num(v)} ${m.unit}"/>`; });
          g += T(cx, Math.min(...a.map(Y)) - 16, num(med(a)) + ' ' + m.unit, { a: 'middle', w: 700, size: 19 });
        });
      }
      g += T(62, 44 + h + 30, 'capture off', { a: 'middle', c: 'soft', size: 18 }) + T(190, 44 + h + 30, 'capture on', { a: 'middle', c: 'soft', size: 18 });
      o += `<g transform="translate(${x} 0)">${g}</g>`;
    });
    svg($('#perturb'), 1152, 392, o);
    $('#perturbcap').textContent = ready ? `${P.workload}, ${P.machine}. Dot = run, line = median. Axes are zoomed, not from zero.` : 'Same patched kernel, same machine, fresh disk for every run. One dot per run, line = median.';
  })();

  // 10. When each workload calls fsync (drawing, 100 files per line)
  (function () {
    const x0 = 300, w = 852, c = w / 100; let o = '';
    [['fsync_bm', 'every file', 1], ['', 'every 10 files', 10], ['', 'every 100 files', 100], ['varmail', 'mail server, 1 and 10 threads', 1], ['kernel build', 'no fsync: commits on a 5 s timer', 0]].forEach(([n, t, k], i) => {
      const y = [0, 62, 124, 222, 320][i];
      if (n) o += T(0, y + 28, n, { size: 27, w: 700, c: 'serif' });
      for (let j = 0; j < 100; j++) { o += R(x0 + j * c, y, c - 2, 34, '#b9cce6'); if (k && j % k === 0) o += R(x0 + j * c + c - 5, y - 6, 3, 46, C.ink); }
      o += i < 3 ? T(x0 - 18, y + 26, t, { a: 'end', size: 18, c: 'soft' }) : T(0, y + 56, t, { size: 18, c: 'soft' });
    });
    svg($('#habits'), 1152, 390, o);
  })();

  // 11. Per file created: written vs changed (log scale)
  (function () {
    const rows = DATA.workloads.filter(w => w.files && w.totals), x0 = 210, w = 900, lo = Math.log10(50), hi = Math.log10(1e5), X = v => x0 + (Math.log10(v) - lo) / (hi - lo) * w;
    let o = ''; const H = 330;
    [[100, '100 B'], [1e3, '1 KB'], [1e4, '10 KB'], [1e5, '100 KB']].forEach(([v, t]) => { o += L(X(v), 40, X(v), H) + T(X(v), H + 28, t, { a: 'middle', c: 'soft', size: 17 }); });
    const u = rows[0].workload_bytes / rows[0].files;
    o += L(X(u), 40, X(u), H, C.ink, 2) + T(X(u), 24, 'the file itself: 4 KiB', { a: 'middle', size: 18, w: 600 });
    rows.forEach((r, i) => {
      const y = 92 + i * 94, a = r.totals.needed_bytes / r.files, b = r.totals.logged_bytes / r.files;
      o += T(0, y - 2, 'fsync every', { c: 'soft', size: 18 }) + T(0, y + 22, r.freq === 1 ? 'file' : r.freq + ' files', { w: 700, size: 22 });
      o += L(X(a), y, X(b), y, '#aab5c3', 3);
      o += `<circle cx="${X(a)}" cy="${y}" r="11" fill="${C.red}" data-tip="needed per file: ${Math.round(a)} B"/><circle cx="${X(b)}" cy="${y}" r="11" fill="${C.blue}" stroke="${C.paper}" stroke-width="2" data-tip="logged per file: ${Math.round(b)} B"/>`;
      o += T(X(a), y - 20, bytes(a), { a: 'middle', w: 700, size: 21 }) + T(X(b) + 20, y + 7, bytes(b), { w: 700, size: 21 });
    });
    svg($('#perfile'), 1152, 370, o);
  })();

  const who = { varmail1: 'Nils', varmail10: 'Nils', kernel: 'Nils' };
  // 12. Written / changed, all workloads
  (function () {
    const x0 = 300, w = 740, rs = DATA.workloads.map(r => r.totals ? r.totals.logged_bytes / r.totals.needed_bytes : null), top = Math.max(...rs.filter(Boolean));
    let o = L(x0, 0, x0, 412, C.soft);
    DATA.workloads.forEach((r, i) => {
      const y = 8 + i * 70;
      o += T(x0 - 18, y + 25, r.label, { a: 'end', size: 20 });
      if (rs[i] == null) o += pend(x0 + 6, y, 330, 38, who[r.id]);
      else { const l = rs[i] / top * w; o += R(x0, y + 7, l, 24, C.blue, `${r.label}: ${bytes(r.totals.logged_bytes)} logged, ${bytes(r.totals.needed_bytes)} needed`, 3) + T(x0 + l + 14, y + 28, times(rs[i]), { w: 700, size: 24 }); }
    });
    svg($('#ratios'), 1152, 420, o);
  })();

  // 13. Where the bytes go: share of logged bytes
  (function () {
    const x0 = 300, w = 852, cols = [C.red, C.blue, C.mid, '#b9cce6'];
    const names = ['needed', 'unchanged part of metadata blocks', 'descriptor and revoke blocks', 'commit blocks'];
    let o = '';
    DATA.workloads.forEach((r, i) => {
      const y = i * 72; o += T(x0 - 18, y + 25, r.label, { a: 'end', size: 20 });
      if (!r.totals) { o += pend(x0, y, w, 38, who[r.id]); return; }
      const t = r.totals, B = 4096, part = [t.needed_bytes, t.meta_blocks * B - t.needed_bytes, (t.desc_blocks + t.revoke_blocks) * B, t.commit_blocks * B], S = sum(part);
      let x = x0;
      part.forEach((v, k) => {
        const l = v / S * w, pc = v / S * 100;
        o += R(x, y + 2, Math.max(l - 2, 2), 34, cols[k], `${names[k]}: ${pc.toFixed(1)} %`);
        if (l > 62) o += T(x + 10, y + 26, (pc < 10 ? pc.toFixed(1) : Math.round(pc)) + '%', { size: 18, w: 600, fill: k === 1 ? '#fff' : C.ink });
        x += l;
      });
    });
    svg($('#sources'), 1152, 410, o);
    $('#sourceskey').innerHTML = names.map((n, i) => `<span><i style="background:${cols[i]}"></i>${n}</span>`).join('');
  })();

  // B2. Adding a header per run of changed bytes
  (function () {
    const H = 4, x0 = 300, w = 640; let o = '', top = f1.logged_bytes / f1.needed_bytes;
    DATA.workloads.filter(r => r.totals).forEach((r, i) => {
      const t = r.totals, a = t.logged_bytes / t.needed_bytes, b = t.logged_bytes / (t.needed_bytes + H * (t.known_runs + t.new_runs)), y = 6 + i * 52;
      o += T(x0 - 18, y + 26, r.label, { a: 'end', size: 19 });
      o += R(x0, y, a / top * w, 19, C.blue, '', 3) + T(x0 + a / top * w + 12, y + 16, times(a), { w: 700, size: 18 });
      o += R(x0, y + 22, b / top * w, 19, C.mid, '', 3) + T(x0 + b / top * w + 12, y + 38, times(b), { w: 700, size: 18 });
    });
    svg($('#headers'), 1152, 318, o + L(x0, 0, x0, 314, C.soft));
  })();

  // B3. Checksums
  (function () {
    const c = DATA.checksums, w = 700; let o = '';
    [['with ext4 checksums', c.needed_on], ['without', c.needed_off]].forEach(([t, v], i) => { const l = v / c.needed_on * w; o += T(230, 31 + i * 70, t, { a: 'end', size: 20 }) + R(250, 12 + i * 70, l, 24, C.red, '', 3) + T(250 + l + 14, 32 + i * 70, Math.round(v / 1000) + ' KB needed', { w: 700, size: 21 }); });
    svg($('#csum'), 1152, 150, o + L(250, 0, 250, 140, C.soft));
    $('#csumpc').textContent = '−' + Math.round((1 - c.needed_off / c.needed_on) * 100) + '%';
  })();

  // Tooltip
  const tip = document.createElement('div'); tip.id = 'tip'; document.body.appendChild(tip);
  document.addEventListener('mousemove', e => { const t = e.target.getAttribute && e.target.getAttribute('data-tip'); tip.style.display = t ? 'block' : 'none'; if (t) { tip.textContent = t; tip.style.left = Math.min(e.clientX + 14, innerWidth - 350) + 'px'; tip.style.top = e.clientY + 16 + 'px'; } });


  // Animations: only in presentation mode (P). The scroll view and the PDF stay static.
  const isRed = e => (e.getAttribute('fill') || '').toLowerCase() === C.red;
  document.querySelectorAll('.slide').forEach(slide => {
    let k = 0, red = 0;
    const seq = (e, cls, base = 0.25, step = 0.045) => { e.classList.add(cls); e.style.setProperty('--d', (base + Math.min(k++ * step, 1.4)).toFixed(2) + 's'); };
    const h2 = slide.querySelector('h2'); if (h2) { h2.classList.add('a-up'); h2.style.setProperty('--d', '0s'); }
    slide.querySelectorAll('.body > :not(svg):not([id])').forEach((e, i) => { if (!e.querySelector('svg')) { e.classList.add('a-up'); e.style.setProperty('--d', (0.15 + i * 0.12) + 's'); } });
    slide.querySelectorAll('svg *').forEach(e => {
      const tag = e.tagName.toLowerCase();
      if (tag === 'rect') {
        const w = +e.getAttribute('width'), h = +e.getAttribute('height');
        if (w <= 30 && h <= 30) {
          if (isRed(e)) { e.classList.add('a-pop'); e.style.setProperty('--d', (0.7 + red++ * 0.1).toFixed(2) + 's'); }
          else { e.classList.add('a-fade'); e.style.setProperty('--d', '0.1s'); }
        } else if (h <= w * 0.5) seq(e, 'a-grow');
        else seq(e, 'a-pop');
      } else if (tag === 'circle') seq(e, 'a-pop', 0.25, 0.02);
      else if (tag === 'path' || tag === 'polyline') {
        if ((e.getAttribute('fill') || '') === 'none') { e.setAttribute('pathLength', '1'); seq(e, 'a-draw', 0.3, 0.15); }
        else if (isRed(e)) { e.classList.add('a-fade'); e.style.setProperty('--d', '0.9s'); }
        else { e.classList.add('a-fade'); e.style.setProperty('--d', '0.1s'); }
      } else if (tag === 'polygon') seq(e, 'a-fade', 0.9);
      else if (tag === 'text') seq(e, 'a-fade', 0.35);
      else if (tag === 'line') { e.classList.add('a-fade'); e.style.setProperty('--d', '0.05s'); }
    });
    slide.querySelectorAll('.big').forEach(e => { e.classList.add('a-pop'); e.style.setProperty('--d', '0.6s'); });
  });

  // Presenting. slides.html#7 opens slide 7 full screen.
  const S = [...document.querySelectorAll('.slide')]; let cur = 0;
  const fit = () => document.documentElement.style.setProperty('--fit', Math.min(innerWidth / 1280, innerHeight / 720));
  const show = n => { cur = Math.max(0, Math.min(S.length - 1, n)); S.forEach((s, k) => { s.classList.toggle('on', k === cur); s.classList.remove('play'); }); void S[cur].offsetWidth; if (!/still/.test(location.search)) S[cur].classList.add('play'); };
  const present = on => { document.body.classList.toggle('present', on); fit(); show(cur); if (!on) S[cur].scrollIntoView(); };
  addEventListener('resize', fit);
  document.addEventListener('keydown', e => {
    const on = document.body.classList.contains('present');
    if (e.key === 'p' || e.key === 'P') return present(!on);
    if (!on) return;
    if (e.key === 'Escape') present(false);
    if (['ArrowRight', 'PageDown', ' '].includes(e.key)) { e.preventDefault(); show(cur + 1); }
    if (['ArrowLeft', 'PageUp'].includes(e.key)) { e.preventDefault(); show(cur - 1); }
    if (e.key === 'Home') show(0); if (e.key === 'End') show(S.length - 1);
  });
  const h = parseInt(location.hash.slice(1), 10); if (h) { cur = h - 1; present(true); }
})();
