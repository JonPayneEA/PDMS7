# ============================================================ #
# Tool:         rain_influence
# Description:  What each gauge adds to the averages recommended, and why the raw radar sits
#               apart from the gauges by season: the inputs gathered and the averages rebuilt
#               for gauge_influence() and radar_by_season(). Moved from
#               inst/scripts/compare_rain.R unchanged in what they compute
#               (compare-rain-refactor-plan.md)
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-11-30
# Tier:         1
# Inputs:       The rain series, the gauges and their weights, the events
# Outputs:      Data frames for compare_rain.R to write, plot and report
# Dependencies: stats
# ============================================================ #

# Each gauge-only average recommended for calibration (or, with only radar merges recommended,
# the best-ranked gauge-only average), rebuilt without each of its gauges in turn and scored
# by gauge_influence(). A weighted average is rebuilt from its weights renormalised over the
# gauges left; idw from the gauges' positions; the multiquadric and kriging with four gauges or
# more, so three remain. The radar merges are not rebuilt. A rebuild that fails is left out,
# and said with `say`.
#
# `located`, `cell_grid`, `mask` and `variogram` are the surfaces' inputs, NULL where there are
# none. `km_outside` is added where `boundary` and the gauges' positions are given. Returns
# `influence` (one row an average and gauge left out, or NULL), `skipped` (the recommended
# series not rebuildable) and `note`, said when nothing could be rebuilt.
.rain_influence <- function(rains, gauge_names, weights, recommended, ranked, built_names,
                            flow, floods, median_rain, step_hours, area_km2, missed_share,
                            missed_min_mm, located = NULL, cell_grid = NULL, mask = NULL,
                            variogram = NULL, boundary = NULL, gauges = NULL,
                            say = function(...) invisible()) {
  gauge_rain <- as.matrix(as.data.frame(rains[gauge_names], check.names = FALSE))
  rebuild_without <- function(method, g) {
    rest <- setdiff(gauge_names, g)
    if (method %in% names(weights)) {
      w <- weights[[method]]
      w <- w[setdiff(names(w), g)]
      w <- w[w > 0]
      if (!length(w)) return(NULL)
      if (method %in% c("equal", "equal_all")) w[] <- 1 / length(w)
      full_w <- stats::setNames(rep(0, length(gauge_names)), gauge_names)
      full_w[names(w)] <- w
      reporting <- !is.na(gauge_rain)
      share <- as.numeric(reporting %*% full_w)
      out <- as.numeric(ifelse(reporting, gauge_rain, 0) %*% full_w) / share
      out[share <= 0] <- NA
      return(out)
    }
    if (method %in% c("idw", "multiquadric", "kriging") && !is.null(located)) {
      if (method %in% c("kriging", "multiquadric") && length(rest) < 3) return(NULL)
      if (method == "kriging" && is.null(variogram)) return(NULL)
      sub <- gauge_rain[, rest, drop = FALSE]
      wet <- which(rowSums(sub > 0, na.rm = TRUE) > 0)
      out <- ifelse(rowSums(!is.na(sub)) > 0, 0, NA_real_)
      fit <- merge_rainfall(located[located$id %in% rest, ], sub[wet, , drop = FALSE],
                            cell_grid, mask, method = method,
                            variogram = if (method == "kriging") variogram)
      out[wet] <- fit$rain
      return(out)
    }
    NULL
  }
  gauges_of <- function(method) {
    if (method %in% names(weights)) names(weights[[method]])[weights[[method]] > 0] else
      gauge_names
  }
  rebuildable <- c(names(weights), "idw",
                   if (length(gauge_names) >= 4) c("multiquadric", "kriging"))
  targets <- intersect(recommended, rebuildable)
  skipped <- setdiff(recommended, rebuildable)
  # The radar merges rest on the gauges too, and a faulty gauge is likeliest to show there.
  if (!length(targets)) {
    targets <- utils::head(intersect(ranked, intersect(rebuildable, built_names)), 1)
  }
  say("What each gauge adds: %s", if (length(targets)) toString(targets) else "nothing to rebuild")
  influence <- do.call(rbind, lapply(targets, function(m) {
    gs <- gauges_of(m)
    if (length(gs) < 2) return(NULL)
    without <- lapply(stats::setNames(gs, gs), function(g) {
      tryCatch(rebuild_without(m, g), error = function(e) {
        say("  %s without %s not rebuilt: %s", m, g, conditionMessage(e))
        NULL
      })
    })
    without <- Filter(Negate(is.null), without)
    if (!length(without)) return(NULL)
    r <- gauge_influence(c(list(full = rains[[m]]), without), flow, floods, median_rain,
                         dt = step_hours, area_km2 = area_km2, missed_share = missed_share,
                         missed_min_mm = missed_min_mm)
    cbind(data.frame(average = m), r)
  }))
  note <- NULL
  if (is.null(influence) || !nrow(influence)) {
    note <- paste("No average could be rebuilt without a gauge: the radar merges are",
                  "not rebuilt, and the multiquadric and kriging need four gauges or",
                  "more, so three remain once one is dropped.")
  } else if (!is.null(boundary) && !is.null(gauges)) {
    influence$km_outside <- round(distance_to_boundary(
      gauges$x[match(influence$gauge, gauge_names)],
      gauges$y[match(influence$gauge, gauge_names)], boundary) / 1000, 1)
  }
  list(influence = influence, skipped = skipped, note = note)
}

# The raw radar (`h19`) against the gauges by season, through radar_by_season(): on the radar
# over each gauge against the gauge (`radar_pairs`, with month, gauge_mm and radar_mm) where
# those were read, otherwise on the catchment, day by day, against `reference`, the best-ranked
# gauge average; with the events' rain by season (summer April to September, by the peak) and
# the radar's missing share of the steps the reference has.
.rain_radar_season <- function(rains, reference, radar_pairs, time, step_hours, floods,
                               event_rain) {
  names_r <- names(rains)
  steps_a_day <- 24 / step_hours
  day_of <- as.Date(time)
  daily_total <- function(v) {
    total <- tapply(v, day_of, function(x) if (sum(!is.na(x)) == steps_a_day) sum(x) else NA)
    stats::setNames(as.numeric(total), names(total))
  }
  season_pairs <- if (!is.null(radar_pairs)) {
    radar_pairs[, c("month", "gauge_mm", "radar_mm")]
  } else {
    g_day <- daily_total(rains[[reference]])
    r_day <- daily_total(rains[["h19"]])
    both <- is.finite(g_day) & is.finite(r_day) & g_day >= 1 & r_day >= 1
    data.frame(month = as.integer(format(as.Date(names(g_day)[both]), "%m")),
               gauge_mm = g_day[both],
               radar_mm = r_day[both])
  }
  peak_month <- as.integer(format(time[floods$peak_row], "%m", tz = "UTC"))
  season_events <- data.frame(season = ifelse(peak_month %in% 4:9, "summer", "winter"),
                              radar_mm = event_rain[, match("h19", names_r)],
                              reference_mm = event_rain[, match(reference, names_r)])
  has_reference <- is.finite(rains[[reference]])
  radar_missing <- mean(!is.finite(rains[["h19"]][has_reference]))
  radar_by_season(season_pairs, events = season_events, missing_share = radar_missing)
}
