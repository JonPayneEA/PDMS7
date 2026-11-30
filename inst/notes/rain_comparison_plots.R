# The HOW TO READ notes for the rain comparison's plots, one block a plot, read into the
# report by read_plot_notes(). Each block is a line "# HOW TO READ <file>", then the note.

# HOW TO READ nearby_gauges.png
# The catchment (outlined), its centroid (cross), the search circle (dashed), and every
# 15-minute rain gauge the EA Hydrology API lists inside it: filled inside the catchment,
# open outside, each with its WISKI ID. The rings are 5 and 10 km out from the boundary.
# Good: several gauges inside the catchment, spread across it, and a few just outside on
#   each side, which steady the multiquadric average at the edges.
# Worry if: no gauge inside, or all of them bunched in one corner (the average will lean
#   on the gauges outside: choose those on the sides storms come from); a gauge far from
#   the rest on high ground (it may see a different climate). Gauges more than 10 km out
#   rarely add anything. The API lists EA gauges only: a gap here may not be a gap on the
#   ground.

# HOW TO READ gauge_map.png
# The catchment (outlined) and the gauges in use (filled, each named with its Thiessen weight
# in brackets), over the part of the catchment nearest each gauge (shaded in that gauge's
# colour): the Thiessen weights are the shares of those parts. The grey rings are 5 and 10 km
# out from the boundary; other gauges the search found are open grey circles.
# Good: the gauges spread across the catchment and around it, each part a fair share.
# Worry if: one gauge's part covers most of the catchment (the averages lean on that gauge:
#   see the effective number of gauges); a gauge in the wrong place (its position: x and y
#   swapped, or the wrong grid); weights given that differ from the parts drawn.

# HOW TO READ variogram.png
# For each pair of gauges (a point), how differently their rain behaves, as half the mean
# squared difference of their rain relative to each wet step's mean, against the distance
# between them; the line is the exponential model kriging uses. Where the line starts (the
# nugget) is the difference between gauges side by side: gauge error and very local rain. The
# range is how far the rain stays related: the line is near its top by three times it. The
# dotted lines mark the closest and the farthest pair: outside them the line is the model's
# alone. The two pairs farthest from the line are named.
# Good: points rising with distance and levelling off, close to the line.
# Worry if: the points are flat (the gauges' rain is no more alike close together than far
#   apart: kriging then weights them nearly equally); one pair far above the others (a gauge
#   out of step with its neighbours: check its record); a range far below the gauges' spacing
#   (the gauges are too far apart to say much about the rain between them). With fewer than
#   six pairs (four gauges) three parameters rest on very few points: read the fit loosely.

# HOW TO READ rain_by_year.png
# One row per rain series: its rain each year (calendar or water year, as year_start_month
# sets; each named by the year it ends in) against the median of all the series that year, as a
# departure in per cent, one symbol per year, joined across the years. Series whose departure
# swings by more than 5 points between years are named in red.
# Good: each series' symbols close together, whatever their distance from zero (a steady
#   difference is a matter of scale, which the water balance then judges).
# Worry if: one series' symbols sit far apart: it read high or low in some years only. A gauge
#   failed, moved or was replaced then; check its record for those years.

# HOW TO READ runoff_ratio_by_series.png
# The runoff ratio (flow / rain) season by season through the record (three months at a
# time, on the steps every series has): the line is the median of the series, the band the
# range between the lowest and the highest, the red line 1. Every series has the same flow, so
# the band is the rain's disagreement and the line the catchment's own rhythm: high in winter,
# when the ground is wet, low in summer.
# Good: a line well below 1 that rises each winter and falls each summer, in a narrow band.
#   Typical yearly ratios: 0.3 to 0.5 in the lowlands, 0.6 to 0.9 in wet uplands, lower on
#   chalk; one winter season can run higher.
# Worry if: the band reaches 1 (some series give less rain than flowed out: they under-catch,
#   or miss storms); the band widens in some seasons only (the series disagree then: a gauge
#   down, or summer storms the gauges caught differently); the line steps up or down and stays
#   there (the flow changed: a new rating, a changed channel).

# HOW TO READ double_mass_by_series.png
# The double-mass curves as departures: each series' cumulative rain, as a share of its total,
# less that of the median of all the series, in per cent, through the record. A series that
# keeps step with the others stays on zero. Series that bend more than 2% are drawn in colour
# and named at the right with the bend; the rest are grey.
# Good: every line near zero. The weather falls on every gauge alike, so it cancels out here:
#   only a change in one series shows.
# Worry if: a line climbs or falls steadily for a stretch and then levels off: that series
#   changed over the stretch (a gauge moved, replaced, overgrown, or its logger failing). The
#   date is on the axis; a few per cent or more deserves a look at its record then.

# HOW TO READ quick_response.png
# Left: one line per rain series, how closely the rise in river flow follows that series' rain
# (correlation, up) at each lag (across, hours after the rain); the three highest peaks in
# colour, the rest grey. Right: the same near the peak, each series less the highest at each
# lag, so the gaps between the series show. quick_response.csv adds, event by event, which
# series explained the rise best (event_wins), whether a series sees the big storms as big
# (size_r), and how often it saw almost no rain when the others saw a storm (dry_events).
# Good: one series peaks clearly highest and wins most events: the river answers to it. All
#   lags positive and a few hours.
# Worry if: a series peaks at a negative lag (rain cannot follow the flow it causes: its
#   clock is wrong); one series' lag differs from the rest by a whole hour or more (a clock or
#   time-zone error); a series has several dry events (a blocked funnel or a logger down). The
#   series are correlated with each other, which blurs the differences: read the order and
#   the gaps between the lines, not the values alone.

# HOW TO READ flood_runoff_ratios.png
# One box per rain series: the runoff ratios (quick flow over that series' rain) of the events
# it was scored on, those with at least missed_min_mm of rain from the median series and every
# step of the series there. Above each box, how many events it was scored on and how many it
# missed. The red line is 1: above it, the event had more quick flow than the series recorded
# rain.
# Good: a narrow box well below 1, with few points near the line and few misses.
# Worry if: a box is wide (the series sees some storms well and others badly); points at or
#   above 1, or many misses (storms that passed the gauges by). Convective summer storms are
#   where single gauges fail most: a catchment average from several gauges usually does better.

# HOW TO READ largest_floods_cumulative.png
# One panel per event, the five largest by peak flow: each series' rain added up through the
# event (left axis; the catchment averages in colour, single gauges thin grey), and the river's
# flow behind it in grey (right axis). The dashed line is the peak; the solid one the end of
# the rain window, the rain the event's runoff ratio counts. The title gives the event's start,
# peak flow and quick flow. largest_events.csv has each series' total and runoff ratio.
# Good: the lines climb together and end close together; the rain comes before the rise in
#   flow, and the lines are flat by the peak; the rain window ends soon after the peak.
# Worry if: the lines fan out (the series disagree on the storm: that spread is the event's
#   rain uncertainty); one line stays flat while the others climb (a storm that missed the
#   gauge, or a gap: a gap counts as no rain here); a line keeps climbing after the flow has
#   peaked (a clock or time-zone error); an average ending far from the gauges around it; the
#   rain window running on for days after the peak (it counts later rain against the event:
#   see event_max_response_h).

# HOW TO READ flood_windows.png
# One panel per event, the five largest by peak flow: the flow (dark line), the baseflow line
# the quick flow is measured above (dashed), the quick flow itself (shaded under the flow),
# the rain window (pale band) and the average of the series' rain each step (bars from the
# top, right axis). The windows are found by DMCA-ESR from the rain and flow alone.
# Good: the rain window covers the burst that drove the rise and ends near the peak; the
#   baseflow line runs under the hydrograph from rise to recession.
# Worry if: the rain window runs on for days after the peak (later rain counted against the
#   event: lower event_max_response_h); it starts after the rain (the event's own rain is
#   missed: a ratio near or above 1); the baseflow line cuts across the rise or rides high
#   above the start of the hydrograph (the quick flow is over- or under-stated).

# HOW TO READ effective_gauges_over_time.png
# One line per catchment average: how many gauges' worth of independent rain it used, day by
# day (the lowest value in each day). Flat at its full value when every gauge reports; it
# drops when a gauge is missing and the average leans on the rest. Grey ticks along the top
# mark the 20 largest events. The dashed line is 1.5, below which the average is effectively
# one gauge.
# Good: lines flat at their full value, with few and short dips, none of them during the
#   large events.
# Worry if: a line sits below 1.5 even when every gauge reports (the weighting rests on one
#   gauge: its faults go straight into the catchment rain); long dips (gauges missing for
#   weeks); dips under the event ticks (those events' rain rests on fewer gauges, so their
#   scores in calibration are less to be trusted).

# HOW TO READ radar_vs_gauge_by_month.png
# One line per gauge: in each calendar month, the median of the radar's daily total over
# the gauge divided by the gauge's own, over days with at least 1 mm in both. The line at 1
# is where they agree. October to September, as the water year runs.
# Each point's size is the number of rain days behind it; a month needs three.
# What it shows: a line above 1 means the radar saw more rain than the gauge caught.
# Good: lines close to 1 and flat through the year.
# Worry if: a line rises in the winter months and falls in summer. Gauges lose more rain to
#   wind in winter (stronger winds, lighter rain, snow), so a winter rise points to the
#   gauge under-catching. Every line rising in spring and summer instead points to the
#   radar over-reading showery rain, or the gauges missing its cores. A line away from 1 by
#   the same amount all year is more likely the radar's own scaling. One gauge apart from
#   the rest points to that gauge's exposure or siting. Small points are few days: noisy.

# HOW TO READ drop_one_gauge.png
# One panel per catchment average recommended for calibration; in it, one row per gauge:
# how much the quick-response correlation changes when the average is rebuilt without
# that gauge. Left of the line, the average follows the river less well without it: the
# gauge helps. Right of the line, better without it: the gauge harms. Filled points are
# gauges outside the catchment.
# Good: every point left of the line or close to it.
# Worry if: a point well right of the line. That gauge pulls the average away from the
#   river: check its record, its clock and its siting before calibrating on the average,
#   or rebuild the average without it. A gauge outside the catchment there may be too far
#   away to stand for the catchment's rain.

# HOW TO READ record_curves.png
# The rating read back from the record: every pair of stage and archived flow, coloured by
# period, with each period's curve. A new period starts where the applied rating changed.
# Red points are flow off the curve: not made from the stage at the time. Dashed lines
# mark the top of the rating and bankfull, where given.
# Good: one tight curve, or a few, each with its date in record_revisions.csv, and few red
#   points.
# Worry if: a period nobody can date to a rating revision, red points in runs (infilled
#   or edited flow), or much of the flow above the top of the rating.
# With one period and nothing off the curve the plot is a single line that says no more
# than the table: it is left out.

# HOW TO READ candidate_band.png
# Left: the candidate rating fitted to the gaugings (dark line), its 95% band (shaded; what it
# covers is in the legend: the gaugings' sampling, and the shared gauging error when
# gauging_uncertainty is given; never stage error or the choice of limbs), the rating in force
# (red, where given), and the gaugings (points), stage against flow on a log scale, so the low
# flows where most gaugings sit are not crushed into a corner. Above the highest gauging
# (dashed) the band is extrapolated and widens. Right: each gauging's flow against the
# candidate's (dark) and the rating in force's (red), per cent, by date.
# Good: the rating in force inside the band wherever the gaugings are; the gaugings scattered
#   evenly about zero on the right, with no drift through the years.
# Worry if: the red line leaves the band where most of the flow passes (the gaugings say the
#   rating in force is off there), or the band balloons above the gaugings where the events
#   are (the top of the rating needs gaugings, not a refit); the gaugings drift on the right
#   (the channel changed over time: weed, a bed shift, a new structure), or summer gaugings
#   sit apart from winter ones (weed growth).

# HOW TO READ balance_years.png
# Each year's flow (points) against the range Fu's curve allows for that year's rain and
# potential evaporation (bars), on the series recommended first. Below the bar, more water
# left than even a thirsty catchment evaporates; above it, more came than the rain explains.
# Good: points inside their bars.
# Worry if: every year below its bar (a slow loss: groundwater out, abstraction, or an area
#   too large), every year above (a slow gain), or the points stepping from one level to
#   another (a change: a new rating, a changed channel, a new abstraction).
# Drawn only with a complete year.

# HOW TO READ flood_ratio_vs_rain.png
# Each event's runoff ratio against its rain, both on log scales, on the series recommended
# first. Events peaking above the top of the rating are filled red; the line is the relation
# fitted to the events below it.
# Good: the red points on the line's run, among the rest.
# Worry if: the red points sit well above the line (the rating reads high at the top) or well
#   below it (bypass, or the rating reads low at the top). Bigger storms giving higher ratios
#   is normal: they fall on wetter ground.

