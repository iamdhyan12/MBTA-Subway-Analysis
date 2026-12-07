# 06a_clusters.R — ML1: cluster stations by their Fall 2019 weekday rhythm.
#   PCA (for plotting), K choice (elbow + silhouette), k-means, hierarchical check.
# Set K after looking at f15 (see Phase 6 instructions), then rerun.
# Run from the project root: Rscript R/06a_clusters.R
source("R/utils.R"); source("R/utils_plot.R")
con <- db_connect()
set.seed(5110)
OUT <- file.path(DATA_DIR, "03_derived")
K <- 3            # <- decide from f15, then rerun

X <- profile_matrix(con, 2019)
st <- dbReadTable(con, "stations")
msg("Stations clustered: ", nrow(X))

# ---- 1. PCA (unscaled: all columns are shares of the day) -------------------------------
pca <- prcomp(X, center = TRUE, scale. = FALSE)
var_exp <- tibble(pc = seq_along(pca$sdev), var = pca$sdev^2 / sum(pca$sdev^2), cum = cumsum(var))
load <- as_tibble(pca$rotation[, 1:2], rownames = "slot_col") |>
  mutate(slot = as.integer(str_remove(slot_col, "s")))
p16 <- load |> pivot_longer(c(PC1, PC2), names_to = "pc", values_to = "loading") |>
  ggplot(aes(slot, loading, colour = pc)) +
  geom_hline(yintercept = 0, colour = "grey60") + geom_line(linewidth = 0.8) +
  scale_x_continuous(breaks = seq(0, 47, 6), labels = \(s) sprintf("%02d:00", (s / 2 + 3) %% 24)) +
  scale_colour_manual(values = c(PC1 = "#DA291C", PC2 = "#003DA5")) +
  labs(title = "PC1 splits morning-peak from evening-peak stations",
       subtitle = sprintf("PCA loadings by time of day; PC1 = %.0f%%, PC2 = %.0f%% of variance",
                          100 * var_exp$var[1], 100 * var_exp$var[2]),
       x = "Time of day", y = "Loading", colour = NULL)
save_fig(p16, "f16_pca_loadings", h = 3.2)

# ---- 2. Choose K: elbow (within-cluster sum of squares) and silhouette -----------------
ks <- 2:8
fits <- map(ks, \(k) kmeans(X, centers = k, nstart = 50, iter.max = 100))
d <- dist(X)
ksel <- tibble(k = ks,
               within_ss  = map_dbl(fits, "tot.withinss"),
               silhouette = map_dbl(fits, \(f) mean(cluster::silhouette(f$cluster, d)[, "sil_width"])))
p15 <- ksel |> pivot_longer(-k, names_to = "measure") |>
  mutate(measure = recode(measure, within_ss = "Within-cluster sum of squares (lower = tighter)",
                          silhouette = "Mean silhouette (higher = better separated)")) |>
  ggplot(aes(k, value)) + geom_line() + geom_point(size = 2) +
  geom_vline(xintercept = K, linetype = "dashed", colour = "#DA291C") +
  facet_wrap(~measure, scales = "free_y") +
  scale_x_continuous(breaks = ks) +
  labs(title = sprintf("We chose K = %d station types", K),
       subtitle = "Elbow: where adding a cluster stops helping much. Dashed line = chosen K",
       x = "Number of clusters (K)", y = NULL)
save_fig(p15, "f15_choose_k", h = 3.2)

# ---- 3. Final k-means, relabelled so cluster 1 = most morning-heavy -----------------------
km <- kmeans(X, centers = K, nstart = 50, iter.max = 100)
ord <- order(-rowSums(km$centers[, AM_SLOTS, drop = FALSE]))
cluster <- match(km$cluster, ord)
centers <- km$centers[ord, , drop = FALSE]

# ---- 4. Hierarchical check (complete linkage, cut at K) ------------------------------------
hc <- hclust(d, method = "complete")
hc_cluster <- cutree(hc, k = K)
agree <- table(kmeans = cluster, hclust = hc_cluster)
agreement <- sum(apply(agree, 1, max)) / nrow(X)
nm <- st$station_name[match(rownames(X), st$stop_id)]
png(file.path(FIG, "f19_dendrogram.png"), width = 2600, height = 1400, res = 220, bg = "white")
plot(hc, labels = nm, cex = 0.55, main = "Hierarchical clustering of Fall 2019 station rhythms",
     sub = "", xlab = "", ylab = "Distance")
rect.hclust(hc, k = K, border = "#DA291C")
invisible(dev.off())

# ---- 5. Save ------------------------------------------------------------------------------
raw <- tibble(stop_id = rownames(X), cluster_2019 = cluster, hc_cluster = unname(hc_cluster),
              PC1 = pca$x[, 1], PC2 = pca$x[, 2])
cent_long <- as_tibble(centers) |> mutate(cluster = row_number()) |>
  pivot_longer(-cluster, names_to = "slot_col", values_to = "share") |>
  mutate(slot = as.integer(str_remove(slot_col, "s"))) |> select(-slot_col)
dbWriteTable(con, "station_clusters_raw", raw, overwrite = TRUE)
dbWriteTable(con, "cluster_centroids", cent_long, overwrite = TRUE)
write_csv(ksel, file.path(OUT, "ml1_choose_k.csv"))
write_csv(var_exp, file.path(OUT, "ml1_pca_variance.csv"))

# ---- 6. Checks ----------------------------------------------------------------------------
msg("PCA variance explained (first 5)"); print(head(var_exp, 5))
msg("K choice"); print(ksel |> mutate(across(where(is.double), \(x) round(x, 4))))
msg("Cluster sizes (K = ", K, ")"); print(table(cluster))
msg("Agreement k-means vs hierarchical: ", round(100 * agreement), "%"); print(agree)
msg("Cluster shape summary: share of day in morning, midday and evening peaks")
print(tibble(cluster = 1:K,
             am = rowSums(centers[, AM_SLOTS, drop = FALSE]),
             midday = rowSums(centers[, MIDDAY_SLOTS, drop = FALSE]),
             pm = rowSums(centers[, PM_SLOTS, drop = FALSE])) |>
        mutate(across(-cluster, \(x) round(x, 3))))
msg("Members per cluster")
print(raw |> mutate(station = nm) |> group_by(cluster_2019) |>
        summarise(n = n(), stations = paste(sort(station), collapse = ", ")), width = Inf)
dbDisconnect(con)
