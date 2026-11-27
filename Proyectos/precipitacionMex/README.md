# ClimaMX · Visualizador de precipitación y temperatura

Producto independiente y estático. No requiere R en el servidor.

## Estructura

- `visualizador.qmd`: documento y toda su configuración (sin `_quarto.yml` propio).
- `assets/`: CSS, JS y librerías vendorizadas (Leaflet, Leaflet.draw, Turf, ECharts).
- `data/`: derivados generados (estaciones, series, límites, catálogo).
- `scripts/`: `prepare_data.R`, `validate_data.R` y `update_data.R`. Son los únicos scripts necesarios. `scripts/fuentes/` conserva los R originales como referencia histórica, sin ejecutarlos.
- `capas/`: los dos GPKG y el shapefile fuente, necesarios para actualizar pero no para renderizar. No se incluye `morelia.gpkg` (polígono de prueba) ni `data/_backup/` (copias temporales).

Esta carpeta es la unidad portable: cópiala completa a `Proyectos/precipitacionMex/` del portafolio. No lleva `_quarto.yml` para que Quarto use la configuración del website raíz.

## Generar datos

```bash
Rscript scripts/prepare_data.R
Rscript scripts/validate_data.R
```

`prepare_data.R` deriva `latest_period` del máximo real en cada GPKG, así que el catálogo nunca queda desfasado.

## Actualización mensual automática

```bash
Rscript scripts/update_data.R
```

El script:

1. Lee el último periodo de `data/catalog.json`.
2. Descarga el CSV siguiente para cada variable (`...010000Lluv.csv` / `...010000TMed.csv`).
3. Valida cabecera, coordenadas y valores.
4. Asigna `id_estacion` por coordenadas, preservando los IDs históricos y creando nuevos solo para coordenadas inéditas.
5. Reemplaza de forma idempotente las filas del periodo en el GPKG (sin duplicar).
6. Regenera estaciones, series y catálogo, y valida el resultado.
7. Si algo falla, restaura las capas y el catálogo desde `data/_backup/`.

No modifica nada si no hay periodos nuevos: distingue HTTP 404 (mes aún no publicado) de HTTP 500 (caso observado en meses futuros), error de red o respuesta no CSV, y explica la causa en cada mensaje. Para probar sin descargar, `update_data.R --no-download` usa los CSV ya presentes en `data/_incoming/`.

Para contexto completo de traspaso, próximos pasos y decisiones a preservar, ver `docs/HANDOFF.md` en la raíz del proyecto.

## Renderizar

En esta carpeta, sin `_quarto.yml` propio:

```bash
quarto render visualizador.qmd
```

El QMD declara su tema, CSS y librerías en el encabezado, por lo que el HTML generado trae todo lo que necesita y no requiere post-render. No hay rutas absolutas ni dependencias de un directorio de salida fijo.

Para integrarlo en el portafolio:

1. Copiar esta carpeta completa a `portfolio/Proyectos/precipitacionMex/`.
2. Añadir solo estas dos líneas a `project.resources` en el `_quarto.yml` raíz del portafolio: `- Proyectos/precipitacionMex/assets` y `- Proyectos/precipitacionMex/data`. No añadir la carpeta completa: eso copiaría `capas/` y `scripts/` al `_site`.
3. Desde la raíz del portafolio, renderizar en este orden: `quarto render Proyectos/precipitacionMex/visualizador.qmd` y luego `quarto render Proyectos/precipitacionMex.qmd`. Así `_site` contiene el visor, sus recursos y la tarjeta con el iframe.

`scripts/validate_data.R` funciona sin las capas GPKG (valida solo los derivados), y el render funciona igual en la ruta original que en una copia aislada.

El HTML resultante se puede abrir con doble clic (`file://`): `data/embed.js`, generado automáticamente por `prepare_data.R`, contiene una copia de los derivados y se usa cuando el navegador bloquea `fetch` de archivos locales. Si por algún motivo falta el embed, la interfaz muestra instrucciones para servir la carpeta con `python3 -m http.server`.

## Uso

1. Elegir variable y periodo.
2. Dibujar un rectángulo o polígono con la barra de Leaflet.draw para crear un territorio.
3. Importar un **GeoJSON** con el botón «Importar GeoJSON» de la caja correspondiente: el polígono se dibuja en el mapa con su relleno y borde, se calculan las estadísticas de las estaciones dentro de él y aparece con un tooltip con el nombre del archivo y la caja. Varias geometrías se combinan en un solo territorio en la caja activa. Funciona abriendo el HTML con doble clic.
4. Elegir la **caja activa** antes de dibujar o subir una capa: el polígono se asigna o reemplaza en esa caja. 
5. Activar «Series mensuales por año (± Desviación estándar)» en cualquier caja: muestra una línea por año (ene–dic) con gradiente de gris claro a negro; el año más reciente (2026) se dibuja en negro. Se puede alternar en cualquier momento.
6. Cambiar el fondo dentro del mapa con el control de capas: «Topográfico» (por defecto) y «Satelital», ambos de Esri y sin API key.
7. Descargar la imagen PNG de cada caja.
8. Descargar los datos completos (CSV comprimido con gzip) o la selección activa (CSV: filtro y territorios con sus series y estadísticas).

## Notas

- Las capas importadas deben estar en **EPSG:4326 (WGS 84, lon/lat)** y pesar **menos de 2 MB**. Si vienen en UTM u otra proyección, o exceden el tamaño, reproyéctalas y simplifícalas antes de cargarlas.
- Rendimiento de gráficas: las estaciones dentro de cada territorio se calculan una sola vez y la serie se guarda en caché; cambiar el switch solo redibuja ECharts con datos ya listos. Las animaciones de ECharts están desactivadas para evitar tirones en equipos modestes.
- Rendimiento: los datos embebidos (`data/embed.js`, ~6 MB) se analizan al abrir el HTML y el mapa dibuja ~2000 estaciones por variable. Se usa un renderer Canvas de Leaflet (un solo `<canvas>` en vez de miles de `<path>` SVG) para reducir la carga en equipos modestes; aun así, el primer arranque puede tardar un segundo o más y conviene abrir el HTML localmente, sin servirlo por red.
- El mapa tiene `minZoom=5` y `maxBounds` alrededor de México, así que no se puede alejar ni desplazarse fuera del territorio.
- El hover de las gráficas muestra la media y su desviación estándar con el formato `199.12 ± 1.20` (máximo dos decimales). La desviación es la de las estaciones del territorio en ese mes. En el modo anual, cada punto guarda su desviación dentro del dato, de modo que el hover no depende de campos internos de ECharts y no se congela.
- Cada registro de `precipitacion` es el acumulado del mes, presentado como «precipitación diaria acumulada (mm)»: el total caído en ese mes. Al activar «Series mensuales por año (± Desviación estándar)» se muestra ese mismo total mes a mes para cada año. `Tmed` es la temperatura media mensual (°C).
- Las medias y desviaciones estándar son muestrales (denominador n−1), consistentes con los scripts originales.
- Los duplicados `(id_estacion, fecha)` se conservan en los GPKG; en la serie densa prevalece la última observación.
- `id_estacion` no es comparable entre lluvia y temperatura; cada variable tiene su propio catálogo de estaciones.
- Las dos capas base son teselas remotas públicas que no requieren API key: Esri World Topo y Esri World Imagery. Requieren conexión; los límites estatales se dibujan además desde el GeoJSON local.
