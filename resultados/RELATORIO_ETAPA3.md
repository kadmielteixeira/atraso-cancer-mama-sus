# Etapa 3: análise nacional (resultados e limitações)

Data: 2026-11-28 · Decisões: D14–D25 (`DECISOES.md`) · Comando: `Rscript R/run.R --saida <DATASUS_MAMA_DADOS> --etapa analise` (7,1 min; pico de 3,4 GB).
Todas as tabelas (`*.csv`), figuras (`fig*.png`) e o `resumo.txt` estão nesta pasta. Validação externa: `checagens/validacao_painel.R` e `checagens/saidas/validacao_painel_*`.
**Todos os resultados são associações descritivas; nenhum deve ser lido como efeito causal.**

## Dados e coorte
- **Fonte:** SIA/SUS, APAC de quimioterapia (AQ), competências de processamento 01/2008 a 09/2026, 27 UFs; 31.035.881 registros com CID C50.
- **Seleção:** washout de 12 meses e janela de diagnóstico de 01/2009 a 09/2025.
- **Coorte de incidentes:** **662.830** mulheres com intervalo diagnóstico→início de 0 a 730 dias.
- **Fluxograma completo:** `fig0_fluxograma_strobe.png`. Principais exclusões:
  - 1ª APAC no washout (prováveis prevalentes): 112.596;
  - datas ausentes ou implausíveis, ou diagnóstico fora da janela: 58.304;
  - intervalo negativo: 6.679; intervalo acima de 730 dias: 35.160;
  - finalidade fora dos grupos: 7.
- **Paliativas fora do principal:** **27.360**, sendo 27.359 em estádio 0–III e **1 sem estádio informado**.
- **Destino das adjuvantes:** 376.042 no total. As 203.320 de quimio/terapia-alvo formam o desfecho secundário; as 172.722 de hormonioterapia ficam como descritivo.

## Desfecho principal: terapia sistêmica como 1º tratamento (prévia + paliativa estádio IV)

| | n | > 60 dias (IC 95%) | Mediana (p25–p75) |
|---|---|---|---|
| **Total** | **259.421** | **44,2% (44,0–44,4)** | **54 dias (30–91)** |
| Quimio/terapia-alvo | 236.198 | 42,8% (42,6–43,0) | 53 (30–88) |
| Hormonioterapia | 23.223 | 58,2% (57,5–58,8) | 75 (37–154) |
| Prévia | 204.431 | 42,6% (42,4–42,8) | 53 (30–86) |
| Paliativa estádio IV | 54.990 | 50,1% (49,7–50,5) | 61 (29–124) |
| Prévia · quimio/alvo | 199.757 | 42,3% | 52 |
| Prévia · hormônio | 4.674 | 57,3% | 70 |
| Paliativa IV · quimio/alvo | 36.441 | 45,8% | 55 |
| Paliativa IV · hormônio | 18.549 | 58,4% | 76 |

- **Tendência anual** (`principal_ano.csv`): 37,6–43,0% entre 2009 e 2017; subiu para 45,4% em 2019; caiu para 41,5% em 2020; voltou a subir até **50,3–50,4% em 2022–2023**; 47,9% em 2024 e 47,2% em 2025 (jan–set).
- **Por UF de residência** (`principal_uf_res.csv`): de **25,2% no PR** a **72,8% no AM** (AP: 76,2%, com n = 80). RJ (62,4%) e DF (62,4%) também ficam acima da média.
- **Pandemia** (`fig2_contrafactual_principal.png`; SARIMA(2,0,2)(1,0,1)[12] treinado até fev/2020):
  - mar–dez/2020: observado **5,2 p.p. abaixo** do previsto;
  - 2021: +2,0 p.p.;
  - de 2022 em diante: **+6,5 p.p.**;
  - 32 de 67 meses fora do IC 95%.
  - É associação temporal. A queda de 2020 pode refletir o perfil de quem chegou ao diagnóstico, e não só o acesso.
- **Kaplan-Meier:** por tipo (`fig3a`) e por finalidade (`fig3b`). A curva da paliativa IV tem cauda mais longa que a da prévia (log-rank p < 0,001).

## Sensibilidades

| Definição | n | > 60 dias (IC 95%) | Mediana |
|---|---|---|---|
| **Principal** | 259.421 | **44,2%** (44,0–44,4) | 54 |
| (i) todas as paliativas, qualquer estádio | 286.781 | 45,7% (45,5–45,8) | 55 |
| (ii) só quimio/terapia-alvo | 236.198 | 42,8% (42,6–43,0) | 53 |
| (iii) sem conflito de finalidade na 1ª competência | 259.312 | 44,2% (44,0–44,4) | 54 |
| (iv) washout de 6 meses | 263.413 | 44,1% (43,9–44,3) | 54 |
| (iv) washout de 24 meses | 251.132 | 44,3% (44,1–44,5) | 54 |
| (v) sem o limite de 730 dias | 268.790 | 46,1% (45,9–46,3) | 56 |

O resultado é robusto ao washout e à regra de conflito. Ele se move com a inclusão das recidivas prováveis (i), da hormonioterapia (ii, −1,4 p.p.) e dos intervalos longos (v, +1,9 p.p.).

## Principal vs. sensibilidade (i): efeito das prováveis recidivas

| | Principal | Sensibilidade (i) |
|---|---|---|
| n | 259.421 | 286.781 (+27.360 paliativas fora do estádio IV) |
| > 60 dias | **44,2%** | **45,7%** (+1,5 p.p.) |
| Mediana | 54 dias | 55 dias |
| Paliativas fora do estádio IV, isoladas | — | 59,6% > 60 dias; mediana de 82 dias (p75: 200) |

Incluir as paliativas fora do estádio IV, compatíveis com recidiva após cirurgia não observada, **inflaria o descumprimento em 1,5 p.p.** no total. A diferença é maior nos primeiros anos: em 2009 foi de 45,6% contra 41,0% (`fig4_principal_vs_sensibilidade_i.png`). No subgrupo, essas pacientes têm descumprimento 9,5 p.p. maior que as paliativas IV.

## Desfecho secundário: tempo até a quimio/terapia-alvo adjuvante (percurso de cuidado)
**Não é descumprimento da Lei**, porque inclui o tempo da cirurgia, que não é observável.
- **Geral:** n = 203.320; 65,6% acima de 60 dias; mediana de 85 dias (47–143).
- **Estabilidade entre estádios:** 63,4% (III) a 66,9% (IV).
- **Tendência:** 61,8% em 2009 e 70,9% em 2022.
- **Kaplan-Meier por estádio:** `fig5_km_secundario_adjuvante.png`.

## Descritivo
- **Coorte total:** 662.830 pacientes; mistura indicadores (ver `descritivo_coorte_total.csv`).
- **Hormonioterapia adjuvante:** 172.722 pacientes; mediana de cerca de 140 dias. Mistura indicadores e não deve ser lida como descumprimento.
- **SIM:** 415.022 óbitos femininos por C50, de 1996 a 2026 (`fig6_sim_obitos_mama.png`; 2025–2026 preliminares).

## Validação externa: Painel-Oncologia (DATASUS)
**Consulta pública** (TabNet, dados de 15/11/2026): C50, sexo feminino, modalidade do 1º tratamento = quimioterapia, diagnósticos de 2013 a 2025. Resultado: **405.687 casos, 59,9% acima de 60 dias**.

| 2013–2025 | n | > 60 dias |
|---|---|---|
| Coorte, principal | 222.858 | 44,6% |
| Coorte, sensibilidade (i) | 242.524 | 45,8% |
| Painel-Oncologia | 405.687 | 59,9% |

- **O padrão concorda:** correlação de 0,909 entre os n anuais e de 0,877 entre as % anuais. Entre UFs, correlação de 0,989 nos n e de 0,879 nas % (Spearman 0,895). As mesmas UFs aparecem nos extremos: PR mais baixo; AM, RJ e DF mais altos.
- **O nível difere:** a coorte fica de 13 a 20 p.p. abaixo do Painel em todos os anos e tem cerca de 55% dos casos dele.
- **Por que as adjuvantes não são comparáveis:**
  - Na adjuvância, a cirurgia é o 1º tratamento. O Painel vê a cirurgia só quando ela está registrada nos sistemas que ele liga (SIA/SIH/SISCAN, com CNS identificado). Quando ela não aparece (cirurgia fora do SUS, sem CNS, ou registro em outro sistema), o Painel conta a quimio adjuvante como 1º tratamento.
  - Nos dados públicos não há como ligar a cirurgia. Por isso o M1 separa as adjuvantes pela finalidade SIGTAP, e elas ficam fora do principal.
- **Teste descritivo dessa explicação** (`validacao_painel_composicao.csv`): somando ao principal **todas as adjuvantes**, o resultado é **59,3% acima de 60 dias** (Painel: 59,9%). A distribuição de estádios fica quase idêntica: 0–I 20,7 / II 29,5 / III 36,0 / IV 13,8%, contra 19,2 / 28,2 / 37,8 / 14,8% no Painel. Isso indica que o "1º tratamento = quimioterapia" do Painel inclui uma parcela grande de adjuvantes. A diferença de nível é compatível com composição, e não com erro da coorte.
- **Diferença residual de n:** a coorte ampliada tem 512.540 casos e o Painel 405.687. Contribuem para isso o washout, as definições de data de diagnóstico (o Painel usa a mais precoce entre as fontes) e a parte das cirurgias que o Painel consegue capturar.

## Limitações
1. **A cirurgia não é observável.** Os dados públicos do SIH não trazem o CNS. "1º tratamento" é inferido pela finalidade SIGTAP da 1ª APAC, e não observado.
2. **A finalidade é um código de faturamento.** Pode haver codificação por conveniência ou erro: adjuvantes no estádio IV (4–5%), transições clinicamente improváveis (cerca de 2,5% das trocas) e o código 0304040037 ("prévia", com nome de "estádio III – 2ª linha", 2008–2010).
3. **A hormonioterapia está incluída no desfecho principal** (9,0% das pacientes). Ela tem intervalos maiores (58,2% acima de 60 dias); a sensibilidade (ii) mostra o efeito.
4. **Paliativas no estádio IV podem incluir recidivas** cujo estádio foi registrado como IV na recidiva. O critério pelo estádio reduz o problema, mas não o elimina.
5. **O estádio é o do 1º registro com estádio informado** (`AQ_ESTADI`) e pode não ser o estádio ao diagnóstico.
6. **A data de diagnóstico (`AQ_DTIDEN`, identificação patológica) é declarada na APAC.** Há datas implausíveis (antes de 2000; depois da competência), tratadas como ausentes. É diferente da definição do Painel.
7. **A ligação entre APACs depende do CNS criptografado.** Ele é estável no tempo (98–99% entre meses), mas há 2,7% de registros sem CNS e 0,2% de CNS com sexo discordante.
8. **Truncamento no fim da série:** a janela exclui os 12 meses finais. Ainda assim, pacientes de 2024–2025 com intervalo acima de cerca de 12 meses podem não ter sido observadas, o que pode subestimar levemente a % nesses anos.
9. **Washout de 12 meses** a partir de 01/2008: casos prevalentes com interrupção maior que 12 meses podem entrar como incidentes. As sensibilidades de 6 e 24 meses mostram efeito mínimo (±0,1 p.p.).
10. **Lacunas de envio:** 42 UF-meses ausentes no FTP (30 em RR) e arquivos aparentemente incompletos (AM 01, 10 e 11/2022; SE 03/2018).
11. **APACs simultâneas** (quimio adjuvante + hormônio) inflam a contagem de "trocas" de finalidade. Isso não afeta o desfecho, que usa a 1ª APAC.
12. **Contrafactual SARIMA:** a seleção por AIC compara modelos com e sem diferenciação, como no script original. É uma associação temporal, sensível à especificação.
13. **Painel-Oncologia:** a validação é ecológica (por ano e UF), não individual. As definições de população e de data diferem.
14. **Escopo:** só o SUS; não inclui saúde suplementar nem pacientes tratadas sem APAC.
