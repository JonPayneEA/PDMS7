# ============================================================ #
# Tool:         test-postprocessing
# Description:  The error correction, 7_postprocessing: its settings and template; assess()'s
#               criteria at 15 and 60 minutes; the fixed-lead correction, the scores, the
#               recommendation rule and the Ljung-Box statistic, each by hand; and the module
#               end to end on the practice site, skipped without reach.postproc
# Flode Module: standalone; target reach.hydro
# Author:       pdmS7 contributors
# Created:      2026-12-06
# Tier:         1
# Inputs:       inst/examples/postproc.yml; the practice site of new_site(practice = TRUE)
# Outputs:      None
# Dependencies: testthat, yaml
# ============================================================ #

template <- function() system.file("examples", "postproc.yml", package = "pdmS7")

# Writes YAML lines to a temporary postproc.yml and returns its path.
postproc_file <- function(lines, env = parent.frame()) {
  file <- tempfile("postproc-", fileext = ".yml")
  writeLines(lines, file)
  defer_to(function() unlink(file), env)
  file
}

# Guards: the template and the defaults stay in step
test_that("the template reads back as the defaults", {
  s <- read_postproc_settings(template())
  expect_s3_class(s, "pdm_postproc_settings")
  expect_identical(names(unclass(s)), names(.postproc_defaults()))
  defaults <- .postproc_defaults()
  for (key in names(defaults)) expect_equal(s[[key]], defaults[[key]], info = key)
  # A folder stands for the postproc.yml in it.
  folder <- tempfile("postproc-folder-")
  dir.create(folder)
  on.exit(unlink(folder, recursive = TRUE), add = TRUE)
  file.copy(template(), file.path(folder, "postproc.yml"))
  expect_equal(unclass(read_postproc_settings(folder)), unclass(s), ignore_attr = TRUE)
})

test_that("a key may sit at the top level or in any group", {
  s <- read_postproc_settings(postproc_file(c("key_lead_h: 3", "feh:", "  order: 2")))
  expect_identical(s$key_lead_h, 3)
  expect_identical(s$order, 2)
  # Candidates come back simplest first, whatever order they are given in.
  s <- read_postproc_settings(postproc_file("candidates: [fitted, default]"))
  expect_identical(s$candidates, c("default", "fitted"))
})

test_that("every problem is reported at once", {
  # A key the module does not know stops the reading at once, naming it.
  expect_error(read_postproc_settings(postproc_file("colour: red")), "colour")
  file <- postproc_file(c("lead_times_h: [1, 3]", "key_lead_h: 2", "order: 4",
                          "candidates: [default, tjar]", "propwet: 0.4", "ma_order: 3",
                          "boxcox_lambda: 2", "warning_thresholds_m3s: [5, -1]"))
  err <- tryCatch(read_postproc_settings(file), error = conditionMessage)
  expect_match(err, "key_lead_h must be one of lead_times_h (1, 3), not 2.", fixed = TRUE)
  expect_match(err, "order must be 2 or 3", fixed = TRUE)
  expect_match(err, "candidates must name one or more of default, family, fitted, arma",
               fixed = TRUE)
  expect_match(err, "ma_order must be 1 or 2", fixed = TRUE)
  expect_match(err, "boxcox_lambda must be a power from 0", fixed = TRUE)
  expect_match(err, "warning_thresholds_m3s must be flows in m3/s", fixed = TRUE)
  expect_match(err, "give all three, or none (dplbar, dpsbar missing)", fixed = TRUE)
})

test_that("settings changed in R are checked again", {
  s <- read_postproc_settings(template())
  s$key_lead_h <- 4
  expect_identical(read_postproc_settings(s)$key_lead_h, 4)
  s$key_lead_h <- 7
  expect_error(read_postproc_settings(s), "key_lead_h must be one of lead_times_h")
})

test_that("new_catchment() writes postproc.yml and never overwrites it", {
  folder <- file.path(tempfile("catchment-"), "My_River")
  on.exit(unlink(dirname(folder), recursive = TRUE), add = TRUE)
  suppressMessages(new_catchment(folder))
  file <- file.path(folder, "postproc.yml")
  expect_identical(readLines(file), readLines(template()))
  writeLines("key_lead_h: 3", file)
  said <- testthat::capture_messages(new_catchment(folder))
  expect_match(said, "Kept as they were.*postproc.yml", all = FALSE)
  expect_identical(readLines(file), "key_lead_h: 3")
})

# Guards: assess()'s criteria in model steps, from the hours reach.postproc sets for 15 minutes
test_that("the criteria are 60 and 2 hours at any step", {
  # 15 minutes: 60 h is 240 steps and 2 h is 8, reach.postproc's own defaults.
  expect_identical(.pp_criteria(15), list(maximum_decay_time = 240,
                                          minimum_useful_decay_time = 8))
  # Hourly: 60 and 2 steps.
  expect_identical(.pp_criteria(60), list(maximum_decay_time = 60,
                                          minimum_useful_decay_time = 2))
  expect_identical(.pp_lead_steps(c(1, 2, 0.5), dt = 1), c(1L, 2L, NA))
  expect_identical(.pp_lead_steps(c(1, 2, 0.5), dt = 0.25), c(4L, 8L, 2L))
})

# Guards: the fixed-lead correction, by hand
test_that("the lead weights are the forecast from each unit error", {
  # AR(1), a = 0.9: three steps ahead, 0.9^3 = 0.729.
  expect_equal(.pp_lead_weights(0.9, 3), 0.729)
  # AR(2), a = (0.5, 0.3), from errors e0 (newest) and e-1:
  #   e1 = 0.5 e0 + 0.3 e-1
  #   e2 = 0.5 e1 + 0.3 e0 = 0.55 e0 + 0.15 e-1
  expect_equal(.pp_lead_weights(c(0.5, 0.3), 1), c(0.5, 0.3))
  expect_equal(.pp_lead_weights(c(0.5, 0.3), 2), c(0.55, 0.15))
})

test_that("the correction at each row comes from the errors lead steps before", {
  # AR(1), a = 0.5, two steps ahead: a weight of 0.25 on the error two rows back.
  expect_equal(.pp_fixed_lead(c(1, 2, 3, 4, 5), 0.5, 2), c(NA, NA, 0.25, 0.5, 0.75))
  # AR(2), a = (0.5, 0.3), one step ahead: 0.5 e[i-1] + 0.3 e[i-2]; a missing error spoils
  # both rows it feeds.
  expect_equal(.pp_fixed_lead(c(1, 2, NA, 4, 5), c(0.5, 0.3), 1),
               c(NA, NA, 0.5 * 2 + 0.3 * 1, NA, NA))
  # A lead longer than the series: nothing to start from.
  expect_true(all(is.na(.pp_fixed_lead(c(1, 2), 0.5, 3))))
})

test_that("the correction matches reach.postproc's fixed_lead_ar()", {
  skip_if_not_installed("reach.postproc")
  set.seed(4)
  n <- 60
  observed <- 10 + cumsum(stats::rnorm(n, 0, 0.3))
  simulated <- observed - stats::filter(stats::rnorm(n, 0, 0.2), 0.8, "recursive")
  data <- data.frame(date_time = seq(as.POSIXct("2020-01-01", tz = "UTC"), by = 900,
                                     length.out = n),
                     observed = observed, simulated = as.numeric(simulated))
  set <- reach.postproc::default_ar_parameters()
  theirs <- reach.postproc::fixed_lead_ar(set, data, lead_times_minutes = c(15, 60, 120),
                                          time_step_minutes = 15)@series
  for (L in c(1L, 4L, 8L)) {
    ours <- .pp_fixed_lead(data$observed - data$simulated, set@coefficients, L)
    expect_equal(ours, theirs$ar_error[theirs$lead_time_minutes == 15 * L], info = L)
  }
})

test_that("the scores leave out rows with anything missing", {
  observed <- c(2, 4, 6)
  simulated <- c(1, 4, 8)
  correction <- c(1, NA, -1)
  # Rows 1 and 3. No updating: |2 - 1| and |6 - 8|, mean 1.5. Updated: |2 - 1 - 1| = 0 and
  # |6 - 8 + 1| = 1, mean 0.5.
  expect_equal(.pp_mae(observed, simulated, correction, 1:3),
               c(steps = 2, mae_none = 1.5, mae_updated = 0.5))
  expect_equal(.pp_mae(observed, simulated, correction, 2L)[["steps"]], 0)
})

# Guards: the recommendation rule (postprocessing-plan.md, decision 5)
test_that("the lowest error wins, unless a simpler set is within 2%", {
  scores <- function(passed, mae, eligible = c(TRUE, TRUE, TRUE), none = 0.5) {
    data.frame(set = c("default", "family", "fitted"), eligible = eligible, passed = passed,
               mae_updated = mae, mae_none = none)
  }
  # The fitted set is lowest, 0.090; 2% above it is 0.0918, which neither other set meets.
  r <- .pp_recommend(scores(c(TRUE, TRUE, TRUE), c(0.100, 0.099, 0.090)))
  expect_identical(r$set, "fitted")
  expect_match(r$reason, "lowest error")
  # The fitted set is lowest, 0.099; 2% above it is 0.10098, which the family meets (0.100):
  # the family is simpler, so it wins. The default fails the checks.
  r <- .pp_recommend(scores(c(FALSE, TRUE, TRUE), c(0.090, 0.100, 0.099)))
  expect_identical(r$set, "family")
  expect_match(r$reason, "Within 2% of the lowest error (fitted)", fixed = TRUE)
  # The default may not be recommended (a model not at 15 minutes): the family wins though the
  # default is lower.
  r <- .pp_recommend(scores(c(TRUE, TRUE, TRUE), c(0.050, 0.100, 0.120),
                            eligible = c(FALSE, TRUE, TRUE)))
  expect_identical(r$set, "family")
  # None beats no updating: none.
  r <- .pp_recommend(scores(c(TRUE, TRUE, TRUE), c(0.6, 0.7, 0.8)))
  expect_true(is.na(r$set))
  expect_match(r$reason, "beats no updating")
  # None passes: none.
  r <- .pp_recommend(scores(c(FALSE, FALSE, FALSE), c(0.1, 0.1, 0.1)))
  expect_true(is.na(r$set))
  expect_match(r$reason, "passes the checks")
})

test_that("within 2%, an AR set wins over the ARMA set", {
  scores <- function(mae) {
    data.frame(set = c("fitted", "arma"), eligible = TRUE, passed = TRUE, mae_updated = mae,
               mae_none = 0.5)
  }
  # The ARMA set is lowest, 0.100; 2% above it is 0.102, which the fitted set (0.101) meets.
  r <- .pp_recommend(scores(c(0.101, 0.100)))
  expect_identical(r$set, "fitted")
  expect_match(r$reason, "Within 2% of the lowest error (arma)", fixed = TRUE)
  # The ARMA set is lowest, 0.097; 2% above it is 0.09894, which the fitted set (0.101) misses.
  expect_identical(.pp_recommend(scores(c(0.101, 0.097)))$set, "arma")
})

# Guards: the ARMA corrections (postprocessing-plan.md, item 1)
test_that("an ARMA set's lead weights fall on the last errors and innovations", {
  # a = 0.5, b = 0.4. One step ahead: 0.5 e_t + 0.4 r_t. Two steps ahead the next innovation is
  # zero, so 0.5 (0.5 e_t + 0.4 r_t) = 0.25 e_t + 0.2 r_t.
  expect_equal(.pp_arma_lead_weights(0.5, 0.4, 1), list(errors = 0.5, innovations = 0.4))
  expect_equal(.pp_arma_lead_weights(0.5, 0.4, 2), list(errors = 0.25, innovations = 0.2))
  # With no MA part the error weights are the AR set's.
  a <- c(1.765, -0.72625, -0.040656)
  w <- .pp_arma_lead_weights(a, numeric(), 4)
  expect_equal(w$errors, .pp_lead_weights(a, 4))
  expect_length(w$innovations, 0)
})

test_that("the ARMA correction at each row comes from the errors and innovations before it", {
  errors <- c(1, 2, 3, 4)
  # The innovations of e_t = 0.5 e_{t-1} + r_t + 0.4 r_{t-1}: none at row 1;
  # r_2 = 2 - 0.5 * 1 = 1.5; r_3 = 3 - 0.5 * 2 - 0.4 * 1.5 = 1.4;
  # r_4 = 4 - 0.5 * 3 - 0.4 * 1.4 = 1.94.
  r <- c(NA, 1.5, 1.4, 1.94)
  # One step: row 3, 0.5 * 2 + 0.4 * 1.5 = 1.6; row 4, 0.5 * 3 + 0.4 * 1.4 = 2.06.
  expect_equal(.pp_fixed_lead_arma(errors, r, 0.5, 0.4, 1L), c(NA, NA, 1.6, 2.06))
  # Two steps: row 4, from row 2, 0.25 * 2 + 0.2 * 1.5 = 0.8.
  expect_equal(.pp_fixed_lead_arma(errors, r, 0.5, 0.4, 2L), c(NA, NA, NA, 0.8))
  # With no MA part it is the AR correction.
  expect_equal(.pp_fixed_lead_arma(errors, NULL, 0.5, numeric(), 1L),
               .pp_fixed_lead(errors, 0.5, 1L))
})

test_that("the ARMA correction matches reach.postproc's fixed_lead_arma()", {
  skip_if_not_installed("reach.postproc", "0.13.0")
  set.seed(7)
  n <- 80
  observed <- 10 + cumsum(stats::rnorm(n, 0, 0.3))
  simulated <- observed - stats::filter(stats::rnorm(n, 0, 0.2), 0.8, "recursive")
  observed[30] <- NA
  data <- data.frame(date_time = seq(as.POSIXct("2020-01-01", tz = "UTC"), by = 900,
                                     length.out = n),
                     observed = observed, simulated = as.numeric(simulated))
  set <- reach.postproc::arma_parameters(c(0.9, -0.1), 0.3)
  theirs <- reach.postproc::fixed_lead_arma(set, data, lead_times_minutes = c(15, 60))@series
  e <- data$observed - data$simulated
  r <- reach.postproc::arma_innovations(e, set)
  for (L in c(1L, 4L)) {
    ours <- .pp_fixed_lead_arma(e, r, c(0.9, -0.1), 0.3, L)
    expect_equal(ours, theirs$ar_error[theirs$lead_time_minutes == 15 * L], info = L)
  }
})

# Guards: the band the innovations give (item 14)
test_that("the impulse weights and the band follow from the coefficients", {
  # a = 0.5, b = 0.4: psi_0 = 1, psi_1 = 0.5 * 1 + 0.4 = 0.9, psi_2 = 0.5 * 0.9 = 0.45.
  expect_equal(.pp_psi(0.5, 0.4, 3), c(1, 0.9, 0.45))
  # AR(2), a = (1, -0.25): psi_1 = 1, psi_2 = 1 * 1 - 0.25 * 1 = 0.75.
  expect_equal(.pp_psi(c(1, -0.25), numeric(), 3), c(1, 1, 0.75))
  # sigma 2, two steps ahead, 95%: 1.959964 * 2 * sqrt(1 + 0.9^2).
  expect_equal(.pp_band_halfwidth(2, 0.5, 0.4, 2), stats::qnorm(0.975) * 2 * sqrt(1.81))
  # One step ahead the band is the innovation's alone.
  expect_equal(.pp_band_halfwidth(2, 0.5, 0.4, 1, level = 0.9), stats::qnorm(0.95) * 2)
})

# Guards: Box-Cox as FEWS documents it, with no offset (item 9)
test_that("the Box-Cox transformation and its inverse", {
  # lambda 0.5: (4^0.5 - 1) / 0.5 = 2; (0 - 1) / 0.5 = -2.
  expect_equal(.pp_boxcox(c(4, 0), 0.5), c(2, -2))
  expect_equal(.pp_boxcox_inverse(c(2, -2), 0.5), c(4, 0))
  # Below -1 / lambda there is no flow: 0.
  expect_equal(.pp_boxcox_inverse(-3, 0.5), 0)
  # lambda 0 is the natural log, which a flow of 0 does not have.
  expect_equal(.pp_boxcox(c(exp(1), 0), 0), c(1, NA))
  expect_equal(.pp_boxcox_inverse(1, 0), exp(1))
  expect_true(is.na(.pp_boxcox(-1, 0.5)))
})

# Guards: water years run from October (item 11)
test_that("water years run October to September", {
  t <- as.POSIXct(c("2019-09-30 23:00", "2019-10-01 00:00", "1999-12-25 12:00"), tz = "UTC")
  expect_identical(.pp_water_year(t), c("2018-19", "2019-20", "1999-00"))
})

# Guards: the hand-off as FEWS' parameters block
test_that("the recommended set is written as FEWS' parameters block", {
  f <- .pp_fews_parameters(c(a_1 = 1.8, a_2 = -0.9), 0.3)
  expect_false(f$orderSelection)
  expect_identical(c(f$order_ar, f$order_ma), c(2L, 1L))
  expect_identical(vapply(f$parameters, `[[`, "", "type"), c("ar", "ar", "ma"))
  expect_identical(vapply(f$parameters, `[[`, 0L, "order"), c(1L, 2L, 1L))
  expect_identical(vapply(f$parameters, `[[`, 0, "value"), c(1.8, -0.9, 0.3))
  expect_identical(.pp_fews_parameters(0.8)$order_ma, 0L)
})

test_that("the warning thresholds: postproc.yml's, else site.yml's", {
  pp <- list(warning_thresholds_m3s = c(5, 12))
  th <- .pp_thresholds(pp, list(), NULL, NULL, 1)
  expect_identical(unname(th$levels), c(5, 12))
  expect_identical(th$source, "postproc.yml")
  th <- .pp_thresholds(list(), list(thresholds = data.frame(name = "Alert", value = 7)),
                       NULL, NULL, 1)
  expect_identical(th$levels, c(Alert = 7))
  expect_identical(th$source, "site.yml")
})

# Guards: the Ljung-Box statistic over gaps
test_that("the Ljung-Box statistic is as Box.test() gives it", {
  # x = 1, -1, 1, -1: mean 0, so the lag-1 autocorrelation is (-1 - 1 - 1) / 4 = -0.75 and
  # Q = n (n + 2) r^2 / (n - 1) = 4 * 6 * 0.5625 / 3 = 4.5, on 1 degree of freedom.
  lb <- .pp_ljung_box(c(1, -1, 1, -1), lags = 1)
  expect_equal(lb[["statistic"]], 4.5)
  expect_equal(lb[["df"]], 1)
  expect_equal(lb[["p_value"]], stats::pchisq(4.5, 1, lower.tail = FALSE))
  # With fitdf, fewer degrees of freedom, as Box.test() takes them.
  set.seed(2)
  x <- stats::rnorm(80)
  ref <- stats::Box.test(x, lag = 6, type = "Ljung-Box", fitdf = 3)
  lb <- .pp_ljung_box(x, lags = 6, fitdf = 3)
  expect_equal(lb[["statistic"]], unname(ref$statistic))
  expect_equal(lb[["df"]], 3)
  expect_equal(lb[["p_value"]], ref$p.value)
})

test_that("one set to show: the recommended, else the best that passes, else the best", {
  table <- data.frame(set = c("default", "family", "fitted"), passed = c(FALSE, TRUE, TRUE),
                      mae_updated = c(0.1, 0.3, 0.2))
  expect_identical(.pp_judged(table, "family"), "family")
  # Of those that pass, the fitted set's 0.2 is lower than the family's 0.3.
  expect_identical(.pp_judged(table, NA_character_), "fitted")
  # None passes: the lowest of all, the default's 0.1.
  table$passed <- FALSE
  expect_identical(.pp_judged(table, NA_character_), "default")
  table$mae_updated <- NA
  expect_identical(.pp_judged(table, NA_character_), NA_character_)
})

test_that("the rising limbs run from start to peak, the recessions from peak to end", {
  limbs <- .pp_limbs(start = c(1, 10), peak = c(3, 12), end = c(5, 13))
  expect_identical(limbs$rising, c(1:3, 10:12))
  expect_identical(limbs$recession, c(3:5, 12:13))
})

# Guards: the module end to end, on a project whose candidate is its starting structure, so no
# search is needed
test_that("postprocess_site() writes 7_postprocessing", {
  skip_if_not_installed("reach.postproc")
  folder <- file.path(tempfile("postproc-"), "Practice")
  on.exit(unlink(dirname(folder), recursive = TRUE), add = TRUE)
  suppressMessages(file <- new_site(folder, practice = TRUE))
  s <- read_site_settings(file)
  s$stop_after_checks <- FALSE
  # Not yet calibrated: the module names the function to run.
  expect_error(postprocess_site(s), "3_checks has not been run .*check_record\\(\\)")
  s$calibration_mode <- "manual"
  utils::capture.output(calibrate_site(s))
  expect_error(postprocess_site(s), "no candidate yet")
  as_person("Ann Custodian", "custodian", "ann")
  project <- file.path(folder, "4_calibration", "project")
  entries <- .read_entries(.project_path(project))
  structure_id <- entries[[which(vapply(entries, `[[`, "", "type") == "structure_selected")]]$id
  propose_candidate(project, structure_id, "The starting structure, for the test")

  utils::capture.output(x <- postprocess_site(s))
  expect_s3_class(x, "pdm_postprocessing")
  m <- file.path(folder, "7_postprocessing")
  expect_true(all(file.exists(file.path(m, c("report.html", "summary.md", "handoff.yml",
                                             "settings_used.yml")))))
  expect_true(all(file.exists(file.path(m, "plots", c("roots.png", "lead_times.png",
                                                      "error_acf.png")))))
  expect_true(all(file.exists(file.path(m, "tables", c("candidate_sets.csv",
                                                       "lead_time_scores.csv",
                                                       "standard_family.csv",
                                                       "transformed_sets.csv",
                                                       "yearly_sets.csv",
                                                       "warnings_updated.csv",
                                                       "innovation_band.csv",
                                                       "rain_error_updates.csv",
                                                       "calibration_runs_correction.csv")))))
  h <- yaml::read_yaml(file.path(m, "handoff.yml"))
  expect_identical(h$module$name, "7_postprocessing")
  expect_setequal(names(h$module$read), c("3_checks", "4_calibration"))
  # The practice site is hourly: for testing only, the criteria in hourly steps, and the EA
  # default never recommended.
  expect_identical(h$time_step_minutes, 60)
  expect_true(h$testing_only)
  expect_match(h$warning, "Work them out again at 15 minutes")
  expect_identical(h$criteria$maximum_decay_steps, 60)
  expect_identical(h$criteria$minimum_useful_decay_steps, 2)
  expect_false(h$sets$default$may_be_recommended)
  # The recommendation follows the rule on the module's own table, and is never adopted.
  sets <- utils::read.csv(file.path(m, "tables", "candidate_sets.csv"))
  rule <- .pp_recommend(sets)
  expect_identical(h$recommendation$set %||% NA_character_, rule$set)
  expect_false(h$recommendation$adopted)
  # The ARMA set is a candidate; a recommended set is written as FEWS' parameters block, one
  # row a coefficient.
  expect_true("arma" %in% sets$set)
  if (!is.null(h$recommendation$set)) {
    f <- h$recommendation$fews
    expect_length(f$parameters, f$order_ar + f$order_ma)
  }
  # Box-Cox stays a diagnostic.
  expect_false(h$diagnostics$transformed_sets$operational)
  # The candidate run is among the calibration runs scored.
  runs <- utils::read.csv(file.path(m, "tables", "calibration_runs_correction.csv"))
  expect_identical(sum(runs$candidate), 1L)
  # Each proof of concept is recorded as not operational, its tables named poc_*.
  expect_setequal(names(h$proof_of_concept), c("et_ar", "regime_sets"))
  for (p in h$proof_of_concept) expect_false(p$operational)
  expect_true(file.exists(file.path(m, "tables", "poc_regime_sets.csv")))
  expect_match(readLines(file.path(m, "summary.md")),
               "Proof of concept: not for operational use", fixed = TRUE, all = FALSE)
  # Both settings files' values, as they ran.
  used <- yaml::read_yaml(file.path(m, "settings_used.yml"))
  expect_identical(used$postproc$key_lead_h, 2)
  expect_equal(used$site$area_km2, 60)
  # The catchment's status lists it.
  status <- catchment_status(folder, write = FALSE)
  expect_identical(status$status[status$module == "7_postprocessing"], "ok")
})
