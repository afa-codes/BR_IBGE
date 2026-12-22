#!/bin/bash
# Renderiza a população do Censo 2022 na grade DNGS de nível 18 (pixel de 4.096 m)
# Uso: make dngs2022_png_l18 (ou: DB=postgres://usuario@servidor/base OUT=arquivo.png bash step9b_dngs2022-buildPNG-l18.sh)
set -o pipefail   # falha do psql interrompe o script (e o make), em vez de gerar PNG vazio
DB=${DB:-postgres://postgres@localhost/ibge}
OUT=${OUT:-/tmp/dngs2022_l18.png}

psql $DB -qAt -v ON_ERROR_STOP=1 <<'EOF' | base64 -d > "$OUT"
SET postgis.gdal_enabled_drivers = 'PNG';
SET client_min_messages = warning;
WITH l18 AS (   -- hbig_truncbits(gid, n) MANTÉM n bits; n = 18 + bits de prefixo da cobertura
  SELECT fwa_br.hbig_truncbits(gid, 18 + (20 - fwa_br.hbig_level(fwa_br.hbig_truncbits(gid, 20)))) AS gid18,
         sum(pop::float8) AS pop
  FROM grid_ibge22.dngs_censo2022
  WHERE fwa_br.hbig_level(gid) > 18 AND pop IS NOT NULL
  GROUP BY 1
), pts AS (     -- centro de cada zona L18, só dentro do retângulo das coberturas
  SELECT g, pop FROM (SELECT fwa_br.decode_point(gid18) AS g, pop FROM l18 WHERE pop >= 0.5) t   -- só no desenho: zonas com menos de meia pessoa ficam vazias
  WHERE ST_Intersects(g, ST_MakeEnvelope(2715000, 7513432, 7957880, 11969880, 10857))
), pal(p, rgb) AS (VALUES          -- paleta "turbo": azul → ciano → verde → amarelo → vermelho
  (0.0,'52 61 162'),(0.1,'69 117 237'),(0.2,'54 170 249'),(0.3,'27 219 200'),(0.4,'72 248 130'),
  (0.5,'147 254 63'),(0.6,'210 233 53'),(0.7,'251 186 57'),(0.8,'248 120 28'),(0.9,'219 59 8'),(1.0,'165 20 1')
), cmap AS (                       -- cor no percentil p da população; lista em ordem DECRESCENTE
  SELECT string_agg(round(v::numeric,3) || ' ' || rgb || ' 255', chr(10) ORDER BY v DESC) || chr(10) || 'nv 0 0 0 0' AS txt
  FROM (SELECT DISTINCT ON (v) v, p, rgb FROM (
          SELECT percentile_disc(p) WITHIN GROUP (ORDER BY pop) AS v, p, rgb
          FROM pts, pal GROUP BY p, rgb) s
        ORDER BY v, p) d
)
SELECT encode(ST_AsPNG(ST_ColorMap(
  ST_SetValues(
    ST_AddBand(ST_MakeEmptyRaster(1280,1088,2715000,11969880,4096,-4096,0,0,10857),'32BF'::text,0,0),
    1, (SELECT array_agg((g, pop)::geomval) FROM pts)),
  1, (SELECT txt FROM cmap), 'INTERPOLATE')), 'base64');
EOF

status=$?
file "$OUT"
exit $status
