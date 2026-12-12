--
-- Grade IBGE Compacta - CENSO 2022, ingestão a partir do CSV zipado (data/grid_ibge_censo2022_info.zip).
-- O makefile descompacta o CSV em /tmp antes de rodar este script (ver make censo2022).
--

DELETE FROM grid_ibge22.censo2022_info;

\copy grid_ibge22.censo2022_info FROM '/tmp/grid_ibge_censo2022_info.csv' CSV HEADER

--------------------------------------
--- RELATÓRIO DOS DADOS INGERIDOS: ---
SELECT pg_size_pretty(pg_relation_size('grid_ibge22.censo2022_info')) AS tamanho,
       (SELECT COUNT(*) FROM grid_ibge22.censo2022_info) AS linhas;

-- Células por nível, com totais (níveis 0 a 5 devem ter a mesma população):
SELECT grid_ibge22.gid_to_level(gid) AS nivel, COUNT(*) n_cells, SUM(pop) pop, SUM(dom_ocu) dom_ocu
FROM grid_ibge22.censo2022_info
GROUP BY 1 ORDER BY 1;
