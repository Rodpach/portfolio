library(tidyverse)
library(sf)
library(lubridate)
library(tabulapdf)

#ARCHIVOS DE DATO ANUALES
anual_precip_files = as.list(paste("https://smn.conagua.gob.mx/tools/DATA/Climatolog%C3%ADa/Pron%C3%B3stico%20clim%C3%A1tico/Temperatura%20y%20Lluvia/PREC/",
1985:2026, ".pdf", sep = ""))


anual_precip_anos = 1985:2026

#DESCARGA DE TABLA DESDE LOS PDF
anual_precip = lapply(anual_precip_files, extract_tables)

#AGREGAR AÑO
for(i in 1:length(anual_precip)){
  anual_precip[[i]][[1]]$ano = anual_precip_anos[i]
}

#CONCATENAR
anual_precip_df = bind_rows(anual_precip)

#
anual_precip_df = anual_precip_df |> pivot_longer(Ene:Anual, names_to = "mes", values_to = "precipitacion") |> filter(mes != "Anual")

anual_precip_df$mes = factor(anual_precip_df$mes, levels = c("Jun", "Jul", "Ago", "Sep", "Oct", "Nov", "Dic", "Ene", "Feb", "Mar", "Abr", "May"))
#ASIGNAR TEMPERADA A MESES
unique(anual_precip_df$mes)

anual_precip_df$temporada = ifelse(anual_precip_df$mes %in% c("Jun", "Jul", "Ago", "Sep"), "Lluvias",
                                   ifelse(anual_precip_df$mes %in% c("Dic", "Ene", "Feb", "Mar"), "Secas", "InterTemporada")
                                   )

anual_precip_df$periodo = ifelse(anual_precip_df$ano %in% 1985:1989, "1985-1989",
                                   ifelse(anual_precip_df$ano %in% 1990:1994, "1990-1994",
                                          ifelse(anual_precip_df$ano %in% 1995:2000, "1995-2000",
                                                 ifelse(anual_precip_df$ano %in% 2001:2005, "2001-2005",
                                                               ifelse(anual_precip_df$ano %in% 2006:2010, "2006-2010",
                                                                      ifelse(anual_precip_df$ano %in% 2011:2015, "2011-2015",
                                                                             ifelse(anual_precip_df$ano %in% 2016:2020, "2016-2020",
                                                                                    ifelse(anual_precip_df$ano %in% 2021:2025, "2021-2025", NA))))))))


#
anual_precip_df_centro = filter(anual_precip_df, Estado %in% c("Ciudad de México", "Estado de México", "Morelos", "Puebla", "Tlaxcala", "Hidalgo"))


ggplot(anual_precip_df_centro, aes(x = mes, y = precipitacion))+
  geom_line(aes(group = ano, color = ano), linewidth = 0.3, linetype = 1)+
  geom_line(data = anual_precip_df_centro[anual_precip_df_centro$ano == 2026, ], aes(group = ano, color = "2026"), color = "red", linewidth = 0.3, linetype = 1)+
  geom_vline(xintercept = c("Oct", "Nov", "Abr", "May"), linetype = 3, linewidth = 0.2, color = "red")+
  theme_classic()+
  facet_wrap(~Estado)+
  labs(y = "Precipitación promedio (mm)", caption = "@LRE_UNAM", color = "Año")+
  theme(
    axis.text = element_text(size = 6),
    axis.title = element_text(size = 10),
    panel.grid.major.y = element_blank(),
    panel.border = element_blank(),
    axis.ticks.y = element_blank(),
    axis.text.x = element_text(angle = 90, vjust = 0.5, hjust=1),
    axis.title.x = element_blank())
ggsave("precipitacion_Centro_Anual85_26.jpg", width = 3.5*3, height = 3.5*2, dpi = 500)

#
anual_precip_df_centro_periodos = group_by(anual_precip_df_centro, Estado, periodo, temporada) |> summarise(precipitacion_m = mean(precipitacion, na.rm = T),
                                                                  precipitacion_sd = sd(precipitacion, na.rm = T)) |>
  ungroup() |> 
  mutate(periodo = factor(periodo, levels = c("1985-1989", "1990-1994", "1995-2000", "2001-2005", 
                                              "2006-2010", "2011-2015", "2016-2020", "2021-2025")))

anual_precip_df_centro_periodos = filter(anual_precip_df_centro_periodos, !is.na(precipitacion_m))

ggplot(anual_precip_df_centro_periodos, aes(x = periodo, y = precipitacion_m))+
  geom_point()+
  theme_classic()+
  facet_grid(Estado ~temporada, scales = "free")+
  labs(y = "Precipitación promedio (mm)", caption = "@LRE_UNAM", color = "Año")+
  theme(
    axis.text = element_text(size = 6),
    axis.title = element_text(size = 10),
    panel.grid.major.y = element_blank(),
    panel.border = element_blank(),
    axis.ticks.y = element_blank(),
    axis.text.x = element_text(angle = 90, vjust = 0.5, hjust=1),
    axis.title.x = element_blank())
ggsave("precipitacion_Centro_Anual85_25_Periodos_Point.jpg", width = 3.5*3, height = 3.5*6, dpi = 500)
#

##
ggplot(anual_precip_df_centro, aes(x = periodo, y = precipitacion))+
  geom_boxplot()+
  theme_classic()+
  facet_grid(Estado ~temporada, scales = "free")+
  labs(y = "Precipitación promedio (mm)", caption = "@LRE_UNAM", color = "Año")+
  theme(
    axis.text = element_text(size = 6),
    axis.title = element_text(size = 10),
    panel.grid.major.y = element_blank(),
    panel.border = element_blank(),
    axis.ticks.y = element_blank(),
    axis.text.x = element_text(angle = 90, vjust = 0.5, hjust=1),
    axis.title.x = element_blank())
ggsave("precipitacion_Centro_Anual85_25_Periodos_boxplot.jpg", width = 3.5*3, height = 3.5*6, dpi = 500)


## ACUMULADO
anual_precip_df_centro |> group_by(Estado, ano) |>
  summarise(precipitacion_acumulada = sum(precipitacion, na.rm = T)) |> 
  ungroup() |> 
  ggplot(aes(x = ano, y = precipitacion_acumulada))+
  geom_line(color = "black", linewidth = 0.5)+
  geom_point(size = 0.5, shape = 21, color = "black", fill = "white")+
  theme_classic()+
  scale_x_continuous(breaks= seq(1985, 2025, 5), limits = c(1985,2025))+
  facet_wrap(~Estado)+
  labs(y = "Precipitación anual (mm)", caption = "@LRE_UNAM", color = "Año")+
  theme(
    axis.text = element_text(size = 6),
    axis.title = element_text(size = 10),
    panel.grid.major.y = element_blank(),
    panel.border = element_blank(),
    axis.ticks.y = element_blank(),
    axis.text.x = element_text(angle = 90, vjust = 0.5, hjust=1),
    axis.title.x = element_blank())
ggsave("precipitacionAcumulada_Centro_Anual85_26.jpg", width = 3.5*3, height = 3.5*2, dpi = 500)

#ESTADOS CENTRO
estados_centro = list("Ciudad de México", "Estado de México", "Morelos", "Puebla", "Tlaxcala", "Hidalgo")

lapply(estados_centro, function(x){
anual_precip_df_centro |> filter(Estado == x) |> 
  group_by(ano) |>
  summarise(precipitacion_acumulada = sum(precipitacion, na.rm = T)) |> 
  ungroup() |> 
  ggplot(aes(x = ano, y = precipitacion_acumulada))+
  geom_line(color = "black", linewidth = 0.5)+
  geom_point(size = 0.5, shape = 21, color = "black", fill = "white")+
  theme_classic()+
  scale_x_continuous(breaks= seq(1985, 2025, 5), limits = c(1985,2025))+
  labs(y = "Precipitación anual (mm)", caption = "@LRE_UNAM", color = "Año", subtitle = x)+
  theme(
    axis.text = element_text(size = 6),
    axis.title = element_text(size = 10),
    panel.grid.major.y = element_blank(),
    panel.border = element_blank(),
    axis.text.x = element_text(angle = 90, vjust = 0.5, hjust=1),
    axis.title.x = element_blank())
 ggsave(paste0("PrecipAnual/",x,"_","precipitacionAcumulada_Centro_Anual85_26.jpg"), width = 3.5, height = 3.5, dpi = 500)
})

#JUNIOS LLUVIOSOS
estados_centro = list("Ciudad de México", "Estado de México", "Morelos", "Puebla", "Tlaxcala", "Hidalgo")

#
anual_precip_df_centro |>
  group_by(Estado, ano) |>
  mutate(precipitacion_acumulada = sum(precipitacion, na.rm = T)) |>
  ungroup() |> 
  filter(precipitacion_acumulada > 750 | ano == 2026, mes == "Jun", Estado == "Ciudad de México") |>
  ggplot(aes(x = ano, y = precipitacion))+
  geom_col(color = "black", linewidth = 0.5)+
  theme_classic()+
  scale_x_continuous(breaks= c(seq(1985, 2026, 3), 2026), limits = c(1985, 2027))+
  labs(y = "Precipitación (mm)", caption = "@LRE_UNAM", color = "Año", subtitle = "CDMX: Junios de años >750 mm anual")+
  theme(
    axis.text = element_text(size = 6),
    axis.title = element_text(size = 10),
    panel.grid.major.y = element_blank(),
    panel.border = element_blank(),
    axis.text.x = element_text(angle = 90, vjust = 0.5, hjust=1),
    axis.title.x = element_blank())
ggsave(paste0("PrecipAnual/Junios_precipitacion_750_85_26.jpg"), width = 3.5, height = 3.5, dpi = 500)
