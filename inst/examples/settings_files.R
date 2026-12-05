# ============================================================ #
# Tool:         settings_files
# Description:  The whole way of working with the three settings files, on the practice
#               catchment: rain.yml and the rain comparison, site.yml and calibrate_site.R,
#               then basin.yml and calibrate_batch(), with what each file holds, how it is
#               read and checked, and how the three connect
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-11-30
# Modified:     2026-12-05 - rating.yml and review_rating() in where next
#               2026-12-05 - the comparison writes the catchment's 1_rain, with handoff.yml and
#               index.md
#               2026-11-30 - the calibration of one site and of a batch, commented throughout
#               2026-11-30 - First version, beside the article "Settings files"
# Tier:         1
# Inputs:       None: the practice catchment is made by new_rain_site(practice = TRUE)
# Outputs:      A folder in tempdir(): rain.yml, site.yml and the practice data; the rain
#               comparison's results; a calibrated site; a batch of one basin
# Dependencies: pdmS7
# ============================================================ #
#
# WHAT THIS IS
#   A tour of the settings files, run on a made-up catchment so nothing can go wrong with real
#   data. By the end you will have compared the catchment's rain, calibrated it as a single
#   site, and calibrated it again as a basin in a batch, each run driven by a YAML file:
#
#     rain.yml   ->  compare_rain()       which rain to calibrate on
#     site.yml   ->  calibrate_site.R     one site, calibrated from RStudio
#     basin.yml  ->  calibrate_batch()    many basins, calibrated alike
#
#   The rain comparison writes the catchment's 1_rain folder, with its decision in
#   handoff.yml. Both site.yml and basin.yml name that folder (rain_comparison:), so the
#   calibration takes the rain, its error, its warnings and the periods to leave out from the
#   comparison, never by hand.
#
# HOW TO RUN IT
#   Open it in RStudio and run it ONE BLOCK AT A TIME (select the lines, then Ctrl+Enter),
#   reading what each block prints before moving on:
#
#     file.edit(system.file("examples", "settings_files.R", package = "pdmS7"))
#
#   Do not source() it whole: the first calibration run stops on purpose after checking the
#   data (section 9), and that stop would end the whole script. It takes about three minutes
#   in all, needs no network, and writes only to a temporary folder, deleted when R closes.
#
# THE ARTICLE
#   vignette("settings-files", package = "pdmS7") explains the same steps in prose, with a
#   table of every key in each file.
#
# A NOTE ON NAMES
#   calibrate_site.R runs in your session and leaves its results there (wb, events, model,
#   checks, series and more). It also uses common names of its own, such as folder, site,
#   flow and project, and would overwrite yours. So this script's own variables have names
#   the starter script does not use: practice_dir, rain_settings, comparison, settings,
#   basins_dir and batch_dir.

library(pdmS7)


# ============================================================================================
# PART 1. rain.yml AND THE RAIN COMPARISON
# ============================================================================================

# ---- 1. Make the folder ---------------------------------------------------------------------

# new_rain_site() writes a folder ready for the rain comparison: rain.yml, copied from the
# package's template, and a data folder. With practice = TRUE the data folder holds a made-up
# catchment, and rain.yml is filled in for it:
#   - two years of hourly flow, potential evaporation (PET) and rain over a 60 km2 square;
#   - four rain gauges, three inside the catchment and West Moor 2 km outside it;
#   - two faults, on purpose, for the comparison to find: Hill Farm's logger clock runs three
#     hours late, and Church Green's funnel is blocked from October to December 2011.
# For a real catchment, new_catchment("My_River") makes the same folder with an empty data
# folder and a note saying what to put where, and site.yml beside rain.yml. Neither ever
# overwrites a file that is already there.

practice_dir <- file.path(tempdir(), "settings_practice")
rain_file <- new_rain_site(practice_dir, practice = TRUE)

list.files(practice_dir, recursive = TRUE)   # rain.yml, and the CSV files in data/

# Open rain.yml and read it. Every key has a comment above it saying what it does.
# Section 1 holds what every catchment needs: the area and time step, the boundary, the
# files, the period compared and the gauges. Section 2 is optional: which averages to build,
# the radar, a long-term average grid and the event settings. The rating's checks have their
# own file, rating.yml, and module, review_rating().
file.edit(rain_file)

# ---- 2. Read it into R ------------------------------------------------------------------------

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

# ---- 3. Problems are reported together, by name ------------------------------------------------

# A key the reader does not know is refused, with its name, so a misspelt key can never be
# ignored without a word. Here grid_spacing_m is misspelt:
misspelt_rain <- file.path(tempdir(), "misspelt_rain.yml")
writeLines(c("catchment:",
             "  area_km2: 60",
             "  grid_spaceing_m: 250"), misspelt_rain)
try(read_rain_settings(misspelt_rain))
# -> Settings the script does not know: catchment: grid_spaceing_m.

# A value out of range is refused too. Every problem in the file is listed in one message,
# so the file is fixed once, not once a run.

# ---- 4. Change a setting in R -----------------------------------------------------------------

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

# A caution: change the file or the list in R, not both. If rain.yml is edited after it was
# read, the script compare_rain.R reads the file again and says so, and the changes made in R
# are lost. Keep a change you want to keep in the file.

# ---- 5. Run the comparison ----------------------------------------------------------------------

# compare_rain() builds each average, checks every series against the river's flow, ranks
# them and recommends what to calibrate on. It writes everything to output_folder, 1_rain by
# default, the catchment's rain module:
#   - tables/: the ranking, the water balance, the events, the clocks and the rest, as CSV;
#   - series/: each average as a CSV, ready for calibration;
#   - handoff.yml: the hand-off to calibration (section 6);
#   - settings_used.yml: the settings as run, every default filled in;
#   - report.html and summary.md: the plots (in plots/), each with a note on what good looks
#     like;
#   - cache/: downloads and radar extracts, kept so a second run is quick.
# It also writes index.md in the catchment's folder: what has been run, and when.
# report = FALSE skips the plots and the report, for a batch or a quick look; the tables and
# the hand-off are still written.
comparison <- compare_rain(rain_settings)

# Printed: the recommendation, and what calibration should know.
comparison

# The catchment's front door: each module, when it ran, its headline and whether it is out of
# date. Only 1_rain has run so far.
catchment_status(practice_dir)

# The results are also in R, by name: the ranking, each check's table, the warnings.
comparison$ranking[, c("rain", "place", "double_mass_bend_pct", "missed_events_pct", "lag_h")]
comparison$clocks     # Hill Farm's clock, found three hours late

# Open the report in your browser. Every plot has a note under it: what it shows, what good
# looks like, and what should worry you.
if (interactive()) utils::browseURL(file.path(comparison$folder, "report.html"))

# ---- 6. The hand-off: handoff.yml --------------------------------------------------------------

# The comparison's decision, in one small file. Read it, but never edit it: change rain.yml
# and run the comparison again, so the decision and its evidence always agree.
file.edit(file.path(comparison$folder, "handoff.yml"))
#   module            the run's record for index.md: when, which pdmS7, the headline
#   period            the years the rain was judged over
#   step_hours        the time step of its series: a calibration at another step is refused
#   rain              the recommended series, best first; the first is calibrated on
#   rain_error        how far a storm's rain is typically out, from the gauges' agreement
#   warnings          what calibration should know: here the balance, the late clock and the
#                     area. Each is repeated at the start of a calibration and listed for review
#   mask              periods to leave out of calibration's scores, here an event the first
#                     series missed
#   rainfall_factor   whether calibration may scale the rain, over what range, and why

# read_calibration_inputs() reads it as calibration will:
str(read_calibration_inputs(comparison$folder), max.level = 1)


# ============================================================================================
# PART 2. site.yml AND calibrate_site.R
# ============================================================================================

# ---- 7. Write site.yml ------------------------------------------------------------------------

# For a real site, new_site("My River") writes site.yml from the template, with a comment on
# every key; new_site("Practice", practice = TRUE) gives a ready-made practice of its own.
# Here the site is the rain comparison's catchment, so site.yml is written by hand, in the
# same folder, with only the keys it needs. Every other key takes its default.
#
# Read the YAML below as you would the file. Lines starting with # are comments, ignored by
# the reader. Paths are taken from the folder site.yml is in; data files from data: folder.
writeLines(c(
  "# ---- 1. Fill these in (as in the template's section 1) ----",
  "site:",
  "  name: Practice Brook          # used in titles and file names",
  "  gauge: \"PRACTICE\"             # the gauging station's number, recorded in the log",
  "  area_km2: 60                  # catchment area, km2",
  "data:",
  "  folder: data                  # the folder holding the CSV files",
  "  step_hours: 1                 # hourly data: must match the rain comparison's step",
  "  flow: flow.csv                # m3/s",
  "  pet: pet.csv                  # mm per step",
  "  # No rain: line. The rain comes from the comparison (rain_comparison: below), and",
  "  # giving it both ways is an error.",
  "",
  "# Calibrate on one stretch, check on a later one. The practice has only two years, so",
  "# both are short; for a real site use whole water years and leave a year to warm up.",
  "calibration: [\"2010-10-01\", \"2011-12-31 23:00\"]",
  "validation: [\"2012-01-01\", \"2012-09-28 23:00\"]",
  "",
  "# ---- 2. Optional ----",
  "effort: quick                   # quick, standard or thorough: how hard to search",
  "",
  "# ---- 3. From the rain comparison ----",
  "rain_comparison: 1_rain   # its output folder, beside this file. Left out, with no rain:",
  "                           # line, it would be found all the same: 1_rain is beside it",
  "choices: auto                      # let the evidence decide what is left unset"),
  file.path(practice_dir, "site.yml"))

file.edit(file.path(practice_dir, "site.yml"))
# Compare it with the full template, which has every key and its comment:
file.edit(system.file("examples", "site.yml", package = "pdmS7"))

# ---- 8. Read it into R -------------------------------------------------------------------------

# read_site_settings() reads and checks site.yml as read_rain_settings() does rain.yml. With
# rain_comparison: given, it also reads handoff.yml there and takes from it:
#   - the rain: the recommended series, the first to calibrate on (printed "calibrates");
#   - the rain error, unless rain_error: is given;
#   - the warnings, printed now and repeated when the calibration starts;
#   - the mask: the comparison's periods to leave out ("Left out" below);
#   - the rainfall factor's decision, because choices: auto asks for it (section 10).
# It also checks the two agree: a comparison at another time step is refused, and calibration
# or validation outside the years the comparison judged is added to the warnings.
settings <- read_site_settings(file.path(practice_dir, "site.yml"))
settings

# The keys not in the file have their defaults, such as:
settings$stop_after_checks    # TRUE: the first run checks the data and stops (section 9)
settings$forecast_use         # "stage": how the forecasts are used, which sets the peaks' scoring
settings$output               # where the modules go: beside site.yml, in the catchment

# ---- 9. Problems: a misspelt key ---------------------------------------------------------------

# site.yml refuses a key it does not know, at the top or inside site: and data:, just as
# rain.yml does. Without this check, effrot: quick would run at the default effort.
misspelt_site <- file.path(practice_dir, "site_misspelt.yml")   # beside site.yml, so paths hold
writeLines(c(readLines(file.path(practice_dir, "site.yml")), "effrot: quick"), misspelt_site)
try(read_site_settings(misspelt_site))
# -> Settings calibrate_site.R does not know: effrot.

# ---- 10. choices: auto or manual ---------------------------------------------------------------

# Some settings can be left for the evidence to decide. choices: says whether to let it:
#   manual (the default)  each such setting takes its own default
#   auto                  each one left unset is decided from the evidence, with its reason
#                         recorded, and marked for review where it wants a person's eye
# A setting you give wins either way. Today one setting depends on choices: rainfall_factor,
# the factor calibration may scale all the rain by.
settings$rainfall_factor          # auto: searched over the comparison's range, 1 to 1.073
settings$rainfall_factor_reason   # and why: the balance shows an excess, likely the rain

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

# ---- 11. The first run: the checks only --------------------------------------------------------

# calibrate_site.R is the starter script for one site. It uses the settings object in your
# session, and calls four functions, each writing a module beside 1_rain and 2_rating. With
# stop_after_checks TRUE (the default) it runs only the first, check_record(): it reads and
# checks the data, works out the water balance year by year and looks at each flood, writes
# 3_checks, and stops, a first look at the data before any calibration. Read its report
# before going on. check_record(settings) alone does the same.
source(system.file("scripts", "calibrate_site.R", package = "pdmS7"))

file.edit(file.path(settings$output, "3_checks", "summary.md"))

# ---- 12. The second run: calibrate ---------------------------------------------------------------

# Happy with the checks, let it calibrate. With effort: quick this takes about a minute here;
# on ten years of 15-minute data, quick takes about 20 minutes and standard an hour or two.
# The script then draws the diagnostic plots and tests how errors in the rain carry into
# the flow.
settings$stop_after_checks <- FALSE
source(system.file("scripts", "calibrate_site.R", package = "pdmS7"))

# What it wrote, a module a step, each with report.html (every plot with a note on what good
# looks like and what should worry you), summary.md and handoff.yml:
list.files(settings$output)
#   3_checks        check_record(): the checks, as in the first run
#   4_calibration   calibrate_site(): the calibration project, the log of every run, and
#                   tables/review.csv, every choice the run made and what wants a look
#   5_diagnostics   diagnose_site(): hydrographs, residuals, floods and warnings
#   6_uncertainty   input_uncertainty(): how errors in the rain and evaporation carry
#   index.md        what has been run, and what is out of date
# The script leaves four results in the session: checks, calibration, diagnostics and
# uncertainty. Each function can be run alone, such as diagnose_site(settings) after a change
# to the thresholds, without calibrating again.
file.edit(file.path(settings$output, "4_calibration", "summary.md"))

# The review: every choice the run made for itself, with its reason and the setting that
# changes it, and what a person should look at first. Here: the comparison's three warnings,
# and parameters that ended at the edge of their search.
review_calibration(file.path(settings$output, "4_calibration", "project"))

# To refine the candidate by hand, open the same project in the app: each trial starts from
# the candidate and goes in the one log beside the search. calibration_mode: manual skips the
# search altogether; both runs it and says to refine. Propose the better run as the candidate
# (History tab), then calibrate_site() again validates it and brings 4_calibration up to date.
if (interactive()) calibration_app(settings$home)


# ============================================================================================
# PART 3. basin.yml AND calibrate_batch()
# ============================================================================================

# ---- 13. A basin folder -------------------------------------------------------------------------

# calibrate_batch() calibrates many basins alike, each from its own folder:
#   forcing.csv   time, rain and pet: the basin brings its own rain
#   flow.csv      time and q_m3s
#   basin.yml     the basin's settings
# Here the batch has one basin, the practice catchment again, so the two routes can be set
# side by side. Its rain is the comparison's first series, as it should be: the comparison's
# mask and rainfall factor were judged on that series, and the batch warns if the basin's
# rain is not it.
basins_dir <- file.path(practice_dir, "basins")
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

# ---- 14. Write basin.yml ------------------------------------------------------------------------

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
  "rain_comparison: ../../1_rain   # from this folder, up to the comparison's",
  "choices: auto"), file.path(basin_dir, "basin.yml"))

file.edit(file.path(basin_dir, "basin.yml"))
# The template, with every key a basin may take:
file.edit(system.file("examples", "basin.yml", package = "pdmS7"))

# One difference from site.yml: basin.yml does not refuse a key it does not read, because a
# basin's file may carry notes for people (camels_batch_folders() writes a source: line). A
# misspelt key there takes its default without a word, so read a basin's file against the
# template.

# ---- 15. Run the batch --------------------------------------------------------------------------

# calibrate_batch(basins, output) walks each basin through the same steps: start a project,
# register the data (with the mask and the decisions from basin.yml), choose the structure,
# calibrate, propose the best run and validate it. Each step is written to the basin's log as
# it finishes, so a batch stopped part way carries on from where it was when run again.
# starts = 2 keeps the tour short; the default is 10.
batch_dir <- file.path(practice_dir, "batch")
calibrate_batch(basins_dir, batch_dir, starts = 2)

# One row a basin: done or failed, the step reached, and, for a failure, why. A basin whose
# basin.yml needs fixing fails alone, with the reason here, while the batch moves on.
batch_status(batch_dir)

# Run it again: every step is already in the log, so it passes through in moments.
calibrate_batch(basins_dir, batch_dir, starts = 2)

# The review of every basin together, reviews first: the same list a site's review gives.
review_batch(batch_dir)

# ---- 16. The same scoring for a site and a basin -------------------------------------------------

# scoring_inputs() turns the scoring keys into what a project registers: the mask, the peak
# tolerance and the decisions. calibrate_site.R and calibrate_batch() both call it. Here it is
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

# For your own catchment, the same three steps:
#   1. new_catchment("My_River"), fill in section 1 of rain.yml, compare_rain("My_River")
#      and read 1_rain/report.html. By default the gauges come from the EA Hydrology API: the
#      first run lists those near the catchment, with a map, and stops for you to choose.
#      With 15-minute stage, gaugings or the ratings export, fill in rating.yml and run
#      review_rating("My_River") first: the comparison's water balance reads 2_rating.
#   2. Fill in section 1 of site.yml beside it; put the flow and evaporation in data/ and
#      run calibrate_site.R twice, as above. With no rain: line, the rain comes from 1_rain.
#   3. For many catchments, a folder a basin with forcing.csv, flow.csv and basin.yml, then
#      calibrate_batch(). The article "Calibrating many catchments" says how.
#
# The templates, with the full comment on every key:
file.edit(system.file("examples", "rain.yml", package = "pdmS7"))
file.edit(system.file("examples", "rating.yml", package = "pdmS7"))
file.edit(system.file("examples", "site.yml", package = "pdmS7"))
file.edit(system.file("examples", "basin.yml", package = "pdmS7"))
