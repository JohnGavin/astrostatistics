# Plan 0038: a GitHub Actions pilot of the shard run (GitHub issue #10)

Written 2026-12-03, branch `feat/actions-shard-pilot`, BEFORE any workflow, guard, parser or setting for it exists and
before any shard has run on GitHub Actions. This plan is committed alone. The predictions, the decision rules and the
settings table below are not edited afterwards; results go in a separate commit, under "Results".

Terms used. MAST is the Mikulski Archive for Space Telescopes, where the light-curve files are fetched from. HF is
Hugging Face, where the derived tables are hosted. HTTP 429 is the server's "too many requests" answer. RSS is the
resident set size of a process, the memory it holds in RAM. A matrix is a GitHub Actions job that is started once per
value of a list (here once per shard), each copy on its own machine.

## Question

Plans 0020 and 0021 showed that one detector (camera 1, CCD 3, 63,412 stars, 254 shards of 250 stars) can be fetched,
reduced, hosted and searched in shards, and that fetching is the bottleneck of a whole sector: 4.31 h at 8 workers for
one detector, about 42.7 h for the sector (plan 0020, "Sector extrapolation"), which is more than the laptop may be asked to
run (the laptop runs short jobs only). Issue #10 asks for a sector-scale plan. Before that plan is written, one question
decides its shape:

**Can a shard run as one job of a GitHub Actions matrix (fetch, reduce, write, search, upload, read back), on a hosted
runner, within its limits and at a rate close enough to the laptop's that a whole sector is worth running that way?**

Nothing here runs a sector. It runs a few shards of one detector to a NEW dataset, to measure what a hosted runner does
that the laptop did not show: MAST and HF behaviour from a data-centre address, time and memory per shard, several jobs
uploading to one prefix at once.

## Design

**Scope: 4 shards, 1,000 stars, of the second detector.** The pilot detector is the second row, by number of target-list
stars, of `plans/ccd_slice_selection.csv` (camera 4, CCD 4, 53,503 stars; the first row, camera 1 CCD 3, is the detector of
plans 0020 and 0021). It is taken from that table by rank (`pilot_detector_rank`), not named by hand, and the run
recomputes the table's star count for it and stops if it differs. Why a second detector and not the first: nothing the
pilot writes can then collide with, or be confused with, the hosted production shards, and the run shows that the shard
path is not specific to one detector. Why 4 shards: the matrix is then 4 jobs started together, enough to see jobs
overlap in time and upload to one prefix at once, and small enough that a failure costs little (4 shards x 250 stars,
`shard_size` of `CONFIG_CCD_FULL`, unchanged; the shards are the first 4 runs of consecutive `tic_id`s of that detector, as
`make_shard_jobs()` cuts them). Because the first shards hold the lowest `tic_id`s, the 1,000 stars are not a random
sample: the pilot measures throughput and behaviour, and no result about the stars is drawn from it.

**One job = one shard**, the same functions as plans 0020 and 0021, unchanged: `fetch_reduce_sector()` and
`process_shard()` (plan 0020), then `search_shard()` (plan 0021) on the shard's cadences file, then the batch upload and
Hub listing check of plan 0020 (`shard_upload_batch()`). No targets store and no crew workers: a job is one R process, so
its peak RSS is one number. Protected files are not edited.

**Two workflow jobs, `workflow_dispatch` only.** `preflight` (checks the settings and the guard, prints the plan, makes the
list of shards) and `shard` (the matrix, one job per shard, `fail-fast: false` so a failed shard does not hide the
others). There is no merge or compaction step in the pilot. The workflow has no `schedule`, `push` or `pull_request`
trigger.

**The new HF location.** A new, public dataset created by the owner, named in `CONFIG_PILOT$pilot_hf_repo`, and inside it
the folder `pilot/<detector>-<label>` (one folder per run, the label an input of the run). It holds only derived public
QLP light-curve tables, like the hosted production dataset; no personal data. Public because the uploader's Hub listing
check sends no token (plan 0020).

**The guard** (`R/pilot_guard.R`, a code check, not a convention): before any request or write the pilot refuses (exit 3 for
a refusal that is not a test result, and nothing is written) when
- the pilot dataset is the production dataset (`CONFIG$hf_repo`) or is not set;
- the pilot prefix does not match the pilot pattern (`pilot/` then letters, digits, `.`, `_`, `-`, one folder deep), or is
  empty, or equals, contains or lies inside any prefix the project already publishes or reads, which is derived from every
  `hf_prefix` and `hf_source_prefix` in `config.R` and every `ccd/...` path literal in `R/`, `scripts/` and the tests, not a
  typed list;
- in `preflight`, the prefix already exists on the Hub (a 200 answer), or the Hub cannot say (neither 200 nor 404:
  INDETERMINATE, refuse). The matrix jobs check the first two rules only, because the first shard to upload creates the
  prefix and the others append to it; the append mode of `scripts/upload_hf.sh` still refuses any single path that exists.

**Secret.** A fine-grained HF token, write access to the one pilot dataset and nothing else, created by the owner and set
as the repository secret `ASTRO_PILOT_HF_TOKEN`. The workflow passes it as the environment variable `HF_TOKEN` to the
upload step only, never to the step that fetches and searches, never in a command line, never printed. No file holds it.
Without the secret the upload step fails with the uploader's INDETERMINATE exit (3) and nothing is written.

**The `hf` command line.** Not in the project's Nix shell. The upload step runs `scripts/upload_hf.sh` inside
`nix/pilot-hf.nix`, a small shell on the same pinned package set as `default.nix` that provides it (checked 2026-12-03: the
pinned set holds `huggingface-hub` 0.35.3 with the `hf` program). The project's shell, and so its cache key, is untouched.

**Triggers, costs and limits.** `workflow_dispatch` only; started by the owner or on the owner's word. The repository is
public, so hosted minutes are free; the structural rules of `tests/testthat/test-ci-budget.R` still apply (a timeout, a
cancelling concurrency group, the `# hosted-ok: public repo` line). GitHub limits one job to 6 h and one matrix to 256
jobs; the pilot uses neither: its job timeout is `pilot_job_timeout_minutes` (150), sized as the longest the plan allows
(a cold Nix build of up to 68 minutes, from the note in `.github/workflows/tests.yml`; the fetch at 4 times the laptop
median, about 30 minutes; the search about 4 minutes; the upload and read back at most 10 minutes: 112 minutes, with a
third of margin). The concurrent-job limit of the owner's GitHub plan is NOT assumed: 4 jobs cannot show it, and it is read
from GitHub's documentation before a sector plan.

## What is measured

Per shard job, one line `PILOT_TIMING {json}` in the job log per phase, parsed by committed, tested code
(`R/pilot_record.R`, `scripts/record_actions_pilot.R`) into `plans/actions_pilot_shards.csv`; nothing is copied by hand.

| Quantity | How | Compared with |
|---|---|---|
| fetch, reduce and write seconds | `fetch_seconds` + `write_seconds` of `process_shard()` | the median of `seconds` over `plans/ccd_full_branches.csv` (254 shards; plan 0020 reports 452) |
| the download part | `download_seconds` (sum of the manifest's per-star downloads) | the same file's shards table, `plans/ccd_full_shards.csv` |
| search seconds | `search_seconds` of `search_shard()` | the median of `search_seconds` over `plans/ccd_search_shards.csv` |
| usable stars and rows | `n_usable`, `rows_kept` | rows per usable star and usable share of `plans/ccd_full_shards.csv` (a different detector: a sanity band, not an equality) |
| setup seconds | target list download, detector classification | reported, not judged |
| peak memory | `VmHWM` of the job's R process (Linux), bytes | the 2 GB bound of plan 0020 D2 (`pilot_rss_max_gb`) |
| MAST 429 | the number of stars whose final download failure is HTTP 429 | see "A lower bound" |
| HF 429 | the number of times "429" appears in the upload step's output, and the number of upload attempts | see "A lower bound" |
| upload seconds, read-back seconds | `shard_upload_batch()` and the read back of the hosted cadences file | plan 0020's 13 to 33 s per batch (a batch there was 8 shards) |
| job start and end time | `started_utc`, `finished_utc` | whether the 4 jobs overlapped |

**A lower bound.** `R/fetch.R` is protected and records only the last failure of a star's download, not the retries that
succeeded, so a MAST 429 that a retry got past is not counted, and the same holds for the `hf` program's own retries. The
counts are lower bounds; the pilot reports them as such and the decision uses the share of stars that FAILED on a 429, which
is exact. A silent retry storm shows up in the seconds, not in the counts.

**Predictions** (from plans 0020 and 0021, written now): fetch, reduce and write between 0.5 and 2 times the laptop
median; peak RSS under 1.5 GB (plan 0020 measured a maximum of 1.25 GB); no star failed on a 429; usable share about
0.58 and about 7,900 rows per usable star (the medians of `plans/ccd_full_shards.csv`); all 4 shards uploaded at the first
try; the hosted read back equal to what was written.

## Decision rules (fixed before running)

Quantities, for one dispatch of the workflow with all its shard jobs. B_fetch is the median of `seconds` in
`plans/ccd_full_branches.csv`; the ratio is the median over the shard jobs of (fetch + write seconds) divided by B_fetch.

**GO** (a sector run as a job matrix is worth a full-sector plan) iff ALL hold:

- **P1, complete.** Every shard job finished and printed its upload line; every one of the pilot's stars has a manifest row;
  stars that are not `ok` are under `pilot_nonok_max_share` (2 %, as plan 0020 D1); the Hub listing shows every file of
  every shard with its local size (and SHA-256 where the Hub reports one); the read back of every shard's hosted cadences
  file has the rows, row groups and column sums that were written.
- **P2, rate.** The ratio is at most `pilot_fetch_ratio_go` (2).
- **P3, memory.** Every job's peak RSS is at most `pilot_rss_max_gb` (2 GB).
- **P4, rate limits.** Stars that failed on a MAST 429 are under `pilot_429_max_share` (1 %), and every shard uploaded
  within `pilot_upload_tries` (3) attempts.

**NO-GO** iff ANY holds: a read back disagrees with what was written; a Hub listing shows a file with the wrong size or
SHA-256; non-ok stars are `pilot_nonok_max_share` or more; the share of stars failed on a 429 is
`pilot_429_max_share` or more; any peak RSS is over the bound; the ratio is over `pilot_fetch_ratio_nogo` (4); a shard did
not upload within the tries although the Hub and the token were readable.

**INDETERMINATE** otherwise, which is: fewer shard jobs reported than were started (a cancelled or timed-out job, a lost
runner); the Hub or the token could not be read (the uploader's exit 3, a read back that could not be made); or the ratio is
above 2 and at most 4, which is measured but neither a go nor a no-go by the thresholds above. An INDETERMINATE result is
never counted as a pass; it is repeated, or the owner decides whether the slower rate is acceptable, and the decision is
written down with its date.

The verdict is computed by code from `plans/actions_pilot_shards.csv` and the thresholds in `CONFIG_PILOT`
(`pilot_verdict()`), written to `plans/actions_pilot_verdict.csv`; a test keeps the thresholds in the table below equal to
`CONFIG_PILOT`.

| config key | value |
|---|---|
| `pilot_detector_rank` | 2 |
| `pilot_shards` | 4 |
| `pilot_max_shards` | 8 |
| `pilot_fetch_ratio_go` | 2 |
| `pilot_fetch_ratio_nogo` | 4 |
| `pilot_rss_max_gb` | 2 |
| `pilot_nonok_max_share` | 0.02 |
| `pilot_429_max_share` | 0.01 |
| `pilot_upload_tries` | 3 |
| `pilot_job_timeout_minutes` | 150 |

## Verification

1. **The Hub's listing** of the new prefix, checked in every job by `shard_upload_batch()` (plan 0020): each of the 4
   files of a shard present with the local byte size and, where the Hub reports it, the SHA-256.
2. **A read back of the hosted cadences file** of every shard with `compare_hosted_file()` (the check behind
   `scripts/verify_hf.R`): rows, row groups and the sum of every numeric column against the file that was written.
   `scripts/verify_hf.R` itself cannot be pointed at the new prefix: it reads one `cadences.parquet`, a README and a
   MANIFEST with row groups and column sums, the layout of plan 0019's single-file slice, and the sharded layout has none of
   them. Running it there would end INDETERMINATE for a reason unrelated to the data. The function it calls is used
   instead, on the shard layout.
3. **A comparison with the laptop run**: the seconds, usable share and rows per usable star against
   `plans/ccd_full_branches.csv` and `plans/ccd_full_shards.csv` (the rows above).
4. **The guard** has tests that fail first (a production prefix, an empty prefix, a prefix inside a published one, the
   production dataset, an unreachable Hub) and then pass.

## What is left for a full-sector plan

Whatever the verdict, this pilot does not settle: the concurrent-job limit of the owner's plan and so the wall time of
2,515 shards (reported as a table for stated numbers of concurrent jobs, not judged); how a whole sector is cut into
matrices of at most 256 jobs, or into jobs of several shards; the layout (shards split into per-detector folders and a
sector index, plan 0020 "What would need to change") and the 53 GB on HF's free tier; compaction; the dataset's HF storage
limits; MAST's behaviour under 256 simultaneous clients, which 4 cannot show; and what to do about a Nix cold start on every
job. If the verdict is GO, those are the contents of that plan; if NO-GO, the numbers say whether the laptop with more
workers or another host is the next option.

## Reproduce

    Rscript --vanilla scripts/pilot_preflight.R --label=<label>              # the guard and the plan, no write
    Rscript --vanilla scripts/pilot_shard.R --shard=1 --phase=compute        # one shard, locally: needs network
    Rscript --vanilla scripts/record_actions_pilot.R <log file> <run id>     # the parser of the job logs

The owner starts the workflow by hand after creating the pilot dataset and the secret; nothing here triggers it.

## Results

Not yet run.

## Amendment 1 (2026-12-03, before any run)

Written after a review of the code of this pilot and before any workflow run exists. Nothing above is edited. Where this
amendment and the text above differ, this amendment holds. No shard has run on GitHub Actions; no number below comes from a result.

**A1. A broken search is a NO-GO (P1 gains a clause).** The first version of the verdict never read the search counts, so a
job whose search (astropy through reticulate) failed for every star could still be GO. P1 now also requires: the stars whose
search raised an error, `n_search_error`, divided by the stars the search handled, `n_search_ok + n_search_error`, both summed
over the shard jobs, are under `pilot_search_error_max_share` (0.02). At or over it is a FAIL and so a NO-GO. If the search
handled no star at all (the denominator is 0) the check is INDETERMINATE, because the 1,000 stars are expected to leave
usable ones and a search that ran on none is not a result. 0.02 is the bound plan 0020 D1 sets for stars that are not `ok`,
reused for a star lost in the search; plan 0021 recorded 0 errored branches, so a pass leaves a wide margin. The setting is
`pilot_search_error_max_share`, in the table below.

**A2. What the 2 GB bound applies to, and an unknown peak.** The bound applies to the WHOLE process: `VmHWM`, the process's
own peak resident memory, of the compute step and of the upload step, each at most `pilot_rss_max_gb` (2 GB, decimal: 2 x
10^9 bytes). Why the whole process: plan 0020 D2 bounds the "worker peak RSS", which is a worker process's peak with R,
reticulate and astropy loaded (about 0.3 to 0.45 GB, plans 0020 and 0021) and a shard's work on top, and plan 0021 measured
0.96 GB on that basis; a job here is one such process, so its `VmHWM` is the same quantity and the 2 GB bound and the
measured 0.96 GB stay comparable. The runner's own limit (a hosted runner has more memory than the laptop's 2 GB share per
worker) is not what the bound protects. To show how much of the peak is the shard's work, the compute step also records
`setup_rss_bytes`, the `VmHWM` after the setup (target list, classification, detector check, shard choice) and before any
request for the shard; the increment (peak minus setup) is reported as `shard_rss_increment_bytes`, not judged. A job that
reported a phase whose peak is missing (`NA`: no `/proc`, a line that did not parse) makes the memory check INDETERMINATE,
unless another reported peak is over the bound (a FAIL outranks it). The first version dropped a missing peak and judged the
rest; a job whose peak is unknown cannot be called within the bound.

**A3. What P4 detects.** P4's rate-limit rule detects HTTP 429 only: the share of stars whose final download failure was
HTTP 429. Other overload signs (HTTP 503, connection resets, timeouts) are not counted by it; they are covered by P1's
non-ok share (a star that failed to download is not `ok`) and by P2's seconds. `n_429_hf`, the number of times "429" appears
as a whole number in the upload step's output, is REPORTED ONLY and is neither a lower nor an upper bound: it counts a status
printed again in an echoed line and again on every attempt, and it misses the `hf` program's silent retries. The text above
that calls the counts "lower bounds" is read that way for the MAST count only (the exact count of stars that failed on a 429
is a floor of the 429s met, since retries that succeeded are not recorded).

**A4. Wiring that changes no rule.** (a) The read back of the hosted cadences file runs as its own third step, without
`HF_TOKEN`: the pilot dataset is public and the read back is anonymous, so the step that holds the token runs less code. It
prints its own log line (phase `readback`: `readback_state`, `readback_seconds`, its peak memory, its finish time), and the
memory check of A2 covers its peak too. The upload line no longer carries the read back fields. (b) A shard whose stars gave
no usable row writes no cadences file; its upload status is the new `no_usable_star` (nothing to upload or read back, the
step exits 3), which is INDETERMINATE in the verdict, not a pass and not a failure of the Hub. (c) The report of the projected
sector hours uses the numbers of concurrent jobs 4 (the pilot's `pilot_shards`, read from there), 20 and 256. 256 is GitHub's
matrix limit. 20 has no machine-readable source in the repository and is a MANUAL figure to confirm in GitHub's
documentation for the free plan on public repositories (issue 51); the projection is reported and never judged, so it
decides nothing. (d) The workflow's checkouts do not persist the repository token (`persist-credentials: false`).

Settings added by this amendment (the earlier table is unchanged; a test keeps this row equal to `CONFIG_PILOT`):

| config key | value |
|---|---|
| `pilot_search_error_max_share` | 0.02 |

## Result of run 47533762038 (2026-12-05)

Appended after the run; nothing above is edited. The run is
[47533762038](https://github.com/JohnGavin/tess-transit-search/actions/runs/47533762038): `workflow_dispatch`, the
workflow's default inputs, 4 shard jobs of one dispatch. The tables are written by `scripts/record_actions_pilot.R` from
the job logs and are the source of every number here: `plans/actions_pilot_shards.csv` (one row per shard job) and
`plans/actions_pilot_verdict.csv` (one row per check, computed by `pilot_verdict()` from the thresholds of the table
above). The values below are copied from the verdict table, rounded; where they differ, the CSV holds.

**Verdict: GO.** Every judged check passed.

| check (P rule) | value | bound | state |
|---|---|---|---|
| reported (P1) | 4 of 4 shard jobs | 4 | PASS |
| nonok_share (P1) | 0 | under 0.02 | PASS |
| search_error_share (P1, amendment A1) | 0 | under 0.02 | PASS |
| upload (P1) | 4 of 4 | 4 | PASS |
| readback (P1) | 4 of 4 | 4 | PASS |
| fetch_ratio (P2) | 1.04 | at most 2 | PASS |
| peak_rss_bytes (P3) | 0.975 x 10^9 | at most 2 x 10^9 | PASS |
| failed_429_share (P4) | 0 | under 0.01 | PASS |
| upload_attempts_max (P4) | 1 | at most 3 | reported, within the bound |

Against the predictions: fetch, reduce and write at 1.04 times the laptop median (predicted 0.5 to 2); peak memory 0.975 x
10^9 bytes (predicted under 1.5 x 10^9); no star failed on a 429; all 4 shards uploaded at the first try; every read back
equal to what was written. One prediction missed, a reported-only one: the usable share (see below).

**The Hub, read anonymously after the run (2026-12-05).** The listing of the pilot dataset's `pilot` folder
(`https://huggingface.co/api/datasets/JohnGavin/tess-qlp-actions-pilot/tree/main/pilot`, no token) shows one run folder,
`s0098-cam4-ccd4-p1`, with 4 subfolders (`by_star`, `cadences`, `cadences_10min`, `cadences_30min`) and 16 files, 4 per
shard, which is the `n_files` of the 4 upload rows in `plans/actions_pilot_shards.csv` (4 jobs, 4 files each). For
shards 1 and 2 the Hub sizes of the shard's 4 files add up to that table's `bytes` for the shard (checked by hand: 60023197
and 60749181), so the hosted files have the written size; the Hub listing check of every job (`shard_upload_batch()`) is
the judged check, and it passed.

**Reported only, and what they mean for the next plan.**

- **Search, not fetch, dominates a runner job.** `search_ratio` is 6.36: the median search seconds per shard on the
  4-core hosted runner is about 6.4 times the laptop median of plan 0021. Fetch, reduce and write (P2) ran at about the
  laptop rate, so the search is the slow part of a job. A full-sector plan has to plan for the search seconds per star on
  a runner, not assume the laptop's median of plan 0021.
- **Usable share and rows per usable star differ from the laptop baseline, as the plan allowed.** The baseline (plans 0020
  and 0021) is camera 1, CCD 3; the pilot detector is camera 4, CCD 4, a different CCD, and the plan called these two rows a
  sanity band, not an equality. The pilot's usable share is 0.976 against the laptop median of 0.576 and its rows per
  usable star 12062 against 7892; the plan predicted about 0.58 and about 7,900, so this prediction missed by a wide margin.
  The pilot's 1,000 stars are the lowest `tic_id`s of the detector, not a random sample, so the table does not say which of
  detector, sample or setting explains the gap; it is not judged and nothing about the stars is concluded from it.
- **Memory**: the median peak after setup is 0.35 x 10^9 bytes and the shard's own increment 0.61 x 10^9, so one shard
  leaves about 1 x 10^9 bytes of the 2 x 10^9 bound.
- **Time**: the median job takes 1315 s (about 22 minutes; setup, fetch, write, search, upload, listing and read back, not
  the runner start or the Nix restore); the 4 jobs overlapped in time (their recorded starts are within about 1.5
  minutes of each other, so they uploaded to one prefix at once); the longest shard job ran about 28 minutes between its
  recorded start and the end of its read back.
- **Rate limits**: `mast_failed_429_stars` 0 (exact); `hf_429_text_count` 0 (reported only, A3).
- **Projected sector hours** (shards of the sector divided over the jobs, times the median job; reported, never judged,
  and 20 concurrent jobs is the MANUAL figure of amendment A4c): 230 hours at 4 jobs, 46 at 20, 3.7 at 256. They use the
  median job of these 4 shards, and MAST under 256 simultaneous clients is not shown by 4.

**What GO allows.** Per the plan: a GO means a sector run as a job matrix is worth a full-sector PLAN. It is not a
full-sector run, and nothing here starts one. That plan has still to settle what the pilot said it does not: the
concurrent-job limit of the owner's plan and so the wall time of the sector's shards; how a sector is cut into matrices of
at most 256 jobs or into jobs of several shards; the layout and the dataset's storage on HF's free tier; compaction;
MAST's behaviour under many simultaneous clients; the Nix cold start on every job; and, from this result, the search time
per star on a runner.
