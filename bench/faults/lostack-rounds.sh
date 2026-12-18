#!/bin/bash
# host: lost-fsync test on the unmodified debug kernel, one VM per round (a stalled VM loses one round only)
# usage: bench/faults/lostack-rounds.sh <first> <last> <disk>
A=${AOS_REPO:-$HOME/projects/aos/aos-project}; cd "$A" || exit
F=$A/bench/faults; X=${AOS_EXT:-$HOME/projects/aos/aos-ext}
mkdir -p $A/results/correctness/faults/lostack-vanilla-debug
for r in $(seq $1 $2); do
  O=$A/results/correctness/faults/lostack-vanilla-debug/round$r.txt
  timeout 240 vng -r $A/${KERNEL:-linux-van-debug} --user root --memory 1536M --cpus 4 --disk $3 --rwdir $A/results \
    -a "page_owner=on slab_debug=U,jbd2_1k" -- "AOS_REPO=$A AOS_EXT=$X AOS_FAULTS=$F CAPS=0 bash $F/lostack.sh 1 > $O.tmp 2>&1; mv $O.tmp $O" \
    < /dev/null > /dev/null 2>&1
  echo "round $r rc=$? $(date +%T) $(grep -h round= $O 2>/dev/null | tr '\n' ' ')"
done
