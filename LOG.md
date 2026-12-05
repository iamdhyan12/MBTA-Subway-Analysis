# Work log

## 2026-12-05 — Phase 1 (download and load, subway)

**Setup.** Started the repo in `/Users/dhyan/ds5100`. Reused the logic of the old team scripts (`01_download_ridership.R`, `01_download_reliability.R`, `01_download_gtfs.R` on the `main` branch of Transit-Analysis), cut down to the subway and extended to every fall 2019–2025. Kept it to 4 R files.

**Ridership (`R/01_ridership.R`).**
- `calendar`: every day 2018–2026. Each fall has 61 weekdays, after removing Labor Day, Columbus Day, Veterans Day and Thanksgiving.
- `gated_entries`: Sep–Nov of each year, 1.86M rows. All 61 weekdays are present every year.

| Fall | Stations | Avg weekday entries | vs 2019 |
|---|---|---|---|
| 2019 | 64 | 503,568 | 1.00 |
| 2020 | 62 | 120,831 | 0.24 |
| 2021 | 62 | 236,883 | 0.47 |
| 2022 | 64 | 259,785 | 0.52 |
| 2023 | 64 | 266,572 | 0.53 |
| 2024 | 71 | 277,293 | 0.55 |
| 2025 | 71 | 320,252 | 0.64 |

The station count rises in 2024 because the Green Line Extension stations appear. The 2025 ratio uses all 71 stations, so the like-for-like station recovery is computed in Phase 3.

- `ridership_monthly`: the subway lines plus All Bus, 2018–2026. `Heavy Rail` and `Light Rail` were dropped because they are sums of the lines. All Bus for 2024-07 is flagged as a known source anomaly.
- Issue: the first run stopped with "database is locked" while the LAMP script was writing at the same time. I added a busy timeout and reran; the script skipped the years already loaded.
