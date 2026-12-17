# Capture on vs off: `results/perturbation/fsync_patched_vng20cpu_r15_20261213/runs.csv`

## f = 1: N = 2000 files, 4000 fsyncs, 15 runs per mode

| Metric | Capture off | Capture on | Change of median |
| --- | ---: | ---: | ---: |
| fsync_bm wall time (s) | 7.27 [6.41, 7.79] | 7.13 [5.34, 8.35] | -1.9 % |
| Throughput (fsyncs/s) | 550.3 [513.4, 623.6] | 560.8 [479.3, 748.8] | +1.9 % |
| User CPU (s) | 0.01 [0.01, 0.03] | 0.02 [0.01, 0.02] | +100.0 % |
| System CPU (s) | 0.34 [0.23, 0.39] | 0.35 [0.26, 0.44] | +2.9 % |
| jbd2 commits | 4,000 [4,000, 4,000] | 4,000 [4,000, 4,000] | +0.0 % |
| Commit duration, mean (µs) | 1,590 [1,410, 1,722] | 1,552 [1,173, 1,805] | -2.4 % |
| Commit duration, p50 (µs) | 1,707 [1,336, 1,769] | 1,645 [1,053, 1,779] | -3.6 % |
| Commit duration, p99 (µs) | 3,492 [2,914, 3,874] | 3,473 [2,932, 3,929] | -0.5 % |
| Peak used-memory growth (KiB) | 2,400 [0, 12,308] | 16,444 [9,324, 26,284] | +585.2 % |
| fsync_bm max RSS (KiB) | 568.0 [568.0, 568.0] | 568.0 [568.0, 568.0] | +0.0 % |
| Pre-image copies | 0 [0, 0] | 16,005 [16,001, 16,007] | n/a |

## f = 10: N = 20000 files, 4000 fsyncs, 15 runs per mode

| Metric | Capture off | Capture on | Change of median |
| --- | ---: | ---: | ---: |
| fsync_bm wall time (s) | 9.02 [7.27, 10.2] | 9.54 [7.36, 10.1] | +5.7 % |
| Throughput (fsyncs/s) | 443.3 [392.6, 550.4] | 419.5 [395.1, 543.2] | -5.4 % |
| User CPU (s) | 0.04 [0.02, 0.05] | 0.04 [0.03, 0.05] | +0.0 % |
| System CPU (s) | 0.89 [0.65, 0.98] | 0.94 [0.64, 1.08] | +5.6 % |
| jbd2 commits | 4,000 [4,000, 4,000] | 4,000 [4,000, 4,000] | +0.0 % |
| Commit duration, mean (µs) | 1,566 [1,292, 1,750] | 1,642 [1,324, 1,734] | +4.9 % |
| Commit duration, p50 (µs) | 1,552 [1,153, 1,664] | 1,588 [1,194, 1,658] | +2.3 % |
| Commit duration, p99 (µs) | 3,042 [2,874, 3,240] | 3,067 [2,924, 3,263] | +0.8 % |
| Peak used-memory growth (KiB) | 14,796 [4,756, 21,984] | 17,040 [9,176, 31,924] | +15.2 % |
| fsync_bm max RSS (KiB) | 568.0 [568.0, 568.0] | 568.0 [568.0, 568.0] | +0.0 % |
| Pre-image copies | 0 [0, 0] | 33,576 [33,538, 33,653] | n/a |

## f = 100: N = 200000 files, 4000 fsyncs, 15 runs per mode

| Metric | Capture off | Capture on | Change of median |
| --- | ---: | ---: | ---: |
| fsync_bm wall time (s) | 13.4 [12.5, 14.3] | 13.8 [13.0, 15.5] | +2.7 % |
| Throughput (fsyncs/s) | 297.7 [280.2, 319.4] | 289.8 [258.8, 307.0] | -2.7 % |
| User CPU (s) | 0.18 [0.14, 0.21] | 0.18 [0.16, 0.24] | +0.0 % |
| System CPU (s) | 4.11 [3.69, 4.34] | 4.21 [3.96, 5.23] | +2.4 % |
| jbd2 commits | 4,000 [4,000, 4,000] | 4,000 [4,000, 4,000] | +0.0 % |
| Commit duration, mean (µs) | 1,613 [1,531, 1,727] | 1,696 [1,616, 1,836] | +5.1 % |
| Commit duration, p50 (µs) | 1,464 [1,353, 1,571] | 1,509 [1,421, 1,680] | +3.1 % |
| Commit duration, p99 (µs) | 3,857 [3,606, 4,029] | 4,032 [3,859, 4,241] | +4.5 % |
| Peak used-memory growth (KiB) | 62,792 [43,960, 96,876] | 85,104 [71,988, 136,568] | +35.5 % |
| fsync_bm max RSS (KiB) | 568.0 [568.0, 568.0] | 568.0 [568.0, 568.0] | +0.0 % |
| Pre-image copies | 0 [0, 0] | 215,013 [214,558, 215,442] | n/a |

