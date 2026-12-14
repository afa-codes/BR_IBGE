--
-- Grade IBGE Compacta - CENSO 2010: partes específicas do censo.
-- Requer a biblioteca step4_prepareGridLibs.sql instalada no schema grid_ibge10.
--

CREATE TABLE grid_ibge10.censo2010_info (
  gid bigint NOT NULL PRIMARY KEY,  -- valif for all levels
  pop int NOT NULL,   -- can be SUM()
  pop_fem_perc smallint NOT NULL, -- CHECK(pop_fem_perc BETWEEN 0 AND 100),
  dom_ocu int NOT NULL, -- can be a SUM()
  is_cache boolean NOT NULL DEFAULT true
  --, has_urban boolean -- for aggregated levels and 200m occupation class
  -- or info JSONb ...Check memory usage and need for optional informations
);
COMMENT ON TABLE grid_ibge10.censo2010_info
  IS 'Informações do Censo de 2010 organizadas pela Grade Estatística do IBGE, com células identificadas pelo gid decimal (gid = X·10⁹ + Y·10 + nível)'
;
COMMENT ON COLUMN grid_ibge10.censo2010_info.gid IS 'ID com informação embutida, em decimal: X (7 dígitos) e Y (8 dígitos) do ponto de referência da célula em EPSG:10857, e o nível no último dígito';
COMMENT ON COLUMN grid_ibge10.censo2010_info.pop IS 'População total dentro da célula';
COMMENT ON COLUMN grid_ibge10.censo2010_info.pop_fem_perc IS 'Percentual da população feminina';
COMMENT ON COLUMN grid_ibge10.censo2010_info.dom_ocu IS 'Domicílios ocupados - particulares permanentes, particulares improvisados e coletivos';
COMMENT ON COLUMN grid_ibge10.censo2010_info.is_cache IS 'Indica que os dados não são originais da célula, são apenas totalizações em cache';

---------------------------
-- drop FUNCTION grid_ibge10.original_ibge_rebuild;
CREATE FUNCTION grid_ibge10.original_ibge_rebuild(
  p_gid bigint,
  p_limit bigint DEFAULT 10 -- CUIDADO, com NULL leva horas ou dias!
) RETURNS TABLE (
    gid bigint,             id_unico text,
    nome_1km text,          nome_5km text,
    nome_10km text,         nome_50km text,
    nome_100km text,        nome_500km text,
    quadrante text,
    masc integer,           fem integer,
    pop integer,            dom_ocu integer,
    geom geometry
) AS $f$
  SELECT gid, -- non-original
         grid_ibge10.gid_to_name(gid) AS id_unico,
         grid_ibge10.gid_to_name( grid_ibge10.gid_to_gid(gid,5) ) AS nome_1km,
         grid_ibge10.gid_to_name( grid_ibge10.gid_to_gid(gid,4) ) AS nome_5km,
         grid_ibge10.gid_to_name( grid_ibge10.gid_to_gid(gid,3) ) AS nome_10km,
         grid_ibge10.gid_to_name( grid_ibge10.gid_to_gid(gid,2) ) AS nome_50km,
         grid_ibge10.gid_to_name( grid_ibge10.gid_to_gid(gid,1) ) AS nome_100km,
         grid_ibge10.gid_to_name( grid_ibge10.gid_to_gid(gid,0) ) AS nome_500km,
         grid_ibge10.gid_to_quadrante_text(gid) quadrante,
         pop-fem AS masc,
         fem,
         pop,
         dom_ocu,
         grid_ibge10.draw_cell(gid) geom
  FROM (
   SELECT *,
          ROUND(pop*pop_fem_perc::real/100.0)::int AS fem
   FROM grid_ibge10.censo2010_info
   WHERE NOT(is_cache) -- level>=5 as in original
         AND grid_ibge10.gid_contains(p_gid,gid)
   LIMIT p_limit
  ) t
$f$ LANGUAGE SQL IMMUTABLE;
COMMENT ON FUNCTION grid_ibge10.original_ibge_rebuild
  IS 'Original IBGE structure and content. A function like a parametrized VIEW, to void VIEW in QGIS and other scanners.'
;
-- exemplo. SELECT * FROM grid_ibge10.original_ibge_rebuild(2800000103500001,500);
-- Evitar uso de quadrantes, mesmo com limit baixo pois gid_contains() é muito lenta. Exemplo perigoso:
--   SELECT * FROM grid_ibge10.original_ibge_rebuild( grid_ibge10.quadrante_to_gid(04), 20 );
------------------
-- Visualização em QGIS (níveis L0 e L1):

CREATE or replace VIEW grid_ibge10.vw_censo2010_l0 AS
  SELECT *, grid_ibge10.gid_to_name(gid) id_unico, grid_ibge10.draw_cell(gid) geom
  FROM grid_ibge10.censo2010_info WHERE gid&7=0
;
CREATE or replace VIEW grid_ibge10.vw_censo2010_l1 AS
  SELECT *, grid_ibge10.gid_to_name(gid) id_unico, grid_ibge10.draw_cell(gid) geom
  FROM grid_ibge10.censo2010_info WHERE gid&7=1
;
