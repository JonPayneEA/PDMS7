# ============================================================ #
# Tool:         compare_rain
# Description:  The rain comparison as one call: catchment rain built several ways and judged
#               against the river's flow, the series ranked, the best recommended for
#               calibration and handed to calibrate_site.R, with the plots and the report
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-11-30
# Tier:         1
# Inputs:       Settings from read_rain_settings(), or a rain.yml
# Outputs:      The output folder's files, and a pdm_rain_comparison list
# Dependencies: data.table, yaml
# ============================================================ #

#' Compare catchment rain series against the flow, and recommend one for calibration
#'
#' Builds catchment rain several ways (Thiessen, equal, inverse distance, the multiquadric,
#' kriging, and the H19 radar and its merges, as the settings ask), sets every series and each
#' gauge against the river's flow (the gaps, the water balance, the double-mass curves, the
#' quick response, the events, the weights, the radar against the gauges and the gauges'
#' clocks), ranks them, and recommends up to three for calibration. Where the balance fails it
#' says why it may (the rating, the area, the flow's quality codes, the PET). It writes the
#' output folder, a catchment's `1_rain` module by default: `tables/`, the catchment rain in
#' `series/`, `handoff.yml` for `calibrate_site.R`, `settings_used.yml`, the downloads and
#' radar extracts kept between runs in `cache/`, and, with `report = TRUE`, `plots/`,
#' `report.html` and `summary.md`. When the folder is a catchment's `1_rain`, the catchment's
#' `index.md` is written again too (see [catchment_status()]).
#' `inst/scripts/compare_rain.R` is a thin wrapper round this.
#'
#' Two settings end the run early. With `gauge_source: hydrology_api` and no `gauge_ids`, the
#' gauges near the catchment are listed (`nearby_gauges.csv` and a map) for you to choose
#' from, and a `pdm_gauge_search` is returned. With `radar_scan_only: true`, the H19 files'
#' layouts are written and a `pdm_radar_layouts` is returned. Either prints what to do next.
#'
#' The gauges and the stage are downloaded through reach.io, one request at a time, as the EA
#' asks; the rating checks use reach.rate. Both are needed only when the settings call on them.
#'
#' @param settings Settings from [read_rain_settings()], the path of a `rain.yml`, or the
#'   catchment's folder holding one.
#' @param report Draw the plots and write `report.html` and `summary.md`. `FALSE` writes the
#'   tables and the hand-off only, for a batch or a test.
#' @return A `pdm_rain_comparison` list: `settings`, `series` (time, flow, pet and every rain
#'   series on the steps compared), `built` and `skipped` (the averages built, and those asked
#'   for and not built, with why), `ranking`, `recommended`, `balance`, `events` (the events
#'   missed, by series and by event, and the largest), `weights`, `response`, `radar`,
#'   `clocks`, `influence`, `diagnosis`, `follow_up`, `flow_quality`, `pet`, `handoff` (what
#'   `handoff.yml` holds) and `folder`. Or, ending early, a `pdm_gauge_search` or a
#'   `pdm_radar_layouts`.
#' @examples
#' # A made-up catchment, ready to run, with a gauge whose clock is wrong.
#' settings_file <- new_rain_site(file.path(tempdir(), "practice_rain"), practice = TRUE)
#' x <- compare_rain(settings_file, report = FALSE)
#' x
#' x$ranking[, c("rain", "place", "response_r", "lag_h")]
#' x$clocks[, c("gauge", "verdict")]
#' @seealso [new_rain_site()], [read_rain_settings()], [read_calibration_inputs()],
#'   [read_plot_notes()]
#' @export
compare_rain <- function(settings, report = TRUE) {
  .check(isTRUE(report) || isFALSE(report), "report must be TRUE or FALSE")
  rain_settings <- read_rain_settings(settings)
  pool <- c(unclass(rain_settings), list(rain_settings = rain_settings, report = report))
  attributes(pool) <- list(names = names(pool))
  run <- function(stage) {
    given <- pool[intersect(.rain_stage_inputs[[stage]], names(pool))]
    out <- get(paste0(".rain_stage_", stage))(given)
    if (inherits(out, c("pdm_gauge_search", "pdm_radar_layouts"))) return(out)
    pool[names(out)] <<- out
    NULL
  }
  stop_early <- run("data")
  if (!is.null(stop_early)) return(stop_early)
  run("checks")
  run("decide")
  if (report) run("report")
  run("settings_used")
  p <- function(n) pool[[n]]
  # In a catchment's folder, index.md says the rain module has run.
  folder <- p("output_folder")
  if (identical(basename(folder), "1_rain")) catchment_status(dirname(folder))
  structure(list(
    settings = rain_settings,
    series = data.frame(time = p("grid")$time, flow = p("flow"), pet = p("pe"),
                        as.data.frame(p("rains"), check.names = FALSE), check.names = FALSE),
    built = names(p("built")),
    skipped = p("skipped_methods"),
    ranking = p("ranking"),
    recommended = p("recommended"),
    balance = p("balance"),
    events = list(by_series = p("flood_table"), missed = p("missed_floods"),
                  largest = p("largest_table")),
    weights = p("weights_table"),
    response = p("response"),
    radar = list(against_gauges = p("radar_table"), by_season = p("radar_season"),
                 season_factors = p("season_factors"), factor_test = p("factor_test")),
    clocks = p("clocks"),
    influence = p("influence"),
    diagnosis = p("diagnosis"),
    follow_up = p("follow_up"),
    flow_quality = p("flow_qc"),
    pet = p("pet_qc"),
    handoff = list(series = p("recommended")$series, rain_error = p("handoff_error"),
                   warnings = p("handoff_warnings"), mask = p("handoff_mask"),
                   rating_band = p("handoff_band"), rainfall_factor = p("fc_choice")),
    folder = p("output_folder")),
    class = "pdm_rain_comparison")
}

#' @export
print.pdm_rain_comparison <- function(x, ...) {
  cat("Rain comparison of ", length(x$built), " averages and ",
      nrow(x$ranking) - length(x$built), " other series, written to ", x$folder, "\n", sep = "")
  cat("Recommended for calibration:\n")
  for (i in seq_len(nrow(x$recommended))) {
    cat(sprintf("  %d. %s (places %s): %s\n", i, x$recommended$series[i],
                x$recommended$places_90pct[i], x$recommended$why[i]))
  }
  if (length(x$handoff$warnings)) {
    cat("For calibration to know:\n")
    cat(paste0("  - ", x$handoff$warnings), sep = "\n")
  }
  invisible(x)
}

#' @export
print.pdm_gauge_search <- function(x, ...) {
  cat(x$message, "\n", sep = "")
  invisible(x)
}

#' @export
print.pdm_radar_layouts <- function(x, ...) {
  print(x$layouts)
  cat(x$message, "\n", sep = "")
  invisible(x)
}

# The names each stage of compare_rain() is given and gives back: worked out from the stages'
# code when they were moved from the script, so no stage reads a name it was not given.
.rain_stage_inputs <- list(
  data = c(
    "area_km2", "catchment_boundary", "correction_from", "correction_to", "data_folder",
    "flow_file", "gauge_ids", "gauge_source", "gauges", "grid_spacing_m", "lta_correction",
    "lta_rain_file", "other_rain_files", "output_folder", "period_from", "period_to",
    "pet_file", "radar_folder", "radar_pattern", "radar_polygon_id", "radar_processed_folder",
    "radar_scan_only", "rain_methods", "search_radius_km", "step_hours", "thiessen_weights"
  ),
  checks = c(
    "G", "area_km2", "as_rain", "boundary", "built", "built_se", "cells_x", "cells_y",
    "event_independent", "event_max_response_h", "flow", "gauge_names", "gauges", "grid", "h",
    "have_positions", "here", "inside_cells", "km", "latitude", "lta", "lta_catchment",
    "lta_gauges", "m", "missed_min_mm", "missed_share", "n", "near", "nearby_file", "nearest",
    "other_rain_files", "output_folder", "pe", "radar_at_gauges", "rain", "rain_variogram",
    "raw", "report", "ring", "say", "step_hours", "temperature_file", "thiessen_source",
    "thiessen_weights", "weight_sets", "weights", "xy", "year_start_month"
  ),
  decide = c(
    "area_km2", "average", "balance", "bankfull_stage_m", "bend_pct", "boundary", "built",
    "candidate_boot", "candidate_rating", "cell_grid", "clocks", "common", "data_folder",
    "drop_one_gauge", "dry_hours", "dry_rain_mm", "event_rain", "factor_test", "fit",
    "flood_median_rain", "flood_table", "floods", "flow", "flow_qc", "flow_station_wiski",
    "gauge_names", "gauges", "gauging_group", "gauging_station_id", "gauging_uncertainty",
    "gaugings_file", "grid", "h", "have_positions", "here", "located", "m", "mask", "missed",
    "missed_all", "missed_matrix", "missed_min_mm", "missed_pct", "missed_share",
    "missed_share_pct", "missing_pct", "names_r", "near", "output_folder", "pairs_rg", "pe",
    "period_from", "period_to", "pet_qc", "png_of", "radar_done", "rain", "rain_variogram",
    "rains", "rating_station_id", "ratings_file", "ratio_spread_of", "response", "say",
    "skipped", "stage_file", "stage_uncertainty_m", "step_hours", "top_stage_m", "weights",
    "weights_done", "weights_table", "year_start_month", "year_swing", "year_swing_where",
    "year_word", "years"
  ),
  report = c(
    "area_km2", "average", "balance", "band_label", "best", "boundary", "built", "candidate",
    "candidate_gap", "candidate_note", "candidate_skip", "cells", "clock_reference", "clocks",
    "common", "compared_from", "compared_to", "correction_from", "correction_to",
    "corrections", "diagnosis", "downloads", "draws", "factor_test", "fallback_error",
    "fc_choice", "flood_median_rain", "flood_response_h", "flood_table", "floods", "flow_qc",
    "follow_up", "gauge_names", "gauges", "gaugings", "gaugings_vs_rating", "geometry_weights",
    "grid", "grid_spacing_m", "handoff_band", "handoff_band_source", "handoff_error",
    "handoff_mask", "handoff_warnings", "have_positions", "in_force", "influence",
    "influence_note", "influence_seconds", "influence_skipped", "kriging_error",
    "largest_table", "limiting", "lta_catchment", "lta_check", "lta_correction",
    "lta_rain_file", "missed_all", "missed_by_most", "missed_min_mm", "missed_share",
    "missing_pct", "multiquadric_c", "n", "names_r", "other_rain_files", "out",
    "output_folder", "period_from", "period_to", "pet_qc", "radar_done", "radar_layouts",
    "radar_processed", "radar_season", "radar_table", "rain", "rain_settings",
    "rain_variogram", "ranking", "rating_band_share", "recommended", "record_check",
    "record_skip", "reference_rain", "response", "scores", "season_factors",
    "season_reference", "sigma", "skipped_methods", "stage_note", "step_hours",
    "structure_range", "thiessen_source", "thiessen_weights", "thin_floods", "top_floods",
    "variogram_note", "w", "warnings_for", "weight_sets", "weights_done", "weights_table",
    "window_h", "year_swing", "year_swing_where", "year_word", "years"
  ),
  settings_used = c(
    "blocks", "output_folder", "rain_settings", "report", "say"
  )
)

.rain_stage_outputs <- list(
  data = c(
    "G", "as_rain", "boundary", "built", "built_se", "cell_grid", "cells", "cells_x",
    "cells_y", "corrections", "downloads", "factor_test", "fit", "flow", "gauge_names",
    "gauges", "geometry_weights", "grid", "h", "have_positions", "here", "inside_cells", "km",
    "located", "lta", "lta_catchment", "lta_gauges", "m", "mask", "multiquadric_c", "n",
    "near", "nearby_file", "nearest", "pe", "radar_at_gauges", "radar_layouts",
    "radar_processed", "rain", "rain_variogram", "raw", "ring", "say", "season_factors",
    "skipped", "skipped_methods", "thiessen_source", "thiessen_weights", "weight_sets",
    "weights", "xy"
  ),
  checks = c(
    "average", "balance", "bend_pct", "clock_reference", "clocks", "common", "compared_from",
    "compared_to", "event_rain", "flood_median_rain", "flood_response_h", "flood_table",
    "floods", "flow", "flow_qc", "grid", "kriging_error", "largest_table", "limiting",
    "lta_check", "missed", "missed_all", "missed_by_most", "missed_floods", "missed_matrix",
    "missed_min_mm", "missed_pct", "missed_share", "missed_share_pct", "missing_pct",
    "names_r", "pairs_rg", "pe", "pet_qc", "png_of", "radar_done", "radar_table", "rains",
    "ratio_spread_of", "response", "scores", "sigma", "thin_floods", "top_floods",
    "variogram_note", "weight_sets", "weights_done", "weights_table", "window_h", "year_swing",
    "year_swing_where", "year_word", "years", "years_apart"
  ),
  decide = c(
    "band_label", "best", "candidate", "candidate_gap", "candidate_note", "candidate_skip",
    "diagnosis", "draws", "fallback_error", "fc_choice", "follow_up", "gaugings",
    "gaugings_vs_rating", "handoff_band", "handoff_band_source", "handoff_error",
    "handoff_mask", "handoff_warnings", "in_force", "influence", "influence_note",
    "influence_seconds", "influence_skipped", "out", "radar_season", "ranking",
    "rating_band_share", "recommended", "record_check", "record_skip", "reference_rain",
    "season_reference", "stage_note", "structure_range", "w", "warnings_for"
  ),
  report = c(
    "blocks"
  ),
  settings_used = c(
    ""
  )
)

# The stages read the names they are given through list2env(), which R CMD check cannot see.
utils::globalVariables(unique(unlist(.rain_stage_inputs)))
