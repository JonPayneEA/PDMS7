# ============================================================ #
# Tool:         rain_averages
# Description:  The rain comparison's catchment averages, as functions: the weighted average
#               renormalised over the gauges reporting, the cell grid over the catchment and
#               the Thiessen weights from its geometry, the weight sets asked for, and the
#               long-term average at each cell. Moved from inst/scripts/compare_rain.R
#               unchanged in what they compute (compare-rain-refactor-plan.md)
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-11-30
# Tier:         1
# Inputs:       The gauges' rain, mm per step, one column a gauge; their positions and the
#               boundary, metres on British National Grid
# Outputs:      Series, weights and grids for compare_rain.R
# Dependencies: stats
# ============================================================ #

# A weighted average of the gauges `G` (one column a gauge), renormalised at each step over
# the gauges reporting, as a weighting method does when a gauge is missing: the weights of the
# missing gauges are shared among the rest. A step with no weighted gauge reporting is missing.
.rain_weighted_average <- function(G, w) {
  gauge_names <- colnames(G)
  full <- stats::setNames(rep(0, length(gauge_names)), gauge_names)
  full[names(w)] <- w
  reporting <- !is.na(G)
  share <- as.numeric(reporting %*% full)
  total <- as.numeric(ifelse(reporting, G, 0) %*% full)
  out <- total / share
  out[share <= 0] <- NA
  out
}

# The grid over the catchment, `spacing` metres, a cell beyond the boundary's extent each way:
# the cells' centres, the mask of those inside the boundary, and the Thiessen weights from the
# geometry, each gauge's share of the inside cells nearest to it.
.rain_cell_grid <- function(boundary, gauges, gauge_names, spacing) {
  cells_x <- seq(min(boundary$x) - spacing, max(boundary$x) + spacing, by = spacing)
  cells_y <- seq(min(boundary$y) - spacing, max(boundary$y) + spacing, by = spacing)
  mask <- catchment_mask(cells_x, cells_y, boundary)
  inside_cells <- which(mask, arr.ind = TRUE)
  cx <- cells_x[inside_cells[, 1]]
  cy <- cells_y[inside_cells[, 2]]
  nearest <- apply(outer(cx, gauges$x, `-`)^2 + outer(cy, gauges$y, `-`)^2, 1, which.min)
  weights <- stats::setNames(tabulate(nearest, length(gauge_names)) / length(nearest),
                             gauge_names)
  list(cells_x = cells_x, cells_y = cells_y, cell_grid = list(x = cells_x, y = cells_y),
       mask = mask, inside_cells = inside_cells, nearest = nearest, weights = weights)
}

# The weighted averages' weight sets: thiessen (the weights given, or those from the geometry
# when none are), equal (the gauges with a Thiessen weight, equally) and equal_all (every
# gauge equally, only when some gauge has no weight), each only if asked for. Returns
# `thiessen_weights`, `thiessen_source`, `weights` and `skipped`, the reason for each average
# asked for and not built.
.rain_weight_sets <- function(thiessen_weights, gauge_names, geometry_weights, rain_methods) {
  skipped <- character(0)
  skip <- function(name, reason) if (name %in% rain_methods) skipped[[name]] <<- reason
  thiessen_source <- "given"
  if (!length(thiessen_weights) && !is.null(geometry_weights)) {
    thiessen_weights <- geometry_weights[geometry_weights > 0]
    thiessen_source <- "from the geometry"
  }
  inside <- names(thiessen_weights)[thiessen_weights > 0]
  weights <- list()
  if (length(inside)) {
    weights$thiessen <- thiessen_weights
    weights$equal <- stats::setNames(rep(1 / length(inside), length(inside)), inside)
  }
  if (length(setdiff(gauge_names, inside))) {
    weights$equal_all <- stats::setNames(rep(1 / length(gauge_names), length(gauge_names)),
                                         gauge_names)
  } else {
    skip("equal_all", "every gauge has a Thiessen weight, so it would be the same as equal")
  }
  if (!length(inside)) {
    skip("thiessen", "no Thiessen weights were given and there is no boundary to make them")
    skip("equal", "no Thiessen weights were given and there is no boundary to make them")
  }
  list(thiessen_weights = thiessen_weights, thiessen_source = thiessen_source,
       weights = weights[intersect(names(weights), rain_methods)], skipped = skipped)
}

# A surface's catchment rain on the wet steps put back on every step: `dry_or_missing` (0 where
# some gauge reports, missing where none does) with `values` at `wet_steps`.
.rain_on_wet_steps <- function(values, dry_or_missing, wet_steps) {
  out <- dry_or_missing
  out[wet_steps] <- values
  out
}

# The long-term average at every cell of the grid, with the catchment's mean over the cells
# inside. Stops if the grid has no value for part of the catchment.
.rain_lta_cells <- function(lta, cells_x, cells_y, mask) {
  cells <- matrix(lta_at(lta, rep(cells_x, length(cells_y)), rep(cells_y, each = length(cells_x))),
                  length(cells_x))
  if (anyNA(cells[mask])) {
    stop("The long-term average grid has no value for part of the catchment.", call. = FALSE)
  }
  list(cells = cells, catchment = mean(cells[mask]))
}
