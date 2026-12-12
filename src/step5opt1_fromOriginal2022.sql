--
-- Grade IBGE Compacta - CENSO 2022, ingestão a partir da grade original (shapefiles de 2022).
-- Requer step2 (pubLib), step4 (biblioteca grid_ibge) e step3_build_IBGE2022.sh já executados.
--
-- Diferenças em relação a 2010:
--  * os atributos originais são apenas TOTAL (população) e TOTAL_DOM (domicílios ocupados);
--    não há dados por sexo, logo a tabela compacta não tem pop_fem_perc;
--  * a malha mudou (células de 1 km subdivididas em 200 m), então os gid de nível 6
--    não são comparáveis um a um com os de 2010; compare nos níveis 0 a 5.
--

CREATE TABLE IF NOT EXISTS grid_ibge.censo2022_info (
  gid bigint NOT NULL PRIMARY KEY,  -- válido para todos os níveis
  pop int NOT NULL,                 -- pode ser SUM()
  dom_ocu int NOT NULL,             -- pode ser SUM()
  is_cache boolean NOT NULL DEFAULT true
);
COMMENT ON TABLE grid_ibge.censo2022_info
  IS 'Informações do Censo de 2022 organizadas pela Grade Estatística do IBGE, com células codificadas em 4+30+30 bits do identificador gid';
COMMENT ON COLUMN grid_ibge.censo2022_info.gid IS 'ID com informação embutida (1+3 bits do nível da grade e 30+30 bits para XY do centroide da célula)';
COMMENT ON COLUMN grid_ibge.censo2022_info.pop IS 'População total dentro da célula (campo TOTAL do IBGE)';
COMMENT ON COLUMN grid_ibge.censo2022_info.dom_ocu IS 'Domicílios ocupados, particulares e coletivos (campo TOTAL_DOM do IBGE)';
COMMENT ON COLUMN grid_ibge.censo2022_info.is_cache IS 'Indica que os dados não são originais da célula, são apenas totalizações em cache';

CREATE or replace FUNCTION grid_ibge.censo2022_info_load(
  p_tabgrade text,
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
        SELECT grid_ibge.name_to_gid(%2$s) AS gid,
               SUM(COALESCE(total,0))::int, SUM(COALESCE(total_dom,0))::int, true
        FROM %1$s GROUP BY %2$s
      $$,
      p_tabgrade,
      'nome_'||lower(grid_ibge.level_to_prefix(nivel)) -- coluna de sumarização
      );
    END LOOP;
  END IF;

  q0 := format($$
   WITH ins AS (
     INSERT INTO grid_ibge.censo2022_info(gid, pop, dom_ocu, is_cache)
     -- células originais (1KM e 200M):
     SELECT grid_ibge.name_to_gid(id_unico), COALESCE(total,0)::int, COALESCE(total_dom,0)::int, false
     FROM %1$s
     UNION ALL
     -- complementando o 1km a partir das células de 200m:
     SELECT grid_ibge.name_to_gid(nome_1km), SUM(COALESCE(total,0))::int, SUM(COALESCE(total_dom,0))::int, true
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
COMMENT ON FUNCTION grid_ibge.censo2022_info_load
 IS 'Insere todas as células de um quadrante da Grade Estatística IBGE 2022.';

CREATE or replace VIEW vw_tmp_ibgetabs AS
  SELECT table_name
  FROM information_schema.tables
  WHERE table_schema='public' AND table_name LIKE 'grade_id%'
  ORDER BY table_name
;

--- INGESTÃO:
DELETE FROM grid_ibge.censo2022_info; -- é um refresh, ignora dados anteriores.
SELECT grid_ibge.censo2022_info_load(table_name) AS msg FROM vw_tmp_ibgetabs;

---------------------------------
--- RELATÓRIO E CONFERÊNCIAS:

-- Células por nível (esperado: L5+L6 originais = 14.127.809 segundo a nota metodológica 01/2025):
SELECT grid_ibge.gid_to_level(gid) AS nivel, is_cache, COUNT(*) n_cells, SUM(pop) pop, SUM(dom_ocu) dom_ocu
FROM grid_ibge.censo2022_info
GROUP BY 1,2 ORDER BY 1,2;

-- Consistência: os níveis 0 a 5 devem somar exatamente o total das células originais.
SELECT grid_ibge.gid_to_level(gid) AS nivel, SUM(pop) pop, SUM(dom_ocu) dom_ocu,
       SUM(pop) = (SELECT SUM(pop) FROM grid_ibge.censo2022_info WHERE NOT is_cache) AS pop_ok
FROM grid_ibge.censo2022_info
WHERE grid_ibge.gid_to_level(gid) <= 5
GROUP BY 1 ORDER BY 1;
