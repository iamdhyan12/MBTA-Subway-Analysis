# 07b_ridership_models.R — ML2: baseline vs linear regression vs random forest,
# tuning on Oct 2025, one final test on Nov 2025.
# Run from the project root: Rscript R/07b_ridership_models.R
source("R/utils.R"); source("R/utils_plot.R")
library(ranger)
con <- db_connect()
set.seed(5110)
OUT <- file.path(DATA_DIR, "03_derived")

d <- dbReadTable(con, "ml2_data") |>
  mutate(across(c(stop_id, dow, line_group, type), factor),
         month_f = factor(month_f, levels = c("Sep", "Oct", "Nov")),
         year_f = factor(year))
train <- filter(d, split == "train"); test <- filter(d, split == "test")
fit_part <- filter(train, valid == 0); val_part <- filter(train, valid == 1)

metrics <- function(actual, pred) tibble(
  wape = 100 * sum(abs(actual - pred)) / sum(actual),
  rmse = sqrt(mean((actual - pred)^2)),
  mae  = mean(abs(actual - pred)),
  mape = 100 * mean(abs(actual - pred) / actual))

# ---- 1. Linear regression -------------------------------------------------------------------
F_LM <- log_entries ~ stop_id * year_f + dow + month_f + holiday_week + day_before_holiday + day_after_holiday
lm_fit <- lm(F_LM, data = train)
smear <- mean(exp(resid(lm_fit)))
test$pred_lm <- exp(predict(lm_fit, newdata = test)) * smear

# ---- 2. Random forest: tune on Oct 2025, then refit on all training data -------------------
F_RF <- log_entries ~ stop_id + line_group + type + dow + month_f + year + day_of_fall +
  holiday_week + day_before_holiday + day_after_holiday
grid <- expand_grid(mtry = c(2, 4, 6), min.node.size = c(5, 20))
tuning <- grid |> mutate(val_wape = map2_dbl(mtry, min.node.size, \(m, n) {
  f <- ranger(F_RF, data = fit_part, num.trees = 500, mtry = m, min.node.size = n,
              respect.unordered.factors = "order", seed = 5110)
  p <- exp(predict(f, data = val_part)$predictions)
  metrics(val_part$entries, p)$wape
}))
best <- slice_min(tuning, val_wape, n = 1, with_ties = FALSE)
rf_fit <- ranger(F_RF, data = train, num.trees = 500, mtry = best$mtry, min.node.size = best$min.node.size,
                 respect.unordered.factors = "order", importance = "permutation", seed = 5110)
test$pred_rf <- exp(predict(rf_fit, data = test)$predictions)

# ---- 3. Test metrics (used once) -------------------------------------------------------------
preds <- c(baseline = "pred_baseline", linear = "pred_lm", forest = "pred_rf")
met <- imap_dfr(preds, \(col, nm) metrics(test$entries, test[[col]]) |> mutate(model = nm, .before = 1))
station_err <- test |> group_by(stop_id, station_name, line_group, type) |>
  summarise(actual = sum(entries),
            wape_baseline = 100 * sum(abs(entries - pred_baseline)) / actual,
            wape_linear   = 100 * sum(abs(entries - pred_lm)) / actual,
            wape_forest   = 100 * sum(abs(entries - pred_rf)) / actual,
            bias_forest   = 100 * (sum(pred_rf) - actual) / actual,   # + = model too high
            .groups = "drop")
imp <- tibble(feature = names(rf_fit$variable.importance), importance = rf_fit$variable.importance) |>
  arrange(desc(importance))

write_csv(met, file.path(OUT, "ml2_metrics.csv"))
write_csv(tuning, file.path(OUT, "ml2_tuning.csv"))
write_csv(station_err, file.path(OUT, "ml2_station_error.csv"))
write_csv(imp, file.path(OUT, "ml2_rf_importance.csv"))
write_csv(select(test, stop_id, station_name, service_date, dow, entries, starts_with("pred_")),
          file.path(OUT, "ml2_predictions.csv"))

# ---- 4. Figures ------------------------------------------------------------------------------
MODEL_COLS <- c(actual = "black", baseline = "grey60", linear = "#003DA5", forest = "#DA291C")
daily <- test |> group_by(service_date) |>
  summarise(actual = sum(entries), baseline = sum(pred_baseline), linear = sum(pred_lm),
            forest = sum(pred_rf), .groups = "drop") |>
  pivot_longer(-service_date, names_to = "series") |>
  mutate(date = as.Date(service_date), series = factor(series, levels = names(MODEL_COLS)))
p21 <- ggplot(daily, aes(date, value, colour = series, linewidth = series == "actual")) +
  geom_line() + geom_point(size = 1.2) +
  scale_colour_manual(values = MODEL_COLS) +
  scale_linewidth_manual(values = c(`TRUE` = 1.1, `FALSE` = 0.6), guide = "none") +
  scale_y_continuous(labels = comma) +
  labs(title = "Only around Thanksgiving do the models beat the baseline",
       subtitle = "Total weekday entries at all stations, November 2025 (test month)",
       x = NULL, y = "Entries per day", colour = NULL)
save_fig(p21, "f21_ridership_test_days")

p22 <- met |> mutate(model = factor(model, levels = names(preds))) |>
  ggplot(aes(model, wape, fill = model)) + geom_col(width = 0.6) +
  geom_text(aes(label = sprintf("%.1f%%", wape)), vjust = -0.4, size = 3.5) +
  scale_fill_manual(values = MODEL_COLS[names(preds)], guide = "none") +
  labs(title = "Last month's average beats both models overall",
       subtitle = "Weighted absolute percentage error (WAPE), November 2025; lower is better",
       x = NULL, y = "WAPE (%)")
save_fig(p22, "f22_ridership_wape", h = 3.2)

p23 <- station_err |> slice_max(wape_forest, n = 15) |>
  mutate(station_name = fct_reorder(station_name, wape_forest)) |>
  ggplot(aes(wape_forest, station_name, fill = short_line(as.character(line_group)))) + geom_col(width = 0.7) +
  scale_fill_manual(values = LINE_COLS) +
  labs(title = "Worst predicted: small GLX stations and shutdown effects",
       subtitle = "WAPE by station, November 2025 (random forest)", x = "WAPE (%)", y = NULL, fill = NULL)
save_fig(p23, "f23_ridership_station_error", h = 4.2)

p24 <- imp |>
  mutate(feature = recode(feature, stop_id = "Station", line_group = "Line", year = "Year", type = "Station type",
                          day_of_fall = "Day of fall", dow = "Weekday", month_f = "Month",
                          day_after_holiday = "Day after holiday", holiday_week = "Holiday week",
                          day_before_holiday = "Day before holiday"),
         feature = fct_reorder(feature, importance)) |>
  ggplot(aes(importance, feature)) + geom_col(fill = "#DA291C", width = 0.6) +
  labs(title = "Station identity matters most; calendar effects are small",
       subtitle = "Random forest permutation importance (increase in error when a feature is shuffled)",
       x = "Importance", y = NULL)
save_fig(p24, "f24_ridership_importance", h = 3.5)

# ---- 5. Checks -------------------------------------------------------------------------------
msg("Tuning (validation = Oct 2025)"); print(tuning)
msg("Test metrics, November 2025"); print(met |> mutate(across(where(is.double), \(x) round(x, 2))))
msg("Biggest daily misses (system total), each model")
print(daily |> pivot_wider(names_from = series, values_from = value) |>
        mutate(across(c(baseline, linear, forest), \(x) round(100 * (x - actual) / actual, 1))) |>
        select(service_date, baseline, linear, forest) |> arrange(desc(abs(baseline))) |> head(6))
msg("Worst stations (forest)"); print(station_err |> arrange(desc(wape_forest)) |> head(10))
msg("Feature importance"); print(imp)
dbDisconnect(con)
