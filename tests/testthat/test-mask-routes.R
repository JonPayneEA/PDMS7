# ============================================================ #
# Tool:         test_mask_routes
# Description:  The calibration mask and the peak band in the Pareto search and the stress
#               tests, scored as calibrate_pdm() scores them
# Flode Module: standalone; target reach.hydro
# Author:       pdmS7 contributors
# Created:      2026-11-29
# Tier:         1
# Inputs:       Synthetic records from helper-calibration.R and hand-built vectors
# Outputs:      testthat expectations
# Dependencies: testthat
# ============================================================ #

multi_case <- function(d, observed, ...) {
  calibrate_pdm_multi(d$truth, d$forcing, observed, lower = c(fc = 0.6), upper = c(fc = 1.4),
                      objectives = c("nse_loss", "abs_bias"), n_samples = 4, starts = 1,
                      control = list(maxit = 6), warmup = 120, ...)
}

# Guards: a masked step is left out of the whole-record losses, exactly as a missing one is
test_that("a Pareto search with a mask scores as one with the masked flow missing", {
  d <- log_data(24 * 40)
  mask <- rep(TRUE, length(d$observed))
  mask[300:309] <- FALSE
  gone <- d$observed
  gone[300:309] <- NA
  # NSE and the volume error sum over the observed steps only, so a step masked and a step
  # missing drop out of both sums alike: every trial scores the same, so the archives match.
  masked <- multi_case(d, d$observed, mask = mask)
  missing <- multi_case(d, gone, start_flow = d$observed[is.finite(d$observed)][1L])
  expect_equal(masked$archive, missing$archive)
  expect_identical(masked$settings$mask, mask)
})

# Guards: a simulated flow inside the band scores as the observed flow
test_that("a band holding every simulated flow makes every loss zero", {
  d <- log_data(24 * 40)
  n <- length(d$observed)
  # Lower -1 and upper 1e6: every simulated flow from 0 to a million times the observed lies in
  # the band, so each scores as the observed flow. NSE is then 1 and the volume error 0.
  wide <- data.frame(lower = rep(-1, n), upper = rep(1e6, n))
  front <- multi_case(d, d$observed, band = wide)
  expect_equal(front$archive$loss_nse_loss, rep(0, nrow(front$archive)))
  expect_equal(front$archive$loss_abs_bias, rep(0, nrow(front$archive)))
})

# Guards: the check period is scored as the search was, and raw beside it
test_that("pareto_validate scores masked and raw", {
  d <- log_data(24 * 40)
  mask <- rep(TRUE, length(d$observed))
  mask[600:640] <- FALSE
  front <- multi_case(d, d$observed, mask = mask)
  checked <- pareto_validate(front, d$forcing, d$observed, 500:900)
  expect_true(all(c("check_loss_nse_loss", "raw_check_loss_nse_loss") %in%
                    names(checked$validation)))
  # Masked: the same as the check period with rows 600 to 640 missing. Raw: the same as with
  # no mask at all.
  gone <- d$observed
  gone[600:640] <- NA
  plain <- pareto_validate(front, d$forcing, gone, 500:900, mask = NULL)
  raw <- pareto_validate(front, d$forcing, d$observed, 500:900, mask = NULL)
  expect_equal(checked$validation$check_loss_nse_loss, plain$validation$check_loss_nse_loss)
  expect_equal(checked$validation$raw_check_loss_nse_loss, raw$validation$check_loss_nse_loss)
  # Without a mask or band there is no raw column: the one score is the raw score.
  expect_false("raw_check_loss_nse_loss" %in% names(raw$validation))
  expect_error(pareto_validate(front, d$forcing, d$observed, 500:900, mask = mask[-1]),
               "mask must be TRUE or FALSE")
})

# Guards: a project's front takes the registered mask, which it used to refuse
test_that("a logged front reads the project's mask", {
  folder <- tempfile("mask-pareto-")
  defer_to(function() unlink(folder, recursive = TRUE), environment()) # nolint
  as_person("Ann Custodian", "custodian", "ann") # nolint: object_usage_linter.
  d <- log_data()
  start_calibration_project(folder, "Test", "1", "Testing", 20, "Owner", "Steward")
  time <- d$forcing$time
  m <- calibration_mask(time, data.frame(from = time[600], to = time[640], reason = "by hand"))
  register_data(folder, d$forcing, d$observed, calibration = c(121, 700),
                validation = c(701, nrow(d$forcing)), wettest_years = 0, mask = m)
  start <- d$truth
  start$fc <- 0.9
  parent <- select_structure(folder, start, "Start.")$id
  e <- log_pareto_calibration(folder, parent, lower = c(fc = 0.8), upper = c(fc = 1.2),
                              objectives = c("nse_loss", "abs_bias"), n_samples = 3,
                              starts = 1, control = list(maxit = 4), check_share = 0.3,
                              reasoning = "Test.")
  # The check period, rows 527 to 700, holds the masked rows 600 to 640: scored both ways.
  expect_true(all(c("check_loss_nse_loss", "raw_check_loss_nse_loss") %in%
                    names(e$pareto$front)))
})

# Guards: a Pareto stage takes the mask, which it used to refuse
test_that("a trade-off stage takes the mask", {
  d <- log_data(24 * 40)
  stages <- pdm_stages(d$truth, polish = FALSE, pareto = c("nse_loss", "abs_bias"),
                       td_max = NULL)
  stages <- lapply(stages, function(s) {
    s$control <- list(maxit = 4)
    if (identical(s$objective, "pareto")) s$pareto$n_samples <- 3L
    s
  })
  mask <- rep(TRUE, length(d$observed))
  mask[600:640] <- FALSE
  fit <- calibrate_staged(d$truth, d$forcing, d$observed, stages = stages, warmup = 48,
                          control = list(maxit = 4), mask = mask)
  trade <- fit$stages[[length(fit$stages)]]
  expect_identical(trade$front$settings$mask, mask)
})

# Guards: the stress scores, masked and raw, by hand
test_that("the stress scores, masked and raw", {
  obs <- c(1, 2, 3, 4)
  sim <- c(1, 2, 3, 10)
  # Raw: squared errors 0, 0, 0, 36; the observed mean is 2.5, so the spread is 2.25 + 0.25 +
  # 0.25 + 2.25 = 5, and NSE = 1 - 36 / 5 = -6.2. The volume error is |16 / 10 - 1| = 0.6.
  # Masked, without step 4: the rest are perfect, NSE 1 and volume error 0.
  mask <- c(TRUE, TRUE, TRUE, FALSE)
  r <- .stress_rows(sim, obs, 0.01, mask, NULL)
  expect_identical(r$scoring, c("masked", "raw"))
  expect_equal(r$nse, c(1, -6.2))
  expect_equal(r$volume_error, c(0, 0.6))
  # A band of 10% either side holds 1.05 against 1: tolerated, it scores as 1, a perfect fit;
  # raw, the error 0.05 gives NSE 1 - 0.0025 / 5 = 0.9995.
  band <- data.frame(lower = rep(-0.1, 4), upper = rep(0.1, 4))
  r <- .stress_rows(c(1.05, 2, 3, 4), obs, 0.01, NULL, band)
  expect_equal(r$nse, c(1, 0.9995))
  # With neither, the two rows are the same.
  r <- .stress_rows(sim, obs, 0.01, NULL, NULL)
  expect_equal(unlist(r[1, -1]), unlist(r[2, -1]))
})

# Guards: the stress tests hand the mask to every calibration
test_that("the stress tests calibrate with the mask", {
  rain <- synthetic_rain("2010-10-01", years = 4, dt = 1, seed = 4)
  truth <- modifyList(pdm_presets("standard"), list(area_km2 = 20))
  m <- pdm_from_config(truth)
  f <- rain[c("time", "rain", "pet")]
  obs <- .run_flow(m, f, initial_state(m, 0.5), "q_m3s")
  # Thirty days of the 2012 water year masked: 720 hourly steps.
  mask <- rep(TRUE, length(obs))
  from <- which(f$time == as.POSIXct("2012-01-01", tz = "UTC"))
  mask[from + 0:719] <- FALSE
  sst <- split_sample_test(truth, f, obs, lower = c(fc = 0.5), upper = c(fc = 1.5),
                           start = "soil", control = list(maxit = 5), mask = mask)
  # Each calibration sees the mask: the one fitted on the years holding 2012 leaves out its
  # 720 steps, the other none of its own (its flow there is already missing).
  masked <- vapply(sst$fits, function(x) as.integer(x$scoring$masked_steps), integer(1))
  expect_identical(sort(unname(masked)), c(0L, 720L))
  expect_identical(nrow(sst$scores), 8L)
  expect_identical(sort(unique(sst$scores$scoring)), c("masked", "raw"))
  drift <- parameter_drift(truth, f, obs, lower = c(fc = 0.5), upper = c(fc = 1.5),
                           periods = 2L, start = "soil", control = list(maxit = 5),
                           mask = mask)
  expect_identical(nrow(drift$scores), 4L)
})

# Guards: scoring_inputs() builds the mask and the decisions, by dates or by rows alike
test_that("scoring_inputs builds the mask, the tolerance and the decisions", {
  s <- list(mask_periods = data.frame(from = "2015-10-02 00:00", to = "2015-10-02 05:00",
                                      reason = "by hand"))
  time <- seq(as.POSIXct("2015-10-01", tz = "UTC"), by = 3600, length.out = 48)
  by_rows <- scoring_inputs(s, time, calibration = c(1, 48))
  by_dates <- scoring_inputs(s, time, calibration = c("2015-10-01", "2015-10-02 23:00"))
  # Six of the 48 calibration steps masked: 12.5%.
  expect_identical(which(!by_rows$mask$keep), 25:30)
  expect_equal(by_rows$mask$share, 6 / 48)
  expect_equal(by_rows$mask$share, by_dates$mask$share)
  mask <- Filter(function(d) d$name == "mask", by_rows$decisions)[[1]]
  expect_identical(mask$chosen, "12.5% of the calibration window left out")
  # The defaults: forecast use stage, so no tolerance; the factor fixed, so no override.
  expect_null(by_rows$peak_tolerance)
  expect_null(by_rows$overrides)
  # A range given is searched, and a bad key is refused with its reason.
  expect_identical(scoring_inputs(list(rainfall_factor = c(0.9, 1.1)), time, c(1, 48))$overrides,
                   list(fc = c(0.9, 1.1)))
  expect_error(scoring_inputs(list(forecast_use = "maps"), time, c(1, 48)), "forecast_use")
  s$mask_quality <- "Suspect"
  expect_error(scoring_inputs(s, time, c(1, 48)), "needs a quality column")
})
