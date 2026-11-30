# ============================================================ #
# Tool:         rain_rating
# Description:  The rain comparison's rating steps where the balance fails, as functions: why
#               the flow record cannot be checked, the stage downloaded through reach.io, the
#               gaugings and the rating in force read, and the candidate rating's band. The
#               calls to reach.io and reach.rate are passed in, as the package calls neither;
#               the files written stay in the script. Moved from
#               inst/scripts/compare_rain.R unchanged in what they do
#               (compare-rain-refactor-plan.md)
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-11-30
# Tier:         1
# Inputs:       Stage, m; gaugings and operational ratings, as reach.rate reads them
# Outputs:      A stage file in the data folder; gaugings, a candidate rating and its band
# Dependencies: data.table, logger
# ============================================================ #

# Why the flow record cannot be checked from stage, or NULL when it can: it needs a stage file
# (or a WISKI ID to download one), 15-minute data, and reach.rate.
.rain_record_skip <- function(stage_file, step_hours, has_reach_rate) {
  if (is.null(stage_file)) {
    "neither stage_file nor flow_station_wiski was given"
  } else if (step_hours != 0.25) {
    paste("it needs 15-minute data: flow averaged over a longer step is not the rating's flow at",
          "the step's mean stage")
  } else if (!has_reach_rate) {
    "it needs the reach.rate package: remotes::install_github(\"JonPayneEA/reach.rate\")"
  }
}

# The stage at a flow station downloaded to `path`, a year at a time: the station's 15-minute
# level measure, the qualified one first, from `find(id)` (reach.io::find_stations()); the
# requests' windows from `chunks(from, to)` and the readings from `fetch(measure, from, to)`,
# one request at a time. Missing readings become gaps; the file is written whole (time,
# value, quality).
.rain_download_stage <- function(wiski, path, period_from, period_to, find, chunks, fetch,
                                 say = function(...) invisible()) {
  found <- as.data.frame(find(as.character(wiski)))
  level <- found[found$parameter %in% "level" & found$period %in% "15min", ]
  level <- level[order(!grepl("qualified$", level$measure_notation)), ]
  if (!nrow(level)) stop("No 15-minute level at WISKI ID ", wiski, ".", call. = FALSE)
  windows <- chunks(period_from, period_to)
  say("  downloading stage at %s: %d year%s", wiski, nrow(windows),
      if (nrow(windows) == 1) "" else "s")
  readings <- data.table::rbindlist(lapply(seq_len(nrow(windows)), function(k) {
    fetch(level$measure_notation[1], windows$chunk_from[k], windows$chunk_to[k])
  }), fill = TRUE)
  if (!nrow(readings)) {
    stop("No stage readings for ", wiski, " in the dates asked.", call. = FALSE)
  }
  quality <- if ("quality" %in% names(readings)) readings$quality else NA_character_
  value <- as.numeric(readings$value)
  value[quality %in% "Missing"] <- NA
  data.table::fwrite(data.table::data.table(
    time = format(readings$dateTime, "%Y-%m-%d %H:%M:%S", tz = "UTC"), value = value,
    quality = quality), path)
  invisible(path)
}

# The gaugings or the ratings: a file name, read with `read(path)`; a data frame as exported,
# read with `read(x)`; or one already read, which has every column of `made_by_read`.
.rain_read_or_take <- function(x, read, made_by_read, data_folder) {
  if (!is.data.frame(x)) return(read(file.path(data_folder, x)))
  if (all(made_by_read %in% names(x))) x else read(x)
}

# The gaugings with a stage and a flow, the station's alone where `station_id` is given.
.rain_gaugings <- function(gaugings, station_id = NULL) {
  if (!is.null(station_id)) gaugings <- gaugings[gaugings$station_id %in% station_id, ]
  gaugings <- gaugings[is.finite(gaugings$stage_m) & is.finite(gaugings$discharge_cms), ]
  if (!nrow(gaugings)) stop("No gaugings with a stage and a flow in gaugings_file.", call. = FALSE)
  gaugings
}

# The rating in force: of the ratings that could be built (`tables`, by key), the one whose
# latest limb starts last.
.rain_in_force <- function(limbs, tables) {
  starts <- tapply(as.numeric(limbs$start_date), limbs$rating_key, max, na.rm = TRUE)
  intersect(names(sort(starts, decreasing = TRUE)), names(tables))[1]
}

# Runs `x` with reach.rate's log messages below a warning and its warnings muffled.
.rain_quietly <- function(x) {
  withCallingHandlers(logger::with_log_threshold(x, threshold = logger::WARN),
                      warning = function(w) invokeRestart("muffleWarning"))
}

# The candidate rating's band at each stage the record holds (to the millimetre; over the
# gauged range by the centimetre without a stage record), each with the steps it holds. With
# reach.rate's rating_uncertainty() (`has_e2`), the combined band where the shared gauging
# error is given, else sampling, and the range of other reasonable structures; otherwise the
# bootstrap's sampling band. Returns `hs`, `n_at`, `gauged`, `lims` (lower, median, upper, or
# NULL), `band_source`, `structure_range`, `bands_all` and `sources_done` (to write), and
# `notes`. `rr` holds reach.rate's rating_uncertainty, uncertainty_bands, rating_bootstrap
# and apply_rating_interval, passed in as the script calls them.
.rain_candidate_band <- function(candidate, stage, gaugings, has_e2, candidate_boot,
                                 gauging_uncertainty = NULL, gauging_group = NULL, rr) {
  notes <- NULL
  note_warning <- function(w) {
    notes <<- c(notes, sub("\\s+$", "", conditionMessage(w)))
    invokeRestart("muffleWarning")
  }
  lims <- NULL
  band_source <- NULL
  structure_range <- NULL
  bands_all <- NULL
  sources_done <- NULL
  gauged <- range(gaugings$stage_m)
  h_all <- if (!is.null(stage)) {
    round(stage[is.finite(stage)], 3)
  } else {
    seq(gauged[1], gauged[2], by = 0.01)
  }
  steps_at <- table(h_all)
  hs <- as.numeric(names(steps_at))
  n_at <- as.numeric(steps_at)
  if (has_e2) {
    uncertainty <- withCallingHandlers(
      tryCatch(
        logger::with_log_threshold(
          rr$rating_uncertainty(candidate, stage = hs, n_draws = max(candidate_boot, 100),
                                gauging_uncertainty = gauging_uncertainty,
                                group_by = gauging_group, seed = 1),
          threshold = logger::WARN),
        error = function(e) {
          notes <<- c(notes, paste("The candidate's band could not be made:", conditionMessage(e)))
          NULL
        }),
      warning = note_warning)
    if (!is.null(uncertainty)) {
      bands_all <- rr$uncertainty_bands(uncertainty)
      sources_done <- as.data.frame(uncertainty@assessed)
      done <- function(src) isTRUE(sources_done$assessed[sources_done$source == src])
      band_source <- if (done("combined")) "combined" else if (done("sampling")) "sampling"
      for (src in c("gauging", "combined")) {
        if (src %in% sources_done$source && !done(src)) {
          notes <- c(notes, sprintf("The %s band: %s", src,
                                    sources_done$reason[sources_done$source == src]))
        }
      }
      if (!is.null(band_source)) {
        bb <- bands_all[bands_all$source == band_source, ]
        k <- match(hs, bb$stage_m)
        lims <- data.frame(lower = bb$lower[k], median = bb$median[k], upper = bb$upper[k])
      }
      # Other reasonable structures, over the gauged range: a range, not an interval.
      sr <- bands_all[bands_all$source == "structure" & bands_all$support == "observed", ]
      if (nrow(sr)) {
        structure_range <- c(min(sr$min / sr$rating_cms - 1), max(sr$max / sr$rating_cms - 1))
      }
    }
  } else {
    boot <- tryCatch(rr$rating_bootstrap(candidate), error = function(e) NULL)
    if (!is.null(boot) && nrow(boot)) {
      iv <- .rain_quietly(rr$apply_rating_interval(data.frame(stage = hs), boot))
      lims <- data.frame(lower = iv$discharge_lower, median = iv$discharge_median,
                         upper = iv$discharge_upper)
      band_source <- "sampling (bootstrap)"
      notes <- c(notes, paste("This reach.rate has no rating_uncertainty(): the band is the",
                              "bootstrap's, sampling only. Update reach.rate for the band",
                              "with shared gauging error and the structural range."))
    }
  }
  list(hs = hs, n_at = n_at, gauged = gauged, lims = lims, band_source = band_source,
       structure_range = structure_range, bands_all = bands_all, sources_done = sources_done,
       notes = notes)
}
