# ============================================================ #
# Tool:         rain_radar
# Description:  The rain comparison's H19 radar, as functions: the daily files of the record,
#               each radar step read over the catchment and the gauges, the conditional merge
#               and kriging with the radar as the drift from the cells kept, the radar onto the
#               record's steps, the daily mean-field bias and the gauge-radar day pairs. Moved
#               from inst/scripts/compare_rain.R unchanged in what they compute
#               (compare-rain-refactor-plan.md); the files kept between runs stay in the script
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-11-30
# Tier:         1
# Inputs:       H19 daily files through h19_radar(); the gauges' rain, mm per step
# Outputs:      Radar series on the record's steps, merges and factors for compare_rain.R
# Dependencies: data.table
# ============================================================ #

# Radar at 15-minute steps onto the record's steps (`grid_time`, `step_hours` long): summed
# within each step, a step counting only when all its quarter hours are present.
.rain_onto_grid <- function(v, time, grid_time, step_hours) {
  per_step <- 4 * step_hours
  bucket <- floor(as.numeric(time) / (step_hours * 3600))
  total <- tapply(v, bucket, function(x) if (sum(!is.na(x)) == per_step) sum(x) else NA)
  out <- rep(NA_real_, length(grid_time))
  k <- match(floor(as.numeric(grid_time) / (step_hours * 3600)), as.numeric(names(total)))
  out[!is.na(k)] <- total[k[!is.na(k)]]
  out
}

# The radar's daily files of the record: in the year folders of the record (and their month
# folders) if there are any, otherwise anywhere in `folder`; matching `pattern`; and of the
# record's days, by the date at the start of each name, with a day either side. A file whose
# name holds no date is kept.
.rain_radar_files <- function(folder, pattern, grid_time) {
  span <- as.Date(range(grid_time))
  year_dirs <- file.path(folder, seq(as.integer(format(span[1] - 1, "%Y")),
                                     as.integer(format(span[2] + 1, "%Y"))))
  year_dirs <- year_dirs[dir.exists(year_dirs)]
  files <- list.files(if (length(year_dirs)) year_dirs else folder, pattern = pattern,
                      recursive = TRUE, full.names = TRUE)
  if (!length(files)) stop("No files matching ", pattern, " in ", folder, ".", call. = FALSE)
  file_day <- as.Date(substr(basename(files), 1, 8), "%Y%m%d")
  files <- files[is.na(file_day) | (file_day >= span[1] - 1 & file_day <= span[2] + 1)]
  if (!length(files)) stop("No H19 files fall within the record.", call. = FALSE)
  files
}

# Every radar step of `h` (from h19_radar()): the catchment average (missing when more than a
# tenth of the catchment's cells are) and the radar over each gauge, the mean of the 3 x 3
# cells around it. With both the boundary and the gauges, the catchment's cells and each
# gauge's own cell are kept too, which is all the merges need. Returns `values` (one row a
# step) and `cells` (grid, in_catchment, gauge_cell, time and values, or NULL).
.rain_radar_read <- function(h, boundary, gauges, gauge_names) {
  have_boundary <- !is.null(boundary)
  have_positions <- !is.null(gauges)
  in_catchment <- if (have_boundary) catchment_mask(h$grid$x, h$grid$y, boundary)
  near <- if (have_positions) {
    lapply(seq_len(nrow(gauges)), function(k) {
      i <- which.min(abs(h$grid$x - gauges$x[k]))
      j <- which.min(abs(h$grid$y - gauges$y[k]))
      list(i = max(1, i - 1):min(length(h$grid$x), i + 1),
           j = max(1, j - 1):min(length(h$grid$y), j + 1))
    })
  }
  gauge_cell <- if (have_positions) {
    cbind(vapply(gauges$x, function(x) which.min(abs(h$grid$x - x)), integer(1)),
          vapply(gauges$y, function(y) which.min(abs(h$grid$y - y)), integer(1)))
  }
  keep_cells <- have_boundary && have_positions
  n_inside <- if (keep_cells) sum(in_catchment) else 0
  cell_values <- if (keep_cells) matrix(NA_real_, length(h$time), n_inside + nrow(gauge_cell))
  values <- t(vapply(seq_along(h$time), function(s) {
    r <- h$radar(s)
    r[r < 0] <- NA
    if (keep_cells) cell_values[s, ] <<- c(r[in_catchment], r[gauge_cell])
    catchment <- if (have_boundary) {
      inside <- r[in_catchment]
      if (mean(is.na(inside)) > 0.1) NA_real_ else mean(inside, na.rm = TRUE)
    } else {
      NA_real_
    }
    at_gauges <- if (have_positions) {
      vapply(near, function(n) mean(r[n$i, n$j], na.rm = TRUE), numeric(1))
    } else {
      rep(NA_real_, length(gauge_names))
    }
    c(catchment, at_gauges)
  }, numeric(1 + length(gauge_names))))
  list(values = values,
       cells = if (keep_cells) {
         list(grid = h$grid, in_catchment = in_catchment, gauge_cell = gauge_cell,
              time = h$time, values = cell_values)
       })
}

# The key a merge is kept with between runs: the gauges, their places, their rain's totals and
# gaps, the merge's own parameters, the record's span and the radar files read.
.rain_merge_key <- function(gauge_names, gauges, G, parameters, grid_time, files) {
  paste(c(gauge_names, format(gauges$x, nsmall = 1), format(gauges$y, nsmall = 1),
          format(colSums(G, na.rm = TRUE), digits = 12), colSums(is.na(G)), parameters,
          format(range(grid_time)), files),
        collapse = "|")
}

# The conditional merge at each radar step, from the cells kept: the multiquadric surface
# through the gauges plus the radar's own pattern between them. Missing without the gauges,
# or with the radar missing over the catchment or at a gauge; 0 when gauges and radar are all
# dry. `kept` from .rain_radar_read(); `G` the gauges' rain on `grid_time`.
.rain_conditional_merge <- function(kept, G, grid_time, located, c) {
  n_inside <- sum(kept$in_catchment)
  gauge_row <- match(as.numeric(kept$time), as.numeric(grid_time))
  merge_step <- function(s) {
    g <- if (is.na(gauge_row[s])) rep(NA_real_, ncol(G)) else G[gauge_row[s], ]
    inside <- kept$values[s, seq_len(n_inside)]
    at_gauge <- kept$values[s, n_inside + seq_len(nrow(kept$gauge_cell))]
    if (all(is.na(g)) || anyNA(inside) || anyNA(at_gauge)) return(NA_real_)
    if (all(g <= 0, na.rm = TRUE) && all(inside <= 0) && all(at_gauge <= 0)) return(0)
    r <- matrix(NA_real_, length(kept$grid$x), length(kept$grid$y))
    r[kept$in_catchment] <- inside
    r[kept$gauge_cell] <- at_gauge
    merge_rainfall(located, matrix(g, nrow = 1), kept$grid, kept$in_catchment,
                   radar = function(t) r, method = "conditional", c = c)$rain
  }
  data.table::data.table(time = kept$time,
                         h19_multiquadric = vapply(seq_along(kept$time), merge_step, 0))
}

# Kriging with each step's radar as the drift, from the cells kept, in one pass. A step needs
# the radar in every cell kept; with that, a step with every gauge dry is 0. Returns the
# catchment rain and its standard error at each radar step.
.rain_ked_merge <- function(kept, G, grid_time, located, variogram) {
  n_inside <- sum(kept$in_catchment)
  n_cell <- nrow(kept$gauge_cell)
  gauge_row <- match(as.numeric(kept$time), as.numeric(grid_time))
  g_at <- G[gauge_row, , drop = FALSE]
  radar_whole <- !apply(is.na(kept$values), 1, any)
  wet <- which(radar_whole & rowSums(g_at > 0, na.rm = TRUE) > 0)
  ked_rain <- ifelse(radar_whole & rowSums(!is.na(g_at)) > 0, 0, NA_real_)
  ked_se <- ked_rain
  if (length(wet)) {
    radar_drift <- function(t) {
      r <- matrix(NA_real_, length(kept$grid$x), length(kept$grid$y))
      r[kept$in_catchment] <- kept$values[wet[t], seq_len(n_inside)]
      r[kept$gauge_cell] <- kept$values[wet[t], n_inside + seq_len(n_cell)]
      r
    }
    fit <- merge_rainfall(located, g_at[wet, , drop = FALSE], kept$grid, kept$in_catchment,
                          method = "ked", variogram = variogram, drift = radar_drift)
    ked_rain[wet] <- fit$rain
    ked_se[wet] <- fit$se
  }
  data.table::data.table(time = kept$time, h19_ked = ked_rain, h19_ked_se = ked_se)
}

# The radar with a daily mean-field bias correction: each day, the radar over the catchment
# scaled by the gauges' total over the radar's total at the gauges, over the steps where both
# have a value. A day with under 1 mm of radar at the gauges keeps the radar as it is; the
# factor is held within 0.2 to 5. Returns `table` (day, the two totals and the factor) and
# `series`, the corrected radar.
.rain_bias_corrected <- function(h19_series, G, radar_at_gauges, time) {
  bias_day <- as.Date(time)
  both <- !is.na(G) & !is.na(radar_at_gauges)
  gauge_day <- tapply(rowSums(ifelse(both, G, 0)), bias_day, sum)
  radar_day <- tapply(rowSums(ifelse(both, radar_at_gauges, 0)), bias_day, sum)
  factor_day <- ifelse(radar_day >= 1, pmin(pmax(gauge_day / radar_day, 0.2), 5), 1)
  list(table = data.frame(day = names(factor_day),
                          gauges_mm = round(as.numeric(gauge_day), 2),
                          radar_mm = round(as.numeric(radar_day), 2),
                          factor = round(as.numeric(factor_day), 3)),
       series = h19_series * as.numeric(factor_day[as.character(bias_day)]))
}

# Daily totals of gauge and radar, complete days with at least 1 mm in both, for the monthly
# factors: at each gauge where the radar over it was read, otherwise the catchment radar
# against the first gauge average built (multiquadric, thiessen, idw, kriging or equal).
# Returns `pairs` (date, month, gauge_mm, radar_mm, or NULL) and `gauge_average`.
.rain_factor_pairs <- function(G, radar_at_gauges, gauge_names, built, h19_series, time,
                               step_hours) {
  steps_a_day <- 24 / step_hours
  day_of <- as.Date(time)
  daily_total <- function(v) {
    total <- tapply(v, day_of, function(x) if (sum(!is.na(x)) == steps_a_day) sum(x) else NA)
    stats::setNames(as.numeric(total), names(total))
  }
  day_pairs <- function(gauge_rain, radar_rain) {
    g <- daily_total(gauge_rain)
    r <- daily_total(radar_rain)
    ok <- is.finite(g) & is.finite(r) & g >= 1 & r >= 1
    data.frame(date = as.Date(names(g)[ok]), month = as.integer(format(as.Date(names(g)[ok]),
                                                                       "%m")),
               gauge_mm = g[ok], radar_mm = r[ok])
  }
  gauge_average <- intersect(c("multiquadric", "thiessen", "idw", "kriging", "equal"),
                             names(built))[1]
  pairs <- if (!is.null(radar_at_gauges)) {
    do.call(rbind, lapply(gauge_names, function(n) day_pairs(G[, n], radar_at_gauges[, n])))
  } else if (!is.na(gauge_average)) {
    day_pairs(built[[gauge_average]], h19_series)
  }
  list(pairs = pairs, gauge_average = gauge_average)
}
