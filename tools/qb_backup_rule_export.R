# Raw CSV exports for tools/qb_backup_rule_second.py (NFL_analytics#490): plain dumps of the study data files, no study function called.
# Run: QBR_DATA=<folder> Rscript tools/qb_backup_rule_export.R . Writes x_*.csv into that folder. logs_primary.duckdb is a copy of the pipeline log.
D <- Sys.getenv("QBR_DATA"); w <- function(x,f) write.csv(x,file.path(D,f),row.names=FALSE)
l <- as.data.frame(readRDS(file.path(D,"prediction_accuracy_log.rds"))); for(k in names(l)) if(inherits(l[[k]],"POSIXct")) l[[k]] <- as.numeric(l[[k]]); options(digits=17); w(l,"x_log.csv")
s <- as.data.frame(readRDS(file.path(D,"schedules_cache.rds"))); w(s[s$season>=2025&s$game_type=="REG",c("game_id","season","week","gameday","gametime","home_team","away_team","home_score","away_score","home_qb_id","away_qb_id","home_qb_name","away_qb_name")],"x_sch.csv")
past <- s[s$season %in% 2003:2025 & s$game_type=="REG" & !is.na(s$home_score) & !is.na(s$home_qb_id) & !is.na(s$away_qb_id), ]; w(data.frame(seasons=length(unique(past$season)), games=nrow(past)),"x_past.csv")
p <- as.data.frame(readRDS(file.path(D,"nfl_pbp_2026.rds"))); print(intersect(c("qb_dropback","passer_player_id","passer_player_name","play_id","order_sequence"),names(p)))
q <- p[p$qb_dropback %in% 1 & !is.na(p$passer_player_id),c("game_id","play_id","posteam","passer_player_id","passer_player_name")]; w(q,"x_pbp.csv")
sn <- as.data.frame(readRDS(file.path(D,"snap_counts_cache.rds"))); w(sn[sn$position=="QB"&sn$offense_snaps>0,c("game_id","team","player","offense_snaps","offense_pct")],"x_snap.csv")
d <- as.data.frame(readRDS(file.path(D,"depth_charts_2025.rds"))); w(d[d$pos_abb%in%"QB"&d$pos_rank%in%1,c("dt","team","gsis_id","player_name")],"x_dc25.csv")
con <- DBI::dbConnect(duckdb::duckdb(),file.path(D,"logs_primary.duckdb"),read_only=TRUE); tb <- DBI::dbListTables(con); print(tb)
for(t in tb){ f<-DBI::dbListFields(con,t); print(f); m<-intersect(c("message","msg"),f); if(length(m)) {x<-DBI::dbGetQuery(con,sprintf("select * from %s where %s ilike '%%QB-backup%%' or %s ilike '%%backup_flags%%'",t,m[1],m[1])); w(x,paste0("x_msg_",t,".csv")); print(nrow(x))}}
DBI::dbDisconnect(con,shutdown=TRUE)
d6 <- as.data.frame(readRDS(file.path(D,"download-2026/depth_charts_2026.rds"))); w(d6[d6$pos_abb%in%"QB"&d6$pos_rank%in%1,c("dt","team","gsis_id","player_name")],"x_dc26.csv")
