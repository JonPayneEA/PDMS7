# ============================================================ #
# Tool:         rain_ranking
# Description:  The rain comparison's decisions, as functions: the ranking of the series and
#               how sure its order is, each series' warnings, the series recommended for
#               calibration, and the hand-off's warnings, mask and rating band. Moved from
#               inst/scripts/compare_rain.R unchanged in what they compute
#               (compare-rain-refactor-plan.md)
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-11-30
# Tier:         1
# Inputs:       The rain comparison's measures, one row a series; its events and series
# Outputs:      Data frames and lists for compare_rain.R to write and report
# Dependencies: stats
# ============================================================ #

# The measures the ranking ranks on: lower is better for these, higher for the next.
.rain_better_low <- c("missing_pct", "balance_problem", "flagged_years", "double_mass_bend_pct",
                      "dry_events", "missed_events_pct", "event_ratio_spread", "total_apart_pct",
                      "lag_apart_h")
.rain_better_high <- c("response_r", "event_wins", "storm_size_r")

# Each measure's ranks, best first, one column a measure.
.rain_measure_ranks <- function(tab) {
  r <- cbind(sapply(.rain_better_low, function(m) rank(tab[[m]], ties.method = "average")),
             sapply(.rain_better_high, function(m) rank(-tab[[m]], ties.method = "average")))
  if (is.null(dim(r))) r <- matrix(r, nrow = 1)
  r
}

# The ranking. `measures` is one row a series, with `rain` and every measure but the two set
# against the others (total_apart_pct, lag_apart_h), which are added here: how far a series'
# total sits from the median of all the series, and its lag from their median lag. Each
# measure ranks the series and the overall rank is the mean; `place` is the order.
#
# How sure the order is: the events are drawn again with replacement `draws` times, and the
# event measures scored on each draw; the whole-record measures are kept. `place_low` and
# `place_high` are the 5% and 95% points of the places taken; `apart_from_best` marks a series
# whose range does not reach the leader's. `events` is the quick response's events (`winner`,
# `dry`, `quickflow_mm` or `peak_flow`, and `<series>.rain_mm`); `n_floods` the common events;
# `redraw(k)` the events missed and the ratio spread for the draw of common events `k`, one
# value a series in the order of `measures`. The draws use seed 1 and leave the caller's
# random state as it was, as the script always has.
.rain_rank <- function(measures, events, n_floods, redraw, draws = 200L) {
  ranking <- measures
  med_total <- stats::median(ranking$rain_mm_per_year)
  ranking$total_apart_pct <- round(100 * abs(ranking$rain_mm_per_year - med_total) / med_total,
                                   1)
  ranking$lag_apart_h <- abs(ranking$lag_h - stats::median(ranking$lag_h))
  ranks <- .rain_measure_ranks(ranking)
  ranking$mean_rank <- round(rowMeans(ranks), 2)
  ranking <- ranking[order(ranking$mean_rank), ]
  ranking$place <- seq_len(nrow(ranking))
  place_of <- function(tab) rank(rowMeans(.rain_measure_ranks(tab)), ties.method = "min")
  order_r <- match(ranking$rain, measures$rain)
  old_seed <- if (exists(".Random.seed", envir = globalenv())) {
    get(".Random.seed", envir = globalenv())
  }
  set.seed(1)
  places <- vapply(seq_len(draws), function(b) {
    tab <- ranking
    # The common events, drawn again: the events missed and the spread of their ratios.
    if (n_floods > 1) {
      k <- sample.int(n_floods, replace = TRUE)
      again <- redraw(k)
      tab$missed_events_pct <- again$missed_pct[order_r]
      tab$event_ratio_spread <- again$ratio_spread[order_r]
    }
    # The largest events the quick response was judged on, drawn again: the wins, the storm
    # sizes and the dry events.
    if (nrow(events) > 1) {
      j <- sample.int(nrow(events), replace = TRUE)
      ev <- events[j, , drop = FALSE]
      tab$event_wins <- vapply(tab$rain, function(n) sum(ev$winner == n, na.rm = TRUE), 0)
      size <- if (!is.null(ev$quickflow_mm)) ev$quickflow_mm else ev$peak_flow
      tab$storm_size_r <- vapply(tab$rain, function(n) {
        depth <- ev[[paste0(n, ".rain_mm")]]
        ok <- is.finite(depth) & is.finite(size)
        if (is.null(depth) || sum(ok) < 3 || stats::sd(depth[ok]) == 0) {
          0
        } else {
          stats::cor(depth[ok], size[ok])
        }
      }, 0)
      tab$dry_events <- vapply(tab$rain, function(n) {
        sum(vapply(strsplit(ev$dry, ";", fixed = TRUE), function(d) n %in% d, logical(1)))
      }, 0)
    }
    # Missing values rank last, as they would count against a series.
    for (m in c(.rain_better_low, .rain_better_high)) {
      tab[[m]][!is.finite(tab[[m]])] <- if (m %in% .rain_better_low) Inf else -Inf
    }
    place_of(tab)
  }, numeric(nrow(ranking)))
  if (!is.null(old_seed)) assign(".Random.seed", old_seed, envir = globalenv())
  if (is.null(dim(places))) places <- matrix(places, nrow = 1)
  ranking$place_low <- apply(places, 1, stats::quantile, 0.05, type = 1)
  ranking$place_high <- apply(places, 1, stats::quantile, 0.95, type = 1)
  ranking$apart_from_best <- ranking$place_low > ranking$place_high[1]
  ranking
}

# Plain-English warnings for one series, a row of the ranking. `missed_share` is the share of
# the median series' rain under which an event counts as missed; `year_swing_where` names, by
# series, the years its rain against the others' swung.
.rain_warnings <- function(x, missed_share, year_swing_where) {
  c(if (x$runoff_ratio > 1) "more flow than rain: it under-catches or misses storms",
    if (x$loss_over_pet > 1) "losses beyond what evaporation can take: too much rain",
    if (x$double_mass_bend_pct > 2) {
      sprintf("it bends %.0f%% from the other series", x$double_mass_bend_pct)
    },
    if (x$lag_h < 0) "the river rises before its rain: check its clock",
    if (x$dry_events > 1) sprintf("%d events it saw almost no rain for", x$dry_events),
    if (x$missed_events_pct > 5) {
      sprintf(paste("it missed %.0f%% of the events scored (under %.0f%% of the median",
                    "series' rain, or less than the quick flow)"),
              x$missed_events_pct, 100 * missed_share)
    },
    if (x$year_swing_pct > 5) {
      sprintf(paste("its rain against the others' moves %.0f points from year to year (%s):",
                    "check its record then"),
              x$year_swing_pct, year_swing_where[[x$rain]])
    },
    if (x$missing_pct > 5) sprintf("%.0f%% of its record is missing", x$missing_pct),
    if (x$total_apart_pct > 10) {
      sprintf("its total is %.0f%% from the median of the series", x$total_apart_pct)
    },
    if (x$lag_apart_h >= 1) {
      sprintf("its lag is %g h from the others': check its clock", x$lag_apart_h)
    })
}

# The radar-based series, of which the best may join the recommendation.
.rain_radar_series <- c("multiquadric_h19", "ked_h19", "h19_bias", "h19_season", "h19")

# The series recommended for calibration: up to three catchment averages in the ranking's
# order, each not a near-copy of one chosen before it (correlated above 0.995 step by step on
# the common steps, totals within 2%); the best radar-based one, if not among them, when its
# range of places reaches the leader's; and the average that missed fewest events, if none
# chosen missed as few. Single gauges are never recommended.
#
# `ranking` from .rain_rank(); `series` every series, by name; `common` the steps every series
# covers; `averages` the names of the catchment averages; `missed_pct`, `missed_pct_90` the
# events missed by each series and its 90% range, in the order of `names_r`; `weights` the
# weights table, or NULL where the weights were not worked out. Returns `recommended` (series,
# place, places_90pct, rain_error, file, why), `averages_ranked` and `fallback_error`, the
# rain error to start from for a series with none of its own.
.rain_recommend <- function(ranking, series, common, averages, missed_pct, missed_pct_90,
                            names_r, weights = NULL) {
  averages_ranked <- ranking$rain[ranking$rain %in% averages]
  near_copy <- function(a, b) {
    ok <- common & is.finite(series[[a]]) & is.finite(series[[b]])
    if (sum(ok) < 10) return(FALSE)
    stats::cor(series[[a]][ok], series[[b]][ok]) > 0.995 &&
      abs(sum(series[[a]][ok]) / sum(series[[b]][ok]) - 1) < 0.02
  }
  chosen <- character(0)
  reasons <- character(0)
  for (n in averages_ranked) {
    copy_of <- Filter(function(m) near_copy(n, m), chosen)
    if (length(copy_of)) next
    chosen <- c(chosen, n)
    reasons <- c(reasons, if (length(chosen) == 1) {
      "first by the data"
    } else {
      "next by the data, and not a near-copy of those above it"
    })
    if (length(chosen) == 3) break
  }
  radar_ranked <- intersect(averages_ranked, .rain_radar_series)
  if (length(radar_ranked) && !any(radar_ranked %in% chosen)) {
    r <- radar_ranked[1]
    if (ranking$place_low[ranking$rain == r] <= ranking$place_high[1]) {
      chosen <- c(chosen, r)
      reasons <- c(reasons, "the best radar-based series; its range of places reaches the first's")
    }
  }
  # The model cannot make an event it was given no rain for, whatever the ranking says.
  missed_of_average <- stats::setNames(missed_pct, names_r)[averages_ranked]
  fewest_missed <- names(which.min(missed_of_average))
  if (length(fewest_missed) && !fewest_missed %in% chosen &&
      missed_of_average[[fewest_missed]] < min(missed_of_average[chosen], Inf)) {
    i_fm <- match(fewest_missed, names_r)
    i_first <- match(chosen[1], names_r)
    chosen <- c(chosen, fewest_missed)
    reasons <- c(reasons, paste0(
      sprintf(paste("fewest events missed among the averages: %.0f%% (%s in 90%% of draws),",
                    "against %.0f%% for %s"),
              missed_pct[i_fm], missed_pct_90[i_fm], missed_pct[i_first], chosen[1]),
      if (ranking$balance_problem[ranking$rain == fewest_missed] > 0) {
        "; its total fails the water balance, so check its scale before calibrating"
      } else {
        ""
      }))
  }
  # The rain_error for each, from the weights where they were worked out.
  error_of <- function(n) {
    if (!is.null(weights) && n %in% weights$rain) {
      weights$suggested_rain_error[weights$rain == n]
    } else {
      NA_real_
    }
  }
  at <- match(chosen, ranking$rain)
  recommended <- data.frame(series = chosen,
                            place = ranking$place[at],
                            places_90pct = sprintf("%d to %d", ranking$place_low[at],
                                                   ranking$place_high[at]),
                            rain_error = vapply(chosen, error_of, 0),
                            file = file.path("catchment_rain", paste0(chosen, ".csv")),
                            why = reasons,
                            row.names = NULL)
  # A radar-based series has no rain_error of its own: the best gauge average's to start from.
  fallback_error <- if (!is.null(weights)) {
    first_weighted <- intersect(ranking$rain, weights$rain)[1]
    weights$suggested_rain_error[weights$rain == first_weighted]
  } else {
    NA_real_
  }
  if (!length(fallback_error)) fallback_error <- NA_real_
  list(recommended = recommended, averages_ranked = averages_ranked,
       fallback_error = fallback_error)
}

# The hand-off's mask: periods a calibration on the first series should leave out, never for
# being high. The events that series missed, from the start of the rain to the end of the flow
# (`missed` is TRUE for each common event the series missed; `floods` their rows; `time` the
# grid), and the flow off the applied rating from the record check, if there is one.
.rain_handoff_mask <- function(series, missed, floods, time, record_check = NULL) {
  rows <- which(missed)
  rbind(
    if (length(rows)) {
      data.frame(from = time[floods$rain_start[rows]], to = time[floods$flow_end[rows]],
                 reason = sprintf("an event %s missed", series))
    },
    if (!is.null(record_check) && nrow(record_check$off_curve)) {
      data.frame(from = record_check$off_curve$start, to = record_check$off_curve$end,
                 reason = "flow off the applied rating")
    })
}

# The hand-off's rating band, as shares of the flow, from the candidate rating's band curve
# (`median_cms`, `lower_cms`, `upper_cms`): at most 50 flows, for peak_band() interpolates
# between them on log flow. Returns `band` and `source`, both NULL without a usable curve.
.rain_handoff_band <- function(band_curve, band_label) {
  if (is.null(band_curve)) return(list(band = NULL, source = NULL))
  ok <- is.finite(band_curve$median_cms) & band_curve$median_cms > 0 &
    is.finite(band_curve$lower_cms) & is.finite(band_curve$upper_cms)
  if (!any(ok)) return(list(band = NULL, source = NULL))
  b <- band_curve[ok, ]
  band <- data.frame(q = b$median_cms,
                     lower = pmin(b$lower_cms / b$median_cms - 1, 0),
                     upper = pmax(b$upper_cms / b$median_cms - 1, 0))
  band <- band[!duplicated(band$q), ]
  band <- band[order(band$q), ]
  if (nrow(band) > 50) band <- band[unique(round(seq(1, nrow(band), length.out = 50))), ]
  list(band = band,
       source = sprintf(paste("the candidate rating's 95%% band from the gaugings (%s),",
                              "candidate_rating/candidate_band.csv"), band_label))
}
