# ============================================================ #
# Tool:         test_rain_radar
# Description:  The rain comparison's radar steps: onto the record's steps, the files of the
#               record, each step read, the merges' dry and missing steps, the daily bias and
#               the day pairs, on hand-built radar whose answers are worked by hand
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-11-30
# Tier:         1
# Inputs:       Hand-built radar fields and files in a temporary folder
# Outputs:      testthat expectations
# Dependencies: testthat
# ============================================================ #

# Guards: quarter hours summed into hours, an hour with one missing left missing
test_that("the radar onto the record's steps", {
  t15 <- as.POSIXct("2020-01-01", tz = "UTC") + 900 * (0:7)
  hours <- as.POSIXct("2020-01-01", tz = "UTC") + 3600 * (0:2)
  v <- c(1, 1, 1, 1, 2, NA, 2, 2)
  # The first hour sums to 4; the second has a gap; the third has no radar at all.
  expect_equal(.rain_onto_grid(v, t15, hours, step_hours = 1), c(4, NA, NA))
})

# Guards: the record's year folders, its days with one either side, undated names kept
test_that("the radar files of the record", {
  folder <- tempfile("h19-")
  on.exit(unlink(folder, recursive = TRUE), add = TRUE)
  dir.create(file.path(folder, "2020"), recursive = TRUE)
  dir.create(file.path(folder, "notes"))
  for (f in c("20191231000000.nc", "20200102000000.nc", "20200110000000.nc", "extra.nc")) {
    file.create(file.path(folder, "2020", f))
  }
  file.create(file.path(folder, "notes", "20200101000000.nc"))
  grid_time <- as.POSIXct(c("2020-01-01", "2020-01-02 23:00"), tz = "UTC")
  # The 2020 folder only (the notes folder is not a year's); the 10th is beyond a day after
  # the record; the 31st of December is a day before it; the undated name is kept.
  f <- basename(.rain_radar_files(folder, "\\.nc$", grid_time))
  expect_identical(sort(f), c("20191231000000.nc", "20200102000000.nc", "extra.nc"))
  expect_error(.rain_radar_files(folder, "\\.grib$", grid_time), "No files matching")
})

# A radar of 4 x 4 cells, 1 km, over two steps: a field rising west to east, then all missing.
fake_h19 <- function() {
  # Rows run west to east (x), columns south to north (y): each row holds its own number.
  field <- matrix(rep(1:4, times = 4), 4, 4)
  list(grid = list(x = c(500, 1500, 2500, 3500), y = c(500, 1500, 2500, 3500)),
       time = as.POSIXct("2020-01-01", tz = "UTC") + 900 * (0:1),
       radar = function(s) if (s == 1) field else matrix(NA_real_, 4, 4))
}

# Guards: the catchment's mean, the 3 x 3 around each gauge, and the cells kept
test_that("each radar step read", {
  square <- data.frame(x = c(0, 2000, 2000, 0), y = c(0, 0, 4000, 4000))
  gauges <- data.frame(x = 500, y = 1500)
  r <- .rain_radar_read(fake_h19(), square, gauges, "g1")
  # The catchment covers the west two columns, 1 and 2: mean 1.5. The gauge sits in the first
  # column, so its 3 x 3 takes columns 1 and 2 and rows 1 to 3: mean 1.5 too. The second
  # step is all missing.
  expect_equal(r$values[1, ], c(1.5, 1.5))
  expect_true(all(is.na(r$values[2, ])))
  expect_identical(r$cells$gauge_cell, cbind(1L, 2L))
  expect_identical(ncol(r$cells$values), sum(r$cells$in_catchment) + 1L)
  # Without the gauges' positions, no cells are kept.
  expect_null(.rain_radar_read(fake_h19(), square, NULL, "g1")$cells)
})

# Guards: the merges' missing and dry steps, which need no surface fitted
test_that("the merges' missing and dry steps", {
  time <- as.POSIXct("2020-01-01", tz = "UTC") + 900 * (0:1)
  kept <- list(grid = list(x = 1:2, y = 1:2), in_catchment = matrix(c(TRUE, FALSE, TRUE, FALSE), 2),
               gauge_cell = cbind(2L, 2L), time = time,
               values = rbind(c(0, 0, 0), c(NA, 0, 0)))
  G <- matrix(c(0, 0), ncol = 1, dimnames = list(NULL, "g1"))
  located <- data.frame(id = "g1", x = 1, y = 1)
  # Step 1: gauge and radar all dry, so 0. Step 2: radar missing over the catchment, so NA.
  m <- .rain_conditional_merge(kept, G, time, located, c = 1000)
  expect_equal(m$h19_multiquadric, c(0, NA))
  k <- .rain_ked_merge(kept, G, time, located, variogram = NULL)
  expect_equal(k$h19_ked, c(0, NA))
  expect_identical(.rain_merge_key("g1", data.frame(x = 1, y = 2), G, "p", time, "f.nc"),
                   paste(c("g1", "1.0", "2.0", "0", "0", "p",
                           format(range(time)), "f.nc"), collapse = "|"))
})

# Guards: the daily factor, held within 0.2 to 5, and left at 1 under 1 mm of radar
test_that("the radar's daily bias correction", {
  time <- as.POSIXct("2020-01-01", tz = "UTC") + 3600 * c(0, 1, 24, 25, 48)
  G <- matrix(c(3, 3, 1, 1, 9), ncol = 1)
  radar <- matrix(c(1, 2, 10, 10, 0.5), ncol = 1)
  b <- .rain_bias_corrected(c(2, 2, 20, 20, 1), G, radar, time)
  # Day 1: gauges 6 against radar 3, a factor of 2. Day 2: 2 against 20, 0.1, held at 0.2.
  # Day 3: radar 0.5, under 1 mm: left at 1.
  expect_equal(b$table$factor, c(2, 0.2, 1))
  expect_equal(b$series, c(4, 4, 4, 4, 1))
})

# Guards: complete days with 1 mm in both, at the gauges or against an average
test_that("the gauge and radar day pairs", {
  time <- as.POSIXct("2020-01-01", tz = "UTC") + 3600 * (0:47)
  G <- matrix(c(rep(0.5, 24), rep(0.01, 24)), ncol = 1, dimnames = list(NULL, "g1"))
  radar <- matrix(rep(0.25, 48), ncol = 1, dimnames = list(NULL, "g1"))
  # Day 1: the gauge 12 mm, the radar 6. Day 2: the gauge 0.24 mm, under 1: left out.
  p <- .rain_factor_pairs(G, radar, "g1", list(), NULL, time, step_hours = 1)
  expect_equal(c(p$pairs$gauge_mm, p$pairs$radar_mm), c(12, 6))
  expect_identical(p$pairs$month, 1L)
  # Without the radar over the gauges: the catchment radar against the first average built.
  q <- .rain_factor_pairs(G, NULL, "g1", list(idw = G[, 1], thiessen = G[, 1]),
                          rep(0.25, 48), time, 1)
  expect_identical(q$gauge_average, "thiessen")
  expect_equal(q$pairs$gauge_mm, 12)
})
