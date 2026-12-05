# ============================================================ #
# Tool:         rain_stage_decide
# Description:  The rain comparison's third stage: the ranking, the series recommended, what
#               each gauge adds, the radar by season, where the balance fails and the
#               hand-off to calibration. Moved from inst/scripts/compare_rain.R unchanged
#               (compare-rain-entry-design.md)
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-11-30
# Tier:         1
# Inputs:       The settings and the earlier stages' results, by name (.rain_stage_inputs)
# Outputs:      This stage's results, by name (.rain_stage_outputs)
# Dependencies: data.table, stats, graphics, grDevices
# ============================================================ #

# The third stage of compare_rain(): the decisions, and handoff.yml.
.rain_stage_decide <- function(ctx) {
  list2env(ctx, environment())

  # ---- The ranking ---------------------------------------------------------------------------

  # One row per series, every measure side by side.
  rs <- response$summary[match(names_r, response$summary$gauge), ]
  ranking <- data.frame(
    rain = names_r,
    missing_pct = round(missing_pct, 2),
    rain_mm_per_year = balance$rain_mm_per_year,
    runoff_ratio = balance$runoff_ratio,
    loss_over_pet = balance$loss_over_pet,
    balance_problem = balance$balance_problem,
    flagged_years = balance$flagged_years,
    double_mass_bend_pct = bend_pct,
    response_r = round(rs$r, 3),
    lag_h = rs$lag_h,
    event_wins = rs$event_wins,
    storm_size_r = round(rs$size_r, 3),
    dry_events = rs$dry_events,
    missed_events_pct = flood_table$missed_pct,
    event_ratio_spread = flood_table$ratio_spread,
    # Not ranked: a warning only, since a swing is a fault to look into, not a scale.
    year_swing_pct = unname(year_swing)
  )

  # Two measures are set against the other series, since a catchment's true rain is never known:
  # how far a series' total sits from the median of all the series, and its lag from their median.
  # Each measure ranks the series and the overall rank is the mean. How sure is the order? The
  # events are drawn again at random, with replacement, 200 times, and the event measures scored
  # on each; the whole-record measures are kept. A series' range is the places it took in 90% of
  # the draws; series whose ranges overlap the leader's cannot be told apart from it on this
  # record. (.rain_rank(), R/rain_ranking.R.)
  draws <- 200
  ranking <- .rain_rank(ranking, response$events, nrow(floods), function(k) {
    m_k <- missed_matrix(k)
    list(missed_pct = missed_share_pct(m_k), ratio_spread = ratio_spread_of(k, m_k))
  }, draws)
  data.table::fwrite(ranking, .rain_out(output_folder, "rain_ranking.csv"))

  # Plain-English warnings for each series.
  warnings_for <- function(i) {
    .rain_warnings(ranking[i, ], missed_share, year_swing_where)
  }
  lags <- stats::setNames(ranking$lag_h, ranking$rain)
  best <- ranking$rain[1]

  # ---- Recommended for PDM calibration -----------------------------------------------------

  # Up to three catchment averages, in the ranking's order, each not a near-copy of one chosen
  # before it (series correlated above 0.995 step by step, with totals within 2%, would give the
  # model the same rain); and the best radar-based one, if not among them, when its range of
  # places reaches the leader's. Single gauges are left out: a catchment average almost always
  # serves the model better, and a gauge that ranks well is better used to check an average.
  # And the catchment average that missed fewest storms, if none chosen so far missed as few:
  # the model cannot make an event it was given no rain for, whatever the ranking says. Its
  # misses are counted with every series scaled to the same total, so a series that reads high
  # does not win this for that alone; one that fails the balance is said so. The rain_error for
  # each comes from the weights where they were worked out; a radar-based series has none of its
  # own, so the first gauge average's is the place to start. (.rain_recommend().)
  chosen_series <- .rain_recommend(ranking, rains, common, names(built),
                                           flood_table$missed_pct, flood_table$missed_pct_90,
                                           names_r, if (weights_done) weights_table)
  recommended <- chosen_series$recommended
  averages_ranked <- chosen_series$averages_ranked
  fallback_error <- chosen_series$fallback_error
  data.table::fwrite(recommended, .rain_out(output_folder, "recommended_for_calibration.csv"))

  # ---- What each gauge adds ----------------------------------------------------------------

  # Each gauge-only average recommended for calibration (or, if only radar merges are, the
  # best-ranked gauge-only average), rebuilt without each of its gauges in turn and scored as
  # the full one is: the runoff ratio, the quick-response correlation, the
  # events missed. A gauge the average follows the river better without is one to check. The
  # radar merges are not rebuilt: each would read the radar at every step again.
  influence <- NULL
  influence_skipped <- character(0)
  influence_seconds <- NA_real_
  influence_note <- NULL
  if (isTRUE(drop_one_gauge) && length(gauge_names) >= 2) {
    started_influence <- Sys.time()
    # The gauges as compared, cut to the stretch every series covers. A weighted average is
    # rebuilt from its weights renormalised over the gauges left; kriging and the multiquadric's
    # leave-one-out shape need three gauges or more, so four before one is dropped. With only
    # radar merges recommended, the best-ranked gauge-only average stands in: the radar merges
    # rest on the gauges too, and a faulty gauge is likeliest to show there. A rebuild that fails
    # is left out, not allowed to stop the comparison.
    dropped <- .rain_influence(
      rains, gauge_names, weights, recommended$series, ranking$rain, names(built), flow, floods,
      flood_median_rain, step_hours, area_km2, missed_share, missed_min_mm,
      located = if (exists("located", inherits = FALSE)) located,
      cell_grid = if (exists("located", inherits = FALSE)) cell_grid, mask = if (exists("located", inherits = FALSE)) mask,
      variogram = if (exists("rain_variogram", inherits = FALSE)) rain_variogram,
      boundary = if (have_positions) boundary, gauges = if (have_positions) gauges, say = say)
    influence <- dropped$influence
    influence_skipped <- dropped$skipped
    influence_seconds <- as.numeric(difftime(Sys.time(), started_influence, units = "secs"))
    if (!is.null(dropped$note)) {
      influence_note <- dropped$note
      say("  %s", influence_note)
    }
    if (!is.null(influence) && nrow(influence)) {
      data.table::fwrite(influence, .rain_out(output_folder, "drop_one_gauge.csv"))
      say("  %s, in %.0f s", paste(sprintf("%s %s %s", influence$gauge, influence$verdict,
                                           influence$average), collapse = "; "),
          influence_seconds)

      # HOW TO READ drop_one_gauge.png: inst/notes/rain_comparison_plots.R
      png_of("drop_one_gauge.png", function() {
        ms <- unique(influence$average)
        graphics::par(mfrow = c(1, length(ms)), mar = c(4.5, 8, 2.5, 1))
        lim <- range(c(-0.02, 0.02, influence$d_response_r), na.rm = TRUE)
        for (m in ms) {
          d <- influence[influence$average == m, ]
          d <- d[order(d$d_response_r), ]
          out <- if (!is.null(d$km_outside)) d$km_outside > 0 else rep(FALSE, nrow(d))
          graphics::plot(d$d_response_r, seq_len(nrow(d)), xlim = lim, yaxt = "n",
                         pch = ifelse(out, 19, 1), col = ifelse(d$verdict == "harms",
                                                                "#B3261E", "#1B6F80"),
                         xlab = "Change in correlation without the gauge", ylab = "",
                         main = m)
          graphics::axis(2, at = seq_len(nrow(d)), labels = d$gauge, las = 1)
          graphics::abline(v = 0, lty = 2, col = "grey50")
        }
      })
    }
  }

  # ---- Radar by season ------------------------------------------------------------------------

  # Why the raw radar sits apart from the gauges, if it does: the radar under-reading winter rain
  # (beam height, the bright band), the gauges under-catching it (wind), a level offset all year,
  # or steps missing. Judged on the radar over each gauge against the gauge where the daily files
  # were read, otherwise on the catchment, against the best-ranked gauge average; with the events'
  # rain by season beside it.
  radar_season <- NULL
  radar_names <- c("h19", "h19_bias", "h19_season", "multiquadric_h19", "ked_h19")
  season_reference <- setdiff(averages_ranked, radar_names)[1]
  if ("h19" %in% names_r && !is.na(season_reference)) {
    say("Radar by season")
    radar_season <- .rain_radar_season(rains, season_reference,
                                               if (radar_done) pairs_rg, grid$time, step_hours,
                                               floods, event_rain)
    data.table::fwrite(radar_season$seasons, .rain_out(output_folder, "radar_by_season.csv"))
    data.table::fwrite(radar_season$monthly, .rain_out(output_folder, "radar_by_month.csv"))
    say("  radar: %s", radar_season$verdict)
  }

  # ---- 8. Where the balance fails ------------------------------------------------------------

  say("Where the balance fails")
  # The plots of this section are drawn afresh, or not at all: none is left from an earlier run.
  unlink(.rain_out(output_folder, c("record_curves.png", "balance_years.png",
                                    "flood_ratio_vs_rain.png", "candidate_band.png")))
  # The balance is worked out for the series recommended first. The rain's spread is taken over
  # the catchment averages, not the single gauges, which differ from each other for good reason.
  reference_rain <- recommended$series[1]
  spread_series <- unique(c(reference_rain, intersect(names_r, names(built))))

  # The rating: what the rating module found, read from 2_rating/handoff.yml beside this folder
  # (review_rating()). For one release rain.yml may still give the rating's settings: then the
  # rating module runs here, on this run's flow and with the reference rain for the dry steps,
  # into 2_rating, and the balance reads its results as they stand.
  rating_folder <- file.path(dirname(output_folder), "2_rating")
  rating_core <- NULL
  if (!is.null(stage_file) || !is.null(flow_station_wiski) || !is.null(gaugings_file) ||
        !is.null(ratings_file)) {
    message("rain.yml gives the rating's settings. They belong in rating.yml now, for ",
            "review_rating(); rain.yml takes them until pdmS7 0.74.0. This run reviews the ",
            "rating into ", rating_folder, ".")
    given <- mget(.rating_keys_in_rain, envir = environment())
    rating_settings <- .check_rating_settings(
      c(list(data_folder = data_folder, output_folder = rating_folder, flow_file = flow_file,
             step_hours = step_hours, period_from = period_from, period_to = period_to),
        given[!vapply(given, is.null, logical(1))]),
      file = NULL, mtime = NULL, home = NULL)
    dir.create(rating_folder, showWarnings = FALSE)
    say("The rating, into %s", rating_folder)
    rating_core <- .rating_core(rating_settings, grid$time, flow, rains[[reference_rain]], say,
                                report)
    .rating_finish(rating_core, rating_settings, grid$time, report, say)
  }
  rating <- .rating_read_handoff(rating_folder, grid$time, step_hours)
  if (!is.null(rating_core)) {
    # Run here: the results as they stand, not as read back from the files.
    rating$record <- if (!is.null(rating_core$record_check)) {
      .diagnosis_record(rating_core$record_check)
    }
    rating$limbs <- rating_core$gaugings_vs_rating
    rating$band <- rating_core$band
    rating$band_share <- rating_core$rating_band_share
    rating$candidate_flow <- rating_core$candidate_flow
    rating$stage <- rating_core$stage
    off <- if (!is.null(rating_core$record_check)) rating_core$record_check$off_curve
    rating$mask <- if (!is.null(off) && nrow(off)) {
      data.frame(from = off$start, to = off$end, reason = "flow off the applied rating")
    }
    from_band <- .rain_handoff_band(rating_core$band_curve, rating_core$band_label)
    rating$rating_band <- from_band$band
    rating$rating_band_source <- from_band$source
  }
  record_check <- rating$record
  gaugings_vs_rating <- rating$limbs
  rating_band_share <- rating$band_share

  # The record's highest stage against the stage at the largest event's peak. A stage far above
  # every event found, at a time no event peaked, is more often a spike in the stage record
  # than an event: it then inflates the flow said to come from above the rating's top.
  stage_note <- .rain_stage_note(rating$stage, floods, grid$time)

  diagnosis <- balance_diagnosis(grid$time,
                                 flow,
                                 rains[spread_series],
                                 pe,
                                 area_km2,
                                 floods,
                                 reference = reference_rain,
                                 water_year_start = year_start_month,
                                 record_check = record_check)
  data.table::fwrite(diagnosis$suspects, .rain_out(output_folder, "balance_diagnosis.csv"))
  data.table::fwrite(diagnosis$gap, .rain_out(output_folder, "balance_gap.csv"))
  data.table::fwrite(diagnosis$floods, .rain_out(output_folder, "balance_floods.csv"))

  # The balance again, on the flow the candidate rating gives from the stage.
  candidate_gap <- NULL
  if (!is.null(rating$candidate_flow)) {
    candidate_gap <- balance_diagnosis(grid$time,
                                       rating$candidate_flow,
                                       rains[spread_series],
                                       pe,
                                       area_km2,
                                       floods,
                                       reference = reference_rain,
                                       water_year_start = year_start_month)$gap
    data.table::fwrite(rbind(cbind(flow = "archived", diagnosis$gap),
                             cbind(flow = "candidate rating", candidate_gap)),
                       .rain_out(output_folder, "balance_with_candidate.csv"))
  }

  # With the candidate's band, the diagnosis again: the rating's own uncertainty joins the
  # flow's bound.
  if (!is.null(rating_band_share)) {
    diagnosis <- balance_diagnosis(grid$time,
                                   flow,
                                   rains[spread_series],
                                   pe,
                                   area_km2,
                                   floods,
                                   reference = reference_rain,
                                   water_year_start = year_start_month,
                                   record_check = record_check,
                                   rating_band = rating_band_share)
    data.table::fwrite(diagnosis$suspects, .rain_out(output_folder, "balance_diagnosis.csv"))
    data.table::fwrite(diagnosis$gap, .rain_out(output_folder, "balance_gap.csv"))
  }

  # Whether the rating needs more work, and which, with the balance's view added to the rating
  # module's: a candidate rating from the gaugings, more gaugings, a question for the
  # hydrometry team, or nothing. The band, where there is one, decides whether to refit.
  follow_up <- rating_follow_up(diagnosis,
                                record_check = record_check,
                                gaugings = gaugings_vs_rating,
                                band = rating$band)
  data.table::fwrite(follow_up$findings, .rain_out(output_folder, "rating_follow_up.csv"))
  say("  rating: %s", follow_up$verdict)

  # HOW TO READ balance_years.png: inst/notes/rain_comparison_plots.R
  if (diagnosis$gap$kind != "not assessed") png_of("balance_years.png", function() {
    y <- diagnosis$years[diagnosis$years$complete >= 0.9, ]
    graphics::par(mar = c(4, 4.5, 2, 1))
    k <- seq_len(nrow(y))
    span_mm <- range(y$flow_mm, y$flow_low_mm, y$flow_high_mm, na.rm = TRUE)
    graphics::plot(k,
                   y$flow_mm,
                   xlim = c(0.5, length(k) + 0.5),
                   ylim = span_mm + c(-0.1, 0.1) * diff(span_mm),
                   xaxt = "n",
                   pch = 19,
                   col = "#1B6F80",
                   xlab = "",
                   ylab = "Flow, mm",
                   main = sprintf("Flow each %s against the range Fu's curve allows (%s)",
                                  year_word, reference_rain))
    graphics::segments(k, y$flow_low_mm, k, y$flow_high_mm, lwd = 8, col = "grey80")
    graphics::points(k, y$flow_mm, pch = 19, col = "#1B6F80")
    graphics::axis(1, at = k, labels = y$period)
  })

  # HOW TO READ flood_ratio_vs_rain.png: inst/notes/rain_comparison_plots.R
  png_of("flood_ratio_vs_rain.png", function() {
    f <- diagnosis$floods[is.finite(diagnosis$floods$runoff_ratio) &
                            diagnosis$floods$runoff_ratio > 0 & diagnosis$floods$rain_mm > 0, ]
    if (!nrow(f)) return(invisible())
    above <- f$above_top %in% TRUE
    graphics::par(mar = c(4.5, 4.5, 2, 1))
    graphics::plot(f$rain_mm,
                   f$runoff_ratio,
                   log = "xy",
                   pch = ifelse(above, 19, 1),
                   col = ifelse(above, "#B3261E", "#1B6F80"),
                   xlab = "Event rain, mm",
                   ylab = "Runoff ratio (quick flow / rain)",
                   main = sprintf("Event runoff ratios against rain (%s)", reference_rain))
    below <- !above
    if (sum(below) >= 3) {
      fit <- stats::lm(log(runoff_ratio) ~ log(rain_mm), data = f[below, ])
      r <- exp(seq(log(min(f$rain_mm)), log(max(f$rain_mm)), length.out = 50))
      graphics::lines(r, exp(stats::predict(fit, newdata = data.frame(rain_mm = r))),
                      col = "grey40")
    }
    graphics::legend("topleft",
                     bty = "n",
                     cex = 0.8,
                     c("Peak below the top of the rating", "Peak above it", "Fitted to those below"),
                     pch = c(1, 19, NA),
                     lty = c(NA, NA, 1),
                     col = c("#1B6F80", "#B3261E", "grey40"))
  })


  # ---- The hand-off to calibration -----------------------------------------------------------

  # handoff.yml: the series recommended, in order, the first to calibrate on; its
  # rain error; and what a calibration on it should know. A site's site.yml names this folder
  # (rain_comparison:) and calibrate_site.R reads it, repeating the warnings at its start.
  # The rainfall factor: whether calibration should search it, and over what range, from the
  # balance and the rain evidence (fc-bounds-design.md). The site's settings take it with
  # rainfall_factor: auto, or choices: auto.
  fc_choice <- fc_range(diagnosis)
  handoff_warnings <- c(
    {
      i_first <- match(recommended$series[1], ranking$rain)
      w <- warnings_for(i_first)
      if (length(w)) sprintf("%s, the series to calibrate on: %s.", recommended$series[1],
                             paste(w, collapse = "; "))
    },
    if (diagnosis$gap$kind %in% c("deficit", "excess")) {
      likely <- diagnosis$suspects$suspect[diagnosis$suspects$verdict == "likely"]
      sprintf(paste("The water balance does not close: %s %s of %.0f mm a year%s. A rainfall",
                    "factor may stand in for it in calibration; read the balance first."),
              if (diagnosis$gap$kind == "excess") "an" else "a", diagnosis$gap$kind,
              abs(diagnosis$gap$gap_mm),
              if (length(likely)) paste0(", most likely ", paste(likely, collapse = " or ")) else "")
    },
    if (isTRUE(follow_up$action_needed)) {
      sprintf("Rating: %s. %s", follow_up$verdict, follow_up$why)
    },
    if (!is.null(clocks)) {
      out <- clocks[!clocks$verdict %in% c("in step", "not enough rain"), ]
      if (nrow(out)) sprintf("Gauge %s's clock: %s. %s", out$gauge, out$verdict, out$why)
    },
    if (!is.null(influence) && any(influence$verdict == "harms" &
                                     influence$average == recommended$series[1])) {
      h <- influence[influence$verdict == "harms" & influence$average == recommended$series[1], ]
      sprintf(paste("%s, the series to calibrate on, follows the river better without %s:",
                    "check %s before calibrating, or rebuild the average without it."),
              recommended$series[1], toString(h$gauge),
              if (nrow(h) == 1) "that gauge" else "those gauges")
    },
    if (diagnosis$gap$kind %in% c("deficit", "excess") &&
        isTRUE(is.finite(diagnosis$gap$area_low_km2))) {
      near <- if (diagnosis$gap$kind == "deficit") diagnosis$gap$area_high_km2 else
        diagnosis$gap$area_low_km2
      if (abs(near / area_km2 - 1) <= 0.25) {
        sprintf(paste("The balance would close on a catchment of %.1f to %.1f km2 against the",
                      "%.1f km2 given: check the boundary and the geology, as groundwater",
                      "crossing it would also explain the gap."),
                diagnosis$gap$area_low_km2, diagnosis$gap$area_high_km2, area_km2)
      }
    },
    if (!is.null(pet_qc) && !pet_qc$verdict %in% c("in line", "not assessed")) {
      sprintf(paste("PET: %s. %s The water balance and the rainfall factor rest on it: check the",
                    "PET before reading either."), pet_qc$verdict, pet_qc$why)
    },
    if (flow_qc$verdict %in% c("flags gather at the peaks", "flags gather in some years")) {
      sprintf(paste("Flow quality codes: %s. %s Leave flagged flow out of calibration with",
                    "mask_quality in site.yml if it is wrong, not merely doubted."),
              flow_qc$verdict, flow_qc$why)
    },
    if (isTRUE(fc_choice$review)) {
      sprintf("Rainfall factor, for review: %s.", fc_choice$reason)
    },
    if ("h19_season" %in% recommended$series && !is.null(factor_test) &&
        factor_test$verdict != "the factors hold") {
      sprintf("h19_season's monthly factors, out of sample: %s. %s", factor_test$verdict,
              factor_test$why)
    })
  handoff_error <- recommended$rain_error[1]
  if (!is.finite(handoff_error)) handoff_error <- fallback_error
  # The mask: periods a calibration on the first series should leave out, never for being high.
  # The events that series missed (the model cannot make an event it was given no rain for), from
  # the start of the rain to the end of the flow; and the flow off the applied rating, from the
  # record check. Flow above the top of the rating is uncertain, not wrong, and is not masked.
  handoff_mask <- .rain_handoff_mask(
    recommended$series[1], missed_all$missed[, match(recommended$series[1], names_r)], floods,
    grid$time, rating$mask)
  # The rating's band, as shares of the flow, for the peak tolerance: the candidate rating's band
  # from the gaugings, the best estimate here of how far the rated flow may be from the true flow.
  handoff_band <- rating$rating_band
  handoff_band_source <- rating$rating_band_source
  write_calibration_inputs(file.path(output_folder, "handoff.yml"),
                           rain = stats::setNames(recommended$file, recommended$series),
                           period = c(period_from, period_to),
                           step_hours = step_hours,
                           rain_error = if (length(handoff_error) == 1) handoff_error else NA,
                           warnings = as.character(handoff_warnings),
                           made_by = sprintf("compare_rain.R, pdmS7 %s",
                                             utils::packageVersion("pdmS7")),
                           mask = handoff_mask,
                           rating_band = handoff_band,
                           rating_band_source = handoff_band_source,
                           rainfall_factor = fc_choice,
                           module = .module_record("1_rain", sprintf(
                             "%s recommended; %d warning%s", recommended$series[1],
                             length(handoff_warnings),
                             if (length(handoff_warnings) == 1) "" else "s"),
                             catchment = dirname(output_folder),
                             read = if (!is.null(rating)) "2_rating"))

  # The ranking and the weights in the console too.
  print(ranking[, c("rain", "mean_rank", "runoff_ratio", "total_apart_pct", "response_r",
                    "lag_h", "event_wins", "missed_events_pct", "event_ratio_spread")],
        row.names = FALSE)
  if (weights_done) {
    print(weights_table[, c("rain", "source", "effective_gauges", "error_factor",
                            "suggested_rain_error")],
          row.names = FALSE)
  }


  mget(intersect(.rain_stage_outputs$decide, ls()), envir = environment())
}
