# ============================================================ #
# Tool:         test_catchment
# Description:  One folder a catchment, one folder a module: where the rain module's files
#               go, the hand-off read under its new name and its old, catchment_status() and
#               index.md, new_catchment(), and site.yml finding 1_rain beside it
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-12-05
# Tier:         1
# Inputs:       Temporary folders, made in each test
# Outputs:      testthat expectations
# Dependencies: testthat, yaml
# ============================================================ #

# A rain module's hand-off in a catchment folder: one series, hourly, its file in series/.
fake_rain_module <- function(catchment, headline = "thiessen recommended; 0 warnings") {
  module <- file.path(catchment, "1_rain")
  dir.create(file.path(module, "series"), recursive = TRUE, showWarnings = FALSE)
  writeLines(c("time,value", "2010-10-01 00:00:00,0"), file.path(module, "series", "thiessen.csv"))
  write_calibration_inputs(file.path(module, "handoff.yml"), c(thiessen = "series/thiessen.csv"),
                           period = c("2010-10-01", "2012-10-01"), step_hours = 1,
                           module = .module_record("1_rain", headline))
  module
}

test_that("the rain module's files go to tables/, plots/, cache/ or the top", {
  folder <- tempfile("module-")
  on.exit(unlink(folder, recursive = TRUE), add = TRUE)
  names <- c("rain_ranking.csv", "gauge_map.png", "gauge_downloads.csv", "radar_cells.rds",
             "radar_merge_key.txt", "handoff.yml", "report.html")
  # By the rule: a cache file to cache/, whatever its extension; any other CSV to tables/; a
  # PNG to plots/; the rest at the top.
  expect_identical(.rain_out(folder, names),
                   file.path(folder, c("tables/rain_ranking.csv", "plots/gauge_map.png",
                                       "cache/gauge_downloads.csv", "cache/radar_cells.rds",
                                       "cache/radar_merge_key.txt", "handoff.yml",
                                       "report.html")))
  expect_true(all(dir.exists(file.path(folder, c("tables", "plots", "cache")))))
})

test_that("a cache file left at the top by an older run moves into cache/", {
  folder <- tempfile("module-")
  on.exit(unlink(folder, recursive = TRUE), add = TRUE)
  dir.create(folder)
  writeLines("kept", file.path(folder, "radar_extract.csv"))
  path <- .rain_out(folder, "radar_extract.csv")
  expect_identical(readLines(path), "kept")
  expect_false(file.exists(file.path(folder, "radar_extract.csv")))
  # A cache file already in cache/ is never overwritten by one left at the top.
  writeLines("stale", file.path(folder, "radar_extract.csv"))
  .rain_out(folder, "radar_extract.csv")
  expect_identical(readLines(path), "kept")
})

test_that("the hand-off is read as handoff.yml, or as calibration_inputs.yml in an old folder", {
  folder <- tempfile("catchment-")
  on.exit(unlink(folder, recursive = TRUE), add = TRUE)
  module <- fake_rain_module(folder)
  ci <- read_calibration_inputs(module)
  expect_identical(basename(ci$file), "handoff.yml")
  expect_identical(ci$module$name, "1_rain")
  expect_identical(ci$rain$thiessen, file.path(normalizePath(module), "series", "thiessen.csv"))
  # An old folder holds calibration_inputs.yml and catchment_rain/.
  old <- tempfile("rain_comparison-")
  on.exit(unlink(old, recursive = TRUE), add = TRUE)
  dir.create(file.path(old, "catchment_rain"), recursive = TRUE)
  file.create(file.path(old, "catchment_rain", "thiessen.csv"))
  write_calibration_inputs(file.path(old, "calibration_inputs.yml"),
                           c(thiessen = "catchment_rain/thiessen.csv"),
                           period = c("2010-10-01", "2012-10-01"), step_hours = 1)
  ci_old <- read_calibration_inputs(old)
  expect_identical(basename(ci_old$file), "calibration_inputs.yml")
  expect_null(ci_old$module)
  expect_error(read_calibration_inputs(tempdir()), "No handoff.yml at")
})

test_that("catchment_status() lists every module, and marks one whose input was run again", {
  folder <- tempfile("catchment-")
  on.exit(unlink(folder, recursive = TRUE), add = TRUE)
  dir.create(folder)
  # Nothing run: seven modules, each "not run", and nowhere to start.
  empty <- catchment_status(folder)
  expect_identical(empty$module, c("1_rain", "2_rating", "3_checks", "4_calibration",
                                   "5_diagnostics", "6_uncertainty", "7_postprocessing"))
  expect_identical(empty$status, rep("not run", 7))
  expect_null(attr(empty, "start"))
  expect_identical(attr(empty, "name"), basename(normalizePath(folder)))
  # The rain module run: ok, with its headline.
  fake_rain_module(folder, "thiessen recommended; 2 warnings")
  # A later module that read the rain module's hand-off records its checksum.
  later <- file.path(folder, "4_calibration")
  dir.create(later)
  record <- .module_record("4_calibration", "NSE 0.86", catchment = folder, read = "1_rain")
  expect_identical(record$read[["1_rain"]],
                   unname(tools::md5sum(file.path(folder, "1_rain", "handoff.yml"))))
  yaml::write_yaml(list(module = record), file.path(later, "handoff.yml"))
  status <- catchment_status(folder)
  expect_identical(status$status, c("ok", "not run", "not run", "ok", "not run", "not run",
                                    "not run"))
  expect_identical(status$headline[1], "thiessen recommended; 2 warnings")
  # The rain module run again: its hand-off changes, so the calibration is out of date.
  fake_rain_module(folder, "multiquadric recommended; 0 warnings")
  again <- catchment_status(folder)
  expect_identical(again$status[4], "out of date: 1_rain run again since")
  expect_identical(again$status[1], "ok")
  # index.md holds the same: one row a module, and where to start.
  index <- readLines(file.path(folder, "index.md"))
  expect_identical(sum(startsWith(index, "| ") & !startsWith(index, "| Module")), 7L)
  expect_true(any(grepl("| 4_calibration |", index, fixed = TRUE)))
  expect_true(any(grepl("out of date: 1_rain run again since", index, fixed = TRUE)))
  expect_true(any(startsWith(index, "Start with: ")))
  expect_output(print(again), "out of date: 1_rain run again since")
  expect_error(catchment_status(file.path(folder, "nowhere")), "catchment's folder that exists")
})

test_that("new_catchment() sets up the settings and the data, and never overwrites", {
  folder <- tempfile("catchment-")
  on.exit(unlink(folder, recursive = TRUE), add = TRUE)
  expect_message(new_catchment(folder), "compare_rain")
  expect_true(all(file.exists(file.path(folder, c("rain.yml", "site.yml", "data/README.txt")))))
  # rain.yml writes to the rain module; site.yml gives no rain, so it takes 1_rain's.
  expect_identical(read_rain_settings(folder)$output_folder,
                   file.path(normalizePath(folder), "1_rain"))
  site <- yaml::read_yaml(file.path(folder, "site.yml"))
  expect_null(site$data$rain)
  expect_null(site$rain_comparison)
  writeLines("mine", file.path(folder, "site.yml"))
  expect_message(new_catchment(folder), "Kept as they were.*site.yml")
  expect_identical(readLines(file.path(folder, "site.yml")), "mine")
})

test_that("a catchment's site.yml takes its rain from 1_rain beside it", {
  folder <- tempfile("catchment-")
  on.exit(unlink(folder, recursive = TRUE), add = TRUE)
  suppressMessages(new_catchment(folder, practice = TRUE))
  # Before the comparison has run, there is no rain to take.
  expect_error(read_site_settings(file.path(folder, "site.yml")), "Give a rain file")
  module <- fake_rain_module(folder)
  s <- read_site_settings(file.path(folder, "site.yml"))
  expect_identical(names(s$rain), "thiessen")
  expect_identical(normalizePath(s$rain_comparison), normalizePath(module))
  # Rain given in site.yml wins: 1_rain is not read.
  lines <- readLines(file.path(folder, "site.yml"))
  at <- grep("^  # rain: not given", lines)
  lines[at] <- "  rain: gauge_mill_lane.csv"
  writeLines(lines, file.path(folder, "site.yml"))
  given <- read_site_settings(file.path(folder, "site.yml"))
  expect_null(given$calibration_inputs)
  expect_identical(basename(given$rain[[1]]), "gauge_mill_lane.csv")
})
