# ============================================================ #
# Tool:         test-settings-article
# Description:  The article "Settings files" names every key the readers take, so a key
#               added to rain.yml, site.yml, postproc.yml or basin.yml cannot go undocumented
#               there
# Flode Module: standalone; target reach.forcing
# Author:       pdmS7 contributors
# Created:      2026-11-30
# Modified:     2026-11-30 - First version
# Tier:         1
# Inputs:       vignettes/settings-files.Rmd (inst/doc once built); the readers' key lists
# Outputs:      None
# Dependencies: testthat
# ============================================================ #

settings_article <- function() {
  candidates <- c(test_path("..", "..", "vignettes", "settings-files.Rmd"),
                  system.file("doc", "settings-files.Rmd", package = "pdmS7"))
  found <- candidates[nzchar(candidates) & file.exists(candidates)]
  if (!length(found)) skip("the article's source is not here")
  paste(readLines(found[1], warn = FALSE), collapse = "\n")
}

# Keys not named in backticks in the article.
unnamed <- function(keys, text) keys[!vapply(keys, function(k) grepl(paste0("`", k, "`"), text,
                                                                     fixed = TRUE), logical(1))]

test_that("the article names every key rain.yml takes", {
  text <- settings_article()
  expect_identical(unnamed(names(pdmS7:::.rain_defaults()), text), character(0))
})

test_that("the article names every key postproc.yml takes", {
  text <- settings_article()
  expect_identical(unnamed(names(pdmS7:::.postproc_defaults()), text), character(0))
})

test_that("the article names every key site.yml takes, by its name in the file", {
  text <- settings_article()
  keys <- unique(vapply(pdmS7:::.site_keys, function(w) w[length(w)], ""))
  # 34 settings, each named once in .site_keys (calibration_mode the 34th, in 0.74.1).
  expect_length(keys, 34L)
  expect_identical(unnamed(keys, text), character(0))
})

test_that("the article names every key the batch reads from basin.yml", {
  text <- settings_article()
  # The keys the batch's functions read from a basin's settings (meta$key and m$key), less the
  # two it adds itself (folder, scoring), and the scoring keys it passes on.
  ns <- asNamespace("pdmS7")
  code <- unlist(lapply(grep("^\\.(batch|basin)_", ls(ns, all.names = TRUE), value = TRUE),
                        function(f) deparse(get(f, envir = ns))))
  read <- unique(sub(".*\\$", "", unlist(regmatches(code, gregexpr("\\b(m|meta)\\$[a-z_0-9]+",
                                                                   code)))))
  keys <- union(setdiff(read, c("folder", "scoring")), pdmS7:::.basin_scoring_keys)
  # The two required keys are among them, so the search found the batch's reads.
  expect_true(all(c("area_km2", "calibration") %in% keys))
  expect_identical(unnamed(keys, text), character(0))
})
