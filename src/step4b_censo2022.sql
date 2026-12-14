--
-- Grade IBGE Compacta - CENSO 2022: partes específicas do censo.
-- Requer a biblioteca step4_prepareGridLibs.sql instalada no schema grid_ibge22.
--
-- Diferenças em relação a 2010:
--  * os atributos originais são apenas TOTAL (população) e TOTAL_DOM (domicílios ocupados);
--    não há dados por sexo, logo a tabela compacta não tem pop_fem_perc;
--  * a malha mudou (células de 1 km subdivididas em 200 m), então os gid de nível 6
--    não são comparáveis um a um com os de 2010; compare nos níveis 0 a 5.
--

CREATE TABLE grid_ibge22.censo2022_info (
  gid bigint NOT NULL PRIMARY KEY,  -- válido para todos os níveis
  pop int NOT NULL,                 -- pode ser SUM()
  dom_ocu int NOT NULL,             -- pode ser SUM()
  is_cache boolean NOT NULL DEFAULT true
);
COMMENT ON TABLE grid_ibge22.censo2022_info
  IS 'Informações do Censo de 2022 organizadas pela Grade Estatística do IBGE, com células identificadas pelo gid decimal (gid = X·10⁹ + Y·10 + nível)';
COMMENT ON COLUMN grid_ibge22.censo2022_info.gid IS 'ID com informação embutida, em decimal: X (7 dígitos) e Y (8 dígitos) do ponto de referência da célula em EPSG:10857, e o nível no último dígito';
COMMENT ON COLUMN grid_ibge22.censo2022_info.pop IS 'População total dentro da célula (campo TOTAL do IBGE)';
COMMENT ON COLUMN grid_ibge22.censo2022_info.dom_ocu IS 'Domicílios ocupados, particulares e coletivos (campo TOTAL_DOM do IBGE)';
COMMENT ON COLUMN grid_ibge22.censo2022_info.is_cache IS 'Indica que os dados não são originais da célula, são apenas totalizações em cache';

---------------------------
CREATE FUNCTION grid_ibge22.original_ibge_rebuild(
  p_gid bigint,
  p_limit bigint DEFAULT 10 -- CUIDADO, com NULL leva horas ou dias!
) RETURNS TABLE (
    gid bigint,             id_unico text,
    nome_1km text,          nome_5km text,
    nome_10km text,         nome_50km text,
    nome_100km text,        nome_500km text,
    quadrante text,
    total integer,          total_dom integer,
    geom geometry
) AS $f$
  SELECT gid, -- non-original
         grid_ibge22.gid_to_name(gid) AS id_unico,
         grid_ibge22.gid_to_name( grid_ibge22.gid_to_gid(gid,5) ) AS nome_1km,
         grid_ibge22.gid_to_name( grid_ibge22.gid_to_gid(gid,4) ) AS nome_5km,
         grid_ibge22.gid_to_name( grid_ibge22.gid_to_gid(gid,3) ) AS nome_10km,
         grid_ibge22.gid_to_name( grid_ibge22.gid_to_gid(gid,2) ) AS nome_50km,
         grid_ibge22.gid_to_name( grid_ibge22.gid_to_gid(gid,1) ) AS nome_100km,
         grid_ibge22.gid_to_name( grid_ibge22.gid_to_gid(gid,0) ) AS nome_500km,
         grid_ibge22.gid_to_quadrante_text(gid) quadrante,
         pop AS total,
         dom_ocu AS total_dom,
         grid_ibge22.draw_cell(gid) geom
  FROM grid_ibge22.censo2022_info
  WHERE NOT(is_cache) -- level>=5 as in original
        AND grid_ibge22.gid_contains(p_gid,gid)
  LIMIT p_limit
$f$ LANGUAGE SQL IMMUTABLE;
COMMENT ON FUNCTION grid_ibge22.original_ibge_rebuild
  IS 'Estrutura e conteúdo originais do IBGE (Censo 2022). Função como VIEW parametrizada.'
;

------------------
-- Visualização em QGIS (níveis L0 e L1):

CREATE or replace VIEW grid_ibge22.vw_censo2022_l0 AS
  SELECT *, grid_ibge22.gid_to_name(gid) id_unico, grid_ibge22.draw_cell(gid) geom
  FROM grid_ibge22.censo2022_info WHERE gid&7=0
;
CREATE or replace VIEW grid_ibge22.vw_censo2022_l1 AS
  SELECT *, grid_ibge22.gid_to_name(gid) id_unico, grid_ibge22.draw_cell(gid) geom
  FROM grid_ibge22.censo2022_info WHERE gid&7=1
;
