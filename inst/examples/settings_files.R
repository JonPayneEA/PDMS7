# ============================================================ #
# Tool:         settings_files
# Description:  A walk through the three settings files (rain.yml, site.yml, basin.yml) on the
#               practice catchment: reading, checking, changing in R, the rain comparison's
#               hand-off, choices, and the scoring a site and a basin share
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-11-30
# Modified:     2026-11-30 - First version, beside the article "Settings files"
# Tier:         1
# Inputs:       None: the practice catchment is made by new_rain_site(practice = TRUE)
# Outputs:      A folder in tempdir() holding rain.yml, site.yml, the practice data and the
#               rain comparison's tables
# Dependencies: pdmS7
# ============================================================ #
#
# Run it a line or a block at a time in RStudio, and read what each step prints. The article
# "Settings files" (vignette("settings-files", package = "pdmS7")) explains each step.
#
#   file.edit(system.file("examples", "settings_files.R", package = "pdmS7"))
#
# It takes under a minute, needs no network, and writes only to a temporary folder.

library(pdmS7)

# ---- 1. A folder and its rain.yml ---------------------------------------------------------

folder <- file.path(tempdir(), "settings_practice")
rain_file <- new_rain_site(folder, practice = TRUE)
file.edit(rain_file)                     # the settings file: section 1 is filled in

rain <- read_rain_settings(rain_file)    # checked, defaults filled, folders made absolute
rain                                     # every setting, as it will run

# ---- 2. Problems are reported together, and a key it does not know is refused -------------

misspelt <- file.path(tempdir(), "misspelt.yml")
writeLines(c("catchment:", "  area_km2: 60", "  grid_spaceing_m: 250"), misspelt)
try(read_rain_settings(misspelt))        # names grid_spaceing_m

# ---- 3. Change a setting in R; it is checked again -----------------------------------------

rain$lta_correction <- "sometimes"
try(read_rain_settings(rain))            # lta_correction must be none, relative or absolute
rain$lta_correction <- "none"
rain$drop_one_gauge <- FALSE             # quicker
rain <- read_rain_settings(rain)

# ---- 4. The comparison and its hand-off ----------------------------------------------------

x <- compare_rain(rain, report = FALSE)  # report = TRUE draws the plots and report.html too
x                                        # the recommendation and the warnings
file.edit(file.path(x$folder, "calibration_inputs.yml"))   # read it; never edit it

# ---- 5. A site.yml that takes its rain from the comparison ----------------------------------

writeLines(c(
  "site:",
  "  name: Practice Brook",
  "  area_km2: 60",
  "data:",
  "  folder: data",
  "  step_hours: 1",
  "  flow: flow.csv",
  "  pet: pet.csv",
  "calibration: [\"2010-10-01\", \"2011-12-31 23:00\"]",
  "validation: [\"2012-01-01\", \"2012-09-28 23:00\"]",
  "rain_comparison: rain_comparison",
  "choices: auto"), file.path(folder, "site.yml"))
site <- read_site_settings(file.path(folder, "site.yml"))
site                                     # rain, rain error, warnings, mask: from the comparison

# A misspelt key in site.yml is refused too. The copy sits beside site.yml, so its paths hold.
misspelt_site <- file.path(folder, "site_misspelt.yml")
writeLines(c(readLines(file.path(folder, "site.yml")), "effrot: quick"), misspelt_site)
try(read_site_settings(misspelt_site))   # names effrot

# ---- 6. choices: auto or manual --------------------------------------------------------------

site$rainfall_factor_reason              # auto: the comparison's decision
site$choices <- "manual"
site <- read_site_settings(site)
site$rainfall_factor_reason              # manual: fixed at 1
site$choices <- "auto"
site$rainfall_factor <- c(0.95, 1.10)    # given: wins under either
site <- read_site_settings(site)
site$rainfall_factor_reason
site$rainfall_factor <- NULL             # back to the comparison's decision
site <- read_site_settings(site)

# ---- 7. A site and a basin with the same keys are scored alike -------------------------------

flow <- read_hydro_series(site$flow)
decisions <- function(z) {
  do.call(rbind, lapply(z$decisions, function(d) data.frame(d[c("name", "chosen", "review")])))
}
from_site <- scoring_inputs(site, flow$time, site$calibration)
decisions(from_site)

# A basin.yml with rain_comparison: and choices: auto gives these keys to the same code.
basin <- list(choices = "auto",
              calibration_inputs = read_calibration_inputs(file.path(folder, "rain_comparison")))
from_basin <- scoring_inputs(basin, flow$time, site$calibration)
identical(decisions(from_site), decisions(from_basin))   # TRUE

# ---- 8. The templates, with a comment on every key ---------------------------------------------

file.edit(system.file("examples", "rain.yml", package = "pdmS7"))
file.edit(system.file("examples", "site.yml", package = "pdmS7"))
file.edit(system.file("examples", "basin.yml", package = "pdmS7"))
