--
-- API comum aos censos (schema api), para uso via PostgREST.
-- Funciona com qualquer combinação de censos carregados: usa a biblioteca grid_ibge22 se existir,
-- senão grid_ibge10, e inclui no resultado os dados de cada censo cuja tabela estiver presente.
-- Pode ser reinstalada a qualquer momento (make api), sem depender da ordem de carga dos censos.
--

CREATE SCHEMA IF NOT EXISTS api;

CREATE or replace FUNCTION api.resolver_geo_uri(geouri text) RETURNS JSONb AS $f$
DECLARE
  lib text;
  cell_l5 bigint;
  r jsonb;
  d jsonb;
BEGIN
  lib := CASE
    WHEN to_regnamespace('grid_ibge22') IS NOT NULL THEN 'grid_ibge22'
    WHEN to_regnamespace('grid_ibge10') IS NOT NULL THEN 'grid_ibge10'
  END;
  IF lib IS NULL THEN
    RAISE EXCEPTION 'Nenhuma biblioteca grid_ibge10 ou grid_ibge22 instalada';
  END IF;

  EXECUTE format('SELECT %1$s.geoURI_to_gid($1,5)', lib) INTO cell_l5 USING geouri;

  EXECUTE format($$
    SELECT jsonb_build_object(
      'BR_IBGE_cell_L0_gid',    %1$s.gid_to_gid($1,0),
      'BR_IBGE_cell_quadrante', %1$s.gid_to_quadrante_text($1),
      'BR_IBGE_cell_L5_gid',    $1,
      'BR_IBGE_cell_L0',        %1$s.gid_to_name(%1$s.gid_to_gid($1,0)),
      'BR_IBGE_cell_L5',        %1$s.gid_to_name($1),
      'geohash',                %1$s.geoURI_to_geohash($2, 9)
    )$$, lib) INTO r USING cell_l5, geouri;

  IF to_regclass('grid_ibge22.censo2022_info') IS NOT NULL THEN
    EXECUTE $$
      SELECT jsonb_build_object('pop',pop, 'dom_ocu',dom_ocu)
      FROM grid_ibge22.censo2022_info WHERE gid=$1
    $$ INTO d USING cell_l5;
    r := r || jsonb_build_object('BR_IBGE_cell_L5_censo2022', d);
  END IF;

  IF to_regclass('grid_ibge10.censo2010_info') IS NOT NULL THEN
    EXECUTE $$
      SELECT jsonb_build_object('pop',pop, 'dom_ocu',dom_ocu, 'pop_fem_perc',pop_fem_perc, 'pop_masc_perc',100-pop_fem_perc)
      FROM grid_ibge10.censo2010_info WHERE gid=$1
    $$ INTO d USING cell_l5;
    r := r || jsonb_build_object('BR_IBGE_cell_L5_censo2010', d);
  END IF;

  RETURN r;
END;
$f$ LANGUAGE PLpgSQL STABLE;
COMMENT ON FUNCTION api.resolver_geo_uri
  IS 'Resolve um GeoURI na célula L5 (1 km) da Grade Estatística IBGE, com os dados dos censos carregados (2022 e/ou 2010).';
-- exemplo: SELECT api.resolver_geo_uri('geo:-23.550278,-46.633889');
