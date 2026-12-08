# 09a_scorecard.R — one row per recovery-set station: recovery, trend, riders lost, reliability,
# service, hybrid work, station type (ML1), November surprise (ML2), predicted gap risk (ML4).
# Builds the reliability and service watch lists.
# Run from the project root: Rscript R/09a_scorecard.R
source("R/utils.R")
library(broom)
con <- db_connect()
OUT <- file.path(DATA_DIR, "03_derived")

ss <- dbReadTable(con, "station_summary") |> as_tibble()
cl <- dbReadTable(con, "station_clusters") |> select(stop_id, type_2019, type_2025, changed_type)

risk <- read_csv(file.path(OUT, "ml4_risk.csv"), show_col_types = FALSE) |>
  group_by(stop_id = parent_station) |>
  summarise(gap_risk = weighted.mean(predicted_risk, n),
            gap_actual_nov = weighted.mean(actual_rate, n), .groups = "drop")
surprise <- read_csv(file.path(OUT, "ml2_predictions.csv"), show_col_types = FALSE) |>
  group_by(stop_id) |>
  summarise(nov_surprise = 100 * (sum(entries) / sum(pred_baseline) - 1), .groups = "drop")

sc <- ss |>
  filter(in_recovery_set == 1) |>
  select(stop_id, station_name, line_group, lat, lon, riders_2019, riders_2025, recovery_2025,
         trend_2021_2025, long_gap_rate_2025, service_ratio_2025, sched_hw_peak_min_2025, midweek_change) |>
  left_join(cl, by = "stop_id") |>
  left_join(risk, by = "stop_id") |>
  left_join(surprise, by = "stop_id") |>
  mutate(type = coalesce(type_2019, type_2025),
         riders_lost = riders_2019 - riders_2025)

med_rec  <- median(sc$recovery_2025, na.rm = TRUE)
med_risk <- median(sc$gap_risk, na.rm = TRUE)
sc <- sc |>
  mutate(low_recovery = recovery_2025 < med_rec,
         high_risk    = gap_risk > med_risk,
         service_gap  = service_ratio_2025 < 0.95,
         stalled      = trend_2021_2025 <= 0,
         quadrant = case_when(is.na(gap_risk)               ~ "No reliability data",
                              low_recovery & high_risk      ~ "Low recovery, high gap risk",
                              low_recovery                  ~ "Low recovery, low gap risk",
                              high_risk                     ~ "High recovery, high gap risk",
                              TRUE                          ~ "High recovery, low gap risk"),
         reliability_watch = low_recovery & coalesce(high_risk, FALSE),
         service_watch     = low_recovery & coalesce(service_gap, FALSE))

watch_rel <- sc |> filter(reliability_watch) |> arrange(desc(riders_lost)) |> slice_head(n = 10) |>
  select(station_name, line_group, type, recovery_2025, riders_lost, gap_risk, service_ratio_2025, stalled)
watch_svc <- sc |> filter(service_watch) |> arrange(desc(riders_lost)) |> slice_head(n = 10) |>
  select(station_name, line_group, type, recovery_2025, riders_lost, service_ratio_2025, gap_risk, stalled)

# Does predicted risk differ by station type? Is risk related to recovery across stations?
kw_type <- kruskal.test(gap_risk ~ factor(type), data = sc)
cor_rr  <- cor.test(sc$recovery_2025, sc$gap_risk, method = "spearman", exact = FALSE)
tests <- bind_rows(tidy(kw_type) |> mutate(test = "Kruskal-Wallis: gap risk by station type"),
                   tidy(cor_rr)  |> mutate(test = "Spearman: recovery 2025 vs gap risk"))

sc_out <- sc |> mutate(across(where(is.logical), as.integer))
dbWriteTable(con, "scorecard_subway", as.data.frame(sc_out), overwrite = TRUE)
write_csv(sc_out, file.path(OUT, "scorecard_subway.csv"))
write_csv(watch_rel, file.path(OUT, "watch_reliability.csv"))
write_csv(watch_svc, file.path(OUT, "watch_service.csv"))
write_csv(tests, file.path(OUT, "scorecard_tests.csv"))

# ---- Checks ---------------------------------------------------------------------------------
msg("Stations: ", nrow(sc), " | median recovery ", round(med_rec, 3), " | median gap risk ", round(med_risk, 3))
msg("Missing values per column (gap_risk is NA for Courthouse and WTC)")
print(colSums(is.na(select(sc, recovery_2025, trend_2021_2025, gap_risk, service_ratio_2025, nov_surprise, type))))
msg("Stations per quadrant"); print(count(sc, quadrant))
msg("Reliability watch list"); print(watch_rel |> mutate(across(where(is.double), \(x) round(x, 3))), width = Inf)
msg("Service watch list"); print(watch_svc |> mutate(across(where(is.double), \(x) round(x, 3))), width = Inf)
msg("Stations on both lists"); print(intersect(watch_rel$station_name, watch_svc$station_name))
msg("Stalled stations"); print(sc |> filter(stalled) |> select(station_name, recovery_2025, trend_2021_2025))
msg("Tests"); print(tests |> select(test, statistic, p.value))
msg("Gap risk by type (median)")
print(sc |> group_by(type) |> summarise(stations = n(), gap_risk = median(gap_risk, na.rm = TRUE)))
msg("Largest November surprises (|actual vs baseline| > 20%) — explain in the log")
print(sc |> filter(abs(nov_surprise) > 20) |> select(station_name, nov_surprise))
dbDisconnect(con)
