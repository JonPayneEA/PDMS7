# ============================================================ #
# Tool:         review
# Description:  What a calibration decided for itself and what wants a person's eye, from its
#               log alone: the automatic choices recorded with the data (the rainfall factor,
#               the peak tolerance, the mask), parameters at their bounds, and validation well
#               below calibration; each with the setting that overrides it, so a reviewer can
#               change it and run the site again; for one project or a whole batch
# Flode Module: standalone; target reach.hydro
# Author:       pdmS7 contributors
# Created:      2026-11-29
# Tier:         1
# Inputs:       A calibration project folder; or a calibrate_batch() output folder
# Outputs:      A data frame, one row a finding, those for review first
# Dependencies: none
# ============================================================ #

#' What a calibration chose for itself, and what to review
#'
#' A run that takes its own choices (`choices: auto` in a site's settings, or any setting left
#' to `auto`) never stops to ask: it records each choice with its reason, and this lists them,
#' with what wants a person's eye first. A reviewer reads the list, changes the setting a
#' finding names (in `site.yml`, such as `rainfall_factor: [0.85, 1.0]`), and runs the site
#' again into a new output folder, with `previous_project` set to this one so the summary sets
#' the two side by side.
#'
#' The findings, from the project's log:
#'
#' - each automatic choice recorded with the data ([register_data()]'s `decisions`): the
#'   rainfall factor's range, the peak tolerance, the mask; for review where the choice says
#'   so, such as rain evidence that could not close the balance;
#' - each calibrated parameter at a bound of its search, by the log's own flags; the rainfall
#'   factor at a bound says the balance wanted more than the rain evidence allows;
#' - the candidate's validation score more than `drop` below its calibration score.
#'
#' @param project A calibration project folder.
#' @param drop The fall from the calibration score to the validation score worth a review.
#' @return A data frame, one row a finding: `level` (`"review"` or `"recorded"`), `item`,
#'   `finding` and `setting` (what to change to override it), reviews first.
#' @examples
#' \dontrun{
#' review_calibration("My_River/output/4_calibration/project")
#' }
#' @seealso [review_batch()], [fc_range()], [register_data()]
#' @export
review_calibration <- function(project, drop = 0.1) {
  .check(.scalar(drop, 0), "drop must be a number, 0 or more")
  path <- .project_path(project)
  entries <- .read_entries(path)
  registration <- .registration(entries)
  rows <- list()
  add <- function(level, item, finding, setting) {
    rows[[length(rows) + 1L]] <<- data.frame(level = level, item = item, finding = finding,
                                            setting = setting)
  }
  for (d in registration$decisions) {
    add(if (isTRUE(d$review)) "review" else "recorded", as.character(d$name),
        paste0(d$chosen, ": ", d$reason), as.character(d$setting %||% ""))
  }
  info <- read_projects(path)
  candidate <- if (nrow(info)) info$candidate[1] else NA
  if (!is.null(candidate) && !is.na(candidate)) {
    node <- .find_entry(entries, candidate)
    flags <- .bound_flags(entries, node, 0.01)
    hit <- flags[!is.na(flags$at_bound), , drop = FALSE]
    for (i in seq_len(nrow(hit))) {
      fc <- hit$path[i] == "fc"
      add("review", sprintf("%s at its %s bound", hit$path[i], hit$at_bound[i]),
          sprintf("%s calibrated to %.4g, against a search from %.4g to %.4g%s", hit$path[i],
                  hit$value[i], hit$lower[i], hit$upper[i],
                  if (fc) {
                    ": the balance wanted more than the rain evidence allows"
                  } else {
                    ": the data may want a value beyond the search"
                  }),
          if (fc) "rainfall_factor" else "the bounds (overrides)")
    }
    cal <- info$candidate_score[1]
    val <- info$validation_score[1]
    if (is.finite(cal) && is.finite(val) && cal - val > drop) {
      add("review", "validation below calibration",
          sprintf("calibration %.2f, validation %.2f: the model may lean on the calibration years",
                  cal, val),
          "calibration and validation (the windows)")
    }
  }
  out <- if (length(rows)) do.call(rbind, rows) else {
    data.frame(level = character(0), item = character(0), finding = character(0),
               setting = character(0))
  }
  out <- out[order(out$level != "review"), , drop = FALSE]
  rownames(out) <- NULL
  out
}

#' What every site in a batch chose for itself, and what to review
#'
#' [review_calibration()] for each project in a [calibrate_batch()] output folder, in one
#' table, so a reviewer works down one list rather than opening each site.
#'
#' @param output A [calibrate_batch()] output folder.
#' @param drop Passed to [review_calibration()].
#' @return A data frame: `basin`, then [review_calibration()]'s columns, reviews first, then
#'   by basin.
#' @examples
#' \dontrun{
#' review_batch("batch_output")
#' }
#' @seealso [review_calibration()]
#' @export
review_batch <- function(output, drop = 0.1) {
  status <- batch_status(output)
  folders <- file.path(output, status$basin)
  started <- file.exists(file.path(folders, .marker))
  .check(any(started), "No projects have been started yet")
  rows <- lapply(which(started), function(i) {
    r <- tryCatch(review_calibration(folders[i], drop), error = function(e) {
      data.frame(level = "review", item = "the project could not be read",
                 finding = conditionMessage(e), setting = "")
    })
    if (nrow(r)) cbind(data.frame(basin = status$basin[i]), r)
  })
  out <- do.call(rbind, rows)
  if (is.null(out)) {
    return(data.frame(basin = character(0), level = character(0), item = character(0),
                      finding = character(0), setting = character(0)))
  }
  out <- out[order(out$level != "review", out$basin), , drop = FALSE]
  rownames(out) <- NULL
  out
}
