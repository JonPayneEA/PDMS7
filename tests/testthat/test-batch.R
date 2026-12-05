# ============================================================ #
# Tool:         test-batch
# Description:  Tests for batch calibration
# Flode Module: standalone; target reach.hydro
# Author:       pdmS7 contributors
# Created:      2026-11-01
# Modified:     2026-12-05 - each basin a catchment folder with 4_calibration; the move of a
#               project from the layout before 0.75.0
#               2026-11-29 - the scoring keys in basin.yml
#               2026-11-01 - Add batch calibration tests
# Tier:         1
# Inputs:       Temporary basin folders
# Outputs:      testthat expectations
# Dependencies: testthat
# ============================================================ #

make_basins <- function(n_basins = 3, env = parent.frame()) {
  root <- tempfile("basins-")
  output <- tempfile("batch-")
  defer_to(function() unlink(c(root, output), recursive = TRUE), env) # nolint: object_usage_linter.
  set.seed(3)
  n <- 24 * 40
  time <- seq(as.POSIXct("2023-10-01", tz = "UTC"), by = 3600, length.out = n)
  for (i in seq_len(n_basins)) {
    folder <- file.path(root, sprintf("B%02d", i))
    dir.create(folder, recursive = TRUE)
    forcing <- data.frame(time = format(time, "%Y-%m-%dT%H:%M:%SZ"), pet = 0.05,
                          rain = ifelse(stats::runif(n) < 0.07, stats::rgamma(n, 0.7, scale = 3),
                                        0))
    truth <- pdm_presets("standard")
    truth$area_km2 <- 20 * i
    q <- run_pdm(pdm_from_config(truth), forcing[, c("rain", "pet")])$output$q_m3s
    data.table::fwrite(forcing, file.path(folder, "forcing.csv"))
    data.table::fwrite(data.frame(q_m3s = q), file.path(folder, "flow.csv"))
    writeLines(c(paste("area_km2:", 20 * i), "calibration: [2023-10-08, 2023-10-28]",
                 "validation: [2023-10-29, 2023-11-03]", "test: [2023-11-04, 2023-11-09]",
                 "wettest_years: 0"),
               file.path(folder, "basin.yml"))
  }
  list(root = root, output = output)
}

quick <- list(starts = 1, control = list(maxit = 5),
              exclude = c("groundwater.kb", "distribution.b", "recharge.kg"))

# Guards: a failing basin is recorded and skipped, and a rerun repairs it without redoing the others
test_that("a batch calibrates every basin, records failures and resumes", {
  b <- make_basins()
  as_person("Ann Custodian", "custodian", "ann") # nolint: object_usage_linter.
  bad <- file.path(b$root, "B02", "forcing.csv")
  good <- readLines(bad)
  broken <- good
  # A missing PE value (negative PE is allowed: it is condensation).
  broken[50] <- sub(",0.05,", ",NaN,", broken[50], fixed = TRUE)
  writeLines(broken, bad)
  status <- do.call(calibrate_batch, c(list(b$root, b$output), quick))
  expect_equal(status$state, c("done", "failed", "done"))
  expect_equal(status$step[2], "register")
  expect_match(status$message[2], "pet")
  expect_equal(as.integer(attr(status, "counts")[c("done", "failed")]), c(2L, 1L))
  expect_equal(read_project(pdmS7:::.basin_project(b$output, "B01"))$entries$type,
               c("project_start", "data_registered", "structure_selected", "auto_calibration",
                 "candidate", "validation"))
  writeLines(good, bad)
  status <- do.call(calibrate_batch, c(list(b$root, b$output, only = "B02"), quick))
  expect_equal(status$state, rep("done", 3))
  b02 <- read_project(pdmS7:::.basin_project(b$output, "B02"))$entries$type
  expect_equal(sum(b02 == "project_start"), 1L)
  results <- batch_results(b$output)
  expect_equal(results$project, c("B01", "B02", "B03"))
  expect_true(all(!is.na(results$validation_score)))
})

# Guards: resuming never rewrites a logged step; asking for the test later adds only that
test_that("finished steps are never repeated and new steps are added", {
  b <- make_basins(2)
  as_person("Ann Custodian", "custodian", "ann") # nolint: object_usage_linter.
  do.call(calibrate_batch, c(list(b$root, b$output), quick))
  before <- read_project(pdmS7:::.basin_project(b$output, "B01"))$entries
  do.call(calibrate_batch, c(list(b$root, b$output, test = TRUE), quick))
  after <- read_project(pdmS7:::.basin_project(b$output, "B01"))$entries
  expect_equal(after$type, c(before$type, "test"))
  expect_true(all(verify_project(pdmS7:::.basin_project(b$output, "B01"))$ok))
})

# Guards: a basin stopped mid-way continues from its log rather than starting again
test_that("an interrupted basin carries on from its last step", {
  b <- make_basins(1)
  as_person("Ann Custodian", "custodian", "ann") # nolint: object_usage_linter.
  project <- pdmS7:::.basin_project(b$output, "B01")
  start_calibration_project(project, "B01", "B01", "Batch calibration", 20, "O", "S", id = "B01")
  register_data(project, file.path(b$root, "B01", "forcing.csv"),
                file.path(b$root, "B01", "flow.csv"), c("2023-10-08", "2023-10-28"),
                c("2023-10-29", "2023-11-03"), wettest_years = 0)
  do.call(calibrate_batch, c(list(b$root, b$output), quick))
  types <- read_project(project)$entries$type
  expect_equal(sum(types == "data_registered"), 1L)
  expect_equal(types[3:6], c("structure_selected", "auto_calibration", "candidate",
                             "validation"))
})

# Guards: per-basin seeds are stable and distinct, and bad folders are refused
test_that("seeds depend on the basin and inputs are checked", {
  expect_identical(.basin_seed("B07", 1), .basin_seed("B07", 1))
  expect_false(identical(.basin_seed("B07", 1), .basin_seed("B08", 1)))
  b <- make_basins(1)
  as_person("Ann Custodian", "custodian", "ann") # nolint: object_usage_linter.
  expect_error(calibrate_batch(b$root, b$output, only = "Nope"), "Unknown basins")
  expect_error(calibrate_batch(tempfile(), b$output), "folder")
  empty <- tempfile()
  dir.create(empty)
  on.exit(unlink(empty, recursive = TRUE), add = TRUE)
  expect_error(calibrate_batch(empty, b$output), "No basin folders")
  expect_error(batch_status(empty), "No batch status")
})

# Guards: running basins in worker processes does not change any result
test_that("a parallel batch gives the same results as a serial one", {
  skip_on_cran()
  b <- make_basins(2)
  as_person("Ann Custodian", "custodian", "ann") # nolint: object_usage_linter.
  serial <- file.path(b$output, "serial")
  parallel_run <- file.path(b$output, "parallel")
  do.call(calibrate_batch, c(list(b$root, serial), quick))
  do.call(calibrate_batch, c(list(b$root, parallel_run, cores = 2), quick))
  expect_equal(batch_results(parallel_run)$candidate_score,
               batch_results(serial)$candidate_score)
})

# Guards: snow basins register PACK output, note the settings, and resume cleanly
test_that("a snow basin is calibrated on PACK rain and melt at fixed parameters", {
  b <- make_basins(1)
  as_person("Ann Custodian", "custodian", "ann") # nolint: object_usage_linter.
  folder <- file.path(b$root, "B01")
  forcing <- data.table::fread(file.path(folder, "forcing.csv"))
  n <- nrow(forcing)
  forcing$temperature <- 2 + 6 * sin(2 * pi * seq_len(n) / (24 * 10))
  data.table::fwrite(forcing, file.path(folder, "forcing.csv"))
  cat("snow: true\n", file = file.path(folder, "basin.yml"), append = TRUE)
  status <- do.call(calibrate_batch, c(list(b$root, b$output), quick))
  expect_equal(status$state, "done")
  project <- pdmS7:::.basin_project(b$output, "B01")
  entries <- read_project(project)$entries
  expect_equal(entries$type[1:3], c("project_start", "note", "data_registered"))
  note <- read_entry(project, entries$id[2])
  expect_match(note$text, "^Snow: .*not calibrated")
  expect_match(note$text, pdmS7:::.md5_file(file.path(folder, "forcing.csv")), fixed = TRUE)
  stored <- data.table::fread(list.files(file.path(project, "data"), "forcing",
                                         recursive = TRUE, full.names = TRUE)[1])
  melt <- sim_pack(forcing$rain, forcing$temperature, pack_presets())$effective_rain_mm
  expect_equal(stored$rain, melt, tolerance = 1e-6)
  expect_false(isTRUE(all.equal(stored$rain, forcing$rain)))
  # A rerun neither repeats the note nor the registration.
  do.call(calibrate_batch, c(list(b$root, b$output), quick))
  expect_equal(nrow(read_project(project)$entries), nrow(entries))
  writeLines(c(readLines(file.path(folder, "basin.yml"))[1:4], "snow: [1, 2]"),
             file.path(folder, "basin.yml"))
  expect_error(pdmS7:::.basin_pack(list(snow = c(1, 2), folder = folder)), "snow in basin.yml")
})

# The batch's protocol, quick, without the slow stores, as in the tests above.
basin_lines <- function(folder) readLines(file.path(folder, "basin.yml"))

# Guards: a basin's mask_periods are registered and scored by, as a site's are
test_that("a basin's mask is registered and its calibration scores by it", {
  b <- make_basins(1)
  as_person("Ann Custodian", "custodian", "ann") # nolint: object_usage_linter.
  folder <- file.path(b$root, "B01")
  # One day inside the calibration window, 2023-10-10 00:00 to 23:00: 24 hourly steps.
  writeLines(c(basin_lines(folder), "mask_periods:",
               "  - {from: '2023-10-10 00:00', to: '2023-10-10 23:00', reason: by hand}"),
             file.path(folder, "basin.yml"))
  status <- do.call(calibrate_batch, c(list(b$root, b$output), quick))
  expect_equal(status$state, "done")
  project <- pdmS7:::.basin_project(b$output, "B01")
  entries <- pdmS7:::.read_entries(pdmS7:::.project_path(project))
  card <- pdmS7:::.registration(entries)$scorecard
  expect_identical(unlist(card$mask$reason), "by hand")
  # Rows 217 to 240: the record starts 2023-10-01 00:00, and day 10 begins 9 x 24 hours in.
  expect_identical(as.integer(unlist(card$mask$first_row)), 217L)
  expect_identical(as.integer(unlist(card$mask$last_row)), 240L)
  fit <- Filter(function(e) e$type == "auto_calibration", entries)[[1]]
  expect_identical(as.integer(fit$scoring$masked_steps), 24L)
  # The decisions are registered, so the review lists them.
  review <- review_batch(b$output)
  expect_true("mask" %in% review$item)
})

# Guards: a basin.yml without the new keys registers as before; a neutral key changes nothing
test_that("a basin without the scoring keys runs as before them", {
  b <- make_basins(1)
  as_person("Ann Custodian", "custodian", "ann") # nolint: object_usage_linter.
  do.call(calibrate_batch, c(list(b$root, b$output), quick))
  plain <- pdmS7:::.read_entries(pdmS7:::.project_path(pdmS7:::.basin_project(b$output, "B01")))
  card <- pdmS7:::.registration(plain)$scorecard
  expect_null(card$mask)
  expect_null(card$peak_tolerance)
  expect_null(pdmS7:::.registration(plain)$decisions)
  # choices: manual, the default, given in the file: no mask and no tolerance, so every trial
  # scores as before and the same seed gives the same parameters.
  folder <- file.path(b$root, "B01")
  writeLines(c(basin_lines(folder), "choices: manual"), file.path(folder, "basin.yml"))
  again <- tempfile("batch-")
  on.exit(unlink(again, recursive = TRUE), add = TRUE)
  do.call(calibrate_batch, c(list(b$root, again), quick))
  neutral <- pdmS7:::.read_entries(pdmS7:::.project_path(pdmS7:::.basin_project(again, "B01")))
  fit <- function(e) Filter(function(x) x$type == "auto_calibration", e)[[1]]$configuration
  expect_equal(fit(neutral), fit(plain))
})

# A rain comparison's output folder for basin B01, written as compare_rain.R writes it: its
# first series is the basin's own rain times `scale`, at `step_hours`, judged over `period`.
basin_comparison <- function(root, scale = 1, step_hours = 1,
                             period = c("2023-10-01", "2023-11-10")) {
  folder <- file.path(root, "B01")
  rc <- file.path(folder, "rain_comparison")
  dir.create(file.path(rc, "catchment_rain"), recursive = TRUE)
  forcing <- data.table::fread(file.path(folder, "forcing.csv"),
                              colClasses = list(character = "time"))
  time <- as.POSIXct(forcing$time, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  data.table::fwrite(data.frame(time = format(time, "%Y-%m-%d %H:%M"),
                                value = scale * forcing$rain),
                     file.path(rc, "catchment_rain", "thiessen.csv"))
  write_calibration_inputs(file.path(rc, "calibration_inputs.yml"),
                           c(thiessen = "catchment_rain/thiessen.csv"),
                           period = period, step_hours = step_hours,
                           warnings = "Gauge A's clock: logged in local time.",
                           rainfall_factor = list(decision = "searched", range = c(0.9, 1.2),
                                                  reason = "a deficit", review = TRUE))
  writeLines(c(basin_lines(folder), "choices: auto", "rain_comparison: rain_comparison"),
             file.path(folder, "basin.yml"))
}

comparison_rows <- function(output) {
  review <- review_calibration(pdmS7:::.basin_project(output, "B01"))
  review[review$item == "the rain comparison", ]
}

# Guards: choices: auto takes the rain comparison's rainfall factor and records the decision
test_that("a basin with choices: auto searches the rain comparison's rainfall factor", {
  b <- make_basins(1)
  as_person("Ann Custodian", "custodian", "ann") # nolint: object_usage_linter.
  basin_comparison(b$root)
  status <- do.call(calibrate_batch, c(list(b$root, b$output), quick))
  expect_equal(status$state, "done")
  entries <- pdmS7:::.read_entries(pdmS7:::.project_path(pdmS7:::.basin_project(b$output, "B01")))
  fit <- Filter(function(e) e$type == "auto_calibration", entries)[[1]]
  # The factor is searched over the comparison's range.
  expect_equal(c(fit$bounds$lower$fc, fit$bounds$upper$fc), c(0.9, 1.2))
  review <- review_calibration(pdmS7:::.basin_project(b$output, "B01"))
  row <- review[review$item == "rainfall factor", ]
  expect_match(row$finding, "0.900 to 1.200")
  expect_identical(row$level, "review")
  # The basin's rain is the comparison's series, inside its period: the one warning listed is
  # the comparison's own, for review.
  rows <- comparison_rows(b$output)
  expect_identical(nrow(rows), 1L)
  expect_match(rows$finding, "Gauge A's clock")
  expect_identical(rows$level, "review")
})

# Guards: rain that is not the comparison's series, or a window it did not judge, is flagged
test_that("a basin's rain and window are checked against the comparison", {
  b <- make_basins(1)
  as_person("Ann Custodian", "custodian", "ann") # nolint: object_usage_linter.
  # The comparison's series is the basin's rain times 1.25, so the basin's rain totals 1 / 1.25
  # = 0.800 times it. It judged from 2023-10-15, after calibration starts on 2023-10-08.
  basin_comparison(b$root, scale = 1.25, period = c("2023-10-15", "2023-11-10"))
  status <- do.call(calibrate_batch, c(list(b$root, b$output), quick))
  expect_equal(status$state, "done")
  findings <- comparison_rows(b$output)$finding
  expect_true(any(grepl("totals 0.800 times the comparison's thiessen", findings)))
  expect_true(any(grepl("judged 2023-10-15 to 2023-11-10", findings)))
})

# Guards: a comparison at another time step stops the basin, as it stops a site
test_that("a comparison at another step fails the basin", {
  b <- make_basins(1)
  as_person("Ann Custodian", "custodian", "ann") # nolint: object_usage_linter.
  basin_comparison(b$root, step_hours = 0.25)
  status <- do.call(calibrate_batch, c(list(b$root, b$output), quick))
  expect_equal(status$state, "failed")
  expect_match(status$message, "0.25-hour steps, the basin's forcing at 1")
})

# Guards: a bad scoring key fails the basin with the reason, as a site's settings do
test_that("a basin.yml with a bad scoring key fails with its reason", {
  b <- make_basins(1)
  as_person("Ann Custodian", "custodian", "ann") # nolint: object_usage_linter.
  folder <- file.path(b$root, "B01")
  writeLines(c(basin_lines(folder), "forecast_use: flood_maps"), file.path(folder, "basin.yml"))
  status <- do.call(calibrate_batch, c(list(b$root, b$output), quick))
  expect_equal(status$state, "failed")
  expect_match(status$message, "forecast_use must be")
})

# Guards: the example basin.yml in the package reads, and scores every flow at face value
test_that("the example basin.yml reads", {
  meta <- yaml::read_yaml(system.file("examples", "basin.yml", package = "pdmS7"))
  meta$folder <- tempdir()
  s <- pdmS7:::.basin_scoring(meta, "example")
  # forecast_use stage and peak_tolerance auto: no tolerance; no mask; choices manual.
  expect_identical(s$peak_tolerance_factor, 0)
  expect_null(s$mask_periods)
  expect_identical(s$choices, "manual")
  expect_null(s[["rainfall_factor", exact = TRUE]])
})

# Guards: each basin is a catchment folder holding 4_calibration, as a site's, which
# catchment_status() and the app read
test_that("each basin is a catchment folder holding 4_calibration", {
  b <- make_basins(1)
  as_person("Ann Custodian", "custodian", "ann") # nolint: object_usage_linter.
  do.call(calibrate_batch, c(list(b$root, b$output), quick))
  basin <- file.path(b$output, "B01")
  module <- file.path(basin, "4_calibration")
  project <- file.path(module, "project")
  expect_true(file.exists(file.path(project, pdmS7:::.marker)))
  expect_true(all(file.exists(file.path(module, c("handoff.yml", "summary.md")))))
  expect_true(file.exists(file.path(basin, "index.md")))
  # Nothing of the project left at the top of the basin's folder.
  expect_setequal(list.files(basin), c("4_calibration", "index.md"))
  h <- yaml::read_yaml(file.path(module, "handoff.yml"))
  result <- read_projects(project)
  expect_identical(h$module$name, "4_calibration")
  expect_identical(h$project, "project")
  expect_identical(h$candidate, result$candidate)
  expect_equal(h$scores$calibration, result$candidate_score, tolerance = 1e-12)
  expect_equal(h$scores$validation, result$validation_score, tolerance = 1e-12)
  expect_false(h$protocol$staged)
  # Four of the seven modules' rows say not run; 4_calibration is ok.
  status <- catchment_status(basin, write = FALSE)
  expect_identical(status$status[status$module == "4_calibration"], "ok")
  expect_identical(sum(status$status == "not run"), length(pdmS7:::.modules) - 1L)
  expect_identical(attr(status, "start"), file.path("4_calibration", "handoff.yml"))
  expect_identical(pdmS7:::.app_project(basin), project)
  # A finished basin passing through again keeps its hand-off as it was.
  before <- tools::md5sum(file.path(module, "handoff.yml"))
  do.call(calibrate_batch, c(list(b$root, b$output), quick))
  expect_identical(tools::md5sum(file.path(module, "handoff.yml")), before)
})

# Guards: a batch run before 0.75.0, its project at <output>/<basin>, carries on where it
# stopped once moved, with no step repeated
test_that("a project in the layout before 0.75.0 is moved into 4_calibration and resumed", {
  b <- make_basins(2)
  as_person("Ann Custodian", "custodian", "ann") # nolint: object_usage_linter.
  old <- file.path(b$output, "B01")
  start_calibration_project(old, "B01", "B01", "Batch calibration", 20, "O", "S", id = "B01")
  register_data(old, file.path(b$root, "B01", "forcing.csv"),
                file.path(b$root, "B01", "flow.csv"), c("2023-10-08", "2023-10-28"),
                c("2023-10-29", "2023-11-03"), wettest_years = 0)
  status <- do.call(calibrate_batch, c(list(b$root, b$output), quick))
  expect_identical(status$state, c("done", "done"))
  expect_match(status$message[1], "Moved from the layout before 0.75.0")
  expect_identical(status$message[2], "")
  project <- pdmS7:::.basin_project(b$output, "B01")
  expect_false(file.exists(file.path(old, pdmS7:::.marker)))
  expect_false(file.exists(file.path(b$output, ".moving-B01")))
  types <- read_project(project)$entries$type
  # Started and registered once, before the move; the rest after it.
  expect_identical(types[1:6], c("project_start", "data_registered", "structure_selected",
                                 "auto_calibration", "candidate", "validation"))
  expect_true(all(verify_project(project)$ok))
  expect_identical(batch_results(b$output)$project, c("B01", "B02"))
  # A move cut off half-way stops that basin, saying where its project is.
  old2 <- file.path(b$output, "B02")
  unlink(old2, recursive = TRUE)
  start_calibration_project(old2, "B02", "B02", "Batch calibration", 40, "O", "S", id = "B02")
  dir.create(file.path(b$output, ".moving-B02"))
  status <- do.call(calibrate_batch, c(list(b$root, b$output), quick))
  expect_identical(status$state, c("done", "failed"))
  expect_match(status$message[2], "A move of B02 was interrupted")
})
