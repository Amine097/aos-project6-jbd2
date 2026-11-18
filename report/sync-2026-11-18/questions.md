# Questions for the TAs, sync of 18 Nov 2026

We have 5 minutes for questions: ask the **top 6** first, then go down the lists if time is left, or
keep them for the follow-up with the TAs after all teams have presented. Questions are in English (to
read out); the notes in italics are for us.

## Top 6 (ask these first)

1. **[Part 1] What exactly should the lower bound count?** We count bytes that differ between pre- and
   post-image, plus the revoke record payload. Should it also include a per-run header (offset +
   length), the descriptor tags, or the commit block?
   *On a les chiffres pour chaque variante (`known_runs`, `tag_bytes`, `commit_blocks`) : seule la
   définition mise en avant change.*

2. **[Part 2, 25 %] Which motivational results from the ATC '24 Fast Commit paper should we replicate,
   and which journaling statistics do you expect from the kprobes / bpftrace?** For now we trace
   `jbd2_run_stats` (handles, blocks, logged blocks, phase times), commit latency, and our own
   per-transaction delta tracepoint. Is using tracepoints instead of raw kprobes fine?
   *C'est 25 % de la note et la fiche dit seulement « try replicating » : il faut savoir quelles figures
   et quelles métriques ils attendent.*

3. **[Parts 2+3] Perturbation: what baseline and which metrics?** Options: vanilla kernel vs patched,
   or the patched kernel with capture switched off at run time (`delta_stats=0`). Metrics:
   throughput, fsync latency, commit time, CPU, memory? And can timing come from a QEMU/KVM guest, or
   should we use the bare-metal machine offered on Ed?
   *Le staff propose une machine bare-metal (mail à cs477-staff@groupes.epfl.ch avec numéro de projet et
   équipe). Ne rien envoyer sans accord de l'équipe.*

4. **[Part 2] CrashMonkey does not build on 7.1** (its module uses `make_request_fn` and
   `bio->bi_disk`, removed around 5.9; it is tested up to 5.6). Which version will you run? Should we
   port it, or are the xfstests log-writes crash tests (generic/455, 482) enough on our side?

5. **[Part 3] Workload parameters.** Which 3 fsync frequencies would you consider meaningful? For the
   kernel compilation: which kernel version, config and `-j`, and should the source and build tree
   live on the instrumented filesystem? For varmail: keep the artifact's `varmail_1.f` /
   `varmail_10.f` unchanged, including the run duration?

6. **[Part 1] Unknown pre-image: zeroed buffer or full 4 KiB?** We diff blocks from
   `get_create_access()` against zeroes and count them separately, so both variants are available.
   Which one do you want as the headline number?

## Part 1: patch and architecture

7. **Is "content when the transaction first gets write access" the pre-image you expect?** When the
   buffer still belongs to the committing transaction, T's pre-image is taken at
   `b_next_transaction` attach time, i.e. T−1's final image.
   *Vérifier que leur « pre-image » est par transaction, pas par handle ni par opération.*

8. **Same block in two consecutive transactions (frozen buffers).** T's post-image is its frozen
   copy, and T+1 gets that same content as pre-image. Is that the semantics you have in mind?

9. **Checksums (`metadata_csum`): count them as changed bytes, or report them separately?** We count
   them (a byte-granular journal would need them too).

10. **The grading says capture "does not perturb the journal's performance", the sheet says perturbing
    benchmark performance is fine.** Is the expected answer "same IO, same ordering, same log format",
    plus a measurement of the CPU cost?

11. **Block freed in a transaction that already logged it in an earlier one:** we count only the
    revoke record and drop its pre-image. OK?

12. **Uninitialised bitmaps (`BLOCK_UNINIT`)** are initialised in memory before the first write
    access, so our pre-image is the logical state, not the on-disk block. Acceptable, or count them as
    unknown pre-image?

13. **Deliverable format: a series of 3 patches, or a single patch?**

## Part 2: journaling statistics and correctness

14. **xfstests: which groups (`quick` or `auto`) and which ext4 configuration will you run?** Is "same
    failures as vanilla 7.1" the acceptance criterion? Are documented exclusions acceptable?
    *Notre run local : `quick` + log-writes, 4 échecs qui échouent aussi sur vanilla (398 keyctl, 563
    cgroup, 794 et 805 qui sont des bugs 7.1).*

15. **Should the correctness evidence also cover recovery explicitly** (crash during commit, replay
    with our kernel), beyond xfstests and CrashMonkey?

16. **Memory overhead:** is reporting the peak number of pre-images (≤ 2 per journaled buffer) enough,
    or do you want a measured kernel memory number?

## Part 3: workloads and analysis

17. **What should the analysis of "sources of journal byte overhead" contain?** We plan a breakdown
    by metadata type (inode table, bitmaps, group descriptors, directories, extent blocks) using the
    block numbers of our per-block tracepoint. Is that what you expect?

18. **fsync_bm quirk:** the loop counter is incremented twice (N files create N/2) and its "total
    time" is CPU time. Keep the artifact binary unchanged for comparability, or fix it?

19. **Storage:** our test disk is a virtio disk backed by a file. Byte counts do not depend on it, but
    does the device type matter for what you expect in the evaluation?

20. **Is the ext4 fast_commit comparison worth the time,** or is it really optional compared to a
    deeper analysis of ext4 without fast_commit?

## Presentation and report

21. **Will there be a rubric for the presentation and sample reports/slides from last year** (the
    guidelines say so)? When?
22. **Should the correctness argument in the report be informal, or do you expect a specific form?**
