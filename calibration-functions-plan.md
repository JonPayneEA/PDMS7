# calibrate_site.R into functions: plan

Status: agreed 2026-12-05, with the six recommendations taken; built in 0.74.0. It covers 0.74.0 in
`catchment-layout-design.md`: calibration as functions, in the catchment's modules.

## Why

`inst/scripts/calibrate_site.R` is 1,425 lines in one global environment. It has the costs
the rain comparison had before 0.69.0:

- **It overwrites the user's variables.** It leaves `folder`, `site`, `flow`, `project` and
  some forty more in the session, replacing any of the user's own.
- **It can be tested only whole.** A change to the diagnostics cannot be tested on a model.
- **Nothing else can call it.** The batch, the app and a Databricks job can only source it.
- **Its folders clash with the catchment's.** It writes `output/1_data` to
  `output/6_input_uncertainty`, numbered against its own steps, beside a catchment whose
  `1_rain` and `2_rating` mean something else.

## What does not change

- **The analysis.** Every table, plot and project entry is the same, moved. The harness runs
  0.73.0 and the new code on the practice catchment and compares the files by name, as for
  0.69.0 and 0.73.0. Only what records the run's date or its paths may differ.
- **The settings.** `site.yml` keeps its keys, and gains `calibration:` (decision 5).
- **The scoring.** The mask, the peak tolerance, the stages, the objective and the effort
  plans are untouched. No scoring decision is made here.
- **An existing project still opens,** and `previous_project` still reads it.

## The shape

Four exported functions, one a module. Each takes `site.yml`, a catchment's folder or
settings read with `read_site_settings()`; writes its module in the shape every module
shares (`report.html`, `summary.md`, `handoff.yml`, `settings_used.yml`, `tables/`,
`plots/`); records the hand-offs it read, so `index.md` marks it out of date when one is run
again; and returns its results as a list.

| Function | Module | Today's sections (lines) | Reads | Hands on |
|---|---|---|---|---|
| `check_record()` | `3_checks` | 1 Data, 2 Water balance, 3 Events (238 to 533) | `1_rain`, `2_rating` if run | the forcing and flow lined up, the events, the warnings; whether the data are fit to calibrate |
| `calibrate_site()` | `4_calibration` | 4 Calibrate (534 to 639) | `3_checks` | the project (the calibration log), the candidate, `review.csv`, the mask |
| `diagnose_site()` | `5_diagnostics` | 5, 5b Floods and warnings, 5c Regional (640 to 1180) | `4_calibration` | nothing yet; `7_postprocessing` will read its floods |
| `input_uncertainty()` | `6_uncertainty` | 6 Input uncertainty (1181 to 1389) | `4_calibration`, `1_rain` | the bands |

Built so, with one change found in the building: the comparison with an earlier model and the
PDM for PCs export (1390 to 1425) stay where the script wrote them. `calibrate_site()` writes
the `.inp` into `4_calibration`, beside the model it exports; `diagnose_site()` writes the
comparison into `5_diagnostics`. `input_uncertainty()` would otherwise write into another
module's folder.

Inside, the rain refactor's pattern: compute, write and report kept apart, internal helpers
(`.calib_*`), and the 18 plots moved with their sections, each with its HOW TO READ note. The
script's running `note()` text becomes report blocks, so each module's `summary.md` is the
blocks marked for it, as in `1_rain`.

`calibrate_site.R` becomes about 50 lines: read the settings, then the four calls. It leaves
four names in the session, `checks`, `calibration`, `diagnostics` and `uncertainty`, so
`checks$wb`, `calibration$model` and the rest replace today's loose variables.

## Decisions

Each has a recommendation; the rest of the plan assumes it.

1. **Where the modules go.** *Recommended:* in the folder `output:` names, whose default
   changes from `output` to `.`, the folder of `site.yml`. In a catchment the four modules
   then sit beside `1_rain` and `2_rating`, and `index.md` lists all six. A `site.yml` that
   sets `output:` keeps its results apart, in the module shape. The alternative, a fixed
   `output/` subfolder, keeps two indexes for one catchment.
2. **The first run.** Today the first run stops after the checks (`stop_after_checks: true`).
   *Recommended:* keep the key and its meaning. `calibrate_site()` runs `check_record()`
   itself when `3_checks` is missing or out of date, and stops there while
   `stop_after_checks` is true. Calling `check_record()` alone does the same without the
   flag.
3. **What runs what.** *Recommended:* each function runs only its own module. It stops,
   naming the function to run, when a module it needs is missing, except as in decision 2.
   `diagnose_site()` and `input_uncertainty()` never recalibrate.
4. **The reports.** *Recommended:* each module writes `report.html` as well as `summary.md`,
   built with `write_report()` from the same blocks, so the four match `1_rain` and
   `2_rating`. `how_to_read_the_plots.md` goes: each plot's note sits under it in the report.
5. **`calibration: auto | manual | both`, and the app.** *Recommended:* a second PR, 0.74.1.
   It is app work (`calibration_app("My_River")` opening the catchment's project, manual
   trials logged beside the automatic runs), separate from the move, and easier to review
   alone. 0.74.0 runs `auto` only, as today.
6. **rain.yml's rating settings.** As 0.73.0 promised, `read_rain_settings()` stops taking
   them: a `rain.yml` that gives one stops, naming `rating.yml`. *Recommended:* in 0.74.0.

## Order of work

Two PRs, each releasable alone:

1. **0.74.0, the four functions.** Harness first, against 0.73.0. Then `check_record()`,
   `calibrate_site()`, `diagnose_site()`, `input_uncertainty()`, the thin script, the
   rating keys retired, tests, the starter-script tests moved onto the functions, NEWS and
   docs. The pipeline's copies of `calibrate_site.R` and `site.yml` follow in their own PR.
2. **0.74.1, manual and automatic in one log:** `calibration_mode:` in `site.yml` (not
   `calibration:`, which is the window), `calibration_app("My_River")`. Built.

The batch (0.75.0) keeps its own steps, as `calibrate_site()` would change every basin's
result; its projects move into the catchment layout instead (`batch-layout-plan.md`).

## Risks

- **The starter-script tests read the script's text** (its HOW TO READ notes, its calls).
  They move to the functions' code, as `rain_code()` did for the rain comparison; the count
  of notes is kept.
- **Users who read the session's variables** after a run (`model`, `wb`, `events`) find them
  under the four results. NEWS says where each went.
- **A long harness.** The practice calibration takes about two minutes at effort quick; the
  harness runs it at quick and at standard, so the diagnostics that standard adds are
  compared too.
