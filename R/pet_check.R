# ============================================================ #
# Tool:         pet_check
# Description:  Whether a potential evaporation series is about right: set against Oudin's
#               temperature-based estimate from the same place and days, year and month by
#               month, so a PET too high, too low or with the wrong seasons is not blamed on the
#               rain or the rating
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-11-29
# Tier:         1
# Inputs:       PET, mm per step, with its times; air temperature, deg C, any step, with its
#               times; the latitude, degrees
# Outputs:      Daily Oudin PET, mm; a pdm_pet_check list
# Dependencies: stats
# ============================================================ #

# Extraterrestrial radiation, MJ m-2 day-1, for latitude (degrees) and day of the year: FAO-56
# (Allen et al., 1998), equations 21 to 25.
.ra_extraterrestrial <- function(latitude, doy) {
  phi <- latitude * pi / 180
  dr <- 1 + 0.033 * cos(2 * pi * doy / 365)
  delta <- 0.409 * sin(2 * pi * doy / 365 - 1.39)
  ws <- acos(pmin(pmax(-tan(phi) * tan(delta), -1), 1))
  24 * 60 / pi * 0.0820 * dr * (ws * sin(phi) * sin(delta) + cos(phi) * cos(delta) * sin(ws))
}

#' Potential evaporation from temperature, by Oudin's formula
#'
#' Oudin et al. (2005) found that a formula needing only air temperature and the
#' extraterrestrial radiation served rainfall-runoff models as well as Penman's:
#'
#' `PE = Ra / (lambda rho) x (T + 5) / 100` for `T > -5` deg C, else 0,
#'
#' with `Ra` the extraterrestrial radiation (FAO-56, from the latitude and the day), `lambda`
#' 2.45 MJ/kg and `rho` 1000 kg/m3, in mm a day. It is a check here, not a replacement: a second
#' estimate from the same days, against which a supplied series can be judged.
#'
#' @param date Days, as Date.
#' @param temperature The day's mean air temperature, deg C.
#' @param latitude Degrees north.
#' @return Potential evaporation, mm a day.
#' @references Oudin, L. et al. (2005). Which potential evapotranspiration input for a lumped
#'   rainfall-runoff model? Journal of Hydrology, 303, 290-306.
#'   doi:10.1016/j.jhydrol.2004.08.026. Allen, R.G. et al. (1998). Crop evapotranspiration. FAO
#'   Irrigation and Drainage Paper 56.
#' @examples
#' oudin_pet(as.Date(c("2021-01-15", "2021-07-15")), c(4, 17), latitude = 52.5)
#' @seealso [pet_check()]
#' @export
oudin_pet <- function(date, temperature, latitude) {
  .check(inherits(date, "Date"), "date must be a Date")
  .check(is.numeric(temperature) && length(temperature) == length(date),
         "temperature must be numeric, one value a day")
  .check(.scalar(latitude, -90, 90), "latitude must be degrees, -90 to 90")
  doy <- as.integer(format(date, "%j"))
  ra <- .ra_extraterrestrial(latitude, doy)
  ifelse(temperature > -5, ra / 2.45 * (temperature + 5) / 100, 0)
}

#' Whether a potential evaporation series is about right
#'
#' The water balance judges the rain and the flow against the potential evaporation, so a PET
#' series too high or too low reads as rain too low or a slow loss, and one with the wrong
#' seasons spoils the soil store. This sets the supplied series against [oudin_pet()] from the
#' same place and days: both are summed to whole days, and compared over the days they share.
#'
#' Oudin's formula is a rough estimate, so the verdicts are broad:
#'
#' - **reads high** or **reads low**: the supplied total is over `high` or under `low` times
#'   Oudin's;
#' - **the seasons look wrong**: the monthly means correlate under `season_r`, such as a
#'   constant PET, months out of step, or a series for the wrong hemisphere;
#' - **in line**: none of these;
#' - **not assessed**: under `min_days` days shared.
#'
#' @param pet_time,pet The supplied PET's step-start times (POSIXct) and values, mm per step.
#' @param temp_time,temperature Air temperature's times (POSIXct) and values, deg C, at any
#'   step; a day's mean is used.
#' @param latitude Degrees north.
#' @param low,high The ratio of totals outside which the PET reads low or high.
#' @param season_r The correlation of monthly means below which the seasons look wrong.
#' @param min_days The fewest whole days shared for a verdict.
#' @return A `pdm_pet_check` list: `verdict`, `why`, `ratio` (the supplied total over
#'   Oudin's), `season_r`, `days`, and `monthly` (month, the supplied and Oudin's mean mm a day,
#'   and their ratio).
#' @examples
#' days <- seq(as.Date("2020-01-01"), as.Date("2021-12-31"), by = "day")
#' temp <- 10 - 6 * cos(2 * pi * (as.integer(format(days, "%j")) - 15) / 365)
#' t0 <- as.POSIXct(days, tz = "UTC")
#' # A PET 40% above Oudin's, daily steps: it reads high.
#' pet_check(t0, 1.4 * oudin_pet(days, temp, 52), t0, temp, latitude = 52)$verdict
#' @seealso [oudin_pet()], [balance_diagnosis()]
#' @export
pet_check <- function(pet_time, pet, temp_time, temperature, latitude, low = 0.8, high = 1.25,
                      season_r = 0.9, min_days = 365) {
  .check(inherits(pet_time, "POSIXct") && is.numeric(pet) && length(pet) == length(pet_time),
         "pet must be numeric, one value for each of pet_time")
  .check(inherits(temp_time, "POSIXct") && is.numeric(temperature) &&
           length(temperature) == length(temp_time),
         "temperature must be numeric, one value for each of temp_time")
  .check(.scalar(latitude, -90, 90), "latitude must be degrees, -90 to 90")
  .check(.scalar(low, 0) && .scalar(high, 1) && low < 1, "low must be under 1 and high over it")
  # Whole days only: a day missing any step of PET is left out.
  pet_day <- as.Date(pet_time, tz = "UTC")
  steps <- tapply(pet, pet_day, length)
  full <- max(steps)
  pet_daily <- tapply(pet, pet_day, function(v) if (length(v) == full && !anyNA(v)) sum(v) else NA)
  temp_daily <- tapply(temperature, as.Date(temp_time, tz = "UTC"), mean, na.rm = TRUE)
  days <- intersect(names(pet_daily)[is.finite(pet_daily)],
                    names(temp_daily)[is.finite(temp_daily)])
  if (length(days) < min_days) {
    return(structure(list(verdict = "not assessed",
                          why = sprintf("%d whole days have both PET and temperature; %d needed.",
                                        length(days), as.integer(min_days)),
                          ratio = NA_real_, season_r = NA_real_, days = length(days),
                          monthly = NULL), class = "pdm_pet_check"))
  }
  d <- as.Date(days)
  supplied <- as.numeric(pet_daily[days])
  oudin <- oudin_pet(d, as.numeric(temp_daily[days]), latitude)
  month <- as.integer(format(d, "%m"))
  monthly <- data.frame(month = 1:12,
                        supplied_mm_day = vapply(1:12, function(m) mean(supplied[month == m]), 0),
                        oudin_mm_day = vapply(1:12, function(m) mean(oudin[month == m]), 0))
  monthly$ratio <- monthly$supplied_mm_day / monthly$oudin_mm_day
  ratio <- sum(supplied) / sum(oudin)
  ok <- is.finite(monthly$supplied_mm_day) & is.finite(monthly$oudin_mm_day)
  r <- if (sum(ok) >= 6 && stats::sd(monthly$supplied_mm_day[ok]) > 0) {
    stats::cor(monthly$supplied_mm_day[ok], monthly$oudin_mm_day[ok])
  } else {
    NA_real_
  }
  verdict <- if (!is.finite(r) || r < season_r) {
    "the seasons look wrong"
  } else if (ratio > high) {
    "PET reads high"
  } else if (ratio < low) {
    "PET reads low"
  } else {
    "in line"
  }
  why <- switch(verdict,
    "the seasons look wrong" = sprintf(paste(
      "The supplied PET's months correlate %s with Oudin's: a constant PET, months out of",
      "step, or a series for another place. Its total is %.2f times Oudin's."),
      if (is.finite(r)) sprintf("only %.2f", r) else "not at all", ratio),
    "PET reads high" = sprintf(paste(
      "The supplied PET totals %.2f times Oudin's from the temperature: a balance judged on it",
      "will read the rain as too low or the losses as too small."), ratio),
    "PET reads low" = sprintf(paste(
      "The supplied PET totals %.2f times Oudin's from the temperature: a balance judged on it",
      "will read a slow loss or rain too high."), ratio),
    "in line" = sprintf(paste(
      "The supplied PET totals %.2f times Oudin's, its months correlating %.2f: in line,",
      "within what the two methods differ by."), ratio, r))
  structure(list(verdict = verdict, why = why, ratio = ratio, season_r = r, days = length(days),
                 monthly = monthly), class = "pdm_pet_check")
}

#' @export
print.pdm_pet_check <- function(x, ...) {
  cat("PET check: ", x$verdict, "\n", x$why, "\n", sep = "")
  invisible(x)
}

# The latitude, degrees north, of a point on British National Grid, near enough for the
# radiation term: the grid's true origin is at 49 deg N, 100 km south of its false origin, and a
# degree of latitude is about 111.2 km.
.bng_latitude <- function(northing) 49 + (northing + 100000) / 111200
