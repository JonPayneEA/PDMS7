# ============================================================ #
# Tool:         rain_checks
# Description:  The rain comparison's checks of each series, as functions: the water balance,
#               the years against each other, the double-mass bend, the events, the weights'
#               error, the radar against the gauges and the gauges' clocks. Moved from
#               inst/scripts/compare_rain.R unchanged in what they compute
#               (compare-rain-refactor-plan.md)
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-11-30
# Tier:         1
# Inputs:       Rain series, mm per step, on one grid; flow, m3/s; PET, mm per step
# Outputs:      Data frames and lists for compare_rain.R to write, plot and report
# Dependencies: stats
# ============================================================ #

# The water balance of each series, on the steps every series covers (`common`): gaps set to
# zero for the rain and missing for the flow there, so no series gains or loses rain from
# another's gaps. Returns `balances` (each series' water_balance()) and `balance`, one row a
# series: rain_mm_per_year over the common steps, runoff_ratio, loss_over_pet, flagged_years
# (flagged, not merely incomplete) and balance_problem, the distance beyond a runoff ratio of
# 1 or a loss of 1 times the PET.
.rain_balance <- function(rains, flow, pet, time, common, area_km2, step_hours,
                          year_start_month) {
  balances <- lapply(rains, function(r) {
    water_balance(data.frame(time = time, rain = ifelse(common, r, 0), pet = pet),
                  ifelse(common, flow, NA_real_), area_km2, water_year_start = year_start_month)
  })
  balance <- data.frame(
    rain = names(rains),
    rain_mm_per_year = round(vapply(balances, function(b) b$record$rain_mm, 0) /
                               (sum(common) * step_hours / 8766)),
    runoff_ratio = round(vapply(balances, function(b) b$record$runoff_ratio, 0), 3),
    loss_over_pet = round(vapply(balances, function(b) b$record$loss_over_pet, 0), 3),
    flagged_years = vapply(balances, function(b) {
      sum(nzchar(b$years$flags) & b$years$flags != "incomplete")
    }, 0L)
  )
  balance$balance_problem <- round(pmax(balance$runoff_ratio - 1, 0) +
                                     pmax(balance$loss_over_pet - 1, 0), 3)
  list(balances = balances, balance = balance)
}

# Each series' annual rain against the long-term average: a gauge against its own cell's
# (`lta_gauges`, by `gauge_names`), any other series against the catchment's.
.rain_lta_check <- function(balance, gauge_names, lta_gauges, lta_catchment) {
  lta_of <- ifelse(balance$rain %in% gauge_names,
                   lta_gauges[match(balance$rain, gauge_names)], lta_catchment)
  data.frame(rain = balance$rain, rain_mm_per_year = balance$rain_mm_per_year,
             lta_mm_per_year = round(lta_of),
             ratio = round(balance$rain_mm_per_year / lta_of, 3))
}

# Each series' rain each year against the median of all the series that year, per cent; the
# swing is the largest less the smallest departure over the complete years (0 with fewer than
# two), and `year_swing_where` lists each year's departure. `balances` from .rain_balance().
.rain_year_departure <- function(balances) {
  names_r <- names(balances)
  year_periods <- balances[[1]]$years$period
  year_complete <- !grepl("incomplete", balances[[1]]$years$flags)
  year_totals <- vapply(balances, function(b) b$years$rain_mm, numeric(length(year_periods)))
  if (is.null(dim(year_totals))) year_totals <- matrix(year_totals, nrow = 1)
  colnames(year_totals) <- names_r
  year_median <- apply(year_totals, 1, stats::median, na.rm = TRUE)
  year_departure <- 100 * (sweep(year_totals, 1, year_median, `/`) - 1)
  rownames(year_departure) <- year_periods
  swing_rows <- if (sum(year_complete) >= 2) year_complete else rep(FALSE, length(year_periods))
  year_swing <- vapply(names_r, function(n) {
    d <- year_departure[swing_rows, n]
    if (sum(is.finite(d)) < 2) 0 else round(max(d, na.rm = TRUE) - min(d, na.rm = TRUE), 1)
  }, 0)
  year_swing_where <- lapply(names_r, function(n) {
    d <- year_departure[swing_rows, n]
    paste(sprintf("%s %+.0f%%", year_periods[swing_rows], d), collapse = ", ")
  })
  names(year_swing_where) <- names_r
  list(periods = year_periods, complete = year_complete, departure = year_departure,
       swing = year_swing, swing_where = year_swing_where)
}

# Whether a variogram fit rests on the data or runs past it: a range beyond the farthest pair,
# or a nugget with no pair close enough to pin it, are extrapolations. NULL when neither.
.rain_variogram_note <- function(v) {
  e <- v$empirical
  e <- e[is.finite(e$semivariance), ]
  c(if (v$range > max(e$distance)) {
      sprintf(paste("The fitted range (%.1f km) lies beyond the farthest pair of gauges (%.1f km):",
                    "the points never level off, so the sill and the range are extrapolated."),
              v$range / 1000, max(e$distance) / 1000)
    },
    if (min(e$distance) > v$range / 3) {
      sprintf(paste("No pair is closer than %.1f km, so the nugget, where the line starts, is",
                    "extrapolated too."),
              min(e$distance) / 1000)
    })
}

# The double-mass curves: each series' cumulative rain on the common steps, as a share of its
# total, against that of the median of all the series step by step. Wet and dry spells fall on
# every series alike and cancel; what is left is a change in one series. `bend_pct` is the
# largest gap between a series' curve and the median's, in per cent.
.rain_double_mass <- function(rains, common) {
  reference <- apply(as.data.frame(rains), 1, stats::median)
  cum_share <- function(x) {
    x <- ifelse(common, x, 0)
    cumsum(x) / sum(x)
  }
  ref_share <- cum_share(reference)
  cumulative <- lapply(rains, function(r) data.frame(reference = ref_share, rain = cum_share(r)))
  bend_pct <- vapply(cumulative, function(d) round(100 * max(abs(d$rain - d$reference)), 1), 0)
  list(cumulative = cumulative, bend_pct = bend_pct)
}

# One common set of events, found on the average of all the series so no series picks its
# own, screened (small rises and gaps out) and kept where their quick flow is positive.
# Returns `average` (the series' mean each step, 0 where none), `found` (every event found),
# `floods` (those kept), `baseflow` and `response_h` (kept before subsetting drops the
# attributes) and `window_h` (the rain and flow windows, hours).
.rain_events <- function(rains, flow, time, step_hours, area_km2, max_response_h,
                         independent) {
  average <- rowMeans(as.data.frame(rains), na.rm = TRUE)
  average[!is.finite(average)] <- 0
  found <- screen_events(find_events(average, ifelse(is.finite(flow), flow, NA_real_), time,
                                     dt = step_hours, max_response_h = max_response_h,
                                     area_km2 = area_km2, independent = independent),
                         flow, exclude = c("small_rise", "gaps"))
  baseflow <- attr(found, "baseflow")
  response_h <- attr(found, "response")$response_h
  floods <- found[found$use & is.finite(found$quickflow_mm) & found$quickflow_mm > 0, ]
  window_h <- data.frame(rain = (floods$rain_end - floods$rain_start + 1) * step_hours,
                         flow = (floods$flow_end - floods$flow_start + 1) * step_hours)
  list(average = average, found = found, floods = floods, baseflow = baseflow,
       response_h = response_h, window_h = window_h)
}

# Each series over the common events: its rain over each event's rain window (missing if any
# step of it is), the event runoff ratios, and the events it missed. The yardstick is the
# median of the series over each event: a series missed an event when, scaled to the median
# of the series' totals, it recorded under `missed_share` of that or less than the event's
# quick flow; events the median gives under `missed_min_mm` are not scored. The missed share's
# range comes from 200 draws of the events (seed 2, the caller's random state kept).
#
# Returns the pieces the ranking and the report use: `event_rain`, `ratio`, `median_rain`,
# `rain_scale`; `missed_matrix(k, scale)` and `missed_share_pct(m)`, `ratio_spread_of(k, m)`
# for draws of events `k`; `missed_all`, `missed` (counts), `missed_pct`,
# `missed_pct_recorded` (unscaled), `spread`, `seen` (the ratios of the events scored on, for
# the box plot), `missed_floods` (one row an event missed, with the series that missed it),
# `missed_by_most`, `missed_low`, `missed_high` and `table`, one row a series.
.rain_event_scores <- function(rains, floods, flow_time, common, window_h, missed_share,
                               missed_min_mm) {
  names_r <- names(rains)
  event_rain <- vapply(rains, function(r) {
    vapply(seq_len(nrow(floods)), function(e) {
      w <- floods$rain_start[e]:floods$rain_end[e]
      if (any(!is.finite(r[w]))) NA_real_ else sum(r[w])
    }, 0)
  }, numeric(nrow(floods)))
  if (is.null(dim(event_rain))) event_rain <- matrix(event_rain, ncol = length(rains))
  ratio <- floods$quickflow_mm / event_rain
  median_rain <- apply(event_rain, 1, stats::median, na.rm = TRUE)
  series_total <- vapply(rains, function(r) sum(r[common]), 0)
  rain_scale <- stats::median(series_total) / series_total
  rain_scale[!is.finite(rain_scale)] <- 1
  missed_matrix <- function(k = seq_len(nrow(floods)), scale = rain_scale) {
    er <- event_rain[k, , drop = FALSE]
    med <- median_rain[k]
    scaled <- sweep(er, 2, scale, `*`)
    scored <- is.finite(er) & is.finite(med) & med >= missed_min_mm
    miss <- scored & (scaled < missed_share * med | floods$quickflow_mm[k] > scaled)
    list(missed = miss, scored = scored)
  }
  missed_share_pct <- function(m) 100 * colSums(m$missed) / pmax(colSums(m$scored), 1)
  # The spread of the log of the event runoff ratios, over the events each series was scored
  # on and did not miss.
  ratio_spread_of <- function(k, m) {
    seen_k <- ratio[k, , drop = FALSE]
    seen_k[!m$scored | m$missed | !is.finite(seen_k) | seen_k <= 0] <- NA
    apply(log(seen_k), 2, stats::sd, na.rm = TRUE)
  }
  missed_all <- missed_matrix()
  missed <- colSums(missed_all$missed)
  missed_pct <- round(missed_share_pct(missed_all), 1)
  missed_pct_recorded <- round(missed_share_pct(missed_matrix(scale = rep(1, length(rains)))),
                               1)
  spread <- round(ratio_spread_of(seq_len(nrow(floods)), missed_all), 3)
  seen <- ratio
  seen[!missed_all$scored | !is.finite(seen) | seen <= 0] <- NA
  missed_by <- apply(missed_all$missed, 1, function(m) paste(names_r[m], collapse = "; "))
  missed_count <- rowSums(missed_all$missed)
  missed_floods <- data.frame(
    rain_start = format(flow_time[floods$rain_start], "%Y-%m-%d %H:%M"),
    peak_m3s = round(floods$peak_flow, 2),
    quickflow_mm = round(floods$quickflow_mm, 1),
    median_rain_mm = round(median_rain, 1),
    rain_window_h = window_h$rain,
    series_missing = missed_count,
    series_scored = rowSums(missed_all$scored),
    missed_by = missed_by
  )[missed_count > 0, ]
  missed_floods <- missed_floods[order(-missed_floods$series_missing,
                                       -missed_floods$peak_m3s), ]
  missed_by_most <- missed_floods[missed_floods$series_missing >=
                                    missed_floods$series_scored / 2, ]
  seed_before <- if (exists(".Random.seed", envir = globalenv())) {
    get(".Random.seed", envir = globalenv())
  }
  set.seed(2)
  missed_draws <- vapply(seq_len(200), function(b) {
    k <- sample.int(nrow(floods), replace = TRUE)
    missed_share_pct(missed_matrix(k))
  }, numeric(length(rains)))
  if (!is.null(seed_before)) assign(".Random.seed", seed_before, envir = globalenv())
  if (is.null(dim(missed_draws))) missed_draws <- matrix(missed_draws, nrow = 1)
  missed_low <- apply(missed_draws, 1, stats::quantile, 0.05, na.rm = TRUE)
  missed_high <- apply(missed_draws, 1, stats::quantile, 0.95, na.rm = TRUE)
  table <- data.frame(rain = names_r,
                      events_scored = as.integer(colSums(missed_all$scored)),
                      missed_events = as.integer(missed),
                      missed_pct = missed_pct,
                      missed_pct_90 = sprintf("%.0f to %.0f", missed_low, missed_high),
                      missed_pct_as_recorded = missed_pct_recorded,
                      ratio_spread = spread)
  list(event_rain = event_rain, ratio = ratio, median_rain = median_rain,
       rain_scale = rain_scale, missed_matrix = missed_matrix,
       missed_share_pct = missed_share_pct, ratio_spread_of = ratio_spread_of,
       missed_all = missed_all, missed = missed, missed_pct = missed_pct,
       missed_pct_recorded = missed_pct_recorded, spread = spread, seen = seen,
       missed_floods = missed_floods, missed_by_most = missed_by_most,
       missed_low = missed_low, missed_high = missed_high, table = table)
}

# The kriging averages' error over each event, as a share of the event's rain: the steps'
# errors independent (the square root of the sum of their squares: the lower bound) or wholly
# shared (their sum: the upper). Events under 1 mm are left out. NULL without kriging errors.
.rain_kriging_error <- function(built_se, rains, floods) {
  if (!length(built_se)) return(NULL)
  do.call(rbind, lapply(names(built_se), function(n) {
    se <- built_se[[n]]
    r <- rains[[n]]
    shares <- vapply(seq_len(nrow(floods)), function(e) {
      w <- floods$rain_start[e]:floods$rain_end[e]
      total <- sum(r[w])
      if (!is.finite(total) || total < 1 || anyNA(se[w])) {
        c(NA_real_, NA_real_)
      } else {
        c(sqrt(sum(se[w]^2)), sum(se[w])) / total
      }
    }, numeric(2))
    data.frame(average = n,
               floods = sum(is.finite(shares[1, ])),
               error_independent = round(stats::median(shares[1, ], na.rm = TRUE), 3),
               error_shared = round(stats::median(shares[2, ], na.rm = TRUE), 3))
  }))
}

# The five largest events by peak flow, `top` (their rows), and `table`: each series' rain
# and runoff ratio over each.
.rain_largest_events <- function(floods, event_rain, ratio, names_r, time) {
  top <- utils::head(order(-floods$peak_flow), 5)
  table <- do.call(rbind, lapply(seq_along(top), function(k) {
    e <- top[k]
    data.frame(flood = k,
               rain_start = format(time[floods$rain_start[e]], "%Y-%m-%d %H:%M"),
               peak_m3s = round(floods$peak_flow[e], 2),
               quickflow_mm = round(floods$quickflow_mm[e], 1),
               rain = names_r,
               rain_mm = round(event_rain[e, ], 1),
               runoff_ratio = round(ratio[e, ], 2))
  }))
  list(top = top, table = table)
}

# How much of one gauge's random error survives into each weighted average. With weights w
# that add up to 1 and independent gauge errors of the same size, the average's error is the
# single gauge's error times sqrt(sum(w^2)), and 1 / sum(w^2) is the effective number of
# gauges. Weights adding up to something else are divided by their sum first. Weights not
# given are estimated by regressing the average on the gauges, without an intercept, over wet
# steps where every gauge and the average have a value. The single-gauge error comes from the
# gauges' disagreement over the events both saw at least 1 mm of (an upper limit).
#
# `rains` every series, by name; `gauge_series` the gauges' names; `weights` the weights given,
# by average; `event_rain` each series' rain over each event (columns in the order of
# `rains`); `floods` the events; `thiessen_source` how the Thiessen weights were found. Returns
# `averages`, `G` (the gauges as a matrix), `weight_sets`, `fit_r2`, `pair_error`, `sigma`
# (the median single-gauge error, per cent), `n_eff_series` (the effective number at each
# step, the weights renormalised over the gauges reporting), `largest` (the 20 largest
# events), `table` and `thin_floods` (the largest events that fell while a gauge was missing).
.rain_weights <- function(rains, gauge_series, weights, event_rain, floods, thiessen_source) {
  names_r <- names(rains)
  unknown <- setdiff(gauge_series, names_r)
  if (length(unknown)) {
    stop("gauge_series names series not in rain_files: ", toString(unknown), call. = FALSE)
  }
  # The radar-based series are not weightings of the gauges, so they are left out.
  averages <- setdiff(names_r, c(gauge_series, .rain_radar_series))
  G <- as.matrix(as.data.frame(rains[gauge_series]))
  given <- weights[intersect(names(weights), averages)]
  for (n in names(given)) {
    bad <- setdiff(names(given[[n]]), gauge_series)
    if (length(bad)) {
      stop("The weights for ", n, " name gauges not in gauge_series: ", toString(bad),
           call. = FALSE)
    }
  }
  fit_weights <- function(n) {
    y <- rains[[n]]
    ok <- stats::complete.cases(G) & is.finite(y) & (rowSums(G) > 0 | y > 0)
    fit <- stats::lm.fit(G[ok, , drop = FALSE], y[ok])
    w <- stats::setNames(as.numeric(fit$coefficients), gauge_series)
    w[!is.finite(w)] <- 0
    r2 <- 1 - sum(fit$residuals^2) / sum((y[ok] - mean(y[ok]))^2)
    list(weights = w, r2 = r2)
  }
  weight_sets <- list()
  fit_r2 <- list()
  for (n in averages) {
    if (n %in% names(given)) {
      w <- stats::setNames(rep(0, length(gauge_series)), gauge_series)
      w[names(given[[n]])] <- given[[n]]
      weight_sets[[n]] <- w
    } else {
      f <- fit_weights(n)
      weight_sets[[n]] <- f$weights
      fit_r2[[n]] <- f$r2
    }
  }
  pairs <- utils::combn(gauge_series, 2, simplify = FALSE)
  pair_error <- do.call(rbind, lapply(pairs, function(p) {
    a <- event_rain[, match(p[1], names_r)]
    b <- event_rain[, match(p[2], names_r)]
    k <- is.finite(a) & is.finite(b) & a >= 1 & b >= 1
    d <- (a[k] - b[k]) / ((a[k] + b[k]) / 2)
    data.frame(gauges = paste(p, collapse = " and "),
               floods = sum(k),
               single_gauge_error_pct = round(100 * stats::sd(d) / sqrt(2), 1))
  }))
  sigma <- stats::median(pair_error$single_gauge_error_pct, na.rm = TRUE)
  available <- !is.na(G)
  n_eff_series <- lapply(weight_sets, function(w) {
    wa <- sweep(available, 2, w, `*`)
    s <- rowSums(wa)
    out <- s^2 / rowSums(wa^2)
    out[!is.finite(out) | s <= 0] <- NA
    out
  })
  # How many of the 20 largest events fell while an average rested on under 1.5 gauges.
  largest <- utils::head(order(-floods$peak_flow), 20)
  low_in_flood <- vapply(n_eff_series, function(ne) {
    lows <- vapply(largest, function(e) {
      w <- floods$rain_start[e]:floods$rain_end[e]
      if (all(is.na(ne[w]))) NA else min(ne[w], na.rm = TRUE) < 1.5
    }, logical(1))
    sum(lows, na.rm = TRUE)
  }, numeric(1))
  table <- do.call(rbind, lapply(names(weight_sets), function(n) {
    w <- weight_sets[[n]]
    s2 <- sum((w / sum(w))^2)
    data.frame(
      rain = n,
      weights = paste(sprintf("%s %.3f", names(w)[w != 0], w[w != 0]), collapse = ", "),
      source = if (n == "thiessen") {
        thiessen_source
      } else if (n %in% c("equal", "equal_all")) {
        "equal"
      } else if (n %in% names(given)) {
        "given"
      } else {
        sprintf("estimated, R2 %.3f", fit_r2[[n]])
      },
      weights_sum = round(sum(w), 3),
      sum_of_squares = round(s2, 3),
      effective_gauges = round(1 / s2, 2),
      error_factor = round(sqrt(s2), 2),
      error_factor_rho_0.3 = round(sqrt(0.7 * s2 + 0.3), 2),
      error_factor_rho_0.5 = round(sqrt(0.5 * s2 + 0.5), 2),
      suggested_rain_error = round(sigma / 100 * sqrt(s2), 3),
      effective_gauges_p05 = round(stats::quantile(n_eff_series[[n]], 0.05, na.rm = TRUE), 2),
      largest_events_below_1.5 = as.integer(low_in_flood[[n]])
    )
  }))
  # The largest events that fell while a gauge was missing, so an average used fewer gauges
  # than it usually does.
  full_eff <- vapply(n_eff_series, function(ne) stats::quantile(ne, 0.95, na.rm = TRUE), 0)
  thin_floods <- largest[vapply(largest, function(e) {
    w <- floods$rain_start[e]:floods$rain_end[e]
    any(vapply(names(n_eff_series), function(n) {
      v <- n_eff_series[[n]][w]
      any(is.finite(v)) && min(v, na.rm = TRUE) < 0.9 * full_eff[[n]]
    }, logical(1)))
  }, logical(1))]
  list(averages = averages, G = G, weight_sets = weight_sets, fit_r2 = fit_r2,
       pair_error = pair_error, sigma = sigma, n_eff_series = n_eff_series,
       largest = largest, table = table, thin_floods = thin_floods)
}

# The radar against each gauge, day by day: the radar's total over the gauge against the
# gauge's own, on days complete in both with at least 1 mm in both. Returns `pairs` (one row a
# gauge-day: month, season, the two totals and their ratio) and `table` (one row a gauge: the
# median ratio over all days and each meteorological season, and winter over summer), both
# NULL without a day to compare.
.rain_radar_vs_gauges <- function(G, radar_at_gauges, gauge_names, time, step_hours) {
  day <- as.Date(time)
  steps_a_day <- 24 / step_hours
  daily <- function(v) {
    total <- tapply(v, day, function(x) if (sum(!is.na(x)) == steps_a_day) sum(x) else NA)
    stats::setNames(as.numeric(total), names(total))
  }
  pairs <- do.call(rbind, lapply(gauge_names, function(n) {
    g <- daily(G[, n])
    r <- daily(radar_at_gauges[, n])
    ok <- is.finite(g) & is.finite(r) & g >= 1 & r >= 1
    if (!any(ok)) return(NULL)
    d <- as.Date(names(g)[ok])
    data.frame(gauge = n, day = d, month = as.integer(format(d, "%m")), gauge_mm = g[ok],
               radar_mm = r[ok], ratio = r[ok] / g[ok])
  }))
  if (is.null(pairs) || !nrow(pairs)) return(list(pairs = pairs, table = NULL))
  season_of <- c("Winter", "Winter", "Spring", "Spring", "Spring", "Summer", "Summer",
                 "Summer", "Autumn", "Autumn", "Autumn", "Winter")
  pairs$season <- season_of[pairs$month]
  table <- do.call(rbind, lapply(split(pairs, pairs$gauge), function(p) {
    s <- tapply(p$ratio, p$season, stats::median)
    data.frame(gauge = p$gauge[1],
               days = nrow(p),
               ratio_all = round(stats::median(p$ratio), 2),
               ratio_winter = round(unname(s["Winter"]), 2),
               ratio_spring = round(unname(s["Spring"]), 2),
               ratio_summer = round(unname(s["Summer"]), 2),
               ratio_autumn = round(unname(s["Autumn"]), 2))
  }))
  table <- table[match(gauge_names, table$gauge), ]
  table <- table[!is.na(table$gauge), ]
  table$winter_over_summer <- round(table$ratio_winter / table$ratio_summer, 2)
  list(pairs = pairs, table = table)
}

# Each gauge's clock against the radar over it, or, without the radar, against the mean of the
# other gauges (which needs three gauges or more): clock_check()'s verdict, the summer and
# winter lags and wet steps, and why. NULL when neither reference is to hand.
.rain_clocks <- function(time, G, gauge_names, radar_at_gauges = NULL) {
  if (is.null(radar_at_gauges) && length(gauge_names) < 3) return(NULL)
  do.call(rbind, lapply(gauge_names, function(n) {
    reference <- if (!is.null(radar_at_gauges)) {
      radar_at_gauges[, n]
    } else {
      rowMeans(G[, setdiff(gauge_names, n), drop = FALSE], na.rm = TRUE)
    }
    ck <- clock_check(time, G[, n], reference)
    data.frame(gauge = n,
               verdict = ck$verdict,
               summer_lag_h = ck$lags$lag_h[1],
               winter_lag_h = ck$lags$lag_h[2],
               summer_wet_steps = ck$lags$wet_steps[1],
               winter_wet_steps = ck$lags$wet_steps[2],
               why = ck$why)
  }))
}
