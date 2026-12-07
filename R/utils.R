# utils.R — shared paths and helpers for the Phase 1 scripts.
suppressPackageStartupMessages({
  library(tidyverse); library(lubridate); library(DBI); library(RSQLite)
})

DATA_DIR <- Sys.getenv("DATA_DIR", "data")
RAW <- file.path(DATA_DIR, "01_raw")
DB  <- file.path(DATA_DIR, "02_db", "transit.sqlite")
dir.create(dirname(DB), recursive = TRUE, showWarnings = FALSE)

msg <- function(...) message(format(Sys.time(), "%H:%M:%S "), ...)

# Download once; stop if free disk would drop below 10 GB.
download <- function(url, dest) {
  if (file.exists(dest) && file.size(dest) > 0) return(invisible(dest))
  free_gb <- as.numeric(system("df -k ~ | tail -1 | awk '{print $4}'", intern = TRUE)) / 1024^2
  if (free_gb < 10) stop("Less than 10 GB free disk; not downloading ", url)
  dir.create(dirname(dest), recursive = TRUE, showWarnings = FALSE)
  tmp <- paste0(dest, ".part")
  if (system2("curl", c("-sSfL", "--retry", "3", "-o", shQuote(tmp), shQuote(url))) != 0) {
    unlink(tmp); stop("download failed: ", url)
  }
  file.rename(tmp, dest)
  invisible(dest)
}

db_connect <- function() {
  con <- dbConnect(SQLite(), DB)
  sqliteSetBusyHandler(con, 60000)   # scripts may write at the same time
  dbExecute(con, "PRAGMA journal_mode = WAL")
  dbExecute(con, "CREATE TABLE IF NOT EXISTS load_log (
    source TEXT, unit TEXT, rows INTEGER, status TEXT, loaded_at TEXT,
    PRIMARY KEY (source, unit))")
  con
}
is_loaded <- function(con, source, unit)
  nrow(dbGetQuery(con, "SELECT 1 FROM load_log WHERE source = ? AND unit = ?",
                  params = list(source, unit))) > 0
mark_loaded <- function(con, source, unit, rows, status = "ok")
  dbExecute(con, "INSERT OR REPLACE INTO load_log VALUES (?, ?, ?, ?, ?)",
            params = list(source, unit, as.integer(rows), status, format(Sys.time())))

# Run a block of SQL statements separated by semicolons.
run_sql <- function(con, sql)
  for (s in strsplit(sql, ";")[[1]]) if (nzchar(trimws(s))) dbExecute(con, s)

# Before uploading the database: single-file mode, fresh statistics.
db_finalize <- function(con) {
  dbExecute(con, "PRAGMA wal_checkpoint(TRUNCATE)")
  dbExecute(con, "ANALYZE")
  dbExecute(con, "PRAGMA journal_mode = DELETE")
}

# Calendar: weekday = Mon-Fri excluding US federal holidays.
make_calendar <- function(years = 2018:2026) {
  nth <- function(y, m, wd, n) { d <- make_date(y, m, 1); d + ((wd - wday(d)) %% 7) + 7 * (n - 1) }
  last <- function(y, m, wd) { d <- ceiling_date(make_date(y, m, 1), "month") - 1; d - ((wday(d) - wd) %% 7) }
  obs <- function(d) case_when(wday(d) == 7 ~ d - 1, wday(d) == 1 ~ d + 1, TRUE ~ d)
  hol <- map_dfr(years, \(y) tibble(
    holiday = c("New Year", "MLK", "Presidents", "Memorial", "Juneteenth", "Independence",
                "Labor", "Columbus", "Veterans", "Thanksgiving", "Christmas"),
    date = c(obs(make_date(y, 1, 1)), nth(y, 1, 2, 3), nth(y, 2, 2, 3), last(y, 5, 2),
             obs(make_date(y, 6, 19)), obs(make_date(y, 7, 4)), nth(y, 9, 2, 1),
             nth(y, 10, 2, 2), obs(make_date(y, 11, 11)), nth(y, 11, 5, 4),
             obs(make_date(y, 12, 25)))) |>
      filter(!(holiday == "Juneteenth" & y < 2021)))
  tibble(date = seq(make_date(min(years), 1, 1), make_date(max(years), 12, 31), by = "day")) |>
    left_join(hol, by = "date") |>
    mutate(service_date = format(date),
           dow = as.character(wday(date, label = TRUE, locale = "C")),
           is_holiday = as.integer(!is.na(holiday)),
           is_weekday = as.integer(wday(date) %in% 2:6 & is_holiday == 0),
           day_type = case_when(is_holiday == 1 ~ "holiday", is_weekday == 1 ~ "weekday",
                                wday(date) == 7 ~ "saturday", TRUE ~ "sunday"),
           is_fall = as.integer(month(date) %in% 9:11),
           year = year(date)) |>
    select(service_date, year, dow, holiday, is_holiday, is_weekday, day_type, is_fall)
}

# Station x 48-slot matrix of weekday entry shares for one fall (rows sum to 1).
# Slot 0 = 03:00 ... slot 47 = 02:30. Missing slots are 0.
profile_matrix <- function(con, y, min_days = 20, drop = "place-matt") {
  w <- dbGetQuery(con, "SELECT stop_id, slot, share, n_days FROM gated_profile WHERE year = ?",
                  params = list(y)) |>
    filter(n_days >= min_days, !stop_id %in% drop) |>
    select(stop_id, slot, share) |>
    complete(stop_id, slot = 0:47, fill = list(share = 0)) |>
    group_by(stop_id) |> mutate(share = share / sum(share)) |> ungroup() |>
    arrange(stop_id, slot) |>
    pivot_wider(names_from = slot, values_from = share, names_prefix = "s")
  m <- as.matrix(w[, -1]); rownames(m) <- w$stop_id
  m
}
AM_SLOTS     <- paste0("s", 8:12)    # 07:00-09:29
MIDDAY_SLOTS <- paste0("s", 14:24)   # 10:00-15:29
PM_SLOTS     <- paste0("s", 26:30)   # 16:00-18:29
