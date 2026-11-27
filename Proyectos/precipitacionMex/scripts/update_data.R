#!/usr/bin/env Rscript
# Actualización mensual automática de las capas y los derivados del visualizador.
# Uso: Rscript scripts/update_data.R [--no-download]
#
# La carpeta que contiene este script es la fuente única: lleva capas/, data/
# y los scripts de preparación. Puede ejecutarse desde el proyecto o desde una
# copia portable dentro del portafolio. Descarga los periodos posteriores al
# catálogo, los valida, los integra en los GPKG y regenera los derivados. Ante
# cualquier fallo restaura las copias de seguridad. No modifica nada si no hay
# periodos nuevos.

suppressPackageStartupMessages({
  library(sf)
  library(jsonlite)
  library(lubridate)
})

args <- commandArgs(trailingOnly = TRUE)
dry_run <- "--no-download" %in% args

argv <- commandArgs(trailingOnly = FALSE)
script_arg <- grep("^--file=", argv, value = TRUE)[1]
script_path <- if (length(script_arg) && !is.na(script_arg)) sub("^--file=", "", script_arg) else argv[[4]]
root <- normalizePath(file.path(dirname(script_path), ".."), mustWork = FALSE)
data_dir <- file.path(root, "data")
catalog_path <- file.path(data_dir, "catalog.json")
layers_dir <- file.path(root, "capas")
base <- "https://smn.conagua.gob.mx/tools/RESOURCES/com_archivo_datos_resumenes"

catalog <- fromJSON(catalog_path, simplifyVector = FALSE)
staging <- file.path(data_dir, "_incoming")
backup_dir <- file.path(data_dir, "_backup")
dir.create(staging, showWarnings = FALSE, recursive = TRUE)
dir.create(backup_dir, showWarnings = FALSE, recursive = TRUE)

config <- list(
  precipitation = list(
    layer = "precipMex_capa.gpkg", value = "precipitacion", suffix = "Lluv.csv",
    schema = c("precipitacion", "year", "mes", "id_estacion", "NOM_ENT", "fecha")
  ),
  temperature = list(
    layer = "tempMex_capa.gpkg", value = "Tmed", suffix = "TMed.csv",
    schema = c("clave_estacion", "nombre_estacion", "Tmed", "year", "mes", "id_estacion", "NOM_ENT", "fecha")
  )
)

next_month <- function(period) as.Date(format(as.Date(paste0(period, "-01")) + 32, "%Y-%m-01"))
month_id <- function(d) format(d, "%Y%m")

# CONAGUA publica los resúmenes como YYYYMMDD0000<tipo>.csv (día = 01).
# Se prueban variantes por si el proveedor vuelve a cambiar el patrón; solo
# se acepta una respuesta que sea CSV de verdad.
url_candidatas <- function(d, cfg) {
  ym <- month_id(d)
  c(paste0(base, "/", ym, "01", "0000", cfg$suffix),
    paste0(base, "/", ym, cfg$suffix),
    paste0(base, "/", format(d, "%Y"), "/", format(d, "%m"), "/", "01", "0000", cfg$suffix))
}


# Devuelve "OK", "Ausente" (404: mes aún no publicado) o una causa de fallo.
descargar <- function(url, dest) {
  codigo <- tryCatch({
    system2("curl", c("-sS", "-L", "--max-time", "300", "-o", shQuote(dest),
                      "-w", "%{http_code}", shQuote(url)), stdout = TRUE)
  }, error = function(e) "Error de red")
  if (length(codigo) != 1L) return("Error de red")
  if (codigo == "404") {
    unlink(dest)
    return("Ausente")
  }
  if (codigo != "200") return(paste("HTTP", codigo))
  size <- file.size(dest)
  head <- readLines(dest, n = 1, warn = FALSE)
  if (is.na(size) || size <= 500 || grepl("^<", head)) {
    unlink(dest)
    return("Respuesta no CSV")
  }
  "OK"
}

entidades <- st_read(file.path(layers_dir, "INEGI_Mex_ent.shp"), quiet = TRUE) |>
  st_transform(4326) |> st_make_valid()

leer_csv <- function(path, variable) {
  x <- readr::read_csv(path, show_col_types = FALSE)
  if (ncol(x) != 6) stop("CSV con número de columnas inesperado: ", path)
  names(x) <- c("Lon", "Lat", "estado", "clave_estacion", "nombre_estacion", config[[variable]]$value)
  x$Lon <- as.numeric(x$Lon)
  x$Lat <- as.numeric(x$Lat)
  x[[config[[variable]]$value]] <- suppressWarnings(as.numeric(x[[config[[variable]]$value]]))
  if (any(!is.finite(x$Lon)) || any(!is.finite(x$Lat))) stop("Coordenadas inválidas en ", path)
  x
}

preparar_nuevos <- function(x, variable, d) {
  x$year <- as.integer(year(d))
  x$mes <- sprintf("%02d", month(d))
  x$fecha <- as.Date(format(d, "%Y-%m-01"))
  x <- x[!is.na(x[[config[[variable]]$value]]), ]
  coords <- st_as_sf(x, coords = c("Lon", "Lat"), crs = 4326)
  coords <- st_join(coords, entidades, join = st_within)
  x$NOM_ENT <- coords$NOM_ENT
  x$geom <- st_geometry(coords)
  x
}

integrar <- function(variable) {
  cfg <- config[[variable]]
  layer_path <- file.path(layers_dir, cfg$layer)
  actual <- st_read(layer_path, quiet = TRUE)
  actual <- actual[, cfg$schema]

  d <- next_month(catalog$variables[[variable]]$latest_period)
  dest <- file.path(staging, paste0(month_id(d), "_", variable, ".csv"))

  if (!dry_run) {
    estado <- "Ausente"
    for (url in url_candidatas(d, cfg)) {
      estado <- descargar(url, dest)
      if (estado == "OK") break
    }
    if (estado == "Ausente") {
      message(variable, ": CONAGUA aún no publica ", format(d, "%Y-%m"),
              " (HTTP 404). No se modifica nada.")
      return(FALSE)
    }
    if (estado != "OK") {
      message(variable, ": no se pudo verificar ", format(d, "%Y-%m"),
              " (", estado, "). URLs probadas: ",
              paste(url_candidatas(d, cfg), collapse = " | "),
              ". No se modifica nada.")
      return(FALSE)
    }
  } else if (!file.exists(dest)) {
    message(variable, ": modo --no-download sin CSV en staging (", format(d, "%Y-%m"), ")")
    return(FALSE)
  }

  nuevos <- preparar_nuevos(leer_csv(dest, variable), variable, d)
  if (!nrow(nuevos)) stop("CSV sin registros válidos: ", dest)

  coords_actual <- st_coordinates(actual)
  mapa <- data.frame(
    x = round(coords_actual[, 1], 6), y = round(coords_actual[, 2], 6),
    id = as.character(actual$id_estacion)
  )
  mapa <- unique(mapa)
  coords_nuevos <- st_coordinates(st_as_sf(nuevos, coords = c("Lon", "Lat"), crs = 4326))
  clave_nuevos <- paste(round(coords_nuevos[, 1], 6), round(coords_nuevos[, 2], 6), sep = ":")
  clave_mapa <- paste(mapa$x, mapa$y, sep = ":")
  sin_id <- !clave_nuevos %in% clave_mapa
  if (any(sin_id)) {
    nuevas_coords <- unique(clave_nuevos[sin_id])
    siguiente <- max(as.integer(sub("^id_", "", mapa$id))) + seq_along(nuevas_coords)
    mapa <- rbind(mapa, data.frame(
      x = as.numeric(sub(":.*", "", nuevas_coords)),
      y = as.numeric(sub("^[^:]*:", "", nuevas_coords)),
      id = paste0("id_", siguiente)
    ))
  }
  clave_mapa <- paste(mapa$x, mapa$y, sep = ":")
  nuevos$id_estacion <- mapa$id[match(clave_nuevos, clave_mapa)]

  keep <- !(actual$year == year(d) & actual$mes == sprintf("%02d", month(d)))
  actual <- actual[keep, ]

  geom_nuevos <- nuevos$geom
  nuevos$geom <- NULL
  actual_df <- as.data.frame(actual)
  geom_actual <- st_geometry(actual)
  actual_df$geom <- NULL
  nuevos <- nuevos[, names(actual_df)]
  salida_df <- rbind(actual_df, nuevos)
  geom_todos <- c(geom_actual, geom_nuevos)
  salida <- st_sf(salida_df, geometry = st_sfc(geom_todos, crs = st_crs(actual)))
  st_write(salida, layer_path, driver = "GPKG",
           layer = basename(tools::file_path_sans_ext(cfg$layer)),
           delete_layer = TRUE, quiet = TRUE)
  message(variable, ": integrado ", format(d, "%Y-%m"), " (", sum(!keep),
          " filas previas reemplazadas, ", nrow(nuevos), " nuevas)")
  TRUE
}

cambios <- character()
backup_hecho <- FALSE
rollback <- function() {
  for (v in cambios) {
    archivo <- file.path(layers_dir, config[[v]]$layer)
    copia <- file.path(backup_dir, basename(archivo))
    if (file.exists(copia)) file.copy(copia, archivo, overwrite = TRUE)
  }
  if (backup_hecho && file.exists(file.path(backup_dir, "catalog.json"))) {
    file.copy(file.path(backup_dir, "catalog.json"), catalog_path, overwrite = TRUE)
  }
}

tryCatch({
  for (v in names(config)) {
    if (integrar(v)) cambios <- c(cambios, v)
  }
  if (!length(cambios)) {
    message("Sin periodos nuevos. Capas y catálogo sin cambios.")
  } else {
    for (v in cambios) {
      archivo <- file.path(layers_dir, config[[v]]$layer)
      file.copy(archivo, file.path(backup_dir, basename(archivo)), overwrite = TRUE)
    }
    file.copy(catalog_path, file.path(backup_dir, "catalog.json"), overwrite = TRUE)
    backup_hecho <- TRUE

    rscript <- file.path(R.home("bin"), "Rscript")
    for (step in c("prepare_data.R", "validate_data.R")) {
      status <- system2(rscript, c(shQuote(file.path(root, "scripts", step))))
      if (status != 0) stop("Falló ", step, " (código ", status, ")")
    }

    catalog_nuevo <- fromJSON(catalog_path, simplifyVector = FALSE)
    for (v in cambios) {
      anterior <- catalog$variables[[v]]$latest_period
      actual <- catalog_nuevo$variables[[v]]$latest_period
      esperado <- format(next_month(anterior), "%Y-%m")
      if (actual != esperado) stop("Catálogo inconsistente para ", v, ": ", actual, " != ", esperado)
    }
    message("Actualización completada: ", paste(cambios, collapse = ", "))
  }
}, error = function(e) {
  rollback()
  stop("Actualización fallida; cambios revertidos. Detalle: ", conditionMessage(e))
}, finally = {
  unlink(staging, recursive = TRUE)
})

message("Fin.")
