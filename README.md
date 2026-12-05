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
| `R/01_gtfs.R` | One mid-October GTFS schedule per year 2019–2025: stops, routes, scheduled subway headways |
| `LOG.md` | What was done, when, and what came out |

## How to run
Requires R with `tidyverse`, `DBI`, `RSQLite` and `arrow`. Run from the project root:

```sh
export DATA_DIR=data          # optional; where data/01_raw and data/02_db go
Rscript R/01_lamp.R           # longest (~715 daily files)
Rscript R/01_ridership.R
Rscript R/01_gtfs.R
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
| `load_log` | What was loaded, with status `ok` / `empty` / `missing` |

## Data sources
- Gated Station Entries: MBTA portal item `7859894afb5641ce91a2bb03599fdf5b`
- Monthly Ridership by Mode and Line: items `2048258a18354256a650d41f8fe4532c` and archive `a2d15ddd86b34867a31cd4b8e0a83932`
- LAMP Subway On-Time Performance: https://performancedata.mbta.com/lamp/subway-on-time-performance-v1/index.csv
- GTFS archive: https://cdn.mbta.com/archive/archived_feeds.txt

Key definitions (fall, weekday, recovery, long gap) are in the project plan, Section 4.
