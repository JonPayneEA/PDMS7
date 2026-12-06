# ============================================================ #
# Tool:         postproc_settings
# Description:  Reads and checks the settings for the error correction, the YAML file
#               postprocess_site() runs from (postprocessing-plan.md, 7_postprocessing)
# Flode Module: standalone; target reach.hydro
# Author:       pdmS7 contributors
# Created:      2026-12-06
# Tier:         1
# Inputs:       A settings file like inst/examples/postproc.yml, a folder holding one, or
#               settings already read
# Outputs:      A checked, flat list of class pdm_postproc_settings, one element a setting
# Dependencies: yaml
# ============================================================ #

# The settings postprocess_site() reads, with their defaults, in the order the template gives
# them. The template, inst/examples/postproc.yml, holds the same defaults; a test keeps the two
# in step.
.postproc_defaults <- function() {
  list(
    lead_times_h = c(1, 2, 3, 4, 5, 6), key_lead_h = 2, lower_limit = 0,
    candidates = c("default", "family", "fitted", "arma"), order = 3, ma_order = 1,
    propwet = NULL, dplbar = NULL, dpsbar = NULL, urbext = NULL,
    boxcox_lambda = 0.3, warning_thresholds_m3s = NULL,
    et_ar = TRUE, et_ar_window_h = 3, et_ar_trigger_mm = 5, regime_sets = TRUE)
}

# The candidate sets, simplest first: the order a near tie is broken in.
.postproc_sets <- c("default", "family", "fitted", "arma")

#' Read the settings for the error correction
#'
#' Reads a settings file like the one in `system.file("examples", "postproc.yml", package =
#' "pdmS7")`, checks it and fills in the defaults, for [postprocess_site()]. A catchment's
#' folder stands for the `postproc.yml` in it.
#'
#' Each key in the file is the name of a setting. The file groups them for reading
#' (`scoring`, `sets`, `feh`, `proof_of_concept`), but a key may sit in any group or at
#' the top level; a key the module does not know is an error naming it. A key left out takes
#' its default. Every problem found is reported at once.
#'
#' @param x The path to a settings file, a folder holding `postproc.yml`, or settings already
#'   read (checked again, so changes made in R are checked too).
#' @return A flat list of class `pdm_postproc_settings`, one element a setting. A setting left
#'   empty is `NULL`. The attribute `file` says where the settings came from.
#' @seealso [postprocess_site()], [read_site_settings()]
#' @export
#' @examples
#' s <- read_postproc_settings(system.file("examples", "postproc.yml", package = "pdmS7"))
#' s$key_lead_h
read_postproc_settings <- function(x) {
  if (inherits(x, "pdm_postproc_settings")) {
    return(.check_postproc_settings(unclass(x), attr(x, "file")))
  }
  if (is.character(x) && length(x) == 1 && dir.exists(x)) x <- file.path(x, "postproc.yml")
  .check(is.character(x) && length(x) == 1 && file.exists(x),
         "x must be the path to a settings file that exists, or a folder holding postproc.yml")
  flat <- .read_flat_yaml(x, names(.postproc_defaults()), "postproc.yml")
  .check_postproc_settings(flat, normalizePath(x))
}

# Fills the defaults and checks every value, collecting the problems before stopping.
.check_postproc_settings <- function(s, file) {
  problems <- character(0)
  fail <- function(...) problems <<- c(problems, paste0(...))
  defaults <- .postproc_defaults()
  for (key in setdiff(names(defaults), names(s))) s[key] <- list(defaults[[key]])
  extra <- setdiff(names(s), names(defaults))
  if (length(extra)) fail("Settings the module does not know: ", paste(extra, collapse = ", "))
  s <- s[c(names(defaults), extra)]
  empty <- function(v) is.null(v) || (is.list(v) && !length(v))
  number <- function(key, check, advice, nullable = FALSE) {
    v <- s[[key]]
    if (empty(v)) {
      if (!nullable) fail(key, " must be given: ", advice, ".")
      s[key] <<- list(NULL)
      return(invisible())
    }
    if (is.list(v) || !is.numeric(v) || length(v) != 1 || is.na(v) || !isTRUE(check(v))) {
      fail(key, " must be ", advice, ".")
    } else {
      s[[key]] <<- as.numeric(v)
    }
  }
  flag <- function(key) {
    if (!(isTRUE(s[[key]]) || isFALSE(s[[key]]))) fail(key, " must be true or false.")
  }
  positive <- function(x) is.finite(x) && x > 0
  leads <- unlist(s$lead_times_h)
  if (!is.numeric(leads) || !length(leads) || anyNA(leads) || any(leads <= 0) ||
      anyDuplicated(leads)) {
    fail("lead_times_h must be lead times in hours, each above 0 and none repeated, ",
         "such as [1, 2, 3, 4, 5, 6].")
  } else {
    s$lead_times_h <- sort(as.numeric(leads))
  }
  number("key_lead_h", positive, "a lead time in hours, one of lead_times_h")
  if (is.numeric(s$lead_times_h) && is.numeric(s$key_lead_h) &&
      !any(abs(s$lead_times_h - s$key_lead_h) < 1e-9)) {
    fail("key_lead_h must be one of lead_times_h (", paste(s$lead_times_h, collapse = ", "),
         "), not ", s$key_lead_h, ".")
  }
  number("lower_limit", is.finite, "a flow in m3/s, or null for no limit", nullable = TRUE)
  sets <- unlist(s$candidates)
  if (!is.character(sets) || !length(sets) || !all(sets %in% .postproc_sets) ||
      anyDuplicated(sets)) {
    fail("candidates must name one or more of ", paste(.postproc_sets, collapse = ", "),
         ", each once.")
  } else {
    s$candidates <- .postproc_sets[.postproc_sets %in% sets]
  }
  number("order", function(x) x %in% c(2, 3), "2 or 3, the AR orders IMFS takes")
  number("ma_order", function(x) x %in% c(1, 2), "1 or 2, the ARMA set's MA order")
  number("boxcox_lambda", function(x) x >= 0 && x <= 1,
         "a power from 0 (the natural log) to 1, as FEWS takes it")
  thresholds <- unlist(s$warning_thresholds_m3s)
  if (empty(s$warning_thresholds_m3s)) {
    s["warning_thresholds_m3s"] <- list(NULL)
  } else if (!is.numeric(thresholds) || anyNA(thresholds) || any(thresholds <= 0) ||
             anyDuplicated(thresholds)) {
    fail("warning_thresholds_m3s must be flows in m3/s, each above 0 and none repeated, ",
         "or null for site.yml's thresholds.")
  } else {
    s$warning_thresholds_m3s <- sort(as.numeric(thresholds))
  }
  number("propwet", function(x) x >= 0 && x <= 1, "a fraction from 0 to 1, or null",
         nullable = TRUE)
  number("dplbar", positive, "a length in km above 0, or null", nullable = TRUE)
  number("dpsbar", positive, "a slope in m/km above 0, or null", nullable = TRUE)
  number("urbext", function(x) x >= 0 && x <= 1, "a fraction from 0 to 1, or null",
         nullable = TRUE)
  feh <- c("propwet", "dplbar", "dpsbar")
  given <- !vapply(s[feh], is.null, logical(1))
  if (any(given) && !all(given)) {
    fail("propwet, dplbar and dpsbar go together: give all three, or none (",
         paste(feh[!given], collapse = ", "), " missing).")
  }
  flag("et_ar")
  number("et_ar_window_h", positive, "a time in hours above 0")
  number("et_ar_trigger_mm", positive, "a depth of rain in mm above 0")
  flag("regime_sets")
  if (length(problems)) {
    stop("The error correction's settings", if (!is.null(file)) paste0(" in ", file),
         " need fixing:\n", paste0("  - ", problems, collapse = "\n"), call. = FALSE)
  }
  structure(s, class = "pdm_postproc_settings", file = file)
}

#' @export
print.pdm_postproc_settings <- function(x, ...) {
  v <- unclass(x)
  width <- max(nchar(names(v)))
  cat("Error correction settings",
      if (!is.null(attr(x, "file"))) paste0(" from ", attr(x, "file")), "\n", sep = "")
  for (key in names(v)) {
    shown <- if (is.null(v[[key]])) "(none)" else paste(as.character(v[[key]]), collapse = ", ")
    cat("  ", formatC(key, width = -width), "  ", shown, "\n", sep = "")
  }
  invisible(x)
}
