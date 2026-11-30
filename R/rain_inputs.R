# ============================================================ #
# Tool:         rain_inputs
# Description:  The rain comparison's data in, as functions: the gauges found, looked up and
#               downloaded through reach.io (one request at a time, as the EA asks), and the
#               files read onto one time step. The calls to reach.io are passed in, so the
#               functions run and are tested without the network. Moved from
#               inst/scripts/compare_rain.R unchanged in what they do
#               (compare-rain-refactor-plan.md)
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-11-30
# Tier:         1
# Inputs:       Station lists and readings from reach.io; files in the data folder
# Outputs:      Gauge tables, files written to the data folder, series on one grid
# Dependencies: data.table
# ============================================================ #

# A gauge's name in the tables and plots: its station name made short and safe (lower case,
# underscores, never starting with a digit, and never the same as another's).
.rain_gauge_name <- function(label) {
  n <- gsub("^_+|_+$", "", gsub("[^a-z0-9]+", "_", tolower(label)))
  n <- ifelse(nzchar(n) & !grepl("^[0-9]", n), n, paste0("gauge_", n))
  make.unique(n, sep = "_")
}

# The 15-minute rain measure of each station in a reach.io::find_stations() result, the
# qualified one first where there are two.
.rain_measures <- function(found) {
  rain <- as.data.frame(found)[found$parameter %in% "rainfall" & found$period %in% "15min", ]
  rain <- rain[order(rain$notation, !grepl("qualified$", rain$measure_notation)), ]
  rain[!duplicated(rain$notation), ]
}

# The search radius, km: the boundary's farthest point from the centroid plus 10 km, rounded
# up, unless one is given. A fixed radius would miss gauges beyond the far end of a long
# catchment.
.rain_search_radius <- function(boundary, centroid, search_radius_km = NULL) {
  if (!is.null(search_radius_km)) return(search_radius_km)
  reach_km <- max(sqrt((boundary$x - centroid[["x"]])^2 +
                         (boundary$y - centroid[["y"]])^2)) / 1000
  ceiling(reach_km + 10)
}

# The gauges a search found, nearest the catchment first: each one's WISKI ID, label, name,
# position, whether inside the boundary, how far outside it and from the centroid, and its
# measure. Stations without a WISKI ID are left out, as gauges are chosen by it.
.rain_nearby <- function(rain, boundary, centroid) {
  rain <- rain[!is.na(rain$wiskiID) & nzchar(rain$wiskiID), ]
  if (!nrow(rain)) return(NULL)
  x <- as.numeric(rain$easting)
  y <- as.numeric(rain$northing)
  outside <- distance_to_boundary(x, y, boundary) / 1000
  nearby <- data.frame(
    wiski_id = rain$wiskiID,
    label = rain$label,
    name = .rain_gauge_name(rain$label),
    x = x,
    y = y,
    inside = outside == 0,
    km_outside = round(outside, 1),
    km_from_centroid = round(sqrt((x - centroid[["x"]])^2 + (y - centroid[["y"]])^2) / 1000, 1),
    measure = rain$measure_notation
  )
  nearby[order(nearby$km_outside, nearby$km_from_centroid), ]
}

# The gauges chosen, by WISKI ID: from the search's list where they are in it (`listed`),
# otherwise by `find(id)`, which returns the station's rain measures. Returns `info` (wiski_id,
# label, x, y, measure) and `gauges` (name, file, wiski_id, x, y), the same table as for gauge
# files of your own.
.rain_gauge_info <- function(ids, listed, find) {
  if (anyDuplicated(ids)) stop("gauge_ids lists a gauge twice.", call. = FALSE)
  info <- do.call(rbind, lapply(ids, function(id) {
    k <- match(id, listed$wiski_id)
    if (!is.na(k)) {
      return(data.frame(wiski_id = id, label = listed$label[k], x = as.numeric(listed$x[k]),
                        y = as.numeric(listed$y[k]), measure = listed$measure[k]))
    }
    rain <- find(id)
    if (!nrow(rain)) stop("No 15-minute rainfall at WISKI ID ", id, ".", call. = FALSE)
    data.frame(wiski_id = id, label = rain$label[1], x = as.numeric(rain$easting[1]),
               y = as.numeric(rain$northing[1]), measure = rain$measure_notation[1])
  }))
  gauges <- data.frame(name = .rain_gauge_name(info$label), file = paste0("rain_", ids, ".csv"),
                       wiski_id = ids, x = info$x, y = info$y)
  list(info = info, gauges = gauges)
}

# Each gauge's rain, downloaded for `dl_from` to `dl_to` unless its file in `data_folder`
# already covers that window: as `record_file` says it was downloaded for, or, with no record,
# when its readings span the window to within a day at the start and two at the end. A file
# downloaded is written whole (time, value), Missing readings as gaps, and the window noted in
# `record_file`. `chunks(from, to)` gives the requests' windows and `fetch(measure, from, to)`
# the readings, each request one at a time; `earlier` is the previous run's download table,
# whose counts a gauge already downloaded keeps. Returns the download table: gauge, wiski_id,
# label, readings, missing, the other quality flags counted, and file.
.rain_download_gauges <- function(gauges, info, dl_from, dl_to, data_folder, record_file,
                                  earlier, chunks, fetch, say = function(...) invisible()) {
  ids <- gauges$wiski_id
  record <- if (file.exists(record_file)) {
    data.table::fread(record_file, colClasses = "character")
  } else {
    data.table::data.table(wiski_id = character(0), from = character(0), to = character(0))
  }
  # The dates are ISO text, so they compare in order as text.
  covered <- function(i, path) {
    k <- match(ids[i], record$wiski_id)
    if (!is.na(k)) return(record$from[k] <= dl_from && record$to[k] >= dl_to)
    t <- as.POSIXct(data.table::fread(path, select = 1L)[[1]], tz = "UTC")
    min(t, na.rm = TRUE) <= as.POSIXct(dl_from, tz = "UTC") + 86400 &&
      max(t, na.rm = TRUE) >= as.POSIXct(dl_to, tz = "UTC") - 2 * 86400
  }
  do.call(rbind, lapply(seq_len(nrow(gauges)), function(i) {
    path <- file.path(data_folder, gauges$file[i])
    if (file.exists(path) && covered(i, path)) {
      say("  %s (%s): using %s, already downloaded", gauges$name[i], ids[i], basename(path))
      k <- match(ids[i], earlier$wiski_id)
      if (!is.na(k) && !is.na(suppressWarnings(as.integer(earlier$readings[k])))) {
        return(data.frame(gauge = gauges$name[i], wiski_id = ids[i], label = info$label[i],
                          readings = as.integer(earlier$readings[k]),
                          missing = as.integer(earlier$missing[k]), flags = earlier$flags[k],
                          file = basename(path)))
      }
      return(data.frame(gauge = gauges$name[i], wiski_id = ids[i], label = info$label[i],
                        readings = NA, missing = NA, flags = NA, file = basename(path)))
    }
    windows <- chunks(dl_from, dl_to)
    say("  %s (%s, %s): downloading %d year%s", gauges$name[i], ids[i], info$label[i],
        nrow(windows), if (nrow(windows) == 1) "" else "s")
    readings <- data.table::rbindlist(lapply(seq_len(nrow(windows)), function(k) {
      fetch(info$measure[i], windows$chunk_from[k], windows$chunk_to[k])
    }), fill = TRUE)
    if (!nrow(readings)) stop("No readings for ", ids[i], " in the dates asked.", call. = FALSE)
    value <- as.numeric(readings$value)
    quality <- if ("quality" %in% names(readings)) readings$quality else rep(NA, nrow(readings))
    value[quality %in% "Missing"] <- NA
    data.table::fwrite(data.table::data.table(time = format(readings$dateTime,
                                                            "%Y-%m-%d %H:%M:%S", tz = "UTC"),
                                              value = value),
                       path)
    record <<- rbind(record[record$wiski_id != ids[i]],
                     data.table::data.table(wiski_id = ids[i], from = dl_from, to = dl_to))
    data.table::fwrite(record, record_file)
    flagged <- table(quality[!quality %in% c("Good", "Missing", NA)])
    data.frame(gauge = gauges$name[i], wiski_id = ids[i], label = info$label[i],
               readings = nrow(readings), missing = sum(is.na(value)),
               flags = if (length(flagged)) {
                 paste(sprintf("%s %d", names(flagged), as.integer(flagged)), collapse = ", ")
               } else "none",
               file = basename(path))
  }))
}

# The averages the rain comparison builds, by name: no gauge or other series may take one.
.rain_built_names <- c("thiessen", "equal", "equal_all", "idw", "multiquadric",
                       "multiquadric_lta", "kriging", "ked_lta", "h19", "h19_bias", "h19_season",
                       "multiquadric_h19", "ked_h19")

# The names of the series checked: the averages asked for must be ones the comparison builds,
# the gauges and other series must have names of their own, and the Thiessen weights must name
# gauges in use, by name or by WISKI ID. Returns `gauge_names` and `thiessen_weights`, each
# weight named by its gauge.
.rain_series_names <- function(gauges, thiessen_weights, rain_methods, other_names) {
  gauge_names <- as.character(gauges$name)
  if (length(thiessen_weights) && !is.null(gauges$wiski_id)) {
    by_id <- match(names(thiessen_weights), gauges$wiski_id)
    names(thiessen_weights)[!is.na(by_id)] <- gauge_names[by_id[!is.na(by_id)]]
  }
  unknown_methods <- setdiff(rain_methods, .rain_built_names)
  if (length(unknown_methods)) {
    stop("rain_methods names averages the script cannot build: ", toString(unknown_methods),
         ". The averages it can build: ", toString(.rain_built_names), ".", call. = FALSE)
  }
  clash <- intersect(c(gauge_names, other_names), .rain_built_names)
  if (length(clash) || anyDuplicated(c(gauge_names, other_names))) {
    stop("Give each gauge and other series a name of its own, not one of ",
         toString(.rain_built_names), ".", call. = FALSE)
  }
  if (length(setdiff(names(thiessen_weights), gauge_names))) {
    in_use <- if (is.null(gauges$wiski_id)) {
      gauge_names
    } else {
      sprintf("%s (WISKI ID %s)", gauge_names, gauges$wiski_id)
    }
    stop("thiessen_weights names gauges not in use: ",
         toString(setdiff(names(thiessen_weights), gauge_names)),
         ". Name each gauge by its WISKI ID or its name here. The gauges in use: ",
         toString(in_use), call. = FALSE)
  }
  list(gauge_names = gauge_names, thiessen_weights = thiessen_weights)
}

# The files read and put on one time step over the period, from `period_from` (inclusive) to
# `period_to` (exclusive): every series on the same steps, flow in m3/s, the evaporation in mm
# per step with its gaps interpolated, and each gauge's rain in mm per step, one column a
# gauge (`G`). A series that covers less than the period, with a day's slack at the start and
# two at the end, is padded with gaps and warned of; `downloaded` adds, for a gauge, how to
# download it again. `inputs` names each rain file by its series. Returns `raw` (each file as
# read), `grid`, `flow`, `pe` and `G`.
.rain_on_one_step <- function(inputs, gauge_names, data_folder, flow_file, pet_file,
                              period_from, period_to, step_hours, downloaded = FALSE) {
  here <- function(f) file.path(data_folder, f)
  missing_files <- inputs[!file.exists(here(inputs))]
  if (length(missing_files)) {
    stop("Cannot find ", toString(here(missing_files)), ".", call. = FALSE)
  }
  raw <- c(list(flow = read_hydro_series(here(flow_file)),
                pe = read_hydro_series(here(pet_file))),
           lapply(inputs, function(f) read_hydro_series(here(f))))
  from_t <- as.POSIXct(period_from, tz = "UTC")
  to_t <- as.POSIXct(period_to, tz = "UTC")
  if (is.na(from_t) || is.na(to_t) || from_t >= to_t) {
    stop("period_from and period_to must be dates, the first before the second.",
         call. = FALSE)
  }
  for (n in names(raw)) {
    span <- range(raw[[n]]$time[is.finite(raw[[n]]$value)])
    if (span[1] > from_t + 86400 || span[2] < to_t - 2 * 86400) {
      warning(sprintf(paste("%s covers %s to %s only, not the whole period %s to %s: the rest",
                            "is gaps.%s"),
                      n, format(span[1], "%Y-%m-%d"), format(span[2], "%Y-%m-%d"),
                      period_from, period_to,
                      if (n %in% gauge_names && downloaded) {
                        " Delete its file to download it again for the period."
                      } else ""),
              call. = FALSE)
    }
  }
  grid <- do.call(align_series, c(raw, list(dt = step_hours, start = from_t,
                                            end = to_t - 3600 * step_hours)))
  flow <- convert_units(grid$flow, "auto", step_hours, "flow")
  pe <- fill_gaps(convert_units(grid$pe, "mm_per_step", step_hours, "pet"), "interpolate",
                  grid$time, "pe")
  as_rain <- function(n) convert_units(grid[[n]], "mm_per_step", step_hours, "rain")
  G <- vapply(gauge_names, as_rain, numeric(length(grid$time)))
  if (is.null(dim(G))) G <- matrix(G, ncol = 1, dimnames = list(NULL, gauge_names))
  list(raw = raw, grid = grid, flow = flow, pe = pe, G = G)
}

# The long-term average grid around the catchment and the gauges (a 3 km margin), and each
# gauge's value: the cell it sits in. Stops if a gauge falls where the grid has no value.
.rain_lta_gauges <- function(path, boundary, gauges, gauge_names) {
  lta <- read_lta_grid(path, extent = c(range(c(boundary$x, gauges$x)) + c(-3000, 3000),
                                        range(c(boundary$y, gauges$y)) + c(-3000, 3000)))
  lta_gauges <- stats::setNames(lta_at(lta, gauges$x, gauges$y), gauge_names)
  if (anyNA(lta_gauges)) {
    stop("The long-term average grid has no value at ",
         toString(gauge_names[is.na(lta_gauges)]), ".", call. = FALSE)
  }
  list(lta = lta, lta_gauges = lta_gauges)
}

# Each gauge's factor onto the long-term average: its average year over the long record,
# `correction_from` to `correction_to` (its rain over the steps it has, scaled to a year by the
# share of the record they cover), against its cell's long-term average. Under 70% of the
# record is too little to trust: that gauge keeps a factor of 1, with a warning. "relative"
# divides each factor by their median, so the network keeps its level; "absolute" leaves them.
# `raw` holds each gauge's whole file (time, value), by name.
.rain_lta_corrections <- function(raw, gauge_names, lta_gauges, correction_from, correction_to,
                                  lta_correction) {
  c_from <- as.POSIXct(correction_from, tz = "UTC")
  c_to <- as.POSIXct(correction_to, tz = "UTC")
  corrections <- do.call(rbind, lapply(gauge_names, function(n) {
    d <- raw[[n]]
    k <- d$time >= c_from & d$time < c_to & is.finite(d$value)
    step_h <- stats::median(as.numeric(diff(d$time), units = "hours"))
    cover <- sum(k) * step_h / as.numeric(difftime(c_to, c_from, units = "hours"))
    # 8766 hours: a year of 365.25 days.
    mean_year <- if (cover > 0) sum(d$value[k]) / (sum(k) * step_h / 8766) else NA_real_
    data.frame(gauge = n,
               record_years = round(sum(k) * step_h / 8766, 1),
               coverage = round(cover, 3),
               mm_per_year = round(mean_year, 1),
               lta_mm_per_year = round(lta_gauges[[n]], 1),
               raw_factor = if (cover >= 0.7) lta_gauges[[n]] / mean_year else NA_real_)
  }))
  short <- corrections$gauge[is.na(corrections$raw_factor)]
  if (length(short)) {
    warning("Under 70% of the correction record for ", toString(short), ": left as measured.",
            call. = FALSE)
  }
  corrections$factor <- if (identical(lta_correction, "relative")) {
    corrections$raw_factor / stats::median(corrections$raw_factor, na.rm = TRUE)
  } else {
    corrections$raw_factor
  }
  corrections$factor[is.na(corrections$factor)] <- 1
  corrections$raw_factor <- round(corrections$raw_factor, 3)
  corrections$factor <- round(corrections$factor, 3)
  corrections
}
