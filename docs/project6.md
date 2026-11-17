# Project 6: official description and grading

Verbatim transcription of the course documents (CS-477, autumn 2026), so they can be read and
searched on GitHub. The original PDFs are in [`official/`](official/):

- [`Projects.pdf`](official/Projects.pdf): the 7 project sheets; Project 6 is on pages 6–7.
- [`project-gradings.pdf`](official/project-gradings.pdf): grading per project; Project 6 is on page 2.
- [`Guidelines.pdf`](official/Guidelines.pdf): general rules.

If this transcription and a PDF disagree, the PDF wins.

---

## Project 6: ext4 Journal Write Overhead Instrumentation

**Summary**: This project investigates how much excess data ext4's jbd2 journaling module writes per
transaction. Under default data=ordered journaling, ext4 snapshots full 4KB block images of all
modified metadata blocks when journaling, even if an operation only modifies a few bytes within said
block. Students will develop a standalone kernel instrumentation patch atop the pinned course v7.1.0
kernel that saves metadata pre-images before modification and compares them with the committed state
of transaction blocks. With this, we can establish a lower bound on the number of bytes to log in the
journal while keeping other jbd2 semantics (ordering guarantees, full recovery protocol) identical.

First, you will need to understand exactly what content is snapshotted in journal blocks, as well as
the paths by which ext4 interacts with the jbd2 journal. Importantly, you must understand when a file
system's buffer is marked as belonging to a transaction; when a transaction ends; how a transaction
writes out a consistent snapshot of the file system metadata's state to disk; when a new transaction
begins; and what happens if a newly running transaction attempts to modify a block that a committing
transaction aims to flush.

Then, you must determine an appropriate point at which you can snapshot the initial state of a
buffer, and when you can determine a consistent, transaction-scoped post image. Then, you must
determine how to aggregate and report the exact byte difference between the pre- and post-image. It
is fine if your implementation perturbs benchmark performance.

Afterward, you will determine this lower bound for a class of micro- and macro- benchmarks by running
a subset of the evaluation suite from the ATC '24 ext4 Fast Commit (ext4-fc) paper.

To limit the scope, you are only required to add instrumentation for ext4 without fast-commit (ext4
w/o fc). However, in evaluation, you may compare against ext4-fc, which delays batch commit longer
than ext4 w/o fc.

**Expected Deliverables:**

- A patch atop Linux v7.1.0 commit 8cd9520d35a6c38db6567e97dd93b1f11f185dc6
- Evaluation and analysis atop 3 workloads from
  <https://github.com/harshadjs/fast-commit-atc-2024/tree/main/benchmarks>:
  - fsync_bm with 1 thread and 3 chosen synchronization frequencies
  - Filebench varmail with the ext4-fc artifact's 1-thread and 10-thread workloads
  - Kernel Compilation
- A report explaining why the chosen methodology collects consistent, transaction-scoped deltas
  without affecting jbd2's correctness

We will also evaluate that your instrumentation changes do not alter the correctness of the jbd2
protocol by running xfstests regression tests (git@github.com:kdave/xfstests.git), as well as the
CrashMonkey test suite (<https://github.com/utsaslab/crashmonkey>)

**Links:**

- Arpaci-Dusseau and Arpaci-Dusseau. *Operating Systems: Three Easy Pieces: Crash Consistency: FSCK
  and Journaling*. Introductory background on transactions, journaling, and recovery.
- Mohan, Kadekodi, and Chidambaram. "Analyzing I/O Amplification in Linux File Systems." APSys 2017.
- Chen et al. "Fine-grained Metadata Journaling on NVM." MSST 2016. Focus on the motivation and
  clean/dirty-inode analysis in Figure 2.
- Shirwadkar, Kadekodi, and Tso. "FastCommit: Resource-efficient, Performant and Cost-effective File
  System Journaling." USENIX ATC 2024. Motivation and optional comparison; benchmark artifact.

**Extra Notes/Edge Cases:**

There are 2 major exemptions where we do not know at least some state of a buffer:

- *When a valid pre-image is unknown.* E.g. when creating a directory, the "." and ".." directory
  entries are written to a newly allocated block. Regardless of whether the block is empty or has
  prior content, the new directory entries are blindly written to the new block without first reading
  out the block's contents. In these cases, you may either report the full block image (4KB) as being
  modified or use a 0-initialied 4KB buffer as the pre-image.
- *When a valid post-image is unknown.* For instance, when deleting a file, its extent blocks are
  freed, but not zeroed-out. Here, because the post-image of the block is not actually journaled, you
  may record no after-image payload for that block. However, you must also log the bytes required for
  **revocation records**, extra metadata markers indicating a block has been freed.

---

## Grading (project-gradings.pdf, Project 6)

**[25%] Motivational Experiments:**

- Run motivational experiments atop ext4 with data=ordered mode and *without* fast commit enabled
  using the provided fsync_bm and varmail benchmarks. Try replicating motivational experiments shown
  in the ATC '24 Fast Commit paper
- In addition to the workloads, use the jbd2 kprobes with perf/bpftrace to extract relevant kernel
  journaling statistics

**[25%] Existing Code Investigation + Solution Architecture**

- Explain where in the journaling path to safely acquire pre/post images of journaled blocks, and
  why capturing at these points does not perturb the journal's performance.
- Specify your system architecture: how will you collect images, gather statistics, and expose them
  to users?

**[30%] Implementation**

- Acquire pre/post images of buffers and report overhead bytes
- Handle cases where either pre- or post- image is unavailable

**[20%] Analysis**

- Run the 3 listed application benchmarks
- Evaluate sources of journal byte overhead
- Evaluate perturbation of system

---

## General rules (Guidelines.pdf)

Teams of 4. The final grade is determined by 2 deliverables:

- 50% (20% course grade) from the end-of-semester presentation
- 50% (20% course grade) from the final report and project-specific deliverables.

A comprehensive rubric for the presentation will be provided at the end of the semester, together
with sample reports/slides from the prior semester.
