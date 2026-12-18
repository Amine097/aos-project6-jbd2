#!/bin/bash
# guest: abort.sh <blocksize> <capture 0|1> <iterations> <method...>
set -u; . ${AOS_FAULTS:-$HOME/projects/aos/aos-ext/faults}/lib.sh
BS=$1; CAP=$2; N=$3; shift 3
echo $CAP > /sys/module/jbd2/parameters/delta_stats
SZ=$(blockdev --getsz /dev/vda)
LIN="0 $SZ linear /dev/vda 0"; ERR="0 $SZ error"; FLK="0 $SZ flakey /dev/vda 0 0 180 1 error_writes"
swap() { dmsetup suspend --noflush --nolockfs tdev; dmsetup load tdev --table "$1"; dmsetup resume tdev; }
for METH in "$@"; do for it in $(seq 1 $N); do
echo "##### abort method=$METH bs=$BS capture=$CAP iter=$it kernel $(uname -r)"
dmsetup create tdev --table "$LIN"; DEV=/dev/mapper/tdev
mkfs.ext4 -F -q -b $BS -O ^fast_commit -E lazy_itable_init=0,lazy_journal_init=0 $DEV
mount -t ext4 -o data=ordered,errors=remount-ro $DEV $M; DF=$(delta_file $DEV)
export BPFTRACE_MAX_MAP_KEYS=300000
bpftrace -e 'kretprobe:jbd2_delta_alloc /retval != 0/ { @live[retval] = 1; @a = count(); @n++; }
 kprobe:jbd2_free /@live[arg0] == 1/ { delete(@live[arg0]); @f = count(); @n--; }
 kprobe:jbd2_journal_abort { printf("at abort: %d pre-images in memory, caller %s, errno %d\n", @n, comm, (int32)arg1); }' > /tmp/bt.out 2>&1 &
BT=$!; for i in $(seq 120); do grep -q Attach /tmp/bt.out && break; sleep .5; done; sleep 2
echo clear > $D/kmemleak; dmesg -C; trace_on; echo reset > $DF
mkdir $M/d $M/ack; sync; : > /tmp/acked; PIDS=
for w in 1 2 3 4 5 6; do ( k=0; while mkdir $M/d/${w}_$k 2>/dev/null && echo "$w $k" > $M/d/${w}_$k/f && mv $M/d/${w}_$k $M/d/r${w}_$k; do k=$((k+1)); [ $((k%3)) = 0 ] && rm -rf $M/d/r${w}_$((k-2)); done ) 2>/dev/null & PIDS="$PIDS $!"; done
( k=0; while echo "ack $k" > $M/ack/$k && sync $M/ack/$k; do echo $k >> /tmp/acked; k=$((k+1)); done ) 2>/dev/null & PIDS="$PIDS $!"
( while sync -f $M/d; do :; done ) 2>/dev/null & PIDS="$PIDS $!"
sleep $((2 + it % 3)).$((RANDOM % 9))
case $METH in
 shutdown)     $X/xfstests/src/godown $M ;;
 shutdown_log) $X/xfstests/src/godown -f $M ;;
 dmerror)      swap "$ERR" ;;
 flakey)       swap "$FLK" ;;
 fserror)      echo test > /sys/fs/ext4/$(basename $(readlink -f $DEV))/trigger_fs_error ;;
esac
( sleep 60; kill $PIDS 2>/dev/null; echo "workers needed kill" ) & KP=$!
wait $PIDS; kill $KP 2>/dev/null; wait $KP 2>/dev/null
echo "live pre-images after abort, before umount: $(live_pre $BS)"
echo "abort seen: $(dmesg | grep -ciE 'abort|shut down|Remounting filesystem read-only')"; dmesg | grep -iE 'jbd2|abort' | sort | uniq -c | sort -rn | head -4
cat $DF > /tmp/delta.txt; invariant /tmp/delta.txt; trace_cmp
umount $M; echo "umount rc=$?"; sleep 1; kill -INT $BT; wait $BT
grep -m1 'at abort' /tmp/bt.out; echo "pre-images allocated/freed/never freed: $(awk '/^@a:/{print $2}' /tmp/bt.out)/$(awk '/^@f:/{print $2}' /tmp/bt.out)/$(grep -c '^@live\[' /tmp/bt.out)"
swap "$LIN"; leaks $BS; dmesg_check; dmesg -C
mount -t ext4 $DEV $M; echo "remount rc=$?"; dmesg | grep -iE 'recover|replay|error|orphan' | head -4
bad=0; for k in $(cat /tmp/acked); do [ "$(cat $M/ack/$k 2>/dev/null)" = "ack $k" ] || { bad=$((bad+1)); echo "  lost ack $k of $(tail -1 /tmp/acked): $(ls -l $M/ack/$k 2>&1)"; }; done
echo "acknowledged fsyncs: $(wc -l < /tmp/acked), missing after replay: $bad"
umount $M; e2fsck -fn $DEV > /tmp/fsck 2>&1; echo "fsck rc=$?"; tail -2 /tmp/fsck
dmsetup remove tdev; echo "##### end"
done; done
