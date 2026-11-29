# gauge_influence(): each gauge judged by what leaving it out does to the average.

test_that("the runoff ratio and the events missed, by hand", {
  # Flow 1 m3/s on 3.6 km2 at hourly steps is exactly 1 mm a step (1 x 1 x 3.6 / 3.6).
  n <- 200
  flow <- rep(1, n)
  floods <- data.frame(rain_start = 11, rain_end = 20, quickflow_mm = 1)
  full <- rep(2, n)                    # 2 mm a step: ratio 1 / 2 = 0.5
  without_a <- rep(4, n)               # twice the rain: ratio 0.25
  without_b <- full
  without_b[11:20] <- 0.2              # 2 mm over the event, under 0.25 x 10 = 2.5: missed
  r <- gauge_influence(list(full = full, a = without_a, b = without_b), flow, floods,
                       reference_mm = 10, dt = 1, area_km2 = 3.6)
  expect_equal(attr(r, "full")[["runoff_ratio"]], 0.5)
  expect_equal(r$runoff_ratio[1], 0.25)
  expect_equal(r$d_runoff_ratio[1], -0.25)
  # The full average gives 20 mm over the event: not missed. Without b, 2 mm: missed.
  expect_equal(attr(r, "full")[["missed_pct"]], 0)
  expect_equal(r$missed_pct, c(0, 100))
  expect_identical(r$verdict[2], "helps")
})

test_that("a noisy gauge harms, the one the river follows helps", {
  # The river follows the truth; gauge a catches it, gauge b is noise. The full average is
  # their mean, so leaving b out leaves the truth (the correlation rises: b harms) and leaving
  # a out leaves the noise (it falls: a helps).
  set.seed(4)
  n <- 24 * 200
  truth <- ifelse(stats::runif(n) < 0.05, stats::rexp(n, 0.5), 0)
  noise <- ifelse(stats::runif(n) < 0.05, stats::rexp(n, 0.5), 0)
  flow <- as.numeric(stats::filter(truth, 0.9, method = "recursive")) * 0.3 + 0.1
  floods <- data.frame(rain_start = 1, rain_end = n, quickflow_mm = 0)
  r <- gauge_influence(list(full = (truth + noise) / 2, a = noise, b = truth), flow, floods,
                       reference_mm = 0, dt = 1, area_km2 = 10)
  expect_identical(r$verdict, c("helps", "harms"))
  expect_lt(r$d_response_r[1], 0)
  expect_gt(r$d_response_r[2], 0)
  # No event reaches missed_min_mm: none scored, so none missed.
  expect_true(all(is.na(r$missed_pct)))
})

test_that("a gauge whose rain its neighbours carry adds little", {
  set.seed(5)
  n <- 24 * 100
  truth <- ifelse(stats::runif(n) < 0.05, stats::rexp(n, 0.5), 0)
  flow <- as.numeric(stats::filter(truth, 0.9, method = "recursive")) * 0.3 + 0.1
  floods <- data.frame(rain_start = 1, rain_end = n, quickflow_mm = 0)
  # Leaving the gauge out changes nothing: the same series.
  r <- gauge_influence(list(full = truth, a = truth), flow, floods, reference_mm = 0, dt = 1,
                       area_km2 = 10)
  expect_identical(r$verdict, "adds little")
  expect_equal(r$d_response_r, 0)
  expect_error(gauge_influence(list(full = truth), flow, floods, 0, 1, 10), "named list")
})
