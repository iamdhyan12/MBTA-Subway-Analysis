# Riding Back? Subway recovery and reliability in Boston, Fall 2019–2025

DS 5110 team project: Aryan Mehta, Chaman Kumar, Dhyan Patel, Nishi Patel, Priya Mehta.

Weekday MBTA subway ridership collapsed in 2020 and has not fully recovered. We measure recovery each fall from 2019 to 2025, ask whether it is linked to service reliability (long gaps between trains), and use machine learning to describe stations and predict demand and late trains. Stage 1 covers the subway; bus is added only if time allows.

## Repository
Code only. All data lives in the shared Google Drive folder: https://drive.google.com/drive/folders/10l7GHk34-uy1tj_NdLL-At_WXl9zYG31?usp=sharing

To use the data, download `02_db/transit.sqlite` into `data/02_db/` on your laptop and work on that local copy. Never open the database straight from the Drive folder.

| File | What it does |
|---|---|
| `R/utils.R` | Paths, download helper, load log, calendar (weekday and federal-holiday flags) |
| `R/01_ridership.R` | Gated station entries (Sep–Nov 2019–2025) and monthly ridership by line (2018–2026) |
| `R/01_lamp.R` | LAMP subway headways: station-day reliability for all falls, plus every arrival Jun–Nov 2025 |
| `R/01_gtfs.R` | One mid-October GTFS feed per year 2019–2025: stops, routes, scheduled subway headways on a typical fall day chosen per line (avoids shutdown days) |
| `R/02a_stations.R` | Station lookup: name, lines, line group (Multi-line for shared stations), baseline and GLX/Lechmere flags, location |
| `R/02b_gated.R` | Daily entries per station, partly reported days (`low_day`), weekday 30-minute profiles |
| `R/02c_reliability.R` | Completeness of the headway data (observed vs scheduled trains) per station-day |
| `R/03a_ridership.R` | Station × fall weekday riders and recovery vs Fall 2019; day-of-week detail |
| `R/03b_reliability.R` | Station × fall long-gap rate (complete days) and scheduled service |
| `R/03c_summaries.R` | Mid-week premium; system, line and station summaries; CSV export to `data/03_derived/` |
| `R/utils_plot.R` | Line colours, theme, figure save helper |
| `R/04a_eda_recovery.R` | Recovery charts (f01–f06) |
| `R/04b_eda_reliability.R` | Reliability charts (f07–f10) |
| `R/05a_recovery_stats.R` | Recovery CIs, line tests, mid-week premium test (f11–f12) |
| `R/05b_regression.R` | RQ1 regressions with station bootstrap and sensitivity checks (f13–f14b) |
| `R/06a_clusters.R` | ML1: PCA, choice of K, k-means and hierarchical check on 2019 rhythms (f15, f16, f19) |
| `R/06b_cluster_results.R` | ML1: type names, 2025 types, recovery by type (f17, f18, f20) |
| `R/07a_ridership_data.R` | ML2: station × weekday dataset 2023–2025, calendar flags, split, baseline |
| `R/07b_ridership_models.R` | ML2: baseline vs linear vs random forest, Nov 2025 test (f21–f24) |
| `R/08a_gap_data.R` | ML4: arrival sets Jun–Nov 2025, features, split (writes local `data/02_db/ml4_sets.rds`) |
| `R/08b_gap_models.R` | ML4: baseline vs logistic vs random forest for long gaps, Nov 2025 test (f25–f28) |
| `R/09a_scorecard.R` | Station scorecard: recovery, reliability, service, type, Nov surprise, gap risk; watch lists |
| `R/09b_scorecard_figs.R` | Scorecard figures (f29–f32) |
| `LOG.md` | What was done, when, and what came out |

## How to run
Requires R with `tidyverse`, `DBI`, `RSQLite`, `arrow`, `broom`, `cluster` and `ranger`. Run from the project root:

```sh
export DATA_DIR=data          # optional; where data/01_raw and data/02_db go
Rscript R/01_lamp.R           # longest (~715 daily files)
Rscript R/01_ridership.R
Rscript R/01_gtfs.R
# Phase 2 (in this order)
Rscript R/02a_stations.R
Rscript R/02b_gated.R
Rscript R/02c_reliability.R
# Phase 3 (in this order, under a minute in total)
Rscript R/03a_ridership.R
Rscript R/03b_reliability.R
Rscript R/03c_summaries.R
# Phase 4 (figures go to figs/)
Rscript R/04a_eda_recovery.R
Rscript R/04b_eda_reliability.R
# Phase 5 (needs broom; 05b takes ~2 min)
Rscript R/05a_recovery_stats.R
Rscript R/05b_regression.R
# Phase 6 (06a: set K from f15, then rerun)
Rscript R/06a_clusters.R
Rscript R/06b_cluster_results.R
# Phase 7 (needs ranger)
Rscript R/07a_ridership_data.R
Rscript R/07b_ridership_models.R
# Phase 8 (08b takes ~15 min)
Rscript R/08a_gap_data.R
Rscript R/08b_gap_models.R
# Phase 9
Rscript R/09a_scorecard.R
Rscript R/09b_scorecard_figs.R
```

Each script can be rerun safely: anything already loaded (recorded in the `load_log` table) is skipped. Every script ends by printing its checks.

## Database: `data/02_db/transit.sqlite`
| Table | One row per |
|---|---|
| `calendar` | Day, 2018–2026 (`is_weekday`, `is_holiday`, `is_fall`) |
| `gated_entries` | Station × line × 30-minute slot × day, Sep–Nov 2019–2025 |
| `ridership_monthly` | Subway line or All Bus × day type × month, 2018–2026 |
| `station_day_rel` | Station × line × direction × day: arrivals, headways, long gaps (`mode` column) |
| `arrivals_2025` | One scheduled train arrival, Jun–Nov 2025 (for ML4) |
| `gtfs_stops`, `gtfs_routes`, `gtfs_sched_headways` | Schedule lookups per feed year |
| `gtfs_rep_days` | The typical schedule day chosen per line × day type × year, with its trip count |
| `load_log` | What was loaded, with status `ok` / `empty` / `missing` |
| `stations` | Gated station: lines, `line_group`, `has_baseline`, `flag_glx`, `flag_relocated`, `in_recovery_set`, lat/lon |
| `gated_daily` | Station × day: entries, reported slots, `low_day` (partly reported or shut down) |
| `gated_daily_line` | Station × line × day: entries |
| `gated_profile` | Station × fall × 30-minute slot: weekday share of entries (for clustering) |
| `station_dir_day` | Station × line × direction × day: observed vs scheduled trains, headways, long gaps |
| `station_day` | Station × day: `completeness`, `is_complete` (≥ 90% of scheduled trains seen), `long_gap_rate` |
| `station_year` | Station × fall: riders, recovery, long-gap rate, scheduled service, mid-week premium |
| `station_year_dow` | Station × fall × weekday (Mon–Fri): riders and recovery vs the same weekday in 2019 |
| `line_year` | Line group × fall: weighted and median recovery, long-gap rate, service, mid-week premium |
| `system_year` | Fall: the same measures for the whole recovery set (63 stations) |
| `station_summary` | Station: 2019 and 2025 values, changes, recovery trend 2021–2025, location |
| `station_clusters_raw`, `cluster_centroids` | k-means cluster and PCA scores per station; 48-slot centroid per cluster |
| `station_clusters` | Station: `type_2019`, `type_2025`, `changed_type`, peak shares, recovery |
| `ml2_data` | Station × fall weekday 2023–2025: entries, calendar flags, `split`, `valid`, baseline |
| `scorecard_subway` | Recovery-set station: all measures, flags, quadrant, `reliability_watch`, `service_watch` |

Use `in_recovery_set = 1` for recovery, `low_day = 0` for ridership, and `is_complete = 1` for comparing reliability across years. The Phase 3 tables are also saved as CSV in `data/03_derived/` (on Drive in `03_derived/`); most EDA and statistics need only these. Phase 5 adds `stats_ci.csv`, `stats_tests.csv`, `stats_pairwise_lines.csv` and `stats_regression.csv`. Phase 6 adds `station_clusters.csv` and `ml1_*.csv`; Phase 7 adds `ml2_*.csv`; Phase 8 adds `ml4_*.csv`; Phase 9 adds `scorecard_subway.csv`, `watch_*.csv` and `scorecard_tests.csv`.

### Column guide: `station_year`
| Column | Meaning |
|---|---|
| `riders` | Mean entries per usable fall weekday |
| `n_days`, `n_low_days`, `enough_days` | Usable weekdays, left-out days, whether there are at least 30 usable weekdays |
| `riders_2019`, `recovery`, `log_recovery` | Fall 2019 baseline and recovery vs it |
| `long_gap_rate` | Long gaps ÷ headways on complete weekdays (needs ≥ 10 complete weekdays) |
| `long_gap_all` | Same on all weekdays (sensitivity check only) |
| `sched_trips`, `service_ratio` | Scheduled departures on the typical weekday; ratio to Fall 2019 |
| `sched_hw_peak_min` | Mean scheduled headway 7:00–8:59 (minutes) |
| `midweek_premium` | Tue–Thu riders ÷ Monday and Friday riders |

## Figures (`figs/`)
| File | Takeaway |
|---|---|
| `f01_monthly_index` | Ridership collapsed in April 2020; still below 2019 |
| `f02_recovery_by_fall` | About two-thirds of 2019 riders by Fall 2025 |
| `f03_recovery_by_line` | Red Line and downtown recovered least |
| `f04_recovery_by_weekday` | Mid-week days now recover most (hybrid work) |
| `f05_station_ranking` | Stations range from 46% (Davis) to 161% (WTC) |
| `f06_daily_rhythms` | Downtown peaks in the evening, residential in the morning |
| `f07_longgap_and_service` | Long gaps fell with service cuts, rose when service returned |
| `f08_longgap_by_hour` | Green has gaps all day; Red worst in the evening |
| `f09_recovery_vs_longgap` | No clear link in Fall 2025 (r = -0.12) |
| `f10_longgap_vs_headway` | Long gaps are rarer where trains run less often |
| `f11_recovery_ci` | Recovery by fall with 95% intervals |
| `f12_recovery_by_line_ci` | Red is furthest behind, Blue furthest ahead (2025) |
| `f13_regression_effects` | No clear link between long gaps and recovery |
| `f14_regression_residuals`, `f14b_regression_qq` | Regression checks |
| `f15_choose_k` | Elbow and silhouette: K = 3 |
| `f16_pca_loadings` | PC1 = morning vs evening peak |
| `f17_type_profiles` | Three station types; flatter peaks in 2025 |
| `f18_pca_types` | Stations by type on the PCA map |
| `f19_dendrogram` | Hierarchical check |
| `f20_recovery_by_type` | Types recovered about the same |
| `f21_ridership_test_days` | Models catch the Thanksgiving dip |
| `f22_ridership_wape` | Baseline beats both models overall |
| `f23_ridership_station_error` | Worst: GLX stations and shutdowns |
| `f24_ridership_importance` | Station identity matters most |
| `f25_gap_roc` | Both models beat the baseline (AUC 0.71 vs 0.63) |
| `f26_gap_precision_recall` | Precise only for the riskiest arrivals |
| `f27_gap_importance` | Scheduled headway matters most |
| `f28_gap_calibration` | Forest probabilities are close to honest |
| `f29_recovery_vs_risk` | Central Red Line and downtown: low recovery, high gap risk |
| `f30_riders_lost` | Most missing riders are at big downtown and Red Line stations |
| `f31_scorecard_map` | Map of the scorecard quadrants |
| `f32_scorecard_pca` | Gap risk goes with fewer trains; recovery is separate |

## Data sources
- Gated Station Entries: MBTA portal item `7859894afb5641ce91a2bb03599fdf5b`
- Monthly Ridership by Mode and Line: items `2048258a18354256a650d41f8fe4532c` and archive `a2d15ddd86b34867a31cd4b8e0a83932`
- LAMP Subway On-Time Performance: https://performancedata.mbta.com/lamp/subway-on-time-performance-v1/index.csv
- GTFS archive: https://cdn.mbta.com/archive/archived_feeds.txt

Key definitions (fall, weekday, recovery, long gap) are in the project plan, Section 4.
