#!/usr/bin/gawk -f
# Per-commit durations from a tracefs dump with jbd2_start_commit and jbd2_end_commit:
#   <task> [cpu] <flags> <seconds>: jbd2_{start,end}_commit: dev M,m transaction T ...
# Prints one CSV line: commits,mean_us,p50_us,p99_us,max_us (commits = matched pairs).
# Usage: gawk -f scripts/commit-latency.awk trace.txt
/ jbd2_(start|end)_commit: / {
    ts = ""; tid = ""
    for (i = 1; i < NF; i++) {
        if (ts == "" && $i ~ /^[0-9]+\.[0-9]+:$/) ts = substr($i, 1, length($i) - 1)
        if ($i == "transaction") tid = $(i + 1)
    }
    if (ts == "" || tid == "") next
    if ($0 ~ / jbd2_start_commit: /) { start[tid] = ts; next }
    if (tid in start) { d[++k] = (ts - start[tid]) * 1e6; delete start[tid] }
}
function rank(q,   r) { r = q * n; return (r == int(r)) ? r : int(r) + 1 }   # nearest rank
END {
    if (!k) { print "0,,,,"; exit }
    n = asort(d)
    for (i = 1; i <= n; i++) sum += d[i]
    printf "%d,%.1f,%.1f,%.1f,%.1f\n", n, sum / n, d[rank(0.50)], d[rank(0.99)], d[n]
}
