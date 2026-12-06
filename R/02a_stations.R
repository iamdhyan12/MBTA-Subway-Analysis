# 02a_stations.R — one row per gated subway station: name, lines, line group, flags, location.
# Run from the project root: Rscript R/02a_stations.R
source("R/utils.R")
con <- db_connect()
q <- \(s) dbGetQuery(con, s)

# ---- 1. Key check: does every source use the same station IDs? ----------------------
gs <- q("SELECT g.stop_id, g.station_name, g.route_or_line, c.year,
                COUNT(DISTINCT g.service_date) AS n_weekdays
         FROM gated_entries g JOIN calendar c ON c.service_date = g.service_date
         WHERE c.is_weekday = 1
         GROUP BY g.stop_id, g.station_name, g.route_or_line, c.year")
lamp_ids <- q("SELECT DISTINCT parent_station FROM station_day_rel")$parent_station
gtfs_ids <- q("SELECT DISTINCT parent_station FROM gtfs_sched_headways")$parent_station
gated_ids <- unique(gs$stop_id)

msg("Gated stations with no LAMP headways:")
print(distinct(gs, stop_id, station_name) |> filter(!stop_id %in% lamp_ids))
msg("LAMP stations with no GTFS schedule (expect none):")
print(setdiff(lamp_ids, gtfs_ids))
msg("LAMP stations that are not gated (Green Line surface stops): ", length(setdiff(lamp_ids, gated_ids)))

# ---- 2. Which stations are missing in which fall? --------------------------------------
all_st <- distinct(gs, stop_id) |> left_join(
  gs |> group_by(stop_id) |> slice_max(year, n = 1, with_ties = FALSE) |> select(stop_id, station_name), by = "stop_id")
missing <- expand_grid(all_st, year = 2019:2025) |>
  anti_join(distinct(gs, stop_id, year), by = c("stop_id", "year"))
msg("Stations absent from a fall:")
print(missing |> group_by(stop_id, station_name) |>
        summarise(missing_falls = paste(year, collapse = ","), .groups = "drop"), n = Inf)

# ---- 3. Build the stations table ------------------------------------------------------
loc <- q("SELECT stop_id, CAST(stop_lat AS REAL) AS lat, CAST(stop_lon AS REAL) AS lon
          FROM gtfs_stops WHERE feed_year = 2025 AND location_type = '1'")
stations <- gs |>
  group_by(stop_id) |>
  summarise(station_name = station_name[which.max(year)],
            lines        = paste(sort(unique(route_or_line)), collapse = "/"),
            n_lines      = n_distinct(route_or_line),
            first_fall   = min(year),
            last_fall    = max(year),
            n_falls      = n_distinct(year),
            wkdays_2019  = max(c(0, n_weekdays[year == 2019])),
            .groups = "drop") |>
  mutate(line_group     = if_else(n_lines > 1, "Multi-line", lines),
         has_baseline   = as.integer(wkdays_2019 >= 55),          # >= 55 of 61 Fall 2019 weekdays
         flag_glx       = as.integer(str_detect(station_name,
                            regex("Union Sq|East Somerville|Gilman|Magoun|Ball Sq|Medford", ignore_case = TRUE))),
         flag_relocated = as.integer(str_detect(station_name, regex("Lechmere", ignore_case = TRUE))),
         has_lamp       = as.integer(stop_id %in% lamp_ids),
         in_recovery_set = as.integer(has_baseline == 1 & flag_glx == 0 & flag_relocated == 0 & last_fall == 2025)) |>
  left_join(loc, by = "stop_id") |>
  arrange(line_group, station_name)
dbWriteTable(con, "stations", stations, overwrite = TRUE)
dbExecute(con, "CREATE UNIQUE INDEX IF NOT EXISTS ix_stations ON stations(stop_id)")

# ---- 4. Checks ------------------------------------------------------------------------
msg("Stations by line group:")
print(count(stations, line_group))
msg("Flags:")
print(summarise(stations, n = n(), with_baseline = sum(has_baseline), glx = sum(flag_glx),
                relocated = sum(flag_relocated), with_lamp = sum(has_lamp), recovery_set = sum(in_recovery_set),
                missing_location = sum(is.na(lat))))
msg("Multi-line stations:")
print(filter(stations, line_group == "Multi-line") |> select(station_name, lines))
dbDisconnect(con)
