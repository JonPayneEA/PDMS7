# ============================================================ #
# Tool:         test_rain_checks
# Description:  The rain comparison's checks of each series: balance, years, double-mass,
#               events, kriging error, weights, radar against gauges and clocks, on
#               hand-built series whose answers are worked by hand
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-11-30
# Tier:         1
# Inputs:       Hand-built series
# Outputs:      testthat expectations
# Dependencies: testthat
# ============================================================ #

# Guards: the balance's whole-record figures and the distance beyond its limits
test_that("the water balance of each series", {
  n <- 24 * 365 * 2
  time <- seq(as.POSIXct("2019-01-01", tz = "UTC"), by = 3600, length.out = n)
  # 0.5 mm an hour over 10 km2 is 0.5e-3 x 10e6 / 3600 = 1.3889 m3/s.
  flow <- rep(0.5e-3 * 10e6 / 3600, n)
  rains <- list(a = rep(1, n), b = rep(2, n))
  w <- .rain_balance(rains, flow, rep(0.5, n), time, rep(TRUE, n), area_km2 = 10,
                     step_hours = 1, year_start_month = 1)
  b <- w$balance
  # a: 1 mm an hour is 8766 mm a year; runoff ratio 0.5 / 1; loss 0.5 against PET 0.5, so 1.
  # b: runoff ratio 0.25; loss 1.5 against 0.5, so 3, which is 2 beyond the limit.
  expect_identical(b$rain, c("a", "b"))
  expect_equal(b$rain_mm_per_year, c(8766, 17532))
  expect_equal(b$runoff_ratio, c(0.5, 0.25))
  expect_equal(b$loss_over_pet, c(1, 3))
  expect_equal(b$balance_problem, c(0, 2))
  lta <- .rain_lta_check(b, gauge_names = "a", lta_gauges = 8000, lta_catchment = 20000)
  # a, a gauge, against its own cell's 8000; b against the catchment's 20000.
  expect_equal(lta$ratio, c(round(8766 / 8000, 3), round(17532 / 20000, 3)))
})

# Guards: each series' years against the median, the swing and where it falls
test_that("the years against each other", {
  years <- function(r) list(years = data.frame(period = c("2019", "2020", "2021"),
                                               flags = "", rain_mm = r))
  balances <- list(a = years(c(100, 110, 90)), b = years(c(100, 100, 100)),
                   c = years(c(100, 90, 110)))
  y <- .rain_year_departure(balances)
  # The median each year is 100: a departs 0, +10 and -10, a swing of 20; b none.
  expect_equal(unname(y$departure[, "a"]), c(0, 10, -10))
  expect_equal(y$swing, c(a = 20, b = 0, c = 20))
  expect_identical(y$swing_where$a, "2019 +0%, 2020 +10%, 2021 -10%")
  # With one complete year only, nothing swings.
  balances$a$years$flags <- c("incomplete", "incomplete", "")
  expect_equal(unname(.rain_year_departure(balances)$swing), c(0, 0, 0))
})

# Guards: the double-mass bend against the median series
test_that("the double-mass bend", {
  # The median each step is 1, so the reference's share runs 0.25, 0.5, 0.75, 1. c's runs 0.5,
  # 1, 1, 1: 0.5 ahead at the second step, a bend of 50%. a and b follow the median exactly.
  d <- .rain_double_mass(list(a = c(1, 1, 1, 1), b = c(1, 1, 1, 1), c = c(2, 2, 0, 0)),
                         rep(TRUE, 4))
  expect_equal(d$bend_pct, c(a = 0, b = 0, c = 50))
  expect_equal(d$cumulative$c$rain, c(0.5, 1, 1, 1))
})

# Guards: the events each series missed, scaled to the median total
test_that("the events missed", {
  floods <- data.frame(rain_start = c(1, 3), rain_end = c(2, 4), quickflow_mm = 1,
                       peak_flow = c(5, 3))
  rains <- list(a = c(5, 5, 5, 5), b = c(5, 5, 0, 0), c = c(4, 4, 4, 4))
  time <- as.POSIXct("2020-01-01", tz = "UTC") + 3600 * (0:3)
  s <- .rain_event_scores(rains, floods, time, rep(TRUE, 4),
                          data.frame(rain = c(2, 2)), missed_share = 0.25, missed_min_mm = 2)
  # Event rain: a 10 and 10, b 10 and 0, c 8 and 8; the medians 10 and 8. Totals 20, 10 and
  # 16, median 16: scales 0.8, 1.6 and 1. Scaled, b gives 0 for the second event, under its
  # quick flow of 1: missed. Every other scaled total is at least 8.
  expect_equal(unname(s$event_rain[, "b"]), c(10, 0))
  expect_equal(s$median_rain, c(10, 8))
  expect_equal(unname(s$rain_scale), c(0.8, 1.6, 1))
  expect_equal(unname(s$missed_pct), c(0, 50, 0))
  expect_identical(s$missed_floods$missed_by, "b")
  expect_identical(s$table$missed_events, c(0L, 1L, 0L))
  # The ratios of the events each series was scored on: b's second is quick flow over no rain,
  # left out.
  expect_true(is.na(s$seen[2, "b"]))
})

# Guards: the kriging error over an event, independent and shared
test_that("the kriging averages' error over each event", {
  floods <- data.frame(rain_start = 1, rain_end = 4)
  # Rain 1 a step and a standard error of 0.1 a step, over four steps: independent,
  # sqrt(4 x 0.01) / 4 = 0.05; shared, 0.4 / 4 = 0.1.
  k <- .rain_kriging_error(list(kriging = rep(0.1, 4)), list(kriging = rep(1, 4)), floods)
  expect_equal(c(k$error_independent, k$error_shared), c(0.05, 0.1))
  expect_null(.rain_kriging_error(list(), list(), floods))
})

# Guards: the weights recovered, the effective number of gauges and the single-gauge error
test_that("the weights and the error they pass on", {
  set.seed(5)
  g1 <- stats::rexp(200)
  g2 <- stats::rexp(200)
  rains <- list(g1 = g1, g2 = g2, avg = 0.25 * g1 + 0.75 * g2)
  # Three events: the gauges agree on the first, and differ by 4 either way on the others, so
  # the relative differences are 0, 0.4 and -0.4, their spread 0.4 and the single-gauge error
  # 100 x 0.4 / sqrt(2) = 28.3%.
  event_rain <- cbind(c(10, 12, 8), c(10, 8, 12), c(10, 9, 11))
  floods <- data.frame(rain_start = c(1, 50, 100), rain_end = c(10, 60, 110),
                       peak_flow = c(3, 2, 1))
  w <- .rain_weights(rains, c("g1", "g2"), list(), event_rain, floods, "given")
  expect_identical(w$averages, "avg")
  expect_equal(unname(w$weight_sets$avg), c(0.25, 0.75))
  expect_equal(w$sigma, 28.3)
  # The sum of squares 0.0625 + 0.5625 = 0.625: 1.6 effective gauges, an error factor of
  # sqrt(0.625) = 0.79, and a rain error of 0.283 x 0.7906 = 0.224.
  t <- w$table
  expect_equal(c(t$sum_of_squares, t$effective_gauges, t$error_factor), c(0.625, 1.6, 0.79))
  expect_equal(t$suggested_rain_error, 0.224)
  expect_match(t$source, "estimated, R2 1.000")
  expect_error(.rain_weights(rains, c("g1", "nope"), list(), event_rain, floods, ""),
               "not in rain_files")
})

# Guards: the radar against each gauge, by day and by season
test_that("the radar against the gauges", {
  time <- seq(as.POSIXct("2020-01-01", tz = "UTC"), by = 3600, length.out = 48)
  # Two January days: the gauge 10 mm a day, the radar 12. A third, partial day would be
  # left out; here there is none.
  G <- matrix(10 / 24, 48, 1, dimnames = list(NULL, "g1"))
  radar <- matrix(12 / 24, 48, 1, dimnames = list(NULL, "g1"))
  r <- .rain_radar_vs_gauges(G, radar, "g1", time, step_hours = 1)
  expect_identical(nrow(r$pairs), 2L)
  expect_equal(r$pairs$ratio, c(1.2, 1.2))
  expect_identical(r$pairs$season, c("Winter", "Winter"))
  expect_equal(c(r$table$ratio_all, r$table$ratio_winter), c(1.2, 1.2))
  expect_true(is.na(r$table$ratio_summer))
  # Under 1 mm a day in both: nothing to compare.
  expect_null(.rain_radar_vs_gauges(G / 100, radar, "g1", time, 1)$table)
  # Two gauges and no radar: no reference for the clocks.
  expect_null(.rain_clocks(time, cbind(G, g2 = G[, 1]), c("g1", "g2")))
})

# Guards: when a variogram's fit runs past its pairs
test_that("the variogram's note", {
  v <- list(range = 5000, empirical = data.frame(distance = c(1000, 3000),
                                                 semivariance = c(0.1, 0.2)))
  # The range, 5 km, beyond the farthest pair, 3 km; the nearest pair, 1 km, within a third of
  # the range (1.7 km), so the nugget rests on data.
  note <- .rain_variogram_note(v)
  expect_length(note, 1)
  expect_match(note, "range \\(5.0 km\\) lies beyond the farthest pair of gauges \\(3.0 km\\)")
  v$empirical$distance <- c(2000, 6000)
  expect_match(.rain_variogram_note(v), "No pair is closer than 2.0 km")
})

# Guards: an average rebuilt without each gauge, its weights renormalised over the rest
test_that("what each gauge adds", {
  n <- 48
  # Three gauges, g1 reading 2 mm a step and the others 1, equally weighted: the full average
  # is 4 / 3. Without g1 it is 1; without g2 or g3, (2 + 1) / 2 = 1.5. Against a flow of 0.5
  # mm a step the runoff ratios are 0.375 full, 0.5 without g1 and 1 / 3 without g2: g1 adds
  # 0.125 to the ratio by its absence, g2 takes 0.0417 away.
  rains <- list(g1 = rep(2, n), g2 = rep(1, n), g3 = rep(1, n), equal = rep(4 / 3, n))
  weights <- list(equal = c(g1 = 1 / 3, g2 = 1 / 3, g3 = 1 / 3))
  flow <- rep(0.5 * 10 / 3.6, n)
  floods <- data.frame(rain_start = 1, rain_end = n, quickflow_mm = 1)
  r <- .rain_influence(rains, c("g1", "g2", "g3"), weights, recommended = c("equal", "h19"),
                       ranked = c("equal", "h19"), built_names = "equal", flow = flow,
                       floods = floods, median_rain = 64, step_hours = 1, area_km2 = 10,
                       missed_share = 0.25, missed_min_mm = 2)
  i <- r$influence
  expect_identical(i$gauge, c("g1", "g2", "g3"))
  expect_equal(i$d_runoff_ratio, c(0.125, 1 / 3 - 0.375, 1 / 3 - 0.375))
  # The radar merge is not rebuilt.
  expect_identical(r$skipped, "h19")
  expect_null(r$note)
  # Nothing rebuildable among the averages built: the note, and no table.
  none <- .rain_influence(rains, c("g1", "g2", "g3"), list(), "h19", "h19", character(0), flow,
                          floods, 64, 1, 10, 0.25, 2)
  expect_null(none$influence)
  expect_match(none$note, "No average could be rebuilt")
})

# Guards: the raw radar's daily pairs, events and missing share, handed to radar_by_season()
test_that("the radar by season's inputs", {
  time <- seq(as.POSIXct("2020-01-01", tz = "UTC"), by = 3600, length.out = 48)
  # The best gauge average 10 mm a day, the radar 12; the radar missing 6 of the 48 steps the
  # average has, so the second day is incomplete and drops out, and the missing share is
  # 6 / 48 = 0.125. One event, peaking in January: winter.
  h19 <- rep(12 / 24, 48)
  h19[43:48] <- NA
  rains <- list(thiessen = rep(10 / 24, 48), h19 = h19)
  floods <- data.frame(peak_row = 10)
  seen <- NULL
  local_mocked_bindings(radar_by_season = function(pairs, events, missing_share) {
    seen <<- list(pairs = pairs, events = events, missing_share = missing_share)
    "verdict"
  })
  out <- .rain_radar_season(rains, "thiessen", NULL, time, 1, floods,
                            event_rain = cbind(5, 6))
  expect_identical(out, "verdict")
  expect_equal(unname(seen$pairs$gauge_mm), 10)
  expect_equal(unname(seen$pairs$radar_mm), 12)
  expect_identical(seen$pairs$month, 1L)
  expect_identical(seen$events$season, "winter")
  expect_equal(c(seen$events$reference_mm, seen$events$radar_mm), c(5, 6))
  expect_equal(seen$missing_share, 0.125)
})

# Guards: the dry steps, the stage spike, the band's label and its shares, by hand
test_that("where the balance fails: the pure steps", {
  # A two-step window: sums NA, 0, 1, 1, 0, 0, so dry at steps 2, 5 and 6.
  expect_identical(.rain_dry_steps(c(0, 0, 1, 0, 0, 0), step_hours = 1, dry_hours = 2,
                                   dry_rain_mm = 0.5),
                   c(FALSE, TRUE, FALSE, FALSE, TRUE, TRUE))
  time <- as.POSIXct("2020-01-01", tz = "UTC") + 3600 * (0:19)
  floods <- data.frame(peak_row = 5, peak_flow = 10, flow_start = 3, flow_end = 8)
  stage <- rep(0.5, 20)
  stage[5] <- 1
  # The highest stage at the event's peak: no note. A spike of 1.5 m at step 15, outside the
  # event and 0.5 m above its peak stage of 1 m: noted.
  expect_null(.rain_stage_note(stage, floods, time))
  stage[15] <- 1.5
  expect_match(.rain_stage_note(stage, floods, time),
               "highest stage, 1.50 m at 2020-01-01 14:00, is 0.50 m above")
  expect_null(.rain_stage_note(NULL, floods, time))
  expect_identical(.rain_band_label("combined", 0.03),
                   "sampling and a shared gauging error of 3%")
  expect_identical(.rain_band_label(NULL), "none")
  # Stages 1 and 2 held 1 and 3 steps; median flows 1 and 2, so the record's volume is 7.
  # Lower: 0.9 + 3 x 1.8 = 6.3, a share of -0.1; upper: 1.2 + 3 x 2.2 = 7.8, 7.8 / 7 - 1.
  lims <- data.frame(lower = c(0.9, 1.8), median = c(1, 2), upper = c(1.2, 2.2))
  b <- .rain_band_summary(c(1, 2), c(1, 3), lims, with_stage = TRUE, in_force_cms = c(1, 2),
                          gauged = c(1, 1.5))
  expect_equal(b$share, c(-0.1, 7.8 / 7 - 1))
  # Only stage 1 lies within the gauged range: its weight is 1 step x 1 m3/s.
  expect_equal(b$band$stage_m, 1)
  expect_equal(b$band$weight, 1)
  expect_null(.rain_band_summary(c(1, 2), c(1, 3), lims, with_stage = FALSE)$share)
})
