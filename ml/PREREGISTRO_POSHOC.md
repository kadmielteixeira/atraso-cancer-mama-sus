# Pré-registro da análise exploratória PÓS-HOC (Parte 3; D38)

Data: 2026-11-29. Este arquivo vai para o git **antes** de qualquer variável ser calculada e de qualquer modelo ser ajustado.
**Pós-hoc** quer dizer que as variáveis foram definidas depois de os testes temporais terem sido vistos no ponto de parada 2. Tudo roda **uma única vez**, sem ajustes depois de olhar os testes, e todos os resultados são reportados, sejam quais forem. Os resultados são associações, não efeitos causais.

Se for preciso corrigir um erro de código (falha de execução, junção errada), a correção é registrada aqui, na seção "Desvios", com o motivo. Nenhuma alteração pode ser motivada pelo desempenho nos testes.

## Partições, população e hiperparâmetros
Os mesmos da fase de ML: população principal (259.421), treino 2009–2018, testes 2019, 2020–21 e 2022–25 (principal), seed 20121122, hiperparâmetros de `tune_*.rds`. O XGBoost escolhe o número de árvores pela mesma CV de 5 folds agrupada por CNES (`folds_cv = TRUE`, como no conjunto B original).

## Variáveis (modelo de Andersen)

Todas as datas usam a data de diagnóstico da paciente-índice (`dt_diag`). "Ano anterior" = dezembro do ano anterior ao diagnóstico, como em D28.

### Bloco Paciente (só modelo A)
| Variável | Definição |
|---|---|
| `her2` | 1 se o procedimento da 1ª APAC (`proc`) é anti-HER2: 0304040185, 0304020419, 0304020427, 0304020435, 0304020443 (descrições do SIGTAP com "HER-2 POSITIVO"; códigos confirmados em TB_SIGTAW e na coorte). 0 nos demais casos ("HER2 não identificado", o que não significa HER2 negativo). |

### Bloco Serviço (hospital de tratamento; só modelo A)
| Variável | Definição |
|---|---|
| `carga` | (nº de pacientes da coorte incidente completa, 662.830, com `dt_trat` no mesmo CNES em [dt_diag − 90 d, dt_diag) ÷ 3) ÷ (nº com `dt_trat` em [dt_diag − 365 d, dt_diag) ÷ 12). É a razão entre o ritmo mensal recente e o do último ano (≈ 1 = estável). Se o denominador for 0: `carga = 1` e `carga_sem_hist = 1`. Diagnósticos de 2009 têm janela incompleta (a coorte começa em 2009) e recebem `janela_incompleta = 1`. Escala log nos modelos lineares. |
| `n_onc` | Nº de profissionais distintos (`CNS_PROF`) com CBO de oncologia **clínica** no CNES-PF do estabelecimento em dezembro do ano anterior. CBO 225121 "Médico oncologista clínico" (CBO 2002, confirmado em TAB_CNES/DBF/CBO.dbf), mais os equivalentes da mesma tabela 2231F6 "Médico cancerologista clínico" e 223145 "Médico oncologista" (versões anteriores da CBO 2002). log1p nos modelos lineares. |
| `pac_por_onc` | (nº de pacientes da coorte incidente completa que iniciaram no estabelecimento no ano-calendário anterior) ÷ `n_onc`. Se `n_onc = 0`: `pac_por_onc = 0` e `sem_onc = 1`. log1p nos modelos lineares. |
| `taxa_hosp` (só **A+**) | % de início > 60 dias entre as pacientes da **população principal** tratadas no mesmo CNES com `dt_diag` em [d − 60 − 365 d, d − 60 d). Na data-índice, o desfecho de todas elas já estava definido. Encolhimento empirical Bayes beta-binomial: prior (α, β) estimado por momentos nas taxas hospital-ano do **treino**; taxa = (k + α)/(n + α + β). Se n = 0: `taxa_hosp` = média do prior e `hosp_sem_hist = 1`. Logit nos modelos lineares. |

### Bloco Território (modelos A e B)
| Variável | Definição |
|---|---|
| `pop_mun` | População estimada do município de residência, estimativa oficial IBGE enviada ao TCU (DATASUS `/IBGE/POPTCU`, POPTBR{aa}), no ano anterior ao diagnóstico. Escala log. |
| `dist_prox` | Distância geodésica (mesmo método de D28: centroides IBGE 2022, s2) do município de residência ao município mais próximo com estabelecimento habilitado em oncologia (CACON, UNACON ou complexo hospitalar; CNES-HB de dezembro do ano anterior). Vale 0 se houver um no próprio município. log1p nos modelos lineares. |
| `n_estab_rs` | Nº de estabelecimentos habilitados em oncologia (mesma definição) localizados na região de saúde de residência, em dezembro do ano anterior. Mapeamento município → região de saúde oficial do CNES (TAB_CNES/CNV/{UF}_regsaudmun.cnv). log1p nos modelos lineares. |
| `idhm` | IDHM do município de residência, **edição 2010** (Atlas do Desenvolvimento Humano, PNUD/IPEA/FJP). É a mais recente com dado municipal: a edição com o Censo 2022 ainda não saiu, e as atualizações por PNAD Contínua cobrem só UF e regiões metropolitanas. Fonte: ipeadata (série ADH_IDHM). |
| `taxa_rs` (só **B+**) | Igual a `taxa_hosp`, mas entre as pacientes da população principal **residentes** na mesma região de saúde, com o mesmo encolhimento (prior estimado em região-ano do treino) e o indicador `rs_sem_hist`. |

Faltantes (municípios sem população, IDHM ou região): mediana do treino e indicador próprio, quando houver mais de 0,1% de faltantes. Caso contrário, só a mediana.

## Modelos
| Nome | Preditores | Algoritmos |
|---|---|---|
| A + novas | A + `her2` + `carga` (+ indicadores) + `n_onc` + `pac_por_onc` (+ `sem_onc`) + território | logística, multinível, XGBoost |
| A+ | A + novas + `taxa_hosp` (+ `hosp_sem_hist`) | logística, multinível, XGBoost |
| B + território | B + território | logística, XGBoost |
| B+ | B + território + `taxa_rs` (+ `rs_sem_hist`) | logística, XGBoost |

- O multinível não se aplica ao B, que por definição não usa o hospital (D27).
- Multinível com `nAGQ = 0`, intercepto aleatório por CNES. Em D35, o `nAGQ = 0` reproduziu o Laplace no modelo A: AUC idênticas até a 5ª casa, coeficientes com diferença máxima de 0,012. O Laplace levaria cerca de 5 h por modelo.
- Para comparar os blocos na mesma métrica, o multinível A original também é reajustado com `nAGQ = 0`.

## Blocos de Andersen (sequência fixa)
- **A:** A original → + Paciente (`her2`) → + Serviço (carga, oncologistas) → + Território (= A + novas) → + taxa histórica (= A+).
- **B:** B original → + Território → + taxa da região (= B+).
- **Para cada passo e cada teste:** ΔAUC e ΔBrier em relação ao passo anterior e ao modelo original, com IC por bootstrap pareado (B = 200).
- **No multinível:** variância do CNES em cada passo e a proporção explicada em relação ao modelo nulo (y ~ 1 + (1|cnes), `nAGQ = 0`).

## SHAP
XGBoost "A + novas" (sem a taxa histórica), na mesma amostra de 20 mil do treino e com a mesma agregação do one-hot.

## Desvios
1. **`carga` em log1p, não em log** (registrado antes de ajustar qualquer modelo): a carga é 0 em parte dos casos (nenhum início nos 3 meses anteriores), e o log puro não é definido em 0. Não houve nenhuma olhada nos testes.
2. **Erros de execução corrigidos durante o cálculo das variáveis**, sem relação com os resultados: tipos de coluna; novas tentativas quando o FTP do DATASUS falha; nomes de coluna diferentes no POPTBR de cada ano.
