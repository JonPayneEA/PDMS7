# review_calibration(): the choices a run made for itself and what wants a person's eye, read
# back from the project's log.

test_that("the review lists the recorded choices, a parameter at its bound, reviews first", {
  folder <- tempfile("review-")
  defer_to(function() unlink(folder, recursive = TRUE), environment()) # nolint
  as_person("Ann Custodian", "custodian", "ann") # nolint: object_usage_linter.
  d <- log_data() # nolint: object_usage_linter.
  start_calibration_project(folder, "Test", "1", "Testing", 20, "Owner", "Steward")
  decisions <- list(
    list(name = "rainfall factor", chosen = "searched over 0.500 to 0.600",
         reason = "the rain evidence cannot close the balance", review = TRUE,
         setting = "rainfall_factor"),
    list(name = "peak tolerance", chosen = "none", reason = "forecast_use stage",
         review = FALSE, setting = "peak_tolerance"))
  register_data(folder, d$forcing, d$observed, calibration = c(121, 700),
                validation = c(701, nrow(d$forcing)), wettest_years = 0,
                decisions = decisions)
  start <- d$truth
  start$fc <- 0.55
  parent <- select_structure(folder, start, "Start.")$id
  # The truth's fc is 1; a search held to 0.5 to 0.6 ends at the upper bound.
  e <- log_auto_calibration(folder, parent, lower = c(fc = 0.5), upper = c(fc = 0.6),
                            objective = "nse", control = list(maxit = 20), reasoning = "Test.")
  propose_candidate(folder, e$id, "Test.")
  r <- review_calibration(folder)
  # Two for review (the recorded factor, fc at its upper bound), then the tolerance, recorded.
  expect_identical(r$level, c("review", "review", "recorded"))
  expect_identical(r$item, c("rainfall factor", "fc at its upper bound", "peak tolerance"))
  expect_match(r$finding[2], "the balance wanted more than the rain evidence allows")
  expect_identical(r$setting[1:2], c("rainfall_factor", "rainfall_factor"))
})

test_that("site settings: choices auto takes the comparison's factor, a setting wins", {
  folder <- tempfile("rain_comparison")
  dir.create(file.path(folder, "catchment_rain"), recursive = TRUE)
  file.create(file.path(folder, "catchment_rain", "thiessen.csv"))
  write_calibration_inputs(
    file.path(folder, "calibration_inputs.yml"), c(thiessen = "catchment_rain/thiessen.csv"),
    period = c("2010-10-01", "2018-10-01"), step_hours = 0.25,
    rainfall_factor = list(decision = "searched", range = c(0.85, 1), reason = "a deficit",
                           review = FALSE))
  site <- function(extra) {
    home <- tempfile("site")
    dir.create(file.path(home, "data"), recursive = TRUE)
    for (f in c("flow.csv", "pet.csv")) file.create(file.path(home, "data", f))
    writeLines(c("site: {name: T, area_km2: 12.5}",
                 "data: {folder: data, step_hours: 0.25, flow: flow.csv, pet: pet.csv}",
                 "calibration: ['2010-10-01', '2015-09-30 23:45']",
                 "validation: ['2015-10-01', '2018-09-30 23:45']",
                 sprintf("rain_comparison: %s", folder), extra), file.path(home, "site.yml"))
    read_site_settings(file.path(home, "site.yml"))
  }
  # Manual, the default: fixed, as now.
  m <- site(character(0))
  expect_null(m$rainfall_factor)
  expect_identical(m$choices, "manual")
  # Auto: the comparison's range, with its reason.
  a <- site("choices: auto")
  expect_identical(a$rainfall_factor, c(0.85, 1))
  expect_match(a$rainfall_factor_reason, "auto, from the rain comparison: a deficit")
  # A setting given wins over choices: auto.
  given <- site(c("choices: auto", "rainfall_factor: fixed"))
  expect_null(given$rainfall_factor)
  expect_identical(given$rainfall_factor_reason, "fixed at 1 in the settings")
  expect_identical(site(c("choices: auto", "rainfall_factor: [0.9, 1.1]"))$rainfall_factor,
                   c(0.9, 1.1))
  # rainfall_factor: auto under manual choices takes it too.
  expect_identical(site("rainfall_factor: auto")$rainfall_factor, c(0.85, 1))
  expect_error(site("choices: sometimes"), "choices must be auto or manual")
  # Regression: read again in R, as calibrate_site.R does, an auto factor stays auto, with its
  # reason and its review; it used to come back as a range given in the settings.
  again <- read_site_settings(a)
  expect_identical(again$rainfall_factor, c(0.85, 1))
  expect_identical(again$rainfall_factor_reason, a$rainfall_factor_reason)
  # Changed in R, it counts as given.
  a$rainfall_factor <- c(0.9, 1.2)
  expect_identical(read_site_settings(a)$rainfall_factor_reason, "a range given in the settings")
  # Regression: an auto factor that came from choices: auto follows choices when it is changed
  # in R. It used to keep the comparison's range of 0.85 to 1 under choices: manual.
  b <- site("choices: auto")
  b$choices <- "manual"
  b <- read_site_settings(b)
  expect_null(b$rainfall_factor)
  expect_identical(b$rainfall_factor_reason, "fixed at 1, the default under choices: manual")
  b$choices <- "auto"
  expect_identical(read_site_settings(b)$rainfall_factor, c(0.85, 1))
  # rainfall_factor: auto given in the file is not choices': it stays auto under manual.
  r <- site("rainfall_factor: auto")
  r$choices <- "manual"
  expect_identical(read_site_settings(r)$rainfall_factor, c(0.85, 1))
})

test_that("review_batch stacks every site's review, reviews first, then by basin", {
  output <- tempfile("batch-")
  for (b in c("beck", "aire", "cam")) {
    dir.create(pdmS7:::.basin_project(output, b), recursive = TRUE)
    file.create(file.path(pdmS7:::.basin_project(output, b), pdmS7:::.marker))
  }
  local_mocked_bindings(
    batch_status = function(output) data.frame(basin = c("beck", "aire", "cam")),
    review_calibration = function(project, drop) {
      # <output>/<basin>/4_calibration/project
      switch(basename(dirname(dirname(project))),
        beck = data.frame(level = c("recorded", "review"), item = c("mask", "fc at bound"),
                          finding = c("none", "upper"), setting = c("mask", "rainfall_factor")),
        aire = data.frame(level = "review", item = "validation below calibration",
                          finding = "0.8 against 0.6", setting = "windows"),
        cam = stop("no log"))
    })
  r <- review_batch(output)
  # Reviews first, by basin (aire, beck, cam), then what was only recorded.
  expect_identical(r$basin, c("aire", "beck", "cam", "beck"))
  expect_identical(r$level, c("review", "review", "review", "recorded"))
  # A project that cannot be read is listed for review, not dropped.
  expect_identical(r$item[3], "the project could not be read")
})
