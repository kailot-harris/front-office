# Input for tools/wpa_backfill_archives.mjs (issue 676): cached plays (fields only, never the play text) and box
# rosters for every scheduled 2025-26 game. Reads and writes the study scratch folder only.
# Usage: Rscript tools/wpa_backfill_export.R <scratch dir>   (needs <dir>/cache and <dir>/margins)
args <- commandArgs(TRUE); stopifnot(length(args) == 1, dir.exists(args[1]), !grepl("public/data", normalizePath(args[1], "/"))); setwd(args[1])
suppressPackageStartupMessages(library(jsonlite))
m <- read.csv("margins/margins_2025_26.csv", colClasses = c(game_id = "character")); stopifnot(nrow(m) == 1230)
p <- as.data.frame(readRDS("cache/nba_pbp_2026.rds")); b <- as.data.frame(readRDS("cache/nba_player_box_2026.rds"))
p$game_id <- as.character(p$game_id); b$game_id <- as.character(b$game_id)
dir.create("backfill/input", recursive = TRUE, showWarnings = FALSE)
fix <- c(GS = "GSW", NY = "NYK", SA = "SAS", NO = "NOP", UTAH = "UTA", WSH = "WAS")
kp <- c("id","sequence_number","period_number","clock_display_value","home_score","away_score","team_id","type_text","scoring_play","shooting_play","score_value","points_attempted","athlete_id_1","athlete_id_2","athlete_id_3","wallclock")
ps <- split(p[, kp], p$game_id); bs <- split(b, b$game_id); add <- list(); st <- list()
for (i in seq_len(nrow(m))) { id <- m$game_id[i]; z <- bs[[id]]; q <- ps[[id]]
  ids <- as.character(z$athlete_id); pl <- if (is.null(q)) character(0) else unique(na.omit(as.character(c(q$athlete_id_1, q$athlete_id_2, q$athlete_id_3))))
  side <- function(s) { y <- z[z$home_away == s, ]; ab <- unique(y$team_abbreviation); tid <- unique(as.character(y$team_id)); stopifnot(length(ab) == 1, length(tid) == 1)
    r <- y[!is.na(y$athlete_id), ]; d <- data.frame(id = as.character(r$athlete_id), name = r$athlete_display_name, position = ifelse(is.na(r$athlete_position_abbreviation), "", r$athlete_position_abbreviation), starter = r$starter %in% TRUE, listed = TRUE)
    if (!is.null(q)) for (u in setdiff(pl, ids)) { su <- q[q$type_text %in% "Substitution" & (q$athlete_id_1 %in% u | q$athlete_id_2 %in% u), ]
      if (nrow(su) && all(su$team_id %in% tid)) { d <- rbind(d, data.frame(id = u, name = paste("unlisted", u), position = "", starter = FALSE, listed = FALSE)); add[[length(add) + 1]] <<- data.frame(id = id, side = s, team = ab, player = u, subs = nrow(su), noid_rows = sum(is.na(y$athlete_id) & !(y$did_not_play %in% TRUE)), noid_starters = sum(is.na(y$athlete_id) & y$starter %in% TRUE)) } }
    st[[length(st) + 1]] <<- data.frame(id = id, side = s, starters = sum(d$starter), dup = anyDuplicated(d$id))
    list(id = tid, espn = ab, abbr = if (ab %in% names(fix)) unname(fix[ab]) else ab, score = as.integer(y$team_score[1]), players = d) }
  h <- side("home"); w <- side("away"); dt <- z$game_date_time[1]
  if (!is.null(q)) q$wallclock <- as.character(q$wallclock)
  write(toJSON(list(id = id, date = format(as.POSIXct(dt), "%Y-%m-%dT%H:%MZ", tz = "UTC"), game_date = as.character(z$game_date[1]), margin = m$margin[i], home = h, away = w, plays = q), auto_unbox = TRUE, na = "null", null = "null", digits = NA, dataframe = "rows"), file.path("backfill/input", paste0(id, ".json"))) }
a <- do.call(rbind, add); s <- do.call(rbind, st); cat("placeholder players added:\n"); print(a); cat("team-games without 5 starters:", sum(s$starters != 5), " duplicate roster ids:", sum(s$dup > 0), "\n")
un <- unlist(lapply(m$game_id, function(id) { q <- ps[[id]]; if (is.null(q)) return(NULL); setdiff(unique(na.omit(as.character(c(q$athlete_id_1, q$athlete_id_2, q$athlete_id_3)))), as.character(bs[[id]]$athlete_id)) })); cat("unlisted ids, games each:\n"); print(table(un))
x <- b[b$game_id %in% m$game_id & !(b$did_not_play %in% TRUE), ]; cat("not flagged DNP: no id", sum(is.na(x$athlete_id)), "| minutes missing with id", sum(is.na(x$minutes) & !is.na(x$athlete_id)), "| minutes 0:", sum(x$minutes %in% 0), "\n")
q0 <- x[is.na(x$minutes) & !is.na(x$athlete_id), ]; cat("of the missing-minutes ones, in any play:", sum(mapply(function(g, a) { q <- ps[[g]]; any(c(q$athlete_id_1, q$athlete_id_2, q$athlete_id_3) %in% a) }, q0$game_id, q0$athlete_id)), "\n")
nosc<-names(which(sapply(ps[m$game_id[m$game_id %in% names(ps)]], function(q) any(diff(q$home_score) < 0 | diff(q$away_score) < 0)))); cat("score falls:", nosc, "\n")
fin <- sapply(m$game_id, function(id) { q <- ps[[id]]; if (is.null(q)) return("no plays"); z <- bs[[id]]; k <- nrow(q); if (q$home_score[k] == z$team_score[z$home_away == "home"][1] && q$away_score[k] == z$team_score[z$home_away == "away"][1]) "ok" else "last score off" }); print(table(fin)); print(fin[fin != "ok"])
