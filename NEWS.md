# pdmS7 0.77.0

- **An ARMA set among the candidates in `7_postprocessing`.** Item 1 of
  `postprocessing-plan.md`: an ARMA set fitted to the calibration floods with reach.postproc
  0.13.0's `fit_arma_from_events()`, AR order `order` and MA order `ma_order` (1 by default).
  It is checked on its AR part's roots and for an invertible MA part, and scored at each lead
  time as the AR sets are, from the errors and the innovations. The rule is unchanged: within
  2% the simpler set wins, and an AR set counts as simpler than the ARMA set. pdmS7 takes it
  that IMFS runs MA terms; the FEWS pages leave that unclear.
- **The hand-off as FEWS takes it.** The recommended set is written as FEWS' `parameters`
  block (`orderSelection` false, `order_ar`, `order_ma`, one row a coefficient with its type
  and order), with the equation the coefficients solve.
- **Six diagnostics** (items 9, 11, 13, 14, 15 and 16), each a table in `tables/` and a line in
  the report:
  - `transformed_sets.csv`: each set on Box-Cox flows (`boxcox_lambda`, 0.3 by default, no
    offset, as FEWS documents it) and with the calibration window's mean error subtracted, as
    FEWS' `subtractMean` does. Box-Cox stays a diagnostic until FEWS' handling is confirmed.
  - `yearly_sets.csv`: a set fitted to each water year's floods.
  - `warnings_updated.csv`: hits, misses and false alarms at the warning thresholds with each
    set's update at each lead time, against none. The thresholds are
    `warning_thresholds_m3s`, else `site.yml`'s, else stand-ins at half QMED and QMED.
  - `innovation_band.csv`: the 95% band the innovations give at each lead time, and how often
    it covers the flow over the validation window and its floods.
  - `rain_error_updates.csv`: the updates with the rain 10% out, as `input_uncertainty()` runs
    the model.
  - `calibration_runs_correction.csv`: the correction each of the latest 30 calibration runs
    needs with the set judged.
- `postproc.yml` gains `ma_order` under `sets`, and a `diagnostics` group with
  `boxcox_lambda` and `warning_thresholds_m3s`. `candidates` takes `arma`, and has it by
  default.
- reach.postproc is suggested at 0.13.0 or later.

# pdmS7 0.76.0

- **The error correction as a module.** The last step of `catchment-layout-design.md`, as
  `postprocessing-plan.md` set out. `postprocess_site("My_River")` writes `7_postprocessing`
  from the model in `4_calibration` and the floods `3_checks` kept. Its settings are in
  `postproc.yml`, which `new_catchment()` now writes and `read_postproc_settings()` reads; with
  none, it takes the defaults.
  - Three candidate AR sets, each reach.postproc's: the EA 2024 default; the default family,
    its principal decay the model's time to peak at the median flood peak, checked against
    the FEH's when the descriptors are given; and a set fitted to the calibration floods.
  - Each set checked with `reach.postproc::assess()` and scored at lead times of 1 to 6 hours
    over the validation window and its floods. The steps the calibration masked are left out.
  - The recommendation, for sign-off and never adopted: of the sets that pass, the lowest mean
    absolute error over the validation floods at the key lead time (2 hours); a simpler set
    within 2% wins; none when none beats no updating.
  - Diagnostics: what each root contributes; how often the lower limit holds an update; the
    sets against the published default family; the error's autocorrelation by part of the
    flood; what the update leaves, with a Ljung-Box test; each flood's timing error against the
    gain from updating.
  - Two proofs of concept, never recommended and recorded as `operational: false` under
    `proof_of_concept` in the hand-off: event-triggered AR with a rainfall trigger, and sets
    fitted to rising limbs, recessions and seasons apart.
  - `catchment_status()` lists `7_postprocessing`, out of date when `3_checks` or
    `4_calibration` runs again.
- **15 minutes is the normal step.** IMFS runs at 15 minutes, and the EA default and
  `assess()`'s criteria are set for it. A model at another step, such as an hourly trial, still
  runs: the criteria are converted from hours (60 at most, 2 at least), the EA default is shown
  for reference only, a family set unstable at that step is left out with the reason, and the
  hand-off says the sets are for testing only.
- **reach.postproc in Suggests**, with `Remotes: JonPayneEA/reach.postproc`, so the tests run
  in CI. `postprocess_site()` stops, naming the install line, without it.
- **The tour and the article.** `settings_files.R` runs `postprocess_site()` when reach.postproc
  is installed; "Settings files" documents `postproc.yml`, and a test holds it to every key.

# pdmS7 0.75.0

- **The batch in the catchment layout.** The fourth step of `catchment-layout-design.md`, as
  `batch-layout-plan.md` set out.
  - Each basin in a `calibrate_batch()` output folder is a catchment folder holding only
    `4_calibration`, as a site's. The project is at `<output>/<basin>/4_calibration/project`,
    not `<output>/<basin>`.
  - Once a basin is done, `handoff.yml` (the candidate, its structure, its scores, the
    protocol and what wants review) and `summary.md` are written beside the project, and
    `index.md` in the basin's folder. They are written again only when what they say changes.
  - `catchment_status()` and `calibration_app()` take a basin's folder as they take a
    catchment's.
  - `batch_results()`, `review_batch()` and `batch_events()` read the new layout.
    `batch_results()$path` gives each project's folder.
- **Batches from before 0.75.0 carry on.** A basin's project in the old layout is moved into
  `4_calibration/project` before its steps, checked with `verify_project()`, and noted in
  `batch-status.csv`. No step is repeated. A basin whose move was cut off stops with the folder
  its project is in.
- **No calibration changes.** The batch keeps its own steps rather than calling
  `calibrate_site()`, which would change every basin's result. On a synthetic batch of three
  basins, plain and staged with a test window, `batch_results()`, `review_batch()` and
  `batch_events()` match 0.74.1's exactly, and so do they after 0.74.1's own output folders are
  moved.
- **The settings tour rewritten** (`inst/examples/settings_files.R`). It starts from
  `new_catchment(practice = TRUE)`, reviews the rating, compares the rain, then calls one
  function a module (`check_record()`, `calibrate_site()`, `diagnose_site()`,
  `input_uncertainty()`) with `index.md` read between, and ends with a batch in the new
  layout. The articles "Settings files" and "Calibrating many catchments" follow, and the
  project paths in `large-sample.Rmd` and `ar-error-correction.Rmd` are the new ones.

# pdmS7 0.74.1

- **Manual and automatic calibration in one log.** The rest of the third step of
  `catchment-layout-design.md`.
  - `site.yml` takes `calibration_mode: auto`, `manual` or `both` (default `auto`). The key is
    not `calibration:`, which is the calibration window.
  - `manual`: `calibrate_site()` starts the project in `4_calibration`, registers the data
    with the mask and decisions it would search with, selects the standard structure and
    stops, writing a `4_calibration` that says to calibrate by hand. No search runs.
  - `both`: the search, as `auto`, then the report's next steps point to the app to refine
    the candidate.
  - `calibration_app("My_River")` takes a catchment's folder or its `site.yml` and opens
    `4_calibration/project`, so trials by hand go in the same log as the search. Each trial
    starts from the candidate when there is one, not from the latest run.
  - After work in the app, `calibrate_site()` again validates the candidate proposed there and
    rewrites `4_calibration`, with no new search. With no candidate it leaves the project as
    it is. `diagnose_site()` and `input_uncertainty()` stop until there is a candidate, naming
    the app.
  - `calibrate_site.R` stops after `calibrate_site()` when there is no candidate, pointing to
    the app.
- **One limit.** A project with trials but no candidate, switched to `auto` or `both`, is
  moved aside as `_unfinished_<time>` and the search starts afresh, as `calibrate_project()`
  has always done. Propose a candidate first to keep building on the trials.

# pdmS7 0.74.0

- **Calibration as functions, one a module.** The third step of `catchment-layout-design.md`,
  built as `calibration-functions-plan.md` set out. `calibrate_site.R`'s 1,425 lines are four
  exported functions, each writing its module in the shape every module shares (`report.html`,
  `summary.md`, `handoff.yml`, `settings_used.yml`, `tables/`, `plots/`):
  - `check_record()`, `3_checks`: the data lined up and checked, the water balance year by
    year, the floods against their rain, the recessions and the single gauges.
  - `calibrate_site()`, `4_calibration`: the staged search, the project (the calibration log),
    `tables/review.csv` and the PDM for PCs file. It runs `check_record()` itself when
    `3_checks` is missing or out of date, and stops there while `stop_after_checks` is true.
  - `diagnose_site()`, `5_diagnostics`: the validation plots, the parameters and the search,
    floods and warnings, seasons, recessions, similar catchments and the comparison with an
    earlier model.
  - `input_uncertainty()`, `6_uncertainty`: the rain and evaporation 10% out, the band from
    storm-by-storm rain errors and, with effort thorough, the band from parameter uncertainty.

  Each takes `site.yml`, a catchment's folder or settings read with `read_site_settings()`,
  and runs only its own module: `diagnose_site()` and `input_uncertainty()` stop, naming
  `calibrate_site()`, before it has run, and never recalibrate. Each records the hand-offs it
  read, so `index.md` marks it out of date when an earlier module is run again.
- **The analysis is unchanged.** On the practice site, at efforts quick and standard, every
  table, plot and the PDM for PCs file matches 0.73.0's byte for byte by name (43 files at
  quick, 47 at standard). The calibration project holds the same entries with the same
  results; what differs is only what records the run: the times, the pdmS7 version, the
  reasoning (`calibrate_site(), settings site.yml`), the hash chain those feed, and the
  seconds each search step took.
- **`calibrate_site.R` calls the four functions.** It leaves four results in the session in
  place of some forty loose variables: `checks` (with `wb`, `events`, `recessions`),
  `calibration` (`model`, `result`, `review`), `diagnostics` (`series`, `checks`, `seasons`)
  and `uncertainty` (`scenarios`). The batch, the app and a Databricks job can call the
  functions in place of sourcing the script.
- **`output:` defaults to `"."`**, the folder of `site.yml`, so in a catchment the four
  modules sit beside `1_rain` and `2_rating` and `index.md` lists all six. A `site.yml` that
  sets `output:` keeps its modules apart, in that folder. The old numbering (`1_data` to
  `6_input_uncertainty`), the top-level `summary.md` and `how_to_read_the_plots.md` are gone:
  each plot's HOW TO READ note sits under it in its module's report, read from
  `inst/notes/calibration_plots.R`.
- **`rain.yml` no longer takes the rating's settings,** as 0.73.0 said. A `rain.yml` that gives
  one (`stage_file`, `gaugings_file` and the rest) stops, naming the keys and `rating.yml`; run
  `review_rating()` before `compare_rain()`.

# pdmS7 0.73.0

- **The rating module, `2_rating`.** The second step of `catchment-layout-design.md`.
  - `review_rating("My_River")` reads `rating.yml` (`read_rating_settings()`) and reviews the
    flow station's rating: the flow record checked with reach.rate, the gaugings against the
    rating in force, whether the rating needs more work, and a candidate rating with its band
    when the gaugings call for one. It writes `2_rating` in the shape every module shares, with
    the candidate's flow in `series/` and its files in `candidate_rating/`.
  - `2_rating/handoff.yml` carries what the later modules read: the record check's findings,
    the gaugings limb by limb, the highest flow gauged, the candidate's band, the flow off the
    curve, the verdict and the warnings.
  - `compare_rain()` reads that hand-off for its water balance, the balance on the candidate's
    flow and the follow-up, and records it read `2_rating`, so a rating reviewed again marks
    `1_rain` out of date in `index.md`. A 15-minute rating feeds an hourly rain module: its
    series are averaged onto the hour.
  - Calibration reads it too, beside `site.yml`: `highest_gauged_m3s` when the file does not
    give one, and, with no rain comparison, the rating's band and the flow off the curve.
  - `rating_follow_up()` takes `diagnosis = NULL` and judges the record and the gaugings alone.
    It and `balance_diagnosis()` take the record check's summary, as the hand-off holds it, in
    place of reach.rate's full check.
- **`rain.yml` still takes the rating's settings, until 0.74.0.** Given them, `compare_rain()`
  says they belong in `rating.yml` and reviews the rating into `2_rating` beside `1_rain`. On a
  15-minute practice site every table matches 0.72.0's byte for byte; the rating's tables are
  in `2_rating/tables/`, the candidate in `2_rating/candidate_rating/`, and
  `balance_with_candidate.csv` in `1_rain/tables/`. The template `rain.yml` no longer lists
  them.
- `new_catchment()` writes `rating.yml`. With `practice = TRUE` it writes 15-minute rating data
  as well: `stage.csv`, `flow_15min.csv`, `gaugings.csv` and `ratings.csv`, the gaugings above
  0.8 m up to 12% above the rating in force.

# pdmS7 0.72.0

- **One folder a catchment, one folder a module.** The first step of the agreed design in
  `catchment-layout-design.md`.
  - `new_catchment("My_River")` sets up the folder: `data/`, `rain.yml` and `site.yml`.
    `practice = TRUE` fills it with the practice catchment, ready to run.
  - `compare_rain()` takes the catchment's folder as well as a `rain.yml`, and writes the rain
    module, `1_rain`, by default (`output_folder` was `rain_comparison`). The module has the
    shape every module will share: `report.html`, `summary.md`, `handoff.yml`,
    `settings_used.yml`, `tables/` and `plots/`, with `series/` for the catchment rain (was
    `catchment_rain/`) and `cache/` for the downloads and radar extracts.
  - `catchment_status()` reads each module's record and writes `index.md`, the catchment's
    front door: what has run, when, its headline, and what is out of date. A module records the
    checksum of each hand-off it read, so one run again upstream marks it. `compare_rain()`
    writes the index when it writes a catchment's `1_rain`.
  - A `site.yml` beside `1_rain`, with no `rain:` line and no `rain_comparison:`, takes its rain
    from `1_rain`.
- **Nothing in the analysis changed.** On the practice catchment every plot and table is the
  same, byte for byte, as 0.71.1's; only the paths that name files differ.
- **Old folders still work.** `read_calibration_inputs()` reads `calibration_inputs.yml` where a
  folder has no `handoff.yml`, so `rain_comparison:` naming an old folder still works. A cache
  file left at the top of an old output folder is moved into `cache/` on the next run, so
  nothing is downloaded or extracted again. To keep writing to an old folder, set
  `output_folder` in `rain.yml`.
- `write_calibration_inputs()` takes `module`, the run's record. The hand-off's file is now
  `handoff.yml`; `calibration_inputs.yml` is the old name.

# pdmS7 0.71.1

- **`inst/examples/settings_files.R` covers the whole way of working**, commented throughout,
  on the practice catchment. It runs in about three minutes, a block at a time in RStudio:
  - `rain.yml` and the rain comparison, with its report and its hand-off;
  - `site.yml` and `calibrate_site.R`: the checks, then a quick calibration and its review;
  - `basin.yml` and `calibrate_batch()`: one basin, its status, a resumed run and its review;
  - the scoring a site and a basin share.
- **Fixed:** a `site.yml` without `site: gauge` passed every check, then stopped when the
  calibration began, with "gauge must be a non-empty explanation". The gauge is now recorded
  as "not given".
- **Fixed:** `calibrate_site.R` stopped at the warning lead times ("'from' must be a finite
  number") when a warning threshold was never crossed in the validation years. Picking the
  first crossing of each event from an empty list gave one `NA`. Such a threshold now adds no
  crossing.

# pdmS7 0.71.0

- **A new article, "Settings files".** It covers `rain.yml`, `site.yml` and `basin.yml`
  together:
  - how each is read and checked, and how to change a setting in R;
  - how `rain_comparison:` takes the comparison's rain, rain error, warnings, mask and rainfall
    factor into a site;
  - what `choices: auto` decides;
  - the nine scoring keys a site and a basin share;
  - a map of every key in each file.

  A test checks that the article names every key the three readers take. The script
  `inst/examples/settings_files.R` runs the same steps on the practice catchment, line by line
  in RStudio.
- **`site.yml` refuses a key it does not know**, at the top or inside `site:` and `data:`,
  naming it, as `rain.yml` already did. A misspelt key, such as `effrot: quick`, used to be
  ignored, so its setting ran at the default without a word. The keys are listed once, in
  `.site_keys`. `basin.yml` still ignores keys it does not read, as a basin's file may carry
  notes such as CAMELS-GB's `source:`.
- **Fixed:** a rainfall factor taken by `choices: auto` stayed on the comparison's range when
  `choices` was changed to manual in R and the settings were read again. It now follows
  `choices`. `rainfall_factor: auto`, given in the file, still holds under either. A factor
  left unset under manual choices now gives its reason as "fixed at 1, the default under
  choices: manual", not "fixed at 1 in the settings", which is kept for `rainfall_factor:
  fixed`.
- **Fixed:** the rainfall factor's reason, in `calibration_inputs.yml` and the review, said
  "the balance shows a excess". It says "an excess". 0.70.0 mended the same slip in the
  hand-off's warning only.

# pdmS7 0.70.0

- **A practice catchment for the rain comparison.** `new_rain_site()` sets up a folder for
  `compare_rain()`: `rain.yml` from the template and a `data` folder, with a note on what goes
  where. Existing files are never overwritten. With `practice = TRUE` it is ready to run: two
  years of hourly rain, PET and flow from `synthetic_catchment()` over a 60 km2 square, four
  gauges with their positions, and the boundary. Two gauges carry faults on purpose, for the
  checks to find: Hill Farm's clock is three hours late, and Church Green's funnel is blocked
  from October to December 2011. The data are made up.
- **A new article, "Comparing catchment rain".** It runs the practice catchment and reads the
  result: the ranking, the blocked funnel on the double-mass curve, the late clock, what each
  gauge adds (and why a late gauge can seem to help), and what goes to calibration.
- **`compare_rain()`'s help** now has an example that runs, on the practice catchment.
- **Fixed:** the hand-off said "a excess" for a balance with more flow than rain; it says "an
  excess".

# pdmS7 0.69.0

- **`compare_rain(settings)`**, new and exported, runs the rain comparison in one call, the
  last of three steps in `compare-rain-refactor-plan.md` (`compare-rain-entry-design.md`). It
  writes the output folder as the script did and returns a `pdm_rain_comparison` holding every
  table: the series, the averages built and those skipped, the ranking, the recommendation,
  each check, the diagnosis, the hand-off and the warnings. It has a print method.
  - `report = FALSE` writes the tables and the hand-off without the plots and the report, for
    a batch or a test.
  - The gauge search and the radar scan end the run with a `pdm_gauge_search` or a
    `pdm_radar_layouts`, each printing what to do next, in place of stopping R.
  - Inside, four stages run in turn (`R/rain_stage_*.R`): the data in, the checks, the
    decisions and the report. Each is given only the names it reads, worked out from its code
    and listed in `.rain_stage_inputs`.
- **`compare_rain.R` is a wrapper**, 170 lines where it was 4,452 at 0.66.0. It reads
  `rain.yml` (or takes `rain_settings` from the session) and calls `compare_rain()`. The files
  it writes are unchanged.
- **The plots' HOW TO READ notes** are in `inst/notes/rain_comparison_plots.R`, read into the
  report by `read_plot_notes()`, since an installed package keeps no R sources. A test checks
  that every plot drawn has a note and every note a plot.

# pdmS7 0.68.0

- **The rain comparison's data in moved into the package**, the second of three steps in
  `compare-rain-refactor-plan.md`. `compare_rain.R` now calls internal functions to:
  - find, look up and download the gauges, and download the stage (`R/rain_inputs.R`,
    `R/rain_rating.R`);
  - check the series' names and read the files onto one time step;
  - build the long-term average and the gauges' corrections to it;
  - build the catchment averages' parts: the weighted average, the cell grid and its Thiessen
    weights, and the weight sets (`R/rain_averages.R`);
  - read the H19 radar's files and steps, make the conditional merge and kriging with the
    radar, and work out the daily bias and the monthly factors' day pairs (`R/rain_radar.R`);
  - read the gaugings and the rating in force, and make the candidate rating's band.

  What the comparison computes does not change: the three synthetic sites give the same
  outputs before and after, the rating site's saved rating included. The package calls
  neither reach.io nor reach.rate: the script passes their functions in, so the steps are
  tested with fakes and without the network (`test-rain-inputs.R`, `test-rain-averages.R`,
  `test-rain-radar.R`). Three things stay in the script for the last step: which averages run,
  what is kept between runs (the radar extract, the merges and their keys), and the candidate
  rating's fit, whose call reach.rate records with the rating.

# pdmS7 0.67.0

- **The rain comparison's analysis moved into the package**, the first of three steps in
  `compare-rain-refactor-plan.md`. `compare_rain.R` now calls internal functions for its
  analysis, each in its own file:
  - `R/rain_ranking.R`: the ranking and how sure its order is, each series' warnings, the
    series recommended for calibration, and the hand-off's mask and rating band;
  - `R/rain_checks.R`: the water balance and the long-term average, the years against each
    other, the double-mass bend, the common events and those each series missed, the kriging
    error, the weights and their error, the radar against the gauges, and the gauges' clocks;
  - `R/rain_influence.R`: what each gauge adds, and the radar by season;
  - `R/rain_diagnosis.R`: where the balance fails, the dry steps, the stage spike and the
    rating band's shares.

  What the comparison computes does not change. Three synthetic sites, one with stage,
  gaugings and a rating, give the same outputs before and after, file for file. Each function
  has tests on hand-built series with answers worked by hand (`test-rain-ranking.R`,
  `test-rain-checks.R`). The plots, the report, the data reading and the calls to reach.rate
  stay in the script for the next two steps.

# pdmS7 0.66.0

- **The batch scored as a site is** (`mask-routes-design.md`, the last of its three steps).
  `basin.yml` takes the keys a site's settings take for how a calibration is scored and what
  it may choose for itself:
  - `forecast_use`, `peak_tolerance` and `peak_tolerance_cap`;
  - `rating_band`, a CSV of `q`, `lower` and `upper` in the basin folder;
  - `mask_periods` and `mask_quality`, the latter for codes in a `quality` column of `flow.csv`;
  - `rain_comparison`, for a comparison's mask, band and rainfall factor;
  - `rainfall_factor` and `choices`.

  Each basin's mask, tolerance and decisions are registered with its data, so every stage
  scores alike and `review_batch()` lists what each basin chose. A rainfall factor range joins
  `overrides` for that basin. A basin that gives none of these keys runs exactly as before.
- **A basin's rain checked against its rain comparison.** A site takes its rain from the
  comparison; a basin brings its own in `forcing.csv`, while the comparison's mask and rainfall
  factor were worked out for the series it recommends first. So the batch now checks the basin
  against that series:
  - a different time step fails the basin, as it stops a site;
  - rain totalling more than 1% away from the series over the steps they share goes to the
    review;
  - so does a calibration that runs outside the period the comparison judged.

  The raw forcing is compared, before any snow model.
- **The comparison's warnings in the review.** `scoring_inputs()` adds each of the rain
  comparison's warnings as a decision for review, so `review_calibration()` and
  `review_batch()` list them for a site and a basin alike.
- **An example `basin.yml`** comes with the package (`system.file("examples", "basin.yml",
  package = "pdmS7")`), with every key explained. The many-catchments article has a section
  on how each catchment is scored.
- **One reader for both.** `read_site_settings()` and the batch resolve these keys with the
  same internal code. The new `scoring_inputs()` builds the mask, the peak tolerance and the
  decisions from them. `calibrate_site.R` and `calibrate_batch()` both call it, in place of
  the script's own block.

# pdmS7 0.65.0

- **The mask in the Bayesian calibration** (`mask-routes-design.md`). `calibrate_bayes()`
  takes `mask`: masked flow leaves the likelihood, and `masked_steps` says how many steps it
  left out. It refuses a peak band. Inside the band the error would read as zero, the
  likelihood as a perfect fit, and the posterior would narrow at the flows the rating knows
  least. The parameter band is then for the rated flow. Carrying the band as observation error
  is set out in `future-directions.md`.
- **Fixed: the autoregression ran across gaps.** The likelihood dropped missing errors and then
  treated the rest as one series, so it paired the last error before a gap with the first after
  it. It now restarts after every gap, missing or masked. Each run of scored steps adds only its
  own pairs, and the error model (`rho`, `s2`, and now `m`) is fitted the same way. A record
  without gaps gives the same result as before. One with gaps gives a slightly different
  posterior.
- **In `calibrate_site.R`:** the Bayesian calibration takes the calibration's mask. With the
  peaks tolerated, the summary says its band is for the rated flow.

# pdmS7 0.64.0

- **The mask and the peak tolerance in the Pareto search and the stress tests**
  (`mask-routes-design.md`). These routes now score what `calibrate_pdm()` scores: masked flow
  is left out, an event whose peak is masked is dropped, and a simulated flow inside the
  rating's band scores as a perfect fit.
  - `calibrate_pdm_multi()` takes `mask` and `band`. `log_pareto_calibration()` and a Pareto
    stage in `calibrate_staged()` no longer refuse them, and a project's front reads them from
    the data card.
  - `pareto_validate()` scores the check period as the search was scored, and with a mask or a
    band also raw, in `raw_check_loss_*`.
  - `split_sample_test()` and `parameter_drift()` take `mask` and `band`, pass them to every
    calibration, and score each run twice, `masked` and `raw`, in a new `scoring` column. With
    neither, the two rows are the same.
- **In `calibrate_site.R`:** the stress tests take the calibration's mask and band. Until now
  they scored every flow, though the calibration had left some out as wrong.

# pdmS7 0.63.0

- **The PET checked against the temperature.** The new `oudin_pet()` gives Oudin's
  temperature-based potential evaporation, from the day's mean air temperature and the FAO-56
  extraterrestrial radiation. The new `pet_check()` sets a supplied PET series against it over
  the whole days the two share, as a total and month by month. Its verdict:
  - the PET reads high, at over 1.25 times Oudin's;
  - the PET reads low, at under 0.8 times;
  - the seasons look wrong, when the monthly means correlate under 0.9;
  - in line;
  - not assessed, with under a year shared.

  Oudin's formula is rough, so only a wide departure counts.
- **In `compare_rain.R`:** a `temperature_file` setting in `rain.yml` turns the check on.
  `latitude` defaults to the boundary's centroid. The result shows under "The data" and is
  written to `pet_check_by_month.csv`. A PET out of line goes to `calibration_inputs.yml` as a
  warning, since the water balance and the rainfall factor rest on it.

# pdmS7 0.62.0

- **Where the flow's quality codes fall.** The new `flow_quality()` counts a flow record's
  quality codes by flow band (low, medium, high and the peaks, the highest 1%) and by water
  year. It reads the codes and never sets them: quality control belongs to reach.validate. Its
  verdict says whether the flags gather at the peaks, which a flood model is fitted to, or in
  some years, which points to a gauge fault or a rating then.
- **In `compare_rain.R`:** the flow file's codes are counted, written to
  `flow_quality_by_band.csv` and `flow_quality_by_year.csv`, and shown under "The data". Flags
  gathered at the peaks or in some years go to `calibration_inputs.yml` as a warning, pointing
  to `mask_quality` for flow that is wrong rather than merely doubted.

# pdmS7 0.61.0

- **The area that would close the gap.** `balance_diagnosis()` now gives the catchment area on
  which the flow would fit Fu's range (`area_low_km2` to `area_high_km2`, beside `area_km2`).
  The flow's volume is fixed, so its depth scales as one over the area, and the range is
  `Q A / q_high` to `Q A / q_low`, in closed form.
  - The slow-loss suspect's evidence says how far the nearer end is from the area given.
  - Within a quarter, a boundary drawn wrong or groundwater crossing it could explain the gap,
    and the evidence says to check the boundary and the geology.
  - Further off, the area alone is unlikely to.

  `compare_rain.R` reports the area under "Where the balance fails", in the report and the
  summary, and passes it to calibration as a warning when it is within a quarter.

# pdmS7 0.60.0

- **What each gauge adds: drop-one-gauge.** The new `gauge_influence()` scores a catchment
  average rebuilt without each of its gauges in turn, as the full average is scored: the runoff
  ratio, the quick-response correlation and the events missed. Each gauge gets a verdict:
  - **harms**: the average follows the river better without it;
  - **helps**: worse without it, or more events missed;
  - **adds little**: neither.
- **In `compare_rain.R`** (`drop_one_gauge: true` in `rain.yml`, on by default):
  - it runs on each gauge-only average recommended for calibration: thiessen, equal, equal_all
    and idw, plus the multiquadric and kriging with four gauges or more;
  - if only radar merges are recommended, the best-ranked gauge-only average stands in;
  - it writes `drop_one_gauge.csv` and `drop_one_gauge.png`, a section in the report and the
    summary, and how long it took;
  - a gauge that harms the series to calibrate on is passed to calibration as a warning.

  On the synthetic test catchment, a gauge moved three hours late is found harming the
  average, and the other two helping.

# pdmS7 0.59.0

- **The rainfall factor's range from the balance diagnosis** (fc-bounds-design.md).
  `balance_diagnosis()` now gives the factors the water balance allows (those that put the flow
  inside Fu's range, a closed-form root at each end) and those the rain evidence allows.
  `fc_range()` decides between them:
  - fixed at 1 when the balance closes or was not judged;
  - searched over the overlap, widened to include 1, when the rain is a likely or possible
    cause;
  - fixed and marked for review when the rain is unlikely, as `fc` would hide another fault;
  - searched over the rain evidence alone and marked for review when the two do not overlap.

  `compare_rain.R` hands the decision over in `calibration_inputs.yml`. `site.yml`'s
  `rainfall_factor` takes `auto`. `fixed` stays the default.
- **`choices: auto | manual`** in `site.yml`. `auto` takes every automatic choice a setting
  leaves unset; any setting given still wins. `manual`, the default, changes nothing.
- **Review, then re-run.** Every automatic choice is recorded with the data
  (`register_data(decisions = )`). The new `review_calibration()` lists those choices,
  parameters at their bounds (the rainfall factor at a bound included) and validation well
  below calibration, reviews first, each with the setting that overrides it. `review_batch()`
  does the same for every site of a batch, in one table. `calibrate_site.R` writes the list to
  `review.csv` and puts the reviews at the head of its summary. A reviewer changes the setting
  and runs again, with `previous_project` set to compare.
- **Fix in the new settings: a factor resolved from `auto` lost its reason when the settings
  were read again** (as `calibrate_site.R` does). It came back as "a range given in the
  settings", unmarked for review. It now stays auto unless changed in R. The rainfall factor is
  also read by exact name, so `$` cannot partial-match it to its reason.

# pdmS7 0.58.0

- **The calibration mask and the peak tolerance** (calibration-mask-design.md). Calibration now
  leaves out flow known to be wrong, keeps the uncertain peaks, and allows for the rating's error
  at the peaks only where the forecast's use needs true flow.
  - `calibration_mask()` leaves out periods given or found by the checks (an event the
    calibration rain missed, flow off the applied rating) and, if asked, quality codes. It never
    leaves a flow out for being high. The model still runs through every step, and events are
    still found on the whole record. An event whose peak is masked is dropped whole. It warns
    when more than a quarter of the calibration window is masked.
  - `peak_band()` and `tolerate()`: a dead band at the rating's band, so a simulated flow inside
    it scores as a perfect fit and one outside it as out by its distance from the band. It is
    applied to the simulation before scoring, so every objective works with it unchanged.
  - `calibrate_pdm()` and `calibrate_staged()` gain `mask` and `band`. `register_data()` gains
    `mask` and `peak_tolerance`, so every search in a project scores by them, coarse stages and
    the structure comparison included. The calibration log records both, and each automatic
    calibration records what its score left out. A Pareto calibration refuses them for now.
  - `site.yml`: `peak_tolerance` (`auto`, 0, or a factor), `peak_tolerance_cap`,
    `mask_quality` and `mask_periods`. `auto` is no tolerance for `stage` and
    `hydrodynamic_rated`, where the rating's error cancels downstream, and half the band (about
    one standard error) for `hydrodynamic_own`. A tolerance with no band to hand is refused,
    never assumed. The factor and the reason for it are recorded with every run.
  - `compare_rain.R` writes the mask periods and the band, from the candidate rating's band
    from the gaugings, into `calibration_inputs.yml`. `calibrate_site.R` registers them, reports
    them at the head of its summary, and scores validation both raw and masked.
  - `read_hydro_series()` keeps a quality column, when the file has one, as the attribute
    `quality`.

# pdmS7 0.57.0

- **`compare_rain.R`: one report, and the summary is part of it.** `summary.md` used to be
  written by its own code, apart from the report, so each check had to be written twice and
  the two drifted. Now the report's blocks are the only source.
  - The new `in_summary()` marks the blocks the summary carries: every alert (each is a
    verdict), the ranking, the recommendation, the weights, the suspects, the rating's
    findings and what to do next. `write_report(..., summary = "summary.md")` writes them,
    under their headings, beside the report, so the summary cannot say anything the report
    does not.
  - What was only in the old summary is now in the report: the gauges downloaded, the note on
    Thiessen weights worked out from the geometry, which series cannot be told apart from the
    first, the multiquadric's shape parameter, and the advice on single gauges.
  - Two new sections, in both: **Passed to calibration**, with the rain error and warnings
    exactly as `calibration_inputs.yml` holds them, and **The settings**, naming the settings
    file and pdmS7's version.
  - The settings as used, changes made in R included, are written to
    `rain_settings_used.yml`, which `read_rain_settings()` reads back to the same settings, so
    a run can be repeated after `rain.yml` changes.

  On the synthetic catchment every other output is byte for byte as before.

# pdmS7 0.56.0

- **h19_season's monthly factors tested out of sample.** Scored on the days they were fitted
  to, the factors always look good. The new `test_season_factors()` scores them on years they
  have not seen. It splits the water years into two alternate folds, fits the factors on each
  with `radar_season_factors()`, and applies them to the other's days.

  The scaled radar's total bias and typical daily error are set beside the raw radar's and the
  in-sample scores. The verdict says whether the factors hold (within 10% and better than raw),
  help but less than in sample, or do not help. Any month whose factor moves by over a quarter
  between the folds is named.

  `compare_rain.R` runs it wherever it builds `h19_season` and writes
  `radar_season_factors_test.csv` and `radar_season_factors_by_fold.csv`, with the verdict in
  the summary and the report. When `h19_season` is recommended and its factors do not hold,
  the verdict also goes into `calibration_inputs.yml` as a warning. It needs a fold with 60
  days of rain in both series, so a record of under two water years is not tested.

# pdmS7 0.55.0

- **The hand-off from the rain comparison to calibration.** `compare_rain.R` now ends by
  writing `calibration_inputs.yml` in its output folder, with the new
  `write_calibration_inputs()`. It records:
  - the series it recommends, in order, the first to calibrate on;
  - the rain error to start from;
  - the period judged;
  - the warnings a calibration should carry: the first series' own warnings, a water balance
    that does not close, rating work needed, and gauges whose clocks are out.
- **`site.yml` section 3.** `rain_comparison:` names that folder. `read_site_settings()` then
  reads it with the new `read_calibration_inputs()`:
  - the rain comes from the comparison, and is refused if `data: rain` is given too;
  - the rain error comes from it too, unless `rain_error` is given;
  - a rain step that differs from the site's is refused;
  - calibration years outside the period judged are warned of.

  `calibrate_site.R` repeats the warnings at the start of the run and at the head of its
  summary. `forecast_use:` (`stage`, `hydrodynamic_rated` or `hydrodynamic_own`; `stage` by
  default) records how the forecasts will be used, ready for the calibration mask. The
  template's `rain_error` is now `null`, which still means 0.15 without a comparison.
- **Fix: a `data:` block with `rain_gauges` and no `rain` was read as rain.**
  `read_site_settings()` picked settings with `$`, which partial-matches names, so the rain
  gauges' files were taken as the catchment rain without a word. Settings are now read by
  their exact names.

# pdmS7 0.54.0

- **The gauges' clocks.** The new `clock_check()` says whether a rain series' clock is out
  against a reference over the same place, from the lag at which they agree best, in British
  Summer Time and winter time apart. It tells apart:
  - a logger on local time: an hour late in summer time only;
  - a series stamped at the step's end: a step late all year;
  - a fixed offset;
  - an unsteady clock.

  A lag counts only if it beats lag 0's correlation by `margin`. A period with too little rain
  is left unjudged, and the verdict says so. `compare_rain.R` checks each gauge against the
  radar over it, or, without the radar, against the mean of the other gauges, and writes
  `clock_check.csv`, with the gauges found out in the summary and the report.

# pdmS7 0.53.0

- **`compare_rain.R` reads its settings from a YAML file.** The script is no longer edited:
  its settings live in `rain.yml` (the template is `system.file("examples", "rain.yml",
  package = "pdmS7")`), read and checked by the new `read_rain_settings()`. Each key is the
  name the script already used, grouped for reading (catchment, files, period, rain gauges,
  averages, radar, rating, candidate rating, events); a key may sit in any group or at the top
  level, and a misspelt one is refused by name, never ignored. Every problem in the file is
  reported at once. Folders are taken from the settings file's folder. The script uses a
  `rain_settings` object already in the session, else `settings_file`, else `rain.yml` in the
  working directory; if the file has changed since `rain_settings` was read, it is read again,
  with a message. The rest of the script is unchanged: on the synthetic test catchment its 45
  output files are byte for byte those of 0.52.0. YAML 1.1 reads a bare `y` or `n` as true or
  false, which would lose a gauge's `y` position: the reader keeps them as text.

# pdmS7 0.52.0

- **Radar by season.** The new `radar_by_season()` says why raw radar rain sits apart from the
  gauges, from daily pairs of radar and gauge rain: the radar under-reading winter rain (its
  share falls in winter: beam height, the bright band), the gauges under-catching it (its
  share rises in winter: wind), a level offset alike all year, or missing data (over a tenth of
  the steps). Winter is October to March. The events' rain on the radar against a gauge
  average, by season, is set beside it. `compare_rain.R` runs it on the radar over each gauge
  where the daily files were read, otherwise on the catchment against the best-ranked gauge
  average, and reports the verdict with `radar_by_season.csv` and `radar_by_month.csv`.
- **`h19_season`: the radar scaled to the gauges by a fixed factor a month.** The new
  `radar_season_factors()` gives one factor a month, the gauges' total over the radar's on days
  with at least 1 mm in both, each month blended with its neighbours (1, 2, 1) so the factor
  changes smoothly; a thin month takes its half-year's factor, and factors are held within 0.5
  to 2. `compare_rain.R` builds `h19_season` from them, ranks it with the other averages, and
  writes `radar_season_factors.csv`, dated, for a forecasting system: fixed factors need no
  gauge in real time and no wait for a day's totals. They hold only for the radar product they
  were made from.
- **Fix: `balance_diagnosis()`'s help named an argument and a result that do not exist.** The
  renaming of floods to events reached the help (`events`) but not the code (`floods`); the
  help says `floods` again, in the new words.

# pdmS7 0.51.2

- **`compare_rain.R`: events, not floods.** The report, its tables and plots call the
  rainfall-runoff events what they are; most are modest rises. Files renamed to match:
  `largest_events.csv`; new `missed_events.csv` and `missed_events_by_series.csv`.
- **Events missed, measured properly.** A series misses an event when it records under
  `missed_share` (0.25) of the median series' rain, or less rain than the quick flow, after
  each series is scaled to the median total, so reading high no longer buys fewer misses.
  Events the median series gives under `missed_min_mm` (2 mm) are not scored. The old rule
  (under 0.5 mm, or a ratio above 1) counted mostly events whose window opened after the
  rain. A 90% range over 200 draws, the unscaled count, and the events most series missed are
  reported; the average that missed fewest joins the recommendations when none above did.
- **The event windows in view.** The DMCA-ESR response time and the windows' lengths are
  reported, with a warning when the response time far exceeds the quick-response lag;
  `event_max_response_h` and `event_independent` set the search. A new plot shows the
  largest events' windows, baseflow line and quick flow.
- **Plots reworked.** Rain by year as departures from the median, with year-only swings
  flagged and warned; runoff ratio season by season as a median and range; double-mass as
  departures through time; the quick response with the gaps between series near the peak;
  event ratio boxes reaching 1, with counts; the largest events with averages in colour and
  the rain window's end; lines named at their ends instead of legends over them; the
  variogram with its extrapolation stated; radar against gauges sized by days; the candidate
  rating on a log flow axis beside the gaugings' residuals by date; Fu's range on a useful
  axis; the record's curve left out when it holds one period and nothing off it. Figures no
  longer split across printed pages.
- **New warnings.** Every gauge outside the catchment; the largest events that fell while a
  gauge was missing; a candidate that widens the balance's deficit; a highest stage in no
  event, as from a spike.

# pdmS7 0.51.1

- **`compare_rain.R`: the candidate's band source by source.** With a reach.rate that has
  `rating_uncertainty()`, the candidate's band is its combined band, the gaugings' sampling
  and a gauging error shared between gaugings (`gauging_uncertainty`, and `gauging_group` for
  groups such as methods that share an error), where the shared error is given, and the
  sampling band where it is not, never assumed. The report says which, and gives the
  structural range (the other objective, a limb fewer, a breakpoint moved) as a range, not an
  interval. `candidate_uncertainty.csv` and `candidate_uncertainty_sources.csv` hold every
  source. An older reach.rate falls back to the bootstrap band, with a note to update it.

# pdmS7 0.51.0

- **The candidate rating's bootstrap band.** `compare_rain.R` fits the candidate with
  `candidate_boot` bootstrap refits (500 by default; about a second) and uses the band twice:
  - **`rating_follow_up(band = )`**: the band, not the rule of thumb, decides whether to refit.
    A refit is called for when the rating in force lies outside the band for over a tenth
    (`band_share`) of the flow the gaugings cover; a limb flagged by the 5% rule alone is only
    noted.
  - **`balance_diagnosis(rating_band = )`**: the band's range of a year's flow, over the
    record's stage, joins the stage error as the flow's bound, the two taken as independent.
    The diagnosis can then say whether the rating's own uncertainty could close the gap.
  - **`candidate_band.png`** draws the candidate, its band, the rating in force and the
    gaugings; `candidate_band.csv` holds the band at each stage.
  The band covers the gaugings' sampling only, not gauging error or the choice of limbs, so it
  is a lower bound: a rating outside it is clearly off. `compare_rain.R` needs pdmS7 0.51.0.

# pdmS7 0.50.1

- **`compare_rain.R` fits the candidate rating itself.** When the rating follow-up says to fit
  one (`candidate_rating <- "auto"`, or `"always"`), the script fits it from the gaugings with
  the rating in force's breakpoints that the gaugings span, so the two compare limb by limb,
  falling back to one limb if those cannot be fitted. It is assessed, exported and written up
  for review in `rain_comparison/candidate_rating/` (`rating_report.html`, `export/`,
  `candidate_vs_in_force.csv`), and, with stage, the balance is worked out again on the flow
  it gives (`balance_with_candidate.csv`, and a table in the report). Stages beyond its
  gaugings are noted in the report as extrapolated. The review page needs rmarkdown, knitr
  and pandoc; without them the rest is still written.

# pdmS7 0.50.0

- **Whether the rating needs more work.** The new `rating_follow_up()` reads a balance
  diagnosis, the flow record check and the gaugings against the rating in force, and gives one
  verdict with the findings behind it, each marked act, ask, note or fine:
  - **fit a candidate rating** when a limb's gaugings sit off the rating in force (median
    beyond 5%, or under four in five within 10%) and there are ten or more to fit from;
  - **get high-flow gaugings** when an off limb has too few, or over 5% of the flow comes from
    above the top of the rating;
  - **ask the hydrometry team** when the record was made with a rating not in the export, when
    stage rose in dry summer weather, or when the balance suspects the rating and no gaugings
    were given;
  - **no rating work needed** otherwise.
  Revisions and peaks above bankfull are listed as notes. Every threshold is an argument.
- **`compare_rain.R`** shows the verdict at the head of "Where the balance fails", flagged
  red when work is needed, with the findings table and, for a candidate rating, the two
  reach.rate calls to make one; writes `rating_follow_up.csv`; and needs pdmS7 0.50.0.

# pdmS7 0.49.1

- **`compare_rain.R`: the stage from the WISKI ID alone.** With `stage_file` left `NULL` and
  `flow_station_wiski` set, the stage is now downloaded to `stage_<id>.csv` in `data_folder`
  and read from there on later runs. Before, the record check was skipped unless `stage_file`
  was also named.
- **`compare_rain.R`: gaugings and ratings as data frames.** `gaugings_file` and
  `ratings_file` take a file name in `data_folder`, a data frame as exported, or one
  reach.rate has already read.

# pdmS7 0.49.0

- **Where the balance fails.** The new `balance_diagnosis()` ranks the usual causes of a
  water balance that does not close (the rain, the rating, a slow loss or gain through
  groundwater, abstraction or the catchment's area, and a change over time) with the evidence
  for each:
  - The gap is the flow outside the range Fu's curve allows for the rain and potential
    evaporation, over a broad band of its parameter (1.5 to 3.5, as `omega`).
  - The rain could be out by the spread between the rain series given, and, for rain too
    low, gauge under-catch (`undercatch`, 5%). The flow could be out by the stage error, from
    a flow record check. Each bound is applied by working Fu's range out again with the rain
    or flow moved, so the verdict says whether each could close the gap alone.
  - The rating is judged by the floods peaking above its top, set against the relation of
    runoff ratio to rain fitted to the floods below. Runoff ratios rising with peak size alone
    is not counted, since bigger storms fall on wetter ground.
  - With the output of `reach.rate::check_flow_record()`, it also reads the rating's
    revisions, flow off the curve, flow above the top and bankfull, and summer dry-weather
    rises. A winter rise is noted, not counted, since on a permeable catchment groundwater
    can lift the flow for days after rain.
  - Without a complete year, the balance-based suspects are not assessed, and the rating's
    evidence is still read.
- **`compare_rain.R`:**
  - adds section 8, "Where the balance fails", on the series recommended first, with
    `balance_diagnosis.csv`, `balance_gap.csv`, `balance_floods.csv`, `balance_years.png`
    and `flood_ratio_vs_rain.png`, in the summary and the report;
  - with `stage_file` (downloaded with reach.io from `flow_station_wiski` when missing), checks
    the flow record with reach.rate (`record_checks.csv`, `record_periods.csv`,
    `record_revisions.csv`, `record_off_curve.csv`, `record_curves.png`);
  - with `gaugings_file` and `ratings_file`, tests the rating in force against the gaugings
    (`gaugings_vs_rating.csv`), and takes the rating's top from the highest gauging unless
    `top_stage_m` is set;
  - needs pdmS7 0.49.0.

# pdmS7 0.48.0

- **Block kriging.** `merge_rainfall()` takes `method = "kriging"` (ordinary block kriging of
  the catchment) and `method = "ked"` (kriging with an external drift, such as a long-term
  average grid, given as `drift` on the grid and, optionally, `drift_at_gauges`, or one that
  changes at each step, such as the radar, given as `radar` is). Each step's
  average comes with its standard error, `se`, mm per step. The new `rainfall_variogram()`
  fits the exponential variogram they use, once from many wet steps, of rain relative to each
  step's mean (five gauges cannot support a variogram storm by storm).
- **Faster merging.** Every method but conditional merging weights the gauges linearly, so
  `merge_rainfall()` and `rainfall_cross_validation()` now work the weights out once for each
  set of gauges reporting and do the steps together. On 20,000 steps and 256 cells the
  multiquadric took 0.2 s against 2.4 s step by step; choosing its `c` took 0.13 s against
  4.9 s. The results are the same, to 1e-14.
- **`compare_rain.R`:**
  - builds `kriging`, `ked_lta` (with the long-term average as the drift) and `ked_h19`
    (with each step's radar as the drift, from `radar_cells.rds`, kept in `radar_ked.csv`
    with a key of the gauges' rain, their places and the variogram);
  - draws the fitted variogram (`variogram.png`);
  - reports each kriging average's own error over the floods, as a share of a storm's rain,
    between the steps' errors independent and wholly shared (`kriging_error.csv`).

# pdmS7 0.47.0

- **Choose the averages.** `compare_rain.R`'s new `rain_methods` setting lists the catchment
  averages to build; delete any you do not want. A name the script cannot build is refused.
  An average asked for whose inputs are missing (a boundary, the long-term average grid, the
  radar, 15-minute data) is skipped, and the summary and the report list it with the reason.
- **Fix: a kept radar extract could hold a stale conditional merge.** `multiquadric_h19` was
  worked out as the radar was read and kept in `radar_extract.csv`, reused whenever the H19
  files were the same. A change to the gauges (a correction, a different gauge, another
  period) left it built from the old gauges' rain. The extract now keeps the radar in the
  catchment's cells and the gauges' cells (`radar_cells.rds`). The merge is kept with a key of
  the gauges' rain, places and the multiquadric's c (`radar_merge_key.txt`), and is worked out
  again from the cells, without reading the files, when the key changes.
- **How sure the order is.** The floods are drawn again at random 200 times and the flood
  measures scored on each draw; the measures over the whole record are kept. Each series
  gets the range of places it took in 90% of the draws (`place_low`, `place_high` in
  `rain_ranking.csv`; "places" in the summary and the report). The summary names the series
  that cannot be told apart from the first.
- **Recommended for PDM calibration.** A short list in the summary, the report and
  `recommended_for_calibration.csv`. It holds up to three catchment averages in the ranking's
  order, each not a near-copy of one above it (correlated above 0.995 step by step, with totals
  within 2%), and the best radar-based one when its range of places reaches the first's. Each
  comes with its file, its rain_error (for a radar-based series, the best gauge average's to
  start from), and why it is there.
- **Calendar or water years.** `compare_rain.R`'s new `year_start_month` sets the years its
  water balance and yearly plots are counted in. It is 1 (calendar years, as H19 is stored) by
  default, or 10 for water years. The plots' titles say which.
- **Fix: `water_balance(water_year_start = 1)` named every year by the year after it.** A year
  is named by the year it ends in, and that rule added one from the start month on, which is
  right for water years but not for calendar years. A calendar year is now named by itself.
  Water years are unchanged.
- **A gauge map on every run.** `gauge_map.png`, in the report's "The data", shows the
  catchment and the gauges in use, each named with its Thiessen weight, over the part of the
  catchment nearest each gauge (the shares the Thiessen weights are), with rings 5 and 10 km out
  from the boundary. Other gauges from the search are shown in grey. Before, the report had a map only when the search had run into the
  same folder.
- The `grid_spacing_m` setting now says what it is: the averaging grid, not the catchment's
  delineation. 500 m suits most catchments.
- **Inverse distance weighting.** `merge_rainfall()`, `rainfall_field()` and
  `rainfall_cross_validation()` take `method = "idw"`: each cell a mean of the gauges reporting,
  weighted by 1 / distance^`power` (2 by default). `compare_rain.R` builds it as `idw`.
- **H19 with a mean-field bias correction.** `h19_bias` is the radar over the catchment,
  scaled day by day by the gauges' total over the radar's total at the gauges, over the steps
  where both have a value. A day with under 1 mm of radar at the gauges keeps the radar as it
  is, and the factor is held within 0.2 to 5. It keeps the radar's pattern and timing and
  takes its level from the gauges. The daily factors go to `radar_bias_factors.csv`.

# pdmS7 0.46.1

- 0.46.0 would not install: the new `R/report_blocks.R` was missing from the `Collate` field
  in DESCRIPTION. It is there now, and a test checks that every file in `R/` is collated.

# pdmS7 0.46.0

- **`compare_rain.R` writes `report.html`.** It is one self-contained page, with every plot
  embedded, so it can be emailed or archived. The page opens with alerts: the best series, a
  short-record warning, and a warning that it holds restricted H19 when it does. Then come:
  - the ranking, with each series' warnings;
  - the gauges, with where each sits, how much of the period it has, and its flags and
    correction;
  - the averages, with a table of each one's weights by gauge, beside its effective number of
    gauges, error factor and suggested `rain_error`;
  - the long-term average corrections and check;
  - each test in turn, saying what it tests, with its plot, its notes and its table;
  - the radar;
  - what to do next.

  The text under each plot is the script's own HOW TO READ note, so the two never disagree.
  `summary.md` is still written.
- **The five largest floods.** The new `largest_floods_cumulative.png` has one panel per
  flood. Each panel shows every series' rain added up through the flood, the averages bold and
  the gauges thin, over the hydrograph. `largest_floods.csv` gives each series' total and
  runoff ratio for each flood.
- **Report blocks for scripts.** New exported functions `report_heading()`, `report_text()`,
  `report_list()`, `report_table()`, `report_alert()`, `report_figure()`, `report_image()`
  (a PNG already on disk) and `write_report()` build such pages, using the renderer behind the
  calibration report. `read_plot_notes()` reads a script's HOW TO READ notes back as text.
- **The comparison runs over the stretch every series covers.** One or two years of H19
  beside ten years of gauges left the water balance, the double-mass curves and the yearly
  plots with empty years, since those tests need every series at once. `compare_rain.R` now
  cuts the period compared to the latest first value and the earliest last one, across every
  series and the flow. The summary and the report say so and name the series that set the
  cut. The averages in `catchment_rain/` still cover the whole period, for calibration.
- A gauge already downloaded keeps its counts of readings and quality flags from the run that
  downloaded it, in place of "already downloaded".

# pdmS7 0.45.0

- **Multiquadric scaled by a long-term average rainfall grid.** The new `read_lta_grid()`
  reads a NetCDF grid of average annual rainfall, such as the Met Office's HadUK-Grid
  1991-2020 average (`rainfall_hadukgrid_uk_1km_ann-30y_199101-202012.nc`), for a window;
  `lta_at()` looks up points. Given `lta_rain_file`, `compare_rain.R` builds
  `multiquadric_lta`. Each gauge's rain is taken as a share of its long-term average, a
  multiquadric surface is fitted through the shares, and the surface is scaled back by the
  grid, so a storm falls more heavily where it usually rains more. A flat grid gives the plain
  multiquadric exactly.
- **Gauges corrected to the long-term average.** With `lta_correction` set to `"relative"` or
  `"absolute"`, `compare_rain.R` works out a factor for each gauge: the long-term average at
  the gauge over its average year across a long record (`correction_from` to
  `correction_to`). The factor then scales the gauge's rain over the period compared.
  `"relative"` divides each factor by the gauges' median, so the network keeps its level and
  the long record's own weather cancels. `"absolute"` puts each gauge on the grid's level. A
  gauge with under 70% of the record is left as measured. The factors go to
  `lta_corrections.csv` and `summary.md`. The gauge downloads now cover both windows, and a file
  downloaded for a shorter window is downloaded again. `gauge_downloads_record.csv` in the
  data folder records what each file covers.
- **The check against the long-term average.** `compare_rain.R` sets each series' annual rain
  against the long-term average: a catchment average against the catchment's, a gauge against
  its own cell's. The results go to `long_term_average_check.csv` and a section of
  `summary.md`.

# pdmS7 0.44.0

- **H19 in seconds, from the processed extracts.** The ProcessingNetCDF scripts have already
  extracted H19 for every current PDM polygon, one Parquet file a year
  (`Processed_Annual/H19_YYYY_all_polygons.parquet`). The new `h19_processed()` reads one
  polygon from them onto a complete 15-minute timeline, with `NA` where the extracts have
  nothing, and names the closest IDs when the polygon is not there. With arrow, only that
  polygon's rows are read. `compare_rain.R` uses it when given `radar_processed_folder` and
  `radar_polygon_id`. Reading the daily NetCDF files then becomes optional, needed only for
  the radar over each gauge.
- **One period for the whole comparison.** `compare_rain.R`'s `period_from` and `period_to`
  (in place of `download_from` and `download_to`) cut every series (flow, evaporation,
  gauges, radar) to the period, as well as setting the downloads. A series that does not cover
  it is padded with gaps, with a warning naming it; for a downloaded gauge, the warning says to
  delete its file to download it again.
- **Multiquadric with H19.** Beside `multiquadric` (the gauges only), `compare_rain.R` builds
  `multiquadric_h19` when it reads the daily H19 files at 15-minute steps. That is the
  multiquadric surface through the gauges, with H19's pattern between them: conditional
  merging, `merge_rainfall(method = "conditional")`, at the gauges' shape parameter, worked out
  step by step as the radar is read and kept in the radar extract.
- **A gap is no longer a dry gauge.** `gauge_response()` summed each gauge's rain over a flood
  with missing steps left out, so a series missing for a whole flood came to 0 mm and was
  counted as having "saw almost no rain". With one year of H19 beside nine years of gauges,
  the radar was charged with every flood outside its year. A gauge missing any step of a
  flood's rain now has no depth for it (`NA`) and is never counted dry for it.
- `compare_rain.R` says, at the top of `summary.md`, when under 80% of the record has every
  series. The water balance and double-mass checks use those steps alone. It names the
  shortest series, so it can be left out for a comparison over the whole record.

# pdmS7 0.43.0

- **`compare_rain.R` finds its own gauges.** By default the script now searches the EA
  Hydrology API, with reach.io, for every 15-minute rain gauge around the catchment. The
  search is centred on the catchment's centroid; its radius runs from there to the boundary's
  farthest point, plus 10 km. The first run writes `nearby_gauges.csv` (each gauge's WISKI ID,
  whether it is inside, and how far outside the boundary and from the centroid it lies), with
  a map, `nearby_gauges.png`. It then stops with a ready-to-paste `gauge_ids` line for the
  gauges inside or within 5 km. Put the chosen WISKI IDs in `gauge_ids` and run again: their
  positions come from the search and their rain is downloaded. Gauge files of your own still
  work, with `gauge_source <- "files"`.
- **The boundary from a shapefile.** `catchment_boundary` in `compare_rain.R` and
  `boundary_file` in `check_h19.R` take a shapefile or GeoPackage as well as a CSV of x and
  y. The new `read_boundary()` reads it with sf and moves it onto British National Grid. Every
  feature is merged and the largest part kept, and the result carries its centroid and area.
  `compare_rain.R` warns when that area differs from `area_km2` by more than 5%.
- **Thiessen weights from the geometry.** With no `thiessen_weights` given, the Thiessen
  average uses weights worked out from the gauges' positions and the boundary. Weights that
  are given may name a gauge by its WISKI ID.
- New `distance_to_boundary()`: how far points lie outside a polygon, zero inside.
- sf is now a suggested package.

# pdmS7 0.42.3

- **A file H19 cannot read no longer ends the run.** One file in the archive (10 June 2015)
  has a grid that does not cover the catchment, and `h19_radar()` stopped with "No cells of
  ... fall inside the extent" hours into a read of ten years. Now a file that will not read
  over the extent, whose grid differs, or that is damaged, is skipped: a message names it,
  its steps are `NA`, and `h19$skipped()` lists the files with the reason. The grid is taken
  from the first file that reads. `compare_rain.R` and `check_h19.R` write the list to
  `radar_skipped_files.csv` and `h19_skipped_files.csv`.

# pdmS7 0.42.2

- **H19 is quicker to read.** `h19_radar()` reads each file with ncdf4, opening it once and
  reading only the cells around the catchment, every layer in one call; with `layouts`, the
  steps come from the file names and no file is opened to index them. Before, each file was
  opened about five times and read in full through terra before cropping. terra is no longer
  needed. A step a short day lacks is now `NA`, not a shift of the rest of the day.
- **`h19_layouts()` samples.** By default (`every = "month"`) it reads the first file of each
  month and bisects between any two that differ to find the change to the day: ten years
  take about 130 headers rather than 3,650. `every = "file"` reads them all. Each header is
  read in one open, not three.
- On a year of test files the H19 check runs in 5 seconds rather than 21, with the same
  totals; on a network drive, where opening a file is the slow part, the gain is larger.
- `check_h19.R` and `compare_rain.R` find the archive's newer file names too: from 2020 the
  files are named by the date alone, such as `20200101000000.nc`, not `..._1km_H19.nc`, and
  were missed. A scan of 2019 to 2022 found the change on 1 January 2020: the variable
  renamed, the units, grid and time stamps unchanged. The pattern is
  now 14 digits, anything, then `.nc`, and only the year folders of the period are searched,
  not the processed folders or zips beside them, which also lists faster.
- `h19_layouts()` no longer fails with "missing value where TRUE/FALSE needed" on a file
  whose grid gives no cell size: that is reported as a problem of its layout, and each
  layout names an example file. A test reads a file laid out as the archive's 2010 files are
  (whole numbers scaled by 0.03125, missing -999, eastings from -166500, start stamps).

# pdmS7 0.42.1

- **A quick look at H19**, `inst/scripts/check_h19.R`: for a folder of daily H19 files and a
  period, it reports the files' layouts (`h19_layouts()`, stopping on a problem), reads the
  radar with each layout lined up, and draws the rain at a point and the catchment average
  over a polygon through time (bars above, the running total below, the changes of layout
  marked), and a map of the total with the polygon and point. The series go to CSV.

# pdmS7 0.42.0

- **`h19_layouts()`** reads the headers of a set of H19 files (no radar values, so seconds for
  years of files), groups them by layout (radar variable and units, dimensions, grid cell size,
  alignment and orientation, time units, step and time stamp) and checks each layout: 1 km
  cells, aligned alike, layers 15 minutes apart, units in mm per step or mm per hour. Each file
  gets the shift that puts its times at the start of their step (15 minutes for layers stamped
  at the end) and the factor that puts its values in mm per step (0.25 for a rate).
- **`h19_radar(layouts = )`**: given those layouts, the reader moves each file's times and
  converts its values before putting the steps in order. Without it an archive whose time
  stamp changed from the end of each step to its start failed with "Two files hold layers at
  the same time", the last step before the change and the first after both reading midnight.
  Without `layouts` the reader works as before.
- **`compare_rain.R` reads H19.** Given the folder of daily files, it checks their layouts
  first (`radar_scan_only` to see them and stop), reads the radar in a window around the
  catchment and the gauges, and keeps what it read, so a rerun reads nothing. The radar over
  the catchment joins the comparison as `h19`; the radar over each gauge is set against the
  gauge, day by day, by month and season (`radar_vs_gauges.csv`), as a first look at gauge
  undercatch: a ratio higher in winter points to the gauge losing rain to wind. The summary
  list of downloaded gauges is laid out as a list.

# pdmS7 0.41.0

- **`compare_rain.R` builds the catchment rainfall itself.** Give it the rain gauge files and
  the Thiessen weights, and it builds `thiessen` (the weights given), `equal` (the same gauges
  weighted equally) and, where a gauge has no Thiessen weight, `equal_all` (every gauge
  equally); each renormalised over the gauges reporting at each step. With each gauge's
  position and a boundary file (British National Grid metres) it also builds `multiquadric`
  with `merge_rainfall()`, on the wet steps only, and works out Thiessen weights from the
  geometry to check those given. Each average is written to `catchment_rain/`, ready for
  `calibrate_site.R`, and compared with the single gauges and any other series given, as
  before.
- With `gauge_source <- "hydrology_api"` and each gauge's WISKI ID, `compare_rain.R` downloads
  the gauges' 15-minute rain from the EA Hydrology API with reach.io (`find_stations()`,
  `make_date_chunks()`, `fetch_readings()`): one request at a time with a pause between them,
  a year per request, positions filled from the API, and each gauge saved so a rerun
  downloads nothing. Readings flagged Missing become gaps; other quality flags are counted in
  the summary.

# pdmS7 0.40.0

- **Which rain series best explains the flow**, `inst/scripts/compare_rain.R`: any number of
  rain series (catchment averages and single gauges alike) set against one flow record, from
  the data alone, before any model. Five comparisons on the steps every series covers: gaps;
  the water balance by water year; double-mass curves against the median of the series, so
  the weather cancels and only a change in one series shows; how closely the river's quick
  response follows each series, and at what lag (`gauge_response()`); and, on one common set
  of floods, missed storms and the spread of each series' flood runoff ratios. A ranking over
  twelve measures, warnings for each series in plain English (more flow than rain, a bend, a
  clock an hour out, storms missed), five plots with notes on how to read them, and
  `summary.md`. Copy the script, fill in the area, the step and the files, and run it.
  Given which series are single gauges, and the weights each catchment average uses (or
  estimated from the data where not given), it also works out each average's effective number
  of gauges, `sum(w)^2 / sum(w^2)`, how much of a single gauge's random error survives into it,
  the single-gauge error the gauges' own disagreement over the same floods suggests, a
  suggested `rain_error` for the starter, and the effective number through the record as gauges
  drop out, with the large floods that fell while it was low.

# pdmS7 0.39.0

- **`new_site()`** sets up the folder the starter script works in: `site.yml`, and a `data`
  folder with a note on the files it needs. Nothing is checked until the data are in, so
  there are no errors to begin with, and existing files are never overwritten.
  `new_site(practice = TRUE)` makes a folder ready to run: six years of hourly data from
  `synthetic_catchment()`, two rain gauges, the settings filled in, and the true parameters in
  `data/truth.csv`. The data carry faults to find: gauge error, a rating 15% low above the
  highest gauged flow, and a gauge whose clock is an hour slow.
- `read_site_settings()` says "Cannot find" a missing file (it said "No a flow file"), and,
  when files are missing, where to put them and how to practise first; on the untouched
  example it says to fill in section 1.
- The starter's summary notes rain gauges whose lags differ by an hour or more, the sign of a
  clock or time-zone error.

# pdmS7 0.38.0

- **A starter script for one site**, `inst/scripts/calibrate_site.R`, with its settings file
  `inst/examples/site.yml`, for someone new to R and the PDM. The settings name the data, the
  catchment area and the calibration and validation years; everything else has a default. The
  script writes six numbered folders of plots and tables and a `summary.md` that says what
  each result means: the data and its gaps; the water balance by water year, with runoff
  ratios, losses against evaporation, the Budyko plot, the double-mass curve and a verdict on
  the rain; the floods and those set aside; the calibration, by the protocol of the CAMELS-GB
  trials; the diagnostics (hydrographs, flow duration, residuals, bounds, peaks, timing, the
  search, and with more effort the sensitivity, forecast skill and stress tests); and the
  flow with the rain and the evaporation 10% out. Given several rain files it compares their
  totals and runoff ratios. The first run stops after the checks. Every plot has a "HOW TO
  READ" note beside the line that draws it: what it shows, what good looks like, and what
  should worry you. The run collects the notes for the plots it drew into
  `how_to_read_the_plots.md` in the output folder.
- **More in the starter, for training.** Recessions (which groundwater store the river's dry
  weather suggests, then the model's against the river's); with single gauge files, which
  gauge the river answers to; hits, misses and false alarms at warning thresholds (stand-ins
  at half QMED and QMED when none are given); the notice an hourly updated forecast gives
  before each crossing, with the rain that fell; annual maxima, observed against modelled,
  with the highest gauged flow; flow and bias by season; with the CAMELS-GB bulk results, the
  site's structure, score and parameters beside the 20 catchments with the most similar water
  balance; a band of flows from storm-by-storm rain errors (`rain_error`, 15% by default); and,
  with effort thorough, a band from a Bayesian calibration. New settings: `rain_gauges`,
  `rain_error`, `regional_results`, `bayes_generations`.
- **`read_site_settings()`** reads the settings file into R and checks it, reporting every
  problem at once (a missing file, an area that is not a number, validation years that
  overlap calibration), fills the defaults and makes the paths absolute. The settings print
  as a short list of what will be run, can be changed in R, and the starter script uses them
  when it finds them in the session, leaving its results there too.

# pdmS7 0.37.0

- **The CAMELS-GB bulk calibration**, `inst/scripts/camels_bulk.R`: every screened catchment
  through the protocol settled in trials 1 to 4, with PACK where there is snow, the
  groundwater extension where the water balance calls for it (kept only if better by more than
  0.02 NSE), and a free rainfall factor where the rain is likely too low. Each result records
  the structures equally good at each step of the choice. It runs in chunks, copies each
  chunk's results to the store as it ends, and resumes where it stopped.

- **A structure that cannot run no longer ends a comparison.** `compare_structures()`, and so
  `recommend_structure()` and `calibrate_project(recommend = TRUE)`, leave out a structure whose
  calibration fails on the record (an exponential store on a record that starts at zero flow,
  for one), with a note in the log saying why, and go on with the rest. Before, its error ended
  the whole comparison: in the CAMELS-GB trial it failed a 4 km2 catchment outright. The
  comparison stops only when no structure can be calibrated.
- **The CAMELS-GB trial**, `inst/scripts/camels_trial.R`: 600 model runs a start by default;
  the seed test lists every parameter the two seeds put more than 5% of its range apart; and a
  groundwater arm calibrates aquifer-dominated catchments three ways (the chosen structure, with
  underflow, and with constant abstraction, the rainfall factor fixed at 1), each with two
  seeds.

# pdmS7 0.36.0

- **The unrestricted split, PDM for PCs runoff model 2.** `FlodeUnrestrictedSplitRecharge()`,
  or `recharge = list(type = "split_unrestricted", alpha, beta)`, sends `alpha` of the direct
  runoff to the surface store and `beta` to groundwater, not tied to `1 - alpha` (PDM for PCs
  manual, section 3.6). It runs in the compiled core and in R, is calibrated with bounds for
  both shares, and is flagged when `beta` sits at its lower bound. The water it makes or loses,
  runoff times `alpha + beta - 1`, counts as an input in the water balance, so
  `balance_error_mm` stays a rounding error. `read_pdm_inp()` reads runoff model 2, taking
  `beta` by name; `write_pdm_inp()` refuses it for now, since the manual leaves the place of
  `beta` in the parameter list unclear. pdmS7's `split` was, and remains, runoff model 1.

# pdmS7 0.35.0

- **CAMELS-GB v2 as calibration input.** `camels_read()` reads a catchment's hourly table as
  the Input_Analysis_Pipeline writes it; `camels_forcing()` cuts it to the hours with rain
  (CEH-GEAR hourly ends in December 2016, the flow runs on to 2022), fills short gaps only when
  asked, and keeps flow gaps unscored; `camels_windows()` splits the record into warm-up,
  calibration, validation and test water years (for 1990 to 2016: calibration 1991 to 2007,
  validation to 2012, test to 2016); `camels_batch_folders()` writes the screened catchments as
  basin folders for `calibrate_batch()`, and leaves written folders alone on a rerun. `pet`
  chooses the evaporation product, from the columns the pipeline keeps for each.
- **The CAMELS-GB trial**, `inst/scripts/camels_trial.R`: twelve screened catchments spread
  through the baseflow index, calibrated three times (Hydro-PE with two seeds, CHESS-PE with
  one), giving the seed test, the evaporation test and a runtime estimate for the bulk run. It
  works on local disk, since calibration logs append and a volume does not allow it, and copies
  the results to the store at the end.

# pdmS7 0.34.0

- **Scores for ensemble and probability forecasts.** `ensemble_scores()`, by lead time: the
  CRPS and its fair form (`crps_ensemble()`), its skill over the ensemble mean, the spread-skill
  ratio (near 1 when the ensemble is as wide as its errors), Brier scores for thresholds with
  their reliability and resolution (`brier_score()`, Murphy's decomposition), reliability tables
  and rank histograms, with plots of each.
- **Robustness and uncertainty**, a new section of the website with an overview and six
  articles: counting every error fairly (the Box-Cox objective, choosing its power, rating
  weights), global sensitivity (and why a parameter with a vast range hides the others),
  choosing a model as a forecaster, stress tests, Bayesian calibration, and ensemble
  verification (CRPS, Brier scores, rank histograms and reliability, on ensembles of known
  honesty first).
- **Robust calibration**, a new article: the Box-Cox objective, global sensitivity, choosing
  models as forecasters, the split-sample test, Bayesian calibration with a predictive band, and
  checking that a probability forecast means what it says, all on one synthetic catchment. It
  shows why the Box-Cox power should match the errors: with errors proportional to flow, the
  log (power 0) gives an ensemble as wide as its errors, the power 0.5 one too narrow at the
  highest flows.

# pdmS7 0.33.0

- **Bayesian calibration.** `calibrate_bayes()` samples the posterior of the parameters with
  DREAM(ZS) (ter Braak and Vrugt, 2008; Vrugt, 2016): the sets consistent with the record and
  the priors, in proportion to how well they fit. The likelihood treats the errors on Box-Cox
  flows as a lag-1 autoregression, its autocorrelation and variance set to their best values at
  each set, so the strong step-to-step dependence of hourly errors does not make the posterior
  falsely sure; `temper` flattens it further. A summary gives each parameter's mean, spread,
  5%, 50% and 95% points and the Gelman-Rubin R-hat.
- **Priors**: `prior_uniform()`, `prior_normal()` and `prior_lognormal()`, truncated to the
  bounds, and `priors_from_table()`, which turns a table of predicted parameters (such as a
  descriptor model's) into priors, widened on request.
- **`posterior_band()`** runs sets drawn from the posterior and returns flow quantiles at each
  step: the parameters' uncertainty alone, or with the fitted error added.

# pdmS7 0.32.0

- **Models chosen as forecasters.** `compare_forecasts()` hindcasts every candidate alike
  ([pdm_hindcast()]) and ranks them by skill over persistence at the lead times that matter, or
  by a threshold score, each with its best updating method at each lead or one method for all.
  A model a little worse over the whole record but better a few hours ahead ranks higher, as it
  should for forecasting. Print and plot methods.
- **Stress tests.** `split_sample_test()` is the differential split-sample test: calibrate on
  the drier half of the water years and score the wetter half, then the reverse (or the early
  and late halves, `split = "halves"`). `parameter_drift()` calibrates each period of the
  record on its own and shows each parameter's move as a share of its range: flat lines are
  parameters the data determine, steady slopes a change in the catchment or the record.

# pdmS7 0.31.0

- **An objective that matches how flow errors behave.** `objective = "boxcox"` in
  `calibrate_pdm()` (and `boxcox_loss` in `pdm_objectives()` and `calibrate_pdm_multi()`)
  scores 1 - NSE on Box-Cox transformed flows (`boxcox_flow()`, power `boxcox_lambda`, 0.5 by
  default). A gauge's errors, and a model's, grow with the flow, so least squares on the raw
  flow counts the largest floods many times over; on the transformed scale the errors are
  closer to the same size at every flow, as least squares assumes. `weights` lets flows count
  by how well they are measured: `flow_weights()` turns a rating's relative uncertainty into
  inverse-variance weights and discounts flows above the highest gauging.
- **Global sensitivity.** `pdm_sensitivity()` measures how much each parameter matters across
  its whole range with the others varying too: Morris screening (`mu_star`, `sigma`) or Sobol
  first-order and total indices. Parameters the scores barely respond to are marked
  `negligible`, candidates to fix at a regional value so the calibration keeps only what the
  record can pin down. Print and plot methods.

# pdmS7 0.30.0

- **Faster staged calibration.** `pdm_stages()` gains `method` and `budget`: `method = "dds"`
  searches stages 1 to 3 by DDS with `budget` model runs a start, instead of L-BFGS-B, whose
  finite-difference gradients cost about two runs per parameter per iteration. And
  `coarse_dt` fits stage 1, the water balance and the slow stores, on the record collapsed to
  a coarser step (rain and evaporation summed, flow averaged, gaps kept as gaps): on a
  15-minute record, `coarse_dt = 1` runs stage 1 four times faster. The slow stores'
  parameters carry back to the model's own step unchanged; later stages and every logged
  score use the full record. `log_auto_calibration()` gains `coarse_dt` too, and the entry
  records it.
- On a synthetic 15-minute catchment with a known answer (eight years, the Beggearn Huish
  structure), the three staged calibrations took 139 s by L-BFGS-B (NSE 0.9875 on calibration,
  0.9869 on validation, the truth scoring 0.9874 and 0.9869), 84 s by DDS with 300 runs a stage
  (0.9870 and 0.9863) and 66 s by DDS with stage 1 hourly (0.9870 and 0.9863). The hourly stage
  1 cost nothing; DDS cost 0.0005 in NSE on this smooth synthetic case, which favours gradient
  searches, and is to be weighed on real records.

# pdmS7 0.29.0

- **Pareto-archived DDS** (PA-DDS; Asadzadeh and Tolson, 2013) is the new default search of
  `calibrate_pdm_multi()`. It grows the front directly, keeping the sets no other beats and
  favouring sparse parts of the front, so it fills in the hollows weighted sums cannot reach.
  The weighted searches remain (`"dds"`, `"lbfgsb"`, and now `"nelder_mead"`).
- **One trial engine.** `calibrate_pdm_multi()` now starts and runs every trial as
  `calibrate_pdm()` does: the same start rules (`start`, `start_flow`, `baseflow_fraction`,
  `soil_fraction`), the same engine, log-scaled parameters (`log_scale`), progress messages, and
  chains on several cores with the same answer as on one. In a project the front is searched
  from the project's own start, so it agrees with the logged scores. Fronts searched before
  this version started from the model's default state, so a front may move slightly.
- **`pareto_validate()`** scores every front set on rows the search never saw;
  `plot(front, "validation")` sets calibration loss against it. `log_pareto_calibration()`
  gains `check_share`, a check period cut from the end of the calibration window, so the
  registered validation window still judges a model chosen without it. The report draws it.
- **The knee:** `pareto_choose(front, knee = TRUE)`, or `choose = "knee"`, takes the set where
  the trade-off turns sharpest, with no weights to choose.
- **A trade-off stage:** `pdm_stages(pareto = c(...))` ends a staged calibration with a front
  over the fast response and keeps its knee (or another choice), in memory and in a project.
- **`pareto_band()`** and `plot(front, "band", ...)`: the range of flow across the front's sets.
- **A Trade-offs tab in the app:** search and log a front, draw any pair of its objectives,
  click a set to see its flow and scores against the logged one, and keep it as a trial.

# pdmS7 0.28.0

- **Pareto calibration with event and threshold losses.** `calibrate_pdm_multi()` now takes
  the three terms of the events objective as losses of their own (`event_nse_loss`,
  `event_peak_error`, `event_timing_error`) and a threshold loss (`threshold_loss`), beside the
  whole-record ones, and searches by DDS (`method = "dds"`) as well as L-BFGS-B. Losses that
  change in steps, timing and thresholds, need DDS. The result has the class `pdm_pareto`.
- **Plots of the front.** `plot()` and `autoplot()` draw each pair of objectives (every set
  tried, the front, the pair's trade-off line and the compromise), parallel coordinates across
  all of them, and the flows of the best set on each objective over the largest storm.
- **`pareto_choose()`** takes one set from the front: the best on one objective, the best
  under weights, or the compromise.
- **`log_pareto_calibration()`** runs the search in a calibration project and logs the chosen
  set as an automatic calibration, keeping the whole front in the entry; the report draws it
  and lists its sets.
- **Trade-offs**, a new article: calibrating on events alone, fitting and reading a front,
  choosing from it and logging the choice.
- The multi-objective search no longer writes parameter names into the configuration's
  values, and the Pareto test is quicker on large archives.

# pdmS7 0.27.1

- **Calibration no longer searches the exponential store's `gamma`.** In `q = exp(gamma + a S)`
  the offset only sets where the zero of `S` lies; the flow follows `dq/dt = a q (u - q)`, which
  has no `gamma` in it. From a flow start, the default, two values of `gamma` give the same
  hydrograph to rounding, so the search spent a dimension on a flat objective and reported a
  value that meant nothing. `calibration_bounds()` now holds it at its configured value; an
  override still unlocks it. Fitted flows do not change. The model equations article explains
  why, in symbols and in plain terms.

# pdmS7 0.27.0

- **The modelled well level was 1000 times too flat.** The depth to the water table is
  `W = Ys D` in metres, with the deficit `D` in mm and `Ys` in m per mm (PDM for PCs `wellfac`),
  as UKCEH's Table 3 values need: with `Ys` 0.0204 and `Smax_b` 1641 mm the well ranges over
  33.5 m. The core divided by a further 1000, so the well moved by centimetres. Only the
  `well_level_m` column changes; the flow does not. `Ys` is documented as the well factor,
  `1 / (1000 Sy)` for a specific yield `Sy`, not as the specific yield itself.
- **`fit_well_level()`** fits `ys` and `hw` to an observed well by least squares on the modelled
  storage, after the flow is calibrated, with print and plot methods.
- **Using the groundwater extension**, a new how-to article: when the extension is needed,
  preparing abstraction and well records, setting it up, calibrating a made-up chalk
  winterbourne with a known answer, checking the dry spells and the losses by route, and
  fitting the well.
- **Reading the response** gains comparisons over a year of rain: runoff ratio against soil
  wetness for every event; five soil stores scaled to the same quick flow, whose floods still
  differ; flow duration curves and the monthly baseflow index for each recharge rule; days to
  halve against flow; recessions from small and large floods overlaid; a fingerprint table of
  every option; and three mystery hydrographs as exercises.
- **The website has a light switch** and opens in dark mode: navy for dark, warm cream for light.
  Figures adapt to the mode.

# pdmS7 0.26.0

Fixes from a review of the compiled core, with the R reference changed to match. Results change
only for models with the groundwater extension that use underflow, or that drain an adaptive
cubic store by abstraction, and for lognormal soil stores whose inverse previously failed
silently. Every other model gives the same results as 0.25.0.

- **The cubic store follows its solver with negative input.** With the groundwater extension, an
  adaptive cubic store drained by abstraction switched to Smith's method, whatever its solver.
  It now integrates the continuous equation through the moment flow ceases and on into deficit.
  From 1 mm with k = 1 and 1 mm/h net abstraction over an hour, it ends at -0.164 mm (flow
  ceasing after 0.836 h), where Smith's step gives +0.367 mm. The Smith solver keeps Smith's
  published steps.
- **Underflow is coupled with the main outlet.** Underflow was held at its start-of-step rate,
  and its cap ignored the water leaving by the main outlet, so over a long step it could drain
  the store well below both outlets (from 10 mm with two equal linear outlets of 1 h over 2 h, to
  -4.5 mm). The store and both outlets are now integrated together, each outlet stopping at its
  own threshold within the step: the same case ends at 10 exp(-4) = 0.183 mm, each outlet
  releasing 4.908 mm.
- **The lognormal inverse proves convergence.** It returned its last estimate after 200
  iterations without checking it. It now returns only an estimate whose storage matches to
  1e-12 (relative, at least 1 mm), and stops with an error otherwise.
- **Documented, not changed:** the Smith solver's accuracy limits (`?cubic_routing`), the meaning
  of a negative spring fraction (an import, counted as a gain in the water balance;
  `?groundwater_extension`), the routing coefficient (`q = S^m / kb`, `k = 1 / kb` in the core),
  and four conventions of the implementation in the model equations article: evaporation before
  recharge, negative PET as condensation, discrete fractional delays, and interval-mean against
  endpoint flow.
- New regression tests against closed forms and an independent fine-step integration, through
  the compiled core and the R loop.

# pdmS7 0.25.0

- **One event per flood by default.** `find_events()` now merges the events of one flood
  (`independent = TRUE`), as the calibration, the report, `compare_calibrations()`, the event
  workbench and `batch_events()` already did. Two peaks are separate floods only if they are at
  least `separation` (3) response times apart and the flow between them falls below `trough`
  (2/3) of the smaller. Code that called `find_events()` without `independent` now gets fewer,
  whole-flood events, and so do `screen_events()` lists, `gauge_response()` and the baseflow
  line behind `water_balance()`'s baseflow index. `independent = FALSE` gives the published
  method's events, one per burst of rain, as before; the golden-file check against the
  reference code uses it.
- **The exponential store and PDM for PCs files: still to do.** The structure recommendation
  keeps the exponential groundwater store among its options. `write_pdm_inp()` still refuses
  it, now with a message saying why: its layout in a PDM for PCs input file is yet to be
  confirmed. It will be added once an example file has been checked.

# pdmS7 0.24.0

- **Which gauge the river answers to.** `gauge_response()` takes each rain gauge on its own and
  correlates its rain with the rise in flow, lag by lag: the gauge with the strongest
  correlation drives the quick response. For the largest floods it names the gauge whose rain
  best matches each rise, checks whether each gauge sees the big storms as big, and counts the
  floods a gauge recorded almost nothing for. A negative best lag, rain after the rise it
  caused, flags a clock out. The slow response is not split this way: over days the gauges'
  totals converge. Written up in *Checking the data and the events*.
- **Faster calibration.** The compiled engine raises to the power 3 by multiplication, not by
  the general power function: a model run with the cubic groundwater store takes half the time
  (47 ms to 22 ms for eight hourly years), with the same results. Other structures are
  unchanged.
- **Starts side by side.** `calibrate_pdm()` and `calibrate_staged()` take `cores`, and run the
  starts of a search in separate R processes, with exactly the results of running them one by
  one. `calibrate_project()` uses its `cores` for every search's starts as well as for the
  structure comparisons, so two starts on two cores take about half the time. The default is
  the `pdmS7.cores` option, or 1.
- **The report shows how the structure was chosen.** A new section draws the structure
  recommendation as a flow, one row per component: every option with its validation score, the
  choice, the equally good, the options set aside with a parameter at a bound and the option
  the step started from, with each step's reason beneath. It is rebuilt from the log alone, so
  projects already calibrated get it on their next `build_report()`.
- **Run totals in the report.** Model runs and elapsed time for each structure step, each
  calibration stage and the project in all, with the seconds a run took.

# pdmS7 0.23.0

- **The multi-zone PDM** (PDM for PCs configuration guide, section 5): independent PDMs over
  parts of the catchment, driven by the same rain, their flows added at the outlet. A
  configuration with a `zones` list builds a `FlodeMultiZoneModel`; `run_pdm()`, calibration,
  projects, reports and `compare_calibrations()` take it like a single-zone model. Each zone
  runs on the compiled engine.
- **A fast zone for flashy catchments.** `two_zone_config()` adds a small zone that makes quick
  runoff only (split recharge with `alpha` 1, one linear surface store, a groundwater store it
  never feeds). Every parameter is set; four are searched: its share of the area (0.01 to 0.3),
  soil capacity, surface time constant and delay. Bounds and exclusions without a `zones.`
  prefix apply to the main zone, so existing overrides carry over.
- **Zones in the structure recommendation.** `calibrate_project(recommend = TRUE, zones =
  c(1, 2))` and `recommend_structure(components = c(..., "zones"))` add a last step comparing one
  zone with two, by the usual rule: two zones only if better on validation by more than the tie
  tolerance and not pinned at a bound. `zones = 2` adds the fast zone without a comparison.
  Forecast updating, hindcasts, the events workbench and PDM for PCs files stay single-zone.
- **The rain adds up across the zones.** Each zone takes the catchment-average rain depth over its
  own area, and the zones' areas sum to the catchment's. The rainfall factor `fc` is one
  catchment-wide setting at the top of the configuration, locked at 1 by default and, if
  unlocked, searched as a single parameter for every zone. Giving it both at the top and in a
  zone is refused.
- **New article: the two-zone PDM.** When one zone is not enough, how the fast zone is built and
  locked, a worked example on a made-up flashy catchment, and how to read the result.

# pdmS7 0.22.1

- **A logo**, in `man/figures/logo.png`, shown in the README and on the website.
- **Documentation reorganised.** The calibration articles are fewer and say each thing once:
  - *How automatic calibration works* now holds multi-start, budgets and staged calibration
    (from the retired *Calibration* article), the objectives, including how the weighted stages
    differ from `calibrate_pdm_multi()`'s multi-objective trade-off, the locked rainfall factor
    and the split recharge bounds, and how the candidate is chosen.
  - *How the model structure is chosen* opens with how `recommend_structure()` chooses the
    recharge rule, soil store and groundwater store: the order, the rule and a worked example.
  - *Getting the floods right* explains how events are found (from the retired *Events in large
    samples*) and how to choose them by a flow, such as half QMED.
  - *Many catchments: what automatic calibration recovers, and what limits it* merges the
    large-sample article with the calibration study and the batch half of the events article.
  - *Calibration records* merges *Logging a manual calibration* and *Inside the logs*.
  - New: *Comparing calibrations and PDM for PCs files*.
  - Model options, model equations, scoring and the C core article cover the groundwater
    extension, thresholds from the record and interface version 3.
  The retired pages redirect to the articles that replaced them.

# pdmS7 0.22.0

- **PDM for PCs input files.** `read_pdm_inp()` reads the model of a PDM for PCs `*.inp` file
  into a configuration, and `write_pdm_inp()` writes one, following the manual's conventions:
  the cubic store's `kb` is the cube root of the time constant used, `k2 = 0` means equal
  reservoirs, `tdly` may be given by its position, and the cubic store uses Smith's method.
  The groundwater extension block and its well datum are read; the title, stations, events
  and optimised parameters are kept as attributes; error-prediction, rating and raingauge
  settings are noted, not used. The time step is not in the file, so it is an argument.
  Several hydrological zones, demand recharge, the power distribution and exponential stores
  are refused with a reason. The manual's two example files ship in `inst/examples`.
- **`compare_calibrations()`** runs two or more calibrated models, from configurations, YAML or
  `*.inp` files, or project folders, on the same forcing from the same start, and sets their
  parameters, scores by window, threshold scores against flow markers and errors on the
  largest floods side by side; `plot()` draws their hydrographs for a flood or a window.
- **`calibrate_project()` proposes the best fit in hand.** It proposed the last stage whatever
  it scored, so a staged search that ended worse than the structure comparison's own fit of the
  chosen structure threw the better fit away (seen on Beggearn Huish: calibration NSE 0.898
  proposed over 0.936). The last stage is still proposed when it is within the tie tolerance of
  the best fit, so an events stage keeps its small trade; otherwise the best fit is, with the
  reason recorded in the candidate entry.
- **Split recharge is searched over 0.05 to 0.95 by default**, not 0 to 1, so no search can
  switch a flow path off: at 0 every drop of direct runoff goes to groundwater and the surface
  stores carry nothing. `overrides = list(recharge.alpha = c(0, 1))` restores the full range;
  the acceptance note on a path switched off now appears only at 0 or 1 exactly.
- **The groundwater extension runs in the compiled engine.** Interface version 3 of the C core
  (`src/pdm_core.h`) adds an extension block to `pdm_params` and `pdm_run_ext()`, which takes an
  abstraction series and writes the extension's five columns to their own table. `pdm_run()`
  and its 24 columns are unchanged. Simulation and calibration of extended models now use the
  core, which gives the R loop's results exactly (checked for linear, quadratic, cubic and
  Smith stores through drawdown below zero, a dry spell and refill), at roughly 800 times the
  speed. The start from flow and state correction of extended models stay on the R loop.
- **Flow markers: thresholds from the record.** `flow_markers()` works out QMED (the median of
  water-year maxima, as in the Flood Estimation Handbook), any multiple of it such as
  `0.5QMED`, and flow duration exceedances such as `Q1` and `Q5`. `register_data()` registers
  `QMED`, `Q1` and `Q5` when no thresholds are given (argument `markers`; `NULL` for none), so
  every catchment gets threshold scores; reports mark them as worked out from the record.
- **Events chosen by a flow.** `event_share` in `calibrate_pdm()`, `pdm_stages()` and the
  project functions also takes a flow floor: a marker (`"Q1"`, `"0.5QMED"`), a registered
  threshold's name or a multiple of one, or `c(peak = flow)`. Every event whose observed peak
  reaches it is then fitted, rather than the largest share.

# pdmS7 0.21.0

- **Tier 1.** The package is declared Tier 1 (experimental) under the Flode governance tiers:
  in CI and in every file header. Pull requests run only the test suite, on Ubuntu. The full
  Flode checks (R CMD check with the articles on four platforms, lint and coverage) run by hand
  from the Actions tab, until the package nears release.
- **The rainfall factor is locked during automatic calibration.** `calibration_bounds()` leaves
  `fc` out, so `calibrate_project()`, `compare_structures()`, `recommend_structure()`,
  `pdm_stages()` and `calibrate_batch()` hold it at the configuration's value, 1 in the presets.
  A calibrated factor absorbs the calibration period's rainfall errors and carries them into
  operation, where the rain may come from other gauges or another product. Unlock it by giving
  it bounds, `overrides = list(fc = c(0.8, 1.2))`. Any other parameter is locked with
  `exclude`, as before. The bounds table gains a `default` column marking which parameters are
  locked by default. A run that searched `fc` before now gives different results unless that
  override is added.
- **The PDM groundwater extension**, `groundwater_extension()`, as published in Moore and Bell
  (2002) and the PDM for PCs scientific guide (UKCEH, 2022, section 3 and Appendix B), for
  catchments with pumped abstractions, ephemeral streams and losses below or beyond the gauge.
  It wraps a linear, quadratic or cubic groundwater store and adds:
  - abstraction, `A = cA + fA Ar`, from a recorded series given as a forcing column
    `abstraction` (mm per step);
  - negative storage and flow cessation: the time to cessation within a step and the storage
    after it are the published Eqs. B.1 to B.6, checked against a fine-step solution (linear and
    quadratic exact; cubic by Smith's method, as published, within 0.003 mm at 15 minutes);
    below zero the storage changes by continuity, and flow restarts once recharge refills it;
  - underflow, `qu = (S + Dbu) / ku` (Eq. 10), from the start-of-step storage like the model's
    other losses, never below the underflow outlet;
  - external springs or inter-catchment exchange, a fraction `alpha_b` of the store's outflow;
  - the storage deficit and well level, `hw - Ys (Sbmax - S)` in m (Eqs. 8 and 11).
  Set it in a configuration as `groundwater: extension: {ku: ..., dbu: ...}`. With nothing set
  it changes nothing: the flows equal the standard model's. The water balance, losses
  included, closes to rounding. Its flow parameters are searched by calibration only when the
  configuration sets them, so a loss the record cannot inform stays off. The exponential store
  cannot be extended, since it cannot run dry, nor used with demand recharge.
- **Speed.** A model with the extension runs in R, not the compiled engine: about 2.6 ms a step,
  so a 15-minute record of 17 years takes about 25 minutes a run. It suits checking and short
  records; the compiled version comes next, for calibration on long records.

# pdmS7 0.20.0

Fixes from the Beggearn Huish calibration.

- **One event per flood.** At 15-minute steps, with a response time under two hours, the
  event method cut a long flood fed by several bursts of rain into an event per burst. On
  Beggearn Huish seven of the ten "largest events" were slices of one flood, with event NSE
  down to -234, and the events stage of the calibration fitted that flood several times over:
  it lost 0.04 of NSE, 0.23 of log NSE and 16% of the water balance, and the peaks were no
  better. `find_events(independent = TRUE)` now merges events that belong to one flood: those
  whose flow windows overlap, and those whose peaks are not independent by the rule of UK
  peaks-over-threshold series (at least three response times apart, with the flow between
  them falling below two-thirds of the smaller peak; `separation` and `trough` set the rule).
  The events objective and the events stage, `calibration_checks()`, the largest events of
  the report, `batch_events()` and the Events tab of the app all use it. The default of
  `find_events()` is unchanged: the published method's events, as checked against its
  reference code.
- **A flow path switched off is flagged.** A lower bound of zero is usually a natural value,
  so `calibration_checks()` did not flag parameters there. A split recharge's `recharge.alpha`
  at 0, though, sends every drop of direct runoff to groundwater and leaves the surface stores
  carrying nothing, as it did on Beggearn Huish, where it was reported as "No parameter at a
  bound". `alpha` at 0 or 1 is now flagged, with a note saying what it switches off, and
  `recommend_structure()` sets aside a split recharge that ends there.

# pdmS7 0.19.0

- **Progress during long calibrations.** `calibrate_project()` said almost nothing between
  registering the data and the end, which on a long record is hours, so there was no telling
  whether it was running. It now reports its plan at the start; each structure step and each
  calibration stage as it begins; each structure's calibration and validation scores and the
  time it took; and, after each structure step, the time left at the pace so far. During any
  search, `calibrate_pdm()` reports every minute or so how many model runs the current start
  has made (out of how many, for DDS) and how long each takes.
- **Comparisons on several cores** cannot write to the console, so each structure's progress
  goes to `progress.log` in the project folder, and the console says so.
- `options(pdmS7.progress_every = 0)` turns the minute-by-minute lines off; any other number
  sets their interval in seconds.
- **Report fix.** The candidate's "Calibration window" hydrograph and flow-duration figures
  showed the validation window: the figures were drawn after the loop that made them, and
  every one saw its last window. Each window's figures now show that window.
- **Report: the held-back wettest years** each get a hydrograph of observed and simulated
  flow, once the test has scored them, beside the table of their peaks.
- **Report: the largest events.** A table and a figure of the ten largest events of the
  record by observed peak, in whichever window they fall, with each one's window, peak error,
  timing error and event NSE, and its rain.

# pdmS7 0.18.1

Fixes from a review of 0.18.0.

- **`calibrate_project()` without a validation window** now stops before the search when test
  years are registered, or the wettest years are held back (the default on a long record). The
  test scores a validated candidate, so before it failed only after the whole calibration had
  run. Give `validation`, or `wettest_years = 0`.
- **A rerun of `calibrate_project()`** on a project that has a candidate now finishes whichever
  of the validation, the test and (with `report = TRUE`) the report are missing, instead of
  returning at once. A run interrupted after proposing its candidate can be finished, and a
  report added later.
- **`recommend_structure()`** broke ties on the size of the median peak error, so errors of
  -50% and +50% cancelled to a perfect zero and beat a structure steadily within 10%. It now
  takes the median of the absolute errors. `calibration_checks()` reports it in its summary as
  `median_abs_peak_error`.
- **`pdm_hindcast()`** spread its forecast origins from the first to the last row of the
  window, so a window with gaps, such as one leaving out held-back years, was forecast inside
  them too. Origins now fall only on rows of the window.

# pdmS7 0.18.0

- **`calibrate_project(recommend = TRUE)`** chooses the structure before calibrating. The
  structure given is the starting point; `recommend_structure()` then chooses the recharge
  rule, the soil store distribution and the groundwater store in turn, each by a structure
  comparison on the record, and the stages start from the calibration of the structure it
  recommends. Every comparison and every choice, with its reason, is in the project's log. It
  needs a validation window and costs one calibration per option compared.
- **`stages` and `bounds` of `calibrate_project()`** may be functions of a configuration, such
  as `function(config) pdm_stages(config, events = TRUE)`, so that they suit whichever
  structure is chosen. New `overrides` and `exclude` arguments set the search ranges for the
  default stages and bounds and for every structure compared.
- **`recommend_structure()`** gains `overrides` and `exclude`, passed to
  `compare_structures()`.

# pdmS7 0.17.1

- **New article, "Tailoring calibration to the largest events in the app".** It follows one
  project through the Events tab of `calibration_app()`, with screenshots: loading the largest
  events, reading their peak and timing errors, moving the surface stores and the time delay,
  saving the setting as a trial with a verdict and reasons, checking the recessions, refitting
  the other parameters from the trial on the Trial tab, and proposing and validating the
  result. The scripts that build the project and take the screenshots are in
  `tools/app-screenshots`.
- **Events tab fix.** A slider rounds the run's value to its step, so `b` = 0.439941 showed as
  0.44. The tab took that rounding for a change: it reran the whole record, as for any change
  to `b`, and a saved trial recorded a change to `b` nobody made. A slider now counts as moved
  only when it is more than half a step from the run's value. The event plots are also drawn
  at a higher resolution, so their labels can be read.

# pdmS7 0.17.0

- **`water_balance()`** checks the water balance before calibrating, for the whole record and
  for each water year (from October). Over a year a catchment stores little, so its loss, rain
  minus flow, is mostly evaporation, and two limits follow: flow cannot exceed rain, and the
  loss cannot much exceed the potential evaporation. Years beyond either limit are flagged, and
  so are years whose runoff ratio stands apart from the rest. A lasting change, such as a new
  rating from one year on, can leave no single year apart, so the years are also split at each
  boundary in turn and the largest change in the mean runoff ratio is flagged when it exceeds
  25%; years already flagged on their own are left out of that test, so one bad year is not
  mistaken for a change. Steps with missing flow are left out of all three totals, and part
  years are reported but not judged. It also returns a double-mass curve and the baseflow
  index. `plot()` and `autoplot()` draw each year against the Budyko limits and Fu's curve,
  the ratios year by year, and the double-mass curve.
- **The checks article** has a new section, "Year by year: the water balance", in which a new
  rating from one year on is found by the change test and seen in the double-mass curve. Its
  record now covers five whole water years, and its text on flagged parameters and peak
  errors is written from the results rather than fixed, so it stays true if the example
  changes.

# pdmS7 0.16.0

Standard visuals, part 2 of 4: calibration and event plots.

- **Event plots.** Event tables from `find_events()`, `screen_events()`, `event_scores()` and
  `calibration_checks()` now carry the class `pdm_events`, and `plot()` and `autoplot()` draw
  three standard plots:
  - `balance`: each event's rain against its quick flow on log scales, with a dashed line at
    the runoff-ratio limit and grey lines at 0.5 and 0.1. An event above the limit shed more
    quick flow than the rain that fell, so the rain, the area or the flow is wrong for it.
  - `peaks`: simulated against observed peaks, with the 1:1 line and a 20% band.
  - `timing`: each peak's timing error against its size.
  Screened events are drawn hollow; events from `calibration_checks()` are coloured by window.
- **Checks plots.** `plot()` and `autoplot()` on `calibration_checks()` draw where each
  parameter sits within its search range, on the scale the search used, with any at a bound
  flagged; or the project's events as above.
- **The calibration path.** `calibration_path()` gathers a project's automatic calibrations in
  order: each stage's scores, every start's result, and the candidate's scores in each window.
  It prints a summary, and `plot()` and `autoplot()` draw the scores after each stage, each
  start's objective, and the candidate in each window.
- **"Automatic calibration from start to finish" updated.** Step 1 is now preparing and
  registering the data, with a flow diagram of the preparation functions; step 2 checks the data
  and the events; step 5 shows the check plots; a new section runs the same calibration in one
  call with `calibrate_project()` and plots its stages and parameters.
- **New article: "Checking the data and the events".** Every check in the order to run
  them: annual totals and the runoff ratio, each event's rain against its quick flow,
  screening, parameters at a limit, peaks and timing, and the stages. A copy of the record with
  a mistyped area and an under-recording rain gauge shows each check firing.
- **Renderer.** Hollow points, labelled axis positions, an x range, and score plots whose
  axis need not start at zero; the ggplot2 legends of mixed point and line plots merge.

# pdmS7 0.15.0

The helper functions of the Beggearn Huish calibration script, tested and in the package.

- **Data preparation.** `read_hydro_series()` reads hydrometric exports: split year, month and
  day columns in any of their spellings, one time column in the common formats, or a date and a
  time column, in any time zone; it refuses a file whose timestamps repeat. `align_series()`
  puts several series on one grid over the period they share. `convert_units()` converts mm per
  hour or day, metres, litres a second and megalitres a day, and with `"auto"` works the unit
  out from plausible annual totals. `fill_gaps()` fills by a named rule (stop, zero,
  interpolate up to a longest gap, none) and `zero_negatives()` sets negative values to zero.
  `check_inputs()` reports the period, gaps, negatives, annual totals and runoff ratio, and
  flags anything implausible.
- **Preparation in the log.** Each of those functions notes what it did on the series it
  returns (`preparation_notes()`), and `register_data()` writes the notes into the
  registration entry; the report shows them in its Data section. Data registered without
  notes register exactly as before.
- **`calibrate_project()`** runs a whole logged calibration in one call: project, registration,
  structure, staged calibration, candidate, validation when a window is registered and test
  when one is. A finished project is left as it is; an unfinished one is moved aside.
- **`candidate_model()`** returns the model of a project's candidate.
- **`event_run()`** runs a project's model over a separate event file: from the record's own
  state when the event lies inside the registered record, otherwise from steady state at its
  first flow, with missing evaporation taken from the record. It prints the event's scores
  and `plot()` draws its hydrograph.
- **`calibration_checks()`** returns a `pdm_calibration_checks` list whose print method shows
  the parameters at a bound and the largest events in each window.
- **Article.** The data preparation article has a new section running the same steps with these
  functions.

# pdmS7 0.14.0

Standard visuals, part 1 of 4: the house style and the run diagnostics.

- **House style.** Every standard plot uses the Okabe-Ito colours, which stay distinct with the
  common forms of colour blindness, and gives each colour one meaning: observed flow black,
  the model blue, rain sky blue, a second run or a change vermillion, the calibration and
  validation windows light grey and light orange, thresholds dashed reddish purple.
  `pdm_colours()` returns them by role for your own figures, and `pdm_palette()` gives a fixed
  order for series of equal standing. The previous palette's green and red become almost
  identical to a reader with red-green colour blindness.
- **Base R and ggplot2.** Each standard plot builds one description of what to draw, and two
  renderers draw it: `plot()` in base R and `autoplot()` in ggplot2, so the two always agree.
  ggplot2 is a suggested package: `plot()` always works, and the `autoplot()` methods register
  when ggplot2 is installed. `theme_pdm()` is the ggplot2 theme.
- **Figure sizes.** `pdm_save()` writes PNG, PDF or SVG at standard sizes: `screen`, `report`
  and `report_half` (A4), `slide` (16:9) and `journal_single` and `journal_double`.
- **Run diagnostics.** `pdm_series()` gathers a simulation with its observed flow, rain,
  windows, thresholds and an optional second run; `project_series()` builds it for any model
  entry of a calibration project. `plot()` and `autoplot()` draw a hydrograph with rain hanging
  from the top, flow duration curves, cumulative volume, or residuals with their 30-day
  running mean, over the whole record, a window or any period.
- **Restyled plots.** `plot_hindcast()`, `plot_recession()` and `plot_workbench()` use the
  house style, and each gains `plot()` and `autoplot()` methods on its object.
  `hindcast_scores()` now returns a `pdm_hindcast_scores` data.table so that they dispatch. The
  workbench draws a trial in vermillion (it was orange) and observed flow in black;
  `plot_hindcast()`'s `legend` argument is kept but the legend now sits below the plot.

# pdmS7 0.13.0

- **Events workbench.** `event_workbench()` gathers a run's `n` largest events (10 by
  default) in the calibration or validation window, screened with `screen_events()`.
  `workbench_try()` reruns them with parameters changed and scores each one;
  `plot_workbench()` draws them before and after. A change to the surface stores or the time
  delay reruns only the event windows, from saved states, exactly as a full run would; any
  other change reruns the whole record. The calibration app has a new Events tab: choose the
  number of events, move sliders for the surface stores, the time delay and `b`, and save the
  setting as a logged trial; a button draws the recession plot of the record and the model.
  The calibration log article has a new section on it.
- **Structure recommendation.** `recommend_structure()` chooses the recharge rule, then the
  soil store distribution, then the groundwater store, each by a logged structure comparison
  on the validation window. Structures with a parameter at a bound are set aside; those within
  the tie tolerance of the best are equally good; the incumbent is kept when it is among them;
  otherwise the smallest median peak error on the largest validation events wins, then fewer
  parameters. Each step's choice and reason is written to the log as a note. The choosing a
  structure article has a new section on it.
- **Catchment rainfall from gauges and radar.** `merge_rainfall()` builds catchment-average
  rain by Thiessen polygons, multiquadric interpolation of the gauges (Hardy, 1971), or
  conditional merging of gauges and gridded radar (Sinclair and Pegram, 2005) with multiquadric
  surfaces: the gauges set the level, the radar the storm's shape between them.
  `rainfall_cross_validation()` leaves out each gauge in turn and chooses the multiquadric shape
  parameter; `catchment_mask()` finds the grid cells inside a catchment boundary. Radar can be
  passed as a function returning one step's grid, so a long record need not be held in memory.
  On a synthetic storm field, conditional merging matched the true catchment total within 1%
  with a correlation of 0.98, against 0.78 for Thiessen.
- `rainfall_field()` gives one step's rain field on the grid, for mapping a storm.
- **New article: "Catchment rainfall from gauges and radar".** Why rain is the main error, the
  three methods shown on a made-up storm (maps and cross-sections), checks at the gauges, over
  the catchment and through the river, and how to use H19 radar.
- `h19_radar()` reads gridded H19 radar from the archive's daily NetCDF files (either variable
  name, 2010 to 2019 or 2021 on), crops it to an extent and hands `merge_rainfall()` one
  15-minute grid at a time, loading each day once. `terra` and `ncdf4` are suggested packages.
- **New article: "Automatic calibration from start to finish".** The whole calibration in
  plain English, with flow diagrams: the record's windows, the search loop, choosing the
  structure, the four stages, the checks and where each failure leads, the last steps and the
  log. A small calibration runs live through every step.
- **New article: "Getting the floods right".** A plain-English walk through why a good score
  can hide bad floods, and the tools against it: finding and screening events, the acceptance
  checks, the events stage, the workbench, recession analysis, what a record can tell apart
  about structure, and a suggested order of work. Its worked example runs live.
- **Can the record choose the recharge rule?** `inst/benchmarks/recharge_rules.R` calibrates
  nine made-up catchments with standard, split and demand recharge. Validation scores found
  the true rule in all nine, by 0.08 to 0.25 in log NSE, against 0.003 for the groundwater
  store. Whether the baseflow line rises with each event's quick flow separates split recharge
  from the other two without a model. The calibration study article has a new section on it.

# pdmS7 0.12.0

- **Event screening.** `screen_events()` flags events a hydrologist would not trust: a rise
  lost in the baseflow (`small_rise`: the peak rises less than `min_rise` times the baseflow
  beneath it), more quick flow than rain, gaps in the flow window, and peaks above the highest
  gauged flow. Every test works on flow above the baseflow line, so a high, steady baseflow is
  neither counted as event runoff nor mistaken for a rise. The events objective
  (`event_screen`) and `calibration_checks()` (`screen`) leave flagged events out by default,
  except peaks above the highest gauging, which are flagged but kept; in a project the
  registered highest gauged flow is used.
- **Events rerun on their own.** `event_states()` runs the record once and saves the model's
  state at the start of each event's window; `run_events()` reruns only the windows, from those
  states. With the same model the result is exact. After changing the surface stores or the
  time delay, a lead-in five times the sum of the surface time constants brings event peaks
  within 0.1% of a full run; changing the soil or groundwater stores needs the states saved
  again, and `run_events()` refuses it. This is the groundwork for an events workbench and
  for tracing trade-offs between whole-record and event fit.
- **Recession analysis.** `recession_analysis()` plots how fast flow falls against how high it
  is, from dry, falling steps long enough after rain, and fits the slope of that relation with
  a bootstrap interval over whole recessions. The slope identifies the groundwater store (1
  linear, 1.5 quadratic, 1.67 cubic, 2 exponential) and the exponent of a power store.
  On made-up catchments it recovered every store where recharge stops between events (split
  recharge), but standard recharge, which keeps feeding groundwater through recessions,
  lowered the slopes by 0.1 to 0.9. So the slope is read straight only where recharge stops;
  otherwise compare the record's slope with each fitted model's, which `plot_recession()`
  draws together.
- **Can the record choose the groundwater store?** `inst/benchmarks/recession_stores.R`
  calibrates sixteen made-up catchments with all four stores. The slope read from the record
  found the true store in 8, the closest simulated slope in 9, and the best validation score
  in all 16, but by a median margin of 0.003 in log NSE, below the 0.02 tie tolerance in 15.
  The calibration study article has a new section on it: compare stores, call those within
  the tolerance equally good, and keep the cubic store unless one is clearly better.

# pdmS7 0.11.0

- **Calibrating for events.** NSE over a long record counts time steps, not events, so a
  model can score well with its flood peaks late and low. Four additions guard against it:
  - `calibrate_pdm(objective = "events")` scores only the largest events, found with
    `find_events()`: 1 - pooled event NSE, plus the mean absolute peak error, plus the mean
    absolute timing error in response times, weighted by `event_weights`
    (`nse = 1, peak = 0.5, timing = 0.5`). `event_share` (0.5) sets the share of events,
    largest first, that count.
  - `pdm_stages(events = TRUE)` adds a fourth stage after the polish, which refits the surface
    stores, `b` and the time delay `td` (0 to `td_max` hours) on that objective with DDS
    (`event_budget` runs per start), leaving the water balance as stage 3 set it.
  - `pdm_stages(thresholds = ...)` puts a threshold term on the last stage, which then also
    searches with DDS. Stages may now carry their own `method`, `control`, threshold settings
    and `extra_bounds` (for parameters outside the bounds table, such as `td`).
  - `calibration_checks()` reports parameters that ended at a bound of their search range
    (a lower bound of zero excepted), and the median peak and timing errors and event NSE of
    the largest events in each window.
- `log_auto_calibration()` accepts `objective = "events"` and records its weights and share.
- The "Automatic calibration, explained" article has a new section, "Calibrating for events".

# pdmS7 0.10.0

- **Negative PE is allowed, as condensation.** Potential evaporation products such as MOSES PE
  go slightly negative when condensation exceeds evaporation. Both engines, R and C, now accept
  negative `pet` (rain must still be nonnegative). A negative value is not scaled by soil
  wetness (Eq. 8): its whole depth joins the soil store, however dry the soil, since dew forms
  on surfaces whatever the soil moisture, and a full store passes it on as runoff, like rain.
  `run_pdm()`, `register_data()`, `sim_pdm()` and the calibration functions all accept it;
  missing PE is still refused. Results with nonnegative PE do not change.

# pdmS7 0.9.1

- `find_events()` has been checked against the authors' reference code for DMCA-ESR, run in
  Octave, on three synthetic records (two hourly, one daily): identical response times and all
  663 event windows identical. The help page and the events article record the check.
- **Fix: comparisons finishing within the same second no longer merge.** `compare_structures()`
  named each comparison by its time to the second, so two on one project in the same second
  shared a name, and reading either back returned both. A suffix now keeps them apart.

# pdmS7 0.9.0

- **Events from the records.** `find_events()` finds rainfall-runoff events in continuous rain
  and flow records objectively, with the DMCA-based event separation routine of Giani et al.
  (2022): no baseflow separation, one setting (`rain_min`), any time step that resolves the
  delay between rain and flow. Each event has rain and flow windows, rain depth, peak, and with
  an area, quick flow and runoff ratio.
- `response_time_dmca()` estimates a catchment's response time from rain and flow alone (Giani
  et al., 2021). Ten years of 15-minute data take under a second, about twenty-five times
  faster than the R reference, which `options(pdmS7.engine = "r")` still selects.
- **The event method is in the C core**, beside the model: `pdm_dmca_rho()`,
  `pdm_find_events()`, `pdm_event_summary()` and `pdm_event_scores()` in `src/pdm_core.h`, so
  Python, Scala and other languages find the same events as R. It matches the R reference
  exactly in event positions and within 1e-14 in every number. Golden files for three records
  (hourly, daily, and hourly with gaps) are in `inst/golden/`, checked from R, from plain C
  (`tools/core/check_golden.c`) and from Python (`tools/core/events_example.py`).
- `event_scores()` scores a model event by event: peak error, peak timing, volume error and NSE
  over each flow window. `batch_events()` does it for every basin of a batch, labels each event
  with its window, and compares each basin's observed and simulated response times.
- New article: "Events in large samples: finding them and scoring models on them".
- `synthetic_basins()` at a sub-daily step no longer writes overlapping calibration and
  validation windows, which registration refused.
- **Fix: `ar_from_response_time()` refuses unstable AR sets.** The default family's first
  coefficient is set for 15-minute steps; at longer steps a decay of under about 4.9 steps
  gave a root of 1 or more, so the projected error grew without limit. At hourly steps that
  is any catchment with a time to peak under 4.9 hours. `pdm_hindcast()` used such sets by
  default without a word; it now leaves them out with a warning. Hindcasts of fast catchments
  at steps longer than 15 minutes change.
- The AR article compares the model's time to peak with the records' response time
  (`response_time_dmca()`) as the family's timescale. They forecast alike at 15 minutes; at
  hourly steps the records' shorter timescale gives an unstable set more often and is no
  better where both work, so the time to peak stays the recommendation.

# pdmS7 0.8.1

- **New article: "What limits automatic calibration: a study".** On 30 synthetic catchments,
  four searches are set against the score of the true parameters; the search reaches the best
  fit the record allows. Profiles show that `kb` cannot be recovered from flow records: across
  a hundredfold range it barely changes the flow, because the slow recharge hides it. It
  matters only in a drought long enough to stop recharge, where equally good calibrations can
  disagree by a factor of more than three in low flow.
- The search results are stored as `inst/extdata/search_study.csv`;
  `inst/benchmarks/search_methods.R` regenerates them, including the staged search with the
  polish confined as before version 0.8.0.
- With the free polish of version 0.8.0, staged DDS fits less well than staged L-BFGS-B in all
  30 synthetic catchments (29 with the old confined polish); `calibrate_pdm()`'s help says so.

# pdmS7 0.8.0

- **Staged calibration's polish searches the full bounds.** `pdm_stages()` used to confine
  stage 3 to a quarter of each range either side of stage 2's values. Stage 1 fits with the
  surface stores at their starting values, and where the true stores are much slower it can
  settle on the wrong slow stores; the confined polish could not undo that. On 30 synthetic
  catchments it left two far short of their true parameters' score (NSE 0.904 against 0.995
  in one). With the full bounds, every catchment comes within 0.001 of the truth's score.
  `band` still confines the polish when asked. Staged results change.
- **DDS.** `calibrate_pdm(method = "dds")` adds dynamically dimensioned search (Tolson and
  Shoemaker, 2007), a derivative-free global search; `control$maxit` is its budget of model
  runs per start. It accepts threshold objectives, and `calibrate_batch()`,
  `calibrate_staged()`, `compare_structures()`, `log_auto_calibration()` and the app offer it.
  On the smooth NSE of the standard structure, L-BFGS-B remains the better choice: given the
  same number of model runs, DDS fitted less well in 29 of 30 synthetic catchments.
- **The large-sample article checks each calibration against the truth.** Calibrations reach
  the true parameters' score in almost every catchment, so a parameter that still comes back
  wrong (`kb` above all) cannot be recovered from the record, whatever the search. The article
  now calibrates all parameters at once.
- `inst/benchmarks/search_methods.R` compares the searches on the large synthetic sample.

# pdmS7 0.7.0

- **Large samples.** `synthetic_basins()` writes a sample of synthetic catchments, each with its
  own climate and true parameters, as basin folders ready for `calibrate_batch()`, with each
  truth saved beside it. New article: "A large sample: what automatic calibration recovers".
- `calibrate_batch()`'s default structure takes each basin's time step from its data, so daily
  and 15-minute basins need no structure of their own.
- Parallel workers in `calibrate_batch()` and `compare_structures()` now use the main session's
  library paths, so a package installed outside the default library (by `R CMD build`, renv or
  a user library) works with `cores > 1`; workers used to fail with "there is no package
  called 'pdmS7'".
- `read_projects()` and `batch_results()` report `wettest_score`, the headline over the
  held-back wettest years.

# pdmS7 0.6.0

- **The standard preset has a realistic water balance.** It used to drain its soil to
  groundwater within a day (`kg` = 24 h), so the soil stayed nearly empty and evaporated about
  2 per cent of potential. It now has a soil capacity up to 300 mm (`cmax`) and `kg` = 4000 h:
  evaporation about half of potential, baseflow index near 0.6. `pdm_model()`'s defaults and
  the parameter catalog match. Results from the preset or default models change; calibrations
  of real data, which set their own parameters, do not.
- `initial_state_from_flow()` warns when a steady start would need more soil storage than the
  store holds; the soil is then capped and the run starts out of balance. This used to happen
  silently.
- `calibrate_staged()` takes `start` and `baseflow_fraction`, like `calibrate_pdm()`.

# pdmS7 0.5.0

- **Extrapolation checks in calibration projects.** Calibrations are fitted to the floods in the
  record and used for larger ones; this release makes that visible before sign-off.
  - `register_data()` holds back the two wettest water years (October to September) in the
    calibration and validation windows by default. No calibration, trial or validation scores
    them; `test_candidate()` reveals them once, with the test window, under the same rules. Set
    `wettest_years` to change the number, or 0 to hold none back. Holding years back needs a
    `time` column and enough record to leave three years, so short records now need
    `wettest_years = 0`.
  - Each automatic calibration keeps the parameter sets it tried that score within
    `tie_tolerance` (default 0.02) of its best headline, up to 50 spread-out sets. The test
    reports, for each held year, the observed peak, the candidate's peak and the range across
    those sets.
  - `register_data(highest_gauged_m3s =)` records the highest check gauging. Flows above it,
    where the rating is extrapolated, are counted window by window at registration and flagged
    in the test. The fit is unchanged.
  - The report, the app and `calibrate_batch()` (through `basin.yml`) carry all three. Sign-off
    needs the test when years are held back, even without a test window.
  - Projects registered before 0.5.0 hold nothing back and reproduce as before.
- **Synthetic rivers.** `synthetic_catchment()` builds a calibration problem with a known
  answer: stochastic rain drives a PDM with a lowland water balance, named storms can be added,
  and a simulated gauge records the flow with persistent (AR(1)) error and an optional rating
  bias above the highest gauged flow. `synthetic_rain()` generates rain and PET at any step by
  four methods: Neyman-Scott and Bartlett-Lewis rectangular pulses, a Markov chain with gamma
  amounts, and seasonal block resampling of a real record. `fit_rain()` fits the first three to
  a gauge record, including one read with reach.io; `rain_statistics()` gives the pulse models'
  exact statistics; `rain_parameters()` the illustrative built-in values.
- `wettest_years()` ranks the water years of any record by peak flow.
- `calibrate_pdm(archive =)` keeps every trial's parameters and a score of your choosing.
- New articles: "Larger floods: extrapolation and the rating", built on a synthetic river
  whose true peaks are known, and "Synthetic rivers: try everything on a known answer".
- The benchmark protocol is at version 0.3: a PDM-only extrapolation check on the wettest
  years, outside the head-to-head comparison, which holds no years back.

# pdmS7 0.4.1

- **Calibration starts from the first observed flow.** Every trial of `calibrate_pdm()`, and
  every run in a calibration project, starts in steady state at the first observed flow, so a
  slow groundwater store is full when scoring begins and cannot bias its own parameters.
  `calibrate_pdm()` gains `start` (`"flow"`, the default, or `"soil"` for the earlier start),
  `baseflow_fraction` and `start_flow`. `register_data()` records the rule; projects registered
  earlier keep the soil start, so their recorded runs still reproduce. Calibrations will differ
  from those of 0.4.0 where the warm-up was short.
- Locks on the calibration log and on shared CSV files recover from a dead session's lock
  without the race that could delete a fresh one.
- The run log and batch status refuse to append rows under a header with different columns.
- `validate_candidate()` re-checks the candidate under the lock.
- `calibration_app()` restores the identity options when it closes.
- The C++ binding unpacks parameters in one place.

- Six new pages on the website: "Where to start" (reading paths by role), "Preparing your
  data" (from EA sources through reach.io to model files, with a checklist), "Reviewing a
  calibration: a Steward's guide", a glossary, troubleshooting, and further reading. The home
  page states the package's purpose, "Get started" opens the reading paths, and the roadmap is
  rewritten.
- The benchmark protocol is at version 0.2, with its decisions closed.
- Every source file is commented: the R package, the compiled core, the golden checker and the
  tests (each test states what it guards). A code review accompanies it, in `code-review.md`
  and under Guides on the website: no errors in the hydrology; two medium and seventeen low
  findings, ranked, with remedies for decision.
- `pdm_hindcast()` reports "No forecast origins fit in the window" for a window too narrow for
  any origin, instead of an internal error.

# pdmS7 0.4.0

- New `pdm_hindcast()` reruns past forecasts from many origins, using the rain that fell, with
  no updating, persistence, AR post-processing as in IMFS (the Environment Agency 2024 default,
  a default-family set from the model's response time, and optionally a set fitted to the
  calibration period) and state correction. `hindcast_scores()` scores each lead time: NSE,
  RMSE, bias, skill against persistence, threshold POD, FAR and CSI, and lead time over time to
  peak, so catchments and models line up on one axis. It also scores another model's forecasts
  given as a table. `plot_hindcast()` plots any score against lead time.
- New `pdm_response_time()` measures a model's time to peak, recession and centroid lag from a
  pulse of rain, with an optional check against an FEH time to peak.
- New `ar_ea_default()` and `ar_from_response_time()` give AR coefficients in the Deltares
  convention used by IMFS and reach.postproc; the second follows
  `reach.postproc::default_family_ar_parameters()` exactly.
- New `calibrate_staged()` and `pdm_stages()` calibrate in stages: water balance and slow
  stores on log NSE with a volume penalty, then the fast stores on NSE, then a joint polish
  within narrowed bounds. `log_staged_calibration()` writes one `auto_calibration` entry per
  stage, each recording its stage; `calibrate_batch(staged = TRUE)` does the same per basin
  and resumes from the last finished stage.
- `calibrate_pdm()` gains `objective = "log_nse"` and `volume_weight`, a penalty on the
  absolute volume error.
- `calibrate_batch()` handles snow basins: with `snow: true` in `basin.yml` and a
  `temperature` column, PACK at fixed parameters turns precipitation into rain and melt, the
  PDM is calibrated on that, and a log note records the PACK settings and the raw forcing's
  checksum.
- New articles, "Testing forecasts with hindcasts" and "AR and ARMA error correction,
  explained". "Automatic calibration" and "Calibrating
  many catchments" cover staged calibration and snow basins.
- Internal: the calibration functions are split into smaller helpers; no results change.

- The introductory articles are rewritten in plain English with figures of the model
  running: "How the PDM works" (buckets, dry and wet ground, the saturated area, the two
  paths to the river, the water balance, and what each setting does), "How the snow model
  works" (a winter, rain on snow, snow cover, settings, and snow with the PDM) and "Your
  first model run" (from data files to a calibrated, saved model). Each ends with a short
  equations appendix; the new "Model equations" page holds the full reference.
- New `write_pdm_config()` writes a configuration that `read_pdm_config()` reads back
  exactly; general YAML writers round numbers to seven significant figures.
- "Calibrating many catchments" is rewritten as a plain-English, step-by-step guide to
  `calibrate_batch()`, run live with an interruption and a failure. "Automatic calibration"
  is rewritten in plain English.
- New `calibrate_batch()` runs one calibration protocol on every basin in a folder (each
  with `forcing.csv`, `flow.csv` and `basin.yml`), giving each basin its own calibration-log
  project, in parallel with `cores`. It can be stopped and restarted at any point: each
  basin carries on from its last completed step and finished steps are never repeated.
  Failures are recorded with their reason without stopping the batch. `batch_status()`
  shows progress from `batch-status.csv`; `batch_results()` collects the projects.
- Three new articles: "Scoring a simulation" (every score, with the contingency table,
  event matching, events against steps and the performance diagram), "Automatic
  calibration" (bounds, log-scale search, the two optimisers and threshold objectives) and
  "Inside the logs" (project folders, entry files, the checksum chain, the run log and the
  register). The site's articles are regrouped into Calibration, Records and review, and
  Forecasting.
- New `compare_structures()` calibrates several model structures alike, in parallel with
  `cores`, logs each as a structure and an automatic calibration linked by a comparison id,
  and ranks them on the validation window, with optional two-way cross-validation.
  `structure_comparison()` rebuilds a ranking from the log. `structure_set()` gives the
  standard PDM and seven one-change variants; `calibration_bounds()` gives default bounds
  from `inst/calibration-bounds.csv`. The report and the app (a new Structures tab) show
  comparisons.
- `calibrate_pdm()` and `log_auto_calibration()` gain `log_scale`, searching named
  parameters uniformly in log(value).
- `register_data()` gains an optional `test` window, scored once by the new
  `test_candidate()` entry after every choice is made, and required before sign-off when
  registered.
- New article, "Choosing a model structure".
- New article, "Calibrating many catchments": one logged protocol applied to a batch of
  basins, budgeting, catching failures, judging scores as a distribution, checking whether
  multi-start runs agreed, and how well calibration recovers known parameters.
- New `read_entry()` returns one calibration-log entry in full, and `read_projects()` gains
  `validation_score`, the candidate's headline score on the validation window.
- New threshold verification. `pdm_threshold_scores()` scores one or more thresholds at
  once: events (episodes above a threshold, merged across short gaps and matched within a
  timing tolerance) give probability of detection, false alarm ratio, critical success index
  and frequency bias, plus crossing time, peak timing, peak, duration and volume errors for
  each hit; a step-by-step count adds probability of false detection, equitable threat
  score and Peirce skill score.
- `register_data()` gains `thresholds` (flows, or levels converted through a registered
  `rating` table and never extrapolated) and event settings. Every logged run is scored at
  every threshold, and a threshold score such as `csi:Flood Warning` may be the headline.
  The report adds a threshold table and a performance diagram.
- `calibrate_pdm()` gains `method = "nelder_mead"`, a derivative-free optimiser kept
  within the bounds, and an optional threshold term in the objective (`thresholds`,
  `threshold_weight`, `threshold_score`), or `objective = "threshold"` alone.
  `log_auto_calibration()` passes registered thresholds by name and records the method,
  objective and number of model runs. The default method and objective are unchanged.
- New article, "Logging a manual calibration": a complete project from start to sign-off,
  integrity checks and tampering, the report, and tracing operational runs with the run
  log.
- New `calibration_app()`: a Shiny app over the calibration log for staff who prefer not
  to script. Setup (start, register data, select structure), Trial (adjust parameters,
  preview the hydrograph and scorecard against the parent, save with a verdict and
  reasoning; notes; automatic calibration), History (path, every run, compare two runs,
  propose and validate a candidate), Report (integrity, build and download) and Sign-off.
  Every button calls the exported function a script would, so the same rules apply.
  shiny is a suggested package, needed only for the app.
- New opt-in run log. With `options(pdmS7.run_log = "runs.csv")` or `PDMS7_RUN_LOG` set,
  every `run_pdm()` call, and so `sim_pdm()` and `sim_snow_pdm()`, appends one row: who,
  when, an optional tag, the model's `pdm_fingerprint()`, a checksum of the forcing, period,
  versions, run time, and success or the error message. Calibration evaluations, spin-up
  cycles and the calibration log's own reruns are not logged. With a register of
  calibration projects set (`pdmS7.register` or `PDMS7_REGISTER`), each run is marked
  `approved`, `superseded` (its project was reopened) or `unapproved`; runs are never
  blocked. New `read_run_log()`, `approved_configurations()` and `pdm_fingerprint()`.
  Logging is off by default and a logging failure never stops a run.
- New calibration log: an append-only, tamper-evident record of a calibration project.
  `start_calibration_project()`, `register_data()`, `select_structure()`, `log_trial()`,
  `log_auto_calibration()`, `log_note()`, `propose_candidate()`, `validate_candidate()`,
  `sign_off_project()` and `reopen_project()` each write one YAML entry recording who,
  when, which data and parameters, the scores and the reasoning. Entries are chained by
  MD5, data are copied and checksummed, and every run records a checksum of its output.
  `verify_project()` detects edits, gaps, changed data and runs that no longer reproduce.
  A Steward cannot sign off their own calibration. `read_project()`, `project_trials()` and
  `read_projects()` read the record. Design: `calibration-log-design.md`.
- New `build_report()` writes a calibration report generated from the log: a
  self-contained HTML file with embedded figures, and a Markdown copy. It shows integrity
  status first, then data and scoring windows, model structure, the calibration path as a
  tree and a table, the candidate's hydrographs, flow-duration curves and scorecard for both
  windows, parameter sensitivity on a shared scale, sign-off history, and the final
  configuration. It uses base graphics only.
- New `pdm_scorecard()`: NSE, log NSE, KGE and its components, RMSE, signed and absolute
  volume error, peak error, and the Yilmaz et al. (2008) flow-duration-curve signatures.
- Five new illustrated articles on the package website: choosing model components, starting
  states, calibration, forecast updating, and the C core. Articles, guides and the function
  reference are grouped by topic in the site navigation. DESCRIPTION gains `URL` and
  `BugReports`.
- `calibrate_pdm()` gains opt-in multi-start calibration through `starts` and `seed`.
  Start 1 is the configured point; extra starts are drawn uniformly inside the bounds, all
  are optimised, and the best objective is returned. The result gains `start_results`, a
  table of per-start objective, convergence code, evaluation count and fitted parameters.
  The default `starts = 1L` runs the same single optimisation as earlier versions.
- `run_pdm()`, and so `sim_pdm()` and `calibrate_pdm()`, now run a compiled time loop for
  every capacity distribution; standard, split and demand recharge; and cascade, power-law and
  exponential stores on either route. It is about 430 times
  faster. Output agrees with the
  R loop to rounding: bit-identical on R 4.3, with last-place differences on R 4.5 and later,
  where calibrated parameters can differ from earlier versions by about 1e-13 relative.
  `options(pdmS7.engine = "r")` forces the R loop, which remains the reference
  implementation. Building from source now needs a
  compiler (Rtools on Windows); cpp11 is a build-time dependency only.
- Added `inst/benchmarks/time_solvers.R` and a report at `docs/benchmarks/solver-timing.md`
  timing both solvers and both engines on daily and 15-minute series.
- `pdm_model()` (and so `pdm_from_config()` and `sim_pdm()`) warns, once per session, when the
  Smith cubic solver is used with a step above 1 hour. Its error grows with the square of the
  step and reaches 60 to 100 per cent of peak flow at a daily step. Results are unchanged; the
  default adaptive solver is unaffected. `inst/benchmarks/smith_step_error.R` reproduces the
  evidence.
- The compiled time loop now sits behind a language-neutral C interface (`src/pdm_core.h`,
  interface version 2), so other languages can call the same model code. `src/pdm_engine.cpp` is a thin R wrapper over
  it, and results are unchanged. The core validates its own inputs and leaves the caller's
  state untouched on error. `tools/core/README.md` covers building it without R.
- Golden test files in `inst/golden/` hold inputs and expected outputs from the R reference,
  for checking any binding of the core. `tools/core/check_golden.c` checks them from plain C.
- The triangular capacity distribution is now inverted exactly (cube root or the
  trigonometric solution of a cubic) and the lognormal by safeguarded Newton iteration, in
  place of `uniroot()` with a 1e-10 tolerance. Storage round trips improve from about 2e-11 to
  1e-14 mm; model outputs for these two distributions change by at most about 3e-11.
- Fixed: the rectangular distribution's `capacity_mean()` used (cmin + cmax) / 2 while its
  other methods used the Pareto b = 1 form, which can differ in the last place. A soil store
  filled exactly to capacity could then fail with "Soil storage exceeds capacity_mean". Both
  now use the Pareto form, so `capacity_mean()` can change in the last place.
- The PACK snowpack also runs in the compiled core, about 540 times faster than its R loop
  and bit-identical to it on R 4.3. `sim_pack()` and `sim_snow_pdm()` use it automatically.
  The core gains `pdm_pack_run()` for snow alone and `pdm_snow_run()` for snow feeding PDM.
- New `initial_state_from_flow()`: a warm start in steady state with the flow observed at
  the start of a run. Routing stores deliver their share of the flow, the soil store is set so
  that recharge equals baseflow, and delay queues hold the water in transit. It replaces an
  arbitrary soil fraction for short test runs and forecasts. Also in the core as
  `pdm_state_from_flow()`.
- Forecast updating also runs in the compiled core: `correct_state()` (state correction,
  Moore 2007 Eq. 28-30) and `update_forecast()` (ARMA error prediction, Eq. 31-42), with
  `pdm_correct_state()` and `pdm_update_forecast()` for other languages. Results are
  bit-identical to the R code. Fitting the ARMA coefficients stays in R.
- The compiled core is now plain C99 (`src/pdm_core.c`), so other languages need only a C
  compiler to build it. Results are bit-identical to the previous C++ version.
- Fixed: the compiled engine rejected an initial state whose values were all stored as
  integers, for example one read with `read.csv()`. The R loop accepted it.
- A peak timing objective is deferred.

# pdmS7 0.3.1

- Added three executable vignettes: PDM equations and functions, PACK snow
  accounting and defaults, and a synthetic calibration/validation/restart workflow.
- Added reproducible process diagrams, soil/cover curves and workflow hydrographs.
- No changes to the numerical model APIs or equations.

# pdmS7 0.3.0

- Added optional PACK S7 snow components, conservative substep accounting,
  areal depletion, fresh-snow memory and coupled PDM restart.
- Added the image parameter preset (explicit hourly-unit assumption) and a
  distinct report-typical preset, with full parameter mapping and source notes.
- Added multi-objective metrics, weighted multi-start calibration, evaluated
  Pareto trade-offs, configurable scales and joint snow/PDM parameter paths.
- Documented river networks and additional state assimilation as future work.

# pdmS7 0.2.0

## Flode Tier 3 engineering target

- Introduced `Flode`-prefixed S7 classes with existing class names retained as aliases.
- Added `sim_pdm()` with explicit depth units, integer minute steps, data.table
  output, UTC timestamps, and warm-up flags.
- Added safe YAML loading and an illustrative configuration file.
- Replaced CSV input with `fread()` and tabular assembly with `rbindlist()`.
- Added state-object validation and structured debug logging.
- Converted numerical regression checks to testthat and added interface tests.
- Added roxygen source documentation, renv, lintr, and pinned shared Flode CI.
- Retained the earlier simulation functions and output column names for compatibility.

This release targets the Tier 3 technical checks. It is not formally approved
for operations: human maintainer attribution, independent review, and catchment
validation remain required. Version 0.1.0 serialized S7 objects should be rebuilt
from their saved configuration because the canonical class names have changed.
