# ============================================================ #
# Tool:         batch
# Description:  Batch calibration of many basins: resumable, logged, parallel
# Flode Module: standalone; target reach.hydro
# Author:       pdmS7 contributors
# Created:      2026-11-01
# Modified:     2026-12-05 - each basin a catchment folder holding 4_calibration: the project
#               at <basin>/4_calibration/project, with handoff.yml, summary.md and
#               index.md; a project in the old layout is moved there
#               2026-11-29 - the scoring keys of a site's settings in basin.yml
#               2026-11-01 - Add batch calibration
# Tier:         1
# Inputs:       A folder of basin folders (forcing.csv, flow.csv, basin.yml)
# Outputs:      A folder a basin, holding 4_calibration (its project, handoff.yml, summary.md)
#               and index.md; batch-status.csv
# Dependencies: parallel (base R); data.table; yaml
# ============================================================ #

.batch_steps <- c("start", "register", "structure", "calibrate", "candidate", "validate", "test")

#' Calibrate many basins in one batch
#'
#' Runs the same calibration protocol on every basin in a folder, giving each basin its own
#' calibration-log project, so every calibration is recorded, can be reviewed, and is done
#' exactly the same way. The batch can be stopped at any time, by a crash, a power cut or on
#' purpose, and started again with the same call: each basin carries on from the last step it
#' completed. Steps already in a basin's log are never repeated, so a finished basin passes
#' through in moments; a step newly asked for, such as the test, is added. Changing the
#' protocol does not recalibrate a basin that already has a calibration: its log keeps the
#' calibration it had.
#'
#' **Input folder.** One subfolder per basin, named by its identifier, holding:
#'
#' - `forcing.csv`: columns `time` (ISO 8601, UTC), `rain` and `pet` in mm per interval;
#' - `flow.csv`: column `q_m3s` (and optionally `time`), aligned with the forcing;
#' - `basin.yml`: `area_km2` and `calibration` (start and end) are required; `catchment`,
#'   `gauge`, `validation`, `test`, `config` (a YAML configuration file in the folder),
#'   `headline`, `thresholds` (a list of `name`, `value`, `unit`), `rating` (a CSV in the
#'   folder) and `snow` are optional.
#'
#' **Scoring.** `basin.yml` takes the keys a site's settings take for how a calibration is scored
#' and what it may choose for itself, read by the same code ([read_site_settings()]):
#'
#' - `forecast_use`, `peak_tolerance` and `peak_tolerance_cap`: the peak tolerance;
#' - `rating_band`: the rating's band, a CSV of `q`, `lower` and `upper` in the folder;
#' - `mask_periods` (`{from, to, reason}`) and `mask_quality` (codes in a `quality` column of
#'   `flow.csv`): the calibration mask;
#' - `rain_comparison`: a `compare_rain.R` output folder, for its mask, band and rainfall factor;
#' - `rainfall_factor` (fixed, auto, or a range) and `choices` (auto or manual).
#'
#' [scoring_inputs()] builds the mask, the tolerance and the decisions from them, and they are
#' registered with the basin's data, so every stage scores alike and [review_batch()] lists
#' what each basin chose. A rainfall factor range joins `overrides` for that basin. A basin
#' that gives none of these keys runs exactly as before them.
#'
#' **Snow.** For a basin with `snow: true` in `basin.yml`, `forcing.csv` also needs a
#' `temperature` column (deg C), and `rain` holds all precipitation. The PACK snow model turns
#' them into the rain and melt reaching the ground, with fixed parameters: the default preset,
#' or a preset named by `snow`, or a PACK YAML file in the basin folder named by `snow`. PACK
#' is not calibrated; only the PDM is. The series PACK produces is registered as the rain, and a
#' note in the log records the PACK parameters and the checksum of the original forcing.
#'
#' **Output folder.** Each basin is a catchment folder holding only `4_calibration`, as a site's:
#' the project at `<output>/<basin>/4_calibration/project`, with `handoff.yml` and `summary.md`
#' beside it once the basin is done, and `index.md` from [catchment_status()] in the basin's
#' folder. [calibration_app()] opens a basin's folder, and [build_report()] writes the
#' project's report. `batch-status.csv` is at the top. A project of a batch run before 0.75.0,
#' at `<output>/<basin>`, is moved into place, and checked with [verify_project()], before the
#' basin's steps, so the batch carries on where it stopped.
#'
#' **Steps for each basin**, each written to its project as it completes: start the project,
#' register the data, select the structure, run the automatic calibration, propose the best
#' result as candidate, validate it, and, with `test = TRUE`, test it once on the test window.
#'
#' **Progress.** `batch-status.csv` in the output folder gets a row whenever a basin starts,
#' finishes or fails; `batch_status()` summarises it while the batch runs. A failure is
#' recorded with its reason and the batch moves on; fix the cause and run the same call again.
#'
#' **Seeds.** Each basin's random starts are seeded from `seed` and the basin's name, so a
#' basin's result does not change when others are added or removed.
#'
#' @param basins Folder holding one subfolder per basin.
#' @param output Folder for the projects and the status file; created if needed.
#' @param structure Default configuration (a list or YAML path) for basins whose `basin.yml`
#'   names none; the standard PDM if `NULL`. The basin's area is always applied, and so is the
#'   time step of its data, so one default serves hourly, daily and 15-minute basins alike.
#' @param overrides,exclude Passed to [calibration_bounds()].
#' @param objective,starts,seed,control,method Passed to [calibrate_pdm()]. Search scales
#'   come from the bounds table.
#' @param staged If `TRUE`, calibrate in stages, as [calibrate_staged()] does, with stages from
#'   [pdm_stages()]: one `auto_calibration` entry per stage. An interrupted basin resumes
#'   from its last finished stage. `objective` then applies to no stage; each stage has its own.
#' @param test If `TRUE`, score each validated candidate once on its test window, if it has
#'   one. Use it when the protocol is final; the test window is scored only once.
#' @param cores Number of basins to run at once, in parallel worker processes.
#' @param only Optional basin identifiers to run, for example to retry failures.
#' @param owner,steward,purpose Recorded in each new project.
#' @return `calibrate_batch()`: the batch status, invisibly, as from `batch_status()`.
#'   `batch_status()`: a data.table with one row per basin: `basin`, `state` (`queued`,
#'   `running`, `done` or `failed`), `step` reached, `seconds` and `message`.
#'   `batch_results()`: [read_projects()] for every project, with the batch state.
#' @seealso [calibration_log], [compare_structures()], [calibration_bounds()]
#' @export
calibrate_batch <- function(basins, output, structure = NULL, overrides = NULL, exclude = NULL,
                            objective = c("nse", "rmse", "log_rmse"), starts = 10L, seed = 1,
                            control = list(maxit = 200), method = c("lbfgsb", "nelder_mead", "dds"),
                            staged = FALSE, test = FALSE, cores = 1L, only = NULL,
                            owner = "Not recorded", steward = "Not recorded",
                            purpose = "Batch calibration") {
  author <- .identity("custodian")
  objective <- match.arg(objective)
  method <- match.arg(method)
  .check(is.character(basins) && length(basins) == 1L && dir.exists(basins),
         "basins must be a folder of basin folders")
  .check(.scalar(cores, 1) && cores == floor(cores), "cores must be a whole number of at least 1")
  ids <- .batch_ids(basins, only)
  dir.create(output, recursive = TRUE, showWarnings = FALSE)
  status_file <- file.path(normalizePath(output, winslash = "/"), "batch-status.csv")
  if (is.list(structure) || is.null(structure)) {
    default <- structure %||% pdm_presets("standard")
  } else {
    default <- read_pdm_config(structure)
  }
  spec <- list(
    basins = normalizePath(basins, winslash = "/"), output = normalizePath(output, winslash = "/"),
    status = status_file, default = default, overrides = overrides, exclude = exclude,
    objective = objective, starts = as.integer(starts), seed = seed, control = control,
    method = method, staged = isTRUE(staged), test = isTRUE(test), owner = owner,
    steward = steward, purpose = purpose,
    author = author
  )
  # Every basin walks the steps; completed steps are read from its log and skipped, so a
  # finished basin passes quickly and a newly requested step, such as the test, is added.
  .batch_record(status_file, ids, "queued", NA_character_, NA_real_, "")
  .run_jobs(as.list(ids), .batch_basin, cores, spec = spec)
  invisible(batch_status(output))
}

# Basin identifiers: subfolders holding a basin.yml, sorted, optionally restricted to `only`.
.batch_ids <- function(basins, only) {
  dirs <- list.dirs(basins, full.names = FALSE, recursive = FALSE)
  ids <- sort(dirs[file.exists(file.path(basins, dirs, "basin.yml"))])
  .check(length(ids) > 0, "No basin folders with a basin.yml found")
  if (!is.null(only)) {
    .check(all(only %in% ids), paste("Unknown basins:", toString(setdiff(only, ids))))
    ids <- intersect(ids, only)
  }
  ids
}

# Appends one row to batch-status.csv: a basin queued, running, done or failed, and where.
.batch_record <- function(path, basin, state, step, seconds, message) {
  .append_csv(path, data.table::data.table(
    basin = basin, state = state, step = step, time = .timestamp(), seconds = seconds,
    message = message
  ), "Batch status")
}

# A seed per basin from the batch seed and the basin's name, so a basin gets the same random
# starts whether it runs alone or with others, and adding a basin changes no other result.
.basin_seed <- function(id, seed) {
  (strtoi(substr(.md5_text(id), 1L, 7L), 16L) + as.integer(seed)) %% 2147483647L
}

# Runs one basin from wherever it got to. Runs in a worker, so it sets the identity itself.
.batch_basin <- function(id, spec) {
  old <- options(pdmS7.user = spec$author$name, pdmS7.role = spec$author$role)
  on.exit(options(old), add = TRUE)
  started <- proc.time()[["elapsed"]]
  .batch_record(spec$status, id, "running", NA_character_, NA_real_, "")
  step <- "start"
  outcome <- tryCatch({
    moved <- .basin_move(spec$output, id)
    for (step in .batch_steps) .batch_step(step, id, spec)
    step <- "complete"
    .basin_module(id, spec)
    moved_note <- "Moved from the layout before 0.75.0 into 4_calibration/project"
    list(state = "done", message = if (moved) moved_note else "")
  }, error = function(e) list(state = "failed", message = conditionMessage(e)))
  seconds <- round(proc.time()[["elapsed"]] - started, 1)
  .batch_record(spec$status, id, outcome$state, step, seconds, outcome$message)
  invisible(outcome$state)
}

# A basin's project: <output>/<basin>/4_calibration/project, where a site's is.
.basin_project <- function(output, id) file.path(output, id, "4_calibration", "project")

# Moves a basin's project from the layout before 0.75.0 (<output>/<basin> itself) to
# .basin_project(), through a folder beside it, as the new place is inside the old. The log is
# verified after the move. FALSE when there was nothing to move.
.basin_move <- function(output, id) {
  old <- file.path(output, id)
  if (!file.exists(file.path(old, .marker))) return(FALSE)
  new <- .basin_project(output, id)
  aside <- file.path(output, paste0(".moving-", id))
  .check(!file.exists(aside), paste("A move of", id, "was interrupted: its project is in", aside,
                                    "; move it to", new, "and run the batch again"))
  .check(file.rename(old, aside), paste("Could not move the project in", old))
  dir.create(dirname(new), recursive = TRUE, showWarnings = FALSE)
  .check(file.rename(aside, new), paste("Could not move the project from", aside, "to", new))
  checks <- verify_project(new)
  failed <- checks[!checks$ok]
  .check(nrow(failed) == 0, paste0("The project moved to ", new, " fails its checks: ",
                                   paste(failed$check, failed$detail, collapse = "; ")))
  TRUE
}

# A finished basin's 4_calibration: handoff.yml and summary.md beside the project, as a site's
# module, and index.md in the basin's folder. Written again only when what they say changes, so
# a finished basin passing through keeps its record.
.basin_module <- function(id, spec) {
  basin <- file.path(spec$output, id)
  folder <- file.path(basin, "4_calibration")
  project <- .basin_project(spec$output, id)
  r <- read_projects(project)
  config <- read_entry(project, r$candidate)$configuration
  score <- function(x) if (is.na(x)) "none" else sprintf("%.2f", x)
  structure <- sprintf("%s/%s/%s", config$recharge$type, config$distribution$type,
                       config$groundwater$type)
  review <- review_calibration(project)
  body <- list(
    project = "project", batch = spec$purpose, candidate = r$candidate,
    structure = list(recharge = config$recharge$type, distribution = config$distribution$type,
                     groundwater = config$groundwater$type),
    scores = list(headline = r$headline, calibration = r$candidate_score,
                  validation = r$validation_score, test = r$test_score),
    protocol = list(staged = spec$staged, objective = if (!spec$staged) spec$objective,
                    method = spec$method, starts = spec$starts, seed = spec$seed),
    for_review = as.list(review$item[review$level == "review"]))
  file <- file.path(folder, "handoff.yml")
  same <- function(a, b) {
    identical(yaml::as.yaml(a, precision = 15), yaml::as.yaml(b, precision = 15))
  }
  if (file.exists(file) && same(yaml::read_yaml(file)[names(body)], body)) return(invisible())
  headline <- sprintf("%s; %s calibration %s, validation %s", structure, toupper(r$headline),
                      score(r$candidate_score), score(r$validation_score))
  handoff <- c(list(module = .module_record("4_calibration", headline),
                    made_by = sprintf("calibrate_batch(), pdmS7 %s",
                                      utils::packageVersion("pdmS7")),
                    made_on = format(Sys.Date())),
               body)
  yaml::write_yaml(handoff, file, precision = 15)
  writeLines(c(
    sprintf("# 4_calibration: %s", id), "",
    sprintf("Calibrated in the batch \"%s\" by calibrate_batch(), pdmS7 %s, %s.", spec$purpose,
            utils::packageVersion("pdmS7"), format(Sys.Date())), "",
    "## The candidate", "",
    sprintf("- Entry %s of the project: %s.", r$candidate, structure),
    sprintf("- %s: calibration %s, validation %s, test %s.", toupper(r$headline),
            score(r$candidate_score), score(r$validation_score), score(r$test_score)),
    sprintf("- For review: %s.", if (any(review$level == "review")) {
      paste(review$item[review$level == "review"], collapse = "; ")
    } else "nothing"),
    "", "## Next", "",
    sprintf("1. The project's report: build_report(\"%s\").", project),
    sprintf("2. Every choice the calibration made: review_calibration(\"%s\").", project),
    sprintf("3. Refine it by hand: calibration_app(\"%s\").", basin),
    "4. Sign-off is the steward's decision: sign_off_project() once the report is read."),
    file.path(folder, "summary.md"))
  catchment_status(basin)
  invisible()
}

# A basin's basin.yml, with its required fields checked.
.basin_meta <- function(id, spec) {
  folder <- file.path(spec$basins, id)
  meta <- .read_yaml_file(file.path(folder, "basin.yml"))
  .check(.scalar(meta$area_km2, 0, strict = TRUE), "basin.yml needs a positive area_km2")
  .check(length(meta$calibration) == 2L, "basin.yml needs calibration: [start, end]")
  meta$folder <- folder
  meta$scoring <- .basin_scoring(meta, id)
  meta
}

# The basin.yml keys for how a basin is scored and what it may choose for itself, as in a
# site's settings (mask-routes-design.md).
.basin_scoring_keys <- c("forecast_use", "peak_tolerance", "peak_tolerance_cap", "rating_band",
                         "rain_comparison", "rainfall_factor", "mask_periods", "mask_quality",
                         "choices")

# A basin's scoring settings, resolved by the code that reads a site's (.scoring_settings()), or
# NULL when basin.yml gives none of the keys: the basin then runs exactly as before them.
.basin_scoring <- function(meta, id) {
  given <- intersect(.basin_scoring_keys, names(meta))
  if (!length(given)) return(NULL)
  problems <- character(0)
  fail <- function(...) problems <<- c(problems, paste0(...))
  # Every key present, NULL where not given, so no `$` can partial-match a longer name.
  s <- lapply(stats::setNames(.basin_scoring_keys, .basin_scoring_keys),
              function(k) meta[[k, exact = TRUE]])
  within <- function(p) {
    if (grepl("^(/|~|[A-Za-z]:|\\\\)", p)) path.expand(p) else file.path(meta$folder, p)
  }
  inputs <- NULL
  if (!is.null(s$rain_comparison)) {
    inputs <- tryCatch(read_calibration_inputs(within(as.character(s$rain_comparison))),
                       error = function(e) {
                         fail("rain_comparison: ", conditionMessage(e), ".")
                         NULL
                       })
  }
  s$calibration_inputs <- inputs
  band <- NULL
  band_file <- s[["rating_band", exact = TRUE]]
  if (!is.null(band_file)) {
    path <- within(as.character(band_file))
    band <- if (file.exists(path)) as.data.frame(data.table::fread(path)) else NULL
    if (is.null(band) || !all(c("q", "lower", "upper") %in% names(band))) {
      fail("rating_band must be a CSV of q, lower and upper in the basin folder: ", path, ".")
      band <- NULL
    }
  }
  s <- .scoring_settings(s, inputs, fail, band,
                         if (!is.null(band)) paste("the basin's", basename(band_file)))
  if (length(problems)) {
    stop("basin.yml for ", id, " needs fixing:\n", paste0("- ", problems, collapse = "\n"),
         call. = FALSE)
  }
  s
}

# A basin's record against the rain comparison it names, as a site's is: a different time step
# stops the basin; calibration outside the period the comparison judged, or rain that is not the
# series it recommended first, is added to its warnings, which the review lists. A site takes
# its rain from the comparison; a basin brings its own in forcing.csv, so the mask and the
# rainfall factor, judged on the comparison's series, only fit if the two agree. The raw
# forcing is compared, before any snow model, as the comparison judged precipitation.
.basin_against_comparison <- function(s, raw, meta) {
  inputs <- s$calibration_inputs
  if (is.null(inputs)) return(s)
  .check("time" %in% names(raw), "A basin with a rain_comparison needs time in forcing.csv")
  time <- raw$time
  step <- stats::median(as.numeric(diff(time), units = "hours"))
  .check(abs(step - inputs$step_hours) < 1e-9, sprintf(paste(
    "rain_comparison: its rain is at %g-hour steps, the basin's forcing at %g: run the",
    "comparison at the basin's step"), inputs$step_hours, step))
  warn <- function(...) inputs$warnings <<- c(inputs$warnings, sprintf(...))
  at <- function(w) {
    if (is.numeric(w)) time[min(max(1L, as.integer(w)), length(time))] else
      as.POSIXct(as.character(w), tz = "UTC")
  }
  window <- unlist(meta$calibration)
  last <- if (!is.null(meta$validation)) unlist(meta$validation)[2] else window[2]
  used <- c(at(window[1]), at(last))
  judged <- as.POSIXct(inputs$period, tz = "UTC")
  if (length(judged) == 2 && (used[1] < judged[1] || used[2] >= judged[2])) {
    warn(paste("The rain comparison judged %s to %s; calibration and validation run %s to %s,",
               "so part of them uses rain it did not judge."), inputs$period[1],
         inputs$period[2], format(used[1], "%Y-%m-%d"), format(used[2], "%Y-%m-%d"))
  }
  name <- names(inputs$rain)[1]
  series <- read_hydro_series(inputs$rain[[1]])
  k <- match(time, series$time)
  shared <- !is.na(k) & is.finite(raw$rain)
  shared[shared] <- is.finite(series$value[k[shared]])
  if (!any(shared)) {
    warn(paste("The basin's rain shares no steps with the comparison's %s: the mask and the",
               "rainfall factor were judged on that series, not this one."), name)
  } else {
    ratio <- sum(raw$rain[shared]) / sum(series$value[k[shared]])
    if (!is.finite(ratio) || abs(ratio - 1) > 0.01) {
      warn(paste("The basin's rain totals %.3f times the comparison's %s over the %d steps",
                 "they share: the mask and the rainfall factor were judged on that series,",
                 "not this one."), ratio, name, sum(shared))
    }
  }
  s$calibration_inputs <- inputs
  s
}

# The bounds' overrides for a basin: the batch's, with the basin's rainfall factor range.
.basin_overrides <- function(meta, spec) {
  fc <- meta$scoring[["rainfall_factor", exact = TRUE]]
  if (is.null(fc)) return(spec$overrides)
  utils::modifyList(spec$overrides %||% list(), list(fc = fc))
}

# The basin's configuration (its own file, or the batch default) with the basin's area applied.
.basin_config <- function(meta, spec) {
  config <- if (is.null(meta$config)) spec$default else
    read_pdm_config(file.path(meta$folder, meta$config))
  config$area_km2 <- as.numeric(meta$area_km2)
  config
}

# Thresholds from basin.yml as the data frame register_data() expects.
.basin_thresholds <- function(meta) {
  if (is.null(meta$thresholds)) return(NULL)
  data.frame(name = vapply(meta$thresholds, function(t) as.character(t$name), ""),
             value = vapply(meta$thresholds, function(t) as.numeric(t$value), 0),
             unit = vapply(meta$thresholds, function(t) as.character(t$unit), ""))
}

# Runs one step for one basin, with everything the step functions need in one context list.
.batch_step <- function(step, id, spec) {
  ctx <- list(id = id, spec = spec, project = .basin_project(spec$output, id),
              meta = .basin_meta(id, spec),
              reasoning = paste0("Batch protocol (", spec$purpose, ")."))
  .batch_actions[[step]](ctx)
  invisible(TRUE)
}

# TRUE if the basin's project exists and already holds an entry of this type, so the step is
# skipped. This is what makes the batch resumable.
.batch_has <- function(project, type) {
  file.exists(file.path(project, .marker)) &&
    any(vapply(.read_entries(.project_path(project)), function(e) e$type == type, logical(1)))
}

# One function per step; each does nothing if its entry is already in the log.
.batch_start <- function(ctx) {
  if (file.exists(file.path(ctx$project, .marker))) return(invisible())
  m <- ctx$meta
  start_calibration_project(ctx$project, catchment = m$catchment %||% ctx$id,
                            gauge = as.character(m$gauge %||% ctx$id),
                            purpose = ctx$spec$purpose, area_km2 = as.numeric(m$area_km2),
                            owner = ctx$spec$owner, steward = ctx$spec$steward, id = ctx$id)
}

# Registers the basin's forcing and flow, through PACK first for a snow basin.
.batch_register <- function(ctx) {
  if (.batch_has(ctx$project, "data_registered")) return(invisible())
  m <- ctx$meta
  forcing <- file.path(m$folder, "forcing.csv")
  if (!is.null(m$snow) && !isFALSE(m$snow)) {
    forcing <- .batch_snow(ctx, forcing)
    on.exit(unlink(forcing), add = TRUE)
  }
  flow <- file.path(m$folder, "flow.csv")
  # The mask, the peak tolerance and the decisions, built as calibrate_site.R builds them,
  # after the basin's own record is checked against the rain comparison it names.
  scoring <- if (!is.null(m$scoring)) {
    raw <- .as_forcing(file.path(m$folder, "forcing.csv"))
    settings <- .basin_against_comparison(m$scoring, raw, m)
    record <- data.table::fread(flow)
    scoring_inputs(settings, raw$time, unlist(m$calibration),
                   quality = if ("quality" %in% names(record)) as.character(record$quality))
  }
  register_data(ctx$project, forcing, flow, calibration = unlist(m$calibration),
                validation = unlist(m$validation), test = unlist(m$test),
                headline = m$headline %||% "nse", thresholds = .basin_thresholds(m),
                rating = if (!is.null(m$rating)) file.path(m$folder, m$rating),
                highest_gauged_m3s = m$highest_gauged_m3s,
                wettest_years = m$wettest_years %||% 2,
                tie_tolerance = m$tie_tolerance %||% 0.02, mask = scoring$mask,
                peak_tolerance = scoring$peak_tolerance, decisions = scoring$decisions)
}

# Snow basins: PACK, at fixed parameters, turns precipitation and temperature into the rain
# and melt reaching the ground. That series is registered as the rain, so only the PDM is
# calibrated; a note records the PACK settings and the raw forcing's checksum.
.batch_snow <- function(ctx, path) {
  m <- ctx$meta
  raw <- data.table::fread(path)
  .check(all(c("time", "rain", "pet", "temperature") %in% names(raw)),
         "A snow basin's forcing.csv needs time, rain (all precipitation), pet and temperature")
  config <- .basin_pack(m)
  formats <- c("%Y-%m-%dT%H:%M:%OSZ", "%Y-%m-%d %H:%M:%OS")
  times <- as.POSIXct(raw$time[1:2], tz = "UTC", tryFormats = formats)
  step <- as.numeric(difftime(times[2], times[1], units = "mins"))
  snow <- sim_pack(raw$rain, raw$temperature, config, timestep_min = as.integer(round(step)))
  out <- tempfile("forcing-", fileext = ".csv")
  data.table::fwrite(data.frame(time = raw$time, rain = snow$effective_rain_mm, pet = raw$pet), out)
  entries <- .read_entries(.project_path(ctx$project))
  noted <- any(vapply(entries, function(e) e$type == "note" && startsWith(e$text, "Snow:"),
                      logical(1)))
  if (!noted) {
    log_note(ctx$project, paste0(
      "Snow: the registered rain is PACK rain plus melt, from forcing.csv (MD5 ", .md5_file(path),
      ") at fixed PACK parameters, not calibrated: ",
      paste(names(config), vapply(config, function(v) paste(format(v), collapse = " "), ""),
            sep = " = ", collapse = "; "), "."
    ))
  }
  out
}

# The PACK parameters for a snow basin: the default preset for `snow: true`, a preset named by
# `snow`, or a PACK YAML file in the basin folder.
.basin_pack <- function(m) {
  if (isTRUE(m$snow)) return(pack_presets())
  .check(is.character(m$snow) && length(m$snow) == 1L,
         "snow in basin.yml must be true, a PACK preset name or a PACK YAML file")
  file <- file.path(m$folder, m$snow)
  if (file.exists(file)) .read_yaml_file(file) else pack_presets(m$snow)
}

# Selects the basin's structure.
.batch_structure <- function(ctx) {
  if (.batch_has(ctx$project, "structure_selected")) return(invisible())
  config <- .basin_config(ctx$meta, ctx$spec)
  # The batch's default structure takes the time step of the registered data, so a daily or
  # 15-minute record needs no structure of its own. A basin's own configuration file keeps
  # its step, and a mismatch there is reported as an error.
  if (is.null(ctx$meta$config)) {
    step <- .registration(.read_entries(.project_path(ctx$project)))$summary$step_hours
    if (!is.null(step)) config$dt <- step
  }
  select_structure(ctx$project, config, ctx$reasoning)
}

# Calibrates, either in one search or in stages. A basin that already has a calibration keeps
# the kind it has: switching the protocol never recalibrates a finished basin.
.batch_fit <- function(ctx) {
  entries <- .read_entries(.project_path(ctx$project))
  fits <- Filter(function(e) e$type == "auto_calibration", entries)
  staged_fits <- Filter(function(e) !is.null(e$stage), fits)
  # A basin keeps the kind of calibration it already has; only unfinished stages are run.
  if (length(fits) && (!ctx$spec$staged || length(staged_fits) < length(fits))) {
    return(invisible())
  }
  if (ctx$spec$staged) {
    return(.batch_staged(ctx, entries, staged_fits))
  }
  .batch_calibrate(ctx$project, ctx$id, ctx$spec, ctx$reasoning,
                   .basin_overrides(ctx$meta, ctx$spec))
}

# Runs the stages not yet in the log, each starting from the stage before. Finished stages are
# recognised by their recorded label, so an interrupted basin resumes mid-way.
.batch_staged <- function(ctx, entries, done) {
  structure <- .latest(entries, "structure_selected")
  config <- structure$configuration
  overrides <- .basin_overrides(ctx$meta, ctx$spec)
  stages <- pdm_stages(config, overrides, ctx$spec$exclude)
  bounds <- calibration_bounds(config, overrides, ctx$spec$exclude)
  labels <- vapply(done, function(e) e$stage, character(1))
  parent <- structure$id
  for (i in seq_along(stages)) {
    hit <- which(labels == .stage_label(i, stages))
    if (length(hit)) {
      parent <- done[[hit[length(hit)]]]$id
      next
    }
    parent <- .log_stage(ctx$project, parent, stages, i, bounds, ctx$reasoning,
                         ctx$spec$starts, .basin_seed(ctx$id, ctx$spec$seed), ctx$spec$control,
                         ctx$spec$method)$id
  }
  invisible()
}

# Proposes the latest automatic calibration (the last stage, if staged) as the candidate.
.batch_candidate <- function(ctx) {
  if (.batch_has(ctx$project, "candidate")) return(invisible())
  fit <- .latest(.read_entries(.project_path(ctx$project)), "auto_calibration")
  propose_candidate(ctx$project, fit$id, paste(ctx$reasoning, "Best of the automatic starts."))
}

# Validates the candidate, if the basin has a validation window.
.batch_validate <- function(ctx) {
  if (.batch_has(ctx$project, "validation") || is.null(ctx$meta$validation)) {
    return(invisible())
  }
  validate_candidate(ctx$project, ctx$reasoning)
}

# Scores the test window and held-back years once, only when the batch asks for it and the
# basin has either.
.batch_test <- function(ctx) {
  if (!ctx$spec$test || .batch_has(ctx$project, "test")) return(invisible())
  card <- .registration(.read_entries(.project_path(ctx$project)))$scorecard
  if (!.has_test(card)) return(invisible())
  test_candidate(ctx$project, ctx$reasoning)
}

.batch_actions <- list(
  start = .batch_start,
  register = .batch_register,
  structure = .batch_structure,
  calibrate = .batch_fit,
  candidate = .batch_candidate,
  validate = .batch_validate,
  test = .batch_test
)

# One automatic calibration of every parameter in the bounds table, with the batch settings.
.batch_calibrate <- function(project, id, spec, reasoning, overrides = spec$overrides) {
  entries <- .read_entries(.project_path(project))
  structure <- .latest(entries, "structure_selected")
  bounds <- calibration_bounds(structure$configuration, overrides, spec$exclude)
  log_auto_calibration(
    project, parent = structure$id, lower = stats::setNames(bounds$lower, bounds$path),
    upper = stats::setNames(bounds$upper, bounds$path), objective = spec$objective,
    starts = spec$starts, seed = .basin_seed(id, spec$seed), control = spec$control,
    method = spec$method, log_scale = bounds$path[bounds$scale == "log"], reasoning = reasoning
  )
}

#' @rdname calibrate_batch
#' @export
batch_status <- function(output) {
  path <- file.path(output, "batch-status.csv")
  .check(file.exists(path), paste("No batch status in", output))
  rows <- data.table::fread(path, colClasses = list(character = c("step", "message")))
  rows <- rows[rev(seq_len(nrow(rows)))]
  latest <- rows[!duplicated(rows$basin)]
  latest <- latest[order(latest$basin)]
  out <- latest[, c("basin", "state", "step", "seconds", "message")]
  data.table::setattr(out, "counts", table(factor(out$state,
                                                  c("queued", "running", "done", "failed"))))
  out
}

#' @rdname calibrate_batch
#' @export
batch_results <- function(output) {
  status <- batch_status(output)
  folders <- .basin_project(output, status$basin)
  folders <- folders[file.exists(file.path(folders, .marker))]
  .check(length(folders) > 0, "No projects have been started yet")
  results <- read_projects(folders)
  out <- merge(results, status[, c("basin", "state", "step", "message")], by.x = "project",
               by.y = "basin", all.x = TRUE, sort = FALSE)
  data.table::setkey(out, NULL)
  out[order(out$project)]
}
