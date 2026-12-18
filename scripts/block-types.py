#!/usr/bin/env python3
"""Classify the metadata blocks logged by jbd2 by ext4 structure.

Usage (as root, file system unmounted): block-types.py <dev> <trace> <out.csv>
<trace> holds jbd2_delta_block events (tracefs text). Block classes come from dumpe2fs (superblock,
group descriptors, bitmaps, inode table) and, for the other blocks, debugfs icheck + stat (directory,
extent tree / other inode-owned, free). Writes one row per class: logged blocks, changed bytes, runs.
"""
import collections, re, subprocess, sys

dev, trace, out = sys.argv[1:4]
ranges = []  # (lo, hi, class)
d = subprocess.run(["dumpe2fs", dev], capture_output=True, text=True).stdout
for m in re.finditer(r"(?:Primary|Backup) superblock at (\d+)", d):
    ranges.append((int(m[1]), int(m[1]), "superblock"))
for m in re.finditer(r"Group descriptors at (\d+)-(\d+)", d):
    ranges.append((int(m[1]), int(m[2]), "group descriptors"))
for m in re.finditer(r"Block bitmap at (\d+)", d):
    ranges.append((int(m[1]), int(m[1]), "block bitmap"))
for m in re.finditer(r"Inode bitmap at (\d+)", d):
    ranges.append((int(m[1]), int(m[1]), "inode bitmap"))
for m in re.finditer(r"Inode table at (\d+)-(\d+)", d):
    ranges.append((int(m[1]), int(m[2]), "inode table"))

def static_class(b):
    for lo, hi, c in ranges:
        if lo <= b <= hi:
            return c
    return None

ev = re.compile(r"block (\d+) kind (\w+) changed (\d+) runs (\d+)")
rows = [(int(m[1]), m[2], int(m[3]), int(m[4])) for m in map(ev.search, open(trace)) if m]
other = sorted({b for b, *_ in rows if static_class(b) is None})
owner, kind = {}, {}
for i in range(0, len(other), 500):
    chunk = other[i:i + 500]
    r = subprocess.run(["debugfs", "-R", "icheck " + " ".join(map(str, chunk)), dev],
                       capture_output=True, text=True).stdout
    for line in r.splitlines():
        p = line.split()
        if len(p) == 2 and p[0].isdigit() and p[1].isdigit():
            owner[int(p[0])] = int(p[1])
for ino in sorted(set(owner.values()))[:3000]:
    r = subprocess.run(["debugfs", "-R", f"stat <{ino}>", dev], capture_output=True, text=True).stdout
    m = re.search(r"Type: (\w+)", r)
    kind[ino] = m[1] if m else "?"

def cls(b):
    c = static_class(b)
    if c:
        return c
    if b not in owner:
        return "free now (freed or orphan)"
    t = kind.get(owner[b], "?")
    return "directory" if t == "directory" else f"other ({t} inode)"

agg = collections.defaultdict(lambda: [0, 0, 0])
for b, k, ch, ru in rows:
    a = agg[cls(b)]
    a[0] += 1; a[1] += ch; a[2] += ru
with open(out, "w") as f:
    f.write("class,blocks,changed_bytes,runs\n")
    for c, (n, ch, ru) in sorted(agg.items(), key=lambda x: -x[1][0]):
        f.write(f"{c},{n},{ch},{ru}\n")
print(open(out).read())
