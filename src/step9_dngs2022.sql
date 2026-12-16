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
-- Modelo: cada domicílio está em posição uniforme desconhecida na sua célula IBGE, e a coordenada
-- usada pelo IBGE tem erro gaussiano de desvio p_sigma (metros, por eixo). A fração f de uma célula
-- IBGE atribuída a uma zona DNGS é a probabilidade de o domicílio estar na zona; a variância da zona
-- é a soma de n·f·(1−f), com o domicílio como unidade (para pop, corrigida pelo tamanho médio do domicílio).
-- Com p_sigma = 0 o método é a ponderação por área usual.
--
-- Uso típico (células IBGE de 1 km -> nível 20; de 200 m -> nível 24; σ = 10 m; zonas sem dados como NULL),
-- gerando a tabela final <gid, pop, dom_ocu, pop_dp, dom_ocu_dp>:
--
--   CREATE TABLE grid_ibge22.dngs_censo2022 AS
--     SELECT fwa_br.encode(z.x, z.y, t.level) AS gid, t.pop, t.dom_ocu, t.pop_dp, t.dom_ocu_dp
--     FROM (
--       SELECT * FROM grid_ibge22.dngs_from_ibge(5, 1024, 1024, 20, 10.0)
--       UNION ALL
--       SELECT * FROM grid_ibge22.dngs_from_ibge(6, 256, 256, 24, 10.0)
--       UNION ALL
--       SELECT * FROM grid_ibge22.dngs_nulls(20, 40.0)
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
-- 2. Funções auxiliares de probabilidade

-- CDF da normal padrão (PostgreSQL não tem erf nativo; Abramowitz-Stegun 7.1.26, erro < 1,5e-7)
CREATE OR REPLACE FUNCTION grid_ibge22.ncdf(z float8) RETURNS float8 AS $f$
  SELECT CASE WHEN z IS NULL THEN NULL WHEN z > 8 THEN 1.0 WHEN z < -8 THEN 0.0 ELSE
    0.5 * (1 + sign(x) * (1 - ((((1.061405429*t - 1.453152027)*t + 1.421413741)*t - 0.284496736)*t + 0.254829592)*t * exp(-x*x)))
  END
  FROM (SELECT z/sqrt(2.0) AS x, 1/(1 + 0.3275911*abs(z/sqrt(2.0))) AS t) a
$f$ LANGUAGE SQL IMMUTABLE PARALLEL SAFE;

-- Primitiva de Φ(u/σ): G(u) = u·Φ(u/σ) + σ·φ(u/σ); com σ = 0 vira max(u, 0)
CREATE OR REPLACE FUNCTION grid_ibge22.gint(u float8, sigma float8) RETURNS float8 AS $f$
  SELECT CASE WHEN sigma <= 0 THEN greatest(u,0)
    WHEN u/sigma > 8 THEN u WHEN u/sigma < -8 THEN 0
    ELSE u*grid_ibge22.ncdf(u/sigma) + sigma*exp(-0.5*(u/sigma)^2)/sqrt(2*pi()) END
$f$ LANGUAGE SQL IMMUTABLE PARALLEL SAFE;

-- Probabilidade, num eixo, de um ponto uniforme em [s0,s1) deslocado por erro N(0,σ²) cair em [t0,t1).
-- Com σ = 0 é a fração de sobreposição usual (comprimento da interseção / lado da origem).
CREATE OR REPLACE FUNCTION grid_ibge22.overlap1d(s0 float8, s1 float8, t0 float8, t1 float8, sigma float8)
RETURNS float8 AS $f$
  SELECT ( grid_ibge22.gint(t1-s0,sigma) - grid_ibge22.gint(t1-s1,sigma)
         - grid_ibge22.gint(t0-s0,sigma) + grid_ibge22.gint(t0-s1,sigma) ) / (s1-s0)
$f$ LANGUAGE SQL IMMUTABLE PARALLEL SAFE;

-------------------------------------------------------------------------------
-- 3. Conversão

DROP FUNCTION IF EXISTS grid_ibge22.dngs_from_ibge(int, int, int, int, float8);
CREATE FUNCTION grid_ibge22.dngs_from_ibge(
  p_ibge_level int,          -- células IBGE de origem: 5 (1 km), 6 (200 m) ou NULL (ambas)
  p_dx int,                  -- largura da zona DNGS de destino (m), potência de 2
  p_dy int,                  -- altura da zona DNGS de destino (m), potência de 2
  p_level int,               -- nível DNGS correspondente (ex.: 1024x1024 = 20; 256x256 = 24)
  p_sigma float8 DEFAULT NULL -- desvio do erro de localização, por eixo (m); 0 = só ponderação;
                              -- NULL = só ponderação, sem calcular os desvios (pop_dp e dom_ocu_dp saem NULL)
) RETURNS TABLE (
  cover_id text,
  i int,                     -- índice da zona em x, a partir de x0 da cobertura
  j int,                     -- índice da zona em y, a partir de y0 da cobertura
  level int,
  pop real,                  -- valor esperado (fracionário); cálculo interno em double precision
  dom_ocu real,
  pop_dp real,               -- desvio-padrão de pop (NULL se p_sigma é NULL)
  dom_ocu_dp real            -- desvio-padrão de dom_ocu (NULL se p_sigma é NULL)
) AS $f$
  WITH src AS (
    SELECT c.pop, c.dom_ocu,
           xy[1]-h AS sx0, xy[1]+h AS sx1,
           xy[2]-h AS sy0, xy[2]+h AS sy1
    FROM grid_ibge22.censo2022_info c,
         LATERAL (SELECT grid_ibge22.gid_to_xyLcenter(c.gid) AS xy) a,
         LATERAL (SELECT grid_ibge22.level_to_size(xy[3])/2 AS h) b
    WHERE NOT c.is_cache
      AND (p_ibge_level IS NULL OR (c.gid & 7) = p_ibge_level)
      AND (c.pop > 0 OR c.dom_ocu > 0)
  ), w AS (
    SELECT k.cover_id, zi, zj, s.pop, s.dom_ocu,
           grid_ibge22.overlap1d(sx0, sx1, k.x0 + zi*p_dx::float8, k.x0 + (zi+1)*p_dx::float8, coalesce(p_sigma,0))
         * grid_ibge22.overlap1d(sy0, sy1, k.y0 + zj*p_dy::float8, k.y0 + (zj+1)*p_dy::float8, coalesce(p_sigma,0)) AS f
    FROM src s
      -- coberturas que a célula IBGE (ampliada em 4σ) intersecta:
      JOIN grid_ibge22.dngs_cover k
        ON sx1 + 4*coalesce(p_sigma,0) > k.x0 AND sx0 - 4*coalesce(p_sigma,0) < k.x0 + k.sx
       AND sy1 + 4*coalesce(p_sigma,0) > k.y0 AND sy0 - 4*coalesce(p_sigma,0) < k.y0 + k.sy,
      -- zonas atingidas, presas ao interior da cobertura:
      LATERAL generate_series(
         greatest(0, floor((sx0 - 4*coalesce(p_sigma,0) - k.x0)/p_dx::float8)::int),
         least(k.sx/p_dx - 1, ceil((sx1 + 4*coalesce(p_sigma,0) - k.x0)/p_dx::float8)::int - 1) ) zi,
      LATERAL generate_series(
         greatest(0, floor((sy0 - 4*coalesce(p_sigma,0) - k.y0)/p_dy::float8)::int),
         least(k.sy/p_dy - 1, ceil((sy1 + 4*coalesce(p_sigma,0) - k.y0)/p_dy::float8)::int - 1) ) zj
  )
  SELECT cover_id, zi, zj, p_level,
         SUM(w.pop * f)::real,
         SUM(w.dom_ocu * f)::real,
         CASE WHEN p_sigma IS NOT NULL THEN
           sqrt(SUM( CASE WHEN w.dom_ocu > 0 THEN f*(1-f) * w.pop::float8*w.pop / w.dom_ocu
                          ELSE w.pop * f * (1-f) END ))::real END,
         CASE WHEN p_sigma IS NOT NULL THEN sqrt(SUM(w.dom_ocu * f * (1-f)))::real END
  FROM w
  WHERE f > 1e-9
  GROUP BY cover_id, zi, zj
$f$ LANGUAGE SQL STABLE PARALLEL SAFE;

COMMENT ON FUNCTION grid_ibge22.dngs_from_ibge
  IS 'Converte pop e dom_ocu da Grade Estatística IBGE (censo2022_info) para zonas DNGS (cover_id, i, j, level) de p_dx x p_dy metros, com desvios-padrão do erro de ponderação e de localização (p_sigma).';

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
-- p_margin: amplia a pegada em metros, para ficar coerente com o vazamento do erro de localização
-- em dngs_from_ibge (use 4·σ, ex. 40 para σ = 10; 0 quando p_sigma for 0 ou NULL).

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
--       SELECT * FROM grid_ibge22.dngs_from_ibge(5, 1024, 1024, 20, 10.0)
--       UNION ALL
--       SELECT * FROM grid_ibge22.dngs_from_ibge(6, 256, 256, 24, 10.0)
--       UNION ALL
--       SELECT * FROM grid_ibge22.dngs_nulls(20, 40.0)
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
-- 6.1. Testes das funções de probabilidade (rápidos, rodam a cada instalação).

DO $tests$
DECLARE
  s float8;
BEGIN
  RAISE NOTICE '6.1. Testando ncdf, gint e overlap1d...';
  ASSERT abs(grid_ibge22.ncdf(0) - 0.5) < 1e-9,                 '6.1.1. ncdf(0) = 0,5';
  ASSERT abs(grid_ibge22.ncdf(1.959964) - 0.975) < 1e-6,        '6.1.2. ncdf(1,96) = 0,975';
  ASSERT grid_ibge22.ncdf(9) = 1 AND grid_ibge22.ncdf(-9) = 0,  '6.1.3. caudas da ncdf';
  ASSERT grid_ibge22.overlap1d(0,200,100,356,0) = 0.5,          '6.1.4. σ=0: metade da célula na zona';
  ASSERT grid_ibge22.overlap1d(0,200,-56,100,0) = 0.5,          '6.1.5. σ=0: a outra metade';
  ASSERT grid_ibge22.overlap1d(0,200,300,556,0) = 0,            '6.1.6. σ=0: zona sem interseção';
  ASSERT grid_ibge22.overlap1d(0,1000,0,1000,0) = 1,            '6.1.7. σ=0: zona igual à célula';
  FOR s IN SELECT unnest(array[0, 5, 10, 50]) LOOP
    ASSERT abs( (SELECT sum(grid_ibge22.overlap1d(0,200,k*256.0,(k+1)*256.0,s)) FROM generate_series(-5,5) k) - 1 ) < 1e-9,
           format('6.1.8. conservação: soma das frações num eixo = 1 (σ=%s)', s);
  END LOOP;
  ASSERT (SELECT (x,y) = (5031288,7774552) FROM grid_ibge22.dngs_zone_xy('0T',214,255,20)),
         '6.1.10. dngs_zone_xy: canto da zona ("0T", 214, 255) no nível 20';
  ASSERT (SELECT (x,y) = (4689016,8032088) FROM grid_ibge22.dngs_zone_xy('1',3615,1002,24)),
         '6.1.11. dngs_zone_xy: canto da zona ("1", 3615, 1002) no nível 24';
  ASSERT (SELECT (x,y) = (6909304,9872728) FROM grid_ibge22.dngs_zone_xy('2',0,0,0)),
         '6.1.12. dngs_zone_xy: a zona (0, 0) no nível da cobertura é o seu canto';
  ASSERT abs(1 - grid_ibge22.overlap1d(0,200,0,200,5)^2 - 0.0399) < 0.001,
         '6.1.9. σ=5 m: cerca de 4% de troca com vizinhas numa célula de 200 m';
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
