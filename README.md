# Atraso no início do tratamento do câncer de mama no SUS (Lei dos 60 Dias)

**Site interativo:** <https://kadmielteixeira.github.io/atraso-cancer-mama-sus/>

Coorte nacional com **dados públicos do DATASUS** (2009–2025) sobre o início do primeiro tratamento sistêmico do câncer de mama no SUS. A pergunta é: **quais fatores da paciente, do serviço e do território estão associados a começar o tratamento mais de 60 dias depois do diagnóstico** (descumprimento da Lei 12.732/2012)? Todos os resultados são **associações**, não causalidade.

Principais números: 259.421 mulheres; **44,2%** começaram depois de 60 dias (IC 95%: 44,0–44,4); mediana de 54 dias; de 25,2% (Paraná) a 72,8% (Amazonas).

## O que há neste repositório

| Pasta | Conteúdo |
|---|---|
| `R/` | Pipeline: download do DATASUS, coorte, análises descritivas, SARIMA, mortalidade |
| `ml/` | Aprendizado de máquina: CNES, distâncias, modelos, avaliação, interpretação, agrupamento, pós-hoc; relatórios técnicos e pré-registro |
| `resultados/RELATORIO_ETAPA3.md` | Relatório técnico da coorte e das análises descritivas |
| `site/` | Código do site (Quarto + JavaScript) e as **tabelas agregadas** em `site/dados/` |
| `DECISOES.md` | Todas as decisões metodológicas, com data, motivo e impacto |
| `renv.lock` | Versões dos pacotes R |

Os dados brutos **não** estão no repositório: são públicos, volumosos e baixados pelo próprio código (`R/01_download.R`). Os slides e a dissertação não fazem parte deste repositório.

## Como reproduzir

1. Instale o R 4.3 e rode `renv::restore()` na raiz.
2. Defina a pasta local dos dados (fora do git): `Sys.setenv(DATASUS_MAMA_DADOS = "caminho/para/dados")`.
3. `Rscript R/01_download.R` e `Rscript R/run.R` (coorte e análises); `Rscript R/05_mortalidade.R`.
4. Scripts `ml/01` a `ml/17`, em ordem (detalhes em `ml/RELATORIO_FINAL_ML.md`).
5. Site: `Rscript site/R/gerar_dados.R`, `Rscript site/R/gerar_mapas.R`, `Rscript site/R/gerar_painel.R` e `quarto render site`.
6. Auditoria de proteção de dados: `Rscript site/R/auditoria.R .`

## Proteção de dados

Só tabelas **agregadas** são publicadas. Nenhum dado individual, CNS (nem criptografado), data individual ou microdado. Células com menos de 10 pacientes são suprimidas; também são suprimidas as células em que a contagem de mulheres com ou sem atraso seria menor que 10; e há **supressão complementar**, para que nenhum valor suprimido possa ser recuperado por subtração. A auditoria (`site/R/auditoria.R`) confere isso antes de cada publicação.

## Licenças

- **Código:** MIT (arquivo `LICENSE`).
- **Dados agregados** (`site/dados/`): [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/deed.pt_BR) (arquivo `LICENSE-dados.md`).
- **Fonte dos dados:** Ministério da Saúde, DATASUS (SIA/SUS, CNES, SIM) e IBGE.

## Autor

Kadmiel Vinicio Santos Teixeira · Trabalho final da disciplina MF807 A - Pesquisa Clínica: Conceitos Básicos e Aplicabilidade.
