# ============================================================ #
# Tool:         calib_checks
# Description:  check_record(): the 3_checks module. The data lined up and checked, the water
#               balance year by year, the floods against their rain, the recessions and the
#               single gauges, before any model is run
# Flode Module: standalone; target reach.hydro
# Author:       pdmS7 contributors
# Created:      2026-12-05
# Tier:         1
# Inputs:       Settings from read_site_settings(); 1_rain and 2_rating when run
# Outputs:      3_checks: report.html, summary.md, handoff.yml, settings_used.yml, tables/,
#               plots/ and input_checks.txt; a pdm_record_checks list
# Dependencies: data.table, yaml
# ============================================================ #

#' Check a site's record before calibrating
#'
#' The first of the four calibration modules, `3_checks`, and the first step of
#' `calibrate_site.R`: the data read, lined up and checked; the water balance year by year
#' (runoff ratios, losses against evaporation, the Budyko plot and the double-mass curve), the
#' first check on the rain; each flood's quick flow against its rain; how the river drains in
#' dry weather; and, with single rain gauges, which one the river answers to. Nothing is
#' calibrated.
#'
#' The module is written in the folder `output:` names in `site.yml`, by default the folder
#' of `site.yml` itself, so in a catchment's folder it sits beside `1_rain` and `2_rating`.
#' Like every module it holds `report.html` and `summary.md`, `handoff.yml`,
#' `settings_used.yml`, `tables/` and `plots/`; each plot's HOW TO READ note sits under it in
#' the report. Its record names the hand-offs of `1_rain` and `2_rating` it read, so
#' [catchment_status()] marks it out of date when either is run again.
#'
#' [calibrate_site()] runs it itself when `3_checks` is missing or out of date. Run it again
#' after changing the data files.
#'
#' @param settings The path to `site.yml`, a catchment's folder holding one, or settings read
#'   with [read_site_settings()].
#' @return A `pdm_record_checks` list, invisibly: `settings`, `forcing` (time, rain and
#'   potential evaporation, on one step, the first rain file's), `flow` (m3/s on the same
#'   steps), `wb` ([water_balance()]), `events` ([screen_events()]), `recessions`
#'   ([recession_analysis()]), `gauge_response` ([gauge_response()], or `NULL`),
#'   `rain_compared` (with several rain files, their totals, or `NULL`), `handoff` and
#'   `folder`.
#' @seealso [calibrate_site()], [diagnose_site()], [input_uncertainty()], [new_catchment()]
#' @export
#' @examples
#' \donttest{
#' file <- new_site(file.path(tempdir(), "checks_example"), practice = TRUE)
#' checks <- check_record(file)
#' checks$wb$record
#' }
check_record <- function(settings) {
  s <- .calib_settings(settings)
  say <- .calib_say
  dt <- s$step_hours
  area <- s$area_km2
  listed <- function(x) if (length(x)) paste(x, collapse = ", ") else "none"
  folder <- .calib_folder(s, "3_checks")
  out <- function(name) .calib_out(folder, name)
  report <- .calib_report(folder, sprintf("%s: the record checked", s$name), s)
  note <- report$note
  say("pdmS7 record checks: %s (%s km2), into %s", s$name, area, folder)

  # The rain comparison's hand-off, when the settings name it: where the rain came from, and
  # its warnings at the head of the report, where they cannot be missed.
  if (!is.null(s$calibration_inputs)) {
    ci <- s$calibration_inputs
    say("Rain from the rain comparison (%s, %s): %s calibrates", ci$made_by, ci$made_on,
        names(ci$rain)[1])
    note("## From the rain comparison", "",
         sprintf(paste("The rain is the comparison's in `%s` (%s, %s), judged over %s to %s:",
                       "`%s` calibrates%s."),
                 dirname(ci$file), ci$made_by, ci$made_on, ci$period[1], ci$period[2],
                 names(ci$rain)[1],
                 if (length(ci$rain) > 1) {
                   paste0("; also compared: ", paste0("`", names(ci$rain)[-1], "`",
                                                      collapse = ", "))
                 } else {
                   ""
                 }),
         if (s$rain_error_from_comparison) {
           sprintf("The rain error, %.2f, is the comparison's.", s$rain_error)
         },
         "")
    if (length(ci$warnings)) {
      say("  The rain comparison warns:")
      for (w in ci$warnings) say("  - %s", w)
      note("It warns:", "", paste0("- ", ci$warnings), "")
    }
  }

  # ---- 1. The data -------------------------------------------------------------------------

  say("1. Reading and checking the data")
  d <- .calib_data(s)
  grid <- d$grid
  flow <- d$flow
  forcing <- d$forcing
  rains <- d$rains
  years <- d$years
  missing_flow <- 100 * mean(!is.finite(flow))
  writeLines(utils::capture.output(print(check_inputs(forcing, flow, area))),
             file.path(folder, "input_checks.txt"))
  .calib_png(out("series.png"), function() {
    graphics::par(mfrow = c(2, 1), mar = c(2, 4.5, 1, 1))
    graphics::plot(grid$time, forcing$rain, type = "h", col = "#1B6F80",
                   ylab = "Rain (mm/step)", xlab = "")
    graphics::plot(grid$time, flow, type = "l", col = "#13212E", ylab = "Flow (m3/s)",
                   xlab = "")
  })
  note("## 1. The data", "",
       sprintf("- %.1f years of %s data, from %s to %s.", years,
               if (dt < 1) sprintf("%g-minute", dt * 60) else sprintf("%g-hour", dt),
               format(min(grid$time), "%d %b %Y"), format(max(grid$time), "%d %b %Y")),
       sprintf("- Flow is missing for %.1f%% of the steps.%s", missing_flow,
               if (missing_flow > 10) " That is a lot: check the gauge record for long gaps."
               else " Missing flow is skipped when scoring, so a little does no harm."),
       if (isTRUE(s$snow)) "- Snow: the rain is PACK rain plus melt, from the temperature.",
       "- Look at the series below: rain on top, flow below. Flat lines or sudden steps in",
       "  the flow usually mean gauge problems, not hydrology. input_checks.txt lists the",
       "  checks on the inputs.", "")
  report$plot("series.png", "Rain and flow over the whole record")

  # ---- 2. The water balance ----------------------------------------------------------------

  say("2. The water balance, year by year")
  wb <- water_balance(forcing, flow, area)
  data.table::fwrite(wb$years, out("water_balance_by_year.csv"))
  pdm_save(wb, out("budyko.png"), type = "budyko")
  pdm_save(wb, out("years.png"), type = "years")
  pdm_save(wb, out("double_mass.png"), type = "double_mass")
  yr <- wb$years
  .calib_png(out("runoff_ratio_by_year.png"), function() {
    graphics::par(mar = c(5, 4.5, 2, 1))
    flagged <- nzchar(yr$flags)
    graphics::barplot(yr$runoff_ratio, names.arg = yr$period, las = 2,
                      col = ifelse(flagged, "#E3A51C", "#1B6F80"), border = NA,
                      ylim = c(0, max(1.1, 1.1 * max(yr$runoff_ratio, na.rm = TRUE))),
                      ylab = "Runoff ratio (flow / rain)",
                      main = "Runoff ratio by water year (amber: flagged year)")
    graphics::abline(h = wb$record$runoff_ratio, lty = 2, col = "#13212E")
    graphics::abline(h = 1, col = "#B3261E")
    graphics::legend("topright", bty = "n", lty = c(2, 1), col = c("#13212E", "#B3261E"),
                     c("Whole record", "Flow equals rain"))
  })
  rec <- wb$record
  bfi <- wb$bfi %||% NA_real_
  verdict <- if (rec$runoff_ratio > 1) {
    paste("**More flow than rain.** The rain is too low (gauges under-catch in the uplands),",
          "or water arrives from outside the catchment (springs fed from a neighbouring",
          "aquifer). Calibrating on this rain will distort the model. If the catchment is not",
          "groundwater-fed, give a range for rainfall_factor, such as [1.0, 1.5].")
  } else if (rec$loss_over_pet > 1) {
    paste("**More water lost than evaporation can take.** The rain may be too high, or water",
          "leaves unseen: abstraction, groundwater flowing under the gauge, or sewers in",
          "towns. The model will make up the difference in its stores; treat the fit with",
          "care.")
  } else if (rec$runoff_ratio < 0.35 && is.finite(bfi) && bfi > 0.65) {
    paste("**A groundwater-fed catchment losing water.** A low runoff ratio with a high",
          "baseflow index usually means water leaves through the aquifer or is abstracted.",
          "The groundwater extension's abstraction term may be needed (see the pdmS7 article",
          "on groundwater).")
  } else {
    paste("**The balance looks plausible.** The flow is a believable share of the rain, and",
          "the losses are within what evaporation can take.")
  }
  n_flagged <- sum(nzchar(yr$flags))
  note("## 2. The water balance", "",
       "The water balance is the first check on the rain, the input with the largest errors.",
       "Over a year, rain = flow + evaporation + change in storage, and storage changes",
       "little from year to year, so the flow should be a steady share of the rain.", "",
       sprintf("- Runoff ratio (flow / rain) for the whole record: **%.2f**.",
               rec$runoff_ratio),
       sprintf("- Losses (rain - flow) against potential evaporation: **%.2f**. Below 1 is",
               rec$loss_over_pet),
       "  normal: actual evaporation is less than potential.",
       if (is.finite(bfi)) sprintf("- Baseflow index: %.2f (near 1: groundwater-fed).", bfi),
       sprintf("- %d of %d water years are flagged (amber in runoff_ratio_by_year.png).",
               n_flagged, nrow(yr)),
       "", verdict, "")
  if (length(wb$change$message)) {
    note(sprintf("**The runoff ratio shifts after %s**, from %.2f to %.2f. %s",
                 wb$change$after_year, wb$change$before, wb$change$after, wb$change$message),
         "Look for the bend in double_mass.png. If the shift is in the data (a new rain",
         "gauge, a new rating), calibrate on the years after it.", "")
  }
  report$plot("runoff_ratio_by_year.png", "The runoff ratio by water year")
  report$plot("budyko.png", "Each water year against the limits physics allows")
  report$plot("double_mass.png", "Cumulative flow against cumulative rain")
  report$plot("years.png", "The runoff ratio and the losses, year by year")

  # Several rain files: how much they disagree is the size of the rain's uncertainty.
  rain_compared <- NULL
  if (length(rains) > 1) {
    totals <- vapply(rains, function(r) sum(r, na.rm = TRUE) / years, numeric(1))
    ratio <- vapply(d$forcings, function(f) water_balance(f, flow, area)$record$runoff_ratio,
                    numeric(1))
    rain_compared <- data.frame(rain = names(rains), rain_mm_per_year = round(totals),
                                runoff_ratio = round(ratio, 3))
    data.table::fwrite(rain_compared, out("rain_series_compared.csv"))
    .calib_png(out("rain_series_compared.png"), function() {
      graphics::par(mar = c(5, 4.5, 2, 1))
      graphics::barplot(totals, col = "#1B6F80", border = NA, ylab = "Rain, mm a year",
                        main = "The rain series compared")
    })
    spread <- 100 * (max(totals) - min(totals)) / min(totals)
    note(sprintf("**The rain series differ by %.0f%%** in their yearly totals", spread),
         sprintf("(%s). That spread is the size of the error in the rain: the model can only",
                 paste(sprintf("%s %.0f mm", names(totals), totals), collapse = ", ")),
         "be as good as the rain it is given. The first series is used to calibrate.", "")
    report$plot("rain_series_compared.png", "The rain series compared")
  }

  # ---- 3. Floods and their rain ------------------------------------------------------------

  say("3. Floods and their rain")
  events <- screen_events(find_events(forcing$rain, flow, forcing$time, dt = dt,
                                      area_km2 = area),
                          flow, highest_gauged_m3s = s$highest_gauged_m3s)
  data.table::fwrite(events, out("events.csv"))
  pdm_save(events, out("events_balance.png"), type = "balance")
  flagged <- unlist(strsplit(events$flags[nzchar(events$flags)], "; ", fixed = TRUE))
  reasons <- if (length(flagged)) {
    tab <- sort(table(flagged), decreasing = TRUE)
    paste(sprintf("%s (%d)", names(tab), as.integer(tab)), collapse = ", ")
  } else {
    "none"
  }
  note("## 3. Floods and their rain", "",
       sprintf("- %d floods found; %d set aside from the flood scores. Reasons: %s.",
               nrow(events), sum(!events$use), reasons),
       "- events_balance.png sets each flood's quick flow against its rain. A flood with more",
       "  quick flow than rain is a storm the rain gauges missed: it would teach the model the",
       "  wrong lesson, so it is set aside. Many of them point to a poor rain record.", "")
  report$plot("events_balance.png", "Each flood's quick flow against its rain")

  # Recessions: how the river drains in dry weather says which groundwater store suits it,
  # before any model is run.
  recessions <- recession_analysis(flow, forcing$rain, dt = dt, time = forcing$time)
  data.table::fwrite(recessions$stores, out("recession_stores.csv"))
  .calib_png(out("recessions.png"), function() plot(recessions))
  note(sprintf(paste("- Recessions: the flow falls with a slope of %.2f (95%% interval %.2f",
                     "to %.2f), nearest %s **%s** store; consistent with the record: %s."),
               recessions$slope, recessions$ci[1], recessions$ci[2],
               if (grepl("^[aeiou]", recessions$nearest)) "an" else "a", recessions$nearest,
               listed(recessions$stores$store[recessions$stores$within_ci])),
       "  recessions.png shows it; the calibration's choice of groundwater store can be",
       "  checked against it.", "")
  report$plot("recessions.png", "How the river drains in dry weather")

  # Single gauges, if given: which one the river answers to, and which miss storms.
  response <- NULL
  odd <- character(0)
  if (length(d$gauge_names)) {
    gauge_names <- d$gauge_names
    gauges <- as.data.frame(stats::setNames(lapply(gauge_names, function(n) {
      convert_units(grid[[paste0("gauge: ", n)]], "mm_per_step", dt, "rain")
    }), gauge_names), check.names = FALSE)
    response <- gauge_response(gauges, flow, forcing$time, dt = dt, rain = forcing$rain,
                               area_km2 = area)
    data.table::fwrite(response$summary, out("gauge_response.csv"))
    data.table::fwrite(response$events, out("gauge_response_events.csv"))
    .calib_png(out("gauge_response.png"), function() plot(response))
    odd <- response$summary$gauge[response$summary$lag_h < 0 |
                                    response$summary$dry_events > 1]
    lags <- stats::setNames(response$summary$lag_h, response$summary$gauge)
    apart <- length(lags) > 1 && diff(range(lags)) >= 1
    note(sprintf("- Rain gauges: %s. %s", paste(gauge_names, collapse = ", "),
                 if (length(odd)) {
                   sprintf("Check %s: a negative lag or several dry events.",
                           paste(odd, collapse = ", "))
                 } else {
                   "None has a negative lag or repeated dry events."
                 }),
         if (apart) {
           c(sprintf("  The river answers to them at lags of %s.",
                     paste(sprintf("%s %g h", names(lags), lags), collapse = ", ")),
             "  Gauges a whole hour or more apart often mean a clock or time-zone error in",
             "  one: check the gauge whose lag differs from the rest, or from its neighbours",
             "  on the map.")
         },
         "  See gauge_response.png and gauge_response.csv.", "")
    report$plot("gauge_response.png", "How closely the flow follows each gauge's rain")
  }

  note("## Next", "",
       if (s$stop_after_checks) {
         c("The checks are done. Read the sections above. If they look sound, set",
           "stop_after_checks: false in the settings file, or in R",
           "settings$stop_after_checks <- FALSE, and run calibrate_site() to calibrate.")
       } else {
         "If the checks look sound, calibrate_site() calibrates on this record."
       })

  # ---- The hand-off ------------------------------------------------------------------------

  warnings <- c(
    if (rec$runoff_ratio > 1) "More flow than rain over the whole record.",
    if (rec$loss_over_pet > 1) "More water lost than evaporation can take.",
    if (missing_flow > 10) sprintf("Flow is missing for %.1f%% of the steps.", missing_flow),
    if (length(wb$change$message)) {
      sprintf("The runoff ratio shifts after %s.", wb$change$after_year)
    },
    if (length(odd)) sprintf("Rain gauges to check: %s.", paste(odd, collapse = ", ")),
    if (!is.null(s$calibration_inputs)) s$calibration_inputs$warnings)
  headline <- sprintf("runoff ratio %.2f, losses over PE %.2f; %d floods, %d set aside",
                      rec$runoff_ratio, rec$loss_over_pet, nrow(events), sum(!events$use))
  handoff <- .calib_finish(
    s, "3_checks", "check_record", headline,
    list(period = format(range(grid$time), "%Y-%m-%d %H:%M", tz = "UTC"),
         step_hours = dt,
         years = round(years, 2),
         rain = names(rains)[1],
         missing_flow_pct = round(missing_flow, 2),
         water_balance = list(runoff_ratio = rec$runoff_ratio,
                              loss_over_pet = rec$loss_over_pet,
                              bfi = if (is.finite(bfi)) bfi,
                              flagged_years = n_flagged,
                              shift_after = if (length(wb$change$message)) {
                                wb$change$after_year
                              }),
         events = list(found = nrow(events), set_aside = sum(!events$use)),
         recessions = list(slope = recessions$slope, ci = recessions$ci,
                           nearest = recessions$nearest),
         gauges_to_check = as.list(odd),
         warnings = as.list(warnings)),
    report, sprintf("%s: the record checked", s$name), read = c("1_rain", "2_rating"))
  say("Written to %s. Read report.html (or summary.md).", normalizePath(folder))
  invisible(structure(list(settings = s, forcing = forcing, flow = flow, wb = wb,
                           events = events, recessions = recessions,
                           gauge_response = response, rain_compared = rain_compared,
                           handoff = handoff, folder = folder),
                      class = "pdm_record_checks"))
}

#' @export
print.pdm_record_checks <- function(x, ...) {
  h <- x$handoff
  cat("Record checks for ", x$settings$name, ", in ", x$folder, "\n", sep = "")
  cat("  ", h$module$headline, "\n", sep = "")
  if (length(h$warnings)) cat(paste0("  - ", unlist(h$warnings)), sep = "\n")
  invisible(x)
}
