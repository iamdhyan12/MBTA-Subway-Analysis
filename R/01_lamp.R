# 01_lamp.R — MBTA LAMP subway headways (daily parquet files).
#   station_day_rel : all falls 2019-2025, station x line x direction x day counts
#   arrivals_2025   : every scheduled arrival, Jun-Nov 2025 (input for ML4)
# Implausible headways (ratio > 10 or gap > 3 h) are counted in n_impl and excluded.
# Each day is downloaded, aggregated, written, then the raw file is deleted
# (set KEEP_RAW=1 to keep it). Re-running skips days already in load_log.
# Run from the project root: Rscript R/01_lamp.R
source("R/utils.R")
library(arrow, warn.conflicts = FALSE)
con <- db_connect()
cal <- make_calendar()

base <- "https://performancedata.mbta.com/lamp/subway-on-time-performance-v1/"
idx <- read_csv(download(paste0(base, "index.csv"), file.path(RAW, "lamp_subway", "index.csv")),
                col_types = cols(.default = "c")) |>
  mutate(service_date = as.Date(service_date), size_bytes = as.numeric(size_bytes))

want <- c(unlist(map(2019:2025, \(y) format(seq(make_date(y, 9, 1), make_date(y, 11, 30), by = "day")))),
          format(seq(as.Date("2025-06-01"), as.Date("2025-08-31"), by = "day")))
for (d in setdiff(want, format(idx$service_date)))
  if (!is_loaded(con, "lamp", d)) mark_loaded(con, "lamp", d, 0, "missing")
todo <- idx |> filter(format(service_date) %in% want) |>
  filter(!map_lgl(format(service_date), \(d) is_loaded(con, "lamp", d)))
msg(nrow(todo), " LAMP days to load")

for (i in seq_len(nrow(todo))) {
  d <- format(todo$service_date[i])
  f <- download(todo$file_url[i], file.path(RAW, "lamp_subway", substr(d, 1, 4), basename(todo$file_url[i])))
  x <- read_parquet(f, col_select = c("route_id", "trunk_route_id", "direction_id", "parent_station",
         "stop_id", "trip_id", "move_timestamp", "stop_timestamp", "scheduled_departure_time",
         "scheduled_arrival_time", "headway_trunk_seconds", "scheduled_headway_trunk"))
  if (nrow(x) == 0) { mark_loaded(con, "lamp", d, 0, "empty"); unlink(f); next }

  midnight <- as.numeric(as.POSIXct(d, tz = "America/New_York"))
  obs <- x |>
    mutate(added = as.integer(str_starts(trip_id, "ADDED")),
           sched_s = coalesce(scheduled_departure_time, scheduled_arrival_time),
           act_s = coalesce(move_timestamp, stop_timestamp) - midnight,
           hour = as.integer((if_else(added == 1 | is.na(sched_s), act_s, sched_s) %/% 3600) %% 24),
           ratio = headway_trunk_seconds / scheduled_headway_trunk,
           valid = coalesce(added == 0 & headway_trunk_seconds > 0 & scheduled_headway_trunk > 0, FALSE),
           impl  = valid & (ratio > 10 | headway_trunk_seconds > 3 * 3600),   # implausible
           ok    = valid & !impl,
           long_gap = as.integer(ratio > 1.5))

  day <- obs |>
    group_by(trunk_route_id, route_id, parent_station, direction_id = as.integer(direction_id)) |>
    summarise(n_arrivals = n(), n_added = sum(added), n_impl = sum(impl), n_headways = sum(ok),
              n_long_gap = sum(long_gap[ok]), sum_ratio = sum(ratio[ok]), .groups = "drop") |>
    mutate(mode = "subway", service_date = d, .before = 1)

  dbBegin(con)
  try(dbExecute(con, "DELETE FROM station_day_rel WHERE service_date = ?", params = list(d)), silent = TRUE)
  dbWriteTable(con, "station_day_rel", as.data.frame(day), append = TRUE)
  if (d >= "2025-06-01") {
    wkday <- cal$is_weekday[cal$service_date == d] == 1
    arr <- obs |> filter(ok) |>
      transmute(mode = "subway", service_date = d, route_id, trunk_route_id,
                direction_id = as.integer(direction_id), parent_station, stop_id, hour,
                peak = as.integer(wkday & hour %in% c(7, 8, 16, 17, 18)),
                scheduled_headway_s = as.integer(scheduled_headway_trunk),
                actual_headway_s = as.integer(headway_trunk_seconds), ratio, long_gap)
    try(dbExecute(con, "DELETE FROM arrivals_2025 WHERE service_date = ?", params = list(d)), silent = TRUE)
    dbWriteTable(con, "arrivals_2025", as.data.frame(arr), append = TRUE)
  }
  dbCommit(con)
  mark_loaded(con, "lamp", d, nrow(x))
  if (Sys.getenv("KEEP_RAW") != "1") unlink(f)
  if (i %% 20 == 0 || i == nrow(todo)) msg(sprintf("%d/%d  %s  %d arrivals", i, nrow(todo), d, nrow(x)))
}

# ---- Checks ---------------------------------------------------------------------------
for (s in c("CREATE INDEX IF NOT EXISTS ix_sdr ON station_day_rel(parent_station, service_date)",
            "CREATE INDEX IF NOT EXISTS ix_arr ON arrivals_2025(service_date, route_id)"))
  dbExecute(con, s)
q <- \(s) print(dbGetQuery(con, s))
msg("Days not loaded (missing from index or empty file)")
q("SELECT status, unit FROM load_log WHERE source = 'lamp' AND status != 'ok' ORDER BY unit")
msg("Long-gap rate by fall (scheduled trips only)")
q("SELECT substr(service_date, 1, 4) yr, COUNT(DISTINCT service_date) days, MIN(service_date) first_day,
          SUM(n_headways) headways, ROUND(1.0 * SUM(n_long_gap) / SUM(n_headways), 4) long_gap_rate
   FROM station_day_rel WHERE substr(service_date, 6, 2) IN ('09','10','11') GROUP BY yr")
msg("arrivals_2025 rows by month")
q("SELECT substr(service_date, 1, 7) ym, COUNT(*) n, ROUND(AVG(long_gap), 4) long_gap_rate
   FROM arrivals_2025 GROUP BY ym")
dbExecute(con, "PRAGMA wal_checkpoint(TRUNCATE)")
dbDisconnect(con)
