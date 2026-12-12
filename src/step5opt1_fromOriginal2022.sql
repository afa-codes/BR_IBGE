--
-- Grade IBGE Compacta - CENSO 2022, ingestão a partir da grade original (shapefiles de 2022).
-- Requer step2 (pubLib), step4 e step4b_censo2022 (schema grid_ibge22) e step3_build_IBGE2022.sh,
-- que carrega os originais no schema orig_ibge22.
--

CREATE or replace FUNCTION grid_ibge22.censo2022_info_load(
  p_tabgrade text,   -- tabela original qualificada, ex. 'orig_ibge22.grade_id04'
  p_add_levels boolean DEFAULT true
) RETURNS text AS $f$
DECLARE
  r0 int;
  nivel int;
  q0 text;
  qsub text :='';
BEGIN
  RAISE NOTICE ' Processando % ...', p_tabgrade;
  IF p_add_levels THEN
    FOR nivel IN REVERSE 4..0 LOOP  -- níveis 5km (L4) até 500km (L0)
      qsub := qsub || format($$
        UNION ALL
        SELECT grid_ibge22.name_to_gid(%2$s) AS gid,
               SUM(COALESCE(total,0))::int, SUM(COALESCE(total_dom,0))::int, true
        FROM %1$s GROUP BY %2$s
      $$,
      p_tabgrade,
      'nome_'||lower(grid_ibge22.level_to_prefix(nivel)) -- coluna de sumarização
      );
    END LOOP;
  END IF;

  q0 := format($$
   WITH ins AS (
     INSERT INTO grid_ibge22.censo2022_info(gid, pop, dom_ocu, is_cache)
     -- células originais (1KM e 200M):
     SELECT grid_ibge22.name_to_gid(id_unico), COALESCE(total,0)::int, COALESCE(total_dom,0)::int, false
     FROM %1$s
     UNION ALL
     -- complementando o 1km a partir das células de 200m:
     SELECT grid_ibge22.name_to_gid(nome_1km), SUM(COALESCE(total,0))::int, SUM(COALESCE(total_dom,0))::int, true
     FROM %1$s
     WHERE nome_1km != id_unico
     GROUP BY nome_1km
     %2$s
     ORDER BY 1
     RETURNING 1
   )
   SELECT COUNT(*) FROM ins
  $$, p_tabgrade, qsub);
  EXECUTE q0 INTO r0;
  RETURN p_tabgrade||': '|| r0::text || ' itens inseridos';
END;
$f$ LANGUAGE PLpgSQL;
COMMENT ON FUNCTION grid_ibge22.censo2022_info_load
 IS 'Insere todas as células de um quadrante da Grade Estatística IBGE 2022.';

CREATE or replace VIEW orig_ibge22.vw_tabs AS
  SELECT 'orig_ibge22.'||table_name AS table_name
  FROM information_schema.tables
  WHERE table_schema='orig_ibge22' AND table_name LIKE 'grade_id%' AND table_type='BASE TABLE'
  ORDER BY table_name
;

--- INGESTÃO:
DELETE FROM grid_ibge22.censo2022_info; -- é um refresh, ignora dados anteriores.
SELECT grid_ibge22.censo2022_info_load(table_name) AS msg FROM orig_ibge22.vw_tabs;

---------------------------------
--- RELATÓRIO E CONFERÊNCIAS:

-- Células por nível (esperado: L5+L6 originais = 14.127.809 segundo a nota metodológica 01/2025):
SELECT grid_ibge22.gid_to_level(gid) AS nivel, is_cache, COUNT(*) n_cells, SUM(pop) pop, SUM(dom_ocu) dom_ocu
FROM grid_ibge22.censo2022_info
GROUP BY 1,2 ORDER BY 1,2;

-- Consistência: os níveis 0 a 5 devem somar exatamente o total das células originais.
SELECT grid_ibge22.gid_to_level(gid) AS nivel, SUM(pop) pop, SUM(dom_ocu) dom_ocu,
       SUM(pop) = (SELECT SUM(pop) FROM grid_ibge22.censo2022_info WHERE NOT is_cache) AS pop_ok
FROM grid_ibge22.censo2022_info
WHERE grid_ibge22.gid_to_level(gid) <= 5
GROUP BY 1 ORDER BY 1;
