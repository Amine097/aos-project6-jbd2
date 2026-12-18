#!/bin/bash
M="shutdown shutdown_log dmerror flakey fserror"
{ ${AOS_FAULTS:-$HOME/projects/aos/aos-ext/faults}/run.sh abort_4k_on abort.sh 4096 1 3 $M
${AOS_FAULTS:-$HOME/projects/aos/aos-ext/faults}/run.sh abort_4k_off abort.sh 4096 0 2 $M
${AOS_FAULTS:-$HOME/projects/aos/aos-ext/faults}/run.sh abort_1k_on abort.sh 1024 1 3 $M
${AOS_FAULTS:-$HOME/projects/aos/aos-ext/faults}/run.sh abort_4k_dmerror_off abort.sh 4096 0 10 dmerror
${AOS_FAULTS:-$HOME/projects/aos/aos-ext/faults}/run.sh abort_4k_dmerror_on abort.sh 4096 1 10 dmerror
echo alldone; } > ${AOS_REPO:-$HOME/projects/aos/aos-project}/results/dev/faults/r4.log 2>&1
