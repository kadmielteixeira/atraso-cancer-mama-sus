# Fase de ML: ponto de parada 1 (variáveis e auditoria de leakage)

Data: 2026-11-28 · Decisões: D27–D29 (`DECISOES.md`).
Scripts: `ml/01_habilitacoes_oncologia.R`, `02_baixar_cnes.R`, `03_distancias.R`, `04_base_modelagem.R`.
Saídas: `ml/saidas/` (`auditoria_leakage.csv`, `variaveis_excluidas.csv`, `base_modelagem_console.txt`, tabela oficial de habilitações).
Base: `<DATASUS_MAMA_DADOS>/ml/base_modelagem.parquet`.

**População:** desfecho principal (prévia + paliativa estádio IV), **n = 259.421**, **340 estabelecimentos**. **Desfecho:** início > 60 dias, **44,2%**.

| Partição | n | > 60 dias |
|---|---|---|
| Treino 2009–2018 | 115.903 | 40,5% |
| Teste 2019 | 17.658 | 45,4% |
| Teste 2020–2021 | 40.347 | 43,9% |
| Teste 2022–2025 | 85.513 | 49,1% |

A prevalência do desfecho sobe 8,6 p.p. entre o treino e o teste principal. Isso antecipa a perda de calibração de nível que a investigação de 2022 vai examinar.

## 1. Construção das variáveis

**Fontes externas:**
- **CNES ST e HB** (FTP DATASUS `/CNES/200508_/Dados`): arquivos de **dezembro de 2008 a 2024**, 459 + 459, sem erros. Cada paciente recebe a situação do seu estabelecimento em **dezembro do ano anterior ao diagnóstico**, ou seja, informação que já existia antes do diagnóstico.
- **Habilitação oncológica:** códigos conferidos na tabela oficial `TAB_CNES/DBF/HABILITA.DBF` (`ml/saidas/cnes_habilita_tabela_oficial.csv`):

  | Grupo | Códigos oficiais |
  |---|---|
  | CACON | 1701 (CACON I), 1702 (CACON II), 1703 (CACON III), 1712 (CACON), 1713 (CACON com oncologia pediátrica) |
  | UNACON | 1706 (UNACON), 1707 (com radioterapia), 1708 (com hematologia), 1709 (com oncologia pediátrica), 1710 (exclusiva de hematologia), 1711 (exclusiva de oncologia pediátrica) |
  | Oncologia clínica de complexo hospitalar | 1716 |
  | Serviço isolado de quimioterapia | 1705 |
  | Outra habilitação oncológica | 1704 (radioterapia isolada), 1714 (hospital geral com cirurgia oncológica), 1715 (radioterapia de complexo), 1717/1718 (oncologia cirúrgica porte A/B), 1722 (tratamentos integrados sincrônicos) |

  Considera-se ativa a habilitação sem competência final ou com fim ≥ dezembro daquele ano. Quando há mais de uma, vale a mais alta, na ordem da tabela acima (proposta D29).
- **Natureza jurídica:** `NAT_JUR` do ST, agrupado como na tabela oficial `ESFERAJURC.CNV`:
  - pública: 1xxx, 2011 e 2038;
  - sem fins lucrativos: 3xxx;
  - privada empresarial: demais 2xxx e 4xxx.

  Nos arquivos sem `NAT_JUR` (14,1% das pacientes, anos mais antigos), uso o campo `NATUREZA` (`NATUREZA.CNV`) com o mesmo agrupamento.
- **Volume:** número de pacientes distintas (CNS) do sexo feminino com APAC C50 no estabelecimento **no ano civil anterior ao diagnóstico**, contadas nos dados brutos (proposta D29).
- **Distância:** centroides da **malha municipal do IBGE de 2022**, obtida com `geobr` 1.9.1 (`read_municipality`, `simplified = FALSE`, dados redistribuídos pelo IPEA). Centroide com `sf::st_centroid` e distância geodésica (s2), em km.
  - Os códigos do SIA têm 6 dígitos e são casados pelos 6 primeiros da malha.
  - Os códigos do DF (53xxxx) foram unificados em Brasília (530010), porque o IBGE trata o DF como município único.
  - Restou 1 paciente sem distância.
- **Raça/cor:** códigos oficiais `TAB_SIA/CNV/RACA_COR.CNV`: 01 branca, 02 preta, 03 parda, 04 amarela, 05 indígena. "Sem informação" (99), "não exigido" (00) e códigos indevidos ficam como **"não informado"**.

## 2. Auditoria de leakage

| Variável | Modelo | Origem | Quando é conhecida | Risco | % faltante |
|---|---|---|---|---|---|
| idade | A e B | AP_NUIDADE (AP_COIDADE = 4), 1ª APAC com valor | no diagnóstico (registrada na 1ª APAC; diferença de até 1 ano) | baixo | 0,01 |
| raça/cor | A e B | AP_RACACOR | no diagnóstico | baixo | **13,26** ("não informado") |
| estádio | A e B | AQ_ESTADI, 1º registro com estádio informado | no estadiamento, logo após o diagnóstico | baixo a moderado | 0 |
| finalidade | A e B | forma SIGTAP do procedimento da 1ª APAC | no planejamento do tratamento | **moderado** | 0 |
| tipo | A e B | descrição SIGTAP do procedimento da 1ª APAC | no planejamento do tratamento | **moderado** | 0 |
| UF de residência | A e B | AP_MUNPCN da 1ª APAC | no diagnóstico | baixo | 0 |
| região de residência | A e B | derivada da UF | no diagnóstico | baixo | 0 |
| fora do município | só A | AP_MUNPCN vs AP_UFMUN | no início do tratamento | moderado (só A) | 0 |
| distância (km) | só A | centroides IBGE 2022 | no início do tratamento | moderado (só A) | 0,00 (1 paciente) |
| habilitação oncológica | só A | CNES HB, dez. do ano anterior | atributo anterior ao diagnóstico; o estabelecimento é definido depois | moderado (só A) | 0,02 |
| natureza jurídica | só A | CNES ST, dez. do ano anterior | idem | moderado (só A) | 0,02 |
| volume do ano anterior | só A | APACs C50 do estabelecimento no ano anterior | idem | moderado (só A) | 0 |
| ano do diagnóstico | A e B | AQ_DTIDEN | no diagnóstico | nenhum | 0 |
| mês do diagnóstico | A e B | AQ_DTIDEN | no diagnóstico | nenhum | 0 |
| CNES (grupo) | multinível e CV | AP_CODUNI da 1ª APAC | no início do tratamento | moderado (só A) | 0 |

**Variáveis excluídas** (`variaveis_excluidas.csv`):
- data e intervalo do início (desfecho);
- primeira e última competência;
- nº de APACs e sequência de finalidades;
- conflito na 1ª competência;
- motivo de saída e óbito;
- data da 1ª APAC inicial;
- nº de datas de diagnóstico;
- AQ_TRANTE;
- código bruto do procedimento (redundante com finalidade e tipo);
- CID.

**Leakage estrutural, que nenhuma variável resolve:** a coorte só inclui quem **iniciou** o tratamento em até 730 dias, então a seleção depende do desfecho (D08). Os modelos estimam o atraso **entre as pacientes que iniciaram**.

## 3. Distribuições (n, %, % > 60 dias)
- **Raça/cor:** branca 43,3% (40,8%); parda 35,2% (47,8%); preta 5,9% (51,5%); amarela 2,3% (42,9%); **indígena n = 65** (52,3%); não informado 13,3% (42,7%).
- **Estádio:** 0–I 3,8% · II 13,2% · III 57,7% · IV 25,3% (49,9%).
- **Finalidade:** prévia 78,8% (42,6%); paliativa IV 21,2% (50,1%).
- **Tipo:** quimio/terapia-alvo 91,0% (42,8%); hormônio 9,0% (58,2%).
- **Região:** Norte 4,6% (56,6%); Nordeste 26,1% (41,6%); Sudeste 44,1% (48,3%); Sul 18,2% (33,7%); Centro-Oeste 7,1% (47,3%).
- **Habilitação:**
  - UNACON 64,7% (45,2%);
  - CACON 32,1% (42,0%);
  - complexo hospitalar 2,0% (36,1%);
  - sem habilitação 1,0% (65,0%);
  - serviço isolado 0,2%;
  - outra habilitação: n = 62;
  - não localizado no CNES: n = 54.
- **Natureza:** sem fins lucrativos 62,4% (43,2%); pública 31,5% (48,5%); privada empresarial 6,1% (31,9%).
- **Fora do município:** 53,3% (45,0% contra 43,2%).
- **Numéricas:**
  - idade: mediana de 53 anos;
  - distância: mediana de 14,6 km (p75: 58,8; máx.: 3.430);
  - volume: mediana de 1.003 pacientes/ano (0 a 5.942).

## 4. Decisões que preciso que você confirme antes dos modelos

1. **Volume (D29):** pacientes distintas com **qualquer** APAC C50 no estabelecimento no ano anterior, e não só as da coorte de incidentes. Motivo: a coorte começa em 2009, então não haveria volume para os diagnósticos de 2009. Alternativa: usar só as incidentes e perder 2009 do treino.
2. **Hierarquia de habilitação (D29):** CACON > UNACON > complexo > isolado > outra > nenhuma. Proposta para a modelagem: juntar as categorias raras (isolado, outra, sem habilitação e não localizado; n = 3.077) em **"outros/sem habilitação"**.
3. **Finalidade, tipo e estádio no modelo B:** vêm da 1ª APAC (risco moderado de leakage). Opções:
   - (a) manter, como aprovado;
   - (b) manter e rodar uma sensibilidade do B sem finalidade e tipo.

   Recomendo a (b).
4. **UF e região juntas:** a UF está aninhada na região. Nas logísticas, proponho usar só a UF, porque a região é redundante. Nos modelos de árvore, XGBoost e MLP, as duas. Para a justiça e a validação geográfica, a região.
5. **Raça indígena (n = 65):** proponho manter como categoria própria, sem fundir com outros grupos, e reportar os intervalos de confiança largos.
6. **Distância = 0 no mesmo município:** é uma limitação conhecida, porque o centroide subestima o deslocamento em municípios grandes. Proponho manter a distância e o indicador "fora do município" juntos, como aprovado.
