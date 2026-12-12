--
-- HOMOLOGAÇÃO 2022: confere, numa amostra de cada quadrante, se o centro da célula deduzido
-- do nome (grid_ibge22.name_to_xyLcenter) coincide com o centroide da geometria original do IBGE.
-- Valida a heurística de 2010 (canto de referência diferente para 200M e 1KM) nos dados de 2022.
-- Resultado esperado: n_erros = 0 em todas as linhas.
--
CREATE or replace FUNCTION grid_ibge22.homolog2022(p_tab text, p_sample real DEFAULT 1.0)
RETURNS TABLE(tab text, tipo text, n_amostra bigint, n_erros bigint, max_desvio_m real) AS $f$
BEGIN
  RETURN QUERY EXECUTE format($$
    SELECT %1$L::text, substr(id_unico,1,4), COUNT(*),
           COUNT(*) FILTER (WHERE d > 1.0),
           MAX(d)::real
    FROM (
      SELECT id_unico,
             ST_Distance(
               ST_Centroid(ST_Transform(geom,952019)),
               ST_SetSRID(ST_MakePoint(c[1],c[2]),952019)
             ) AS d
      FROM (
        SELECT id_unico, geom, grid_ibge22.name_to_xyLcenter(id_unico) c
        FROM %1$s TABLESAMPLE BERNOULLI(%2$s)
      ) t1
    ) t2
    GROUP BY 1,2 ORDER BY 1,2
  $$, p_tab, p_sample);
END;
$f$ LANGUAGE PLpgSQL;

-- Amostra de 1% em todos os quadrantes (para 100% num quadrante: SELECT * FROM grid_ibge22.homolog2022('orig_ibge22.grade_id93',100)):
SELECT h.* FROM orig_ibge22.vw_tabs v, grid_ibge22.homolog2022(v.table_name) h;

-- Ida e volta nome → gid → nome, em todas as células originais de um quadrante:
SELECT COUNT(*) FILTER (WHERE grid_ibge22.gid_to_name(gid) IS DISTINCT FROM name) AS n_nomes_divergentes
FROM (
  SELECT id_unico AS name, grid_ibge22.name_to_gid(id_unico) AS gid FROM orig_ibge22.grade_id04 -- troque o quadrante se quiser
) t;
