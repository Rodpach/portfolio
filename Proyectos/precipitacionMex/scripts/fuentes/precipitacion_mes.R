#PRECIPITACION CONAGUA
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
                             "11", "12"), "010000Lluv.csv", sep = "")

enlaces3 = data.frame(enlace = enlaces2, year = sort(rep(años, 12)), mes = rep(mes, 14))

enlaces4 = list(NA)

for (i in 1:162) {
  enlaces4[[i]] = enlaces3[i,]
}

#DESCARGA DE DATOS Y AGREGAR AÑO Y MES
precipMex_list = lapply(enlaces4, function(x){
  y = read_csv(x[1,1])
  y$year = x$year
  y$mes = x$mes
  return(y)
})


#CHECAR QUE TODAS LAS COLUMNAS SE LLAMEN IGUAL
nombres_columnas = lapply(precipMex_list, function(x){
  y =  data.frame(lon = colnames(x)[1], lat = colnames(x)[2], ESTADO = colnames(x)[3],
                  CIVE_SIH = colnames(x)[4], NOMBRE_ESTACION = colnames(x)[5], fecha = colnames(x)[6],
  year = colnames(x)[7], mes = colnames(x)[8])
  return(y)
})


nombres_columnas = bind_rows(nombres_columnas)
nombres_columnas
apply(nombres_columnas, 2, unique)

#ACOMODAR LA UNICA CON ORDEN DE COLUMNAS INCORRECTO
precipMex_list[[124]] = precipMex_list[[124]][,c(2,3,5,1,4,6,7,8)]

precipMex_list[[67]] = precipMex_list[[67]][,-c(7:11)]
precipMex_list[[94]] = precipMex_list[[94]][,-c(7:8)]
precipMex_list[[115]] = precipMex_list[[115]][,-c(7,8)]

##
precipMex_list2 = list(NA)

precipMex_list2 = lapply(precipMex_list, function(x){
  colnames(x) = c("Lon", "Lat", "estado", "clave_estacion", "nombre_estacion", "precipitacion", "year", "mes") 
  return(x)
})

#
precipMex = bind_rows(precipMex_list2)

precipMex$Lon
precipMex$Lat
precipMex$estado



precipMex_id = count(precipMex, Lon, Lat)
precipMex_id$id_estacion = paste("id", 1:dim(precipMex_id)[1], sep = "_")
precipMex_id = precipMex_id[,-3]

precipMex = left_join(precipMex, precipMex_id)

precipMex_capa = st_as_sf(precipMex, coords = c("Lon", "Lat"), crs = 4326)


##
entidades = read_sf("INEGI_Mex_ent.shp") |> 
  st_transform(crs = st_crs(4326)) |>
  st_make_valid()


precipMex_capa = st_join(precipMex_capa, entidades, join = st_within)


##
precipMex_capa = select(precipMex_capa, 4,5,6,7,11)

precipMex_capa$fecha = my(paste(precipMex_capa$mes, precipMex_capa$year, sep = "/"))

#
write_sf(precipMex_capa, "precipMex_capa.gpkg")
#

precipMex_CDMX = filter(precipMex_capa, NOM_ENT == "Ciudad de México")
st_geometry(precipMex_CDMX) = NULL

write_csv(precipMex_CDMX, "precipMex_CDMX.csv")

ggplot(precipMex_CDMX, aes(fecha, precipitacion))+
  geom_line(aes(group = id_estacion, color = id_estacion), show.legend = F)+
  geom_point(aes(color = id_estacion), shape = 21, fill = "transparent", show.legend = F)+
  theme_classic()

group_by(precipMex_CDMX, year) |> summarise(precipitacion_m = mean(precipitacion),
                                                      precipitacion_sd = sd(precipitacion)) |> 
  ungroup() |> 
  write_csv("precipMex_CDMX_anual_CONAGUAestaciones.csv")

group_by(precipMex_CDMX, year, mes) |> summarise(precipitacion_m = mean(precipitacion),
                                                      precipitacion_sd = sd(precipitacion)) |>
  mutate(fecha = my(paste(mes, year, sep = "/"))) |>
  ggplot(aes(fecha, precipitacion_m))+
  geom_line(linewidth = 0.2, color = "red", linetype = 3)+
  geom_point(shape = 21, fill = "transparent", show.legend = F, size = 0.8)+
  geom_errorbar(aes(ymin = precipitacion_m-precipitacion_sd, ymax = precipitacion_m+precipitacion_sd), color = "gray", linewidth = 0.1)+
  scale_x_date(breaks = my(paste(rep(c("01", "03", "06", "09"),12), sort(rep(años,4)), sep = "/")))+
  scale_y_continuous(breaks = seq(0,500,50))+
  theme_classic()+
  labs(y = "Precipitación promedio (mm)", caption = "CDMX / @LRE_UNAM")+
  theme(
        axis.text = element_text(size = 6),
        axis.title = element_text(size = 10),
        panel.grid.major.y = element_blank(),
        panel.border = element_blank(),
        axis.ticks.y = element_blank(),
        axis.text.x = element_text(angle = 90, vjust = 0.5, hjust=1),
        axis.title.x = element_blank())

ggsave("precipitacionCDMX.jpg", width = 3.5*2, height = 3.5, dpi = 500)
  
#
mutate(precipMex_CDMX, fecha = my(paste(mes, year, sep = "/"))) |>
  ggplot(aes(fecha, precipitacion))+
  geom_line(linewidth = 0.2, color = "red", linetype = 3)+
  geom_point(shape = 21, fill = "transparent", show.legend = F, size = 0.8)+
  scale_x_date(breaks = my(paste(rep(c("01", "03", "06", "09"),12), sort(rep(años,4)), sep = "/")))+
  scale_y_continuous(breaks = seq(0,500,50))+
  theme_classic()+
  labs(y = "Precipitación promedio (mm)", caption = "CDMX / @LRE_UNAM")+
  facet_wrap(~id_estacion)+
  theme(
    axis.text = element_text(size = 6),
    axis.title = element_text(size = 10),
    panel.grid.major.y = element_blank(),
    panel.border = element_blank(),
    axis.ticks.y = element_blank(),
    axis.text.x = element_text(angle = 90, vjust = 0.5, hjust=1),
    axis.title.x = element_blank())


### ESTACIONES CDMX

filter(precipMex_capa, NOM_ENT == "Ciudad de México") |> select(id_estacion, geometry) |> unique() |> st_write("estaciones_cdmx.gpkg", append = F)

estaciones_cdmx = filter(precipMex_capa, NOM_ENT == "Ciudad de México") |> select(id_estacion, geometry) |> unique() 




###CDMX
precipMex_capa_CDMX = filter(precipMex_capa, NOM_ENT == "Ciudad de México")

#
st_as_sfc(st_bbox(estaciones_cdmx, crs = st_crs(4326))) |>
  st_write("estaciones_cdmx_bbox.gpkg", append = F)

#
st_as_sfc(st_bbox(estaciones_cdmx, crs = st_crs(4326))) |>
  st_make_grid(cellsize = c(0.204, 0.24), square = T) |> st_as_sf() |>
  st_write("estaciones_cdmx_bbox_grid.gpkg", append = F)

cdmx_bbox_grid = st_as_sfc(st_bbox(estaciones_cdmx, crs = st_crs(4326))) |>
  st_make_grid(cellsize = c(0.204, 0.24), square = T) |> st_as_sf()

cdmx_bbox_grid$id = 1:4
st_geometry(cdmx_bbox_grid) = "geometry"
cdmx_bbox_grid$posicion = c("surOeste", "sureste", "norOeste", "noreste")
st_write(cdmx_bbox_grid, "estaciones_cdmx_bbox_grid.gpkg", append = F)
##

estaciones_cdmx = st_join(estaciones_cdmx, cdmx_bbox_grid, join = st_within)

estaciones_cdmx_df = estaciones_cdmx
st_geometry(estaciones_cdmx_df) = NULL

##

precipMex_capa_CDMX = left_join(precipMex_capa_CDMX, estaciones_cdmx_df)

unique(precipMex_capa_CDMX$mes)

precipMex_capa_CDMX$temporada = ifelse(precipMex_capa_CDMX$mes %in% c("06", "07", "08", "09"), "Lluvias",
                                   ifelse(precipMex_capa_CDMX$mes %in% c("12", "01", "02", "03"), "Secas", "InterTemporada"))




##RESUMEM
group_by(precipMex_capa_CDMX, year, posicion) |> summarise(precipitacion_m = mean(precipitacion, na.rm = T)) |>
  ggplot(aes(year, precipitacion_m))+
  geom_point()+
  geom_line()+
  theme_classic()+
  labs(y = "Precipitación promedio (mm)", caption = "CDMX / @LRE_UNAM")+
  facet_wrap(~posicion, ncol = 2, nrow = 3)+
  theme(
    axis.text = element_text(size = 6),
    axis.title = element_text(size = 10),
    panel.grid.major.y = element_blank(),
    panel.border = element_blank(),
    axis.ticks.y = element_blank(),
    axis.text.x = element_text(angle = 90, vjust = 0.5, hjust=1),
    axis.title.x = element_blank())
ggsave("precipitacionCDMX_sectores.jpg", width = 3.5*2, height = 3.5*3, dpi = 500)

##
group_by(precipMex_capa_CDMX, year, temporada, posicion) |> summarise(precipitacion_m = mean(precipitacion, na.rm = T)) |>
  ungroup() |> mutate(year = factor(year, levels = unique(year))) |>
  ggplot(aes(year, precipitacion_m))+
  geom_point()+
  theme_classic()+
  labs(y = "Precipitación promedio (mm)", caption = "CDMX / @LRE_UNAM")+
  facet_grid(posicion~temporada)+
  theme(
    axis.text = element_text(size = 6),
    axis.title = element_text(size = 10),
    panel.grid.major.y = element_blank(),
    panel.border = element_blank(),
    axis.ticks.y = element_blank(),
    axis.text.x = element_text(angle = 90, vjust = 0.5, hjust=1),
    axis.title.x = element_blank())

ggsave("precipitacionCDMX_sectores_temporadas_punto.jpg", width = 3.5*3, height = 3.5*5, dpi = 500)

#
mutate(precipMex_capa_CDMX, year = factor(year, levels = unique(year))) |>
  filter(!is.na(posicion)) |> 
  ggplot(aes(year, precipitacion))+
  geom_boxplot()+
  theme_classic()+
  labs(y = "Precipitación (mm)", caption = "CDMX / @LRE_UNAM")+
  facet_grid(temporada~posicion)+
  theme(
    axis.text = element_text(size = 6),
    axis.title = element_text(size = 10),
    panel.grid.major.y = element_blank(),
    panel.border = element_blank(),
    axis.ticks.y = element_blank(),
    axis.text.x = element_text(angle = 90, vjust = 0.5, hjust=1),
    axis.title.x = element_blank())
ggsave("precipitacionCDMX_sectores_temporadas_boxplot.jpg", width = 3.5*3, height = 3.5*5, dpi = 500)
