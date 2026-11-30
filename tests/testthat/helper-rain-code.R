# The rain comparison's code as text: the script, and each stage of compare_rain() deparsed,
# for tests that check what the comparison writes or calls. The stages are read from the
# package, installed or loaded, so the check does not depend on the source being kept.
rain_code <- function() {
  ns <- asNamespace("pdmS7")
  stages <- grep("^\\.rain_stage_(data|checks|decide|report|settings_used)$",
                 ls(ns, all.names = TRUE), value = TRUE)
  c(readLines(system.file("scripts", "compare_rain.R", package = "pdmS7")),
    unlist(lapply(stages, function(s) deparse(get(s, envir = ns), width.cutoff = 500L))))
}

# The HOW TO READ notes of the rain comparison's plots.
rain_notes_file <- function() {
  system.file("notes", "rain_comparison_plots.R", package = "pdmS7")
}
