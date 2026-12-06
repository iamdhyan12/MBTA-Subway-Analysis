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

## 2026-12-05 — Phase 2 (analysis tables, subway)

Followed `phase2_instructions.md`. There are 3 new scripts (`R/02a_stations.R`, `R/02b_gated.R`, `R/02c_reliability.R`) and 2 helpers in `R/utils.R` (`run_sql`, `db_finalize`).

**Step 1: Phase 1 fixes.**
- **Implausible headways.** `R/01_lamp.R` now leaves out headways with ratio > 10 or a gap > 3 h, and counts them in `n_impl`. LAMP was reloaded: the same 715 days, and the same missing and empty days. Implausible headways are a small share every year: 0.11% (2019), 0.10, 0.09, 0.09, 0.16, 0.09, 0.12% (2025). Long-gap rates dropped slightly, for example 2019 went from 0.1952 to 0.1944.
- **Missing station IDs (found in a pre-check).** In GSE 2022–2024, the six GLX stations and the Mattapan Line have a NULL `stop_id` (36,289 rows). This is why GLX seemed to appear only from 2024. `R/01_ridership.R` now fills the ID from the same station name in other years, and 0 rows are left without one. Stations per fall are now 64, 62, 62, **69, 71, 71**, 71 (before: 64, 62, 62, 64, 64, 71, 71). Average weekday entries are unchanged.

**Step 2: `stations` (71 rows).**
- By line group: Red 19, Orange 16, Green 16, Blue 10, Multi-line 7, Silver 2, Mattapan 1.
- 64 stations have a 2019 baseline. Flags: 6 GLX, 1 relocated (Lechmere). **Recovery set: 63 stations.** Missing location: 0. `place-matt` is the gated data's single entry for the whole Mattapan Line; it takes the location of Mattapan station in GTFS.
- Multi-line stations: Downtown Crossing (Orange/Red), Government Center (Blue/Green), Haymarket (Green/Orange), North Station (Green/Orange), Park Street (Green/Red), South Station (Red/Silver), State (Blue/Orange).
- Gated stations with no LAMP data: Courthouse and World Trade Center (Silver Line, which is a bus). They stay in the ridership analysis but have no reliability numbers.
- Stations missing from some falls:
  - GLX stations, before they opened. Union Square opened in Mar 2022. The Medford branch (Ball Sq, Magoun, Medford/Tufts) opened in Dec 2022, and its 2022 fall rows are 1–2 stray days. East Somerville and Gilman have gated data only from 2023.
  - Lechmere and Science Park in 2020–2021, closed for GLX construction.
  - The Mattapan Line in 2019–2021: no gated data in those years.
- LAMP has 63 stations with no gate data (Green Line surface stops), plus 4 odd child-stop IDs with no GTFS schedule (`70207`, `71199`, `Union Square-01/02`). None of them is gated.

**Step 3: `gated_daily` (41,884), `gated_daily_line` (46,295), `gated_profile` (22,048).**
- Average weekday entries match Phase 1 exactly (503,568 in 2019, 320,252 in 2025). The line split adds back with a difference of 0.
- Profile shares add up to 1 for every station-year. Park Street 2019 peaks at 17:00 (10.4% of the day), the downtown evening peak.
- Low days by fall: 4, 3, 1, **191, 117, 221**, 46. Most of them are **shutdowns, not reporting gaps**:
  - Orange Line, Sep 1–16, 2022 (150 days across 16 stations)
  - Red Line diversions in Oct 2023 and across Fall 2024
  - Orange Line, Oct 8–Nov 1, 2024
  - Green Line closures

  Flagging them stops them from counting as lost riders.
- The three GLX Medford-branch profiles for 2022 rest on a single day, so ML1 should require a minimum number of days per profile.
- Fix: `year` came back as REAL after the round trip through R, so it is now cast to integer.

**Step 4: `station_dir_day` (173,347), `station_day` (83,103).**
- **Fix: added trips now count as observed trains.** The instructions used observed = arrivals − added. That gave a mean completeness of only 0.62–0.72, with Red Line northbound at 0.60 everywhere. On 2025-10-15 at Park Street, LAMP tagged 75 of 210 northbound Red Line trains as `ADDED`. These are real trains LAMP could not match to a scheduled trip, so they now count as observed. They stay excluded from the long-gap counts.
- **Fix: a typical schedule day per line (`R/01_gtfs.R`).**
  - **The problem.** The single October schedule day fell inside a shutdown in 2023 (Red Line, Mattapan) and in 2024 (Orange Line; seven stations had no service that day). Those station-days could never count as complete: 257 gated station-days in 2023 and 357 in 2024. That removed whole lines from those years.
  - **What I changed.** For each line and day type, the candidates are every Wednesday, Saturday and Sunday in Sep–Nov that falls inside the feed's calendar and is not a holiday. The script picks the candidate whose subway trip count is closest to that line's median over the candidates, and breaks ties by nearness to Oct 15. The choice is stored in `gtfs_rep_days` and in `gtfs_sched_headways.rep_date`.
  - **Candidates.** Each line has 6–8 candidate days per year, so the warning for fewer than 4 never fired.
  - **Weekday days chosen:** 2023 Red and Mattapan moved to 2023-10-11, before the diversion. 2024 Orange moved to 2024-10-23 (330 trips, against 250 in 2023 and 422 in 2025).
- **Result.** Gated station-days that can never be complete: 2023 went from 257 to **2**, and 2024 from 357 to **0**. Fall weekday results:

| Fall | Mean completeness | Share complete | Long-gap rate, all days | Long-gap rate, complete days |
|---|---|---|---|---|
| 2019 | 0.909 | 0.628 | 0.2024 | 0.1753 |
| 2020 | 0.925 | 0.716 | 0.1754 | 0.1454 |
| 2021 | 0.918 | 0.646 | 0.1721 | 0.1349 |
| 2022 | 0.935 | 0.635 | 0.1590 | 0.1285 |
| 2023 | 0.919 | 0.650 | 0.1785 | 0.1314 |
| 2024 | 0.960 | 0.827 | 0.1638 | 0.1601 |
| 2025 | 0.988 | 0.882 | 0.1608 | 0.1559 |

- 2019 completeness is the lowest, as expected. Complete fall-weekday station-days at gated stations, by year: 2583, 3240, 3129, 2208, **3192, 3092**, 3436. 2023 and 2024 went up from 2942 and 2982.
- **Shutdown days now show low completeness and stay incomplete.** Example: Back Bay is at about 0.73 on Orange Line segment-shutdown days in Oct 2024 (Oct 8–18, Oct 28–Nov 1) and 0.92–1.00 on normal days. Its entries stayed normal, so `low_day = 0` is correct.
- **Fall weekdays with completeness < 0.3 at gated stations:** in 2023–2025, every one is either flagged as `low_day` or has no gated entries that day. In both cases it doesn't count as lost riders.
  - Not flagged: 2021-09-28 at Andrew, Broadway and South Station (completeness about 0.25; entries low but above the low-day threshold). This looks like a one-day Red Line disruption, and it is left as is.
- **Remaining cases.**
  - Science Park in 2021: 47 unscheduled days, because trains ran through while the station was closed. It has no gated data that year.
  - Completeness > 1.2: 67–410 station-days per fall, mostly Green Line. These count as complete.
  - Green Line surface stops show about half of the scheduled trains, a gap in LAMP's surface data. None of them is gated.

**Step 5.** Ran `VACUUM` and `db_finalize()`. `transit.sqlite` is **770 MB**, one file with no `-wal`. Updated the README and the draft Drive `00_README.md`. The database still has to be re-uploaded to Drive.
