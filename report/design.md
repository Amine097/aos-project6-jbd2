# Part 1 — Design: measuring journal byte deltas in jbd2

Status: implemented in `patches/0001`–`0003` (`CONFIG_JBD2_DELTA_STATS`). This note explains
where the pre- and post-images are taken, why they are consistent and transaction-scoped,
why jbd2 semantics do not change, and how the statistics are exposed.

## 1. Background: the life of a journaled metadata buffer

Code references are to Linux 7.1 (8cd9520d).

| Event | Where | What happens |
|---|---|---|
| Handle starts | `start_this_handle()` | The handle joins the **running** transaction T. |
| Buffer joins T | `do_get_write_access()` (`jbd2_journal_get_write_access()` and `get_undo_access()`), `jbd2_journal_get_create_access()` | Under `lock_buffer` + `jh->b_state_lock`, the journal_head is filed on T (`b_transaction = T`, list `BJ_Reserved`). If the previous transaction T-1 is still committing the buffer, it is not moved: `b_next_transaction = T` instead. If T-1 has not logged it yet (`BJ_Metadata`), its current content is first copied out to `b_frozen_data`, so that T can modify the buffer while T-1 logs the frozen copy. If T-1 is already writing the buffer itself to the log (`BH_Shadow` set and no frozen copy), T waits for that IO. |
| Buffer modified | caller, then `jbd2_journal_dirty_metadata()` | Moved to `BJ_Metadata`. A filesystem must get write access before modifying a buffer. |
| T stops running | `jbd2_journal_commit_transaction()` | T_LOCKED: no new regular handle can join, and the commit waits for all T handles to stop (`t_updates == 0`); T_SWITCH releases reserved but unmodified buffers. At T_FLUSH, T becomes the **committing** transaction and a new running transaction can start (new handles wait during T_LOCKED and T_SWITCH). |
| Commit writes a snapshot | `jbd2_journal_write_metadata_buffer()` | For each `BJ_Metadata` buffer, under `b_state_lock`: the data written to the log is `b_frozen_data` if T+1 already made a copy-out, otherwise the buffer itself. Every logged buffer is marked `BH_Shadow` until the log IO completes, including one logged from a frozen copy. Escaping is applied to a copy if needed. |
| Revokes | `jbd2_journal_revoke()`, `jbd2_journal_write_revoke_records()` | Freed metadata blocks get revoke records, written in revoke blocks before the metadata, so that replay does not overwrite reused blocks with stale images. |
| T ends | commit phases 3–7 | Phases 3–4 wait for the log IO and put the shadow buffers on `BJ_Forget`. Phase 5 writes the commit block. Phase 6 calls `__jbd2_journal_refile_buffer()`, which either unfiles the buffer (to the checkpoint list) or, if `b_next_transaction` is set, refiles it to T+1. |

## 2. Where the images are taken

### Pre-image: when the buffer is attached to a transaction

`do_get_write_access()` has exactly two places where a buffer becomes part of the running
transaction T:

1. `!jh->b_transaction`: the buffer is filed on T (`BJ_Reserved`);
2. `attach_next`: the buffer still belongs to the committing T-1, and `b_next_transaction = T`.

At both points we copy the buffer into a pre-image slot of the journal_head
(`b_delta_pre` for `b_transaction`, `b_delta_next_pre` for `b_next_transaction`). If the
buffer is not up to date, there is nothing valid to copy: the slot is marked `NEW`, as for
`get_create_access()` below.

**Why this is the right pre-image.** The copy is taken while holding `b_state_lock` (and
also `lock_buffer` in case 1; in case 2 `do_get_write_access()` has already released it),
before `do_get_write_access()` returns. Every handle of T must go through
`do_get_write_access()` before modifying the buffer, and the second one finds it already
attached (`b_transaction == T` or `b_next_transaction == T`) and returns without copying. So
no handle of T can have modified the buffer yet. Handles of T-1 have all stopped: T-1 is
committing. The content at that point is therefore the state after all earlier
transactions, which is exactly where T starts. In case 2 this is T-1's final image (the same
bytes that are frozen, if a copy-out is made).

**Memory.** These are spinlock sections, so the copy buffer is allocated before taking the
locks: when a copy is needed and none is preallocated, the locks are dropped, the memory is
allocated with `GFP_NOFS`, and the function restarts at `repeat:`. This is the same pattern
jbd2 already uses for `frozen_buffer`. Unlike frozen data, allocation failure is tolerated (no
`__GFP_NOFAIL`): the block is then counted as "no pre-image" (`pre_nomem`).

### Unknown pre-image: `get_create_access()`

`jbd2_journal_get_create_access()` is used when the filesystem fills a newly allocated block
without reading it, for example a new directory block with `.` and `..`, or new extent
blocks. The old content is irrelevant, so we mark the slot `NEW` and diff the post-image
against a **zeroed block**. The number of such blocks is reported too, so the analysis can
also use the other option allowed by the project sheet (count them as full 4 KiB).

### Post-image: the exact data sent to the log

`jbd2_journal_write_metadata_buffer()` decides, under `b_state_lock`, which bytes are written
to the log for this buffer. We diff exactly those bytes, at that point:

- if `b_frozen_data` exists, the next transaction already copied the buffer out and may be
  modifying it; the frozen copy is T's image, and it is what gets logged;
- otherwise the buffer itself is logged. Nobody can modify it while we hold `b_state_lock`:
  a writer from T+1 has to take that lock in `do_get_write_access()`, which makes a frozen
  copy first (the buffer is still on `BJ_Metadata`), or waits on `BH_Shadow`.

The diff is taken **after** the frozen trigger, because a trigger can still change the logged
bytes (in 7.1 ext4 registers one only for orphan-file blocks, to set their checksum; other
metadata checksums are already in the buffer), and **before** escaping, because escaping only
encodes the log format.

The result is a **transaction-scoped** delta: it compares the state at the start of T with
the state that T commits, and therefore includes every modification by any handle of T, and
nothing from T-1 or T+1.

### Unknown post-image: freed blocks and revokes

A metadata block freed in T (for example an extent block of a deleted file) is not logged
(`jbd2_journal_forget()` puts it on `BJ_Forget`, or unfiles it). It produces a **revoke
record** instead. We count the revoke records and their payload (4 bytes, or 8 with the
64-bit feature) in `write_one_revoke_record()`, and the revoke blocks in
`jbd2_journal_get_descriptor_buffer()`. The pre-image of such a buffer is simply dropped.

### Slot lifecycle

All slot changes happen under `b_state_lock`:

- **logged** (`jbd2_delta_logged()`): diff, then free `b_delta_pre`;
- **refiled** to the next transaction (`__jbd2_journal_refile_buffer()`): free whatever is
  left in `b_delta_pre` (buffer reserved but never logged), then move `b_delta_next_pre` to
  `b_delta_pre`;
- **unfiled** (`__jbd2_journal_unfile_buffer()`, covering forget, abort, and the end of
  commit): free both slots;
- **journal_head released**: warns and frees if anything is left (should not happen).

## 3. Why jbd2 semantics are unchanged

- **Read-only on journaled data.** The instrumentation reads the buffer and the frozen copy.
  It never writes them, never changes which list a buffer is on, which buffers are logged,
  the escaping, the tags or the checksums.
- **No change to ordering.** No new IO, no new waits on IO, no barrier. The commit thread
  does the same steps in the same order. The cost is not only CPU (copies and diffs, partly
  while holding `b_state_lock`): there is also the pre-image memory and a larger
  `journal_head`. The one new blocking point is the `GFP_NOFS` allocation in
  `do_get_write_access()`, done with locks dropped, exactly like the existing frozen-buffer
  allocation, and never under the commit thread's locks.
- **No change to recovery.** The on-disk journal format and content are byte-identical, so
  replay is unaffected.
- **Bounded memory.** At most two pre-images per buffer (T-1 and T), freed at the latest
  when the buffer is logged, refiled or unfiled.
- **Can be disabled.** `CONFIG_JBD2_DELTA_STATS=n` compiles everything out (empty inline
  stubs). At run time, `/sys/module/jbd2/parameters/delta_stats` stops the copies and diffs,
  which isolates their cost for the perturbation measurements.

Experimental evidence (details in the final report): the accounting checks of
`scripts/test-delta.sh` on the normal and the lockdep/KASAN/kmemleak debug kernel
(`scripts/debug.config`); forced pre-image allocation failures and journal aborts on the debug
kernel, with no error, leak or report; xfstests on the patched and the unmodified kernel.
CrashMonkey was dropped (TA answer, 18 Nov: it does not build on 7.1).

## 4. Statistics and how users get them

| Interface | Content |
|---|---|
| `/proc/fs/jbd2/<dev>/delta` | Totals since mount or last reset (write anything to reset): blocks logged by kind (known / new / no pre-image / frozen), changed bytes, changed-byte spans and runs, unchanged blocks, descriptor blocks and tag bytes, revoke blocks, records and payload, commit blocks, plus derived `logged_bytes` and `needed_bytes`. |
| tracepoint `jbd2:jbd2_delta_block` | One event per logged block: tid, block number, kind, changed bytes, runs, first and last changed byte. Block numbers can be mapped to ext4 structures (inode table, bitmaps, group descriptors, directories, extent blocks) offline with `debugfs`/`dumpe2fs`, which gives the sources of waste. |
| tracepoint `jbd2:jbd2_delta_commit` | One event per transaction with its main counts (blocks by kind, changed bytes, runs of known blocks, descriptor, revoke and commit blocks, revoke bytes, frozen blocks). It does not carry the spans, `new_runs` or tag bytes, which are only in the `/proc` totals. |

Definitions:

- `logged_bytes` = (metadata + descriptor + revoke + commit blocks) × block size: what the
  journal wrote.
- `needed_bytes` = changed bytes of known blocks + non-zero bytes of new blocks + full blocks
  for missing pre-images + revoke record payload: the lower bound.
- `known_runs` and `new_runs` allow alternative, more realistic bounds that add a per-run
  header (offset + length) to each run of changed bytes.

## 5. Known limitations and open questions

- A buffer freed by `jbd2_journal_forget()`, or invalidated, while T-1 still commits it gets
  `b_next_transaction = T` without passing through `do_get_write_access()`. If T then reuses
  and logs it, it has no pre-image and counts as `nopre` (a full block). This should be rare,
  and the `nopre_blocks` counter shows how often it happens.
- Checksums. jbd2's own checksums (descriptor tags, commit block) are journal format and are
  not counted in `needed_bytes`, like the tags themselves. ext4's in-block `metadata_csum`
  fields (inode, bitmaps, extent and directory tails, group descriptors, superblock) are part of
  the block content: they change whenever the block changes and a byte-granular journal would
  have to replay them for recovery to pass checksum verification, so they count as changed
  bytes. Their weight, fsync_bm N=2000, 4 KiB, freq 1, 3 runs each on a fresh fs that differs
  only by `metadata_csum`/`metadata_csum_seed`: `needed_bytes` 136,985 with checksums vs
  105,890 without (-23 %, about 3.9 B per logged block; 3.6 B in the changed bytes of known
  blocks alone); `logged_bytes` is unchanged
  (`results/fsync_patched-series_n2000_f1_csum-{on,off}_r{1,2,3}.txt`).
- Descriptor tag bytes are reported but not included in `needed_bytes` (TA answer, 18 Nov:
  the lower bound counts changed bytes and revoke records only).
- Block and inode bitmaps of a `BLOCK_UNINIT`/`INODE_UNINIT` group are initialised in memory
  by ext4 before the first `get_write_access()`, so their pre-image is the initialised bitmap,
  not the uninitialised block on disk. This matches the logical state of the filesystem (the
  group descriptor flag defines it), but replay rewrites the whole block.
- Fast commit is out of scope (no instrumentation of `jbd2_fc_*`).
