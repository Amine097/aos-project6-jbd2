#!/bin/bash
# host: run.sh <outname> <guest command>
A=${AOS_REPO:-$HOME/projects/aos/aos-project}; F=${AOS_FAULTS:-$HOME/projects/aos/aos-ext/faults}; O=$A/results/dev/faults/$1.txt; shift
cd $A; echo "host free MB: $(free -m | awk '/^Mem/{print $7}')"
timeout 3000 vng -r $A/linux-debug --user root --memory 1536M --cpus 6 --disk $A/disks/test2.img --rwdir $A/results \
  -a "page_owner=on slab_debug=U,jbd2_1k" -- "bash $F/$* > $O 2>&1" < /dev/null > $O.console 2>&1; echo "$O rc=$?"
