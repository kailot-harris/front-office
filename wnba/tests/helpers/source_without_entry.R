# source() a production script without starting its command-line entry point.
#
# Scripts that end in `if (!interactive()) <run for real>` run that block when a
# test source()s them under Rscript: check_preseason_trigger.R then runs the live
# hand-off with today's date and the real paths (WNBA#412). Shadowing
# interactive() in the global environment keeps the block dormant.
source_without_entry <- function(path) {
  had <- exists("interactive", envir = globalenv(), inherits = FALSE)
  old <- if (had) get("interactive", envir = globalenv()) else NULL
  assign("interactive", function() TRUE, envir = globalenv())
  on.exit(if (had) assign("interactive", old, envir = globalenv())
          else rm("interactive", envir = globalenv()))
  invisible(source(path))
}
