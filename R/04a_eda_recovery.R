# 04a_eda_recovery.R — recovery charts: monthly trend, recovery by fall, by line,
# by weekday, station ranking and daily rhythms.
# Run from the project root: Rscript R/04a_eda_recovery.R
source("R/utils.R"); source("R/utils_plot.R")
con <- db_connect()
sy  <- dbReadTable(con, "station_year") |> mutate(line = short_line(line_group))
sys <- dbReadTable(con, "system_year")
ly  <- dbReadTable(con, "line_year")
dw  <- dbReadTable(con, "station_year_dow")
st  <- dbReadTable(con, "stations")
rs  <- sy |> filter(in_recovery_set == 1, !is.na(recovery))

# ---- Fig 1: monthly weekday ridership vs the same month of 2019 ------------------------
mon <- dbGetQuery(con, "SELECT month, route_or_line, ridership_average, flag_source_anomaly
                        FROM ridership_monthly WHERE daytype = 'Weekday'") |>
  filter(flag_source_anomaly == 0) |>
  mutate(m = substr(month, 6, 7), date = as.Date(paste0(month, "-01")),
         line = str_remove(route_or_line, " Line$") |> recode("All Bus" = "All bus"))
base <- mon |> filter(substr(month, 1, 4) == "2019") |> select(line, m, base = ridership_average)
idx <- mon |> inner_join(base, by = c("line", "m")) |>
  mutate(index = ridership_average / base) |>
  filter(line != "Mattapan", date >= as.Date("2019-01-01"))
p1 <- ggplot(idx, aes(date, index, colour = line, linetype = line == "All bus")) +
  geom_hline(yintercept = 1, linetype = "dashed", colour = "grey50") +
  geom_line(linewidth = 0.7) +
  scale_colour_manual(values = LINE_COLS) +
  scale_linetype_manual(values = c(`FALSE` = "solid", `TRUE` = "dashed"), guide = "none") +
  scale_y_continuous(labels = percent, breaks = seq(0, 1.2, 0.2)) +
  labs(title = "Subway ridership collapsed in April 2020 and is still below 2019",
       subtitle = "Weekday riders vs the same month in 2019 (2019 = 100% by definition)",
       caption = "Orange dip Sep 2022 = shutdown. Green dips 2023-24 look like a source issue.",
       x = NULL, y = "Share of 2019 riders", colour = NULL)
save_fig(p1, "f01_monthly_index")

# ---- Fig 2: station recovery by fall, with the system (ridership-weighted) line --------
p2 <- ggplot(rs, aes(factor(year), recovery)) +
  geom_hline(yintercept = 1, linetype = "dashed", colour = "grey50") +
  geom_boxplot(outlier.shape = NA, fill = "grey92", width = 0.6) +
  geom_jitter(width = 0.15, alpha = 0.35, size = 0.8) +
  geom_line(data = sys, aes(factor(year), recovery_aggregate, group = 1),
            colour = "#DA291C", linewidth = 0.9) +
  geom_point(data = sys, aes(factor(year), recovery_aggregate), colour = "#DA291C", size = 2) +
  scale_y_continuous(labels = percent) +
  labs(title = "By Fall 2025 the subway had about two-thirds of its 2019 weekday riders",
       subtitle = "Each dot is a station (63); red line = all stations combined (ridership-weighted)",
       x = "Fall", y = "Weekday riders vs Fall 2019")
save_fig(p2, "f02_recovery_by_fall")

# ---- Fig 3: recovery by line group and fall (heatmap) ----------------------------------
lv <- ly |> filter(year == 2025) |> arrange(recovery_aggregate) |> pull(line_group)
p3 <- ly |> filter(year > 2019) |>
  mutate(line_group = factor(line_group, levels = lv)) |>
  ggplot(aes(factor(year), line_group, fill = recovery_aggregate)) +
  geom_tile(colour = "white") +
  geom_text(aes(label = percent(recovery_aggregate, 1)), size = 3.2) +
  scale_fill_distiller(palette = "YlGnBu", direction = 1, labels = percent, limits = c(0.2, 1)) +
  labs(title = "The Red Line and downtown stations recovered least",
       subtitle = "Weekday riders vs Fall 2019. Multi-line = shared downtown stations; Silver = bus",
       x = "Fall", y = NULL, fill = "Recovery") +
  guides(fill = guide_colourbar(barwidth = unit(6, "cm")))
save_fig(p3, "f03_recovery_by_line", h = 3.5)

# ---- Fig 4: recovery by weekday, Falls 2021-2025 ---------------------------------------
dwk <- dw |> semi_join(filter(st, in_recovery_set == 1), by = "stop_id") |>
  filter(year >= 2021, !is.na(riders_2019)) |>
  group_by(year, dow) |>
  summarise(recovery = sum(riders) / sum(riders_2019), .groups = "drop") |>
  mutate(dow = factor(dow, levels = c("Mon", "Tue", "Wed", "Thu", "Fri")))
p4 <- ggplot(dwk, aes(dow, recovery, colour = factor(year), group = year)) +
  geom_line(linewidth = 0.8) + geom_point(size = 1.8) +
  scale_colour_manual(values = brewer_pal(palette = "Blues")(7)[3:7]) +
  scale_y_continuous(labels = percent) +
  labs(title = "Mid-week days now recover most: the hybrid-work pattern",
       subtitle = "Weekday riders vs the same weekday in Fall 2019, all 63 stations combined",
       x = NULL, y = "Recovery", colour = "Fall")
save_fig(p4, "f04_recovery_by_weekday")

# ---- Fig 5: station ranking, Fall 2025 ---------------------------------------------------
r25 <- rs |> filter(year == 2025) |> mutate(station_name = fct_reorder(station_name, recovery))
p5 <- ggplot(r25, aes(recovery, station_name, fill = line)) +
  geom_col(width = 0.75) +
  geom_vline(xintercept = 1, linetype = "dashed", colour = "grey40") +
  geom_vline(xintercept = sys$recovery_aggregate[sys$year == 2025], colour = "black") +
  scale_fill_manual(values = LINE_COLS) +
  scale_x_continuous(labels = percent) +
  labs(title = "Recovery ranges from under half to above 2019 levels",
       subtitle = "Fall 2025 weekday riders vs Fall 2019; black line = all stations combined",
       x = "Recovery", y = NULL, fill = NULL) +
  theme(axis.text.y = element_text(size = 6.5))
save_fig(p5, "f05_station_ranking", h = 8.5)

# ---- Fig 6: daily rhythm of three station types, 2019 vs 2025 ---------------------------
ex <- c("place-pktrm" = "Park Street (downtown)", "place-davis" = "Davis (residential)",
        "place-wondl" = "Wonderland (end of line)")
prof <- dbGetQuery(con, "SELECT stop_id, year, slot, share FROM gated_profile
                         WHERE year IN (2019, 2025)") |>
  filter(stop_id %in% names(ex)) |>
  mutate(station = ex[stop_id])
p6 <- ggplot(prof, aes(slot, share, colour = factor(year))) +
  geom_line(linewidth = 0.7) +
  facet_wrap(~station, ncol = 1) +
  scale_x_continuous(breaks = seq(0, 47, 6), labels = \(s) sprintf("%02d:00", (s / 2 + 3) %% 24)) +
  scale_y_continuous(labels = percent) +
  scale_colour_manual(values = c("2019" = "grey55", "2025" = "#DA291C")) +
  labs(title = "Stations have very different daily rhythms",
       subtitle = "Share of weekday entries in each 30-minute slot; peaks are flatter in 2025",
       x = "Time of day", y = "Share of daily entries", colour = "Fall")
save_fig(p6, "f06_daily_rhythms", h = 6)

# ---- Numbers for the log ------------------------------------------------------------------
msg("Fall 2025 recovery across stations")
print(summary(r25$recovery))
msg("Peak monthly index after 2020, by line")
print(idx |> filter(date >= as.Date("2021-01-01")) |> group_by(line) |>
        slice_max(index, n = 1, with_ties = FALSE) |> select(line, month, index))
msg("Weekday recovery by fall")
print(dwk |> pivot_wider(names_from = dow, values_from = recovery) |> mutate(across(-year, \(x) round(x, 3))))
dbDisconnect(con)
