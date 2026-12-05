# ============================================================ #
# Tool:         test-calibration-modules
# Description:  The calibration modules: check_record() writes 3_checks in the module shape
#               and records the hand-offs it read; calibrate_site() runs the checks when they
#               are missing or out of date and stops after them while stop_after_checks is
#               true; diagnose_site() and input_uncertainty() stop, naming calibrate_site(),
#               before 4_calibration exists; the summary's Markdown becomes report blocks
# Flode Module: standalone; target reach.hydro
# Author:       pdmS7 contributors
# Created:      2026-12-05
# Tier:         1
# Inputs:       The practice site of new_site(practice = TRUE), in a temporary folder
# Outputs:      None
# Dependencies: testthat, yaml
# ============================================================ #

practice_site <- function() {
  folder <- file.path(tempfile("calib-"), "Practice")
  suppressMessages(new_site(folder, practice = TRUE))
  folder
}

# Guards: the summary's Markdown lines become the blocks a report prints
test_that("Markdown lines become headings, paragraphs and lists", {
  blocks <- .calib_md_blocks(c(
    "## 2. The water balance", "",
    "The first check", "on the rain.", "",
    "- Runoff ratio: **0.45**.",
    "  Below 1 is normal.",
    "- `budyko.png`: each year.",
    "", "### Floods", "1. Read the report."))
  kinds <- vapply(blocks, `[[`, "", "kind")
  expect_identical(kinds, c("heading", "paragraph", "list", "heading", "list"))
  expect_identical(blocks[[1]]$text, "2. The water balance")
  expect_identical(blocks[[1]]$level, 2L)
  # Two lines, one paragraph; the bold and code marks dropped; an indented line continues
  # the item above it.
  expect_identical(blocks[[2]]$text, "The first check on the rain.")
  expect_identical(blocks[[3]]$items, c("Runoff ratio: 0.45. Below 1 is normal.",
                                        "budyko.png: each year."))
  expect_identical(blocks[[4]]$level, 3L)
  expect_identical(blocks[[5]]$items, "1. Read the report.")
})

# Guards: 3_checks in the module shape, and calibrate_site() stopping after it
test_that("check_record() writes 3_checks; calibrate_site() stops after the checks", {
  folder <- practice_site()
  on.exit(unlink(dirname(folder), recursive = TRUE), add = TRUE)
  # A stand-in 2_rating hand-off, so the checks record that they read it.
  dir.create(file.path(folder, "2_rating"))
  writeLines("module: {name: 2_rating}", file.path(folder, "2_rating", "handoff.yml"))
  utils::capture.output(checks <- check_record(folder))
  expect_s3_class(checks, "pdm_record_checks")
  m <- file.path(folder, "3_checks")
  expect_true(all(file.exists(file.path(m, c("report.html", "summary.md", "handoff.yml",
                                             "settings_used.yml", "input_checks.txt")))))
  # The practice site has two rain gauges and one rain file: eight plots, each in plots/.
  expect_setequal(list.files(file.path(m, "plots")),
                  c("series.png", "budyko.png", "years.png", "double_mass.png",
                    "runoff_ratio_by_year.png", "events_balance.png", "recessions.png",
                    "gauge_response.png"))
  expect_true(file.exists(file.path(m, "tables", "water_balance_by_year.csv")))
  # No folder of the old script's own numbering, and no reading guide.
  expect_false(any(dir.exists(file.path(folder, c("output", "1_data", "3_events")))))
  h <- yaml::read_yaml(file.path(m, "handoff.yml"))
  expect_identical(h$module$name, "3_checks")
  expect_identical(names(h$module$read), "2_rating")
  # YAML keeps 15 significant figures.
  expect_equal(h$water_balance$runoff_ratio, checks$wb$record$runoff_ratio, tolerance = 1e-12)
  expect_identical(h$events$found, nrow(checks$events))
  # The settings as site.yml names them.
  used <- yaml::read_yaml(file.path(m, "settings_used.yml"))
  expect_equal(used$area_km2, 60)
  # index.md lists it, as the modules sit in the settings file's own folder.
  status <- catchment_status(folder, write = FALSE)
  expect_identical(status$status[status$module == "3_checks"], "ok")
  expect_true(file.exists(file.path(folder, "index.md")))

  # stop_after_checks is true in a new site.yml: calibrate_site() calibrates nothing.
  out <- utils::capture.output(x <- calibrate_site(folder))
  expect_null(x)
  expect_false(dir.exists(file.path(folder, "4_calibration")))
  expect_false(any(grepl("checking the record first", out)))
  # The rating run again: the checks are out of date, so calibrate_site() runs them again.
  writeLines("module: {name: 2_rating, run: '2026-01-01 00:00'}",
             file.path(folder, "2_rating", "handoff.yml"))
  expect_match(catchment_status(folder, write = FALSE)$status[3], "out of date: 2_rating")
  out <- utils::capture.output(calibrate_site(folder))
  expect_true(any(grepl("3_checks is out of date: 2_rating run again since", out, fixed = TRUE)))
  expect_identical(catchment_status(folder, write = FALSE)$status[3], "ok")
})

# Guards: the later modules never recalibrate, and say what to run
test_that("diagnose_site() and input_uncertainty() name calibrate_site() before it has run", {
  folder <- practice_site()
  on.exit(unlink(dirname(folder), recursive = TRUE), add = TRUE)
  expect_error(diagnose_site(folder), "4_calibration has not been run .*calibrate_site\\(\\)")
  expect_error(input_uncertainty(folder),
               "4_calibration has not been run .*calibrate_site\\(\\)")
  expect_false(any(dir.exists(file.path(folder, c("5_diagnostics", "6_uncertainty")))))
})

test_that("output: keeps the modules apart in a folder of their own", {
  folder <- practice_site()
  on.exit(unlink(dirname(folder), recursive = TRUE), add = TRUE)
  settings <- read_site_settings(file.path(folder, "site.yml"))
  settings$output <- "results"
  settings <- read_site_settings(settings)
  expect_identical(settings$output, file.path(normalizePath(folder), "results"))
  utils::capture.output(check_record(settings))
  expect_true(file.exists(file.path(folder, "results", "3_checks", "handoff.yml")))
  # No index.md in the catchment's folder or the results': the modules are apart from it.
  expect_false(file.exists(file.path(folder, "index.md")))
})

# Guards: calibration_mode: manual registers for the app and stops; the app opens the site's
# project and starts from the candidate; a candidate proposed by hand is then validated
test_that("calibration_mode: manual registers the data for the app, with no search", {
  withr::local_options(pdmS7.user = "A Tester", pdmS7.role = "custodian")
  folder <- practice_site()
  on.exit(unlink(dirname(folder), recursive = TRUE), add = TRUE)
  settings <- read_site_settings(file.path(folder, "site.yml"))
  expect_identical(settings$calibration_mode, "auto")
  settings$calibration_mode <- "by hand"
  expect_error(read_site_settings(settings), "calibration_mode must be auto, manual or both")
  settings$calibration_mode <- "manual"
  settings$stop_after_checks <- FALSE
  utils::capture.output(x <- calibrate_site(settings))
  project <- file.path(folder, "4_calibration", "project")
  # Started, registered and a structure selected: three entries, no search, no candidate.
  types <- vapply(.read_entries(.project_path(project)), `[[`, "", "type")
  expect_identical(types, c("project_start", "data_registered", "structure_selected"))
  expect_null(x$model)
  h <- yaml::read_yaml(file.path(folder, "4_calibration", "handoff.yml"))
  expect_identical(h$calibration_mode, "manual")
  expect_null(h$candidate)
  expect_identical(h$trials, 0L)
  expect_match(readLines(file.path(folder, "4_calibration", "summary.md")),
               "calibration_app", all = FALSE)
  # The later modules wait for a candidate, and say where to make one.
  expect_error(diagnose_site(settings), "no candidate yet: propose one in calibration_app")
  # A second run, still without a candidate, leaves the project as it is.
  utils::capture.output(calibrate_site(settings))
  expect_length(.read_entries(.project_path(project)), 3)

  # The app finds the project from the catchment's folder or its site.yml.
  expect_identical(.app_project(folder), file.path(normalizePath(folder), "4_calibration",
                                                   "project"))
  expect_identical(.app_project(file.path(folder, "site.yml")), .app_project(folder))
  expect_identical(.app_project(project), project)
  expect_null(.app_project(NULL))

  # One trial by hand from the structure, proposed as the candidate; the app now starts there,
  # not from the latest run.
  log_trial(project, parent = "0003", changes = c(surface.k1 = 10), verdict = "better",
            reasoning = "A slower fast store, by hand.")
  log_trial(project, parent = "0004", changes = c(surface.k1 = 14), verdict = "worse",
            reasoning = "Too slow.")
  propose_candidate(project, "0004", "The better trial by hand.")
  entries <- .read_entries(.project_path(project))
  choices <- c(`0003 structure` = "0003", `0004 trial` = "0004", `0005 trial` = "0005")
  expect_identical(.default_parent(entries, choices), "0004")
  expect_identical(.default_parent(entries[1:5], choices), "0005")
  expect_identical(.default_parent(entries, character(0)), character(0))

  # calibrate_site() again: the candidate is validated and 4_calibration updated, with no
  # search added to the log.
  utils::capture.output(y <- calibrate_site(settings))
  types <- vapply(.read_entries(.project_path(project)), `[[`, "", "type")
  expect_false("auto_calibration" %in% types)
  expect_true("validation" %in% types)
  h <- yaml::read_yaml(file.path(folder, "4_calibration", "handoff.yml"))
  # The candidate is its own entry, the sixth, proposing trial 0004.
  expect_identical(h$candidate, "0006")
  expect_identical(read_projects(project)$candidate, "0006")
  expect_identical(y$config$surface$k1, 10)
})

test_that("the app refuses a folder with no project, saying what to run", {
  folder <- practice_site()
  on.exit(unlink(dirname(folder), recursive = TRUE), add = TRUE)
  expect_error(.app_project(folder), "No calibration project .*calibrate_site")
  expect_error(.app_project(file.path(folder, "data")), "Not a calibration project")
})
