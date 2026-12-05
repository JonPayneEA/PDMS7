# ============================================================ #
# Tool:         test_rain_ranking
# Description:  The rain comparison's ranking, warnings, recommendation and hand-off, on
#               hand-built series whose answers are worked by hand
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-11-30
# Tier:         1
# Inputs:       Hand-built measures, series and band curves
# Outputs:      testthat expectations
# Dependencies: testthat
# ============================================================ #

# Three series: a best on every measure, b in the middle, c worst; the totals and the lags
# alike, so the two measures set against the others tie.
three_series <- function() {
  data.frame(rain = c("c", "a", "b"), missing_pct = c(3, 1, 2),
             rain_mm_per_year = 1000, runoff_ratio = 0.5, loss_over_pet = 0.8,
             balance_problem = c(3, 1, 2), flagged_years = c(3, 1, 2),
             double_mass_bend_pct = c(3, 1, 2), response_r = c(0.5, 0.9, 0.7), lag_h = 4,
             event_wins = c(0, 2, 1), storm_size_r = c(0.1, 0.9, 0.5), dry_events = c(3, 1, 2),
             missed_events_pct = c(30, 10, 20), event_ratio_spread = c(3, 1, 2),
             year_swing_pct = 0)
}

# Guards: the mean of the measures' ranks, the order, and the range of places
test_that("the ranking orders the series by the mean of their ranks", {
  m <- three_series()
  # One event of each kind, so no draw changes anything: every draw gives the same places.
  events <- data.frame(winner = "a", dry = "", quickflow_mm = 1, a.rain_mm = 1, b.rain_mm = 1,
                       c.rain_mm = 1, check.names = FALSE)
  set.seed(42)
  before <- stats::runif(1)
  set.seed(42)
  r <- .rain_rank(m, events, n_floods = 1, redraw = function(k) stop("not called"))
  # The caller's random state is left as it was.
  expect_identical(stats::runif(1), before)
  # Twelve measures: on ten, a ranks 1, b 2 and c 3; on the two set against the others
  # (totals and lags all equal) all three tie at 2. Means: a (10 + 4) / 12 = 1.17,
  # b (20 + 4) / 12 = 2, c (30 + 4) / 12 = 2.83.
  expect_identical(r$rain, c("a", "b", "c"))
  expect_equal(r$mean_rank, c(1.17, 2, 2.83))
  expect_equal(r$total_apart_pct, c(0, 0, 0))
  expect_equal(r$lag_apart_h, c(0, 0, 0))
  expect_equal(r$place, 1:3)
  expect_equal(r$place_low, c(1, 2, 3))
  expect_equal(r$place_high, c(1, 2, 3))
  # b's lowest place, 2, is beyond a's highest, 1: apart from the best.
  expect_identical(r$apart_from_best, c(FALSE, TRUE, TRUE))
})

# Guards: the measures set against the others, by hand
test_that("totals and lags are set against the median", {
  m <- three_series()
  m$rain_mm_per_year <- c(1300, 1000, 1100)
  m$lag_h <- c(5, 2, 3)
  r <- .rain_rank(m, data.frame(), n_floods = 0, redraw = NULL)
  # Median total 1100: c 200 / 1100 = 18.2%, a 100 / 1100 = 9.1%, b 0%. Median lag 3 h: c
  # 2 h, a 1 h, b 0 h.
  expect_equal(r$total_apart_pct[match(c("a", "b", "c"), r$rain)], c(9.1, 0, 18.2))
  expect_equal(r$lag_apart_h[match(c("a", "b", "c"), r$rain)], c(1, 0, 2))
})

# Guards: each warning by its threshold
test_that("each series' warnings", {
  x <- data.frame(rain = "a", runoff_ratio = 1.1, loss_over_pet = 0.5,
                  double_mass_bend_pct = 0, lag_h = 2, dry_events = 0, missed_events_pct = 6,
                  year_swing_pct = 0, missing_pct = 0, total_apart_pct = 0, lag_apart_h = 0)
  w <- .rain_warnings(x, missed_share = 0.25, year_swing_where = list(a = ""))
  expect_identical(w[1], "more flow than rain: it under-catches or misses storms")
  expect_identical(w[2], paste("it missed 6% of the events scored (under 25% of the median",
                               "series' rain, or less than the quick flow)"))
  expect_length(w, 2)
  x$runoff_ratio <- 1
  x$missed_events_pct <- 5
  expect_null(.rain_warnings(x, 0.25, list(a = "")))
})

# Guards: the averages recommended, a near-copy passed over, a gauge never recommended, and the
# fewest-missed average added
test_that("the recommendation", {
  set.seed(3)
  base <- stats::rexp(100)
  other <- stats::rexp(100)
  # avg2 is avg1 scaled by 1.01: correlated 1, totals 1% apart, a near-copy.
  series <- list(g1 = base, avg1 = base, avg2 = 1.01 * base, avg3 = other)
  ranking <- data.frame(rain = c("g1", "avg1", "avg2", "avg3"), place = 1:4,
                        place_low = 1:4, place_high = 1:4, balance_problem = c(0, 0, 1, 0))
  names_r <- c("g1", "avg1", "avg2", "avg3")
  weights <- data.frame(rain = c("avg3", "avg1"), suggested_rain_error = c(0.2, 0.1))
  r <- .rain_recommend(ranking, series, common = rep(TRUE, 100),
                       averages = c("avg1", "avg2", "avg3"), missed_pct = c(0, 10, 0, 20),
                       missed_pct_90 = c("0 to 0", "5 to 15", "0 to 5", "10 to 30"),
                       names_r = names_r, weights = weights)
  rec <- r$recommended
  # avg1 first; avg2 a near-copy, passed over; avg3 next; then avg2 back as the average that
  # missed fewest events, 0% against avg1's 10%, its balance failing.
  expect_identical(rec$series, c("avg1", "avg3", "avg2"))
  expect_identical(rec$why[1:2], c("first by the data",
                                   "next by the data, and not a near-copy of those above it"))
  expect_identical(rec$why[3], paste(
    "fewest events missed among the averages: 0% (0 to 5 in 90% of draws), against 10% for",
    "avg1; its total fails the water balance, so check its scale before calibrating"))
  expect_equal(rec$rain_error, c(0.1, 0.2, NA))
  expect_identical(rec$places_90pct, c("2 to 2", "4 to 4", "3 to 3"))
  expect_identical(r$averages_ranked, c("avg1", "avg2", "avg3"))
  # The first weighted series in the ranking's order is avg1: its error to start from.
  expect_equal(r$fallback_error, 0.1)
  expect_true(is.na(.rain_recommend(ranking, series, rep(TRUE, 100), c("avg1", "avg3"),
                                    c(0, 10, 0, 20), rep("", 4), names_r)$fallback_error))
})

# Guards: the hand-off's mask and rating band
test_that("the hand-off's mask and band", {
  time <- as.POSIXct("2020-01-01", tz = "UTC") + 3600 * (0:9)
  floods <- data.frame(rain_start = c(1, 4, 7), flow_end = c(3, 6, 9))
  off <- data.frame(from = time[10], to = time[10], reason = "flow off the applied rating")
  m <- .rain_handoff_mask("avg1", c(TRUE, FALSE, TRUE), floods, time, off)
  expect_identical(m$from, time[c(1, 7, 10)])
  expect_identical(m$to, time[c(3, 9, 10)])
  expect_identical(m$reason, c("an event avg1 missed", "an event avg1 missed",
                               "flow off the applied rating"))
  expect_null(.rain_handoff_mask("avg1", c(FALSE, FALSE, FALSE), floods, time))
  # Band shares: 9 and 11 about 10 give -0.1 and 0.1; a lower above the median is held at 0;
  # a median of 0 and a repeated flow are dropped; the flows come out in order.
  curve <- data.frame(median_cms = c(20, 10, 0, 10), lower_cms = c(21, 9, 0, 8),
                      upper_cms = c(24, 11, 1, 12))
  b <- .rain_handoff_band(curve, "sampling")
  expect_equal(b$band$q, c(10, 20))
  expect_equal(b$band$lower, c(-0.1, 0))
  expect_equal(b$band$upper, c(0.1, 0.2))
  expect_match(b$source, "95% band from the gaugings \\(sampling\\)")
  # A hundred flows thinned to fifty.
  many <- data.frame(median_cms = 1:100, lower_cms = 0.9 * (1:100), upper_cms = 1.1 * (1:100))
  expect_identical(nrow(.rain_handoff_band(many, "x")$band), 50L)
  expect_null(.rain_handoff_band(NULL, "x")$band)
})
