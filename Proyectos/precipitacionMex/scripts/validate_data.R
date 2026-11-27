#!/usr/bin/env Rscript
# Valida los derivados del visualizador sin depender de las capas fuente.
# Funciona dentro del proyecto o en una copia portable de visualizador/.

suppressPackageStartupMessages(library(jsonlite))

argv <- commandArgs(trailingOnly = FALSE)
script_arg <- grep("^--file=", argv, value = TRUE)[1]
script_path <- if (length(script_arg) && !is.na(script_arg)) sub("^--file=", "", script_arg) else argv[[4]]
script_dir <- dirname(normalizePath(script_path, mustWork = FALSE))
data_dir <- file.path(script_dir, "..", "data")

fail <- character()
check <- function(ok, msg) if (!isTRUE(ok)) fail <<- c(fail, msg)
cat_file <- function(p) fromJSON(p, simplifyVector = FALSE)

catalog <- cat_file(file.path(data_dir, "catalog.json"))
anios <- 2013:2026
periods <- length(anios) * 12

for (v in c("precipitation", "temperature")) {
  info <- catalog$variables[[v]]
  st <- cat_file(file.path(data_dir, info$stations_file))
  se <- cat_file(file.path(data_dir, info$file))

  check(length(st) == info$stations, paste(v, "número de estaciones en catálogo"))
  check(length(se$ids) == length(st), paste(v, "IDs de series vs estaciones"))
  check(length(se$values[[1]]) == periods, paste(v, "número de periodos (", periods, ")", sep = ""))
  check(length(se$years) == length(anios), paste(v, "número de años"))
  check(length(unique(se$ids)) == length(se$ids), paste(v, "IDs únicos"))
  check(identical(as.character(se$ids), sort(as.character(se$ids))), paste(v, "IDs ordenados"))
  check(identical(as.character(se$ids), sort(vapply(st, function(x) as.character(x$id), character(1)))),
        paste(v, "IDs de series vs estaciones (conjunto)"))

  nonnull <- sum(vapply(se$values, function(r) sum(!vapply(r, function(x) is.null(x) || identical(x, "NA"), logical(1))), integer(1)))
  check(nonnull > 0, paste(v, "celdas no nulas"))
  ent_na <- sum(vapply(st, function(x) is.null(x$entidad) || is.na(x$entidad), logical(1)))
  check(ent_na == 0, paste(v, "entidad asignada o etiquetada"))

  esperado <- (as.integer(substr(info$latest_period, 1, 4)) - min(anios)) * 12 +
              as.integer(substr(info$latest_period, 6, 7))
  tiene_dato <- vapply(seq_along(se$values), function(i) {
    any(!vapply(se$values[[i]], function(x) is.null(x) || identical(x, "NA"), logical(1)))
  }, logical(1))
  ultimos <- vapply(se$values[tiene_dato], function(r) {
    tail(which(!vapply(r, function(x) is.null(x) || identical(x, "NA"), logical(1))), 1)
  }, integer(1))
  check(any(ultimos == esperado), paste(v, "último periodo del catálogo presente en series"))
  check(all(ultimos <= esperado), paste(v, "sin datos posteriores al catálogo"))

  message(v, ": estaciones=", length(st), ", celdas=", nonnull, ", entidad_na=", ent_na,
          ", ultimo=", info$latest_period)
}

bounds <- cat_file(file.path(data_dir, "boundaries", "mexico.geojson"))
check(identical(bounds$type, "FeatureCollection"), "límites son FeatureCollection")
check(length(bounds$features) == 32, "límite de 32 entidades")
check(file.size(file.path(data_dir, "boundaries", "mexico.geojson")) < 500000, "tamaño de límites < 500 KB")

if (length(fail)) {
  for (f in fail) message("FALLO: ", f)
  quit(status = 1)
}
message("VALIDACIÓN CORRECTA")
