# Riding Back? Subway Recovery, Reliability and Rider Patterns in Boston, Fall 2019–2025

**DS 5110: Essentials of Data Science** · Khoury College of Computer Sciences, Northeastern University

**Team:** Aryan Mehta, Chaman Kumar, Dhyan Patel, Nishi Patel, Priya Mehta


---

## Abstract

Boston's subway ridership remains below pre-pandemic levels despite several years of recovery. We integrated four public MBTA datasets to examine weekday demand, service reliability and station usage across seven fall seasons. By Fall 2025, comparable gated locations had regained 64% of their 2019 entries (95% confidence interval: 61–66%), with the Red Line recovering least among rail line groups. Statistical models found no robust association between long train gaps and recovery; stations retaining more scheduled service tended to recover more, although the within-station association was inconclusive. Clustering identified three distinct daily usage patterns without statistically significant differences in recovery. Daily ridership forecasts were most accurate using recent historical averages, whereas machine learning improved prediction of unusually long train gaps. A station scorecard integrates these findings to identify locations warranting further investigation.

---

## Results at a glance

| Question | Answer |
|---|---|
| How much weekday ridership came back? | **64%** of Fall 2019 by Fall 2025 (95% CI 61–66%), across 63 gated stations |
| Which line lags? | **Red Line, 59%** (Blue Line highest at 74%; ANOVA p < 0.001) |
| Do long gaps between trains explain weak recovery? | **No robust link.** Within a station: +2% per +10 pts of long gaps (CI −7% to +13%) |
| What does go with recovery? | **Scheduled service:** +5% recovery per +10 pts of trains vs 2019 (pooled model) |
| Did hybrid work change the week? | **Yes.** Wednesday at 67% of 2019 vs Monday 62% and Friday 61% |
| Are there distinct station types? | **Three:** residential, mixed and downtown, but they recovered about the same |
| Can we forecast daily riders? | A **simple recent average wins** (11.0% error); models only help around holidays |
| Can we predict long gaps in advance? | **Moderately:** ROC-AUC 0.71 vs 0.63 for each station's historical rate |
| Where are the missing riders? | **A few big stations:** Downtown Crossing, South Station, Park Street, central Red Line |

![Recovery by fall with 95% intervals](figs/f11_recovery_ci.png)

![Weekday riders lost by station](figs/f30_riders_lost.png)

---

## 1. Motivation and questions

Weekday ridership on the MBTA subway fell by over 90% in April 2020. Five years later it is still well below 2019. In the same period, riders faced service cuts, slow zones and line shutdowns, and many office workers moved to hybrid schedules. Planners need to know **where riders have not come back, and whether poor service is part of the reason.**

We asked three questions:

1. **Recovery and reliability:** how much did weekday subway ridership recover each fall from 2019 to 2025, and do stations with more long gaps between trains recover less?
2. **Machine learning on station behaviour:**
   - *Station types:* what kinds of stations exist, based on when people use them during the day?
   - *Daily forecasts:* can daily station entries be predicted from the calendar?
   - *Long-gap risk:* can an unusually long wait for a train be predicted in advance?
3. **Prioritisation:** putting it all together, which stations most need attention?

**Key definitions**
- **Recovery** = a station's mean weekday entries in a given fall ÷ its mean in Fall 2019.
- **Long gap** = a train arriving more than **1.5 ×** its scheduled headway after the previous one. The **long-gap rate** is the share of arrivals that are long gaps.
- **Fall** = September 1 to November 30. **Weekday** = Monday to Friday, excluding federal holidays (61 per fall).

---

## 2. Data

Four public MBTA sources, loaded with R into one SQLite database.

| Source | What it gives us | Period used | Link |
|---|---|---|---|
| **Gated Station Entries** | Faregate taps per station, line and 30-minute slot | Sep–Nov, 2019–2025 (1.86M rows) | [MBTA Open Data](https://mbta-massdot.opendata.arcgis.com/datasets/7859894afb5641ce91a2bb03599fdf5b) |
| **LAMP Subway On-Time Performance** | Every train arrival with actual and scheduled headway | Sep–Nov 2019–2025 + Jun–Aug 2025 (715 daily files, 5.4M arrivals in 2025) | [MBTA Performance Data](https://performancedata.mbta.com/) |
| **GTFS Schedule Archive** | Stops, lines, timetables; links IDs across sources | One mid-October feed per year, 2019–2025 | [Archived feeds](https://cdn.mbta.com/archive/archived_feeds.txt) |
| **Monthly Ridership by Mode and Line** | Average weekday riders per line per month | 2018–2026 | [MBTA Open Data](https://mbta-massdot.opendata.arcgis.com/datasets/2048258a18354256a650d41f8fe4532c) |

**Why only the subway, and only the fall?**
- The subway is the only mode with **daily station-level counts and train-level reliability back to 2019**. Bus ridership is published only as seasonal averages, bus arrival data starts in 2020, and the 2024 bus network redesign changed most routes. Bus is our main next step (see [Future work](#7-limitations-and-future-work)).
- Comparing the **same September–November weeks** every year cancels seasonal effects. Fall is the most typical commuting season, and it avoids most summer shutdowns.

**Where the data lives.** Raw files and the database are too large for GitHub, so they are on [Google Drive](https://drive.google.com/drive/folders/10l7GHk34-uy1tj_NdLL-At_WXl9zYG31?usp=sharing). The `R/01_*` scripts can also download everything from the MBTA from scratch.

---

## 3. Pipeline

```mermaid
flowchart LR
    A["<b>1. Download</b><br/>gated entries, LAMP,<br/>GTFS, monthly"] --> B["<b>2. Clean & link</b><br/>SQLite, station IDs,<br/>shutdown & completeness flags"]
    B --> C["<b>3. Measures</b><br/>recovery, long-gap rate,<br/>scheduled service"]
    C --> D["<b>4. Explore</b><br/>EDA figures"]
    C --> E["<b>5. Statistics</b><br/>CIs, ANOVA,<br/>regressions"]
    C --> F["<b>6–8. Machine learning</b><br/>station types, daily forecasts,<br/>long-gap risk"]
    E --> G["<b>9. Scorecard</b><br/>watch lists"]
    F --> G
```

| Step | Scripts | What happens |
|---|---|---|
| 1. Download | `01_ridership.R`, `01_lamp.R`, `01_gtfs.R` | Downloads and loads each source; large files are summarised to station-day counts as they load |
| 2. Clean & link | `02a_stations.R`, `02b_gated.R`, `02c_reliability.R` | One station table; shutdown and partial days flagged; observed vs scheduled trains per station-day |
| 3. Measures | `03a`–`03c` | Recovery, long-gap rate, scheduled service and mid-week premium per station and fall |
| 4. Explore | `04a`, `04b` | Recovery and reliability charts |
| 5. Statistics | `05a`, `05b` | Confidence intervals, line tests, recovery regressions |
| 6. Station types | `06a`, `06b` | PCA, k-means, hierarchical check |
| 7. Daily forecasts | `07a`, `07b` | Baseline vs linear regression vs random forest |
| 8. Long-gap risk | `08a`, `08b` | Baseline vs logistic regression vs random forest |
| 9. Scorecard | `09a`, `09b` | One row per station; reliability and service watch lists |

---

## 4. Data cleaning

The main cleaning rules, all fixed before any test was run:

- **Shutdown and partial days removed.** A station-day with under 25% of its usual entries, or half its usual reporting slots, is left out, so a closed station doesn't count as lost riders (e.g. the September 2022 Orange Line shutdown).
- **Comparable stations only.** Recovery uses the **63 stations** with a Fall 2019 baseline and at least 30 usable weekdays per fall. Green Line Extension stations (opened 2022) and the relocated Lechmere station are excluded.
- **Complete days only for reliability.** The 2019 LAMP files miss more trains, which would create fake long gaps. Long-gap rates use station-days where at least 90% of scheduled trains were observed.
- **A typical schedule day per line.** Scheduled trains come from the most typical fall day for each line, which avoids October shutdown days in 2023 and 2024.
- **Implausible headways removed:** a ratio above 10 or a gap over 3 hours (about 0.1% per year).
- **Stations as the unit, not days.** Days at one station are not independent, so all inference is at station or station-year level.

---

## 5. Methods

**Statistics** (`05a`, `05b`)
- Recovery confidence intervals by **bootstrapping stations** (2,000 resamples).
- Line differences: **one-way ANOVA** on log recovery, **Kruskal-Wallis** as a check, **pairwise t-tests with Holm** correction.
- Hybrid work: **paired t-test** of each station's mid-week premium (Tue–Thu ÷ Mon & Fri), 2025 vs 2019.
- Reliability: two **linear regressions** of log recovery on long-gap rate, log scheduled headway, scheduled service, line and year (356 station-years, 61 stations).
  - *Pooled model:* compares stations with each other.
  - *Within-station model:* replaces line with a station effect, so each station is compared only with itself across years.
  - Uncertainty from a **whole-station bootstrap** (1,000 resamples); Holm correction on the three key terms; sensitivity checks with all days, without 2020 and without 2022.

**Machine learning**

| Task | Data | Models | Evaluation |
|---|---|---|---|
| **Station types** | Each station's Fall 2019 share of weekday entries in 48 half-hour slots | PCA, k-means (K by elbow + silhouette), hierarchical clustering as a check | Cluster agreement; ANOVA on recovery by type |
| **Daily forecasts** | 12,297 station-days, Falls 2023–2025 | Recent weekday mean (baseline), linear regression, random forest | Trained through Oct 2025, tested once on Nov 2025; WAPE |
| **Long-gap risk** | 5.38M arrivals, Jun–Nov 2025 | Historical-rate baseline, logistic regression, random forest (with and without downsampling) | Trained Jun–Oct 10, validated Oct 11–31, tested once on Nov 2025; ROC-AUC, PR-AUC, precision, recall |

Long gaps are only 15.5% of arrivals, so predicting "never late" would be 84.5% accurate and useless. That's why we report ROC-AUC and PR-AUC, not accuracy.

---

## 6. Results

### Recovery is uneven, and the Red Line lags

Aggregate recovery rose from 24% in 2020 to 48% in 2021, 54% in 2023 and **64% in 2025**. Lines differ significantly: the Red Line recovered least (59%) and the Blue Line most (74%).

![Fall 2025 recovery by line with 95% intervals](figs/f12_recovery_by_line_ci.png)

### Long gaps don't explain weak recovery; scheduled service matters more

Within a station, years with more long gaps did **not** have lower recovery (+2% per +10 pts, CI −7% to +13%, Holm p = 0.61). The pooled model even gave a positive sign (+11%), which disappeared in sensitivity checks. Stations that kept more scheduled trains recovered more (+5% per +10 pts, p < 0.001), though this was inconclusive within stations.

![Regression effects on recovery](figs/f13_regression_effects.png)

### Riders now favour the middle of the week

Since 2022, Tuesday to Thursday recover more than Monday and Friday. Each station's mid-week premium rose by 0.068 on average (p < 0.001), at 57 of 63 stations. This is consistent with hybrid work, although the data can't identify work arrangements directly.

![Recovery by weekday, Falls 2021-2025](figs/f04_recovery_by_weekday.png)

### Three station types, similar recovery

Clustering found three clear daily rhythms: **residential** (26 stations, morning peak), **mixed** (18, all-day) and **downtown** (20, evening peak). K = 3 was preferred by the silhouette score (0.39 vs 0.31), and hierarchical clustering agreed on 84% of stations. Their median recovery (63%, 66%, 69%) did not differ significantly (p = 0.08). Every type had a flatter daily peak in 2025.

![Daily rhythm of the three station types](figs/f17_type_profiles.png)

### Prediction: simple baselines are hard to beat

| Daily entries model | WAPE (Nov 2025) | Ordinary days | Holiday-adjacent days |
|---|---|---|---|
| Recent weekday mean (baseline) | **11.0%** | **8.3%** | 21.8% |
| Linear regression | 12.1% | 10.1% | 20.3% |
| Random forest | 13.1% | 13.0% | **13.4%** |

| Long-gap model | ROC-AUC (95% CI) | PR-AUC | Precision | Recall |
|---|---|---|---|---|
| Historical rate (baseline) | 0.63 (0.62–0.64) | 0.23 | 0.22 | 0.57 |
| Logistic regression | 0.70 (0.68–0.72) | **0.38** | 0.30 | 0.48 |
| Random forest | **0.71** (0.69–0.72) | **0.38** | 0.28 | 0.54 |

- **Daily forecasts:** last month's average beat both models overall. The forest only helped around Thanksgiving; on ordinary days it under-predicted, because trees can't extend growth beyond the training range.
- **Long gaps:** both models clearly beat the baseline. Flagging 30% of arrivals catches 54% of long gaps. Scheduled headway is the strongest predictor.

![Daily entry forecasts, November 2025](figs/f21_ridership_test_days.png)

![Long-gap ROC curves](figs/f25_gap_roc.png)

### Scorecard: where to look first

Most missing riders are at a few large stations. Downtown Crossing (11,956 weekday entries lost), South Station (10,999), Park Street (7,675) and the central Red Line from Kendall/MIT to Alewife combine below-median recovery with above-median predicted gap risk (**reliability watch list**). Six stations combine low recovery with fewer than 95% of 2019 trains (**service watch list**): Park Street, Ashmont, Kenmore, Arlington, Riverside and Symphony. **Park Street is the only station on both lists.**

**What this means for planners**
1. Focus on the few large stations where most riders are missing; absolute losses matter more than percentages.
2. Restoring train frequency looks like a more promising lever than reducing gaps alone.
3. Plan service around mid-week peaks and flatter daily rhythms.

All 32 figures are in [`figs/`](figs/), numbered by phase (f01–f10 exploration, f11–f14 statistics, f15–f20 station types, f21–f24 daily forecasts, f25–f28 long-gap risk, f29–f32 scorecard).

---

## 7. Limitations and future work

**Limitations**
- All results are **associations, not causes**; fewer riders can also lead to service changes.
- **Subway only.** Bus, commuter rail and ungated Green Line surface stops are not in the recovery analysis.
- Scheduled service comes from **one typical schedule day per line per year**, so completeness is approximate.
- Each prediction model was tested on **one month** (November 2025).
- Recovery leaves out shutdown days, so it reflects normal operations rather than total demand.

**Future work**
- **Add the bus network.** The pipeline already carries a `mode` column, so bus can be added as new rows. This needs route matching across the 2024 redesign, bus reliability from 2020 onward, and a bus crowding model using passenger loads.
- Predict each station's **change from its recent level**, so forecasting trees don't have to extrapolate growth.
- Test on more months, and add **real-time incident, weather and event data**.

---

## 8. Reproducing the analysis

**Requirements:** R (4.x) with `tidyverse`, `lubridate`, `DBI`, `RSQLite`, `arrow`, `scales`, `broom`, `cluster`, `ranger`.

```r
install.packages(c("tidyverse", "lubridate", "DBI", "RSQLite", "arrow", "scales", "broom", "cluster", "ranger"))
```

**Option A: start from the shared database (fast).**
Download `02_db/transit.sqlite` from [Google Drive](https://drive.google.com/drive/folders/10l7GHk34-uy1tj_NdLL-At_WXl9zYG31?usp=sharing) into `data/02_db/`, then run Steps 3–9 below.

**Option B: build everything from the MBTA (slow, several hours).** Run all steps.

Run from the project root, in order:

```sh
# Step 1: download and load (01_lamp.R is the longest)
Rscript R/01_lamp.R
Rscript R/01_ridership.R
Rscript R/01_gtfs.R
# Step 2: clean and link
Rscript R/02a_stations.R
Rscript R/02b_gated.R
Rscript R/02c_reliability.R
# Step 3: measures (writes CSVs to data/03_derived/)
Rscript R/03a_ridership.R
Rscript R/03b_reliability.R
Rscript R/03c_summaries.R
# Steps 4-9: analysis and figures (written to figs/)
Rscript R/04a_eda_recovery.R
Rscript R/04b_eda_reliability.R
Rscript R/05a_recovery_stats.R
Rscript R/05b_regression.R      # ~2 min
Rscript R/06a_clusters.R        # K = 3, chosen from f15
Rscript R/06b_cluster_results.R
Rscript R/07a_ridership_data.R
Rscript R/07b_ridership_models.R
Rscript R/08a_gap_data.R
Rscript R/08b_gap_models.R      # ~15 min
Rscript R/09a_scorecard.R
Rscript R/09b_scorecard_figs.R
```

- Every script can be rerun safely: anything already loaded is skipped (tracked in a `load_log` table).
- Random steps use `set.seed(5110)`.
- Each script ends by printing its own checks. [`LOG.md`](LOG.md) records what each phase produced and every issue fixed.
- Set `DATA_DIR` to change where data is stored (default `data/`).

### Database tables (`data/02_db/transit.sqlite`)

| Group | Tables |
|---|---|
| **Loaded sources** | `gated_entries` (faregate taps), `station_day_rel` (train headways per station-day), `arrivals_2025` (every train arrival, Jun–Nov 2025), `ridership_monthly`, `gtfs_stops`, `gtfs_routes`, `gtfs_sched_headways`, `gtfs_rep_days` |
| **Helpers** | `calendar` (weekdays and holidays), `load_log` (what has been loaded) |
| **Cleaned** | `stations` (one row per gated station), `gated_daily`, `gated_daily_line`, `gated_profile` (daily rhythms), `station_dir_day`, `station_day` (completeness) |
| **Measures** | `station_year` (main analysis table), `station_year_dow`, `line_year`, `system_year`, `station_summary` |
| **Models** | `station_clusters`, `station_clusters_raw`, `cluster_centroids`, `ml2_data` |
| **Scorecard** | `scorecard_subway` |

Small results tables (recovery, statistics, model metrics, scorecard) are also exported as CSV to `data/03_derived/` and shared on Drive.

### Repository structure

```
├── R/              # all analysis scripts, numbered in run order
│   ├── utils.R         # paths, download helper, calendar, database helpers
│   └── utils_plot.R    # MBTA line colours, theme, figure saving
├── figs/           # all figures (f01–f32)
├── LOG.md          # work log: decisions, checks and results per phase
└── README.md
```

`data/` is git-ignored; see [Data](#2-data).

---

## Team

Aryan Mehta · Chaman Kumar · Dhyan Patel · Nishi Patel · Priya Mehta

Each member's contributions are listed in the Statement of Contributions in the final report.

## References

- Massachusetts Bay Transportation Authority. *Gated Station Entries; Monthly Ridership by Mode and Line.* MBTA Open Data Portal. https://mbta-massdot.opendata.arcgis.com/
- Massachusetts Bay Transportation Authority. *LAMP subway on-time performance (v1).* https://performancedata.mbta.com/
- Massachusetts Bay Transportation Authority. *GTFS archived feeds.* https://cdn.mbta.com/archive/archived_feeds.txt
- James, G., Witten, D., Hastie, T., Tibshirani, R. *An Introduction to Statistical Learning with Applications in R*, 2nd ed. Springer, 2021.
- Bruce, P., Bruce, A., Gedeck, P. *Practical Statistics for Data Scientists*, 2nd ed. O'Reilly, 2020.
- Wright, M. N., Ziegler, A. ranger: A fast implementation of random forests. *Journal of Statistical Software* 77(1), 2017.
