# 07a_ridership_data.R — ML2 dataset: station x fall weekday, 2023-2025, calendar features,
# train / validation / test split, and the baseline.
# Run from the project root: Rscript R/07a_ridership_data.R
source("R/utils.R")
con <- db_connect()
OUT <- file.path(DATA_DIR, "03_derived")

cal <- dbGetQuery(con, "SELECT service_date, holiday FROM calendar WHERE year BETWEEN 2023 AND 2025") |>
  mutate(date = as.Date(service_date))
hol <- cal$date[!is.na(cal$holiday)]
hol_weeks <- unique(floor_date(hol, "week", week_start = 1))

types <- dbReadTable(con, "station_clusters") |>
  transmute(stop_id, type = coalesce(type_2019, type_2025))
st <- dbReadTable(con, "stations") |> select(stop_id, station_name, line_group)

d <- dbGetQuery(con, "SELECT stop_id, service_date, year, dow, entries
                      FROM gated_daily
                      WHERE is_weekday = 1 AND low_day = 0 AND year BETWEEN 2023 AND 2025
                        AND stop_id != 'place-matt'") |>
  mutate(date = as.Date(service_date),
         month = month(date),
         month_f = factor(month.abb[month], levels = c("Sep", "Oct", "Nov")),
         day_of_fall = as.integer(date - make_date(year, 9, 1)),
         holiday_week = as.integer(floor_date(date, "week", week_start = 1) %in% hol_weeks),
         day_before_holiday = as.integer((date + 1) %in% hol | (dow == "Fri" & (date + 3) %in% hol)),
         day_after_holiday  = as.integer((date - 1) %in% hol | (dow == "Tue" & (date - 1) %in% hol)),
         log_entries = log(entries),
         split = case_when(year < 2025 | month < 11 ~ "train", TRUE ~ "test"),
         valid = as.integer(year == 2025 & month == 10)) |>
  left_join(st, by = "stop_id") |>
  left_join(types, by = "stop_id") |>
  filter(entries > 0)

# keep stations that appear in both Sep-Oct 2025 and Nov 2025
keep <- intersect(d$stop_id[d$year == 2025 & d$month < 11], d$stop_id[d$split == "test"])
d <- filter(d, stop_id %in% keep)

# ---- Baseline: station x weekday mean of Sep-Oct 2025 ---------------------------------------
base <- d |> filter(year == 2025, month < 11) |>
  group_by(stop_id, dow) |> summarise(pred_baseline = mean(entries), .groups = "drop")
d <- left_join(d, base, by = c("stop_id", "dow"))

dbWriteTable(con, "ml2_data", as.data.frame(select(d, -date)), overwrite = TRUE)

# ---- Checks ---------------------------------------------------------------------------------
msg("Rows by split and year")
print(count(d, split, year))
msg("Stations: ", n_distinct(d$stop_id), " | test days: ", n_distinct(d$service_date[d$split == "test"]))
msg("Calendar flags in the test month (check the dates make sense)")
print(d |> filter(split == "test") |> distinct(service_date, dow, holiday_week, day_before_holiday, day_after_holiday) |>
        filter(holiday_week + day_before_holiday + day_after_holiday > 0) |> arrange(service_date))
msg("Stations without a type (should be none)")
print(d |> filter(is.na(type)) |> distinct(stop_id, station_name))
dbDisconnect(con)
