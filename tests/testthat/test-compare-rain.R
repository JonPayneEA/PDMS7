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
  out <- x$folder
  expect_true(file.exists(file.path(out, "calibration_inputs.yml")))
  expect_true(file.exists(file.path(out, "rain_ranking.csv")))
  expect_false(file.exists(file.path(out, "report.html")))
  expect_length(list.files(out, "\\.png$"), 0)
  expect_identical(names(read_calibration_inputs(out)$rain), x$handoff$series)
  expect_output(print(x), "Recommended for calibration")
})
