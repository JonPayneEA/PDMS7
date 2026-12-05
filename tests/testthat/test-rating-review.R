# ============================================================ #
# Tool:         test-rating-review
# Description:  The rating module, 2_rating: rating.yml read and checked, the practice rating
#               data, the follow-up without a balance, the record's summary, the hand-off read
#               back (averaged onto a longer step), calibration reading 2_rating, and a review
#               end to end
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-12-05
# Tier:         1
# Inputs:       Temporary folders, made in each test; the practice catchment
# Outputs:      testthat expectations
# Dependencies: testthat, yaml; reach.rate for the review end to end
# ============================================================ #

rating_template <- function() system.file("examples", "rating.yml", package = "pdmS7")

test_that("the rating template holds the defaults, key for key", {
  s <- read_rating_settings(rating_template())
  d <- .rating_defaults()
  expect_s3_class(s, "pdm_rating_settings")
  expect_identical(names(unclass(s)), names(d))
  home <- dirname(normalizePath(rating_template()))
  for (key in names(d)) {
    expected <- d[[key]]
    if (key %in% c("data_folder", "output_folder")) expected <- file.path(home, expected)
    expect_identical(s[[key]], expected, info = key)
  }
  expect_output(print(s), "Rating settings from .*rating.yml")
})

test_that("rain.yml no longer takes the rating's settings: rating.yml does", {
  raw <- yaml::read_yaml(system.file("examples", "rain.yml", package = "pdmS7"))
  given <- unlist(lapply(raw, function(g) if (is.list(g)) names(g)))
  expect_length(intersect(given, .rating_keys_in_rain), 0)
  # Every key rain.yml refuses is one rating.yml takes, and rain.yml takes none of them.
  expect_true(all(.rating_keys_in_rain %in% names(.rating_defaults())))
  expect_length(intersect(.rating_keys_in_rain, names(.rain_defaults())), 0)
  # A rain.yml file that gives one, in a group or at the top, is told where it goes.
  folder <- tempfile("rain-")
  dir.create(folder)
  on.exit(unlink(folder, recursive = TRUE), add = TRUE)
  template <- readLines(system.file("examples", "rain.yml", package = "pdmS7"))
  writeLines(c(template, "top_stage_m: 1.2"), file.path(folder, "rain.yml"))
  expect_error(read_rain_settings(file.path(folder, "rain.yml")),
               "move top_stage_m there")
})

test_that("rating.yml is found from its folder, and every problem is reported at once", {
  folder <- tempfile("rating-")
  dir.create(folder)
  on.exit(unlink(folder, recursive = TRUE), add = TRUE)
  writeLines(c("stage:", "  stage_file: stage.csv", "  top_stage_m: 1.2"),
             file.path(folder, "rating.yml"))
  s <- read_rating_settings(folder)
  expect_identical(s$stage_file, "stage.csv")
  expect_identical(s$top_stage_m, 1.2)
  expect_identical(s$output_folder, file.path(normalizePath(folder), "2_rating"))
  # A misspelt key names the template to check against.
  writeLines("stage_fiel: stage.csv", file.path(folder, "rating.yml"))
  expect_error(read_rating_settings(folder), "stage_fiel. Check the spelling against rating.yml")
  # Three bad values, three lines.
  writeLines(c("candidate_rating: sometimes", "candidate_boot: 50", "period_from: soon"),
             file.path(folder, "rating.yml"))
  err <- tryCatch(read_rating_settings(folder), error = conditionMessage)
  expect_match(err, "candidate_rating must be auto, always or never")
  expect_match(err, "candidate_boot must be a whole number of draws")
  expect_match(err, "period_from must be a date")
  # The gaugings may be a data frame set in R.
  writeLines("step_hours: 0.25", file.path(folder, "rating.yml"))
  s <- read_rating_settings(folder)
  s$gaugings_file <- data.frame(stage_m = 1, discharge_cms = 2, station_id = "A")
  expect_s3_class(read_rating_settings(s)$gaugings_file, "data.frame")
  expect_error(read_rating_settings(file.path(folder, "none")), "holding rating.yml")
})

test_that("the practice rating data follow the rating in force, and the gaugings sit above it", {
  r <- .rating_practice_data()
  # The upper limb's C makes the limbs meet at 0.8 m: C = 8 x 0.7^(1.6 - 1.8) = 8 x 1.07394
  # = 8.5915, to four places.
  expect_identical(r$ratings$C, c(8, 8.5915))
  expect_equal(8 * 0.7^1.6, 8.5915 * 0.7^1.8, tolerance = 1e-4)
  # The flow is the rating in force at the stage: at 0.5 m, 8 x 0.4^1.6 = 1.8467.
  at <- which(r$stage == 0.5)[1]
  expect_equal(r$flow[at], round(8 * 0.4^1.6, 4))
  # 15-minute steps; 40 gaugings, 15 above 0.8 m, the highest below the record's highest stage.
  expect_identical(unique(diff(as.numeric(r$time))), 900)
  expect_identical(nrow(r$gaugings), 40L)
  expect_identical(sum(r$gaugings$Stage > 0.8), 15L)
  expect_lt(max(r$gaugings$Stage), max(r$stage))
  # Below 0.8 m the true rating is the one in force: each gauging is within 4 standard errors
  # (4 x 4%) of it.
  low <- r$gaugings[r$gaugings$Stage <= 0.8, ]
  expect_true(all(abs(log(low$Flow / (8 * (low$Stage - 0.1)^1.6))) < 0.16))
})

test_that("the follow-up without a balance judges the record and the gaugings alone", {
  limbs <- data.frame(limb = 1:2, lower_level = c(0, 1), upper_level = c(1, 999),
                      n_gaugings = c(20, 15), median_residual_pct = c(1, 12),
                      share_within_tol = c(0.95, 0.4))
  f <- rating_follow_up(NULL, gaugings = limbs)
  expect_identical(f$verdict, "fit a candidate rating")
  expect_false("balance diagnosis" %in% f$findings$check)
  # Nothing given, nothing found: no work, said without the balance.
  f <- rating_follow_up(NULL)
  expect_identical(f$verdict, "no rating work needed")
  expect_identical(f$why, "Nothing tested found the rating wrong.")
  expect_error(rating_follow_up(list()), "balance_diagnosis\\(\\), or NULL")
})

test_that("the record's summary counts the periods no known rating made, and passes through", {
  # Three assessed periods departing from the known ratings for 1%, 20% and an unknown share of
  # their steps, and one not assessed at 90%: with 5% allowed, one period fits none.
  rc <- list(revisions = data.frame(time = as.POSIXct(character(0), tz = "UTC"),
                                    kind = character(0)),
             periods = data.frame(period = 1:4, assessed = c(TRUE, TRUE, TRUE, FALSE),
                                  known_departing_share = c(0.01, 0.2, NA, 0.9)),
             steps = data.frame(period = 1:4, discharge_cms = 1),
             off_curve = data.frame(volume_m3 = numeric(0)),
             settings = list(step_seconds = 900))
  r <- .diagnosis_record(rc)
  expect_s3_class(r, "pdm_record_summary")
  expect_identical(r$unknown_periods, 1L)
  expect_identical(.diagnosis_record(r), r)
  # Without the export there is nothing to count.
  rc$periods$known_departing_share <- NULL
  expect_identical(.diagnosis_record(rc)$unknown_periods, NA_integer_)
})

# A rating module's hand-off by hand: 15-minute candidate flow 1 to 8 over two hours, one
# flow off the curve, the highest gauging 9 m3/s.
fake_rating_module <- function(catchment, flow = 1:8) {
  module <- file.path(catchment, "2_rating")
  dir.create(file.path(module, "series"), recursive = TRUE, showWarnings = FALSE)
  time <- as.POSIXct("2011-01-01", tz = "UTC") + 900 * (seq_along(flow) - 1)
  data.table::fwrite(data.frame(time = format(time, "%Y-%m-%d %H:%M:%S"), value = flow),
                     file.path(module, "series", "candidate_flow.csv"))
  yaml::write_yaml(list(
    module = .module_record("2_rating", "fit a candidate rating"),
    step_hours = 0.25,
    record = list(off_curve_share = 0.02, unknown_periods = 0L,
                  revisions = list("2011-06-01 00:00")),
    gauged = list(count = 40L, lowest_stage_m = 0.2, highest_stage_m = 1, highest_m3s = 9),
    candidate = list(fitted = TRUE, flow_file = "series/candidate_flow.csv"),
    rating_band = list(source = "by hand", q = c(1, 10), lower = c(-0.1, -0.2),
                       upper = c(0.1, 0.2)),
    mask = list(list(from = "2011-02-01 00:00", to = "2011-02-02 00:00",
                     reason = "flow off the applied rating")),
    follow_up = list(verdict = "fit a candidate rating", action_needed = TRUE, why = "")),
    file.path(module, "handoff.yml"))
  module
}

test_that("the hand-off reads back, its series averaged onto a longer step", {
  folder <- tempfile("catchment-")
  on.exit(unlink(folder, recursive = TRUE), add = TRUE)
  expect_null(.rating_read_handoff(file.path(folder, "2_rating")))
  module <- fake_rating_module(folder)
  hours <- as.POSIXct("2011-01-01", tz = "UTC") + 3600 * (0:2)
  h <- .rating_read_handoff(module, hours, step_hours = 1)
  # The first hour is the mean of 1 to 4, 2.5; the second of 5 to 8, 6.5; the third has none.
  expect_identical(h$candidate_flow, c(2.5, 6.5, NA))
  # At the hand-off's own step, the values as they are.
  quarters <- as.POSIXct("2011-01-01", tz = "UTC") + 900 * (0:1)
  expect_identical(.rating_read_handoff(module, quarters, 0.25)$candidate_flow, c(1, 2))
  expect_s3_class(h$record, "pdm_record_summary")
  expect_identical(h$record$off_curve_share, 0.02)
  expect_identical(h$record$unknown_periods, 0L)
  expect_identical(h$record$revisions, as.POSIXct("2011-06-01", tz = "UTC"))
  expect_true(is.na(h$record$above_top_share))
  expect_identical(h$mask$reason, "flow off the applied rating")
  expect_identical(h$rating_band$q, c(1, 10))
  # A missing step in the hour leaves that hour out.
  module <- fake_rating_module(folder, flow = c(1, 2, NA, 4, 5, 6, 7, 8))
  expect_identical(.rating_read_handoff(module, hours, 1)$candidate_flow, c(NA, 6.5, NA))
})

test_that("a catchment's site.yml takes the highest gauging, band and mask from 2_rating", {
  folder <- tempfile("catchment-")
  on.exit(unlink(folder, recursive = TRUE), add = TRUE)
  suppressMessages(new_catchment(folder, practice = TRUE))
  fake_rating_module(folder)
  lines <- readLines(file.path(folder, "site.yml"))
  lines[grep("^  # rain: not given", lines)] <- "  rain: gauge_mill_lane.csv"
  writeLines(lines, file.path(folder, "site.yml"))
  s <- read_site_settings(file.path(folder, "site.yml"))
  expect_identical(s$highest_gauged_m3s, 9)
  expect_true(s$highest_gauged_from_rating)
  expect_identical(s$rating_band$q, c(1, 10))
  expect_identical(s$rating_band_source, "by hand")
  expect_identical(nrow(s$rating_mask), 1L)
  # A highest gauging given in site.yml stands.
  lines <- readLines(file.path(folder, "site.yml"))
  lines[startsWith(lines, "highest_gauged_m3s:")] <- "highest_gauged_m3s: 25"
  writeLines(lines, file.path(folder, "site.yml"))
  s <- read_site_settings(file.path(folder, "site.yml"))
  expect_equal(s$highest_gauged_m3s, 25)
  expect_false(s$highest_gauged_from_rating)
})

test_that("new_catchment() writes rating.yml and the practice rating data", {
  folder <- tempfile("catchment-")
  on.exit(unlink(folder, recursive = TRUE), add = TRUE)
  expect_message(new_catchment(folder, practice = TRUE), "review_rating")
  expect_true(all(file.exists(file.path(folder, "data", c("stage.csv", "flow_15min.csv",
                                                          "gaugings.csv", "ratings.csv")))))
  s <- read_rating_settings(folder)
  expect_identical(s$stage_file, "stage.csv")
  expect_identical(s$flow_file, "flow_15min.csv")
  # A second call keeps what is there.
  expect_message(new_catchment(folder, practice = TRUE), "Kept as they were.*rating.yml")
})

test_that("review_rating() on the practice catchment finds the gaugings above the rating", {
  skip_if_not_installed("reach.rate")
  skip_on_cran()
  folder <- tempfile("catchment-")
  on.exit(unlink(folder, recursive = TRUE), add = TRUE)
  suppressMessages(new_catchment(folder, practice = TRUE))
  s <- read_rating_settings(folder)
  s$candidate_boot <- 100
  x <- suppressMessages(review_rating(s, report = FALSE))
  expect_s3_class(x, "pdm_rating_review")
  # 15 gaugings over the upper limb, made up to 12% above it: off, and enough to fit from.
  expect_identical(x$follow_up$verdict, "fit a candidate rating")
  expect_false(is.null(x$candidate))
  h <- yaml::read_yaml(file.path(folder, "2_rating", "handoff.yml"))
  g <- utils::read.csv(file.path(folder, "data", "gaugings.csv"), check.names = FALSE)
  expect_identical(h$gauged$count, 40L)
  expect_identical(h$gauged$highest_m3s, max(g$Flow))
  expect_identical(h$module$name, "2_rating")
  expect_true(file.exists(file.path(folder, "2_rating", "series", "candidate_flow.csv")))
  expect_true(file.exists(file.path(folder, "2_rating", "tables", "gaugings_vs_rating.csv")))
  expect_identical(catchment_status(folder, write = FALSE)$status[2], "ok")
})
