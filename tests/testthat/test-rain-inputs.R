# ============================================================ #
# Tool:         test_rain_inputs
# Description:  The rain comparison's data in: gauge names, the search, the gauges looked up
#               and downloaded, with reach.io replaced by fakes, and the files onto one step
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-11-30
# Tier:         1
# Inputs:       Hand-built station lists, readings and files in a temporary folder
# Outputs:      testthat expectations
# Dependencies: testthat
# ============================================================ #

# A 10 km square catchment, its corner at the origin, its centroid at (5000, 5000).
square <- data.frame(x = c(0, 10000, 10000, 0), y = c(0, 0, 10000, 10000))
centroid <- c(x = 5000, y = 5000)

# Guards: names short and safe, and never the same twice
test_that("gauge names", {
  expect_identical(.rain_gauge_name(c("Lower Brook", "Lower Brook", "12 Acres", "--")),
                   c("lower_brook", "lower_brook_1", "gauge_12_acres", "gauge_"))
})

# Guards: the 15-minute rain measure of each station, the qualified one first
test_that("each station's rain measure", {
  found <- data.frame(notation = c("a", "a", "b", "c"),
                      parameter = c("rainfall", "rainfall", "rainfall", "level"),
                      period = c("15min", "15min", "15min", "15min"),
                      measure_notation = c("a-rain", "a-rain-qualified", "b-rain", "c-level"))
  m <- .rain_measures(found)
  expect_identical(m$measure_notation, c("a-rain-qualified", "b-rain"))
})

# Guards: the radius reaches the far corner, plus 10 km, rounded up
test_that("the search radius", {
  # The corners are sqrt(5000^2 + 5000^2) = 7071 m from the centroid: 7.07 + 10, up to 18 km.
  expect_identical(.rain_search_radius(square, centroid), 18)
  expect_identical(.rain_search_radius(square, centroid, 25), 25)
})

# Guards: the gauges found, nearest the catchment first, those without a WISKI ID left out
test_that("the gauges near the catchment", {
  rain <- data.frame(wiskiID = c("w1", "w2", NA), label = c("Far", "Inside", "None"),
                     easting = c(13000, 5000, 1), northing = c(5000, 6000, 1),
                     measure_notation = c("m1", "m2", "m3"))
  n <- .rain_nearby(rain, square, centroid)
  # Inside: 0 km out, 1 km from the centroid. Far: 3 km out, 8 km from the centroid.
  expect_identical(n$wiski_id, c("w2", "w1"))
  expect_identical(n$inside, c(TRUE, FALSE))
  expect_equal(n$km_outside, c(0, 3))
  expect_equal(n$km_from_centroid, c(1, 8))
  expect_null(.rain_nearby(rain[3, ], square, centroid))
})

# Guards: a gauge from the list, another looked up once, a repeat refused
test_that("the gauges chosen", {
  listed <- data.frame(wiski_id = "w1", label = "Far", x = "13000", y = "5000", measure = "m1")
  asked <- character(0)
  find <- function(id) {
    asked <<- c(asked, id)
    data.frame(label = "Looked Up", easting = 2000, northing = 3000, measure_notation = "m9")
  }
  g <- .rain_gauge_info(c("w1", "w9"), listed, find)
  expect_identical(asked, "w9")
  expect_identical(g$gauges$name, c("far", "looked_up"))
  expect_identical(g$gauges$file, c("rain_w1.csv", "rain_w9.csv"))
  expect_equal(g$info$x, c(13000, 2000))
  expect_error(.rain_gauge_info(c("w1", "w1"), listed, find), "twice")
  expect_error(.rain_gauge_info("w8", listed[0, ], function(id) data.frame()), "No 15-minute")
})

# Guards: a gauge downloaded, written, and recorded; downloaded again only when not covered
test_that("the gauges downloaded", {
  folder <- tempfile("rain-data-")
  dir.create(folder)
  on.exit(unlink(folder, recursive = TRUE), add = TRUE)
  gauges <- data.frame(name = "far", file = "rain_w1.csv", wiski_id = "w1")
  info <- data.frame(label = "Far", measure = "m1")
  requests <- 0L
  fetch <- function(measure, from, to) {
    requests <<- requests + 1L
    data.frame(dateTime = as.POSIXct("2020-01-01", tz = "UTC") + 900 * (0:3),
               value = c(0.2, 0.4, 9, 0), quality = c("Good", "Suspect", "Missing", "Good"))
  }
  chunks <- function(from, to) data.frame(chunk_from = from, chunk_to = to)
  record <- file.path(folder, "gauge_downloads_record.csv")
  d <- .rain_download_gauges(gauges, info, "2020-01-01", "2020-02-01", folder, record,
                             data.frame(wiski_id = character(0)), chunks, fetch)
  # Four readings, the Missing one a gap; one Suspect flag counted.
  expect_identical(requests, 1L)
  expect_identical(c(d$readings, d$missing), c(4L, 1L))
  expect_identical(d$flags, "Suspect 1")
  written <- data.table::fread(file.path(folder, "rain_w1.csv"))
  expect_equal(written$value, c(0.2, 0.4, NA, 0))
  # The window is recorded, so the same window again is not downloaded; its counts come from
  # the previous run's table.
  earlier <- data.frame(wiski_id = "w1", readings = "4", missing = "1", flags = "Suspect 1")
  again <- .rain_download_gauges(gauges, info, "2020-01-01", "2020-02-01", folder, record,
                                 earlier, chunks, fetch)
  expect_identical(requests, 1L)
  expect_identical(again$readings, 4L)
  # A longer window than the one recorded: downloaded again.
  .rain_download_gauges(gauges, info, "2019-01-01", "2020-02-01", folder, record, earlier,
                        chunks, fetch)
  expect_identical(requests, 2L)
})

# Guards: the averages asked for, the series' own names and the Thiessen weights' gauges
test_that("the names of the series", {
  gauges <- data.frame(name = c("lower", "upper"), wiski_id = c("w1", "w2"))
  n <- .rain_series_names(gauges, c(w1 = 0.4, upper = 0.6), c("thiessen", "idw"), "radar_ea")
  # A weight named by WISKI ID takes its gauge's name.
  expect_identical(names(n$thiessen_weights), c("lower", "upper"))
  expect_error(.rain_series_names(gauges, NULL, "nearest", NULL), "cannot build: nearest")
  expect_error(.rain_series_names(gauges, NULL, "idw", "kriging"), "a name of its own")
  expect_error(.rain_series_names(gauges, c(w9 = 1), "idw", NULL),
               "names gauges not in use: w9.*lower \\(WISKI ID w1\\)")
})

# Guards: every series read onto the same steps, in its own units, a short one warned of
test_that("the files onto one time step", {
  folder <- tempfile("rain-files-")
  dir.create(folder)
  on.exit(unlink(folder, recursive = TRUE), add = TRUE)
  time <- format(as.POSIXct("2020-01-01", tz = "UTC") + 3600 * (0:71), "%Y-%m-%d %H:%M:%S")
  write <- function(name, value, n = 72) {
    data.table::fwrite(data.frame(time = time[seq_len(n)], value = value[seq_len(n)]),
                       file.path(folder, name))
  }
  write("flow.csv", rep(2, 72))
  write("pet.csv", rep(0.1, 72))
  write("g1.csv", rep(1, 72))
  # The second gauge stops after a day, short of the period's three: padded with gaps.
  write("g2.csv", rep(0.5, 72), n = 24)
  expect_warning(
    s <- .rain_on_one_step(c(g1 = "g1.csv", g2 = "g2.csv"), c("g1", "g2"), folder, "flow.csv",
                           "pet.csv", "2020-01-01", "2020-01-04", step_hours = 1,
                           downloaded = TRUE),
    "g2 covers 2020-01-01 to 2020-01-01 only.*Delete its file to download it again")
  # Three days of hourly steps, from the start of the first to the start of the last.
  expect_identical(nrow(s$grid), 72L)
  expect_identical(colnames(s$G), c("g1", "g2"))
  expect_equal(s$G[1:24, "g2"], rep(0.5, 24))
  expect_true(all(is.na(s$G[25:72, "g2"])))
  expect_equal(s$flow, rep(2, 72), ignore_attr = TRUE)
  expect_error(.rain_on_one_step(c(g3 = "g3.csv"), "g3", folder, "flow.csv", "pet.csv",
                                 "2020-01-01", "2020-01-04", 1), "Cannot find")
})

# Guards: each gauge's factor onto the long-term average, relative and absolute
test_that("the gauges corrected to the long-term average", {
  time <- as.POSIXct("2010-01-01", tz = "UTC") + 3600 * (0:(8766 - 1))
  # A year of hours: g1 1 mm an hour is 8766 mm a year against a cell of 10000, a factor of
  # 10000 / 8766 = 1.1408; g2 0.5 mm an hour, 4383 mm, against 4383: 1. g3 has half the
  # record, under 70%: left at 1, with a warning.
  g3 <- rep(1, 8766)
  g3[1:4383] <- NA
  raw <- list(g1 = data.frame(time = time, value = 1), g2 = data.frame(time = time, value = 0.5),
              g3 = data.frame(time = time, value = g3))
  lta <- c(g1 = 10000, g2 = 4383, g3 = 9000)
  expect_warning(a <- .rain_lta_corrections(raw, names(raw), lta, "2010-01-01",
                                            time[8766] + 3600, "absolute"),
                 "Under 70% of the correction record for g3")
  expect_equal(a$factor, c(round(10000 / 8766, 3), 1, 1))
  expect_equal(a$coverage, c(1, 1, 0.5))
  # Relative: each over the median of 1.1408 and 1, which is 1.0704.
  r <- suppressWarnings(.rain_lta_corrections(raw, names(raw), lta, "2010-01-01",
                                              time[8766] + 3600, "relative"))
  m <- stats::median(c(10000 / 8766, 1))
  expect_equal(r$factor, c(round(10000 / 8766 / m, 3), round(1 / m, 3), 1))
})

# Guards: why the record cannot be checked, by the first thing missing
test_that("why the flow record is not checked", {
  expect_match(.rain_record_skip(NULL, 0.25, TRUE), "neither stage_file")
  expect_match(.rain_record_skip("stage.csv", 1, TRUE), "needs 15-minute data")
  expect_match(.rain_record_skip("stage.csv", 0.25, FALSE), "needs the reach.rate package")
  expect_null(.rain_record_skip("stage.csv", 0.25, TRUE))
})

# Guards: the station's qualified level, downloaded and written whole, Missing as gaps
test_that("the stage downloaded", {
  path <- tempfile(fileext = ".csv")
  on.exit(unlink(path), add = TRUE)
  find <- function(id) {
    data.frame(parameter = c("level", "level", "flow"), period = "15min",
               measure_notation = c("st-level", "st-level-qualified", "st-flow"))
  }
  asked <- character(0)
  fetch <- function(measure, from, to) {
    asked <<- c(asked, measure)
    data.frame(dateTime = as.POSIXct("2020-01-01", tz = "UTC") + 900 * (0:2),
               value = c(0.5, 9, 0.6), quality = c("Good", "Missing", "Good"))
  }
  chunks <- function(from, to) data.frame(chunk_from = c(from, from), chunk_to = c(to, to))
  .rain_download_stage("4032", path, "2020-01-01", "2020-03-01", find, chunks, fetch)
  # The qualified measure first, asked once per window: twice.
  expect_identical(asked, c("st-level-qualified", "st-level-qualified"))
  written <- data.table::fread(path)
  expect_identical(nrow(written), 6L)
  expect_equal(written$value[1:3], c(0.5, NA, 0.6))
  expect_error(.rain_download_stage("1", path, "2020-01-01", "2020-03-01",
                                    function(id) find(id)[3, ], chunks, fetch),
               "No 15-minute level")
})

# Guards: a file read, a data frame read, one already read taken as it is
test_that("the gaugings and ratings read or taken", {
  read <- function(x) if (is.character(x)) paste("read", basename(x)) else "read frame"
  expect_identical(.rain_read_or_take("g.csv", read, "stage_m", "data"), "read g.csv")
  expect_identical(.rain_read_or_take(data.frame(a = 1), read, "stage_m", "data"),
                   "read frame")
  done <- data.frame(stage_m = 1)
  expect_identical(.rain_read_or_take(done, read, "stage_m", "data"), done)
  g <- data.frame(station_id = c("a", "a", "b"), stage_m = c(1, NA, 2),
                  discharge_cms = c(3, 4, 5))
  # Station a's gaugings with both a stage and a flow: the first only.
  expect_identical(nrow(.rain_gaugings(g, "a")), 1L)
  expect_error(.rain_gaugings(g, "c"), "No gaugings")
  limbs <- data.frame(rating_key = c("r1", "r1", "r2"),
                      start_date = as.Date(c("2001-01-01", "2010-01-01", "2005-01-01")))
  # r1's latest limb starts in 2010, after r2's: r1 is in force, if it could be built.
  expect_identical(.rain_in_force(limbs, list(r1 = 1, r2 = 2)), "r1")
  expect_identical(.rain_in_force(limbs, list(r2 = 2)), "r2")
})

# Guards: the candidate's band at the record's stages, the bootstrap's or a failure noted
test_that("the candidate rating's band", {
  gaugings <- data.frame(stage_m = c(0.2, 0.8))
  stage <- c(0.5, 0.5, 0.6, NA)
  rr <- list(rating_bootstrap = function(candidate) data.frame(draw = 1),
             apply_rating_interval = function(stage, boot) {
               data.frame(discharge_lower = stage$stage, discharge_median = 2 * stage$stage,
                          discharge_upper = 3 * stage$stage)
             })
  # The record's stages, 0.5 twice and 0.6 once; the bootstrap's interval at each.
  b <- .rain_candidate_band("candidate", stage, gaugings, has_e2 = FALSE, candidate_boot = 50,
                            rr = rr)
  expect_equal(b$hs, c(0.5, 0.6))
  expect_equal(b$n_at, c(2, 1))
  expect_equal(b$gauged, c(0.2, 0.8))
  expect_equal(b$lims$median, c(1, 1.2))
  expect_identical(b$band_source, "sampling (bootstrap)")
  expect_match(b$notes, "no rating_uncertainty")
  # Without a stage record, the gauged range by the centimetre: 0.20 to 0.80, 61 stages.
  expect_identical(length(.rain_candidate_band("c", NULL, gaugings, FALSE, 50, rr = rr)$hs), 61L)
  # rating_uncertainty() failing: no band, and why.
  rr$rating_uncertainty <- function(...) stop("too few gaugings")
  f <- .rain_candidate_band("c", stage, gaugings, has_e2 = TRUE, candidate_boot = 50, rr = rr)
  expect_null(f$lims)
  expect_identical(f$notes, "The candidate's band could not be made: too few gaugings")
})
