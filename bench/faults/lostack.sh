#!/bin/bash
# guest: lostack.sh <rounds> : does fsync return success for a transaction that was aborted? capture alternates on/off
set -u; . ${AOS_FAULTS:-$HOME/projects/aos/aos-ext/faults}/lib.sh
SZ=1048576; LIN="0 $SZ linear /dev/vda 0"; ERR="0 $SZ error"
cat > /tmp/ack.py <<'PY'
import os,sys
w=sys.argv[1]; d=sys.argv[2]; k=0; out=open('/tmp/acked.'+w,'w',buffering=1)
try:
    while True:
        fd=os.open(f'{d}/{w}_{k}',os.O_CREAT|os.O_WRONLY,0o644); os.write(fd,b'ack %d\n'%k); os.fsync(fd); os.close(fd)
        out.write(f'{k}\n'); k+=1
except OSError as e: out.close()
PY
bpftrace -e 'fexit:jbd2_complete_transaction /retval == 0 && (args.journal->j_flags & 2) != 0/ { printf("fsync-hole comm=%s tid=%u committed_seq=%u\n", comm, args.tid, args.journal->j_commit_sequence); }' > /tmp/bt.out 2>&1 &
for i in $(seq 120); do grep -q Attach /tmp/bt.out && break; sleep .5; done; sleep 2; head -3 /tmp/bt.out
for r in $(seq 1 $1); do for CAP in ${CAPS:-1 0}; do for METH in fserror dmerror; do
[ -w /sys/module/jbd2/parameters/delta_stats ] && echo $CAP > /sys/module/jbd2/parameters/delta_stats
dmsetup create tdev --table "$LIN"; DEV=/dev/mapper/tdev
mkfs.ext4 -F -q -O ^fast_commit -E lazy_itable_init=0,lazy_journal_init=0 $DEV; mount -t ext4 -o data=ordered,errors=remount-ro $DEV $M; mkdir $M/ack; sync
rm -f /tmp/acked.*; H0=$(grep -c fsync-hole /tmp/bt.out); PIDS=
for w in 1 2 3 4 5 6 7 8; do python3 /tmp/ack.py $w $M/ack & PIDS="$PIDS $!"; done
sleep 1.$((RANDOM%10))
if [ $METH = fserror ]; then echo t > /sys/fs/ext4/$(basename $(readlink -f $DEV))/trigger_fs_error; else dmsetup suspend --noflush --nolockfs tdev; dmsetup load tdev --table "$ERR"; dmsetup resume tdev; fi
wait $PIDS; umount $M
dmsetup suspend --noflush --nolockfs tdev; dmsetup load tdev --table "$LIN"; dmsetup resume tdev
mount -t ext4 $DEV $M; n=0; bad=0; for w in 1 2 3 4 5 6 7 8; do for k in $(cat /tmp/acked.$w); do n=$((n+1)); [ "$(cat $M/ack/${w}_$k 2>/dev/null)" = "ack $k" ] || bad=$((bad+1)); done; done
umount $M; dmsetup remove tdev; sleep .3
echo "round=$r capture=$CAP method=$METH acked=$n lost=$bad holes=$(($(grep -c fsync-hole /tmp/bt.out)-H0))"
done; done; done
kill -INT %1; wait %1; grep fsync-hole /tmp/bt.out | head -5; dmesg_check
echo "##### end"
