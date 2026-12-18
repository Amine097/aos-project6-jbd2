# Unmodified v7.1 vs patched (capture off/on), 18 Dec 2026, same machine, kernels built with gcc 16.2.1 from the same config
# scripts/perturbation-vanilla.py on fsync_vanilla_{a,b}_vng20cpu_20261218 + fsync_patched_vng20cpu_r15{b,c}_20261218 (r15b stalled after f=1 rep 14; r15c = f=10,100)

## f = 1: 0: 14 runs, 1: 14 runs, v: 30 runs
| metric | unmodified | patched, off | patched, on | off vs unmod. (p) | on vs unmod. (p) |
|---|---:|---:|---:|---:|---:|
| run time (s) | 3.503 | 3.462 | 3.495 | -1.2 % (0.017) | -0.2 % (0.64) |
| mean commit latency (us) | 800 | 789.5 | 794.2 | -1.3 % (0.0048) | -0.7 % (0.099) |
| commits | 4000 | 4000 | 4000 | +0.0 % (nan) | +0.0 % (nan) |
| peak memory growth (KiB) | 6042 | 4488 | 1.581e+04 | -25.7 % (0.084) | +161.7 % (9.9e-05) |

## f = 10: 0: 15 runs, 1: 15 runs, v: 30 runs
| metric | unmodified | patched, off | patched, on | off vs unmod. (p) | on vs unmod. (p) |
|---|---:|---:|---:|---:|---:|
| run time (s) | 4.006 | 3.997 | 4.065 | -0.2 % (0.43) | +1.5 % (0.1) |
| mean commit latency (us) | 723 | 723.3 | 732.7 | +0.0 % (0.75) | +1.3 % (0.051) |
| commits | 4000 | 4000 | 4000 | +0.0 % (nan) | +0.0 % (nan) |
| peak memory growth (KiB) | 1.294e+04 | 1.71e+04 | 1.997e+04 | +32.2 % (0.16) | +54.3 % (0.02) |

## f = 100: 0: 15 runs, 1: 15 runs, v: 30 runs
| metric | unmodified | patched, off | patched, on | off vs unmod. (p) | on vs unmod. (p) |
|---|---:|---:|---:|---:|---:|
| run time (s) | 6.928 | 6.893 | 7.124 | -0.5 % (0.91) | +2.8 % (0.0012) |
| mean commit latency (us) | 938.3 | 938 | 962.9 | -0.0 % (0.23) | +2.6 % (0.00012) |
| commits | 4000 | 4000 | 4000 | +0.0 % (nan) | +0.0 % (nan) |
| peak memory growth (KiB) | 5.901e+04 | 5.805e+04 | 8.568e+04 | -1.6 % (0.8) | +45.2 % (2.5e-06) |

