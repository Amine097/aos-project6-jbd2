#!/bin/bash
for c in "4096 30 4k_p30" "4096 100 4k_p100" "1024 30 1k_p30" "1024 100 1k_p100"; do set -- $c; ${AOS_FAULTS:-$HOME/projects/aos/aos-ext/faults}/run.sh nomem_$3 nomem.sh $1 $2; done > ${AOS_REPO:-$HOME/projects/aos/aos-project}/results/dev/faults/nomem_runs.log 2>&1
