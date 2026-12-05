# ============================================================ #
# Tool:         calib_uncertainty
# Description:  input_uncertainty(): the 6_uncertainty module. How far the flow moves when the
#               rain or the evaporation is 10% out, the band of flows storm-by-storm rain errors
#               allow, and, with effort thorough, the band from parameter uncertainty
# Flode Module: standalone; target reach.hydro
# Author:       pdmS7 contributors
# Created:      2026-12-05
# Tier:         1
# Inputs:       Settings from read_site_settings(); 4_calibration, and 1_rain's rain error when
#               the rain came from there
# Outputs:      6_uncertainty: report.html, summary.md, handoff.yml, settings_used.yml, tables/
#               and plots/; a pdm_input_uncertainty list
# Dependencies: data.table, yaml
# ============================================================ #

#' How errors in the inputs carry into a site's flow
#'
#' The fourth calibration module, `6_uncertainty`, on the model in `4_calibration`. The model
#' is run again with the rain, then the evaporation, 10% out, which says how far the flow and
#' the largest flood's peak move for an error of a common size. Then storm by storm: each
#' storm's rain multiplied by its own random factor, as gauges err (`rain_error` in the
#' settings, or the rain comparison's), and the band of flows many such runs give, for the
#' largest validation flood and the ten largest. With effort thorough, a Bayesian calibration
#' gives the band from parameter uncertainty, leaving out the flow the calibration masked.
#'
#' It never recalibrates: it stops, naming [calibrate_site()], when `4_calibration` has not
#' been run. The runs are seeded, so the same model and settings give the same bands.
#'
#' @inheritParams check_record
#' @return A `pdm_input_uncertainty` list, invisibly: `settings`, `scenarios` (the 10%
#'   scenarios and their effect), `storm_band` (the band at the ten largest validation floods),
#'   `bayes` ([calibrate_bayes()], or `NULL`), `handoff` and `folder`.
#' @seealso [calibrate_site()], [diagnose_site()], [posterior_band()]
#' @export
#' @examples
#' \donttest{
#' file <- new_site(file.path(tempdir(), "uncertainty_example"), practice = TRUE)
#' settings <- read_site_settings(file)
#' settings$stop_after_checks <- FALSE
#' settings$effort <- "quick"
#' calibrate_site(settings)
#' uncertainty <- input_uncertainty(settings)
#' uncertainty$scenarios
#' }
input_uncertainty <- function(settings) {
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
  folder <- .calib_folder(s, "6_uncertainty")
  out <- function(name) .calib_out(folder, name)
  title <- sprintf("%s: input uncertainty", s$name)
  report <- .calib_report(folder, title, s)
  note <- report$note
  d <- .calib_data(s)
  forcing <- d$forcing
  flow <- d$flow
  p <- .calib_project(s)
  model <- p$model
  config <- p$config
  scoring <- .calib_scoring(s, d)
  cal_mask <- scoring$mask
  peak_tolerance <- scoring$peak_tolerance
  in_val <- forcing$time >= as.POSIXct(validation[1], tz = "UTC") &
    forcing$time <= as.POSIXct(validation[2], tz = "UTC")

  say("6. How errors in the rain and evaporation carry into the flow")
  state0 <- initial_state(model, 0.5)
  run_with <- function(rain_factor, pe_factor) {
    f <- forcing
    f$rain <- f$rain * rain_factor
    f$pet <- f$pet * pe_factor
    run_pdm(model, f[c("rain", "pet")], state0)$output$q_m3s
  }
  nse <- function(sim) {
    ok <- in_val & is.finite(flow) & is.finite(sim)
    1 - sum((sim[ok] - flow[ok])^2) / sum((flow[ok] - mean(flow[ok]))^2)
  }
  scenarios <- data.frame(
    scenario = c("as measured", "rain 10% lower", "rain 10% higher",
                 "evaporation 10% lower", "evaporation 10% higher"),
    rain = c(1, 0.9, 1.1, 1, 1), pet = c(1, 1, 1, 0.9, 1.1))
  sims <- lapply(seq_len(nrow(scenarios)), function(i) {
    run_with(scenarios$rain[i], scenarios$pet[i])
  })
  ok <- in_val & is.finite(flow)
  peak_at <- which(ok)[which.max(flow[ok])]
  scenarios$flow_volume_change_pct <- vapply(sims, function(q) {
    round(100 * (sum(q[ok]) / sum(sims[[1]][ok]) - 1), 1)
  }, numeric(1))
  scenarios$largest_peak_change_pct <- vapply(sims, function(q) {
    w <- max(1, peak_at - 48 / dt):min(length(q), peak_at + 48 / dt)
    round(100 * (max(q[w]) / max(sims[[1]][w]) - 1), 1)
  }, numeric(1))
  scenarios$validation_nse <- round(vapply(sims, nse, numeric(1)), 3)
  data.table::fwrite(scenarios, out("rain_and_evaporation_scenarios.csv"))
  .calib_png(out("largest_flood_with_rain_10pct_out.png"), function() {
    w <- max(1, peak_at - 72 / dt):min(length(flow), peak_at + 120 / dt)
    graphics::par(mar = c(4, 4.5, 2, 1))
    graphics::plot(forcing$time[w], flow[w], type = "l", lwd = 2, col = "#46525E",
                   ylim = c(0, max(c(flow[w], unlist(lapply(sims[1:3], `[`, w))),
                                   na.rm = TRUE)),
                   xlab = "", ylab = "Flow (m3/s)",
                   main = "The largest validation flood, with the rain 10% out")
    graphics::lines(forcing$time[w], sims[[1]][w], lwd = 3, col = "#1B6F80")
    graphics::lines(forcing$time[w], sims[[2]][w], lwd = 2, lty = 2, col = "#E3A51C")
    graphics::lines(forcing$time[w], sims[[3]][w], lwd = 2, lty = 2, col = "#B3261E")
    graphics::legend("topright", bty = "n",
                     c("Observed", "Model", "Rain 10% lower", "Rain 10% higher"),
                     col = c("#46525E", "#1B6F80", "#E3A51C", "#B3261E"),
                     lty = c(1, 1, 2, 2), lwd = c(2, 3, 2, 2))
  })
  up <- scenarios[scenarios$scenario == "rain 10% higher", ]
  note("## 6. Input uncertainty: how errors in the rain carry into the flow", "",
       "The calibrated model is run again with the rain, then the evaporation, 10% out. Rain",
       "errors of 10% are common: gauges catch less in wind and on hills, and one gauge can",
       "miss a storm entirely. Studies that separate the sources of error usually find the",
       "rain the largest.", "",
       sprintf("- Rain 10%% higher: flow volume %+.1f%%, the largest flood's peak %+.1f%%.",
               up$flow_volume_change_pct, up$largest_peak_change_pct),
       sprintf("- Validation NSE across the five scenarios: %.2f to %.2f.",
               min(scenarios$validation_nse), max(scenarios$validation_nse)), "",
       if (abs(up$largest_peak_change_pct) > 10) {
         paste("A 10% error in the rain moves the flood peak by more than 10%: the floods",
               "amplify rain errors. A forecast can be no more certain than its rain.")
       } else {
         "The peak moves by about as much as the rain, or less."
       }, "",
       "See rain_and_evaporation_scenarios.csv.", "")
  report$plot("largest_flood_with_rain_10pct_out.png",
              "The largest validation flood, with the rain 10% out")

  # Storm by storm: each storm's rain multiplied by its own random factor, as gauges err storm
  # by storm rather than all by the same amount. Many runs give a band of flows the rain allows.
  say("   The band of flows the rain's errors allow (%d runs)", plan$members)
  sd_log <- s$rain_error
  # A storm: a spell of rain with no dry gap of six hours or more inside it.
  wet <- which(forcing$rain > 0)
  storm <- cumsum(c(1L, diff(wet) > 6 / dt))
  # The ten largest floods of the validation years: the highest flows at least three days apart.
  largest_floods <- function(n = 10L, apart_h = 72) {
    rows <- which(in_val & is.finite(flow))
    chosen <- integer(0)
    for (r in rows[order(-flow[rows])]) {
      if (all(abs(chosen - r) > apart_h / dt)) chosen <- c(chosen, r)
      if (length(chosen) == n) break
    }
    chosen
  }
  top_rows <- largest_floods()
  around <- function(r) max(1, r - 24 / dt):min(nrow(forcing), r + 24 / dt)
  w_big <- max(1, peak_at - 72 / dt):min(length(flow), peak_at + 120 / dt)
  # Seeded, so the same model gives the same band; the session's random state is put back.
  members <- .with_seed(1L, lapply(seq_len(plan$members), function(i) {
    factor <- exp(stats::rnorm(max(storm), -sd_log^2 / 2, sd_log))
    f <- forcing[c("rain", "pet")]
    f$rain[wet] <- f$rain[wet] * factor[storm]
    q <- run_pdm(model, f, state0)$output$q_m3s
    list(peaks = vapply(top_rows, function(r) max(q[around(r)]), numeric(1)),
         largest = q[w_big])
  }))
  peaks <- do.call(rbind, lapply(members, `[[`, "peaks"))
  band_peaks <- apply(peaks, 2, stats::quantile, c(0.05, 0.5, 0.95))
  storm_table <- data.frame(
    flood = format(forcing$time[top_rows], "%d %b %Y"),
    observed_peak = round(flow[top_rows], 2),
    model_peak = round(vapply(top_rows, function(r) max(sims[[1]][around(r)]), numeric(1)),
                       2),
    band_low = round(band_peaks[1, ], 2), band_mid = round(band_peaks[2, ], 2),
    band_high = round(band_peaks[3, ], 2))
  storm_table$observed_within_band <- storm_table$observed_peak >= storm_table$band_low &
    storm_table$observed_peak <= storm_table$band_high
  data.table::fwrite(storm_table, out("rain_error_band_floods.csv"))
  largest <- do.call(cbind, lapply(members, `[[`, "largest"))
  band_big <- apply(largest, 1, stats::quantile, c(0.05, 0.5, 0.95))
  draw_band <- function(lo, mid, hi, title, label) {
    x <- forcing$time[w_big]
    graphics::par(mar = c(4, 4.5, 2, 1))
    graphics::plot(x, flow[w_big], type = "n", xlab = "", ylab = "Flow (m3/s)", main = title,
                   ylim = c(0, max(c(hi, flow[w_big]), na.rm = TRUE) * 1.05))
    graphics::polygon(c(x, rev(x)), c(lo, rev(hi)), border = NA,
                      col = grDevices::adjustcolor("#1B6F80", 0.25))
    graphics::lines(x, mid, lwd = 2, col = "#1B6F80")
    graphics::lines(x, flow[w_big], lwd = 2, col = "#46525E")
    graphics::legend("topright", bty = "n", c("Observed", "Middle of the band", label),
                     col = c("#46525E", "#1B6F80", grDevices::adjustcolor("#1B6F80", 0.25)),
                     lwd = c(2, 2, 10))
  }
  .calib_png(out("rain_error_band.png"), function() {
    draw_band(band_big[1, ], band_big[2, ], band_big[3, ],
              "The largest validation flood, with storm-by-storm rain errors",
              sprintf("90%% of runs, storms %.0f%% out", 100 * sd_log))
  })
  span <- round(100 * exp(c(-1.645, 1.645) * sd_log))
  note("### Storm-by-storm rain errors", "",
       sprintf(paste("Gauges do not err by the same amount in every storm. The model was run",
                     "%d times with each storm's rain multiplied by its own random factor, 90%%",
                     "of"), plan$members),
       sprintf("them between %d%% and %d%% of the measured rain (rain_error %.2f).", span[1],
               span[2], sd_log),
       sprintf(paste("- The observed peak falls within the band of the runs for %d of the %d",
                     "largest validation floods."), sum(storm_table$observed_within_band),
               nrow(storm_table)),
       sprintf("- For the largest, the runs' peaks span %.1f to %.1f m3/s; observed, %.1f.",
               storm_table$band_low[1], storm_table$band_high[1], storm_table$observed_peak[1]),
       "", "See rain_error_band_floods.csv.", "")
  report$plot("rain_error_band.png",
              "The largest validation flood, with storm-by-storm rain errors")

  # Parameter uncertainty (thorough effort): a Bayesian calibration gives not one set of
  # parameters but many, each as likely as the data allow, and a band of flows from them.
  bayes <- NULL
  coverage <- NULL
  if (plan$bayes) {
    say("   Parameter uncertainty: a Bayesian calibration")
    b <- .calib_bounds(config, s, forcing)
    to_cal_end <- forcing$time <= as.POSIXct(calibration[2], tz = "UTC")
    # The calibration's mask: flow known to be wrong leaves the likelihood. The peak tolerance
    # has no place in a likelihood, so this band is for the rated flow.
    bayes <- calibrate_bayes(config, forcing[to_cal_end, ], flow[to_cal_end], b$lower, b$upper,
                             generations = s$bayes_generations, warmup = b$warm,
                             log_scale = b$log_scale, mask = cal_mask$keep[to_cal_end])
    data.table::fwrite(bayes$summary, out("parameter_posterior.csv"))
    band <- posterior_band(bayes, forcing, draws = 100L)
    covered <- in_val & is.finite(flow)
    coverage <- mean(flow[covered] >= band$q05[covered] & flow[covered] <= band$q95[covered])
    .calib_png(out("parameter_uncertainty_band.png"), function() {
      draw_band(band$q05[w_big], band$q50[w_big], band$q95[w_big],
                "The largest validation flood, with parameter uncertainty",
                "90% of parameter sets")
    })
    unsettled <- bayes$summary$parameter[bayes$summary$rhat > 1.2]
    note("### Parameter uncertainty", "",
         paste("A Bayesian calibration finds every parameter set the calibration years allow,",
               "leaving out the flow the calibration masked."),
         if (!is.null(peak_tolerance)) {
           paste("- The peaks were tolerated within the rating's band in the calibration, but",
                 "a likelihood cannot take that, so this band is for the rated flow, not the",
                 "true flow.")
         },
         sprintf("- %.0f%% of the observed validation flow falls inside its 90%% band.",
                 100 * coverage),
         sprintf("- Parameters whose search had not settled (rhat above 1.2): %s.%s",
                 listed(unsettled),
                 if (length(unsettled)) {
                   sprintf(" Set bayes_generations above %d and run again.",
                           s$bayes_generations)
                 } else ""),
         "", "See parameter_posterior.csv.", "")
    report$plot("parameter_uncertainty_band.png",
                "The largest validation flood, with parameter uncertainty")
  }

  headline <- sprintf(paste("rain 10%% higher moves the largest peak %+.1f%%; observed peak",
                            "within the rain's band for %d of %d floods"),
                      up$largest_peak_change_pct, sum(storm_table$observed_within_band),
                      nrow(storm_table))
  handoff <- .calib_finish(
    s, "6_uncertainty", "input_uncertainty", headline,
    list(rain_error = sd_log,
         rain_10pct_higher = list(volume_change_pct = up$flow_volume_change_pct,
                                  largest_peak_change_pct = up$largest_peak_change_pct),
         storm_band = list(members = plan$members,
                           floods = nrow(storm_table),
                           observed_within = sum(storm_table$observed_within_band),
                           file = "tables/rain_error_band_floods.csv"),
         parameter_band = if (!is.null(bayes)) {
           list(coverage = coverage, file = "tables/parameter_posterior.csv")
         }),
    report, title, read = c("1_rain", "4_calibration"))
  say("Written to %s. Read report.html (or summary.md).", normalizePath(folder))
  invisible(structure(list(settings = s, scenarios = scenarios, storm_band = storm_table,
                           bayes = bayes, handoff = handoff, folder = folder),
                      class = "pdm_input_uncertainty"))
}

#' @export
print.pdm_input_uncertainty <- function(x, ...) {
  cat("Input uncertainty for ", x$settings$name, ", in ", x$folder, "\n", sep = "")
  cat("  ", x$handoff$module$headline, "\n", sep = "")
  invisible(x)
}
