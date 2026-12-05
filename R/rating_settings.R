# ============================================================ #
# Tool:         rating_settings
# Description:  Reads and checks the settings for reviewing a flow station's rating, the
#               YAML file review_rating() runs from (catchment-layout-design.md, 2_rating)
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-12-05
# Tier:         1
# Inputs:       A settings file like inst/examples/rating.yml, a folder holding one, or
#               settings already read
# Outputs:      A checked, flat list of class pdm_rating_settings, one element a setting
# Dependencies: yaml
# ============================================================ #

# The settings review_rating() reads, with their defaults, in the order the template gives
# them. The template, inst/examples/rating.yml, holds the same defaults; a test keeps the two
# in step.
.rating_defaults <- function() {
  list(
    data_folder = "data", output_folder = "2_rating", flow_file = "flow.csv",
    step_hours = 0.25, period_from = NULL, period_to = NULL,
    stage_file = NULL, flow_station_wiski = NULL, top_stage_m = NULL,
    bankfull_stage_m = NULL, stage_uncertainty_m = 0.005,
    gaugings_file = NULL, gauging_station_id = NULL, ratings_file = NULL,
    rating_station_id = NULL,
    rain_file = NULL, dry_hours = 48, dry_rain_mm = 0.5,
    candidate_rating = "auto", candidate_boot = 500, gauging_uncertainty = NULL,
    gauging_group = NULL)
}

# The rating's keys rain.yml took until 0.74.0; read_rain_settings() refuses them, naming
# rating.yml.
.rating_keys_in_rain <- c("stage_file", "flow_station_wiski", "top_stage_m", "bankfull_stage_m",
                          "stage_uncertainty_m", "gaugings_file", "gauging_station_id",
                          "ratings_file", "rating_station_id", "dry_hours", "dry_rain_mm",
                          "candidate_rating", "candidate_boot", "gauging_uncertainty",
                          "gauging_group")

#' Read the settings for reviewing a rating
#'
#' Reads a settings file like the one in `system.file("examples", "rating.yml", package =
#' "pdmS7")`, checks it and fills in the defaults, for [review_rating()]. A catchment's
#' folder stands for the `rating.yml` in it.
#'
#' Each key in the file is the name of a setting. The file groups them for reading (`files`,
#' `stage`, `gaugings`, `dry_weather`, `candidate`), but a key may sit in any group or at the
#' top level; a key the module does not know is an error naming it. A key left out takes its
#' default.
#'
#' The folders (`data_folder`, `output_folder`) are made absolute from the folder the
#' settings file is in. File names stay as given: they are found in `data_folder`. Every
#' problem found is reported at once.
#'
#' @param x The path to a settings file, a folder holding `rating.yml`, or settings already
#'   read (checked again, so changes made in R are checked too).
#' @return A flat list of class `pdm_rating_settings`, one element a setting. A setting left
#'   empty is `NULL`. The attributes `file` and `mtime` say where the settings came from and
#'   when that file was last changed.
#' @seealso [review_rating()], [read_rain_settings()]
#' @export
#' @examples
#' s <- read_rating_settings(system.file("examples", "rating.yml", package = "pdmS7"))
#' s$candidate_rating
read_rating_settings <- function(x) {
  if (inherits(x, "pdm_rating_settings")) {
    file <- attr(x, "file")
    return(.check_rating_settings(unclass(x), file, attr(x, "mtime"),
                                  home = if (!is.null(file)) dirname(file)))
  }
  if (is.character(x) && length(x) == 1 && dir.exists(x)) x <- file.path(x, "rating.yml")
  .check(is.character(x) && length(x) == 1 && file.exists(x),
         "x must be the path to a settings file that exists, or a folder holding rating.yml")
  flat <- .read_flat_yaml(x, names(.rating_defaults()), "rating.yml")
  path <- normalizePath(x)
  .check_rating_settings(flat, path, file.mtime(path), home = dirname(path))
}

# Fills the defaults, checks every value, collecting the problems before stopping, and makes
# the folders absolute from home when it is given.
.check_rating_settings <- function(s, file, mtime, home) {
  problems <- character(0)
  fail <- function(...) problems <<- c(problems, paste0(...))
  defaults <- .rating_defaults()
  for (key in setdiff(names(defaults), names(s))) s[key] <- list(defaults[[key]])
  extra <- setdiff(names(s), names(defaults))
  if (length(extra)) fail("Settings the module does not know: ", paste(extra, collapse = ", "))
  s <- s[c(names(defaults), extra)]
  empty <- function(v) is.null(v) || (is.list(v) && !length(v) && !is.data.frame(v))
  one <- function(key, type, nullable = FALSE, check = NULL, advice = "") {
    v <- s[[key]]
    if (empty(v)) {
      if (!nullable) fail(key, " must be given: ", advice, ".")
      s[key] <<- list(NULL)
      return(invisible())
    }
    ok <- length(v) == 1 && !is.list(v)
    if (ok) {
      v <- switch(type,
                  number = if (is.numeric(v)) as.numeric(v),
                  text = if (is.character(v) || is.numeric(v)) {
                    if (is.numeric(v)) format(v, scientific = FALSE, trim = TRUE) else v
                  })
      ok <- !is.null(v) && !is.na(v) && (is.null(check) || isTRUE(check(v)))
    }
    if (!ok) fail(key, " must be ", advice, ".") else s[[key]] <<- v
  }
  positive <- function(x) is.finite(x) && x > 0
  for (key in c("data_folder", "output_folder")) one(key, "text", advice = "a folder")
  one("flow_file", "text", advice = "a file name in data_folder")
  one("step_hours", "number", check = function(x) positive(x) && x <= 24,
      advice = "the time step in hours: 0.25 for 15-minute data")
  for (key in c("period_from", "period_to")) {
    one(key, "text", nullable = TRUE, advice = "a date, such as \"2015-10-01\", or null")
    v <- s[[key]]
    if (is.character(v) && is.na(as.POSIXct(v, tz = "UTC", optional = TRUE))) {
      fail(key, " must be a date, such as \"2015-10-01\", not ", v, ".")
    }
  }
  if (is.character(s$period_from) && is.character(s$period_to)) {
    a <- as.POSIXct(s$period_from, tz = "UTC", optional = TRUE)
    b <- as.POSIXct(s$period_to, tz = "UTC", optional = TRUE)
    if (!is.na(a) && !is.na(b) && a >= b) fail("period_from must come before period_to.")
  }
  for (key in c("stage_file", "flow_station_wiski", "gauging_station_id",
                "rating_station_id", "gauging_group")) {
    one(key, "text", nullable = TRUE, advice = "a name, or null")
  }
  one("rain_file", "text", nullable = TRUE, advice = "a file name in data_folder, or null")
  # The gaugings and the ratings may be data frames, set in R after reading the file.
  for (key in c("gaugings_file", "ratings_file")) {
    if (!is.data.frame(s[[key]])) {
      one(key, "text", nullable = TRUE,
          advice = "a file name in data_folder, a data frame, or null")
    }
  }
  for (key in c("top_stage_m", "bankfull_stage_m")) {
    one(key, "number", nullable = TRUE, check = is.finite, advice = "a stage in m, or null")
  }
  one("stage_uncertainty_m", "number", check = function(x) is.finite(x) && x >= 0,
      advice = "a stage error in m, 0 or more")
  one("dry_hours", "number", check = positive, advice = "a number of hours above 0")
  one("dry_rain_mm", "number", check = function(x) is.finite(x) && x >= 0,
      advice = "a depth in mm, 0 or more")
  one("candidate_rating", "text", check = function(x) x %in% c("auto", "always", "never"),
      advice = "auto, always or never")
  one("candidate_boot", "number", check = function(x) x == 0 || (x >= 100 && x == round(x)),
      advice = "a whole number of draws, 100 or more, or 0 for no band")
  one("gauging_uncertainty", "number", nullable = TRUE,
      check = function(x) is.finite(x) && x > 0 && x <= 0.5,
      advice = "a fraction above 0 and up to 0.5, such as 0.03, or null")
  if (length(problems)) {
    stop("The rating settings", if (!is.null(file)) paste0(" in ", file), " need fixing:\n",
         paste0("  - ", problems, collapse = "\n"), call. = FALSE)
  }
  if (!is.null(home)) {
    absolute <- function(p) grepl("^(/|~|[A-Za-z]:|\\\\)", p)
    for (key in c("data_folder", "output_folder")) {
      if (!absolute(s[[key]])) s[[key]] <- file.path(home, s[[key]])
      s[[key]] <- path.expand(s[[key]])
    }
  }
  structure(s, class = "pdm_rating_settings", file = file, mtime = mtime)
}

#' @export
print.pdm_rating_settings <- function(x, ...) {
  v <- unclass(x)
  width <- max(nchar(names(v)))
  show <- function(e) {
    if (is.null(e)) return("(none)")
    if (is.data.frame(e)) return(sprintf("a data frame of %d rows", nrow(e)))
    paste(as.character(e), collapse = ", ")
  }
  cat("Rating settings", if (!is.null(attr(x, "file"))) paste0(" from ", attr(x, "file")),
      "\n", sep = "")
  for (key in names(v)) {
    cat("  ", formatC(key, width = -width), "  ", show(v[[key]]), "\n", sep = "")
  }
  invisible(x)
}
