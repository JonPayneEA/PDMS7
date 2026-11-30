# The rainfall factor's range from the balance diagnosis (fc-bounds-design.md). Fu's curve:
# Q(P) = P - P F(E / P, w), F(x, w) = 1 + x - (1 + x^w)^(1 / w).

fu_q <- function(P, E, w) P - P * (1 + E / P - (1 + (E / P)^w)^(1 / w))

test_that("Fu's roots give back the flow, and the hand-worked case gives fc = 1", {
  # P = 1000, E = 500, w = 2: F = 1.5 - sqrt(1.25) = 0.381966, so Q = 618.034 mm.
  expect_equal(fu_q(1000, 500, 2), 1000 - 1000 * (1.5 - sqrt(1.25)))
  expect_equal(pdmS7:::.fc_root(fu_q(1000, 500, 2), 1000, 500, 2), 1, tolerance = 1e-8)
  # For an observed flow of 400 mm, each root returns it exactly.
  for (w in c(1.5, 3.5)) {
    fc <- pdmS7:::.fc_root(400, 1000, 500, w)
    expect_equal(fu_q(fc * 1000, 500, w), 400, tolerance = 1e-8)
  }
  # The wetter end (w = 1.5) needs less rain for the same flow than the drier (w = 3.5).
  expect_lt(pdmS7:::.fc_root(400, 1000, 500, 1.5), pdmS7:::.fc_root(400, 1000, 500, 3.5))
  expect_true(is.na(pdmS7:::.fc_root(NA, 1000, 500, 2)))
})

# A diagnosis built by hand: the gap's kind, the four bounds and the rain's verdict.
diag <- function(kind, water, rain_r, verdict) {
  structure(list(
    gap = data.frame(kind = kind, fc_water_low = water[1], fc_water_high = water[2],
                     fc_rain_low = rain_r[1], fc_rain_high = rain_r[2]),
    suspects = data.frame(suspect = c("rain", "rating"), verdict = c(verdict, "unlikely"))),
    class = "pdm_balance_diagnosis")
}

test_that("each row of the decision table", {
  # Closes: fixed, nothing to review.
  r <- fc_range(diag("closes", c(0.95, 1.1), c(0.9, 1.1), "unlikely"))
  expect_null(r$range)
  expect_identical(r$decision, "fixed")
  expect_false(r$review)
  # Not assessed: fixed.
  expect_null(fc_range(diag("not assessed", c(NA, NA), c(0.9, 1.1), "not assessed"))$range)
  # A deficit the rain could explain: the overlap of 0.80 to 0.92 and 0.85 to 1.05 is 0.85 to
  # 0.92, widened to include 1: 0.85 to 1.
  r <- fc_range(diag("deficit", c(0.80, 0.92), c(0.85, 1.05), "likely"))
  expect_equal(r$range, c(0.85, 1))
  expect_identical(r$decision, "searched")
  expect_false(r$review)
  # A deficit the rain is unlikely to explain: fixed, and for review.
  r <- fc_range(diag("deficit", c(0.80, 0.92), c(0.85, 1.05), "unlikely"))
  expect_null(r$range)
  expect_true(r$review)
  expect_match(r$reason, "would hide the fault")
})

test_that("ranges that do not overlap search the rain's alone, marked for review", {
  # The balance asks 0.60 to 0.75; the rain can be no lower than 0.9.
  r <- fc_range(diag("deficit", c(0.60, 0.75), c(0.90, 1.05), "possible"))
  expect_equal(r$range, c(0.90, 1.05))
  expect_identical(r$decision, "searched, rain evidence only")
  expect_true(r$review)
  expect_match(r$reason, "cannot close it")
})

test_that("each reason gives the gap its own article: an excess, a deficit", {
  # The reasons once read "a excess". Each of the three reasons that name the gap is checked.
  for (verdict in c("likely", "unlikely")) {
    r <- fc_range(diag("excess", c(1.05, 1.20), c(1.00, 1.10), verdict))
    expect_match(r$reason, "^the balance shows an excess and|^the balance shows an excess but")
  }
  r <- fc_range(diag("excess", c(1.30, 1.40), c(1.00, 1.10), "possible"))
  expect_match(r$reason, "^the balance shows an excess and the rain is possible")
  r <- fc_range(diag("deficit", c(0.80, 0.92), c(0.85, 1.05), "likely"))
  expect_match(r$reason, "^the balance shows a deficit and")
})
