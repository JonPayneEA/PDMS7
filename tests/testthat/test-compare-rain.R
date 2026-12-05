# ============================================================ #
# Tool:         test_compare_rain
# Description:  compare_rain(settings): the stages' interface, the early returns, and one run
#               on a synthetic site whose answer is known by construction
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-11-30
# Tier:         1
# Inputs:       A synthetic site in a temporary folder: two gauges, a flow from the PDM
# Outputs:      testthat expectations
# Dependencies: testthat
# ============================================================ #

# A site with two gauges that read the same rain, and the flow the PDM makes from it, written
# to a temporary folder; and its settings, read from the template.
twin_gauge_site <- function(env = parent.frame()) {
  folder <- tempfile("rain-site-")
  dir.create(file.path(folder, "data"), recursive = TRUE)
  defer_to(function() unlink(folder, recursive = TRUE), env) # nolint: object_usage_linter.
  rain <- synthetic_rain("2020-01-01", years = 0.25, dt = 1, seed = 3)
  truth <- modifyList(pdm_presets("standard"), list(area_km2 = 30))
  flow <- run_pdm(pdm_from_config(truth), rain[c("rain", "pet")])$output$q_m3s
  stamp <- format(rain$time, "%Y-%m-%d %H:%M:%S")
  write <- function(v, f) {
    data.table::fwrite(data.frame(time = stamp, value = v), file.path(folder, "data", f))
  }
  write(rain$rain, "g1.csv")
  write(rain$rain, "g2.csv")
  write(flow, "flow.csv")
  write(rain$pet, "pet.csv")
  file.copy(system.file("examples", "rain.yml", package = "pdmS7"), file.path(folder, "rain.yml"))
  yml <- readLines(file.path(folder, "rain.yml"))
  yml <- sub("^  area_km2: null ", "  area_km2: 30 ", yml)
  writeLines(yml, file.path(folder, "rain.yml"))
  s <- read_rain_settings(file.path(folder, "rain.yml"))
  s$step_hours <- 1
  s$gauge_source <- "files"
  s["catchment_boundary"] <- list(NULL)
  s$gauges <- data.frame(name = c("gauge_a", "gauge_b"), file = c("g1.csv", "g2.csv"),
                         x = c(1000, 2000), y = c(1000, 2000))
  s$thiessen_weights <- c(gauge_a = 0.5, gauge_b = 0.5)
  s$rain_methods <- c("thiessen", "equal")
  s$drop_one_gauge <- FALSE
  s$period_from <- format(min(rain$time), "%Y-%m-%d")
  s$period_to <- format(max(rain$time) - 86400, "%Y-%m-%d")
  list(folder = folder, settings = s)
}

# Guards: each stage is given only names that exist by then
test_that("the stages' names in and out line up", {
  known <- c(names(.rain_defaults()), "rain_settings", "report")
  for (s in c("data", "checks", "decide", "report", "settings_used")) {
    expect_true(all(.rain_stage_inputs[[s]] %in% known), info = s)
    known <- union(known, .rain_stage_outputs[[s]])
  }
})

# Guards: the gauge search and the radar scan end the run with their list, not R
test_that("an early end returns its list", {
  site <- twin_gauge_site()
  local_mocked_bindings(.rain_stage_data = function(ctx) {
    structure(list(message = "Choose the gauges."), class = "pdm_gauge_search")
  })
  x <- compare_rain(site$settings)
  expect_s3_class(x, "pdm_gauge_search")
  expect_output(print(x), "Choose the gauges.")
  expect_error(compare_rain(site$settings, report = NA), "report must be TRUE or FALSE")
})

# Guards: a run end to end, its object and its files
test_that("a run on two gauges that read alike", {
  site <- twin_gauge_site()
  utils::capture.output(x <- suppressWarnings(compare_rain(site$settings, report = FALSE)))
  expect_s3_class(x, "pdm_rain_comparison")
  # Thiessen at 0.5 and 0.5, and equal, over two gauges reading the same rain: both are that
  # rain, step for step.
  expect_identical(x$built, c("thiessen", "equal"))
  expect_equal(x$series$thiessen, x$series$gauge_a)
  expect_equal(x$series$equal, x$series$gauge_a)
  # The two averages are near-copies, and single gauges are never recommended: one series.
  expect_identical(nrow(x$recommended), 1L)
  expect_true(x$recommended$series %in% c("thiessen", "equal"))
  expect_identical(x$handoff$series, x$recommended$series)
  # The tables and the hand-off are written; with report = FALSE, no plots and no report.
  # The module's shape: the hand-off and the settings at the top, every CSV in tables/, the
  # catchment rain in series/.
  out <- x$folder
  expect_true(file.exists(file.path(out, "handoff.yml")))
  expect_true(file.exists(file.path(out, "settings_used.yml")))
  expect_true(file.exists(file.path(out, "tables", "rain_ranking.csv")))
  expect_true(file.exists(file.path(out, "series", paste0(x$recommended$series[1], ".csv"))))
  expect_length(list.files(out, "\\.csv$"), 0)
  expect_false(file.exists(file.path(out, "report.html")))
  expect_length(list.files(out, "\\.png$", recursive = TRUE), 0)
  expect_identical(names(read_calibration_inputs(out)$rain), x$handoff$series)
  expect_output(print(x), "Recommended for calibration")
  # The output folder is 1_rain, by default, so the catchment's index says the module ran.
  expect_identical(basename(out), "1_rain")
  status <- catchment_status(dirname(out), write = FALSE)
  expect_identical(status$status[1], "ok")
  expect_match(status$headline[1], paste(x$recommended$series[1], "recommended"), fixed = TRUE)
  expect_true(file.exists(file.path(dirname(out), "index.md")))
})

# Guards: an empty folder set up, and nothing overwritten
test_that("a rain site set up", {
  folder <- tempfile("rain-new-")
  on.exit(unlink(folder, recursive = TRUE), add = TRUE)
  f <- suppressMessages(new_rain_site(folder))
  expect_identical(basename(f), "rain.yml")
  expect_true(file.exists(file.path(folder, "data", "README.txt")))
  writeLines("mine", f)
  expect_message(new_rain_site(folder), "never overwrites")
  expect_identical(readLines(f), "mine")
})

# Guards: the practice catchment runs, and its two faults are found. Regression: the hand-off
# said "a excess" for a balance with too much flow.
test_that("the practice catchment's faults are found", {
  folder <- tempfile("rain-practice-")
  on.exit(unlink(folder, recursive = TRUE), add = TRUE)
  f <- suppressMessages(new_rain_site(folder, practice = TRUE))
  utils::capture.output(x <- suppressWarnings(compare_rain(f, report = FALSE)))
  # Hill Farm is stamped three hours late, all year.
  hill <- x$clocks[x$clocks$gauge == "hill_farm", ]
  expect_identical(hill$verdict, "out all year")
  expect_identical(c(hill$summer_lag_h, hill$winter_lag_h), c(3, 3))
  expect_true(all(x$clocks$verdict[x$clocks$gauge != "hill_farm"] == "in step"))
  # Church Green, blocked for three months, bends furthest on its double-mass curve and misses
  # the most events.
  r <- x$ranking
  expect_identical(r$rain[which.max(r$double_mass_bend_pct)], "church_green")
  expect_identical(r$rain[which.max(r$missed_events_pct)], "church_green")
  # The averages are recommended, never a single gauge.
  expect_true(all(x$recommended$series %in% x$built))
  w <- grep("water balance does not close", x$handoff$warnings, value = TRUE)
  expect_false(any(grepl("a excess", w, fixed = TRUE)))
  expect_true(any(grepl("an excess|a deficit", w)))
})

# The rating module's hand-off, by hand, beside the rain module: hourly, the rating's limbs
# with the top one 12% off and 15 gaugings over it, the candidate's flow at `share` of the
# archived flow, and one period off the curve.
fake_rating_handoff <- function(folder, share = 0.8) {
  module <- file.path(folder, "2_rating")
  dir.create(file.path(module, "series"), recursive = TRUE)
  flow <- data.table::fread(file.path(folder, "data", "flow.csv"))
  flow$value <- share * flow$value
  data.table::fwrite(flow, file.path(module, "series", "candidate_flow.csv"))
  yaml::write_yaml(list(
    module = .module_record("2_rating", "fit a candidate rating"),
    step_hours = 1,
    record = list(off_curve_share = 0.01, above_top_share = 0.02, unknown_periods = 0L),
    gaugings_vs_rating = list(
      list(limb = 1L, lower_level = 0, upper_level = 1, n_gaugings = 20L,
           median_residual_pct = 1, share_within_tol = 0.95),
      list(limb = 2L, lower_level = 1, upper_level = 999, n_gaugings = 15L,
           median_residual_pct = 12, share_within_tol = 0.4)),
    candidate = list(fitted = TRUE, flow_file = "series/candidate_flow.csv",
                     band_label = "sampling only"),
    rating_band = list(source = "by hand", q = c(1, 10), lower = c(-0.1, -0.2),
                       upper = c(0.1, 0.2)),
    mask = list(list(from = "2020-02-01 00:00", to = "2020-02-01 06:00",
                     reason = "flow off the applied rating"))),
    file.path(module, "handoff.yml"))
  module
}

# Guards: the rain module reads 2_rating: the gaugings in the follow-up, the balance on the
# candidate's flow, the mask and the band handed on, and 1_rain out of date when 2_rating is
# run again
test_that("the rain module reads the rating module's hand-off", {
  site <- twin_gauge_site()
  fake_rating_handoff(site$folder)
  utils::capture.output(x <- suppressWarnings(compare_rain(site$settings, report = FALSE)))
  # The top limb 12% off with 15 gaugings: a candidate, as the rating module said.
  expect_identical(x$follow_up$verdict, "fit a candidate rating")
  expect_true(any(grepl("^limb 2", x$follow_up$findings$finding)))
  # The balance on the candidate's flow is worked out beside the archived. A quarter of a year
  # holds no complete year, so neither is judged.
  both <- utils::read.csv(file.path(x$folder, "tables", "balance_with_candidate.csv"))
  expect_identical(both$flow, c("archived", "candidate rating"))
  expect_identical(both$kind, c("not assessed", "not assessed"))
  # The mask and the band go on to calibration.
  h <- read_calibration_inputs(x$folder)
  expect_true("flow off the applied rating" %in% h$mask$reason)
  expect_identical(h$rating_band$q, c(1, 10))
  expect_identical(h$rating_band_source, "by hand")
  expect_identical(names(yaml::read_yaml(file.path(x$folder, "handoff.yml"))$module$read),
                   "2_rating")
  # The rating reviewed again: 1_rain is out of date.
  cat("# reviewed again\n", file = file.path(site$folder, "2_rating", "handoff.yml"),
      append = TRUE)
  status <- catchment_status(site$folder, write = FALSE)
  expect_identical(status$status[1], "out of date: 2_rating run again since")
})

# Guards: rain.yml's rating settings, kept for one release, review the rating into 2_rating
test_that("rain.yml's rating settings review the rating into 2_rating, with a message", {
  site <- twin_gauge_site()
  s <- site$settings
  s$stage_file <- "stage.csv"
  s$candidate_boot <- 0
  expect_message(utils::capture.output(x <- suppressWarnings(compare_rain(s, report = FALSE))),
                 "belong in rating.yml")
  h <- yaml::read_yaml(file.path(site$folder, "2_rating", "handoff.yml"))
  # Hourly data: the record check needs 15 minutes, so it is skipped and said so, and with it
  # the gaugings, as in 0.72.0.
  expect_match(h$record_skipped, "it needs 15-minute data")
  expect_identical(h$follow_up$verdict, "no rating work needed")
  expect_false(h$candidate$fitted)
  expect_identical(names(yaml::read_yaml(file.path(x$folder, "handoff.yml"))$module$read),
                   "2_rating")
  expect_identical(catchment_status(site$folder, write = FALSE)$status[1:2], c("ok", "ok"))
})
