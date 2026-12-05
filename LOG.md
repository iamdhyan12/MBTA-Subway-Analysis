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

**LAMP subway headways (`R/01_lamp.R`).** All 715 index days (7 falls plus Jun–Aug 2025) loaded in about 4 minutes. Each parquet file was deleted after loading.
- `station_day_rel`: 218,029 rows (station × line × direction × day), with `mode = "subway"`. "Added" (unscheduled) trips are counted in `n_added` but left out of `n_headways` and `n_long_gap`.
- `arrivals_2025`: 5.39M scheduled arrivals, Jun–Nov 2025 (0.77–1.02M per month), for ML4.
- Days not loaded (recorded in `load_log`):
  - Missing from the index: 2019-09-01 to 09-14.
  - Empty files: 2019-09-15, **2024-11-08 to 11-11 and 2024-11-20** (newly found; not in the old project's list), 2025-07-30, 07-31, 08-27, 09-11, 09-15, 11-26 and 11-27.

| Fall | Days with data | First day | Headways | Long-gap rate |
|---|---|---|---|---|
| 2019 | 76 | 09-16 | 1.97M | 0.195 |
| 2020 | 91 | 09-01 | 2.31M | 0.167 |
| 2021 | 91 | 09-01 | 2.25M | 0.172 |
| 2022 | 91 | 09-01 | 1.70M | 0.156 |
| 2023 | 91 | 09-01 | 2.03M | 0.176 |
| 2024 | 86 | 09-01 | 2.21M | 0.158 |
| 2025 | 87 | 09-01 | 2.52M | 0.157 |

These rates are raw. They are not yet restricted to complete station-days (Phase 2), so the 2019 figure is probably inflated by missing records.
- Issue: the final printout failed (`n = Inf` passed to `print`). Fixed and reran; no days were reloaded.

**GTFS (`R/01_gtfs.R`).** Loaded 7 feeds, the one in effect on Oct 15 each year (20191014, 20201014, 20211014, 20221013, 20231011, 20241014, 20251014).
- `gtfs_stops` (69,498 rows) and `gtfs_routes` (1,932 rows) are kept in full, bus included, for Stage 2.
- `gtfs_sched_headways`: 100,755 rows (subway line × direction × parent station × hour × day type). `n_departures` doubles as the scheduled count for the Phase 2 completeness check.
- 114–125 subway parent stations per year.
- Red Line at Park Street, weekday 8am: 4.3 min (2019), 4.8 (2021), 7.1 (2022), 11.0 (2023), 5.9 (2024), 4.5 (2025). The 2022–2023 cuts are the known service reductions.
- Issue: the first run used the Wednesday of the week of Oct 15. In 2021 and 2022 that date fell before the feed started, so there were no weekday trips. Changed to the first Wednesday, Saturday and Sunday on or after Oct 15, and reloaded all years.

**Result.** `data/02_db/transit.sqlite` is 736 MB. Raw files kept for Drive: gated entries zip (80 MB), monthly CSVs (<1 MB), GTFS zips (102 MB). A draft `data/00_README.md` is ready for the Drive upload (Option B: database plus small raw files, about 0.9 GB).

**Drive.** Shared folder created by Dhyan: https://drive.google.com/drive/folders/10l7GHk34-uy1tj_NdLL-At_WXl9zYG31. The link is in the README. Before upload, the database was switched from WAL to single-file mode (`PRAGMA journal_mode=DELETE`), so only `transit.sqlite` needs uploading.

**Next (Phase 2).** Completeness per station-day (observed ÷ scheduled departures), `gated_daily`, `gated_profile`, and the Multi-line group.
