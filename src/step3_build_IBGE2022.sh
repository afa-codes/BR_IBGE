## CARGA DOS SHAPEFILES DA GRADE IBGE 2022 NO POSTGRESQL
## Cria as tabelas public.grade_idQQ (colunas em minúsculas: id_unico, nome_1km ... nome_500km,
## quadrante, total, total_dom, geom). Use uma base separada da de 2010, pois os nomes de tabela coincidem.
##
PGURI=${PGURI:-postgres://postgres@localhost/ibge2022}
DIR=${DIR:-/tmp/sandbox/ibge_grade2022}
SRID=4674   # SIRGAS 2000 geográfico, conforme o .prj de 2022 (em 2010 era 4326)

cd "$DIR" || exit 1
mkdir -p shp
for z in grade_id*.zip; do unzip -o -q "$z" -d shp; done

for s in shp/grade_id*.shp; do
  echo "carregando $s"
  shp2pgsql -s $SRID -D "$s" | psql "$PGURI" -q || exit 1
done

psql "$PGURI" -c "SELECT count(*) AS tabelas FROM information_schema.tables WHERE table_schema='public' AND table_name LIKE 'grade_id%'"
exit 0
