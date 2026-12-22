--
-- CONVERSÃO DA GRADE ESTATÍSTICA IBGE (Censo 2022) PARA A GRADE DNGS DO BRASIL (DGGS-4N),
-- com propagação do erro de ponderação e do erro de localização.
-- Referência da grade DNGS / DGGS-4N: https://github.com/AddressForAll/DGGS-4N
--
-- Requer o Censo 2022 carregado no schema grid_ibge22 (make censo2022). Instalação: make dngs2022.
-- As funções devolvem zonas identificadas por (cover_id, i, j, level). O identificador de zona (gid bigint)
-- é obtido pelo encode do framework DNGS do Brasil, fwa_br.encode(x, y, level), aplicado ao canto
-- inferior esquerdo da zona, dado por dngs_zone_xy(cover_id, i, j, level); a geometria da zona, quando
-- necessária, sai do decode do mesmo framework e não precisa ser armazenada.
-- Coordenadas em EPSG:10857 (SIRGAS 2000 / Brazil Albers).
--
-- Modelo: a população de cada célula IBGE é espalhada pela própria célula suavizada por um núcleo
-- triangular de meia-largura p_suav·W (seção 2), o que evita o batimento entre a grade IBGE de 1000 m
-- e a grade DNGS de 1024 m; a fração f de uma célula atribuída a uma zona é a probabilidade de um
-- domicílio da célula estar na zona. A variância da zona é a soma de n·f·(1−f), com o domicílio como
-- unidade (para pop, corrigida pelo tamanho médio do domicílio). Com p_suav = 0 o método é a
-- ponderação por área usual.
--
-- Uso típico (células IBGE de 1 km -> nível 20; de 200 m -> nível 24; suavização completa; zonas sem dados
-- como NULL), gerando a tabela final <gid, pop, dom_ocu, pop_dp, dom_ocu_dp>:
--
--   CREATE TABLE grid_ibge22.dngs_censo2022 AS
--     SELECT fwa_br.encode(z.x, z.y, t.level) AS gid, t.pop, t.dom_ocu, t.pop_dp, t.dom_ocu_dp
--     FROM (
--       SELECT * FROM grid_ibge22.dngs_from_ibge(5, 1024, 1024, 20, 0.5, true)
--       UNION ALL
--       SELECT * FROM grid_ibge22.dngs_from_ibge(6, 256, 256, 24, 0.5, true)
--       UNION ALL
--       SELECT * FROM grid_ibge22.dngs_nulls(20, 500.0)
--     ) t,
--     LATERAL grid_ibge22.dngs_zone_xy(t.cover_id, t.i, t.j, t.level) z;
--   ALTER TABLE grid_ibge22.dngs_censo2022 ADD PRIMARY KEY (gid);
--
-- Os valores saem como real (4 bytes), suficiente para a precisão dos dados; ao somar muitas zonas,
-- converta antes para double precision, ex. sum(pop::float8), pois sum() de real acumula em real.
--
-- O resultado é multirresolução: uma zona de nível 20 guarda só a contribuição das células IBGE de 1 km;
-- o total da sua área é ela mais as descendentes de nível 24 (agregação hierárquica exata).
--

-------------------------------------------------------------------------------
-- 1. Células de cobertura DNGS do Brasil (L0 e filhas do "0" fantasma), em EPSG:10857.
--    (i, j) da saída contam a partir do canto (x0, y0) de cada cobertura.

DROP TABLE IF EXISTS grid_ibge22.dngs_cover CASCADE;
CREATE TABLE grid_ibge22.dngs_cover (
  cover_id text PRIMARY KEY,  -- código hexadecimal da cobertura
  x0 int NOT NULL,            -- canto SW
  y0 int NOT NULL,
  sx int NOT NULL,            -- largura (m)
  sy int NOT NULL             -- altura (m)
);
INSERT INTO grid_ibge22.dngs_cover (cover_id, x0, y0, sx, sy) VALUES
  ('0N', 7433592,  8824152,  524288,  262144),
  ('0P', 7433592, 11183448,  524288,  262144),
  ('0T', 4812152,  7513432,  524288,  262144),
  ('1',  3763576,  7775576, 1048576, 1048576),
  ('2',  6909304,  9872728, 1048576, 1048576),
  ('3',  3763576,  8824152, 1048576, 1048576),
  ('4',  4812152,  7775576, 1048576, 1048576),
  ('5',  5860728,  7775576, 1048576, 1048576),
  ('6',  4812152,  8824152, 1048576, 1048576),
  ('7',  5860728,  8824152, 1048576, 1048576),
  ('8',  2715000,  9872728, 1048576, 1048576),
  ('9',  3763576,  9872728, 1048576, 1048576),
  ('a',  2715000, 10921304, 1048576, 1048576),
  ('b',  3763576, 10921304, 1048576, 1048576),
  ('c',  4812152,  9872728, 1048576, 1048576),
  ('d',  5860728,  9872728, 1048576, 1048576),
  ('e',  4812152, 10921304, 1048576, 1048576),
  ('f',  5860728, 10921304, 1048576, 1048576);

-------------------------------------------------------------------------------
-- 2. Núcleo de suavização (anti-aliasing)
--
-- A grade IBGE (1000 m e 200 m) e a grade DNGS (potências de 2: 1024 m, 256 m...) têm passos
-- quase iguais e incomensuráveis. A ponderação por área pura (densidade uniforme dentro de cada
-- célula IBGE, descontínua nas bordas) gera um batimento (moiré) de período 1000·1024/24 ≈ 42,7 km:
-- perto da fase em que as bordas quase coincidem, cada zona leva uma fatia estreita da célula
-- vizinha, e o mapa ganha linhas de zonas com valores muito pequenos.
--
-- O remédio é reconstruir a densidade de forma contínua antes de integrar nas zonas: a população de
-- cada célula IBGE de lado W é espalhada pela convolução da própria célula com um núcleo triangular
-- de meia-largura b = p_suav·W (o triângulo é a convolução de duas caixas de largura b). Com p_suav = 1
-- a densidade é um B-spline quadrático por eixo, que anula as frequências da grade IBGE; na prática,
-- p_suav = 0,5 (padrão) já leva o batimento ao nível do ruído espalhando bem menos a população. Cada célula conserva a sua massa total (Σf = 1); o custo é espalhar
-- a população até b metros além da célula (desvio-padrão do núcleo: b/√6 ≈ 0,41·W por eixo).
-- Com p_suav = 0 o método é a ponderação por área usual.
--
-- G é a segunda primitiva do núcleo triangular (G' = CDF do núcleo), que torna a fração de
-- sobreposição uma soma de quatro termos, em aritmética pura.

CREATE OR REPLACE FUNCTION grid_ibge22.gtri(u float8, b float8) RETURNS float8 AS $f$
  SELECT CASE WHEN b <= 0 OR u >= b THEN greatest(u, 0)
              WHEN u <= -b THEN 0
              WHEN u < 0 THEN (u + b)^3 / (6*b*b)
              ELSE u + (b - u)^3 / (6*b*b) END
$f$ LANGUAGE SQL IMMUTABLE PARALLEL SAFE;

-- Fração, num eixo, da massa de uma célula [s0,s1) suavizada pelo núcleo triangular de meia-largura b
-- que cai na zona [t0,t1). Com b = 0 é a fração de sobreposição usual (interseção / lado da célula).
DROP FUNCTION IF EXISTS grid_ibge22.overlap1d(float8, float8, float8, float8, float8);
CREATE FUNCTION grid_ibge22.overlap1d(s0 float8, s1 float8, t0 float8, t1 float8, b float8)
RETURNS float8 AS $f$
  SELECT ( grid_ibge22.gtri(t1-s0,b) - grid_ibge22.gtri(t1-s1,b)
         - grid_ibge22.gtri(t0-s0,b) + grid_ibge22.gtri(t0-s1,b) ) / (s1-s0)
$f$ LANGUAGE SQL IMMUTABLE PARALLEL SAFE;

DROP FUNCTION IF EXISTS grid_ibge22.gint(float8, float8);
DROP FUNCTION IF EXISTS grid_ibge22.ncdf(float8);

-------------------------------------------------------------------------------
-- 3. Conversão

DROP FUNCTION IF EXISTS grid_ibge22.dngs_from_ibge(int, int, int, int, float8);
DROP FUNCTION IF EXISTS grid_ibge22.dngs_from_ibge(int, int, int, int, float8, boolean);
CREATE FUNCTION grid_ibge22.dngs_from_ibge(
  p_ibge_level int,            -- células IBGE de origem: 5 (1 km), 6 (200 m) ou NULL (ambas)
  p_dx int,                    -- largura da zona DNGS de destino (m), potência de 2
  p_dy int,                    -- altura da zona DNGS de destino (m), potência de 2
  p_level int,                 -- nível DNGS correspondente (ex.: 1024x1024 = 20; 256x256 = 24)
  p_suav float8 DEFAULT 0.5,   -- meia-largura do núcleo de suavização, em fração do lado da célula IBGE;
                               -- 0,5 = recomendado; 1 = B-spline quadrático; 0 = ponderação por área pura
  p_dp boolean DEFAULT false   -- calcula os desvios-padrão (senão pop_dp e dom_ocu_dp saem NULL)
) RETURNS TABLE (
  cover_id text,
  i int,                       -- índice da zona em x, a partir de x0 da cobertura
  j int,                       -- índice da zona em y, a partir de y0 da cobertura
  level int,
  pop real,                    -- valor esperado (fracionário); cálculo interno em double precision
  dom_ocu real,
  pop_dp real,                 -- desvio-padrão de pop (NULL se p_dp é falso)
  dom_ocu_dp real              -- desvio-padrão de dom_ocu (NULL se p_dp é falso)
) AS $f$
  WITH src AS (
    SELECT c.pop, c.dom_ocu,
           xy[1]-h AS sx0, xy[1]+h AS sx1,
           xy[2]-h AS sy0, xy[2]+h AS sy1,
           2*h*greatest(coalesce(p_suav,0),0) AS b      -- meia-largura do núcleo (m)
    FROM grid_ibge22.censo2022_info c,
         LATERAL (SELECT grid_ibge22.gid_to_xyLcenter(c.gid) AS xy) a,
         LATERAL (SELECT grid_ibge22.level_to_size(xy[3])/2.0 AS h) hh
    WHERE NOT c.is_cache
      AND (p_ibge_level IS NULL OR (c.gid & 7) = p_ibge_level)
      AND (c.pop > 0 OR c.dom_ocu > 0)
  ), w AS (
    SELECT k.cover_id, zi, zj, s.pop, s.dom_ocu,
           grid_ibge22.overlap1d(sx0, sx1, k.x0 + zi*p_dx::float8, k.x0 + (zi+1)*p_dx::float8, s.b)
         * grid_ibge22.overlap1d(sy0, sy1, k.y0 + zj*p_dy::float8, k.y0 + (zj+1)*p_dy::float8, s.b) AS f
    FROM src s
      -- coberturas que a célula IBGE ampliada pelo núcleo (b) intersecta:
      JOIN grid_ibge22.dngs_cover k
        ON sx1 + s.b > k.x0 AND sx0 - s.b < k.x0 + k.sx
       AND sy1 + s.b > k.y0 AND sy0 - s.b < k.y0 + k.sy,
      -- zonas atingidas, presas ao interior da cobertura:
      LATERAL generate_series(
         greatest(0, floor((sx0 - s.b - k.x0)/p_dx::float8)::int),
         least(k.sx/p_dx - 1, ceil((sx1 + s.b - k.x0)/p_dx::float8)::int - 1) ) zi,
      LATERAL generate_series(
         greatest(0, floor((sy0 - s.b - k.y0)/p_dy::float8)::int),
         least(k.sy/p_dy - 1, ceil((sy1 + s.b - k.y0)/p_dy::float8)::int - 1) ) zj
  )
  SELECT cover_id, zi, zj, p_level,
         SUM(w.pop * f)::real,
         SUM(w.dom_ocu * f)::real,
         CASE WHEN p_dp THEN
           sqrt(SUM( CASE WHEN w.dom_ocu > 0 THEN f*(1-f) * w.pop::float8*w.pop / w.dom_ocu
                          ELSE w.pop * f * (1-f) END ))::real END,
         CASE WHEN p_dp THEN sqrt(SUM(w.dom_ocu * f * (1-f)))::real END
  FROM w
  WHERE f > 1e-9
  GROUP BY cover_id, zi, zj
$f$ LANGUAGE SQL STABLE PARALLEL SAFE;

COMMENT ON FUNCTION grid_ibge22.dngs_from_ibge
  IS 'Converte pop e dom_ocu da Grade Estatística IBGE (censo2022_info) para zonas DNGS (cover_id, i, j, level) de p_dx x p_dy metros, com suavização anti-aliasing (p_suav) e, opcionalmente, desvios-padrão (p_dp).';

-------------------------------------------------------------------------------
-- 4. Zonas sem dados (NULL)
--
-- Convenção: zona com zero habitantes e zero domicílios NÃO tem linha (o zero é presumido);
-- zona sem interseção com a grade do IBGE (oceano, países vizinhos) tem linha com valores NULL.
-- As zonas NULL são gravadas no nível mais grosseiro possível (quadtree mínima): uma zona inteiramente
-- fora da grade IBGE vira uma única linha, e só a vizinhança da fronteira desce até p_level_max.
--
-- Geometria da hierarquia DNGS do Brasil (deduzida das coberturas): no nível L a zona mede
-- 2^ax × 2^ay metros, com ax = 20 − floor(L/2) e ay = 20 − ceil(L/2); níveis pares são quadrados,
-- ímpares são retângulos horizontais (largura = 2 × altura). Nível 20 = 1024 × 1024 m.
-- A pegada da grade IBGE é a união das suas células de 1 km (inclusive as subdivididas em 200 m).
--
-- p_margin: amplia a pegada em metros, para ficar coerente com o espalhamento da suavização em
-- dngs_from_ibge (use p_suav·1000, ex. 500 para p_suav = 0,5; 0 quando p_suav for 0).

DROP FUNCTION IF EXISTS grid_ibge22.dngs_nulls(int, float8);
CREATE FUNCTION grid_ibge22.dngs_nulls(
  p_level_max int DEFAULT 20,   -- nível mais fino das zonas NULL
  p_margin float8 DEFAULT 0     -- ampliação da pegada IBGE (m)
) RETURNS TABLE (
  cover_id text, i int, j int, level int,
  pop real, dom_ocu real, pop_dp real, dom_ocu_dp real
) AS $f$
DECLARE
  dx int := (2^(20 - p_level_max/2))::int;
  dy int := (2^(20 - (p_level_max+1)/2))::int;
  l int;
BEGIN
  DROP TABLE IF EXISTS _dngs_cov;
  -- zonas cobertas no nível mais fino: as que intersectam alguma célula IBGE de 1 km
  CREATE TEMP TABLE _dngs_cov AS
  SELECT DISTINCT k.cover_id AS cid, p_level_max AS lv, zi AS zi, zj AS zj
  FROM (
    SELECT (c.gid/1000000000)::int AS x0, ((c.gid/10) % 100000000)::int AS y0  -- canto inferior esquerdo
    FROM grid_ibge22.censo2022_info c
    WHERE c.gid % 10 = 5
  ) s
  JOIN grid_ibge22.dngs_cover k
    ON s.x0 + 1000 + p_margin > k.x0 AND s.x0 - p_margin < k.x0 + k.sx
   AND s.y0 + 1000 + p_margin > k.y0 AND s.y0 - p_margin < k.y0 + k.sy,
  LATERAL generate_series(
     greatest(0, floor((s.x0 - p_margin - k.x0)/dx::float8)::int),
     least(k.sx/dx - 1, ceil((s.x0 + 1000 + p_margin - k.x0)/dx::float8)::int - 1) ) zi,
  LATERAL generate_series(
     greatest(0, floor((s.y0 - p_margin - k.y0)/dy::float8)::int),
     least(k.sy/dy - 1, ceil((s.y0 + 1000 + p_margin - k.y0)/dy::float8)::int - 1) ) zj;

  -- sobe a hierarquia: zona coberta no nível l-1 se alguma filha está coberta no nível l
  -- (l ímpar: filhas dividem a altura, pai = (i, j/2); l par: dividem a largura, pai = (i/2, j))
  FOR l IN REVERSE p_level_max .. 1 LOOP
    INSERT INTO _dngs_cov
    SELECT DISTINCT c.cid, l-1,
           CASE WHEN l % 2 = 0 THEN c.zi/2 ELSE c.zi END,
           CASE WHEN l % 2 = 1 THEN c.zj/2 ELSE c.zj END
    FROM _dngs_cov c JOIN grid_ibge22.dngs_cover k ON k.cover_id = c.cid
    WHERE c.lv = l
      AND l - 1 >= 40 - round(ln(k.sx::float8*k.sy)/ln(2))::int;  -- não sobe acima do nível da cobertura
  END LOOP;

  RETURN QUERY
  -- coberturas inteiramente fora da grade IBGE
  SELECT k.cover_id, 0, 0, 40 - round(ln(k.sx::float8*k.sy)/ln(2))::int,
         NULL::real, NULL::real, NULL::real, NULL::real
  FROM grid_ibge22.dngs_cover k
  WHERE NOT EXISTS (SELECT 1 FROM _dngs_cov c WHERE c.cid = k.cover_id)
  UNION ALL
  -- filhas não cobertas de zonas cobertas
  SELECT p.cid, ch.ci, ch.cj, p.lv + 1,
         NULL::real, NULL::real, NULL::real, NULL::real
  FROM _dngs_cov p,
    LATERAL (SELECT CASE WHEN (p.lv+1) % 2 = 0 THEN 2*p.zi + d ELSE p.zi END AS ci,
                    CASE WHEN (p.lv+1) % 2 = 1 THEN 2*p.zj + d ELSE p.zj END AS cj
             FROM (VALUES (0),(1)) v(d)) ch
  WHERE p.lv < p_level_max
    AND NOT EXISTS (SELECT 1 FROM _dngs_cov c
                    WHERE c.cid = p.cid AND c.lv = p.lv + 1 AND c.zi = ch.ci AND c.zj = ch.cj);

  DROP TABLE IF EXISTS _dngs_cov;
END;
$f$ LANGUAGE plpgsql;

COMMENT ON FUNCTION grid_ibge22.dngs_nulls
  IS 'Zonas DNGS (cover_id, i, j, level) sem interseção com a grade IBGE, no nível mais grosseiro possível, com valores NULL.';

-------------------------------------------------------------------------------
-- Canto de uma zona: ponto de entrada para o encode do framework DNGS.
-- Pela convenção de borda da DNGS (intervalos semiabertos [x0,x1) e [y0,y1); o vértice de origem e as duas
-- arestas que partem dele pertencem à zona), o canto inferior esquerdo identifica a zona sem ambiguidade.
-- Dimensões da zona no nível L: 2^(20 − floor(L/2)) × 2^(20 − ceil(L/2)) metros.

CREATE OR REPLACE FUNCTION grid_ibge22.dngs_zone_xy(
  p_cover_id text, p_i int, p_j int, p_level int,
  OUT x int, OUT y int
) AS $f$
  SELECT k.x0 + p_i * (2^(20 - p_level/2))::int,
         k.y0 + p_j * (2^(20 - (p_level+1)/2))::int
  FROM grid_ibge22.dngs_cover k
  WHERE k.cover_id = p_cover_id
$f$ LANGUAGE SQL STABLE PARALLEL SAFE;

COMMENT ON FUNCTION grid_ibge22.dngs_zone_xy
  IS 'Canto inferior esquerdo (EPSG:10857) da zona DNGS (cover_id, i, j, level), para uso com fwa_br.encode(x, y, level).';

-- Uso, gerando a tabela final com o identificador do framework DNGS:
--
--   CREATE TABLE grid_ibge22.dngs_censo2022 AS
--     SELECT fwa_br.encode(z.x, z.y, t.level) AS gid, t.pop, t.dom_ocu, t.pop_dp, t.dom_ocu_dp
--     FROM (
--       SELECT * FROM grid_ibge22.dngs_from_ibge(5, 1024, 1024, 20, 0.5, true)
--       UNION ALL
--       SELECT * FROM grid_ibge22.dngs_from_ibge(6, 256, 256, 24, 0.5, true)
--       UNION ALL
--       SELECT * FROM grid_ibge22.dngs_nulls(20, 500.0)
--     ) t,
--     LATERAL grid_ibge22.dngs_zone_xy(t.cover_id, t.i, t.j, t.level) z;
--   ALTER TABLE grid_ibge22.dngs_censo2022 ADD PRIMARY KEY (gid);

-------------------------------------------------------------------------------
-- 5. Conferência (opcional): as duas passadas devem somar 203.002.064 habitantes e 72.546.543
--    domicílios, se o mosaico de coberturas abranger toda a população; a diferença é o que ficou de fora.
--
-- SELECT round(sum(pop::float8)) pop, round(sum(dom_ocu::float8)) dom_ocu FROM (
--   SELECT pop, dom_ocu FROM grid_ibge22.dngs_from_ibge(5, 1024, 1024, 20)
--   UNION ALL
--   SELECT pop, dom_ocu FROM grid_ibge22.dngs_from_ibge(6, 256, 256, 24)
-- ) t;

-------------------------------------------------------------------------------
-- 6. Testes
--
-- 6.1. Testes das funções de suavização (rápidos, rodam a cada instalação).

DO $tests$
DECLARE
  s float8;
BEGIN
  RAISE NOTICE '6.1. Testando gtri e overlap1d...';
  ASSERT grid_ibge22.overlap1d(0,200,100,356,0) = 0.5,          '6.1.4. b=0: metade da célula na zona';
  ASSERT grid_ibge22.overlap1d(0,200,-56,100,0) = 0.5,          '6.1.5. b=0: a outra metade';
  ASSERT grid_ibge22.overlap1d(0,200,300,556,0) = 0,            '6.1.6. b=0: zona sem interseção';
  ASSERT grid_ibge22.overlap1d(0,1000,0,1000,0) = 1,            '6.1.7. b=0: zona igual à célula';
  FOR s IN SELECT unnest(array[0, 50, 200, 1000]) LOOP
    ASSERT abs( (SELECT sum(grid_ibge22.overlap1d(0,1000,k*256.0,(k+1)*256.0,s)) FROM generate_series(-10,10) k) - 1 ) < 1e-9,
           format('6.1.8. conservação: soma das frações num eixo = 1 (b=%s)', s);
  END LOOP;
  ASSERT abs(grid_ibge22.overlap1d(0,1000,0,1000,1000) - 2.0/3) < 1e-12,
         '6.1.1. b=W: 2/3 da massa fica na própria célula, por eixo';
  ASSERT abs(grid_ibge22.overlap1d(0,1000,1000,2000,1000) - 1.0/6) < 1e-12,
         '6.1.2. b=W: 1/6 vai para cada vizinha, por eixo';
  ASSERT grid_ibge22.overlap1d(0,1000,2000,3000,1000) = 0,      '6.1.3. b=W: nada além de uma célula';
  ASSERT (SELECT (x,y) = (5031288,7774552) FROM grid_ibge22.dngs_zone_xy('0T',214,255,20)),
         '6.1.10. dngs_zone_xy: canto da zona ("0T", 214, 255) no nível 20';
  ASSERT (SELECT (x,y) = (4689016,8032088) FROM grid_ibge22.dngs_zone_xy('1',3615,1002,24)),
         '6.1.11. dngs_zone_xy: canto da zona ("1", 3615, 1002) no nível 24';
  ASSERT (SELECT (x,y) = (6909304,9872728) FROM grid_ibge22.dngs_zone_xy('2',0,0,0)),
         '6.1.12. dngs_zone_xy: a zona (0, 0) no nível da cobertura é o seu canto';
END;
$tests$ LANGUAGE plpgsql;

-- 6.2. Verificação de partição (lenta: varre todas as células IBGE de 1 km; rodar com make dngs2022_check).
-- No nível p_level_max, a área das zonas NULL somada à das zonas cobertas pela grade IBGE
-- deve ser exatamente a área total das células de cobertura, sem zona NULL sobre zona coberta.

CREATE OR REPLACE FUNCTION grid_ibge22.dngs_check_partition(p_level_max int DEFAULT 12)
RETURNS text AS $f$
DECLARE
  dx int := (2^(20 - p_level_max/2))::int;
  dy int := (2^(20 - (p_level_max+1)/2))::int;
  a_null float8;
  a_cov float8;
  a_total float8;
  n_conflito bigint;
BEGIN
  DROP TABLE IF EXISTS _dngs_chk_cov;
  CREATE TEMP TABLE _dngs_chk_cov AS
  SELECT DISTINCT k.cover_id, zi AS i, zj AS j
  FROM (SELECT (gid/1000000000)::int AS x0, ((gid/10) % 100000000)::int AS y0
        FROM grid_ibge22.censo2022_info WHERE gid % 10 = 5) s
  JOIN grid_ibge22.dngs_cover k
    ON s.x0 + 1000 > k.x0 AND s.x0 < k.x0 + k.sx AND s.y0 + 1000 > k.y0 AND s.y0 < k.y0 + k.sy,
  LATERAL generate_series(greatest(0, floor((s.x0 - k.x0)/dx::float8)::int),
                          least(k.sx/dx - 1, ceil((s.x0 + 1000 - k.x0)/dx::float8)::int - 1)) zi,
  LATERAL generate_series(greatest(0, floor((s.y0 - k.y0)/dy::float8)::int),
                          least(k.sy/dy - 1, ceil((s.y0 + 1000 - k.y0)/dy::float8)::int - 1)) zj;

  DROP TABLE IF EXISTS _dngs_chk_null;
  CREATE TEMP TABLE _dngs_chk_null AS SELECT * FROM grid_ibge22.dngs_nulls(p_level_max, 0);

  SELECT sum(2^(40 - level)) INTO a_null FROM _dngs_chk_null;
  SELECT count(*)::float8 * dx * dy INTO a_cov FROM _dngs_chk_cov;
  SELECT sum(sx::float8 * sy) INTO a_total FROM grid_ibge22.dngs_cover;
  SELECT count(*) INTO n_conflito
  FROM _dngs_chk_null n JOIN _dngs_chk_cov c
    ON c.cover_id = n.cover_id AND n.level = p_level_max AND c.i = n.i AND c.j = n.j;

  DROP TABLE IF EXISTS _dngs_chk_cov;
  DROP TABLE IF EXISTS _dngs_chk_null;
  IF coalesce(a_null,0) + a_cov <> a_total OR n_conflito > 0 THEN
    RAISE EXCEPTION 'Partição DNGS inválida no nível %: NULL % + cobertas % <> total % m², conflitos %',
      p_level_max, a_null, a_cov, a_total, n_conflito;
  END IF;
  RETURN format('Partição DNGS ok no nível %s: %s m² sem dados + %s m² cobertos = %s m²',
                p_level_max, a_null, a_cov, a_total);
END;
$f$ LANGUAGE plpgsql;
