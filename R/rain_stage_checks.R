# ============================================================ #
# Tool:         rain_stage_checks
# Description:  The rain comparison's second stage: every series on the stretch they share,
#               the flow's quality codes and the PET, then checks 1 to 7b. Moved from
#               inst/scripts/compare_rain.R unchanged (compare-rain-entry-design.md)
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-11-30
# Tier:         1
# Inputs:       The settings and the earlier stages' results, by name (.rain_stage_inputs)
# Outputs:      This stage's results, by name (.rain_stage_outputs)
# Dependencies: data.table, stats, graphics, grDevices
# ============================================================ #

# The second stage of compare_rain(): every series together, and the checks of each.
.rain_stage_checks <- function(ctx) {
  list2env(ctx, environment())

  # ---- Every series together ------------------------------------------------------------------

  # The averages built, then each gauge, then any other series given: each is judged alike.
  rains <- c(built,
             lapply(stats::setNames(gauge_names, gauge_names), function(n) G[, n]),
             lapply(stats::setNames(names(other_rain_files), names(other_rain_files)), as_rain))
  names_r <- names(rains)
  gauge_series <- gauge_names

  # The comparison runs over the stretch every series and the flow cover: from the latest first
  # value to the earliest last one. A series that covers less of the period (one or two years of
  # H19 beside ten of gauges, say) would otherwise leave the tests that need every series at
  # once with empty years. The catchment averages written above keep the whole period.
  span_of <- function(r) {
    k <- which(is.finite(r))
    if (length(k)) c(k[1], k[length(k)]) else c(NA_real_, NA_real_)
  }
  spans <- vapply(c(rains, list(flow = flow)), span_of, numeric(2))
  empty <- colnames(spans)[is.na(spans[1, ])]
  if (length(empty)) {
    stop("No values over the period for ", toString(empty), ".", call. = FALSE)
  }
  keep <- seq(max(spans[1, ]), min(spans[2, ]))
  if (!length(keep) || max(spans[1, ]) > min(spans[2, ])) {
    stop("The series share no stretch of the period: check their dates.", call. = FALSE)
  }
  if (length(keep) < length(grid$time)) {
    # The series that set the start and the end, named in the message and the report.
    limiting <- unique(c(colnames(spans)[spans[1, ] == max(spans[1, ])],
                         colnames(spans)[spans[2, ] == min(spans[2, ])]))
    say("Compared over %s to %s, the stretch every series covers (set by %s)",
        format(grid$time[keep[1]], "%Y-%m-%d %H:%M"),
        format(grid$time[keep[length(keep)]], "%Y-%m-%d %H:%M"),
        toString(limiting))
    grid <- grid[keep, , drop = FALSE]
    flow <- flow[keep]
    pe <- pe[keep]
    G <- G[keep, , drop = FALSE]
    rains <- lapply(rains, function(r) r[keep])
    built_se <- lapply(built_se, function(v) v[keep])
    if (!is.null(radar_at_gauges)) radar_at_gauges <- radar_at_gauges[keep, , drop = FALSE]
  } else {
    limiting <- character(0)
  }
  # Where the flow's quality codes fall, by flow band and by water year: read, never set, as
  # quality control belongs to reach.validate. Flags gathered at the peaks matter most, as the
  # peaks are what a flood model is fitted to.
  flow_codes <- attr(raw$flow, "quality")
  flow_qc <- flow_quality(grid$time, flow,
                          if (!is.null(flow_codes)) flow_codes[match(grid$time, raw$flow$time)])
  if (!is.null(flow_qc$by_band)) {
    data.table::fwrite(flow_qc$by_band, .rain_out(output_folder, "flow_quality_by_band.csv"))
    data.table::fwrite(flow_qc$by_year, .rain_out(output_folder, "flow_quality_by_year.csv"))
  }
  say("Flow quality codes: %s", flow_qc$verdict)

  # The PET against Oudin's estimate from the air temperature, if a temperature file is given: a
  # PET too high or too low reads, in the water balance, as rain too low or a slow loss.
  pet_qc <- NULL
  if (!is.null(temperature_file)) {
    if (!file.exists(here(temperature_file))) {
      stop("Cannot find the temperature file ", here(temperature_file), ".", call. = FALSE)
    }
    temperature_series <- read_hydro_series(here(temperature_file))
    # The latitude, near enough for the radiation term: British National Grid's true origin is at
    # 49 deg N, 100 km south of its false origin, and a degree of latitude is about 111.2 km.
    site_latitude <- if (!is.null(latitude)) {
      latitude
    } else if (!is.null(boundary)) {
      49 + (attr(boundary, "centroid")[["y"]] + 100000) / 111200
    }
    if (is.null(site_latitude)) {
      stop("The PET check needs the latitude: set latitude in the settings, or give the ",
           "catchment boundary.", call. = FALSE)
    }
    pet_qc <- pet_check(grid$time, pe, temperature_series$time, temperature_series$value,
                        latitude = site_latitude)
    if (!is.null(pet_qc$monthly)) {
      data.table::fwrite(pet_qc$monthly, .rain_out(output_folder, "pet_check_by_month.csv"))
    }
    say("PET against Oudin's: %s", pet_qc$verdict)
  }

  # The first and last steps compared, and the time after the last.
  compared_from <- format(min(grid$time), "%Y-%m-%d %H:%M")
  compared_to <- format(max(grid$time) + 3600 * step_hours, "%Y-%m-%d %H:%M")
  years <- as.numeric(difftime(max(grid$time), min(grid$time), units = "days")) / 365.25

  # One colour per series, the same in every plot.
  colours <- grDevices::hcl.colors(max(3L, length(names_r)), "Dark 3")[seq_along(names_r)]

  # Draws a plot into a PNG in the output folder.
  # With report = FALSE, nothing is drawn.
  png_of <- function(name, draw, width = 1600, height = 900) {
    if (!report) return(invisible())
    grDevices::png(.rain_out(output_folder, name), width = width, height = height, res = 150)
    on.exit(grDevices::dev.off())
    draw()
  }

  # Names lines at their right-hand ends, in the right margin, nudged apart so none overlap: a
  # legend for many lines that does not cover them. y is each line's last value; gap the least
  # distance between labels, as a share of the plot's height.
  label_ends <- function(y, labels, cols, gap = 0.045, cex = 0.75) {
    usr <- graphics::par("usr")
    keep <- is.finite(y)
    if (!any(keep)) return(invisible())
    y <- y[keep]
    labels <- labels[keep]
    cols <- cols[keep]
    o <- order(y)
    step <- gap * (usr[4] - usr[3])
    placed <- y[o]
    for (i in seq_along(placed)[-1]) placed[i] <- max(placed[i], placed[i - 1] + step)
    # Pulled back down if the stack has run off the top.
    over <- placed[length(placed)] - usr[4]
    if (over > 0) placed <- placed - over
    graphics::text(usr[2], placed, labels[o], col = cols[o], pos = 4, cex = cex, xpd = NA)
  }

  # Steps where every series has a value: each comparison uses the same steps, so a series is
  # not judged on a different stretch of the record from the others.
  common <- Reduce(`&`, lapply(rains, is.finite)) & is.finite(flow)
  say("%.1f years of data; %.0f%% of steps have every series and the flow",
      years,
      100 * mean(common))

  # ---- 1. Gaps ------------------------------------------------------------------------------

  missing_pct <- vapply(rains, function(r) 100 * mean(!is.finite(r)), numeric(1))

  # ---- 2. Water balance ---------------------------------------------------------------------

  say("Water balance")
  # Gaps are set to zero only for the balance, on the common steps; elsewhere the flow is set
  # missing, so no series gains or loses rain from another's gaps.
  water <- .rain_balance(rains, flow, pe, grid$time, common, area_km2, step_hours,
                                 year_start_month)
  balances <- water$balances
  # The years' name in the plots' titles.
  year_word <- if (year_start_month == 1) {
    "calendar year"
  } else if (year_start_month == 10) {
    "water year"
  } else {
    sprintf("year from %s", month.name[year_start_month])
  }

  # The whole record's figures for each series; the rain per year over the common steps. A
  # balance is implausible when the flow exceeds the rain (runoff ratio above 1) or the losses
  # exceed what evaporation can take (loss over potential evaporation above 1). Distance beyond
  # either limit counts against a series.
  balance <- water$balance

  # Each series' annual rain against the long-term average: a catchment average against the
  # catchment's, a gauge against its own cell's. Over a short record the years' own weather
  # moves this as much as any fault does.
  lta_check <- NULL
  if (!is.null(lta)) {
    lta_check <- .rain_lta_check(balance, gauge_names, lta_gauges, lta_catchment)
    data.table::fwrite(lta_check, .rain_out(output_folder, "long_term_average_check.csv"))
  }

  # HOW TO READ gauge_map.png: inst/notes/rain_comparison_plots.R
  if (!is.null(boundary) && have_positions) {
    png_of("gauge_map.png", function() {
      gauge_colours <- colours[match(gauge_names, names_r)]
      gauge_colours[is.na(gauge_colours)] <- "grey40"
      # The rings 5 and 10 km out from the boundary, by buffering it (with sf, where installed).
      rings <- if (requireNamespace("sf", quietly = TRUE)) {
        ring <- sf::st_sfc(sf::st_polygon(list(as.matrix(rbind(boundary, boundary[1, ])))),
                           crs = 27700)
        lapply(c(5, 10), function(km) sf::st_coordinates(sf::st_buffer(ring, 1000 * km)))
      }
      # The catchment, the gauges in use and the rings, with a margin.
      reach_x <- c(boundary$x, gauges$x, if (length(rings)) rings[[2]][, "X"])
      reach_y <- c(boundary$y, gauges$y, if (length(rings)) rings[[2]][, "Y"])
      graphics::par(mar = c(4, 4.5, 2, 1))
      graphics::plot(range(reach_x) + c(-1000, 1000),
                     range(reach_y) + c(-1000, 1000),
                     type = "n",
                     asp = 1,
                     xlab = "Easting (m)",
                     ylab = "Northing (m)",
                     main = "The catchment, and the part of it nearest each gauge")
      # Each cell inside the catchment shaded by its nearest gauge.
      zone <- matrix(NA_real_, length(cells_x), length(cells_y))
      zone[inside_cells] <- nearest
      graphics::image(cells_x,
                      cells_y,
                      zone,
                      col = grDevices::adjustcolor(gauge_colours, alpha.f = 0.35),
                      breaks = seq(0.5, length(gauge_names) + 0.5),
                      add = TRUE)
      for (xy in rings) graphics::lines(xy[, "X"], xy[, "Y"], col = "grey70", lty = 2)
      graphics::polygon(boundary$x, boundary$y, border = "#B3261E", lwd = 2)
      # Other gauges the search found, where there was a search.
      if (file.exists(nearby_file)) {
        others <- data.table::fread(nearby_file)
        others <- others[!as.character(others$wiski_id) %in% as.character(gauges$wiski_id)]
        graphics::points(others$x, others$y, pch = 1, col = "grey55", cex = 1.1)
      }
      # The gauges in use, each with the Thiessen weight the averages use.
      weight <- stats::setNames(rep(0, length(gauge_names)), gauge_names)
      weight[names(thiessen_weights)] <- thiessen_weights
      graphics::points(gauges$x, gauges$y, pch = 21, bg = gauge_colours, cex = 1.6)
      graphics::text(gauges$x,
                     gauges$y,
                     sprintf("%s (%.2f)", gauge_names, weight),
                     pos = 3,
                     cex = 0.8)
      graphics::legend("bottomleft",
                       bty = "n",
                       cex = 0.8,
                       c("Catchment", "Gauge in use (Thiessen weight)", "Other gauge found",
                         if (length(rings)) "5 and 10 km from the boundary"),
                       col = c("#B3261E", "grey30", "grey55", if (length(rings)) "grey70"),
                       pch = c(NA, 21, 1, if (length(rings)) NA),
                       pt.bg = c(NA, "grey80", NA, if (length(rings)) NA),
                       lty = c(1, NA, NA, if (length(rings)) 2),
                       lwd = c(2, NA, NA, if (length(rings)) 1))
    }, width = 1400, height = 1400)
  }

  # HOW TO READ variogram.png: inst/notes/rain_comparison_plots.R
  if (exists("rain_variogram", inherits = FALSE)) {
    png_of("variogram.png", function() {
      e <- rain_variogram$empirical
      e <- e[is.finite(e$semivariance), ]
      h <- seq(0, max(e$distance) * 1.1, length.out = 200)
      model <- ifelse(h > 0,
                      rain_variogram$nugget +
                        rain_variogram$partial_sill * (1 - exp(-h / rain_variogram$range)),
                      0)
      graphics::par(mar = c(4.5, 4.5, 2, 1))
      graphics::plot(e$distance / 1000,
                     e$semivariance,
                     pch = 19,
                     col = "#1B6F80",
                     xlim = c(0, max(h) / 1000),
                     ylim = c(0, max(c(e$semivariance, model)) * 1.1),
                     xlab = "Distance between the gauges (km)",
                     ylab = "Semivariance of relative rain",
                     main = sprintf("Variogram: nugget %.2f, sill %.2f, range %.1f km",
                                    rain_variogram$nugget,
                                    rain_variogram$nugget + rain_variogram$partial_sill,
                                    rain_variogram$range / 1000))
      graphics::lines(h / 1000, model, lwd = 2, col = "#B3261E")
      # Only the two pairs farthest from the line are named: with many pairs the names collide.
      fitted_at <- rain_variogram$nugget +
        rain_variogram$partial_sill * (1 - exp(-e$distance / rain_variogram$range))
      odd <- utils::head(order(-abs(e$semivariance - fitted_at)), 2)
      graphics::text(e$distance[odd] / 1000,
                     e$semivariance[odd],
                     paste(e$gauge_a[odd], e$gauge_b[odd], sep = "-"),
                     pos = 3,
                     cex = 0.7)
      # Where the pairs end: beyond it the line is the model's, not the data's.
      graphics::abline(v = c(min(e$distance), max(e$distance)) / 1000, lty = 3, col = "grey60")
    })
  }
  # Whether the fit rests on the data or runs past it: a range beyond the farthest pair, or a
  # nugget with no pair close enough to pin it, are extrapolations.
  variogram_note <- if (exists("rain_variogram", inherits = FALSE)) .rain_variogram_note(rain_variogram)

  # Each series' rain each year against the median of all the series that year, per cent. A
  # steady departure is a matter of scale, which the water balance judges; a departure that
  # changes from year to year is a change in that series. The swing is the largest less the
  # smallest departure over the complete years.
  years_apart <- .rain_year_departure(balances)
  year_periods <- years_apart$periods
  year_complete <- years_apart$complete
  year_departure <- years_apart$departure
  year_swing <- years_apart$swing
  year_swing_where <- years_apart$swing_where
  data.table::fwrite(data.frame(period = year_periods, round(year_departure, 1), check.names = FALSE),
         .rain_out(output_folder, "rain_by_year_departure.csv"))

  # HOW TO READ rain_by_year.png: inst/notes/rain_comparison_plots.R
  png_of("rain_by_year.png", function() {
    n <- length(names_r)
    y <- rev(seq_len(n))
    xr <- range(c(-5, 5, year_departure), na.rm = TRUE)
    graphics::par(mar = c(4.5, 10, 2, 1))
    graphics::plot(xr, c(0.5, n + 0.5), type = "n", yaxt = "n", ylab = "",
                   xlab = sprintf("Rain against the median of the series that %s, %%", year_word),
                   main = sprintf("Each series' rain by %s, against the others", year_word))
    graphics::abline(v = 0, col = "grey60")
    graphics::abline(v = c(-10, -5, 5, 10), col = "grey90", lty = 3)
    swung <- year_swing > 5
    graphics::mtext(names_r, side = 2, at = y, las = 1, line = 0.5, cex = 0.8,
                    col = ifelse(swung, "#B3261E", "black"))
    for (i in seq_len(n)) {
      d <- year_departure[, i]
      if (!any(is.finite(d))) next
      graphics::segments(min(d, na.rm = TRUE), y[i], max(d, na.rm = TRUE), y[i],
                         col = if (swung[i]) "#B3261E" else "grey70", lwd = 2)
    }
    pchs <- c(19, 17, 15, 18, 1, 2, 0)
    for (p in seq_along(year_periods)) {
      graphics::points(year_departure[p, ], y, pch = pchs[(p - 1) %% length(pchs) + 1],
                       col = if (year_complete[p]) "#1B6F80" else "grey60", cex = 1.1)
    }
    graphics::legend("bottomright", bty = "n", cex = 0.8,
                     legend = paste0(year_periods, ifelse(year_complete, "", " (part year)")),
                     pch = pchs[(seq_along(year_periods) - 1) %% length(pchs) + 1],
                     col = ifelse(year_complete, "#1B6F80", "grey60"))
  }, height = max(900, 60 * length(names_r) + 250))

  # HOW TO READ runoff_ratio_by_series.png: inst/notes/rain_comparison_plots.R
  png_of("runoff_ratio_by_series.png", function() {
    quarter <- paste0(format(grid$time, "%Y"), " Q", (as.integer(format(grid$time, "%m")) - 1) %/% 3 + 1)
    to_mm <- 3.6 * step_hours / area_km2
    q_mm <- tapply(ifelse(common, flow, 0) * to_mm, quarter, sum)
    r_mm <- vapply(rains, function(r) tapply(ifelse(common, r, 0), quarter, sum), numeric(length(q_mm)))
    if (is.null(dim(r_mm))) r_mm <- matrix(r_mm, nrow = 1)
    share <- tapply(common, quarter, mean)
    ok <- share >= 0.8 & apply(r_mm, 1, min) > 0
    if (!any(ok)) return(invisible())
    rq <- as.numeric(q_mm[ok]) / r_mm[ok, , drop = FALSE]
    k <- seq_len(nrow(rq))
    mid <- stats::setNames(apply(rq, 1, stats::median), names(q_mm)[ok])
    lo <- apply(rq, 1, min)
    hi <- apply(rq, 1, max)
    graphics::par(mar = c(5.5, 4.5, 2, 1))
    graphics::plot(k, mid, type = "n", xaxt = "n", xlab = "",
                   ylim = c(0, max(1.1, hi) * 1.05),
                   ylab = "Runoff ratio (flow / rain)",
                   main = "Runoff ratio season by season: the median series, and the range of all")
    graphics::polygon(c(k, rev(k)), c(lo, rev(hi)),
                      col = grDevices::adjustcolor("#1B6F80", 0.25), border = NA)
    graphics::lines(k, mid, type = "b", pch = 19, col = "#1B6F80", lwd = 2)
    graphics::abline(h = 1, col = "#B3261E")
    graphics::axis(1, at = k, labels = names(mid), las = 2, cex.axis = 0.8)
  })

  # ---- 3. Double-mass ------------------------------------------------------------------------

  say("Double-mass curves")
  # Each series against the others: cumulative rain of the series against cumulative rain of
  # the median of all the series, step by step, both as shares of their totals. Wet and dry
  # spells fall on every series alike and cancel; what is left is a change in one series. The
  # bend is the largest gap between its curve and the diagonal, in per cent.
  double_mass <- .rain_double_mass(rains, common)
  cumulative <- double_mass$cumulative
  bend_pct <- double_mass$bend_pct

  # HOW TO READ double_mass_by_series.png: inst/notes/rain_comparison_plots.R
  png_of("double_mass_by_series.png", function() {
    k <- unique(round(seq(1, length(grid$time), length.out = 2000)))
    dep <- vapply(cumulative, function(d) 100 * (d$rain[k] - d$reference[k]), numeric(length(k)))
    if (is.null(dim(dep))) dep <- matrix(dep, nrow = 1)
    bent <- bend_pct > 2
    graphics::par(mar = c(4, 4.5, 2, 11))
    graphics::plot(range(grid$time[k]), range(c(-1, 1, dep), na.rm = TRUE), type = "n",
                   xlab = "", ylab = "Departure from the median series, % of total",
                   main = "Double-mass curves, as departures from the median series")
    graphics::abline(h = 0, col = "grey50", lty = 2)
    for (i in which(!bent)) graphics::lines(grid$time[k], dep[, i], col = "grey80", lwd = 1.5)
    for (i in which(bent)) graphics::lines(grid$time[k], dep[, i], col = colours[i], lwd = 2.5)
    if (any(bent)) {
      label_ends(dep[nrow(dep), bent], sprintf("%s (%.1f%%)", names_r[bent], bend_pct[bent]),
                 colours[bent])
    }
  })

  # ---- 4. Quick response ---------------------------------------------------------------------

  say("How closely the river follows each series")
  response <- gauge_response(as.data.frame(rains),
                             flow,
                             grid$time,
                             dt = step_hours,
                             area_km2 = area_km2)
  data.table::fwrite(response$summary, .rain_out(output_folder, "quick_response.csv"))

  # HOW TO READ quick_response.png: inst/notes/rain_comparison_plots.R
  png_of("quick_response.png", function() {
    cr <- response$correlation
    lags_all <- sort(unique(cr$lag_h))
    r_mat <- vapply(names_r, function(n) {
      g <- cr[cr$gauge == n, ]
      g$r[match(lags_all, g$lag_h)]
    }, numeric(length(lags_all)))
    if (is.null(dim(r_mat))) r_mat <- matrix(r_mat, nrow = 1)
    peak <- apply(r_mat, 2, max, na.rm = TRUE)
    top <- utils::head(order(-peak), 3)
    rest <- setdiff(seq_along(names_r), top)
    graphics::par(mfrow = c(1, 2), mar = c(4.5, 4.5, 2, 1))
    graphics::matplot(lags_all, r_mat[, rest, drop = FALSE], type = "l", lty = 1, lwd = 1,
                      col = "grey80", xlab = "Lag of the rise in flow behind the rain (hours)",
                      ylab = "Correlation", ylim = range(r_mat, na.rm = TRUE),
                      main = "Every lag")
    graphics::matlines(lags_all, r_mat[, top, drop = FALSE], lty = 1, lwd = 2.5,
                       col = colours[top])
    graphics::abline(h = 0, v = 0, col = "grey70")
    graphics::legend("topright", names_r[top], col = colours[top], lwd = 2.5, bty = "n",
                     cex = 0.8)
    # Near the peak: from the lag of the first rise to three times the best lag.
    best_lag <- stats::median(response$summary$lag_h, na.rm = TRUE)
    near <- lags_all >= 0 & lags_all <= max(3 * best_lag, 6)
    gap <- sweep(r_mat[near, , drop = FALSE], 1, apply(r_mat[near, , drop = FALSE], 1, max,
                                                       na.rm = TRUE))
    graphics::par(mar = c(4.5, 4.5, 2, 10))
    graphics::matplot(lags_all[near], gap[, rest, drop = FALSE], type = "l", lty = 1, lwd = 1,
                      col = "grey80", xlab = "Lag (hours)",
                      ylab = "Correlation less the highest at that lag",
                      ylim = range(gap, na.rm = TRUE), main = "Near the peak")
    graphics::matlines(lags_all[near], gap[, top, drop = FALSE], lty = 1, lwd = 2.5,
                       col = colours[top])
    graphics::abline(v = best_lag, lty = 2, col = "grey50")
    label_ends(gap[nrow(gap), ], names_r, ifelse(seq_along(names_r) %in% top,
                                                 colours, "grey50"), gap = 0.05, cex = 0.6)
  }, width = 1800)

  # ---- 5. Event by event ---------------------------------------------------------------------

  say("Event by event")
  # One common set of events, found on the average of all the series, so no series picks its
  # own. For each event, each series' rain over the event's rain window, against the event's
  # quick flow (the water above the baseflow, from the flow alone).
  # The events' windows come from DMCA-ESR's response time, the lag between the centres of mass
  # of rain and flow. In a catchment fed by groundwater that lag can run to days, far longer than
  # the quick response's few hours, and a long response time makes long windows: rain that fell
  # after the rise is counted against the event, the event ratios fall and a storm the gauges
  # missed hides among the later rain. event_max_response_h caps the search, and
  # event_independent = FALSE keeps one event per burst of rain instead of merging an event's
  # bursts. Set either in the settings to override.
  if (!exists("event_max_response_h", inherits = FALSE)) event_max_response_h <- 150
  if (!exists("event_independent", inherits = FALSE)) event_independent <- TRUE
  events_found <- .rain_events(rains, flow, grid$time, step_hours, area_km2,
                                       event_max_response_h, event_independent)
  average <- events_found$average
  found_floods <- events_found$found
  flood_baseflow <- events_found$baseflow
  flood_response_h <- events_found$response_h
  floods <- events_found$floods
  # How long the windows run, in hours: the rain window, and the flow window the quick flow is
  # summed over.
  window_h <- events_found$window_h

  # Each series' rain over each event, missing if any step of the window is missing. An event
  # missed. The true rain is never known, so the yardstick is the median of the series
  # over each event: a series missed a storm when it recorded under missed_share of that, or less
  # rain than the event's quick flow. Events the median series gives under missed_min_mm are not
  # scored, since a few tenths of a millimetre either way would decide them. A series that reads
  # high everywhere misses fewer storms for that alone, so each is first scaled to the median of
  # the series' totals: the count then says whether the series saw the storms, not how much
  # rain it records. The count as recorded, unscaled, is kept beside it.
  if (!exists("missed_share", inherits = FALSE)) missed_share <- 0.25
  if (!exists("missed_min_mm", inherits = FALSE)) missed_min_mm <- 2
  scores <- .rain_event_scores(rains, floods, grid$time, common, window_h, missed_share,
                                       missed_min_mm)
  event_rain <- scores$event_rain
  ratio <- scores$ratio
  flood_median_rain <- scores$median_rain
  rain_scale <- scores$rain_scale
  # For the events in rows k: which each series missed, and which it was scored on; the share of
  # the events scored that each series missed, per cent; and the spread of the log of the event
  # runoff ratios, over the events each series was scored on and did not miss. Events differ, so
  # the ratios always vary; poor rain adds its own scatter.
  missed_matrix <- scores$missed_matrix
  missed_share_pct <- scores$missed_share_pct
  ratio_spread_of <- scores$ratio_spread_of
  missed_all <- scores$missed_all
  missed <- scores$missed
  missed_pct <- scores$missed_pct
  missed_pct_recorded <- scores$missed_pct_recorded
  spread <- scores$spread
  # For the box plot: the ratios of the events each series was scored on.
  seen <- scores$seen
  # The events missed, one row each, with the series that missed them. An event most series
  # missed is not a fault of the rain: its window, its baseflow or the flow itself is the
  # likelier cause. How sure the missed share is: the events drawn again 200 times, as for the
  # places below.
  missed_floods <- scores$missed_floods
  data.table::fwrite(missed_floods, .rain_out(output_folder, "missed_events.csv"))
  # Events at least half the series scored on missed.
  missed_by_most <- scores$missed_by_most
  missed_low <- scores$missed_low
  missed_high <- scores$missed_high
  # The kriging averages' error over each event, as a share of the event's rain: the steps'
  # errors either independent of each other (the square root of the sum of their squares: the
  # lower bound) or wholly shared through the event (their sum: the upper). A storm's errors are
  # partly shared, so the truth lies between. Events with under 1 mm are left out.
  kriging_error <- .rain_kriging_error(built_se, rains, floods)
  if (!is.null(kriging_error)) {
    data.table::fwrite(kriging_error, .rain_out(output_folder, "kriging_error.csv"))
  }

  flood_table <- scores$table
  data.table::fwrite(flood_table, .rain_out(output_folder, "missed_events_by_series.csv"))

  # HOW TO READ flood_runoff_ratios.png: inst/notes/rain_comparison_plots.R
  png_of("flood_runoff_ratios.png", function() {
    graphics::par(mar = c(9, 4.5, 3.5, 1))
    yr <- range(c(seen, 1.2), na.rm = TRUE)
    graphics::boxplot(as.data.frame(seen),
                      names = names_r,
                      col = colours,
                      log = "y",
                      las = 2,
                      cex.axis = 0.8,
                      ylim = yr,
                      ylab = "Event runoff ratio (quick flow / rain), log scale")
    graphics::title(main = "Runoff ratios of the events each series was scored on", line = 2.3)
    graphics::abline(h = 1, col = "#B3261E")
    graphics::mtext(sprintf("%d\n%d missed", colSums(missed_all$scored), missed),
                    side = 3, at = seq_along(names_r), line = 0.1, cex = 0.55)
  })

  # The five largest events, by peak flow: each series' rain over each, for the cumulative plots
  # and the report.
  five_largest <- .rain_largest_events(floods, event_rain, ratio, names_r, grid$time)
  top_floods <- five_largest$top
  largest_table <- five_largest$table
  if (length(top_floods)) data.table::fwrite(largest_table, .rain_out(output_folder, "largest_events.csv"))

  # HOW TO READ largest_floods_cumulative.png: inst/notes/rain_comparison_plots.R
  if (length(top_floods)) {
    png_of("largest_floods_cumulative.png", function() {
      graphics::par(mfrow = c(3, 2), mar = c(3, 4.5, 2.5, 4.5))
      is_average <- names_r %in% names(built)
      line_cols <- ifelse(is_average, colours, "grey60")
      for (k in seq_along(top_floods)) {
        e <- top_floods[k]
        w <- floods$rain_start[e]:min(floods$flow_end[e], length(grid$time))
        # Each series' running total over the event, a gap counted as no rain.
        totals <- vapply(rains, function(r) cumsum(ifelse(is.finite(r[w]), r[w], 0)),
                         numeric(length(w)))
        if (is.null(dim(totals))) totals <- matrix(totals, nrow = 1)
        # The flow first, in grey on its own axis at the right.
        graphics::plot(grid$time[w],
                       flow[w],
                       type = "l",
                       col = "grey75",
                       lwd = 2,
                       axes = FALSE,
                       xlab = "",
                       ylab = "")
        graphics::axis(4, col.axis = "grey40")
        graphics::mtext("Flow (m3/s)", side = 4, line = 2.5, cex = 0.7, col = "grey40")
        # Then the rain over it, on the left axis.
        graphics::par(new = TRUE)
        graphics::matplot(grid$time[w],
                          totals,
                          type = "l",
                          lty = 1,
                          lwd = ifelse(is_average, 2.5, 1),
                          col = line_cols,
                          xlab = "",
                          ylab = "Cumulative rain (mm)",
                          main = sprintf("%d. %s: peak %.1f m3/s, quick flow %.1f mm",
                                         k,
                                         format(grid$time[floods$rain_start[e]], "%d %b %Y"),
                                         floods$peak_flow[e],
                                         floods$quickflow_mm[e]),
                          cex.main = 0.95)
        graphics::abline(v = grid$time[floods$peak_row[e]], lty = 2, col = "grey50")
        graphics::abline(v = grid$time[floods$rain_end[e]], lty = 1, col = "grey30")
      }
      # The last panel holds the legend: the averages by name, the single gauges together.
      graphics::plot.new()
      graphics::legend("center",
                       c(names_r[is_average], "Single gauges", "Flow (right axis)", "Flow peak",
                         "End of the rain window"),
                       col = c(colours[is_average], "grey60", "grey75", "grey50", "grey30"),
                       lwd = c(rep(2.5, sum(is_average)), 1, 2, 1, 1),
                       lty = c(rep(1, sum(is_average)), 1, 1, 2, 1),
                       bty = "n",
                       cex = 0.9,
                       ncol = 2)
    }, height = 1800)

    # HOW TO READ flood_windows.png: inst/notes/rain_comparison_plots.R
    png_of("flood_windows.png", function() {
      graphics::par(mfrow = c(3, 2), mar = c(3, 4.5, 2.5, 4.5))
      for (k in seq_along(top_floods)) {
        e <- top_floods[k]
        pad <- max(1, round(0.15 * (floods$flow_end[e] - floods$rain_start[e])))
        w <- max(1, min(floods$rain_start[e], floods$flow_start[e]) - pad):
          min(length(grid$time), floods$flow_end[e] + pad)
        t <- grid$time[w]
        q <- flow[w]
        b <- flood_baseflow[w]
        top_q <- max(q, na.rm = TRUE) * 1.35
        graphics::plot(t, q, type = "n", ylim = c(0, top_q), xlab = "", ylab = "Flow (m3/s)",
                       main = sprintf("%d. %s: rain window %.0f h, flow window %.0f h",
                                      k, format(grid$time[floods$rain_start[e]], "%d %b %Y"),
                                      window_h$rain[e], window_h$flow[e]),
                       cex.main = 0.95)
        graphics::rect(grid$time[floods$rain_start[e]], 0, grid$time[floods$rain_end[e]], top_q,
                       col = grDevices::adjustcolor("#9ec9e2", 0.35), border = NA)
        inside <- w >= floods$flow_start[e] & w <= floods$flow_end[e] & is.finite(q) & is.finite(b)
        if (any(inside)) {
          graphics::polygon(c(t[inside], rev(t[inside])), c(q[inside], rev(b[inside])),
                            col = grDevices::adjustcolor("#1B6F80", 0.3), border = NA)
        }
        graphics::lines(t, b, lty = 2, col = "grey40")
        graphics::lines(t, q, lwd = 2, col = "#1B6F80")
        # The rain, hanging from the top on its own axis.
        rain_w <- average[w]
        top_r <- max(rain_w, 0.1, na.rm = TRUE) * 3
        graphics::par(new = TRUE)
        graphics::plot(t, rain_w, type = "h", col = "#3B5BA5", ylim = c(top_r, 0), axes = FALSE,
                       xlab = "", ylab = "")
        graphics::axis(4, col.axis = "#3B5BA5")
        graphics::mtext("Rain, mm per step", side = 4, line = 2.5, cex = 0.7, col = "#3B5BA5")
      }
      graphics::plot.new()
      graphics::legend("center",
                       c("Flow", "Baseflow line", "Quick flow", "Rain window",
                         "Mean of the series' rain"),
                       col = c("#1B6F80", "grey40", grDevices::adjustcolor("#1B6F80", 0.3),
                               grDevices::adjustcolor("#9ec9e2", 0.6), "#3B5BA5"),
                       lwd = c(2, 1, 10, 10, 1),
                       lty = c(1, 2, 1, 1, 1),
                       bty = "n",
                       cex = 0.9)
    }, height = 1800)
  }

  # ---- 6. Weights -------------------------------------------------------------------------

  # How much of one gauge's random error survives into a weighted average. With weights w that
  # add up to 1 and independent gauge errors of the same size, the average's error is the single
  # gauge's error times sqrt(sum(w^2)), and 1 / sum(w^2) is the effective number of gauges: how
  # many equal, independent gauges the average is worth. Weights that add up to something else
  # (a method that also scales the rain) are divided by their sum first, so the effective number
  # is sum(w)^2 / sum(w^2) and the error is relative to the average's own level. Errors the
  # gauges share (wind on all of them) do not cancel: with a correlation rho between gauges'
  # errors the factor becomes sqrt((1 - rho) sum(w^2) + rho).
  weights_done <- FALSE
  thin_floods <- integer(0)
  if (length(gauge_series) > 1) {
    say("Weights and the effective number of gauges")
    # Weights not given are estimated: the average regressed on the gauges, with no intercept,
    # over wet steps where every gauge and the average have a value. A linear method with steady
    # weights fits closely (R2 near 1); a poor fit means the weights change over time, or the
    # method is not a weighted sum of these gauges (radar merging, say). The single-gauge error
    # comes from the gauges' own disagreement. For two gauges with the same random error s, the
    # spread of their relative difference over the same events is about s x sqrt(2). Real
    # differences in rain between the two sites add to that spread, so this is an upper limit on
    # s. Events where both gauges saw at least 1 mm. Through time: at each step, the weights
    # renormalised over the gauges reporting, as a weighting method does when a gauge is missing.
    # The radar-based series are not weightings of the gauges, so they are left out here.
    weighting <- .rain_weights(rains, gauge_series, weights, event_rain, floods,
                                       thiessen_source)
    averages <- weighting$averages
    G <- weighting$G
    weight_sets <- weighting$weight_sets
    pair_error <- weighting$pair_error
    sigma <- weighting$sigma
    n_eff_series <- weighting$n_eff_series
    largest <- weighting$largest
    data.table::fwrite(pair_error, .rain_out(output_folder, "gauge_pair_error.csv"))

    # Through time: at each step, the weights renormalised over the gauges reporting, as a
    # weighting method does when a gauge is missing.
    available <- !is.na(G)
    n_eff_series <- lapply(weight_sets, function(w) {
      wa <- sweep(available, 2, w, `*`)
      s <- rowSums(wa)
      out <- s^2 / rowSums(wa^2)
      out[!is.finite(out) | s <= 0] <- NA
      out
    })

    weights_table <- weighting$table
    data.table::fwrite(weights_table, .rain_out(output_folder, "weights_and_error.csv"))
    weights_done <- TRUE

    # HOW TO READ effective_gauges_over_time.png: inst/notes/rain_comparison_plots.R
    png_of("effective_gauges_over_time.png", function() {
      day <- as.Date(grid$time)
      daily <- lapply(n_eff_series, function(ne) {
        suppressWarnings(tapply(ne, day, min, na.rm = TRUE))
      })
      days <- as.Date(names(daily[[1]]))
      top <- max(c(1.5, unlist(daily)[is.finite(unlist(daily))])) * 1.15
      graphics::par(mar = c(4, 4.5, 2, 9))
      graphics::plot(range(days),
                     c(0, top),
                     type = "n",
                     xlab = "",
                     ylab = "Effective number of gauges",
                     main = "How many gauges each catchment average used, day by day")
      graphics::abline(h = 1.5, lty = 2, col = "grey50")
      for (i in seq_along(daily)) {
        v <- daily[[i]]
        v[!is.finite(v)] <- NA
        graphics::lines(days, v, col = colours[match(names(daily)[i], names_r)], lwd = 2)
      }
      graphics::rug(as.Date(grid$time[floods$rain_start[largest]]),
                    side = 3,
                    col = "grey40",
                    lwd = 2)
      # Each line named at its right-hand end, at its usual value.
      label_ends(vapply(daily, function(v) stats::median(v[is.finite(v)]), 0),
                 names(daily),
                 colours[match(names(daily), names_r)])
    })

    # The largest events that fell while a gauge was missing, so an average used fewer gauges
    # than it usually does: those events' rain rests on the rest.
    thin_floods <- weighting$thin_floods
  }

  # ---- 7. Radar against the gauges ----------------------------------------------------------

  # The radar sees the rain aloft and does not lose it to wind at the gauge's rim; the gauge
  # does. Day by day, at each gauge, the radar's total over the gauge against the gauge's own:
  # days complete in both, with at least 1 mm in both. The radar has errors of its own (range,
  # beam height, bright band), which change little from month to month; a gauge's wind loss is
  # larger in winter. So a ratio that rises in winter points to the gauge catching less, and a
  # ratio away from 1 all year points to the radar's own scaling.
  radar_done <- FALSE
  if (!is.null(radar_at_gauges)) {
    say("Radar against the gauges")
    # A day's total is missing unless every step of the day is there; the seasons are the
    # meteorological ones, by calendar month; the gauges in their own order, without gauges that
    # had no days.
    radar_days <- .rain_radar_vs_gauges(G, radar_at_gauges, gauge_names, grid$time,
                                                step_hours)
    pairs_rg <- radar_days$pairs
    radar_table <- radar_days$table
    if (!is.null(radar_table)) {
      data.table::fwrite(radar_table, .rain_out(output_folder, "radar_vs_gauges.csv"))
      data.table::fwrite(pairs_rg, .rain_out(output_folder, "radar_vs_gauges_daily.csv"))
      radar_done <- TRUE

      # HOW TO READ radar_vs_gauge_by_month.png: inst/notes/rain_comparison_plots.R
      png_of("radar_vs_gauge_by_month.png", function() {
        months <- c(10:12, 1:9)
        # A month's median needs at least three days.
        by_month <- vapply(gauge_names, function(n) {
          p <- pairs_rg[pairs_rg$gauge == n, ]
          vapply(months, function(m) {
            x <- p$ratio[p$month == m]
            if (length(x) >= 3) stats::median(x) else NA_real_
          }, numeric(1))
        }, numeric(12))
        days_in <- vapply(gauge_names, function(n) {
          p <- pairs_rg[pairs_rg$gauge == n, ]
          vapply(months, function(m) sum(p$month == m), numeric(1))
        }, numeric(12))
        gauge_cols <- colours[match(gauge_names, names_r)]
        graphics::par(mar = c(4, 4.5, 2, 9))
        yr <- range(c(0.5, 1.5, by_month), na.rm = TRUE)
        graphics::matplot(seq_along(months),
                          by_month,
                          type = "l",
                          lty = 1,
                          lwd = 2,
                          col = gauge_cols,
                          xaxt = "n",
                          xlab = "",
                          ylim = yr,
                          ylab = "Radar / gauge, daily totals (median)",
                          main = "Radar against each gauge, month by month")
        for (j in seq_along(gauge_names)) {
          graphics::points(seq_along(months), by_month[, j], pch = 19, col = gauge_cols[j],
                           cex = 0.5 + sqrt(days_in[, j]) / 3)
        }
        graphics::axis(1, at = seq_along(months), labels = month.abb[months])
        graphics::abline(h = 1, lty = 2, col = "grey50")
        last <- apply(by_month, 2, function(v) {
          if (any(is.finite(v))) utils::tail(v[is.finite(v)], 1) else NA_real_
        })
        label_ends(last, gauge_names, gauge_cols)
      })
    }
  }

  # ---- 7b. The gauges' clocks -----------------------------------------------------------------

  # A logger keeping local time stamps rain an hour late through British Summer Time; one that
  # stamps each step at its end is a step late all year. Either spoils the quick response, the
  # events and any merge with the radar. Each gauge is set against the radar over it, or, without
  # the radar, against the mean of the other gauges, which only works if most of them keep UTC.
  clocks <- NULL
  clock_reference <- if (!is.null(radar_at_gauges)) "the radar over it" else "the other gauges"
  if (!is.null(radar_at_gauges) || length(gauge_names) >= 3) {
    clocks <- .rain_clocks(grid$time, G, gauge_names, radar_at_gauges)
    data.table::fwrite(clocks, .rain_out(output_folder, "clock_check.csv"))
    clocks_out <- clocks[!clocks$verdict %in% c("in step", "not enough rain"), ]
    say("  clocks against %s: %s", clock_reference,
        if (nrow(clocks_out)) paste(sprintf("%s %s", clocks_out$gauge, clocks_out$verdict),
                                    collapse = "; ") else "none found out")
  }

  mget(intersect(.rain_stage_outputs$checks, ls()), envir = environment())
}
