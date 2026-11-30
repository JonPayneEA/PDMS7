# compare_rain.R into functions: plan

Status: agreed 2026-11-30, with the three recommendations taken and three PRs in place of
six. This covers phase 2 of the refactor agreed with `rain.yml` (phase 1, 0.53.0). Phase 3, `compare_rain(settings)`, is sketched at
the end.

## Why

`inst/scripts/compare_rain.R` is 4,452 lines. It holds most of the rain comparison's logic:
its ranking, its recommendation, the hand-off to calibration. That logic lives in one global
environment, where each section reads what earlier sections left behind. Three costs follow:

- **Testing.** The script can be tested only whole, by running it on a synthetic site. A
  change to the ranking cannot be tested on a ranking.
- **Change.** A section's inputs are whatever it happens to read. Moving or changing one
  section can break another, and nothing says so until a run fails or, worse, does not.
- **Reuse.** The batch, the app and a future Databricks job cannot call the comparison. They
  can only source the script.

## What does not change

- **Results.** Every CSV, `calibration_inputs.yml`, `summary.md` and `report.html` comes out
  the same, byte for byte, for the same settings and data. The only exception is anything
  that records the run's date.
- **The settings.** `rain.yml` and `read_rain_settings()` stay as they are.
- **Ownership.** Fetching stays in reach.io: the gauge search and download section becomes a
  function that only calls reach.io. Rating checks stay in reach.rate. No QC flag is set.
- **The pipeline copy.** It stays byte-identical, and each PR's copy follows it.

## The shape

Each section becomes up to three functions, kept apart:

- **compute:** takes plain inputs, returns data frames and lists, writes nothing;
- **write:** puts those results to CSV and PNG;
- **report:** turns them into report blocks (`in_summary()` and the rest).

The script then becomes a short sequence of calls, each taking the results of the earlier
ones by name. No section reads another's variables. The compute functions are internal
(`.rain_*`) in phase 2, so their interfaces can still change. Phase 3 decides which, if any,
to export.

| Script section (lines) | Compute | File |
|---|---|---|
| Read and line up; boundary; series names; files onto one step (160 to 617) | `.rain_inputs(settings)`: grid, flow, PET, gauges, boundary | `R/rain_inputs.R` |
| Gauges found and downloaded (216 to 510) | `.rain_fetch_gauges(settings)`: reach.io calls only, one request at a time | `R/rain_inputs.R` |
| Long-term average; the catchment averages (617 to 893) | `.rain_averages(inputs, settings)`: each series built, and each skipped with its reason | `R/rain_averages.R` |
| H19 radar (893 to 1360) | `.rain_radar(inputs, settings)`: layouts, catchment radar, radar over each gauge, the merges | `R/rain_radar.R` |
| Every series together (1360 to 1485) | `.rain_series(averages, radar, inputs)` | `R/rain_averages.R` |
| Checks 1 to 7b: gaps, balance, double-mass, response, events, weights, radar against gauges, clocks (1485 to 2539) | one `.rain_check_*()` each | `R/rain_checks.R` |
| The ranking; recommended for calibration (2539 to 2759) | `.rain_rank(checks)`, `.rain_recommend(ranking, series)` | `R/rain_ranking.R` |
| What each gauge adds; radar by season (2759 to 2930) | `.rain_influence(...)`, `.rain_radar_season(...)`: callers of the existing `gauge_influence()` and `radar_by_season()` | `R/rain_ranking.R` |
| Where the balance fails (2930 to 3540) | `.rain_balance_failure(...)`: the diagnosis, rating, area, flow quality and PET checks gathered | `R/rain_diagnosis.R` |
| The hand-off (3540 to 3670) | `.rain_handoff(...)`: the arguments to `write_calibration_inputs()` | `R/rain_ranking.R` |
| The report (3670 to 4452) | `.rain_report(results)`: blocks only, from the results list | `R/rain_report.R` |

The plots (16 `png_of()` calls) move with their sections as plot functions taking results, as
`visuals.R`'s do. The HOW TO READ notes stay beside the code that draws each plot. They move
with it into the package, and the report reads them from there.

## How each step is checked

Two checks, kept apart, because CLAUDE.md asks that expected values come from closed forms or
hand calculation, never from running the code:

1. **Before and after, locally.** Each PR runs the two synthetic harness sites, `cond` (clean)
   and `cond_bad` (the shifted gauge, quality codes at the peaks, a short temperature file),
   on master and on the branch. It then compares every output file: CSV, YAML and Markdown
   byte for byte; PNGs by name and size. The PR reports the result. This is a refactor's
   proof of no change, so it is not committed as a test. Its expected values come from the
   old code.
2. **New tests, committed.** Each extracted compute function gets tests on small hand-built
   inputs, with values worked by hand, as the rest of the package has. This is the point of
   the exercise. The ranking, for one, can be tested on three made-up series whose order is
   known.

`test-starter-script.R` keeps its checks on the script's text, cut to what the script still
holds.

## Order of work

Three PRs, each releasable alone, each with one commit per section, so a change the harness
diff finds can be traced to its section:

1. **0.67.0, the analysis:** the ranking, the recommendation and the hand-off; checks 1 to
   7b; where the balance fails, what each gauge adds and the radar by season. Pure
   computation, and where most of the new hand-worked tests go. Built: where the balance
   fails moved only its pure steps; its calls to reach.rate (the stage download, the record
   check, the candidate rating and its band) read and write files, so they move with the
   data in. The harness gained a third site, with stage, gaugings and a rating, to compare
   that branch too.
2. **0.68.0, the data in:** the inputs, the gauge download, the long-term average, the
   catchment averages and the radar. These touch files and restricted data, so their tests use
   synthetic files only. Built, with the rating steps held over from 0.67.0. The package calls
   neither reach.io nor reach.rate: the script passes their functions in. Three things stay in
   the script for step 3, as they are orchestration rather than computation: which averages
   run, what is kept between runs, and the candidate rating's fit (reach.rate records its call
   with the rating, so the call stays word for word).
3. **0.69.0, the report, the plots and phase 3:** after the report and plots move, the script
   is a sequence of calls, and `compare_rain(settings)` follows in the same PR, after a short
   note on its results object. Built to `compare-rain-entry-design.md`: four stages, each
   drawing its own plots when `report = TRUE`, then the report from the results.

## Phase 3, in outline

`compare_rain(settings)`, exported, runs the sequence and returns the results list, with
`write = TRUE` to write the files as now. The script shrinks to reading `rain.yml` and calling
it, so the pipeline copy hardly changes again. A batch could then compare rain for many
catchments without sourcing anything. The design of its results object comes as its own note
when phase 2 is done.

## Risks

- **Hidden dependencies.** Some sections read variables set far above them, such as the step,
  the area, a skipped method's reason or the boundary. Extraction will find them all; that is
  the point. A missed one shows in the harness diff as a changed output or an error.
- **Effort.** About 4,400 lines move. Each PR is a day's work or more, and the harness runs
  add minutes to each.
- **The harness does not reach everything.** No radar, no long-term average grid and no
  gaugings run in either site: the restricted and licensed data are not here. Those sections
  rest on their committed tests and on synthetic files.

## Decisions

1. The compute functions stay internal in phase 2; phase 3 chooses the exports.
2. No change is proved by the local harness diff, reported in each PR and not committed.
3. The analysis first.
