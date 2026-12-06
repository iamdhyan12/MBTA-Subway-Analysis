# 03b_reliability.R — station-year reliability (complete fall weekdays) and scheduled service.
# Adds to station_year:
#   n_rel_days, n_complete_days, mean_completeness, long_gap_all, long_gap_rate, n_headways_complete,
#   sched_trips (scheduled departures on the typical weekday), sched_hw_peak_min (mean scheduled
#   headway 7:00-8:59, averaged over line-directions at the station), service_ratio (vs Fall 2019).
# Rules: long_gap_rate uses complete station-days only and needs >= 10 of them.
# Run from the project root: Rscript R/03b_reliability.R
source("R/utils.R")
con <- db_connect()
MIN_REL_DAYS <- 10

rel <- dbGetQuery(con, "
SELECT parent_station AS stop_id, year,
       COUNT(*)                         AS n_rel_days,
       SUM(is_complete)                 AS n_complete_days,
       AVG(completeness)                AS mean_completeness,
       1.0 * SUM(n_long_gap) / NULLIF(SUM(n_headways), 0) AS long_gap_all,
       1.0 * SUM(CASE WHEN is_complete = 1 THEN n_long_gap END) /
             NULLIF(SUM(CASE WHEN is_complete = 1 THEN n_headways END), 0) AS long_gap_rate,
       SUM(CASE WHEN is_complete = 1 THEN n_headways END) AS n_headways_complete
FROM station_day
WHERE is_weekday = 1 AND is_fall = 1
GROUP BY parent_station, year") |>
  mutate(year = as.integer(year),
         n_complete_days = coalesce(as.numeric(n_complete_days), 0),
         long_gap_rate = if_else(n_complete_days >= MIN_REL_DAYS, long_gap_rate, NA_real_))

sched <- dbGetQuery(con, "
SELECT parent_station AS stop_id, feed_year AS year,
       SUM(n_departures) AS sched_trips,
       AVG(CASE WHEN hour IN (7, 8) THEN mean_headway_min END) AS sched_hw_peak_min
FROM gtfs_sched_headways
WHERE day_type = 'weekday'
GROUP BY parent_station, feed_year") |>
  mutate(year = as.integer(year)) |>
  group_by(stop_id) |>
  mutate(service_ratio = sched_trips / sched_trips[year == 2019][1]) |>
  ungroup()

new_cols <- setdiff(c(names(rel), names(sched)), c("stop_id", "year"))
sy <- dbReadTable(con, "station_year") |>
  select(-any_of(new_cols)) |>                       # safe to rerun
  left_join(rel,   by = c("stop_id", "year")) |>
  left_join(sched, by = c("stop_id", "year"))
dbWriteTable(con, "station_year", as.data.frame(sy), overwrite = TRUE)
dbExecute(con, "CREATE UNIQUE INDEX IF NOT EXISTS ix_sy ON station_year(stop_id, year)")

# ---- Checks --------------------------------------------------------------------------------
q <- \(s) print(dbGetQuery(con, s))
rs <- sy |> filter(in_recovery_set == 1)
msg("Recovery set: stations with a long-gap rate, pooled rate (weighted by headways), per fall")
print(rs |> group_by(year) |>
        summarise(stations_with_rate = sum(!is.na(long_gap_rate)),
                  pooled_rate = weighted.mean(long_gap_rate, n_headways_complete, na.rm = TRUE),
                  median_complete_days = median(n_complete_days, na.rm = TRUE)), n = Inf)
msg("Recovery-set stations without a long-gap rate")
print(rs |> filter(is.na(long_gap_rate)) |> count(station_name, name = "falls_without_rate"))
msg("Share of ADDED trains among all trains seen, fall weekdays, per year")
q("SELECT substr(r.service_date, 1, 4) AS year,
          SUM(r.n_added) AS added, SUM(r.n_arrivals) AS arrivals,
          ROUND(100.0 * SUM(r.n_added) / SUM(r.n_arrivals), 1) AS pct_added
   FROM station_day_rel r JOIN calendar c ON c.service_date = r.service_date
   WHERE c.is_weekday = 1 AND c.is_fall = 1
   GROUP BY substr(r.service_date, 1, 4)")
msg("Scheduled service vs Fall 2019 (median service_ratio) by line group and fall")
print(rs |> group_by(line_group, year) |>
        summarise(service_ratio = round(median(service_ratio, na.rm = TRUE), 2), .groups = "drop") |>
        pivot_wider(names_from = year, values_from = service_ratio))
msg("Correlation across station-years: long-gap rate vs scheduled peak headway (expect negative)")
print(cor(rs$long_gap_rate, rs$sched_hw_peak_min, use = "complete.obs"))
dbDisconnect(con)
