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
