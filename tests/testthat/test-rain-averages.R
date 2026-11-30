# ============================================================ #
# Tool:         test_rain_averages
# Description:  The rain comparison's catchment averages: the weighted average, the cell grid
#               and its Thiessen weights, the weight sets and the long-term average's cells,
#               on hand-built gauges whose answers are worked by hand
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-11-30
# Tier:         1
# Inputs:       Hand-built gauges and a square catchment
# Outputs:      testthat expectations
# Dependencies: testthat
# ============================================================ #

# Guards: the weights shared among the gauges reporting at each step
test_that("the weighted average, renormalised over the gauges reporting", {
  G <- cbind(a = c(2, 2, NA, NA), b = c(4, NA, 4, NA))
  # Weights 0.25 and 0.75: (0.5 + 3) = 3.5 with both; 2 with only a; 4 with only b; none.
  expect_equal(.rain_weighted_average(G, c(a = 0.25, b = 0.75)), c(3.5, 2, 4, NA))
})

# Guards: the cells inside the boundary and each gauge's share of those nearest to it
test_that("the cell grid and the Thiessen weights from the geometry", {
  square <- data.frame(x = c(0, 4000, 4000, 0), y = c(0, 0, 4000, 4000))
  # The cells inside have centres at 0, 1000, 2000 and 3000 each way. Gauges at x = 500 and
  # 2500: the columns at 0 and 1000 lie 500 m from the first, those at 2000 and 3000 500 m
  # from the second, so each takes half.
  gauges <- data.frame(x = c(500, 2500), y = c(1500, 1500))
  g <- .rain_cell_grid(square, gauges, c("west", "east"), spacing = 1000)
  expect_equal(g$cells_x, seq(-1000, 5000, by = 1000))
  expect_equal(unname(g$weights), c(0.5, 0.5))
  expect_identical(names(g$weights), c("west", "east"))
  expect_identical(sum(g$mask), length(g$nearest))
})

# Guards: thiessen, equal and equal_all, built when they should be, skipped with their reasons
test_that("the weight sets", {
  all_three <- c("thiessen", "equal", "equal_all")
  # Weights for two of three gauges: equal shares them, equal_all takes all three.
  w <- .rain_weight_sets(c(a = 0.4, b = 0.6), c("a", "b", "c"), NULL, all_three)
  expect_identical(w$thiessen_source, "given")
  expect_equal(w$weights$equal, c(a = 0.5, b = 0.5))
  expect_equal(unname(w$weights$equal_all), rep(1 / 3, 3))
  expect_length(w$skipped, 0)
  # Every gauge weighted: equal_all would be equal, so it is skipped with its reason.
  w <- .rain_weight_sets(c(a = 0.4, b = 0.6), c("a", "b"), NULL, all_three)
  expect_identical(names(w$skipped), "equal_all")
  # None given: the geometry's stand in, a gauge with no share of the cells left out.
  w <- .rain_weight_sets(NULL, c("a", "b"), c(a = 1, b = 0), all_three)
  expect_identical(w$thiessen_source, "from the geometry")
  expect_equal(w$weights$thiessen, c(a = 1))
  # Neither: thiessen and equal skipped; only those asked for are kept.
  w <- .rain_weight_sets(NULL, c("a", "b"), NULL, c("thiessen", "equal_all"))
  expect_identical(names(w$weights), "equal_all")
  expect_identical(names(w$skipped), "thiessen")
})

# Guards: a surface on the wet steps put back on every step
test_that("the wet steps' values put back", {
  expect_equal(.rain_on_wet_steps(c(3, 5), c(0, NA, 0, 0), c(1, 4)), c(3, NA, 0, 5))
})

# Guards: the long-term average at each cell and the catchment's mean over those inside
test_that("the long-term average's cells", {
  # A grid rising 100 mm a year each column east: the mask's cells, 1000 and 1100, average 1050.
  local_mocked_bindings(lta_at = function(grid, x, y) 1000 + 100 * x)
  mask <- matrix(c(TRUE, FALSE, TRUE, FALSE), 2)
  l <- .rain_lta_cells(NULL, c(0, 1), c(0, 1), mask)
  expect_equal(l$cells, matrix(c(1000, 1100, 1000, 1100), 2))
  expect_equal(l$catchment, 1000)
  mask[2, 1] <- TRUE
  expect_equal(.rain_lta_cells(NULL, c(0, 1), c(0, 1), mask)$catchment, mean(c(1000, 1100,
                                                                                 1000)))
  local_mocked_bindings(lta_at = function(grid, x, y) ifelse(x > 0, NA, 1000))
  expect_error(.rain_lta_cells(NULL, c(0, 1), c(0, 1), mask), "no value for part")
})
