# ============================================================ #
# Tool:         calib_diagnose
# Description:  diagnose_site(): the 5_diagnostics module. The calibrated model in the
#               validation years, its parameters against their limits, the search's route,
#               floods and warnings, the seasons and recessions, similar catchments, and the
#               comparison with an earlier model
# Flode Module: standalone; target reach.hydro
# Author:       pdmS7 contributors
# Created:      2026-12-05
# Tier:         1
# Inputs:       Settings from read_site_settings(); 4_calibration
# Outputs:      5_diagnostics: report.html, summary.md, handoff.yml, settings_used.yml, tables/
#               and plots/; a pdm_site_diagnostics list
# Dependencies: data.table, yaml
# ============================================================ #

#' Diagnose a site's calibration
#'
#' The third calibration module, `5_diagnostics`, on the model in `4_calibration`. In the
#' validation years, which the calibration never saw: the hydrograph, the flow duration curve,
#' the volume and the residuals. Then the parameters against their search ranges, the largest
#' floods' peaks and timing, and the search's stages and starts. With effort standard or
#' thorough: which parameters the record determines, and how well the model forecasts; with
#' thorough, dry years against wet and the parameters over time. Then floods and warnings:
#' hits, misses and false alarms at the warning thresholds (stand-ins at half QMED and QMED
#' when none are given), the notice a forecast gives, the annual maxima against the highest
#' gauged flow, the seasons, and the model's recessions against the river's. With the
#' CAMELS-GB bulk results, the site among similar catchments; with `previous_project` or
#' `pdm_for_pcs_inp`, every model on the same rain.
#'
#' It never recalibrates: it stops, naming [calibrate_site()], when `4_calibration` has not
#' been run.
#'
#' @inheritParams check_record
#' @return A `pdm_site_diagnostics` list, invisibly: `settings`, `series`
#'   ([project_series()]), `checks` ([calibration_checks()]), `simulated` (the model's flow
#'   from a half-full soil store, on the forcing's steps), `thresholds` (the scores at each),
#'   `lead_times`, `annual_maxima`, `seasons`, `sensitivity`, `forecast` and `comparison`
#'   (each `NULL` when not run), `handoff` and `folder`.
#' @seealso [calibrate_site()], [input_uncertainty()], [calibration_checks()]
#' @export
#' @examples
#' \donttest{
#' file <- new_site(file.path(tempdir(), "diagnostics_example"), practice = TRUE)
#' settings <- read_site_settings(file)
#' settings$stop_after_checks <- FALSE
#' settings$effort <- "quick"
#' calibrate_site(settings)
#' diagnostics <- diagnose_site(settings)
#' diagnostics$seasons
#' }
diagnose_site <- function(settings) {
  s <- .calib_settings(settings)
  .calib_need(s, "4_calibration", "calibrate_site()")
  restore <- .calib_quiet()
  on.exit(restore())
  say <- .calib_say
  listed <- function(x) if (length(x)) paste(x, collapse = ", ") else "none"
  dt <- s$step_hours
  calibration <- s$calibration
  validation <- s$validation
  plan <- .calib_plan(s$effort)
  folder <- .calib_folder(s, "5_diagnostics")
  out <- function(name) .calib_out(folder, name)
  title <- sprintf("%s: diagnostics", s$name)
  report <- .calib_report(folder, title, s)
  note <- report$note
  d <- .calib_data(s)
  forcing <- d$forcing
  flow <- d$flow
  p <- .calib_project(s)
  project <- p$project
  model <- p$model
  config <- p$config
  result <- p$result
  scoring <- .calib_scoring(s, d)
  cal_mask <- scoring$mask
  peak_tolerance <- scoring$peak_tolerance

  say("5. Diagnostic plots")
  series <- project_series(project)
  # These four are in the validation years, which the calibration never saw: the fairest test.
  pdm_save(series, out("hydrograph_validation.png"), type = "hydrograph", period = "validation")
  pdm_save(series, out("duration_validation.png"), type = "duration", period = "validation")
  pdm_save(series, out("volume_validation.png"), type = "volume", period = "validation")
  pdm_save(series, out("residuals_validation.png"), type = "residuals", period = "validation")
  checks <- calibration_checks(project, top = 20)
  data.table::fwrite(checks$parameters, out("parameters.csv"))
  data.table::fwrite(checks$events, out("largest_floods.csv"))
  pdm_save(checks, out("checks_bounds.png"), type = "bounds")
  pdm_save(checks, out("checks_peaks.png"), type = "peaks")
  pdm_save(checks, out("checks_timing.png"), type = "timing")
  pdm_save(checks, out("checks_balance.png"), type = "balance")
  route <- calibration_path(project)
  pdm_save(route, out("search_stages.png"), type = "stages")
  pdm_save(route, out("search_starts.png"), type = "starts")
  pdm_save(route, out("search_windows.png"), type = "windows")
  at_bound <- checks$parameters$path[!is.na(checks$parameters$at_bound)]
  note("## 5. Diagnostics", "",
       "- hydrograph_validation.png: modelled against observed flow in the validation years.",
       "  Look at the floods first: are the peaks the right size and at the right time?",
       "- duration_validation.png: the flow duration curve. The high end is floods, the low",
       "  end droughts; a model can match one and miss the other.",
       "- volume_validation.png and residuals_validation.png: whether the model gains or",
       "  loses water over time, and where its errors fall.",
       "- checks_bounds.png: each parameter within its search range. One pressed against a",
       "  limit means the model wanted to go further: question the data or the structure.",
       "- checks_peaks.png, checks_timing.png: the largest floods' peak and timing errors.",
       "- search_starts.png: if the random starts ended far apart, the record does not pin",
       "  the parameters down.",
       sprintf("- Parameters at a limit: %s.", listed(at_bound)), "")
  report$plot("hydrograph_validation.png", "Modelled and observed flow, validation years")
  report$plot("duration_validation.png", "The flow duration curve, validation years")
  report$plot("volume_validation.png", "Cumulative volume, validation years")
  report$plot("residuals_validation.png", "Modelled minus observed flow, validation years")
  report$plot("checks_bounds.png", "Each parameter in its search range")
  report$plot("checks_peaks.png", "The largest floods' peaks")
  report$plot("checks_timing.png", "The largest floods' timing")
  report$plot("checks_balance.png", "The event balance of the floods scored")
  report$plot("search_stages.png", "The scores after each stage of the search")
  report$plot("search_starts.png", "Where each start of each stage finished")
  report$plot("search_windows.png", "The scores in calibration and validation")

  b <- .calib_bounds(config, s, forcing)
  lower <- b$lower
  upper <- b$upper
  log_scale <- b$log_scale
  warm <- b$warm
  sens <- NULL
  if (plan$sensitivity) {
    say("   Which parameters the record determines")
    sens <- pdm_sensitivity(config, forcing, flow, lower, upper,
                            objectives = c("nse_loss", "boxcox_loss"), r = 10L, warmup = warm,
                            log_scale = log_scale)
    data.table::fwrite(as.data.frame(sens), out("sensitivity.csv"))
    .calib_png(out("sensitivity.png"), function() plot(sens))
    weak <- unique(sens$parameter[sens$negligible])
    note("- sensitivity.png: how much each parameter moves the score over its whole range.",
         if (length(weak)) {
           c(sprintf("  Barely matters here: %s. The record cannot fix these well, so their",
                     paste(weak, collapse = ", ")),
             "  values are best not over-interpreted.")
         } else {
           "  Every parameter matters here, so the record determines them all."
         }, "")
    report$plot("sensitivity.png", "How much each parameter moves the score")
  }
  fc <- NULL
  if (plan$forecast) {
    say("   Forecasting the validation years")
    rows <- which(forcing$time >= as.POSIXct(validation[1], tz = "UTC") &
                    forcing$time <= as.POSIXct(validation[2], tz = "UTC"))
    fc <- compare_forecasts(list(calibrated = model), forcing, flow, leads_h = c(1, 3, 6, 12),
                            horizon_h = 12, every_h = 6, window = rows,
                            ar = list(ea = ar_ea_default()))
    data.table::fwrite(fc$scores, out("forecast_skill.csv"))
    .calib_png(out("forecast_skill.png"), function() plot(fc))
    note("- forecast_skill.png: forecasts from every 6 hours of the validation years, updated",
         "  with the flow observed so far, scored against persistence (assuming the flow stays",
         "  as it is). Above 0 the model adds something; near 1 it is close to perfect.", "")
    report$plot("forecast_skill.png", "Forecast skill against persistence")
  }
  if (plan$stress) {
    say("   Stress tests: dry years against wet, and parameters over time")
    # Scored as the calibration was: the mask, and the rating's band where the peaks are
    # tolerated. The scores come masked and raw (the scoring column).
    stress_band <- if (!is.null(peak_tolerance)) {
      peak_band(flow, peak_tolerance$band, factor = peak_tolerance$factor,
                cap = peak_tolerance$cap)
    }
    search <- list(objective = "boxcox", method = "dds", control = list(maxit = plan$budget),
                   starts = 1L, log_scale = log_scale, mask = cal_mask$keep, band = stress_band)
    sst <- do.call(split_sample_test, c(list(config, forcing, flow, lower, upper), search))
    data.table::fwrite(sst$scores, out("dry_against_wet.csv"))
    drift <- do.call(parameter_drift, c(list(config, forcing, flow, lower, upper,
                                             periods = 3L), search))
    data.table::fwrite(drift$parameters, out("parameter_drift.csv"))
    .calib_png(out("parameter_drift.png"), function() plot(drift))
    note("- dry_against_wet.csv: calibrated on the drier years, scored on the wetter, and the",
         "  reverse. A large drop means the model will not hold in a wetter future. The",
         "  masked rows are scored as the calibration was; the raw rows take every flow.",
         "- parameter_drift.png: parameters calibrated period by period. A steady drift",
         "  points to a change in the catchment or the record, such as a new rain gauge.", "")
    report$plot("parameter_drift.png", "The parameters calibrated period by period")
  }

  # ---- Floods and warnings -----------------------------------------------------------------

  say("   Floods and warnings: thresholds, lead time, annual maxima, seasons")
  in_val <- forcing$time >= as.POSIXct(validation[1], tz = "UTC") &
    forcing$time <= as.POSIXct(validation[2], tz = "UTC")
  after_warm <- forcing$time >= as.POSIXct(calibration[1], tz = "UTC")
  # The model's flow over the whole record, from a half-full soil store, as the checks below
  # use.
  simulated <- run_pdm(model, forcing[c("rain", "pet")], initial_state(model, 0.5))$output$q_m3s
  markers <- suppressWarnings(flow_markers(flow[after_warm], dt, forcing$time[after_warm]))
  qmed <- markers$value[markers$name == "QMED"]

  # Warning thresholds: the settings' own, or stand-ins at half QMED and QMED.
  stand_in <- is.null(s$thresholds)
  levels <- if (stand_in) {
    c("Half QMED" = round(qmed / 2, 2), "QMED" = round(qmed, 2))
  } else {
    stats::setNames(s$thresholds$value, s$thresholds$name)
  }
  val_rows <- which(in_val)
  # Validation raw and with the mask: the raw score is the one to compare between
  # calibrations; the gap between them is how much of the shortfall lies in flows the model
  # was not meant to fit.
  nse_on <- function(rows) {
    o <- flow[rows]
    m <- simulated[rows]
    ok <- is.finite(o) & is.finite(m)
    1 - sum((m[ok] - o[ok])^2) / sum((o[ok] - mean(o[ok]))^2)
  }
  kept_val <- which(in_val & cal_mask$keep)
  floods <- character(0)
  if (length(kept_val) < length(val_rows)) {
    floods <- sprintf(paste("- Validation NSE on the model's plain run: %.2f raw, %.2f with",
                            "the %d masked steps left out. Compare calibrations on the raw",
                            "score."),
                      nse_on(val_rows), nse_on(kept_val), length(val_rows) - length(kept_val))
  }
  threshold_scores <- pdm_threshold_scores(simulated[val_rows], flow[val_rows], levels,
                                           dt_hours = dt)
  data.table::fwrite(threshold_scores, out("thresholds_validation.csv"))
  .calib_png(out("thresholds_validation.png"), function() {
    graphics::par(mar = c(4, 4.5, 2, 1))
    counts <- rbind(Hits = threshold_scores$hits, Misses = threshold_scores$misses,
                    `False alarms` = threshold_scores$false_alarms)
    graphics::barplot(counts, beside = TRUE, names.arg = threshold_scores$threshold,
                      border = NA, col = c("#1B6F80", "#B3261E", "#E3A51C"),
                      ylab = "Number of crossings",
                      main = "Threshold crossings in the validation years",
                      legend.text = TRUE, args.legend = list(bty = "n", x = "topright"))
  })

  # Warning lead time: for each crossing, how long before it a forecast first showed the river
  # reaching the threshold. Forecasts are issued every hour, as in operations, through the 12
  # hours before each crossing, with the rain that fell.
  horizon_h <- 12
  crossings <- .calib_crossings(flow, levels, in_val, dt)
  lead_times <- NULL
  if (!is.null(crossings) && nrow(crossings)) {
    window <- sort(unique(unlist(lapply(crossings$row, function(r) {
      seq.int(max(3L, r - round(horizon_h / dt)), r)
    }))))
    hindcast <- pdm_hindcast(model, forcing, flow, window = window, every_h = max(1, dt),
                             horizon_h = horizon_h, ar = list(ea = ar_ea_default()))
    forecasts <- hindcast$forecasts
    lead_for <- function(row, level, how) {
      f <- forecasts[forecasts$method == how & forecasts$origin <= row &
                       forecasts$origin >= row - round(horizon_h / dt) &
                       forecasts$time <= forcing$time[row] + 3600, ]
      if (!nrow(f)) return(NA_real_)
      warned <- tapply(f$forecast >= level, f$origin, any)
      if (!any(warned)) return(NA_real_)
      (row - min(as.numeric(names(warned))[warned])) * dt
    }
    lead_times <- data.frame(
      threshold = crossings$threshold, time = forcing$time[crossings$row],
      updated_lead_h = mapply(lead_for, crossings$row, crossings$level, "ea"),
      not_updated_lead_h = mapply(lead_for, crossings$row, crossings$level, "none"))
    data.table::fwrite(lead_times, out("warning_lead_time.csv"))
    .calib_png(out("warning_lead_time.png"), function() {
      k <- seq_len(nrow(lead_times))
      graphics::par(mar = c(4, 11, 2, 1))
      graphics::plot(c(0, horizon_h), range(c(0.5, k + 0.5)), type = "n", yaxt = "n",
                     xlab = "Hours of notice before the crossing", ylab = "",
                     main = "Warning lead time (rain as it fell)")
      graphics::axis(2, at = k, las = 1, cex.axis = 0.75,
                     labels = sprintf("%s %s", format(lead_times$time, "%d %b %Y"),
                                      lead_times$threshold))
      graphics::abline(h = k, col = "grey92")
      graphics::points(lead_times$not_updated_lead_h, k, pch = 1, cex = 1.4, col = "#46525E")
      graphics::points(lead_times$updated_lead_h, k, pch = 19, col = "#1B6F80")
      graphics::legend("bottomright", bty = "n", pch = c(19, 1),
                       col = c("#1B6F80", "#46525E"), c("Updated forecast", "Not updated"))
    })
  }

  # Annual maxima: the largest flow of each complete water year, observed and modelled.
  wy <- as.integer(format(forcing$time, "%Y")) + (as.integer(format(forcing$time, "%m")) >= 10)
  maxima <- do.call(rbind, lapply(unique(wy[after_warm]), function(y) {
    k <- which(wy == y & after_warm)
    if (mean(is.finite(flow[k])) < 0.9 || length(k) < 0.9 * 8760 / dt) return(NULL)
    data.frame(water_year = y, observed = max(flow[k], na.rm = TRUE),
               modelled = max(simulated[k], na.rm = TRUE),
               date = format(forcing$time[k][which.max(flow[k])], "%d %b %Y"))
  }))
  hg <- s$highest_gauged_m3s
  if (!is.null(maxima)) {
    maxima$above_highest_gauged <- if (is.null(hg)) NA else maxima$observed > hg
    data.table::fwrite(maxima, out("annual_maxima.csv"))
    .calib_png(out("annual_maxima.png"), function() {
      top <- max(c(maxima$observed, maxima$modelled), na.rm = TRUE) * 1.1
      graphics::par(mar = c(4.5, 4.5, 2, 1))
      graphics::plot(maxima$observed, maxima$modelled, xlim = c(0, top), ylim = c(0, top),
                     pch = 19, cex = 1.3, xlab = "Observed annual maximum (m3/s)",
                     ylab = "Modelled annual maximum (m3/s)",
                     col = ifelse(isTRUE(!is.null(hg)) & maxima$observed > (hg %||% Inf),
                                  "#E3A51C", "#1B6F80"),
                     main = "Annual maxima, observed and modelled")
      graphics::abline(0, 1, col = "#13212E")
      graphics::abline(0, 1.2, col = "grey70")
      graphics::abline(0, 0.8, col = "grey70")
      if (!is.null(hg)) graphics::abline(v = hg, h = hg, lty = 2, col = "#E3A51C")
      graphics::text(maxima$observed, maxima$modelled, maxima$water_year, pos = 4, cex = 0.7)
    })
  }

  # Seasons: the validation years month by month and season by season.
  month <- as.integer(format(forcing$time, "%m"))
  season <- c("Winter", "Winter", "Spring", "Spring", "Spring", "Summer", "Summer", "Summer",
              "Autumn", "Autumn", "Autumn", "Winter")[month]
  seasons <- do.call(rbind, lapply(c("Autumn", "Winter", "Spring", "Summer"), function(x) {
    k <- in_val & season == x & is.finite(flow) & is.finite(simulated)
    data.frame(season = x, mean_observed_m3s = round(mean(flow[k]), 3),
               mean_modelled_m3s = round(mean(simulated[k]), 3),
               volume_bias_pct = round(100 * (sum(simulated[k]) / sum(flow[k]) - 1), 1),
               nse = round(1 - sum((simulated[k] - flow[k])^2) /
                             sum((flow[k] - mean(flow[k]))^2), 3))
  }))
  data.table::fwrite(seasons, out("seasons_validation.csv"))
  .calib_png(out("seasonal_flows.png"), function() {
    order_m <- c(10:12, 1:9)
    mean_by <- function(q) vapply(order_m, function(m) {
      k <- in_val & month == m & is.finite(flow) & is.finite(q)
      mean(q[k])
    }, numeric(1))
    obs_m <- mean_by(flow)
    sim_m <- mean_by(simulated)
    graphics::par(mar = c(4, 4.5, 2, 1))
    graphics::plot(seq_along(order_m), obs_m, type = "b", pch = 19, lwd = 2, col = "#46525E",
                   ylim = c(0, max(c(obs_m, sim_m), na.rm = TRUE) * 1.1), xaxt = "n",
                   xlab = "", ylab = "Mean flow (m3/s)",
                   main = "Flow through the year, validation years")
    graphics::axis(1, at = seq_along(order_m), labels = month.abb[order_m])
    graphics::lines(seq_along(order_m), sim_m, type = "b", pch = 17, lwd = 2, col = "#1B6F80")
    graphics::legend("topright", bty = "n", c("Observed", "Model"), pch = c(19, 17),
                     col = c("#46525E", "#1B6F80"), lwd = 2)
  })

  # Recessions again, of the model's flow: does the model drain as the river does?
  recessions <- recession_analysis(flow, forcing$rain, dt = dt, time = forcing$time)
  recessions_model <- recession_analysis(simulated, forcing$rain, dt = dt, time = forcing$time)
  .calib_png(out("recessions_model.png"), function() {
    plot_recession(recessions, recessions_model, main = "Recessions: river and model")
  })

  note("### Floods and warnings", "",
       floods, if (length(floods)) "",
       sprintf("Warning thresholds%s: %s.",
               if (stand_in) " (stand-ins: none were given in the settings)" else "",
               paste(sprintf("%s %.2f m3/s", names(levels), levels), collapse = ", ")),
       sprintf("- %s: %d hits, %d misses, %d false alarms in the validation years.",
               threshold_scores$threshold, threshold_scores$hits, threshold_scores$misses,
               threshold_scores$false_alarms),
       if (!is.null(lead_times)) {
         c(sprintf(paste("- Warning lead time: an updated forecast gave a median of %.1f",
                         "hours' notice over %d crossings, without updating %.1f hours;"),
                   stats::median(lead_times$updated_lead_h, na.rm = TRUE), nrow(lead_times),
                   stats::median(lead_times$not_updated_lead_h, na.rm = TRUE)),
           sprintf("  %d of them had no notice at all. These use the rain that fell: real",
                   sum(is.na(lead_times$updated_lead_h) | lead_times$updated_lead_h == 0)),
           "  warnings, with forecast rain, give less.")
       } else {
         "- The river crossed no threshold in the validation years, so no lead time is measured."
       },
       if (!is.null(maxima) && nrow(maxima)) {
         sprintf(paste("- Annual maxima: median (QMED) %.2f m3/s observed, %.2f modelled, from",
                       "%d years%s."), stats::median(maxima$observed),
                 stats::median(maxima$modelled), nrow(maxima),
                 if (is.null(hg)) "" else sprintf("; %d above the highest gauged flow",
                                                   sum(maxima$above_highest_gauged)))
       },
       sprintf("- Seasons (validation): volume bias %s.",
               paste(sprintf("%s %+.1f%%", seasons$season, seasons$volume_bias_pct),
                     collapse = ", ")),
       sprintf("- Recessions: the river falls with slope %.2f, the model %.2f.",
               recessions$slope, recessions_model$slope), "")
  report$plot("thresholds_validation.png", "Threshold crossings in the validation years")
  report$plot("warning_lead_time.png", "Warning lead time, with the rain as it fell")
  report$plot("annual_maxima.png", "Annual maxima, observed and modelled")
  report$plot("seasonal_flows.png", "Flow through the year, validation years")
  report$plot("recessions_model.png", "Recessions, river and model")

  # ---- Among similar catchments ------------------------------------------------------------

  if (!is.null(s$regional_results)) {
    say("   Setting the site beside similar CAMELS-GB catchments")
    rec <- water_balance(forcing, flow, s$area_km2)$record
    regional <- as.data.frame(data.table::fread(s$regional_results))
    regional <- regional[which(regional$state == "done" & is.finite(regional$runoff_ratio) &
                                 is.finite(regional$loss_over_pet)), ]
    # Similar: nearest in runoff ratio and loss over potential evaporation, each scaled by its
    # spread across the catchments, so neither dominates.
    distance <- sqrt(((regional$runoff_ratio - rec$runoff_ratio) /
                        stats::sd(regional$runoff_ratio))^2 +
                       ((regional$loss_over_pet - rec$loss_over_pet) /
                          stats::sd(regional$loss_over_pet))^2)
    neighbours <- regional[order(distance)[seq_len(min(20L, nrow(regional)))], ]
    data.table::fwrite(neighbours[, intersect(c("gauge", "name", "runoff_ratio",
                                                "loss_over_pet", "recharge", "distribution",
                                                "groundwater", "nse_validation"),
                                              names(neighbours)), drop = FALSE],
                       out("regional_neighbours.csv"))
    # The site's parameters as the bulk run records them: the two surface time constants as a
    # sorted pair, since two stores in series give the same flow whichever way round.
    site_p <- stats::setNames(checks$parameters$value, checks$parameters$path)
    if (all(c("surface.k1", "surface.k2") %in% names(site_p))) {
      k <- sort(site_p[c("surface.k1", "surface.k2")])
      site_p <- site_p[setdiff(names(site_p), c("surface.k1", "surface.k2"))]
      site_p[c("surface.k_fast", "surface.k_slow")] <- k
    }
    bound_of <- function(p) sub("surface.k_(fast|slow)", "surface.k1", p)
    shared <- intersect(names(site_p), names(neighbours))
    place <- function(v, p) {
      q <- checks$parameters[checks$parameters$path == bound_of(p), ]
      if (q$scale == "log") (log(v) - log(q$lower)) / (log(q$upper) - log(q$lower)) else
        (v - q$lower) / (q$upper - q$lower)
    }
    compared <- do.call(rbind, lapply(shared, function(p) {
      v <- neighbours[[p]][is.finite(neighbours[[p]])]
      data.frame(parameter = p, site = site_p[[p]], neighbours = length(v),
                 neighbour_median = if (length(v)) stats::median(v) else NA_real_,
                 site_percentile = if (length(v)) round(100 * mean(v < site_p[[p]])) else NA)
    }))
    data.table::fwrite(compared, out("regional_parameters.csv"))
    .calib_png(out("regional_parameters.png"), function() {
      k <- seq_along(shared)
      graphics::par(mar = c(4.5, 11, 2, 1))
      graphics::plot(c(0, 1), c(0.5, length(k) + 0.5), type = "n", yaxt = "n", ylab = "",
                     xlab = "Place in the search range (0 lower limit, 1 upper)",
                     main = "This site among similar catchments")
      graphics::axis(2, at = k, labels = shared, las = 1, cex.axis = 0.8)
      graphics::abline(h = k, col = "grey92")
      for (i in k) {
        v <- neighbours[[shared[i]]]
        v <- v[is.finite(v)]
        if (length(v)) {
          graphics::points(pmin(pmax(place(v, shared[i]), 0), 1), rep(i, length(v)),
                           pch = 19, col = grDevices::adjustcolor("#46525E", 0.45))
        }
        graphics::points(place(site_p[[shared[i]]], shared[i]), i, pch = 19, cex = 1.6,
                         col = "#1B6F80")
      }
    })
    same <- if (all(c("recharge", "distribution", "groundwater") %in% names(neighbours))) {
      mean(neighbours$recharge == config$recharge$type &
             neighbours$distribution == config$distribution$type &
             neighbours$groundwater == config$groundwater$type)
    } else NA
    outside <- compared$parameter[!is.na(compared$site_percentile) &
                                    (compared$site_percentile <= 5 |
                                       compared$site_percentile >= 95)]
    note("### Among similar catchments", "",
         sprintf(paste("The %d CAMELS-GB catchments with the most similar water balance",
                       "(runoff ratio %.2f to %.2f):"), nrow(neighbours),
                 min(neighbours$runoff_ratio), max(neighbours$runoff_ratio)),
         if (is.finite(same)) {
           sprintf("- %.0f%% of them chose the same structure as this site.", 100 * same)
         },
         if ("nse_validation" %in% names(neighbours)) {
           sprintf("- Their median validation NSE is %.2f; this site's is %.2f.",
                   stats::median(neighbours$nse_validation, na.rm = TRUE),
                   result$validation_score)
         },
         sprintf(paste("- Parameters outside the neighbours' range (below their 5th or above",
                       "their 95th percentile): %s."), listed(outside)),
         "", "See regional_parameters.csv and regional_neighbours.csv.", "")
    report$plot("regional_parameters.png", "This site among similar catchments")
  }

  # ---- Compared with the existing model ----------------------------------------------------

  others <- list(new = project)
  others$previous <- s$previous_project
  others$pdm_for_pcs <- s$pdm_for_pcs_inp
  cmp <- NULL
  if (length(others) > 1) {
    say("   Comparing with %s", toString(names(others)[-1]))
    cmp <- compare_calibrations(others, forcing, flow,
                                windows = list(calibration = calibration,
                                               validation = validation),
                                warmup = warm)
    data.table::fwrite(cmp$scores, out("comparison_scores.csv"))
    .calib_png(out("comparison_largest_flood.png"), function() plot(cmp, event = 1))
    note("## Compared with the existing model", "",
         "comparison_scores.csv and comparison_largest_flood.png: every model on the same",
         "rain, from the same start, scored on the same windows.", "")
    report$plot("comparison_largest_flood.png", "The largest flood, every model")
  }

  headline <- sprintf("validation NSE %.2f; %s",
                      result$validation_score,
                      paste(sprintf("%s %d hits, %d misses", threshold_scores$threshold,
                                    threshold_scores$hits, threshold_scores$misses),
                            collapse = "; "))
  handoff <- .calib_finish(
    s, "5_diagnostics", "diagnose_site", headline,
    list(parameters_at_limit = as.list(at_bound),
         thresholds = lapply(seq_len(nrow(threshold_scores)), function(i) {
           list(name = threshold_scores$threshold[i], hits = threshold_scores$hits[i],
                misses = threshold_scores$misses[i],
                false_alarms = threshold_scores$false_alarms[i])
         }),
         stand_in_thresholds = stand_in,
         seasons_volume_bias_pct = as.list(stats::setNames(seasons$volume_bias_pct,
                                                           seasons$season)),
         recession_slope = list(river = recessions$slope, model = recessions_model$slope),
         floods_file = "tables/largest_floods.csv"),
    report, title, read = "4_calibration")
  say("Written to %s. Read report.html (or summary.md).", normalizePath(folder))
  invisible(structure(list(settings = s, series = series, checks = checks,
                           simulated = simulated, thresholds = threshold_scores,
                           lead_times = lead_times, annual_maxima = maxima, seasons = seasons,
                           sensitivity = sens, forecast = fc, comparison = cmp,
                           handoff = handoff, folder = folder),
                      class = "pdm_site_diagnostics"))
}

#' @export
print.pdm_site_diagnostics <- function(x, ...) {
  cat("Diagnostics of ", x$settings$name, ", in ", x$folder, "\n", sep = "")
  cat("  ", x$handoff$module$headline, "\n", sep = "")
  invisible(x)
}
