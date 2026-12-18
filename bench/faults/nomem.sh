#!/bin/bash
# guest: nomem.sh <blocksize> <probability%>
set -u; . ${AOS_FAULTS:-$HOME/projects/aos/aos-ext/faults}/lib.sh
BS=$1; P=$2; DEV=/dev/vda
echo "##### nomem bs=$BS probability=$P kernel $(uname -r)"
mkfs.ext4 -F -q -b $BS -O ^fast_commit -E lazy_itable_init=0,lazy_journal_init=0 $DEV
mount -t ext4 -o data=ordered $DEV $M; DF=$(delta_file $DEV)
echo clear > $D/kmemleak; dmesg -C
# Inject only into page/slab allocations whose stack goes through do_get_write_access().
S=$(awk '$3=="do_get_write_access"{print $1}' /proc/kallsyms)
E=$(sort /proc/kallsyms | awk -v s=$S '$1>s{print $1; exit}')
if [ $BS = 4096 ]; then I=$D/fail_page_alloc; echo 0 > $I/min-order; echo N > $I/ignore-gfp-wait; else I=$D/failslab; echo N > $I/ignore-gfp-wait; fi
echo 0x$S > $I/require-start; echo 0x$E > $I/require-end; echo 32 > $I/stacktrace-depth
echo 1 > $I/interval; echo 0 > $I/verbose; echo 0 > $I/space; echo 100000000 > $I/times
echo "target: $(basename $I) range 0x$S-0x$E (do_get_write_access)"
bpftrace -e 'kretprobe:jbd2_delta_alloc { if (retval == 0) { @null = count(); } else { @ok = count(); } }
 kprobe:jbd2_delta_set_pre / *(uint64 *)arg3 == 0/ { if ((arg2 & 0xff) != 0) { @noslot_next = count(); } else { @noslot_cur = count(); } }
 kretprobe:do_get_write_access /retval != 0/ { @gwa_err = count(); }' > /tmp/bt.out 2>&1 &
BT=$!; for i in $(seq 120); do grep -q Attach /tmp/bt.out && break; sleep .5; done; sleep 2
sync; trace_on; echo reset > $DF
echo $P > $I/probability
err=0; W=$M/w; mkdir $W; : > /tmp/errs
e() { "$@" 2>>/tmp/errs || echo "FAILED: $*" >> /tmp/errs; }
for i in $(seq 1 300); do e mkdir -p $W/x$i/y; echo "content $i" > $W/x$i/y/f || echo "FAILED write" >> /tmp/errs; done
for i in $(seq 1 300); do e mv $W/x$i $W/z$i; done
for i in $(seq 1 150); do e rm -rf $W/z$i; done
for i in 1 2 3; do for k in $(seq 0 2 400); do e dd if=/dev/urandom of=$W/big$i bs=4k count=1 seek=$k conv=notrunc status=none; done; done
e sync; e truncate -s 100k $W/big1; e rm -f $W/big2
mkdir $W/s
for w in 1 2 3 4 5 6 7 8; do ( for k in $(seq 1 600); do echo "$w $k" > $W/s/w${w}_$k || echo "FAILED write s" >> /tmp/errs; done ) & PIDS="${PIDS:-} $!"; done
for q in 1 2 3; do ( for k in $(seq 1 150); do echo $k > $W/s/q$q; sync $W/s/q$q || echo "FAILED sync" >> /tmp/errs; done ) & PIDS="$PIDS $!"; done
wait $PIDS
e rm -rf $W/s/w1_* $W/s/w2_*
echo "more" > $W/last; LIVE=$(live_pre $BS)
e sync
echo 0 > $I/probability; LEFT=$(cat $I/times)
kill -INT $BT; wait $BT; cat $DF > /tmp/delta.txt
echo "injected failures (times consumed): $((100000000-LEFT))"; grep -E '^@' /tmp/bt.out || echo "(no bpftrace counters)"; grep -i lost /tmp/bt.out
echo "operation errors: $(grep -c . /tmp/errs)"; head -5 /tmp/errs
echo "live pre-images while running (detector control): $LIVE"
invariant /tmp/delta.txt; trace_cmp
( cd $M && find . -type f -exec sha256sum {} + | sort -k2 ) > /tmp/man1
umount $M && echo "umount: OK"
leaks $BS
e2fsck -fn $DEV > /tmp/fsck 2>&1; echo "fsck rc=$?"; tail -2 /tmp/fsck
mount -t ext4 $DEV $M; ( cd $M && find . -type f -exec sha256sum {} + | sort -k2 ) > /tmp/man2; umount $M
cmp /tmp/man1 /tmp/man2 && echo "contents after remount: OK ($(wc -l < /tmp/man1) files)"
dmesg_check; echo "##### end"
