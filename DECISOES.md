# Registro de decisões

Formato: data · decisão · motivo · impacto · status (tomada / **aguardando aprovação**).

---

## 2026-11-28 · D01 · Ambiente virtual fora do OneDrive
- **Decisão:** venv em `%USERPROFILE%\.venvs\cancer_mama` (não em `.venv/` na pasta do projeto).
- **Motivo:** a pasta do projeto está no OneDrive; sincronizar milhares de arquivos de um venv é lento e pode corromper binários.
- **Impacto:** nenhum na análise. `requirements.txt` permite recriar o ambiente em qualquer lugar.
- **Status:** tomada (operacional, não metodológica).

## 2026-11-28 · D02 · Python 3.14.4 e `pyreaddbc` sem instalação
- **Fato:** `pyreaddbc` (2.0.4, todas as versões) não publica wheel para Windows; a compilação exige Microsoft C++ Build Tools ≥ 14.0, ausentes na máquina. Também não há WSL.
- **Decisão provisória:** para concluir a Etapa 1, escrevi `prontidao/dbc_puro.py`, um port em Python puro do `blast.c` (Mark Adler; PKWare DCL), o mesmo algoritmo que o `pyreaddbc` usa. Cada conversão é verificada pela estrutura do DBF (cabeçalho + nº de registros × tamanho do registro = tamanho do arquivo) e pela contagem de linhas lidas pelo `dbfread`. Os 22 arquivos distintos convertidos (20 AQ, 2 SIM) passaram.
- **Impacto:** o script principal **não** foi alterado e continua dependendo do `pyreaddbc`. O conversor puro é lento (AQSP1712: 27 s/arquivo) e não foi validado contra o `pyreaddbc` byte a byte.
- **Status:** superada por D04 (projeto migrou para R; `read.dbc` substitui o `pyreaddbc`).

## 2026-11-28 · D03 · Sem alterações no script antes da prontidão
- **Decisão:** nenhuma linha de `datasus_mama_quimio.py` foi alterada (hoje em `legado_python/`). Problemas encontrados estão listados no relatório como propostas.
- **Status:** tomada (conforme instrução).

## 2026-11-28 · D04 · Migração do projeto inteiro para R
- **Decisão:** todo o projeto (download, coorte, análises, ML) passa a ser feito em R, a pedido da pesquisadora. O código Python foi movido para `legado_python/` (mantido no git como referência, não será usado em produção).
- **Motivo:** exigência do projeto (tudo em R). Bônus técnico: o `read.dbc` compila com o Rtools43 já instalado, o que resolve o bloqueio do `pyreaddbc` (D02).
- **Impacto:** nenhuma escolha metodológica muda por causa da linguagem. Os achados sobre os dados da Etapa 1 em Python foram reproduzidos em R com números idênticos (ver relatório). A validação cruzada `read.dbc` vs conversor Python deu 0 diferenças em 8.328.134 células.
- **Status:** tomada.

## 2026-11-28 · D05 · R 4.3.0 + renv, biblioteca fora do OneDrive
- **Decisão:** usar o R 4.3.0 (ucrt) e o Rtools43 já instalados. Pacotes geridos por `renv` (`renv.lock`), com biblioteca em `<biblioteca-renv-local>` (definida em `.Renviron`). Binários do CRAN para R 4.3; `read.dbc` 1.2.0 compilado do arquivo do CRAN (`R/00_setup.R`).
- **Motivo:** evitar trocar o R durante o trabalho; o OneDrive não deve sincronizar a biblioteca de pacotes.
- **Impacto:** versões de pacotes mais antigas que as atuais (ex.: xgboost 1.7.9.1, data.table 1.17.0), porém fixas. Atualizar o R depois exigiria refazer o `renv.lock` e conferir os resultados.
- **Status:** tomada provisoriamente; **aguardando confirmação** (P4 do relatório).

## 2026-11-28 · D06 · Campo vazio = NA na leitura
- **Decisão:** `ler_dbc()` converte textos de ISO-8859-1 para UTF-8, remove espaços e transforma vazio em `NA`. Também confere o nº de linhas lidas contra o cabeçalho DBF e interrompe se houver divergência.
- **Motivo:** o `read.dbc` devolve parte dos vazios como `NA` e parte como `""`; sem padronizar, contagens de "não informado" saem erradas.
- **Impacto:** nenhum nos valores; garante que "não informado" seja contado de forma consistente.
- **Status:** tomada (operacional).

## 2026-11-28 · D07 · AQ_TRANTE e o corte "quimio como 1º tratamento" (P2, aprovada)
- **Decisão:** `AQ_TRANTE` igual a `'0'` ou vazio = *não informado* (NA, nunca "N"). `quimio_primeiro_trat = 1` se `AQ_TRANTE == "N"` e `AQ_DTINI1` vazia; `0` se `AQ_TRANTE == "S"` ou `AQ_DTINI1` preenchida; `NA` caso contrário. O corte só é aplicado em UF-competências (AP_CMP) com ≥ 95% de registros C50 codificados em S/N; fora delas o indicador é NA.
- **Motivo:** o `'0'` não existe no dicionário (TRA_ANTE.CNV) e predomina até ~2016; o script original o tratava como "não é 1º tratamento".
- **Impacto:** o subgrupo "quimio como 1º tratamento" fica restrito, na prática, a ~2017+. A % de não informados por UF e ano é reportada.
- **Status:** aprovada pela pesquisadora em 2026-11-28.

## 2026-11-28 · D08 · Definições do pipeline em R (P3, aprovada)
1. **Competência de referência:** `AP_CMP` (atendimento) substitui `AP_MVM` (processamento) para primeira competência, washout e janela final. *Impacto:* reapresentações atrasadas deixam de deslocar a entrada na coorte.
2. **Idade:** usada só quando `AP_COIDADE == "4"` (anos); caso contrário, NA.
3. **Datas implausíveis:** no nível do registro, `AQ_DTIDEN`/`AQ_DTINTR` anteriores a 2000-01-01 ou posteriores ao último dia da competência (`AP_CMP`) viram NA antes do mínimo por paciente; cada exclusão é contada. O limite de intervalo 0–730 dias continua como no original.
4. **Data de início:** principal = `min(AQ_DTINTR)` por paciente (como no original). Sensibilidade = `AQ_DTINTR` da 1ª APAC inicial (`AP_TPAPAC == "1"`).
5. **Sexo:** só `AP_SEXO == "F"`; registros masculinos são excluídos e contados no fluxograma.
- **Mantidos do original:** washout de 12 meses, 12 meses finais excluídos, limiar de 60 dias, atributos do paciente = primeiro valor não ausente por coluna na ordem das competências, categorias de estádio (0-I, II, III, IV, Ignorado), série mensal com meses de n ≥ 30, grade SARIMA do original, KM com evento = início da quimio.
- **Status:** aprovada pela pesquisadora em 2026-11-28.

## 2026-11-28 · D05 (confirmação) · R 4.3.0
- **Status:** confirmada pela pesquisadora em 2026-11-28 (P4: seguir com o R 4.3.0).

## 2026-11-28 · D09 · Cobertura do washout pelo mês de processamento (correção de implementação da D08.1)
- **Decisão:** início e fim da cobertura observada (base do washout e da janela final) = menor e maior `AP_MVM` dos dados baixados. A entrada de cada paciente (1ª competência) continua por `AP_CMP`, como aprovado na D08.1.
- **Motivo:** no piloto, `AP_CMP` começava em 11/2017 (reapresentações em arquivos de 2018), e o washout contaria 2 meses não observados, deixando casos prevalentes entrarem como incidentes.
- **Impacto (piloto):** coorte 1.440 → 1.365; > 60 dias 50,2% → 49,2%.
- **Status:** tomada (corrige a implementação, mantém a intenção aprovada: washout de 12 meses de dados observados).

## 2026-11-28 · D10 · Variáveis descritivas de finalidade e hormonioterapia
- **Decisão:** a coorte ganha `finalidade_1a_apac` (forma de organização SIGTAP: 030404 prévia/neoadjuvante, 030405 adjuvante, 030402 paliativa; fonte `TAB_SIA/CNV/FORMORGG.CNV`) e `hormonioterapia_1a_apac` (descrição SIGTAP em `TAB_SIA/DBF/TB_SIGTAW.dbf` contém "HORMONIOTERAPIA" ou "POR HORMON").
- **Motivo:** o piloto mostrou que `AQ_TRANTE` não identifica a cirurgia prévia e que a coorte inclui hormonioterapia (ver RELATORIO_PILOTO, M1 e M2).
- **Impacto:** nenhum filtro mudou; as variáveis só descrevem. O uso delas em cortes ou exclusões aguarda aprovação.
- **Status:** tomada (descritiva). **Pendentes:** M1 (redefinir "quimio como 1º tratamento") e M2 (hormonioterapia).

## 2026-11-28 · D11 · Download nacional antes de fechar M1/M2; saída fora do OneDrive
- **Decisão:** iniciar o download nacional (AQ 2008–09/2026, 27 UFs; SIM 1996–2026) antes de decidir M1 e M2, a pedido da pesquisadora. Saída em `<DATASUS_MAMA_DADOS>` (fora do OneDrive). O download guarda **todas as colunas** dos registros C50, então nenhuma definição pendente depende dele.
- **Ajustes de engenharia:** (1) pré-filtro "contém C50" no texto bruto antes da conversão, com o filtro definitivo reaplicado depois; validado no piloto: 182/182 arquivos com conteúdo idêntico e mesmas contagens, 23% menos tempo; (2) log e progresso gravados a cada lote de 40 arquivos.
- **Impacto:** nenhum nos dados.
- **Status:** tomada.

## 2026-11-28 · D12 · Timeout de transferência no FTP; download nacional concluído
- **Decisão:** `ftp_baixar()` passa a abortar e tentar de novo quando a transferência fica 60 s abaixo de 1 KB/s (`low_speed_limit`/`low_speed_time`), com `connecttimeout` de 60 s.
- **Motivo:** no nacional, `AQRS1703.dbc` ficou 8.673 s parado. A causa foi a suspensão do notebook (tampa fechada), mas sem timeout qualquer conexão travada prende o worker indefinidamente.
- **Resultado do download (2026-11-28):** 6.870/6.870 arquivos, 0 erros, 244,8 min de relógio (incluindo ~2,4 h de suspensão). AQ: 6.033 arquivos, 63.044.036 registros, **31.035.881 C50**. SIM: 837 arquivos, 415.026 óbitos femininos C50 (1996–2026). Disco: 1,72 GB em `<DATASUS_MAMA_DADOS>`. Log copiado para `checagens/nacional_download_log.csv`; conferência em `checagens/verificar_download.R`.
- **Achados para a validação:** (1) layouts AQ com 63 colunas (até 06/2016), 64 (com `AP_NATJUR`, de 12/2011 a 12/2020, conforme a UF) e 74 (com `AQ_MED01–10`, desde 01/2021); nenhuma coluna usada na coorte falta em algum layout. (2) Arquivos com 0 registros C50: AQAM2201, AQAM2210 e AQAM2211 (~450 registros cada, contra 1.200–2.400 C50 nos meses vizinhos) e AQSE1803 (1 registro no total), prováveis envios incompletos ao DATASUS.
- **Status:** tomada (engenharia).

## 2026-11-28 · D13 · Agregação por paciente fora da memória (DuckDB)
- **Decisão:** a etapa registro → paciente passa a rodar no DuckDB (pacote `duckdb` 1.2.1), direto sobre os parquet em disco (`memory_limit` de 4 GB, com transbordo para disco). O motor `data.table` original continua disponível (`--motor datatable`) como referência.
- **Motivo:** 31 milhões de registros C50 não cabem em memória numa máquina de 12 GB (o piloto usou ~400 MB para 65 mil registros).
- **Equivalência:** mesma lógica, inclusive a ordem de desempate dos "primeiros valores" (competência, data de início com NA por último, arquivo, linha do arquivo, igual à ordem estável do `setorder`). Validada em `checagens/validar_motor_duckdb.R`:
  - piloto (AC+SE 2018–2022): 3.554 pacientes antes dos filtros e 1.365 na coorte, **idênticos** célula a célula; fluxo, contagens, indicadores de qualidade, blocos de AQ_TRANTE e janela idênticos;
  - AC+AP+RR+SE+TO 2008–2026 (1.085 arquivos, com os três layouts e os anos de AQ_TRANTE = '0'): 16.231 pacientes e 11.216 na coorte, **idênticos**.
  - DuckDB de 4 a 5 vezes mais rápido.
- **Impacto:** nenhum nos resultados (engenharia). O SIM passa a ser lido só com a coluna `DTOBITO`.
- **Status:** tomada.

## 2026-11-28 · D14 · Pergunta principal da tese (aprovada)
- **Decisão:** a pergunta principal é o **cumprimento da Lei 12.732/2012**, ou seja, até o 1º tratamento.
- **Motivo:** o intervalo até a quimio só mede a Lei quando a terapia sistêmica é o 1º tratamento; nas adjuvantes, a cirurgia (não observável) vem antes.
- **Status:** aprovada pelo pesquisador (Kadmiel) em 2026-11-28.

## 2026-11-28 · D15 · M1: "1º tratamento" pela finalidade SIGTAP da 1ª APAC (aprovada; substitui a D07 como critério)
- **Decisão:** a finalidade vem do procedimento (`AP_PRIPAL`) da 1ª APAC da paciente (menor competência, `AP_CMP`), pela forma de organização do SIGTAP: 03.04.04 prévia (neoadjuvante/citorredutora) e 03.04.02 paliativa = 1º tratamento; 03.04.05 adjuvante = não é 1º tratamento. `AQ_TRANTE` deixa de ser critério (permanece só descritivo).
- **Condições:** confirmar os grupos na tabela SIGTAP oficial e listar os códigos de cada grupo, inclusive hormonioterapia. Se houver APACs com finalidades diferentes na mesma 1ª competência, informar a frequência e **propor uma regra antes de aplicar**. Pacientes com finalidade fora dos três grupos: informar o número e excluir da análise principal.
- **Status:** aprovada em 2026-11-28; regra para conflito na 1ª competência **pendente**.

## 2026-11-28 · D16 · M2: hormonioterapia, caminho (b) (aprovada)
- **Decisão:** hormonioterapia prévia/paliativa entra no desfecho principal, que passa a se chamar **"terapia sistêmica como 1º tratamento"**, com resultados estratificados por tipo (quimio vs. hormônio). Sensibilidade (i): só quimio.
- **Status:** aprovada em 2026-11-28.

## 2026-11-28 · D17 · Estrutura dos desfechos (aprovada)
- **Principal:** terapia sistêmica prévia ou paliativa; descumprimento = início > 60 dias após `AQ_DTIDEN`.
- **Secundário:** tempo até a quimio adjuvante, descrito como "percurso de cuidado", **nunca** como descumprimento da Lei.
- **Descritivo:** coorte total e hormonioterapia adjuvante, com a ressalva de que misturam indicadores.
- **Sensibilidades aprovadas:** (i) só quimio; (ii) paliativa restrita ao estádio IV; (iii) washout de 6, 12 e 24 meses; (iv) limite de 730 dias. Validação externa (Painel-Oncologia) só para prévia + paliativa.
- **Status:** aprovada em 2026-11-28; a análise nacional só roda após a revisão das checagens de validade do M1.

## 2026-11-28 · D18 · Descarte da sensibilidade "início pela 1ª APAC inicial" (D08.4)
- **Decisão:** descartada. No piloto (AC+SE 2018–2022, 1.365 pacientes), a data da 1ª APAC inicial (`AP_TPAPAC = 1`) coincidiu com `min(AQ_DTINTR)` em **100%** das pacientes; o resultado foi idêntico ao principal (49,2% > 60 dias; mediana de 60 dias).
- **Status:** aprovada em 2026-11-28.

## 2026-11-28 · D19 · Agregação nacional em lotes por CNS; campos de finalidade/tipo; correção de janela no DuckDB
- **Decisão:** `agregar_duckdb()` usa banco em disco e processa os pacientes em 16 lotes (`hash(CNS) %% 16`); cada paciente fica sempre no mesmo lote, então o resultado é igual ao de um lote único. Novos campos por paciente (D15/D16): `tipo_1a_apac`, `n_finalidades_1a_cmp`, `rotulos_1a_cmp`, `sequencia_finalidades` e `n_trocas_finalidade`. O tipo vem da descrição SIGTAP (`REGEX_HORMONIO`); os grupos vêm de `FORMORGS.CNV`, agora extraído do TAB_SIA pelo próprio pipeline.
- **Motivo:** a primeira rodada nacional falhou por falta de memória no DuckDB (limite de 3,7 GiB), sem gerar resultados.
- **Problema encontrado e corrigido:** no DuckDB 1.2.1, `min(cmp_dt) OVER (PARTITION BY cns)` combinado com outra janela ordenada deu valores errados em 19% das pacientes do recorte de 5 UFs (campos da 1ª competência vazios). Substituído por `first_value(cmp_dt)` na janela ordenada.
- **Validação após a correção:** idêntico ao `data.table` no piloto (3.554 pacientes / 1.365 na coorte, 25 e 38 colunas) e em AC+AP+RR+SE+TO 2008–2026 (16.231 / 11.216).
- **Desempenho nacional:** agregação + coorte em 5,6 min, pico de 3,2 GB; 659.575 incidentes.
- **Status:** tomada (engenharia). Resultados das checagens do M1 em `checagens/RELATORIO_VALIDADE_M1.md`, **aguardando revisão** do pesquisador antes da Etapa 3.

## 2026-11-28 · D20 · Regra para conflito de finalidade na 1ª competência (aprovada)
- **Decisão:** vale a APAC de início mais precoce (menor `AQ_DTINTR` na 1ª competência; havendo empate, a ordem do arquivo). `AQ_DTINTR` é considerado após a limpeza da D08.3 (datas implausíveis tratadas como ausentes, ordenadas por último). É a ordenação já usada na agregação.
- **Sensibilidade (iii):** excluir as pacientes com conflito (173 no Brasil, 0,03%).
- **Status:** aprovada pelo pesquisador em 2026-11-28.

## 2026-11-28 · D21 · Rótulo do tipo não hormonal (aprovada)
- **Decisão:** o grupo não hormonal passa a se chamar **"quimio/terapia-alvo"** (inclui anti-HER2 e inibidores CDK 4/6). A classificação continua pela descrição SIGTAP (`REGEX_HORMONIO`: "HORMONIOTERAPIA" ou "POR HORMON").
- **Status:** aprovada em 2026-11-28.

## 2026-11-28 · D22 · Desfecho principal: paliativa só no estádio IV (aprovada; substitui a D17 neste ponto)
- **Decisão:** desfecho principal = **prévia (qualquer estádio) + paliativa somente no estádio IV**, nos dois tipos. Estádio = o do 1º registro com estádio informado (`AQ_ESTADI`). Paliativas sem estádio informado ficam fora do principal e entram na sensibilidade (i).
- **Justificativa:** 21,9% das paliativas de quimio e 48,1% das de hormonioterapia estão fora do estádio IV, com intervalos mais longos (> 180 dias em 21,8% e 31,3%, contra 13,8% e 23,5% no estádio IV). É compatível com recidiva após cirurgia não observável, caso em que a terapia sistêmica não é o 1º tratamento.
- **Status:** aprovada em 2026-11-28.

## 2026-11-28 · D23 · Achados de codificação reportados como limitação (aprovada)
- **Decisão:** sem exclusões adicionais; reportar como limitação: adjuvantes no estádio IV (cerca de 4–5%), transições de finalidade clinicamente improváveis (cerca de 2,5% das trocas) e o código 0304040037 (forma "prévia", nome "estádio III – 2ª linha", 2008–2010).
- **Status:** aprovada em 2026-11-28.

## 2026-11-28 · D24 · Lista de análises de sensibilidade (aprovada; substitui as listas anteriores)
- (i) todas as paliativas, qualquer estádio, inclusive sem estádio informado (a antiga definição principal);
- (ii) só quimio/terapia-alvo, sem hormonioterapia;
- (iii) exclusão das pacientes com conflito de finalidade na 1ª competência;
- (iv) washout de 6, 12 e 24 meses;
- (v) limite de 730 dias. *Interpretação operacional:* o principal já aplica o limite de 730 dias (D08), então a sensibilidade é **sem o limite** (inclui intervalos > 730 dias), para mostrar o peso do corte.
- **Também aprovados:** desfecho secundário (quimio/terapia-alvo adjuvante, "percurso de cuidado"); validação externa com o Painel-Oncologia para prévia + paliativa no estádio IV; fluxograma STROBE/RECORD mostrando as paliativas excluídas por estádio não IV e por estádio ausente; comparação lado a lado entre o principal e a sensibilidade (i).
- **Status:** aprovada em 2026-11-28.

## 2026-11-28 · D25 · Último mês da janela de diagnósticos entra inteiro (correção de implementação)
- **Problema:** o fim da janela (`cmp_max` − 12 meses) era o 1º dia do mês, e o filtro `dt_diag <= fim` incluía, desse último mês, só as pacientes diagnosticadas no dia 1º. Na série nacional, set/2025 aparecia com 28% > 60 dias (amostra viciada). O defeito vinha do script original.
- **Correção:** o filtro passa a ir até o último dia do mês final (`dt_diag <= último dia de fim_valido`). Mantém a intenção aprovada ("12 meses finais excluídos").
- **Impacto:** acrescenta os diagnósticos dos dias 2 a 31 do último mês; reexecutado (piloto e nacional).
- **Status:** tomada (corrige a implementação).

## 2026-11-28 · D26 · Etapa 3 concluída: validação externa com o Painel-Oncologia
- **Execução:** consulta pública ao TabNet do Painel-Oncologia (C50, sexo feminino, 1º tratamento = quimioterapia, diagnósticos de 2013 a 2025, dados de 15/11/2026), reproduzível por `checagens/painel_oncologia.R`. O TabNet ignora campos com espaço codificado como `%20`; o script codifica como o navegador (windows-1252, espaço = `+`) e confere na SQL ecoada que os três filtros foram aplicados.
- **Resultado:** correlação de 0,88 nas % anuais e entre UFs, mas nível 13–20 p.p. abaixo do Painel. "Principal + todas as adjuvantes" reproduz a % (59,3% contra 59,9%) e a distribuição de estádios do Painel, o que é compatível com o Painel incluir adjuvantes cuja cirurgia não foi capturada.
- **Resultados nacionais:** `resultados/RELATORIO_ETAPA3.md`.
- **Status:** registrado.

## 2026-11-28 · D27 · Fase de machine learning: decisões aprovadas (numeração a partir da D27, porque a D26 já registra a validação com o Painel)
- **População:** coorte do desfecho principal (prévia + paliativa estádio IV; n = 259.421). **Desfecho:** início > 60 dias (prevalência ~44%). **Sem SMOTE nem outro balanceamento.**
- **Objetivos:** (A) explicar os fatores associados ao atraso (principal); (B) prever o risco só com o que se sabe no dia do diagnóstico (exploratório).
- **Variáveis do modelo A:** idade; raça/cor; estádio; finalidade; tipo; UF e região de residência; tratamento fora do município; distância (km) entre centroides do município de residência e do estabelecimento (geobr); características do estabelecimento (CNES: habilitação oncológica, natureza jurídica, volume de pacientes no ano anterior ao diagnóstico; CNES ST e HB do FTP do DATASUS, com códigos conferidos na tabela oficial); ano e mês do diagnóstico.
- **Modelo B:** as mesmas, exceto estabelecimento, distância e fora do município.
- **Proibido:** qualquer variável derivada de datas ou registros posteriores ao diagnóstico. Auditoria de leakage obrigatória (origem, momento em que é conhecida, % de faltantes).
- **Faltantes:** principal = categoria "não informado"; sensibilidade = MICE ajustado só nas partições de treino; comparação lado a lado (desempenho e SHAP).
- **Modelos:** logística com splines (idade, ano); logística multinível com intercepto por CNES (ICC e MOR); Random Forest; XGBoost (principal para SHAP); SVM RBF em amostra estratificada de ~30 mil com calibração de Platt; MLP (extra, normalização só no treino).
- **Validação:** treino 2009–2018; testes 2019, 2020–2021 e 2022–2025 (separados); hiperparâmetros por CV de 5 folds agrupada por CNES, só no treino; validação geográfica deixando uma região de fora (5 rodadas); métricas AUC-ROC, AUC-PR, Brier, calibração (intercepto, slope, curva) com IC 95% por bootstrap; comparação com a logística; justiça por região, raça/cor e faixa etária.
- **Investigação de 2022:** desempenho por ano; mudança de perfil (2019 vs. 2022 vs. 2023–2025) e validação adversarial; teste só com 2023–2025; recalibração do intercepto; conclusão sobre manter 2022 no teste principal.
- **Interpretação (A):** SHAP global, dependência (distância, idade, ano), interações, estabilidade entre folds, comparação com os ORs.
- **Clustering de hospitais (extra):** nível do estabelecimento; só variáveis estruturais e de case mix (sem a taxa de atraso); k-prototypes ou PAM com Gower; k por silhueta; estabilidade por bootstrap; depois, comparação da taxa de atraso.
- **Relato:** TRIPOD+AI; seeds fixas; R (tidymodels ou equivalente). Resultados são associações.
- **Pontos de parada:** (1) após as variáveis e a auditoria de leakage; (2) após os modelos e a investigação de 2022.
- **Status:** aprovadas pelo pesquisador em 2026-11-28.

## 2026-11-28 · D28 · Fontes e construção das variáveis do ML
- **CNES:** ST e HB de dezembro de 2008 a 2024 (FTP DATASUS `/CNES/200508_/Dados`); cada paciente recebe a situação do estabelecimento (`AP_CODUNI` da 1ª APAC) em dezembro do ano anterior ao diagnóstico. Habilitações conferidas em `TAB_CNES/DBF/HABILITA.DBF`; natureza jurídica por `NAT_JUR` agrupado como `ESFERAJURC.CNV` (ou `NATUREZA.CNV` quando ausente, 14,1% das pacientes).
- **Distância:** centroides da malha municipal do IBGE de 2022 (`geobr` 1.9.1, `simplified = FALSE`); distância geodésica (s2) em km; DF (53xxxx) unificado em 530010; 1 paciente sem distância.
- **Raça/cor:** `RACA_COR.CNV`; 99, 00 e códigos indevidos = "não informado".
- **Status:** tomada (implementação das variáveis aprovadas na D27).

## 2026-11-28 · D29 · Propostas pendentes de confirmação (ponto de parada 1)
- (1) Volume = pacientes distintas com qualquer APAC C50 no estabelecimento no ano anterior; (2) hierarquia de habilitação CACON > UNACON > complexo > isolado > outra > nenhuma, com fusão das raras em "outros/sem habilitação" na modelagem; (3) sensibilidade do modelo B sem finalidade e tipo; (4) logísticas só com UF (região redundante); (5) indígena como categoria própria; (6) distância e "fora do município" juntos.
- **Status:** **aguardando confirmação** (ver `ml/RELATORIO_PARADA1.md`).

## 2026-11-28 · D30 · Respostas ao ponto de parada 1 (aprovadas; encerram a D29)
1. **Volume:** pacientes distintas com qualquer APAC C50 no estabelecimento no ano civil anterior ao diagnóstico.
2. **Habilitação:** hierarquia CACON > UNACON > complexo > isolado > outra > nenhuma; na modelagem, isolado + outra + sem habilitação + não localizado = "outros/sem habilitação".
3. **Modelo B:** mantém finalidade, tipo e estádio; sensibilidade do B sem finalidade e tipo.
4. **UF e região:** logísticas só com UF; árvores, XGBoost e MLP com as duas; justiça e validação geográfica por região.
5. **Indígena (n = 65):** categoria própria; na justiça, n insuficiente para conclusões; limitação: provável sub-registro de raça/cor indígena.
6. **Distância zero no mesmo município:** manter distância + "fora do município"; limitação do centroide registrada.
- **Status:** aprovadas pelo pesquisador em 2026-11-28.

## 2026-11-28 · D31 · Ano do diagnóstico nos modelos (aprovada)
- O ano fica nos modelos. Sensibilidade: testes temporais (2019; 2020–2021; 2022–2025) também sem o ano, com comparação de desempenho. O relatório explica a extrapolação: árvores (RF, XGBoost) repetem o último trecho visto no treino; splines naturais extrapolam linearmente além dos nós; a MLP extrapola pela função ajustada.
- **Status:** aprovada em 2026-11-28.

## 2026-11-28 · D32 · Escala da distância (aprovada)
- `log(1 + km)` na logística, no multinível, no SVM e na MLP; km brutos no Random Forest e no XGBoost.
- **Status:** aprovada em 2026-11-28.

## 2026-11-28 · D33 · Investigação das distâncias > 300 km antes dos modelos (aprovada)
- (a) n e % por UF de residência; (b) 20 pares mais frequentes residência → estabelecimento, com verificação de fluxos para capitais e centros de referência; (c) % com município de residência variável entre APACs; (d) perfil e % > 60 dias contra < 300 km; (e) sensibilidades: distância limitada ao p99 e exclusão > 300 km. Ninguém é excluído do principal; se houver indício de erro sistemático, parar e mostrar.
- **Status:** aprovada em 2026-11-28.

## 2026-11-28 · D34 · Convergência do multinível e correções de execução (engenharia, sem mudança de método)
- **Problema:** o 1º ajuste do multinível A (`glmer`, Laplace `nAGQ = 1`, `bobyqa` com limite padrão de avaliações) levou 83,6 min e **não convergiu** ("maximum number of function evaluations exceeded"). As estimativas foram descartadas (arquivo guardado como `glmer_A_nao_convergido.rds`).
- **Correção:** ajuste em dois passos: `nAGQ = 0` só para obter valores iniciais (theta e efeitos fixos); ajuste final por **Laplace (`nAGQ = 1`)** a partir desses valores, com `maxfun = 200.000`. O código e a mensagem de convergência ficam gravados no objeto e no log. O método de estimação final é o mesmo aprovado.
- **Outras correções:** (1) a função de AUC estourava o limite de inteiros com n grande (> ~65 mil por classe); o ajuste do Random Forest foi refeito; (2) objetos lidos do cache não achavam o `predict` do xgboost sem o namespace carregado; os pacotes dos modelos passam a ser carregados no início; (3) `Matrix` 1.6-5 instalado no renv (o `lme4` exigia ABI mais nova que a do R 4.3.0); (4) um segundo processo treina em paralelo os modelos que não dependem do multinível, com os mesmos nomes de cache.
- **Status:** tomada (engenharia).

## 2026-11-29 · D35 · Aviso de gradiente nos multiníveis: estimativas estáveis, uso mantido (sem mudança de método)
- **Achado:** os ajustes em dois passos (D34) do multinível A (307,8 min) e A sem ano (338,5 min) terminaram com código 0 do `bobyqa` e ajuste não singular (DP do efeito do CNES 0,703 e 0,709), mas o lme4 emitiu aviso de gradiente absoluto (max|grad| 0,017 e 0,020; tol 0,002). O gradiente relativo (passo de Newton) foi 0,022 e 0,025 (critério usual < 0,001). Arquivos: `ml/06c_convergencia_glmer.R`, `ml/saidas/convergencia_glmer.csv`.
- **Verificação de estabilidade** (`ml/06d_glmer_estabilidade.R`): reajuste do multinível A com `nAGQ = 0`. Diferença nos coeficientes (log-OR): mediana 0,0004, máxima 0,012 (UF RN); DP do CNES 0,70296 vs 0,70294; previsões nos testes com correlação 0,999999 e diferença máxima 0,003; AUC idênticas até a 5ª casa (0,6845 / 0,6627 / 0,6345).
- **Decisão:** manter o multinível (Laplace) nas análises. O aviso é registrado como limitação; os ORs não mudam de interpretação em nenhuma casa decimal relevante. A sensibilidade sem ano não foi reverificada (mesma magnitude de aviso), o que fica registrado.
- **Impacto:** nenhum nos resultados; transparência sobre a convergência numérica.
- **Correção de engenharia:** `08_avaliacao.R` falhava porque `split()` de `data.table` mantinha o nível vazio "treino" do fator partição (glm com vetor vazio); corrigido com `drop = TRUE`.

## 2026-11-29 · D36 · Respostas ao ponto de parada 2 (decisões A e B)
- **A. Clusters:** variante **sem região** (PAM/Gower, k = 6; silhueta 0,717) aprovada como principal. A região do estabelecimento é descrita **depois** do agrupamento (`ml/11_clusters_regiao.R`; `ml/saidas/clusters_principal_regiao.csv`; `ml/figuras/clusters_principal_regiao.png`). A variante com região (insumos de D27) fica como sensibilidade, com o problema registrado: silhueta crescente até o limite k = 12, sem máximo interno, porque a região domina a distância de Gower. Alertas: cluster 4 (CACON público, alto volume) é **instável** (Jaccard 0,55; 8 estabelecimentos); cluster 6 (sem habilitação) tem **n pequeno** (11 estabelecimentos; 712 pacientes).
- **B. 2022:** mantido no teste principal (2022–2025); 2023–2025 é sensibilidade.
- **Motivo:** decisão do pesquisador após o relatório do ponto de parada 2.
- **Impacto:** a variante sem região passa a ser a dos resultados principais; o teste principal não muda.

## 2026-11-29 · D37 · Parte 2 (complementos): "fora do município", ORs condicionais vs. marginais, estabilidade do A sem ano, modelo B
- **Fora do município (`ml/12_fora_municipio.R`)**:
  - **Achado-chave:** "fora" e distância são colineares por construção. Dentro do município a distância é 0 em 100% dos casos, fora é > 0 em 100% (correlação com log1p(km) de 0,94). Nos modelos com as duas, o OR de "fora" compara "fora a ~0 km" com "dentro", um contraste sem dados. Por isso divergiam: logística 1,03, multinível 0,92, e SHAP/XGBoost positivo, porque as árvores dividem o crédito entre as duas variáveis de outro jeito.
  - **Associação total** (sem a distância contínua; treino): logística OR 1,19 (1,16–1,22); efeito fixo de CNES 1,22 (1,19–1,26); multinível 1,22 (1,19–1,26). Efeito marginal médio de +3,9 a +4,3 pp (XGBoost +3,3 pp).
  - **Gradiente por faixa de distância** (ref. mesmo município): 1–50 km 1,16; 50–150 km 1,15; 150–300 km 1,33; > 300 km 1,35 (multinível 1,15 / 1,27 / 1,44 / 1,32).
  - **Hospital de destino:** condicionar ao hospital **não** atenua a associação (1,19 → 1,22). Os destinos de quem sai do município são um pouco mais CACON e filantrópicos e têm mais volume, mas a diferença também aparece **dentro do mesmo hospital** (+3,5 pp bruto em 237 hospitais). A hipótese de confusão pelo tipo ou porte do hospital não se sustenta.
  - **Período:** a associação é maior em 2022–2025 (logística 1,34 vs 1,19; interação 1,11, p < 10⁻⁸; multinível 1,35 vs 1,22, interação 1,06, p = 0,002).
  - **Decisão de interpretação:** reportar "fora do município" pela associação total (modelo sem distância) e pelo gradiente de distância. Nos modelos com as duas variáveis, o coeficiente de "fora" não é interpretável.
- **ORs condicionais vs. marginais:** o OR population-averaged do multinível (integração de Gauss-Hermite sobre o intercepto do CNES, DP 0,70) fica perto do condicional: UNACON 1,98 → 1,80; sem habilitação 2,57 → 2,25. Ou seja, a diferença em relação à logística (1,12 / 1,51) **não** vem da não colapsabilidade. Ela vem do peso dado a cada hospital. A logística mede uma média ponderada por paciente, dominada pelos grandes centros, com o hospital como fonte de confusão não ajustada. O multinível separa a variação entre hospitais e compara um UNACON típico com um CACON típico. Raça parda: 1,18 (logística) → 1,04 (multinível), o que indica que boa parte da associação bruta vem de as pacientes pardas estarem concentradas em hospitais com mais atraso.
- **Estabilidade do multinível A sem ano:** Laplace vs `nAGQ = 0`, diferença máxima nos coeficientes de 0,012; AUC idênticas até a 4ª–5ª casa. A limitação 10 está resolvida.
- **Modelo B:** tabela com as métricas do A, curva de calibração e comparação A vs B. Sem as variáveis do hospital, o AUC cai 0,012–0,029 em 2022–25, e o Brier piora 0,002–0,003.
- **Impacto:** muda a interpretação da exposição do PICOT nos relatórios. Nenhum modelo foi refeito.

## 2026-11-29 · D38 · Análise exploratória PÓS-HOC (Parte 3): execução e resultados
- **Pré-registro:** `ml/PREREGISTRO_POSHOC.md`, com commit (9d51b3c) antes de calcular as variáveis e ajustar os modelos. Rodou **uma vez** (`ml/15_variaveis_poshoc.R`, `ml/16_modelos_poshoc.R`). A segunda execução de 16 só corrigiu um nome de coluna no `print`: modelos, previsões e bootstrap vieram do cache, sem nenhum reajuste.
- **Decisões menores:**
  - CBO de oncologia clínica = 225121, mais os equivalentes 2231F6 e 223145 (TAB_CNES/DBF/CBO.dbf; os .cnv usam a CBO de 1994).
  - IDHM edição 2010 (ipeadata ADH_IDHM). A edição municipal com o Censo 2022 ainda não saiu.
  - Região de saúde pelo mapeamento oficial TAB_CNES/{UF}_regsaud.cnv (5.571 municípios, 439 regiões).
  - População: POPTCU do ano anterior ao diagnóstico.
  - Multinível com `nAGQ = 0` (justificado em D35).
  - `carga` em log1p (desvio registrado no pré-registro).
  - O XGBoost de cada etapa escolhe o número de árvores pela CV agrupada. Por isso o "A0" pós-hoc (AUC 0,622 em 2022–25) difere levemente do XGBoost original (0,624).
- **Engenharia:** CNES-PF (dezembro, 2008–2024) baixado com 4 processos em paralelo e filtro de CBO na leitura (459 arquivos, ~1 MB em parquet).
- **Resultados (teste 2022–2025):** Paciente (HER2) + Serviço + Território somam ΔAUC de +0,000 a +0,006, e o Território isolado no B soma +0,007 a +0,015. A taxa histórica de atraso do hospital (A+) eleva o AUC para 0,695–0,705 (Δ +0,06 a +0,10) e explica 77% da variância entre hospitais (contra 20% do A original). A taxa da região de saúde (B+) eleva o AUC do B para 0,66 (Δ +0,06).
- **Interpretação:** o atraso é uma característica persistente de cada hospital, e as variáveis estruturais disponíveis (habilitação, oncologistas, carga, volume) quase não a explicam. A taxa histórica funciona como preditor (a memória do próprio hospital), não como explicação.
- **Impacto:** resultados exploratórios, gerados por hipótese pós-hoc. Não substituem os modelos principais.

## 2026-11-29 · D39 · Correção do contrafactual SARIMA (Tarefa 1)
- **Problema:** o contrafactual original (`R/03_analises.R`, `fig_contrafactual`) escolhia por AIC numa grade com d = 0 e d = 1. As verossimilhanças desses modelos não são comparáveis, porque a diferenciação muda os dados modelados. O modelo escolhido foi ARIMA(2,0,2)(1,0,1)[12] com média.
- **Correção** (`R/04_sarima_corrigido.R`; saídas em `resultados/sarima_corrigido/`):
  - **Regra fixada antes:** D pelo teste OCSB (conferido pelo Canova-Hansen) e d pelo KPSS (conferido pelo ADF e pelo PP), na série pré-pandemia (jan/2009 a fev/2020, 134 meses). Depois, `auto.arima` só com esse d e D (`stepwise = FALSE`, `approximation = FALSE`, ML).
  - **Testes:** D = 0 (OCSB e Canova-Hansen concordam). d: o KPSS indica 1, e o ADF e o PP indicam 0. Discordância típica de série estacionária em torno de uma tendência. Pela regra, d = 1.
  - **Modelo principal corrigido:** ARIMA(0,1,4)(1,0,0)[12]. Sensibilidades: o mesmo na escala logit (mesma ordem); ETS(A,N,A) em proporção e em logit; d = 0 com tendência linear determinística (regressão com erros ARIMA(2,0,0)(1,0,0)[12]), para representar a leitura do ADF e do PP.
  - **Resíduos:** sem autocorrelação até o lag 12 (Ljung-Box p = 0,14), mas com autocorrelação residual no lag 24 em todos os modelos (p < 0,01). Registrado como limitação.
  - **Validação com origem móvel** (pré-pandemia, janela inicial de 72 meses, h = 1–12): RMSE médio de 3,1 pp no SARIMA, 2,7 pp no ETS e 3,2 pp no sazonal ingênuo. O ETS previu um pouco melhor.
- **Resultado (observado − previsto, pp):**

| Modelo | mar–dez/2020 | 2021 | 2022 em diante | Meses fora do IC 95% |
|---|---|---|---|---|
| Original ARIMA(2,0,2)(1,0,1) | −5,2 | +2,0 | +6,5 | 32/67 |
| **SARIMA corrigido (0,1,4)(1,0,0)** | **−6,2** | **−0,2** | **+2,9** | **8/67** |
| SARIMA corrigido, logit | −6,2 | −0,2 | +2,9 | 8/67 |
| ETS (proporção / logit) | −5,8 | +0,2 | +3,4 | 10/67 e 9/67 |
| d = 0 + tendência linear | −4,9 | +1,9 | +5,1 | 27/67 |

- **Conclusões atualizadas:**
  - A **queda em mar–dez/2020** (de −5 a −6 pp) se mantém em todas as especificações.
  - **2021** fica perto de zero.
  - O **excesso a partir de 2022** fica **menor e depende do modelo**: +2,9 a +3,4 pp com d = 1 ou ETS, e +5,1 pp com d = 0 + tendência. Com d = 1, o intervalo de previsão se alarga e poucos meses ficam fora dele (8 de 67). A afirmação anterior, de "+6,5 pp a partir de 2022, com 32 meses fora do IC", superestimava o excesso e a certeza sobre ele.
  - A formulação correta passa a ser: depois de 2022, o atraso ficou acima do esperado pela trajetória pré-pandemia, em cerca de 3 a 5 pp, com incerteza ampla.
- **Impacto:** substitui a figura e a tabela do contrafactual da Etapa 3 (figura nova: `resultados/sarima_corrigido/fig2_contrafactual_corrigido.png`). A figura original fica guardada para comparação.

## 2026-11-29 · D40 · Rascunho da dissertação em Quarto e roteiro da apresentação (Tarefas 2 e 3)
- **Projeto Quarto** em `tese/` (tipo *book*; Quarto 1.2.335 que acompanha o RStudio). Saídas: HTML (`tese/_book/index.html`), DOCX (`tese/_book/*.docx`) e PDF (`tese/_book_pdf/*.pdf`, xelatex do MiKTeX).
- **Números e figuras:** lidos direto das saídas (`tese/_setup.R`; figuras copiadas no pré-render por `tese/_ferramentas/copiar_figuras.R`). Nenhum número digitado à mão.
- **Referências:** `tese/referencias.bib` gerado por `tese/_ferramentas/gerar_bib.R`. Os metadados dos artigos vêm da Crossref pelo DOI; os documentos oficiais têm URL testada. Ficaram de fora referências que não puderam ser verificadas. Por exemplo, o DOI que eu supunha ser de Canova e Hansen (1995) era de outro artigo e foi descartado. As lacunas estão marcadas como [REF: tema] para o autor completar. Estilo de citação: o padrão do Quarto (Chicago autor-data). Trocar por ABNT exige um CSL próprio, o que é decisão de formatação do autor.
- **Checklists:** STROBE/RECORD (Apêndice A) e TRIPOD+AI (Apêndice B), com os itens resumidos e o local onde cada um é atendido.
- **Roteiro:** `apresentacao/ROTEIRO.md`, com 18 slides em estrutura IMRaD oculta, mais 1 slide extra (Prever), e a lista de figuras que precisam de versão para projeção.

## 2026-11-29 · D41 · Apresentação em Quarto (reveal.js) e figuras de projeção
- **Roteiro:** `apresentacao/ROTEIRO.md` reorganizado em 20 slides, sem apêndice: o Prever entrou no corpo (slide 12); a explicação da correção do SARIMA ficou só nas notas do apresentador (slide 9); o slide dos clusters passou a ter o título "32% nos privados a 49% nos públicos", com o grupo sem habilitação marcado como "n pequeno" e o CACON público como "instável".
- **Figuras de projeção:** `apresentacao/figuras.R` gera 13 figuras novas em `apresentacao/figuras/`, sem sobrescrever as originais. Inclui o esquema prévia × adjuvante e a linha do tempo das partições, feitos em ggplot (funcionam sem internet). Padrão: fundo branco, azul #1F4E9A e laranja #E07B00, linhas ≥ 1,2, rótulos diretos, 16:9 a 200 dpi.
- **Ajuste de tamanho:** as figuras foram desenhadas numa tela de 10 × 5,625 pol. com `base_size` 20, e não de 13,33 × 7,5 pol. Na coluna de figura do slide (cerca de 1.050 px de 1.600), isso equivale a uma fonte de cerca de 21–24 pt na projeção; na tela maior, o texto ficaria pequeno demais.
- **Slides:** `apresentacao/apresentacao.qmd` com CSS próprio (`estilo.css`: Arial, corpo de 28–30 pt, títulos de 40 pt); HTML único com recursos embutidos, sem dependências externas. Há uma cópia em PDF feita com o Chrome em modo headless (`?print-pdf`).
- **Números:** os mesmos dos relatórios e do DECISOES.md; nenhum resultado novo.

## 2026-11-29 · D42 · Mortalidade por câncer de mama: pré-especificação (escrita antes de rodar)
- **Pedido:** taxa padronizada de mortalidade por C50 em mulheres (Brasil e 5 regiões, 2009–2024), tendência por joinpoint e análise ecológica UF × ano contra a % > 60 dias. Plano fixado aqui, antes de qualquer resultado; roda uma única vez.
- **Óbitos (SIM):** causa básica C50, sexo feminino, ano do óbito, UF de residência. 2009–2024 vêm do diretório de dados finais (DORES); 2025 é preliminar e entra só como ponto sinalizado, fora do joinpoint. Idade ignorada: redistribuída proporcionalmente dentro de UF × ano. Residência ignorada: conta para o Brasil e fica fora das UFs.
- **População (mudança de fonte forçada):** o POPTCU só tem a população total por município, sem sexo e idade, e não permite padronização direta. O FTP do DATASUS (onde está o POPSVS por sexo e idade) estava inacessível. Uso a Projeção da População do IBGE, revisão 2018 (SIDRA, tabela 7358): mulheres, por UF, em grupos de 5 anos. Limitação: a revisão 2018 é anterior ao Censo 2022, que contou menos gente que o projetado. Nos anos 2020, o denominador pode estar um pouco alto, e a taxa, um pouco baixa.
- **Padronização:** método direto, população-padrão mundial da OMS 2000–2025 (Ahmad et al., 2001), grupos 0–4 … 80–84 e 85+ (soma dos pesos de 85 em diante). IC 95% pelo método gama (Fay e Feuer, 1997). Taxa por 100 mil mulheres.
- **Tendência:** joinpoint por busca em grade (Kim et al., 2000), regressão de log(taxa) por mínimos quadrados ponderados (peso = 1/variância do log da taxa), de 0 a 2 pontos de inflexão, com pelo menos 2 anos entre um ponto e a ponta e entre dois pontos (padrão do programa Joinpoint do NCI). O número de pontos é escolhido pelo BIC. APC = 100 × (e^β − 1), com IC t; AAPC 2009–2024 com IC pelo método delta. Os ICs são condicionais à posição dos pontos.
- **Análise ecológica:** painel UF × ano. Exposição: % > 60 dias na população principal, por UF de residência e ano do diagnóstico (2009–2023). Desfecho: taxa padronizada da UF no ano t + k, com k = 1 a 5 (desfecho até 2024). Modelo: `lm(taxa ~ exposição + UF + ano)`, com efeitos fixos de UF e de ano e coeficiente expresso por +10 pp. Erro-padrão robusto agrupado por UF (`sandwich::vcovCL`, HC1) e t com 26 graus de liberdade. Um modelo por defasagem, sem correção de multiplicidade, lido em conjunto. Única sensibilidade pré-especificada: ponderar pela população feminina da UF. **É associação ecológica:** não permite inferência sobre mulheres individualmente (falácia ecológica), e a defasagem não estabelece ordem causal.
- **Não feito, de propósito:** sobrevida individual pelo motivo de saída da APAC (`AP_MOTSAI` / `AP_OBITO`). Motivos:
  - (1) viés de tempo imortal, porque só entra na coorte quem iniciou o tratamento, e o tempo até o início é justamente a exposição;
  - (2) a APAC só registra o óbito enquanto há APAC ativa, e perde os óbitos depois do fim do tratamento ou da mudança de serviço. A captura de óbitos seria incompleta e diferencial (mais tratamento → mais tempo observado);
  - (3) não há ligação pública SIM–APAC pelo CNS.
- **Código:** `R/05_mortalidade.R`; saídas em `resultados/mortalidade/`.
- **Correções de execução (sem mudar o plano):**
  - na retroprojeção do IBGE, 2008–2009 só têm o grupo "80 anos ou mais". Ele foi dividido entre 80–84 e 85+ pela proporção da própria UF em 2010;
  - a primeira chamada à API não trazia os grupos 80–84 e 85–89, e o seletor foi corrigido.
- **Resultados (rodada única, 29/11/2026):**
  - **Taxa padronizada no Brasil:** 12,4 por 100 mil em 2009, 13,8 em 2018, 13,1 em 2021 e 13,9 em 2024 (20.849 óbitos). O valor de 2025, preliminar, é 14,0.
  - **Joinpoint no Brasil:** APC +1,1% (2009–2018), −1,5% (2018–2021) e +2,1% (2021–2024). AAPC 2009–2024 de +0,8%/ano (IC 95% 0,7 a 0,9).
  - **Regiões (AAPC):** Norte +2,9%, Nordeste +1,9%, Centro-Oeste +1,0%, Sul +0,6% e Sudeste +0,3%. A queda de 2018–2021 aparece em todas as regiões, menos no Norte; ela coincide com a pandemia (mortes por outras causas) e pode ter parte de artefato do denominador projetado.
  - **Ecológico:** nenhuma defasagem mostra associação. O Δ por +10 pp vai de −0,04 a +0,17 por 100 mil, todos com IC incluindo 0 (p ≥ 0,20). Com ponderação pela população, vai de −0,01 a +0,09.
  - **Leitura:** no nível de UF × ano, não há associação detectável entre a % > 60 dias e a mortalidade 1 a 5 anos depois. Isso não contradiz a evidência individual (Hanna et al., 2020). O desenho ecológico tem pouco poder: 27 agrupamentos, a exposição varia pouco dentro da UF depois dos efeitos fixos, e a mortalidade reflete diagnósticos de muitos anos e o tratamento fora do SUS.

## 2026-11-29 · D43 · Nova apresentação (apresentacao/nova/), conferência de números e figuras em R
- **Origem:** `apresentacao_nova.zip`, descompactado em `apresentacao/nova/`. `tema.scss`, `fontes.css` e a ordem dos slides não foram alterados. O `.qmd` recebido está guardado em `apresentacao/nova/apresentacao_original_zip.qmd`.
- **Figuras, todas em R (ggplot2):** `apresentacao/nova/gerar.R` gera tudo e renderiza o deck (`quarto::quarto_render`). Em seguida, gera o PDF de 1600 × 900 pelo Chrome em modo headless, com uma página por slide. Etapas:
  - as 13 figuras do deck que eram cópias das de `apresentacao/figuras.R` são regeneradas e copiadas com os nomes do deck;
  - `forest_fatores.png` e `auc_por_ano.png` foram refeitas em R (`fig_forest_auc.R`) a partir de `ml/saidas/or_logistica_multinivel_A.csv`, `fora_cadeia.csv` e `desempenho_por_ano.csv`, e não dos valores digitados nos `.py`;
  - as duas figuras de mortalidade vêm de `fig_mortalidade.R` (D42).
- **Divergências encontradas** entre o `.qmd` recebido e as tabelas, os relatórios e este arquivo, todas corrigidas no deck:
  1. **Sem habilitação oncológica:** OR 2,58 → **2,57**. O valor da tabela é 2,5748; o 2,58 vinha de arredondamento duplo.
  2. **Paliativa estádio IV:** OR 1,31 → **1,30**. O valor da tabela é 1,3046; o 1,31 também vinha de arredondamento duplo. Corrigidos depois também em `ml/RELATORIO_FINAL_ML.md`, `ml/RELATORIO_PARADA2.md` e na D37 (29/11/2026). A tese já trazia 2,57 e 1,30, porque lê os valores direto das tabelas.
  3. **Pico de memória:** 3,4 GB → **3,2 GB** (D19).
  4. **Decisões registradas:** 39 → **42** (D01–D42 no momento da conferência).
  5. **Exclusão "58.304 datas inválidas":** o rótulo correto, conforme `RELATORIO_ETAPA3.md`, é "datas ausentes ou implausíveis, ou diagnóstico fora da janela".
  6. **Tabela "associações mudaram":** o OR de "fora do município" (1,19 → 1,34) vem do modelo sem a distância contínua (`fora_periodo.csv`), não da logística da tabela (1,03 → 1,21). A legenda foi completada.
  7. **Justiça (+0,33 / +0,37 / +0,23):** são os interceptos de calibração do **XGBoost**. O texto dizia "os modelos" e foi corrigido.
  8. **Referência de SHAP:** Lundberg e Lee (NeurIPS 2017), sem DOI, foi trocada por Lundberg et al. (2020), *Nat Mach Intell*, doi:10.1038/s42256-019-0138-9, que descreve o TreeSHAP efetivamente usado. Foram acrescentados Ahmad et al. (2001), Kim et al. (2000), Fay e Feuer (1997) e a tabela 7358 do IBGE (D42).
- **Sem divergência:** os demais números conferem com as tabelas e os relatórios. Inclui coorte, fluxograma, UFs, sensibilidades, Painel, MOR/ICC, distâncias, raça/cor, clusters, AUCs, recalibração, MICE, pós-hoc, SARIMA e a coerência de estádio (73%, 78%, 48%, 2,5%). Ressalva: a validação adversarial "0,59–0,64" repete o resumo do relatório; a comparação 2019 × 2023–25 com raça chega a 0,73.
- **DOIs:** os 8 DOIs da lista foram conferidos na Crossref (título, revista, volume e páginas batem). As URLs oficiais (Lei 12.732 e documento da OMS) também foram conferidas.
- **Compatibilidade com o Quarto 1.2** (o que acompanha o RStudio; o deck foi feito no 1.11): o 1.2 remove as aspas de "Source Sans 3" ao compilar o tema, e o navegador cai na fonte serifada. `compat_quarto12.css` só restaura a mesma família declarada no `tema.scss`. O 1.2 também imprime o slide de título oculto como uma página em branco no fim; `gerar.R` remove essa página.
- **Capa e encerramento:** nome, disciplina, data e e-mail preenchidos. A pedido do autor, o rótulo da capa passou de "Dissertação de mestrado" para "Trabalho final", e a linha do orientador foi retirada. O QR code do site fica como marcador por enquanto.

## 2026-11-29 · D44 · Tese atualizada com a mortalidade; rodapé retirado dos slides
- **Tese:**
  - novas seções "Mortalidade por câncer de mama (análise ecológica)" nos Métodos e "Mortalidade por câncer de mama" nos Resultados, com as Tabelas 3.5 e 3.6 e as Figuras 3.5 e 3.6;
  - na Discussão, nova subseção sobre o que o desenho ecológico permite dizer e um item novo em Limitações;
  - menção no Resumo e no Abstract.
  - Todos os números são lidos de `resultados/mortalidade/` (`tese/_setup.R`), e as figuras são as mesmas da apresentação (copiadas no pré-render).
  - Referências novas verificadas: kim2000 e fay1997 (Crossref) e ahmad2001 e ibge7358 (URLs oficiais com HTTP 200; autores da OMS conferidos no PDF). Também foram incluídas em `tese/_ferramentas/gerar_bib.R`.
- **Correção na tese:** as duas figuras de Kaplan-Meier, que têm dois painéis cada uma, saíam lado a lado e cortadas no PDF. Agora ficam empilhadas (`layout-ncol: 1`).
- **Slides:** o rodapé "Descumprimento da Lei dos 60 Dias · câncer de mama · SUS, 2009–2025" foi retirado, a pedido do autor. A numeração dos slides foi mantida.

## 2026-11-29 · D45 · Kaplan-Meier do slide 23 no formato clássico; agrupamento alternativo retirado
- **Slide 23:** a curva de tempo até o tratamento foi refeita no formato clássico de Kaplan-Meier (`survival::survfit`), com o tempo em meses completos desde o diagnóstico (`ceiling(dias / 30,4375)`), de 0 a 12 meses.
  - Em dias, com 259 mil pacientes, os degraus tinham 1 dia e a curva parecia contínua. Em meses, eles ficam visíveis, como numa curva de sobrevida usual.
  - A figura tem eixos simples, rótulo direto dos grupos, linha de 60 dias. A tabela "Número em risco" foi retirada do slide a pedido do autor (2026-11-29).
  - Evento = início do tratamento; todas as pacientes têm o evento (sem censura).
  - Código: `apresentacao/nova/fig_km.R`, chamado pelo `gerar.R`.
- **Agrupamento alternativo retirado a pedido do autor:** a análise de sensibilidade do agrupamento com outro algoritmo, feita em 29/11/2026, foi removida de todos os lugares, e o slide 29 voltou à figura e ao texto só com o PAM. Foram removidos:
  - script, saídas e figura;
  - o texto da tese (métodos, resultados e limitações) e do `ml/RELATORIO_FINAL_ML.md`;
  - as entradas deste arquivo.
  - Os arquivos continuam acessíveis no histórico do git (commits f2580b5 a f7407bd).
- **Mantido:** a descrição completa das entradas do PAM (volume, habilitação, natureza, % de estádio IV e % de hormonioterapia) na tese e no slide 29, porque corrige a descrição anterior, que estava incompleta.

## D46 — Aula de preparação e limpeza de termos internos nos slides (2026-11-29)

- **Pedido do autor:** uma aula em .docx, slide por slide, para preparar a apresentação, e a retirada dos slides de referências internas que o público não precisa ler.
- **Slides (só texto; números e ordem iguais):** saíram o quadro "42 decisões… (DECISOES.md)" do slide 19; os nomes de campos AQ_TRANTE, AQ_DTIDEN e AQ_DTINTR e os rótulos M1/M2 (slides 11 e 18); "Arquivos AQ" e as siglas ST/HB/PF (slide 8); "DuckDB, 16 lotes" (slide 9). As notas do apresentador ficaram iguais.
- **Aula:** `apresentacao/nova/aula_apresentacao.docx`, gerada pelo pandoc a partir de `aula_apresentacao.md`; usa só números dos relatórios, das tabelas de `ml/saidas/` e de `resultados/mortalidade/`. As hipóteses sobre a mortalidade maior no Sul e no Sudeste estão marcadas como não testadas.
- **Mantido:** o quadro "Cuidado" (OR × risco relativo) do slide 14, recomendado na aula.

## 2026-11-29 · D47 · Site público e interativo: pré-especificação dos dados agregados (escrita antes de calcular)

- **Pedido do autor:** site público (Quarto website + GitHub Pages) para os alunos explorarem os dados, com repositório público do código. Os slides e a tese ficam fora do site e do repositório.
- **Tecnologia:** site estático com Quarto OJS (Observable Plot, Inputs e d3 no navegador), sem servidor e sem htmlwidgets. Os dados do site são CSVs agregados gerados por `site/R/gerar_dados.R`, que roda uma vez.
- **População:** a mesma do desfecho principal (prévia + paliativa estádio IV; 259.421 mulheres), por local de **residência**. Períodos do diagnóstico: 2009–13, 2014–18, 2019–21, 2022–25 e total. IC 95% de Wilson para proporções; mediana em dias.
- **Granularidade:**
  - **Brasil, região, UF e região de saúde** (mapa oficial da TAB_CNES): período × tipo × finalidade; e período × raça/cor e período × faixa etária;
  - **município de residência:** período × tipo × finalidade, com taxa bruta e taxa suavizada por **empirical Bayes** (beta-binomial, prior pelo método dos momentos entre os municípios da mesma UF, no mesmo período/tipo/finalidade; prior nacional se a UF tiver menos de 5 municípios com dados);
  - **série mensal:** Brasil, região e UF, por mês do diagnóstico; o contrafactual SARIMA corrigido (D39) existe só para o Brasil;
  - **Kaplan-Meier:** Brasil e regiões × tipo e × finalidade, em meses completos (como o slide 23), de 0 a 12 meses;
  - **estabelecimento (CNES) por ano**, local de tratamento: n e % > 60 dias;
  - **mortalidade:** as taxas já calculadas (D42) por Brasil, região, UF e ano.
- **Regras de proteção (obrigatórias):**
  - **R1:** só agregados; nenhum dado individual, CNS, data, parquet ou arquivo bruto.
  - **R2:** uma célula só é publicada com n ≥ 10 pacientes.
  - **R3:** a contagem de > 60 dias não é publicada como número; a proporção só aparece se as duas contagens implícitas (> 60 dias e ≤ 60 dias) forem ≥ 10. Caso contrário, a célula inteira é suprimida.
  - **R4 (supressão complementar):** para cada conjunto de células que soma um total publicado (regiões no Brasil, UFs na região, regiões de saúde na UF, municípios na região de saúde, períodos no total, anos no período, meses no ano, tipos, finalidades, categorias de raça/cor e de faixa etária, e hospitais no total do ano), se houver uma única célula suprimida, ou se a soma das suprimidas tiver n, > 60 dias ou ≤ 60 dias abaixo de 10, suprime-se também a irmã publicada de menor n. Repete-se até nenhuma mudança.
  - **Kaplan-Meier:** cada mês é publicado só se o número em risco e o número de eventos daquele mês forem ≥ 10; a curva é cortada no primeiro mês que falhar.
  - **Mortalidade:** contagem e taxa suprimidas quando houver menos de 10 óbitos.
  - **SHAP:** só médias por faixa da variável, com n ≥ 10 por faixa (sem valores individuais).
- **Ranking de hospitais (análise nova, pré-especificada):**
  - Intercepto aleatório do multinível A principal (`glmer_A`, treino 2009–2018), com IC 95% pela variância condicional.
  - Hospitais com menos de 30 pacientes no treino ficam fora.
  - Apresentado como OR em relação a um hospital médio e como "taxa estimada para uma paciente de perfil médio" = plogis(média do preditor linear fixo no treino + intercepto).
  - O intercepto mede quanto o hospital difere do esperado **depois** de considerar o perfil das pacientes e as variáveis do modelo A (habilitação, natureza, volume, UF, distância). Por isso é associação ajustada, não julgamento de qualidade.
  - A taxa bruta e o n ficam ao lado (com R2–R3).
  - Sem nomes: o CNES traz o código, e o site liga à ficha oficial do estabelecimento.
- **Licenças:** código MIT; dados agregados CC BY 4.0. Fonte DATASUS citada em todas as páginas.
- **Auditoria antes de publicar:** script que varre o repositório e confirma ausência de n < 10, de colunas de identificação individual (CNS, datas individuais) e de caminhos locais, tokens ou credenciais.

## 2026-11-29 · D48 · Site público: execução (dados, interatividade e auditoria)

- **Dados agregados (D47, rodado uma vez):** 191.674 células; 155.897 suprimidas por R2/R3 e mais 4.119 por supressão complementar (R4, convergiu em 6 iterações; conferência final sem violações). Publicados: Brasil 44,2% (IC 44,0–44,4), PR 25,2%, AM 72,8%, iguais aos relatórios. Municípios: 1.344 de 5.482 com valor no filtro total (os demais protegidos). Linhas suprimidas de municípios e hospitais por ano não são gravadas.
- **Ranking de hospitais:** 266 hospitais com 30 ou mais pacientes no treino; média do preditor fixo no treino = 36,1%.
- **Ajustes de proteção detectados pela auditoria:** um subgrupo da tabela de justiça com n = 8 (faixa etária "não informada") foi retirado; a coluna de nome do local passou a se chamar `rotulo`.
- **Interatividade em JavaScript puro (d3 7.9.0 + Observable Plot 0.6.16 por `<script>`), sem o OJS do Quarto:** o runtime OJS do Quarto 1.2.335 falhava ao analisar a biblioteca de gráficos importada (erro do analisador antigo). Não muda nenhum número.
- **Malhas:** geobr/IPEA (UFs 2020; municípios 2022), simplificadas e gravadas como GeoJSON pelo jsonlite (o gravador do GDAL alterava as geometrias).
- **Repositório público:** montado por `site/R/montar_repositorio.R` (código R, relatórios, DECISOES.md, renv.lock e site; sem slides, tese, `ml/saidas/` e dados individuais; caminhos locais trocados por marcadores). `R/05_mortalidade.R` passou a ler a pasta de dados da variável `DATASUS_MAMA_DADOS`.
- **Auditoria (`site/R/auditoria.R`):** 121 arquivos, 39 CSVs; aprovada (sem n < 10, sem identificação individual, sem microdados, sem caminhos locais/tokens/e-mails, sem slides/tese, nenhum arquivo > 50 MB).

## 2026-11-29 · D49 · Publicação do site e do repositório; QR code nos slides

- **Repositório público:** https://github.com/kadmielteixeira/atraso-cancer-mama-sus (branch `main`), montado por `site/R/montar_repositorio.R` e liberado pela auditoria (`site/R/auditoria.R`) antes de cada envio. Os commits usam o e-mail "noreply" do GitHub, para não expor o e-mail pessoal.
- **Site:** https://kadmielteixeira.github.io/atraso-cancer-mama-sus/ (GitHub Pages, branch `gh-pages`, com o HTML estático gerado pelo Quarto).
- **Correções visuais depois da publicação:** pontos vazados (ORs sem IC) no gráfico de fatores e rótulos dos eixos em escala log ("750m" virou "0,75").
- **QR code:** `apresentacao/nova/fig_qr.R` (pacote qrcode 0.3.0, correção de erro M), chamado pelo `gerar.R`. Substitui os quadros tracejados dos slides 1 e 45, em fundo branco e com a URL escrita. Na capa, o quadro subiu 34 px para a legenda caber. A leitura foi conferida por decodificação automática (OpenCV) da imagem; falta testar com a câmera de um celular.
- **Teste em celular:** Playwright com o Chrome instalado (390 × 844, tela de toque); as quatro páginas têm 390 px de largura de layout, sem rolagem lateral. As capturas estão em `capturas_celular/`.
- **Para tirar do ar:** desativar o Pages (Settings → Pages → Unpublish, ou `gh api -X DELETE repos/kadmielteixeira/atraso-cancer-mama-sus/pages`); arquivar (`gh repo archive`) ou apagar o repositório (`gh repo delete kadmielteixeira/atraso-cancer-mama-sus`).

## 2026-11-29 · D50 · Painel com o mapa no centro: pré-especificação dos dados novos (escrita antes de calcular)

- **Pedido do autor:** a página inicial passa a ser um painel com o mapa de pontos como protagonista, e os textos vão para janelas. As regras de proteção de D47 continuam valendo.
- **Tecnologia:** D3 (v7) com SVG e d3-zoom, embutido no Quarto. Pontos nos centroides oficiais dos municípios (geobr 2022) e contorno das UFs em GeoJSON simplificado (cerca de 0,2 MB; o pacote de TopoJSON não está instalado e a malha já é pequena).
  - MapLibre GL foi descartado: exige mapa-base de blocos (tiles) de terceiros e WebGL, e é mais pesado no 4G.
- **Base:** as tabelas já publicadas (municípios, UFs e Brasil, por período; tipo e finalidade = todos).
  - Os municípios **sem valor publicado** (n < 10, protegidos, ou sem pacientes) aparecem todos do mesmo jeito (ponto cinza vazado). Assim não se revela se o município tem de 1 a 9 pacientes ou nenhum.
- **Indicador novo 1, "tratadas fora do município" (%):** Brasil, regiões, UFs, regiões de saúde e municípios de residência × período. Regras:
  - a célula só é publicada se a célula de atraso correspondente estiver publicada;
  - as contagens de fora e de dentro do município precisam ser ≥ 10 (R3);
  - supressão complementar (R4) na hierarquia geográfica e nos períodos.
- **Indicador novo 2, distância mediana (km):** entre centroides, só das tratadas fora do município. Publicada só onde o "fora" estiver publicado.
- **Indicador novo 3, principais hospitais de destino por município de residência** (período total):
  - cada fluxo município → hospital só é publicado com n ≥ 10 e com as contagens de > 60 dias e ≤ 60 dias ≥ 10;
  - o "restante" (total do município menos os fluxos publicados, e total do hospital menos os seus fluxos publicados) tem de ser 0 ou também ter as três contagens ≥ 10. Se não tiver, retira-se o menor fluxo publicado e repete-se até estabilizar;
  - no máximo 3 por município.
  - Nomes dos estabelecimentos: API pública de dados abertos do CNES (`apidadosabertos.saude.gov.br/cnes/estabelecimentos/{cnes}`, campo `nome_fantasia`), só para hospitais já publicados.
- **"Mudança no tempo":** % de 2022–25 menos % de 2014–18, em pontos percentuais, só onde os dois valores estão publicados. É derivada, sem informação nova.
- **"Mortalidade" no mapa:** só por UF (preenchimento do estado), com a média das taxas padronizadas anuais finais do período; total = 2009–2024; 2022–25 = 2022–2024 (2025 é preliminar).
- **Escala de cor:** divergente, centrada no valor do Brasil no mesmo filtro (azul = abaixo, cinza-claro = perto, laranja = acima). Na mudança no tempo, o centro é 0.

## 2026-11-29 · D51 · Painel com o mapa no centro: execução e textos movidos

- **Dados (D50, rodado uma vez):**
  - "fora do município": 26.174 células, 880 publicadas (R4 em 3 iterações). No total do período, só 100 dos 1.344 municípios com atraso publicado têm o "fora" publicado: nos municípios pequenos, a contagem de mulheres tratadas no próprio município fica abaixo de 10 (R3).
  - Hospitais de destino: 637 fluxos em 444 municípios.
  - Nomes de 307 estabelecimentos obtidos da API pública do CNES.
- **Auditoria:** bloqueou colunas chamadas `nome` (municípios e hospitais, não pessoas). Para manter a regra estrita, as colunas foram renomeadas para `nome_mun` e `nome_estab`. Depois, auditoria aprovada (126 arquivos, 44 CSVs).
- **Página inicial = painel:**
  - título, placar (muda com a seleção), 5 visões, período e busca;
  - mapa de pontos (D3/SVG, d3-zoom), com zoom para a UF e o estado guardado na URL (`#uf=SP`, `#mun=350950`, `#v=`, `#p=`);
  - ficha do município (painel lateral no computador, janela que sobe de baixo no celular) e tabela que acompanha a visão e a seleção;
  - medido em teste local: a página carrega em cerca de 1,2–1,9 s e o mapa ocupa 66% da altura no computador (594 de 900 px).
- **Textos movidos:**
  - parágrafos da página inicial, PICOT e adjuvância (antiga página "A pergunta") → janela "Como ler o painel" (8 tópicos + 3 perguntas);
  - resumo de métodos → janela "Fontes e método" (10 tópicos), com link para "Métodos";
  - frase-síntese → só na página "Análises";
  - página "Explorar o Brasil" → absorvida pelo painel;
  - caixas "Perguntas para explorar" → retiradas de todas as páginas (3 perguntas ficaram em "Como ler o painel");
  - parágrafos, cartões de OR/MOR/ICC e avisos das páginas de análise → "Como ler este gráfico" (texto escondido), com no máximo 2 frases visíveis;
  - gráficos secundários de cada página → abas no mesmo espaço do gráfico.
- **Menu:** barra superior com "Como ler", "Análises", "Baixar dados" e "Copiar link". As análises têm um índice com 12 cartões, na ordem pedida.

## 2026-11-30 · D52 · Correções do painel (mapa, celular) a pedido do autor

- **Mapa:**
  - camadas na ordem UFs → municípios sem valor (pontinhos de 1 px, #D9D9D9, sem contorno) → municípios com valor, do maior para o menor n → anel de seleção;
  - 5 classes de cor, com cortes relativos ao Brasil no mesmo filtro: ±3 e ±10 pp nas visões em %; ±5 e ±15 dias na mediana; ±0,5 e ±1,5 por 100 mil na mortalidade; na mudança no tempo, ±3 e ±10 pp em torno de 0;
  - contorno branco de 0,6 px e opacidade de 0,85.
- **Cor pela taxa suavizada** (`pct_eb`, empirical Bayes de D47) nos municípios, nas visões "Atraso" e "Mudança no tempo". "Fora do município" e as regiões de saúde usam a taxa bruta, porque não há versão suavizada publicada. A ficha e a tabela mostram a taxa bruta com IC 95%. Explicado em "Como ler o painel". Só muda a exibição; nenhum número novo.
- **Visão por região de saúde:** usa as tabelas por região de saúde já publicadas (D47). O centroide é a média dos centroides dos seus municípios. São 422 regiões com dado no período total.
- **Distrito Federal:** 13 códigos do SIA para regiões administrativas do DF (5300xx) têm valor publicado, mas não têm centroide no IBGE. Passaram a ser desenhados em volta do centroide de Brasília, identificados pelo código, e o mapa passou de 1.331 para os 1.344 municípios com dados no período total.
- **Celular (≤ 768 px):**
  - barra superior de uma linha com botão de menu (`collapse-below: lg`; nome completo só a partir de 992 px);
  - placar 2×2 compacto;
  - chips das visões com rolagem e degradê, mais um botão "Filtros" que abre uma janela de baixo (unidade, período, estado e busca);
  - mapa com altura entre 55 e 65 dvh, sem os botões + e −;
  - 1 dedo rola a página e 2 dedos movem e dão zoom no mapa, com um aviso na tela;
  - ficha como janela de baixo (máximo de 70 dvh, com × e arrastar para fechar);
  - tabela com 3 colunas e rodapé em uma coluna.
- **Tabela:** ordenação corrigida; valores ausentes sempre por último.
- **Teste (360, 390 e 1440 px; Brasil no total e em 2022–25, SP e a ficha de Campinas):**
  - sem erros de JavaScript;
  - no celular, o mapa aparece inteiro na primeira tela (base em 773 de 844 px e em 738 de 780 px);
  - os pontos coloridos são desenhados depois de todos os pontos sem dado.
- **Auditoria:** aprovada antes de publicar (126 arquivos, 44 CSVs).

## 2026-11-30 · D53 · Seleção de municípios no mapa (pedido do autor)

- **Destaque no próprio ponto:** o anel separado (camada `gSel`) foi removido. O ponto selecionado ganha contorno #111 de 2 px, mesmo raio, e vem para a frente; os demais pontos ficam com opacidade 0,35 até fechar a ficha ou clicar no vazio.
- **Raios no zoom:** raio na tela = raio-base × k^0,35. Aproximar desfaz o amontoado.
- **Escolha entre pontos sobrepostos:**
  - no toque, contam todos os municípios cujo círculo (na tela) contém o ponto tocado;
  - 1 município: seleciona direto; 2 ou mais: abre uma mini-lista com até 8 itens, por nº de mulheres (no celular, uma janela que sobe de baixo);
  - no computador, a dica ao passar o mouse mostra "+ N municípios aqui".
- **Ajuste além do pedido (regra do miolo):** com a fórmula k^0,35, no zoom 4× o círculo da capital paulista tem 32 px de raio na tela e cobre os vizinhos, que ficam a cerca de 20 px. Só com a regra de "conter", nenhum vizinho era selecionável com 1 toque (0 de 6 no teste). Por isso:
  - se o toque cai na metade central (≤ 50% do raio) de um ou mais pontos, vale o ponto cujo centro está mais perto do toque, em proporção ao raio;
  - fora dos miolos, a mini-lista continua aparecendo.
- **Celular:** ao abrir a ficha pelo toque, o mapa se desloca para o ponto selecionado ficar visível acima da ficha.
- **Gancho de teste:** `window.painelZoom(cod, k)` centraliza o mapa num município com zoom k. Usado só nos testes automáticos; não muda nada para quem usa o site.
- **Teste (1440 e 390 px, site publicado):**
  - toque na área sobreposta da Grande São Paulo abre a mini-lista (6 e 5 municípios) e permite escolher São Paulo; a ficha abre com o destaque no ponto e os outros 1.343 pontos apagados;
  - no zoom 4×, o toque no centro da capital seleciona São Paulo direto;
  - vizinhos mais próximos selecionados com 1 toque: São Paulo 5 de 6 (computador) e 6 de 6 (celular); Salvador 6 de 6 nos dois;
  - auditoria aprovada.

## 2026-11-30 · D54 · Frase-síntese: "defeito da análise"

- **Pedido do autor:** na frase-síntese, "Isso não é defeito da tese" passa a "Isso não é defeito da análise".
- **Onde mudou:** site (página "Análises"), slide 41 da nova apresentação, discussão da tese (`tese/04-discussao.qmd`), roteiro e deck antigo (`apresentacao/ROTEIRO.md`, `apresentacao/apresentacao.qmd`/`.html`).
- **Gerados de novo e conferidos:** site, slides (HTML e PDF, 45 páginas) e tese (HTML, DOCX e PDF).
- **Mantido sem mudar:** `apresentacao/nova/apresentacao_original_zip.qmd`, cópia de referência do arquivo recebido.
