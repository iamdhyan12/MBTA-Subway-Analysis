# 03c_summaries.R — mid-week premium, system / line / station summaries, CSV export.
#   system_year     : fall — recovery (weighted and median), long-gap rate, service, mid-week premium
#   line_year       : line group x fall — same measures
#   station_summary : one row per station — 2019 and 2025 values, changes, recovery trend 2021-2025
# Run from the project root: Rscript R/03c_summaries.R
source("R/utils.R")
con <- db_connect()
OUT <- file.path(DATA_DIR, "03_derived")
dir.create(OUT, recursive = TRUE, showWarnings = FALSE)

st <- dbReadTable(con, "stations")
dw <- dbReadTable(con, "station_year_dow")

# ---- 1. Mid-week premium per station-year ------------------------------------------------
mw <- dw |>
  group_by(stop_id, year) |>
  summarise(midweek_premium = mean(riders[dow %in% c("Tue", "Wed", "Thu")]) /
                              mean(riders[dow %in% c("Mon", "Fri")]),
            .groups = "drop") |>
  mutate(year = as.integer(year))
sy <- dbReadTable(con, "station_year") |>
  select(-any_of("midweek_premium")) |>
  left_join(mw, by = c("stop_id", "year"))
dbWriteTable(con, "station_year", as.data.frame(sy), overwrite = TRUE)
dbExecute(con, "CREATE UNIQUE INDEX IF NOT EXISTS ix_sy ON station_year(stop_id, year)")

# ---- 2. System and line summaries (recovery set, station-years with a recovery value) ---
summ <- function(d) d |> summarise(
  stations           = n(),
  riders             = sum(riders),
  riders_2019        = sum(riders_2019),
  recovery_aggregate = riders / riders_2019,
  recovery_median    = median(recovery),
  recovery_mean      = mean(recovery),
  stations_with_rate = sum(!is.na(long_gap_rate)),
  long_gap_rate      = weighted.mean(long_gap_rate, n_headways_complete, na.rm = TRUE),
  service_ratio      = median(service_ratio, na.rm = TRUE),
  midweek_premium    = median(midweek_premium, na.rm = TRUE),
  .groups = "drop")
rs <- sy |> filter(in_recovery_set == 1, !is.na(recovery))
system_year <- rs |> group_by(year) |> summ()
line_year   <- rs |> group_by(line_group, year) |> summ()

# ---- 3. Station summary ------------------------------------------------------------------
trend <- rs |>
  filter(year >= 2021) |>
  group_by(stop_id) |>
  filter(n() >= 3) |>
  summarise(trend_2021_2025 = unname(coef(lm(log_recovery ~ year))[2]), .groups = "drop")
wide <- function(vars, y) sy |>
  filter(year == y) |>
  select(stop_id, all_of(vars)) |>
  rename_with(\(n) paste0(n, "_", y), all_of(vars))
station_summary <- st |>
  select(stop_id, station_name, line_group, lines, in_recovery_set, has_lamp,
         flag_glx, flag_relocated, lat, lon) |>
  left_join(wide(c("riders", "recovery", "long_gap_rate", "sched_hw_peak_min",
                   "service_ratio", "midweek_premium"), 2025), by = "stop_id") |>
  left_join(wide(c("riders", "long_gap_rate", "sched_hw_peak_min", "midweek_premium"), 2019),
            by = "stop_id") |>
  left_join(trend, by = "stop_id") |>
  mutate(long_gap_change = long_gap_rate_2025 - long_gap_rate_2019,
         midweek_change  = midweek_premium_2025 - midweek_premium_2019)

# ---- 4. Save to the database and to CSV -------------------------------------------------
out <- list(station_year = sy, station_year_dow = dw, system_year = system_year,
            line_year = line_year, station_summary = station_summary)
for (nm in names(out)) {
  dbWriteTable(con, nm, as.data.frame(out[[nm]]), overwrite = TRUE)
  write_csv(out[[nm]], file.path(OUT, paste0(nm, ".csv")))
}
dbExecute(con, "CREATE UNIQUE INDEX IF NOT EXISTS ix_sy ON station_year(stop_id, year)")

# ---- 5. Checks ---------------------------------------------------------------------------
msg("System summary per fall")
print(system_year |> mutate(across(where(is.double), \(x) round(x, 3))), n = Inf, width = Inf)
msg("Line groups, Fall 2025, by weighted recovery")
print(line_year |> filter(year == 2025) |> arrange(recovery_aggregate) |>
        select(line_group, stations, recovery_aggregate, recovery_median, long_gap_rate, service_ratio))
msg("Cross-check: monthly file (subway lines, Sep-Nov weekday averages) vs our gated aggregate")
mon <- dbGetQuery(con, "
  SELECT CAST(substr(month, 1, 4) AS INTEGER) AS year, SUM(ridership_average) AS monthly_riders
  FROM ridership_monthly
  WHERE daytype = 'Weekday' AND route_or_line != 'All Bus'
    AND substr(month, 6, 2) IN ('09', '10', '11') AND substr(month, 1, 4) BETWEEN '2019' AND '2025'
  GROUP BY substr(month, 1, 4)")
print(mon |> mutate(monthly_ratio = monthly_riders / monthly_riders[year == 2019]) |>
        left_join(select(system_year, year, gated_ratio = recovery_aggregate), by = "year") |>
        mutate(across(ends_with("ratio"), \(x) round(x, 3))))
msg("Stations whose mid-week premium rose from 2019 to 2025")
print(station_summary |> filter(in_recovery_set == 1) |>
        summarise(stations = sum(!is.na(midweek_change)),
                  share_rose = mean(midweek_change > 0, na.rm = TRUE)))
msg("Recovery trend 2021-2025: stalled or falling stations (slope <= 0)")
print(station_summary |> filter(in_recovery_set == 1, trend_2021_2025 <= 0) |>
        select(station_name, line_group, recovery_2025, trend_2021_2025))
msg("Files written to ", OUT)
print(file.info(list.files(OUT, full.names = TRUE))[, "size", drop = FALSE])
db_finalize(con)
dbDisconnect(con)
