# 04b_eda_reliability.R — reliability charts: long gaps and service by line and fall,
# long gaps by hour, and station-level relationships (preview of RQ1).
# Run from the project root: Rscript R/04b_eda_reliability.R
source("R/utils.R"); source("R/utils_plot.R")
con <- db_connect()
sy <- dbReadTable(con, "station_year") |> mutate(line = short_line(line_group))
ly <- dbReadTable(con, "line_year") |> mutate(line = short_line(line_group))
rs <- sy |> filter(in_recovery_set == 1)

# ---- Fig 7: long-gap rate and scheduled service by line, per fall ----------------------
l7 <- ly |> filter(!line %in% c("Silver", "Mattapan")) |>
  select(line, year, long_gap_rate, service_ratio) |>
  pivot_longer(c(long_gap_rate, service_ratio), names_to = "measure") |>
  mutate(measure = recode(measure,
           long_gap_rate = "Long-gap rate (share of arrivals)",
           service_ratio = "Scheduled trains vs Fall 2019"))
p7 <- ggplot(l7, aes(year, value, colour = line)) +
  geom_line(linewidth = 0.8) + geom_point(size = 1.5) +
  facet_wrap(~measure, scales = "free_y") +
  scale_colour_manual(values = LINE_COLS) +
  scale_y_continuous(labels = percent) +
  scale_x_continuous(breaks = 2019:2025) +
  labs(title = "Long gaps fell with the service cuts, then rose again",
       subtitle = "Fall weekdays; long gaps from complete station-days only",
       x = "Fall", y = NULL, colour = NULL)
save_fig(p7, "f07_longgap_and_service", h = 3.8)

# ---- Fig 8: long-gap rate by hour and line, Fall 2025 weekdays -------------------------
hr <- dbGetQuery(con, "
  SELECT a.trunk_route_id AS line, a.hour, COUNT(*) AS n, AVG(a.long_gap) AS rate
  FROM arrivals_2025 a JOIN calendar c ON c.service_date = a.service_date
  WHERE c.is_weekday = 1 AND c.is_fall = 1
  GROUP BY a.trunk_route_id, a.hour") |>
  filter(n >= 200) |>
  mutate(hour_order = (hour - 4) %% 24,                       # service day starts ~4-5am
         line = factor(line, levels = c("Red", "Orange", "Blue", "Green", "Mattapan")))
p8 <- ggplot(hr, aes(hour_order, line, fill = rate)) +
  geom_tile(colour = "white") +
  scale_x_continuous(breaks = seq(0, 20, 2), labels = \(h) sprintf("%02d", (h + 4) %% 24)) +
  scale_fill_gradient(low = "#FFF5EB", high = "#D94801", labels = percent) +
  labs(title = "Green Line has long gaps all day; Red is worst in the evening",
       subtitle = "Share of arrivals more than 1.5x the scheduled gap, Fall 2025 weekdays",
       x = "Hour of day", y = NULL, fill = "Long-gap rate") +
  guides(fill = guide_colourbar(barwidth = unit(6, "cm")))
save_fig(p8, "f08_longgap_by_hour", h = 3)

# ---- Fig 9: recovery vs long-gap rate, Fall 2025 -----------------------------------------
r25 <- rs |> filter(year == 2025, !is.na(recovery), !is.na(long_gap_rate))
p9 <- ggplot(r25, aes(long_gap_rate, recovery)) +
  geom_smooth(method = "lm", formula = y ~ x, colour = "grey30", fill = "grey85") +
  geom_point(aes(colour = line), size = 2) +
  scale_colour_manual(values = LINE_COLS) +
  scale_x_continuous(labels = percent) + scale_y_continuous(labels = percent) +
  labs(title = "Fall 2025: no clear link between long gaps and recovery",
       subtitle = "One dot per station (r = -0.12, p = 0.35); tested properly in Phase 5",
       x = "Long-gap rate", y = "Recovery vs Fall 2019", colour = NULL)
save_fig(p9, "f09_recovery_vs_longgap")

# ---- Fig 10: long-gap rate vs scheduled headway, all station-years ----------------------
r10 <- rs |> filter(!is.na(long_gap_rate), !is.na(sched_hw_peak_min))
p10 <- ggplot(r10, aes(sched_hw_peak_min, long_gap_rate)) +
  geom_smooth(method = "lm", formula = y ~ x, colour = "grey30", fill = "grey85") +
  geom_point(aes(colour = line), size = 1.4, alpha = 0.7) +
  scale_colour_manual(values = LINE_COLS) +
  scale_x_log10(breaks = c(3, 5, 7, 10, 15, 20)) +
  scale_y_continuous(labels = percent) +
  labs(title = "Long gaps are rarer where trains are scheduled less often",
       subtitle = "Each dot is a station in one fall, 2019-2025; this is why Phase 5 controls for headway",
       x = "Scheduled peak headway (minutes, 7:00-8:59, log scale)", y = "Long-gap rate", colour = NULL)
save_fig(p10, "f10_longgap_vs_headway")

# ---- Numbers for the log ------------------------------------------------------------------
msg("Correlations across station-years (recovery set, 2020-2025)")
print(rs |> filter(year > 2019) |>
        select(log_recovery, long_gap_rate, sched_hw_peak_min, service_ratio, midweek_premium) |>
        cor(use = "pairwise.complete.obs") |> round(2))
msg("Fall 2025: recovery vs long-gap rate")
print(cor.test(r25$long_gap_rate, r25$recovery)[c("estimate", "p.value")])
msg("Worst hours per line, Fall 2025")
print(hr |> group_by(line) |> slice_max(rate, n = 2) |> select(line, hour, rate, n))
dbDisconnect(con)
