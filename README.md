&nbsp; Atenção: git LFS. Para recuperar zip ou gz, [instalar git LFS](https://git-lfs.com/) antes de fazer o clone desse git.

# Grade Estatística IBGE em Representação Compacta

<img align="right" src="assets/BR_IBGE-articulacao.320px.png">

Sumário:

* [COMO USAR: GIT E MAKE](#como-usar-git-e-make)
* [CONVENÇÕES DO IBGE](#convenções-do-ibge)
    * [Estrutura das tabelas](#estrutura-das-tabelas)
    * [Nomenclatura das células](#nomenclatura-das-células)
* [CENSO 2022](#censo-2022)
* [CONVERSÃO PARA A GRADE DNGS (DGGS-4N)](#conversão-para-a-grade-dngs-dggs-4n)
* [DECISÕES DE PROJETO](#decisões-de-projeto)    
* [ALGORITMOS IMPLANTADOS](#algoritmos-implantados)
    * [Resolução dos identificadores de célula](#resolução-dos-identificadores-de-célula)
    * [Resolução de ponto em célula](#resolução-de-ponto-em-célula)
    * [Adaptações para outros países](#adaptações-para-outros-países)
* [API](#api)
* [INSTALAÇÃO, COMPATIBILIDADE, BIBLIOTECA, ETC](#instalação-compatibilidade-biblioteca-etc)
* [DISTRIBUIÇÃO DA GRADE COMPACTA](#distribuição-da-grade-compacta)

## COMO USAR: GIT E MAKE

Todas as tarefas do projeto são executadas pelo `make`, na pasta `src`, sobre uma base PostgreSQL com PostGIS. São pré-requisitos o `git` com o [git LFS](https://git-lfs.com/) (os arquivos zip e gz são distribuídos por LFS), PostgreSQL com PostGIS 3, `psql`, `make` e `unzip`; para reconstruir a grade a partir dos originais do IBGE são necessários também `wget` e `shp2pgsql`.

```sh
git lfs install
git clone https://github.com/afa-codes/BR_IBGE
cd BR_IBGE/src
make censo2022   # carrega a Grade Compacta do Censo 2022
```

Tarefa | Comando (na pasta `src`)
-------|-------------------------
Carregar o Censo 2022 a partir do zip (padrão), no *schema* `grid_ibge22` | `make censo2022`
Carregar o Censo 2010 a partir do zip, no *schema* `grid_ibge10` | `make censo2010`
Carregar os dois censos na mesma base (pede confirmação) | `make all` &nbsp; ou &nbsp; `make all CONFIRM=s`
Reconstruir a partir dos *shapefiles* originais do IBGE, com homologação | `make censo2022_fromOrig` &nbsp; ou &nbsp; `make censo2010_fromOrig`
Gravar a Grade Compacta como CSV zipado em `/tmp` | `make censo2022_toZip` &nbsp; ou &nbsp; `make censo2010_toZip`
(Re)instalar as funções de conversão para a grade DNGS | `make dngs2022` (já incluído em `make censo2022`)
Verificar a partição da cobertura DNGS (lento) | `make dngs2022_check`
Reinstalar só a API (`api.resolver_geo_uri`) | `make api`
Validar o `datapackage.yaml` (requer *frictionless*) | `make validate`
Listar todos os alvos | `make help` ou apenas `make`

Por *default* a base é `ibge` em `postgres://postgres@localhost`; para outra base ou conexão, por exemplo: `make pg_db=outraBase pg_uri=postgres://usuario@servidor censo2022`. Cada censo ocupa seu próprio *schema*, de modo que os dois podem coexistir na mesma base e a recarga de um não afeta o outro. Detalhes da instalação e dos *scripts* em [src/README](src/README.md#instalação).

ATALHOS PARA A DISTRIBUIÇÃO DOS DADOS:

* _Download_ da Grade Compacta com dados do **Censo 2022**: [**`grid_ibge_censo2022_info.zip`**](data/grid_ibge_censo2022_info.zip), MD5 `bc37df4360914c15a3e20df7095263bd` (ver [CENSO 2022](#censo-2022))
* _Download_ da Grade Compacta com dados do Censo 2010: [**`grid_ibge_censo2010_info.zip`**](http://git.osm.codes/BR_IBGE/raw/main/data/grid_ibge_censo2010_info.zip)
* _Download_ da última versão estável deste repositório: ver [releases](http://git.osm.codes/BR_IBGE/releases).
* GeoJSONs de amostra dos primeiros níveis:
   - "quadrantes" na forma de [grade da cobertura *L0* recortada pela *L5*](http://git.osm.codes/BR_IBGE/blob/main/data/quadrantes.geojson);
   - [grade da cobertura *L0* (sem recortes)](http://git.osm.codes/BR_IBGE/blob/main/data/grid_ibge500km.geojson);
   - [grade da cobertura *L1* (sem recortes)](http://git.osm.codes/BR_IBGE/blob/main/data/grid_ibge100km.geojson).

------------

O presente projeto oferece *scripts* para redistribuir mais eficientemente a Grade Estatística oficial do IBGE, e para aprimorar seu uso em bancos de dados. Resultou em uma versão otimizada, com os mesmos dados, porém viabilizando novas aplicações.

O principal objetivo foi oferecer uma **estrutura de dados alternativa** à estrutura original, batizada de **Grade Estatística IBGE Compacta**, com as seguintes **vantagens**: <!-- O principal objetivo destes *scripts* é oferecer uma **estrutura de dados alternativa** à estrutura original dos *shapefiles* de grade IBGE, com as seguintes **vantagens**:-->

1. **indexar a grade diretamente pelos seus geocódigos**: o identificador interno de célula, *gid*, pode ser o próprio nome ou geocódigo binário da célula, tornando as operações de busca e recuperação muito mais simples e rápidas.

2. **reduzir o tamanho da distribuição** da geometria da grade, de 849&nbsp;Mb (56 arquivos zip) para um só arquivo zip de 44&nbsp;Mb (**5%**&nbsp;dos&nbsp;849).

3. **estruturar de forma mais simples**, capaz de reproduzir funcionalmente os dados da estrutura original, e capaz ainda de ser utilizada:  

   3.1. **em qualquer banco de dados SQL simples** (por ex. [SQLite](https://en.wikipedia.org/wiki/SQLite)), sem necessidade de extensões GIS ou geometria.

   3.2. **no [PostGIS](https://en.wikipedia.org/wiki/PostGIS)** com as mesmas (ou mais) aplicações que a distribuição original. <br/>Em particular **otimizar** os algoritmos de "resolução dos identificadores de célula" (*encode/decode*), e de posição espacial em identificador de célula.

4. **reduzir a ocupação em disco no banco de dados SQL** (a 20% ou menos do tamanho original).

5. **distribuir em formato mais aberto** (não-proprietário) e mais simples e interoperável do que o [Shapefile](https://en.wikipedia.org/wiki/Shapefile): o formato [CSV](https://en.wikipedia.org/wiki/Comma-separated_values) é legível até por planilha (ex. Excel) e é um padrão aberto universal.

## CONVENÇÕES DO IBGE

Em janeiro de 2016 o IBGE publicou mais formalmente a sua Grade Estatística em [grade_estatistica/censo_2010](https://geoftp.ibge.gov.br/recortes_para_fins_estatisticos/grade_estatistica/censo_2010/), do site `IBGE.gov.br`, onde podemos acessar livremente o [documento de justificativas](https://web.archive.org/web/20180219033336/https://geoftp.ibge.gov.br/recortes_para_fins_estatisticos/grade_estatistica/censo_2010/grade_estatistica.pdf) (que infelizmente não pode ser utilizado como referência técnica) e os arquivos da geometria da grade em *shapefile*.

Se você nunca havia antes ouvido falar, veja o [filminho didáco sobre ela](https://www.youtube.com/watch?v=s5yrDV_c2-4), ou explore o Censo 2010 através da [grade *online*](https://mapasinterativos.ibge.gov.br/grade/default.html) (ilustração abaixo).

![](assets/BR_IBGE-exploreEx1.jpg)

<img align="right" src="assets/BR_IBGE-L.png" width="400px" height="auto">

 A "grade" do IBGE é na verdade um **conjunto hierarquizado de grades** (ou _"grid system"_), aparentemente seguindo as recomendações [INSPIRE *D2.8.I.2*](https://inspire.ec.europa.eu/documents/Data_Specifications/INSPIRE_DataSpecification_GG_v3.1.pdf), "Data Specification on Geographical Grid Systems – Technical Guidelines" de 2014, ou anterior.

Cada quadrante da grade IBGE  de menor escala (na [ilustração do sumário](#grade-estatística-ibge-em-representação-compacta) a grade nível *L0*) é subdividido em quadrados com lado medindo 1/5 ou 1/2 do seu tamanho para formar a grade seguinte, de menor escala e maior resolução.
A grade seguinte à *L0*, a *L1*, tem quadrados com 500/5&nbsp;km&nbsp;=&nbsp;100&nbsp;km de lado; a seguinte *L2* com 100/2&nbsp;km&nbsp;=&nbsp;50&nbsp;km; *L3* com 50/5&nbsp;km&nbsp;=&nbsp;10&nbsp;km; *L4* com 10/2&nbsp;km&nbsp;=&nbsp;5&nbsp;km; *L6* com 5/5&nbsp;km&nbsp;=&nbsp;**1&nbsp;km**.

Na distribuição da geometria das grades de 200m e 1km foram acrescentados **dados relevantes do Censo de 2010**.
A seguir a descrição dessa grade mesclada aos dados. Dada a precariedade da documentação, **algumas dúvidas permanecem**, e outras foram deduzidas por reengenharia, também descrita a seguir.

### Estrutura das tabelas

Todas as tabelas criadas pelos *shapefiles* originais do IBGE (vide [grade_estatistica/censo_2010](https://geoftp.ibge.gov.br/recortes_para_fins_estatisticos/grade_estatistica/censo_2010/)) possuem a estrutura:

Column   |            Type             | Comments                 
----------|----------------------------|---------
`gid`        | integer                     | ID de tabelas de geometria, gerado por antigo padrão.<br/>Nota: é otimizável como indexador porém redundante com `id_unico`.
`id_unico`   | character varying(50)       | ID real da célula. String do tipo `{lado}E{X}N{Y}`, com referência XY na projeção Albers.
`nome_1km`   | character varying(16)       | (redundante) Apoio na agregação de 1 km.
`nome_5km`   | character varying(16)       | (redundante) Apoio na agregação de 5 km.
`nome_10km`  | character varying(16)       | (redundante) Apoio na agregação de 10 km.
`nome_50km`  | character varying(16)       | (redundante) Apoio na agregação de 50 km.
`nome_100km` | character varying(16)       | (redundante) Apoio na agregação de 100 km.
`nome_500km` | character varying(16)       | (redundante) Apoio na agregação de 500 km.
`quadrante`  | character varying(50)       | (redundante) Localiza o quadrante ou apoia a agregação de 500 km.
`masc`       | integer                     | população do sexo masculino
`fem`        | integer                     | população do sexo feminino
`pop`        | integer                     | população total (conforme Censo 2010) no interior da célula
`dom_ocu`    | integer                     | domicílios ocupados (conforme Censo 2010)
`shape_leng` | numeric                     | (redundante)
`shape_area` | numeric                     | (redundante)
`geom`       | geometry(MultiPolygon,4326) | geometria da célula em coordenadas LatLong WGS84 (sem projeção)

### Nomenclatura das células

Em qualquer quadrante *qq* o resultado de `SELECT DISTINCT substr(id_unico,1,4) id_prefix FROM grade_IDqq` será o conjunto
{"1KME",&nbsp;"200M"}. Isso significa que todos os demais atributos `nome_*` (e `quadrante`) da estrutura acima, são reduntantes. Só existem esses dois tipos de célula, sendo a menor delas, 200 m, usada para o meio urbano, onde se faz necessária uma cobertura mais densa. No caso das células com `id_prefix` "1KME", de 1 km de lado, teremos `id_unico=nome_1km`.

Quanto ao significado do valor de `id_unico`, ele segue a *URI Template* `{lado}E{X}N{Y}`, onde `lado` é o tamanho do lado da célula, `X` e `Y` as "coordenadas da célula" tendo como referência o seu canto... Qual canto?
Tomando como referência as coordenadas do centro da geometria (função PostGIS `ST_Centroid`)
percebemos que o IBGE não adotou uma convenção regular: para células de 1 km basta truncar ou usar o canto inferior direito,
mas para células de 200 metros é o canto superior direito (vide [SRC/INTRODUÇÃO](src/README.md#introdução)).

```SQL
SELECT * FROM (
  SELECT is_200m, id_unico_parts,
       round( ST_x(ST_Transform(geom,10857)) + iif(is_200m,-100,-500) )::int x,
       round( ST_y(ST_Transform(geom,10857)) + iif(is_200m,+100,-500) )::int y
  FROM (
    SELECT substr(id_unico,1,4)='200M' AS is_200m,
      CASE
        WHEN id_unico=nome_1km THEN array[substr(id_unico,5,4), substr(id_unico,10)]
        ELSE  array[substr(id_unico,6,5), substr(id_unico,12)]
        END id_unico_parts,
      ST_centroid(st_transform(geom,10857)) as geom
    FROM grade_id45
  ) t1
) t2 -- WHERE homologando a heuristica da nomenclatura das células:
WHERE substr(x::text,1,length(id_unico_parts[1]))!=id_unico_parts[1]
   OR substr(y::text,1,length(id_unico_parts[2]))!=id_unico_parts[2]
ORDER BY 1;
```

O algoritmo foi validado contra células de 200m (flag `is_200m`) e 1km. conforme `id_unico`.  Para as células de 200m foram validadas as coordenadas "X_centro-100" e "Y_centro+100", para células de 1km as coordenadas "X_centro-500" e "Y_centro-500".

A mesma heurística pode ser utilizada para a recuperação de dados a partir do identificador IBGE das células de 200 m e de 1 km. A generalização para células maiores (10 km, 50 km etc.) requer uma avaliação mais detalhada, a seguir.

## CENSO 2022

Em junho de 2025 o IBGE publicou a Grade Estatística atualizada com os dados do Censo Demográfico 2022, em [grade_estatistica/censo_2022](https://geoftp.ibge.gov.br/recortes_para_fins_estatisticos/grade_estatistica/censo_2022/), acompanhada das [Notas metodológicas 01/2025](https://biblioteca.ibge.gov.br/visualizacao/livros/liv102184.pdf). A distribuição original mantém os mesmos 56 quadrantes de 2010, em arquivos `grade_idQQ.zip`, e a mesma nomenclatura de células, de modo que a Grade Compacta de 2022 é produzida pelo mesmo método, na tabela `grid_ibge22.censo2022_info`, distribuída em [`grid_ibge_censo2022_info.zip`](data/grid_ibge_censo2022_info.zip). A grade de 2010 permanece disponível, sem alteração, em `grid_ibge10.censo2010_info`.

Três diferenças em relação a 2010 condicionam o uso dos dados. A primeira é que os *shapefiles* de 2022 trazem apenas `TOTAL` (população) e `TOTAL_DOM` (domicílios ocupados, particulares e coletivos), sem desagregação por sexo; por isso a tabela compacta de 2022 tem a estrutura `(gid, pop, dom_ocu, is_cache)`, sem a coluna `pop_fem_perc`. A segunda é que a malha das células originais mudou: as células de 1&nbsp;km que passaram a intersectar setores censitários urbanos foram subdivididas em células de 200&nbsp;m, e as de 200&nbsp;m que deixaram de ser urbanas foram mantidas. Em consequência, os identificadores de nível *L6* de 2010 e de 2022 não são comparáveis um a um; comparações entre censos devem ser feitas nos níveis *L0* a *L5*, cuja cobertura é idêntica. A terceira é que as geometrias de 2022 estão em SIRGAS&nbsp;2000 (EPSG:4674), e não em WGS84 (EPSG:4326), o que é tratado na carga.

O IBGE excluiu da grade de 2022 os registros com geocodificação de baixa precisão (níveis 5 e 6, por mediana de face ou centroide de setor), cerca de 0,03% da população, razão pela qual o total da grade é ligeiramente inferior ao total do Censo.

A ingestão completa a partir dos originais de 2022 resultou nas seguintes contagens, que coincidem com as das Notas metodológicas para as células originais (8.641.084 de 1&nbsp;km e 5.486.725 de 200&nbsp;m, total de 14.127.809):

nível | lado | células 2010 | células 2022 | população 2022 | domicílios ocupados 2022
------|------|-------------:|-------------:|---------------:|------------------------:
0 | 500 km |        56 |        56 | 203.002.064 | 72.546.543
1 | 100 km |     1.000 |     1.000 | 203.002.064 | 72.546.543
2 |  50 km |     3.802 |     3.802 | 203.002.064 | 72.546.543
3 |  10 km |    90.624 |    90.624 | 203.002.064 | 72.546.543
4 |   5 km |   358.069 |   358.069 | 203.002.064 | 72.546.543
5 |   1 km | 8.860.553 | 8.860.553 | 203.002.064 | 72.546.543
6 | 200 m  | 4.610.350 | 5.486.725 | 180.011.669 | 64.941.148

No nível *L5*, 8.641.084 células são originais e 219.469 são totalizações (`is_cache`) das células de 200&nbsp;m; o nível *L6* contém apenas células originais. A homologação (`src/step7_homolog2022.sql`) confirmou, em todos os quadrantes, que o centro deduzido do nome de cada célula coincide com o centroide da geometria original do IBGE, e que a conversão nome→*gid*→nome é exata, validando para 2022 a heurística de nomenclatura descrita acima.

Cada censo ocupa seu próprio *schema* SQL, `grid_ibge22` e `grid_ibge10`, e ambos podem coexistir na mesma base. Na pasta `src`, `make censo2022` instala o Censo 2022 a partir do zip (o `make` sem *target* só lista os alvos); `make censo2010` instala o de 2010, e `make all` instala os dois, após confirmação. Para reproduzir a partir dos originais do IBGE, use `make censo2022_fromOrig`, que carrega os *shapefiles* no *schema* `orig_ibge22`; `make censo2022_toZip` gera o CSV zipado. Detalhes em [src/README](src/README.md#instalação).

## CONVERSÃO PARA A GRADE DNGS (DGGS-4N)

O *script* [`src/step9_dngs2022.sql`](src/step9_dngs2022.sql) transfere a população (`pop`) e os domicílios ocupados (`dom_ocu`) do Censo 2022 para a grade nacional discreta do Brasil definida segundo a proposta [DGGS-4N](https://github.com/AddressForAll/DGGS-4N) (família DNGS), cujas zonas são quadradas ou retangulares 1:2, com lados em potências de 2 metros, alinhadas aos eixos da mesma projeção EPSG:10857. Ele é instalado no *schema* `grid_ibge22` por `make dngs2022` (incluído em `make censo2022`) e oferece:

* a tabela `grid_ibge22.dngs_cover`, com as 18 células de cobertura do Brasil (as 15 células de nível 0 e as três filhas da célula fantasma "0"), cada uma com canto inferior esquerdo `(x0, y0)` e dimensões `(sx, sy)` em metros;
* a função `grid_ibge22.dngs_from_ibge(p_ibge_level, p_dx, p_dy, p_level, p_suav, p_dp)`, que converte as células IBGE de um nível (5 = 1 km, 6 = 200 m) em zonas de `p_dx × p_dy` metros do nível `p_level`, com a densidade de cada célula suavizada para evitar o batimento entre as duas grades (ver abaixo; as frações são calculadas em aritmética pura), e devolve `(cover_id, i, j, level, pop, dom_ocu, pop_dp, dom_ocu_dp)`;
* a função `grid_ibge22.dngs_nulls(p_level_max, p_margin)`, que devolve as zonas sem interseção com a grade do IBGE (oceano, países vizinhos), no nível mais grosseiro possível.

As funções identificam as zonas por `(cover_id, i, j, level)`, com `(i, j)` contados a partir do canto da célula de cobertura. O identificador de zona (`gid bigint`) é gerado pelo *encode* do *framework* DNGS do Brasil, `fwa_br.encode(x, y, level)`, aplicado ao canto inferior esquerdo da zona, que a função `grid_ibge22.dngs_zone_xy(cover_id, i, j, level)` fornece; pela convenção de borda da DNGS, esse canto identifica a zona sem ambiguidade. A geometria de cada zona sai do *decode* do mesmo *framework*, sem precisar ser armazenada. A tabela final tem as colunas `gid, pop, dom_ocu, pop_dp, dom_ocu_dp`; os valores são do tipo `real` (4 bytes), fracionários por serem valores esperados da ponderação, e somas de muitas zonas devem ser feitas em `double precision`, por exemplo `sum(pop::float8)`. A convenção de valores é: zona com zero habitantes e zero domicílios **não tem linha** (o zero é presumido); zona sem dados do IBGE tem linha com valores **NULL**. O resultado é multirresolução: as células IBGE de 1 km vão para o nível 20 (1024 m) e as de 200 m para o nível 24 (256 m); o total de uma zona de nível 20 é a sua própria contribuição somada à de suas descendentes de nível 24.

As grades IBGE (1000 m e 200 m) e DNGS (1024 m, 256 m) têm passos quase iguais e incomensuráveis. Com a ponderação por área pura, que supõe densidade uniforme dentro de cada célula IBGE, esse descompasso gera um batimento (moiré) de período 1000·1024/24 ≈ 42,7 km: perto da fase em que as bordas das duas grades quase coincidem, cada zona leva uma fatia estreita da célula vizinha, e o mapa ganha linhas regulares de zonas com valores muito pequenos, visíveis até no nível 18. Por isso a população de cada célula é espalhada pela convolução da própria célula com um núcleo triangular de meia-largura `p_suav` vezes o lado da célula; com `p_suav = 1`, a densidade reconstruída é um *B-spline* quadrático por eixo, que anula as frequências da grade IBGE (2/3 da massa ficam na própria célula e 1/6 vai para cada vizinha, por eixo), mas espalha a população por cerca de nove zonas de 1024 m. O padrão é `p_suav = 0,5`, que com os dados do Censo 2022 já leva o batimento ao nível do ruído espalhando menos a população: a tabela final tem 5.751.810 linhas, contra 6.791.292 com `p_suav = 1` e 4.604.353 com a ponderação por área pura. Cada célula conserva a sua massa, e o total nacional é exato; o preço é a população se espalhar até `p_suav` lados de célula além da sua origem, inclusive sobre o mar junto à costa. Mesmo sem suavização, uma célula de 1 km quase sempre se divide entre 2 a 4 zonas de 1024 m, de modo que o mapa no nível 20 nunca reproduz exatamente o da grade original. Com `p_suav = 0` volta-se à ponderação por área pura.

Com `p_dp = true`, os desvios-padrão `pop_dp` e `dom_ocu_dp` são calculados por um modelo em que cada domicílio tem posição aleatória segundo essa mesma densidade; a variância de cada zona é a soma de *n·f·(1−f)*, sendo *f* a probabilidade de o domicílio estar na zona. Com `p_dp = false` (padrão), os desvios saem nulos. Os desvios de uma zona-pai devem ser recalculados no nível dela, e não somados a partir das filhas. Uso típico:

```sql
CREATE TABLE grid_ibge22.dngs_censo2022 AS
  SELECT fwa_br.encode(z.x, z.y, t.level) AS gid, t.pop, t.dom_ocu, t.pop_dp, t.dom_ocu_dp
  FROM (
    SELECT * FROM grid_ibge22.dngs_from_ibge(5, 1024, 1024, 20, 0.5, true)   -- 1 km -> nível 20
    UNION ALL
    SELECT * FROM grid_ibge22.dngs_from_ibge(6, 256, 256, 24, 0.5, true)     -- 200 m -> nível 24
    UNION ALL
    SELECT * FROM grid_ibge22.dngs_nulls(20, 500.0)                          -- sem dados; margem = espalhamento
  ) t,
  LATERAL grid_ibge22.dngs_zone_xy(t.cover_id, t.i, t.j, t.level) z;
ALTER TABLE grid_ibge22.dngs_censo2022 ADD PRIMARY KEY (gid);
```

Os testes das funções de suavização rodam a cada instalação; a verificação de que as zonas `NULL` e as zonas cobertas pela grade do IBGE particionam exatamente as células de cobertura é feita por `make dngs2022_check` (varre a grade IBGE e leva alguns minutos). A soma de `pop` das duas primeiras partes deve ser 203.002.064 habitantes; a diferença, se houver, é a população fora das células de cobertura. A conversão completa é demorada: no servidor do projeto, levou cerca de 1h50 com `p_suav = 0,5` e cerca de 3 horas com `p_suav = 1`; convém rodá-la em segundo plano (por exemplo com `nohup psql ... -f arquivo.sql > arquivo.log 2>&1 &`).

Para inspeção visual, `make dngs2022_png_l18` e `make dngs2022_png_l20` geram em `/tmp` mapas PNG da população com um pixel por zona dos níveis 18 (4096 m) e 20 (1024 m), a partir da tabela `grid_ibge22.dngs_censo2022` (scripts `step9b` e `step9c`; requerem a extensão `postgis_raster` e o *framework* `fwa_br`). As cores seguem os percentis da população, numa escala azul → vermelho; no nível 20 os pontos de cor são os percentis das células de 1 km do IBGE, de modo que o mapa é diretamente comparável ao da grade original. Zonas com menos de meia pessoa ficam transparentes no desenho.

## DECISÕES DE PROJETO

Mesmo sendo uma reprodução fiel e completa da grade original, alinhada aos [objetivos](#grade-estatística-ibge-em-representação-compacta) apresentados acima, algumas decisões são arbitrárias e se tornam convenções, que não podem ser revisadas depois de homologada a proposta:

* Níveis hierárquicos numerados de 0 a 6: zero é o quadrante de origem, 1 a 6 são os níveis de subdivisão.

* Informação embutida no *gid* de 64 bits: porém **codificação decimal**, para debug e legibilidade humana. O nível hierárquico é o último dígito decimal, `gid % 10`, e as coordenadas saem por divisão inteira: `X = gid / 10⁹`, `Y = (gid / 10) % 10⁸`. (A operação *bitwise* `gid & 7` também retorna o nível, porque Y é sempre múltiplo de 100.)

* Uso do *nome original* da célula presente no *gid*:  mera conversão de string em bigint, mantendo em decimal a mesma legibilidade para humanos.

* Uso do *centro da célula* nos mecanismos de busca: uniformiza a operação e mantém, nos algoritmos otimizados, a tradição das demais bibliotecas de geocódigo indexador, como Geohash binário, S2geometry e outras.

* Valores `fem` e `masc` arredondados: por serem antigos e mais imprecisos que `pop`, não nos preocupamos com a precisão em arredondamentos.

## ALGORITMOS IMPLANTADOS

Foram desenvolvidos desde simples "instaladores" a algorimos complexos, com as seguintes finalidades:

1. Popular uma base de dados PostgreSQL **com as tabelas dos _shapefiles_ originais** da distribuição IBGE.

2. Criar e popular com os dados originais uma nova estrutura, **mais compacta** e eficiente para a **indexação de outros dados** e a **resolução dos identificadores de célula**.

Na [seção INSTALAÇÃO](#instalação) abaixo, descreve-se como cada uma dessas estruturas de dados pode ser intaladas com um simples comando `make` e o número da alternativa (1 ou 2).

A seguir a descrição dos algoritmos que geram a conversão da grade original em compacta, e vice-versa, que transformam a compacta em original, e outros recursos.

### Estrutura compacta

Com rótulo e geometria compactados em um simples inteiro de 64 bits (*bigint* no PostgreSQL), e eliminando outras redundâncias, as informações da grade original podem ser transferidas, sem perdas, para a seguinte estrutura:

Column         |   Type   | Comments
---------------|----------|--------------
`gid`          | bigint  NOT NULL PRIMARY KEY | "Geometric IDentifier" com informação embutida, em decimal: X e Y do ponto de referência da célula e o nível no último dígito (ver abaixo)
`pop`          | integer  NOT NULL| população total dentro da célula
`pop_fem_perc` | smallint NOT NULL| percentual da população do sexo feminino
`dom_ocu`      | smallint NOT NULL| domicílios ocupados

O codificador de coordenadas consegue compactar toda a informação de localização do ponto de referência da célula em um só número inteiro de 64 bits.

Como os valores mínimo e máximo das coordenadas XY dos centros de célula de todo o conjunto são, respectivamente, `(2809500,7599500)` e `(7620500,11920500)`, duas ordens de grandeza abaixo de `2^30-1 = 1073741823`. Cabem folgadamente em 30 bits e ainda sobram 3 bits para codificar o nível hierárquico da grade na qual se encontra o ponto. A representação final para o *gid*  proposto é um número inteiro positivo de 16 dígitos (ex. 4881000078490005), estruturado em três partes:

* **7 primeiros dígitos**, posições 1 a 7: valor no eixo *X* da projeção Albers.
* **8 dígitos seguintes**, posições 8 a 16: valor no eixo *Y* da projeção Albers.
* **Úlimo dígito**: número do nível hierárquico da célula, seguindo a convenção *L0*=500KM, *L1*=100KM, ..., *L5*=1KM, *L6*=200M.

Por exemplo, o valor do `gid` da célula de 200M que contém o [Marco Zero de São Paulo](https://pt.wikipedia.org/wiki/Marco_zero_da_cidade_de_S%C3%A3o_Paulo) é *5756000087008006*, portanto *X=5756000*, *Y=08700800* e *L=6*.

Com isso, podemos indexar além das células fornecidas pelos shapefiles do IBGE, todas as demais, criando um grande e econômico _cache_ das grades de sumarização.

### Visualização dos identificadores

Na biblioteca são oferecidas funções geradoras da geometria da célula, **não há necessidade de se armazenar a geometria da célula**. As funções, principalmente aquelas que tomam como argumento apenas o *gid*, são simples e rápidas o bastante no PostGIS. No QGIS, um grande número de células podem ser vistas simultaneamente através de uma VIEW SQL, sem cache. Por exemplo a grade *L1* inteira:

```sql
CREATE VIEW test_grade_level1 AS
  SELECT gid, grid_ibge10.draw_cell(gid) geom
  FROM grid_ibge10.censo2010_info
  WHERE grid_ibge10.gid_to_level(gid)=1;
```

Abaixo ilustradas as grades *L0* e *L1*  com respectivamente células de lado 500KM e 100KM, em seguida um zoom para destacar a VIEW da grade *L2* de 50KM.

![](assets/grades-L0_L1.png)

As grades *L0* e *L1* podem também ser visualizadas no repositório git, respectivamente como [`grid_ibge500km.geojson`](http://git.osm.codes/BR_IBGE/blob/main/data/grid_ibge500km.geojson) e [`grid_ibge100km.geojson`](http://git.osm.codes/BR_IBGE/blob/main/data/grid_ibge100km.geojson).

![](assets/grades-L0_L1_L2.png)

### Resolução dos identificadores de célula

Cada célula da grade tem seu nome, ou seja, um identificador único expresso conforme convenções do IBGE.
O nome pode ser "resolvido" em geometria da célula. Essa resolução é realizada por funções de biblioteca. Exemplos:

* resolução do nome em *gid*: função `name_to_gid()`.
* resolução do nome  em coordenadas, ou em geometria da célula: funções `name_to_parts()`, `name_to_xyLcenter()`, `draw_cell()` e outras.

### Resolução de ponto em célula

A solução proposta na presente versão indexada por XY permite usar a representação interna invez da busca geométrica.

Por exemplo o ponto XY=(4580490.89,8849499.5) pode primeiramente ser arredondado para inteiros e depois aproximado para a célula mais próxima, conforme algoritmo tradicional de "snap to grid". A função `geoURI_to_gid()` implementa a resolução do ponto dado por [geoURI](https://en.wikipedia.org/wiki/Geo_URI_scheme).

### Adaptações para outros países

Conforme necessidades, os _scripts_ SQL podem ser facilmente adaptados, desde que refatorando nos diversos scripts. As adaptações mais comuns são:

* SRID da projeção Albers do IBGE: o projeto usa o EPSG:10857 (SIRGAS 2000 / Brazil Albers), registrado em 2025 com os mesmos parâmetros da convenção anterior 952019, que segue cadastrada em `pubLib05` apenas por compatibilidade. Para outro SRID, mude o valor 10857.

* Uso do *SQL schema* `public` (sem *schema*) no lugar de : basta eliminar os comandos DROP SCHEMA e CREATE SCHEMA correspondentes, e alterar todas as ocorrências do marcador `grid_ibgeXX.` (na biblioteca) e de `grid_ibge10.`/`grid_ibge22.` (nas partes específicas de cada censo) para `public.`.

* Discarte do preparo: a operação de `DROP CASCADE` pode ser comentada caso esteja realizando testes, fazendo por partes, ou reusando o *schema* em outras partes do seu sistema.

### API
As funções de resolução para uso na API são descritas no README do `/src`. Com devidas configurações no NGINX elas se tornam os seguintes _endpoints_:

* ... osm.org/geo:br_ibge2010:{nome} ou {gid}  .. idem osm.org/geo:br_cep:04569010  por hora retorna CRP. ou busca br_crp mas
* Endpoint `br_ibge.osm.org/{cell_id}`:  retorna célula solicitada na sintaxe original,  por exemplo `5KME5300N9630`.
* Endpoint `br_ibge.osm.org/geo:{lat},{long}`:  efeua `search_cell(p_x,p_y,5)`, ou seja, retorna célula de 1km.
* Endpoint `br_ibge.osm.org/geo:{lat},{long};u={uncertainty}`: usa a incerteza para deduzir o nível mais próximo e efeuar `search_cell(p_x,p_y,p_level)`. Por exemplo erro de 5km a 10km retorna células de 10 km.
* ...  

Ilustrando através de pontos de controle:  

| municipality            | name                                    | geo_uri                   | wikidata_id                            | `osm.codes/geoURI`      |
|-------------------------|-----------------------------------------|---------------------------|-----------------------------------------|------------------|
| São Paulo               | Marco Zero de São Paulo                 | geo:-23.550385,-46.633956 | [10325364](https://www.wikidata.org/wiki/Q10325364) | [link API](http://osm.codes/geo:-23.550385,-46.633956) |
| Amazonas                | Teatro Amazonas                         | geo:-3.130278,-60.023333  | [1434444](https://www.wikidata.org/wiki/Q1434444)  |  [link API](http://osm.codes/geo:-3.130278,-60.023333) |
| Brasília                | Palácio Nereu Ramos                     | geo:-15.799717,-47.864131 | [4155889](https://www.wikidata.org/wiki/Q4155889)  |  [link API](http://osm.codes/geo:-15.799717,-47.864131) |
| ...                | ... | ...| ....| ... | ... |

Demais exemplos no *dataset* [`data/ptCtrl.csv`](data/ptCtrl.csv).

----------------

### INSTALAÇÃO, COMPATIBILIDADE, BIBLIOTECA, ETC

Documentação para demais detalhes, ver [`/src/README.md`](src/README.md):

* [SRC/INTRODUÇÃO](src/README.md#introdução)

* [SRC/BIBLIOTECA](src/README.md#biblioteca-principal)
    * Uso geral
    * Interação API PostgREST

* [SRC/INSTALAÇÃO](src/README.md#instalação)
    * Instalando somente o zip
    * Reproduzindo o processo completo
    * Compatibilidade
    * Script NGINX

------

### DISTRIBUIÇÃO DA GRADE COMPACTA

Na pasta `/data` temos:
* [grid_ibge_censo2022_info.zip](data/grid_ibge_censo2022_info.zip): grade compacta CSV zipada, com dados do Censo 2022 (colunas `gid, pop, dom_ocu, is_cache`); MD5 `bc37df4360914c15a3e20df7095263bd`, conferível com `md5sum data/grid_ibge_censo2022_info.zip`.
* [md5sum_2022.txt](data/md5sum_2022.txt) e [sha256sum_2022.txt](data/sha256sum_2022.txt): checksums dos dados-fonte originais IBGE de 2022.
* [grid_ibge_censo2010_info.zip](data/grid_ibge_censo2010_info.zip): grade compacta CSV zipada, com dados do Censo 2010.
* [md5sum.txt](data/md5sum.txt) e [sha256sum.txt](data/sha256sum.txt): checksums dos dados-fonte originais IBGE de 2010, e da grade compacta.
* [quadrantes.geojson](data/quadrantes.geojson): geometria do nível *L0* com  contornos dos níveis *L5* e *L6*.

Resumo das **metas alcançadas pelo projeto**:

* Arquivo CSV: `grid_ibge_censo2010_info.csv` tem ~340&nbsp;Mb, que zipado resulta em **47&nbsp;Mb** (14% de 339Mb).
  - *reduziu o tamanho da distribuição* (de 849&nbsp;Mb) para **6%**.
  - *simplificou a estrutura*: o CSV é muito mais simples, legível, aberto e universal do que *shapfiles*.
* *Otimizadada para SQL*: o uso do identificador de célula como indexador tornou muito mais ágeis as funções de conversão, garantem o uso nas aplicações estatísticas e de recuperação da informação.  
* *Otimizada para PostGIS e similares*: a biblioteca de reconstrução geométria é rápida e na maior parte das aplicações dispensa o cache de geometria.
* *Reduziu a ocupação em disco no banco de dados SQL*: de ~4112&nbsp;MB (13286489&nbsp;linhas e ~325&nbsp;bytes/linha) para ~17%=693&nbsp;MB   (13924454&nbsp;linhas e ~52&nbsp;bytes/linha).
