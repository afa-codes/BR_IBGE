## CARGA DOS SHAPEFILES DA GRADE IBGE 2022 NO POSTGRESQL
## Cria as tabelas orig_ibge22.grade_idQQ (colunas em minúsculas: id_unico, nome_1km ... nome_500km,
## quadrante, total, total_dom, geom). O schema próprio evita conflito com as tabelas de 2010 (public.grade_idQQ).
##
PGURI=${PGURI:-postgres://postgres@localhost/ibge}
DIR=${DIR:-/tmp/sandbox/ibge_grade2022}
SRID=4674   # SIRGAS 2000 geográfico, conforme o .prj de 2022 (em 2010 era 4326)

cd "$DIR" || exit 1
mkdir -p shp
for z in grade_id*.zip; do unzip -o -q "$z" -d shp; done

psql "$PGURI" -q -c "DROP SCHEMA IF EXISTS orig_ibge22 CASCADE; CREATE SCHEMA orig_ibge22;" || exit 1
for s in shp/grade_id*.shp; do
  t=$(basename "$s" .shp)
  echo "carregando $s"
  shp2pgsql -s $SRID -D "$s" "orig_ibge22.$t" | psql "$PGURI" -q || exit 1
done

psql "$PGURI" -c "SELECT count(*) AS tabelas FROM information_schema.tables WHERE table_schema='orig_ibge22' AND table_name LIKE 'grade_id%'"
exit 0
