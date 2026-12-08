# 08a_gap_data.R — ML4 data: subway arrivals Jun-Nov 2025, features, fit / validation / test split.
# Saves data/02_db/ml4_sets.rds (git-ignored).
# Run from the project root: Rscript R/08a_gap_data.R
source("R/utils.R")
con <- db_connect()
set.seed(5110)

a <- dbGetQuery(con, "
  SELECT a.service_date, a.route_id, a.trunk_route_id, a.direction_id, a.parent_station,
         a.hour, a.peak, a.scheduled_headway_s, a.long_gap, c.dow, c.day_type, sd.completeness
  FROM arrivals_2025 a
  JOIN calendar c ON c.service_date = a.service_date
  LEFT JOIN station_day sd ON sd.parent_station = a.parent_station AND sd.service_date = a.service_date")
msg("Arrivals loaded: ", format(nrow(a), big.mark = ","))

types <- dbReadTable(con, "station_clusters") |>
  transmute(parent_station = stop_id, type = coalesce(type_2019, type_2025))

a <- a |>
  mutate(drop_incomplete = !is.na(completeness) & completeness < 0.8,
         month = as.integer(substr(service_date, 6, 7)),
         period = case_when(service_date <= "2025-10-10" ~ "fit",
                            service_date <= "2025-10-31" ~ "valid",
                            TRUE ~ "test"))
msg("Removed as incomplete, by month (share of arrivals)")
print(a |> group_by(month) |> summarise(n = n(), removed = round(mean(drop_incomplete), 3)))

a <- a |>
  filter(!drop_incomplete) |>
  left_join(types, by = "parent_station") |>
  mutate(type = coalesce(type, "Not gated"),
         log_hw = log(scheduled_headway_s / 60),
         direction_id = factor(direction_id),
         across(c(route_id, trunk_route_id, parent_station, type, dow, day_type), factor)) |>
  select(-completeness, -drop_incomplete, -scheduled_headway_s)

fit   <- a |> filter(period == "fit")   |> slice_sample(n = 300000)
valid <- a |> filter(period == "valid") |> slice_sample(n = 200000)
test  <- a |> filter(period == "test")

# keep only stations / branches seen in the fit sample (models can't score unseen levels)
seen <- \(d) d |> filter(parent_station %in% fit$parent_station, route_id %in% fit$route_id)
valid <- seen(valid); test <- seen(test)

saveRDS(list(fit = fit, valid = valid, test = test), file.path(DATA_DIR, "02_db", "ml4_sets.rds"))

# ---- Checks ---------------------------------------------------------------------------------
msg("Rows and long-gap base rate per set")
print(bind_rows(fit = fit, valid = valid, test = test, .id = "set") |>
        group_by(set) |> summarise(rows = n(), stations = n_distinct(parent_station),
                                   days = n_distinct(service_date), base_rate = round(mean(long_gap), 3)))
msg("Base rate by line (test)")
print(test |> group_by(trunk_route_id) |> summarise(rows = n(), base_rate = round(mean(long_gap), 3)))
dbDisconnect(con)
