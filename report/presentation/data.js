// Every number used by the charts and the big figures of the deck.
// null = not measured yet: the slide then shows DATA PENDING. See plan.md, section 4.
// "totals" and "commits" lines are the output of ./summarise.py, pasted as is.
const DATA = {

  // fsyncs: fsync calls issued per run. workload_bytes: bytes written by the application per run.
  workloads: [
    {
      id: "fsync1", label: "fsync_bm, every file", files: 2000, freq: 1, fsyncs: 4000, workload_bytes: 8192000,
      source: "part3/workloads_benchmarks: results/fsync_f1_rep1..5.txt (mean of 5 runs)",
      totals: {"runs": 5, "transactions": 4000, "meta_blocks": 16014, "desc_blocks": 4000, "revoke_blocks": 0, "commit_blocks": 4000, "known_blocks": 16004, "known_changed_bytes": 243186, "known_runs": 81194, "new_runs": 7674, "logged_bytes": 98362163, "needed_bytes": 275807}
    },
    {
      id: "fsync10", label: "fsync_bm, every 10 files", files: 20000, freq: 10, fsyncs: 4000, workload_bytes: 81920000,
      source: "part3/workloads_benchmarks: results/fsync_f10_rep1..5.txt (mean of 5 runs)",
      totals: {"runs": 5, "transactions": 4001, "meta_blocks": 33719, "desc_blocks": 4005, "revoke_blocks": 0, "commit_blocks": 4001, "known_blocks": 33595, "known_changed_bytes": 1855001, "known_runs": 500610, "new_runs": 82668, "logged_bytes": 170905600, "needed_bytes": 2270314}
    },
    {
      id: "fsync100", label: "fsync_bm, every 100 files", files: 200000, freq: 100, fsyncs: 4000, workload_bytes: 819200000,
      source: "part3/workloads_benchmarks: results/fsync_f100_rep1..5.txt (mean of 5 runs)",
      totals: {"runs": 5, "transactions": 4001, "meta_blocks": 218364, "desc_blocks": 4009, "revoke_blocks": 0, "commit_blocks": 4001, "known_blocks": 217283, "known_changed_bytes": 18563907, "known_runs": 5147200, "new_runs": 717641, "logged_bytes": 927229542, "needed_bytes": 22239696}
    },
    {
      id: "varmail1", label: "varmail, 1 thread", fsyncs: 7775, workload_bytes: 194223913,
      source: "part2/finish: results/varmail1_patched_2cpu_rep1..5.txt (mean of 5 runs, vng 2 vCPUs); fsyncs = fsyncfile2+3 ops, workload = filebench write bytes incl. pre-allocation",
      totals: {"runs": 5, "transactions": 7777, "meta_blocks": 46753, "desc_blocks": 7780, "revoke_blocks": 0, "commit_blocks": 7777, "known_blocks": 46703, "known_changed_bytes": 898501, "known_runs": 334555, "new_runs": 25508, "logged_bytes": 255220941, "needed_bytes": 1057728}
    },
    {
      id: "varmail10", label: "varmail, 10 threads", fsyncs: 4613, workload_bytes: 167215958,
      source: "part2/finish: results/varmail10_patched_2cpu_rep1..5.txt (mean of 5 runs, vng 2 vCPUs); fsyncs = fsyncfile2+3 ops, workload = filebench write bytes incl. pre-allocation",
      totals: {"runs": 5, "transactions": 926, "meta_blocks": 15964, "desc_blocks": 928, "revoke_blocks": 0, "commit_blocks": 926, "known_blocks": 15912, "known_changed_bytes": 640424, "known_runs": 223932, "new_runs": 26667, "logged_bytes": 72987443, "needed_bytes": 804921}
    },
    {
      id: "kernel", label: "kernel compilation", fsyncs: 0, workload_bytes: 1682936455,
      source: "part2/finish: results/kcompile_patched_8cpu_rep1..3.txt (mean of 3 runs: linux-5.15.144 defconfig, make -j8, vng 8 vCPUs); workload = du -sb of the tree after the build",
      totals: {"runs": 3, "transactions": 41, "meta_blocks": 24515, "desc_blocks": 116, "revoke_blocks": 12, "commit_blocks": 41, "known_blocks": 19467, "known_changed_bytes": 5175434, "known_runs": 1927303, "new_runs": 284543, "logged_bytes": 101108395, "needed_bytes": 6915504}
    },
  ],

  // Per-commit distribution: quantiles 0..100 %, one run per frequency on a fresh filesystem (KVM guest).
  // The mount commit and the final sync are included.
  commits: [
    { id: "fsync1", label: "fsync every file", source: "commits_f1.log (jbd2_delta_commit tracepoint, bpftrace)",
      dist: {"commits": 4001, "logged": [20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 24576, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 28672, 40960], "needed": [22, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 25, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 71, 77, 78, 79, 80, 80, 80, 80, 81, 81, 81, 81, 81, 81, 81, 82, 82, 82, 82, 82, 82, 82, 82, 82, 82, 82, 83, 83, 83, 83, 83, 83, 83, 83, 83, 83, 83, 83, 83, 83, 83, 83, 83, 83, 83, 83, 83, 84, 84, 84, 7940], "min_ratio": 5.2} },
    { id: "fsync10", label: "fsync every 10 files", source: "commits_f10.log (jbd2_delta_commit tracepoint, bpftrace)",
      dist: {"commits": 4002, "logged": [20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 28672, 36864, 45056, 49152, 49152, 53248, 53248, 57344, 57344, 57344, 57344, 57344, 61440, 61440, 61440, 61440, 61440, 61440, 61440, 61440, 61440, 61440, 61440, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 69632, 69632, 69632, 69632, 69632, 69632, 69632, 69632, 73728, 77824, 5197824], "needed": [23, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 25, 25, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 117, 574, 606, 612, 621, 624, 627, 629, 631, 633, 635, 637, 638, 639, 640, 641, 642, 643, 644, 645, 646, 647, 648, 649, 649, 650, 651, 652, 652, 653, 654, 654, 655, 656, 656, 657, 658, 658, 659, 660, 660, 661, 662, 663, 664, 665, 666, 5263, 5727, 6066, 200471], "min_ratio": 5.0} },
    { id: "fsync100", label: "fsync every 100 files", source: "commits_f100.log (jbd2_delta_commit tracepoint, bpftrace)",
      dist: {"commits": 4002, "logged": [20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 20480, 81920, 114688, 143360, 196608, 249856, 274432, 311296, 331776, 344064, 360448, 368640, 376832, 385024, 389120, 397312, 401408, 405504, 405504, 409600, 413696, 417792, 417792, 421888, 421888, 425984, 425984, 430080, 430080, 430080, 434176, 434176, 434176, 438272, 438272, 438272, 438272, 442368, 442368, 442368, 442368, 446464, 446464, 446464, 450560, 450560, 450560, 454656, 454656, 458752, 471040, 589824, 741376, 8192000], "needed": [22, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 25, 25, 25, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 26, 28, 2330, 3892, 5881, 6018, 6121, 6167, 6196, 6218, 6230, 6243, 6258, 6270, 6282, 6294, 6305, 6317, 6334, 6369, 6392, 6401, 6407, 6413, 6418, 6424, 6429, 6435, 6441, 6447, 6454, 6462, 6491, 10961, 11271, 11465, 11605, 11780, 11908, 12052, 12162, 12334, 12534, 12751, 13055, 13296, 13825, 16302, 16881, 17505, 17975, 18931, 22705, 27003, 347829], "min_ratio": 4.9} },
  ],

  // Smallest logged/needed of any commit in the other workloads (varmail 1 and 10 threads x5, kernel build x3).
  commits_other: { min_ratio: 4.4, fsyncs_per_commit_varmail10: 5.0,
    source: "part2/finish: results/commits/README.md (bench/trace-commits.sh + scripts/commit-stats.py)" },

  // Same patched kernel, delta_stats = 0 (off) and 1 (on), same machine, fresh mkfs per run.
  // Give one value per run, e.g. off: [1.2, 1.3, ...], on: [...]. Set machine, workload and source too.
  perturbation: {
    machine: "KVM guest, 20 vCPUs (i7-13650HX)", workload: "fsync_bm every 100 files, 4000 fsyncs, 15 runs per mode",
    source: "part2/finish: results/perturbation/fsync_patched_vng20cpu_r15_20261213/runs.csv (f = 100)",
    metrics: [
      { label: "Run time", unit: "s", off: [13.059, 12.682, 13.803, 13.169, 12.894, 13.477, 14.002, 12.523, 13.906, 12.928, 12.579, 14.131, 14.273, 13.956, 13.438], on: [15.456, 14.223, 13.788, 13.804, 13.031, 14.716, 13.187, 15.032, 13.552, 14.186, 13.742, 13.723, 14.543, 13.255, 13.842] },
      { label: "CPU time", unit: "s", off: [4.14, 3.91, 4.45, 4.23, 3.87, 4.3, 4.39, 3.89, 4.48, 3.98, 3.84, 4.54, 4.47, 4.42, 4.31], on: [5.47, 4.51, 4.49, 4.37, 4.13, 4.66, 4.14, 4.86, 4.27, 4.51, 4.35, 4.36, 4.63, 4.14, 4.37] },
      { label: "Commit latency", unit: "ms", off: [1.602, 1.575, 1.65, 1.612, 1.609, 1.652, 1.713, 1.531, 1.695, 1.603, 1.545, 1.718, 1.727, 1.695, 1.613], on: [1.769, 1.734, 1.672, 1.69, 1.617, 1.808, 1.646, 1.836, 1.678, 1.742, 1.696, 1.682, 1.79, 1.656, 1.708] },
      // peak growth of MemTotal - MemAvailable during the run: pre-images plus page cache and journal state
      { label: "Peak memory growth", unit: "MiB", off: [42.9, 57.7, 54.7, 94.6, 51.7, 61.3, 60.5, 62.5, 45.4, 80.2, 62.2, 61.4, 75.2, 65.2, 54.0], on: [133.4, 82.0, 84.4, 82.1, 98.4, 97.7, 75.3, 82.6, 94.8, 70.3, 83.1, 70.3, 79.2, 103.6, 100.9] }
    ]
  },

  // quick group + generic/457, 470, 482. "selected" counts the tests xfstests tried; "skipped" are its "Not run"
  // (290, of which 148 need reflink, which ext4 does not have). executed = selected - skipped.
  xfstests: {
    source: "patched-quick.log and vanilla-recheck.log (17 Nov 2026)",
    selected: 691, skipped: 290, failed: 4, failed_also_on_vanilla: 4,
    // 4-5 Dec, same environment: part2/finish results/correctness/xfstests/README.md (vanilla-full, *-diff3, stress455-*)
    vanilla_full: { selected: 692, skipped: 283, failed: 10, same_failures_both_kernels: 10 },
    crash455: { patched_runs: 126, patched_failed: 1, vanilla_runs: 128, vanilla_failed: 0 }
  },

  // ext4 metadata_csum on / off, fsync_bm N=2000 f=1 with the original binary (1000 files), mean of 3 runs.
  checksums: {
    source: "results/fsync_patched-series_n2000_f1_csum-{on,off}_r{1,2,3}.txt",
    needed_on: 136985, needed_off: 105890
  }
};
