# Ponto de parada 2 — modelos, investigação de 2022, interpretação e clusters

Data: 2026-11-29 · Fase de ML (decisões D27–D35) · Estrutura inspirada no TRIPOD+AI
Todos os resultados são **associações** entre características registradas e início do tratamento > 60 dias. Nada aqui estima efeito causal.

---

## 1. Resumo em 8 pontos

1. **Discriminação modesta em todos os modelos.** No teste principal (2022–2025, n = 85.513, 49,1% > 60 dias), o AUC vai de 0,603 (SVM) a 0,635 (multinível). A logística, que é a referência, fica em 0,606.
2. **O multinível é o melhor em todos os testes**: +0,029 de AUC sobre a logística em 2022–2025 e +0,046 em 2019. A vantagem vem do intercepto de cada hospital. Nos hospitais que **não existiam no treino** (4,3% do teste principal), todos os modelos ficam com AUC abaixo de 0,5 (ver seção 3.4).
3. **XGBoost e Random Forest ganham pouco da logística** (+0,013 a +0,021). **SVM e MLP não ganham nada.** Sem o ano, essa vantagem praticamente some (+0,000 a +0,002).
4. **O problema principal é a calibração, não a ordenação.** Em 2022–2025, a logística e o multinível **superestimam** o risco, porque a spline do ano continua subindo depois de 2018. As árvores **subestimam**, porque ficam paradas no nível de 2018. Uma recalibração simples do intercepto recupera quase todo o Brier.
5. **2022 não é um ano anômalo.** O AUC de 2022 (0,627–0,665) é igual ao de 2020–21 e 2023. A piora mais clara é em **2024**. Restringir o teste a 2023–2025 não muda nenhuma conclusão. **Recomendo manter 2022 no teste principal.**
6. **A mudança de perfil entre os períodos é pequena.** Sem o volume, a validação adversarial fica entre 0,59 e 0,64. Com o volume, ela chega a 0,99, mas porque o volume do ano anterior identifica hospital e ano, não por mudança no perfil das pacientes. Duas coisas mudam de fato: a codificação de raça/cor (o "não informado" cai de 15,7% para 0,2%) e algumas associações (hormonioterapia, paliativa e hospitais sem habilitação).
7. **Interpretação estável.** O SHAP do XGBoost coloca UF, idade, tipo de tratamento, volume e região no topo, com ranking estável entre folds (Spearman 0,80–0,89) e entre o cenário principal e o MICE (0,978). O sentido do efeito concorda com os ORs da logística em 82% das categorias.
8. **Variação entre hospitais.** ICC de 0,13 e MOR de 1,96 depois do ajuste; no modelo nulo, o MOR é 2,12. Duas pacientes com o mesmo perfil, em hospitais diferentes, têm em média quase o dobro de chance de atraso uma em relação à outra, e os preditores explicam pouco dessa diferença.

**Decisões que preciso de você:** (A) a variante dos clusters (seção 6) e (B) confirmar que 2022 fica no teste principal (seção 4).

---

## 2. Dados e desenho (TRIPOD+AI: fonte, participantes, desfecho, preditores)

| Item | Descrição |
|---|---|
| Fonte | SIA/APAC-quimioterapia (DATASUS), coorte incidente de câncer de mama (Etapa 3); CNES (estabelecimento, dez. do ano anterior ao diagnóstico); malha IBGE 2022 (distâncias) |
| População | População principal da Etapa 3: prévia + paliativa estádio IV, 259.421 mulheres, 340 estabelecimentos. Ninguém foi excluído (D30) |
| Desfecho | Início do tratamento > 60 dias após o diagnóstico (Lei 12.732/2012) |
| Partição temporal | Treino 2009–2018 (115.903; 40,5%; 303 CNES); testes 2019 (17.658; 45,4%), 2020–21 (40.347; 43,9%) e **2022–25, principal** (85.513; 49,1%) |
| Conjunto A | idade, raça/cor, estádio, finalidade, tipo, UF, região, fora do município, distância, habilitação, natureza jurídica, volume do ano anterior, ano, mês |
| Conjunto B | só variáveis da paciente: idade, raça/cor, estádio, finalidade, tipo, UF, região, ano, mês |
| Escalas | logística, multinível, SVM e MLP usam log1p(km); RF e XGBoost usam km (D32). Splines naturais em idade, ano e log(volume) na logística e no multinível. A logística usa só UF; as árvores usam UF e região (D30.4) |
| Faltantes | idade (36) e distância (1) imputadas pela mediana do treino; raça "não informado" como categoria. MICE como sensibilidade |
| Ajuste de hiperparâmetros | validação cruzada de 5 folds **agrupada por CNES** no treino. XGBoost: profundidade 7, min_child_weight 20, subsample 0,85, colsample 0,55, eta 0,05, 181 árvores. RF: mtry 2, nó mínimo 100, 500 árvores. MLP: 5 neurônios, decay 0,1. SVM RBF: C 0,5, sigma 0,0082, em amostra estratificada de 30 mil |
| Multinível | `glmer`, intercepto aleatório por CNES, Laplace em dois passos (D34). Aviso de gradiente checado: estimativas estáveis (D35) |
| Incerteza | bootstrap pareado (B = 200) dentro de cada teste: IC 95% das métricas e da diferença para a logística |
| Seed | 20121122 |

Arquivos: `ml/06_modelos.R`, `06b_paralelo.R`, `07_sensibilidades.R`, `08_avaliacao.R`, `08b_adversarial_sem_volume.R`, `09_interpretacao.R`, `10_clusters.R`; tabelas em `ml/saidas/`; figuras em `ml/figuras/`.

---

## 3. Desempenho

### 3.1 Conjunto A — teste principal 2022–2025 (n = 85.513)

| Modelo | AUC (IC 95%) | Δ AUC vs logística (IC 95%) | AUC-PR | Brier | Intercepto de calibração | Inclinação de calibração |
|---|---|---|---|---|---|---|
| Logística | 0,606 (0,602–0,610) | ref. | 0,581 | 0,259 | −0,564 | 0,640 |
| **Multinível** | **0,635 (0,631–0,638)** | **+0,029 (+0,026 a +0,031)** | 0,609 | 0,252 | −0,549 | 0,611 |
| Random Forest | 0,618 (0,615–0,622) | +0,013 (+0,011 a +0,015) | 0,586 | 0,244 | +0,308 | 0,872 |
| XGBoost | 0,624 (0,620–0,627) | +0,018 (+0,016 a +0,020) | 0,596 | **0,243** | +0,299 | 0,757 |
| SVM | 0,603 (0,600–0,607) | −0,002 (−0,005 a +0,000) | 0,587 | 0,252 | +0,383 | 0,743 |
| MLP | 0,605 (0,601–0,608) | −0,001 (−0,003 a +0,001) | 0,591 | 0,250 | +0,332 | 0,585 |

Intercepto negativo = o modelo superestima o risco; positivo = subestima. Inclinação < 1 = previsões extremas demais.

### 3.2 Conjunto A — todos os testes (AUC)

| Modelo | 2019 | 2020–21 | 2022–25 |
|---|---|---|---|
| Logística | 0,638 | 0,630 | 0,606 |
| Multinível | **0,685** | **0,663** | **0,635** |
| Random Forest | 0,660 | 0,640 | 0,618 |
| XGBoost | 0,658 | 0,642 | 0,624 |
| SVM | 0,634 | 0,620 | 0,603 |
| MLP | 0,648 | 0,629 | 0,605 |

Os ICs completos estão em `ml/saidas/desempenho_testes_bootstrap.csv`. Os ICs de 2019 têm amplitude de cerca de ±0,008.

### 3.3 Sensibilidades (teste 2022–2025, AUC)

| Cenário | Logística | Multinível | RF | XGBoost | SVM | MLP | Leitura |
|---|---|---|---|---|---|---|---|
| A (principal) | 0,606 | 0,635 | 0,618 | 0,624 | 0,603 | 0,605 | — |
| A sem ano (D31) | 0,615 | 0,641 | 0,615 | 0,617 | 0,600 | 0,615 | Sem o ano, a logística melhora e as árvores pioram; todos subestimam por igual (intercepto +0,34 a +0,37) |
| B (só paciente) | 0,594 | — | 0,604 | 0,600 | 0,585 | 0,575 | As variáveis do hospital acrescentam ~0,01–0,02 |
| B sem ano | 0,602 | — | 0,596 | 0,599 | 0,574 | 0,597 | — |
| B sem finalidade e tipo | 0,596 | — | 0,608 | 0,606 | 0,585 | 0,598 | Finalidade e tipo acrescentam pouco ao AUC (mas são fortes nos ORs) |
| Distância limitada ao p99 (534 km) | 0,606 | — | — | 0,605 | — | — | O XGBoost perde 0,019, e a inclinação de calibração passa de 1,4 |
| Excluindo > 300 km | 0,607 | — | — | 0,607 | — | — | Igual ao anterior: os casos > 300 km ajudam o XGBoost |
| MICE (m = 5) | 0,605 | — | — | 0,625 | — | — | Igual ao principal: a categoria "não informado" não distorce o resultado |

**Por que o ano funciona diferente entre os modelos.** Fora do período de treino, as árvores repetem a previsão do último ano visto (2018), então o efeito de um atraso crescente não é projetado para frente. A spline natural da logística, ao contrário, é linear depois do último nó e continua subindo. Em 2022–2025 a prevalência observada (49,1%) ficou **entre** as duas extrapolações: 42% nas árvores e 61–62% na logística e no multinível. Por isso o sinal do intercepto de calibração se inverte entre os dois grupos. O ano é útil para descrever a tendência, mas não para prever o futuro sem recalibração.

### 3.4 Hospitais novos (não vistos no treino)

| Teste | % de pacientes em CNES ausentes do treino |
|---|---|
| 2019 | 0,2% |
| 2020–21 | 0,8% |
| 2022–25 | 4,3% (3.692 pacientes) |

Nesses 3.692 casos, o AUC fica abaixo de 0,5 em **todos** os modelos: 0,457 no multinível, 0,460 na logística e 0,469 no XGBoost. Nos hospitais conhecidos, os valores são 0,644, 0,615 e 0,635. Para um hospital novo, nenhum dos modelos ordena o risco melhor que o acaso. A ordenação até se inverte, provavelmente porque o nível de atraso de cada hospital pesa mais do que o perfil da paciente. A vantagem do multinível vale só para hospitais conhecidos.

### 3.5 Validação geográfica (treino 2009–2018 sem uma região; teste nessa região)

| Região deixada de fora | Logística | RF | XGBoost | MLP | Intercepto de calibração (logística) |
|---|---|---|---|---|---|
| Centro-Oeste | 0,589 | 0,614 | 0,616 | 0,599 | −0,02 |
| Nordeste | 0,600 | 0,586 | 0,589 | 0,572 | −0,18 |
| Norte | 0,600 | 0,585 | 0,592 | 0,566 | +0,49 |
| Sudeste | 0,591 | 0,588 | 0,577 | 0,576 | +0,42 |
| Sul | 0,593 | 0,608 | 0,601 | 0,588 | −0,47 |

O AUC cai para 0,57–0,62, e a calibração depende da região: o modelo subestima o risco no Norte e no Sudeste e superestima no Sul. O nível de atraso de cada região não é explicado pelos preditores. Um modelo de uma região não deve ser usado em outra sem recalibração. O multinível e o SVM ficaram de fora por motivos já registrados em D27/07: todos os hospitais seriam novos e o custo seria alto.

### 3.6 Justiça (teste 2022–2025)

| Grupo | n | % observado > 60 d | AUC logística | AUC XGBoost | Intercepto (logística / XGBoost) |
|---|---|---|---|---|---|
| Branca | 37.147 | 44,9 | 0,601 | 0,617 | −0,62 / +0,23 |
| Parda | 37.746 | 53,0 | 0,600 | 0,623 | −0,50 / +0,37 |
| Preta | 5.894 | 54,6 | 0,606 | 0,638 | −0,59 / +0,33 |
| Amarela | 2.436 | 48,3 | 0,540 | 0,553 | −0,59 / +0,41 |
| Indígena | **31** | 64,5 | — | — | n insuficiente |
| Não informado | 2.259 | 40,7 | 0,599 | 0,628 | −0,71 / −0,06 |
| < 40 anos | 11.418 | 40,8 | 0,600 | 0,624 | −0,56 / +0,34 |
| 70+ | 12.595 | 55,1 | 0,585 | 0,606 | −0,68 / +0,17 |
| Norte | 4.613 | 60,1 | 0,616 | 0,636 | −0,63 / +0,23 |
| Sul | 15.736 | 38,3 | 0,608 | 0,644 | −0,55 / +0,38 |

- A discriminação é parecida entre os grupos de raça/cor e idade. A exceção é amarela, com AUC 0,54–0,55.
- O XGBoost subestima o risco um pouco mais em pardas e pretas (+0,33 a +0,37) do que em brancas (+0,23). Na prática, um limiar aplicado igualmente a todas deixaria passar mais casos de atraso entre mulheres pretas e pardas.
- **Indígena:** 31 pacientes no teste, sem conclusão possível. Provável sub-registro de raça/cor indígena no SIA.
- Tabela completa, com todos os modelos: `ml/saidas/justica_t2022_25.csv`.

---

## 4. Investigação de 2022

| Pergunta | Resultado |
|---|---|
| (a) 2022 tem desempenho atípico? | **Não.** AUC por ano no XGBoost: 2019 0,658 · 2020 0,642 · 2021 0,642 · **2022 0,640** · 2023 0,632 · **2024 0,600** · 2025 0,625. O multinível tem o mesmo padrão (2022: 0,665). A queda mais forte é em 2024. |
| (b) O perfil das pacientes mudou? | **Pouco.** Validação adversarial sem volume, ano e mês: 2019 vs 2022 = 0,633; 2022 vs 2023–25 = 0,638; 2019 vs 2023–25 = 0,728. Tirando também a raça: 0,586 / 0,587 / 0,636. Com o volume, a AUC chega a 0,97–0,99, porque o volume funciona como um relógio de hospital e ano, não como perfil. Diferenças padronizadas acima de 0,1: raça "não informado" (15,7% em 2019 → 9,7% em 2022 → 0,2% em 2023–25; SMD −0,60), parda (+0,26), estádio IV (+0,10), hospitais sem habilitação (0,4% → 1,5%). |
| (c) Sem 2022, a conclusão muda? | **Não.** Só 2023–2025: multinível 0,629, XGBoost 0,618, RF 0,612, logística 0,605. A ordem é a mesma e a calibração tem o mesmo padrão. |
| (d) A perda é de nível ou de ordenação? | **Principalmente de nível.** Recalibrando só o intercepto em 2022–25, o Brier da logística cai de 0,259 para 0,243 e o do multinível de 0,252 para 0,239, praticamente o nível do XGBoost (0,239). O AUC não muda com a recalibração, e a perda de AUC de 2019 para 2022–25 (−0,03 a −0,05) continua. |
| (e) As associações mudaram? | **Algumas.** Logística sem ano, OR no treino → OR em 2022–25: hormonioterapia 1,89 → 1,18; paliativa IV 1,27 → 0,70; sem habilitação 1,49 → 4,98; fora do município 1,03 → 1,21; raça "não informado" 1,16 → 0,70, o que reflete a mudança de registro. Raça preta (1,26 → 1,24), parda (1,18 → 1,19), estádio II e distância continuam iguais. |

**Conclusão e recomendação.** Os dados não mostram erro sistemático nem quebra de registro em 2022. O desempenho de 2022 acompanha o de 2020–21 e 2023. O que piora com o tempo é a calibração, com o atraso subindo de 45% em 2019 para 50% em 2022 e 49% em 2023–25, além de uma queda de ordenação em 2024. **Recomendo manter 2022 no teste principal (2022–2025)** e reportar 2023–2025 como sensibilidade, o que já está feito. Isso depende da sua confirmação (decisão B).

---

## 5. Interpretação

### 5.1 SHAP do XGBoost (conjunto A; amostra de 20 mil do treino; TreeSHAP; one-hot agregado por variável)

| # | Variável | Média de \|SHAP\| (log-odds) | Nos 5 primeiros em quantos folds? |
|---|---|---|---|
| 1 | UF de residência | 0,196 | 5/5 |
| 2 | Idade | 0,130 | 5/5 |
| 3 | Tipo (hormonioterapia) | 0,123 | 5/5 |
| 4 | Volume do ano anterior | 0,120 | 5/5 |
| 5 | Região | 0,111 | 3/5 |
| 6 | Finalidade | 0,075 | 2/5 |
| 7 | Raça/cor | 0,062 | — |
| 8 | Fora do município | 0,060 | — |
| 9 | Natureza jurídica | 0,056 | — |
| 10 | Estádio | 0,056 | — |
| 11 | Ano | 0,050 | — |
| 12 | Habilitação | 0,049 | — |
| 13 | Mês | 0,043 | — |
| 14 | Distância (km) | 0,028 | — |

- **Estabilidade entre folds:** Spearman dos rankings de 0,80 a 0,89 (média 0,89).
- **Cenário MICE:** Spearman 0,978; as 8 primeiras posições são idênticas.
- **Interações mais fortes:** natureza × UF, UF × volume, região × volume, ano × volume, idade × tipo e distância × fora do município.
- **Fora do município:** o SHAP médio é cerca de +0,10 a +0,14 log-odds em todas as regiões (maior no Nordeste e no Centro-Oeste), ou seja, sem diferença grande entre elas.
- **A distância fica em último** porque divide informação com UF, região e fora do município. Na logística e no multinível, o efeito dela aparece de forma contínua: 300 vs 15 km, OR 1,11 e 1,23.
- **Concordância SHAP × OR:** o sentido coincide em 41 de 50 categorias (82%). As discordâncias se concentram em UFs e meses com efeito perto de zero.

Figuras: `ml/figuras/shap_beeswarm_A.png`, `shap_barras_A.png`, `shap_dependencia_{distancia_km,idade,ano,volume}.png`, `shap_interacao_fora_regiao.png`; tabelas `ml/saidas/shap_*.csv`.

### 5.2 ORs ajustados (treino 2009–2018)

| Termo | Logística OR (IC 95%) | Multinível OR (IC 95%) |
|---|---|---|
| Hormonioterapia (vs quimio/alvo) | 1,89 (1,79–1,99) | 1,94 (1,84–2,05) |
| Paliativa IV (vs prévia) | 1,28 (1,17–1,39) | 1,30 (1,19–1,43) |
| Estádio II (vs III) | 1,14 (1,10–1,19) | 1,21 (1,16–1,27) |
| Estádio 0–I (vs III) | 1,01 (0,95–1,09) | 1,13 (1,05–1,23) |
| Raça preta (vs branca) | 1,26 (1,19–1,33) | 1,20 (1,13–1,28) |
| Raça parda (vs branca) | 1,18 (1,14–1,22) | 1,04 (1,00–1,08) |
| Raça indígena (vs branca) | 0,66 (0,24–1,77) | 0,75 (0,27–2,08) |
| UNACON (vs CACON) | 1,12 (1,08–1,16) | 1,98 (1,74–2,25) |
| Sem habilitação oncológica (vs CACON) | 1,51 (1,32–1,72) | 2,57 (2,10–3,15) |
| Privada empresarial (vs pública) | 0,78 (0,73–0,83) | 0,97 (0,79–1,20) |
| Fora do município | 1,03 (0,96–1,12) | 0,92 (0,85–1,00) |
| Idade 70 vs 50 | 1,25 | 1,27 |
| Idade 35 vs 50 | 0,78 | 0,78 |
| Distância 300 vs 15 km | 1,11 | 1,23 |
| Volume p75 vs p50 | 1,11 | 1,09 |

Os contrastes de spline são pontuais, sem IC. O multinível está condicionado ao hospital: as diferenças em relação à logística (raça parda, UNACON, natureza) mostram quanto da associação bruta é composição dos hospitais.

### 5.3 Variação entre estabelecimentos

| Modelo | Variância do CNES | ICC | MOR |
|---|---|---|---|
| Nulo (só intercepto + CNES) | 0,617 | 0,158 | 2,12 |
| Ajustado (conjunto A) | 0,494 | 0,131 | 1,96 |

Os preditores explicam cerca de 20% da variância entre hospitais. O restante fica sem explicação nos dados disponíveis: organização interna, fila, regulação.

---

## 6. Clusters de estabelecimentos — decisão A

PAM com distância de Gower sobre os insumos aprovados, k de 2 a 12, e estabilidade por clusterboot (B = 200). O perfil de atraso foi calculado **depois** do agrupamento e não entrou nele.

**Problema metodológico.** Com a região entre os insumos, como foi aprovado, a silhueta **cresce sem parar até k = 12**: 0,37 → 0,58 no limite da busca. Sem máximo interno, não há k definido. Os grupos acabam separados sobretudo pela região, que domina a distância de Gower por ser uma categoria com 5 níveis.

| Variante | k | Silhueta | Leitura |
|---|---|---|---|
| **Aprovada (com região)** | indefinido (12 = limite) | 0,58 em k=12, crescente | 12 grupos, Jaccard de 0,75 a 0,98; difícil de interpretar |
| **Sem região** (diagnóstico) | **6** (máximo interno claro) | **0,717** | 6 grupos interpretáveis, 5 deles estáveis |

Perfil da variante sem região (k = 6):

| Cluster | Estabelecimentos | Pacientes | Perfil | % > 60 d (ponderado) | Jaccard |
|---|---|---|---|---|---|
| 1 | 151 | 93.547 | UNACON filantrópico | 44,3% | 0,83 |
| 2 | 37 | 68.917 | CACON filantrópico, alto volume | 41,4% | 0,95 |
| 3 | 81 | 62.597 | UNACON público | 49,2% | 0,98 |
| 4 | 8 | 18.194 | CACON público, alto volume | 46,1% | 0,55 (instável) |
| 5 | 24 | 15.217 | UNACON privado empresarial | **31,9%** | 1,00 |
| 6 | 11 | 712 | Sem habilitação oncológica | **74,9%** | 0,99 |

A diferença de atraso entre os clusters tem Kruskal-Wallis p = 8,5 × 10⁻⁸. As tabelas estão em `ml/saidas/clusters_*`, e as figuras em `ml/figuras/clusters_atraso*.png`.

**Recomendação:** usar a variante **sem região** (k = 6) como principal e descrever a região de cada cluster depois do agrupamento, já que ela aparece nas tabelas. A versão com região fica como sensibilidade, com o problema da silhueta registrado. Mudar os insumos é mudança de método, então aguardo sua decisão.

---

## 7. Limitações

**Dados e desenho**
1. Os dados são administrativos (APAC). A "data de diagnóstico" é o campo AQ_DTIDEN, que pode refletir data de identificação ou de registro, e não a data patológica.
2. Só entram mulheres que **iniciaram** tratamento no SUS com APAC. Quem não iniciou, morreu antes ou foi tratada fora do SUS fica de fora: há seleção pelo próprio início do tratamento.
3. A distância é calculada entre centroides municipais (residência e estabelecimento), não entre endereços. Isso subestima as distâncias dentro do município e não capta a rede real de transporte.
4. Os atributos de CNES (habilitação, natureza, volume) são os de dezembro do ano anterior, e mudanças no meio do ano não são captadas. A categoria "Outros/sem habilitação" é heterogênea.
5. Raça/cor tem sub-registro (indígena: 31 pacientes no teste) e mudou de codificação ao longo do tempo: o "não informado" caiu de 15,7% para 0,2%. Isso afeta a comparação temporal dessa variável.
6. Faltam variáveis clínicas e sociais importantes: escolaridade, renda, comorbidades, subtipo molecular, tempo de regulação e via de entrada.

**Modelagem**
7. A discriminação é modesta (AUC ≤ 0,69). Os modelos **não** servem para decisões individuais.
8. A calibração depende do período e da região. Qualquer uso prospectivo exige recalibração local e periódica.
9. Para hospitais novos, nenhum modelo funciona (AUC < 0,5). A vantagem do multinível vale só para hospitais conhecidos.
10. O multinível teve aviso de gradiente. A estabilidade foi verificada no modelo A (D35), mas não reverificada no A sem ano.
11. Por custo computacional, o SVM final foi ajustado numa amostra estratificada de 30 mil, com hiperparâmetros escolhidos em 10 mil. Os hiperparâmetros do MLP foram escolhidos numa amostra de 50 mil, mas o modelo final usa o treino inteiro.
12. O volume do ano anterior funciona também como marcador de hospital e ano. Não há vazamento de informação, porque ele é calculado antes do diagnóstico, mas isso deve ser lembrado ao interpretar o SHAP e a validação adversarial.
13. O SHAP descreve o modelo, não o mundo. Variáveis correlacionadas dividem o crédito entre si, como acontece com distância, UF e região.
14. Os contrastes de spline são pontuais, sem IC, e a validação geográfica não inclui o multinível nem o SVM.
15. Há múltiplas comparações entre modelos, grupos e anos, e os ICs não foram corrigidos para isso.

---

## 8. Próximos passos depois das decisões

- (A) Clusters: rodar a variante escolhida como principal e registrar a decisão no `DECISOES.md`.
- (B) Confirmar 2022 no teste principal.
- Depois: consolidar as figuras finais e o resumo para a tese, no formato da Etapa 3.
