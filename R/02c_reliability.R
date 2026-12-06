# 02c_reliability.R — completeness of LAMP headway data against the GTFS schedule.
#   station_dir_day : station x line x direction x day (observed vs scheduled trains)
#   station_day     : station x day, with completeness and is_complete (>= 90% observed)
# Scheduled trains come from one representative weekday / Saturday / Sunday per feed year.
# Holidays have no matching schedule, so their completeness is NULL (they are not weekdays anyway).
# Run from the project root: Rscript R/02c_reliability.R
source("R/utils.R")
con <- db_connect()

run_sql(con, "
DROP TABLE IF EXISTS station_dir_day;
CREATE TABLE station_dir_day AS
WITH obs AS (
  SELECT mode, service_date, CAST(substr(service_date, 1, 4) AS INTEGER) AS year,
         trunk_route_id, parent_station, direction_id,
         SUM(n_arrivals)           AS n_observed,   -- all trains seen, incl. ADDED (real trains LAMP
                                                    -- could not match to a scheduled trip)
         SUM(n_headways)           AS n_headways,
         SUM(n_long_gap)           AS n_long_gap,
         SUM(n_impl)               AS n_impl
  FROM station_day_rel
  GROUP BY mode, service_date, trunk_route_id, parent_station, direction_id),
sch AS (
  SELECT feed_year, day_type, trunk_route_id, parent_station,
         CAST(direction_id AS INTEGER) AS direction_id,
         SUM(n_departures) AS n_scheduled
  FROM gtfs_sched_headways
  GROUP BY feed_year, day_type, trunk_route_id, parent_station, CAST(direction_id AS INTEGER))
SELECT o.*, c.day_type, c.is_weekday, c.is_fall, s.n_scheduled,
       1.0 * o.n_observed / s.n_scheduled AS completeness
FROM obs o
JOIN calendar c ON c.service_date = o.service_date
LEFT JOIN sch s ON s.feed_year = o.year AND s.day_type = c.day_type
               AND s.trunk_route_id = o.trunk_route_id
               AND s.parent_station = o.parent_station
               AND s.direction_id = o.direction_id;

DROP TABLE IF EXISTS station_day;
CREATE TABLE station_day AS
SELECT mode, service_date, year, parent_station, day_type, is_weekday, is_fall,
       COUNT(*)                        AS n_line_dirs,
       SUM(n_scheduled IS NULL)        AS n_line_dirs_unscheduled,
       SUM(n_observed)                 AS n_observed,
       SUM(n_scheduled)                AS n_scheduled,
       SUM(n_headways)                 AS n_headways,
       SUM(n_long_gap)                 AS n_long_gap,
       SUM(n_impl)                     AS n_impl,
       1.0 * SUM(n_observed) / SUM(n_scheduled)        AS completeness,
       1.0 * SUM(n_long_gap) / NULLIF(SUM(n_headways), 0) AS long_gap_rate
FROM station_dir_day
GROUP BY mode, service_date, year, parent_station, day_type, is_weekday, is_fall;
ALTER TABLE station_day ADD COLUMN is_complete INTEGER;
UPDATE station_day SET is_complete = CASE WHEN n_line_dirs_unscheduled = 0 AND completeness >= 0.9 THEN 1 ELSE 0 END;
")

for (s in c("CREATE INDEX IF NOT EXISTS ix_sdd ON station_dir_day(parent_station, service_date)",
            "CREATE INDEX IF NOT EXISTS ix_sd  ON station_day(parent_station, service_date)"))
  dbExecute(con, s)

# ---- Checks ---------------------------------------------------------------------------
q <- \(s) print(dbGetQuery(con, s))
msg("Line-directions with no matching schedule (should be few; list them if not)")
q("SELECT trunk_route_id, COUNT(*) n_rows, COUNT(DISTINCT parent_station) stations
   FROM station_dir_day WHERE is_weekday = 1 AND n_scheduled IS NULL GROUP BY trunk_route_id")
msg("Fall weekdays: completeness and share of complete station-days by year")
q("SELECT year, COUNT(*) station_days, ROUND(AVG(completeness), 3) mean_completeness,
          ROUND(AVG(is_complete), 3) share_complete
   FROM station_day WHERE is_weekday = 1 AND is_fall = 1 GROUP BY year")
msg("Fall weekday long-gap rate: all station-days vs complete station-days only")
q("SELECT year,
          ROUND(1.0 * SUM(n_long_gap) / SUM(n_headways), 4) rate_all,
          ROUND(1.0 * SUM(CASE WHEN is_complete = 1 THEN n_long_gap END) /
                SUM(CASE WHEN is_complete = 1 THEN n_headways END), 4) rate_complete
   FROM station_day WHERE is_weekday = 1 AND is_fall = 1 GROUP BY year")
msg("Completeness above 1.2 (more trains observed than scheduled; check a few)")
q("SELECT year, COUNT(*) n FROM station_day WHERE completeness > 1.2 AND is_fall = 1 GROUP BY year")
msg("Gated stations: fall weekday station-days with reliability data, by year")
q("SELECT d.year, COUNT(*) station_days, SUM(d.is_complete) complete
   FROM station_day d JOIN stations s ON s.stop_id = d.parent_station
   WHERE d.is_weekday = 1 AND d.is_fall = 1 GROUP BY d.year")

db_finalize(con)
dbDisconnect(con)
