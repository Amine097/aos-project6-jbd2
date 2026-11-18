# TA answers, sync of 18 Nov 2026

Numbering follows the slides: 1–6 on slides 9–10, then 7–14 on the backup slide 11, read column by
column (left column = Part 1, right column = Parts 2/3/All). Raw answer as noted during the session,
then what it means for us.

| # | Question | Answer | Decision |
|---|---|---|---|
| 1 | What should the lower bound count? Add run headers, descriptor tags? | no | Lower bound = changed bytes + revoke record bytes. No encoding overhead (headers, tags, commit block). |
| 2 | Which ATC '24 results to replicate, which jbd2 stats? | the key measure: for X fsyncs, the number of real commits, and for each commit the distribution of journal bytes and of minimum journal bytes, plus the workload bytes alone | Over X fsync calls: (A) number of real jbd2 commits (fsyncs batched per commit) per fsync frequency; (B) per-commit distribution of logged bytes vs minimum (delta) bytes vs workload bytes; (C) amplification = logged / workload bytes and minimum / workload bytes per workload. Clarified after the session: "x xfsyests" meant X fsyncs. |
| 3 | Perturbation: baseline, metrics, machine? | workload doesn't matter; same machine hardware, capture on and capture off, and analyse | Baseline = same kernel with `delta_stats=0` vs `=1`, on one machine. Any workload. No vanilla kernel needed for perturbation. |
| 4 | CrashMonkey on 7.1? | don't care | No CrashMonkey port. xfstests (incl. log-writes 455/482) is enough. |
| 5 | Workload parameters (3 fsync frequencies, ...) | pick three: one frequent, one larger, one in the middle | Choose e.g. f = 1, a middle value, a large value (odd values because of the fsync_bm quirk, unless the binary is fixed, see 13). |
| 6 | New blocks: diff vs zeroes or full 4 KiB? | 0 is good | Headline uses a zeroed pre-image. |
| 7 | Pre-image per transaction, not per handle? | transaction | Confirmed: per transaction. |
| 8 | Frozen buffers handled as on slide 3? | ok | Confirmed. |
| 9 | Recomputed checksums: count or report apart? | no; checksums are "just journal data", not important, no point counting them | Read as jbd2's own checksums (descriptor tags, commit block, `journal_csum`): journal format, already not counted (see 1). ext4 in-block `metadata_csum` fields are block content and stay counted. Patch unchanged. Weight measured (fsync_bm N=2000 f1, 3 runs each): lower bound 136,985 B with `metadata_csum` vs 105,890 B without (-23 %), see `report/design.md` section 5. |
| 10 | Patch: series of 3 or single? | ok | Series of 3 is fine. |
| 11 | xfstests: quick or auto, "same as vanilla" OK? | ok | `quick` + "same failures as vanilla" is the criterion. |
| 12 | Overhead breakdown by metadata type expected? | no | Not required (still possible as extra analysis). |
| 13 | fsync_bm quirk (N → N/2 files): keep the binary? | alter the binary | Fix fsync_bm (double increment; use wall time) and document the change. |
| 14 | Presentation rubric and sample reports? | will come | Wait. |

## Scope

Grading points are given only against the grading description: no optional work (no ext4-fc
comparison, no extra breakdowns).
