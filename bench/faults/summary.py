#!/usr/bin/env python3
# summary.py <abort result files>: one line per file and method
import re,sys,collections
for f in sys.argv[1:]:
    t=open(f,errors='replace').read(); g=collections.OrderedDict()
    for b in t.split('##### abort ')[1:]:
        m=re.search(r'method=(\S+)',b).group(1); g.setdefault(m,[]).append(b)
    for m,bs in g.items():
        def n(p): return sum(bool(re.search(p,b)) for b in bs)
        def ints(p): return [int(x) for b in bs for x in re.findall(p,b)]
        ab=ints(r'at abort: (-?\d+) pre'); al=ints(r'never freed: (\d+)/'); fr=ints(r'never freed: \d+/(\d+)/'); nf=ints(r'never freed: \d*/\d*/(\d+)')
        tx=ints(r'transactions (\d+)'); cb=ints(r'commit_blocks (\d+)')
        print(f"{f.split('/')[-1]:26} {m:13} n={len(bs)} complete={n('##### end')} invariant={n('meta==.*OK')} umount0={n('umount rc=0')} pre@abort={ab} alloc={sum(al)} freed={sum(fr)} never={sum(nf)} liveafter={ints('after umount: ([0-9]+)')} kmemleak={n('kmemleak: clean')} dmesg={n('dmesg: clean')} lockdep={n('debug_locks: 1')} remount0={n('remount rc=0')} recov={n('recovery complete')} fsck0={n('fsck rc=0')} acked={sum(ints(r'acknowledged fsyncs: (\d+)'))} lost={ints(r'missing after replay: (\d+)')} tx-commit={[a-b for a,b in zip(tx,cb)]} nopre={sum(ints(r'nopre (\d+)'))}")
