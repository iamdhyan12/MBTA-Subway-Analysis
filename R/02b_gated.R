# 02b_gated.R — daily station entries, partial-day flags and weekday 30-minute profiles.
# Run from the project root: Rscript R/02b_gated.R
source("R/utils.R")
con <- db_connect()

# ---- 1. Station x day and station x line x day ---------------------------------------
run_sql(con, "
DROP TABLE IF EXISTS gated_daily;
CREATE TABLE gated_daily AS
SELECT g.stop_id, g.service_date, c.year, c.dow, c.day_type, c.is_weekday,
       SUM(g.gated_entries)          AS entries,
       COUNT(DISTINCT g.time_period) AS n_slots
FROM gated_entries g
JOIN calendar c ON c.service_date = g.service_date
GROUP BY g.stop_id, g.service_date, c.year, c.dow, c.day_type, c.is_weekday;

DROP TABLE IF EXISTS gated_daily_line;
CREATE TABLE gated_daily_line AS
SELECT g.stop_id, g.route_or_line, g.service_date, c.year, c.is_weekday,
       SUM(g.gated_entries) AS entries
FROM gated_entries g
JOIN calendar c ON c.service_date = g.service_date
GROUP BY g.stop_id, g.route_or_line, g.service_date, c.year, c.is_weekday;
")

# ---- 2. Flag partly reported weekdays ---------------------------------------------------
# low_day = a weekday with under 25% of the station's usual (median) weekday entries that fall,
#           or under half of its usual number of reported 30-minute slots.
gd <- dbReadTable(con, "gated_daily") |>
  group_by(stop_id, year) |>
  mutate(med_entries = median(entries[is_weekday == 1]),
         med_slots   = median(n_slots[is_weekday == 1]),
         low_day = as.integer(is_weekday == 1 &
                              (entries < 0.25 * med_entries | n_slots < 0.5 * med_slots))) |>
  ungroup() |>
  mutate(low_day = coalesce(low_day, 0L), year = as.integer(year), is_weekday = as.integer(is_weekday)) |>
  select(-med_entries, -med_slots)
dbWriteTable(con, "gated_daily", gd, overwrite = TRUE)

# ---- 3. Weekday profile: share of daily entries in each 30-minute slot ----------------
# slot 0 = 03:00 (start of the service day) ... slot 47 = 02:30.
# Slots with no entries are simply absent; ML1 fills them with 0.
run_sql(con, "
DROP TABLE IF EXISTS gated_profile;
CREATE TABLE gated_profile AS
WITH ok AS (
  SELECT stop_id, service_date, year FROM gated_daily
  WHERE is_weekday = 1 AND low_day = 0),
s AS (
  SELECT g.stop_id, ok.year, g.time_period, SUM(g.gated_entries) AS entries
  FROM gated_entries g
  JOIN ok ON ok.stop_id = g.stop_id AND ok.service_date = g.service_date
  GROUP BY g.stop_id, ok.year, g.time_period),
n AS (SELECT stop_id, year, COUNT(*) AS n_days FROM ok GROUP BY stop_id, year)
SELECT s.stop_id, s.year, s.time_period,
       (CAST(substr(s.time_period, 1, 2) AS INTEGER) * 2
        + CAST(substr(s.time_period, 4, 2) AS INTEGER) / 30 - 6 + 48) % 48 AS slot,
       n.n_days,
       1.0 * s.entries / n.n_days AS avg_entries,
       1.0 * s.entries / SUM(s.entries) OVER (PARTITION BY s.stop_id, s.year) AS share
FROM s JOIN n ON n.stop_id = s.stop_id AND n.year = s.year;
")

for (s in c("CREATE INDEX IF NOT EXISTS ix_gd  ON gated_daily(stop_id, service_date)",
            "CREATE INDEX IF NOT EXISTS ix_gdl ON gated_daily_line(stop_id, service_date)",
            "CREATE INDEX IF NOT EXISTS ix_gp  ON gated_profile(stop_id, year)"))
  dbExecute(con, s)

# ---- 4. Checks ------------------------------------------------------------------------
q <- \(s) print(dbGetQuery(con, s))
msg("Average weekday entries per fall (Phase 1: 503,568 in 2019, 320,252 in 2025)")
q("SELECT year, COUNT(DISTINCT stop_id) stations, COUNT(DISTINCT service_date) weekdays,
          ROUND(SUM(entries) / COUNT(DISTINCT service_date)) avg_weekday_entries
   FROM gated_daily WHERE is_weekday = 1 GROUP BY year")
msg("Partly reported weekdays (low_day) by fall, and the stations with the most")
q("SELECT year, SUM(low_day) low_days FROM gated_daily GROUP BY year")
q("SELECT d.stop_id, s.station_name, SUM(d.low_day) low_days
   FROM gated_daily d JOIN stations s USING (stop_id)
   GROUP BY d.stop_id HAVING low_days > 0 ORDER BY low_days DESC LIMIT 15")
msg("Line split check: gated_daily_line sums back to gated_daily (difference should be ~0)")
q("SELECT ROUND(SUM(entries) - (SELECT SUM(entries) FROM gated_daily), 3) diff FROM gated_daily_line")
msg("Profile check: shares add up to 1 for every station-year; slots per station-year")
q("SELECT ROUND(MIN(tot), 6) min_total, ROUND(MAX(tot), 6) max_total, MIN(n) min_slots, MAX(n) max_slots
   FROM (SELECT stop_id, year, SUM(share) tot, COUNT(*) n FROM gated_profile GROUP BY stop_id, year)")
msg("Example rhythm: Park Street 2019, peak slots")
q("SELECT time_period, ROUND(share, 3) share FROM gated_profile
   WHERE stop_id = 'place-pktrm' AND year = 2019 ORDER BY share DESC LIMIT 5")
dbDisconnect(con)
