# ============================================================ #
# Tool:         postproc_core
# Description:  The arithmetic of 7_postprocessing that needs no AR classes: assess()'s
#               criteria at a model's step, the fixed-lead correction for a whole series, the
#               scores, the recommendation rule, the Ljung-Box statistic over gaps and the
#               floods' rising limbs and recessions
# Flode Module: standalone; target reach.hydro
# Author:       pdmS7 contributors
# Created:      2026-12-06
# Tier:         1
# Inputs:       Plain vectors and data frames
# Outputs:      Vectors, lists and data frames for postprocess_site()
# Dependencies: stats
# ============================================================ #

# assess()'s criteria, in model steps, for a model's step. reach.postproc sets them for
# 15-minute steps: a root may decay for 240 steps (60 hours) at most, and at least one must
# decay for 8 steps (2 hours). At another step the same hours give other numbers of steps.
.pp_criteria <- function(step_minutes) {
  .check(.scalar(step_minutes, 0, strict = TRUE), "step_minutes must be a positive number")
  list(maximum_decay_time = 60 * 60 / step_minutes,
       minimum_useful_decay_time = 2 * 60 / step_minutes)
}

# The weights that give an AR set's correction lead steps ahead from the last order errors,
# newest first. Each forecast error is the coefficients (Deltares convention) times the order
# errors before it, so a forecast is linear in the errors it starts from; the weights are the
# forecast from each unit error in turn.
.pp_lead_weights <- function(coefficients, lead) {
  p <- length(coefficients)
  .check(p >= 1 && all(is.finite(coefficients)), "coefficients must be finite numbers")
  .check(.scalar(lead, 1) && lead == round(lead), "lead must be a whole number of steps, 1 or more")
  vapply(seq_len(p), function(k) {
    state <- replace(numeric(p), k, 1)
    for (step in seq_len(lead)) state <- c(sum(coefficients * state), state[-p])
    state[1]
  }, numeric(1))
}

# The correction lead steps ahead at every row of a series of errors: at row i, from the errors
# at rows i - lead, i - lead - 1, and so on, as reach.postproc::fixed_lead_ar() gives it, but
# for the whole series at once. NA where any of those errors is missing or before the start.
.pp_fixed_lead <- function(errors, coefficients, lead) {
  w <- .pp_lead_weights(coefficients, lead)
  n <- length(errors)
  out <- numeric(n)
  for (k in seq_along(w)) {
    shift <- lead + k - 1L
    lagged <- if (shift >= n) {
      rep(NA_real_, n)
    } else {
      c(rep(NA_real_, shift), errors[seq_len(n - shift)])
    }
    out <- out + w[k] * lagged
  }
  out
}

# Mean absolute errors with and without updating, over the rows where the observed flow, the
# simulated flow and the correction are all known.
.pp_mae <- function(observed, simulated, correction, rows) {
  rows <- rows[is.finite(observed[rows]) & is.finite(simulated[rows]) &
                 is.finite(correction[rows])]
  if (!length(rows)) return(c(steps = 0, mae_none = NA_real_, mae_updated = NA_real_))
  c(steps = length(rows),
    mae_none = mean(abs(observed[rows] - simulated[rows])),
    mae_updated = mean(abs(observed[rows] - simulated[rows] - correction[rows])))
}

# The recommendation (postprocessing-plan.md, decision 5): of the sets that may be recommended
# and pass assess(), the one with the lowest error at the key lead time; a simpler set within
# tolerance of it wins; none when none beats no updating. scores has one row a set: set,
# eligible, passed, mae_updated and mae_none. Returns the set's name, or NA, and the reason.
.pp_recommend <- function(scores, tolerance = 0.02, simplest_first = .postproc_sets) {
  ok <- scores$eligible & scores$passed & is.finite(scores$mae_updated)
  if (!any(ok)) {
    return(list(set = NA_character_,
                reason = "No set both passes the checks and may be recommended."))
  }
  ok <- ok & scores$mae_updated < scores$mae_none
  if (!any(ok)) {
    return(list(set = NA_character_,
                reason = "No set that passes the checks beats no updating at the key lead time."))
  }
  best <- min(scores$mae_updated[ok])
  near <- scores$set[ok & scores$mae_updated <= best * (1 + tolerance)]
  chosen <- simplest_first[simplest_first %in% near][1]
  lowest <- scores$set[ok][which.min(scores$mae_updated[ok])]
  list(set = chosen,
       reason = if (identical(chosen, lowest)) {
         "The lowest error at the key lead time of the sets that pass the checks."
       } else {
         sprintf(paste("Within %g%% of the lowest error (%s), and simpler, so it wins."),
                 100 * tolerance, lowest)
       })
}

# The Ljung-Box statistic from a series' autocorrelation, with missing steps passed over, as
# stats::Box.test() gives it for a series with none: n (n + 2) times the sum over the lags of
# the squared autocorrelation over n - lag, n the steps known; chi-squared on lags - fitdf
# degrees of freedom.
.pp_ljung_box <- function(x, lags, fitdf = 0) {
  n <- sum(is.finite(x))
  .check(n > lags + 1, "too few steps for the Ljung-Box statistic")
  r <- stats::acf(x, lag.max = lags, plot = FALSE, na.action = stats::na.pass)$acf[-1]
  q <- n * (n + 2) * sum(r^2 / (n - seq_len(lags)))
  df <- lags - fitdf
  c(statistic = q, df = df, p_value = stats::pchisq(q, df, lower.tail = FALSE), steps = n)
}

# The rows of each flood's rising limb (start to peak) and recession (peak to end).
.pp_limbs <- function(start, peak, end) {
  list(rising = unlist(Map(seq.int, start, peak)),
       recession = unlist(Map(seq.int, peak, end)))
}
