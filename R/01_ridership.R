# 01_ridership.R — calendar, gated station entries (fall 2019-2025), monthly ridership.
# Run from the project root: Rscript R/01_ridership.R
source("R/utils.R")
con <- db_connect()
cal <- make_calendar()
dbWriteTable(con, "calendar", cal, overwrite = TRUE)

# ---- Gated station entries: one CSV per year inside the zip --------------------------
gse_zip <- download("https://www.arcgis.com/sharing/rest/content/items/7859894afb5641ce91a2bb03599fdf5b/data",
                    file.path(RAW, "gated_entries", "GSE_by_year.zip"))
for (y in 2019:2025) {
  if (is_loaded(con, "gse", y)) next
  member <- grep(sprintf("GSE_%d\\.csv$", y), unzip(gse_zip, list = TRUE)$Name, value = TRUE)
  f <- unzip(gse_zip, files = member, exdir = tempdir(), junkpaths = TRUE)
  x <- read_csv(f, col_types = cols(.default = "c")) |>   # column order differs by year
    transmute(service_date = substr(service_date, 1, 10) |> str_replace_all("/", "-"),
              time_period = str_remove_all(time_period, "[()]"),
              stop_id, station_name, route_or_line,
              gated_entries = as.numeric(gated_entries)) |>
    filter(month(as.Date(service_date)) %in% 9:11)
  dbExecute(con, "DELETE FROM gated_entries WHERE substr(service_date, 1, 4) = ?",
            params = list(as.character(y))) |> try(silent = TRUE)
  dbWriteTable(con, "gated_entries", x, append = TRUE)
  mark_loaded(con, "gse", y, nrow(x))
  unlink(f)
  msg(sprintf("GSE %d: %s rows, %d stations", y, format(nrow(x), big.mark = ","), n_distinct(x$stop_id)))
}

# ---- Monthly ridership by mode/line (Jul 2018 on + Jan-Jun 2018 archive) --------------
hub <- "https://mbta-massdot.opendata.arcgis.com/api/download/v1/items/%s/csv?layers=0&redirect=true"
f_new <- download(sprintf(hub, "2048258a18354256a650d41f8fe4532c"), file.path(RAW, "monthly_ridership", "mode_line_monthly.csv"))
f_old <- download(sprintf(hub, "a2d15ddd86b34867a31cd4b8e0a83932"), file.path(RAW, "monthly_ridership", "mode_monthly_archive.csv"))
keep <- c("Red Line", "Orange Line", "Blue Line", "Green Line", "Mattapan Line", "All Bus")
ml <- read_csv(f_new, col_types = cols(.default = "c")) |>
  transmute(month = substr(month_of_service, 1, 7) |> str_replace("/", "-"), route_or_line, daytype,
            daycount = as.integer(daycount), ridership_average = as.numeric(ridership_average))
ma <- read_csv(f_old, col_types = cols(.default = "c")) |>
  transmute(month = substr(service_date, 1, 7) |> str_replace("/", "-"), route_or_line, daytype = "Weekday",
            daycount = as.integer(countofdates_weekday),
            ridership_average = as.numeric(average_monthly_weekday_ridersh)) |>
  filter(!month %in% ml$month)
monthly <- bind_rows(ma, ml) |>
  filter(month >= "2018-01", route_or_line %in% keep) |>   # Heavy/Light Rail are sums: dropped
  mutate(flag_source_anomaly = as.integer(route_or_line == "All Bus" & month == "2024-07")) |>
  arrange(month, route_or_line, daytype)
dbWriteTable(con, "ridership_monthly", monthly, overwrite = TRUE)
mark_loaded(con, "monthly", "all", nrow(monthly))

# ---- Fill missing stop IDs -------------------------------------------------------------
# GSE 2022-2024 leaves stop_id blank for the GLX stations and the Mattapan Line;
# take the ID used for the same station name in other years.
dbExecute(con, "CREATE TEMP TABLE id_map AS SELECT station_name, MAX(stop_id) AS stop_id
                 FROM gated_entries WHERE stop_id != '' GROUP BY station_name")
dbExecute(con, "UPDATE gated_entries SET stop_id = (SELECT m.stop_id FROM id_map m
                   WHERE m.station_name = gated_entries.station_name)
                 WHERE stop_id IS NULL OR stop_id = ''")
msg("Rows still without stop_id: ",
    dbGetQuery(con, "SELECT COUNT(*) n FROM gated_entries WHERE stop_id IS NULL OR stop_id = ''")$n)

# ---- Checks ---------------------------------------------------------------------------
dbExecute(con, "CREATE INDEX IF NOT EXISTS ix_gse ON gated_entries(stop_id, service_date)")
q <- \(s) print(dbGetQuery(con, s))
msg("Fall weekdays: calendar vs gated entries, stations, avg weekday entries")
q("SELECT c.year, COUNT(DISTINCT c.service_date) cal_weekdays,
          COUNT(DISTINCT g.service_date) gse_weekdays, COUNT(DISTINCT g.stop_id) stations,
          ROUND(SUM(g.gated_entries) / COUNT(DISTINCT g.service_date)) avg_weekday_entries
   FROM calendar c LEFT JOIN gated_entries g ON g.service_date = c.service_date
   WHERE c.is_fall = 1 AND c.is_weekday = 1 AND c.year BETWEEN 2019 AND 2025 GROUP BY c.year")
msg("Monthly file: avg weekday riders, Sep-Nov")
q("SELECT substr(month, 1, 4) yr, route_or_line, ROUND(AVG(ridership_average)) avg_weekday
   FROM ridership_monthly WHERE daytype = 'Weekday' AND substr(month, 6, 2) IN ('09','10','11')
     AND month BETWEEN '2019' AND '2026' GROUP BY yr, route_or_line ORDER BY route_or_line, yr")
dbDisconnect(con)
