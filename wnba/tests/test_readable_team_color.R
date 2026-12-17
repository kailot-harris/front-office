# tests/test_readable_team_color.R
# Offline tests for readable_team_color() / get_wnba_team_color_readable() in
# tools/viz_common.R: team colors drawn on the dark chart background must reach
# a WCAG contrast of at least 3:1, keep their hue when lifted, and keep the
# teams of one chart distinguishable.
failures <- 0L
ok <- function(label, cond) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s\n", label)); failures <<- failures + 1L }
}
suppressPackageStartupMessages(source("tools/viz_common.R"))
bgs <- c(WNBA_COLORS$bg, WNBA_COLORS$panel)
worst <- function(col) min(vapply(bgs, function(b) wcag_contrast_ratio(col, b), numeric(1)))

ok("black on white is 21:1", abs(wcag_contrast_ratio("#000000", "#FFFFFF") - 21) < 1e-6)
ok("contrast is symmetric", abs(wcag_contrast_ratio("#123456", "#abcdef") - wcag_contrast_ratio("#abcdef", "#123456")) < 1e-9)

# A color that already reads is returned unchanged.
ok("readable color unchanged", readable_team_color("#E03A3E", "#000000", bg = bgs) == "#E03A3E")

# Dark primary with a readable secondary: very dark navy switches to secondary.
ok("navy with bright secondary uses secondary",
   readable_team_color("#0E2240", "#FEC524", bg = bgs) == "#FEC524")
# Dark primary with no good secondary: lifted toward white, still dark-ish hue (blue channel dominant).
lifted <- readable_team_color("#0C2340", NA_character_, bg = bgs)
rgb <- grDevices::col2rgb(lifted)[, 1]
ok("lifted navy reads", worst(lifted) >= 3)
ok("lifted navy stays blue", rgb[["blue"]] > rgb[["red"]])
# Black lifts to a grey that reads.
ok("black lifts to readable grey", worst(readable_team_color("#000000", NA_character_, bg = bgs)) >= 3)
# Vectorised.
v <- readable_team_color(c("#000000", "#E03A3E"), c("#FFFFFF", "#000000"), bg = bgs)
ok("vectorised length", length(v) == 2L)

# Every franchise: resolved color reads on the chart background.
teams <- names(WNBA_TEAM_COLORS)
cols <- vapply(teams, function(t) get_wnba_team_color_readable(t), character(1))
ok("all franchises reach 3:1", all(vapply(cols, worst, numeric(1)) >= 3 - 1e-9))
ok("all franchise colors are valid hex", all(grepl("^#[0-9A-F]{6}$", cols)))

if (failures > 0L) { cat(sprintf("%d failure(s)\n", failures)); quit(status = 1L) }
cat("All readable_team_color tests passed\n")
