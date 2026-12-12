## DOWNLOAD DA GRADE ESTATÍSTICA IBGE - CENSO 2022
## 56 quadrantes (mesmos de 2010), shapefiles em SIRGAS 2000 (EPSG:4674).
##
BASE=https://geoftp.ibge.gov.br/recortes_para_fins_estatisticos/grade_estatistica/censo_2022/grade_estatistica
DIR=${DIR:-/tmp/sandbox/ibge_grade2022}

mkdir -p "$DIR"
cd "$DIR" || exit 1

wget -c -r -np -nd -A 'grade_id*.zip' "$BASE/"

N=$(ls grade_id*.zip | wc -l)
echo "Arquivos baixados: $N (esperado: 56)"
md5sum grade_id*.zip > md5sum.txt
sha256sum grade_id*.zip > sha256sum.txt
[ "$N" -eq 56 ] || { echo "ERRO: faltam quadrantes"; exit 1; }
exit 0
