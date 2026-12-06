# One folder for a catchment: design

Status: agreed 2026-12-05, with the four recommendations taken: one settings file per module,
numbered folders, `site.yml` keeps its name, and the layout first. 0.72.0 built the layout.
Amended 2026-12-05, agreed the same day: a seventh module, `7_postprocessing`, the AR error
correction with reach.postproc, in 0.76.0.

## Why

The tools work, but what they leave behind is hard to follow. A first run on the practice
catchment writes 157 files in five places:

- `rain_comparison/`: 34 files, flat, with the tables, plots, report and hand-off side by side;
- `output/`: six numbered folders, plus `summary.md` and `review.csv` at the top;
- `output/4_calibration/project/`: the calibration log, a further 54 files;
- `basins/` and `batch/` for the batch.

Four problems follow.

- **No front door.** Nothing says what was run, when, in what order, or where to start reading.
  The rain comparison has `report.html`; the calibration has `summary.md` and a report inside
  the project. Each is a separate document.
- **Not modular.** The rating checks run inside the rain comparison, under "where the balance
  fails", and only when the balance fails. The data checks run only as the first half of
  `calibrate_site.R`. Someone who wants only a rain review, or only a rating review, has to run
  more than they need.
- **Work done twice.** The water balance is worked out in both `rain_comparison/` and
  `output/2_water_balance/`, on different rain, with different plots.
- **Manual calibration sits apart.** `calibration_app()` logs manual trials to whichever project
  it is pointed at. Nothing points it at the site's own project, so manual and automatic
  calibration of one site can end up in two logs.

## The proposal

### One folder a catchment, one folder a module

```
My_River/
  index.md                  what has been run, when, its headline, and what is out of date
  data/                     the inputs; no tool ever writes here
  rain.yml                  settings for 1_rain
  rating.yml                settings for 2_rating
  site.yml                  settings for 3_checks to 6_uncertainty
  postproc.yml              settings for 7_postprocessing
  1_rain/                   which catchment rain to calibrate on
  2_rating/                 how far the flow can be trusted, and where
  3_checks/                 the record: gaps, the water balance on the chosen rain, events
  4_calibration/            the calibration log: automatic runs and manual trials alike
  5_diagnostics/            how the calibrated model behaves
  6_uncertainty/            how errors in the inputs carry into the flow
  7_postprocessing/         the AR error correction to go live with the model
```

The numbers give the order the evidence flows in. They do not require it: every module
can run alone, given its inputs. Each module that is not run is simply absent from the folder
and marked "not run" in `index.md`.

### Every module has the same shape

```
1_rain/
  report.html            the module's report: plots with their notes, tables, findings
  summary.md             the same findings in plain text, for a diff or an email
  handoff.yml            what the later modules read; the module's only output they read
  settings_used.yml      the settings as run, defaults filled in
  tables/                every CSV
  plots/                 every PNG
  series/                (1_rain only) the catchment rain series
```

Learn one module's shape and you know them all. A later module reads only an earlier one's
`handoff.yml`, never its tables, so a module's insides can change without breaking the rest.

### The front door: index.md

Written again after any module runs, and printed by `catchment_status("My_River")`:

```
My River at My Gauge                                   pdmS7 0.72.0

  Module         Run                 Headline                                   Status
  1_rain         2026-12-05 09:12    thiessen recommended; 3 warnings           ok
  2_rating       2026-12-05 09:20    flow off the rating 2.1% of the time       ok
  3_checks       2026-12-05 09:31    balance closes on thiessen                 ok
  4_calibration  2026-12-05 10:02    NSE 0.86 validation; 5 for review          out of date:
                                                                                1_rain re-run
  5_diagnostics  not run
  6_uncertainty  not run
  7_postprocessing  not run

  Start with: 4_calibration/report.html, then review.csv (5 items for review)
```

**Out of date** is worked out from checksums: each module records the checksum of every
hand-off it read. If an earlier module has been run again since, its hand-off no longer matches,
so the later module is marked. Nothing is rerun automatically; the index says what to rerun.

### The modules

| Module | Run with | Needs | Hands on |
|---|---|---|---|
| 1_rain | `compare_rain("My_River")` | flow, PET, gauges (or the API), boundary | the rain series, rain error, warnings, mask, rainfall factor |
| 2_rating | `review_rating("My_River")` | stage, flow; gaugings and ratings if any | rating band, highest gauged flow, mask (flow off the rating), warnings |
| 3_checks | `check_record("My_River")` | flow, PET, rain (from 1_rain or a file) | warnings; the data is fit to calibrate, or why not |
| 4_calibration | `calibrate_site("My_River")` or `calibration_app("My_River")` | 3_checks; 1_rain and 2_rating if run | the candidate model and its review |
| 5_diagnostics | `diagnose_site("My_River")` | 4_calibration's candidate | |
| 6_uncertainty | `input_uncertainty("My_River")` | 4_calibration's candidate; 1_rain's rain error | |
| 7_postprocessing | `postprocess_site("My_River")` | 4_calibration's candidate; 3_checks' events | the AR parameters to go live, their lead-time skill, warnings |

A rain review alone is `new_catchment("My_River")`, fill in `rain.yml`, then
`compare_rain("My_River")`. A rating review alone is the same with `rating.yml` and
`review_rating()`. Neither needs `site.yml`.

### 2_rating: the rating review as a module

The rating review now runs only inside the rain comparison, and only when the balance fails.
As a module it runs on request, whatever the balance. It calls reach.rate, which owns every
rating method; pdmS7 lays out the folder and passes the results on. It holds what was built in
0.67.0 and 0.68.0, moved out of `1_rain`:

1. **The record read back:** the applied rating recovered from stage and flow
   (`reach.rate::check_flow_record()`). It shows:
   - revisions, and flow off the curve;
   - flow above the top of the rating and above bankfull;
   - the flow a stage error makes;
   - stage rising in dry weather.
2. **The rating in force against the gaugings** (`read_operational_ratings()`,
   `compare_gaugings_to_rating()`), where gaugings and the ratings export are given.
3. **A candidate rating** from the gaugings (`fit_rating()`), with its band
   (`rating_uncertainty()`). It is for the hydrometry team to review, never for use in place of
   the operational rating.
4. **The hand-off.** It carries:
   - the rating's band, for the peak tolerance;
   - the highest gauged flow, which `site.yml` now asks for by hand;
   - the periods the flow is off the applied rating, as a mask;
   - the warnings.

`1_rain`'s balance diagnosis then reads `2_rating/handoff.yml` where it exists, rather than
running the checks itself. When it does not exist, the diagnosis says the rating was not
reviewed, and that `review_rating()` would test it.

Built in 0.73.0. Two details settled in the building:

- The dry-weather check needs rain, and `2_rating` cannot wait for `1_rain`, which reads it.
  `rating.yml` names a rain file of its own (`rain_file`); left out, the check is left out.
- The balance on the candidate's flow is a balance, so it stays in `1_rain`
  (`tables/balance_with_candidate.csv`). `2_rating` hands on the candidate's flow
  (`series/candidate_flow.csv`), averaged onto the rain module's step where that is longer.

### 4_calibration: manual and automatic in one log

The folder is the calibration log project itself, so there is one log a site, whoever calibrates.

- `calibrate_site("My_River")` registers the data (with the mask and decisions from the
  hand-offs) and runs the automatic search, as `calibrate_site.R` does now.
- `calibration_app("My_River")` opens the same project. Manual trials are logged beside the
  automatic runs, and the app can start from the automatic candidate.
- `site.yml` gains `calibration_mode: auto`, `manual` or `both`.
  - `manual` registers the data and stops, ready for the app.
  - `both` runs the search, then leaves the project open for manual refinement.
- The report, the review and the sign-off cover every entry, manual or automatic, as the log
  already records who made each one and how.

Built in 0.74.1. The key is `calibration_mode`, not `calibration`, since `calibration:` is
already the calibration window. `calibration_app()` takes the catchment's folder or its
`site.yml` and opens `4_calibration/project`, starting each trial from the candidate when
there is one. After work in the app, `calibrate_site()` validates the candidate proposed there
and rewrites `4_calibration`; with no candidate it leaves the project as it is.
`diagnose_site()` and `input_uncertainty()` wait for a candidate. One limit: a project with
trials but no candidate, switched to `auto` or `both`, is moved aside as `_unfinished_<time>`
and the search starts afresh, as `calibrate_project()` has always done.

### 7_postprocessing: the AR error correction as a module

A forecast is updated with the gauged flow: the model's recent error is carried forward by an
autoregressive (AR) model, and decays over the lead time. Choosing that AR is a decision as
consequential as the calibration, and today it sits outside the catchment's evidence. As a
module it runs on the calibrated model, on request, and hands on the parameters to go live.

reach.postproc owns every AR method, as reach.rate owns the ratings. pdmS7 supplies the series,
lays out the folder and passes the results on. reach.postproc goes in Suggests, checked when
the module runs.

1. **The error series.** The observed flow against the candidate's simulation, over the
   calibration and validation windows (`calculate_model_error()`,
   `align_forecast_series()`), with `3_checks`' events and `1_rain`'s mask carried across.
2. **The candidate parameter sets,** each a reach.postproc `ar_parameters` set in the
   Deltares sign convention:
   - the EA 2024 default (`default_ar_parameters()`);
   - the default family at the catchment's own timescale (`default_family_ar_parameters()`),
     the principal decay from the PDM's response time, cross-checked against
     `feh_time_to_peak()` where the FEH descriptors are given;
   - fitted from the floods (`fit_ar_from_events()`), pooled over the calibration window's
     events and never the validation's;
   - optionally, event-triggered AR (`et_ar_configuration()`) with a rainfall trigger, shown
     for interest only: reach.postproc marks ET-AR as untested and not yet deployable in IMFS,
     so it is never recommended.
3. **Each set assessed** (`assess()`, `assessment_table()`): its characteristic roots, their
   stability, and the EA parameter checks, with the roots plotted.
4. **Each set scored** at fixed lead times on the validation window (`fixed_lead_ar()`,
   `score_lead_times()`): MAE, RMSE and bias, simulated against updated, at 1 to 6 hours by
   default, over the whole record and over the floods apart. The largest floods are shown
   updated from one origin (`single_origin_ar_update()`), so a person sees what the forecaster
   would.
5. **The recommendation:** the simplest set that passes `assess()` and is not beaten on the
   floods at the lead times that matter, with the reason. It is a recommendation for sign-off,
   never adopted on its own.
6. **The hand-off.** It carries:
   - the chosen coefficients, order, sign convention, label and source;
   - the lead-time skill of the chosen set against no updating;
   - the warnings (a set that fails a check, a gain that vanishes at long lead times).

Settings in `postproc.yml`: the lead times, the floods' threshold, the FEH descriptors, which
candidates to try, and `et_ar: false`. A separate file, as the forecasting team owns the
updating as hydrometry owns the rating. Run with `postprocess_site("My_River")`; it needs
`4_calibration`'s candidate, and records the checksum of that hand-off, so a recalibration
marks it out of date in `index.md`. Its headline reads, for example, "AR(3) fitted from 14
floods: 2-hour MAE down 41%; roots stable".

pdmS7's own `fit_error_updater()` and `error_updater()` stay, for the hindcast and
forecast-updating articles, but the module uses reach.postproc's methods throughout, so the
parameters that go live are worked out by one implementation.

Built in 0.76.0 (`postprocessing-plan.md`), with three departures. The errors leave out the
calibration's mask rather than `1_rain`'s. The floods are every one `3_checks` kept, not those
above a threshold. The scoring at fixed lead times is pdmS7's: reach.postproc's
`fixed_lead_ar()` takes about 70 seconds a set for a year of 15-minute steps, as it forecasts
from each origin in turn, so pdmS7 takes the same correction for the whole series at once from
the weights a forecast puts on each starting error. The sets, their checks, their roots and
every other method are reach.postproc's, and a test holds the two corrections equal.

### The batch

A basin in a batch is a catchment folder that holds only `4_calibration`. `basin.yml` is
`site.yml`'s calibration keys. `calibrate_batch()` keeps its own layout, a folder of basins,
but each basin's project becomes `<basin>/4_calibration/`. The batch can then pass a basin
to `catchment_status()` and `calibration_app()` like any other.

Built in 0.75.0 (`batch-layout-plan.md`). The project is at `<basin>/4_calibration/project`,
as a site's, with `handoff.yml` and `summary.md` beside it and `index.md` in the basin's
folder. A project in the old layout, `<output>/<basin>`, is moved there and verified the next
time the batch runs. The batch keeps its own steps rather than calling `calibrate_site()`, so
no basin's calibration changes.

### The scripts

`calibrate_site.R` becomes about 50 lines, as `compare_rain.R` did in 0.69.0. Each step
becomes a function, so it runs in its own environment and no longer overwrites a user's
variables (`folder`, `site`, `flow` and the rest). The settings tour shrinks to one call per
module. The pipeline's copies follow.

## What does not change

- **The analysis.** Every table and plot is the same, moved. As in the 0.67.0 to 0.69.0
  refactor, the harness compares old and new outputs file by file, by name.
- **The settings.** `rain.yml` and `site.yml` keep their keys. `rating.yml` takes the rating
  keys now in `rain.yml`, which `rain.yml` still accepts for a release, with a message.
- **Ownership.** Fetching stays in reach.io, rating methods in reach.rate. No QC flag is set.
- **Old folders still read.** A `rain_comparison:` key naming an old-style folder still works.
  An existing project still opens.

## Order of work

Five PRs, each releasable alone:

1. **0.72.0, the layout and the index:**
   - `new_catchment()`, `index.md`, `catchment_status()`;
   - the module shape;
   - `1_rain` writing to it (`tables/`, `plots/`, `series/`, `handoff.yml`).
2. **0.73.0, 2_rating:** `review_rating()` and `rating.yml`, the rating steps moved out of
   `1_rain`, and the hand-off read by the balance diagnosis and by calibration.
3. **0.74.0, calibration as functions:**
   - `check_record()`, `calibrate_site()`, `diagnose_site()` and `input_uncertainty()`;
   - `calibration_mode: auto | manual | both`;
   - `calibration_app()` opening the catchment's project;
   - `calibrate_site.R` thinned to calls.

   Built in 0.74.0, except the `calibration_mode:` modes and the app, built in 0.74.1
   (`calibration-functions-plan.md`). The PDM for PCs file is written by `calibrate_site()`
   into `4_calibration`, beside the model it exports, and the comparison with an earlier model
   by `diagnose_site()` into `5_diagnostics`, where the script wrote them.
4. **0.75.0, the batch:** basin projects under `4_calibration/`, and the tour and the article
   rewritten for the new layout. Built.
5. **0.76.0, 7_postprocessing:** `postprocess_site()` and `postproc.yml`, with reach.postproc in
   Suggests; `catchment_status()` lists the seventh module.

## Risks

- **Size.** Step 3 moves about 1,400 lines of `calibrate_site.R`, the same order as the rain
  refactor. It goes one module a commit, with the harness after each.
- **Users mid-calibration.** A site already calibrated keeps its old `output/` folder. Nothing
  moves it. New runs go to the new layout.
- **Staleness by checksum** marks a module out of date after any rerun upstream, even one that
  changed nothing material. That errs on the safe side, and the index says why.

## Decisions

Each recommendation below was taken on 2026-12-05.

1. **Settings files:** one file per module (`rain.yml`, `rating.yml`, `site.yml`),
   recommended, so a module's settings stay with the person who owns it (hydrometry owns the
   rating). The alternative is one `catchment.yml` with a section per module.
2. **Numbered folders** (`1_rain` and the rest), recommended, so the order of the evidence
   shows. The alternative is names alone (`rain/`, `rating/`).
3. **`site.yml`'s name:** keep it (recommended, as every existing site uses it), or rename it
   `calibration.yml` to match the module it drives.
4. **The order of the PRs:** layout first (recommended, as the rest builds on it), or the
   rating module first, as it is the most wanted.
5. **Post-processing's settings:** a file of its own, `postproc.yml` (recommended, as the
   forecasting team owns the updating as hydrometry owns the rating), or a section of
   `site.yml`.
6. **Its name:** `7_postprocessing`, run with `postprocess_site()` (recommended), or
   `7_updating`.
7. **When:** 0.76.0, after the batch (recommended, as it needs the calibration as functions
   from 0.74.0), or 0.75.0, before it.
