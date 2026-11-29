# ============================================================ #
# Tool:         drop_one_gauge
# Description:  What each rain gauge adds to a catchment average: the average rebuilt without
#               each gauge in turn, each scored as the full one is (the runoff ratio, how
#               closely the river's quick response follows it, the events it misses), and a
#               verdict for each gauge: it helps, it harms, or it adds little
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-11-29
# Tier:         1
# Inputs:       The full average and the average without each gauge, mm per step; flow, m3/s;
#               the events' rain windows, quick flow and the median series' rain
# Outputs:      A data frame, one row a gauge left out
# Dependencies: stats
# ============================================================ #

#' What each gauge adds to a catchment average
#'
#' A catchment average rests on its gauges, and a gauge can do it harm as well as good: one that
#' sits outside the catchment, catches rain badly, or keeps the wrong time can pull the
#' average away from the river. Rebuilding the average without each gauge in turn, and scoring
#' each as the full average is scored, says which. `compare_rain.R` does the rebuilding; this
#' scores them.
#'
#' Each series is scored three ways, on the steps every series covers:
#'
#' - **the runoff ratio**, the flow over the rain;
#' - **the quick-response correlation**, `r` from [gauge_response()]: how closely the rises in
#'   flow follow the rain;
#' - **the events missed**, the share of the events scored (those the median series gives at
#'   least `missed_min_mm`) in which the series records under `missed_share` of the median
#'   series' rain, or less rain than the event's quick flow.
#'
#' Each gauge is judged by what leaving it out does to the average:
#'
#' - **harms**: without it the correlation rises by more than `tolerance` and no more events
#'   are missed. The average follows the river better without the gauge: check it, or leave
#'   it out;
#' - **helps**: without it the correlation falls by more than `tolerance`, or more events are
#'   missed;
#' - **adds little**: neither, as a gauge whose rain its neighbours already carry.
#'
#' Where the flow has no events to correlate with, the correlation is `NA` and the verdict rests
#' on the events missed alone.
#'
#' @param series A named list of rain series, mm per step, one value a step: the full average
#'   first, then the average without each gauge, each named by the gauge left out.
#' @param flow Flow, m3/s, one value a step.
#' @param floods The events: a data frame with `rain_start` and `rain_end` (rows) and
#'   `quickflow_mm`.
#' @param reference_mm The median series' rain over each event, mm.
#' @param dt The time step, hours.
#' @param area_km2 The catchment area, km2.
#' @param missed_share,missed_min_mm When an event counts as missed, and which events are
#'   scored, as above.
#' @param tolerance The change in correlation that counts.
#' @return A data frame, one row a gauge left out: `gauge`, `runoff_ratio`, `response_r` and
#'   `missed_pct` without it, the change in each from the full average (`d_runoff_ratio`,
#'   `d_response_r`, `d_missed_pct`), and `verdict`; with the full average's scores as
#'   attribute `full`.
#' @examples
#' set.seed(1)
#' n <- 24 * 120
#' truth <- ifelse(stats::runif(n) < 0.05, stats::rexp(n, 0.5), 0)
#' # The river follows the truth, a day's decay.
#' flow <- as.numeric(stats::filter(truth, 0.96, method = "recursive")) * 0.2 + 0.1
#' floods <- data.frame(rain_start = 1, rain_end = n, quickflow_mm = 1)
#' series <- list(full = (truth + truth * 0.5) / 1.5, `gauge a` = truth,
#'                `gauge b` = c(0, utils::head(truth, -1)))
#' gauge_influence(series, flow, floods, reference_mm = sum(truth), dt = 1, area_km2 = 10)
#' @seealso [gauge_response()]
#' @export
gauge_influence <- function(series, flow, floods, reference_mm, dt, area_km2,
                            missed_share = 0.25, missed_min_mm = 2, tolerance = 0.01) {
  .check(is.list(series) && length(series) >= 2 && !is.null(names(series)) &&
           all(nzchar(names(series))) && !anyDuplicated(names(series)),
         "series must be a named list: the full average first, then one without each gauge")
  n <- length(flow)
  .check(all(vapply(series, function(s) is.numeric(s) && length(s) == n, logical(1))),
         "every series must be numeric, one value a step, as long as flow")
  .check(is.data.frame(floods) && all(c("rain_start", "rain_end", "quickflow_mm") %in%
                                        names(floods)),
         "floods needs rain_start, rain_end and quickflow_mm")
  .check(is.numeric(reference_mm) && length(reference_mm) == nrow(floods),
         "reference_mm must give the median series' rain for each event")
  .check(.scalar(dt, 0, strict = TRUE) && .scalar(area_km2, 0, strict = TRUE),
         "dt and area_km2 must be positive")
  .check(.scalar(tolerance, 0), "tolerance must be 0 or more")
  common <- is.finite(flow) & Reduce(`&`, lapply(series, is.finite))
  flow_mm <- flow * dt * 3.6 / area_km2
  ratio <- vapply(series, function(s) sum(flow_mm[common]) / sum(s[common]), numeric(1))
  m <- as.data.frame(lapply(series, function(s) ifelse(common, s, NA)), check.names = FALSE)
  # The correlation needs events in the flow; where none can be found it is unknown, and the
  # verdict rests on the events missed alone.
  r <- tryCatch({
    g <- gauge_response(m, ifelse(common, flow, NA), dt = dt)$summary
    g$r[match(names(series), g$gauge)]
  }, error = function(e) rep(NA_real_, length(series)))
  scored <- is.finite(reference_mm) & reference_mm >= missed_min_mm
  event_rain <- function(s) {
    vapply(seq_len(nrow(floods)), function(k) {
      sum(s[floods$rain_start[k]:floods$rain_end[k]], na.rm = TRUE)
    }, numeric(1))
  }
  missed <- vapply(series, function(s) {
    e <- event_rain(s)
    if (!any(scored)) return(NA_real_)
    100 * mean((e < missed_share * reference_mm | e < floods$quickflow_mm)[scored])
  }, numeric(1))
  full <- c(runoff_ratio = ratio[[1]], response_r = r[1], missed_pct = missed[[1]])
  out <- data.frame(gauge = names(series)[-1],
                    runoff_ratio = unname(ratio[-1]),
                    response_r = r[-1],
                    missed_pct = unname(missed[-1]))
  out$d_runoff_ratio <- out$runoff_ratio - full[["runoff_ratio"]]
  out$d_response_r <- out$response_r - full[["response_r"]]
  out$d_missed_pct <- out$missed_pct - full[["missed_pct"]]
  more_missed <- !is.na(out$d_missed_pct) & out$d_missed_pct > 0
  d_r <- ifelse(is.na(out$d_response_r), 0, out$d_response_r)
  out$verdict <- ifelse(d_r > tolerance & !more_missed, "harms",
                        ifelse(d_r < -tolerance | more_missed, "helps", "adds little"))
  attr(out, "full") <- full
  out
}
