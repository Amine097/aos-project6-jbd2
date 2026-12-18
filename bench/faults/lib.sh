# guest-side helpers, sourced
A=${AOS_REPO:-$HOME/projects/aos/aos-project}; X=${AOS_EXT:-$HOME/projects/aos/aos-ext}
export PATH=$X/gnubin:$PATH:/usr/sbin:/sbin
D=/sys/kernel/debug; T=/sys/kernel/tracing; M=/tmp/m
mountpoint -q $D || mount -t debugfs nodev $D
mountpoint -q $T || mount -t tracefs nodev $T
mkdir -p $M
BAD='WARNING:|BUG:|BUG |KASAN|kernel BUG|Oops|general protection|possible .*deadlock|circular locking|INFO: task|INFO: trying|suspicious RCU|freeing b_frozen_data|freeing b_committed_data|jbd2_delta|use-after-free|Call Trace'
# live pre-images (or any other jbd2 copy made in do_get_write_access), by owner stack
live_pre() { # $1 = blocksize
  if [ "$1" = 4096 ]; then
    awk 'BEGIN{RS=""} /do_get_write_access/ && !/jbd2_journal_add_journal_head/ {n++} END{print n+0}' $D/page_owner
  else
    # freed objects sit in the KASAN quarantine and still look allocated: shrink flushes it
    C=/sys/kernel/slab/jbd2_$(($1/1024))k; [ -n "${NOSHRINK:-}" ] || echo 1 > $C/shrink
    awk 'BEGIN{n=0} /^ *[0-9]+ /{c=$1; seen=0} /do_get_write_access|jbd2_alloc|jbd2_delta_alloc/{if(!seen){n+=c; seen=1}} END{print n}' $D/slab/jbd2_$(($1/1024))k/alloc_traces
  fi; }
leaks() { # $1 = blocksize ; after umount
  [ "$1" = 4096 ] || echo "  (without shrink: $(NOSHRINK=1 live_pre $1))"
  L=$(live_pre $1); echo "live pre-images after umount: $L"
  [ "$L" = 0 ] || [ "$1" = 4096 ] || head -40 $D/slab/jbd2_$(($1/1024))k/alloc_traces
  echo scan > $D/kmemleak; sleep 6; echo scan > $D/kmemleak
  if [ -s $D/kmemleak ]; then echo "kmemleak: REPORT"; head -60 $D/kmemleak; else echo "kmemleak: clean"; fi; }
dmesg_check() { if dmesg | grep -qE "$BAD"; then echo "dmesg: REPORT"; dmesg | grep -E -A25 "$BAD" | head -120; else echo "dmesg: clean"; fi
  echo "lockdep: $(grep debug_locks /proc/lockdep_stats | xargs)"; }
delta_file() { ls /proc/fs/jbd2/$(basename $(readlink -f $1))-*/delta | head -1; }
invariant() { awk '{v[$1]=$2} END{
  ok=v["meta_blocks"]==v["known_blocks"]+v["new_blocks"]+v["nopre_blocks"];
  printf "meta==known+new+nopre: %s (%d = %d + %d + %d)\n", ok?"OK":"FAIL", v["meta_blocks"],v["known_blocks"],v["new_blocks"],v["nopre_blocks"];
  n=v["known_changed_bytes"]+v["new_nonzero_bytes"]+v["nopre_blocks"]*v["blocksize"]+v["revoke_record_bytes"];
  printf "needed_bytes charges full block per nopre: %s (%d vs %d)\n", n==v["needed_bytes"]?"OK":"FAIL", v["needed_bytes"], n;
  printf "pre_copies %d pre_nomem %d nopre %d frozen %d transactions %d commit_blocks %d\n", v["pre_copies"],v["pre_nomem"],v["nopre_blocks"],v["frozen_blocks"],v["transactions"],v["commit_blocks"]}' $1; }
trace_on() { echo 0 > $T/tracing_on; echo > $T/trace; echo 8192 > $T/buffer_size_kb
  echo 1 > $T/events/jbd2/jbd2_run_stats/enable; echo 1 > $T/events/jbd2/jbd2_delta_commit/enable; echo 1 > $T/tracing_on; }
trace_cmp() { echo 0 > $T/tracing_on
  grep -o 'jbd2_run_stats: .*' $T/trace | sed -E 's/.*tid ([0-9]+) .*blocks_logged ([0-9]+).*/\1 \2/' | sort > /tmp/rs
  grep -o 'jbd2_delta_commit: .*' $T/trace | sed -E 's/.*tid ([0-9]+) .* meta ([0-9]+) .* desc ([0-9]+) revoke_blocks ([0-9]+) .* commit ([0-9]+) frozen.*/\1 \2 \3 \4 \5/' | awk '{print $1,$2+$3+$4+$5}' | sort > /tmp/dc
  echo "per-tx blocks vs jbd2_run_stats: $(wc -l < /tmp/rs) vs $(wc -l < /tmp/dc) tx, $(diff /tmp/rs /tmp/dc | grep -c '^<') differ"; diff /tmp/rs /tmp/dc | head -6; }
