#!/usr/bin/env python3
# Per-test comparison of two xfstests check logs: compare-xfstests.py A.log B.log
import re, sys, collections
def load(p):
    t = open(p, errors='replace').read()
    def lst(k):
        m = re.search(r'^%s: (.*)$' % k, t, re.M); return m.group(1).split() if m else []
    ran, nr, fail = lst('Ran'), set(lst('Not run')), set(lst('Failures'))
    if not ran:  # incomplete run: no summary line
        ran = re.findall(r'^((?:ext4|generic)/\d+)\s', t, re.M)
    st = {x: 'fail' if x in fail else 'notrun' if x in nr else 'pass' for x in ran}
    why = dict(re.findall(r'^((?:ext4|generic)/\d+)\s.*?\[not run\]\s*(.*)$', t, re.M))
    return st, why, bool(lst('Ran')), re.search(r'^(Failed|Passed).*tests$', t, re.M)
for p in sys.argv[1:]:
    st, why, ok, last = load(p)
    c = collections.Counter(st.values())
    print(f"{p}: complete={ok} selected={len(st)} executed={c['pass']+c['fail']} pass={c['pass']} fail={c['fail']} notrun={c['notrun']} | {last and last.group(0)}")
    print("  failures:", *[x for x in st if st[x]=='fail'])
a, wa, *_ = load(sys.argv[1]); b, wb, *_ = load(sys.argv[2])
print("only in A:", *[x for x in a if x not in b]); print("only in B:", *[x for x in b if x not in a])
print("status differences:")
for x in a:
    if x in b and a[x] != b[x]: print(" ", x, a[x], "->", b[x], "|", wa.get(x,''), "|", wb.get(x,''))
print("not-run reason differences:")
for x in a:
    if x in b and a[x]==b[x]=='notrun' and wa.get(x)!=wb.get(x): print(" ", x, "|", wa.get(x), "|", wb.get(x))
print("not-run reasons (B):")
g = collections.defaultdict(list)
for x, r in wb.items(): g[r].append(x)
for r, l in sorted(g.items(), key=lambda i: -len(i[1])): print(f"  {len(l):3} {r}: {' '.join(l[:6])}{' ...' if len(l)>6 else ''}")
