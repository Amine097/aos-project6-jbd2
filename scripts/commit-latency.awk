#!/usr/bin/gawk -f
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
function rank(q,   r) { r = q * n; return (r == int(r)) ? r : int(r) + 1 }
END {
    if (!k) { print "0,,,,"; exit }
    n = asort(d)
    for (i = 1; i <= n; i++) sum += d[i]
    printf "%d,%.1f,%.1f,%.1f,%.1f\n", n, sum / n, d[rank(0.50)], d[rank(0.99)], d[n]
}
