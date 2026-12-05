# ============================================================ #
# Tool:         rating_review
# Description:  The rating module, 2_rating: the flow record checked with reach.rate, the
#               gaugings against the rating in force, whether the rating needs more work, and
#               a candidate rating with its band; the hand-off the rain module and calibration
#               read (catchment-layout-design.md). Moved from the rain comparison's decide stage
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-12-05
# Tier:         1
# Inputs:       rating.yml (read_rating_settings()); flow, stage, gaugings and the ratings export
# Outputs:      2_rating/: report.html, summary.md, handoff.yml, settings_used.yml, tables/,
#               plots/, series/candidate_flow.csv and candidate_rating/
# Dependencies: data.table, yaml, graphics, grDevices; reach.rate (Suggests)
# ============================================================ #

#' Review a flow station's rating
#'
#' The rating module of a catchment's folder (see [new_catchment()]): reads `rating.yml`,
#' checks the flow record against the rating it was made with, tests the rating in force
#' against the gaugings, says whether the rating needs more work, and fits a candidate rating
#' from the gaugings when they call for one, with its band. Everything goes in `2_rating/`.
#'
#' With 15-minute stage at the flow station (`stage_file`, or `flow_station_wiski` to download
#' it with reach.io), the reach.rate package reads the applied rating back from the stage and
#' the flow and checks it: revisions, flow off the curve, flow above the top of the rating and
#' above bankfull, the flow a stage error makes, and, with `rain_file`, stage rising in dry
#' weather. With the gaugings (`gaugings_file`) and the operational ratings export
#' (`ratings_file`), the rating in force is tested against the gaugings. Each input left out
#' leaves its check out, and the report says so.
#'
#' `2_rating/handoff.yml` holds what the later modules read: the record check's findings, the
#' gaugings against the rating, the highest flow gauged, the candidate's band as shares of the
#' flow (for calibration's peak tolerance), the flow off the curve (to leave out of
#' calibration), and the verdict. [compare_rain()] reads it for its water balance, and
#' calibration for the band and the mask.
#'
#' A candidate rating is evidence for the team who own the rating, never a replacement: a water
#' balance alone should not change an operational rating.
#'
#' @param settings The path to `rating.yml`, a catchment's folder holding one, or settings
#'   read with [read_rating_settings()].
#' @param report Draw the plots and write `report.html` and `summary.md`. `FALSE` writes the
#'   tables and the hand-off only.
#' @return A `pdm_rating_review` list: `settings`, `record_check` (reach.rate's, or `NULL`),
#'   `record_skip` (why the record was not checked, or `NULL`), `gaugings_vs_rating`,
#'   `in_force`, `follow_up` ([rating_follow_up()]), `candidate` (reach.rate's fitted rating,
#'   or `NULL`), `candidate_skip`, `band_curve`, `handoff` (what `handoff.yml` holds) and
#'   `folder`.
#' @seealso [read_rating_settings()], [rating_follow_up()], [compare_rain()],
#'   [catchment_status()]
#' @export
#' @examples
#' \donttest{
#' if (requireNamespace("reach.rate", quietly = TRUE)) {
#'   folder <- new_catchment(file.path(tempdir(), "rating_example"), practice = TRUE)
#'   x <- review_rating(folder, report = FALSE)
#'   x$follow_up
#' }
#' }
review_rating <- function(settings, report = TRUE) {
  .check(isTRUE(report) || isFALSE(report), "report must be TRUE or FALSE")
  s <- read_rating_settings(settings)
  say <- function(...) cat(sprintf(...), "\n", sep = "")
  here <- function(f) file.path(s$data_folder, f)
  .check(file.exists(here(s$flow_file)), paste("Cannot find", here(s$flow_file)))
  if (!is.null(s$rain_file)) {
    .check(file.exists(here(s$rain_file)), paste("Cannot find", here(s$rain_file)))
  }
  say("Reviewing the rating into %s", s$output_folder)
  dir.create(s$output_folder, recursive = TRUE, showWarnings = FALSE)

  # The flow (and the rain, for the dry steps) on one step, over the period or the flow's
  # record.
  raw <- c(list(flow = read_hydro_series(here(s$flow_file))),
           if (!is.null(s$rain_file)) list(rain = read_hydro_series(here(s$rain_file))))
  span <- range(raw$flow$time[is.finite(raw$flow$value)])
  from_t <- if (!is.null(s$period_from)) as.POSIXct(s$period_from, tz = "UTC") else span[1]
  to_t <- if (!is.null(s$period_to)) {
    as.POSIXct(s$period_to, tz = "UTC") - 3600 * s$step_hours
  } else {
    span[2]
  }
  grid <- do.call(align_series, c(raw, list(dt = s$step_hours, start = from_t, end = to_t)))
  flow <- convert_units(grid$flow, "auto", s$step_hours, "flow")
  dry_rain <- if (!is.null(s$rain_file)) {
    convert_units(grid$rain, "mm_per_step", s$step_hours, "rain")
  }
  if (is.null(s$period_from)) s$period_from <- format(from_t, "%Y-%m-%d", tz = "UTC")
  if (is.null(s$period_to)) s$period_to <- format(to_t + 86400, "%Y-%m-%d", tz = "UTC")

  core <- .rating_core(s, grid$time, flow, dry_rain, say, report)
  .rating_finish(core, s, grid$time, report, say)
}

# The rating module's work on flow at `time` (on one step), from settings `s` (a
# pdm_rating_settings): the record check, the gaugings against the rating in force, the
# follow-up and the candidate with its band. Tables and plots go in s$output_folder; the
# candidate's files in its candidate_rating/. dry_rain (mm a step, on `time`) gives the dry
# steps, or NULL. Returns the results by name.
.rating_core <- function(s, time, flow, dry_rain, say, report) {
  list2env(unclass(s)[names(.rating_defaults())], environment())
  here <- function(f) file.path(data_folder, f)
  png_of <- function(name, draw, width = 1600, height = 900) {
    if (!report) return(invisible())
    grDevices::png(.rain_out(output_folder, name), width = width, height = height, res = 150)
    on.exit(grDevices::dev.off())
    draw()
  }
  # The plots are drawn afresh, or not at all: none is left from an earlier run.
  unlink(.rain_out(output_folder, c("record_curves.png", "candidate_band.png")))
  stage_path <- NULL

  # The flow record checked with reach.rate, where stage is given: read from stage_file, or
  # downloaded there with reach.io when missing and flow_station_wiski is set.
  record_check <- NULL
  gaugings_vs_rating <- NULL
  stage <- NULL
  gaugings <- NULL
  ratings <- NULL
  in_force <- NULL
  top_stage <- NULL
  # With only the WISKI ID, the stage is kept as stage_<id>.csv in data_folder: downloaded the
  # first time, read from there after.
  if (is.null(stage_file) && !is.null(flow_station_wiski)) {
    stage_file <- paste0("stage_", flow_station_wiski, ".csv")
  }
  # The gaugings and the ratings: a file name in data_folder, a data frame as exported, or one
  # reach.rate has already read (it has the columns reach.rate gives).
  read_or_take <- function(x, read, made_by_read) {
    .rain_read_or_take(x, read, made_by_read, data_folder)
  }
  record_skip <- .rain_record_skip(stage_file, step_hours,
                                           requireNamespace("reach.rate", quietly = TRUE))
  if (is.null(record_skip)) {
    stage_path <- here(stage_file)
    if (!file.exists(stage_path) && !is.null(flow_station_wiski)) {
      if (!requireNamespace("reach.io", quietly = TRUE)) {
        stop("Downloading the stage needs the reach.io package: ",
             "remotes::install_github(\"JonPayneEA/reach.io\").",
             call. = FALSE)
      }
      # The station's 15-minute level measure, the qualified one first; a year at a time, each
      # request after a pause, as the EA asks.
      .rain_download_stage(
        flow_station_wiski, stage_path, period_from, period_to,
        find = function(id) {
          Sys.sleep(1)
          reach.io::find_stations(wiski_ids = id)
        },
        chunks = reach.io::make_date_chunks,
        fetch = function(measure, from, to) {
          Sys.sleep(1)
          reach.io::fetch_readings(measure, from, to)
        },
        say = say)
    }
    if (!file.exists(stage_path)) {
      stop("Cannot find ", stage_path, ". Set flow_station_wiski to download it.", call. = FALSE)
    }
    stage_series <- read_hydro_series(stage_path)
    stage <- stage_series$value[match(as.numeric(time), as.numeric(stage_series$time))]

    # The gaugings, and the rating's top from the highest of them unless top_stage_m is set.
    if (!is.null(gaugings_file)) {
      gaugings <- read_or_take(gaugings_file,
                               function(x) reach.rate::read_gaugings(x, quiet = TRUE),
                               c("stage_m", "discharge_cms", "station_id"))
      gaugings <- .rain_gaugings(gaugings, gauging_station_id)
    }
    top_stage <- if (!is.null(top_stage_m)) {
      top_stage_m
    } else if (!is.null(gaugings)) {
      max(gaugings$stage_m)
    }

    # The station's ratings, and the gaugings against the one in force (the one starting last).
    if (!is.null(ratings_file)) {
      limbs <- read_or_take(ratings_file,
                            reach.rate::read_operational_ratings,
                            c("rating_key", "lower_level", "upper_level", "C", "a", "n"))
      if (!is.null(rating_station_id)) limbs <- limbs[limbs$station_id %in% rating_station_id, ]
      if (!nrow(limbs)) {
        stop("No ratings for station ", rating_station_id, " in ratings_file.",
             call. = FALSE)
      }
      ratings <- reach.rate::operational_rating_tables(limbs)
      if (!length(ratings$tables)) {
        stop("None of the station's ratings in ratings_file could be built.", call. = FALSE)
      }
      if (!is.null(gaugings)) {
        in_force <- .rain_in_force(limbs, ratings$tables)
        compared <- reach.rate::compare_gaugings_to_rating(ratings$tables[[in_force]], gaugings)
        gaugings_vs_rating <- as.data.frame(compared$limbs)
        gaugings_vs_rating$rating <- in_force
        data.table::fwrite(compared$gaugings[, c("observation_time", "stage_m", "discharge_cms",
                                     "discharge_predicted_cms", "residual_pct", "within_tol")],
               .rain_out(output_folder, "gaugings_vs_rating.csv"))
      }
    }

    # Dry steps: no more than dry_rain_mm over the last dry_hours of the rain given, if any.
    dry <- if (!is.null(dry_rain)) .rain_dry_steps(dry_rain, step_hours, dry_hours, dry_rain_mm)

    record <- data.frame(time = time,
                         stage_m = stage,
                         discharge_cms = ifelse(is.finite(flow) & flow >= 0, flow, NA_real_))
    record_check <- tryCatch(
      reach.rate::check_flow_record(record,
                                    top_stage_m = top_stage,
                                    bankfull_stage_m = bankfull_stage_m,
                                    stage_uncertainty_m = stage_uncertainty_m,
                                    dry = dry,
                                    ratings = ratings),
      error = function(e) {
        record_skip <<- conditionMessage(e)
        NULL
      })
    if (!is.null(record_check)) {
      checks <- as.data.frame(reach.rate::assessment_checks(record_check$assessment))
      data.table::fwrite(checks[, c("check_id", "status", "message")],
             .rain_out(output_folder, "record_checks.csv"))
      data.table::fwrite(record_check$periods, .rain_out(output_folder, "record_periods.csv"))
      data.table::fwrite(record_check$revisions, .rain_out(output_folder, "record_revisions.csv"))
      data.table::fwrite(record_check$off_curve, .rain_out(output_folder, "record_off_curve.csv"))

      # HOW TO READ record_curves.png: inst/notes/rain_comparison_plots.R
      if (nrow(record_check$periods) > 1 || nrow(record_check$off_curve) > 0) {
        png_of("record_curves.png", function() print(ggplot2::autoplot(record_check)))
      }
    }
  }

  # Whether the rating needs more work, and which, on the record and the gaugings alone: the
  # rain module adds the water balance's view.
  follow_up <- rating_follow_up(NULL, record_check = record_check, gaugings = gaugings_vs_rating)
  say("  rating: %s", follow_up$verdict)

  # The candidate rating: fitted from the gaugings at the breakpoints of the rating in force (as
  # many as the gaugings span), so the two compare limb by limb; assessed, exported and written
  # up for review in candidate_rating/; and, with stage, the flow it gives, for the rain module
  # to work the balance out again on. It is evidence for the team who own the rating, not a
  # replacement.
  candidate <- NULL
  candidate_flow <- NULL
  rating_band_share <- NULL
  band <- NULL
  band_curve <- NULL
  band_source <- NULL
  band_label <- NULL
  structure_range <- NULL
  candidate_compared <- NULL
  candidate_note <- NULL
  candidate_folder <- file.path(output_folder, "candidate_rating")
  want_candidate <- switch(candidate_rating,
                           auto = follow_up$verdict == "fit a candidate rating",
                           always = TRUE,
                           never = FALSE,
                           stop("candidate_rating must be \"auto\", \"always\" or \"never\".",
                                call. = FALSE))
  candidate_skip <- if (!want_candidate) {
    if (candidate_rating == "never") {
      "candidate_rating is \"never\""
    } else {
      "the gaugings do not call for one"
    }
  } else if (is.null(gaugings)) {
    paste("it needs gaugings_file, and stage (stage_file or flow_station_wiski) for the check",
          "that reads it")
  }
  if (is.null(candidate_skip)) {
    say("  fitting a candidate rating from %d gaugings", nrow(gaugings))
    dir.create(candidate_folder, showWarnings = FALSE)
    # reach.rate's rating_uncertainty() gives the band source by source; an older reach.rate
    # has only the bootstrap.
    has_e2 <- exists("rating_uncertainty", envir = asNamespace("reach.rate"), inherits = FALSE)
    in_force_table <- if (!is.null(in_force)) ratings$tables[[in_force]]
    breaks <- if (!is.null(in_force_table)) {
      b <- sort(in_force_table@table$lower_level)[-1]
      b[b > min(gaugings$stage_m) & b < max(gaugings$stage_m)]
    }
    # The fit's own warnings (a limb's bootstrap draws that failed, say) go to the report.
    note_warning <- function(w) {
      candidate_note <<- c(candidate_note, sub("\\s+$", "", conditionMessage(w)))
      invokeRestart("muffleWarning")
    }
    candidate <- withCallingHandlers(
      tryCatch(
        reach.rate::fit_rating(gaugings,
                               controls = if (length(breaks)) breaks,
                               breakpoint_origin = "existing_rating",
                               n_boot = if (has_e2) 0L else candidate_boot,
                               seed = 1,
                               quiet = TRUE),
        error = function(e) {
          # Too few gaugings on some limb: one limb over them all, said so in the report.
          candidate_note <<- c(candidate_note,
                               sprintf(paste("The rating in force's breakpoints (%s m) could not",
                                             "be fitted (%s), so the candidate has one limb."),
                                       toString(round(breaks, 3)), conditionMessage(e)))
          reach.rate::fit_rating(gaugings,
                                 n_boot = if (has_e2) 0L else candidate_boot,
                                 seed = 1,
                                 quiet = TRUE)
        }),
      warning = note_warning)
    candidate_assessment <- reach.rate::assess_rating(candidate)
    reach.rate::export_rating(candidate,
                              candidate_assessment,
                              file.path(candidate_folder, "export"),
                              overwrite = TRUE)
    # The review page needs rmarkdown, knitr and pandoc; without them the export still stands.
    if (requireNamespace("rmarkdown", quietly = TRUE) &&
          requireNamespace("knitr", quietly = TRUE) && rmarkdown::pandoc_available()) {
      reach.rate::rating_report(candidate,
                                candidate_assessment,
                                path = file.path(candidate_folder, "rating_report.html"),
                                title = "Candidate rating from the gaugings",
                                overwrite = TRUE)
    } else {
      candidate_note <- c(candidate_note,
                          paste("The review page needs rmarkdown, knitr and pandoc; install",
                                "them to have rating_report.html written."))
    }
    if (!is.null(in_force_table)) {
      candidate_compared <- reach.rate::compare_ratings(in_force_table, candidate)
      data.table::fwrite(candidate_compared$discharge,
                         file.path(candidate_folder, "candidate_vs_in_force.csv"))
    }
    # The flow the candidate gives from the stage, for the balance on it in the rain module.
    if (!is.null(stage)) {
      has_stage <- is.finite(stage)
      candidate_flow <- rep(NA_real_, length(stage))
      # Stages beyond the gaugings are extrapolated: said in the report, not left as a warning.
      candidate_flow[has_stage] <- withCallingHandlers(
        logger::with_log_threshold(
          reach.rate::apply_rating(candidate, data.frame(stage = stage[has_stage]))$discharge,
          threshold = logger::WARN),
        warning = function(w) {
          candidate_note <<- c(candidate_note, sub("\\s+$", "", conditionMessage(w)))
          invokeRestart("muffleWarning")
        })
    }

    # The candidate's band, at each stage the record reaches (or, without stage, every centimetre
    # the gaugings span), with the steps at each: the combined band (sampling and the shared
    # gauging error) where gauging_uncertainty is given, the sampling band where it is not.
    # Neither has stage error in it, so it is a lower bound.
    lims <- NULL
    if (candidate_boot > 0) {
      quietly <- .rain_quietly
      # With reach.rate's rating_uncertainty(), the combined band where the shared gauging error
      # is given, else sampling, and the range of other reasonable structures (a range, not an
      # interval); otherwise the bootstrap's band, sampling only.
      candidate_band <- .rain_candidate_band(
        candidate, stage, gaugings, has_e2, candidate_boot, gauging_uncertainty, gauging_group,
        rr = list(rating_uncertainty = if (has_e2) reach.rate::rating_uncertainty,
                  uncertainty_bands = if (has_e2) reach.rate::uncertainty_bands,
                  rating_bootstrap = reach.rate::rating_bootstrap,
                  apply_rating_interval = reach.rate::apply_rating_interval))
      candidate_note <- c(candidate_note, candidate_band$notes)
      hs <- candidate_band$hs
      n_at <- candidate_band$n_at
      gauged <- candidate_band$gauged
      lims <- candidate_band$lims
      band_source <- candidate_band$band_source
      structure_range <- candidate_band$structure_range
      if (!is.null(candidate_band$bands_all)) {
        data.table::fwrite(candidate_band$bands_all,
                           file.path(candidate_folder, "candidate_uncertainty.csv"))
        data.table::fwrite(candidate_band$sources_done,
               file.path(candidate_folder, "candidate_uncertainty_sources.csv"))
      }
    }
    band_label <- .rain_band_label(band_source, gauging_uncertainty)
    if (!is.null(lims)) {
      summary_of_band <- .rain_band_summary(
        hs, n_at, lims, with_stage = !is.null(stage),
        in_force_cms = if (!is.null(in_force_table)) {
          quietly(reach.rate::apply_rating(in_force_table, data.frame(stage = hs))$discharge)
        },
        gauged = gauged)
      band_curve <- summary_of_band$curve
      rating_band_share <- summary_of_band$share
      band <- summary_of_band$band
      data.table::fwrite(band_curve, file.path(candidate_folder, "candidate_band.csv"))
    }
  }

  # With the band, the follow-up again: the band, not the rule of thumb, decides whether to
  # refit.
  if (!is.null(band)) {
    follow_up <- rating_follow_up(NULL, record_check = record_check,
                                  gaugings = gaugings_vs_rating, band = band)
    say("  rating, with the candidate's band: %s", follow_up$verdict)
  }
  data.table::fwrite(follow_up$findings, .rain_out(output_folder, "rating_follow_up.csv"))

  # HOW TO READ candidate_band.png: inst/notes/rain_comparison_plots.R
  if (!is.null(band_curve)) png_of("candidate_band.png", function() {
    b <- band_curve[order(band_curve$stage_m), ]
    b$lower_cms <- pmax(b$lower_cms, 1e-4)
    pos <- function(x) x[is.finite(x) & x > 0]
    graphics::par(mfrow = c(1, 2), mar = c(4.5, 4.5, 2, 1))
    graphics::plot(range(pos(c(b$median_cms, b$upper_cms, b$in_force_cms,
                               gaugings$discharge_cms))) * c(0.7, 1),
                   range(b$stage_m, gaugings$stage_m),
                   type = "n",
                   log = "x",
                   xlab = "Flow, m3/s (log scale)",
                   ylab = "Stage, m",
                   main = "The candidate rating, its band, and the rating in force")
    graphics::polygon(c(b$lower_cms, rev(b$upper_cms)),
                      c(b$stage_m, rev(b$stage_m)),
                      col = grDevices::adjustcolor("#1B6F80", 0.25),
                      border = NA)
    graphics::lines(b$median_cms, b$stage_m, col = "#1B6F80", lwd = 2)
    if (!is.null(b$in_force_cms)) {
      graphics::lines(b$in_force_cms, b$stage_m, col = "#B3261E", lwd = 1.5)
    }
    graphics::points(gaugings$discharge_cms, gaugings$stage_m, pch = 19, cex = 0.7)
    graphics::abline(h = max(gaugings$stage_m), lty = 2, col = "grey40")
    graphics::legend("topleft",
                     bty = "n",
                     cex = 0.75,
                     c("Candidate", sprintf("Its 95%% band (%s)", band_label), "Rating in force",
                       "Gaugings", "Highest gauging"),
                     col = c("#1B6F80", grDevices::adjustcolor("#1B6F80", 0.25), "#B3261E",
                             "black", "grey40"),
                     lwd = c(2, 8, 1.5, NA, 1),
                     lty = c(1, 1, 1, NA, 2),
                     pch = c(NA, NA, NA, 19, NA))
    # The gaugings against both ratings, by date.
    when <- gaugings$observation_time
    if (is.null(when) || !any(!is.na(when))) {
      graphics::plot.new()
      graphics::text(0.5, 0.5, "The gaugings carry no dates.")
      return(invisible())
    }
    at <- function(curve) {
      stats::approx(b$stage_m, curve, xout = gaugings$stage_m, rule = 2)$y
    }
    res_c <- 100 * (gaugings$discharge_cms / at(b$median_cms) - 1)
    res_f <- if (!is.null(b$in_force_cms)) 100 * (gaugings$discharge_cms / at(b$in_force_cms) - 1)
    yr <- range(c(-25, 25, res_c, res_f), finite = TRUE)
    graphics::plot(when, res_c, ylim = yr, pch = 19, col = "#1B6F80", cex = 0.8, xlab = "",
                   ylab = "Gauged flow against the rating, %",
                   main = "The gaugings against each rating, by date")
    if (!is.null(res_f)) graphics::points(when, res_f, pch = 1, col = "#B3261E", cex = 0.8)
    graphics::abline(h = 0, col = "grey50")
    graphics::abline(h = c(-10, 10), lty = 3, col = "grey70")
    graphics::legend("topleft", bty = "n", cex = 0.75,
                     c("Against the candidate", if (!is.null(res_f)) "Against the rating in force"),
                     pch = c(19, if (!is.null(res_f)) 1),
                     col = c("#1B6F80", if (!is.null(res_f)) "#B3261E"))
  }, width = 2000)

  mget(c("record_check", "record_skip", "gaugings_vs_rating", "stage", "stage_path", "gaugings",
         "in_force", "top_stage", "follow_up", "candidate", "candidate_flow", "candidate_note",
         "candidate_skip", "rating_band_share", "band", "band_curve", "band_source",
         "band_label", "structure_range", "candidate_folder"),
       envir = environment())
}

# The rating module's files from its results: the candidate's flow, handoff.yml, the report and
# settings_used.yml; index.md too in a catchment's folder. `read` names the modules whose
# hand-offs the run read. Returns the pdm_rating_review.
.rating_finish <- function(core, s, time, report, say, read = character(0)) {
  folder <- s$output_folder
  if (!is.null(core$candidate_flow)) {
    dir.create(file.path(folder, "series"), showWarnings = FALSE)
    data.table::fwrite(data.frame(time = format(time, "%Y-%m-%d %H:%M:%S", tz = "UTC"),
                                  value = core$candidate_flow),
                       file.path(folder, "series", "candidate_flow.csv"))
  } else {
    unlink(file.path(folder, "series", "candidate_flow.csv"))
  }
  handoff <- .rating_handoff(core, s, read)
  yaml::write_yaml(handoff, file.path(folder, "handoff.yml"), precision = 15)
  if (report) {
    write_report(.rating_report_blocks(core, s, handoff), folder, "Rating review",
                 summary = "summary.md")
    say("Written to %s. Read report.html (or summary.md).", normalizePath(folder))
  }
  used <- lapply(unclass(s), function(v) {
    if (is.data.frame(v)) sprintf("(a data frame given in R, %d rows)", nrow(v)) else v
  })
  yaml::write_yaml(used, file.path(folder, "settings_used.yml"))
  if (identical(basename(folder), "2_rating")) catchment_status(dirname(folder))
  structure(c(list(settings = s), core[c("record_check", "record_skip", "gaugings_vs_rating",
                                         "in_force", "follow_up", "candidate", "candidate_skip",
                                         "band_curve")],
              list(handoff = handoff, folder = folder)),
            class = "pdm_rating_review")
}

# What 2_rating/handoff.yml holds, as a list ready for YAML: the record check's findings, the
# gaugings against the rating, the candidate and its band, the mask, the follow-up and the
# warnings, with the module's record.
.rating_handoff <- function(core, s, read) {
  stamp <- function(x) format(x, "%Y-%m-%d %H:%M", tz = "UTC")
  rows <- function(d) if (!is.null(d) && nrow(d)) lapply(seq_len(nrow(d)), function(i) {
    lapply(as.list(d[i, , drop = FALSE]), function(v) if (is.factor(v)) as.character(v) else v)
  })
  rc <- core$record_check
  record <- if (!is.null(rc)) {
    r <- unclass(.diagnosis_record(rc))
    r$revisions <- as.list(stamp(r$revisions))
    r$revision_kinds <- as.list(as.character(r$revision_kinds))
    r$dry_rise_months <- as.list(r$dry_rise_months)
    r$winter_rise_months <- as.list(r$winter_rise_months)
    lapply(r, function(v) if (is.atomic(v) && length(v) == 1 && is.na(v)) NULL else v)
  }
  g <- core$gaugings
  band <- .rain_handoff_band(core$band_curve, core$band_label)
  off <- if (!is.null(rc)) rc$off_curve
  mask <- if (!is.null(off) && nrow(off)) {
    lapply(seq_len(nrow(off)), function(i) {
      list(from = stamp(off$start[i]), to = stamp(off$end[i]),
           reason = "flow off the applied rating")
    })
  }
  fu <- core$follow_up
  warnings <- c(
    if (isTRUE(fu$action_needed)) sprintf("Rating: %s. %s", fu$verdict, fu$why),
    if (!is.null(core$record_skip)) {
      sprintf("The flow record was not checked: %s.", core$record_skip)
    },
    if (is.null(core$candidate) && fu$verdict == "fit a candidate rating") {
      sprintf("No candidate rating was fitted: %s.", core$candidate_skip)
    })
  headline <- paste0(fu$verdict,
                     if (!is.null(core$candidate)) {
                       sprintf("; a candidate fitted from %d gaugings", nrow(core$gaugings))
                     },
                     if (!is.null(rc)) {
                       sprintf("; %.1f%% of the flow off the curve",
                               100 * .diagnosis_record(rc)$off_curve_share)
                     })
  list(
    module = .module_record("2_rating", headline, dirname(s$output_folder), read),
    made_by = sprintf("review_rating(), pdmS7 %s", utils::packageVersion("pdmS7")),
    made_on = format(Sys.Date()),
    step_hours = s$step_hours,
    period = c(s$period_from, s$period_to),
    stage = if (!is.null(core$stage_path) && file.exists(core$stage_path)) {
      normalizePath(core$stage_path)
    },
    record = record,
    record_skipped = core$record_skip,
    gaugings_vs_rating = rows(core$gaugings_vs_rating),
    in_force = core$in_force,
    gauged = if (!is.null(g) && nrow(g)) {
      list(count = nrow(g),
           lowest_stage_m = min(g$stage_m),
           highest_stage_m = max(g$stage_m),
           highest_m3s = max(g$discharge_cms))
    },
    top_stage_m = core$top_stage,
    candidate = list(
      fitted = !is.null(core$candidate),
      skipped = if (is.null(core$candidate)) core$candidate_skip,
      notes = as.list(core$candidate_note),
      band_label = core$band_label,
      band_share = core$rating_band_share,
      structure_range = core$structure_range,
      band_file = if (!is.null(core$band_curve)) "candidate_rating/candidate_band.csv",
      flow_file = if (!is.null(core$candidate_flow)) "series/candidate_flow.csv"),
    rating_band = if (!is.null(band$band)) {
      list(source = band$source, q = band$band$q, lower = band$band$lower,
           upper = band$band$upper)
    },
    mask = mask,
    follow_up = list(verdict = fu$verdict, action_needed = fu$action_needed, why = fu$why),
    warnings = as.list(warnings))
}

# 2_rating/handoff.yml read back for the rain module: the record summary (a
# pdm_record_summary, which balance_diagnosis() and rating_follow_up() take for the record
# check), the gaugings' limbs, the candidate's band against the rating in force (rebuilt from
# candidate_band.csv over the gauged stages), its flow on `time`, the stage on `time`, and the
# rest as the file has it. A series at a shorter step than `time`'s (`step_hours`) is
# averaged over each step, NA where any of its values is. NULL when there is no hand-off.
.rating_read_handoff <- function(folder, time = NULL, step_hours = NULL) {
  file <- file.path(folder, "handoff.yml")
  if (!file.exists(file)) return(NULL)
  h <- yaml::read_yaml(file)
  record <- NULL
  if (!is.null(h$record)) {
    r <- unclass(.diagnosis_record(NULL))
    for (k in names(r)) {
      v <- h$record[[k]]
      if (is.null(v) || !length(v)) next
      r[[k]] <- switch(k,
                       revisions = as.POSIXct(unlist(v), tz = "UTC", format = "%Y-%m-%d %H:%M"),
                       revision_kinds = , dry_rise_months = , winter_rise_months =
                         as.character(unlist(v)),
                       bankfull_peaks = , unknown_periods = as.integer(v),
                       as.numeric(v))
    }
    record <- structure(r, class = "pdm_record_summary")
  }
  limbs <- if (length(h$gaugings_vs_rating)) {
    do.call(rbind, lapply(h$gaugings_vs_rating, function(r) {
      as.data.frame(lapply(r, function(v) if (is.null(v)) NA else v), stringsAsFactors = FALSE)
    }))
  }
  band <- NULL
  band_file <- h$candidate$band_file
  if (!is.null(band_file) && file.exists(file.path(folder, band_file)) && !is.null(h$gauged)) {
    b <- as.data.frame(data.table::fread(file.path(folder, band_file)))
    if (!is.null(b$in_force_cms)) {
      within <- b$stage_m >= h$gauged$lowest_stage_m & b$stage_m <= h$gauged$highest_stage_m
      band <- data.frame(stage_m = b$stage_m, weight = b$steps * b$in_force_cms,
                         in_force_cms = b$in_force_cms, lower_cms = b$lower_cms,
                         upper_cms = b$upper_cms)[within, ]
    }
  }
  on_time <- function(path) {
    if (is.null(time) || is.null(path) || !file.exists(path)) return(NULL)
    x <- read_hydro_series(path)
    if (is.null(step_hours) || isTRUE(all.equal(step_hours, h$step_hours))) {
      return(x$value[match(as.numeric(time), as.numeric(x$time))])
    }
    bucket <- floor(as.numeric(x$time) / (step_hours * 3600))
    per_step <- round(step_hours / h$step_hours)
    means <- tapply(x$value, bucket, function(v) {
      if (length(v) == per_step && !anyNA(v)) mean(v) else NA_real_
    })
    at <- match(floor(as.numeric(time) / (step_hours * 3600)), as.numeric(names(means)))
    as.numeric(means[at])
  }
  list(handoff = h,
       file = file,
       record = record,
       limbs = limbs,
       band = band,
       band_share = if (length(h$candidate$band_share)) as.numeric(unlist(h$candidate$band_share)),
       candidate_flow = on_time(if (!is.null(h$candidate$flow_file)) {
         file.path(folder, h$candidate$flow_file)
       }),
       stage = on_time(h$stage),
       mask = if (length(h$mask)) {
         data.frame(from = vapply(h$mask, function(m) as.character(m$from), ""),
                    to = vapply(h$mask, function(m) as.character(m$to), ""),
                    reason = vapply(h$mask, function(m) as.character(m$reason), ""))
       },
       rating_band = if (length(h$rating_band$q)) {
         data.frame(q = as.numeric(unlist(h$rating_band$q)),
                    lower = as.numeric(unlist(h$rating_band$lower)),
                    upper = as.numeric(unlist(h$rating_band$upper)))
       },
       rating_band_source = h$rating_band$source,
       follow_up = h$follow_up)
}

# The rating review's report blocks.
.rating_report_blocks <- function(core, s, handoff) {
  list2env(core, environment())
  notes_file <- system.file("notes", "rain_comparison_plots.R", package = "pdmS7")
  notes <- if (nzchar(notes_file)) read_plot_notes(notes_file) else list()
  plot_blocks <- function(file, caption) {
    path <- .rain_out(s$output_folder, file)
    if (!file.exists(path)) return(list())
    note <- notes[[file]]
    c(list(report_image(path, caption)),
      if (!is.null(note) && nzchar(note$text)) list(report_text(note$text)),
      if (!is.null(note) && length(note$points)) list(report_list(note$points)))
  }
  alert <- function(text, ok) in_summary(report_alert(text, ok))
  c(
    list(report_heading("Is the rating right", 1),
         in_summary(report_text(sprintf(paste(
           "The flow record from %s to %s checked against the rating it was made with, and",
           "the rating in force tested against the gaugings. The rain module reads what is",
           "found here for its water balance, and calibration for the rating's band and the",
           "flow to leave out (handoff.yml)."), s$period_from, s$period_to))),
         alert(sprintf("Rating: %s. %s", follow_up$verdict, follow_up$why),
               !follow_up$action_needed),
         in_summary(report_table(follow_up$findings[, c("status", "check", "finding", "action")],
                                 caption = paste("Whether the rating needs more work: act, ask,",
                                                 "note or fine")))),
    if (!is.null(record_check)) {
      c(list(report_heading("The flow record"),
             report_table(as.data.frame(reach.rate::assessment_checks(
               record_check$assessment))[, c("check_id", "status", "message")],
               caption = "The flow record checked with reach.rate")),
        plot_blocks("record_curves.png", "The rating read back from the record"))
    } else {
      list(alert(sprintf("The flow record was not checked: %s.", record_skip), FALSE))
    },
    if (!is.null(gaugings_vs_rating)) {
      list(report_heading("The gaugings against the rating in force"),
           report_table(gaugings_vs_rating[, c("rating", "limb", "lower_level", "upper_level",
                                               "n_gaugings", "median_residual_pct",
                                               "share_within_tol")],
                        caption = "Gaugings against the rating in force, limb by limb"))
    },
    if (!is.null(candidate)) {
      list(report_heading("A candidate rating from the gaugings"),
           report_text(sprintf(paste("Fitted from %d gaugings%s, for the hydrometry team to",
                                     "review: candidate_rating/rating_report.html is the review",
                                     "page, candidate_rating/export/ the rating itself, and",
                                     "candidate_vs_in_force.csv the two set side by side. A",
                                     "water balance alone should not change an operational",
                                     "rating: this is evidence for the team who own it."),
                               nrow(gaugings),
                               if (!is.null(in_force)) {
                                 sprintf(paste(" with the breakpoints of the rating in force",
                                               "(%s) that the gaugings span"),
                                         in_force)
                               } else {
                                 ""
                               })))
    },
    if (!is.null(rating_band_share)) {
      list(in_summary(report_text(sprintf(paste(
        "Its 95%% band, %s, over the record's stage, puts a year's flow within %+.1f%% to",
        "%+.1f%% of the candidate's: the rain module adds it to the flow's bound in its water",
        "balance. Stage error is not in it."),
        band_label, 100 * rating_band_share[1], 100 * rating_band_share[2]))))
    },
    if (!is.null(structure_range)) {
      list(report_text(sprintf(paste("Other reasonable structures (the other objective, a limb",
                                     "fewer, a breakpoint moved) put the curve %+.1f%% to %+.1f%%",
                                     "from the candidate over the gauged range: a range, not an",
                                     "interval (candidate_uncertainty.csv)."),
                               100 * structure_range[1], 100 * structure_range[2])))
    },
    if (length(candidate_note)) list(report_list(candidate_note)),
    if (is.null(candidate) && follow_up$verdict == "fit a candidate rating") {
      list(alert(sprintf("No candidate rating was fitted: %s.", candidate_skip), FALSE))
    },
    plot_blocks("candidate_band.png", "The candidate rating, its band, and the rating in force"))
}

#' @export
print.pdm_rating_review <- function(x, ...) {
  cat("Rating review in ", x$folder, "\n", sep = "")
  if (!is.null(x$record_skip)) cat("  Record not checked: ", x$record_skip, "\n", sep = "")
  print(x$follow_up)
  cat(if (!is.null(x$candidate)) "  A candidate rating was fitted: candidate_rating/\n" else
    sprintf("  No candidate rating: %s\n", x$candidate_skip %||% "not called for"))
  invisible(x)
}

# The practice catchment's rating data, at 15 minutes, from .rain_practice_data()'s hourly
# flow: the flow interpolated onto 15 minutes; the stage the rating in force gives it (Q =
# C (h - a)^n, a = 0.10 m, C = 8 and n = 1.6 to 0.8 m, n = 1.8 above with C set so the limbs
# meet); and 40 gaugings, 25 below 0.8 m and 15 from 0.8 to 1.05 m, of a true rating that
# rises to 12% above the one in force from 0.8 to 1.0 m, each with 4% error. The highest
# gauging sits below the record's highest stage, so some flow lies above the top.
.rating_practice_data <- function(site = .rain_practice_data(), seed = 2) {
  a <- 0.10
  c_low <- 8
  n_low <- 1.6
  n_high <- 1.8
  c_high <- round(c_low * (0.8 - a)^(n_low - n_high), 4)
  in_force <- function(h) {
    ifelse(h <= 0.8, c_low * pmax(h - a, 0)^n_low, c_high * pmax(h - a, 0)^n_high)
  }
  stage_of <- function(q) {
    ifelse(q <= c_low * (0.8 - a)^n_low, a + (q / c_low)^(1 / n_low),
           a + (q / c_high)^(1 / n_high))
  }
  time <- seq(min(site$time), max(site$time) + 2700, by = 900)
  hourly <- stats::approx(as.numeric(site$time), site$flow, xout = as.numeric(time), rule = 2)$y
  stage <- round(stage_of(hourly), 3)
  flow <- round(in_force(stage), 4)
  set.seed(seed)
  h <- c(stats::runif(25, min(stage), 0.8), stats::runif(15, 0.8, 1.05))
  truth <- in_force(h) * (1 + 0.12 * pmin(pmax((h - 0.8) / 0.2, 0), 1))
  when <- sort(time[sample(seq_along(time), length(h))])
  gaugings <- data.frame(`Station number` = "PRACTICE", `Station name` = "Practice Brook",
                         Date = format(when, "%d/%m/%Y", tz = "UTC"),
                         Time = format(when, "%H:%M:%S", tz = "UTC"),
                         Stage = round(h, 3),
                         Flow = signif(truth * exp(stats::rnorm(length(h), 0, 0.04)), 4),
                         check.names = FALSE)
  ratings <- data.frame(ID = 1, FFFSLocID = "PRACTICE", FFFSLocName = "Practice Brook",
                        StartDate = "01/01/2000 00:00", EndDate = "",
                        LowerLevel = c(a, 0.8), UpperLevel = c(0.8, 999), A = a,
                        B = c(n_low, n_high), C = c(c_low, c_high))
  list(time = time, stage = stage, flow = flow, gaugings = gaugings, ratings = ratings)
}

# Writes the practice rating data into data_dir: stage.csv, flow_15min.csv, gaugings.csv and
# ratings.csv, each only if missing. Returns the paths kept as they were.
.write_rating_practice <- function(data_dir) {
  r <- .rating_practice_data()
  stamp <- format(r$time, "%Y-%m-%d %H:%M:%S", tz = "UTC")
  kept <- character(0)
  put <- function(name, d) {
    path <- file.path(data_dir, name)
    if (file.exists(path)) kept <<- c(kept, path) else data.table::fwrite(d, path)
  }
  put("stage.csv", data.frame(time = stamp, value = format(r$stage, nsmall = 3, trim = TRUE)))
  put("flow_15min.csv", data.frame(time = stamp, value = format(r$flow, trim = TRUE)))
  put("gaugings.csv", r$gaugings)
  put("ratings.csv", r$ratings)
  kept
}

# rating.yml for a catchment folder: the template, filled in for the practice data when asked.
.catchment_rating_yml <- function(practice) {
  template <- readLines(system.file("examples", "rating.yml", package = "pdmS7"), warn = FALSE)
  if (!practice) return(template)
  fill <- c("  flow_file:" = "  flow_file: flow_15min.csv  # the practice flow at 15 minutes",
            "  stage_file:" = "  stage_file: stage.csv",
            "  gaugings_file:" = "  gaugings_file: gaugings.csv",
            "  ratings_file:" = "  ratings_file: ratings.csv")
  for (key in names(fill)) {
    at <- which(startsWith(template, key))
    .check(length(at) == 1, paste("The example rating settings have changed; cannot fill:", key))
    template[at] <- fill[[key]]
  }
  c("# Practice settings, made by new_catchment(practice = TRUE): ready to run. The data are",
    "# made up. On purpose, the gaugings above 0.8 m sit up to 12% above the rating in force.",
    template)
}
