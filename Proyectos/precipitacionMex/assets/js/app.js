(function () {
  'use strict';

  const $ = (id) => document.getElementById(id);
  const state = {
    catalog: null,
    stations: {},
    series: {},
    variable: 'precipitation',
    periodo: null,
    selectedStation: null,
    territories: [null, null, null, null],
    layers: {},
    charts: {},
  };

  const mean = (a) => a.reduce((s, x) => s + x, 0) / a.length;
  const sd = (a) => {
    if (a.length < 2) return NaN;
    const m = mean(a);
    return Math.sqrt(a.reduce((s, x) => s + (x - m) ** 2, 0) / (a.length - 1));
  };
  const periodLabels = (years) => {
    const out = [];
    years.forEach((y) => {
      for (let m = 1; m <= 12; m++) out.push(`${y}-${String(m).padStart(2, '0')}`);
    });
    return out;
  };

  const dataURL = (p) => {
    const base = window.CLIMAMX_DATA_BASE || 'data/';
    return p.startsWith('data/') ? base + p.slice(5) : base + p;
  };
  const cajaActiva = () => {
    const r = document.querySelector('input[name="caja-activa"]:checked');
    return r ? Number(r.value) : 0;
  };

  async function loadJSON(url) {
    const key = dataURL(url);
    const embebido = window.CLIMAMX_DATA && window.CLIMAMX_DATA[key];
    if (embebido) return embebido;
    try {
      const r = await fetch(key);
      if (!r.ok) throw new Error(`${url}: HTTP ${r.status}`);
      return await r.json();
    } catch (err) {
      throw err;
    }
  }

  function escala(v) {
    if (v == null || Number.isNaN(v)) return '#9aa5b1';
    const max = state.variable === 'precipitation' ? 300 : 40;
    const t = Math.min(1, Math.max(0, v / max));
    const r = Math.round(255 - 178 * t);
    const g = Math.round(247 - 140 * t);
    const b = Math.round(235 - 180 * t);
    return `rgb(${r},${g},${b})`;
  }

  function valorEn(rowIndex, pos) {
    const v = state.series[state.variable].values[rowIndex][pos];
    return v == null || v === 'NA' ? NaN : Number(v);
  }

  function initMap(bounds) {
    const mexico = L.geoJSON(bounds);
    const map = L.map('mapa', {
      zoomControl: true,
      minZoom: 5,
      maxZoom: 18,
      maxBounds: mexico.getBounds().pad(0.12),
      maxBoundsViscosity: 1.0,
      preferCanvas: true,
    }).setView([23.6345, -102.5528], 5);

    const topo = L.tileLayer('https://server.arcgisonline.com/ArcGIS/rest/services/World_Topo_Map/MapServer/tile/{z}/{y}/{x}', {
      attribution: 'Tiles &copy; Esri', maxZoom: 18,
    });
    const satelital = L.tileLayer('https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}', {
      attribution: 'Tiles &copy; Esri', maxZoom: 18,
    });
    topo.addTo(map);
    state.map = map;
    state.base = { 'Topográfico': topo, 'Satelital': satelital };
    L.control.layers(state.base, null, { position: 'topright', collapsed: false }).addTo(map);
    state.drawn = L.featureGroup().addTo(map);
    state.territoryLayers = L.featureGroup().addTo(map);
    map.on('overlayadd overlayremove', () => state.territoryLayers.bringToFront());
    const draw = new L.Control.Draw({
      draw: {
        polyline: false, circle: false, circlemarker: false, marker: false,
        rectangle: { shapeOptions: { color: '#0b6e99' } },
        polygon: { shapeOptions: { color: '#0b6e99' } },
      },
      edit: false,
    });
    map.addControl(draw);
    map.on('draw:created', (e) => {
      const layer = e.layer;
      state.drawn.addLayer(layer);
      asignarTerritorio(layer.toGeoJSON());
    });
  }

  function cargarEstaciones() {
    if (state.layers[state.variable]) state.map.removeLayer(state.layers[state.variable]);
    if (!state.renderer) state.renderer = L.canvas({ padding: 0.3 });
    const data = state.stations[state.variable];
    const pos = state.periodo;
    const idx = new Map(state.series[state.variable].ids.map((id, i) => [String(id), i]));
    const markers = data.map((s) => {
      const i = idx.get(String(s.id));
      const v = i == null ? NaN : valorEn(i, pos);
      return L.circleMarker([s.lat, s.lon], {
        renderer: state.renderer,
        radius: 4, color: '#264653', weight: 0.6, fillColor: escala(v), fillOpacity: 0.85,
      }).bindPopup(`<b>${s.nombre || s.id}</b><br>${s.entidad}<br>${state.variable}: ${Number.isNaN(v) ? 'sin dato' : v}`);
    });
    state.layers[state.variable] = L.layerGroup(markers).addTo(state.map);
  }

  function poblarPeriodos() {
    const info = state.catalog.variables[state.variable];
    const years = state.series[state.variable].years;
    const labels = periodLabels(years);
    const fin = labels.indexOf(info.latest_period);
    const sel = $('periodo');
    sel.innerHTML = '';
    labels.slice(0, fin + 1).reverse().forEach((p) => {
      const o = document.createElement('option');
      o.value = p; o.textContent = p; sel.appendChild(o);
    });
    sel.value = info.latest_period;
    state.periodo = labels.indexOf(sel.value);
    sel.addEventListener('change', () => {
      state.periodo = labels.indexOf(sel.value);
      cargarEstaciones(); redibujarTerritorios();
    });
  }

  function asignarTerritorio(geojson, destino, nombre) {
    const slot = destino == null ? cajaActiva() : Number(destino);
    if (state.territories[slot] != null) {
      state.territoryLayers.clearLayers();
      state.territories.forEach((t, k) => {
        if (t && k !== slot) {
          const capa = L.geoJSON(t.geometry, {
            style: { color: ['#0b6e99', '#d97706', '#059669', '#7c3aed'][k], weight: 2, fillOpacity: 0.28 },
          });
          capa.eachLayer((sub) => {
            const txt = t.nombre || `Caja ${k + 1}`;
            sub.bindTooltip(txt, { sticky: true });
            sub.on('mouseover', () => sub.openTooltip());
            sub.on('mouseout', () => sub.closeTooltip());
          });
          state.territoryLayers.addLayer(capa);
          state.territoryLayers.bringToFront();
        }
      });
      state.territories[slot] = null;
    }
    const geometry = geojson.geometry || geojson;
    const varT = state.variable;
    const idx = new Map(state.series[varT].ids.map((id, i) => [String(id), i]));
    const values = [];
    state.stations[varT].forEach((st) => {
      if (!turf.booleanPointInPolygon([st.lon, st.lat], geometry)) return;
      const i = idx.get(String(st.id));
      if (i == null) return;
      const raw = state.series[varT].values[i][state.periodo];
      const v = raw == null || raw === 'NA' ? NaN : Number(raw);
      if (!Number.isNaN(v)) values.push(v);
    });
    state.territories[slot] = { geometry, values, variable: varT, nombre: nombre || `Caja ${slot + 1}` };
    const layer = L.geoJSON(geometry, {
      style: { color: ['#0b6e99', '#d97706', '#059669', '#7c3aed'][slot], weight: 2, fillOpacity: 0.28 },
    });
    layer.eachLayer((sub) => {
      const txt = nombre || `Caja ${slot + 1}`;
      sub.bindTooltip(txt, { sticky: true });
      sub.on('mouseover', () => sub.openTooltip());
      sub.on('mouseout', () => sub.closeTooltip());
    });
    state.territoryLayers.addLayer(layer);
    state.territoryLayers.bringToFront();
    const box = $(`territorio-${slot}`);
    box.classList.remove('vacio');
    box.querySelector('h4').textContent = `Caja ${slot + 1} · n=${values.length} · media=${values.length ? mean(values).toFixed(2) : '—'} · sd=${values.length > 1 ? sd(values).toFixed(2) : '—'}`;
    dibujarSerie(slot, geometry, idx, varT);
  }

  const fmt = (n) => n == null || !Number.isFinite(n) ? '—' : n.toFixed(2);
  const conSD = (m, d) => d == null || !Number.isFinite(d) || d === 0 ? fmt(m) : `${fmt(m)} ± ${fmt(d)}`;

  function colorAnio(anio, min, max) {
    const t = max === min ? 1 : (anio - min) / (max - min);
    const g = Math.round(215 - 215 * t);
    return `rgb(${g},${g},${g})`;
  }

  function indicesEn(geometry, idx, variable) {
    const out = [];
    state.stations[variable].forEach((s, i) => {
      if (!turf.booleanPointInPolygon([s.lon, s.lat], geometry) && idx.has(String(s.id))) return;
      const j = idx.get(String(s.id));
      if (j != null) out.push(j);
    });
    return out;
  }

  function dibujarSerie(slot, geometry, idx, variable) {
    const v0 = variable || state.variable;
    const years = state.series[v0].years;
    const n = years.length * 12;
    const t = state.territories[slot];
    const cacheKey = `${slot}|${v0}`;
    if (!t._series || t._seriesKey !== cacheKey) {
      if (!t._indices || t._indicesKey !== cacheKey) {
        t._indicesKey = cacheKey;
        t._indices = indicesEn(geometry, idx, v0);
      }
      const series = [];
      const seriesSD = [];
      for (let p = 0; p < n; p++) {
        const vals = [];
        for (const i of t._indices) {
          const raw = state.series[v0].values[i][p];
          const v = raw == null || raw === 'NA' ? NaN : Number(raw);
          if (!Number.isNaN(v)) vals.push(v);
        }
        series.push(vals.length ? mean(vals) : null);
        seriesSD.push(vals.length > 1 ? sd(vals) : 0);
      }
      t._series = { series, seriesSD };
      t._seriesKey = cacheKey;
    }
    const { series, seriesSD } = t._series;
    const chart = echarts.getInstanceByDom($(`grafica-${slot}`)) || echarts.init($(`grafica-${slot}`), null, { renderer: 'canvas' });
    state.charts[slot] = chart;
    const nombreY = v0 === 'precipitation' ? 'Precipitación diaria acumulada (mm)' : 'Temperatura media mensual (°C)';
    const mensual = document.querySelector(`[data-modo="${slot}"]`).checked;
    if (mensual) {
      const nombreYAnual = v0 === 'precipitation'
        ? 'Precipitación mensual acumulada (mm)'
        : 'Temperatura media mensual (°C)';
      const meses = ['Ene', 'Feb', 'Mar', 'Abr', 'May', 'Jun', 'Jul', 'Ago', 'Sep', 'Oct', 'Nov', 'Dic'];
      const lineas = years.map((anio, a) => ({
        name: String(anio),
        type: 'line',
        data: Array.from({ length: 12 }, (_, m) => series[a * 12 + m] ?? null),
        showSymbol: false,
        connectNulls: false,
        lineStyle: { color: colorAnio(anio, years[0], years[years.length - 1]), width: 1.6 },
        itemStyle: { color: colorAnio(anio, years[0], years[years.length - 1]) },
      }));
      chart.setOption({
        animation: false,
        grid: { left: 85, right: 20, top: 30, bottom: 40 },
        xAxis: { type: 'category', data: meses },
        yAxis: { type: 'value', name: nombreYAnual, nameLocation: 'middle', nameGap: 65, nameTextStyle: { fontSize: 11 } },
        series: lineas,
        legend: { top: 0, type: 'scroll' },
        tooltip: { trigger: 'axis', formatter: (ps) => {
          const v = ps.map((p) => {
            const anio = Number(p.seriesName);
            const a = years.indexOf(anio);
            const d = a >= 0 ? seriesSD[a * 12 + p.dataIndex] : null;
            return `${p.marker}${p.seriesName}: ${conSD(p.value, d)}`;
          });
          return `${ps[0].axisValue}<br/>${v.join('<br/>')}`;
        } },
      }, true);
    } else {
      chart.setOption({
        animation: false,
        grid: { left: 85, right: 20, top: 20, bottom: 40 },
        xAxis: { type: 'category', data: periodLabels(years), axisLabel: { interval: 23 } },
        yAxis: { type: 'value', name: nombreY, nameLocation: 'middle', nameGap: 65, nameTextStyle: { fontSize: 11 } },
        series: [{ type: 'line', data: series, showSymbol: false, smooth: true }],
        tooltip: { trigger: 'axis', formatter: (ps) => {
          const p = ps[0];
          return `${p.axisValue}<br/>${conSD(p.value, seriesSD[p.dataIndex])}`;
        } },
      }, true);
    }
  }

  function redibujarTerritorios() {
    state.territories.forEach((t, k) => {
      if (!t) return;
      const idx = new Map(state.series[state.variable].ids.map((id, i) => [String(id), i]));
      const cacheKey = `${k}|${state.variable}`;
      if (t._indicesKey !== cacheKey) {
        t._indicesKey = cacheKey;
        t._indices = indicesEn(t.geometry, idx, state.variable);
        t._series = null;
      }
      dibujarSerie(k, t.geometry, idx, state.variable);
      const info = state.catalog.variables[state.variable];
      const pos = state.periodo;
      const vals = [];
      for (const i of t._indices) {
        const v = valorEn(i, pos);
        if (!Number.isNaN(v)) vals.push(v);
      }
      const box = $(`territorio-${k}`);
      box.querySelector('h4').textContent = `Caja ${k + 1} · n=${vals.length} · media=${vals.length ? mean(vals).toFixed(2) : '—'} · sd=${vals.length > 1 ? sd(vals).toFixed(2) : '—'}`;
    });
  }

  function aviso(txt) {
    const el = $('estado-descarga');
    el.textContent = txt;
    setTimeout(() => { el.textContent = ''; }, 6000);
  }

  async function importarArchivo(file, destino) {
    const ext = file.name.split('.').pop().toLowerCase();
    if (ext !== 'geojson' && ext !== 'json') {
      throw new Error('Solo se aceptan archivos .geojson o .json');
    }
    if (file.size > 2 * 1024 * 1024) {
      throw new Error(`El archivo pesa ${(file.size / 1048576).toFixed(1)} MB. El límite es 2 MB; simplifica el GeoJSON (menos vértices).`);
    }
    let geojson;
    try { geojson = JSON.parse(await file.text()); }
    catch { throw new Error('El archivo no es un GeoJSON válido'); }
    if (!geojson || !['Feature', 'FeatureCollection', 'Polygon', 'MultiPolygon'].includes(geojson.type)) {
      throw new Error('GeoJSON inválido: se requiere Feature, FeatureCollection, Polygon o MultiPolygon');
    }
    const fc = geojson.type === 'FeatureCollection' ? geojson.features
      : geojson.type === 'Feature' ? [geojson]
      : [{ type: 'Feature', geometry: geojson, properties: {} }];
    if (!fc.length || !fc[0].geometry) throw new Error('Sin geometrías en el GeoJSON');
    const coords = fc[0].geometry.coordinates;
    const plano = JSON.stringify(coords).match(/-?\d+\.?\d*/g).map(Number);
    const lons = plano.filter((_, i) => i % 2 === 0);
    const lats = plano.filter((_, i) => i % 2 === 1);
    if (Math.min(...lons) < -180 || Math.max(...lons) > 180 || Math.min(...lats) < -90 || Math.max(...lats) > 90) {
      throw new Error('Coordenadas fuera de WGS 84. Reproyecta el GeoJSON a EPSG:4326 (lon/lat)');
    }
    const geoms = fc.map((f) => f.geometry).filter(Boolean);
    let geometria;
    if (geoms.length === 1) geometria = geoms[0];
    else {
      const poligonos = geoms.flatMap((g) => g.type === 'Polygon' ? [g.coordinates] : g.type === 'MultiPolygon' ? g.coordinates : []);
      if (!poligonos.length) throw new Error('El GeoJSON no contiene polígonos');
      geometria = { type: 'MultiPolygon', coordinates: poligonos };
    }
    const slot = destino == null ? cajaActiva() : Number(destino);
    asignarTerritorio(geometria, slot, `${file.name} · Caja ${slot + 1}`);
    aviso(`${geoms.length} geometría(s) combinadas en la Caja ${slot + 1} · EPSG:4326`);
  }

  function parseGPB(bytes) {
    if (bytes[0] === 71 && bytes[1] === 80) {
      const flags = bytes[3];
      const env = { 0: 0, 1: 32, 2: 48, 3: 64, 4: 80 }[flags & 7] ?? 0;
      bytes = bytes.subarray(8 + ((flags & 128) ? env : 0));
    }
    const dv = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
    let i = 0;
    const varint = () => { let v = 0, sh = 0, b; do { b = bytes[i++]; v |= (b & 127) << sh; sh += 7; } while (b & 128); return v; };
    const type = varint() & 7;
    const ring = () => {
      const n = varint(), coords = [];
      for (let j = 0; j < n; j++) coords.push([dv.getFloat64(i + j * 16, true), dv.getFloat64(i + j * 16 + 8, true)]);
      i += n * 16;
      if (coords.length && String(coords[0]) !== String(coords[coords.length - 1])) coords.push(coords[0]);
      return coords;
    };
    if (type === 7) return { type: 'Polygon', coordinates: [ring()] };
    if (type === 6) {
      const parts = [];
      while (i < bytes.length) parts.push(ring());
      return { type: 'MultiPolygon', coordinates: parts.map((p) => [p]) };
    }
    if (type === 2) return { type: 'LineString', coordinates: ring() };
    throw new Error(`Geometría GPKG no soportada (tipo ${type})`);
  }

  const csvCell = (v) => `"${String(v == null ? '' : v).replaceAll('"', '""')}"`;
  const csvRows = (rows) => rows.map((r) => r.map(csvCell).join(',')).join('\n');

  function descargarBlob(blob, nombre) {
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url; a.download = nombre;
    document.body.appendChild(a); a.click(); a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  }

  function guardarCSV(nombre, filas, comprimir) {
    const bytes = new TextEncoder().encode('\ufeff' + csvRows(filas) + '\n');
    if (!comprimir || !('CompressionStream' in window)) {
      descargarBlob(new Blob([bytes], { type: 'text/csv;charset=utf-8' }), nombre);
      return Promise.resolve(nombre);
    }
    const stream = new Blob([bytes]).stream().pipeThrough(new CompressionStream('gzip'));
    return new Response(stream).blob().then((blob) => {
      descargarBlob(blob, nombre + '.gz');
      return nombre + '.gz';
    });
  }

  function datosCompletos() {
    const filas = [['variable', 'id_estacion', 'nombre_estacion', 'clave_estacion', 'entidad', 'lon', 'lat', 'fecha', 'valor']];
    Object.keys(state.catalog.variables).forEach((v) => {
      const idx = new Map(state.series[v].ids.map((id, i) => [String(id), i]));
      const labels = periodLabels(state.series[v].years);
      state.stations[v].forEach((s) => {
        const i = idx.get(String(s.id));
        if (i == null) return;
        const row = state.series[v].values[i];
        row.forEach((v2, p) => {
          if (v2 == null || v2 === 'NA') return;
          filas.push([v, s.id, s.nombre || '', s.clave || '', s.entidad, s.lon, s.lat, labels[p], v2]);
        });
      });
    });
    return guardarCSV('climaMX_datos_completos.csv', filas, true).then(() => filas.length - 1);
  }

  function datosSeleccion() {
    const v = state.variable;
    const labels = periodLabels(state.series[v].years);
    const sel = null;
    const info = state.catalog.variables[v];
    const filas = [
      ['concepto', 'variable', 'periodo', 'estacion', 'territorio', 'n', 'media', 'sd', 'fecha', 'valor'],
      ['filtro_actual', v, info.latest_period, 'todas', '', '', '', '', '', ''],
    ];
    const idxAll = new Map(state.series[v].ids.map((id, i) => [String(id), i]));
    const pos = state.periodo;
    state.stations[v].forEach((s) => {
      if (sel && String(s.id) !== String(sel)) return;
      const i = idxAll.get(String(s.id));
      if (i == null) return;
      const val = state.series[v].values[i][pos];
      if (val == null || val === 'NA') return;
      filas.push(['observacion_filtro', v, labels[pos], s.nombre || s.id,
        '', 1, val, '', labels[pos], val]);
    });
    if (sel) {
      const idx = new Map(state.series[v].ids.map((id, i) => [String(id), i]));
      const i = idx.get(String(sel));
      const s = state.stations[v].find((x) => String(x.id) === String(sel));
      if (i != null) {
        state.series[v].values[i].forEach((val, p) => {
          if (val == null || val === 'NA') return;
          filas.push(['serie_estacion', v, labels[p], s ? `${s.nombre || s.id} (${s.entidad})` : sel, '', '', '', '', labels[p], val]);
        });
      }
    }
    state.territories.forEach((t, k) => {
      if (!t) return;
      filas.push(['territorio_resumen', t.variable, info.latest_period, '', `Territorio ${k + 1}`,
        t.values.length, t.values.length ? mean(t.values).toFixed(2) : '',
        t.values.length > 1 ? sd(t.values).toFixed(2) : '', '', '']);
      const years = state.series[t.variable].years;
      const idx = new Map(state.series[t.variable].ids.map((id, i) => [String(id), i]));
      const n = years.length * 12;
      for (let p = 0; p < n; p++) {
        const vals = [];
        state.stations[t.variable].forEach((s) => {
          if (!turf.booleanPointInPolygon([s.lon, s.lat], t.geometry)) return;
          const i = idx.get(String(s.id));
          if (i == null) return;
          const val2 = state.series[t.variable].values[i][p];
          const val = val2 == null || val2 === 'NA' ? NaN : Number(val2);
          if (!Number.isNaN(val)) vals.push(val);
        });
        if (vals.length) filas.push(['territorio_serie', t.variable, labels[p], '', `Territorio ${k + 1}`,
          vals.length, mean(vals).toFixed(2), vals.length > 1 ? sd(vals).toFixed(2) : '', labels[p], mean(vals).toFixed(2)]);
      }
    });
    guardarCSV('climaMX_seleccion.csv', filas);
    return filas.length - 1;
  }

  async function main() {
    try {
      state.catalog = await loadJSON('data/catalog.json');
      await Promise.all(Object.keys(state.catalog.variables).map(async (v) => {
        const info = state.catalog.variables[v];
        [state.stations[v], state.series[v]] = await Promise.all([
          loadJSON(info.stations_file), loadJSON(info.file),
        ]);
      }));
      const bounds = await loadJSON('data/boundaries/mexico.geojson');
      initMap(bounds);
      poblarPeriodos();
      cargarEstaciones();
      $('variable').addEventListener('change', (e) => {
        state.variable = e.target.value;
        poblarPeriodos(); cargarEstaciones(); redibujarTerritorios();
      });
      document.querySelectorAll('[data-importar]').forEach((btn) => {
        const slot = Number(btn.dataset.importar);
        const input = document.createElement('input');
        input.type = 'file'; input.accept = '.geojson,.json'; input.style.display = 'none';
        document.body.appendChild(input);
        input.addEventListener('change', async () => {
          if (!input.files[0]) return;
          const radio = document.querySelector(`input[name="caja-activa"][value="${slot}"]`);
          if (radio) radio.checked = true;
          try { await importarArchivo(input.files[0], slot); }
          catch (err) { aviso(`Error al importar: ${err.message}`); }
          input.value = '';
        });
        btn.onclick = () => input.click();
      });
      document.querySelectorAll('[data-modo]').forEach((sw) => {
        sw.addEventListener('change', () => redibujarTerritorios());
      });
      document.querySelectorAll('[data-png]').forEach((btn) => {
        const slot = Number(btn.dataset.png);
        btn.onclick = () => {
          const chart = state.charts[slot];
          if (!chart) { aviso('La caja aún no tiene un territorio.'); return; }
          const a = document.createElement('a');
          a.href = chart.getDataURL({ type: 'png', pixelRatio: 2, backgroundColor: '#fff' });
          a.download = `caja-${slot + 1}.png`;
          document.body.appendChild(a); a.click(); a.remove();
        };
      });
      $('descargar-completos').addEventListener('click', () => {
        try {
          datosCompletos().then((n) => aviso(`${n} observaciones descargadas`))
            .catch((err) => aviso(`Error: ${err.message}`));
        } catch (err) { aviso(`Error: ${err.message}`); }
      });
      $('descargar-seleccion').addEventListener('click', () => {
        try { aviso(`${datosSeleccion()} filas descargadas`); }
        catch (err) { aviso(`Error: ${err.message}`); }
      });
      window.climaMX = { state, asignarTerritorio, importarArchivo, mean, sd };
    } catch (err) {
      const d = document.createElement('div');
      d.className = 'panel error-datos';
      if (location.protocol === 'file:') {
        d.innerHTML = '<h4>No se pueden leer los datos abriendo el archivo directamente</h4>' +
          '<p>Los navegadores bloquean la lectura de archivos locales (<code>fetch</code>) cuando abres el HTML con doble clic. ' +
          'Sirve esta carpeta con un servidor estático y abre <code>http://localhost:8000/visualizador.html</code>:</p>' +
          '<pre>cd visualizador/_site && python3 -m http.server 8000</pre>' +
          '<p>Después abre <a href="http://localhost:8000/visualizador.html">http://localhost:8000/visualizador.html</a>.</p>';
      } else {
        d.textContent = `Error al cargar datos: ${err.message}`;
      }
      document.body.prepend(d);
    }
  }
  document.addEventListener('DOMContentLoaded', main);
})();
