# 09b_scorecard_figs.R — scorecard figures: recovery vs gap risk, riders lost, map, scorecard PCA.
# Run from the project root: Rscript R/09b_scorecard_figs.R
source("R/utils.R"); source("R/utils_plot.R")
con <- db_connect()
sc <- dbReadTable(con, "scorecard_subway")
TYPE_COLS <- c("Residential (morning peak)" = "#1B9E77", "Mixed (all-day)" = "#D95F02",
               "Downtown (evening peak)" = "#7570B3")   # match TYPE_NAMES in 06b
watch <- sc |> filter(reliability_watch == 1 | service_watch == 1)

# ---- f29: recovery vs predicted gap risk ------------------------------------------------------
d29 <- filter(sc, !is.na(gap_risk))
p29 <- ggplot(d29, aes(gap_risk, recovery_2025)) +
  geom_vline(xintercept = median(d29$gap_risk), linetype = "dashed", colour = "grey60") +
  geom_hline(yintercept = median(sc$recovery_2025, na.rm = TRUE), linetype = "dashed", colour = "grey60") +
  geom_point(aes(colour = type, shape = service_watch == 1), size = 2.4, alpha = 0.85) +
  geom_text(data = filter(d29, reliability_watch == 1), aes(label = station_name),
            size = 2.6, vjust = -0.9, check_overlap = TRUE) +
  annotate("text", x = max(d29$gap_risk), y = min(d29$recovery_2025), hjust = 1, vjust = 0,
           label = "Low recovery,\nhigh gap risk", size = 3, colour = "grey40") +
  scale_colour_manual(values = TYPE_COLS) +
  scale_shape_manual(values = c(`FALSE` = 16, `TRUE` = 17), labels = c("No", "Yes")) +
  scale_x_continuous(labels = percent) + scale_y_continuous(labels = percent) +
  labs(title = "Central Red Line and downtown stations combine low recovery with high gap risk",
       subtitle = "Fall 2025 recovery vs predicted long-gap risk (ML4); dashed = medians; named = both low",
       x = "Predicted long-gap risk", y = "Recovery vs Fall 2019",
       colour = NULL, shape = "Fewer trains than 2019") +
  theme(legend.box = "vertical")
save_fig(p29, "f29_recovery_vs_risk", h = 4.8)

# ---- f30: where the missing riders are ---------------------------------------------------------
d30 <- sc |> slice_max(riders_lost, n = 15) |>
  mutate(station_name = fct_reorder(station_name, riders_lost),
         flag = case_when(reliability_watch == 1 & service_watch == 1 ~ "Both lists",
                          reliability_watch == 1 ~ "Reliability watch",
                          service_watch == 1 ~ "Service watch",
                          TRUE ~ "Neither"))
p30 <- ggplot(d30, aes(riders_lost, station_name, fill = flag)) + geom_col(width = 0.7) +
  geom_text(aes(label = percent(recovery_2025, 1)), hjust = -0.15, size = 2.8) +
  scale_fill_manual(values = c("Both lists" = "#DA291C", "Reliability watch" = "#ED8B00",
                               "Service watch" = "#003DA5", "Neither" = "grey70")) +
  scale_x_continuous(labels = comma, expand = expansion(mult = c(0, 0.12))) +
  labs(title = "Most missing riders are at big downtown and Red Line stations",
       subtitle = "Weekday riders lost, Fall 2019 to Fall 2025 (15 largest); label = 2025 recovery",
       x = "Weekday riders lost", y = NULL, fill = NULL)
save_fig(p30, "f30_riders_lost", h = 4.5)

# ---- f31: map ----------------------------------------------------------------------------------
p31 <- ggplot(sc, aes(lon, lat)) +
  geom_point(aes(size = pmax(riders_lost, 0), colour = quadrant), alpha = 0.8) +
  geom_text(data = watch, aes(label = station_name), size = 2.3, vjust = -1.1, check_overlap = TRUE) +
  coord_quickmap() +
  scale_size_area(max_size = 9, labels = comma) +
  scale_colour_manual(values = c("Low recovery, high gap risk" = "#DA291C",
                                 "Low recovery, low gap risk" = "#ED8B00",
                                 "High recovery, high gap risk" = "#7570B3",
                                 "High recovery, low gap risk" = "#1B9E77",
                                 "No reliability data" = "grey60")) +
  labs(title = "Problem stations cluster on the Red Line and downtown",
       subtitle = "Gated subway stations; size = weekday riders lost since 2019",
       x = NULL, y = NULL, colour = NULL, size = "Riders lost") +
  scale_x_continuous(expand = expansion(mult = 0.08)) +
  theme(axis.text = element_blank(), panel.grid = element_blank(), legend.box = "vertical",
        plot.title.position = "plot") +
  guides(colour = guide_legend(nrow = 3, override.aes = list(size = 3)))
save_fig(p31, "f31_scorecard_map", w = 6.5, h = 6.5)

# ---- f32: PCA of the scorecard (scaled: columns have different units) ---------------------
num <- sc |> select(station_name, type, recovery_2025, trend_2021_2025, long_gap_rate_2025,
                    gap_risk, service_ratio_2025, midweek_change) |> drop_na()
pca <- prcomp(select(num, -station_name, -type), center = TRUE, scale. = TRUE)
ve <- 100 * pca$sdev^2 / sum(pca$sdev^2)
arrows <- as_tibble(pca$rotation[, 1:2], rownames = "var") |>
  mutate(var = recode(var, recovery_2025 = "Recovery", trend_2021_2025 = "Trend",
                      long_gap_rate_2025 = "Long gaps", gap_risk = "Gap risk",
                      service_ratio_2025 = "Service vs 2019", midweek_change = "Mid-week change"))
k <- 0.7 * max(abs(pca$x[, 1:2])) / max(abs(arrows[, c("PC1", "PC2")]))
p32 <- ggplot(bind_cols(num, as_tibble(pca$x[, 1:2])), aes(PC1, PC2)) +
  geom_point(aes(colour = type), size = 2, alpha = 0.8) +
  geom_segment(data = arrows, aes(x = 0, y = 0, xend = PC1 * k, yend = PC2 * k),
               arrow = arrow(length = unit(0.15, "cm")), colour = "grey30") +
  geom_text(data = arrows, aes(x = PC1 * k * 1.15, y = PC2 * k * 1.15 + if_else(var == "Gap risk", -0.4, 0), label = var), size = 3) +
  scale_x_continuous(expand = expansion(mult = 0.15)) +
  scale_colour_manual(values = TYPE_COLS) +
  labs(title = "High gap risk goes with fewer trains; recovery is a separate axis",
       subtitle = sprintf("PCA of six scaled scorecard columns; PC1 = %.0f%%, PC2 = %.0f%%", ve[1], ve[2]),
       x = "PC1", y = "PC2", colour = NULL)
save_fig(p32, "f32_scorecard_pca", h = 4.5)

msg("Scorecard PCA variance (%)"); print(round(ve, 1))
msg("Loadings"); print(round(pca$rotation[, 1:2], 2))
dbDisconnect(con)
