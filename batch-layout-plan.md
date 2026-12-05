# The batch in the catchment layout: plan for 0.75.0

The fourth step of `catchment-layout-design.md`: basin projects under `4_calibration/`, and the
tour and the article rewritten for the new layout.

## Where things stand

- `calibrate_batch(basins, output)` writes one calibration project a basin at `<output>/<id>`,
  with `batch-status.csv` beside them. Its seven steps (start, register, structure, calibrate,
  candidate, validate, test) are its own, resumable from the log.
- `batch_results()`, `review_batch()` and `batch_events()` read the projects at
  `<output>/<id>`; so do `many-catchments.Rmd`, `large-sample.Rmd` and
  `ar-error-correction.Rmd`, and `test-batch.R`, `test-review.R`, `test-events.R`,
  `test-staged.R` and `test-synthetic.R`.
- A site's project is at `<catchment>/4_calibration/project`, beside the module's files.
  `calibration_app()` and `.calib_need()` look for it there.
- The two plans disagree. `catchment-layout-design.md` keeps the batch's steps and moves its
  projects. `calibration-functions-plan.md` says the batch calls `calibrate_site()`.
- The tour (`inst/examples/settings_files.R`) still starts with `new_rain_site()` and warns
  that `calibrate_site.R` overwrites the session's variables, which 0.74.0 ended.

## Decisions

1. **Does the batch call `calibrate_site()`?** *Recommended: no.* `calibrate_site()` needs a
   `site.yml` and a site's data files, runs the checks first, searches by `effort` rather than
   the batch's `objective`, `starts`, `method` and `staged`, and writes some thirty plots a
   site. Calling it would change every batch result, which is a change to scoring and would
   need a design note of its own, and would make a 600-basin run far slower. The batch keeps
   its steps; `calibration-functions-plan.md` is corrected.
2. **Where a basin's project goes.** *Recommended:* `<output>/<id>/4_calibration/project`, as a
   site's, so `calibration_app("<output>/<id>")` and the module checks find it unchanged. The
   alternative, the design note's literal `<output>/<id>/4_calibration`, makes a basin's module
   folder and its project one, unlike a site's.
3. **What else a basin's `4_calibration` holds.** *Recommended:* `handoff.yml` and
   `summary.md`, written when the basin finishes (candidate, scores, steps, warnings), and
   `index.md` in the basin's folder from `catchment_status()`. No plots or `report.html`: the
   project's own report is one call away (`project_report()`) and plots for every basin would
   slow a large batch. `batch-status.csv` stays at the top of `output`.
4. **Batches already run in the old layout.** *Recommended:* `calibrate_batch()` moves a basin's
   old project (`<output>/<id>` holding the project marker) into
   `<output>/<id>/4_calibration/project` before its steps, and says so in the status message,
   so a half-run batch resumes rather than starts again. The log is checked after the move;
   the move stops the basin, with the reason, if the check fails. `batch_results()` and
   `review_batch()` read only the new layout. The alternative is to stop and ask the user to
   move them.
5. **The tour and the article.** *Recommended:* the tour rewritten on `new_catchment()` (or
   `new_site(practice = TRUE)`), one call a module (`compare_rain()`, `review_rating()`,
   `check_record()`, `calibrate_site()`, `diagnose_site()`, `input_uncertainty()`), with
   `index.md` read between, then the batch in the new layout. The note on overwritten names
   goes. `settings-files.Rmd` and `many-catchments.Rmd` follow; `large-sample.Rmd` and
   `ar-error-correction.Rmd` get the new project paths.
6. **Release.** *Recommended:* one PR, 0.75.0, as the batch's output layout changes. No
   pipeline PR: its copies do not use `calibrate_batch()`.

## Order of work

1. A helper for a basin's project path; `calibrate_batch()`, `batch_results()`,
   `review_batch()`, `batch_events()` on it; the move of old projects.
2. The basin's `handoff.yml`, `summary.md` and `index.md`.
3. Tests: the new paths; a resumed batch in the old layout moved and finished, with no step
   repeated; `catchment_status()` and `.app_project()` on a basin folder.
4. The tour, the articles, NEWS, the two plans.

## What does not change

Every basin's calibration: the same steps, seeds, mask, tolerance and decisions, so the same
entries and scores. A harness compares a small synthetic batch's `batch_results()` under 0.74.1
and 0.75.0, as 0.74.0's did for a site.
