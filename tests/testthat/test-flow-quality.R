# flow_quality(): where the flags fall. Flows 1 to 1000 m3/s, one a step, so the bands are known:
# Q50, Q10 and Q1 are the 50th, 90th and 99th percentiles (500.5, 900.1, 990.01), so the bands
# hold 500, 400, 90 and 10 steps.

hours <- function(n, from = "2020-10-01") {
  seq(as.POSIXct(from, tz = "UTC"), by = "hour", length.out = n)
}

test_that("flags at the peaks are found, by hand counts", {
  flow <- 1:1000
  quality <- rep("Good", 1000)
  quality[991:1000] <- "Estimated"      # every peak
  quality[1:5] <- "Suspect"             # five low flows
  fq <- flow_quality(hours(1000), flow, quality)
  expect_identical(fq$by_band$steps, c(500L, 400L, 90L, 10L))
  expect_identical(fq$by_band$flagged, c(5L, 0L, 0L, 10L))
  expect_equal(fq$by_band$share, c(5 / 500, 0, 0, 1))
  expect_identical(fq$by_band$Estimated, c(0L, 0L, 0L, 10L))
  expect_identical(fq$by_band$Suspect, c(5L, 0L, 0L, 0L))
  # 15 of 1000 flagged: 1.5%; the peaks 100%, at least 10% and twice the record's.
  expect_equal(fq$share, 0.015)
  expect_identical(fq$verdict, "flags gather at the peaks")
  expect_match(fq$why, "100% of the peaks")
})

test_that("flags in one water year are found; gaps are not counted", {
  # 2000 hours from 20 August 2021, 08:00: 1000 hours in water year 2021, 1000 in 2022.
  t <- seq(as.POSIXct("2021-08-20 08:00", tz = "UTC"), by = "hour", length.out = 2000)
  flow <- as.numeric(rep(c(1:500, 500:1), 2))
  quality <- rep("Good", 2000)
  turn <- which(t >= as.POSIXct("2021-10-01", tz = "UTC"))[1]
  expect_identical(turn, 1001L)
  # 300 of the second year's flows suspect, spread across its flows; 20 of its steps gaps.
  quality[seq(turn, by = 3, length.out = 300)] <- "Suspect"
  quality[1991:2000] <- "Missing"
  flow[1981:1990] <- NA
  fq <- flow_quality(t, flow, quality)
  expect_identical(fq$by_year$water_year, c(2021L, 2022L))
  expect_identical(fq$by_year$steps, c(1000L, 980L))
  expect_identical(fq$by_year$flagged, c(0L, 300L))
  # 2022: 300 / 980 = 30.6%, at least 20% and at least twice the record's 300 / 1980 = 15.2%.
  expect_equal(fq$share, 300 / 1980)
  expect_identical(fq$verdict, "flags gather in some years")
  expect_match(fq$why, "31% of water year 2022")
})

test_that("few flags, flags spread, and no codes", {
  flow <- 1:1000
  q <- rep("Good", 1000)
  q[c(100, 600)] <- "Suspect"           # 0.2%: few
  expect_identical(flow_quality(hours(1000), flow, q)$verdict, "flags are few")
  q2 <- rep(c("Good", "Unchecked"), 500) # half, spread evenly
  expect_identical(flow_quality(hours(1000), flow, q2)$verdict, "flags spread through the record")
  expect_identical(flow_quality(hours(1000), flow, NULL)$verdict, "no quality codes")
  expect_identical(flow_quality(hours(1000), flow, rep("Missing", 1000))$verdict,
                   "no quality codes")
})
