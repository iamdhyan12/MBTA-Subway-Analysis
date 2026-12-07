# 05a_recovery_stats.R — recovery confidence intervals, line comparison, hybrid-work test.
# Run from the project root: Rscript R/05a_recovery_stats.R
source("R/utils.R"); source("R/utils_plot.R")
library(broom)
con <- db_connect()
set.seed(5110)
B <- 2000
OUT <- file.path(DATA_DIR, "03_derived")

sy <- dbReadTable(con, "station_year") |> mutate(line_group = short_line(line_group))
ss <- dbReadTable(con, "station_summary")
rs <- sy |> filter(in_recovery_set == 1, !is.na(recovery))
LINES <- c("Red", "Orange", "Blue", "Green", "Multi-line")

# ---- 1. Bootstrap CIs (resample stations) ------------------------------------------------
boot_ci <- function(d, f) {
  bs <- replicate(B, f(d[sample(nrow(d), replace = TRUE), , drop = FALSE]))
  list(estimate = f(d), conf.low = unname(quantile(bs, 0.025)), conf.high = unname(quantile(bs, 0.975)))
}
agg <- \(d) sum(d$riders) / sum(d$riders_2019)
med <- \(d) median(d$recovery)
ci_rows <- function(d) bind_rows(
  tibble(stat = "aggregate", !!!boot_ci(d, agg)),
  tibble(stat = "median",    !!!boot_ci(d, med)))

ci_year <- rs |> filter(year > 2019) |>
  group_by(year) |> group_modify(\(d, k) ci_rows(d)) |> ungroup() |>
  mutate(group = "all stations")
ci_line <- rs |> filter(year == 2025, line_group %in% LINES) |>
  group_by(line_group) |> group_modify(\(d, k) ci_rows(d)) |> ungroup() |>
  mutate(year = 2025L)
ci <- bind_rows(ci_year, ci_line)
write_csv(ci, file.path(OUT, "stats_ci.csv"))

# ---- 2. Do lines differ? (Fall 2025, log recovery) -----------------------------------------
d25 <- rs |> filter(year == 2025, line_group %in% LINES) |> mutate(line_group = factor(line_group))
fit_aov <- lm(log_recovery ~ line_group, data = d25)
kw <- kruskal.test(log_recovery ~ line_group, data = d25)
pw <- pairwise.t.test(d25$log_recovery, d25$line_group, p.adjust.method = "holm", pool.sd = FALSE)

# ---- 3. Hybrid work: mid-week premium 2025 vs 2019, same stations -------------------------
mw <- ss |> filter(in_recovery_set == 1, !is.na(midweek_premium_2019), !is.na(midweek_premium_2025))
tt <- t.test(mw$midweek_premium_2025, mw$midweek_premium_2019, paired = TRUE)

tests <- bind_rows(
  tidy(anova(fit_aov)) |> filter(term == "line_group") |> mutate(test = "ANOVA, line groups, 2025"),
  tidy(kw) |> mutate(test = "Kruskal-Wallis, line groups, 2025"),
  tidy(tt) |> mutate(test = "Paired t-test, mid-week premium 2025 vs 2019")) |>
  select(test, statistic, any_of(c("df", "parameter")), p.value, everything())
write_csv(tests, file.path(OUT, "stats_tests.csv"))
write_csv(tidy(pw), file.path(OUT, "stats_pairwise_lines.csv"))

# ---- 4. Figures ----------------------------------------------------------------------------
p11 <- ci_year |>
  mutate(stat = recode(stat, aggregate = "All stations combined (weighted)", median = "Typical station (median)")) |>
  ggplot(aes(factor(year), estimate, colour = stat)) +
  geom_hline(yintercept = 1, linetype = "dashed", colour = "grey50") +
  geom_pointrange(aes(ymin = conf.low, ymax = conf.high), position = position_dodge(width = 0.4)) +
  scale_colour_manual(values = c("#DA291C", "grey35")) +
  scale_y_continuous(labels = percent, limits = c(0, 1.05), breaks = seq(0, 1, 0.2)) +
  labs(title = "Recovery reached about two-thirds of 2019 by Fall 2025",
       subtitle = "Weekday riders vs Fall 2019, 63 stations; bars = 95% bootstrap intervals",
       x = "Fall", y = "Recovery", colour = NULL)
save_fig(p11, "f11_recovery_ci")

p12 <- ci_line |> filter(stat == "aggregate") |>
  mutate(line_group = fct_reorder(line_group, estimate)) |>
  ggplot(aes(estimate, line_group, colour = line_group)) +
  geom_vline(xintercept = ci_year$estimate[ci_year$year == 2025 & ci_year$stat == "aggregate"],
             linetype = "dashed", colour = "grey50") +
  geom_pointrange(aes(xmin = conf.low, xmax = conf.high), size = 0.5) +
  scale_colour_manual(values = LINE_COLS, guide = "none") +
  scale_x_continuous(labels = percent) +
  labs(title = "The Red Line and downtown stations are furthest behind",
       subtitle = "Fall 2025 recovery by line group, 95% bootstrap intervals; dashed = all stations",
       x = "Recovery", y = NULL)
save_fig(p12, "f12_recovery_by_line_ci", h = 3)

# ---- 5. Checks -----------------------------------------------------------------------------
msg("Recovery CIs by fall"); print(ci_year |> mutate(across(where(is.double), \(x) round(x, 3))), n = Inf)
msg("Recovery CIs by line, 2025"); print(ci_line |> mutate(across(where(is.double), \(x) round(x, 3))))
msg("ANOVA"); print(anova(fit_aov))
msg("Kruskal-Wallis"); print(kw)
msg("Pairwise t-tests (Holm)"); print(pw)
msg("Paired t-test, mid-week premium"); print(tt)
msg("ANOVA residual check: QQ plot saved (check only, not for the report)")
png(file.path(FIG, "check_anova_qq.png"), width = 1200, height = 1200, res = 200)
qqnorm(resid(fit_aov)); qqline(resid(fit_aov)); invisible(dev.off())
msg("Shapiro-Wilk on ANOVA residuals"); print(shapiro.test(resid(fit_aov)))
dbDisconnect(con)
