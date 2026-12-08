# Work log

## Phase 1: download and load (2026-12-05)

- Loaded 4 sources into `transit.sqlite` (736 MB). Reused old team scripts, cut to subway.
- Gated entries: Sep–Nov 2019–2025, 1.86M rows. All 61 weekdays present each fall.
- Monthly ridership: subway lines + All Bus, 2018–2026. Dropped Heavy/Light Rail (they're sums).
- LAMP: 715 days loaded.
  - Missing: 2019-09-01 to 09-14.
  - Empty files: 2019-09-15, 2024-11-08 to 11-11, 2024-11-20, and 2025-07-30, 07-31, 08-27, 09-11, 09-15, 11-26, 11-27.
- `arrivals_2025`: 5.4M train arrivals, Jun–Nov 2025 (for ML4).
- GTFS: 7 feeds, one per year (in effect on Oct 15).
- Fixed:
  - DB lock when two scripts ran at once.
  - 2021/2022 schedule day fell before the feed started.
- Drive: https://drive.google.com/drive/folders/10l7GHk34-uy1tj_NdLL-At_WXl9zYG31

## Phase 2: analysis tables (2026-12-05)

- New tables: `stations`, `gated_daily`, `gated_daily_line`, `gated_profile`, `station_dir_day`, `station_day`.
- Stations: 71 total, 63 in the recovery set, 6 GLX, 7 Multi-line.
  - Courthouse and WTC (Silver Line) have no LAMP data.
  - Lechmere and Science Park were closed 2020–2021.
- Low days: 2022–2024 have many. They're real shutdowns (Orange Sep 2022, Red 2023–24, Orange Oct 2024). Flagged so they don't count as lost riders.
- Fixed:
  - Dropped implausible headways (ratio > 10 or gap > 3 h), about 0.1% per year.
  - GLX and Mattapan had a blank `stop_id` in 2022–2024 (36k rows). Filled it from the station name.
  - "Added" trains now count as observed trains. Before, Red Line northbound looked only 60% complete.
  - Schedule day is now picked per line (closest to the median). The old Oct day hit shutdowns in 2023 (Red, Mattapan) and 2024 (Orange). Never-complete station-days went from 257 to 2 (2023) and 357 to 0 (2024).
- Completeness: 0.91 in 2019, 0.99 in 2025.
- Long-gap rate on complete days: 17.5% (2019) → 15.6% (2025).
- Note: 2021-09-28 Red Line disruption at Andrew, Broadway and South Station isn't flagged. Left as is.

## Phase 3: measures (2026-12-05)

Rules, fixed before computing:
- Weekdays with `low_day = 0`; at least 30 of 61 for a recovery value.
- Recovery = fall-Y riders ÷ Fall 2019 riders, same station. 63 stations.
- Long-gap rate on complete days only, at least 10 days.
- System and line recovery are ridership-weighted, with the median alongside.

| Fall | Recovery | Median | Long-gap | Service vs 2019 |
|---|---|---|---|---|
| 2019 | 1.00 | 1.00 | 0.164 | 1.00 |
| 2020 | 0.24 | 0.25 | 0.127 | 0.98 |
| 2021 | 0.48 | 0.51 | 0.121 | 0.95 |
| 2022 | 0.53 | 0.53 | 0.116 | 0.74 |
| 2023 | 0.54 | 0.56 | 0.106 | 0.78 |
| 2024 | 0.57 | 0.57 | 0.155 | 0.98 |
| 2025 | 0.64 | 0.65 | 0.154 | 1.05 |

- 2025 by line: Red 0.59, Multi-line 0.60, Green 0.66, Orange 0.67, Blue 0.74.
- Weekdays, 2025: Wed 0.67, Mon 0.62, Fri 0.61. Mid-week premium rose at 57 of 63 stations.
- Stalled since 2021: Kenmore, Sullivan Sq, Ashmont, Davis (0.46, the lowest), Fields Corner.
- Outlier: WTC at 1.61 (Seaport growth).
- Long-gap rate vs scheduled headway: r = −0.45. Phase 5 must control for headway and service.
- 2022: 36% of trains are "added" (23–30% in other years). Treat 2022 reliability with care.
- Monthly cross-check: agrees, except MBTA's Green Line figure for 2023 (dips 25%, then jumps). Our gated numbers are flat there.
- Output: 5 CSVs in `data/03_derived/` (316 KB).

## Phase 4: EDA (2026-12-05)

- 10 figures in `figs/` (f01–f10). Titles changed to match what the charts show.
- f01: drop in April 2020. Orange dip Sep 2022 = shutdown. Green dips 2023–24 look like a source issue.
- f02: 64% overall by 2025. WTC (161%) is the only high outlier.
- f03: Red 59% and Multi-line 60% lowest; Blue 74% highest (subway).
- f04: mid-week leads only from 2022. In 2021 Friday was highest. 2025: Wed 67%, Mon 62%, Fri 61%.
- f06: Davis peaks at 8am, Park St at 5pm. Peaks are flatter in 2025.
- f07: Orange, Blue and Multi-line gaps fell in the 2022–23 cuts. Red and Green don't fit as cleanly.
- f08: Green 20%+ all day. Red worst at 7pm (23%). Blue spike at 11am.
- f09: no clear link in 2025 (r = −0.12, p = 0.35).
- f10: clear downward slope (r = −0.43).
- Correlations (station-years 2020–25): no pair above 0.7. Highest: headway vs service ratio (−0.54), headway vs long gaps (−0.43). OK for Phase 5.
- Fixed: line names ("Red Line") didn't match the colour keys ("Red"). Added `short_line()`.
- Main-report picks: f02, f04, f07, plus one ML figure later.

## Phase 5: RQ1 statistics (2026-12-05)

- Orange 2025 at 131% of 2019 trains is real: peak headway fell from 6.3 to 4.8 min.

Rules, fixed before testing:

| Item | Choice |
|---|---|
| Unit | Station or station-year, never single days |
| Recovery CIs | Bootstrap over stations, B = 2000, seed 5110 |
| Line comparison | ANOVA on 2025 log recovery; Kruskal-Wallis as a check; pairwise t-tests with Holm |
| Lines compared | Red, Orange, Blue, Green, Multi-line (Silver left out) |
| Hybrid-work test | Paired t-test, mid-week premium 2025 vs 2019 |
| Regressions | Station-years 2020–2025 with a long-gap rate |
| Regression uncertainty | Station bootstrap, B = 1000 |
| Multiple testing | Holm across the 3 key terms per model |
| Alpha | 0.05 |

Recovery, 95% bootstrap CIs (weighted):

| Fall | Recovery | 95% CI |
|---|---|---|
| 2020 | 0.24 | 0.22–0.27 |
| 2021 | 0.48 | 0.45–0.51 |
| 2022 | 0.53 | 0.50–0.56 |
| 2023 | 0.54 | 0.52–0.57 |
| 2024 | 0.57 | 0.54–0.60 |
| 2025 | 0.64 | 0.61–0.66 |

- 2025 by line: Blue 0.74 (0.69–0.79), Orange 0.67, Green 0.66, Multi-line 0.60, Red 0.59 (0.56–0.62).
- Lines differ: ANOVA F(4,56) = 6.8, p < 0.001. Kruskal-Wallis agrees (p < 0.001). Residuals OK (Shapiro p = 0.37).
- Pairs (Holm): Red < Blue (p < 0.001), Red < Orange (p = 0.012). Others not significant.
- Mid-week premium 2025 vs 2019: +0.068 (0.055–0.081), paired t = 10.6, p < 0.001.

Regressions: 356 station-years, 61 stations. Effects in %, station-bootstrap CI, Holm p.

| Term | Between stations | Within station |
|---|---|---|
| +10 pp long gaps | +11% (2 to 20), p = 0.048 | +2% (−7 to 13), p = 0.61 |
| Doubling headway | +3% (−5 to 13), p = 0.53 | −12% (−28 to 7), p = 0.59 |
| +10 pp scheduled trains | +5% (3 to 9), p < 0.001 | +2% (−2 to 7), p = 0.61 |

- Sensitivity, long-gap term: within stays near zero in every check. Between loses significance with all days (+5%, p = 0.30) and without 2022 (+9%, p = 0.21).
- Bootstrap CIs are wider than classical for the between model. Clustering matters.
- Residuals: no strong curve. 2020 is more spread out. Tails a bit heavy.

RQ1 answer: we found no clear link between long gaps and recovery. Within a station, years with more long gaps didn't have lower recovery. Across stations the sign is even positive, but it's weak and not robust. It likely reflects line differences. Scheduled service matters more: stations with more trains vs 2019 recovered more.

Limitations: associations only (fewer riders could also change service). 2022 has many added trains. Completeness is approximate (one schedule day per line). Only ~60 stations.

## Phase 6: ML1 clustering (2026-12-05)

Rules, fixed before running:

| Item | Choice |
|---|---|
| Input | Weekday 30-min profiles, Fall 2019; stations with ≥ 20 usable days |
| Excluded | `place-matt` (whole Mattapan Line, not a station) |
| Method | K-means on the 48 shares, `nstart = 50`, seed 5110 |
| Choosing K | Elbow over K = 2–8; silhouette breaks ties; smaller K if tied |
| Check | Hierarchical (complete linkage), cut at the same K |
| Cluster order | Cluster 1 = largest morning-peak share |
| 2025 types | Each 2025 profile goes to the nearest 2019 centroid |
| Recovery test | ANOVA on 2025 log recovery by type; Kruskal-Wallis check |

- 64 stations clustered.
- K = 3. Elbow bends at 3 (WSS drop 2→3 is 0.060, 3→4 only 0.029). Silhouette: 0.39 at K = 3 vs 0.31 at K = 4.
- PCA: PC1 = 84% (morning peak vs evening peak). PC2 = 6% (early 5–7am starts vs the 8–9am peak).
- Hierarchical agrees 84%. It splits the downtown type in half and merges one half with Mixed.

| Type | Stations | AM / midday / PM share | Examples |
|---|---|---|---|
| Residential (morning peak) | 26 | 0.40 / 0.22 / 0.11 | Alewife, Davis, Quincy Center, Wonderland |
| Mixed (all-day) | 18 | 0.22 / 0.25 / 0.23 | Airport, Harvard, Kenmore, North and South Station |
| Downtown (evening peak) | 20 | 0.08 / 0.24 / 0.37 | Park St, Downtown Crossing, Kendall, WTC |

- Changed type by 2025: Maverick, Wood Island, Green St, Jackson Sq (Residential → Mixed); Kenmore (Mixed → Downtown).
- GLX (2025 only): 5 Residential, Medford/Tufts Mixed.
- All types have flatter peaks in 2025. Median peak share: Residential 0.104 → 0.087, Downtown 0.101 → 0.088.
- Recovery 2025, median: Residential 0.63, Mixed 0.66, Downtown 0.69.
  - ANOVA p = 0.08, Kruskal-Wallis p = 0.13. No pair is significant (Holm).
- Mid-week premium change, median: Downtown +0.084, Residential +0.062.

ML1 answer: the subway has three clear station types: morning residential, all-day mixed and evening downtown. They didn't recover differently in a significant way. If anything, downtown is slightly ahead, not behind. Hybrid work shows up as a stronger mid-week premium downtown, not as fewer riders overall.

Limitations: only 64 stations. Types depend on K. One fall per profile.

## Phase 7: ML2 ridership prediction (2026-12-05)

Rules, fixed before modelling:

| Item | Choice |
|---|---|
| Rows | Station × fall weekday, Falls 2023–2025 |
| Left out | `low_day = 1`; `place-matt` |
| Target | log(daily entries) |
| Train | Fall 2023, Fall 2024, Sep–Oct 2025 |
| Validation | Oct 2025 (tuning only) |
| Test | Nov 2025, used once |
| Headline metric | WAPE; also RMSE, MAE, MAPE |
| Models | Baseline (station × weekday mean, Sep–Oct 2025), linear regression, random forest |
| Seed | 5110 |

- Phase 6 check: without WTC and Courthouse, types still don't differ (ANOVA p = 0.32). Downtown is still not lowest. ML1 answer stands.
- Phase 6 figures: f17 in one row, f18 axes explained. Kept the "Downtown" name.
- Data: 70 stations, 12,297 rows. Test = 18 Nov weekdays, 1,189 rows. Every station has a type.
- Holiday flags checked: Veterans Day (Mon 10, Wed 12) and Thanksgiving (Wed 26, Fri 28).
- Forest tuning on Oct 2025: mtry = 6, min.node.size = 20 (WAPE 17.9%).

| Model | WAPE % | RMSE | MAE | MAPE % |
|---|---|---|---|---|
| Baseline | 11.0 | 940 | 523 | 13.8 |
| Linear | 12.1 | 989 | 576 | 13.1 |
| Forest | 13.1 | 1,049 | 624 | 14.8 |

- The baseline wins overall.
- On the 4 days around holidays, WAPE is: baseline 21.8, linear 20.3, forest 13.4. The forest misses the Wed/Fri of Thanksgiving by 1–5%; the baseline misses by 33–42%.
- On normal days the baseline wins (8.3 vs 10.1 linear, 13.0 forest).
  - The forest runs low: trees can't extend growth past 2024–25 levels.
- Worst stations:
  - The small GLX stations; Medford/Tufts is worst.
  - Lechmere and Science Park were closed 5–13 Nov.
  - North Quincy doubled 17–21 Nov during the Braintree branch shutdown.
  - Davis ran 10–30% above Sep–Oct; the cause is unclear.
- Importance: station far ahead (1.46), then line (0.12), year (0.10), type (0.05). Weekday and holiday flags are small.

ML2 answer: for an ordinary month, "same as last month" is hard to beat. The models only add value around holidays, where the forest is far better. Most big misses come from shutdowns and diversions, which no calendar can predict.

Limitations: no weather or events. One test month. Low days left out. Shutdowns shift riders to nearby stations.
- Future work (ML2): predict each station's change from its recent level, so trees don't have to extend growth. Not done; November has been seen.

## Phase 8: ML4 late trains (2026-12-05)

Rules, fixed before modelling:

| Item | Choice |
|---|---|
| Rows | Every arrival in `arrivals_2025` |
| Left out | Station-days with completeness < 0.8 |
| Label | `long_gap` (headway > 1.5 × scheduled) |
| Fit | Jun 1 – Oct 10, 2025; 300,000-row sample, seed 5110 |
| Validation | Oct 11–31 (tuning and threshold only) |
| Test | Nov 2025, used once |
| Headline metric | ROC-AUC; also PR-AUC, precision, recall, F1 at the validation-best threshold |
| Models | Baseline (historical rate), logistic regression, random forest with and without downsampling |
| Uncertainty | Test AUC bootstrap over November days, B = 200 |

- Phase 7 tidy-ups: f24 feature names, f21 title ("Only around Thanksgiving...").
- 5.38M arrivals. Removed as incomplete: 4% in Jun, 1–2% Jul–Nov.
- Sets: fit 300k (127 days), validation 200k (21 days), test 760k (28 days; LAMP has no 26–27 Nov). 125 stations.
- Base rate: 16.9% fit, 15.4% validation, 15.5% test. Test by line: Green 19.7%, Red 18.7%, Orange 10.7%, Blue 8.6%, Mattapan 5.1%.
- Fixed: AUC overflowed integers (118k × 642k). Tuning had come out all NA, so we reran it.
- Tuning: mtry = 4, min.node.size = 200 (validation AUC 0.724).

| Model | ROC-AUC (95% CI) | PR-AUC | Precision | Recall | Flagged |
|---|---|---|---|---|---|
| Baseline | 0.63 (0.62–0.64) | 0.23 | 0.22 | 0.57 | 40% |
| Logistic | 0.70 (0.68–0.72) | 0.38 | 0.30 | 0.48 | 25% |
| Forest | 0.71 (0.69–0.72) | 0.38 | 0.28 | 0.54 | 30% |
| Forest, downsampled | 0.71 (0.69–0.72) | 0.37 | 0.28 | 0.55 | 31% |

- Both models clearly beat the baseline. Forest and logistic are a tie: their intervals overlap.
- PR-AUC 0.38 is about 2.4× the base rate (0.155).
- In plain words: flagging 30% of arrivals catches 54% of long gaps, and 28% of flags are right.
- The riskiest few arrivals are flagged with 70%+ precision.
- Downsampling changed nothing.
- Calibration: the plain forest is close. It is a bit too high for its riskiest arrivals.
- Importance: scheduled headway first (0.055), then station (0.021), type, branch, line. Hour, day and peak add little.
- Riskiest stations: all central Green Line, about 28–35% predicted, and the actual rates match.
  - Exception: Medford/Tufts is predicted 39% but was 11%. Its long-gap rate fell steadily from 50% in June to 11% in November. The model learned the old pattern.

ML4 answer: long gaps can be predicted moderately well in advance (AUC 0.71). That's clearly better than "what usually happens here at this hour" (0.63). Most of the signal is the schedule itself: frequent service has more long gaps. Logistic regression does as well as the forest.

Limitations: one test month. No real-time data (incidents, crowding). Summer completeness is measured against the October schedule.

## Phase 9: scorecard (2026-12-05)

Rules, fixed before building:

| Item | Rule |
|---|---|
| Stations | Recovery set (63) |
| Low recovery | 2025 recovery below the median |
| High gap risk | ML4 predicted risk (Nov, forest) above the median |
| Service gap | 2025 scheduled trains below 95% of 2019 |
| Stalled | Recovery trend 2021–2025 ≤ 0 |
| Riders lost | Fall 2019 − Fall 2025 weekday riders |
| Reliability watch | Low recovery and high gap risk; top 10 by riders lost |
| Service watch | Low recovery and service gap; top 10 by riders lost |
| November surprise | 100 × (actual ÷ baseline − 1), info only |

- 63 stations. Medians: recovery 0.653, gap risk 0.11. No gap risk for Courthouse and WTC (no LAMP data).
- Quadrants:
  - Low recovery, high risk: 19
  - High recovery, low risk: 19
  - Low recovery, low risk: 12
  - High recovery, high risk: 11

Reliability watch (low recovery, high gap risk; top 10 by riders lost):

| Station | Line | Recovery | Riders lost | Gap risk |
|---|---|---|---|---|
| Downtown Crossing | Multi-line | 0.51 | 11,956 | 0.14 |
| South Station | Multi-line | 0.56 | 10,999 | 0.18 |
| Park Street | Multi-line | 0.57 | 7,675 | 0.25 |
| Kendall/MIT | Red | 0.58 | 7,409 | 0.17 |
| Harvard | Red | 0.65 | 6,518 | 0.19 |
| Davis | Red | 0.46 | 6,407 | 0.16 |
| Central | Red | 0.60 | 6,012 | 0.17 |
| Alewife | Red | 0.57 | 5,186 | 0.13 |
| Porter | Red | 0.54 | 3,978 | 0.15 |
| Charles/MGH | Red | 0.64 | 3,825 | 0.18 |

Service watch (low recovery, under 95% of 2019 trains). Only 6 stations qualify:

| Station | Line | Recovery | Riders lost | Service vs 2019 |
|---|---|---|---|---|
| Park Street | Multi-line | 0.57 | 7,675 | 0.92 |
| Ashmont | Red | 0.53 | 4,355 | 0.90 |
| Kenmore | Green | 0.58 | 3,108 | 0.87 |
| Arlington | Green | 0.56 | 3,048 | 0.89 |
| Riverside | Green | 0.52 | 831 | 0.87 |
| Symphony | Green | 0.58 | 755 | 0.93 |

- On both lists: Park Street only.
- Stalled (trend ≤ 0): Kenmore, Sullivan Sq, Ashmont, Davis, Fields Corner. Same as Phase 3. Kenmore and Ashmont are also on the service list.
- Gap risk differs by type (Kruskal-Wallis p = 0.003): Residential 0.10, Downtown 0.18, Mixed 0.18.
- Recovery vs gap risk: Spearman rho = −0.14, p = 0.29. Weak, as RQ1 found.
- November surprises (actual vs baseline):
  - North Quincy +30%: Braintree branch shutdown.
  - Courthouse +22%: unclear, Seaport/Silver Line.
  - Kenmore −21%: likely no Red Sox games after September; the baseline includes them.
- Scorecard PCA (scaled): PC1 = 46%, PC2 = 26%.
  - PC1: gap risk and long gaps vs service ratio. Stations with high gap risk tend to have fewer trains than in 2019 (Green Line).
  - PC2: recovery and trend. Recovery is mostly separate from reliability.
- Phase 8 polish: f25/f26 legends say "forest (downsampled)". Results unchanged.

Scorecard answer: the biggest losses are at a few large stations: Downtown Crossing, South Station, Park Street and the central Red Line (Kendall to Alewife). Each lost 4,000–12,000 weekday riders. They also have above-median gap risk, so they lead the reliability watch list. Park Street also runs fewer trains than 2019, which makes it the strongest single case. The Green Line has fewer trains and high gap risk, but recovery there isn't consistently lower. Overall, low recovery and poor service overlap at these stations, but it's not proven that fixing service would bring riders back.

Limitations: the rules are simple medians. Associations only. ML4 risk comes from one month.
