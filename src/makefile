##
## Grade Estatística IBGE, downloads e construção da sua Representação Compacta.
## Censo 2022 no schema grid_ibge22, Censo 2010 no schema grid_ibge10 (podem coexistir na mesma base).
##

pg_uri=postgres://postgres@localhost
pg_db=ibge
PG=$(pg_uri)/$(pg_db)
LIB10=sed -E 's/\bgrid_ibgeXX\b/grid_ibge10/g'
LIB22=sed -E 's/\bgrid_ibgeXX\b/grid_ibge22/g'

default: help

help:
	@echo "------------"
	@echo "Grade Estatística IBGE Compacta - base '$(pg_db)' (mude com pg_db=NomeDaBase)"
	@echo "------------"
	@echo "make alvo"
	@echo ""
	@echo "Alvos principais:"
	@echo " * censo2022: carrega o Censo 2022 a partir do zip (schema grid_ibge22)"
	@echo " * censo2010: carrega o Censo 2010 a partir do zip (schema grid_ibge10)"
	@echo " * all: carrega os dois censos, após confirmação (ou: make all CONFIRM=s)"
	@echo "Reconstrução a partir dos originais do IBGE (download dos shapefiles, demora):"
	@echo " * censo2022_fromOrig: baixa, carrega em orig_ibge22, gera grid_ibge22 e homologa"
	@echo " * censo2010_fromOrig: idem para 2010 (originais em public.grade_idQQ)"
	@echo " * censo2022_toZip, censo2010_toZip: gravam o CSV zipado em /tmp"
	@echo " * dngs2022: (re)instala as funções de conversão para a grade DNGS (já incluído em censo2022)"
	@echo " * dngs2022_check: verifica a partição da cobertura DNGS (lento)"
	@echo " * dngs2022_png_l18, dngs2022_png_l20: mapas PNG da tabela dngs_censo2022 em /tmp"
	@echo "Outros: api, validate, censo2010_checksums, grid_toGeoJSON, censo2010_clean"
	@echo "Compatibilidade: all1 = censo2010_fromOrig, all2 = censo2010"

## Alvos abstratos:

all:
	@printf "Você tem certeza que quer carregar os dois censos (2010 e 2022) na base '$(pg_db)'? [s/N] "; \
	if [ -n "$(CONFIRM)" ]; then r="$(CONFIRM)"; echo "$$r"; else read r; fi; \
	case "$$r" in \
	  s|S|sim|Sim|SIM|y|Y|yes) $(MAKE) censo2010 && $(MAKE) censo2022 ;; \
	  *) echo "Cancelado. Para um só censo use 'make censo2022' ou 'make censo2010'." ;; \
	esac

censo2022: sql_prepare grid22_lib grid22_fromZip grid22_asserts api dngs2022

censo2010: sql_prepare grid10_lib grid10_fromZip grid10_asserts api

censo2022_fromOrig: sql_prepare grid22_orig_get grid22_lib grid22_fromOrig grid22_asserts api dngs2022 grid22_homolog

censo2010_fromOrig: sql_prepare grid10_orig_get grid10_lib grid10_fromOrig grid10_asserts api grid10_homolog

all1: censo2010_fromOrig

all2: censo2010

## Preparo da base (idempotente):

sql_prepare:
	@psql $(pg_uri) -tAc "SELECT 1 FROM pg_database WHERE datname='$(pg_db)'" | grep -q 1 \
	  || psql $(pg_uri) -c "CREATE DATABASE $(pg_db)"
	psql $(PG) -q < step2/pubLib02-aggregate.sql
	psql $(PG) -q < step2/pubLib03-admin.sql
	psql $(PG) -q < step2/pubLib03-json.sql
	psql $(PG) -q < step2/pubLib05-postGis.sql
	psql $(PG) -q < step2/pubLib06-geoJSON.sql

api:
	psql $(PG) -q < step8_api.sql

dngs2022:
	@echo "-- funções de conversão para a grade DNGS (DGGS-4N), schema grid_ibge22"
	psql $(PG) -q < step9_dngs2022.sql

dngs2022_check:
	@echo "-- verificação de partição da cobertura DNGS (varre a grade IBGE, demora alguns minutos)"
	psql $(PG) -c "SELECT grid_ibge22.dngs_check_partition(12)"

dngs2022_png_l18:
	@echo "-- mapa PNG da população no nível DNGS 18 (requer postgis_raster e fwa_br)"
	DB="$(PG)" OUT=/tmp/dngs2022_l18.png bash step9b_dngs2022-buildPNG-l18.sh

dngs2022_png_l20:
	@echo "-- mapa PNG da população no nível DNGS 20, cores comparáveis à grade IBGE de 1 km"
	DB="$(PG)" OUT=/tmp/dngs2022_l20.png bash step9c_dngs2022-buildPNG-l20.sh

## Censo 2022 (schema grid_ibge22; originais em orig_ibge22):

grid22_lib:
	@echo "-- biblioteca e tabela do Censo 2022 (recria o schema grid_ibge22)"
	$(LIB22) step4_prepareGridLibs.sql | psql $(PG) -q
	psql $(PG) -q < step4b_censo2022.sql

grid22_fromZip: ../data/grid_ibge_censo2022_info.zip
	unzip -o -d /tmp ../data/grid_ibge_censo2022_info.zip
	psql $(PG) < step5opt2_fromCsv2022.sql
	rm -f /tmp/grid_ibge_censo2022_info.csv

grid22_asserts:
	$(LIB22) step6_asserts.sql | psql $(PG) -q

grid22_orig_get:
	sh step1_download_IBGE2022.sh
	PGURI=$(PG) sh step3_build_IBGE2022.sh

grid22_fromOrig:
	psql $(PG) < step5opt1_fromOriginal2022.sql

grid22_homolog:
	psql $(PG) < step7_homolog2022.sql

censo2022_toZip:
	@echo "-- gravando CSV e ZIP da grade compacta 2022:"
	rm -f /tmp/grid_ibge_censo2022_info.csv /tmp/grid_ibge_censo2022_info.zip
	psql $(PG) -c "\copy (SELECT * FROM grid_ibge22.censo2022_info ORDER BY gid&7, gid) TO '/tmp/grid_ibge_censo2022_info.csv' CSV HEADER"
	zip -j /tmp/grid_ibge_censo2022_info.zip /tmp/grid_ibge_censo2022_info.csv
	md5sum /tmp/grid_ibge_censo2022_info.zip
	@echo "Zip gravado em /tmp; copie para ../data e atualize o hash no datapackage.yaml"

## Censo 2010 (schema grid_ibge10; originais em public.grade_idQQ):

grid10_lib:
	@echo "-- biblioteca e tabela do Censo 2010 (recria o schema grid_ibge10)"
	$(LIB10) step4_prepareGridLibs.sql | psql $(PG) -q
	psql $(PG) -q < step4b_censo2010.sql

grid10_fromZip: ../data/grid_ibge_censo2010_info.zip
	unzip -o -d /tmp ../data/grid_ibge_censo2010_info.zip
	psql $(PG) < step5opt2_fromCsv.sql
	rm -f /tmp/grid_ibge_censo2010_info.csv

grid10_asserts:
	$(LIB10) step6_asserts.sql | psql $(PG) -q

grid10_orig_get:
	@echo " (cuidado se a base não for $(pg_db)=ibge, editar step3)"
	sh step1_download_IBGE.sh
	sh step3_build_IBGE.sh

grid10_fromOrig:
	psql $(PG) < step5opt1_fromOriginal.sql

grid10_homolog: ../data/step7a_homolog.txt
	@echo "Reproduzindo os testes de homologação contra IBGE original (pode demorar)"
	cp ../data/ptCtrl.csv /tmp
	psql $(PG) < step7a_homologLite.sql > /tmp/br_ibge_step7a_homolog.txt
	@echo " ... Conferindo por diff se bate com a última versão postada:"
	diff ../data/step7a_homolog.txt /tmp/br_ibge_step7a_homolog.txt

censo2010_toZip:
	@echo "-- gravando CSV e ZIP da grade compacta 2010:"
	rm -f /tmp/grid_ibge_censo2010_info.csv /tmp/grid_ibge_censo2010_info.zip
	psql $(PG) -c "\copy (SELECT * FROM grid_ibge10.censo2010_info ORDER BY gid&7, gid) TO '/tmp/grid_ibge_censo2010_info.csv' CSV HEADER"
	zip -j /tmp/grid_ibge_censo2010_info.zip /tmp/grid_ibge_censo2010_info.csv
	md5sum /tmp/grid_ibge_censo2010_info.zip
	@echo "Zip gravado em /tmp"

censo2010_checksums:
	@echo "Calculating checksums of original file"
	cd /tmp/sandbox/ibge_grade; md5sum grade_id*.zip > /tmp/sandbox/md5sum.txt
	cd /tmp/sandbox/ibge_grade; sha256sum grade_id*.zip > /tmp/sandbox/sha256sum.txt
	@echo "Use diff to compare with git checks"

grid_toGeoJSON:
	@echo "-- GeoJSON 500KM and 100KM grids (Censo 2010):"
	rm -f /tmp/grid_ibge500km.geojson /tmp/grid_ibge100km.geojson
	psql $(PG) -c "SELECT * FROM vw_write_grid_ibge500km"
	psql $(PG) -c "SELECT * FROM vw_write_grid_ibge100km"

validate:
	frictionless validate ../datapackage.yaml

## Limpeza (Censo 2010):

censo2010_clean: censo2010_clean_sql censo2010_clean_files

censo2010_clean_sql:
	@echo "Drops the original grid tables, remaining only the compact one"
	psql $(PG) < step6_dropOldIBGE.sql

censo2010_clean_files:
	@echo "Delete the original grid shapefiles"
	rm -r /tmp/sandbox/ibge_grade/

.PHONY: default help all censo2022 censo2010 censo2022_fromOrig censo2010_fromOrig all1 all2 \
	sql_prepare api dngs2022 dngs2022_check dngs2022_png_l18 dngs2022_png_l20 grid22_lib grid22_fromZip grid22_asserts grid22_orig_get grid22_fromOrig grid22_homolog \
	censo2022_toZip grid10_lib grid10_fromZip grid10_asserts grid10_orig_get grid10_fromOrig grid10_homolog \
	censo2010_toZip censo2010_checksums grid_toGeoJSON validate censo2010_clean censo2010_clean_sql censo2010_clean_files
