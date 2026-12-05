# 01_gtfs.R — one MBTA GTFS feed per year 2019-2025 (the one in effect on Oct 15).
#   gtfs_stops, gtfs_routes   : full lookups (bus included, for Stage 2)
#   gtfs_sched_headways       : subway line x direction x parent station x hour x day type,
#                               on the first Wed / Sat / Sun on or after Oct 15
# stop_times is read in chunks and never stored.
# Run from the project root: Rscript R/01_gtfs.R
source("R/utils.R")
con <- db_connect()

idx <- read_csv(download("https://cdn.mbta.com/archive/archived_feeds.txt",
                         file.path(RAW, "gtfs", "archived_feeds.txt")), col_types = cols(.default = "c"))
to_sec <- \(x) { p <- str_split_fixed(x, ":", 3); as.integer(p[, 1]) * 3600L + as.integer(p[, 2]) * 60L + as.integer(p[, 3]) }

for (y in 2019:2025) {
  if (is_loaded(con, "gtfs", y)) next
  ref <- make_date(y, 10, 15)
  feed <- idx |> filter(ymd(feed_start_date) <= ref, ymd(feed_end_date) >= ref) |> slice(1)
  stopifnot(nrow(feed) == 1)
  zip <- download(feed$archive_url, file.path(RAW, "gtfs", basename(feed$archive_url)))
  rd <- \(name) read_csv(unz(zip, name), col_types = cols(.default = "c"))
  # first Wednesday, Saturday, Sunday on or after Oct 15 (inside the feed; never a holiday)
  nxt <- \(wd) ref + (wd - wday(ref)) %% 7
  days <- c(weekday = nxt(4), saturday = nxt(7), sunday = nxt(1))

  stops <- rd("stops.txt") |> select(any_of(c("stop_id", "stop_name", "stop_lat", "stop_lon",
                                              "location_type", "parent_station", "municipality")))
  routes <- rd("routes.txt") |> select(any_of(c("route_id", "route_short_name", "route_long_name",
                                                "route_type", "line_id")))
  trips <- rd("trips.txt"); calendar <- rd("calendar.txt"); cal_dates <- rd("calendar_dates.txt")
  subway <- routes |> filter(route_type %in% c("0", "1"))

  # trips running on each representative day (calendar + calendar_dates exceptions)
  day_trips <- imap_dfr(days, \(d, dt) {
    wd <- tolower(as.character(wday(d, label = TRUE, abbr = FALSE, locale = "C")))
    sv <- calendar |> filter(ymd(start_date) <= d, ymd(end_date) >= d, .data[[wd]] == "1") |> pull(service_id)
    ex <- cal_dates |> filter(ymd(date) == d)
    sv <- setdiff(union(sv, ex$service_id[ex$exception_type == "1"]), ex$service_id[ex$exception_type == "2"])
    trips |> filter(service_id %in% sv, route_id %in% subway$route_id) |>
      transmute(trip_id, route_id, direction_id, day_type = dt)
  })

  st <- read_csv_chunked(unz(zip, "stop_times.txt"), chunk_size = 500000, col_types = cols(.default = "c"),
    callback = DataFrameCallback$new(\(x, pos) x |> filter(trip_id %in% day_trips$trip_id) |>
                                       transmute(trip_id, stop_id, dep_sec = to_sec(departure_time))))

  hw <- st |>
    inner_join(day_trips, by = "trip_id", relationship = "many-to-many") |>
    left_join(stops |> select(stop_id, parent_station), by = "stop_id") |>
    left_join(subway |> select(route_id, line_id), by = "route_id") |>
    mutate(trunk_route_id = str_remove(line_id, "^line-")) |>
    group_by(day_type, trunk_route_id, direction_id, parent_station) |>
    arrange(dep_sec, .by_group = TRUE) |>
    mutate(headway_min = (dep_sec - lag(dep_sec)) / 60, hour = dep_sec %/% 3600L) |>
    group_by(day_type, trunk_route_id, direction_id, parent_station, hour) |>
    summarise(n_departures = n(), mean_headway_min = mean(headway_min, na.rm = TRUE), .groups = "drop") |>
    mutate(mean_headway_min = if_else(is.nan(mean_headway_min), NA_real_, mean_headway_min),
           feed_year = y, rep_date = format(days[day_type]), .before = 1)

  dbBegin(con)
  for (t in c("gtfs_stops", "gtfs_routes", "gtfs_sched_headways"))
    try(dbExecute(con, sprintf("DELETE FROM %s WHERE feed_year = ?", t), params = list(y)), silent = TRUE)
  dbWriteTable(con, "gtfs_stops", mutate(stops, feed_year = y, .before = 1), append = TRUE)
  dbWriteTable(con, "gtfs_routes", mutate(routes, feed_year = y, .before = 1), append = TRUE)
  dbWriteTable(con, "gtfs_sched_headways", as.data.frame(hw), append = TRUE)
  dbCommit(con)
  mark_loaded(con, "gtfs", y, nrow(hw))
  msg(sprintf("GTFS %d: feed %s, %d subway trips on rep. days, %d headway rows",
              y, basename(zip), n_distinct(day_trips$trip_id), nrow(hw)))
}

# ---- Checks ---------------------------------------------------------------------------
q <- \(s) print(dbGetQuery(con, s))
msg("Subway parent stations and weekday departures per feed year")
q("SELECT feed_year, COUNT(DISTINCT parent_station) stations, SUM(n_departures) departures
   FROM gtfs_sched_headways WHERE day_type = 'weekday' GROUP BY feed_year")
msg("Red Line at Park Street, 8am weekday, scheduled headway (min)")
q("SELECT feed_year, direction_id, n_departures, ROUND(mean_headway_min, 1) headway
   FROM gtfs_sched_headways WHERE trunk_route_id = 'Red' AND parent_station = 'place-pktrm'
     AND hour = 8 AND day_type = 'weekday' ORDER BY feed_year, direction_id")
dbDisconnect(con)
