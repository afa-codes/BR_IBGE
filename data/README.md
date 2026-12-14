## Dados da Grade Compacta

Nesta pasta são mantidos os arquivos de dados do projeto. Os principais são descritos pelo [`datapackage.yaml`](../datapackage.yaml) na pasta-raiz. Os mais procurados são os _downloads_ da Grade Compacta:

* **Censo 2022**: [grid_ibge_censo2022_info.zip](https://github.com/afa-codes/BR_IBGE/raw/main/data/grid_ibge_censo2022_info.zip), MD5 `bc37df4360914c15a3e20df7095263bd`, colunas `gid, pop, dom_ocu, is_cache`;
* Censo 2010: [grid_ibge_censo2010_info.zip](https://github.com/afa-codes/BR_IBGE/raw/main/data/grid_ibge_censo2010_info.zip), colunas `gid, pop, pop_fem_perc, dom_ocu, is_cache`.

Os arquivos zip são distribuídos por [git LFS](https://git-lfs.com/): instale-o antes de clonar o repositório. Os *checksums* dos arquivos originais do IBGE estão em [`md5sum_2022.txt`](md5sum_2022.txt) e [`sha256sum_2022.txt`](sha256sum_2022.txt) (Censo 2022) e em [`md5sum.txt`](md5sum.txt) e [`sha256sum.txt`](sha256sum.txt) (Censo 2010). Para carregar os dados num banco PostgreSQL, veja a seção [COMO USAR](../README.md#como-usar-git-e-make) do README principal.

O arquivo [`ptCtrl.csv`](ptCtrl.csv) contém os "pontos de controle", que podem ser editados [nesta planilha colaborativa](https://docs.google.com/spreadsheets/d/1Z5Z98Q6D-mg4LGrURuayAEB7zkobJZlM2IkUxmXaBlg/edit#gid=0).

Na [seção "Distribuição" do README de apresentação do projeto](../README.md#distribuição-da-grade-compacta) maiores detalhes.

*Package* validado por `frictionless validate ../datapackage.yaml`.

------

Os formatos de arquivo e descritores de metadados seguem as recomendações  de   https://frictionlessdata.io/<br/>Foram utilizadas as [ferramentas do *framework* FrictionLessData](https://framework.frictionlessdata.io/docs/guides/quick-start).

<!-- Check also olds:
* https://create.frictionlessdata.io/
* https://www.youtube.com/watch?v=VrdPj28-L9g


-->
