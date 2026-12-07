# 06b_cluster_results.R — name the station types, assign 2025 rhythms to the nearest 2019 type,
# compare recovery and the mid-week premium by type, figures and CSV.
# Run from the project root: Rscript R/06b_cluster_results.R
source("R/utils.R"); source("R/utils_plot.R")
library(broom)
con <- db_connect()
OUT <- file.path(DATA_DIR, "03_derived")

# Named after the Step 1 shape summary (cluster 1 = most morning-heavy).
TYPE_NAMES <- c("1" = "Residential (morning peak)", "2" = "Mixed (all-day)", "3" = "Downtown (evening peak)")

raw  <- dbReadTable(con, "station_clusters_raw")
cent <- dbReadTable(con, "cluster_centroids")
st   <- dbReadTable(con, "stations")
ss   <- dbReadTable(con, "station_summary")
K <- max(raw$cluster_2019)
stopifnot(length(TYPE_NAMES) >= K)
C <- cent |> arrange(cluster, slot) |>
  pivot_wider(names_from = slot, values_from = share, names_prefix = "s") |>
  select(-cluster) |> as.matrix()

# ---- 1. Assign 2025 rhythms to the nearest 2019 centroid ---------------------------------
X19 <- profile_matrix(con, 2019); X25 <- profile_matrix(con, 2025)
nearest <- function(X) apply(X, 1, \(x) which.min(colSums((t(C) - x)^2)))
shape <- function(X, y) tibble(stop_id = rownames(X),
                               am = rowSums(X[, AM_SLOTS]), pm = rowSums(X[, PM_SLOTS]),
                               peak = apply(X, 1, max)) |>
  rename_with(\(n) paste0(n, "_", y), -stop_id)
a25 <- tibble(stop_id = rownames(X25), cluster_2025 = unname(nearest(X25)))

clusters <- st |>
  select(stop_id, station_name, line_group, in_recovery_set, flag_glx, lat, lon) |>
  inner_join(full_join(raw, a25, by = "stop_id"), by = "stop_id") |>
  left_join(shape(X19, 2019), by = "stop_id") |>
  left_join(shape(X25, 2025), by = "stop_id") |>
  mutate(type_2019 = TYPE_NAMES[as.character(cluster_2019)],
         type_2025 = TYPE_NAMES[as.character(cluster_2025)],
         changed_type = as.integer(!is.na(cluster_2019) & cluster_2019 != cluster_2025)) |>
  left_join(select(ss, stop_id, recovery_2025, midweek_change, trend_2021_2025), by = "stop_id")
dbWriteTable(con, "station_clusters", as.data.frame(clusters), overwrite = TRUE)
write_csv(clusters, file.path(OUT, "station_clusters.csv"))

# ---- 2. Recovery by type (recovery set, Fall 2025) ----------------------------------------
d <- clusters |> filter(in_recovery_set == 1, !is.na(recovery_2025), !is.na(type_2019)) |>
  mutate(type = factor(type_2019, levels = TYPE_NAMES[1:K]), log_rec = log(recovery_2025))
fit <- lm(log_rec ~ type, data = d)
kw <- kruskal.test(log_rec ~ type, data = d)
by_type <- d |> group_by(type) |>
  summarise(stations = n(), recovery_median = median(recovery_2025),
            midweek_change_median = median(midweek_change, na.rm = TRUE),
            trend_median = median(trend_2021_2025, na.rm = TRUE), .groups = "drop")
tests <- bind_rows(tidy(anova(fit)) |> filter(term == "type") |> mutate(test = "ANOVA, recovery 2025 by type"),
                   tidy(kw) |> mutate(test = "Kruskal-Wallis, recovery 2025 by type"))
write_csv(by_type, file.path(OUT, "ml1_recovery_by_type.csv"))
write_csv(tests, file.path(OUT, "ml1_tests.csv"))

# ---- 3. Figures ---------------------------------------------------------------------------
TYPE_COLS <- setNames(c("#1B9E77", "#D95F02", "#7570B3", "#E7298A", "#66A61E", "#E6AB02")[1:K], TYPE_NAMES[1:K])
time_axis <- scale_x_continuous(breaks = seq(0, 47, 12), labels = \(s) sprintf("%02d:00", (s / 2 + 3) %% 24))

# f17: centroid shape per type (2019) and the same stations' mean shape in 2025
mean_shape <- function(X, y) as_tibble(X, rownames = "stop_id") |>
  pivot_longer(-stop_id, names_to = "slot_col", values_to = "share") |>
  mutate(slot = as.integer(str_remove(slot_col, "s"))) |>
  inner_join(select(clusters, stop_id, type_2019), by = "stop_id") |>
  filter(!is.na(type_2019)) |>
  group_by(type_2019, slot) |> summarise(share = mean(share), .groups = "drop") |> mutate(year = y)
f17d <- bind_rows(mean_shape(X19, "2019"), mean_shape(X25, "2025"))
n_lab <- clusters |> filter(!is.na(type_2019)) |> count(type_2019) |>
  mutate(lab = sprintf("%s\n%d stations", type_2019, n))
p17 <- f17d |> left_join(n_lab, by = "type_2019") |>
  mutate(lab = factor(lab, levels = n_lab$lab[match(TYPE_NAMES[1:K], n_lab$type_2019)])) |>
  ggplot(aes(slot, share, colour = year)) + geom_line(linewidth = 0.8) +
  facet_wrap(~lab, nrow = 1) + time_axis +
  scale_y_continuous(labels = percent) +
  scale_colour_manual(values = c("2019" = "grey55", "2025" = "#DA291C")) +
  labs(title = "Three station types; all have flatter peaks in 2025",
       subtitle = "Mean share of weekday entries per 30 minutes; types formed on Fall 2019",
       x = "Time of day", y = "Share of daily entries", colour = "Fall")
save_fig(p17, "f17_type_profiles", h = 3.5)

# f18: PCA map of stations coloured by type
big <- clusters |> filter(!is.na(PC1)) |>
  left_join(select(ss, stop_id, riders_2019), by = "stop_id") |> slice_max(riders_2019, n = 15)
p18 <- clusters |> filter(!is.na(PC1)) |>
  ggplot(aes(PC1, PC2, colour = type_2019)) + geom_point(size = 2.2, alpha = 0.85) +
  geom_text(data = big, aes(label = station_name), size = 2.6, vjust = -0.8, check_overlap = TRUE,
            show.legend = FALSE) +
  scale_colour_manual(values = TYPE_COLS) +
  labs(title = "Stations with similar daily rhythms sit close together",
       subtitle = "PCA of Fall 2019 weekday rhythms; 15 busiest stations labelled",
       x = "PC1 (84%): evening-heavy (left) to morning-heavy (right)",
       y = "PC2 (6%): timing of the morning peak", colour = NULL)
save_fig(p18, "f18_pca_types")

# f20: recovery by type
p20 <- ggplot(d, aes(type, recovery_2025, colour = type)) +
  geom_hline(yintercept = 1, linetype = "dashed", colour = "grey50") +
  geom_boxplot(outlier.shape = NA, width = 0.55) +
  geom_jitter(width = 0.12, size = 1.6, alpha = 0.7) +
  scale_colour_manual(values = TYPE_COLS, guide = "none") +
  scale_y_continuous(labels = percent) +
  labs(title = "Station types recovered about the same; downtown was not lowest",
       subtitle = sprintf("Fall 2025 recovery by station type (ANOVA p = %s; Kruskal-Wallis p = %s)",
                          format.pval(tests$p.value[1], digits = 2), format.pval(tests$p.value[2], digits = 2)),
       x = NULL, y = "Recovery vs Fall 2019")
save_fig(p20, "f20_recovery_by_type")

# ---- 4. Checks ----------------------------------------------------------------------------
msg("Stations per type, 2019 and 2025")
print(count(clusters, type_2019, type_2025))
msg("Stations that changed type 2019 -> 2025")
print(clusters |> filter(changed_type == 1) |> select(station_name, line_group, type_2019, type_2025))
msg("GLX stations (2025 only)")
print(clusters |> filter(flag_glx == 1) |> select(station_name, type_2025))
msg("Recovery by type"); print(by_type |> mutate(across(where(is.double), \(x) round(x, 3))))
msg("Tests"); print(tests |> select(test, statistic, p.value))
msg("Pairwise t-tests by type (Holm)")
print(pairwise.t.test(d$log_rec, d$type, p.adjust.method = "holm", pool.sd = FALSE))
msg("Peak share 2019 vs 2025 (lower = flatter day)")
print(clusters |> filter(!is.na(type_2019)) |> group_by(type_2019) |>
        summarise(peak_2019 = median(peak_2019), peak_2025 = median(peak_2025, na.rm = TRUE)))
msg("Recovery by type without Silver Line stations (WTC, Courthouse)")
d_ns <- filter(d, line_group != "Silver Line")
print(anova(lm(log_rec ~ type, data = d_ns)))
print(kruskal.test(log_rec ~ type, data = d_ns))
print(d_ns |> group_by(type) |> summarise(stations = n(), median = median(recovery_2025)))
dbDisconnect(con)
