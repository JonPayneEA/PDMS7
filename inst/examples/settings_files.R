# ============================================================ #
# Tool:         settings_files
# Description:  The whole way of working with the settings files, on the practice catchment:
#               the catchment's folder, rating.yml and review_rating(), rain.yml and
#               compare_rain(), site.yml and the four calibration modules, then basin.yml and
#               calibrate_batch(), with what each file holds, how it is read and checked, and
#               how they connect
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-11-30
# Modified:     2026-12-06 - postproc.yml and postprocess_site(), 7_postprocessing; the ARMA
#               set and the diagnostics of 0.77.0
#               2026-12-05 - rewritten for the catchment layout: new_catchment(), one call a
#               module, and a batch whose basins are catchment folders holding 4_calibration
#               2026-12-05 - rating.yml and review_rating() in where next
#               2026-12-05 - the comparison writes the catchment's 1_rain, with handoff.yml and
#               index.md
#               2026-11-30 - the calibration of one site and of a batch, commented throughout
#               2026-11-30 - First version, beside the article "Settings files"
# Tier:         1
# Inputs:       None: the practice catchment is made by new_catchment(practice = TRUE)
# Outputs:      A catchment folder in tempdir(): the settings files, the practice data and the
#               modules 1_rain to 7_postprocessing; a batch of one basin beside it
# Dependencies: pdmS7 (0.76.0 or later), reach.rate for the rating's review, reach.postproc
#               for the error correction
# ============================================================ #
#
# WHAT THIS IS
#   A tour of the settings files, run on a made-up catchment so nothing can go wrong with real
#   data. By the end you will have reviewed the catchment's rating, compared its rain,
#   calibrated it as a single site, and calibrated it again as a basin in a batch, each run
#   driven by a YAML file:
#
#     rating.yml  ->  review_rating()       2_rating: is the flow record sound?
#     rain.yml    ->  compare_rain()        1_rain: which rain to calibrate on
#     site.yml    ->  check_record()        3_checks: the record checked before calibrating
#                     calibrate_site()      4_calibration: the calibration and its log
#                     diagnose_site()       5_diagnostics: how good the model is, and where not
#                     input_uncertainty()   6_uncertainty: how errors in the inputs carry
#     postproc.yml -> postprocess_site()   7_postprocessing: the AR error correction
#     basin.yml   ->  calibrate_batch()     many basins, calibrated alike
#
#   Each module writes a numbered folder in the catchment's folder, always of the same shape:
#   report.html and summary.md (what it found), handoff.yml (all a later module reads of it),
#   settings_used.yml, tables/ and plots/. index.md says what has been run and what is out of
#   date. A later module takes what it needs from an earlier one's handoff.yml, never by hand.
#
# HOW TO RUN IT
#   Open it in RStudio and run it ONE BLOCK AT A TIME (select the lines, then Ctrl+Enter),
#   reading what each block prints before moving on:
#
#     file.edit(system.file("examples", "settings_files.R", package = "pdmS7"))
#
#   It takes about five minutes in all, needs no network, and writes only to a temporary
#   folder, deleted when R closes.
#
# THE ARTICLE
#   vignette("settings-files", package = "pdmS7") explains the same steps in prose, with a
#   table of every key in each file.

library(pdmS7)


# ============================================================================================
# PART 1. THE CATCHMENT'S FOLDER, THE RATING AND THE RAIN
# ============================================================================================

# ---- 1. Make the folder ---------------------------------------------------------------------

# new_catchment() writes the folder every module works in: a data folder, and a settings file
# a module, each copied from the package's template with a comment on every key: rating.yml,
# rain.yml and site.yml. With practice = TRUE the data folder holds a made-up catchment, and
# each file is filled in for it:
#   - two years of hourly flow, potential evaporation (PET) and rain over a 60 km2 square;
#   - four rain gauges, three inside the catchment and West Moor 2 km outside it;
#   - the flow station's 15-minute stage and flow, its gaugings and its ratings;
#   - faults, on purpose, for the modules to find: Hill Farm's logger clock runs three hours
#     late, Church Green's funnel is blocked from October to December 2011, and the gaugings
#     above 0.8 m sit up to 12% above the rating in force.
# For a real catchment, new_catchment("My_River") makes the same folder with an empty data
# folder and a note saying what to put where. It never overwrites a file already there.

practice_dir <- file.path(tempdir(), "settings_practice")
new_catchment(practice_dir, practice = TRUE)

list.files(practice_dir, recursive = TRUE)   # the three settings files, and data/

# The catchment's front door: each module, when it ran, its headline and whether it is out of
# date. Nothing has run yet.
catchment_status(practice_dir)

# ---- 2. The rating: rating.yml and review_rating() --------------------------------------------

# The flow is only as good as the rating that made it, so the rating comes first. rating.yml
# names the stage, the gaugings and the ratings export; hydrometry owns it. review_rating()
# checks the flow record against the rating it was made with, tests the rating in force
# against the gaugings, and says whether the rating needs more work. It writes 2_rating.
file.edit(file.path(practice_dir, "rating.yml"))
rating <- review_rating(practice_dir)
rating

# Its hand-off holds what the later modules read: the highest flow gauged, the band of a
# candidate rating (for calibration's peak tolerance) and the flow off the curve (to leave out
# of calibration). The rain comparison's water balance reads it next.
file.edit(file.path(practice_dir, "2_rating", "handoff.yml"))

# ---- 3. rain.yml: read it into R --------------------------------------------------------------

# Open rain.yml and read it. Section 1 holds what every catchment needs: the area and time
# step, the boundary, the files, the period compared and the gauges. Section 2 is optional:
# which averages to build, the radar, a long-term average grid and the event settings.
rain_file <- file.path(practice_dir, "rain.yml")
file.edit(rain_file)

# read_rain_settings() reads the file, checks every value and fills in a default for every key
# left out. It turns the folders (data_folder, output_folder, radar_folder and
# radar_processed_folder) into full paths, taken from the folder rain.yml is in, so the whole
# folder can be moved or copied without editing paths.
rain_settings <- read_rain_settings(rain_file)

# Printed, the settings list every key and the value that will be used, defaults included.
# "(none)" means the key is empty: that input is not used, and the check that needs it is
# left out and the report says so.
rain_settings

# The groups in the file (catchment:, files:, period: and so on) are only for reading. Once
# read, the settings are one flat list, one element a key:
rain_settings$area_km2       # from catchment:
rain_settings$period_from    # from period:
rain_settings$rain_methods   # from averages: the four averages the practice builds

# ---- 4. Problems are reported together, by name ------------------------------------------------

# A key the reader does not know is refused, with its name, so a misspelt key can never be
# ignored without a word. Here grid_spacing_m is misspelt:
misspelt_rain <- file.path(tempdir(), "misspelt_rain.yml")
writeLines(c("catchment:",
             "  area_km2: 60",
             "  grid_spaceing_m: 250"), misspelt_rain)
try(read_rain_settings(misspelt_rain))
# -> Settings the script does not know: catchment: grid_spaceing_m.

# A value out of range is refused too. Every problem in the file is listed in one message,
# so the file is fixed once, not once a run. So is a rating key in rain.yml: those belong in
# rating.yml.

# ---- 5. Change a setting in R -----------------------------------------------------------------

# Any setting can be changed in R, as it would be in the file. Pass the settings back to the
# reader and they are checked again:
rain_settings$lta_correction <- "sometimes"
try(read_rain_settings(rain_settings))
# -> lta_correction must be none, relative or absolute.

rain_settings$lta_correction <- "none"
# drop_one_gauge rebuilds each recommended average without each gauge in turn, to show what
# each gauge adds. It is worth having, but it takes a while, so it is turned off for the tour.
rain_settings$drop_one_gauge <- FALSE
rain_settings <- read_rain_settings(rain_settings)

# A caution: change the file or the list in R, not both. Keep a change you want to keep in the
# file, so the next run, yours or a colleague's, makes it too.

# ---- 6. Run the comparison ----------------------------------------------------------------------

# compare_rain() builds each average, checks every series against the river's flow, ranks
# them and recommends what to calibrate on. Its water balance reads 2_rating's hand-off. It
# writes the catchment's rain module, 1_rain:
#   - tables/: the ranking, the water balance, the events, the clocks and the rest, as CSV;
#   - series/: each average as a CSV, ready for calibration;
#   - handoff.yml: the hand-off to calibration (section 7);
#   - settings_used.yml: the settings as run, every default filled in;
#   - report.html and summary.md: the plots (in plots/), each with a note on what good looks
#     like;
#   - cache/: downloads and radar extracts, kept so a second run is quick.
# report = FALSE skips the plots and the report, for a quick look; the tables and the hand-off
# are still written.
comparison <- compare_rain(rain_settings)

# Printed: the recommendation, and what calibration should know.
comparison

# Two modules have run. Had the rating been reviewed again after this, 1_rain would show as
# out of date: it records the checksum of the hand-off it read.
catchment_status(practice_dir)

# The results are also in R, by name: the ranking, each check's table, the warnings.
comparison$ranking[, c("rain", "place", "double_mass_bend_pct", "missed_events_pct", "lag_h")]
comparison$clocks     # Hill Farm's clock, found three hours late

# Open the report in your browser. Every plot has a note under it: what it shows, what good
# looks like, and what should worry you.
if (interactive()) utils::browseURL(file.path(comparison$folder, "report.html"))

# ---- 7. The hand-off: handoff.yml --------------------------------------------------------------

# The comparison's decision, in one small file. Read it, but never edit it: change rain.yml
# and run the comparison again, so the decision and its evidence always agree.
file.edit(file.path(comparison$folder, "handoff.yml"))
#   module            the run's record for index.md: when, which pdmS7, the headline, and the
#                     checksum of each hand-off it read (here 2_rating's)
#   period            the years the rain was judged over
#   step_hours        the time step of its series: a calibration at another step is refused
#   rain              the recommended series, best first; the first is calibrated on
#   rain_error        how far a storm's rain is typically out, from the gauges' agreement
#   warnings          what calibration should know. Each is repeated at the start of a
#                     calibration and listed for review
#   mask              periods to leave out of calibration's scores
#   rainfall_factor   whether calibration may scale the rain, over what range, and why

# read_calibration_inputs() reads it as calibration will:
str(read_calibration_inputs(comparison$folder), max.level = 1)


# ============================================================================================
# PART 2. site.yml AND THE FOUR CALIBRATION MODULES
# ============================================================================================

# ---- 8. site.yml --------------------------------------------------------------------------------

# new_catchment() wrote site.yml from the template, filled in for the practice. Section 1 is
# what every site needs: the name, the gauge, the area, the data files and the time step, and
# the calibration and validation windows. It has no rain: line. With none, the rain comes from
# 1_rain beside it: the series the comparison recommends, its error, its warnings, its mask and
# its rainfall factor. Giving the rain both ways is an error.
file.edit(file.path(practice_dir, "site.yml"))

# ---- 9. Read it into R -------------------------------------------------------------------------

# read_site_settings() reads and checks site.yml as read_rain_settings() does rain.yml. It also
# reads 1_rain's handoff.yml and takes from it:
#   - the rain: the recommended series, the first to calibrate on (printed "calibrates");
#   - the rain error, unless rain_error: is given;
#   - the warnings, printed now and repeated when the calibration starts;
#   - the mask: the comparison's periods to leave out ("Left out" below);
#   - the rainfall factor's decision, because choices: auto asks for it (section 11).
# From 2_rating's it takes the highest flow gauged, when site.yml gives none. It also checks
# the two agree: a comparison at another time step is refused, and calibration or validation
# outside the years the comparison judged is added to the warnings.
settings <- read_site_settings(file.path(practice_dir, "site.yml"))
settings

# The keys not in the file have their defaults, such as:
settings$stop_after_checks    # TRUE: calibrate_site() checks the record and stops (section 12)
settings$calibration_mode     # "auto": calibrate_site() searches (section 13)
settings$forecast_use         # "stage": how the forecasts are used, which sets the peaks' scoring
settings$output               # where the modules go: beside site.yml, in the catchment

# ---- 10. Problems: a misspelt key ---------------------------------------------------------------

# site.yml refuses a key it does not know, at the top or inside site: and data:, just as
# rain.yml does. Without this check, effrot: quick would run at the default effort.
misspelt_site <- file.path(practice_dir, "site_misspelt.yml")   # beside site.yml, so paths hold
writeLines(c(readLines(file.path(practice_dir, "site.yml")), "effrot: quick"), misspelt_site)
try(read_site_settings(misspelt_site))
# -> Settings calibrate_site.R does not know: effrot.
unlink(misspelt_site)

# ---- 11. choices: auto or manual ---------------------------------------------------------------

# Some settings can be left for the evidence to decide. choices: says whether to let it:
#   manual (the default)  each such setting takes its own default
#   auto                  each one left unset is decided from the evidence, with its reason
#                         recorded, and marked for review where it wants a person's eye
# A setting you give wins either way. Today one setting depends on choices: rainfall_factor,
# the factor calibration may scale all the rain by. The practice's site.yml says auto.
settings$rainfall_factor          # the comparison's decision: fixed, or a range to search
settings$rainfall_factor_reason   # and why

settings$choices <- "manual"
settings <- read_site_settings(settings)
settings$rainfall_factor          # NULL: fixed at 1
settings$rainfall_factor_reason

settings$choices <- "auto"
settings$rainfall_factor <- c(0.95, 1.10)   # given: wins under either choice
settings <- read_site_settings(settings)
settings$rainfall_factor_reason             # "a range given in the settings"

settings$rainfall_factor <- NULL            # back to the comparison's decision
settings <- read_site_settings(settings)
# rainfall_factor: auto in the file asks for the comparison's decision whatever choices says.

# ---- 12. The checks: check_record() ------------------------------------------------------------

# check_record() reads and checks the data, works out the water balance year by year, looks
# at each flood's quick flow against its rain and at the recessions, and writes 3_checks: a
# first look at the record before any calibration. Read its report before going on.
checks <- check_record(settings)
file.edit(file.path(settings$output, "3_checks", "summary.md"))

# calibrate_site() runs the checks itself when 3_checks is missing or out of date. While
# stop_after_checks is TRUE, as in a new site.yml, it stops there, so a first run never
# calibrates a record nobody has looked at.
calibrate_site(settings)   # NULL, and a note: read the checks, then set it to FALSE

# ---- 13. Calibrate, diagnose, the inputs' uncertainty and the error correction --------------

# Happy with the checks, let it calibrate. With effort: quick this takes about a minute here;
# on ten years of 15-minute data, quick takes about 20 minutes and standard an hour or two.
settings$stop_after_checks <- FALSE
calibration <- calibrate_site(settings)    # 4_calibration: the project, the log of every run
diagnostics <- diagnose_site(settings)     # 5_diagnostics: hydrographs, residuals, floods
uncertainty <- input_uncertainty(settings) # 6_uncertainty: rain and evaporation errors carried

# Each function writes its own module and leaves its result in the session. Each can be run
# alone: diagnose_site(settings) after a change to the thresholds, without calibrating again.
# The starter script calibrate_site.R makes the same four calls, for those who prefer to
# source() a script; new_site() points to it.

# The error correction, from postproc.yml: three AR sets and an ARMA set checked and scored at
# lead times of 1 to 6 hours, and one recommended for sign-off. It needs reach.postproc. The
# practice data are hourly, so the hand-off says the sets are for testing only: IMFS runs at
# 15 minutes.
if (requireNamespace("reach.postproc", quietly = TRUE)) {
  corrected <- postprocess_site(settings)   # 7_postprocessing: the AR error correction
  corrected$sets
}
catchment_status(practice_dir)   # the modules run, each ok
file.edit(file.path(settings$output, "4_calibration", "summary.md"))

# The review: every choice the run made for itself, with its reason and the setting that
# changes it, and what a person should look at first.
review_calibration(calibration$project)

# calibration_mode: says who calibrates. auto (the default) searches; manual registers the data
# and stops, for calibration by hand; both searches, then says to refine by hand. Either way
# the app opens the same project, 4_calibration/project, and each trial goes in the one log
# beside the search, starting from the candidate. Propose the better run as the candidate
# (History tab), then calibrate_site() again validates it and brings 4_calibration up to date;
# diagnose_site() and input_uncertainty() then show as out of date in index.md.
if (interactive()) calibration_app(practice_dir)


# ============================================================================================
# PART 3. basin.yml AND calibrate_batch()
# ============================================================================================

# ---- 14. A basin folder -------------------------------------------------------------------------

# calibrate_batch() calibrates many basins alike, each from its own folder:
#   forcing.csv   time, rain and pet: the basin brings its own rain
#   flow.csv      time and q_m3s
#   basin.yml     the basin's settings
# Here the batch has one basin, the practice catchment again, so the two routes can be set
# side by side. Its rain is the comparison's first series, as it should be: the comparison's
# mask and rainfall factor were judged on that series, and the batch warns if the basin's
# rain is not it.
basins_dir <- file.path(tempdir(), "settings_practice_basins")
basin_dir <- file.path(basins_dir, "practice_brook")   # the folder's name is the basin's id
dir.create(basin_dir, recursive = TRUE, showWarnings = FALSE)

flow_in <- read_hydro_series(settings$flow)
pet_in <- read_hydro_series(settings$pet)
rain_in <- read_hydro_series(settings$rain[[1]])    # the series the comparison recommends
# The comparison's series cover only the stretch every series has, here a day shorter than
# the flow. So the three are lined up on the rain's steps, by time, not by row.
at <- match(rain_in$time, flow_in$time)
stamp <- format(rain_in$time, "%Y-%m-%d %H:%M:%S", tz = "UTC")   # times in UTC, step start
utils::write.csv(data.frame(time = stamp, rain = rain_in$value,
                            pet = pet_in$value[match(rain_in$time, pet_in$time)]),
                 file.path(basin_dir, "forcing.csv"), row.names = FALSE)
utils::write.csv(data.frame(time = stamp, q_m3s = flow_in$value[at]),
                 file.path(basin_dir, "flow.csv"), row.names = FALSE)
range(rain_in$time)   # the basin's record

# ---- 15. Write basin.yml ------------------------------------------------------------------------

# Only area_km2 and calibration are required. The scoring keys (forecast_use, the peak
# tolerance, the mask, rain_comparison, rainfall_factor and choices) are the same as in
# site.yml, read by the same code, so a site and a basin with the same keys are scored alike.
# File names, rain_comparison: included, are taken from the basin's own folder.
writeLines(c(
  "area_km2: 60",
  "catchment: Practice Brook",
  "gauge: \"PRACTICE\"",
  "calibration: [\"2010-10-01\", \"2011-12-31 23:00\"]",
  "validation: [\"2012-01-01\", \"2012-09-28 23:00\"]",
  "# The two wettest years are held back for a test by default. The practice has only two",
  "# years, so none is held back.",
  "wettest_years: 0",
  "",
  "# ---- How the calibration is scored (as in site.yml) ----",
  paste0("rain_comparison: ", file.path(practice_dir, "1_rain"), "   # the comparison's folder"),
  "choices: auto"), file.path(basin_dir, "basin.yml"))

file.edit(file.path(basin_dir, "basin.yml"))
# The template, with every key a basin may take:
file.edit(system.file("examples", "basin.yml", package = "pdmS7"))

# One difference from site.yml: basin.yml does not refuse a key it does not read, because a
# basin's file may carry notes for people (camels_batch_folders() writes a source: line). A
# misspelt key there takes its default without a word, so read a basin's file against the
# template.

# ---- 16. Run the batch --------------------------------------------------------------------------

# calibrate_batch(basins, output) walks each basin through the same steps: start a project,
# register the data (with the mask and the decisions from basin.yml), choose the structure,
# calibrate, propose the best run and validate it. Each step is written to the basin's log as
# it finishes, so a batch stopped part way carries on from where it was when run again.
# starts = 2 keeps the tour short; the default is 10.
#
# Each log records who made every entry, so say who you are first. calibrate_site() records
# the computer's user for you; the batch, run on servers too, asks.
options(pdmS7.user = "Practice Analyst", pdmS7.role = "custodian")
batch_dir <- file.path(tempdir(), "settings_practice_batch")
calibrate_batch(basins_dir, batch_dir, starts = 2)

# One row a basin: done or failed, the step reached, and, for a failure, why. A basin whose
# basin.yml needs fixing fails alone, with the reason here, while the batch moves on.
batch_status(batch_dir)

# Each basin is a catchment folder holding only 4_calibration, laid out as a site's: the
# project at 4_calibration/project, with handoff.yml and summary.md beside it, and index.md in
# the basin's folder. batch-status.csv is at the top.
list.files(batch_dir)
list.files(file.path(batch_dir, "practice_brook"), recursive = TRUE)[1:6]
catchment_status(file.path(batch_dir, "practice_brook"))

# Run it again: every step is already in the log, so it passes through in moments.
calibrate_batch(basins_dir, batch_dir, starts = 2)

# Every basin's scores in one table, and the review of every basin together, reviews first:
# the same list a site's review gives.
batch_results(batch_dir)
review_batch(batch_dir)

# A basin opens in the app as a catchment does, and its project's report is one call away.
if (interactive()) calibration_app(file.path(batch_dir, "practice_brook"))
# build_report(file.path(batch_dir, "practice_brook", "4_calibration", "project"))

# ---- 17. The same scoring for a site and a basin -------------------------------------------------

# scoring_inputs() turns the scoring keys into what a project registers: the mask, the peak
# tolerance and the decisions. calibrate_site() and calibrate_batch() both call it. Here it is
# called directly: once with the site's settings, once with the keys a basin.yml would give.
decisions <- function(z) {
  do.call(rbind, lapply(z$decisions, function(d) data.frame(d[c("name", "chosen", "review")])))
}
site_scoring <- scoring_inputs(settings, flow_in$time, settings$calibration)
decisions(site_scoring)

basin_keys <- list(
  choices = "auto",
  calibration_inputs = read_calibration_inputs(file.path(practice_dir, "1_rain")))
basin_scoring <- scoring_inputs(basin_keys, flow_in$time, settings$calibration)
identical(decisions(site_scoring), decisions(basin_scoring))   # TRUE: scored alike


# ============================================================================================
# WHERE NEXT
# ============================================================================================

# For your own catchment, the same steps:
#   1. new_catchment("My_River"), and put the data in its data folder (README.txt there says
#      what).
#   2. With 15-minute stage, gaugings or the ratings export, fill in rating.yml and run
#      review_rating("My_River").
#   3. Fill in section 1 of rain.yml and run compare_rain("My_River"). By default the gauges
#      come from the EA Hydrology API: the first run lists those near the catchment, with a
#      map, and stops for you to choose.
#   4. Fill in section 1 of site.yml and run check_record("My_River"); read 3_checks. Then
#      stop_after_checks: false, and calibrate_site(), diagnose_site() and
#      input_uncertainty(), or source calibrate_site.R, which calls all four.
#   5. For forecasting, fill in postproc.yml and run postprocess_site("My_River"); read
#      7_postprocessing, and take its recommendation to sign-off.
#   6. catchment_status("My_River") at any time: what has run, and what is out of date.
#   7. For many catchments, a folder a basin with forcing.csv, flow.csv and basin.yml, then
#      calibrate_batch(). The article "Calibrating many catchments" says how.
#
# The templates, with the full comment on every key:
file.edit(system.file("examples", "rating.yml", package = "pdmS7"))
file.edit(system.file("examples", "rain.yml", package = "pdmS7"))
file.edit(system.file("examples", "site.yml", package = "pdmS7"))
file.edit(system.file("examples", "postproc.yml", package = "pdmS7"))
file.edit(system.file("examples", "basin.yml", package = "pdmS7"))
