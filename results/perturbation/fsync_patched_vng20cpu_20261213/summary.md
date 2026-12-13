# Capture on vs off: `results/perturbation/fsync_patched_vng20cpu_20261213/runs.csv`

## f = 1: N = 2000 files, 4000 fsyncs, 5 runs per mode

| Metric | Capture off | Capture on | Change of median |
| --- | ---: | ---: | ---: |
| fsync_bm wall time (s) | 7.29 [6.96, 7.68] | 7.13 [6.72, 7.3] | -2.2 % |
| Throughput (fsyncs/s) | 548.6 [521.0, 574.9] | 560.9 [547.6, 595.1] | +2.2 % |
| User CPU (s) | 0.01 [0.01, 0.02] | 0.01 [0, 0.02] | +0.0 % |
| System CPU (s) | 0.29 [0.26, 0.32] | 0.3 [0.26, 0.35] | +3.4 % |
| jbd2 commits | 4,000 [4,000, 4,000] | 4,000 [4,000, 4,000] | +0.0 % |
| Commit duration, mean (µs) | 1,623 [1,536, 1,693] | 1,580 [1,508, 1,599] | -2.6 % |
| Commit duration, p50 (µs) | 1,702 [1,673, 1,782] | 1,681 [1,649, 1,692] | -1.2 % |
| Commit duration, p99 (µs) | 3,031 [2,983, 3,076] | 2,959 [2,871, 3,145] | -2.4 % |
| Peak used-memory growth (KiB) | 4,348 [0, 14,148] | 15,872 [11,460, 26,648] | +265.0 % |
| fsync_bm max RSS (KiB) | 568.0 [568.0, 568.0] | 568.0 [568.0, 568.0] | +0.0 % |
| Pre-image copies | 0 [0, 0] | 16,003 [16,003, 16,005] | n/a |

## f = 10: N = 20000 files, 4000 fsyncs, 5 runs per mode

| Metric | Capture off | Capture on | Change of median |
| --- | ---: | ---: | ---: |
| fsync_bm wall time (s) | 8.91 [7.41, 9.73] | 7.46 [7.19, 8.62] | -16.3 % |
| Throughput (fsyncs/s) | 448.9 [411.1, 539.5] | 536.2 [464.1, 556.3] | +19.4 % |
| User CPU (s) | 0.04 [0.03, 0.06] | 0.03 [0.03, 0.04] | -25.0 % |
| System CPU (s) | 0.9 [0.72, 0.96] | 0.73 [0.65, 0.91] | -18.9 % |
| jbd2 commits | 4,000 [4,000, 4,000] | 4,000 [4,000, 4,000] | +0.0 % |
| Commit duration, mean (µs) | 1,522 [1,264, 1,660] | 1,321 [1,260, 1,505] | -13.2 % |
| Commit duration, p50 (µs) | 1,449 [1,184, 1,589] | 1,211 [1,109, 1,469] | -16.4 % |
| Commit duration, p99 (µs) | 3,023 [2,867, 3,157] | 3,019 [2,908, 3,218] | -0.1 % |
| Peak used-memory growth (KiB) | 17,956 [8,324, 19,000] | 17,416 [9,564, 25,104] | -3.0 % |
| fsync_bm max RSS (KiB) | 568.0 [568.0, 568.0] | 568.0 [568.0, 568.0] | +0.0 % |
| Pre-image copies | 0 [0, 0] | 33,604 [33,555, 33,626] | n/a |

## f = 100: N = 200000 files, 4000 fsyncs, 5 runs per mode

| Metric | Capture off | Capture on | Change of median |
| --- | ---: | ---: | ---: |
| fsync_bm wall time (s) | 12.5 [10.6, 14.0] | 14.4 [11.5, 16.9] | +14.8 % |
| Throughput (fsyncs/s) | 319.6 [284.8, 378.2] | 278.5 [236.0, 346.6] | -12.9 % |
| User CPU (s) | 0.17 [0.14, 0.24] | 0.22 [0.15, 0.24] | +29.4 % |
| System CPU (s) | 3.8 [3.08, 4.43] | 4.46 [3.39, 5.75] | +17.4 % |
| jbd2 commits | 4,000 [4,000, 4,000] | 4,000 [4,000, 4,000] | +0.0 % |
| Commit duration, mean (µs) | 1,528 [1,314, 1,687] | 1,751 [1,453, 1,948] | +14.6 % |
| Commit duration, p50 (µs) | 1,323 [1,190, 1,517] | 1,512 [1,265, 1,787] | +14.3 % |
| Commit duration, p99 (µs) | 3,730 [3,265, 3,987] | 4,275 [3,881, 4,568] | +14.6 % |
| Peak used-memory growth (KiB) | 63,180 [52,124, 89,244] | 97,476 [73,532, 119,808] | +54.3 % |
| fsync_bm max RSS (KiB) | 568.0 [568.0, 568.0] | 568.0 [568.0, 568.0] | +0.0 % |
| Pre-image copies | 0 [0, 0] | 215,198 [214,904, 215,629] | n/a |

