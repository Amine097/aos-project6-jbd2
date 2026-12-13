#!/bin/bash
# guest: count sync-family syscalls during the kernel compile workload
# Usage (vng, from the repo): bench/count-sync-kcompile-guest.sh   (edit W to your worktree path first)
set -euo pipefail
W=/home/minouch/Projects/WSL/ubuntu26/aos/aos-part2
TR=/sys/kernel/tracing; mountpoint -q $TR || mount -t tracefs nodev $TR
I=$TR/instances/fsynccount; mkdir $I; echo 16384 > $I/buffer_size_kb
for e in sys_enter_fsync sys_enter_fdatasync sys_enter_sync sys_enter_syncfs sys_enter_sync_file_range sys_enter_msync; do echo 1 > $I/events/syscalls/$e/enable; done
cat $I/trace_pipe > /tmp/fs.raw & P=$!
echo 1 > $I/tracing_on
$W/bench/run_kcompile.sh -d /dev/vda -t /home/minouch/Projects/WSL/ubuntu26/aos/aos-project/disks/linux-5.15.144.tar.xz -j 8 $W/results/kcompile_fsynccount > /dev/null
echo 0 > $I/tracing_on; sleep 1; kill $P || true
{ echo "sync-family syscalls during the kernel compile workload (tracefs syscalls events, all processes):"
  for e in fsync fdatasync sync syncfs sync_file_range msync; do echo "$e $(grep -c "sys_$e(" /tmp/fs.raw || true)"; done
  echo "by process:"; grep -o '^ *[^ ]*-[0-9]*' /tmp/fs.raw | sed 's/-[0-9]*$//;s/^ *//' | sort | uniq -c | sort -rn | head
  grep -E '^(transactions) ' $W/results/kcompile_fsynccount.txt; } > $W/results/kcompile_fsynccount.summary.txt
cat $W/results/kcompile_fsynccount.summary.txt
