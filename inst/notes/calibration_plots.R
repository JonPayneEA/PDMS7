# The HOW TO READ notes for the calibration modules' plots (3_checks to 7_postprocessing), one
# block a plot, read into each module's report by read_plot_notes(). Each block is a line
# "# HOW TO READ <file>", then the note.

# HOW TO READ series.png
# Rain on top (bars, mm per step), flow below (m3/s), over the whole record.
# Good: every burst of rain is followed, within hours, by a rise in flow, and the flow falls
#   away smoothly between storms.
# Worry if: the flow is flat for weeks (a stuck gauge); it jumps up or down in one step and
#   stays there (a rating or datum change); a big storm brings no rise, or a rise has no rain
#   (a missed or misplaced storm); long empty stretches (gaps).

# HOW TO READ budyko.png
# Each water year as a point: across, how dry the climate is (potential evaporation / rain);
# up, the share of the rain that never reached the river (loss / rain, or 1 - runoff ratio).
# The dashed lines are physical limits: a catchment cannot lose more than all its rain (the
# flat line at 1), nor evaporate more than the air can take (the sloping line). The curve is
# where a typical catchment sits; the open circle is the whole record.
# Good: points below both dashed lines, near the curve, close together.
# Worry if: a point sits above a dashed line. That is impossible for a closed catchment, so
#   the data are wrong: rain too high, flow too low, or water leaving underground or by
#   abstraction. Points far below the curve mean more flow than climate explains: rain too
#   low (common in the uplands) or water arriving from outside the catchment.

# HOW TO READ years.png
# Two lines across the water years: the runoff ratio (flow / rain) and the loss over
# potential evaporation; the line at 1 is the limit for both. Amber points are flagged
# years, open points incomplete years.
# Good: both lines fairly level, wet years a little higher in runoff ratio, both below 1.
# Worry if: either line crosses 1, or jumps in one year and stays at the new level. A step
#   usually means a new rain gauge, a new rating or a new abstraction, not a change in the
#   weather. Calibrate on the years after a step, or find out why.

# HOW TO READ double_mass.png
# Cumulative flow against cumulative rain, from the start of the record; the dashed line
# joins its ends.
# Good: the curve stays on the dashed line. Short wiggles are just wet and dry spells.
# Worry if: the curve bends and keeps the new slope. Steeper after the bend means more flow
#   per mm of rain than before, flatter means less: something in the rain or the flow record
#   changed at that point. summary.md names the year of any large shift.

# HOW TO READ runoff_ratio_by_year.png
# One bar per water year (October to September): the share of the year's rain that left the
# catchment as river flow. The dashed line is the whole record; the red line at 1 is where
# flow would equal rain. Amber bars are years the water balance flags.
# Good: bars of similar height, wetter years a little taller, all well below 1. Typical
#   ratios: 0.3 to 0.5 in the lowlands, 0.6 to 0.9 in wet uplands, lower on chalk.
# Worry if: a bar reaches 1 (more flow than rain: the rain is too low or water comes in from
#   outside); one year stands far from the rest (check that year's rain and flow); the bars
#   step up or down part way through the record (a change in a gauge or the catchment).

# HOW TO READ rain_series_compared.png
# One bar per rain file: the average rain a year each gives the catchment.
# Good: bars within a few per cent of each other.
# Worry if: they differ by 10% or more. The model cannot tell which is right; the spread is
#   a measure of how uncertain the rain is, and so of how uncertain any flow forecast is. The
#   table beside it gives the runoff ratio from each: the one nearer a sensible ratio for
#   the catchment is likelier to be right.

# HOW TO READ events_balance.png
# One point per flood: across, the rain that fell on the catchment for it; up, the quick flow
# it produced (the flood's water above the baseflow), both in mm. Both axes are logarithmic.
# The dashed line is a runoff ratio of 1, quick flow equal to rain; the faint lines are 0.5
# and 0.1. Grey points are floods set aside.
# Good: a band of points rising from lower left to upper right, below the dashed line, wet
#   winter floods nearer 0.5 and summer storms nearer 0.1.
# Worry if: points above the dashed line. A flood cannot produce more quick flow than its
#   rain, so the gauges missed the storm (it fell between them, or as snow that melted
#   later). Those floods are set aside; many of them mean the rain record is poor.

# HOW TO READ recessions.png
# Each point is a day in a dry spell: across, the flow that day; up, how fast it was falling.
# Both axes are logarithmic. The bold line is fitted through the binned points; the reference
# lines show the slope a linear store (1), a cubic store (5/3) and an exponential store (2)
# would give. The fitted slope says how the river's store empties.
# Good: the points form a clear band and the fitted slope lies near one reference line. That
#   store is the one to expect in the calibration (summary.md names it).
# Worry if: the points are a wide cloud (few dry spells, or noisy low flows); the interval on
#   the slope is wide (the data cannot choose); the points bend (two stores at work, such as
#   soil water then groundwater); or the calibration later picks a store far from this one.

# HOW TO READ gauge_response.png
# One line per rain gauge: how closely the rise in river flow follows that gauge's rain
# (correlation, up) at each lag (across, hours after the rain). The peak of each line is
# that gauge's best lag. gauge_response.csv adds, flood by flood, which gauge explained the
# rise best (event_wins), and how often a gauge saw almost no rain when the others saw a
# storm (dry_events).
# Good: every gauge peaks at a positive lag of a few hours, the heights close together; the
#   wins shared about as you would expect from where the gauges sit.
# Worry if: a gauge peaks at a negative lag (rain cannot follow the flow it causes: its clock
#   is wrong); one gauge's lag differs from the rest by a whole number of hours (a time zone
#   or clock change); a gauge has no wins, a low line, or several dry events (a blocked
#   funnel, a logger down, or a gauge in the wrong place). Correlations between gauges blur
#   the differences: read the order and the gaps, not the values alone.

# HOW TO READ hydrograph_validation.png
# Observed flow and the model's flow against time, rain above.
# Good: the model rises and falls with the river, its peaks close in size and time.
# Worry if: peaks are consistently too high or too low (the fast response is wrong); the
#   model rises before or after the river (the time delay is wrong); low flows between
#   storms drift away (the slow stores are wrong); a single storm is missed entirely (look
#   for that storm in the rain first: the model can only respond to rain it is given).

# HOW TO READ duration_validation.png
# The flow duration curve: every flow, sorted from highest to lowest. Across, the
# percentage of time a flow is exceeded; up, the flow, on a log scale. The left end is
# floods, the right end droughts.
# Good: the two curves lie on top of each other from end to end.
# Worry if: the model's curve is above or below on the left (floods too big or too small)
#   or on the right (low flows wrong: the groundwater store or the losses). A model can match
#   one end and miss the other; for flood forecasting the left half matters most.

# HOW TO READ volume_validation.png
# Cumulative volume of water: everything that has passed the gauge since the window began,
# observed and modelled.
# Good: the lines stay together and finish within a few per cent (the subtitle gives it).
# Worry if: the gap widens steadily. The model makes too much or too little water overall:
#   rain bias, evaporation, or water lost or gained underground. A gap that opens in one
#   storm or one season points to that storm or season.

# HOW TO READ residuals_validation.png
# Modelled minus observed flow at each step (faint), with its 30-day average (bold). Above 0
# the model is too high, below too low. Storm peaks run off the scale on purpose.
# Good: the average line hugs 0 all year.
# Worry if: it sits above or below 0 for months (a bias), or swings with the seasons, such as
#   too high in summer and too low in winter (evaporation or the soil store is wrong).

# HOW TO READ checks_bounds.png
# One row per parameter: where the calibrated value sits in the range the search was
# allowed, from 0 (the lower limit) to 1 (the upper). Amber: at a limit.
# Good: every point somewhere inside, away from the ends.
# Worry if: a point is pressed against 0 or 1. The search wanted to go further than a
#   sensible value, usually to make up for something else: rain that is too low or high, a
#   structure that does not suit the catchment, or a gauge problem. Find the cause before
#   using the model; widening the range rarely fixes it.

# HOW TO READ checks_peaks.png
# The largest floods: across, the observed peak; up, the model's peak. Points on the
# diagonal are exact; the band either side is 20%. Colours mark calibration and validation.
# Good: most points inside the band, scattered either side of the diagonal.
# Worry if: points fall below the band at the right (the biggest floods underestimated, the
#   most costly error for warnings); validation points fare worse than calibration points.

# HOW TO READ checks_timing.png
# The same floods: up, how many hours the model's peak came after the observed one (above 0
# late, below 0 early).
# Good: points within an hour or two of 0, either side.
# Worry if: most points sit on one side. A model consistently late gives less warning time;
#   the time delay or the fast store needs looking at.

# HOW TO READ checks_balance.png
# The event balance (see events_balance.png in 3_checks), for the floods the calibration
# scored, coloured by window. Read it the same way: points above the dashed line had more
# quick flow than rain, so their rain is doubtful.

# HOW TO READ search_stages.png
# The calibration's scores after each stage of the search: NSE (weighted to floods), log NSE
# (weighted to low flows) and 1 minus the volume error. 1 is perfect.
# Good: scores rising, or holding, from stage to stage.
# Worry if: a stage makes things clearly worse; the later stages then had to repair it.

# HOW TO READ search_starts.png
# Each stage was run from several random starting points. Each point is where one start
# finished (lower is better); the highlighted one was kept.
# Good: the starts finish close together. The record pins the model down.
# Worry if: they finish far apart. Different parameter sets fit almost as well, so the
#   values are not to be trusted one by one, and a rerun may give a different model.

# HOW TO READ search_windows.png
# The chosen model's NSE, log NSE and KGE (another overall score; 1 is perfect) on the
# calibration years and on the validation years, side by side.
# Good: validation close to calibration.
# Worry if: validation falls well below calibration (by 0.1 or more). The model has learnt
#   the calibration years rather than the catchment; try a longer calibration window.

# HOW TO READ sensitivity.png
# One bar per parameter, one panel per score: how much moving that parameter over its whole
# range moves the score. Long bars matter; short bars hardly matter.
# Good: the bars you expect to matter are long (the soil store size and the fast store for
#   floods; the slow stores for low flows).
# Worry if: a parameter's bar is very short. The record cannot fix it, so its calibrated
#   value is little better than a guess: do not read meaning into it, and do not compare it
#   between catchments. Fixing it at a typical value is safer.

# HOW TO READ forecast_skill.png
# Across, how far ahead the forecast looks (hours); up, its skill compared with persistence,
# the forecast that the flow stays as it is now. The dashed line at 0 is persistence; 1 would
# be perfect. Forecasts are updated with the flow observed up to their start, as in operations.
# Good: the line well above 0 at every lead time, highest at the longer leads (persistence
#   is hard to beat an hour ahead, easy to beat twelve hours ahead).
# Worry if: the line sits near or below 0. The model adds nothing over watching the gauge.

# HOW TO READ parameter_drift.png
# The record cut into periods and the model calibrated on each in turn. Each line is one
# parameter's place in its range (0 lower limit, 1 upper), period by period.
# Good: flat lines. The record says the same thing about the catchment throughout.
# Worry if: a line climbs or falls steadily, or steps. Something changed: a new rain gauge
#   (shows in the rainfall factor or soil store), a new rating (the slow stores), land use or
#   abstraction. A line that jumps about with no pattern is a parameter the data cannot fix
#   (see sensitivity.png).

# HOW TO READ thresholds_validation.png
# For each warning threshold, the times in the validation years the river crossed it, split
# into hits (the model crossed it too, within six hours), misses (the river crossed, the model
# did not), and false alarms (the model crossed, the river did not).
# These count the model's plain run, without updating: the test of the model itself. The
# updated forecasts, as issued in operations, are in warning_lead_time.png, so a crossing can
# be a miss here and still be warned there.
# Good: mostly hits, few misses, few false alarms.
# Worry if: misses outnumber false alarms (the model is too low in floods: warnings would come
#   late or not at all), or false alarms dominate (warnings would be issued for nothing and
#   people would stop trusting them). Misses usually cost more than false alarms.

# HOW TO READ warning_lead_time.png
# One row per time the river crossed a threshold in the validation years. The filled point is
# the notice an updated forecast gave: how many hours before the crossing the first forecast
# issued showed the river reaching the threshold. The open point is the same without
# updating, which is the model's plain run. Forecasts are issued hourly, so notice comes in
# whole hours; 12 hours is the most this check looks for. A missing point means no forecast
# before the crossing showed it.
# Important: these forecasts use the rain that actually fell, as if the rain forecast were
#   perfect. They show the notice the catchment and the model allow, an upper limit. Real
#   warnings lose some of it to errors in the rain forecast.
# Good: most crossings warned several hours ahead, and the updated points no worse than the
#   others.
# Worry if: many crossings have little or no notice (a fast catchment, or a model late on
#   its rising limbs: see checks_timing.png); or updating gives less notice than the bare
#   model (the updating drags the forecast towards the current, lower flow, or chases noise
#   in a 15-minute record).

# HOW TO READ annual_maxima.png
# One point per complete water year: across, the largest flow observed that year; up, the
# largest the model gave. The diagonal is exact, the faint lines 20% either side. The
# dashed lines, if shown, are the highest flow ever gauged: beyond them the observed flows
# come from extending the rating, and are less certain (amber points).
# Good: points close to the diagonal across the range, the model's median annual maximum
#   (its QMED) close to the observed.
# Worry if: the largest years fall below the diagonal (the model underestimates the floods
#   that matter most); or the amber points are the ones the model misses, in which case
#   the rating, not the model, may be wrong.

# HOW TO READ seasonal_flows.png
# The average flow in each calendar month of the validation years, observed and modelled,
# from October (the start of the water year) to September. seasons_validation.csv gives each
# season's volume bias and NSE.
# Good: the two lines follow each other through the year, high in winter, low in late summer.
# Worry if: the model is too high in summer and too low in winter, or the reverse (the
#   evaporation or the soil store's size is wrong); the summer recession falls too fast or too
#   slowly (the groundwater store). A model good in winter and poor in summer will miss
#   summer thunderstorm floods.

# HOW TO READ recessions_model.png
# The recession plot of 3_checks/plots/recessions.png, with the model's own recessions drawn over
# the river's in orange.
# Good: the two clouds and their fitted lines lie together: the model's stores empty at the
#   river's pace.
# Worry if: the model's line is steeper or flatter, or sits above or below the river's. The
#   model then drains too fast or too slowly in dry weather, and its low flows, and the wetness
#   of the catchment when the next storm arrives, will be wrong.

# HOW TO READ regional_parameters.png
# One row per parameter. Grey points: the values calibrated for the 20 CAMELS-GB catchments
# whose water balance is most like this site's (runoff ratio and losses). Blue: this site.
# All are placed within the search range, 0 at the lower limit, 1 at the upper.
# Good: the blue point sits among the grey ones. Similar catchments, similar models.
# Worry if: the blue point is far outside the grey cloud. Either this catchment really is
#   different (look for a reason: chalk, a reservoir, a town), or the calibration has made up
#   for a problem in the data. Grey points spread across the whole range mean the parameter
#   is poorly determined everywhere, and the comparison says little. The bulk run is hourly
#   with the rainfall factor fixed at 1; keep that in mind for fc and the time constants.

# HOW TO READ largest_flood_with_rain_10pct_out.png
# The largest flood in the validation years: observed (grey), the model with the rain as
# measured (blue), and the model with every rain value 10% lower (amber dashed) and 10% higher
# (red dashed). Nothing else is changed.
# What it shows: the spread between the dashed lines is how far the forecast peak moves for
#   a rain error of a size that is common. If that spread is wider than the gap between the
#   model and the observed flow, the rain, not the model, limits the forecast.
# Typical: the peak moves by more than 10%, because once the soil is wet nearly all the
#   extra rain runs off.

# HOW TO READ rain_error_band.png
# The largest flood in the validation years. The model was run many times, each time with
# every storm's rain multiplied by its own random factor (typically within the rain_error in
# the settings), and the shaded band holds the middle 90% of the flows those runs gave. The
# grey line is the observed flow.
# What it shows: how much a flood forecast can be trusted when the rain is no better than
#   this. The band is wider at the peak than in the recession: rain errors matter most when
#   the catchment is wet. rain_error_band_floods.csv does the same for the ten largest
#   validation floods.
# Good: the observed peak inside the band for most of the ten floods. The model is then as
#   good as its rain allows.
# Worry if: the observed peaks fall outside the band, most on one side. The model, not just
#   the rain, is off for those floods; or the rain error is larger than the setting assumes.

# HOW TO READ parameter_uncertainty_band.png
# The largest validation flood again. This band comes not from the rain but from the
# model: a Bayesian calibration finds every parameter set the calibration years allow, and
# the band holds 90% of the flows they give, with the model's usual error added.
# parameter_posterior.csv gives each parameter's range.
# Good: about 90% of the observed flow inside the band over the validation years
#   (summary.md gives the share), and the band narrow enough to be useful.
# Worry if: far less than 90% of the flow falls inside (the model is overconfident: its
#   errors are larger than it believes); the band is very wide (the data cannot pin the
#   parameters down); rhat in the table above 1.2 for any parameter (the search had not
#   settled; set bayes_generations higher, such as 4000, and run again).

# HOW TO READ comparison_largest_flood.png
# The largest flood, with the observed flow (black) and each model on the same rain: the new
# calibration, and the earlier project or the PDM for PCs model.
# Good: the new model as close to the observed flow as the old, or closer, in peak and timing.
# Worry if: the old model is clearly better on this flood. Check the scores table too: one
#   flood is one flood, but the largest matters most for warnings.


# HOW TO READ roots.png
# Each set's roots on the complex plane, one panel a set. Each root is a part of the error that
# fades at its own pace: the label is how long that part takes to fall to 37%. The grey ring is
# the decay the checks accept, from 2 to 60 hours; the circle is where a root stops fading.
# Good: one root in the grey ring, the others inside it, none outside the circle.
# Worry if: a root sits outside the circle (the correction grows without end), a root is
#   ringed in orange (it breaks a check: it oscillates, or lasts too long), or every root sits
#   near the centre (the correction is gone within a step or two and adds nothing).

# HOW TO READ lead_times.png
# The mean absolute error at each lead time, over the validation window (left) and its floods
# (right). The dashed line is the model with no updating; each solid line is a set; a
# dot-dash line is a set that fails the checks. The dotted line marks the key lead time, where
# the recommendation is judged.
# Good: the sets well below the dashed line at short leads, meeting it gently further out.
# Worry if: a set sits above the dashed line (updating makes the forecast worse), or the sets
#   gain over the whole window but not over the floods, which is where the forecasts matter.

# HOW TO READ floods_updated.png
# The three largest validation floods. At the forecast origin (the vertical line) the set
# takes the errors so far and corrects the simulated flow over the shaded hours ahead.
# Good: the updated line starts on the observed and drifts back to the simulated, closer to
#   the observed than the simulated is.
# Worry if: the updated line overshoots the observed peak, or moves away from it: the error at
#   the origin was not one that persists.

# HOW TO READ root_contributions.png
# What each root adds to the correction of an error of 1 that has held for the last few
# steps, lead time by lead time; the thick line is their sum.
# Good: the sum falls smoothly from 1 towards 0 over the lead times scored.
# Worry if: the sum swings above 1 or below 0 (roots fighting each other), or one root carries
#   it all at long leads (the correction rests on one slow part).

# HOW TO READ error_acf.png
# The model's error against itself some hours later: left, how much of it persists (the
# autocorrelation); right, what each lag adds once the shorter lags are known (the partial
# autocorrelation). Lines for the whole record, the floods, rising limbs and recessions.
# Good: the left lines fall slowly, so the error persists and an AR set can carry it forward;
#   the right lines are near 0 after the first two or three lags, so three coefficients suffice.
# Worry if: the rising limbs' error fades much faster than the recessions' (one set will suit
#   neither well), or the right lines stay large past three lags.

# HOW TO READ timing_vs_gain.png
# Each validation flood as a point: across, how many hours late (right) or early (left) the
# model's peak is; up, how much updating cuts the error at the key lead time. Larger points
# are larger floods.
# Good: points high up at every timing error.
# Worry if: the gain falls away as the timing error grows. The AR corrects an error that
#   persists; a peak in the wrong place gives one that changes sign, which it cannot follow.
#   Fix the timing in the model before relying on the correction.

# HOW TO READ poc_et_ar.png
# Proof of concept, not for operational use. The mean absolute error at each lead time from
# origins on the validation floods' rising limbs: no updating, the set compared, and
# event-triggered AR, which switches to an event set when the rain reaches a depth.
# Good: event-triggered AR below the set at the longer leads, where the rain matters.
# Worry if: it is above the set: the trigger fires too often or too late for this catchment.
