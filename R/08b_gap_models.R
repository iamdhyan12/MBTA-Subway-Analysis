# 08b_gap_models.R — ML4: baseline vs logistic regression vs random forest (with and without
# downsampling). Tuning and thresholds on Oct 11-31; one test on November 2025.
# Run from the project root: Rscript R/08b_gap_models.R
source("R/utils.R"); source("R/utils_plot.R")
library(ranger)
con <- db_connect()
set.seed(5110)
OUT <- file.path(DATA_DIR, "03_derived")
S <- readRDS(file.path(DATA_DIR, "02_db", "ml4_sets.rds"))
fit <- S$fit; valid <- S$valid; test <- S$test

# ---- Metric helpers -------------------------------------------------------------------------
auc <- function(y, s) {                       # ROC-AUC via ranks (Mann-Whitney)
  r <- rank(s); n1 <- as.numeric(sum(y == 1)); n0 <- as.numeric(sum(y == 0))
  (sum(r[y == 1]) - n1 * (n1 + 1) / 2) / (n1 * n0)
}
pr_auc <- function(y, s) {                    # average precision
  o <- order(s, decreasing = TRUE); y <- y[o]
  sum((cumsum(y) / seq_along(y))[y == 1]) / sum(y)
}
at_threshold <- function(y, s, t) {
  pred <- s >= t; tp <- sum(pred & y == 1)
  precision <- tp / max(sum(pred), 1); recall <- tp / sum(y == 1)
  tibble(threshold = t, precision, recall, f1 = 2 * precision * recall / max(precision + recall, 1e-9),
         flagged = mean(pred))
}
best_threshold <- function(y, s) {
  ts <- unique(quantile(s, seq(0.5, 0.99, 0.01)))
  map_dfr(ts, \(t) at_threshold(y, s, t)) |> slice_max(f1, n = 1, with_ties = FALSE) |> pull(threshold)
}

# ---- 1. Baseline: historical rate per station x line x direction x hour ---------------------
cell <- fit |> group_by(parent_station, trunk_route_id, direction_id, hour) |>
  summarise(n = n(), rate_cell = mean(long_gap), .groups = "drop") |> filter(n >= 30) |> select(-n)
lh <- fit |> group_by(trunk_route_id, hour) |> summarise(rate_lh = mean(long_gap), .groups = "drop")
base_score <- function(d) d |>
  left_join(cell, by = c("parent_station", "trunk_route_id", "direction_id", "hour")) |>
  left_join(lh, by = c("trunk_route_id", "hour")) |>
  mutate(s = coalesce(rate_cell, rate_lh, mean(fit$long_gap))) |> pull(s)

# ---- 2. Logistic regression -----------------------------------------------------------------
F_LOGIT <- long_gap ~ trunk_route_id + route_id + direction_id + parent_station + factor(hour) +
  day_type + peak + log_hw
logit <- glm(F_LOGIT, data = fit, family = binomial)
logit_score <- \(d) predict(logit, newdata = d, type = "response")

# ---- 3. Random forest: tune on validation, plain and downsampled ----------------------------
F_RF <- factor(long_gap) ~ trunk_route_id + route_id + direction_id + parent_station + type +
  hour + peak + day_type + dow + log_hw
rf_fit <- function(d, mtry, node) ranger(F_RF, data = d, num.trees = 300, mtry = mtry,
  min.node.size = node, probability = TRUE, respect.unordered.factors = "order", seed = 5110)
rf_score <- \(m, d) predict(m, data = d)$predictions[, "1"]
grid <- expand_grid(mtry = c(2, 4), node = c(50, 200))
tuning <- grid |> mutate(val_auc = map2_dbl(mtry, node, \(m, n) auc(valid$long_gap, rf_score(rf_fit(fit, m, n), valid))))
best <- slice_max(tuning, val_auc, n = 1, with_ties = FALSE)
rf_plain <- rf_fit(fit, best$mtry, best$node)
pos <- filter(fit, long_gap == 1)
fit_down <- bind_rows(pos, slice_sample(filter(fit, long_gap == 0), n = nrow(pos)))
rf_down <- rf_fit(fit_down, best$mtry, best$node)

# ---- 4. Score validation (thresholds) and test (metrics, once) -------------------------------
scorers <- list(baseline = base_score, logistic = logit_score,
                forest = \(d) rf_score(rf_plain, d), forest_down = \(d) rf_score(rf_down, d))
val_s  <- map(scorers, \(f) f(valid))
test_s <- map(scorers, \(f) f(test))
thr <- map(val_s, \(s) best_threshold(valid$long_gap, s))

days <- unique(test$service_date)
boot_auc <- function(s, B = 200) {
  idx <- split(seq_len(nrow(test)), test$service_date)
  quantile(replicate(B, { i <- unlist(idx[sample(days, replace = TRUE)]); auc(test$long_gap[i], s[i]) }),
           c(0.025, 0.975))
}
met <- imap_dfr(test_s, \(s, nm) {
  ci <- boot_auc(s)
  at_threshold(test$long_gap, s, thr[[nm]]) |>
    mutate(model = nm, roc_auc = auc(test$long_gap, s), auc_low = ci[1], auc_high = ci[2],
           pr_auc = pr_auc(test$long_gap, s), base_rate = mean(test$long_gap), .before = 1)
})

# ---- 5. Station risk for the scorecard (forest, test month) ---------------------------------
risk <- test |> mutate(p = test_s$forest) |>
  group_by(parent_station, trunk_route_id) |>
  summarise(n = n(), predicted_risk = mean(p), actual_rate = mean(long_gap), .groups = "drop")

imp_m <- ranger(F_RF, data = slice_sample(fit, n = 100000), num.trees = 200, mtry = best$mtry,
                min.node.size = best$node, probability = TRUE, importance = "permutation",
                respect.unordered.factors = "order", seed = 5110)
imp <- tibble(feature = names(imp_m$variable.importance), importance = imp_m$variable.importance) |>
  arrange(desc(importance))

write_csv(met, file.path(OUT, "ml4_metrics.csv"))
write_csv(tuning, file.path(OUT, "ml4_tuning.csv"))
write_csv(risk, file.path(OUT, "ml4_risk.csv"))
write_csv(imp, file.path(OUT, "ml4_importance.csv"))

# ---- 6. Figures -----------------------------------------------------------------------------
MODEL_COLS <- c(baseline = "grey55", logistic = "#003DA5", forest = "#DA291C", forest_down = "#ED8B00")
curve_pts <- imap_dfr(test_s, \(s, nm) {
  ts <- unique(quantile(s, seq(0, 1, 0.01)))
  tibble(model = nm, t = ts,
         fpr = map_dbl(ts, \(t) mean(s[test$long_gap == 0] >= t)),
         tpr = map_dbl(ts, \(t) mean(s[test$long_gap == 1] >= t)),
         precision = map_dbl(ts, \(t) mean(test$long_gap[s >= t])))
})
MODEL_LABS <- c(baseline = "baseline", logistic = "logistic", forest = "forest", forest_down = "forest (downsampled)")
lab_auc <- met |> transmute(model, lab = sprintf("%s (AUC %.2f)", MODEL_LABS[model], roc_auc))
p25 <- curve_pts |> left_join(lab_auc, by = "model") |>
  ggplot(aes(fpr, tpr, colour = model)) + geom_abline(linetype = "dashed", colour = "grey60") +
  geom_line(linewidth = 0.8) + coord_equal() +
  scale_colour_manual(values = MODEL_COLS, labels = setNames(lab_auc$lab, lab_auc$model)) +
  labs(title = "Both models beat the historical-rate baseline",
       subtitle = "ROC curves, November 2025 test month", x = "False positive rate",
       y = "True positive rate (recall)", colour = NULL) +
  theme(legend.position = "right")
save_fig(p25, "f25_gap_roc", h = 4)

p26 <- ggplot(curve_pts, aes(tpr, precision, colour = model)) +
  geom_hline(yintercept = mean(test$long_gap), linetype = "dashed", colour = "grey60") +
  geom_line(linewidth = 0.8) + scale_colour_manual(values = MODEL_COLS, labels = MODEL_LABS) +
  scale_x_continuous(labels = percent) + scale_y_continuous(labels = percent) +
  labs(title = "Models are precise only for the riskiest arrivals",
       subtitle = "November 2025; dashed = base rate (what random guessing gets)",
       x = "Recall (share of long gaps caught)", y = "Precision (flags that were right)", colour = NULL)
save_fig(p26, "f26_gap_precision_recall")

p27 <- imp |>
  mutate(feature = recode(feature, log_hw = "Scheduled headway", parent_station = "Station", type = "Station type",
                          route_id = "Branch", trunk_route_id = "Line", direction_id = "Direction", hour = "Hour",
                          day_type = "Day type", dow = "Weekday", peak = "Peak"),
         feature = fct_reorder(feature, importance)) |>
  ggplot(aes(importance, feature)) + geom_col(fill = "#DA291C", width = 0.6) +
  labs(title = "Scheduled headway matters most, then station",
       subtitle = "Random forest permutation importance (100,000-row sample)", x = "Importance", y = NULL)
save_fig(p27, "f27_gap_importance", h = 3.5)

cal <- tibble(p = test_s$forest, y = test$long_gap) |>
  mutate(bin = ntile(p, 10)) |> group_by(bin) |>
  summarise(predicted = mean(p), observed = mean(y), .groups = "drop")
p28 <- ggplot(cal, aes(predicted, observed)) + geom_abline(linetype = "dashed", colour = "grey60") +
  geom_line(colour = "#DA291C") + geom_point(colour = "#DA291C", size = 2) +
  scale_x_continuous(labels = percent) + scale_y_continuous(labels = percent) + coord_equal() +
  labs(title = "The forest's probabilities are close to honest",
       subtitle = "Test arrivals in 10 risk groups; dashed = well calibrated",
       x = "Predicted long-gap probability", y = "Observed long-gap rate")
save_fig(p28, "f28_gap_calibration", h = 4)

# ---- 7. Checks ------------------------------------------------------------------------------
msg("Tuning (validation AUC)"); print(tuning)
msg("Test metrics, November 2025")
print(met |> select(model, roc_auc, auc_low, auc_high, pr_auc, precision, recall, f1, flagged, base_rate) |>
        mutate(across(where(is.double), \(x) round(x, 3))), width = Inf)
msg("Feature importance"); print(imp)
msg("Highest predicted-risk gated stations (test month)")
print(risk |> filter(n >= 500) |> arrange(desc(predicted_risk)) |> head(10))
dbDisconnect(con)
