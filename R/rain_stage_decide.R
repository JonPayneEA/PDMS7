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

  # The flow record checked with reach.rate, where stage is given: read from stage_file, or
  # downloaded there with reach.io when missing and flow_station_wiski is set.
  record_check <- NULL
  gaugings_vs_rating <- NULL
  stage <- NULL
  gaugings <- NULL
  ratings <- NULL
  in_force <- NULL
  # With only the WISKI ID, the stage is kept as stage_<id>.csv in data_folder: downloaded the
  # first time, read from there after.
  if (is.null(stage_file) && !is.null(flow_station_wiski)) {
    stage_file <- paste0("stage_", flow_station_wiski, ".csv")
  }
  # The gaugings and the ratings: a file name in data_folder, a data frame as exported, or one
  # reach.rate has already read (it has the columns reach.rate gives).
  read_or_take <- function(x, read, made_by_read) {
    .rain_read_or_take(x, read, made_by_read, data_folder)
  }
  record_skip <- .rain_record_skip(stage_file, step_hours,
                                           requireNamespace("reach.rate", quietly = TRUE))
  if (is.null(record_skip)) {
    stage_path <- here(stage_file)
    if (!file.exists(stage_path) && !is.null(flow_station_wiski)) {
      if (!requireNamespace("reach.io", quietly = TRUE)) {
        stop("Downloading the stage needs the reach.io package: ",
             "remotes::install_github(\"JonPayneEA/reach.io\").",
             call. = FALSE)
      }
      # The station's 15-minute level measure, the qualified one first; a year at a time, each
      # request after a pause, as the EA asks.
      .rain_download_stage(
        flow_station_wiski, stage_path, period_from, period_to,
        find = function(id) {
          Sys.sleep(1)
          reach.io::find_stations(wiski_ids = id)
        },
        chunks = reach.io::make_date_chunks,
        fetch = function(measure, from, to) {
          Sys.sleep(1)
          reach.io::fetch_readings(measure, from, to)
        },
        say = say)
    }
    if (!file.exists(stage_path)) {
      stop("Cannot find ", stage_path, ". Set flow_station_wiski to download it.", call. = FALSE)
    }
    stage_series <- read_hydro_series(stage_path)
    stage <- stage_series$value[match(as.numeric(grid$time), as.numeric(stage_series$time))]

    # The gaugings, and the rating's top from the highest of them unless top_stage_m is set.
    if (!is.null(gaugings_file)) {
      gaugings <- read_or_take(gaugings_file,
                               function(x) reach.rate::read_gaugings(x, quiet = TRUE),
                               c("stage_m", "discharge_cms", "station_id"))
      gaugings <- .rain_gaugings(gaugings, gauging_station_id)
    }
    top_stage <- if (!is.null(top_stage_m)) {
      top_stage_m
    } else if (!is.null(gaugings)) {
      max(gaugings$stage_m)
    }

    # The station's ratings, and the gaugings against the one in force (the one starting last).
    if (!is.null(ratings_file)) {
      limbs <- read_or_take(ratings_file,
                            reach.rate::read_operational_ratings,
                            c("rating_key", "lower_level", "upper_level", "C", "a", "n"))
      if (!is.null(rating_station_id)) limbs <- limbs[limbs$station_id %in% rating_station_id, ]
      if (!nrow(limbs)) {
        stop("No ratings for station ", rating_station_id, " in ratings_file.",
             call. = FALSE)
      }
      ratings <- reach.rate::operational_rating_tables(limbs)
      if (!length(ratings$tables)) {
        stop("None of the station's ratings in ratings_file could be built.", call. = FALSE)
      }
      if (!is.null(gaugings)) {
        in_force <- .rain_in_force(limbs, ratings$tables)
        compared <- reach.rate::compare_gaugings_to_rating(ratings$tables[[in_force]], gaugings)
        gaugings_vs_rating <- as.data.frame(compared$limbs)
        gaugings_vs_rating$rating <- in_force
        data.table::fwrite(compared$gaugings[, c("observation_time", "stage_m", "discharge_cms",
                                     "discharge_predicted_cms", "residual_pct", "within_tol")],
               .rain_out(output_folder, "gaugings_vs_rating.csv"))
      }
    }

    # Dry steps: no more than dry_rain_mm over the last dry_hours of the reference rain.
    dry <- .rain_dry_steps(rains[[reference_rain]], step_hours, dry_hours, dry_rain_mm)

    record <- data.frame(time = grid$time,
                         stage_m = stage,
                         discharge_cms = ifelse(is.finite(flow) & flow >= 0, flow, NA_real_))
    record_check <- tryCatch(
      reach.rate::check_flow_record(record,
                                    top_stage_m = top_stage,
                                    bankfull_stage_m = bankfull_stage_m,
                                    stage_uncertainty_m = stage_uncertainty_m,
                                    dry = dry,
                                    ratings = ratings),
      error = function(e) {
        record_skip <<- conditionMessage(e)
        NULL
      })
    if (!is.null(record_check)) {
      checks <- as.data.frame(reach.rate::assessment_checks(record_check$assessment))
      data.table::fwrite(checks[, c("check_id", "status", "message")],
             .rain_out(output_folder, "record_checks.csv"))
      data.table::fwrite(record_check$periods, .rain_out(output_folder, "record_periods.csv"))
      data.table::fwrite(record_check$revisions, .rain_out(output_folder, "record_revisions.csv"))
      data.table::fwrite(record_check$off_curve, .rain_out(output_folder, "record_off_curve.csv"))

      # HOW TO READ record_curves.png: inst/notes/rain_comparison_plots.R
      if (nrow(record_check$periods) > 1 || nrow(record_check$off_curve) > 0) {
        png_of("record_curves.png", function() print(ggplot2::autoplot(record_check)))
      }
    }
  }

  # The record's highest stage against the stage at the largest event's peak. A stage far above
  # every event found, at a time no event peaked, is more often a spike in the stage record
  # than an event: it then inflates the flow said to come from above the rating's top.
  stage_note <- .rain_stage_note(stage, floods, grid$time)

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

  # Whether the rating needs more work, and which: a candidate rating from the gaugings, more
  # gaugings, a question for the hydrometry team, or nothing.
  follow_up <- rating_follow_up(diagnosis,
                                record_check = record_check,
                                gaugings = gaugings_vs_rating)
  data.table::fwrite(follow_up$findings, .rain_out(output_folder, "rating_follow_up.csv"))
  say("  rating: %s", follow_up$verdict)

  # The candidate rating: fitted from the gaugings at the breakpoints of the rating in force (as
  # many as the gaugings span), so the two compare limb by limb; assessed, exported and written
  # up for review in candidate_rating/; and, with stage, the balance worked out again on the
  # flow it gives. It is evidence for the team who own the rating, not a replacement.
  candidate <- NULL
  candidate_gap <- NULL
  rating_band_share <- NULL
  band <- NULL
  band_curve <- NULL
  band_source <- NULL
  band_label <- NULL
  structure_range <- NULL
  candidate_compared <- NULL
  candidate_note <- NULL
  candidate_folder <- file.path(output_folder, "candidate_rating")
  want_candidate <- switch(candidate_rating,
                           auto = follow_up$verdict == "fit a candidate rating",
                           always = TRUE,
                           never = FALSE,
                           stop("candidate_rating must be \"auto\", \"always\" or \"never\".",
                                call. = FALSE))
  candidate_skip <- if (!want_candidate) {
    if (candidate_rating == "never") {
      "candidate_rating is \"never\""
    } else {
      "the gaugings do not call for one"
    }
  } else if (is.null(gaugings)) {
    "it needs gaugings_file, and stage (stage_file or flow_station_wiski) for the check that reads it"
  }
  if (is.null(candidate_skip)) {
    say("  fitting a candidate rating from %d gaugings", nrow(gaugings))
    dir.create(candidate_folder, showWarnings = FALSE)
    # reach.rate's rating_uncertainty() gives the band source by source; an older reach.rate
    # has only the bootstrap.
    has_e2 <- exists("rating_uncertainty", envir = asNamespace("reach.rate"), inherits = FALSE)
    in_force_table <- if (!is.null(in_force)) ratings$tables[[in_force]]
    breaks <- if (!is.null(in_force_table)) {
      b <- sort(in_force_table@table$lower_level)[-1]
      b[b > min(gaugings$stage_m) & b < max(gaugings$stage_m)]
    }
    # The fit's own warnings (a limb's bootstrap draws that failed, say) go to the report.
    note_warning <- function(w) {
      candidate_note <<- c(candidate_note, sub("\\s+$", "", conditionMessage(w)))
      invokeRestart("muffleWarning")
    }
    candidate <- withCallingHandlers(
      tryCatch(
        reach.rate::fit_rating(gaugings,
                               controls = if (length(breaks)) breaks,
                               breakpoint_origin = "existing_rating",
                               n_boot = if (has_e2) 0L else candidate_boot,
                               seed = 1,
                               quiet = TRUE),
        error = function(e) {
          # Too few gaugings on some limb: one limb over them all, said so in the report.
          candidate_note <<- c(candidate_note,
                               sprintf(paste("The rating in force's breakpoints (%s m) could not",
                                             "be fitted (%s), so the candidate has one limb."),
                                       toString(round(breaks, 3)), conditionMessage(e)))
          reach.rate::fit_rating(gaugings,
                                 n_boot = if (has_e2) 0L else candidate_boot,
                                 seed = 1,
                                 quiet = TRUE)
        }),
      warning = note_warning)
    candidate_assessment <- reach.rate::assess_rating(candidate)
    reach.rate::export_rating(candidate,
                              candidate_assessment,
                              file.path(candidate_folder, "export"),
                              overwrite = TRUE)
    # The review page needs rmarkdown, knitr and pandoc; without them the export still stands.
    if (requireNamespace("rmarkdown", quietly = TRUE) &&
          requireNamespace("knitr", quietly = TRUE) && rmarkdown::pandoc_available()) {
      reach.rate::rating_report(candidate,
                                candidate_assessment,
                                path = file.path(candidate_folder, "rating_report.html"),
                                title = "Candidate rating from the gaugings",
                                overwrite = TRUE)
    } else {
      candidate_note <- c(candidate_note,
                          paste("The review page needs rmarkdown, knitr and pandoc; install",
                                "them to have rating_report.html written."))
    }
    if (!is.null(in_force_table)) {
      candidate_compared <- reach.rate::compare_ratings(in_force_table, candidate)
      data.table::fwrite(candidate_compared$discharge, file.path(candidate_folder, "candidate_vs_in_force.csv"))
    }
    # The balance again, on the flow the candidate gives from the stage.
    if (!is.null(stage)) {
      has_stage <- is.finite(stage)
      candidate_flow <- rep(NA_real_, length(stage))
      # Stages beyond the gaugings are extrapolated: said in the report, not left as a warning.
      candidate_flow[has_stage] <- withCallingHandlers(
        logger::with_log_threshold(
          reach.rate::apply_rating(candidate, data.frame(stage = stage[has_stage]))$discharge,
          threshold = logger::WARN),
        warning = function(w) {
          candidate_note <<- c(candidate_note, sub("\\s+$", "", conditionMessage(w)))
          invokeRestart("muffleWarning")
        })
      candidate_gap <- balance_diagnosis(grid$time,
                                         candidate_flow,
                                         rains[spread_series],
                                         pe,
                                         area_km2,
                                         floods,
                                         reference = reference_rain,
                                         water_year_start = year_start_month)$gap
      data.table::fwrite(rbind(cbind(flow = "archived", diagnosis$gap),
                   cbind(flow = "candidate rating", candidate_gap)),
             file.path(candidate_folder, "balance_with_candidate.csv"))
    }

    # The candidate's band, at each stage the record reaches (or, without stage, every centimetre
    # the gaugings span), with the steps at each: the combined band (sampling and the shared
    # gauging error) where gauging_uncertainty is given, the sampling band where it is not.
    # Neither has stage error in it, so it is a lower bound.
    lims <- NULL
    if (candidate_boot > 0) {
      quietly <- .rain_quietly
      # With reach.rate's rating_uncertainty(), the combined band where the shared gauging error
      # is given, else sampling, and the range of other reasonable structures (a range, not an
      # interval); otherwise the bootstrap's band, sampling only.
      candidate_band <- .rain_candidate_band(
        candidate, stage, gaugings, has_e2, candidate_boot, gauging_uncertainty, gauging_group,
        rr = list(rating_uncertainty = if (has_e2) reach.rate::rating_uncertainty,
                  uncertainty_bands = if (has_e2) reach.rate::uncertainty_bands,
                  rating_bootstrap = reach.rate::rating_bootstrap,
                  apply_rating_interval = reach.rate::apply_rating_interval))
      candidate_note <- c(candidate_note, candidate_band$notes)
      hs <- candidate_band$hs
      n_at <- candidate_band$n_at
      gauged <- candidate_band$gauged
      lims <- candidate_band$lims
      band_source <- candidate_band$band_source
      structure_range <- candidate_band$structure_range
      if (!is.null(candidate_band$bands_all)) {
        data.table::fwrite(candidate_band$bands_all, file.path(candidate_folder, "candidate_uncertainty.csv"))
        data.table::fwrite(candidate_band$sources_done,
               file.path(candidate_folder, "candidate_uncertainty_sources.csv"))
      }
    }
    band_label <- .rain_band_label(band_source, gauging_uncertainty)
    if (!is.null(lims)) {
      summary_of_band <- .rain_band_summary(
        hs, n_at, lims, with_stage = !is.null(stage),
        in_force_cms = if (!is.null(in_force_table)) {
          quietly(reach.rate::apply_rating(in_force_table, data.frame(stage = hs))$discharge)
        },
        gauged = gauged)
      band_curve <- summary_of_band$curve
      rating_band_share <- summary_of_band$share
      band <- summary_of_band$band
      data.table::fwrite(band_curve, file.path(candidate_folder, "candidate_band.csv"))
    }
  }

  # With the band, the diagnosis and the follow-up again: the rating's own uncertainty joins the
  # flow's bound, and the band, not the rule of thumb, decides whether to refit.
  if (!is.null(rating_band_share) || !is.null(band)) {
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
    follow_up <- rating_follow_up(diagnosis,
                                  record_check = record_check,
                                  gaugings = gaugings_vs_rating,
                                  band = band)
    data.table::fwrite(follow_up$findings, .rain_out(output_folder, "rating_follow_up.csv"))
    say("  rating, with the candidate's band: %s", follow_up$verdict)
  }

  # HOW TO READ candidate_band.png: inst/notes/rain_comparison_plots.R
  if (!is.null(band_curve)) png_of("candidate_band.png", function() {
    b <- band_curve[order(band_curve$stage_m), ]
    b$lower_cms <- pmax(b$lower_cms, 1e-4)
    pos <- function(x) x[is.finite(x) & x > 0]
    graphics::par(mfrow = c(1, 2), mar = c(4.5, 4.5, 2, 1))
    graphics::plot(range(pos(c(b$median_cms, b$upper_cms, b$in_force_cms,
                               gaugings$discharge_cms))) * c(0.7, 1),
                   range(b$stage_m, gaugings$stage_m),
                   type = "n",
                   log = "x",
                   xlab = "Flow, m3/s (log scale)",
                   ylab = "Stage, m",
                   main = "The candidate rating, its band, and the rating in force")
    graphics::polygon(c(b$lower_cms, rev(b$upper_cms)),
                      c(b$stage_m, rev(b$stage_m)),
                      col = grDevices::adjustcolor("#1B6F80", 0.25),
                      border = NA)
    graphics::lines(b$median_cms, b$stage_m, col = "#1B6F80", lwd = 2)
    if (!is.null(b$in_force_cms)) {
      graphics::lines(b$in_force_cms, b$stage_m, col = "#B3261E", lwd = 1.5)
    }
    graphics::points(gaugings$discharge_cms, gaugings$stage_m, pch = 19, cex = 0.7)
    graphics::abline(h = max(gaugings$stage_m), lty = 2, col = "grey40")
    graphics::legend("topleft",
                     bty = "n",
                     cex = 0.75,
                     c("Candidate", sprintf("Its 95%% band (%s)", band_label), "Rating in force",
                       "Gaugings", "Highest gauging"),
                     col = c("#1B6F80", grDevices::adjustcolor("#1B6F80", 0.25), "#B3261E",
                             "black", "grey40"),
                     lwd = c(2, 8, 1.5, NA, 1),
                     lty = c(1, 1, 1, NA, 2),
                     pch = c(NA, NA, NA, 19, NA))
    # The gaugings against both ratings, by date.
    when <- gaugings$observation_time
    if (is.null(when) || !any(!is.na(when))) {
      graphics::plot.new()
      graphics::text(0.5, 0.5, "The gaugings carry no dates.")
      return(invisible())
    }
    at <- function(curve) {
      stats::approx(b$stage_m, curve, xout = gaugings$stage_m, rule = 2)$y
    }
    res_c <- 100 * (gaugings$discharge_cms / at(b$median_cms) - 1)
    res_f <- if (!is.null(b$in_force_cms)) 100 * (gaugings$discharge_cms / at(b$in_force_cms) - 1)
    yr <- range(c(-25, 25, res_c, res_f), finite = TRUE)
    graphics::plot(when, res_c, ylim = yr, pch = 19, col = "#1B6F80", cex = 0.8, xlab = "",
                   ylab = "Gauged flow against the rating, %",
                   main = "The gaugings against each rating, by date")
    if (!is.null(res_f)) graphics::points(when, res_f, pch = 1, col = "#B3261E", cex = 0.8)
    graphics::abline(h = 0, col = "grey50")
    graphics::abline(h = c(-10, 10), lty = 3, col = "grey70")
    graphics::legend("topleft", bty = "n", cex = 0.75,
                     c("Against the candidate", if (!is.null(res_f)) "Against the rating in force"),
                     pch = c(19, if (!is.null(res_f)) 1),
                     col = c("#1B6F80", if (!is.null(res_f)) "#B3261E"))
  }, width = 2000)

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
    grid$time, record_check)
  # The rating's band, as shares of the flow, for the peak tolerance: the candidate rating's band
  # from the gaugings, the best estimate here of how far the rated flow may be from the true flow.
  handoff_rating <- .rain_handoff_band(band_curve, band_label)
  handoff_band <- handoff_rating$band
  handoff_band_source <- handoff_rating$source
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
                             if (length(handoff_warnings) == 1) "" else "s")))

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
