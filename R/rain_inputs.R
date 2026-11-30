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
