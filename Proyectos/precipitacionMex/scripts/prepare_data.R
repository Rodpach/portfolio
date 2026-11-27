#!/usr/bin/env Rscript
# Prepara los derivados del visualizador a partir de las capas fuente.
# Ejecutar desde cualquier directorio: Rscript scripts/prepare_data.R

suppressPackageStartupMessages({
  library(sf)
  library(jsonlite)
})

argv <- commandArgs(trailingOnly = FALSE)
script_arg <- grep("^--file=", argv, value = TRUE)[1]
script_path <- if (length(script_arg) && !is.na(script_arg)) sub("^--file=", "", script_arg) else argv[[4]]
root <- normalizePath(file.path(dirname(script_path), ".."), mustWork = FALSE)

out <- file.path(root, "data")
dir.create(file.path(out, "boundaries"), recursive = TRUE, showWarnings = FALSE)
dir.create(file.path(out, "precipitation", "monthly"), recursive = TRUE, showWarnings = FALSE)
dir.create(file.path(out, "temperature", "monthly"), recursive = TRUE, showWarnings = FALSE)

years <- 2013:2026
n_periods <- length(years) * 12
period_index <- function(y, m) (as.integer(y) - min(years)) * 12L + as.integer(m)

write_json_pretty <- function(x, path) {
  if (is.data.frame(x)) x <- lapply(seq_len(nrow(x)), function(i) as.list(x[i, , drop = FALSE]))
  writeLines(toJSON(x, auto_unbox = TRUE, digits = 7, null = "null", pretty = TRUE), path)
}

stations_table <- function(layer, value_name) {
  s <- st_read(file.path(root, "capas", layer), quiet = TRUE)
  s$id <- as.character(s$id_estacion)
  coords <- st_coordinates(s)
  ids <- unique(s$id)
  key <- match(s$id, ids)
  st <- data.frame(
    id = ids,
    lon = round(tapply(coords[, 1], key, `[`, 1), 6),
    lat = round(tapply(coords[, 2], key, `[`, 1), 6),
    entidad = tapply(s$NOM_ENT, key, `[`, 1),
    stringsAsFactors = FALSE
  )
  st$entidad[is.na(st$entidad)] <- "Entidad no asignada"
  if ("nombre_estacion" %in% names(s)) {
    st$nombre <- tapply(s$nombre_estacion, key, `[`, 1)
    st$clave <- tapply(s$clave_estacion, key, `[`, 1)
  }
  st <- st[order(st$id), ]
  if ("nombre" %in% names(st)) {
    st$nombre[is.na(st$nombre)] <- ""
    st$nombre <- iconv(st$nombre, from = "UTF-8", to = "UTF-8", sub = "")
  }
  if ("clave" %in% names(st)) {
    st$clave[is.na(st$clave)] <- ""
    st$clave <- iconv(st$clave, from = "UTF-8", to = "UTF-8", sub = "")
  }
  st
}

series_table <- function(layer, value_name) {
  s <- st_read(file.path(root, "capas", layer), quiet = TRUE)
  st_geometry(s) <- NULL
  ids <- sort(unique(s$id_estacion))
  idx <- match(s$id_estacion, ids)
  m <- matrix(NA_real_, nrow = length(ids), ncol = n_periods)
  pos <- period_index(s$year, s$mes)
  ok <- pos >= 1L & pos <= n_periods
  m[cbind(idx[ok], pos[ok])] <- s[[value_name]][ok]
  list(ids = ids, values = m)
}

message("Leyendo capas fuente...")
p_st <- stations_table("precipMex_capa.gpkg", "precipitacion")
t_st <- stations_table("tempMex_capa.gpkg", "Tmed")
p_se <- series_table("precipMex_capa.gpkg", "precipitacion")
t_se <- series_table("tempMex_capa.gpkg", "Tmed")

message("Escribiendo estaciones...")
write_json_pretty(p_st, file.path(out, "stations_precipitation.json"))
write_json_pretty(t_st, file.path(out, "stations_temperature.json"))

ultimo_periodo <- function(layer) {
  s <- st_read(file.path(root, "capas", layer), quiet = TRUE)
  format(max(as.Date(s$fecha)), "%Y-%m")
}
p_last <- ultimo_periodo("precipMex_capa.gpkg")
t_last <- ultimo_periodo("tempMex_capa.gpkg")

message("Escribiendo series densas...")
writeLines(toJSON(list(ids = p_se$ids, years = years, values = round(p_se$values, 2)),
                  digits = 4, null = "null"), file.path(out, "precipitation", "monthly", "series.json"))
writeLines(toJSON(list(ids = t_se$ids, years = years, values = round(t_se$values, 2)),
                  digits = 4, null = "null"), file.path(out, "temperature", "monthly", "series.json"))

message("Simplificando límites estatales...")
ent <- st_read(file.path(root, "capas", "INEGI_Mex_ent.shp"), quiet = TRUE)
ent <- st_transform(ent, 4326)
ent <- st_make_valid(ent)
# st_simplify exige CRS planar; se usa una tolerancia en grados con CRS suspendido.
ent <- st_set_crs(ent, NA)
simple <- st_simplify(ent, dTolerance = 0.02)
geo <- st_as_sf(simple[, c("CVE_ENT", "NOM_ENT")])
geo <- st_set_crs(geo, 4326)
st_write(geo, file.path(out, "boundaries", "mexico.geojson"), driver = "GeoJSON",
         delete_dsn = TRUE, quiet = TRUE)
geojson <- fromJSON(file.path(out, "boundaries", "mexico.geojson"), simplifyVector = FALSE)
writeLines(toJSON(geojson, digits = 5, auto_unbox = TRUE),
           file.path(out, "boundaries", "mexico.geojson"))

catalog <- list(
  version = "1.0.0",
  generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
  source = "SMN/CONAGUA + INEGI",
  spatial_unit = "station",
  variables = list(
    precipitation = list(
      label = "Precipitación mensual",
      unit = "mm",
      latest_period = p_last,
      periods = list(first = "2013-01", last = p_last),
      stations = nrow(p_st),
      file = "precipitation/monthly/series.json",
      stations_file = "stations_precipitation.json",
      bytes = file.size(file.path(out, "precipitation", "monthly", "series.json")),
      duplicate_policy = "colisiones (id, periodo) resueltas con la ultima observacion del GPKG; duplicados documentados en DATA_DICTIONARY.md"
    ),
    temperature = list(
      label = "Temperatura media mensual",
      unit = "°C",
      latest_period = t_last,
      periods = list(first = "2013-01", last = t_last),
      stations = nrow(t_st),
      file = "temperature/monthly/series.json",
      stations_file = "stations_temperature.json",
      bytes = file.size(file.path(out, "temperature", "monthly", "series.json")),
      duplicate_policy = "colisiones (id, periodo) resueltas con la ultima observacion del GPKG; duplicados documentados en DATA_DICTIONARY.md"
    )
  ),
  boundaries = list(file = "boundaries/mexico.geojson",
                    bytes = file.size(file.path(out, "boundaries", "mexico.geojson")),
                    source_year = 2019),
  known_issues = list(
    "id_estacion no es comparable entre variables",
    "duplicados (id_estacion, fecha) conservados",
    "NOM_ENT ausente en estaciones fuera de la capa INEGI 2019"
  )
)
write_json_pretty(catalog, file.path(out, "catalog.json"))

# Copia embebida de los derivados para que el HTML funcione con file://
# (los navegadores bloquean fetch de archivos locales).
embed_paths <- c(
  "catalog.json", "stations_precipitation.json", "stations_temperature.json",
  "precipitation/monthly/series.json", "temperature/monthly/series.json",
  "boundaries/mexico.geojson"
)
embed <- setNames(lapply(embed_paths, function(p) {
  fromJSON(file.path(out, p), simplifyVector = FALSE)
}), paste0("data/", embed_paths))
writeLines(paste0("window.CLIMAMX_DATA=", toJSON(embed, auto_unbox = TRUE,
  digits = 7, null = "null"), ";"), file.path(out, "embed.js"))

message("Derivados generados en ", out)
message("Lluvia: ", nrow(p_st), " estaciones; temperatura: ", nrow(t_st), " estaciones")
