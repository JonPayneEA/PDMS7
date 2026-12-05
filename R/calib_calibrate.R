# ============================================================ #
# Tool:         calib_calibrate
# Description:  calibrate_site(): the 4_calibration module. The structure chosen on the record,
#               then the staged search, with the mask and the peak tolerance registered with
#               the data; the project (the calibration log), review.csv and the PDM for PCs file
# Flode Module: standalone; target reach.hydro
# Author:       pdmS7 contributors
# Created:      2026-12-05
# Tier:         1
# Inputs:       Settings from read_site_settings(); 3_checks, which it runs when missing or out
#               of date
# Outputs:      4_calibration: project/, report.html, summary.md, handoff.yml,
#               settings_used.yml, tables/ and the .inp file; a pdm_site_calibration list
# Dependencies: data.table, yaml
# ============================================================ #

#' Calibrate a site
#'
#' The second calibration module, `4_calibration`: the model structure chosen on the record,
#' then a staged search (water balance and slow stores first, then the fast response, a
#' polish that weighs high and low flows fairly, and the largest floods), scored with the
#' calibration mask and the peak tolerance from [scoring_inputs()]. The project in
#' `4_calibration/project` is the calibration log: every step and why, with its own report.
#' `review.csv` lists what the run chose for itself and what wants a person's eye
#' ([review_calibration()]); the model is also written for PDM for PCs.
#'
#' It needs `3_checks`. When that is missing, or out of date because `1_rain` or `2_rating`
#' has been run again since, it runs [check_record()] first. While `stop_after_checks` is true
#' in the settings, as in a new `site.yml`, it stops there: read the checks, then set it to
#' false. A project already in `4_calibration` is reused; to calibrate afresh, delete it or
#' set `output:` to a new folder.
#'
#' @inheritParams check_record
#' @return A `pdm_site_calibration` list, invisibly: `settings`, `project` (its folder),
#'   `result` ([read_projects()]), `model` (the candidate, [candidate_model()]), `config`,
#'   `mask` and `peak_tolerance` (from [scoring_inputs()]), `review`
#'   ([review_calibration()]), `handoff` and `folder`. `NULL`, invisibly, when it stops after
#'   the checks.
#' @seealso [check_record()], [diagnose_site()], [input_uncertainty()], [calibrate_project()]
#' @export
#' @examples
#' \donttest{
#' file <- new_site(file.path(tempdir(), "calibration_example"), practice = TRUE)
#' settings <- read_site_settings(file)
#' settings$stop_after_checks <- FALSE
#' settings$effort <- "quick"
#' calibration <- calibrate_site(settings)
#' calibration$result$validation_score
#' }
calibrate_site <- function(settings) {
  s <- .calib_settings(settings)
  say <- .calib_say
  checked <- .calib_status(s, "3_checks")
  if (checked != "ok") {
    say("3_checks is %s: checking the record first.", checked)
    check_record(s)
  }
  if (s$stop_after_checks) {
    say(paste0("Stopped after the checks (stop_after_checks is true). Read %s; if the record ",
               "looks sound, set stop_after_checks: false in %s, or in R ",
               "settings$stop_after_checks <- FALSE, and run calibrate_site() again."),
        file.path(s$output, "3_checks", "report.html"), basename(s$file))
    return(invisible(NULL))
  }
  restore <- .calib_quiet()
  on.exit(restore())
  dt <- s$step_hours
  area <- s$area_km2
  plan <- .calib_plan(s$effort)
  overrides <- .calib_overrides(s)
  folder <- .calib_folder(s, "4_calibration")
  out <- function(name) .calib_out(folder, name)
  title <- sprintf("%s: calibration", s$name)
  report <- .calib_report(folder, title, s)
  note <- report$note
  d <- .calib_data(s)
  forcing <- d$forcing
  flow <- d$flow

  say("4. Calibrating (effort %s); this is the long part", s$effort)
  note(sprintf("Forecast use: %s. Choices: %s. Rainfall factor: %s (%s).", s$forecast_use,
               s$choices,
               if (is.null(s$rainfall_factor)) "fixed at 1" else
                 sprintf("searched over %.3f to %.3f", s$rainfall_factor[1],
                         s$rainfall_factor[2]),
               s$rainfall_factor_reason), "")
  project <- file.path(folder, "project")
  start <- pdm_presets("standard")
  start$dt <- dt
  start$area_km2 <- area
  stages <- function(config) {
    st <- pdm_stages(config, overrides = overrides, events = TRUE, td_max = 6,
                     event_budget = plan$budget, method = "dds", budget = plan$budget,
                     coarse_dt = if (dt < 1) 1 else NULL)
    polish <- which(vapply(st, function(x) identical(x$name, "polish"), logical(1)))
    st[[polish]]$objective <- "boxcox"
    st
  }
  if (dir.exists(project)) {
    say("   A project from an earlier run is already in %s: reusing it. Delete it, or change",
        project)
    say("   'output' in the settings, for a fresh calibration.")
  }
  # What calibration leaves out, and how it scores the peaks (calibration-mask-design.md): the
  # flows known to be wrong, never the high ones; and, where the forecasts need true flow, the
  # rating's band. Both are registered with the data, so every search in the project scores
  # alike and the calibration log records them; with the choices this run made for itself,
  # recorded for review_calibration().
  scoring <- .calib_scoring(s, d)
  cal_mask <- scoring$mask
  peak_tolerance <- scoring$peak_tolerance
  data.table::fwrite(data.frame(cal_mask$masked), out("calibration_mask.csv"))
  say("   Left out of the scores: %.1f%% of the calibration window%s", 100 * cal_mask$share,
      if (nrow(cal_mask$masked)) {
        paste0(" (", paste(cal_mask$masked$reason, collapse = "; "), ")")
      } else "")
  say("   Peaks: %s", s$peak_tolerance_reason)
  note("## What calibration left out, and how it scored the peaks", "",
       sprintf(paste("Left out of the scores: %.1f%% of the calibration window, flows known",
                     "to be wrong; never a flow for being high (calibration_mask.csv)."),
               100 * cal_mask$share),
       if (nrow(cal_mask$masked)) {
         sprintf("- %s: %d steps (%.1f%%).", cal_mask$masked$reason, cal_mask$masked$steps,
                 100 * cal_mask$masked$share)
       },
       "",
       sprintf("Peaks: %s.%s", s$peak_tolerance_reason,
               if (!is.null(peak_tolerance)) {
                 sprintf(" The band is %s, capped at %.0f%% of the flow.",
                         s$rating_band_source, 100 * s$peak_tolerance_cap)
               } else {
                 ""
               }),
       "")
  # The data registered with the mask, the peak tolerance and the decisions, so every trial,
  # automatic or by hand, scores alike and the log records them.
  registration <- list(mask = cal_mask, peak_tolerance = peak_tolerance,
                       decisions = scoring$decisions, wettest_years = 0,
                       thresholds = s$thresholds, highest_gauged_m3s = s$highest_gauged_m3s,
                       reasoning = paste("calibrate_site(), settings", basename(s$file)))
  if (s$calibration_mode == "manual" && !.calib_has_candidate(project)) {
    return(.calib_manual(s, project, forcing, flow, start, registration, report, title,
                         folder))
  }
  do.call(calibrate_project, c(
    list(project, forcing, flow, area, s$calibration, s$validation,
         structure = start, stages = stages,
         recommend = plan$recommend, overrides = overrides, starts = plan$starts,
         seed = 1L, control = list(maxit = plan$budget), method = "dds",
         catchment = s$name, gauge = as.character(s$gauge %||% ""),
         owner = s$owner, steward = s$steward, report = TRUE),
    registration))
  p <- .calib_project(s)
  result <- p$result
  model <- p$model
  config <- p$config
  # What the run chose for itself, and what wants a person's eye, with the setting to change.
  review <- review_calibration(project)
  data.table::fwrite(review, out("review.csv"))
  to_review <- review[review$level == "review", , drop = FALSE]
  note("## For review", "",
       if (nrow(to_review)) {
         c(sprintf("- **%s**: %s. Change `%s` to override it.", to_review$item,
                   to_review$finding, to_review$setting),
           "",
           paste("Change the setting in", basename(s$file), "and run again into a new output",
                 "folder, with previous_project set to this run's project to set the two",
                 "side by side."))
       } else {
         "Nothing to review: every choice the run made is recorded in review.csv."
       },
       "")
  if (nrow(to_review)) say("   For review: %s", paste(to_review$item, collapse = "; "))
  grade <- function(x) {
    if (!is.finite(x)) "not available" else if (x >= 0.8) "good" else if (x >= 0.6) "fair"
    else "poor"
  }
  note("## 4. Calibration", "",
       sprintf("- Structure chosen: %s recharge, %s soil store, %s groundwater store.",
               config$recharge$type, config$distribution$type, config$groundwater$type),
       sprintf(paste("- Nash-Sutcliffe efficiency (NSE; 1 is perfect, 0 no better than the",
                     "mean flow):")),
       sprintf("  calibration **%.2f**, validation **%.2f** (%s, as a rule of thumb).",
               result$candidate_score, result$validation_score,
               grade(result$validation_score)),
       if (is.finite(result$validation_score) &&
           result$candidate_score - result$validation_score > 0.1) {
         "- Validation is well below calibration: the model may lean on the calibration years."
       },
       "- The full record of the calibration, every step and why, is the report in",
       "  4_calibration/project/report/. The project folder is the calibration log: keep it.",
       "")
  inp <- file.path(folder, paste0(gsub("[^A-Za-z0-9]+", "_", s$name), ".inp"))
  wrote_inp <- tryCatch({
    write_pdm_inp(model, inp, title = paste(s$name, "pdmS7 candidate"), event = s$calibration)
    note(sprintf("The model is also written for PDM for PCs: %s.", basename(inp)), "")
    TRUE
  }, error = function(e) {
    note(paste("No PDM for PCs file:", conditionMessage(e)), "")
    FALSE
  })
  app <- sprintf("calibration_app(\"%s\")", s$home)
  note("## Next", "",
       "1. Read the report in 4_calibration/project/report/.",
       if (s$calibration_mode == "auto") {
         sprintf("2. Look at the largest floods with %s, Events tab.", app)
       } else {
         c(sprintf(paste("2. Refine the candidate by hand with %s: each trial starts from the",
                         "candidate and is logged beside the search. Propose the better one as"),
                   app),
           paste("   the candidate, then run calibrate_site() again to validate it and update",
                 "this module."))
       },
       "3. diagnose_site() draws the diagnostics; input_uncertainty() tests the inputs.",
       "4. Sign-off is the steward's decision: sign_off_project() once the report is read.")

  headline <- sprintf("%s/%s/%s; NSE calibration %.2f, validation %.2f",
                      config$recharge$type, config$distribution$type, config$groundwater$type,
                      result$candidate_score, result$validation_score)
  handoff <- .calib_finish(
    s, "4_calibration", "calibrate_site", headline,
    list(project = "project",
         calibration_mode = s$calibration_mode,
         candidate = result$candidate,
         structure = list(recharge = config$recharge$type,
                          distribution = config$distribution$type,
                          groundwater = config$groundwater$type),
         nse = list(calibration = result$candidate_score,
                    validation = result$validation_score),
         effort = s$effort,
         masked_share = cal_mask$share,
         peak_tolerance = s$peak_tolerance_reason,
         for_review = as.list(to_review$item),
         inp = if (wrote_inp) basename(inp)),
    report, title, read = "3_checks")
  say("Written to %s. Read report.html (or summary.md).", normalizePath(folder))
  invisible(structure(list(settings = s, project = project, result = result, model = model,
                           config = config, mask = cal_mask, peak_tolerance = peak_tolerance,
                           review = review, handoff = handoff, folder = folder),
                      class = "pdm_site_calibration"))
}

# Whether a calibration project exists in the folder and has a candidate.
.calib_has_candidate <- function(project) {
  file.exists(file.path(project, .marker)) &&
    !is.na(read_projects(project)$candidate)
}

# calibration_mode: manual, before a candidate exists. The project started, the data registered
# as the search would register them and the starting structure selected, then 4_calibration
# written to say so: ready for calibration_app(). A project already started is left as it is.
.calib_manual <- function(s, project, forcing, flow, start, registration, report, title,
                          folder) {
  say <- .calib_say
  note <- report$note
  if (!file.exists(file.path(project, .marker))) {
    start_calibration_project(project, s$name, as.character(s$gauge %||% ""),
                              "PDM calibration", s$area_km2, s$owner, s$steward)
    do.call(register_data, c(list(project, forcing, flow, calibration = s$calibration,
                                  validation = s$validation),
                             registration))
    select_structure(project, start, paste("The standard preset at the data's step, to start",
                                           "calibration by hand (calibration_mode: manual)."))
  }
  entries <- .read_entries(.project_path(project))
  trials <- sum(vapply(entries, function(e) e$type %in% c("trial", "auto_calibration"),
                       logical(1)))
  app <- sprintf("calibration_app(\"%s\")", s$home)
  say("   calibration_mode is manual: the data are registered in %s, with no search.", project)
  say("   Calibrate by hand with %s; propose a candidate there, then run calibrate_site() again.",
      app)
  note("## 4. Calibration by hand", "",
       paste("calibration_mode is manual: the data are registered in the project, with the mask",
             "and the peak tolerance above, and the standard structure selected to start from.",
             "Nothing has been searched."),
       sprintf("- Trials logged so far: %d. No candidate has been proposed yet.", trials), "",
       "## Next", "",
       sprintf(paste("1. Open %s. Each trial is logged with its reasoning in",
                     "4_calibration/project, the one log for this site."), app),
       "2. Propose the best run as the candidate (History tab).",
       "3. Run calibrate_site() again: it validates the candidate, builds the report and",
       "   brings this module up to date, so diagnose_site() and input_uncertainty() can run.")
  handoff <- .calib_finish(
    s, "4_calibration", "calibrate_site",
    sprintf("registered for calibration by hand; %d trials, no candidate yet", trials),
    list(project = "project", calibration_mode = "manual", candidate = NULL,
         trials = trials, masked_share = registration$mask$share,
         peak_tolerance = s$peak_tolerance_reason),
    report, title, read = "3_checks")
  invisible(structure(list(settings = s, project = project, result = NULL, model = NULL,
                           config = NULL, mask = registration$mask,
                           peak_tolerance = registration$peak_tolerance, review = NULL,
                           handoff = handoff, folder = folder),
                      class = "pdm_site_calibration"))
}

#' @export
print.pdm_site_calibration <- function(x, ...) {
  cat("Calibration of ", x$settings$name, ", in ", x$folder, "\n", sep = "")
  cat("  ", x$handoff$module$headline, "\n", sep = "")
  if (length(x$handoff$for_review)) {
    cat("  For review: ", paste(unlist(x$handoff$for_review), collapse = "; "), "\n", sep = "")
  }
  invisible(x)
}
