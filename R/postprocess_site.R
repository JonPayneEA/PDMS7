# ============================================================ #
# Tool:         postprocess_site
# Description:  postprocess_site(): the 7_postprocessing module. AR error correction on the
#               model in 4_calibration: three AR sets and an ARMA set checked and scored at
#               fixed lead times, a recommendation for sign-off, the diagnostics, and two
#               proofs of concept recorded as not operational
# Flode Module: standalone; target reach.hydro
# Author:       pdmS7 contributors
# Created:      2026-12-06
# Modified:     2026-12-06 - 0.77.0: the ARMA set, its FEWS parameters block, and the
#               diagnostics in postproc_diagnostics.R
# Tier:         1
# Inputs:       Settings from read_site_settings() and read_postproc_settings(); 3_checks'
#               floods and 4_calibration's candidate
# Outputs:      7_postprocessing: report.html, summary.md, handoff.yml, settings_used.yml,
#               tables/ and plots/; a pdm_postprocessing list
# Dependencies: data.table, yaml, reach.postproc 0.13.0 or later (suggested)
# ============================================================ #

#' Error correction for a site's model
#'
#' The last module, `7_postprocessing`, on the model in `4_calibration`. It tries AR error
#' correction as IMFS updates a forecast: the error between the observed and the simulated flow,
#' carried forward by an autoregressive set of coefficients. The methods are reach.postproc's.
#'
#' Four candidate sets are built: the EA 2024 default; the default family, its principal
#' decay the model's time to peak ([pdm_response_time()]) at the median flood peak, checked
#' against the FEH's when `postproc.yml` gives the descriptors; a set fitted to the errors in
#' the calibration floods `3_checks` kept; and an ARMA set fitted to the same floods. Each is
#' checked with `reach.postproc::assess()`, the ARMA set on its AR part and for an invertible MA
#' part, and scored at each lead time over the validation window and its floods. The steps the
#' calibration left out (the mask) are left out of the errors.
#'
#' The recommendation: of the sets that pass the checks, the one with the lowest mean absolute
#' error over the validation floods at the key lead time; a simpler set within 2% of it wins,
#' an AR set over the ARMA set; none when none beats no updating. It is a recommendation for
#' sign-off, never adopted. The hand-off writes it as FEWS' `parameters` block.
#'
#' The diagnostics: what each root contributes at each lead time; how often the update meets
#' the lower limit; the sets against the published default family; the error's structure, and
#' what the update leaves of it; each flood's timing error against the gain from updating; the
#' sets on Box-Cox flows and with the mean error subtracted; the fitted set year by year;
#' warnings with updating; the band the innovations give and how often it covers the flow; the
#' updates with the rain 10% out; and the correction each calibration run needs.
#'
#' Two proofs of concept, which IMFS cannot run today: event-triggered AR, switched by the
#' rain, and sets fitted to rising limbs, recessions and seasons apart. Each is headed "Proof
#' of concept: not for operational use" in the report, written to `poc_*.csv` and recorded
#' under `proof_of_concept` with `operational: false` in the hand-off. Neither is ever
#' recommended.
#'
#' IMFS runs its models at 15 minutes, and the EA 2024 default and `assess()`'s criteria are
#' set for that step. A model at another step, such as an hourly trial, still runs: the
#' criteria are converted from hours (a root may decay for 60 hours at most, and one must
#' decay for 2 hours at least), the EA 2024 default is shown for reference only, and the
#' hand-off warns that the sets must be worked out again at 15 minutes before they go live.
#'
#' It needs reach.postproc, and stops, naming the line that installs it, without it. It stops,
#' naming the function to run, when `3_checks` or `4_calibration` has not been run.
#'
#' @inheritParams check_record
#' @param postproc The error correction's settings: `postproc.yml`, or settings read with
#'   [read_postproc_settings()]. By default the `postproc.yml` beside `site.yml`, or the
#'   defaults when there is none.
#' @return A `pdm_postprocessing` list, invisibly: `settings`, `postproc`, `sets` (one row a
#'   set: its coefficients, its checks and its scores at the key lead time), `scores` (every
#'   lead time), `recommendation`, `handoff` and `folder`.
#' @seealso [calibrate_site()], [read_postproc_settings()], [ar_from_response_time()]
#' @export
#' @examples
#' \donttest{
#' if (requireNamespace("reach.postproc", quietly = TRUE)) {
#'   file <- new_site(file.path(tempdir(), "postprocessing_example"), practice = TRUE)
#'   settings <- read_site_settings(file)
#'   settings$stop_after_checks <- FALSE
#'   settings$effort <- "quick"
#'   calibrate_site(settings)
#'   corrected <- postprocess_site(settings)
#'   corrected$sets
#' }
#' }
postprocess_site <- function(settings, postproc = NULL) {
  .check(requireNamespace("reach.postproc", quietly = TRUE), paste(
    "postprocess_site() needs reach.postproc:",
    "remotes::install_github(\"JonPayneEA/reach.postproc\")"))
  s <- .calib_settings(settings)
  .calib_need(s, "3_checks", "check_record()")
  .calib_need(s, "4_calibration", "calibrate_site()")
  pp <- if (!is.null(postproc)) {
    read_postproc_settings(postproc)
  } else if (file.exists(file.path(s$home, "postproc.yml"))) {
    read_postproc_settings(file.path(s$home, "postproc.yml"))
  } else {
    .check_postproc_settings(list(), NULL)
  }
  rp <- asNamespace("reach.postproc")
  restore <- .calib_quiet()
  on.exit(restore())
  say <- .calib_say
  dt <- s$step_hours
  step_min <- dt * 60
  normal <- abs(step_min - 15) < 1e-9
  crit <- .pp_criteria(step_min)
  folder <- .calib_folder(s, "7_postprocessing")
  out <- function(name) .calib_out(folder, name)
  title <- sprintf("%s: error correction", s$name)
  report <- .calib_report(folder, title, s)
  note <- report$note

  # ---- The errors and the floods -----------------------------------------------------------

  say("7. Error correction")
  d <- .calib_data(s)
  forcing <- d$forcing
  time <- forcing$time
  flow <- d$flow
  project <- .calib_project(s)
  model <- project$model
  keep <- .calib_scoring(s, d)$mask$keep
  simulated <- run_pdm(model, forcing[c("rain", "pet")], initial_state(model, 0.5))$output$q_m3s
  observed <- ifelse(keep, flow, NA_real_)
  errors <- observed - simulated
  within <- function(w) time >= as.POSIXct(w[1], tz = "UTC") & time <= as.POSIXct(w[2], tz = "UTC")
  in_cal <- within(s$calibration)
  in_val <- within(s$validation)

  floods <- .pp_floods(file.path(s$output, "3_checks", "tables", "events.csv"), time, flow)
  floods$window <- ifelse(in_cal[floods$start] & in_cal[floods$end], "calibration",
                          ifelse(in_val[floods$start] & in_val[floods$end], "validation", ""))
  floods$complete <- vapply(seq_len(nrow(floods)), function(i) {
    all(is.finite(errors[floods$start[i]:floods$end[i]]))
  }, logical(1))
  cal_floods <- floods[floods$window == "calibration", ]
  val_floods <- floods[floods$window == "validation", ]
  fit_floods <- cal_floods[cal_floods$complete, ]
  flood_rows <- function(f) unlist(Map(seq.int, f$start, f$end))
  val_rows <- which(in_val)
  val_flood_rows <- flood_rows(val_floods)
  data.table::fwrite(floods, out("floods_used.csv"))

  step_note <- if (normal) {
    "The model runs at 15 minutes, as IMFS does, so the sets and the checks apply as they are."
  } else {
    sprintf(paste("The model runs at %g minutes, not 15 as IMFS does. The checks are converted",
                  "from hours; the EA 2024 default, set for 15 minutes, is shown for reference",
                  "only; and every set here is for testing only: work the sets out again at",
                  "15 minutes before they go live."), step_min)
  }
  note("## 7. Error correction", "",
       paste("IMFS corrects a forecast with the error between the observed and the simulated",
             "flow, carried forward by an autoregressive (AR) set of coefficients, or by an",
             "ARMA set, which also carries the last innovations. This module builds the",
             "candidate sets, checks each, scores each at fixed lead times over the validation",
             "window, and recommends one for sign-off. It never adopts one."),
       "", step_note, "",
       sprintf(paste("- Floods: %d kept by 3_checks, %d in the calibration window (%d complete,",
                     "used to fit) and %d in the validation window (used to score)."),
               nrow(floods), nrow(cal_floods), nrow(fit_floods), nrow(val_floods)),
       sprintf(paste("- The steps the calibration left out are left out of the errors: %.1f%%",
                     "of the record."), 100 * mean(!keep)), "")

  # ---- The candidate sets ------------------------------------------------------------------

  say("   The candidate sets")
  peak_ref <- if (nrow(floods)) {
    stats::median(floods$peak_flow)
  } else {
    stats::median(flow, na.rm = TRUE)
  }
  feh_tp <- if (!is.null(pp$propwet)) {
    rp$feh_time_to_peak(pp$propwet, pp$dplbar, pp$dpsbar, pp$urbext %||% 0)
  }
  response <- pdm_response_time(model, flow = peak_ref, feh_time_to_peak_h = feh_tp)
  time_to_peak <- response$time_to_peak_h
  dropped <- list()
  flood_segments <- function() {
    .check(nrow(fit_floods) > 0, "no complete flood in the calibration window to fit to")
    lapply(seq_len(nrow(fit_floods)), function(i) errors[fit_floods$start[i]:fit_floods$end[i]])
  }
  build <- function(name) {
    tryCatch(switch(
      name,
      default = rp$default_ar_parameters(),
      family = rp$default_family_ar_parameters(
        time_to_peak, units = "hours", time_step_minutes = step_min,
        label = sprintf("Default family, %.1f h decay", time_to_peak)),
      fitted = {
        segments <- flood_segments()
        rp$fit_ar_from_events(segments, order = as.integer(pp$order), weighting = "variance",
                              label = sprintf("Fitted to %d floods", length(segments)))
      },
      arma = {
        .check(utils::packageVersion("reach.postproc") >= "0.13.0",
               "it needs reach.postproc 0.13.0 or later")
        segments <- flood_segments()
        # fit_arma_from_events() warns when its MA part is not invertible; the checks below
        # say so in the report instead.
        suppressWarnings(rp$fit_arma_from_events(
          segments, ar_order = as.integer(pp$order), ma_order = as.integer(pp$ma_order),
          weighting = "variance",
          label = sprintf("ARMA(%d,%d) fitted to %d floods", as.integer(pp$order),
                          as.integer(pp$ma_order), length(segments))))
      }), error = function(e) {
        dropped[[name]] <<- sub("\\.$", "", conditionMessage(e))
        NULL
      })
  }
  built <- Filter(Negate(is.null), stats::setNames(lapply(pp$candidates, build), pp$candidates))
  .check(length(built) > 0, paste("No candidate set could be built:",
                                  paste(names(dropped), unlist(dropped), collapse = "; ")))
  # An ARMA set is held as its AR part, which the roots, the checks and the plots take, and its
  # MA coefficients beside it; an AR set's MA part is empty.
  is_arma <- vapply(built, function(x) !is.null(rp$ARMAParameterSet) &&
                      S7::S7_inherits(x, rp$ARMAParameterSet), TRUE)
  sets <- Map(function(x, arma) {
    if (arma) rp$ar_parameters(x@ar@coefficients, label = x@label) else x
  }, built, is_arma)
  ma <- Map(function(x, arma) if (arma) unname(x@ma) else numeric(), built, is_arma)
  innovations <- Map(function(x, arma) if (arma) rp$arma_innovations(errors, x), built, is_arma)
  correct <- function(n, lead, e = errors, r = innovations[[n]]) {
    .pp_fixed_lead_arma(e, r, sets[[n]]@coefficients, ma[[n]], lead)
  }
  assess_set <- function(x) {
    rp$assess(x, time_step_minutes = step_min, maximum_decay_time = crit$maximum_decay_time,
              minimum_useful_decay_time = crit$minimum_useful_decay_time)
  }
  checks <- lapply(sets, assess_set)
  # An ARMA set must also be invertible, or its innovations cannot be recovered from the errors.
  invertible <- vapply(ma, function(b) rp$ma_invertibility(b)$invertible, TRUE)
  passed <- vapply(checks, function(a) a@passed, TRUE) & invertible
  check_text <- vapply(names(sets), function(n) {
    a <- checks[[n]]
    if (invertible[[n]]) return(a@summary)
    paste0(if (a@passed) "Fail: " else paste0(a@summary, "; "), "the MA part is not invertible")
  }, "")
  root_tables <- lapply(sets, function(x) rp$roots(x, time_step_minutes = step_min)@table)

  # ---- The scores ---------------------------------------------------------------------------

  say("   Scored at %s hours ahead", paste(pp$lead_times_h, collapse = ", "))
  leads <- .pp_lead_steps(pp$lead_times_h, dt)
  key_steps <- leads[match(pp$key_lead_h, pp$lead_times_h)]
  .check(!is.na(key_steps), sprintf(paste("key_lead_h, %g hours, is not a whole number of the",
                                          "model's %g-minute steps"), pp$key_lead_h, step_min))
  corrections <- lapply(stats::setNames(names(sets), names(sets)), function(n) {
    lapply(stats::setNames(leads, leads), function(L) correct(n, L))
  })
  scores <- do.call(rbind, lapply(names(sets), function(n) {
    do.call(rbind, lapply(seq_along(leads), function(j) {
      corr <- corrections[[n]][[j]]
      rbind(data.frame(set = n, part = "validation window", lead_h = leads[j] * dt,
                       t(.pp_mae(observed, simulated, corr, val_rows))),
            data.frame(set = n, part = "validation floods", lead_h = leads[j] * dt,
                       t(.pp_mae(observed, simulated, corr, val_flood_rows))))
    }))
  }))
  data.table::fwrite(scores, out("lead_time_scores.csv"))
  at_key <- scores[scores$part == "validation floods" & abs(scores$lead_h - pp$key_lead_h) < 1e-9, ]
  set_table <- data.frame(
    set = names(sets),
    label = vapply(sets, function(x) x@label, ""),
    a_1 = vapply(sets, function(x) unname(x@coefficients[1]), 0),
    a_2 = vapply(sets, function(x) unname(c(x@coefficients, 0)[2]), 0),
    a_3 = vapply(sets, function(x) unname(c(x@coefficients, 0, 0)[3]), 0),
    b_1 = vapply(ma, function(b) c(b, 0)[1], 0),
    b_2 = vapply(ma, function(b) c(b, 0, 0)[2], 0),
    passed = unname(passed),
    checks = unname(check_text),
    eligible = normal | names(sets) != "default",
    mae_none = at_key$mae_none[match(names(sets), at_key$set)],
    mae_updated = at_key$mae_updated[match(names(sets), at_key$set)],
    row.names = NULL)
  recommendation <- if (nrow(val_floods)) {
    .pp_recommend(set_table)
  } else {
    list(set = NA_character_, reason = "No flood in the validation window to judge the sets on.")
  }
  data.table::fwrite(set_table, out("candidate_sets.csv"))
  roots_out <- do.call(rbind, lapply(names(sets), function(n) {
    r <- as.data.frame(root_tables[[n]])
    keep_cols <- vapply(r, function(v) is.atomic(v) && !is.complex(v), TRUE)
    cbind(set = n, r[keep_cols])
  }))
  data.table::fwrite(roots_out, out("roots.csv"))

  colours <- c(none = "#0072B2", default = "#E69F00", family = "#009E73", fitted = "#CC79A7",
               arma = "#D55E00")
  .calib_png(out("roots.png"), function() {
    .pp_draw_roots(sets, checks, root_tables, colours, step_min, set_table)
  }, width = 600 * length(sets), height = 720)
  .calib_png(out("lead_times.png"), function() {
    .pp_draw_leads(scores, set_table, colours, pp$key_lead_h, recommendation$set)
  }, width = 1800, height = 800)
  # The set the plots of single floods, the timing diagnostic and the proofs of concept use:
  # the recommended set, else the best that passes, else the best of all.
  shown <- .pp_judged(set_table, recommendation$set)
  if (nrow(val_floods) && !is.na(shown)) {
    .calib_png(out("floods_updated.png"), function() {
      .pp_draw_floods(val_floods, sets, shown, time, observed, simulated, errors, colours, dt,
                      origin_h = 2 * pp$key_lead_h, horizon_h = max(pp$lead_times_h),
                      ma = ma[[shown]], innovations = innovations[[shown]])
    }, width = 1800, height = 720)
  }

  listed <- function(x) if (length(x)) paste(x, collapse = "; ") else "none"
  set_lines <- sprintf("- %s: %s; at %g hours over the validation floods, %s m3/s against %s.",
                       set_table$label, ifelse(set_table$passed, "passes the checks",
                                               tolower(set_table$checks)),
                       pp$key_lead_h, .pp_num(set_table$mae_updated),
                       .pp_num(set_table$mae_none))
  note("### The candidate sets", "",
       sprintf(paste("The model's time to peak at the median flood peak (%.1f m3/s) is %.1f",
                     "hours%s."), peak_ref, time_to_peak,
               if (!is.null(response$feh)) {
                 sprintf("; the FEH's, from the descriptors, %.1f hours (ratio %.2f%s)",
                         feh_tp, response$feh$ratio, if (isTRUE(response$feh$flag)) {
                           ", outside 0.5 to 2: look at the model's fast stores or the descriptors"
                         } else "")
               } else ""), "",
       set_lines,
       if (length(dropped)) {
         sprintf("- Left out: %s.", listed(sprintf("%s (%s)", names(dropped), unlist(dropped))))
       },
       if (!normal) "- The EA 2024 default is set for 15 minutes: shown for reference only.",
       "", "See candidate_sets.csv, roots.csv and lead_time_scores.csv.", "")
  report$plot("roots.png", "The roots of each set")
  report$plot("lead_times.png", "The error against lead time, with and without updating")
  rec_label <- if (is.na(recommendation$set)) "none" else {
    set_table$label[set_table$set == recommendation$set]
  }
  note("### The recommendation", "",
       paste("Of the sets that pass the checks, the one with the lowest mean absolute error over",
             "the validation floods at the key lead time; a simpler set within 2% of it wins",
             "(the EA default over the family, the family over the fitted, an AR set over the",
             "ARMA set); none when none beats no updating."), "",
       sprintf("- Recommended: %s. %s", rec_label, recommendation$reason),
       "- For sign-off: nothing is adopted until it is signed off.",
       if (!normal) {
         "- For testing only: work the sets out again at 15 minutes before they go live."
       },
       "")
  report$plot("floods_updated.png", "The largest validation floods, updated from one origin")

  # ---- The diagnostics -----------------------------------------------------------------------

  say("   The diagnostics")
  steps_max <- max(leads)
  contributions <- do.call(rbind, lapply(names(sets), function(n) {
    x <- sets[[n]]
    parts <- as.data.frame(rp$decompose_ar(x, initial_errors = rep(1, x@order),
                                           steps = steps_max, time_step_minutes = step_min))
    data.frame(set = n, root = parts$root_number, lead_h = parts$step * dt,
               contribution = parts$contribution_real)
  }))
  data.table::fwrite(contributions, out("root_contributions.csv"))
  impulse <- do.call(rbind, lapply(names(sets), function(n) {
    r <- as.data.frame(rp$response_components(sets[[n]], steps = steps_max))
    r <- r[r$component == "AR", ]
    data.frame(set = n, lead_h = r$step * dt, response = r$response)
  }))
  data.table::fwrite(impulse, out("impulse_response.csv"))
  .calib_png(out("root_contributions.png"), function() {
    .pp_draw_contributions(contributions, set_table, colours)
  }, width = 600 * length(sets), height = 720)

  limited <- NULL
  if (!is.null(pp$lower_limit)) {
    limited <- do.call(rbind, lapply(names(sets), function(n) {
      do.call(rbind, lapply(seq_along(leads), function(j) {
        corr <- corrections[[n]][[j]]
        rows <- val_rows[is.finite(corr[val_rows]) & is.finite(simulated[val_rows])]
        applied <- rp$apply_ar_update(simulated[rows], corr[rows], lower_limit = pp$lower_limit)
        hit <- rows[applied$was_limited]
        floods_hit <- sum(vapply(seq_len(nrow(val_floods)), function(i) {
          any(hit >= val_floods$start[i] & hit <= val_floods$end[i])
        }, logical(1)))
        data.frame(set = n, lead_h = leads[j] * dt, steps = length(rows),
                   steps_limited = length(hit), floods_limited = floods_hit)
      }))
    }))
    data.table::fwrite(limited, out("lower_limit.csv"))
  }

  # The published family is a catalogue of 15-minute sets; at another step only the decays
  # compare, as its coefficients are for 15 minutes.
  standard <- as.data.frame(rp$standard_family_ar_table(time_step_minutes = 15))
  principal <- vapply(root_tables, function(r) {
    v <- r$effective_decay_time_steps[!r$is_growing & is.finite(r$effective_decay_time_steps)]
    if (length(v)) max(v) * dt else NA_real_
  }, 0)
  nearest <- vapply(principal, function(h) {
    finite <- is.finite(standard$principal_decay_hours)
    if (!is.finite(h)) return(NA_character_)
    standard$parameter_set[finite][which.min(abs(log(standard$principal_decay_hours[finite] / h)))]
  }, "")
  family_table <- rbind(
    data.frame(source = "published", parameter_set = standard$parameter_set,
               principal_decay_h = standard$principal_decay_hours, a_1 = standard$a_1,
               a_2 = standard$a_2, a_3 = standard$a_3, nearest_published = NA_character_),
    data.frame(source = "this site", parameter_set = set_table$label,
               principal_decay_h = unname(principal), a_1 = set_table$a_1, a_2 = set_table$a_2,
               a_3 = set_table$a_3, nearest_published = unname(nearest)))
  data.table::fwrite(family_table, out("standard_family.csv"))

  limbs <- .pp_limbs(floods$start, floods$peak, floods$end)
  only <- function(rows) replace(rep(NA_real_, length(errors)), rows, errors[rows])
  parts <- list("whole record" = errors, "floods" = only(flood_rows(floods)),
                "rising limbs" = only(limbs$rising), "recessions" = only(limbs$recession))
  structure_table <- do.call(rbind, lapply(names(parts), function(n) {
    x <- parts[[n]]
    if (sum(is.finite(x)) <= steps_max + 1) return(NULL)
    a <- stats::acf(x, lag.max = steps_max, plot = FALSE, na.action = stats::na.pass)$acf[-1]
    p <- stats::pacf(x, lag.max = steps_max, plot = FALSE, na.action = stats::na.pass)$acf
    data.frame(part = n, lag_h = seq_len(steps_max) * dt, acf = a, pacf = as.numeric(p))
  }))
  data.table::fwrite(structure_table, out("error_structure.csv"))
  .calib_png(out("error_acf.png"), function() .pp_draw_structure(structure_table, dt),
             width = 1800, height = 760)

  # What the update leaves: the error one step ahead after updating, over the validation
  # window. A set that captures the error's structure leaves steps that are unrelated.
  leftover <- do.call(rbind, lapply(names(sets), function(n) {
    one <- correct(n, 1L)
    left <- rep(NA_real_, length(errors))
    left[val_rows] <- errors[val_rows] - one[val_rows]
    if (sum(is.finite(left)) <= steps_max + 1) return(NULL)
    lb <- .pp_ljung_box(left, steps_max, fitdf = sets[[n]]@order + length(ma[[n]]))
    data.frame(set = n, lags = steps_max, statistic = lb[["statistic"]], df = lb[["df"]],
               p_value = lb[["p_value"]], steps = lb[["steps"]],
               acf_first_lag = stats::acf(left, lag.max = 1, plot = FALSE,
                                          na.action = stats::na.pass)$acf[2])
  }))
  data.table::fwrite(leftover, out("update_leftover.csv"))

  judged <- shown
  timing <- NULL
  if (nrow(val_floods) && !is.na(judged)) {
    corr <- corrections[[judged]][[match(key_steps, leads)]]
    timing <- data.frame(
      flood = format(time[val_floods$peak], "%d %b %Y %H:%M"),
      observed_peak = val_floods$peak_flow,
      timing_error_h = vapply(seq_len(nrow(val_floods)), function(i) {
        r <- val_floods$start[i]:val_floods$end[i]
        r <- r[is.finite(observed[r])]
        if (!length(r)) NA_real_ else (r[which.max(simulated[r])] - r[which.max(observed[r])]) * dt
      }, 0),
      t(vapply(seq_len(nrow(val_floods)), function(i) {
        .pp_mae(observed, simulated, corr, val_floods$start[i]:val_floods$end[i])
      }, numeric(3))))
    timing$gain_pct <- 100 * (1 - timing$mae_updated / timing$mae_none)
    data.table::fwrite(timing, out("flood_timing_and_gain.csv"))
    .calib_png(out("timing_vs_gain.png"), function() {
      .pp_draw_timing(timing, set_table$label[set_table$set == judged], pp$key_lead_h)
    })
  }

  # The diagnostics added in 0.77.0 (postproc_diagnostics.R).
  say("   Box-Cox, the mean, year by year, warnings, the band, rain errors, the runs")
  transformed <- .pp_transformed(rp, pp, sets, ma, set_table, observed, simulated, errors, in_cal,
                                 fit_floods, val_flood_rows, key_steps, out)
  yearly <- .pp_yearly(rp, pp, floods, errors, time, dt, step_min, crit, out)
  thresholds <- .pp_thresholds(pp, s, flow, time, dt)
  warnings_table <- .pp_warnings(thresholds, set_table, corrections, flow, simulated, val_rows,
                                 leads, dt, out)
  band <- .pp_band(set_table, sets, ma, correct, corrections, errors, in_cal, val_rows,
                   val_flood_rows, leads, dt, out)
  rain_table <- .pp_rain_errors(rp, model, forcing, observed, sets, ma, val_flood_rows,
                                key_steps, out)
  runs_table <- if (!is.na(judged)) {
    .pp_runs_need(rp, project$project, observed, forcing, unname(sets[[judged]]@coefficients),
                  ma[[judged]], val_flood_rows, key_steps, out)
  }
  judged_label <- if (!is.na(judged)) set_table$label[set_table$set == judged] else "none"
  band_key <- band[abs(band$lead_h - pp$key_lead_h) < 1e-9, ]
  rain_key <- if (!is.na(judged)) rain_table[rain_table$set == judged, ]
  more_lines <- c(
    transformed$lines,
    if (!is.null(yearly)) yearly$lines,
    if (!is.na(judged)) {
      .pp_warning_lines(warnings_table, thresholds, judged, judged_label, pp$key_lead_h)
    },
    sprintf(paste("- The band the innovations give, %g%%, at %g hours (innovation_band.csv):",
                  "%s. Coverage near the level means the band is honest; well below, that the",
                  "errors in floods are larger than the record's."), 100 * band_key$level[1],
            pp$key_lead_h,
            paste(sprintf("%s covers %s of the validation steps and %s of the flood steps",
                          set_table$label[match(band_key$set, set_table$set)],
                          sprintf("%.0f%%", 100 * band_key$coverage),
                          sprintf("%.0f%%", 100 * band_key$flood_coverage)), collapse = "; ")),
    if (!is.null(rain_key)) {
      sprintf(paste("- With the rain 10%% out, as input_uncertainty() runs it, %s at %g hours",
                    "over the validation floods (rain_error_updates.csv): %s."), judged_label,
              pp$key_lead_h,
              paste(sprintf("rain %s, %s against %s", rain_key$rain, .pp_num(rain_key$mae_updated),
                            .pp_num(rain_key$mae_none)), collapse = "; "))
    },
    if (!is.null(runs_table)) {
      sprintf(paste("- The correction each calibration run needs, %s at %g hours over the",
                    "validation floods (calibration_runs_correction.csv): %s; the candidate's",
                    "%s m3/s. A run that needs less correction leaves less for the update to",
                    "make up."),
              judged_label, pp$key_lead_h,
              if (nrow(runs_table) == 1) {
                sprintf("one run, a mean absolute correction of %.3g m3/s",
                        runs_table$mean_abs_correction)
              } else {
                sprintf("%d runs, the mean absolute correction from %.3g to %.3g m3/s",
                        nrow(runs_table), min(runs_table$mean_abs_correction, na.rm = TRUE),
                        max(runs_table$mean_abs_correction, na.rm = TRUE))
              },
              .pp_num(runs_table$mean_abs_correction[runs_table$candidate][1]))
    })

  note("### Diagnostics", "",
       "Evidence about the error and the sets; none is a set to deploy.", "",
       if (!is.na(judged) && !identical(judged, recommendation$set)) {
         sprintf(paste("No set is recommended, so the single floods, the timing and the proofs",
                       "of concept use %s, the best %s."),
                 set_table$label[set_table$set == judged],
                 if (set_table$passed[set_table$set == judged]) "that passes the checks" else {
                   "of the sets, though it fails the checks"
                 })
       },
       "- What each root contributes: root_contributions.csv and impulse_response.csv.",
       if (!is.null(limited)) {
         key_lim <- limited[abs(limited$lead_h - pp$key_lead_h) < 1e-9, ]
         sprintf(paste("- The lower limit (%g m3/s) holds the update back at %g hours on %s",
                       "steps (lower_limit.csv)."), pp$lower_limit, pp$key_lead_h,
                 listed(sprintf("%s %d of %d", key_lim$set, key_lim$steps_limited,
                                key_lim$steps)))
       },
       sprintf("- Against the published default family, by principal decay: %s%s",
               listed(sprintf("%s nearest %s", set_table$label, nearest)),
               if (normal) " (standard_family.csv)." else {
                 paste(" (standard_family.csv). The published coefficients are for 15",
                       "minutes, so at this step only the decays compare.")
               }),
       "- The error's structure: error_structure.csv.",
       if (!is.null(leftover)) {
         sprintf(paste("- What the update leaves one step ahead, Ljung-Box over %d lags: %s",
                       "(update_leftover.csv). A small p-value means structure is left that",
                       "the set does not carry forward."), steps_max,
                 listed(sprintf("%s p %s", leftover$set, .pp_p(leftover$p_value))))
       },
       if (!is.null(timing)) {
         sprintf(paste("- Each validation flood's peak timing against the gain from updating at",
                       "%g hours (flood_timing_and_gain.csv): the gain is %s where the model's",
                       "peak is within an hour of the observed, %s where it is further out."),
                 pp$key_lead_h, .pp_pct(timing$gain_pct[abs(timing$timing_error_h) <= 1]),
                 .pp_pct(timing$gain_pct[abs(timing$timing_error_h) > 1]))
       },
       if ("arma" %in% names(sets)) {
         paste("- The ARMA set's roots and root contributions are its AR part's; its MA part",
               if (length(ma$arma) == 1) {
                 "adds the last innovation, which drops out after one step."
               } else {
                 sprintf("adds the last %d innovations, which drop out after %d steps.",
                         length(ma$arma), length(ma$arma))
               })
       },
       more_lines, "")
  report$plot("root_contributions.png", "What each root contributes")
  report$plot("error_acf.png", "The error's structure")
  report$plot("timing_vs_gain.png", "Each flood's peak timing against the gain from updating")

  # ---- Proofs of concept ---------------------------------------------------------------------

  poc <- list()
  # The proofs of concept forecast with AR sets, so they compare against one: the judged set,
  # or, when that is the ARMA set, the best AR set.
  comparison <- if (identical(judged, "arma")) {
    .pp_judged(set_table[set_table$set != "arma", ], NA_character_)
  } else judged
  if (isTRUE(pp$et_ar) && nrow(val_floods) && !is.na(comparison)) {
    say("   Proof of concept: event-triggered AR")
    poc$et_ar <- .pp_et_ar(rp, pp, val_floods, sets[[comparison]], comparison, forcing$rain,
                           observed, simulated, errors, time, dt, step_min, time_to_peak,
                           leads, out)
    if (!is.null(poc$et_ar$summary)) {
      .calib_png(out("poc_et_ar.png"), function() {
        .pp_draw_et_ar(poc$et_ar$summary, set_table$label[set_table$set == comparison],
                       colours[[comparison]])
      })
    }
  }
  if (isTRUE(pp$regime_sets) && nrow(val_floods)) {
    say("   Proof of concept: sets by regime and season")
    ar_sets <- sets[names(sets) != "arma"]
    if (!length(ar_sets)) ar_sets <- sets
    poc$regime_sets <- .pp_regimes(rp, pp, floods, errors, observed, simulated, time, dt,
                                   step_min, crit, key_steps, ar_sets, out)
  }
  if (length(poc)) {
    note("### Proof of concept: not for operational use", "",
         paste("Methods IMFS cannot run today, shown so their value can be judged. Nothing here",
               "is recommended, and the hand-off records each as not operational."), "",
         if (!is.null(poc$et_ar)) poc$et_ar$lines,
         if (!is.null(poc$regime_sets)) poc$regime_sets$lines, "")
    report$plot("poc_et_ar.png", "Proof of concept: event-triggered AR")
  }

  # ---- The hand-off --------------------------------------------------------------------------

  rec <- recommendation$set
  headline <- if (is.na(rec)) {
    sprintf("no set recommended: %s", sub("\\.$", "", tolower(recommendation$reason)))
  } else {
    row <- set_table[set_table$set == rec, ]
    sprintf("recommended %s: %.3g m3/s at %g h over the validation floods, against %.3g",
            row$label, row$mae_updated, pp$key_lead_h, row$mae_none)
  }
  if (!normal) headline <- paste(headline, "(for testing only, not at 15 minutes)")
  set_record <- lapply(seq_len(nrow(set_table)), function(i) {
    list(label = set_table$label[i], coefficients = as.list(sets[[i]]@coefficients),
         ma_coefficients = if (length(ma[[i]])) {
           as.list(stats::setNames(ma[[i]], paste0("b_", seq_along(ma[[i]]))))
         },
         passed = set_table$passed[i], checks = set_table$checks[i],
         may_be_recommended = set_table$eligible[i],
         mae_updated = set_table$mae_updated[i], mae_none = set_table$mae_none[i])
  })
  names(set_record) <- set_table$set
  handoff <- .calib_finish(
    s, "7_postprocessing", "postprocess_site", headline,
    c(list(time_step_minutes = step_min,
           testing_only = !normal,
           warning = if (!normal) {
             paste("The model is not at 15 minutes: these sets are for testing only. Work them",
                   "out again at 15 minutes before they go live.")
           },
           criteria = list(maximum_decay_h = 60, minimum_useful_decay_h = 2,
                           maximum_decay_steps = crit$maximum_decay_time,
                           minimum_useful_decay_steps = crit$minimum_useful_decay_time),
           time_to_peak_h = time_to_peak,
           floods = list(calibration = nrow(cal_floods), fitted_to = nrow(fit_floods),
                         validation = nrow(val_floods)),
           key_lead_h = pp$key_lead_h,
           sets = set_record,
           left_out = if (length(dropped)) dropped,
           recommendation = list(
             set = if (is.na(rec)) NULL else rec,
             coefficients = if (!is.na(rec)) as.list(sets[[rec]]@coefficients),
             ma_coefficients = if (!is.na(rec) && length(ma[[rec]])) {
               as.list(stats::setNames(ma[[rec]], paste0("b_", seq_along(ma[[rec]]))))
             },
             fews = if (!is.na(rec)) .pp_fews_parameters(sets[[rec]]@coefficients, ma[[rec]]),
             reason = recommendation$reason,
             rule = paste("lowest mean absolute error over the validation floods at the key",
                          "lead time, of the sets that pass; a simpler set within 2% wins, an AR",
                          "set over the ARMA set"),
             adopted = FALSE),
           diagnostics = list(
             root_contributions = "tables/root_contributions.csv",
             lower_limit = if (!is.null(limited)) "tables/lower_limit.csv",
             standard_family = "tables/standard_family.csv",
             error_structure = "tables/error_structure.csv",
             update_leftover = "tables/update_leftover.csv",
             flood_timing_and_gain = if (!is.null(timing)) "tables/flood_timing_and_gain.csv",
             transformed_sets = transformed$record,
             yearly_sets = if (!is.null(yearly)) yearly$record,
             warnings_updated = if (!is.null(warnings_table)) {
               list(file = "tables/warnings_updated.csv", thresholds = as.list(thresholds$levels),
                    source = thresholds$source)
             },
             innovation_band = "tables/innovation_band.csv",
             rain_error_updates = "tables/rain_error_updates.csv",
             calibration_runs_correction = if (!is.null(runs_table)) {
               "tables/calibration_runs_correction.csv"
             })),
      if (length(poc)) {
        list(proof_of_concept = lapply(poc, function(x) x$record))
      }),
    report, title, read = c("3_checks", "4_calibration"))
  yaml::write_yaml(list(site = .calib_settings_used(s), postproc = unclass(pp)),
                   file.path(folder, "settings_used.yml"))
  say("Written to %s. Read report.html (or summary.md).", normalizePath(folder))
  invisible(structure(list(settings = s, postproc = pp, sets = set_table, scores = scores,
                           recommendation = recommendation, handoff = handoff,
                           folder = folder),
                      class = "pdm_postprocessing"))
}

#' @export
print.pdm_postprocessing <- function(x, ...) {
  cat("Error correction for ", x$settings$name, ", in ", x$folder, "\n", sep = "")
  cat("  ", x$handoff$module$headline, "\n", sep = "")
  invisible(x)
}

# ---- Helpers -------------------------------------------------------------------------------

# A number for the report, or "none" when it is missing.
.pp_num <- function(x) ifelse(is.finite(x), sprintf("%.3g", x), "none")

# The median of some percentages for the report, or "not seen" when there are none.
.pp_pct <- function(x) {
  x <- x[is.finite(x)]
  if (!length(x)) "not seen" else sprintf("%.0f%% (median of %d)", stats::median(x), length(x))
}

# The set to show when one set is needed: the recommended one, else the lowest error at the
# key lead time of those that pass, else the lowest of all; NA when none was scored.
.pp_judged <- function(set_table, recommended) {
  if (!is.na(recommended)) return(recommended)
  scored <- set_table[is.finite(set_table$mae_updated), ]
  if (!nrow(scored)) return(NA_character_)
  pool <- if (any(scored$passed)) scored[scored$passed, ] else scored
  pool$set[which.min(pool$mae_updated)]
}

# A p-value for the report: below 0.001 as such, else to two figures.
.pp_p <- function(p) ifelse(p < 0.001, "< 0.001", sprintf("= %.2g", p))

# Lead times in hours as whole numbers of steps; NA where a lead time is not one.
.pp_lead_steps <- function(lead_h, dt) {
  steps <- lead_h / dt
  ifelse(abs(steps - round(steps)) < 1e-9 & round(steps) >= 1, as.integer(round(steps)),
         NA_integer_)
}

# The floods 3_checks kept, as rows of the series: start, peak and end, found by time so a
# change to the grid cannot shift them.
.pp_floods <- function(file, time, flow) {
  .check(file.exists(file), paste("3_checks has no floods table:", file,
                                   "Run check_record() again."))
  e <- as.data.frame(data.table::fread(file))
  if ("use" %in% names(e)) e <- e[as.logical(e$use), , drop = FALSE]
  at <- function(column) {
    if (!nrow(e)) return(integer(0))
    v <- e[[column]]
    if (!inherits(v, "POSIXct")) {
      v <- as.POSIXct(sub("Z$", "", sub("T", " ", as.character(v))), tz = "UTC")
    }
    match(v, time)
  }
  start <- at("flow_start_time")
  end <- at("flow_end_time")
  ok <- !is.na(start) & !is.na(end) & end > start
  start <- start[ok]
  end <- end[ok]
  peak <- vapply(seq_along(start), function(i) {
    r <- start[i]:end[i]
    if (any(is.finite(flow[r]))) r[which.max(flow[r])] else NA_integer_
  }, 1L)
  f <- data.frame(start = start, peak = peak, end = end)
  f <- f[!is.na(f$peak), , drop = FALSE]
  f$start_time <- time[f$start]
  f$peak_time <- time[f$peak]
  f$end_time <- time[f$end]
  f$peak_flow <- flow[f$peak]
  f
}

# The roots of each set on the complex plane, with the band of decay the checks accept.
.pp_draw_roots <- function(sets, checks, root_tables, colours, step_min, set_table) {
  graphics::par(mfrow = c(1, length(sets)), mar = c(4, 4, 4.5, 1), oma = c(2.2, 0, 0, 0))
  th <- seq(0, 2 * pi, length.out = 400)
  r_short <- exp(-1 / (2 * 60 / step_min))
  r_long <- exp(-1 / (60 * 60 / step_min))
  for (n in names(sets)) {
    graphics::plot(NA, xlim = c(-1.05, 1.05), ylim = c(-1.05, 1.05), asp = 1, las = 1,
                   xlab = "Real part", ylab = "Imaginary part")
    graphics::polygon(c(r_long * cos(th), rev(r_short * cos(th))),
                      c(r_long * sin(th), rev(r_short * sin(th))), col = "#E5E5E5",
                      border = NA)
    graphics::lines(cos(th), sin(th), col = "#999999")
    graphics::abline(h = 0, v = 0, col = "#E5E5E5")
    r <- root_tables[[n]]
    graphics::points(r$root_real, r$root_imaginary, pch = 19, cex = 1.6, col = colours[[n]])
    a <- checks[[n]]
    bad <- unlist(a@tests$affected_roots[a@tests$failed])
    hit <- r$display_order %in% bad
    if (any(hit)) {
      graphics::points(r$root_real[hit], r$root_imaginary[hit], pch = 1, cex = 3.2, lwd = 2,
                       col = "#D55E00")
    }
    label <- ifelse(r$is_growing, "grows",
                    sprintf("%.1f h", r$effective_decay_time_steps * step_min / 60))
    graphics::text(r$root_real, r$root_imaginary, label, cex = 0.85, col = "#333333",
                   pos = ifelse(r$root_imaginary < 0, 1, 3))
    ok <- set_table$passed[set_table$set == n]
    graphics::title(sprintf("%s%s\n%s", sets[[n]]@label, if (n == "arma") ", AR part" else "",
                            if (ok) "passes every check" else {
                              sub("^Fail: ", "fails: ", set_table$checks[set_table$set == n])
                            }),
                    cex.main = 0.95, col.main = if (ok) "#333333" else "#D55E00")
  }
  graphics::mtext(paste("Each point is a root, labelled with how long its part of the error",
                        "takes to fall to 37%. Grey band: decay between 2 and 60 hours."),
                  side = 1, outer = TRUE, line = 0.8, cex = 0.8, col = "#333333")
}

# The error against lead time, with and without updating, over the validation window and its
# floods.
.pp_draw_leads <- function(scores, set_table, colours, key_lead_h, recommended) {
  graphics::par(mfrow = c(1, 2), mar = c(4.2, 4.5, 3, 1))
  for (which_part in c("validation window", "validation floods")) {
    s <- scores[scores$part == which_part, ]
    none <- s[s$set == s$set[1], ]
    top <- max(c(s$mae_updated, none$mae_none), na.rm = TRUE)
    if (!is.finite(top)) top <- 1
    graphics::plot(none$lead_h, none$mae_none, type = "l", lwd = 2, lty = 2,
                   col = colours[["none"]], ylim = c(0, top * 1.05), las = 1,
                   xlab = "Lead time (hours)", ylab = "Mean absolute error (m3/s)",
                   main = paste0(toupper(substring(which_part, 1, 1)), substring(which_part, 2)),
                   cex.main = 1)
    graphics::abline(v = key_lead_h, col = "#CC79A7", lty = 3)
    for (n in set_table$set) {
      z <- s[s$set == n, ]
      passed <- set_table$passed[set_table$set == n]
      graphics::lines(z$lead_h, z$mae_updated, lwd = if (identical(n, recommended)) 3 else 2,
                      lty = if (passed) 1 else 4, col = colours[[n]])
      graphics::points(z$lead_h, z$mae_updated, pch = 19, col = colours[[n]])
    }
    if (which_part == "validation floods") {
      tag <- ifelse(set_table$set %in% recommended, " (recommended)",
                    ifelse(set_table$passed, "", " (fails the checks)"))
      graphics::legend("bottomright", bty = "n", cex = 0.85,
                       lwd = c(2, ifelse(set_table$set %in% recommended, 3, 2)),
                       lty = c(2, ifelse(set_table$passed, 1, 4)),
                       col = c(colours[["none"]], colours[set_table$set]),
                       legend = c("No updating", paste0(set_table$label, tag)))
    }
  }
}

# The largest validation floods, each updated from one origin before its peak.
.pp_draw_floods <- function(val_floods, sets, shown, time, observed, simulated, errors, colours,
                            dt, origin_h, horizon_h, ma = numeric(), innovations = NULL) {
  big <- val_floods[order(-val_floods$peak_flow), ][seq_len(min(3, nrow(val_floods))), ]
  graphics::par(mfrow = c(1, 3), mar = c(4.2, 4.5, 3, 1))
  horizon <- round(horizon_h / dt)
  for (i in seq_len(nrow(big))) {
    origin <- big$peak[i] - round(origin_h / dt)
    w <- max(1, origin - round(12 / dt)):min(length(time), origin + round(12 / dt))
    h <- (w - origin) * dt
    ahead <- origin + seq_len(horizon)
    ahead <- ahead[ahead <= length(time)]
    p <- sets[[shown]]@order
    q <- length(ma)
    seed <- errors[origin - seq_len(p) + 1L]
    seed_r <- if (q) innovations[origin - seq_len(q) + 1L] else numeric()
    updated <- if (all(is.finite(c(seed, seed_r))) && origin > max(p, q)) {
      simulated[ahead] + vapply(seq_along(ahead), function(L) {
        w <- .pp_arma_lead_weights(sets[[shown]]@coefficients, ma, L)
        sum(w$errors * seed) + sum(w$innovations * seed_r)
      }, 0)
    } else rep(NA_real_, length(ahead))
    graphics::plot(h, observed[w], type = "n", las = 1,
                   ylim = range(c(observed[w], simulated[w], updated), na.rm = TRUE),
                   xlab = "Hours from the forecast origin", ylab = "Flow (m3/s)",
                   main = sprintf("Flood of %s, peak %.1f m3/s", format(time[big$peak[i]],
                                                                        "%d %b %Y"),
                                  big$peak_flow[i]), cex.main = 1)
    graphics::rect(0, -1e9, horizon_h, 1e9, col = "#F4F4F4", border = NA)
    graphics::abline(v = 0, col = "#999999")
    graphics::lines(h, simulated[w], col = colours[["none"]], lwd = 2)
    graphics::lines(h, observed[w], col = "#000000", lwd = 2)
    graphics::lines((ahead - origin) * dt, updated, col = colours[[shown]], lwd = 3)
    if (i == 1) {
      graphics::legend("topleft", bty = "n", cex = 0.8, lwd = c(2, 2, 3),
                       col = c("#000000", colours[["none"]], colours[[shown]]),
                       legend = c("Observed", "Simulated, no updating",
                                  paste(sets[[shown]]@label, "updated")))
    }
  }
}

# What each root contributes to the correction of a steady error of 1, lead time by lead time.
.pp_draw_contributions <- function(contributions, set_table, colours) {
  graphics::par(mfrow = c(1, nrow(set_table)), mar = c(4.2, 4.5, 3, 1))
  for (n in set_table$set) {
    z <- contributions[contributions$set == n, ]
    total <- stats::aggregate(contribution ~ lead_h, z, sum)
    graphics::plot(total$lead_h, total$contribution, type = "l", lwd = 3, col = colours[[n]],
                   ylim = range(c(0, z$contribution, total$contribution)), las = 1,
                   xlab = "Lead time (hours)", ylab = "Correction of an error of 1",
                   main = set_table$label[set_table$set == n], cex.main = 1)
    graphics::abline(h = 0, col = "#999999")
    for (k in unique(z$root)) {
      graphics::lines(z$lead_h[z$root == k], z$contribution[z$root == k], lty = k + 1,
                      col = "#333333")
    }
    if (n == set_table$set[1]) {
      graphics::legend("right", bty = "n", cex = 0.8,
                       lty = c(1, unique(z$root) + 1), lwd = c(3, rep(1, length(unique(z$root)))),
                       col = c(colours[[n]], rep("#333333", length(unique(z$root)))),
                       legend = c("All roots", paste("Root", unique(z$root))))
    }
  }
}

# The error's autocorrelation and partial autocorrelation, by part of the record.
.pp_draw_structure <- function(structure_table, dt) {
  graphics::par(mfrow = c(1, 2), mar = c(4.2, 4.5, 3, 1))
  part_colours <- c("whole record" = "#000000", floods = "#0072B2", "rising limbs" = "#D55E00",
                    recessions = "#009E73")
  for (what in c("acf", "pacf")) {
    graphics::plot(NA, xlim = range(structure_table$lag_h), ylim = c(-0.5, 1), las = 1,
                   xlab = "Lag (hours)", ylab = if (what == "acf") "Autocorrelation" else {
                     "Partial autocorrelation"
                   }, main = if (what == "acf") "How long the error persists" else {
                     "What each lag adds"
                   }, cex.main = 1)
    graphics::abline(h = 0, col = "#999999")
    for (n in unique(structure_table$part)) {
      z <- structure_table[structure_table$part == n, ]
      graphics::lines(z$lag_h, z[[what]], lwd = 2, col = part_colours[[n]])
    }
    if (what == "acf") {
      parts <- unique(structure_table$part)
      graphics::legend("bottomleft", bty = "n", cex = 0.85, lwd = 2,
                       col = part_colours[parts], legend = parts)
    }
  }
}

# Each validation flood's peak timing error against the gain from updating.
.pp_draw_timing <- function(timing, label, key_lead_h) {
  graphics::par(mar = c(4.2, 4.5, 3, 1))
  graphics::plot(timing$timing_error_h, timing$gain_pct, pch = 19, col = "#0072B2", las = 1,
                 cex = 1 + 2 * timing$observed_peak / max(timing$observed_peak, na.rm = TRUE),
                 xlab = "Model's peak timing error (hours, positive when late)",
                 ylab = sprintf("Gain from updating at %g hours (%%)", key_lead_h),
                 main = sprintf("Validation floods, %s", label), cex.main = 1)
  graphics::abline(h = 0, v = 0, col = "#999999")
}

# Proof of concept: event-triggered AR against a set, from origins on each validation flood's
# rising limb.
.pp_draw_et_ar <- function(summary, label, colour) {
  graphics::par(mar = c(4.2, 4.5, 3, 1))
  top <- max(unlist(summary[c("mae_none", "mae_set", "mae_et_ar")]), na.rm = TRUE)
  graphics::plot(summary$lead_h, summary$mae_none, type = "l", lwd = 2, lty = 2, las = 1,
                 col = "#0072B2", ylim = c(0, top * 1.05), xlab = "Lead time (hours)",
                 ylab = "Mean absolute error (m3/s)",
                 main = "Proof of concept, not for operational use: event-triggered AR",
                 cex.main = 1)
  graphics::lines(summary$lead_h, summary$mae_set, lwd = 2, col = colour)
  graphics::lines(summary$lead_h, summary$mae_et_ar, lwd = 2, lty = 4, col = "#D55E00")
  graphics::legend("topleft", bty = "n", cex = 0.85, lwd = 2, lty = c(2, 1, 4),
                   col = c("#0072B2", colour, "#D55E00"),
                   legend = c("No updating", label, "Event-triggered AR"))
}

# Proof of concept 4: event-triggered AR, switched from a steady to an event set when the rain
# over a window reaches a depth. Forecast from an origin each hour on every validation flood's
# rising limb, with the rain as it fell, against a set from the same origins.
.pp_et_ar <- function(rp, pp, val_floods, set, set_name, rain, observed, simulated, errors,
                      time, dt, step_min, time_to_peak, leads, out) {
  steady <- rp$default_et_ar_steady_parameters()
  event <- rp$event_ar_parameters(rp$response_time_steps_from_tp(time_to_peak, step_min))
  window <- max(1L, as.integer(round(pp$et_ar_window_h / dt)))
  horizon <- max(leads)
  p <- steady@order
  every <- max(1L, as.integer(round(1 / dt)))
  origins <- unlist(lapply(seq_len(nrow(val_floods)), function(i) {
    seq.int(val_floods$start[i], val_floods$peak[i], by = every)
  }))
  origins <- origins[origins > max(p, window) & origins + horizon <= length(simulated)]
  rows <- lapply(origins, function(t) {
    seed <- errors[t - seq_len(p) + 1L]
    ahead <- t + seq_len(horizon)
    if (!all(is.finite(seed)) || anyNA(rain[c(t - window + 1L):t]) || anyNA(rain[ahead]) ||
        anyNA(simulated[ahead])) return(NULL)
    trigger <- rp$rainfall_accumulation_trigger(
      rain[ahead], window_steps = window, threshold = pp$et_ar_trigger_mm,
      prior_rainfall = rain[(t - window + 1L):t], time_step_minutes = step_min)
    config <- rp$et_ar_configuration(steady, event, trigger, label = "Event-triggered AR")
    f <- rp$forecast_et_ar(config, initial_errors = seed, simulated = simulated[ahead],
                           time_step_minutes = step_min)
    seed_set <- errors[t - seq_len(set@order) + 1L]
    data.frame(origin = time[t], lead_h = leads * dt, observed = observed[t + leads],
               simulated = simulated[t + leads],
               set = simulated[t + leads] + vapply(leads, function(L) {
                 sum(.pp_lead_weights(set@coefficients, L) * seed_set)
               }, 0),
               et_ar = f$series$updated[leads], switched = !is.na(f$switch_step) &
                 f$switch_step <= leads)
  })
  table <- do.call(rbind, rows)
  if (is.null(table) || !nrow(table)) {
    return(list(lines = "- Event-triggered AR: no origin on a validation flood could be scored.",
                record = list(operational = FALSE, origins = 0L)))
  }
  data.table::fwrite(table, out("poc_et_ar.csv"))
  ok <- is.finite(table$observed)
  summary <- do.call(rbind, lapply(split(table[ok, ], table$lead_h[ok]), function(z) {
    data.frame(lead_h = z$lead_h[1], origins = nrow(z), switched = sum(z$switched),
               mae_none = mean(abs(z$observed - z$simulated)),
               mae_set = mean(abs(z$observed - z$set)),
               mae_et_ar = mean(abs(z$observed - z$et_ar)))
  }))
  data.table::fwrite(summary, out("poc_et_ar_scores.csv"))
  key <- summary[abs(summary$lead_h - pp$key_lead_h) < 1e-9, ]
  list(
    summary = summary,
    lines = c(
      sprintf(paste("- Event-triggered AR: the steady set until the rain over %g hours reaches",
                    "%g mm, then an event set from the time to peak (%.1f hours). From %d",
                    "origins on the validation floods' rising limbs, with the rain as it fell (a",
                    "perfect rain forecast, which flatters it),",
                    "at %g hours: %.3g m3/s, against %.3g for %s and %.3g with no updating",
                    "(poc_et_ar.csv, poc_et_ar_scores.csv)."),
              pp$et_ar_window_h, pp$et_ar_trigger_mm, time_to_peak, length(unique(table$origin)),
              pp$key_lead_h, key$mae_et_ar, key$mae_set, set@label, key$mae_none),
      "  reach.postproc marks event-triggered AR untested and not deployable in IMFS.",
      if (abs(step_min - 15) > 1e-9) {
        "  Its steady set is fixed for 15 minutes, so at this step the comparison is rough."
      }),
    record = list(operational = FALSE, method = "event-triggered AR, rainfall trigger",
                  window_h = pp$et_ar_window_h, trigger_mm = pp$et_ar_trigger_mm,
                  origins = length(unique(table$origin)),
                  mae_key = list(et_ar = key$mae_et_ar, set = key$mae_set,
                                 none = key$mae_none, compared_with = set_name),
                  files = list("tables/poc_et_ar.csv", "tables/poc_et_ar_scores.csv")))
}

# Proof of concept 10: sets fitted to the rising limbs and the recessions of the calibration
# floods apart, and to winter (October to March) and summer floods apart, each scored on the
# same part of the validation floods against the set fitted to them all.
.pp_regimes <- function(rp, pp, floods, errors, observed, simulated, time, dt, step_min, crit,
                        key_steps, sets, out) {
  cal <- floods[floods$window == "calibration" & floods$complete, ]
  val <- floods[floods$window == "validation", ]
  winter <- function(f) as.integer(format(time[f$peak], "%m")) %in% c(10:12, 1:3)
  segments <- function(f, part) {
    if (!nrow(f)) return(list())
    switch(part,
           rising = Map(seq.int, f$start, f$peak),
           recession = Map(seq.int, f$peak, f$end),
           winter = Map(seq.int, f$start[winter(f)], f$end[winter(f)]),
           summer = Map(seq.int, f$start[!winter(f)], f$end[!winter(f)]))
  }
  against <- if (!is.null(sets$fitted)) "fitted" else names(sets)[1]
  base <- .pp_fixed_lead(errors, sets[[against]]@coefficients, key_steps)
  rows <- lapply(c("rising", "recession", "winter", "summer"), function(part) {
    fit_rows <- Filter(function(r) length(r) > pp$order, segments(cal, part))
    score_rows <- unlist(segments(val, part))
    x <- tryCatch(rp$fit_ar_from_events(lapply(fit_rows, function(r) errors[r]),
                                        order = as.integer(pp$order),
                                        label = paste("Fitted to", part)),
                  error = function(e) conditionMessage(e))
    if (is.character(x)) {
      return(data.frame(regime = part, segments = length(fit_rows), a_1 = NA, a_2 = NA,
                        a_3 = NA, passed = NA, checks = paste("Not fitted:", x), steps = NA,
                        mae_none = NA, mae_all_floods_set = NA, mae_regime_set = NA))
    }
    a <- rp$assess(x, time_step_minutes = step_min,
                   maximum_decay_time = crit$maximum_decay_time,
                   minimum_useful_decay_time = crit$minimum_useful_decay_time)
    own <- .pp_mae(observed, simulated, .pp_fixed_lead(errors, x@coefficients, key_steps),
                   score_rows)
    ref <- .pp_mae(observed, simulated, base, score_rows)
    data.frame(regime = part, segments = length(fit_rows), a_1 = x@coefficients[1],
               a_2 = c(x@coefficients, 0)[2], a_3 = c(x@coefficients, 0, 0)[3],
               passed = a@passed, checks = a@summary, steps = own[["steps"]],
               mae_none = own[["mae_none"]], mae_all_floods_set = ref[["mae_updated"]],
               mae_regime_set = own[["mae_updated"]])
  })
  table <- do.call(rbind, rows)
  rownames(table) <- NULL
  data.table::fwrite(table, out("poc_regime_sets.csv"))
  list(
    lines = c(
      sprintf(paste("- Sets by regime and season: fitted to the calibration floods' rising",
                    "limbs, recessions, winter floods and summer floods apart, and scored at %g",
                    "hours on the same part of the validation floods against %s",
                    "(poc_regime_sets.csv): %s."),
              pp$key_lead_h, sets[[against]]@label,
              paste(sprintf("%s %s against %s", table$regime, .pp_num(table$mae_regime_set),
                            .pp_num(table$mae_all_floods_set)), collapse = "; ")),
      "  IMFS takes one set a model, so switching sets by regime cannot run today."),
    record = list(operational = FALSE,
                  method = "AR sets fitted by regime (rising, recession) and season",
                  compared_with = against, file = "tables/poc_regime_sets.csv",
                  regimes = lapply(stats::setNames(seq_len(nrow(table)), table$regime),
                                   function(i) {
                                     list(passed = table$passed[i],
                                          mae_regime_set = table$mae_regime_set[i],
                                          mae_all_floods_set = table$mae_all_floods_set[i])
                                   })))
}
