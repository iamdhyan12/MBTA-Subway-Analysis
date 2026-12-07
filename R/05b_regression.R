# 05b_regression.R — RQ1: is reliability linked to recovery? Between- and within-station models,
# station bootstrap, Holm correction, sensitivity checks.
# Run from the project root: Rscript R/05b_regression.R
source("R/utils.R"); source("R/utils_plot.R")
con <- db_connect()
set.seed(5110)
OUT <- file.path(DATA_DIR, "03_derived")
KEY <- c("lg10", "log_hw", "svc10")

prep <- function(d, gap = "long_gap_rate") d |>
  filter(in_recovery_set == 1, year >= 2020, !is.na(recovery),
         !is.na(.data[[gap]]), !is.na(sched_hw_peak_min), !is.na(service_ratio)) |>
  mutate(lg10 = .data[[gap]] * 10, log_hw = log(sched_hw_peak_min), svc10 = service_ratio * 10)
sy <- dbReadTable(con, "station_year")
pd <- prep(sy)

F_BETWEEN <- log_recovery ~ lg10 + log_hw + svc10 + line_group + factor(year)
F_WITHIN  <- log_recovery ~ lg10 + log_hw + svc10 + factor(year) + factor(stop_id)

# ---- Station bootstrap: resample whole stations, refit, keep the key coefficients -------
boot_station <- function(f, d, B) {
  sp <- split(d, d$stop_id)
  ids <- names(sp)
  out <- matrix(NA_real_, B, length(KEY), dimnames = list(NULL, KEY))
  for (b in seq_len(B)) {
    pick <- sample(ids, replace = TRUE)
    db <- bind_rows(lapply(seq_along(pick), \(i) mutate(sp[[pick[i]]], stop_id = paste0("s", i))))
    out[b, ] <- coef(lm(f, data = db))[KEY]
  }
  out
}

fit_one <- function(f, d, label, B = 1000) {
  m <- lm(f, data = d)
  ci <- confint(m)[KEY, ]
  bs <- boot_station(f, d, B)
  tibble(model = label, term = KEY,
         estimate = coef(m)[KEY],
         ci_low_classic = ci[, 1], ci_high_classic = ci[, 2],
         p_classic = summary(m)$coefficients[KEY, 4],
         ci_low_boot = apply(bs, 2, quantile, 0.025, na.rm = TRUE),
         ci_high_boot = apply(bs, 2, quantile, 0.975, na.rm = TRUE),
         p_boot = apply(bs, 2, \(x) min(1, 2 * min(mean(x <= 0, na.rm = TRUE), mean(x >= 0, na.rm = TRUE)))),
         n_rows = nobs(m), n_stations = n_distinct(d$stop_id),
         r2_adj = summary(m)$adj.r.squared) |>
    mutate(p_boot_holm = p.adjust(p_boot, "holm"),
           scale = if_else(term == "log_hw", log(2), 1),
           pct = 100 * (exp(estimate * scale) - 1),
           pct_low = 100 * (exp(ci_low_boot * scale) - 1),
           pct_high = 100 * (exp(ci_high_boot * scale) - 1))
}

# ---- 1. Main models ------------------------------------------------------------------------
main <- bind_rows(fit_one(F_BETWEEN, pd, "between stations"),
                  fit_one(F_WITHIN,  pd, "within station"))

# ---- 2. Sensitivity checks (same formulas, fewer bootstrap draws) ------------------------
sens <- bind_rows(
  fit_one(F_BETWEEN, prep(sy, "long_gap_all"), "between | all days, not only complete", 500),
  fit_one(F_WITHIN,  prep(sy, "long_gap_all"), "within | all days, not only complete", 500),
  fit_one(F_BETWEEN, filter(pd, year != 2020), "between | without 2020", 500),
  fit_one(F_WITHIN,  filter(pd, year != 2020), "within | without 2020", 500),
  fit_one(F_BETWEEN, filter(pd, year != 2022), "between | without 2022 (many added trains)", 500),
  fit_one(F_WITHIN,  filter(pd, year != 2022), "within | without 2022 (many added trains)", 500))
coefs <- bind_rows(main, sens)
write_csv(coefs, file.path(OUT, "stats_regression.csv"))

# ---- 3. Figures ----------------------------------------------------------------------------
lab <- c(lg10 = "+10 pp long gaps", log_hw = "Doubling of scheduled headway", svc10 = "+10 pp scheduled trains")
p13 <- main |>
  mutate(term = factor(lab[term], levels = rev(lab))) |>
  ggplot(aes(pct, term, colour = model)) +
  geom_vline(xintercept = 0, linetype = "dashed", colour = "grey50") +
  geom_pointrange(aes(xmin = pct_low, xmax = pct_high), position = position_dodge(width = 0.5)) +
  scale_colour_manual(values = c("between stations" = "grey35", "within station" = "#DA291C")) +
  labs(title = "Within a station, long gaps show no clear link to recovery",
       subtitle = "Change in recovery (%), station-years 2020-2025; bars = 95% station-bootstrap intervals",
       x = "Change in recovery (%)", y = NULL, colour = NULL)
save_fig(p13, "f13_regression_effects", h = 3.2)

m_b <- lm(F_BETWEEN, data = pd); m_w <- lm(F_WITHIN, data = pd)
diag <- bind_rows(tibble(model = "between stations", fitted = fitted(m_b), resid = resid(m_b)),
                  tibble(model = "within station",  fitted = fitted(m_w), resid = resid(m_w)))
p14a <- ggplot(diag, aes(fitted, resid)) +
  geom_hline(yintercept = 0, colour = "grey50") + geom_point(alpha = 0.5, size = 1) +
  geom_smooth(method = "loess", formula = y ~ x, se = FALSE, colour = "#DA291C") +
  facet_wrap(~model) +
  labs(title = "Residuals show no strong pattern", x = "Fitted log recovery", y = "Residual")
save_fig(p14a, "f14_regression_residuals", h = 3.2)
p14b <- ggplot(diag, aes(sample = resid)) + stat_qq(size = 1, alpha = 0.6) + stat_qq_line(colour = "#DA291C") +
  facet_wrap(~model) +
  labs(title = "Residuals are roughly normal", x = "Theoretical quantiles", y = "Residual quantiles")
save_fig(p14b, "f14b_regression_qq", h = 3.2)

# ---- 4. Checks -----------------------------------------------------------------------------
msg("Rows and stations per main model")
print(main |> distinct(model, n_rows, n_stations, r2_adj))
msg("Main results (key terms)")
print(main |> select(model, term, pct, pct_low, pct_high, p_classic, p_boot, p_boot_holm) |>
        mutate(across(where(is.double), \(x) signif(x, 3))), width = Inf)
msg("Sensitivity: does the long-gap term keep its sign and rough size?")
print(coefs |> filter(term == "lg10") |> select(model, pct, pct_low, pct_high, p_boot_holm) |>
        mutate(across(where(is.double), \(x) signif(x, 3))), width = Inf)
msg("Bootstrap vs classical interval width (bootstrap usually wider)")
print(main |> mutate(width_classic = ci_high_classic - ci_low_classic,
                     width_boot = ci_high_boot - ci_low_boot) |>
        select(model, term, width_classic, width_boot) |> mutate(across(where(is.double), \(x) round(x, 4))))
dbDisconnect(con)
