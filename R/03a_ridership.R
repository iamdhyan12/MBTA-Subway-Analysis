# 03a_ridership.R — station-year ridership and recovery (fall weekdays), plus day-of-week detail.
#   station_year     : station x fall — weekday riders, days used, recovery vs Fall 2019
#   station_year_dow : station x fall x weekday — riders, and recovery vs the same weekday in Fall 2019
# Rules: fall weekdays only; low_day = 0 (partly reported or shut-down days left out);
#        a station-year needs >= 30 usable weekdays (of 61) to get a recovery value.
# Run from the project root: Rscript R/03a_ridership.R
source("R/utils.R")
con <- db_connect()
MIN_DAYS <- 30

st <- dbReadTable(con, "stations")
gd <- dbGetQuery(con, "SELECT stop_id, service_date, year, dow, entries, low_day
                       FROM gated_daily WHERE is_weekday = 1")   # gated_entries is fall-only

# ---- 1. Station x fall -------------------------------------------------------------------
sy <- gd |>
  group_by(stop_id, year) |>
  summarise(n_weekdays = n(),
            n_low_days = sum(low_day),
            n_days     = sum(low_day == 0),
            riders     = mean(entries[low_day == 0]),
            .groups = "drop") |>
  mutate(riders      = if_else(is.nan(riders), NA_real_, riders),
         enough_days = as.integer(n_days >= MIN_DAYS))

base <- sy |> filter(year == 2019, enough_days == 1) |> select(stop_id, riders_2019 = riders)

sy <- sy |>
  left_join(base, by = "stop_id") |>
  mutate(recovery     = if_else(enough_days == 1, riders / riders_2019, NA_real_),
         log_recovery = log(recovery),
         year         = as.integer(year)) |>
  left_join(select(st, stop_id, station_name, line_group, lines, in_recovery_set,
                   flag_glx, flag_relocated, has_lamp), by = "stop_id") |>
  mutate(mode = "subway", .before = 1) |>
  arrange(line_group, station_name, year)
dbWriteTable(con, "station_year", as.data.frame(sy), overwrite = TRUE)

# ---- 2. Station x fall x weekday -----------------------------------------------------------
dw <- gd |>
  filter(low_day == 0) |>
  group_by(stop_id, year, dow) |>
  summarise(n_days = n(), riders = mean(entries), .groups = "drop")
dw <- dw |>
  left_join(dw |> filter(year == 2019) |> select(stop_id, dow, riders_2019 = riders),
            by = c("stop_id", "dow")) |>
  mutate(recovery = riders / riders_2019, year = as.integer(year))
dbWriteTable(con, "station_year_dow", as.data.frame(dw), overwrite = TRUE)

for (s in c("CREATE UNIQUE INDEX IF NOT EXISTS ix_sy  ON station_year(stop_id, year)",
            "CREATE INDEX IF NOT EXISTS ix_syd ON station_year_dow(stop_id, year)"))
  dbExecute(con, s)

# ---- 3. Checks -----------------------------------------------------------------------------
rs <- sy |> filter(in_recovery_set == 1)
msg("Recovery set: stations with a recovery value, aggregate (ridership-weighted) and median, per fall")
print(rs |> filter(!is.na(recovery)) |> group_by(year) |>
        summarise(stations  = n(),
                  aggregate = sum(riders) / sum(riders_2019),
                  median    = median(recovery),
                  min = min(recovery), max = max(recovery)), n = Inf)
msg("Recovery-set station-years without enough usable days (explain each in LOG.md)")
print(rs |> filter(enough_days == 0) |> select(station_name, year, n_days, n_low_days), n = Inf)
msg("Recovery-set stations with no row at all in some fall (station closed / no gated data)")
print(expand_grid(distinct(rs, stop_id, station_name), year = 2019:2025) |>
        anti_join(rs, by = c("stop_id", "year")), n = Inf)
msg("Fall 2025 recovery by line group")
print(rs |> filter(year == 2025, !is.na(recovery)) |> group_by(line_group) |>
        summarise(stations = n(), median = median(recovery),
                  aggregate = sum(riders) / sum(riders_2019)) |> arrange(median))
msg("Fall 2025 outliers: recovery below 0.4 or above 1.0 (explain each in LOG.md)")
print(rs |> filter(year == 2025, recovery < 0.4 | recovery > 1.0) |>
        select(station_name, line_group, riders_2019, riders, recovery))
msg("Recovery set, recovery by weekday (ridership-weighted), Fall 2025")
print(dw |> semi_join(filter(st, in_recovery_set == 1), by = "stop_id") |>
        filter(year == 2025, !is.na(riders_2019)) |>
        group_by(dow) |> summarise(recovery = sum(riders) / sum(riders_2019)))
dbDisconnect(con)
