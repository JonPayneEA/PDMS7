# ============================================================ #
# Tool:         calib_common
# Description:  What the four calibration modules share (check_record(), calibrate_site(),
#               diagnose_site(), input_uncertainty()): the settings, the data on one step,
#               the effort's plan, the scoring, the files' places and the module's finish
# Flode Module: standalone; target reach.hydro
# Author:       pdmS7 contributors
# Created:      2026-12-05
# Tier:         1
# Inputs:       Settings from read_site_settings(), and the files they name
# Outputs:      Lists for the modules; each module's handoff.yml, report and settings_used.yml
# Dependencies: data.table, yaml, logger
# ============================================================ #

# Settings for a module: site.yml, a catchment's folder holding one, or settings already read
# (checked again, so changes made in R are checked too).
.calib_settings <- function(settings) {
  if (is.character(settings) && length(settings) == 1 && dir.exists(settings)) {
    settings <- file.path(settings, "site.yml")
  }
  .check(inherits(settings, "pdm_site_settings") ||
           (is.character(settings) && length(settings) == 1 && file.exists(settings)),
         paste("settings must be the path to site.yml, a folder holding one, or settings read",
               "with read_site_settings()"))
  read_site_settings(settings)
}

# How hard each effort searches, and which of the optional checks it runs.
.calib_plan <- function(effort) {
  list(
    quick = list(starts = 2L, budget = 150L, recommend = TRUE, sensitivity = FALSE,
                 forecast = FALSE, stress = FALSE, members = 50L, bayes = FALSE),
    standard = list(starts = 3L, budget = 300L, recommend = TRUE, sensitivity = TRUE,
                    forecast = TRUE, stress = FALSE, members = 100L, bayes = FALSE),
    thorough = list(starts = 4L, budget = 600L, recommend = TRUE, sensitivity = TRUE,
                    forecast = TRUE, stress = TRUE, members = 200L, bayes = TRUE)
  )[[effort]]
}

# The rainfall factor's range for the search, when it is searched.
.calib_overrides <- function(s) if (!is.null(s$rainfall_factor)) list(fc = s$rainfall_factor)

# Prints a line to the console, as the modules report their progress.
.calib_say <- function(...) cat(sprintf(...), "\n", sep = "")

# The series on one step, read and checked as every module reads them: the flow, the
# potential evaporation, each rain file (PACK rain and melt with snow) and the single gauges.
# The same files give the same series, so each module reads them again rather than hand them on.
.calib_data <- function(s) {
  dt <- s$step_hours
  raw <- c(list(flow = read_hydro_series(s$flow), pe = read_hydro_series(s$pet)),
           lapply(s$rain, read_hydro_series))
  if (s$snow) raw$temperature <- read_hydro_series(s$temperature)
  gauge_names <- names(s$rain_gauges)
  for (n in gauge_names) raw[[paste0("gauge: ", n)]] <- read_hydro_series(s$rain_gauges[[n]])
  grid <- do.call(align_series, c(raw, list(dt = dt)))
  flow <- convert_units(grid$flow, "auto", dt, "flow")
  pe <- fill_gaps(convert_units(grid$pe, "mm_per_step", dt, "pet"), "interpolate", grid$time,
                  "pe")
  rains <- lapply(names(s$rain), function(n) {
    r <- convert_units(grid[[n]], "mm_per_step", dt, "rain")
    zero_negatives(fill_gaps(r, "stop", grid$time, "rain"), "rain")
  })
  names(rains) <- names(s$rain)
  if (isTRUE(s$snow)) {
    temperature <- fill_gaps(grid$temperature, "interpolate", grid$time, "temperature")
    rains <- lapply(rains, function(r) {
      sim_pack(r, temperature, pack_presets(), timestep_min = as.integer(round(dt * 60)))$
        effective_rain_mm
    })
  }
  forcings <- lapply(rains, function(r) data.frame(time = grid$time, rain = r, pet = pe))
  list(raw = raw, grid = grid, flow = flow, rains = rains, forcings = forcings,
       forcing = forcings[[1]], gauge_names = gauge_names,
       years = as.numeric(difftime(max(grid$time), min(grid$time), units = "days")) / 365.25)
}

# What calibration leaves out and how it scores the peaks (calibration-mask-design.md), from
# the settings and the flow's quality codes, as calibrate_batch() builds them for each basin.
.calib_scoring <- function(s, d) {
  flow_quality <- attr(d$raw$flow, "quality")
  scoring_inputs(s, d$grid$time, s$calibration,
                 quality = if (!is.null(flow_quality)) {
                   flow_quality[match(d$grid$time, d$raw$flow$time)]
                 })
}

# The search ranges of a calibrated configuration, and the steps before calibration begins,
# which warm the model up.
.calib_bounds <- function(config, s, forcing) {
  b <- calibration_bounds(config, overrides = .calib_overrides(s))
  list(lower = stats::setNames(b$lower, b$path), upper = stats::setNames(b$upper, b$path),
       log_scale = b$path[b$scale == "log"],
       warm = sum(forcing$time < as.POSIXct(s$calibration[1], tz = "UTC")))
}

# The calibrated model, its configuration and the calibration's results, read from the project
# in 4_calibration.
.calib_project <- function(s) {
  project <- file.path(s$output, "4_calibration", "project")
  result <- read_projects(project)
  list(project = project, result = result, model = candidate_model(project),
       config = read_entry(project, result$candidate)$configuration)
}

# A module's status in the output folder, as catchment_status() gives it: "ok", "not run" or
# "out of date: ...".
.calib_status <- function(s, module) {
  if (!dir.exists(s$output)) return("not run")
  status <- catchment_status(s$output, write = FALSE)
  status$status[status$module == module]
}

# Stops, naming the function to run, when a module this one needs has not been run.
.calib_need <- function(s, module, fun) {
  have <- file.exists(file.path(s$output, module, "handoff.yml")) &&
    (module != "4_calibration" || dir.exists(file.path(s$output, module, "project")))
  .check(have, sprintf("%s has not been run in %s: run %s first.", module, s$output, fun))
  if (module == "4_calibration") {
    .check(.calib_has_candidate(file.path(s$output, module, "project")),
           sprintf(paste("4_calibration in %s has no candidate yet: propose one in",
                         "calibration_app(\"%s\"), then run calibrate_site() again."),
                   s$output, s$home))
  }
}

# Quietens the project log for a module's run, and records who ran it, as the starter script
# did; puts both back afterwards. Returns the function that puts them back.
.calib_quiet <- function() {
  old <- options(pdmS7.user = Sys.getenv("USERNAME", Sys.getenv("USER", "analyst")),
                 pdmS7.role = "custodian")
  threshold <- logger::log_threshold(namespace = "pdmS7")
  logger::log_threshold(logger::WARN, namespace = "pdmS7")
  function() {
    options(old)
    logger::log_threshold(threshold, namespace = "pdmS7")
  }
}

# A PNG drawn by base graphics, at the size every module's own plots share.
.calib_png <- function(path, draw, width = 1600, height = 900) {
  grDevices::png(path, width = width, height = height, res = 150)
  on.exit(grDevices::dev.off())
  draw()
  invisible(path)
}

# A module's folder in the output folder, made when missing.
.calib_folder <- function(s, module) {
  folder <- file.path(s$output, module)
  dir.create(folder, recursive = TRUE, showWarnings = FALSE)
  folder
}

# A file's place in a module's folder: tables to tables/, plots to plots/, the rest at the top.
.calib_out <- function(folder, name) .rain_out(folder, name)

# Report blocks from Markdown lines, as the starter script wrote its summary: "## " and "### "
# headings, "- " and numbered items (an indented line continues one), paragraphs between blank
# lines. Bold and code marks are dropped, as the report prints text as it is.
.calib_md_blocks <- function(lines) {
  lines <- gsub("**", "", gsub("`", "", unlist(lines), fixed = TRUE), fixed = TRUE)
  blocks <- list()
  para <- character(0)
  items <- character(0)
  add <- function(b) blocks[[length(blocks) + 1L]] <<- b
  flush <- function() {
    if (length(para)) add(report_text(para))
    if (length(items)) add(report_list(items))
    para <<- character(0)
    items <<- character(0)
  }
  for (line in lines) {
    if (!nzchar(trimws(line))) {
      flush()
    } else if (grepl("^#{2,3} ", line)) {
      flush()
      add(report_heading(sub("^#+ ", "", line), nchar(sub(" .*", "", line))))
    } else if (grepl("^(- |[0-9]+\\. )", line)) {
      if (length(para)) {
        add(report_text(para))
        para <- character(0)
      }
      items <- c(items, sub("^- ", "", line))
    } else if (grepl("^  ", line) && length(items)) {
      items[length(items)] <- paste(items[length(items)], trimws(line))
    } else {
      if (length(items)) flush()
      para <- c(para, line)
    }
  }
  flush()
  blocks
}

# A collector of a module's report: note() adds Markdown lines, marked for the summary;
# plot() adds a plot from the module's folder with its HOW TO READ note, in the report only;
# add() adds blocks as they are.
.calib_report <- function(folder, title, s) {
  notes_file <- system.file("notes", "calibration_plots.R", package = "pdmS7")
  notes <- if (nzchar(notes_file)) read_plot_notes(notes_file) else list()
  blocks <- list(report_heading(title, 1L),
                 in_summary(report_text(sprintf(
                   "%s. Settings: %s. Effort: %s. pdmS7 %s, %s.", s$name, basename(s$file),
                   s$effort, utils::packageVersion("pdmS7"), format(Sys.Date())))))
  list(
    note = function(...) blocks <<- c(blocks, in_summary(.calib_md_blocks(list(...)))),
    plot = function(file, caption) {
      path <- .calib_out(folder, file)
      if (!file.exists(path)) return(invisible())
      note <- notes[[file]]
      blocks <<- c(blocks, list(report_image(path, caption)),
                   if (!is.null(note) && nzchar(note$text)) list(report_text(note$text)),
                   if (!is.null(note) && length(note$points)) list(report_list(note$points)))
    },
    add = function(...) blocks <<- c(blocks, list(...)),
    blocks = function() blocks)
}

# The settings a module ran with, as site.yml names them, for settings_used.yml.
.calib_settings_used <- function(s) {
  used <- unclass(s)[intersect(names(.site_keys), names(s))]
  lapply(used, function(v) {
    if (is.data.frame(v)) lapply(seq_len(nrow(v)), function(i) as.list(v[i, , drop = FALSE]))
    else v
  })
}

# A module's last files: handoff.yml (its record, with the checksums of the hand-offs it read,
# then what it hands on), the report and summary, settings_used.yml; and index.md when the
# modules sit in the catchment's own folder.
.calib_finish <- function(s, module, fun, headline, handoff, report, title, read) {
  folder <- file.path(s$output, module)
  read <- read[file.exists(file.path(s$output, read, "handoff.yml"))]
  handoff <- c(list(module = .module_record(module, headline, s$output, read),
                    made_by = sprintf("%s(), pdmS7 %s", fun, utils::packageVersion("pdmS7")),
                    made_on = format(Sys.Date())),
               handoff)
  yaml::write_yaml(handoff, file.path(folder, "handoff.yml"), precision = 15)
  write_report(report$blocks(), folder, title, summary = "summary.md")
  yaml::write_yaml(.calib_settings_used(s), file.path(folder, "settings_used.yml"))
  if (identical(normalizePath(s$output), normalizePath(s$home))) catchment_status(s$output)
  handoff
}

# The crossings of each warning threshold in the validation years: the first step above it,
# at least a day after the last. A threshold never crossed adds no row.
.calib_crossings <- function(flow, levels, in_val, dt) {
  do.call(rbind, lapply(names(levels), function(n) {
    above <- flow >= levels[[n]] & in_val
    above[is.na(above)] <- FALSE
    up <- which(above & !c(FALSE, utils::head(above, -1)))
    # Not crossed at all: none. Indexing an empty vector by TRUE would give one NA.
    if (!length(up)) return(NULL)
    up <- up[c(TRUE, diff(up) > 24 / dt)]
    data.frame(threshold = n, level = levels[[n]], row = up)
  }))
}
