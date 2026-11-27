# TEMPERATURA
library(tidyverse)
library(sf)
library(lubridate)
library(tabulizer)
#DEFINIR AÑOS Y ES
años = 2013:2026
mes = c("01", "02", "03", "04", "05",
        "06", "07", "08", "09", "10",
        "11", "12")


#CREAR TABLA CON ENLACES Y AÑOS PARA DESCARGAR
enlaces1 = paste("https://smn.conagua.gob.mx/tools/RESOURCES/com_archivo_datos_resumenes/",
                2013:2026, sep = "")
enlaces2 = paste(sort(rep(enlaces1,12)), c("01", "02", "03", "04", "05",
                             "06", "07", "08", "09", "10",
                             "11", "12"), "010000TMed.csv", sep = "")

enlaces3 = data.frame(enlace = enlaces2, year = sort(rep(años, 12)), mes = rep(mes, 14))

enlaces4 = list(NA)

for (i in 1:163) {
  enlaces4[[i]] = enlaces3[i,]
}

#DESCARGA DE DATOS Y AGREGAR AÑO Y MES
temppMex_list = lapply(enlaces4, function(x){
  y = read_csv(x[1,1])
  y$year = x$year
  y$mes = x$mes
  return(y)
})


#CHECAR QUE TODAS LAS COLUMNAS SE LLAMEN IGUAL
nombres_columnas = lapply(temppMex_list, function(x){
  y =  data.frame(lon = colnames(x)[1], lat = colnames(x)[2], CIVE_SIH = colnames(x)[3], ESTADO = colnames(x)[4],
                  NOMBRE_ESTACION = colnames(x)[5], Tmed = colnames(x)[6],
  year = colnames(x)[7], mes = colnames(x)[8])
  return(y)
})


nombres_columnas = bind_rows(nombres_columnas)
nombres_columnas
apply(nombres_columnas, 2, unique)

##
tempMex_list2 = list(NA)

tempMex_list2 = lapply(temppMex_list, function(x){
  colnames(x) = c("Lon", "Lat", "clave_estacion", "estado", "nombre_estacion", "Tmed", "year", "mes") 
  return(x)
})

#
tempMex = bind_rows(tempMex_list2)


tempMex_id = count(tempMex, Lon, Lat)
tempMex_id$id_estacion = paste("id", 1:dim(tempMex_id)[1], sep = "_")
tempMex_id = tempMex_id[,-3]

tempMex = left_join(tempMex, tempMex_id)

tempMex = na.omit(tempMex)

tempMex_capa = st_as_sf(tempMex, coords = c("Lon", "Lat"), crs = 4326)

write_sf(tempMex_capa, "tempMex_capa.gpkg")

tempMex_capa = read_sf("tempMex_capa.gpkg")


##
entidades = read_sf("INEGI_Mex_ent.shp") |> 
  st_transform(crs = st_crs(4326)) |>
  st_make_valid()


tempMex_capa = st_join(tempMex_capa, entidades, join = st_within)


##
tempMex_capa = select(tempMex_capa, 1,3,4,5,6,7,11)

tempMex_capa$fecha = my(paste(tempMex_capa$mes, tempMex_capa$year, sep = "/"))

#
write_sf(tempMex_capa, "tempMex_capa.gpkg", append = F)
#
