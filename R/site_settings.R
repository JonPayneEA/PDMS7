# ============================================================ #
# Tool:         site_settings
# Description:  Reads and checks the settings for calibrating one site, the YAML file the
#               starter script inst/scripts/calibrate_site.R runs from, so a newcomer can load
#               it into R, look at it, change it and run the script on it
# Flode Module: standalone; target reach.hydro
# Author:       pdmS7 contributors
# Created:      2026-11-24
# Modified:     2026-11-29 - the scoring settings shared with the batch; scoring_inputs()
#               2026-11-24 - First version
# Tier:         1
# Inputs:       A settings file like inst/examples/site.yml, or settings already read
# Outputs:      A checked list of class pdm_site_settings, every path made absolute
# Dependencies: yaml
# ============================================================ #

# Every key site.yml takes: the setting's name in R, and where it sits in the file. A key in
# the file that is not here is refused, so a misspelt key is never silently ignored.
.site_keys <- list(
  name = c("site", "name"),
  gauge = c("site", "gauge"),
  area_km2 = c("site", "area_km2"),
  step_hours = c("data", "step_hours"),
  folder = c("data", "folder"),
  flow = c("data", "flow"),
  pet = c("data", "pet"),
  rain = c("data", "rain"),
  snow = "snow",
  temperature = "temperature",
  calibration = "calibration",
  validation = "validation",
  output = "output",
  stop_after_checks = "stop_after_checks",
  effort = "effort",
  calibration_mode = "calibration_mode",
  rainfall_factor = "rainfall_factor",
  thresholds = "thresholds",
  highest_gauged_m3s = "highest_gauged_m3s",
  pdm_for_pcs_inp = "pdm_for_pcs_inp",
  previous_project = "previous_project",
  owner = "owner",
  steward = "steward",
  rain_gauges = c("data", "rain_gauges"),
  rain_error = "rain_error",
  regional_results = "regional_results",
  bayes_generations = "bayes_generations",
  rain_comparison = "rain_comparison",
  forecast_use = "forecast_use",
  peak_tolerance = "peak_tolerance",
  peak_tolerance_cap = "peak_tolerance_cap",
  mask_quality = "mask_quality",
  mask_periods = "mask_periods",
  choices = "choices")

#' Read the settings for calibrating one site
#'
#' Reads a settings file like the one in `system.file("examples", "site.yml", package =
#' "pdmS7")`, checks it, fills in the defaults and makes every path absolute. Load the
#' settings into R, look at them, change any of them, then run the starter script, which
#' uses a `settings` object it finds in the session:
#'
#' ```r
#' settings <- read_site_settings("my_site.yml")
#' settings                       # what will be run
#' settings$effort <- "quick"     # change anything, as in the file
#' source(system.file("scripts", "calibrate_site.R", package = "pdmS7"))
#' ```
#'
#' Relative paths are taken from the folder the settings file is in; data files from the
#' `data: folder` under it. Every problem found is reported at once, not one at a time.
#'
#' With `rain_comparison:` naming the output folder of [compare_rain()], the rain comes from
#' its `handoff.yml`: the series it recommends, the first to calibrate on, and its rain error
#' unless `rain_error` is given. Give the rain that way or in `data: rain`, not both. In a
#' catchment's folder (see [new_catchment()]), a `site.yml` that gives neither takes the rain
#' from `1_rain` beside it, once the comparison has run there. Settings read again in R take
#' their rain from the comparison afresh.
#'
#' In a catchment's folder, `2_rating/handoff.yml` beside `site.yml` ([review_rating()])
#' gives `highest_gauged_m3s` when the file does not, and, when there is no rain comparison,
#' the rating's band for the peak tolerance and the flow off the curve to leave out. With a
#' rain comparison, those two come from its hand-off, which carries the rating's on.
#'
#' @param x The path to a settings file, or settings already read (checked again, so changes
#'   made in R are checked too).
#' @return A list of class `pdm_site_settings`: `name`, `gauge`, `area_km2`, `step_hours`,
#'   `flow`, `pet`, `rain` (a named list; the first calibrates), `snow`, `temperature`,
#'   `calibration`, `validation`, `output`, `stop_after_checks`, `effort`, `calibration_mode`,
#'   `rainfall_factor` (`NULL` when fixed, else the range to search), `thresholds` (a data
#'   frame or `NULL`), `highest_gauged_m3s`, `pdm_for_pcs_inp`, `previous_project`,
#'   `rain_gauges` (a named list of single-gauge files, or `NULL`), `rain_error` (the typical
#'   error in a storm's rain, as a fraction), `regional_results` (the CAMELS-GB bulk run's
#'   results file, or `NULL`), `bayes_generations` (the length of the Bayesian calibration
#'   that effort thorough runs), `owner`, `steward`, `rain_comparison` (the rain comparison's
#'   folder, or `NULL`), `calibration_inputs` (what [read_calibration_inputs()] read there, its
#'   warnings included, or `NULL`), `rain_from_comparison` and `rain_error_from_comparison`
#'   (whether the rain and its error came from there), `rating_review` (what
#'   `2_rating/handoff.yml` beside the file holds, read back, or `NULL`), `rating_mask` (its
#'   flow off the curve, used when there is no rain comparison), `highest_gauged_from_rating`
#'   (whether `highest_gauged_m3s` came from there), `forecast_use` (`"stage"`,
#'   `"hydrodynamic_rated"` or `"hydrodynamic_own"`), and `file` and `home`, where the
#'   settings came from.
#' @export
#' @examples
#' settings <- read_site_settings(system.file("examples", "site.yml", package = "pdmS7"))
#' settings$area_km2
read_site_settings <- function(x) {
  if (inherits(x, "pdm_site_settings")) {
    return(.check_site_settings(unclass(x), x$file, x$home))
  }
  .check(is.character(x) && length(x) == 1 && file.exists(x),
         "x must be the path to a settings file that exists")
  raw <- yaml::read_yaml(x)
  .check(is.list(raw), "The settings file holds no settings")
  # Each setting by its exact name: `$` would partial-match, so a missing data: rain would
  # read as data: rain_gauges.
  pick <- function(where) {
    v <- raw
    for (k in where) {
      if (!is.list(v)) return(NULL)
      v <- v[[k, exact = TRUE]]
    }
    v
  }
  unknown <- setdiff(names(raw), vapply(.site_keys, `[`, "", 1L))
  for (g in c("site", "data")) {
    inside <- vapply(Filter(function(w) w[1] == g, .site_keys), `[`, "", 2L)
    extra <- if (is.list(raw[[g, exact = TRUE]])) setdiff(names(raw[[g, exact = TRUE]]), inside)
    if (length(extra)) unknown <- c(unknown, paste0(g, ": ", extra))
  }
  .check(!length(unknown),
         paste0("Settings calibrate_site.R does not know: ", paste(unknown, collapse = ", "),
                ". Check the spelling against site.yml."))
  flat <- lapply(.site_keys, pick)
  path <- normalizePath(x)
  .check_site_settings(flat, path, dirname(path))
}

# Checks the settings, fills the defaults and resolves the paths. Collects every problem
# before stopping, so a newcomer fixes the file once.
.check_site_settings <- function(s, file, home) {
  problems <- character(0)
  missing_data <- FALSE
  fail <- function(...) problems <<- c(problems, paste0(...))
  or <- function(x, y) if (is.null(x) || (length(x) == 1 && is.na(x))) y else x
  absolute <- function(p) grepl("^(/|~|[A-Za-z]:|\\\\)", p)
  from <- function(p, base) if (absolute(p)) path.expand(p) else file.path(base, p)
  data_dir <- from(or(s$folder, "."), home)
  existing <- function(p, what, base = data_dir) {
    if (is.null(p) || !nzchar(p)) {
      fail("Give ", what, ".")
      return(NULL)
    }
    full <- from(p, base)
    if (!file.exists(full)) {
      fail("Cannot find ", what, " at ", full, ".")
      missing_data <<- TRUE
    }
    full
  }
  window <- function(w, what) {
    t <- if (length(w) == 2) {
      vapply(as.character(w), function(x) {
        as.numeric(as.POSIXct(x, tz = "UTC", optional = TRUE))
      }, numeric(1))
    }
    if (length(t) != 2 || anyNA(t) || t[1] >= t[2]) {
      fail(what, " must be two date-times, start then end, such as [\"2010-10-01\", ",
           "\"2019-09-30 23:45\"].")
      return(NULL)
    }
    as.character(w)
  }

  s$name <- as.character(or(s$name, "My site"))
  # The gauge's number is recorded with the calibration, which refuses an empty one: a site
  # without one is recorded as "not given" rather than failing after the checks.
  s$gauge <- as.character(or(s$gauge, ""))
  if (!nzchar(s$gauge)) s$gauge <- "not given"
  s$area_km2 <- suppressWarnings(as.numeric(or(s$area_km2, NA)))
  if (!is.finite(s$area_km2) || s$area_km2 <= 0) {
    fail("site: area_km2 must be the catchment area in km2, a number above 0.")
  }
  s$step_hours <- suppressWarnings(as.numeric(or(s$step_hours, 0.25)))
  if (!is.finite(s$step_hours) || s$step_hours <= 0 || s$step_hours > 24) {
    fail("data: step_hours must be the time step in hours: 0.25 for 15-minute data, 1 hourly.")
  }
  s$flow <- existing(s$flow, "a flow file (data: flow)")
  s$pet <- existing(s$pet, "a potential evaporation file (data: pet)")
  # The rain comparison's hand-off: its recommended series become the rain, the first to
  # calibrate on, and its rain error the one to start from unless rain_error is given.
  inputs <- NULL
  # In a catchment's folder, with no rain given either way, the rain comes from 1_rain beside
  # site.yml once compare_rain() has written its hand-off there.
  beside <- file.path(home, "1_rain")
  if (is.null(s$rain_comparison) && !length(s$rain) &&
      any(file.exists(file.path(beside, c("handoff.yml", "calibration_inputs.yml"))))) {
    s$rain_comparison <- beside
  }
  if (!is.null(s$rain_comparison)) {
    s$rain_comparison <- from(as.character(s$rain_comparison), home)
    inputs <- tryCatch(read_calibration_inputs(s$rain_comparison), error = function(e) {
      fail("rain_comparison: ", conditionMessage(e), ".")
      NULL
    })
  }
  if (!is.null(inputs)) {
    if (length(s$rain) && !isTRUE(s$rain_from_comparison)) {
      fail("Give the rain either in data: rain or by rain_comparison, not both: delete one.")
    } else {
      s$rain <- inputs$rain
      s$rain_from_comparison <- TRUE
    }
    if (is.null(s$rain_error) && is.finite(inputs$rain_error)) {
      s$rain_error <- inputs$rain_error
      s$rain_error_from_comparison <- TRUE
    }
    if (is.finite(s$step_hours) && abs(inputs$step_hours - s$step_hours) > 1e-9) {
      fail("rain_comparison: its rain is at ", inputs$step_hours, "-hour steps, the site's ",
           "data at ", s$step_hours, ": run the comparison at the site's step.")
    }
  }
  s$calibration_inputs <- inputs
  s$rain_from_comparison <- isTRUE(s$rain_from_comparison) && !is.null(inputs)
  s$rain_error_from_comparison <- isTRUE(s$rain_error_from_comparison) && !is.null(inputs)
  # In a catchment's folder, the rating module's hand-off beside site.yml (review_rating()):
  # the highest flow gauged, unless given; and, when the rain comparison gives none, the
  # rating's band and the flow off the curve to leave out.
  rating <- tryCatch(.rating_read_handoff(file.path(home, "2_rating")),
                     error = function(e) {
                       fail("2_rating/handoff.yml beside site.yml cannot be read: ",
                            conditionMessage(e), ".")
                       NULL
                     })
  s["rating_review"] <- list(rating)
  if (is.null(s$highest_gauged_m3s) && is.numeric(rating$handoff$gauged$highest_m3s)) {
    s$highest_gauged_m3s <- rating$handoff$gauged$highest_m3s
    s$highest_gauged_from_rating <- TRUE
  }
  s$highest_gauged_from_rating <- isTRUE(s$highest_gauged_from_rating)
  s$rating_mask <- if (is.null(inputs)) rating$mask
  s <- .scoring_settings(s, inputs, fail, band = rating$rating_band,
                         band_source = rating$rating_band_source)
  rain <- s$rain
  if (!is.null(rain) && !is.list(rain)) rain <- list(rain = rain)
  if (!length(rain)) {
    fail("Give a rain file (data: rain).")
  } else {
    labels <- names(rain)
    if (is.null(labels) || any(!nzchar(labels))) {
      fail("Name each rain file when giving several, such as thiessen: rain_thiessen.csv.")
      labels <- paste0("rain", seq_along(rain))
    }
    rain <- stats::setNames(lapply(seq_along(rain), function(i) {
      existing(rain[[i]], sprintf("the rain file '%s' (data: rain)", labels[i]))
    }), labels)
  }
  s$rain <- rain
  gauges <- s$rain_gauges
  if (length(gauges)) {
    if (!is.list(gauges) || is.null(names(gauges)) || any(!nzchar(names(gauges)))) {
      fail("Name each rain gauge file, such as rain_gauges: {Gauge A: gauge_a.csv}.")
    } else {
      gauges <- stats::setNames(lapply(names(gauges), function(n) {
        existing(gauges[[n]], sprintf("the rain gauge file '%s' (data: rain_gauges)", n))
      }), names(gauges))
    }
  }
  s$rain_gauges <- if (length(gauges)) gauges
  s$rain_error <- suppressWarnings(as.numeric(or(s$rain_error, 0.15)))
  if (length(s$rain_error) != 1 || !is.finite(s$rain_error) || s$rain_error <= 0 ||
      s$rain_error >= 1) {
    fail("rain_error must be the typical error in a storm's rain, as a fraction: 0.15 for 15%.")
  }
  s$snow <- isTRUE(s$snow)
  s$temperature <- if (s$snow) existing(s$temperature, "a temperature file for snow (temperature)")
  s$calibration <- window(s$calibration, "calibration")
  s$validation <- window(s$validation, "validation")
  if (!is.null(s$calibration) && !is.null(s$validation) &&
      as.POSIXct(s$validation[1], tz = "UTC") <= as.POSIXct(s$calibration[2], tz = "UTC")) {
    fail("validation must start after calibration ends: the model is checked on years it ",
         "has not seen.")
  }
  # The calibration and validation windows against the period the rain was judged over.
  if (!is.null(inputs) && length(inputs$period) == 2 && !is.null(s$calibration) &&
      !is.null(s$validation)) {
    judged <- as.POSIXct(inputs$period, tz = "UTC")
    used <- as.POSIXct(c(s$calibration[1], s$validation[2]), tz = "UTC")
    if (used[1] < judged[1] || used[2] >= judged[2]) {
      s$calibration_inputs$warnings <- c(s$calibration_inputs$warnings, sprintf(paste(
        "The rain comparison judged %s to %s; calibration and validation run %s to %s, so",
        "part of them uses rain it did not judge."), inputs$period[1], inputs$period[2],
        s$calibration[1], s$validation[2]))
    }
  }
  # The modules go beside site.yml unless output: names a folder of their own.
  s$output <- as.character(or(s$output, "."))
  s$output <- if (s$output %in% c(".", "./")) home else from(s$output, home)
  s$stop_after_checks <- !identical(s$stop_after_checks, FALSE)
  # auto: calibrate_site() runs the search; manual: it registers the data for the app and
  # stops; both: the search, then the app for refinement.
  s$calibration_mode <- as.character(or(s$calibration_mode, "auto"))
  if (length(s$calibration_mode) != 1 || !s$calibration_mode %in% c("auto", "manual", "both")) {
    fail("calibration_mode must be auto, manual or both.")
    s$calibration_mode <- "auto"
  }
  s$effort <- as.character(or(s$effort, "standard"))
  if (!s$effort %in% c("quick", "standard", "thorough")) {
    fail("effort must be quick, standard or thorough, not '", s$effort, "'.")
  }
  th <- s$thresholds
  if (is.list(th) && length(th) && !is.data.frame(th)) {
    ok <- vapply(th, function(t) !is.null(t$name) && is.numeric(t$value), logical(1))
    if (!all(ok)) fail("Each threshold needs a name and a value, such as {name: Alert, value: 12}.")
    th <- if (all(ok)) {
      data.frame(name = vapply(th, function(t) as.character(t$name), ""),
                 value = vapply(th, function(t) as.numeric(t$value), 0), unit = "flow")
    }
  }
  s$thresholds <- if (is.data.frame(th) && nrow(th)) th
  s$highest_gauged_m3s <- if (is.numeric(s$highest_gauged_m3s)) s$highest_gauged_m3s
  if (!is.null(s$pdm_for_pcs_inp)) {
    s$pdm_for_pcs_inp <- existing(s$pdm_for_pcs_inp, "a PDM for PCs file (pdm_for_pcs_inp)", home)
  }
  if (!is.null(s$previous_project)) {
    s$previous_project <- from(s$previous_project, home)
    if (!dir.exists(s$previous_project)) {
      fail("No project folder at ", s$previous_project, " (previous_project).")
    }
  }
  s$bayes_generations <- suppressWarnings(as.integer(or(s$bayes_generations, 2000L)))
  if (length(s$bayes_generations) != 1 || is.na(s$bayes_generations) ||
      s$bayes_generations < 100L) {
    fail("bayes_generations must be a whole number of 100 or more, such as 2000.")
  }
  if (!is.null(s$regional_results)) {
    s$regional_results <- existing(s$regional_results,
                                   "the bulk run's results file (regional_results)", home)
  }
  s$owner <- as.character(or(s$owner, "Not recorded"))
  s$steward <- as.character(or(s$steward, "Not recorded"))
  s$folder <- NULL
  s$file <- file
  s$home <- home
  if (length(problems)) {
    hints <- c(
      if (identical(s$name, "My River at My Gauge")) {
        paste("This is still the example settings: fill in section 1 (site, data, calibration",
              "and validation) with your own site first.")
      },
      if (missing_data) {
        paste0("Put the data files in ", data_dir, ", or change the file names in ",
               basename(file), " to match yours. To practise first on made-up data that is ",
               "ready to run: new_site(\"Practice\", practice = TRUE).")
      })
    stop("The settings in ", basename(file), " need fixing:\n",
         paste0("- ", problems, collapse = "\n"),
         if (length(hints)) paste0("\n\n", paste(hints, collapse = "\n")), call. = FALSE)
  }
  structure(s, class = "pdm_site_settings")
}

# The settings for how a calibration is scored and what it may choose for itself, shared by a
# site's settings and a batch's basin.yml so both read them alike: forecast_use, the peak
# tolerance and its cap, the rating's band, the mask (quality codes and periods), choices and
# the rainfall factor. `inputs` is what read_calibration_inputs() read from the rain
# comparison, or NULL; `band` and `band_source` a rating's band given directly, which the
# rain comparison's replaces when there is none. Each problem is passed to `fail`.
.scoring_settings <- function(s, inputs, fail, band = NULL, band_source = NULL) {
  or <- function(x, y) if (is.null(x) || (length(x) == 1 && is.na(x))) y else x
  s$forecast_use <- as.character(or(s$forecast_use, "stage"))
  if (length(s$forecast_use) != 1 ||
      !s$forecast_use %in% c("stage", "hydrodynamic_rated", "hydrodynamic_own")) {
    fail("forecast_use must be stage, hydrodynamic_rated or hydrodynamic_own.")
  }
  # The peak tolerance (calibration-mask-design.md), with the reason for it recorded, as every
  # run catalogues how it scored the peaks.
  pt <- or(s$peak_tolerance, "auto")
  own <- identical(s$forecast_use, "hydrodynamic_own")
  if (identical(pt, "auto")) {
    s$peak_tolerance_factor <- if (own) 0.5 else 0
    s$peak_tolerance_reason <- if (own) {
      paste("auto, for forecast_use hydrodynamic_own: half the rating's 95% band, about one",
            "standard error, so errors within the rating's own noise do not count")
    } else {
      sprintf(paste("auto, for forecast_use %s: none, as the rating's error cancels where the",
                    "forecasts go back through the same rating"), s$forecast_use)
    }
  } else if (is.numeric(pt) && length(pt) == 1 && is.finite(pt) && pt >= 0) {
    s$peak_tolerance_factor <- as.numeric(pt)
    s$peak_tolerance_reason <- sprintf("given in the settings: %g times the rating's band", pt)
  } else {
    fail("peak_tolerance must be auto, 0, or a multiple of the rating's band such as 0.5.")
    s$peak_tolerance_factor <- 0
  }
  s$peak_tolerance_cap <- suppressWarnings(as.numeric(or(s$peak_tolerance_cap, 0.5)))
  if (length(s$peak_tolerance_cap) != 1 || !is.finite(s$peak_tolerance_cap) ||
      s$peak_tolerance_cap < 0 || s$peak_tolerance_cap > 1) {
    fail("peak_tolerance_cap must be a share between 0 and 1, such as 0.5.")
  }
  # Set with [<- and read with [[ ]]: `$` would partial-match rating_band to
  # rating_band_source once rating_band were NULL.
  if (!is.null(inputs) && !is.null(inputs$rating_band)) {
    band <- inputs$rating_band
    band_source <- inputs$rating_band_source
  }
  s["rating_band"] <- list(band)
  s["rating_band_source"] <- list(if (!is.null(band)) band_source)
  if (s$peak_tolerance_factor > 0 && is.null(s[["rating_band"]])) {
    fail("peak_tolerance needs the rating's band, from the rating review (2_rating, run with ",
         "gaugings) or the rain comparison, and there is none: set peak_tolerance: 0, or give ",
         "the gaugings.")
  }
  # The mask: periods given by hand, quality codes if asked, and the rain comparison's periods.
  s$mask_quality <- as.character(unlist(s$mask_quality))
  periods <- s$mask_periods
  if (length(periods) && !is.data.frame(periods)) {
    ok <- is.list(periods) && all(vapply(periods, function(p) {
      is.list(p) && !is.null(p$from) && !is.null(p$to)
    }, logical(1)))
    if (!ok) {
      fail("mask_periods must be a list of {from: ..., to: ..., reason: ...}.")
      periods <- NULL
    } else {
      periods <- data.frame(
        from = vapply(periods, function(p) as.character(p$from), ""),
        to = vapply(periods, function(p) as.character(p$to), ""),
        reason = vapply(periods, function(p) as.character(p$reason %||% "given by hand"), ""))
    }
  }
  if (is.data.frame(periods) && nrow(periods)) {
    bad <- is.na(as.POSIXct(periods$from, tz = "UTC", optional = TRUE)) |
      is.na(as.POSIXct(periods$to, tz = "UTC", optional = TRUE))
    if (any(bad)) {
      fail("mask_periods: each from and to must be a date-time, such as \"2015-12-05 06:00\".")
    }
  }
  s$mask_periods <- if (is.data.frame(periods) && nrow(periods)) periods
  # choices: auto takes every automatic choice a setting left unset; manual, the default, leaves
  # each at its own default. A setting given in the file wins either way.
  s$choices <- as.character(or(s$choices, "manual"))
  if (length(s$choices) != 1 || !s$choices %in% c("auto", "manual")) {
    fail("choices must be auto or manual.")
    s$choices <- "manual"
  }
  # Read by exact name throughout: `$` would partial-match rainfall_factor to its _reason.
  fc <- s[["rainfall_factor", exact = TRUE]]
  # Settings read again in R: a factor this check resolved from auto, unchanged since, is still
  # auto, so it keeps its reason and its review; one changed in R counts as given. An auto that
  # came from choices: auto, not from rainfall_factor: auto, goes back to choices, so changing
  # choices in R changes the factor too.
  if (isTRUE(s[["rainfall_factor_from_auto", exact = TRUE]]) &&
      identical(fc, s[["rainfall_factor_auto_value", exact = TRUE]])) {
    fc <- if (isTRUE(s[["rainfall_factor_by_choices", exact = TRUE]])) NULL else "auto"
  }
  by_choices <- is.null(fc)
  if (is.null(fc)) fc <- if (identical(s$choices, "auto")) "auto" else "fixed"
  s$rainfall_factor_review <- FALSE
  s$rainfall_factor_from_auto <- identical(fc, "auto")
  s$rainfall_factor_by_choices <- by_choices && s$rainfall_factor_from_auto
  if (identical(fc, "auto")) {
    decided <- s$calibration_inputs$rainfall_factor
    if (is.null(decided)) {
      s$rainfall_factor_reason <- paste("auto, but there is no rain comparison's decision to",
                                        "take (rain_comparison:): fixed at 1")
      fc <- "fixed"
    } else {
      s$rainfall_factor_reason <- paste("auto, from the rain comparison:", decided$reason)
      s$rainfall_factor_review <- isTRUE(decided$review)
      fc <- if (is.null(decided$range)) "fixed" else decided$range
    }
  } else if (identical(fc, "fixed") || identical(fc, 1) || identical(fc, 1L)) {
    s$rainfall_factor_reason <- if (by_choices) {
      "fixed at 1, the default under choices: manual"
    } else {
      "fixed at 1 in the settings"
    }
  } else {
    s$rainfall_factor_reason <- "a range given in the settings"
  }
  # Kept as an element even when NULL, so it never vanishes from the list.
  s["rainfall_factor"] <- list(if (is.null(fc) || identical(fc, "fixed") || identical(fc, 1) ||
                                   identical(fc, 1L)) {
    NULL
  } else if (is.numeric(fc) && length(fc) == 2 && all(is.finite(fc)) && fc[1] > 0 &&
             fc[1] < fc[2]) {
    as.numeric(fc)
  } else {
    fail("rainfall_factor must be fixed, auto, or a range such as [0.9, 1.3].")
    NULL
  })
  s["rainfall_factor_auto_value"] <- list(if (s$rainfall_factor_from_auto) {
    s[["rainfall_factor", exact = TRUE]]
  })
  s
}

#' What a calibration leaves out, how it scores the peaks, and what it chose for itself
#'
#' Builds, from settings read by [read_site_settings()] or a batch's `basin.yml`, the three
#' things a calibration project registers with its data ([register_data()]):
#'
#' - **the mask** ([calibration_mask()]): the periods given by hand (`mask_periods`) and the
#'   rain comparison's, and the flow quality codes named in `mask_quality`;
#' - **the peak tolerance**: the rating's band, its factor and cap, where the forecasts need
#'   true flow (`forecast_use`, `peak_tolerance`), or `NULL`;
#' - **the decisions**: each choice the run made for itself (the rainfall factor, the peak
#'   tolerance, the mask and `choices`), why, whether a person should look, and the setting
#'   that overrides it, for [review_calibration()]; and each of the rain comparison's
#'   warnings, for review.
#'
#' `calibrate_site.R` and [calibrate_batch()] both call it, so a site and a basin with the same
#' settings are scored alike.
#'
#' @param settings A `pdm_site_settings`, or a plain list of the keys (`forecast_use`,
#'   `peak_tolerance`, `peak_tolerance_cap`, `rating_band`, `mask_periods`, `mask_quality`,
#'   `rainfall_factor`, `choices`), resolved as a site's settings are.
#' @param time The step-start times of the record, POSIXct in UTC.
#' @param calibration The calibration window: two date-times, or two row numbers.
#' @param quality The flow's quality code at each step, or `NULL`.
#' @return A list: `mask` (a [calibration_mask()] result), `peak_tolerance` (a list for
#'   [register_data()], or `NULL`), `decisions` (a list for [register_data()]) and `overrides`
#'   (`list(fc = range)` when the rainfall factor is searched, else `NULL`, for
#'   [calibration_bounds()]).
#' @examples
#' time <- seq(as.POSIXct("2015-10-01", tz = "UTC"), by = 3600, length.out = 48)
#' keys <- list(mask_periods = data.frame(from = "2015-10-02 00:00", to = "2015-10-02 05:00",
#'                                        reason = "gauge fault"))
#' scoring_inputs(keys, time, calibration = c(1, 48))$decisions[[3]]$chosen
#' @seealso [read_site_settings()], [calibration_mask()], [review_calibration()]
#' @export
scoring_inputs <- function(settings, time, calibration, quality = NULL) {
  s <- settings
  # Plain keys, not yet resolved: resolved here as a site's or a basin's would be.
  if (is.null(s[["peak_tolerance_factor", exact = TRUE]])) {
    .check(is.list(s), "settings must be a list of the scoring keys")
    keys <- c("forecast_use", "peak_tolerance", "peak_tolerance_cap", "rainfall_factor",
              "mask_periods", "mask_quality", "choices", "calibration_inputs")
    plain <- lapply(stats::setNames(keys, keys), function(k) s[[k, exact = TRUE]])
    problems <- character(0)
    s <- .scoring_settings(plain, s$calibration_inputs,
                           function(...) problems <<- c(problems, paste0(...)),
                           s[["rating_band", exact = TRUE]],
                           s[["rating_band_source", exact = TRUE]])
    .check(!length(problems), paste(problems, collapse = " "))
  }
  .check(inherits(time, "POSIXct") && !anyNA(time), "time must be POSIXct step-start times")
  .check(is.null(quality) || length(quality) == length(time),
         "quality must give one code a step, or be NULL")
  .check(length(calibration) == 2L, "calibration must be two date-times or two row numbers")
  if (length(s$mask_quality) && is.null(quality)) {
    stop("mask_quality needs a quality column in the flow file, and there is none.",
         call. = FALSE)
  }
  in_calibration <- if (is.numeric(calibration)) {
    seq_along(time) >= calibration[1] & seq_along(time) <= calibration[2]
  } else {
    time >= as.POSIXct(calibration[1], tz = "UTC") &
      time <= as.POSIXct(calibration[2], tz = "UTC")
  }
  periods <- rbind(s$mask_periods, s$calibration_inputs$mask, s$rating_mask)
  mask <- calibration_mask(time, periods = periods, quality = quality,
                           mask_quality = s$mask_quality, within = in_calibration)
  fc <- s[["rainfall_factor", exact = TRUE]]
  peak_tolerance <- if (s$peak_tolerance_factor > 0) {
    list(band = s[["rating_band", exact = TRUE]], factor = s$peak_tolerance_factor,
         cap = s$peak_tolerance_cap, source = s[["rating_band_source", exact = TRUE]],
         reason = s$peak_tolerance_reason)
  }
  decisions <- list(
    list(name = "rainfall factor",
         chosen = if (is.null(fc)) "fixed at 1" else
           sprintf("searched over %.3f to %.3f", fc[1], fc[2]),
         reason = s$rainfall_factor_reason, review = s$rainfall_factor_review,
         setting = "rainfall_factor"),
    list(name = "peak tolerance",
         chosen = if (s$peak_tolerance_factor > 0) {
           sprintf("%g times the rating's band", s$peak_tolerance_factor)
         } else {
           "none"
         },
         reason = s$peak_tolerance_reason, review = FALSE, setting = "peak_tolerance"),
    list(name = "mask",
         chosen = sprintf("%.1f%% of the calibration window left out", 100 * mask$share),
         reason = if (nrow(mask$masked)) paste(mask$masked$reason, collapse = "; ") else
           "nothing known to be wrong",
         review = mask$share > 0.25, setting = "mask_periods, mask_quality"),
    list(name = "choices", chosen = s$choices,
         reason = if (identical(s$choices, "auto")) {
           "every automatic choice taken where the settings leave it unset"
         } else {
           "each setting at its own default"
         },
         review = FALSE, setting = "choices"))
  # The rain comparison's warnings, each for a person to look at, with the comparison to rerun.
  for (w in s$calibration_inputs$warnings) {
    decisions[[length(decisions) + 1L]] <- list(
      name = "the rain comparison", chosen = "it warns", reason = w, review = TRUE,
      setting = "rain_comparison")
  }
  list(mask = mask, peak_tolerance = peak_tolerance, decisions = decisions,
       overrides = if (!is.null(fc)) list(fc = fc))
}

#' @export
print.pdm_site_settings <- function(x, ...) {
  window <- function(w) paste(w, collapse = " to ")
  cat("Settings for calibrating ", x$name, if (x$gauge != "not given") paste0(" (", x$gauge, ")"),
      ", from ", basename(x$file), "\n", sep = "")
  cat("  Area:         ", x$area_km2, " km2; data every ", x$step_hours, " hours\n", sep = "")
  cat("  Flow:         ", x$flow, "\n", sep = "")
  cat("  Evaporation:  ", x$pet, "\n", sep = "")
  for (n in names(x$rain)) {
    cat(sprintf("  Rain %-9s %s%s\n", paste0(n, ":"), x$rain[[n]],
                if (n == names(x$rain)[1] && length(x$rain) > 1) " (calibrates)" else ""))
  }
  if (!is.null(x$calibration_inputs)) {
    cat("  Rain from:    the rain comparison in ", dirname(x$calibration_inputs$file), "\n",
        sep = "")
    if (length(x$calibration_inputs$warnings)) {
      cat("  It warns:\n")
      cat(paste0("    - ", x$calibration_inputs$warnings), sep = "\n")
    }
  }
  if (length(x$rain_gauges)) {
    cat("  Rain gauges:  ", paste(names(x$rain_gauges), collapse = ", "), "\n", sep = "")
  }
  if (x$snow) cat("  Snow:          PACK, temperature from ", x$temperature, "\n", sep = "")
  cat("  Calibration:  ", window(x$calibration), "\n", sep = "")
  cat("  Validation:   ", window(x$validation), "\n", sep = "")
  cat("  Effort:       ", x$effort, "\n", sep = "")
  cat("  Calibration:  ", x$calibration_mode, switch(x$calibration_mode,
      auto = " (the search proposes the candidate)",
      manual = " (registered for calibration_app(); no search)",
      both = " (the search, then calibration_app() to refine)"), "\n", sep = "")
  cat("  Rain factor:  ", if (is.null(x$rainfall_factor)) "fixed at 1" else
        paste("searched from", window(round(x$rainfall_factor, 3))),
      " (", x$rainfall_factor_reason, ")", if (isTRUE(x$rainfall_factor_review)) ", for review",
      "\n", sep = "")
  cat("  Choices:      ", x$choices, "\n", sep = "")
  cat("  Rain error:   storms ", round(100 * x$rain_error), "% out, typically",
      if (isTRUE(x$rain_error_from_comparison)) ", from the rain comparison", "\n", sep = "")
  cat("  Forecasts:    ", switch(x$forecast_use,
                                 stage = "the PDM's flow, through the rating, to stage",
                                 hydrodynamic_rated = "into a hydrodynamic model, as rated flow",
                                 hydrodynamic_own = paste("into a hydrodynamic model with its",
                                                          "own hydraulics")),
      "\n", sep = "")
  cat("  Peaks:        ", if (x$peak_tolerance_factor > 0) {
    sprintf("errors within %g of the rating's band forgiven", x$peak_tolerance_factor)
  } else {
    "scored as they stand"
  }, " (", x$peak_tolerance_reason, ")\n", sep = "")
  masks <- c(if (length(x$mask_periods)) sprintf("%d periods given", nrow(x$mask_periods)),
             if (length(x$calibration_inputs$mask)) {
               sprintf("%d from the rain comparison", nrow(x$calibration_inputs$mask))
             },
             if (length(x$rating_mask)) {
               sprintf("%d from the rating review", nrow(x$rating_mask))
             },
             if (length(x$mask_quality)) paste("quality", paste(x$mask_quality, collapse = ", ")))
  if (length(masks)) cat("  Left out:     ", paste(masks, collapse = "; "), "\n", sep = "")
  if (!is.null(x$regional_results)) {
    cat("  Regional:     ", x$regional_results, "\n", sep = "")
  }
  cat("  Output:       ", x$output, "\n", sep = "")
  cat(if (x$stop_after_checks) {
    "  Stops after checking the data (stop_after_checks is TRUE).\n"
  } else {
    "  Checks the data, then calibrates.\n"
  })
  invisible(x)
}

#' Set up a folder for calibrating one site
#'
#' Makes the folder the starter script works in: a settings file, `site.yml`, and a `data`
#' folder for the CSV files it names, with a note in it saying what each file should hold.
#' Nothing is read or checked until the data are in place, so there are no errors to begin
#' with. Existing files are never overwritten.
#'
#' With `practice = TRUE` the folder is ready to run at once: six years of hourly rain,
#' potential evaporation and flow from [synthetic_catchment()], two single rain gauges, and the
#' settings filled in. The river's true model is known, and written to `data/truth.csv`, so a
#' trainee can see how close the calibration comes. The data carry the faults real data
#' carry, on purpose: gauge error in the flow, a rating that reads 15% low above the highest
#' gauged flow, and one rain gauge whose clock is an hour slow. The checks should find them.
#'
#' ```r
#' library(pdmS7)
#' settings_file <- new_site("Practice", practice = TRUE)
#' settings <- read_site_settings(settings_file)
#' settings$stop_after_checks <- FALSE
#' source(system.file("scripts", "calibrate_site.R", package = "pdmS7"))
#' ```
#'
#' @param folder The folder to set up; made if it does not exist.
#' @param practice `TRUE` for made-up data and settings, ready to run.
#' @return The path of the settings file, invisibly.
#' @export
#' @examples
#' settings_file <- new_site(file.path(tempdir(), "my_site"))
#' list.files(dirname(settings_file), recursive = TRUE)
new_site <- function(folder, practice = FALSE) {
  .check(is.character(folder) && length(folder) == 1 && nzchar(folder),
         "folder must be the path of one folder")
  .check(isTRUE(practice) || isFALSE(practice), "practice must be TRUE or FALSE")
  data_dir <- file.path(folder, "data")
  dir.create(data_dir, recursive = TRUE, showWarnings = FALSE)
  settings_file <- file.path(folder, "site.yml")
  kept <- character(0)
  write_new <- function(path, lines) {
    if (file.exists(path)) {
      kept <<- c(kept, path)
    } else {
      writeLines(lines, path)
    }
  }
  template <- readLines(system.file("examples", "site.yml", package = "pdmS7"), warn = FALSE)
  if (practice) {
    river <- synthetic_catchment(
      years = 6, dt = 1, seed = 1, area_km2 = 60, highest_gauged_m3s = 25,
      storms = data.frame(time = c("2013-01-10", "2015-12-05"), depth_mm = c(90, 110),
                          duration_h = c(36, 30)))
    stamp <- format(river$forcing$time, "%Y-%m-%d %H:%M:%S", tz = "UTC")
    series <- function(name, value) {
      write_new(file.path(data_dir, name),
                c("time,value", paste(stamp, format(round(value, 4), trim = TRUE), sep = ",")))
    }
    series("flow.csv", river$observed)
    series("pet.csv", river$forcing$pet)
    series("rain.csv", river$forcing$rain)
    # Two gauges, each catching the catchment rain with its own error; gauge B's clock is an
    # hour slow, so its rain arrives an hour late.
    set.seed(2)
    rain <- river$forcing$rain
    series("gauge_a.csv", rain * stats::rlnorm(length(rain), 0, 0.2))
    series("gauge_b.csv", c(0, utils::head(rain, -1)) * stats::rlnorm(length(rain), 0, 0.2))
    paths <- calibration_bounds(river$truth)$path
    write_new(file.path(data_dir, "truth.csv"),
              c("parameter,value",
                paste(paths, vapply(paths, function(p) {
                  format(signif(as.numeric(.path_get(river$truth, p)), 4))
                }, ""), sep = ",")))
    # Each line of the example that starts with a key gets the practice value.
    fill <- c(
      "  name:" = "  name: Practice Brook          # made-up data from synthetic_catchment()",
      "  gauge:" = "  gauge: \"PRACTICE\"",
      "  area_km2:" = "  area_km2: 60                  # catchment area in square kilometres",
      "  step_hours:" = "  step_hours: 1                 # hourly data",
      "  # rain_gauges:" = "  rain_gauges:",
      "  #   Gauge A:" = "    Gauge A: gauge_a.csv",
      "  #   Gauge B:" = "    Gauge B: gauge_b.csv",
      "calibration:" = "calibration: [\"2011-10-01\", \"2014-09-30 23:00\"]",
      "validation:" = "validation: [\"2014-10-01\", \"2016-09-28 23:00\"]",
      "highest_gauged_m3s:" = "highest_gauged_m3s: 25          # the highest flow ever gauged")
    for (key in names(fill)) {
      at <- which(startsWith(template, key))
      .check(length(at) == 1, paste("The example settings have changed; cannot fill:", key))
      template[at] <- fill[[key]]
    }
    template <- c("# Practice settings, made by new_site(practice = TRUE): ready to run.",
                  "# data/truth.csv holds the true parameters, to compare with the calibration.",
                  template)
  } else {
    write_new(file.path(data_dir, "README.txt"), c(
      "Put the site's data here, as CSV files, then fill in section 1 of ../site.yml.",
      "",
      "Each file has two columns: a date-time and a value, with a header row, such as",
      "  time,value",
      "  2010-10-01 00:00:00,0.2",
      "Times in UTC, at the start of each step. pdmS7 finds the columns and the date format.",
      "",
      "  flow.csv   river flow, m3/s",
      "  pet.csv    potential evaporation, mm per step",
      "  rain.csv   catchment rain, mm per step (several files may be named in site.yml)",
      "",
      "Optional: single rain gauges (mm per step), a temperature file for snow (deg C).",
      "The names are up to you: site.yml says which file is which."))
  }
  write_new(settings_file, template)
  if (length(kept)) {
    message("Kept as they were (new_site() never overwrites): ",
            paste(basename(kept), collapse = ", "))
  }
  message("Set up ", normalizePath(folder), ". Next:\n",
          if (practice) {
            paste0("  settings <- read_site_settings(\"", settings_file, "\")\n")
          } else {
            paste0("  1. Put the CSV files in ", data_dir, " (README.txt there says what).\n",
                   "  2. Fill in section 1 of ", settings_file, ".\n",
                   "  3. settings <- read_site_settings(\"", settings_file, "\")\n")
          },
          "  source(system.file(\"scripts\", \"calibrate_site.R\", package = \"pdmS7\"))")
  invisible(settings_file)
}
