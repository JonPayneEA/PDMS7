# ============================================================ #
# Tool:         catchment
# Description:  One folder a catchment, one folder a module: new_catchment() sets the folder
#               up, catchment_status() reads what each module left and writes index.md, the
#               catchment's front door; and the helpers that place a module's files
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-12-05
# Tier:         1
# Inputs:       A catchment folder
# Outputs:      rain.yml, rating.yml, site.yml, postproc.yml and the data folder; index.md;
#               a pdm_catchment_status
# Dependencies: tools, utils, yaml
# ============================================================ #

# The modules, in the order the evidence flows in. Each is a folder of the catchment's; one not
# run is absent.
.modules <- c("1_rain", "2_rating", "3_checks", "4_calibration", "5_diagnostics",
              "6_uncertainty", "7_postprocessing")

# The rain comparison's downloads and radar extracts, kept between runs so a second run is quick.
.rain_cache_files <- c("gauge_downloads.csv", "radar_extract.csv", "radar_extract_files.txt",
                       "radar_cells.rds", "radar_merge.csv", "radar_merge_key.txt",
                       "radar_ked.csv", "radar_ked_key.txt")

# Where a file of the rain comparison's goes in its output folder: the cache to cache/, every
# other CSV to tables/, every PNG to plots/, the rest at the top. The subfolder is made when
# missing. A cache file left at the top by pdmS7 0.71 or earlier is moved into cache/, so an
# old folder keeps its downloads and extracts.
.rain_out <- function(folder, name) {
  sub <- ifelse(name %in% .rain_cache_files, "cache",
                ifelse(grepl("\\.csv$", name), "tables",
                       ifelse(grepl("\\.png$", name), "plots", "")))
  path <- ifelse(nzchar(sub), file.path(folder, sub, name), file.path(folder, name))
  for (d in unique(dirname(path[nzchar(sub)]))) {
    dir.create(d, recursive = TRUE, showWarnings = FALSE)
  }
  old <- file.path(folder, name)
  move <- sub == "cache" & file.exists(old) & !file.exists(path)
  if (any(move)) file.rename(old[move], path[move])
  path
}

# A module's record of its run, kept in its handoff.yml: when it ran, with which pdmS7, its
# headline for index.md, and the checksum of every earlier module's hand-off it read, so
# catchment_status() can tell when one of those has been run again since.
.module_record <- function(module, headline, catchment = NULL, read = character(0)) {
  sums <- if (!is.null(catchment) && length(read)) .handoff_checksums(catchment, read)
  c(list(name = module,
         run = format(Sys.time(), "%Y-%m-%d %H:%M", tz = "UTC"),
         pdmS7 = as.character(utils::packageVersion("pdmS7")),
         headline = as.character(headline)),
    if (length(sums)) list(read = as.list(sums)))
}

# The checksums of the named modules' hand-offs in a catchment folder, those that exist.
.handoff_checksums <- function(catchment, modules) {
  files <- file.path(catchment, modules, "handoff.yml")
  have <- file.exists(files)
  stats::setNames(unname(tools::md5sum(files[have])), modules[have])
}

#' Set up a catchment's folder
#'
#' Makes the folder every module of a catchment works in: `data/` for the inputs, `rain.yml`
#' for the rain comparison ([compare_rain()], the `1_rain` module), `rating.yml` for the
#' rating's review ([review_rating()], `2_rating`), `site.yml` for the calibration
#' ([check_record()], [calibrate_site()], [diagnose_site()] and [input_uncertainty()],
#' `3_checks` to `6_uncertainty`), and `postproc.yml` for the error correction
#' ([postprocess_site()], `7_postprocessing`), each from its template. Each module writes its own
#' numbered folder beside them when it runs, and [catchment_status()] writes `index.md`, which
#' says what has been run and what is out of date. Existing files are never overwritten.
#'
#' A module's folder always has the same shape: `report.html` and `summary.md` (its findings),
#' `handoff.yml` (all a later module reads of it), `settings_used.yml`, `tables/` and `plots/`.
#' `1_rain` adds `series/`, the catchment rain, and `cache/`, the downloads kept between runs.
#'
#' With `practice = TRUE` the folder is ready to run at once, on the practice catchment of
#' [new_rain_site()]: two years of hourly made-up data and four gauges, Hill Farm's clock three
#' hours late and Church Green's funnel blocked from October to December 2011. Its rating data
#' are at 15 minutes (`stage.csv`, `flow_15min.csv`, `gaugings.csv` and `ratings.csv`), with
#' the gaugings above 0.8 m up to 12% above the rating in force. `site.yml` is filled in for
#' it, with no rain of its own: it takes the rain `1_rain` recommends.
#'
#' ```r
#' library(pdmS7)
#' new_catchment("My_River", practice = TRUE)
#' review_rating("My_River")         # the rating, into My_River/2_rating
#' compare_rain("My_River")          # the rain comparison, into My_River/1_rain
#' check_record("My_River")          # the record checked, into My_River/3_checks
#' catchment_status("My_River")      # what has been run
#' ```
#'
#' @param folder The catchment's folder; made if it does not exist.
#' @param practice `TRUE` for made-up data and settings, ready to run.
#' @return The folder, invisibly.
#' @seealso [compare_rain()], [catchment_status()], [new_rain_site()] and [new_site()] for the
#'   settings files alone
#' @export
#' @examples
#' folder <- new_catchment(file.path(tempdir(), "My_River"))
#' list.files(folder, recursive = TRUE)
new_catchment <- function(folder, practice = FALSE) {
  .check(is.character(folder) && length(folder) == 1 && nzchar(folder),
         "folder must be the path of one folder")
  .check(isTRUE(practice) || isFALSE(practice), "practice must be TRUE or FALSE")
  made <- .write_rain_site(folder, practice)
  kept <- made$kept
  site_file <- file.path(folder, "site.yml")
  if (file.exists(site_file)) {
    kept <- c(kept, site_file)
  } else {
    writeLines(.catchment_site_yml(practice), site_file)
  }
  rating_file <- file.path(folder, "rating.yml")
  if (file.exists(rating_file)) {
    kept <- c(kept, rating_file)
  } else {
    writeLines(.catchment_rating_yml(practice), rating_file)
  }
  postproc_file <- file.path(folder, "postproc.yml")
  if (file.exists(postproc_file)) {
    kept <- c(kept, postproc_file)
  } else {
    file.copy(system.file("examples", "postproc.yml", package = "pdmS7"), postproc_file)
  }
  if (practice) kept <- c(kept, .write_rating_practice(file.path(folder, "data")))
  if (length(kept)) {
    message("Kept as they were (new_catchment() never overwrites): ",
            paste(basename(kept), collapse = ", "))
  }
  message("Set up ", normalizePath(folder), ". Next:\n",
          if (!practice) {
            paste0("  1. Put the data in ", file.path(folder, "data"),
                   " (README.txt there says what).\n",
                   "  2. Fill in section 1 of rain.yml, and of site.yml to calibrate.\n")
          },
          "  review_rating(\"", folder, "\")\n",
          "  compare_rain(\"", folder, "\")\n",
          "  catchment_status(\"", folder, "\")")
  invisible(folder)
}

# site.yml for a catchment folder: the template, with the rain taken from 1_rain rather than a
# file; for practice, filled in for the practice catchment of new_rain_site().
.catchment_site_yml <- function(practice) {
  template <- readLines(system.file("examples", "site.yml", package = "pdmS7"), warn = FALSE)
  fill <- c("  rain: rain.csv" = paste(
    "  # rain: not given, so the rain comes from 1_rain/handoff.yml beside this file,",
    "once compare_rain() has run"))
  if (practice) {
    fill <- c(fill,
      "  name:" = "  name: Practice Brook          # made-up data from new_catchment()",
      "  gauge:" = "  gauge: \"PRACTICE\"",
      "  area_km2:" = "  area_km2: 60                  # catchment area in square kilometres",
      "  step_hours:" = "  step_hours: 1                 # hourly data",
      "calibration:" = "calibration: [\"2010-10-01\", \"2011-12-31 23:00\"]",
      "validation:" = "validation: [\"2012-01-01\", \"2012-09-28 23:00\"]",
      "effort:" = "effort: quick                    # two years of practice data: a first look",
      "choices:" = "choices: auto")
  }
  for (key in names(fill)) {
    at <- which(startsWith(template, key))
    .check(length(at) == 1, paste("The example settings have changed; cannot fill:", key))
    template[at] <- fill[[key]]
  }
  c(if (practice) {
    c("# Practice settings, made by new_catchment(practice = TRUE): ready to run once",
      "# compare_rain() has written 1_rain. The two years are short, so the calibration and",
      "# validation windows are too; for a real site use whole water years.")
  }, template)
}

#' What has been run in a catchment's folder
#'
#' Reads each module's `handoff.yml` in a catchment folder made by [new_catchment()]: when it
#' ran, with which pdmS7, and its headline. A module is out of date when an earlier module it
#' read has been run again since: each module records the checksum of every hand-off it read,
#' and one that no longer matches marks it. Nothing is rerun; the status says what to rerun.
#' A rerun upstream that changed nothing material still marks the later module, which errs on
#' the safe side.
#'
#' Each module calls it when it writes into a catchment's folder, so `index.md` is always
#' current; call it to see the status, or after moving a folder.
#'
#' @param folder The catchment's folder.
#' @param write Write `index.md` in the folder.
#' @return A `pdm_catchment_status` data frame, one row a module: `module`, `run` (the time,
#'   UTC, or `NA`), `pdmS7`, `headline` and `status` ("ok", "not run" or "out of date: ...");
#'   with the attributes `name` (the site's name from `site.yml`, else the folder's) and
#'   `start` (the report to read first). Printed as `index.md` reads.
#' @seealso [new_catchment()]
#' @export
#' @examples
#' folder <- new_catchment(file.path(tempdir(), "status_example"))
#' catchment_status(folder, write = FALSE)
catchment_status <- function(folder, write = TRUE) {
  .check(is.character(folder) && length(folder) == 1 && dir.exists(folder),
         "folder must be a catchment's folder that exists")
  .check(isTRUE(write) || isFALSE(write), "write must be TRUE or FALSE")
  rows <- lapply(.modules, function(m) {
    file <- file.path(folder, m, "handoff.yml")
    if (!file.exists(file)) {
      return(data.frame(module = m, run = NA_character_, pdmS7 = NA_character_,
                        headline = "", status = "not run"))
    }
    record <- tryCatch(yaml::read_yaml(file)$module, error = function(e) NULL)
    read <- unlist(record$read)
    now <- .handoff_checksums(folder, names(read))
    changed <- names(read)[is.na(now[names(read)]) | now[names(read)] != read]
    data.frame(module = m,
               run = if (length(record$run)) as.character(record$run) else {
                 format(file.mtime(file), "%Y-%m-%d %H:%M", tz = "UTC")
               },
               pdmS7 = if (length(record$pdmS7)) as.character(record$pdmS7) else NA_character_,
               headline = if (length(record$headline)) as.character(record$headline) else "",
               status = if (length(changed)) {
                 paste0("out of date: ", paste(changed, collapse = ", "), " run again since")
               } else {
                 "ok"
               })
  })
  status <- do.call(rbind, rows)
  site_file <- file.path(folder, "site.yml")
  name <- if (file.exists(site_file)) {
    tryCatch(as.character(yaml::read_yaml(site_file)$site$name),
             error = function(e) character(0))
  }
  if (!length(name) || !nzchar(name)) name <- basename(normalizePath(folder))
  ran <- which(!is.na(status$run))
  start <- if (length(ran)) {
    latest <- ran[which.max(as.POSIXct(status$run[ran], tz = "UTC"))]
    report <- file.path(status$module[latest], "report.html")
    if (file.exists(file.path(folder, report))) report else file.path(status$module[latest],
                                                                       "handoff.yml")
  }
  out <- structure(status, name = name, start = start,
                   class = c("pdm_catchment_status", "data.frame"))
  if (write) writeLines(.catchment_index(out), file.path(folder, "index.md"))
  out
}

# index.md: a title, the modules as a table, and where to start reading.
.catchment_index <- function(x) {
  cell <- function(v) ifelse(is.na(v) | !nzchar(v), "", gsub("|", "/", v, fixed = TRUE))
  c(paste("#", attr(x, "name")),
    "",
    sprintf("Written by catchment_status(), pdmS7 %s, %s UTC.",
            utils::packageVersion("pdmS7"), format(Sys.time(), "%Y-%m-%d %H:%M", tz = "UTC")),
    "",
    "| Module | Run (UTC) | Headline | Status |",
    "|---|---|---|---|",
    sprintf("| %s | %s | %s | %s |", x$module, ifelse(is.na(x$run), "not run", x$run),
            cell(x$headline), x$status),
    "",
    if (!is.null(attr(x, "start"))) paste0("Start with: ", attr(x, "start")) else {
      "Nothing run yet. Start with compare_rain() on this folder."
    })
}

#' @export
print.pdm_catchment_status <- function(x, ...) {
  cat(attr(x, "name"), "\n\n", sep = "")
  shown <- data.frame(Module = x$module, Run = ifelse(is.na(x$run), "not run", x$run),
                      Headline = x$headline, Status = x$status)
  print(shown, row.names = FALSE, right = FALSE)
  cat("\n", if (!is.null(attr(x, "start"))) paste0("Start with: ", attr(x, "start")) else {
    "Nothing run yet. Start with compare_rain() on this folder."
  }, "\n", sep = "")
  invisible(x)
}
