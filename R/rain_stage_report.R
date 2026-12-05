# ============================================================ #
# Tool:         rain_stage_report
# Description:  The rain comparison's last stages: report.html and summary.md from the
#               results, and the settings as used. Moved from inst/scripts/compare_rain.R
#               unchanged (compare-rain-entry-design.md)
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-11-30
# Tier:         1
# Inputs:       The settings and the earlier stages' results, by name (.rain_stage_inputs)
# Outputs:      This stage's results, by name (.rain_stage_outputs)
# Dependencies: data.table, stats, graphics, grDevices
# ============================================================ #

# The report stage of compare_rain(), run with report = TRUE: the report's blocks.
.rain_stage_report <- function(ctx) {
  list2env(ctx, environment())

  # ---- The report -----------------------------------------------------------------------------

  # report.html: one self-contained page with every plot embedded, each test explained where it
  # appears, and the tables beside the plots. The text under each plot is its HOW TO READ note
  # from inst/notes/rain_comparison_plots.R, where every plot the comparison draws has one.
  notes_file <- system.file("notes", "rain_comparison_plots.R", package = "pdmS7")
  notes <- if (nzchar(notes_file)) read_plot_notes(notes_file) else list()

  # A plot from the output folder, with its note: nothing when the plot was not drawn.
  plot_blocks <- function(file, caption) {
    path <- .rain_out(output_folder, file)
    if (!file.exists(path)) return(list())
    note <- notes[[file]]
    c(list(report_image(path, caption)),
      if (!is.null(note) && nzchar(note$text)) list(report_text(note$text)),
      if (!is.null(note) && length(note$points)) list(report_list(note$points)))
  }

  uses_radar <- !is.null(radar_layouts) || !is.null(radar_processed)
  step_text <- if (step_hours < 1) {
    sprintf("%g-minute", step_hours * 60)
  } else {
    sprintf("%g-hour", step_hours)
  }

  # The gauges: where each sits, how much of the period it has, and its flags and correction.
  gauge_table <- data.frame(gauge = gauge_names)
  if (!is.null(gauges$wiski_id)) gauge_table$wiski_id <- gauges$wiski_id
  if (!is.null(boundary) && have_positions) {
    gauge_table$km_outside <- round(distance_to_boundary(gauges$x, gauges$y, boundary) / 1000,
                                    1)
  }
  gauge_table$missing_pct <- round(missing_pct[gauge_names], 1)
  if (!is.null(downloads)) {
    gauge_table$flags <- downloads$flags[match(gauge_names, downloads$gauge)]
  }
  if (!is.null(corrections)) {
    gauge_table$lta_factor <- corrections$factor[match(gauge_names, corrections$gauge)]
  }

  # The weights of each average, one column per gauge, beside what they mean for the error.
  weights_wide <- if (weights_done) {
    w <- do.call(rbind, lapply(names(weight_sets), function(n) {
      as.data.frame(as.list(round(weight_sets[[n]], 3)), check.names = FALSE)
    }))
    cbind(data.frame(average = names(weight_sets)),
          w,
          data.frame(source = weights_table$source,
                     effective_gauges = weights_table$effective_gauges,
                     error_factor = weights_table$error_factor,
                     suggested_rain_error = weights_table$suggested_rain_error))
  }

  # The largest events, one row per series, one column per event: rain (runoff ratio).
  largest_wide <- if (length(top_floods)) {
    cells <- sprintf("%.1f (%.2f)", largest_table$rain_mm, largest_table$runoff_ratio)
    cells[is.na(largest_table$rain_mm)] <- "missing"
    wide <- data.frame(series = names_r)
    for (k in seq_along(top_floods)) {
      wide[[sprintf("event %d, %s", k, substr(largest_table$rain_start[largest_table$flood == k][1],
                                               1, 10))]] <- cells[largest_table$flood == k]
    }
    wide
  }

  # The report and its summary are one product: summary.md is the blocks marked here, so it can
  # never say what the report does not. Every alert is a verdict, so every alert is in both.
  alert <- function(text, ok) in_summary(report_alert(text, ok))
  # The series that narrow the steps every series has: those over a fifth missing, or the worst.
  shortest <- names(missing_pct)[missing_pct > 20]
  if (!length(shortest)) shortest <- names(which.max(missing_pct))

  blocks <- c(
    list(report_heading("Which rain series best explains the flow", 1),
         in_summary(report_text(sprintf(paste("%.1f years of %s data, %s to %s; %d rain series;",
                                   "%d events found. Every series is judged from the data alone, before",
                                   "any model, against the same flow. The water balance and",
                                   "double-mass use the steps every series has; each event test",
                                   "scores a series on the events its record covers in full and",
                                   "the median series gives at least %g mm, %d to %d events here."),
                             years,
                             step_text,
                             compared_from,
                             compared_to,
                             length(names_r),
                             nrow(floods),
                             missed_min_mm,
                             min(colSums(missed_all$scored)),
                             max(colSums(missed_all$scored)))))),
    if (length(limiting)) {
      list(in_summary(report_text(sprintf(paste("The period asked for was %s to %s; the",
                                     "comparison is cut to the stretch every series covers, set by %s. The",
                                     "averages in series/ cover the whole period."),
                               period_from,
                               period_to,
                               toString(limiting)))))
    },
    if (uses_radar) {
      list(alert(paste("This report holds H19 radar and results made from it, which are",
                              "restricted: keep it on restricted storage. Run without",
                              "radar_folder and radar_processed_folder for a version to share."),
                        FALSE))
    },
    list(alert(sprintf("Best by the data: %s (mean rank %.1f over twelve measures).",
                              best,
                              ranking$mean_rank[1]),
                      TRUE)),
    if (mean(common) < 0.8) {
      list(alert(sprintf(paste("Only %.0f%% of the record (%.1f years) has every series: the",
                               "water balance and double-mass checks use those steps alone, and",
                               "the event checks judge each series on the events it covers. The",
                               "shortest: %s. Leave it out for a fair comparison over the whole",
                               "record, or keep it to compare everything over its period."),
                         100 * mean(common),
                         years * mean(common),
                         paste(sprintf("%s (%.0f%% missing)", shortest, missing_pct[shortest]),
                               collapse = ", ")),
                        FALSE))
    },

    # At a glance.
    list(report_heading("At a glance"),
         report_text("The ranking puts the tests below together: each measure ranks the series,",
                     "and the overall rank is the mean. It is a guide, not a verdict: read the",
                     "warnings, and the plots. The twelve measures: the share missing, the",
                     "balance problem, the years flagged, the double-mass bend, the dry events,",
                     "the events missed, the spread of the event ratios, the total's distance",
                     "from the median, the lag's distance from the median lag, the",
                     "quick-response correlation, the events won and the storm-size",
                     "correlation. rain_ranking.csv has them all; the table shows the main",
                     "ones. A measure on which every series ties adds nothing to the order."),
         in_summary(report_table(data.frame(ranking[, c("rain", "mean_rank")],
                                 places_90pct = sprintf("%d to %d",
                                                        ranking$place_low,
                                                        ranking$place_high),
                                 ranking[, c("runoff_ratio", "response_r", "lag_h", "event_wins",
                                             "missed_events_pct", "total_apart_pct",
                                             "double_mass_bend_pct")]),
                      caption = "The ranking, best first")),
         in_summary(report_text(sprintf(paste("places_90pct is how sure the order is: the events",
                                              "drawn again at random %d times and the event",
                                              "measures scored on each draw, the measures over the",
                                              "whole record kept. A series' range is the places it",
                                              "took in 90%% of the draws. %s"),
                                        draws,
                                        if (any(!ranking$apart_from_best[-1])) {
                                          level <- ranking$rain[-1][!ranking$apart_from_best[-1]]
                                          sprintf("%s cannot be told apart from %s on this record.",
                                                  toString(level), best)
                                        } else {
                                          "Every other series sits clearly behind the first."
                                        }))),
         report_text("The warnings for each series:"),
         in_summary(report_list(vapply(seq_len(nrow(ranking)), function(i) {
           w <- warnings_for(i)
           sprintf("%s: %s.", ranking$rain[i], if (length(w)) paste(w, collapse = "; ") else "none")
         }, "")))),

    # Recommended for calibration.
    list(report_heading("Recommended for PDM calibration"),
         report_text("Up to three catchment averages in the ranking's order, each not a near-copy",
                     "of one above it; the best radar-based one when its range of places",
                     "reaches the first's; and the average that missed fewest events, when none",
                     "above missed as few, since the model cannot make an event it was given no",
                     "rain for. Single gauges are left out: an average almost always serves the",
                     "model better."),
         in_summary(report_table(data.frame(series = recommended$series,
                                 place = recommended$place,
                                 places_90pct = recommended$places_90pct,
                                 rain_error = recommended$rain_error,
                                 file = recommended$file,
                                 why = recommended$why),
                      caption = "Recommended for calibration")),
         in_summary(report_list(c(
           "Calibrate on each with calibrate_site.R, into its own output folder.",
           paste("The quickest way: in the catchment's folder, a site.yml with no rain: line",
                 "takes the rain from here; elsewhere, name this folder in site.yml",
                 "(rain_comparison:). calibrate_site.R then reads handoff.yml, written here: the",
                 "first series to calibrate on, its rain error, and the warnings, repeated at its",
                 "start."),
           paste("Or copy the series' file from series/ into the site's data folder, set it",
                 "as rain in site.yml, and set rain_error to its value",
                 if (is.finite(fallback_error)) {
                   sprintf("(for a radar-based series, start from %.3f).", fallback_error)
                 } else {
                   "."
                 }),
           paste("Compare their validation scores on the largest events: that says which rain",
                 "helps the model, not only which agrees best with the flow before any model."))))),

    # The data.
    list(report_heading("The data"),
         report_text(sprintf(paste("Flow, evaporation, %d rain gauges and %d other series, cut to",
                                   "the period and put on %s steps. Missing is the share of the",
                                   "period each gauge lacks; flags are the readings the Hydrology",
                                   "API marked other than Good or Missing, kept as they are."),
                             length(gauge_names),
                             length(other_rain_files),
                             step_text)),
         report_table(gauge_table, caption = "The gauges"),
         if (!is.null(downloads)) {
           report_text(sprintf(paste("Gauges downloaded from the EA Hydrology API with reach.io, %s",
                                     "to %s (gauge_downloads.csv):"),
                               period_from, period_to))
         },
         if (!is.null(downloads)) {
           report_list(sprintf("%s: %s, WISKI ID %s%s",
                               downloads$gauge,
                               downloads$label,
                               downloads$wiski_id,
                               ifelse(is.na(downloads$readings),
                                      ", already downloaded.",
                                      sprintf(", %d readings, %d missing; other flags: %s.",
                                              downloads$readings,
                                              downloads$missing,
                                              downloads$flags))))
         },
         if (!is.null(downloads)) {
           report_text("Readings flagged Missing are gaps. Other flags (Suspect, Estimated,",
                       "Unchecked) are kept and only counted here: quality control belongs",
                       "upstream, in reach.validate.")
         },
         if (!is.null(gauge_table$km_outside) && all(gauge_table$km_outside > 0)) {
           alert(sprintf(paste("Every gauge lies outside the catchment, %.1f to %.1f km",
                                      "beyond its boundary: each average infers the catchment's",
                                      "rain from its edges. Storms that fall inside and miss the",
                                      "edges are what a radar-based series can catch."),
                                min(gauge_table$km_outside), max(gauge_table$km_outside)),
                        FALSE)
         }),
    plot_blocks("gauge_map.png", "The catchment and the gauges in use"),
    plot_blocks("nearby_gauges.png", "The gauges around the catchment, from the search"),
    list(report_heading("The flow's quality codes", 3),
         report_text("The flow file's own quality codes, by flow band (the peaks are the highest",
                     "1% of flows) and by water year: read here, never set, as quality control",
                     "belongs upstream. Flags gathered at the peaks matter most, as the peaks are",
                     "what a flood model is fitted to."),
         alert(sprintf("Flow quality codes: %s. %s", flow_qc$verdict, flow_qc$why),
               flow_qc$verdict %in% c("flags are few", "no quality codes")),
         if (!is.null(flow_qc$by_band)) {
           in_summary(report_table(flow_qc$by_band, caption = "The flow's quality codes by band"))
         },
         if (!is.null(flow_qc$by_year)) {
           report_table(flow_qc$by_year, caption = "The flow's quality codes by water year")
         }),
    if (!is.null(pet_qc)) {
      list(report_heading("The potential evaporation", 3),
           report_text("The PET set against Oudin's estimate from the air temperature, from the",
                       "same place and days. Oudin's formula is rough, so only a wide departure",
                       "counts: a PET too high or too low reads, in the water balance, as rain",
                       "too low or a slow loss."),
           alert(sprintf("PET: %s. %s", pet_qc$verdict, pet_qc$why),
                 pet_qc$verdict %in% c("in line", "not assessed")),
           if (!is.null(pet_qc$monthly)) {
             report_table(pet_qc$monthly, caption = "The PET against Oudin's, month by month")
           })
    },

    # The averages and their weights.
    list(report_heading("The catchment averages"),
         report_list(c(
           if (!is.null(built$thiessen)) {
             "thiessen: each gauge weighted by the share of the catchment nearest it."
           },
           if (!is.null(built$equal)) "equal: the gauges with a Thiessen weight, weighted equally.",
           if (!is.null(built$equal_all)) {
             "equal_all: every gauge, inside the catchment or not, weighted equally."
           },
           if (!is.null(built$idw)) {
             "idw: each cell a mean of the gauges, weighted by 1 / distance^2."
           },
           if (!is.null(built$multiquadric)) {
             sprintf(paste("multiquadric: a smooth surface through every gauge, averaged over the",
                           "catchment on a %g m grid, its shape parameter c = %.0f m chosen by",
                           "leaving out one gauge at a time."),
                     grid_spacing_m, multiquadric_c)
           },
           if (!is.null(built$kriging)) {
             paste("kriging: block kriging of the catchment from a variogram fitted to the",
                   "gauges, with each step's standard error.")
           },
           if (!is.null(built$ked_lta)) {
             "ked_lta: kriging with the long-term average grid as the drift."
           },
           if (!is.null(built$h19)) "h19: the radar over the catchment, as it is.",
           if (!is.null(built$h19_bias)) {
             paste("h19_bias: the radar scaled day by day by the gauges' total over the radar's",
                   "total at the gauges (a mean-field bias correction), held within 0.2 to 5.")
           },
           if (!is.null(built$multiquadric_lta)) {
             paste("multiquadric_lta: the surface fitted to each gauge's rain as a share of its",
                   "long-term average, scaled back by the grid.")
           },
           if (!is.null(built$multiquadric_h19)) {
             paste("multiquadric_h19: the surface through the gauges, with H19's pattern between",
                   "them (conditional merging), on the radar's 1 km cells. A step needs the",
                   "radar over the catchment and at every gauge.")
           },
           if (!is.null(built$ked_h19)) {
             paste("ked_h19: kriging of the gauges with each step's radar as the drift: the",
                   "gauges set the level, the radar the pattern between them, with each step's",
                   "standard error. A step needs the radar over the catchment and at every",
                   "gauge.")
           })),
         report_text("Each is renormalised over the gauges reporting at each step: a missing",
                     "gauge's weight is shared among the rest."),
         if (length(skipped_methods)) {
           alert(paste("Not built, though asked for:",
                              paste(sprintf("%s (%s)", names(skipped_methods), skipped_methods),
                                    collapse = "; ")),
                        FALSE)
         },
         if (thiessen_source == "given" && !is.null(geometry_weights)) {
           report_text(sprintf("Thiessen weights from the gauge positions and the boundary: %s.",
                               paste(sprintf("%s %.3f", names(geometry_weights), geometry_weights),
                                     collapse = ", ")))
         },
         if (thiessen_source == "given" && !is.null(geometry_weights) &&
             max(abs(geometry_weights[names(thiessen_weights)] - thiessen_weights)) > 0.05) {
           alert(paste("The Thiessen weights given and those from the geometry differ by more",
                       "than 0.05: check the gauge positions, the boundary, and how the given",
                       "weights were made."),
                 FALSE)
         },
         if (thiessen_source != "given" && !is.null(built$thiessen)) {
           in_summary(report_text("No Thiessen weights were given: thiessen uses those worked out",
                                  "from the gauge positions and the boundary. The operational",
                                  "weights may differ."))
         }),
    if (weights_done) {
      list(report_heading("The weights, and the error each average keeps", 3),
           report_text(sprintf(paste("With weights adding up to 1 and independent gauge errors, an",
                                     "average keeps sqrt(sum of the squared weights) of one",
                                     "gauge's random error, and is worth 1 / (sum of the squared",
                                     "weights) gauges. A single gauge's storm totals look to be up",
                                     "to %.0f%% out here, from how much the gauges disagree event",
                                     "by event; the suggested rain_error for calibrate_site.R is",
                                     "that times the error factor. If the gauges' errors are",
                                     "partly shared (wind on all of them), less cancels: see the",
                                     "error_factor_rho columns in weights_and_error.csv."),
                               sigma)),
           in_summary(report_table(weights_wide, caption = "Weights by gauge, and what they mean")))
    },
    plot_blocks("effective_gauges_over_time.png", "The effective number of gauges, day by day"),
    if (length(thin_floods)) {
      list(alert(sprintf(paste("%d of the 20 largest events fell while a gauge was",
                                      "missing, so the averages used fewer gauges than usual:",
                                      "%s. Their rain, and their scores in calibration, rest on",
                                      "the rest."),
                                length(thin_floods),
                                toString(format(grid$time[floods$rain_start[thin_floods]],
                                                "%Y-%m-%d"))),
                        FALSE))
    },
    if (exists("rain_variogram", inherits = FALSE)) {
      c(list(report_heading("Kriging: the variogram and the error", 3),
             report_text(sprintf(paste("The variogram of relative rain fitted to the gauges:",
                                       "nugget %.2f, sill %.2f, range %.1f km. Kriging weights",
                                       "the gauges from it, and says how well they pin the",
                                       "catchment's rain down at every step."),
                                 rain_variogram$nugget,
                                 rain_variogram$nugget + rain_variogram$partial_sill,
                                 rain_variogram$range / 1000))),
        if (length(variogram_note)) {
          list(alert(paste(c(variogram_note, "Read kriging's weights and errors loosely."),
                                  collapse = " "), FALSE))
        },
        plot_blocks("variogram.png", "The variogram of the gauges' rain"),
        if (!is.null(kriging_error)) {
          list(report_text("A storm's rain error by kriging's own reckoning, as a share of the",
                           "storm's rain, typical over the events: with the steps' errors",
                           "independent (lower) or wholly shared through the storm (upper). It",
                           "leaves out error the gauges share, such as undercatch."),
               in_summary(report_table(kriging_error, caption = "The kriging error over the events")))
        })
    },

    # The long-term average.
    if (!is.null(corrections)) {
      list(report_heading("Gauges corrected to the long-term average"),
           report_text(sprintf(paste("Each gauge's average year over %s to %s against %s at the",
                                     "gauge gives its factor (%s). Factors within about 10%% are",
                                     "plausible siting; a factor far outside that more often means",
                                     "a fault in the gauge's record than a real difference."),
                               correction_from,
                               correction_to,
                               lta_rain_file,
                               lta_correction)),
           report_table(corrections, caption = "The corrections"))
    },
    if (!is.null(lta_check)) {
      list(report_heading("Against the long-term average", 3),
           report_text(sprintf(paste("The catchment's long-term average is %.0f mm a year. Over a",
                                     "short record the years' own weather moves every ratio",
                                     "together: read the differences between series."),
                               lta_catchment)),
           report_table(lta_check, caption = "Annual rain against the long-term average"))
    },

    # The tests.
    list(report_heading("Test 1: the water balance"),
         report_text("Does each series give a plausible amount of water? The runoff ratio is flow",
                     "over rain; the loss is rain less flow, against what evaporation can take. A",
                     "series with more flow than rain, or losses evaporation cannot explain, has",
                     "the wrong total; one that changes from year to year changed itself."),
         report_table(balance, caption = "The water balance over the record")),
    plot_blocks("rain_by_year.png", paste("Each series' rain by", year_word, "against the others")),
    if (any(year_swing > 5)) {
      list(alert(paste0("Read in some years only, not as a steady scale: ",
                               paste(sprintf("%s (%s)", names_r[year_swing > 5],
                                             unlist(year_swing_where[year_swing > 5])),
                                     collapse = "; "),
                               ". Check those records for the years apart, before using them."),
                        FALSE))
    },
    plot_blocks("runoff_ratio_by_series.png", "Runoff ratio season by season"),
    list(report_heading("Test 2: double-mass"),
         report_text("Did any series change part way through? Each series' running total against",
                     "that of the median series: the weather falls on all alike and cancels, so a",
                     "bend is a change in that series (a gauge moved, replaced or failing).")),
    plot_blocks("double_mass_by_series.png", "Double-mass curves"),
    list(report_heading("Test 3: the quick response"),
         report_text("Which series does the river answer to? The correlation of each series' rain",
                     "with the rises in flow, at each lag, and event by event which series best",
                     "explains the rise."),
         report_table(response$summary, caption = "The quick response")),
    plot_blocks("quick_response.png", "The quick response at each lag"),
    list(report_heading("Test 4: event by event"),
         report_text(sprintf(paste(
           "One set of rainfall-runoff events (a rise in flow and the rain behind it), found once on the mean of all the series, so no series picks its",
           "own; each series' rain over each event's rain window against the event's quick flow.",
           "The windows come from DMCA-ESR, from a response time of %.1f h (the quick response",
           "peaks at %g h); the median rain window is %.0f h and the longest %.1f days."),
           flood_response_h, stats::median(response$summary$lag_h, na.rm = TRUE),
           stats::median(window_h$rain), max(window_h$rain) / 24)),
         if (flood_response_h > 4 * max(stats::median(response$summary$lag_h, na.rm = TRUE),
                                        step_hours)) {
           alert(sprintf(paste(
             "The events' response time, %.1f h, is far longer than the quick response's %g h,",
             "as groundwater-fed catchments give: the windows then run on after the rise and",
             "count later rain against the event, which lowers every event ratio and hides",
             "storms the gauges missed among the later rain. The event windows plot shows them.",
             "Try event_max_response_h near %.0f h, or event_independent = FALSE, and compare."),
             flood_response_h, stats::median(response$summary$lag_h, na.rm = TRUE),
             ceiling(4 * stats::median(response$summary$lag_h, na.rm = TRUE))), FALSE)
         }),
    plot_blocks("flood_windows.png", "The windows of the largest events"),
    list(report_heading("Events missed", 3),
         report_text(sprintf(paste(
           "The true rain is never known, so the yardstick is the median of the series over",
           "each event. A series missed an event when it recorded under %.0f%% of that, or less",
           "rain than the event's quick flow. Events the median series gives under %g mm (%d",
           "here) are not scored: a window holding a millimetre or two of rain is one that opens",
           "after its storm fell, not a response to so little rain, and a few tenths either way would",
           "decide it. A series that reads high everywhere would miss fewer events for that",
           "alone, so each is scaled to the median of the series' totals first; the count as",
           "recorded is in missed_pct_as_recorded, and missed_pct_90 is the range over 200",
           "draws of the events. Steady ratios across the events mark good rain."),
           100 * missed_share, missed_min_mm,
           sum(!is.finite(flood_median_rain) | flood_median_rain < missed_min_mm))),
         report_table(flood_table, caption = "Events missed, and the spread of the event ratios"),
         if (nrow(missed_by_most)) {
           alert(sprintf(paste(
             "%d events were missed by at least half the series scored on them: %s. An event",
             "nearly every series missed is not the rain's fault: look at the event's window,",
             "its baseflow line or the flow itself (missed_events.csv)."),
             nrow(missed_by_most), toString(utils::head(substr(missed_by_most$rain_start, 1, 10),
                                                        8))), FALSE)
         }),
    plot_blocks("flood_runoff_ratios.png", "Event runoff ratios"),
    if (length(top_floods)) {
      c(list(report_heading("The largest events", 3),
             report_text("The five largest events by peak flow: each series' rain over the event,",
                         "with its runoff ratio in brackets.")),
        plot_blocks("largest_floods_cumulative.png", "Cumulative rain through the largest events"),
        list(report_table(largest_wide, caption = "Rain over each event, mm (runoff ratio)")))
    },

    # The radar.
    if (!is.null(radar_layouts)) {
      list(report_heading("H19 radar"),
           report_text("The files' layouts, checked from their headers before any radar is used:",
                       "each layout is put on the same footing (times at the start of each step,",
                       "depths in mm per step)."),
           report_table(radar_layouts$layouts[, c("layout", "files", "first_day", "last_day",
                                                  "variable", "units", "stamp")],
                        caption = "The layouts of the H19 files"))
    },
    if (radar_done) {
      c(list(report_text("The radar over each gauge against the gauge, day by day: a winter ratio",
                         "clearly above the summer one points to the gauge losing rain to wind."),
             report_table(radar_table, caption = "Radar against each gauge")),
        plot_blocks("radar_vs_gauge_by_month.png", "Radar against each gauge, month by month"))
    },
    if (!is.null(clocks)) {
      out <- clocks[!clocks$verdict %in% c("in step", "not enough rain"), ]
      list(report_heading("The gauges' clocks", 3),
           report_text(sprintf(paste("Each gauge against %s, at lags up to three hours either",
                                     "way, in summer time and winter time apart: a logger on",
                                     "local time is an hour late in summer only, one stamping",
                                     "the step's end a step late all year."), clock_reference)),
           alert(if (nrow(out)) {
             paste(sprintf("%s: %s. %s", out$gauge, out$verdict, out$why), collapse = " ")
           } else {
             "No gauge's clock was found out."
           }, nrow(out) == 0),
           in_summary(report_table(clocks[, c("gauge", "verdict", "summer_lag_h", "winter_lag_h",
                                              "summer_wet_steps", "winter_wet_steps")],
                                   caption = "The gauges' clocks")))
    },
    if (!is.null(radar_season)) {
      list(report_heading("Radar by season", 3),
           report_text(sprintf(paste("Why the raw radar sits apart from the gauges, if it does:",
                                     "its daily totals against %s, winter (October to March)",
                                     "against summer, with the events' rain beside them, and the",
                                     "share of steps it is missing (%.1f%%)."),
                               if (radar_done) "each gauge's" else season_reference,
                               100 * radar_season$missing_share)),
           alert(sprintf("Radar: %s. %s", radar_season$verdict, radar_season$why),
                        radar_season$verdict == "no clear fault"),
           in_summary(report_table(radar_season$seasons,
                                   caption = paste("Radar over gauges, median of daily ratios and",
                                                   "of events' ratios"))))
    },
    if (!is.null(season_factors)) {
      list(report_text(sprintf(paste("h19_season scales the radar by a fixed factor for each",
                                     "month, from %s, %s to %s: the gauges' total over the",
                                     "radar's, each month blended with its neighbours. Fixed",
                                     "factors need no gauge in real time, so a forecasting system",
                                     "can apply them as they stand (radar_season_factors.csv).",
                                     "They hold only for the radar product they were made from:",
                                     "date them, and review them when its processing changes."),
                               season_factors$made_from[1], season_factors$period_from[1],
                               season_factors$period_to[1])),
           report_table(season_factors[, c("month", "days", "factor", "basis")],
                        caption = "The monthly factors for h19_season"),
           if (!is.null(factor_test)) {
             report_text(paste("Fitted to the days they are scored on, the factors always look",
                               "good. So they were also fitted on alternate water years and",
                               "scored on the years left out, against the raw radar."))
           },
           if (!is.null(factor_test)) {
             alert(sprintf("Out of sample: %s. %s", factor_test$verdict, factor_test$why),
                          factor_test$verdict == "the factors hold")
           },
           if (!is.null(factor_test$scores)) {
             report_table(factor_test$scores,
                          caption = "The radar against the gauges, by how it was scaled")
           })
    },

    # Where the balance fails.
    list(report_heading("Where the balance fails"),
         if (diagnosis$gap$kind != "not assessed") {
           report_text(sprintf(paste("Is the gap in the water balance the rain, the rating, or",
                                     "the catchment? On %s, a mean year of %.0f mm of rain, %.0f",
                                     "of flow and %.0f of potential evaporation; Fu's curve",
                                     "allows flow of %.0f to %.0f mm."),
                               reference_rain,
                               diagnosis$gap$rain_mm,
                               diagnosis$gap$flow_mm,
                               diagnosis$gap$pet_mm,
                               diagnosis$gap$flow_range_low_mm,
                               diagnosis$gap$flow_range_high_mm))
         },
         alert(switch(diagnosis$gap$kind,
                             deficit = sprintf("The flow is %.0f mm a year short of the range.",
                                               diagnosis$gap$gap_mm),
                             excess = sprintf("The flow is %.0f mm a year over the range.",
                                              diagnosis$gap$gap_mm),
                             closes = "The flow is inside the range: the balance closes.",
                             paste("No complete year was compared, so the balance was not",
                                   "judged: over part of a year, water going into or out of",
                                   "storage looks like a loss or a gain. The rating's evidence",
                                   "still was.")),
                      diagnosis$gap$kind == "closes"),
         if (diagnosis$gap$kind %in% c("deficit", "excess") &&
             isTRUE(is.finite(diagnosis$gap$area_low_km2))) {
           in_summary(report_text(sprintf(paste(
             "The area that would close the gap: the flow would fit Fu's range on %.1f to %.1f",
             "km2, against the %.1f km2 given. A catchment drawn too large or too small, or",
             "groundwater crossing its boundary (common on chalk and sandstone), moves the",
             "area by that much; a gap far beyond a quarter of the area is unlikely to be the",
             "area alone."), diagnosis$gap$area_low_km2, diagnosis$gap$area_high_km2, area_km2)))
         },
         in_summary(report_table(diagnosis$suspects, caption = "The suspects, most likely first")),
         alert(sprintf("Rating: %s. %s", follow_up$verdict, follow_up$why),
                      !follow_up$action_needed),
         in_summary(report_table(follow_up$findings[, c("status", "check", "finding", "action")],
                                 caption = paste("Whether the rating needs more work: act, ask,",
                                                 "note or fine"))),
         if (!is.null(candidate)) {
           report_heading("A candidate rating from the gaugings", 3)
         },
         if (!is.null(candidate)) {
           report_text(sprintf(paste("Fitted from %d gaugings%s, for the hydrometry team to",
                                     "review: candidate_rating/rating_report.html is the review",
                                     "page, candidate_rating/export/ the rating itself, and",
                                     "candidate_vs_in_force.csv the two set side by side. A",
                                     "water balance alone should not change an operational",
                                     "rating: this is evidence for the team who own it."),
                               nrow(gaugings),
                               if (!is.null(in_force)) {
                                 sprintf(paste(" with the breakpoints of the rating in force",
                                               "(%s) that the gaugings span"),
                                         in_force)
                               } else {
                                 ""
                               }))
         },
         if (!is.null(candidate_gap)) {
           report_table(rbind(cbind(flow = "archived", diagnosis$gap),
                              cbind(flow = "candidate rating", candidate_gap))[
                                , c("flow", "rain_mm", "flow_mm", "flow_range_low_mm",
                                    "flow_range_high_mm", "kind", "gap_mm")],
                        caption = "The balance on the archived flow and on the candidate's")
         },
         if (!is.null(candidate_gap) && diagnosis$gap$kind == "deficit" &&
               candidate_gap$kind == "deficit" && candidate_gap$gap_mm > diagnosis$gap$gap_mm) {
           alert(sprintf(paste(
             "The candidate widens the balance's deficit, from %.0f to %.0f mm a year: it gives",
             "less flow where the balance already has too little. Either the rain is too high,",
             "or the gaugings that pull the candidate down carry a bias of their own (weed at",
             "the time of gauging, a low-flow method). Settle which before the candidate goes",
             "to the hydrometry team as evidence that the rating in force reads high."),
             diagnosis$gap$gap_mm, candidate_gap$gap_mm), FALSE)
         },
         if (!is.null(stage_note)) alert(stage_note, FALSE),
         if (!is.null(rating_band_share)) {
           report_text(sprintf(paste("Its 95%% band, %s, over the record's stage, puts a year's",
                                     "flow within %+.1f%% to %+.1f%% of the candidate's: now part",
                                     "of the flow's bound in the diagnosis above. Stage error is",
                                     "not in it."),
                               band_label,
                               100 * rating_band_share[1], 100 * rating_band_share[2]))
         },
         if (!is.null(structure_range)) {
           report_text(sprintf(paste("Other reasonable structures (the other objective, a limb",
                                     "fewer, a breakpoint moved) put the curve %+.1f%% to %+.1f%%",
                                     "from the candidate over the gauged range: a range, not an",
                                     "interval (candidate_uncertainty.csv)."),
                               100 * structure_range[1], 100 * structure_range[2]))
         },
         if (length(candidate_note)) report_list(candidate_note),
         if (is.null(candidate) && follow_up$verdict == "fit a candidate rating") {
           alert(sprintf("No candidate rating was fitted: %s.", candidate_skip), FALSE)
         },
         report_text("Each suspect leaves its own mark. The rain is set against the spread",
                     "between the catchment averages and gauge under-catch; the rating against",
                     "the events above its top and, with stage, the record checked with",
                     "reach.rate; a slow loss or gain is what is left; a change over time is",
                     "dated. No check proves a cause: gauges under-reading and a rating reading",
                     "high at peaks look alike in the events, and a rating reading low at every",
                     "flow looks like a slow loss.")),
    plot_blocks("candidate_band.png", "The candidate rating, its band, and the rating in force"),
    plot_blocks("balance_years.png", paste("Flow each", year_word, "against Fu's range")),
    plot_blocks("flood_ratio_vs_rain.png", "Event runoff ratios against rain"),
    if (!is.null(record_check)) {
      c(list(report_heading("The flow record", 3),
             report_table(as.data.frame(reach.rate::assessment_checks(
               record_check$assessment))[, c("check_id", "status", "message")],
               caption = "The flow record checked with reach.rate")),
        plot_blocks("record_curves.png", "The rating read back from the record"))
    } else {
      list(alert(sprintf("The flow record was not checked: %s.", record_skip), FALSE))
    },
    if (!is.null(gaugings_vs_rating)) {
      list(report_table(gaugings_vs_rating[, c("rating", "limb", "lower_level", "upper_level",
                                               "n_gaugings", "median_residual_pct",
                                               "share_within_tol")],
                        caption = "Gaugings against the rating in force, limb by limb"))
    },

    # What next.
    # What each gauge adds.
    if (!is.null(influence_note)) {
      list(report_heading("What each gauge adds"), report_text(influence_note))
    },
    if (!is.null(influence) && nrow(influence)) {
      harm <- influence[influence$verdict == "harms", ]
      c(list(report_heading("What each gauge adds"),
             report_text(sprintf(paste("Each average recommended for calibration, rebuilt without",
                                       "each of its gauges in turn and scored again: a gauge it",
                                       "follows the river better without harms it, one it does",
                                       "worse without helps (%.0f s).%s"),
                                 influence_seconds,
                                 if (length(influence_skipped)) {
                                   sprintf(" Not rebuilt: %s, which read the radar again.",
                                           toString(influence_skipped))
                                 } else {
                                   ""
                                 })),
             alert(if (nrow(harm)) {
               paste(sprintf("%s harms %s: the correlation rises by %.3f without it.", harm$gauge,
                             harm$average, harm$d_response_r), collapse = " ")
             } else {
               "No gauge harms an average recommended for calibration."
             }, nrow(harm) == 0),
             in_summary(report_table(influence[, intersect(c("average", "gauge", "km_outside",
                                                             "d_runoff_ratio", "d_response_r",
                                                             "d_missed_pct", "verdict"),
                                                           names(influence))],
                                     caption = "What leaving each gauge out does"))),
        plot_blocks("drop_one_gauge.png", "What leaving each gauge out does"))
    },

    # What goes to calibration: handoff.yml, as written.
    list(report_heading("Passed to calibration"),
         in_summary(report_text("handoff.yml, read by calibrate_site.R when the catchment's",
                                "site.yml gives no rain, or names this folder (rain_comparison:):",
                                "the series in",
                                "order, the first to calibrate on, the rain error to start from",
                                if (is.finite(handoff_error)) sprintf("(%.3f),", handoff_error)
                                else "(none worked out),",
                                "and these warnings, repeated at the start of the calibration.")),
         in_summary(report_list(if (length(handoff_warnings)) {
           as.character(handoff_warnings)
         } else {
           "No warnings."
         })),
         in_summary(report_text(sprintf("The rainfall factor: %s, as %s.",
                                        if (is.null(fc_choice$range)) "fixed at 1" else
                                          sprintf("searched over %.3f to %.3f",
                                                  fc_choice$range[1], fc_choice$range[2]),
                                        fc_choice$reason))),
         in_summary(report_text(sprintf(paste("To leave out of calibration: %s. For the peak",
                                              "tolerance: %s."),
                                        if (is.null(handoff_mask) || !nrow(handoff_mask)) {
                                          "nothing"
                                        } else {
                                          counts <- table(handoff_mask$reason)
                                          paste(sprintf("%d period(s), %s", as.vector(counts),
                                                        names(counts)),
                                                collapse = "; ")
                                        },
                                        if (is.null(handoff_band)) {
                                          "no rating band (it needs the gaugings)"
                                        } else {
                                          handoff_band_source
                                        })))),

    # The settings this run used.
    list(report_heading("The settings"),
         in_summary(report_text(sprintf(paste("Run with compare_rain.R and pdmS7 %s on %s, from",
                                              "%s. The settings as used, changes made in R",
                                              "included: settings_used.yml."),
                                        utils::packageVersion("pdmS7"), format(Sys.Date()),
                                        if (is.null(attr(rain_settings, "file"))) {
                                          "settings made in R"
                                        } else {
                                          attr(rain_settings, "file")
                                        })))),

    list(report_heading("What next"),
         in_summary(report_list(c(
           paste("Calibrate the PDM on the best two or three series with calibrate_site.R, each",
                 "into its own output folder, with the suggested rain_error for each."),
           paste("Compare their validation scores on the largest events: that says which rain",
                 "helps the model, not only which agrees best with the flow before any model."),
           paste("A series that ranks well but carries a warning may still be the best once the",
                 "fault is fixed (a clock corrected, a gap filled)."),
           paste("A catchment average from several gauges usually beats any single gauge for",
                 "events, because storms miss single gauges. If a single gauge ranks first, ask",
                 "why: it may sit where the storms that drive events fall, or the averages may be",
                 "built on poor gauges."))))),
    list(in_summary(report_text("Tables: rain_ranking.csv, quick_response.csv, largest_events.csv,",
                                "weights_and_error.csv, in tables/; the averages in series/, ready for",
                                "calibrate_site.R.")))
  )

  mget(intersect(.rain_stage_outputs$report, ls()), envir = environment())
}

# The last stage of compare_rain(), always run: the settings as used, and the report
# written when there is one.
.rain_stage_settings_used <- function(ctx) {
  list2env(ctx, environment())

  # The settings as used, so the run can be repeated even after rain.yml changes. A data frame
  # given in R is noted, not written out.
  settings_used <- lapply(unclass(rain_settings), function(v) {
    if (is.data.frame(v) && all(c("name", "file") %in% names(v))) {
      lapply(seq_len(nrow(v)), function(i) as.list(v[i, , drop = FALSE]))
    } else if (is.data.frame(v)) {
      sprintf("(a data frame given in R, %d rows)", nrow(v))
    } else if (!is.null(names(v)) && is.atomic(v)) {
      as.list(v)
    } else {
      v
    }
  })
  yaml::write_yaml(settings_used, file.path(output_folder, "settings_used.yml"))
  if (report) {
    report_file <- write_report(blocks, output_folder, "Rain comparison", summary = "summary.md")
    say("\nWritten to %s. Read report.html (or summary.md).", normalizePath(output_folder))
  } else {
    say("\nWritten to %s, without the plots and the report.", normalizePath(output_folder))
  }

  mget(intersect(.rain_stage_outputs$settings_used, ls()), envir = environment())
}
