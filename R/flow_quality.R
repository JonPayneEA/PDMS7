# ============================================================ #
# Tool:         flow_quality
# Description:  Where a flow record's quality codes fall: by flow band, from low flow to the
#               peaks, and by water year; with a verdict on whether the flags gather at the
#               peaks, where a flood model is fitted, or in some years. The codes are read,
#               never set: quality control belongs to reach.validate
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-11-29
# Tier:         1
# Inputs:       Step-start times in UTC; flow, m3/s; the flow's quality code at each step
# Outputs:      A pdm_flow_quality list
# Dependencies: stats
# ============================================================ #

#' Where a flow record's quality codes fall
#'
#' A flow record's quality codes (Good, Suspect, Estimated, Unchecked and the like) say which
#' flows the measuring authority itself doubts. Spread thinly they matter little. Gathered at the
#' peaks, they matter a great deal: the peaks are what a flood model is fitted to. Gathered in a
#' few years, they point to a gauge fault or a rating then. This counts the codes by flow band
#' and by water year. It reads the codes and never sets them; quality control belongs upstream.
#'
#' Flagged steps are those whose code is not in `good`. Steps whose code is in `missing`, or
#' whose flow is missing, are gaps and are not counted. The flow bands are by exceedance: low
#' (exceeded more than half the time, below Q50), medium (Q50 to Q10), high (Q10 to Q1) and
#' peaks (the highest 1%, above Q1).
#'
#' The verdict:
#'
#' - **no quality codes**: none given, or none but gaps;
#' - **flags gather at the peaks**: the peaks' flagged share is at least `peak_share` and at
#'   least twice the record's;
#' - **flags gather in some years**: a water year's flagged share is at least `year_share` and
#'   at least twice the record's;
#' - **flags are few**: under `few` of the steps;
#' - **flags spread through the record**: none of these.
#'
#' @param time Step-start times, POSIXct in UTC.
#' @param flow Flow, m3/s, one value a step.
#' @param quality The quality code at each step, as text.
#' @param good The codes that mean the flow is good.
#' @param missing The codes that mean the flow is missing.
#' @param water_year_start The month the water years start in.
#' @param peak_share,year_share,few The shares the verdict turns on, as above.
#' @return A `pdm_flow_quality` list: `verdict`, `why`, `share` (the record's flagged share),
#'   `by_band` (`band`, `from_m3s`, `steps`, `flagged`, `share` and one column per code) and
#'   `by_year` (`water_year`, `steps`, `flagged`, `share`).
#' @examples
#' time <- seq(as.POSIXct("2020-10-01", tz = "UTC"), by = "hour", length.out = 24 * 365)
#' set.seed(1)
#' flow <- stats::rlnorm(length(time), 0, 1)
#' # Every flow in the highest 1% estimated: the flags gather at the peaks.
#' quality <- ifelse(flow > stats::quantile(flow, 0.99), "Estimated", "Good")
#' flow_quality(time, flow, quality)$verdict
#' @seealso [calibration_mask()], whose `mask_quality` leaves flagged flow out of calibration
#' @export
flow_quality <- function(time, flow, quality, good = "Good", missing = "Missing",
                         water_year_start = 10, peak_share = 0.1, year_share = 0.2,
                         few = 0.01) {
  .check(inherits(time, "POSIXct"), "time must be POSIXct")
  n <- length(time)
  .check(is.numeric(flow) && length(flow) == n, "flow must be numeric, one value a step")
  .check(is.null(quality) || length(quality) == n, "quality must give one code a step")
  .check(water_year_start %in% 1:12, "water_year_start must be a month from 1 to 12")
  empty <- function(why) {
    structure(list(verdict = "no quality codes", why = why, share = NA_real_, by_band = NULL,
                   by_year = NULL), class = "pdm_flow_quality")
  }
  if (is.null(quality)) return(empty("The flow file gives no quality codes."))
  code <- as.character(quality)
  counted <- is.finite(flow) & !is.na(code) & !code %in% missing
  if (!any(counted)) return(empty("The flow's quality codes are all gaps."))
  flagged <- counted & !code %in% good
  q <- stats::quantile(flow[counted], c(0.5, 0.9, 0.99), names = FALSE)
  band <- cut(flow, c(-Inf, q, Inf), right = FALSE,
              labels = c("low (below Q50)", "medium (Q50 to Q10)", "high (Q10 to Q1)",
                         "peaks (above Q1)"))
  codes <- sort(unique(code[flagged]))
  by_band <- do.call(rbind, lapply(levels(band), function(b) {
    k <- counted & band == b
    row <- data.frame(band = b, from_m3s = c(-Inf, q)[match(b, levels(band))],
                      steps = sum(k), flagged = sum(k & flagged),
                      share = if (sum(k)) sum(k & flagged) / sum(k) else NA_real_)
    for (cd in codes) row[[cd]] <- sum(k & code == cd)
    row
  }))
  by_band$from_m3s[1] <- 0
  month <- as.integer(format(time, "%m", tz = "UTC"))
  year <- as.integer(format(time, "%Y", tz = "UTC"))
  water_year <- year + (month >= water_year_start) - (water_year_start == 1)
  years <- sort(unique(water_year[counted]))
  by_year <- do.call(rbind, lapply(years, function(y) {
    k <- counted & water_year == y
    data.frame(water_year = y, steps = sum(k), flagged = sum(k & flagged),
               share = sum(k & flagged) / sum(k))
  }))
  share <- sum(flagged) / sum(counted)
  peaks <- by_band$share[by_band$band == "peaks (above Q1)"]
  worst <- by_year[which.max(by_year$share), ]
  verdict <- if (isTRUE(peaks >= peak_share && peaks >= 2 * share)) {
    "flags gather at the peaks"
  } else if (isTRUE(worst$share >= year_share && worst$share >= 2 * share)) {
    "flags gather in some years"
  } else if (share < few) {
    "flags are few"
  } else {
    "flags spread through the record"
  }
  why <- switch(verdict,
    "flags gather at the peaks" = sprintf(paste(
      "%.0f%% of the peaks (the highest 1%% of flows) are flagged, against %.0f%% of the",
      "record: the flows a flood model is fitted to are those the gauge doubts most. Check",
      "them before calibrating, or leave them out with mask_quality."), 100 * peaks, 100 * share),
    "flags gather in some years" = sprintf(paste(
      "%.0f%% of water year %d is flagged, against %.0f%% of the record: a gauge fault or a",
      "rating then."), 100 * worst$share, worst$water_year, 100 * share),
    "flags are few" = sprintf("%.1f%% of the record is flagged.", 100 * share),
    "flags spread through the record" = sprintf(paste(
      "%.0f%% of the record is flagged, spread through the flows and the years."), 100 * share))
  structure(list(verdict = verdict, why = why, share = share, by_band = by_band,
                 by_year = by_year), class = "pdm_flow_quality")
}

#' @export
print.pdm_flow_quality <- function(x, ...) {
  cat("Flow quality codes: ", x$verdict, "\n", x$why, "\n", sep = "")
  if (!is.null(x$by_band)) print(x$by_band, row.names = FALSE)
  invisible(x)
}
