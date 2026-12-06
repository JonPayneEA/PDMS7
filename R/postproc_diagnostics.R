# ============================================================ #
# Tool:         postproc_diagnostics
# Description:  The 7_postprocessing diagnostics added in 0.77.0 (postprocessing-plan.md): the
#               sets on Box-Cox flows and with the mean subtracted, the fitted set year by
#               year, warnings with updating, the band the innovations give, the updates
#               under rain errors, and the correction each calibration run needs
# Flode Module: standalone; target reach.hydro
# Author:       pdmS7 contributors
# Created:      2026-12-06
# Tier:         1
# Inputs:       The errors, sets and corrections postprocess_site() has built
# Outputs:      Tables in 7_postprocessing/tables; for each, the report's lines and the
#               hand-off's record
# Dependencies: data.table, reach.postproc (suggested)
# ============================================================ #

# The AR and MA coefficients refitted to some error segments, for the sets fitted to the floods
# (fitted, arma); the others keep their coefficients, as they are not fitted to the site.
# Returns list(a, b), or a message when the fit fails.
.pp_refit <- function(rp, pp, name, a, b, segments) {
  if (!name %in% c("fitted", "arma")) return(list(a = a, b = b))
  segments <- Filter(function(x) all(is.finite(x)) && length(x) > pp$order + pp$ma_order,
                     segments)
  tryCatch({
    .check(length(segments) > 0, "no complete flood to fit to")
    if (name == "fitted") {
      x <- rp$fit_ar_from_events(segments, order = as.integer(pp$order), weighting = "variance")
      list(a = unname(x@coefficients), b = numeric())
    } else {
      x <- suppressWarnings(rp$fit_arma_from_events(
        segments, ar_order = as.integer(pp$order), ma_order = as.integer(pp$ma_order),
        weighting = "variance"))
      list(a = unname(x@ar@coefficients), b = unname(x@ma))
    }
  }, error = function(e) sub("\\.$", "", conditionMessage(e)))
}

# The correction lead steps ahead from some errors with a set's coefficients, the innovations
# recovered from the same errors when the set has an MA part.
.pp_correct_with <- function(rp, errors, a, b, lead) {
  r <- if (length(b)) rp$arma_innovations(errors, rp$ar_parameters(a), ma_parameters = b)
  .pp_fixed_lead_arma(errors, r, a, b, lead)
}

# Item 9 and FEWS' subtractMean: each set on Box-Cox transformed flows, and with the mean
# error of the calibration window subtracted, against the set as it is, at the key lead time
# over the validation floods. Diagnostics: FEWS' handling of Box-Cox is not confirmed.
.pp_transformed <- function(rp, pp, sets, ma, set_table, observed, simulated, errors, in_cal,
                            fit_floods, val_flood_rows, key_steps, out) {
  lambda <- pp$boxcox_lambda
  z_obs <- .pp_boxcox(observed, lambda)
  z_sim <- .pp_boxcox(simulated, lambda)
  z_err <- z_obs - z_sim
  mu <- mean(errors[in_cal], na.rm = TRUE)
  centred <- errors - mu
  pieces <- function(e) {
    lapply(seq_len(nrow(fit_floods)), function(i) e[fit_floods$start[i]:fit_floods$end[i]])
  }
  rows <- lapply(names(sets), function(n) {
    a <- unname(sets[[n]]@coefficients)
    b <- ma[[n]]
    as_is <- set_table$mae_updated[set_table$set == n]
    bc <- .pp_refit(rp, pp, n, a, b, pieces(z_err))
    mae_bc <- if (is.list(bc)) {
      z_corr <- .pp_correct_with(rp, z_err, bc$a, bc$b, key_steps)
      updated <- .pp_boxcox_inverse(z_sim + z_corr, lambda)
      .pp_mae(observed, simulated, updated - simulated, val_flood_rows)[["mae_updated"]]
    } else NA_real_
    sm <- .pp_refit(rp, pp, n, a, b, pieces(centred))
    mae_sm <- if (is.list(sm)) {
      corr <- mu + .pp_correct_with(rp, centred, sm$a, sm$b, key_steps)
      .pp_mae(observed, simulated, corr, val_flood_rows)[["mae_updated"]]
    } else NA_real_
    data.frame(set = n, mae_as_is = as_is, boxcox_lambda = lambda, mae_boxcox = mae_bc,
               boxcox_note = if (is.list(bc)) "" else paste("Not fitted:", bc),
               mean_error = mu, mae_mean_subtracted = mae_sm,
               mean_note = if (is.list(sm)) "" else paste("Not fitted:", sm))
  })
  table <- do.call(rbind, rows)
  data.table::fwrite(table, out("transformed_sets.csv"))
  label <- function(n) set_table$label[match(n, set_table$set)]
  list(
    table = table,
    lines = c(
      sprintf(paste("- Box-Cox, lambda %g, at %g hours over the validation floods",
                    "(transformed_sets.csv): %s. A diagnostic until FEWS' handling of Box-Cox",
                    "is confirmed; the fitted sets are fitted again to the transformed errors."),
              lambda, pp$key_lead_h,
              paste(sprintf("%s %s against %s", label(table$set), .pp_num(table$mae_boxcox),
                            .pp_num(table$mae_as_is)), collapse = "; ")),
      sprintf(paste("- The mean error subtracted first, as FEWS' subtractMean does (%.3g m3/s,",
                    "the calibration window's mean): %s."), mu,
              paste(sprintf("%s %s against %s", label(table$set),
                            .pp_num(table$mae_mean_subtracted), .pp_num(table$mae_as_is)),
                    collapse = "; "))),
    record = list(file = "tables/transformed_sets.csv", boxcox_lambda = lambda,
                  boxcox_offset = 0, mean_error = mu, operational = FALSE))
}

# Item 11: a set fitted to each water year's floods (October to September), from the whole
# record: does the fitted set hold still from year to year?
.pp_yearly <- function(rp, pp, floods, errors, time, dt, step_min, crit, out) {
  complete <- floods[floods$complete, , drop = FALSE]
  if (!nrow(complete)) return(NULL)
  year <- .pp_water_year(time[complete$peak])
  rows <- lapply(sort(unique(year)), function(y) {
    f <- complete[year == y, , drop = FALSE]
    segments <- lapply(seq_len(nrow(f)), function(i) errors[f$start[i]:f$end[i]])
    x <- tryCatch(rp$fit_ar_from_events(segments, order = as.integer(pp$order),
                                        weighting = "variance"),
                  error = function(e) sub("\\.$", "", conditionMessage(e)))
    if (is.character(x)) {
      return(data.frame(water_year = y, floods = nrow(f), a_1 = NA_real_, a_2 = NA_real_,
                        a_3 = NA_real_, principal_decay_h = NA_real_, passed = NA,
                        checks = paste("Not fitted:", x)))
    }
    a <- rp$assess(x, time_step_minutes = step_min,
                   maximum_decay_time = crit$maximum_decay_time,
                   minimum_useful_decay_time = crit$minimum_useful_decay_time)
    r <- rp$roots(x, time_step_minutes = step_min)@table
    v <- r$effective_decay_time_steps[!r$is_growing & is.finite(r$effective_decay_time_steps)]
    data.frame(water_year = y, floods = nrow(f), a_1 = x@coefficients[1],
               a_2 = c(x@coefficients, 0)[2], a_3 = c(x@coefficients, 0, 0)[3],
               principal_decay_h = if (length(v)) max(v) * dt else NA_real_,
               passed = a@passed, checks = a@summary)
  })
  table <- do.call(rbind, rows)
  rownames(table) <- NULL
  data.table::fwrite(table, out("yearly_sets.csv"))
  fitted <- table[!is.na(table$passed), , drop = FALSE]
  list(
    table = table,
    lines = if (!nrow(fitted)) {
      "- The fitted set year by year: no water year had enough complete floods to fit to."
    } else {
      sprintf(paste("- The fitted set year by year (yearly_sets.csv): %d of %d water years",
                    "fitted, %d passing the checks; the principal decay ran from %.3g to %.3g",
                    "hours, a_1 from %.3g to %.3g. A wide spread means one set will not hold",
                    "for every year."), nrow(fitted), nrow(table), sum(fitted$passed),
              min(fitted$principal_decay_h, na.rm = TRUE),
              max(fitted$principal_decay_h, na.rm = TRUE), min(fitted$a_1), max(fitted$a_1))
    },
    record = list(file = "tables/yearly_sets.csv", years = nrow(table),
                  fitted = nrow(fitted), passed = sum(fitted$passed)))
}

# The warning thresholds: postproc.yml's, else site.yml's, else stand-ins at half QMED and
# QMED, as 5_diagnosis takes them.
.pp_thresholds <- function(pp, s, flow, time, dt) {
  if (!is.null(pp$warning_thresholds_m3s)) {
    return(list(levels = stats::setNames(pp$warning_thresholds_m3s,
                                         sprintf("%g m3/s", pp$warning_thresholds_m3s)),
                source = "postproc.yml"))
  }
  if (!is.null(s$thresholds)) {
    return(list(levels = stats::setNames(s$thresholds$value, s$thresholds$name),
                source = "site.yml"))
  }
  markers <- suppressWarnings(flow_markers(flow, dt, time))
  qmed <- markers$value[markers$name == "QMED"]
  if (!length(qmed) || !is.finite(qmed) || qmed <= 0) return(NULL)
  list(levels = c("Half QMED" = round(qmed / 2, 2), "QMED" = round(qmed, 2)),
       source = "stand-ins at half QMED and QMED")
}

# Item 13: hits, misses and false alarms at each warning threshold over the validation window,
# with each set's update at each lead time and with none. Where a set cannot update (a missing
# error), the flow is left as simulated, as a forecast would be.
.pp_warnings <- function(thresholds, set_table, corrections, flow, simulated, val_rows, leads,
                         dt, out) {
  if (is.null(thresholds)) return(NULL)
  sim <- simulated[val_rows]
  obs <- flow[val_rows]
  score <- function(updated) {
    as.data.frame(pdm_threshold_scores(updated, obs, thresholds$levels, dt_hours = dt))
  }
  none <- cbind(set = "none", lead_h = NA_real_, score(sim))
  rows <- lapply(set_table$set, function(n) {
    do.call(rbind, lapply(seq_along(leads), function(j) {
      corr <- corrections[[n]][[j]][val_rows]
      updated <- ifelse(is.finite(corr), sim + corr, sim)
      cbind(set = n, lead_h = leads[j] * dt, score(updated))
    }))
  })
  table <- do.call(rbind, c(list(none), rows))
  rownames(table) <- NULL
  data.table::fwrite(table, out("warnings_updated.csv"))
  table
}

# The lines for the warnings, at the key lead time, for the set judged.
.pp_warning_lines <- function(table, thresholds, judged, label, key_lead_h) {
  if (is.null(table)) {
    return("- Warnings with updating: no thresholds, and no QMED to stand in for them.")
  }
  base <- table[table$set == "none", ]
  upd <- table[table$set == judged & abs(table$lead_h - key_lead_h) < 1e-9, ]
  sprintf(paste("- Warnings with updating, at %s (%s), %s at %g hours against no updating",
                "(warnings_updated.csv): %s."),
          paste(sprintf("%s %.3g m3/s", names(thresholds$levels), thresholds$levels),
                collapse = ", "), thresholds$source, label, key_lead_h,
          paste(sprintf("%s: %d hits, %d misses, %d false alarms against %d, %d, %d",
                        upd$threshold, upd$hits, upd$misses, upd$false_alarms, base$hits,
                        base$misses, base$false_alarms), collapse = "; "))
}

# Item 14: the band the innovations give. Each set's innovations are the errors its one-step
# update leaves in the calibration window; sigma is their root mean square. The band lead
# steps ahead is the update plus and minus .pp_band_halfwidth(); its coverage is the share of
# the validation steps, and of the validation flood steps, whose observed flow falls inside.
.pp_band <- function(set_table, sets, ma, correct, corrections, errors, in_cal, val_rows,
                     val_flood_rows, leads, dt, out, level = 0.95) {
  rows <- lapply(set_table$set, function(n) {
    left <- (errors - correct(n, 1L))[in_cal]
    sigma <- sqrt(mean(left^2, na.rm = TRUE))
    do.call(rbind, lapply(seq_along(leads), function(j) {
      half <- .pp_band_halfwidth(sigma, sets[[n]]@coefficients, ma[[n]], leads[j], level)
      miss <- errors - corrections[[n]][[j]]
      inside <- function(rows) {
        m <- miss[rows]
        m <- m[is.finite(m)]
        c(length(m), if (length(m)) mean(abs(m) <= half) else NA_real_)
      }
      w <- inside(val_rows)
      f <- inside(val_flood_rows)
      data.frame(set = n, lead_h = leads[j] * dt, level = level, sigma = sigma,
                 half_width_m3s = half, steps = w[1], coverage = w[2], flood_steps = f[1],
                 flood_coverage = f[2])
    }))
  })
  table <- do.call(rbind, rows)
  rownames(table) <- NULL
  data.table::fwrite(table, out("innovation_band.csv"))
  table
}

# Item 15: the updates when the rain is 10% out, as input_uncertainty() runs the model: the
# error with and without each set's update at the key lead time over the validation floods.
# The sets keep their coefficients; the errors and innovations are the new run's.
.pp_rain_errors <- function(rp, model, forcing, observed, sets, ma, val_flood_rows, key_steps,
                            out) {
  state0 <- initial_state(model, 0.5)
  rows <- lapply(c(0.9, 1, 1.1), function(f) {
    x <- forcing[c("rain", "pet")]
    x$rain <- x$rain * f
    sim <- run_pdm(model, x, state0)$output$q_m3s
    e <- observed - sim
    do.call(rbind, lapply(names(sets), function(n) {
      corr <- .pp_correct_with(rp, e, unname(sets[[n]]@coefficients), ma[[n]], key_steps)
      m <- .pp_mae(observed, sim, corr, val_flood_rows)
      data.frame(rain = sprintf("%+d%%", round(100 * (f - 1))), set = n, steps = m[["steps"]],
                 mae_none = m[["mae_none"]], mae_updated = m[["mae_updated"]])
    }))
  })
  table <- do.call(rbind, rows)
  table$gain_pct <- 100 * (1 - table$mae_updated / table$mae_none)
  rownames(table) <- NULL
  data.table::fwrite(table, out("rain_error_updates.csv"))
  table
}

# Item 16: how much correction each calibration run needs. Each run that holds a model in
# 4_calibration's project, the latest `most` of them, is run, and the set judged is applied to
# its errors at the key lead time over the validation floods, as IMFS would apply one fixed set.
.pp_runs_need <- function(rp, project, observed, forcing, a, b, val_flood_rows, key_steps,
                          out, most = 30L) {
  entries <- .read_entries(.project_path(project))
  # The candidate is an entry of its own that names the run it proposes.
  candidate <- .latest(entries, "candidate")$entry
  runs <- Filter(function(e) e$type %in% .model_entry_types && !is.null(e$configuration),
                 entries)
  if (!length(runs)) return(NULL)
  runs <- utils::tail(runs, most)
  rows <- lapply(runs, function(e) {
    m <- tryCatch(pdm_from_config(e$configuration), error = function(err) NULL)
    if (is.null(m)) return(NULL)
    sim <- run_pdm(m, forcing[c("rain", "pet")], initial_state(m, 0.5))$output$q_m3s
    err <- observed - sim
    corr <- .pp_correct_with(rp, err, a, b, key_steps)
    s <- .pp_mae(observed, sim, corr, val_flood_rows)
    used <- val_flood_rows[is.finite(corr[val_flood_rows]) & is.finite(observed[val_flood_rows])]
    data.frame(entry = e$id, type = e$type,
               candidate = !is.null(candidate) && as.integer(e$id) == as.integer(candidate),
               steps = s[["steps"]], mae_none = s[["mae_none"]],
               mae_updated = s[["mae_updated"]],
               mean_abs_correction = if (length(used)) mean(abs(corr[used])) else NA_real_)
  })
  table <- do.call(rbind, rows)
  if (is.null(table)) return(NULL)
  table$gain_pct <- 100 * (1 - table$mae_updated / table$mae_none)
  rownames(table) <- NULL
  data.table::fwrite(table, out("calibration_runs_correction.csv"))
  table
}

# The recommended set as FEWS' parameters block (autoOrderMethod with orderSelection false):
# one row a coefficient, its type (ar or ma), its order and its value. The coefficients solve
# e_t = sum a_i e_{t-i} + r_t + sum b_j r_{t-j}.
.pp_fews_parameters <- function(a, b = numeric()) {
  rows <- c(lapply(seq_along(a), function(i) list(type = "ar", order = i, value = unname(a[i]))),
            lapply(seq_along(b), function(j) list(type = "ma", order = j, value = unname(b[j]))))
  list(orderSelection = FALSE, order_ar = length(a), order_ma = length(b),
       subtractMean = FALSE, boxcoxTransformation = FALSE, parameters = rows,
       equation = "e_t = sum a_i e_{t-i} + r_t + sum b_j r_{t-j}")
}
