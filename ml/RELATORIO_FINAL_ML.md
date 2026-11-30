# Relatório final da fase de machine learning

Data: 2026-11-29 · Decisões D27–D38 · Estrutura inspirada no TRIPOD+AI
Desfecho: início do tratamento sistêmico **> 60 dias** após o diagnóstico (Lei 12.732/2012), câncer de mama, SUS (APAC), 2009–2025.
**Todos os resultados são associações; nenhum estima efeito causal.**

Este documento consolida o ponto de parada 2 ([RELATORIO_PARADA2.md](RELATORIO_PARADA2.md)), as decisões A e B (D36), os complementos da Parte 2 (D37) e a análise exploratória **pós-hoc** (D38; pré-registro em [PREREGISTRO_POSHOC.md](PREREGISTRO_POSHOC.md)).

---

## Mensagens-chave

1. **O atraso é frequente, e os modelos preveem mal quem vai atrasar.** No teste principal (2022–2025, n = 85.513), 49% das mulheres começaram o tratamento depois de 60 dias. O melhor modelo pré-especificado chega a AUC de 0,635. Nenhum modelo serve para decisão individual.
2. **O hospital onde a mulher trata é o que mais pesa.** Duas pacientes com o mesmo perfil, em hospitais diferentes, têm em média quase o dobro de chance de atraso uma em relação à outra (MOR 1,96; ICC 0,13). O multinível é o melhor modelo em todos os testes. Na análise pós-hoc, a taxa de atraso que o próprio hospital teve no ano anterior eleva o AUC para cerca de 0,70 e explica 77% da variação entre hospitais. As características estruturais disponíveis (habilitação, nº de oncologistas, carga, volume) explicam pouco.
3. **Tratar fora do município de residência está associado a mais atraso**, e a associação cresce com a distância: OR de 1,16 até 50 km e de cerca de 1,35 acima de 150 km (ref. o próprio município). O tipo ou porte do hospital de destino não explica essa associação, e ela ficou mais forte em 2022–2025 (OR 1,34 vs 1,19).
4. **Características da paciente associadas ao atraso** (multinível): hormonioterapia (OR 1,94); paliativa no estádio IV (OR 1,30); raça/cor preta vs branca (OR 1,20); idade de 70 vs 50 anos (OR 1,27). Na análise pós-hoc, a 1ª APAC com anti-HER2 tem OR de cerca de 2,1, mas esse indicador depende do ano (o anti-HER2 entrou no SUS a partir de 2012–2013).
5. **O risco de atraso cresceu com o tempo, e os modelos perdem calibração.** O atraso passou de 45% em 2019 para cerca de 49–50% em 2022–2025. 2022 não é um ano anômalo. Qualquer uso futuro exige recalibração periódica: a recalibração só do intercepto recupera a maior parte do erro.
6. **Modelos complexos não superaram muito os simples.** XGBoost e Random Forest ganham +0,01 a +0,02 de AUC sobre a logística, e SVM e MLP não ganham nada. O ganho que importa vem de modelar o hospital (multinível ou taxa histórica), não do algoritmo.
7. **O território acrescenta pouco à previsão, mas tem associações coerentes** (pós-hoc). Morar em município com IDHM maior e em região de saúde com mais serviços habilitados está associado a menos atraso. Morar em município mais populoso está associado a mais atraso.
8. **Equidade:** a discriminação dos modelos é parecida entre grupos de raça/cor, idade e região. Os modelos subestimam um pouco mais o risco de mulheres pardas e pretas. O grupo indígena tem n insuficiente (31 no teste), provavelmente por sub-registro.

---

## 1. Dados, desenho e modelos

| Item | Descrição |
|---|---|
| População | 259.421 mulheres da população principal (prévia + paliativa estádio IV), 340 estabelecimentos. Ninguém foi excluído da análise principal |
| Partição | Treino 2009–2018 (115.903; 40,5% > 60 d); testes 2019 (17.658; 45,4%), 2020–21 (40.347; 43,9%), **2022–25, principal** (85.513; 49,1%). 2023–2025 como sensibilidade (D36) |
| Conjunto A ("Explicar") | paciente + hospital + território básico + ano e mês |
| Conjunto B ("Prever", exploratório) | só variáveis da paciente, conhecidas antes da escolha do hospital |
| Modelos | logística, multinível (intercepto por CNES), Random Forest, XGBoost, SVM e MLP. CV agrupada por CNES; bootstrap pareado com B = 200 |
| Multinível | Laplace em 2 passos (D34). O aviso de gradiente foi verificado: estimativas estáveis no A e no A sem ano (D35, D37) |

---

## 2. Desempenho (modelos pré-especificados)

**Figura:** `ml/figuras/finais/f1_auc_modelos_testes.png`

### 2.1 Conjunto A, teste principal 2022–2025

| Modelo | AUC (IC 95%) | Δ vs logística | Brier | Intercepto de calibração | Inclinação |
|---|---|---|---|---|---|
| Logística | 0,606 (0,602–0,610) | ref. | 0,259 | −0,56 | 0,64 |
| **Multinível** | **0,635 (0,631–0,638)** | **+0,029** | 0,252 | −0,55 | 0,61 |
| Random Forest | 0,618 (0,615–0,622) | +0,013 | 0,244 | +0,31 | 0,87 |
| XGBoost | 0,624 (0,620–0,627) | +0,018 | 0,243 | +0,30 | 0,76 |
| SVM | 0,603 (0,600–0,607) | −0,002 | 0,252 | +0,38 | 0,74 |
| MLP | 0,605 (0,601–0,608) | −0,001 | 0,250 | +0,33 | 0,59 |

### 2.2 AUC nos três testes (A e B)

| Modelo | A 2019 | A 2020–21 | A 2022–25 | B 2019 | B 2020–21 | B 2022–25 |
|---|---|---|---|---|---|---|
| Logística | 0,638 | 0,630 | 0,606 | 0,640 | 0,624 | 0,594 |
| Multinível | 0,685 | 0,663 | 0,635 | — | — | — |
| Random Forest | 0,660 | 0,640 | 0,618 | 0,644 | 0,624 | 0,604 |
| XGBoost | 0,658 | 0,642 | 0,624 | 0,637 | 0,615 | 0,600 |
| SVM | 0,634 | 0,620 | 0,603 | 0,622 | 0,607 | 0,585 |
| MLP | 0,648 | 0,629 | 0,605 | 0,641 | 0,613 | 0,575 |

### 2.3 Modelo B (Prever; exploratório)

O B foi calibrado e avaliado com as mesmas métricas do A (`ml/saidas/modelo_B_desempenho.csv`; curva de calibração em `ml/figuras/calibracao_B.png`). **Sem as informações do hospital, o AUC cai** de 0,012 a 0,029 em 2022–25 (logística −0,012; XGBoost −0,024; MLP −0,029), e o Brier piora de 0,002 a 0,003 (figura `f5_A_vs_B.png`; tabela `modelo_A_vs_B.csv`). A calibração tem o mesmo padrão do A: a logística superestima o risco (intercepto −0,56) e as árvores subestimam (+0,26 a +0,29).

### 2.4 Calibração e o papel do ano

**Figura:** `f2_calibracao_intercepto.png`. Fora do período de treino, as árvores repetem o nível de 2018 e por isso subestimam o risco. As splines da logística e do multinível continuam a tendência e superestimam. Sem o ano, todos os modelos subestimam por igual (intercepto +0,34 a +0,37). A recalibração do intercepto reduz o Brier da logística de 0,259 para 0,243.

### 2.5 Generalização

- **Hospitais novos** (4,3% do teste principal): nenhum modelo ordena o risco melhor que o acaso (AUC de 0,46 a 0,47).
- **Validação geográfica** (região de fora): AUC de 0,57 a 0,62, com calibração que depende da região.
- **Justiça:** AUC parecida entre os grupos. O XGBoost subestima um pouco mais o risco em pardas (+0,37) e pretas (+0,33) do que em brancas (+0,23).

---

## 3. Investigação de 2022 (decisão B: 2022 fica no teste principal)

O AUC de 2022 (XGBoost 0,640; multinível 0,665) é igual ao de 2020–21 e ao de 2023; a queda mais forte é em 2024. Só com 2023–2025, a ordem dos modelos não muda. Sem o volume, a validação adversarial fica entre 0,59 e 0,64, ou seja, a mudança de perfil é pequena. O que mudou de fato foi o registro de raça/cor ("não informado" caiu de 15,7% para 0,2%) e algumas associações (hormonioterapia, paliativa, hospitais sem habilitação). Detalhes na seção 4 de [RELATORIO_PARADA2.md](RELATORIO_PARADA2.md).

---

## 4. Interpretação

### 4.1 SHAP (XGBoost A)
Ordem de importância: UF de residência, idade, tipo de tratamento, volume do hospital, região, finalidade, raça/cor e fora do município. É estável entre os folds (Spearman 0,80–0,89) e entre o cenário principal e o MICE (0,978). Figuras: `ml/figuras/shap_beeswarm_A.png`, `shap_dependencia_*.png`.

### 4.2 Exposição do PICOT: tratar fora do município (D37)

**Figura:** `f3_fora_municipio_distancia.png`

| Modelo (treino) | OR "fora" (IC 95%) | Efeito marginal médio |
|---|---|---|
| Bruto | 1,02 (1,00–1,05) | +0,6 pp |
| + paciente | 1,19 (1,16–1,22) | +3,9 pp |
| + hospital (A **sem** distância) | 1,19 (1,16–1,22) | +3,9 pp |
| Efeito fixo de CNES (sem distância) | 1,22 (1,19–1,26) | +4,2 pp |
| Multinível (sem distância) | 1,22 (1,19–1,26) | +4,3 pp (populacional +4,0) |
| XGBoost A | — | +3,3 pp |
| *A **com** distância contínua (logística / multinível)* | *1,03 / 0,92: não interpretável* | — |

- **Por que os modelos discordavam:** quem trata no próprio município tem distância 0 em 100% dos casos, e quem trata fora tem distância maior que 0 em 100% (correlação de 0,94). Com as duas variáveis no modelo, o OR de "fora" compara "fora a 0 km" com "dentro", uma situação que não existe nos dados. Por isso a logística dava 1,03, o multinível 0,92, e o SHAP saía positivo: as árvores dividem o crédito entre as duas variáveis de outro jeito.
- **Gradiente** (ref. o próprio município): 1–50 km 1,16; 50–150 km 1,15; 150–300 km 1,33; > 300 km 1,35. Em 2022–25: 1,32 / 1,30 / 1,38 / 1,64.
- **Hipótese de confusão pelo hospital de destino:** não se sustenta. Os destinos são um pouco mais CACON e filantrópicos e têm mais volume, mas a associação persiste dentro do mesmo hospital (+3,5 pp bruto) e não diminui quando se condiciona ao hospital.
- **Período:** a associação é maior em 2022–25 (interação 1,11, p < 10⁻⁸ na logística; 1,06, p = 0,002 no multinível).

**Conclusão:** tratar fora do município está associado a cerca de 4 pontos percentuais a mais de atraso, com gradiente de distância. A associação não se explica pelo tipo do hospital e ficou mais forte no período recente.

### 4.3 ORs do multinível vs logística: efeito condicional e efeito marginal (D37)

**Figura:** `f4_or_logistica_multinivel.png`

| Termo | Logística | Multinível condicional | Multinível marginal (populacional) |
|---|---|---|---|
| UNACON vs CACON | 1,12 | 1,98 | 1,80 |
| Sem habilitação vs CACON | 1,51 | 2,57 | 2,25 |
| Privada empresarial vs pública | 0,78 | 0,97 | 0,97 |
| Parda vs branca | 1,18 | 1,04 | 1,03 |
| Preta vs branca | 1,26 | 1,20 | 1,17 |
| Hormonioterapia | 1,89 | 1,94 | 1,76 |
| Paliativa IV | 1,28 | 1,30 | 1,25 |

O OR do multinível é **condicional ao hospital**. Ele compara duas pacientes no mesmo hospital, ou, para uma variável do próprio hospital, como a habilitação, dois hospitais com o mesmo efeito aleatório. O OR da logística é **marginal**: compara grupos na população inteira, em média.

Com um efeito aleatório grande, o OR condicional tende a ficar mais longe de 1 do que o marginal (não colapsabilidade). Aqui isso explica pouco. Integrando o intercepto do hospital (DP 0,70) por Gauss-Hermite, o OR populacional do multinível para UNACON é 1,80, ainda muito longe de 1,12.

A diferença vem do **peso dado a cada hospital**. A logística mede uma média ponderada por paciente, dominada pelos grandes CACON e UNACON. Ela também mistura a diferença entre tipos de hospital com a diferença entre hospitais individuais, que fica sem ajuste. O multinível separa a variação entre hospitais e compara um UNACON típico com um CACON típico.

No sentido oposto, para raça parda, o OR de 1,18 da logística cai para 1,04 no multinível. Boa parte da associação bruta vem de as mulheres pardas estarem concentradas em hospitais com mais atraso: é um efeito de composição. A diferença entre pretas e brancas, por outro lado, persiste dentro do mesmo hospital (1,20).

### 4.4 Variação entre hospitais e clusters (D36)

- **Variação entre hospitais:** MOR de 1,96 no modelo ajustado (2,12 no modelo nulo); os preditores do A explicam 20% dessa variação.
- **Clusters (principal: PAM/Gower sem região, k = 6;** figura `ml/figuras/clusters_principal_regiao.png`):

| Cluster | Estabelecimentos / pacientes | % > 60 d | Região predominante das pacientes | Alerta |
|---|---|---|---|---|
| 1 UNACON filantrópico | 151 / 93.547 | 44,3 | Sudeste 48%, Sul 25%, Nordeste 20% | — |
| 2 CACON filantrópico, alto volume | 37 / 68.917 | 41,4 | Nordeste 40%, Sudeste 35% | — |
| 3 UNACON público | 81 / 62.597 | 49,2 | Sudeste 54%, Nordeste 21% | — |
| 4 CACON público, alto volume | 8 / 18.194 | 46,1 | Sudeste 55%, Sul 20%, Norte 19% | **Instável** (Jaccard 0,55) |
| 5 UNACON privado empresarial | 24 / 15.217 | 31,9 | Nordeste 47%, Sul 35% | — |
| 6 Sem habilitação oncológica | 11 / 712 | 74,9 | Sudeste 34%, Nordeste 33% | **n pequeno** |


A variante com região entre os insumos fica como sensibilidade. Nela, a silhueta só cresce até o limite de k = 12, porque a região domina a distância entre os hospitais, e o número de grupos fica indefinido.

---

## 5. Análise exploratória PÓS-HOC: novas variáveis pelo modelo de Andersen (D38)

> **Atenção:** variáveis e modelos foram definidos **depois** de ver os testes, mas pré-registrados antes de calcular qualquer coisa. Tudo rodou **uma única vez**. Os resultados geram hipóteses; não confirmam nada.

### 5.1 Contribuição sequencial dos blocos (teste 2022–2025)

**Figura:** `f6_poshoc_blocos_andersen.png` · Tabela completa: `ml/saidas/poshoc_desempenho_bootstrap.csv`

| Etapa | Logística AUC (Δ vs etapa anterior) | Multinível AUC (Δ) | XGBoost AUC (Δ) | Brier logística (Δ) |
|---|---|---|---|---|
| A original | 0,606 | 0,635 | 0,622 | 0,2586 |
| + Paciente (HER2) | 0,611 (+0,005) | 0,637 (+0,003) | 0,615 (−0,008) | −0,0016 |
| + Serviço (carga, oncologistas) | 0,612 (+0,001) | 0,640 (+0,003) | 0,619 (+0,005) | −0,0032 |
| + Território (= **A + novas**) | 0,612 (+0,000) | 0,640 (+0,000) | 0,623 (+0,003) | +0,0004 |
| + Taxa histórica do hospital (= **A+**) | **0,705 (+0,093)** | **0,695 (+0,055)** | **0,704 (+0,081)** | **−0,0308** |
| B original | 0,594 | — | 0,604 | 0,2611 |
| + Território | 0,601 (+0,007) | — | 0,619 (+0,015) | −0,0009 |
| + Taxa da região de saúde (= **B+**) | **0,659 (+0,058)** | — | **0,660 (+0,041)** | **−0,0195** |

O padrão é o mesmo em 2019 e em 2020–21. A+ chega a AUC de 0,70 nos três testes. No XGBoost, a queda depois de "+ HER2" (−0,008) reflete o número de árvores reescolhido pela CV, não uma perda real de informação.

### 5.2 Variância entre hospitais explicada (multinível, `nAGQ = 0`)

| Etapa | Variância do CNES | % explicada vs nulo | Acréscimo do bloco | MOR |
|---|---|---|---|---|
| Nulo | 0,618 | — | — | 2,12 |
| A original | 0,494 | 20,0% | +20,0% | 1,96 |
| + Paciente | 0,487 | 21,1% | +1,1% | 1,95 |
| + Serviço | 0,497 | 19,6% | −1,5% | 1,96 |
| + Território | 0,489 | 20,8% | +1,3% | 1,95 |
| + Taxa histórica (A+) | 0,141 | **77,2%** | **+56,4%** | **1,43** |

### 5.3 Associações das novas variáveis (ORs; A + novas, multinível; B + território, logística)

| Variável | OR (IC 95%) | Leitura |
|---|---|---|
| HER2 (1ª APAC anti-HER2) | 2,11 (1,93–2,31) | Forte, mas o indicador depende do ano: 2,0% no treino vs 11,8% em 2022–25 |
| log1p(nº de oncologistas clínicos) | 0,90 (0,85–0,96) | Mais oncologistas, menos atraso |
| log1p(pacientes por oncologista) | 0,95 (0,91–1,00) | Fraca |
| Sem oncologista clínico no CNES-PF | 0,68 (0,46–0,99) | Poucos casos (0,1%); não interpretar |
| log1p(carga recente) | 0,94 (0,85–1,03) | Nula no A + novas; 0,78 no A+ |
| log(população do município) | 1,04 (1,03–1,06) por unidade de log | Município maior, mais atraso |
| log1p(distância ao serviço habilitado mais próximo) | 1,02 (1,00–1,05); B: 1,09 (1,07–1,10) | Mais visível no B, que não tem a distância real |
| log1p(nº de habilitados na região de saúde) | 0,97 (0,94–0,99) | Mais oferta, menos atraso |
| IDHM 2010 (por 1 unidade; por 0,1 ≈ 0,95) | 0,63 (0,39–1,02); logística 0,30 | Mais desenvolvimento, menos atraso |
| logit(taxa histórica do hospital) | 1,73 (1,67–1,78) | O atraso persiste no mesmo hospital |
| logit(taxa da região de saúde), B+ | 2,11 (2,04–2,18) | Persiste na região |

### 5.4 SHAP do XGBoost A + novas (sem a taxa histórica)

**Figura:** `ml/figuras/poshoc_shap_beeswarm_A_novas.png`

As 8 variáveis mais importantes continuam sendo as originais (UF, tipo, idade, finalidade, volume, região, natureza, raça/cor). Das novas, as mais importantes são o nº de oncologistas (9ª posição), o nº de habilitados na região de saúde (10ª) e a população do município (11ª). HER2 tem SHAP médio baixo (18ª), porque é rara no treino, mas o efeito é grande quando presente: de +0,3 a +0,8 log-odds.

### 5.5 Leitura dos resultados pós-hoc

- O atraso de um hospital no ano anterior é o melhor preditor disponível. Isso indica que o atraso é uma característica persistente da instituição: organização, fila, regulação. As medidas estruturais do CNES quase não a captam.
- A taxa histórica **não explica por que** um hospital atrasa; ela é a própria memória do desfecho. Para fins de vigilância, um painel por hospital com essa taxa seria mais útil do que um modelo individual.
- Em uso real, a taxa histórica exige dados com defasagem menor que 60 dias. O SIA/APAC costuma ter defasagem de alguns meses (ver limitações).

---

## 6. Figuras e tabelas finais

Todas as figuras são 16:9 a 200 dpi, prontas para slides e para a tese:

| Arquivo | Conteúdo |
|---|---|
| `ml/figuras/finais/f1_auc_modelos_testes.png` | AUC com IC por modelo e teste (A e B) |
| `ml/figuras/finais/f2_calibracao_intercepto.png` | Intercepto de calibração, com e sem ano |
| `ml/figuras/finais/f3_fora_municipio_distancia.png` | Fora do município: gradiente de distância por período |
| `ml/figuras/finais/f4_or_logistica_multinivel.png` | ORs: logística, multinível condicional e marginal |
| `ml/figuras/finais/f5_A_vs_B.png` | Perda sem as informações do hospital |
| `ml/figuras/finais/f6_poshoc_blocos_andersen.png` | Pós-hoc: blocos de Andersen |
| `ml/figuras/calibracao_A.png`, `calibracao_B.png` | Curvas de calibração por decis |
| `ml/figuras/shap_beeswarm_A.png`, `poshoc_shap_beeswarm_A_novas.png` | SHAP global |
| `ml/figuras/clusters_principal_regiao.png` | Clusters (principal) por região |

Tabelas: `ml/saidas/desempenho_testes_bootstrap.csv`, `modelo_B_desempenho.csv`, `modelo_A_vs_B.csv`, `fora_*.csv`, `or_condicional_vs_marginal.csv`, `clusters_principal_regiao.csv`, `poshoc_*.csv`, `justica_t2022_25.csv`, `icc_mor.csv`.

---

## 7. Limitações (atualizadas)

**Dados e desenho**
1. Os dados são administrativos (APAC). A "data de diagnóstico" é o campo AQ_DTIDEN, que pode refletir a data de identificação ou de registro, e não a data patológica.
2. Há seleção pelo próprio início do tratamento: entram só mulheres que iniciaram tratamento com APAC no SUS.
3. As distâncias são calculadas entre centroides municipais. Dentro do município a distância é 0 por construção, o que torna "fora do município" e distância colineares (D37).
4. Os atributos do CNES (habilitação, natureza, volume, profissionais) são os de dezembro do ano anterior. O nº de oncologistas conta profissionais cadastrados, não carga horária efetiva, e o mesmo profissional pode contar em mais de um estabelecimento.
5. Raça/cor tem sub-registro (indígena) e mudou de codificação depois de 2022.
6. Faltam variáveis clínicas e sociais individuais: escolaridade, renda, comorbidades, subtipo molecular confirmado, tempo de regulação.

**Modelagem**
7. A discriminação é modesta (AUC ≤ 0,69 nos modelos pré-especificados). Os modelos não servem para decisões individuais.
8. A calibração depende do período e da região, e qualquer uso exige recalibração local e periódica.
9. Nenhum modelo funciona para hospitais novos (AUC < 0,5).
10. O multinível teve aviso de gradiente, mas as estimativas foram verificadas como estáveis no A e no A sem ano (D35, D37). Os multiníveis pós-hoc usam `nAGQ = 0`, equivalente nos modelos verificados.
11. Por custo computacional, o SVM final usa uma amostra de 30 mil, e os hiperparâmetros do MLP foram escolhidos numa amostra de 50 mil.
12. O volume do ano anterior também funciona como marcador de hospital e ano (validação adversarial).
13. O SHAP descreve o modelo, não o mundo, e variáveis correlacionadas dividem o crédito entre si.
14. Os ICs não foram corrigidos para múltiplas comparações.

**Análise pós-hoc**
15. **As novas variáveis são pós-hoc:** foram definidas depois de ver os testes. Apesar do pré-registro e da execução única, os resultados são exploratórios e precisam de confirmação em dados independentes.
16. O HER2 é inferido pelo procedimento da 1ª APAC (o que não significa HER2 negativo) e depende do ano de incorporação do anti-HER2 no SUS (2,0% no treino vs 11,8% em 2022–25). Também pode refletir uma reverse causation: o próprio exame de HER2 leva tempo.
17. A taxa histórica do hospital e a da região de saúde são uma memória do próprio desfecho. Elas preveem, mas não explicam, e em uso real dependem da defasagem de publicação do SIA, que provavelmente é maior que os 60 dias da janela.
18. O IDHM é de 2010 (a edição municipal mais recente), o que é defasado para diagnósticos de 2019–2025. A população vem de estimativas do IBGE (POPTCU), e o mapa município → região de saúde é o vigente na tabela do CNES, aplicado a todos os anos.
19. A carga foi calculada a partir da coorte incidente, que começa em 2009: a janela de 2009 é incompleta e foi sinalizada com um indicador.
