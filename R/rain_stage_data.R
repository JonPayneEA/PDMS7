# ============================================================ #
# Tool:         rain_stage_data
# Description:  The rain comparison's first stage: the catchment boundary, the gauges found
#               or given, the files onto one time step, the long-term average, the catchment
#               averages and the H19 radar. Moved from inst/scripts/compare_rain.R unchanged
#               (compare-rain-entry-design.md)
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-11-30
# Tier:         1
# Inputs:       The settings and the earlier stages' results, by name (.rain_stage_inputs)
# Outputs:      This stage's results, by name (.rain_stage_outputs)
# Dependencies: data.table, stats, graphics, grDevices
# ============================================================ #

# The first stage of compare_rain(): the data in and the averages built. `ctx` holds the
# settings and the helpers, by name; the gauge search and the radar scan end the run here,
# returning their list.
.rain_stage_data <- function(ctx) {
  list2env(ctx, environment())

  # ---- Read and line up the data ------------------------------------------------------------

  # A message to the console, with sprintf()'s formatting.
  say <- function(...) cat(sprintf(...), "\n", sep = "")

  # The area is left blank in the settings, so the script cannot run on a wrong default.
  if (!is.numeric(area_km2) || !is.finite(area_km2) || area_km2 <= 0) {
    stop("Fill in area_km2 in the settings file: the catchment area in km2.",
         call. = FALSE)
  }
  if (!dir.exists(data_folder)) {
    stop("No folder ",
         normalizePath(data_folder, mustWork = FALSE),
         ": set data_folder in the settings file to the folder ",
         "holding the CSV files.",
         call. = FALSE)
  }
  dir.create(output_folder, recursive = TRUE, showWarnings = FALSE)

  # The path of a file in the data folder.
  here <- function(f) file.path(data_folder, f)


  # ---- The catchment boundary ---------------------------------------------------------------

  boundary <- NULL
  if (!is.null(catchment_boundary)) {
    if (!file.exists(here(catchment_boundary))) {
      stop("Cannot find the boundary ",
           here(catchment_boundary),
           ". Set catchment_boundary to ",
           "its file name in data_folder, or NULL to do without it.",
           call. = FALSE)
    }
    # The outer ring on British National Grid, with its centroid and area as attributes.
    boundary <- read_boundary(here(catchment_boundary))
    centroid <- attr(boundary, "centroid")
    say("Catchment boundary: %.1f km2, centroid %.0f, %.0f",
        attr(boundary, "area_km2"),
        centroid[["x"]],
        centroid[["y"]])
    # A boundary far from the area given is probably another catchment's, or the area is wrong.
    if (abs(attr(boundary, "area_km2") / area_km2 - 1) > 0.05) {
      warning(sprintf(paste("The boundary encloses %.1f km2, but area_km2 is %g: check that the",
                            "boundary is this catchment's, and the area."),
                      attr(boundary, "area_km2"),
                      area_km2),
              call. = FALSE)
    }
  }

  # ---- The rain gauges: found and downloaded (gauge_source "hydrology_api") --------------------

  # One request at a time, with a pause between them, as the EA asks of Hydrology API users.
  downloads <- NULL
  nearby_file <- .rain_out(output_folder, "nearby_gauges.csv")

  # A gauge's name in the tables and plots: its station name, made short and safe (lower case,
  # underscores, never starting with a digit, and never the same as another's).
  name_of <- .rain_gauge_name

  if (identical(gauge_source, "hydrology_api")) {
    if (!requireNamespace("reach.io", quietly = TRUE)) {
      stop("gauge_source \"hydrology_api\" needs the reach.io package: ",
           "remotes::install_github(\"JonPayneEA/reach.io\").",
           call. = FALSE)
    }
    pause <- function() Sys.sleep(1)

    # The 15-minute rain measure of each station found, the qualified one first where there are
    # two.
    rain_measures <- .rain_measures

    if (!length(gauge_ids)) {
      # The search: every 15-minute rain gauge within the radius of the centroid.
      if (is.null(boundary)) {
        stop("The gauge search needs the catchment boundary: set catchment_boundary, or list ",
             "the gauges in gauge_ids.",
             call. = FALSE)
      }
      if (!requireNamespace("sf", quietly = TRUE)) {
        stop("The gauge search needs the sf package: install.packages(\"sf\").",
             call. = FALSE)
      }

      # By default, the radius reaches the boundary's farthest point from the centroid, plus
      # 10 km: a fixed radius would miss gauges beyond the far end of a long catchment.
      radius <- .rain_search_radius(boundary, centroid, search_radius_km)

      # The API searches by latitude and longitude, so the centroid is moved off the grid.
      lonlat <- sf::st_coordinates(sf::st_transform(sf::st_sfc(sf::st_point(unname(centroid)),
                                                               crs = 27700),
                                                    4326))
      say("Searching for 15-minute rain gauges within %g km of the centroid", radius)
      rain <- rain_measures(reach.io::find_stations(lat = lonlat[1, "Y"],
                                                    long = lonlat[1, "X"],
                                                    dist = radius))
      # Gauges are chosen and downloaded by WISKI ID, so a station without one is left out. Each
      # gauge's place: inside or how far outside the boundary, and how far from the centroid. The
      # list is sorted nearest the catchment first.
      nearby <- .rain_nearby(rain, boundary, centroid)
      if (is.null(nearby)) {
        stop("No 15-minute rain gauges with a WISKI ID within ",
             radius,
             " km. Set ",
             "search_radius_km larger.",
             call. = FALSE)
      }
      data.table::fwrite(nearby, nearby_file)

      # HOW TO READ nearby_gauges.png: inst/notes/rain_comparison_plots.R
      grDevices::png(.rain_out(output_folder, "nearby_gauges.png"),
                     width = 1400,
                     height = 1400,
                     res = 150)
      graphics::par(mar = c(4, 4.5, 2, 1))

      # The search circle first, as it sets the extent of the map.
      circle <- seq(0, 2 * pi, length.out = 200)
      graphics::plot(centroid[["x"]] + 1000 * radius * cos(circle),
                     centroid[["y"]] + 1000 * radius * sin(circle),
                     type = "l",
                     lty = 2,
                     col = "grey50",
                     asp = 1,
                     xlab = "Easting (m)",
                     ylab = "Northing (m)",
                     main = sprintf("Rain gauges within %g km of the centroid", radius))

      # Rings 5 and 10 km out from the boundary, by buffering it.
      ring <- sf::st_sfc(sf::st_polygon(list(as.matrix(rbind(boundary, boundary[1, ])))),
                         crs = 27700)
      for (km in c(5, 10)) {
        xy <- sf::st_coordinates(sf::st_buffer(ring, 1000 * km))
        graphics::lines(xy[, "X"], xy[, "Y"], col = "grey75")
      }

      # The catchment, its centroid, and the gauges (filled inside, open outside).
      graphics::polygon(boundary$x, boundary$y, border = "#B3261E", lwd = 2)
      graphics::points(centroid[["x"]], centroid[["y"]], pch = 3, cex = 1.5, lwd = 2)
      graphics::points(nearby$x,
                       nearby$y,
                       pch = ifelse(nearby$inside, 19, 1),
                       cex = 1.3,
                       col = "#1B6F80",
                       lwd = 2)
      graphics::text(nearby$x, nearby$y, nearby$wiski_id, pos = 3, cex = 0.7)
      graphics::legend("bottomleft",
                       bty = "n",
                       cex = 0.8,
                       c("Catchment", "Centroid", "Gauge inside", "Gauge outside",
                         "5 and 10 km from the boundary", "Search radius"),
                       col = c("#B3261E", "black", "#1B6F80", "#1B6F80", "grey75", "grey50"),
                       pch = c(NA, 3, 19, 1, NA, NA),
                       lty = c(1, NA, NA, NA, 1, 2),
                       lwd = c(2, 2, 2, 2, 1, 1))
      grDevices::dev.off()

      # The list, and a line ready to paste for the gauges inside or within 5 km; then stop, so
      # the gauges can be chosen before anything is downloaded.
      print(nearby[, c("wiski_id", "label", "inside", "km_outside", "km_from_centroid")],
            row.names = FALSE)
      near <- nearby$wiski_id[nearby$km_outside <= 5]
      # The search ends the run: compare_rain() returns the list, for the gauges to be chosen.
      return(structure(list(
        nearby = nearby, file = nearby_file, gauge_ids = near,
        message = sprintf(paste0("\n%d gauges listed in %s, with a map in ",
                                 "plots/nearby_gauges.png. ",
                                 "Choose the ones to use and put their WISKI IDs in gauge_ids, ",
                                 "then run again. Those inside or within 5 km:\n",
                                 "  gauge_ids <- c(%s)"),
                          nrow(nearby), nearby_file, paste0('"', near, '"', collapse = ", "))),
        class = "pdm_gauge_search"))
    }

    # The gauges chosen: from the search's list where they are in it, otherwise looked up.
    listed <- if (file.exists(nearby_file)) {
      data.table::fread(nearby_file, colClasses = "character")
    } else {
      data.table(wiski_id = character(0))
    }
    ids <- as.character(gauge_ids)
    # Not in the list (chosen without a search, or from further away): one request to find it.
    chosen_gauges <- .rain_gauge_info(ids, listed, function(id) {
      pause()
      rain_measures(reach.io::find_stations(wiski_ids = id))
    })
    info <- chosen_gauges$info
    # The same table as for gauge files of your own, so the rest of the script treats both alike.
    gauges <- chosen_gauges$gauges

    # The downloads cover the period compared and, when the gauges are corrected, the long
    # record too. A file already there is used when it was downloaded for at least that window
    # (as gauge_downloads_record.csv in data_folder says), or, with no record, when its readings
    # span it; otherwise it is downloaded again. Missing readings become gaps; other quality
    # flags are counted, not acted on (quality control belongs upstream).
    correcting <- !identical(lta_correction, "none")
    dl_from <- if (correcting) min(period_from, correction_from) else period_from
    dl_to <- if (correcting) max(period_to, correction_to) else period_to
    record_file <- here("gauge_downloads_record.csv")
    # The previous run's download table, so a gauge already downloaded keeps its counts of
    # readings and quality flags.
    earlier_file <- .rain_out(output_folder, "gauge_downloads.csv")
    earlier <- if (file.exists(earlier_file)) {
      data.table::fread(earlier_file, colClasses = "character")
    } else {
      data.table(wiski_id = character(0))
    }

    # A year at a time, each request after a pause. Readings flagged Missing become gaps; the
    # rest are written as they came, and the window downloaded is noted, so the next run knows
    # the file covers it. The other quality flags are counted for the summary.
    downloads <- .rain_download_gauges(
      gauges, info, dl_from, dl_to, data_folder, record_file, earlier,
      chunks = reach.io::make_date_chunks,
      fetch = function(measure, from, to) {
        pause()
        reach.io::fetch_readings(measure, from, to)
      },
      say = say)
    data.table::fwrite(downloads, .rain_out(output_folder, "gauge_downloads.csv"))
  } else if (!identical(gauge_source, "files")) {
    stop("gauge_source must be \"hydrology_api\" or \"files\".", call. = FALSE)
  }

  # ---- The names of the series --------------------------------------------------------------

  # Thiessen weights may name a gauge by its WISKI ID: put its name in its place. The averages
  # the script builds have their names, so no gauge or other series may take one.
  names_checked <- .rain_series_names(gauges, thiessen_weights, rain_methods,
                                              names(other_rain_files))
  gauge_names <- names_checked$gauge_names
  thiessen_weights <- names_checked$thiessen_weights
  built_names <- .rain_built_names

  # The averages asked for that cannot be built, with the reason, for the summary and the report.
  skipped_methods <- character(0)
  skip_method <- function(name, reason) {
    if (name %in% rain_methods) skipped_methods[[name]] <<- reason
  }

  # ---- Read the files and put them on one time step ---------------------------------------

  inputs <- c(stats::setNames(as.character(gauges$file), gauge_names), other_rain_files)
  say("Reading %d rain gauges, %d other series, the flow and the evaporation",
      length(gauge_names),
      length(other_rain_files))
  # Each series against the period: one that starts late or ends early is padded with gaps.
  # A day's slack at the start and two at the end, so a file that stops at 23:45 on the last day
  # is not flagged. Every series on the same steps over the period (the end is the start of the
  # last step), then each in its own units: flow in m3/s, evaporation and rain in mm per step.
  # G: the gauges' rain, one column per gauge, one row per step.
  on_one_step <- .rain_on_one_step(inputs, gauge_names, data_folder, flow_file,
                                           pet_file, period_from, period_to, step_hours,
                                           downloaded = !is.null(downloads))
  raw <- on_one_step$raw
  grid <- on_one_step$grid
  flow <- on_one_step$flow
  pe <- on_one_step$pe
  G <- on_one_step$G
  from_t <- as.POSIXct(period_from, tz = "UTC")
  to_t <- as.POSIXct(period_to, tz = "UTC")
  as_rain <- function(n) convert_units(grid[[n]], "mm_per_step", step_hours, "rain")

  # ---- The long-term average grid, and the gauges corrected to it ----------------------------

  have_positions <- !anyNA(gauges$x) && !anyNA(gauges$y)
  lta <- NULL
  corrections <- NULL
  if (!lta_correction %in% c("none", "relative", "absolute")) {
    stop("lta_correction must be \"none\", \"relative\" or \"absolute\".", call. = FALSE)
  }
  if (!identical(lta_correction, "none") && is.null(lta_rain_file)) {
    stop("lta_correction needs lta_rain_file, the long-term average grid.", call. = FALSE)
  }

  if (!is.null(lta_rain_file)) {
    if (is.null(boundary) || !have_positions) {
      stop("The long-term average grid needs the boundary and every gauge's position.",
           call. = FALSE)
    }
    if (!file.exists(here(lta_rain_file))) {
      stop("Cannot find ", here(lta_rain_file), ".", call. = FALSE)
    }
    # Only the cells around the catchment and the gauges, with a 3 km margin. Each gauge's
    # long-term average: the value of the grid cell it sits in.
    lta_read <- .rain_lta_gauges(here(lta_rain_file), boundary, gauges, gauge_names)
    lta <- lta_read$lta
    lta_gauges <- lta_read$lta_gauges
  }

  if (!identical(lta_correction, "none")) {
    # Each gauge's average year over the long record: its rain over the steps it has, scaled to
    # a year by the share of the record those steps cover. Under 70% of the record is too little
    # to trust: that gauge is left as measured.
    # The gauge's whole file, read above, not only the period compared. Relative: divided by the
    # median factor, so the network keeps its level. Absolute: as is.
    corrections <- .rain_lta_corrections(raw, gauge_names, lta_gauges, correction_from,
                                                 correction_to, lta_correction)
    data.table::fwrite(corrections, .rain_out(output_folder, "lta_corrections.csv"))
    say("Gauges corrected to the long-term average (%s): %s",
        lta_correction,
        paste(sprintf("%s x %.3f", corrections$gauge, corrections$factor), collapse = ", "))

    # Each gauge's column scaled by its factor: every series built below uses the corrected rain.
    G <- sweep(G, 2, corrections$factor, "*")
  }

  # ---- The catchment averages -------------------------------------------------------------------

  # A weighted average, renormalised over the gauges reporting at each step, as a weighting
  # method does when a gauge is missing: the weights of the missing gauges are shared among the
  # rest. A step with no weighted gauge reporting is missing.
  weighted_average <- function(w) .rain_weighted_average(G, w)

  # The grid over the catchment, for the multiquadric average and the Thiessen weights from the
  # geometry: each gauge's share of the cells inside the boundary that lie nearest to it.
  geometry_weights <- NULL
  if (!is.null(boundary) && have_positions) {
    # TRUE for the cells whose centres fall inside the boundary; for each cell inside, the
    # nearest gauge; each gauge's weight is its share of the cells.
    cells <- .rain_cell_grid(boundary, gauges, gauge_names, grid_spacing_m)
    cells_x <- cells$cells_x
    cells_y <- cells$cells_y
    cell_grid <- cells$cell_grid
    mask <- cells$mask
    inside_cells <- cells$inside_cells
    nearest <- cells$nearest
    geometry_weights <- cells$weights
  }

  # With no Thiessen weights given, those from the geometry stand in.
  # thiessen and equal use the gauges with a Thiessen weight; equal_all every gauge, built only
  # when some gauge has no weight (otherwise it would be the same as equal). Only the averages
  # asked for.
  weight_sets <- .rain_weight_sets(thiessen_weights, gauge_names, geometry_weights,
                                           rain_methods)
  thiessen_weights <- weight_sets$thiessen_weights
  thiessen_source <- weight_sets$thiessen_source
  weights <- weight_sets$weights
  for (n in names(weight_sets$skipped)) skip_method(n, weight_sets$skipped[[n]])
  built <- lapply(weights, weighted_average)

  # Multiquadric: a smooth surface through every gauge, inside the catchment or near it, averaged
  # over the cells inside the boundary (pdmS7's merge_rainfall()). Worked out on the wet steps
  # only: a step where every reporting gauge is dry has no rain anywhere.
  surface_methods <- c("idw", "multiquadric", "multiquadric_lta", "kriging", "ked_lta",
                       "multiquadric_h19", "ked_h19")
  # The kriging averages' standard errors, mm per step, by average.
  built_se <- list()
  if (is.null(boundary)) {
    for (m in surface_methods) skip_method(m, "it needs the catchment boundary")
  } else if (any(surface_methods %in% rain_methods)) {
    if (!have_positions) {
      stop("The multiquadric average needs every gauge's x and y in the gauges table.",
           call. = FALSE)
    }
    located <- data.frame(id = gauge_names, x = gauges$x, y = gauges$y)
    wet_steps <- which(rowSums(G > 0, na.rm = TRUE) > 0)
    # Dry steps are 0 where some gauge reports, missing where none does.
    dry_or_missing <- ifelse(rowSums(!is.na(G)) > 0, 0, NA_real_)

    # The multiquadric's shape parameter c is chosen by leaving out one gauge at a time; the
    # conditional merge uses the same c, so it is worked out for either.
    if (any(c("multiquadric", "multiquadric_h19") %in% rain_methods)) {
      say("Multiquadric average over the catchment")
      fit <- merge_rainfall(located,
                            G[wet_steps, , drop = FALSE],
                            cell_grid,
                            mask,
                            method = "multiquadric")
      multiquadric_c <- fit$c
      if ("multiquadric" %in% rain_methods) {
        built$multiquadric <- .rain_on_wet_steps(fit$rain, dry_or_missing, wet_steps)
      }
    }

    # Inverse distance weighting: each cell a mean of the gauges, weighted by 1 / distance^2.
    if ("idw" %in% rain_methods) {
      say("Inverse distance weighting over the catchment")
      fit_idw <- merge_rainfall(located,
                                G[wet_steps, , drop = FALSE],
                                cell_grid,
                                mask,
                                method = "idw")
      built$idw <- .rain_on_wet_steps(fit_idw$rain, dry_or_missing, wet_steps)
    }

    # Block kriging: a variogram fitted once to the gauges' wet steps (rain relative to each
    # step's mean), then the catchment average weighted to have the least error as a block, with
    # that error at every step. It needs three gauges or more to fit the variogram.
    if (any(c("kriging", "ked_lta", "ked_h19") %in% rain_methods)) {
      if (nrow(gauges) < 3) {
        skip_method("kriging", "it needs three gauges or more")
        skip_method("ked_lta", "it needs three gauges or more")
        skip_method("ked_h19", "it needs three gauges or more")
      } else {
        say("Variogram of the gauges' rain")
        rain_variogram <- rainfall_variogram(located, G)
        if ("kriging" %in% rain_methods) {
          say("Block kriging over the catchment")
          fit_k <- merge_rainfall(located,
                                  G[wet_steps, , drop = FALSE],
                                  cell_grid,
                                  mask,
                                  method = "kriging",
                                  variogram = rain_variogram)
          built$kriging <- .rain_on_wet_steps(fit_k$rain, dry_or_missing, wet_steps)
          built_se$kriging <- .rain_on_wet_steps(fit_k$se, dry_or_missing, wet_steps)
        }
      }
    }
  }

  # Multiquadric scaled by the long-term average: at each step, each gauge's rain as a share of
  # its long-term average, a multiquadric surface through those shares, and the surface times
  # the grid, averaged over the catchment. A storm then falls more heavily where it usually rains
  # more. The shares are kept in mm by scaling each gauge to the catchment's mean long-term
  # average L (z = g x L / L_gauge); with each cell weighted by its own long-term average, the
  # merge's weighted mean of the surface through z is then the mean of share times average. A
  # flat grid gives the plain multiquadric exactly.
  if (!is.null(lta)) {
    # The long-term average at every cell of the multiquadric's grid.
    lta_grid_cells <- .rain_lta_cells(lta, cells_x, cells_y, mask)
    lta_cells <- lta_grid_cells$cells
    lta_catchment <- lta_grid_cells$catchment
    if ("multiquadric_lta" %in% rain_methods) {
      say("Multiquadric scaled by the long-term average (catchment %.0f mm a year)",
          lta_catchment)
      scaled <- sweep(G, 2, lta_catchment / lta_gauges, "*")
      # The cells' weights are their long-term averages (0 outside the catchment).
      fit_lta <- merge_rainfall(located,
                                scaled[wet_steps, , drop = FALSE],
                                cell_grid,
                                ifelse(mask, lta_cells, 0),
                                method = "multiquadric")
      built$multiquadric_lta <- .rain_on_wet_steps(fit_lta$rain, dry_or_missing,
                                                           wet_steps)
      multiquadric_lta_c <- fit_lta$c
    }
    # Kriging with the long-term average as the drift: the gauges fitted around its pattern.
    if ("ked_lta" %in% rain_methods && exists("rain_variogram", inherits = FALSE)) {
      say("Kriging with the long-term average as the drift")
      fit_ked <- merge_rainfall(located,
                                G[wet_steps, , drop = FALSE],
                                cell_grid,
                                mask,
                                method = "ked",
                                variogram = rain_variogram,
                                drift = lta_cells,
                                drift_at_gauges = unname(lta_gauges))
      built$ked_lta <- .rain_on_wet_steps(fit_ked$rain, dry_or_missing, wet_steps)
      built_se$ked_lta <- .rain_on_wet_steps(fit_ked$se, dry_or_missing, wet_steps)
    }
  } else {
    skip_method("multiquadric_lta", "it needs lta_rain_file, the long-term average grid")
    skip_method("ked_lta", "it needs lta_rain_file, the long-term average grid")
  }

  # ---- H19 radar ------------------------------------------------------------------------------

  # The files' layouts first, from their headers alone: each layout's time stamp, units and grid
  # are checked, and each file gets the shift and factor that put it on the same footing (times
  # at the start of each step, depths in mm per step). Then the radar is read in a window around
  # the catchment and the gauges, one daily file at a time, and kept: a rerun with the same files
  # reads nothing.
  radar_at_gauges <- NULL
  radar_layouts <- NULL
  radar_processed <- NULL
  radar_bias <- NULL
  # The radar's catchment average on the record's steps, from the extracts or the daily files.
  h19_series <- NULL

  # Onto the record's steps: 15-minute radar summed into longer steps when step_hours is longer,
  # a step counting only when all its quarter hours are present.
  onto_grid <- function(v, time) .rain_onto_grid(v, time, grid$time, step_hours)

  # The quick way: the catchment average from the team's processed yearly extracts.
  if (!is.null(radar_processed_folder)) {
    if (is.null(radar_polygon_id)) {
      stop("Give radar_polygon_id, the catchment's polygon ID in Hyrad, with ",
           "radar_processed_folder.",
           call. = FALSE)
    }
    say("H19 radar from the processed extracts, polygon %s", radar_polygon_id)
    # To the last quarter hour of the last record step.
    radar_processed <- h19_processed(radar_processed_folder,
                                     radar_polygon_id,
                                     min(grid$time),
                                     max(grid$time) + 3600 * step_hours - 900)
    h19_series <- onto_grid(radar_processed$rain, radar_processed$time)
    say("  %.1f%% of 15-minute steps missing", 100 * mean(is.na(radar_processed$rain)))
  }

  # The slow way: the daily NetCDF files.
  if (!is.null(radar_folder)) {
    say("H19 radar")
    # Only the year folders of the record (and their month folders), not other folders beside
    # them; without year folders, the whole folder is searched.
    # The files of the record's days, by the date at the start of each name, with a day either
    # side; a file whose name holds no date is kept.
    radar_files <- .rain_radar_files(radar_folder, radar_pattern, grid$time)

    # The layouts, from a file a month, bisecting to each change.
    radar_layouts <- h19_layouts(radar_files)
    print(radar_layouts)
    data.table::fwrite(radar_layouts$layouts, .rain_out(output_folder, "radar_layouts.csv"))
    if (radar_scan_only) {
      # The scan ends the run: compare_rain() returns the layouts.
      return(structure(list(
        layouts = radar_layouts,
        message = paste("radar_scan_only is TRUE: layouts written to tables/radar_layouts.csv;",
                        "stopping here.")),
        class = "pdm_radar_layouts"))
    }
    bad <- radar_layouts$layouts[nzchar(radar_layouts$layouts$problems), ]
    if (nrow(bad)) {
      stop("H19 layout ",
           paste(sprintf("%d (%s to %s): %s",
                         bad$layout,
                         bad$first_day,
                         bad$last_day,
                         bad$problems),
                 collapse = "; "),
           ". See tables/radar_layouts.csv.",
           call. = FALSE)
    }

    have_boundary <- !is.null(boundary)
    if (!have_boundary && !have_positions) {
      stop("The radar needs the catchment boundary or the gauges' positions, to know where to ",
           "read.",
           call. = FALSE)
    }
    # The window read from each file: the catchment and the gauges, with a 3 km margin.
    px <- c(if (have_boundary) boundary$x, if (have_positions) gauges$x)
    py <- c(if (have_boundary) boundary$y, if (have_positions) gauges$y)
    extent <- c(min(px) - 3000, max(px) + 3000, min(py) - 3000, max(py) + 3000)

    # Multiquadric through the gauges and the radar (conditional merging): the multiquadric
    # surface through the gauges, plus the radar's own pattern between them (the radar field less
    # a multiquadric surface through the radar at the gauges), averaged over the catchment's
    # radar cells. Worked out step by step as the radar is read, at 15-minute steps.
    conditional <- "multiquadric_h19" %in% rain_methods && have_boundary && have_positions &&
      exists("multiquadric_c", inherits = FALSE) && step_hours == 0.25
    # Kriging with the radar as the drift: the gauges' variogram, and at each step the weights
    # that follow that step's radar pattern, from the same cells.
    want_ked <- "ked_h19" %in% rain_methods && have_boundary && have_positions &&
      exists("rain_variogram", inherits = FALSE) && step_hours == 0.25

    # The radar read from the daily files is kept for later runs: radar_extract.csv holds the
    # catchment average and the radar over each gauge; radar_cells.rds holds the radar in every
    # catchment cell and in each gauge's cell, which is all the conditional merge needs. A later
    # run with the same files and gauges reads none of the files again.
    cache <- .rain_out(output_folder, "radar_extract.csv")
    cache_files <- .rain_out(output_folder, "radar_extract_files.txt")
    cells_file <- .rain_out(output_folder, "radar_cells.rds")
    cached <- file.exists(cache) && file.exists(cache_files) &&
      identical(sort(readLines(cache_files)), sort(radar_files)) &&
      identical(setdiff(names(data.table::fread(cache, nrows = 0)), c("time", "h19", "h19_multiquadric")),
                paste0("radar_at_", gauge_names)) &&
      (!(conditional || want_ked) || file.exists(cells_file))

    if (cached) {
      say("  using the radar already extracted (%s)", basename(cache))
      extract <- data.table::fread(cache)
      extract$time <- as.POSIXct(extract$time, tz = "UTC")
    } else {
      # With the layouts, the reader moves each file's times to the start of their step and puts
      # its values in mm per step, by that file's own layout.
      h <- h19_radar(radar_files, extent, layouts = radar_layouts)
      # The 3 x 3 cells around each gauge: a gauge and the cell it sits in rarely line up. The
      # cell each gauge sits in, for the conditional merge. Every radar step: the catchment
      # average and the radar over each gauge, with the cells kept for the conditional merge. A
      # step missing more than a tenth of the catchment's cells is missing.
      say("  reading %d steps from %d files", length(h$time), length(radar_files))
      radar_read <- .rain_radar_read(h, if (have_boundary) boundary,
                                             if (have_positions) gauges, gauge_names)
      values <- radar_read$values
      keep_cells <- !is.null(radar_read$cells)

      # Files the reader could not use: their steps are missing, and they are listed.
      skipped <- h$skipped()
      if (nrow(skipped)) {
        data.table::fwrite(skipped, .rain_out(output_folder, "radar_skipped_files.csv"))
        say("  %d radar files could not be read and were skipped (their steps are missing): see",
            nrow(skipped))
        say("  radar_skipped_files.csv")
      }

      # Kept for the next run, with the list of files it came from.
      extract <- data.table(time = h$time, values)
      data.table::setnames(extract, c("time", "h19", paste0("radar_at_", gauge_names)))
      data.table::fwrite(extract[, time := format(time, "%Y-%m-%d %H:%M:%S", tz = "UTC")], cache)
      extract$time <- as.POSIXct(extract$time, tz = "UTC")
      if (keep_cells) saveRDS(radar_read$cells, cells_file)
      writeLines(radar_files, cache_files)
    }

    # The conditional merge, from the cells kept. It depends on the gauges' rain (and any
    # correction to it), their places and the multiquadric's c, so it is kept with a key made
    # of those, and worked out again from the cells, without reading the files, when they change.
    if (conditional) {
      merge_file <- .rain_out(output_folder, "radar_merge.csv")
      merge_key_file <- .rain_out(output_folder, "radar_merge_key.txt")
      merge_key <- .rain_merge_key(gauge_names, gauges, G,
                                           format(multiquadric_c, digits = 12), grid$time,
                                           readLines(cache_files))
      reuse <- file.exists(merge_file) && file.exists(merge_key_file) &&
        identical(paste(readLines(merge_key_file), collapse = "|"), merge_key)
      if (reuse) {
        say("  using the conditional merge already worked out (%s)", basename(merge_file))
        merged <- data.table::fread(merge_file)
        merged$time <- as.POSIXct(merged$time, tz = "UTC")
      } else {
        say("  conditional merge of the gauges and the radar")
        # One step's merge: missing without the gauges, or with radar missing over the catchment
        # or at a gauge; 0 when gauges and radar are all dry.
        merged <- .rain_conditional_merge(readRDS(cells_file), G, grid$time, located,
                                                  multiquadric_c)
        data.table::fwrite(merged[, .(time = format(time, "%Y-%m-%d %H:%M:%S", tz = "UTC"),
                          h19_multiquadric)],
               merge_file)
        writeLines(strsplit(merge_key, "|", fixed = TRUE)[[1]], merge_key_file)
      }
    }

    # Kriging with each step's radar as the drift, from the cells kept, in one pass: the parts of
    # the kriging system that depend only on the gauges' places are worked out once for each set
    # of gauges reporting, and the rest at every step. Kept like the conditional merge, with a key
    # of the gauges' rain, their places and the variogram.
    if (want_ked) {
      ked_file <- .rain_out(output_folder, "radar_ked.csv")
      ked_key_file <- .rain_out(output_folder, "radar_ked_key.txt")
      ked_key <- .rain_merge_key(
        gauge_names, gauges, G,
        format(unlist(rain_variogram[c("nugget", "partial_sill", "range")]), digits = 12),
        grid$time, readLines(cache_files))
      reuse_ked <- file.exists(ked_file) && file.exists(ked_key_file) &&
        identical(paste(readLines(ked_key_file), collapse = "|"), ked_key)
      if (reuse_ked) {
        say("  using the kriging with the radar already worked out (%s)", basename(ked_file))
        ked <- data.table::fread(ked_file)
        ked$time <- as.POSIXct(ked$time, tz = "UTC")
      } else {
        say("  kriging of the gauges with the radar as the drift")
        # A step needs the radar in every cell kept; with that, a step with every gauge dry is 0.
        ked <- .rain_ked_merge(readRDS(cells_file), G, grid$time, located, rain_variogram)
        data.table::fwrite(ked[, .(time = format(time, "%Y-%m-%d %H:%M:%S", tz = "UTC"),
                       h19_ked, h19_ked_se)],
               ked_file)
        writeLines(strsplit(ked_key, "|", fixed = TRUE)[[1]], ked_key_file)
      }
      built$ked_h19 <- onto_grid(ked$h19_ked, ked$time)
      built_se$ked_h19 <- onto_grid(ked$h19_ked_se, ked$time)
    }

    # The processed extract, where given, is the catchment average; the daily files then give
    # only the radar over each gauge.
    if (have_boundary && is.null(radar_processed)) {
      h19_series <- onto_grid(extract$h19, extract$time)
    }
    if (conditional) {
      built$multiquadric_h19 <- onto_grid(merged$h19_multiquadric, merged$time)
    }
    if (have_positions) {
      radar_at_gauges <- vapply(gauge_names, function(n) {
        onto_grid(extract[[paste0("radar_at_", n)]], extract$time)
      }, numeric(length(grid$time)))
    }
  }

  # The radar alone, when asked for.
  if (!is.null(h19_series) && "h19" %in% rain_methods) built$h19 <- h19_series

  # The radar with a mean-field bias correction: day by day, the radar over the catchment scaled
  # by the gauges' total over the radar's total at the gauges, over the steps where both have a
  # value. It keeps the radar's pattern and timing and takes its level from the gauges. A day
  # with under 1 mm of radar at the gauges keeps the radar as it is (too little to scale by), and
  # the factor is held within 0.2 to 5, so one day's mismatch cannot wipe out or blow up a storm.
  if ("h19_bias" %in% rain_methods && !is.null(h19_series) && !is.null(radar_at_gauges)) {
    say("H19 with a daily mean-field bias correction")
    bias <- .rain_bias_corrected(h19_series, G, radar_at_gauges, grid$time)
    radar_bias <- bias$table
    data.table::fwrite(radar_bias, .rain_out(output_folder, "radar_bias_factors.csv"))
    built$h19_bias <- bias$series
  }

  # The radar scaled to the gauges by a fixed factor for each month: the gauges' total over the
  # radar's, on days with at least 1 mm in both, each month blended with its neighbours so the
  # factor changes smoothly. Fixed factors need no gauge in real time and no wait for a day's
  # totals, so a forecasting system can apply them as they stand. Made at the gauges where the
  # daily files were read (the radar over each gauge against the gauge), otherwise on the
  # catchment against a gauge average.
  season_factors <- NULL
  factor_test <- NULL
  if ("h19_season" %in% rain_methods && !is.null(h19_series)) {
    pairing <- .rain_factor_pairs(G, radar_at_gauges, gauge_names, built, h19_series,
                                          grid$time, step_hours)
    factor_pairs <- pairing$pairs
    gauge_average <- pairing$gauge_average
    if (!is.null(factor_pairs) && nrow(factor_pairs)) {
      say("H19 scaled to the gauges month by month")
      season_factors <- radar_season_factors(factor_pairs)
      season_factors$made_from <- if (!is.null(radar_at_gauges)) {
        "the radar over each gauge against the gauge"
      } else {
        sprintf("the catchment radar against %s", gauge_average)
      }
      season_factors$period_from <- format(min(grid$time), "%Y-%m-%d")
      season_factors$period_to <- format(max(grid$time), "%Y-%m-%d")
      data.table::fwrite(season_factors, .rain_out(output_folder, "radar_season_factors.csv"))
      month_of <- as.integer(format(grid$time, "%m", tz = "UTC"))
      built$h19_season <- h19_series * season_factors$factor[month_of]
      # The factors on years they were not fitted to: alternate water years, each half's
      # factors applied to the other half. In sample, a factor always looks good.
      factor_test <- test_season_factors(factor_pairs, water_year_start = 10)
      if (!is.null(factor_test$scores)) {
        data.table::fwrite(cbind(factor_test$scores, verdict = factor_test$verdict),
               .rain_out(output_folder, "radar_season_factors_test.csv"))
        data.table::fwrite(factor_test$months, .rain_out(output_folder, "radar_season_factors_by_fold.csv"))
      }
      say("  out of sample: %s", factor_test$verdict)
    }
  }

  # The radar averages asked for that could not be built, and why.
  radar_given <- !is.null(radar_folder) || !is.null(radar_processed_folder)
  if (is.null(h19_series)) {
    skip_method("h19",
                if (radar_given) {
                  "it needs the catchment boundary"
                } else {
                  "it needs radar_folder or radar_processed_folder"
                })
  }
  if (is.null(built$h19_season)) {
    skip_method("h19_season",
                if (is.null(h19_series)) {
                  "it needs the radar over the catchment"
                } else {
                  "it needs days with rain in both the radar and the gauges"
                })
  }
  if ((is.null(h19_series) || is.null(radar_at_gauges)) && is.null(built$h19_bias)) {
    skip_method("h19_bias",
                "it needs radar_folder (the daily files), the boundary and the gauges' positions")
  }
  if (is.null(built$multiquadric_h19) && !"multiquadric_h19" %in% names(skipped_methods)) {
    skip_method("multiquadric_h19",
                if (is.null(radar_folder)) {
                  "it needs radar_folder, the daily H19 files"
                } else if (step_hours != 0.25) {
                  "it needs 15-minute data"
                } else {
                  "it needs the catchment boundary and the gauges' positions"
                })
  }

  if (is.null(built$ked_h19) && !"ked_h19" %in% names(skipped_methods)) {
    skip_method("ked_h19",
                if (is.null(radar_folder)) {
                  "it needs radar_folder, the daily H19 files"
                } else if (step_hours != 0.25) {
                  "it needs 15-minute data"
                } else {
                  "it needs the catchment boundary and the gauges' positions"
                })
  }

  # Write the averages out, ready for calibrate_site.R.
  dir.create(file.path(output_folder, "series"), showWarnings = FALSE)
  for (n in names(built)) {
    data.table::fwrite(data.table(time = format(grid$time, "%Y-%m-%d %H:%M:%S", tz = "UTC"),
                      value = round(built[[n]], 4)),
           file.path(output_folder, "series", paste0(n, ".csv")))
  }

  mget(intersect(.rain_stage_outputs$data, ls()), envir = environment())
}
