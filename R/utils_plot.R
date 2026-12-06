# utils_plot.R — shared colours, theme and save helper for all figures.
suppressPackageStartupMessages({ library(ggplot2); library(scales) })

LINE_COLS <- c(Red = "#DA291C", Orange = "#ED8B00", Blue = "#003DA5", Green = "#00843D",
               Mattapan = "#A50F15", Silver = "#7C878E", "Multi-line" = "#4D4D4D",
               "All bus" = "#B3B3B3")
short_line <- \(x) str_remove(x, " Line$")   # "Red Line" -> "Red", to match LINE_COLS

theme_set(theme_minimal(base_size = 11) +
            theme(plot.title.position = "plot",
                  plot.title = element_text(face = "bold"),
                  legend.position = "bottom",
                  panel.grid.minor = element_blank()))

FIG <- "figs"
dir.create(FIG, showWarnings = FALSE)
save_fig <- function(p, name, w = 6.5, h = 4) {
  ggsave(file.path(FIG, paste0(name, ".png")), p, width = w, height = h, dpi = 300, bg = "white")
  msg("saved ", name)
}
