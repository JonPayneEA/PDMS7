# ============================================================ #
# Tool:         calibration_inputs
# Description:  The hand-off from the rain comparison to calibration: compare_rain() writes
#               handoff.yml in 1_rain (calibration_inputs.yml before pdmS7 0.72.0: the rain
#               series recommended, the rain error to start
#               from, the period judged and the warnings a calibration should carry), and
#               read_site_settings() reads it when site.yml names the comparison's folder
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-11-28
# Tier:         1
# Inputs:       The recommended series and their files; or a handoff.yml
# Outputs:      handoff.yml; or a pdm_calibration_inputs list, paths made absolute
# Dependencies: yaml
# ============================================================ #

#' Write the rain comparison's hand-off to calibration
#'
#' Writes the rain module's `handoff.yml`, which `read_site_settings()` reads when a site's
#' settings name the comparison's folder (`rain_comparison:`), or find `1_rain` beside them.
#' [compare_rain()] calls it at the end of every run; it is exported so the file can be written
#' from other work too. Before pdmS7 0.72.0 the file was called `calibration_inputs.yml`.
#'
#' @param path The file to write, normally `handoff.yml` in the comparison's output folder.
#' @param rain The recommended rain series, in order: a named character vector of files,
#'   relative to the folder `path` is in. The first is the one to calibrate on.
#' @param period The period the series were judged over: two dates, from (inclusive) and to
#'   (exclusive).
#' @param step_hours The series' time step, hours.
#' @param rain_error The typical error in a storm's rain to start from, as a fraction, or
#'   `NA` where none was worked out.
#' @param warnings What a calibration on these series should know, one sentence each.
#' @param made_by What wrote the file, recorded in it.
#' @param mask `NULL`, or periods a calibration on these series should leave out: a data frame
#'   of `from`, `to` (times, `to` inclusive) and `reason`, such as the events the first series
#'   missed and the flow off the applied rating.
#' @param rating_band `NULL`, or the rating's band for the peak tolerance: a data frame of `q`
#'   (m3/s), `lower` (a share, 0 or below) and `upper` (0 or above).
#' @param rating_band_source Where the band came from, recorded beside it.
#' @param rainfall_factor `NULL`, or the rainfall factor's decision from [fc_range()]: its
#'   `decision`, `range` (`NULL` when fixed), `reason` and `review`.
#' @param module `NULL`, or the module's record of its run, for [catchment_status()]: a list
#'   of `name`, `run`, `pdmS7`, `headline` and, optionally, `read` (the checksums of the
#'   hand-offs it read).
#' @return `path`, invisibly.
#' @export
#' @examples
#' f <- file.path(tempdir(), "handoff.yml")
#' write_calibration_inputs(f, c(thiessen = "series/thiessen.csv"),
#'                          period = c("2015-10-01", "2024-10-01"), step_hours = 0.25,
#'                          rain_error = 0.12)
#' cat(readLines(f), sep = "\n")
write_calibration_inputs <- function(path, rain, period, step_hours, rain_error = NA_real_,
                                     warnings = character(0), made_by = "pdmS7", mask = NULL,
                                     rating_band = NULL, rating_band_source = NULL,
                                     rainfall_factor = NULL, module = NULL) {
  .check(is.character(path) && length(path) == 1 && nzchar(path), "path must be one file")
  .check(is.character(rain) && length(rain) >= 1 && !is.null(names(rain)) &&
           all(nzchar(names(rain))) && !anyNA(rain) && !anyDuplicated(names(rain)),
         "rain must be a named character vector of files, one name a series")
  .check(length(period) == 2 && all(!is.na(as.POSIXct(as.character(period), tz = "UTC",
                                                       optional = TRUE))),
         "period must be two dates, from then to")
  .check(.scalar(step_hours, 0, strict = TRUE), "step_hours must be a number above 0")
  .check(length(rain_error) == 1 && (is.na(rain_error) || .scalar(rain_error, 0, 1)),
         "rain_error must be a fraction between 0 and 1, or NA")
  .check(is.character(warnings), "warnings must be text")
  .check(is.null(mask) || (is.data.frame(mask) && all(c("from", "to", "reason") %in% names(mask))),
         "mask must be a data frame of from, to and reason")
  .check(is.null(rating_band) ||
           (is.data.frame(rating_band) && all(c("q", "lower", "upper") %in% names(rating_band))),
         "rating_band must be a data frame of q, lower and upper")
  .check(is.null(module) || (is.list(module) && is.character(module$name)),
         "module must be NULL or a module's record, a list with its name")
  stamp <- function(x) {
    if (inherits(x, "POSIXct")) format(x, "%Y-%m-%d %H:%M", tz = "UTC") else as.character(x)
  }
  out <- list(
    module = module,
    made_by = as.character(made_by),
    made_on = format(Sys.Date()),
    period = as.character(period),
    step_hours = step_hours,
    rain = as.list(rain),
    rain_error = if (is.na(rain_error)) NULL else rain_error,
    warnings = as.list(unname(warnings)))
  if (!is.null(mask) && nrow(mask)) {
    out$mask <- lapply(seq_len(nrow(mask)), function(i) {
      list(from = stamp(mask$from[i]), to = stamp(mask$to[i]),
           reason = as.character(mask$reason[i]))
    })
  }
  if (!is.null(rainfall_factor)) {
    .check(is.list(rainfall_factor) && is.character(rainfall_factor$decision),
           "rainfall_factor must be the result of fc_range()")
    out$rainfall_factor <- list(decision = rainfall_factor$decision,
                                range = if (!is.null(rainfall_factor$range)) {
                                  as.numeric(rainfall_factor$range)
                                },
                                reason = as.character(rainfall_factor$reason),
                                review = isTRUE(rainfall_factor$review))
  }
  if (!is.null(rating_band) && nrow(rating_band)) {
    out$rating_band <- list(source = as.character(rating_band_source %||% "not recorded"),
                            q = as.numeric(rating_band$q),
                            lower = as.numeric(rating_band$lower),
                            upper = as.numeric(rating_band$upper))
  }
  header <- c(
    "# The rain comparison's hand-off to calibration, written by compare_rain().",
    "# A site.yml beside this folder (in the catchment's folder), or naming it",
    "# (rain_comparison: ...), takes its rain from here: the first series calibrates, the",
    "# others are compared. Paths are relative to this file's folder. Edit rain.yml and run",
    "# the comparison again rather than this file.")
  tmp <- tempfile(fileext = ".yml")
  writeLines(c(header, yaml::as.yaml(out, indent.mapping.sequence = TRUE)), tmp)
  ok <- file.copy(tmp, path, overwrite = TRUE)
  unlink(tmp)
  .check(ok, paste("Could not write", path))
  invisible(path)
}

#' Read the rain comparison's hand-off to calibration
#'
#' Reads the rain module's `handoff.yml`, as [write_calibration_inputs()] writes it, and checks
#' that every rain file it names is there. `read_site_settings()` calls it when a site's
#' settings name the comparison's folder. A folder from before pdmS7 0.72.0, with
#' `calibration_inputs.yml` in place of `handoff.yml`, is read the same way.
#'
#' @param x The file, or the folder it is in (the comparison's output folder, such as a
#'   catchment's `1_rain`).
#' @return A `pdm_calibration_inputs` list: `file`, `module` (the run's record, or `NULL`),
#'   `made_by`, `made_on`, `period`,
#'   `step_hours`, `rain` (a named list of absolute paths, the first to calibrate on),
#'   `rain_error` (`NA` if none), `warnings` (text, possibly empty), `mask` (a data frame of
#'   `from`, `to` and `reason`, or `NULL`), `rating_band` (a data frame of `q`, `lower` and
#'   `upper`, or `NULL`), `rating_band_source` and `rainfall_factor` (the decision from
#'   [fc_range()], or `NULL`).
#' @export
#' @examples
#' folder <- file.path(tempdir(), "My_River", "1_rain")
#' dir.create(file.path(folder, "series"), recursive = TRUE, showWarnings = FALSE)
#' writeLines("time,value", file.path(folder, "series", "thiessen.csv"))
#' write_calibration_inputs(file.path(folder, "handoff.yml"),
#'                          c(thiessen = "series/thiessen.csv"),
#'                          period = c("2015-10-01", "2024-10-01"), step_hours = 0.25)
#' read_calibration_inputs(folder)
read_calibration_inputs <- function(x) {
  .check(is.character(x) && length(x) == 1 && nzchar(x), "x must be one file or folder")
  file <- if (dir.exists(x)) {
    # handoff.yml since pdmS7 0.72.0; calibration_inputs.yml in a folder written before.
    candidates <- file.path(x, c("handoff.yml", "calibration_inputs.yml"))
    c(candidates[file.exists(candidates)], candidates[1])[1]
  } else {
    x
  }
  .check(file.exists(file),
         paste0("No handoff.yml at ", file, ": run compare_rain() to write it, or give the ",
                "folder it wrote"))
  raw <- yaml::read_yaml(file)
  home <- dirname(normalizePath(file))
  .check(is.list(raw) && is.list(raw$rain) && length(raw$rain) >= 1 && !is.null(names(raw$rain)),
         paste(file, "names no rain series"))
  absolute <- function(p) grepl("^(/|~|[A-Za-z]:|\\\\)", p)
  rain <- lapply(raw$rain, function(p) {
    p <- as.character(p)
    if (absolute(p)) path.expand(p) else file.path(home, p)
  })
  missing <- names(rain)[!file.exists(unlist(rain))]
  .check(!length(missing),
         paste0("The rain comparison's files are missing for ", paste(missing, collapse = ", "),
                ", in ", home, ": run compare_rain.R again"))
  step <- suppressWarnings(as.numeric(raw$step_hours))
  .check(length(step) == 1 && is.finite(step) && step > 0, paste(file, "gives no step_hours"))
  structure(list(file = normalizePath(file),
                 module = raw$module,
                 made_by = as.character(if (is.null(raw$made_by)) "" else raw$made_by),
                 made_on = as.character(if (is.null(raw$made_on)) "" else raw$made_on),
                 period = as.character(unlist(raw$period)),
                 step_hours = step,
                 rain = rain,
                 rain_error = if (is.numeric(raw$rain_error)) raw$rain_error else NA_real_,
                 warnings = as.character(unlist(raw$warnings)),
                 mask = if (length(raw$mask)) {
                   data.frame(from = vapply(raw$mask, function(m) as.character(m$from), ""),
                              to = vapply(raw$mask, function(m) as.character(m$to), ""),
                              reason = vapply(raw$mask, function(m) as.character(m$reason), ""))
                 },
                 rating_band = if (length(raw$rating_band$q)) {
                   data.frame(q = as.numeric(unlist(raw$rating_band$q)),
                              lower = as.numeric(unlist(raw$rating_band$lower)),
                              upper = as.numeric(unlist(raw$rating_band$upper)))
                 },
                 rating_band_source = as.character(raw$rating_band$source %||% ""),
                 rainfall_factor = if (!is.null(raw$rainfall_factor)) {
                   list(decision = as.character(raw$rainfall_factor$decision),
                        range = if (length(raw$rainfall_factor$range) == 2) {
                          as.numeric(unlist(raw$rainfall_factor$range))
                        },
                        reason = as.character(raw$rainfall_factor$reason %||% ""),
                        review = isTRUE(raw$rainfall_factor$review))
                 }),
            class = "pdm_calibration_inputs")
}

#' @export
print.pdm_calibration_inputs <- function(x, ...) {
  cat("Calibration inputs from ", x$file, " (", x$made_by, ", ", x$made_on, ")\n", sep = "")
  cat("  Period judged: ", paste(x$period, collapse = " to "), "; steps of ", x$step_hours,
      " h\n", sep = "")
  for (i in seq_along(x$rain)) {
    cat(sprintf("  Rain %-16s %s%s\n", paste0(names(x$rain)[i], ":"), basename(x$rain[[i]]),
                if (i == 1) " (calibrates)" else ""))
  }
  if (is.finite(x$rain_error)) cat("  Rain error: ", x$rain_error, "\n", sep = "")
  if (!is.null(x$mask)) cat("  Mask: ", nrow(x$mask), " periods to leave out\n", sep = "")
  if (!is.null(x$rainfall_factor)) {
    cat("  Rainfall factor: ", x$rainfall_factor$decision,
        if (!is.null(x$rainfall_factor$range)) {
          sprintf(" over %.3f to %.3f", x$rainfall_factor$range[1], x$rainfall_factor$range[2])
        },
        if (x$rainfall_factor$review) " (for review)", "\n", sep = "")
  }
  if (!is.null(x$rating_band)) {
    cat("  Rating band: ", nrow(x$rating_band), " flows, from ", x$rating_band_source, "\n",
        sep = "")
  }
  if (length(x$warnings)) {
    cat("  Warnings:\n")
    cat(paste0("    - ", x$warnings), sep = "\n")
  } else {
    cat("  No warnings.\n")
  }
  invisible(x)
}
