#!/bin/bash
# guest: track.sh <blocksize> <prob%> <iterations>: follow every pre-image from jbd2_delta_alloc() to jbd2_free()
set -u; . ${AOS_FAULTS:-$HOME/projects/aos/aos-ext/faults}/lib.sh
BS=$1; P=$2; DEV=/dev/vda; export BPFTRACE_MAX_MAP_KEYS=300000
S=$(awk '$3=="do_get_write_access"{print $1}' /proc/kallsyms); E=$(sort /proc/kallsyms | awk -v s=$S '$1>s{print $1; exit}')
if [ $BS = 4096 ]; then I=$D/fail_page_alloc; echo 0 > $I/min-order; else I=$D/failslab; fi
echo N > $I/ignore-gfp-wait; echo 0x$S > $I/require-start; echo 0x$E > $I/require-end; echo 32 > $I/stacktrace-depth; echo 1 > $I/interval; echo 0 > $I/verbose; echo 100000000 > $I/times
dmesg -C
for it in $(seq 1 $3); do
echo "##### track bs=$BS p=$P iter=$it"
mkfs.ext4 -F -q -b $BS -O ^fast_commit -E lazy_itable_init=0,lazy_journal_init=0 $DEV
bpftrace -e 'kretprobe:jbd2_delta_alloc /retval != 0/ { @live[retval] = 1; @a = count(); } kretprobe:jbd2_delta_alloc /retval == 0/ { @null = count(); }
 kprobe:jbd2_free /@live[arg0] == 1/ { delete(@live[arg0]); @f = count(); }' > /tmp/bt.out 2>&1 &
BT=$!; for i in $(seq 120); do grep -q Attach /tmp/bt.out && break; sleep .5; done; sleep 2
mount -t ext4 -o data=ordered $DEV $M; echo $P > $I/probability
for w in 1 2 3 4 5 6; do ( for k in $(seq 1 400); do mkdir $M/w${w}_$k; echo "$w $k" > $M/w${w}_$k/f; [ $((k%3)) = 0 ] && rm -rf $M/w${w}_$k; done ) & PIDS="${PIDS:-} $!"; done
for q in 1 2; do ( for k in $(seq 1 100); do echo $k > $M/q$q; sync $M/q$q; done ) & PIDS="$PIDS $!"; done
wait $PIDS; PIDS=; echo 0 > $I/probability
umount $M; echo "umount rc=$? still mounted: $(grep -c ' /tmp/m ' /proc/mounts) jbd2 procs: $(ls /proc/fs/jbd2 | grep -c vda)"
if [ $BS = 4096 ]; then echo "page_owner: $(live_pre $BS)"; else echo "slab right after umount: $(NOSHRINK=1 live_pre $BS)"; head -12 $D/slab/jbd2_1k/alloc_traces; echo "after quarantine flush: $(live_pre $BS)"; fi
sleep 1; kill -INT $BT; wait $BT; grep -E '^@(a|f|null)|[Ll]ost|[Mm]iss' /tmp/bt.out; echo "tracked pre-images never freed: $(grep -c '^@live\[' /tmp/bt.out)"
done; leaks $BS; dmesg_check; echo "##### end"
