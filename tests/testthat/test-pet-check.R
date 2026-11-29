# oudin_pet() and pet_check(). The radiation from FAO-56's own worked example; Oudin's formula
# by hand.

test_that("extraterrestrial radiation matches FAO-56 example 8", {
  # FAO-56, example 8: 20 deg S on 3 September (day 246), Ra = 32.2 MJ m-2 day-1.
  expect_equal(pdmS7:::.ra_extraterrestrial(-20, 246), 32.2, tolerance = 0.002)
})

test_that("Oudin's formula, by hand", {
  # Ra / 2.45 x (T + 5) / 100: at 20 deg S on day 246 with T = 15, Ra x 0.2 / 2.45.
  ra <- pdmS7:::.ra_extraterrestrial(-20, 246)
  expect_equal(oudin_pet(as.Date("2021-09-03"), 15, -20), ra / 2.45 * 0.2)
  # At or below -5 deg C, none.
  expect_equal(oudin_pet(as.Date(c("2021-01-10", "2021-01-11")), c(-5, -8), 52), c(0, 0))
})

# Two years of daily data at 52 deg N, temperature in a smooth annual cycle.
two_years <- function() {
  days <- seq(as.Date("2020-01-01"), as.Date("2021-12-31"), by = "day")
  temp <- 10 - 6 * cos(2 * pi * (as.integer(format(days, "%j")) - 15) / 365)
  list(days = days, temp = temp, oudin = oudin_pet(days, temp, 52),
       t0 = as.POSIXct(days, tz = "UTC"))
}

test_that("a PET that is Oudin's times a factor reads in line, high or low by that factor", {
  y <- two_years()
  for (k in c(1, 1.4, 0.6)) {
    r <- pet_check(y$t0, k * y$oudin, y$t0, y$temp, latitude = 52)
    expect_equal(r$ratio, k)
    # A multiple has the same seasons: the monthly means correlate exactly.
    expect_equal(r$season_r, 1)
  }
  expect_identical(pet_check(y$t0, y$oudin, y$t0, y$temp, 52)$verdict, "in line")
  expect_identical(pet_check(y$t0, 1.4 * y$oudin, y$t0, y$temp, 52)$verdict, "PET reads high")
  expect_identical(pet_check(y$t0, 0.6 * y$oudin, y$t0, y$temp, 52)$verdict, "PET reads low")
})

test_that("a constant PET, or one six months out, has the wrong seasons", {
  y <- two_years()
  flat <- rep(mean(y$oudin), length(y$oudin))
  expect_identical(pet_check(y$t0, flat, y$t0, y$temp, 52)$verdict, "the seasons look wrong")
  shifted <- c(y$oudin[-(1:182)], y$oudin[1:182])
  r <- pet_check(y$t0, shifted, y$t0, y$temp, 52)
  expect_identical(r$verdict, "the seasons look wrong")
  expect_lt(r$season_r, 0)
})

test_that("hourly PET is summed to whole days, and too few days are not assessed", {
  y <- two_years()
  hours <- seq(as.POSIXct("2020-01-01", tz = "UTC"), by = "hour",
               length.out = 24 * length(y$days))
  # Each day's Oudin PET spread over its 24 hours: the daily sums give it back exactly.
  hourly <- rep(y$oudin / 24, each = 24)
  r <- pet_check(hours, hourly, y$t0, y$temp, 52)
  expect_equal(r$ratio, 1)
  expect_identical(r$days, length(y$days))
  short <- pet_check(y$t0[1:100], y$oudin[1:100], y$t0[1:100], y$temp[1:100], 52)
  expect_identical(short$verdict, "not assessed")
})

test_that("the latitude from British National Grid, near enough", {
  # Northing 0 is about 49.9 deg N (the grid's false origin, south-west of the Scillies);
  # 1,000 km north, about 58.9 deg N.
  expect_equal(pdmS7:::.bng_latitude(0), 49 + 100000 / 111200)
  expect_equal(pdmS7:::.bng_latitude(1e6), 49 + 1100000 / 111200)
})
