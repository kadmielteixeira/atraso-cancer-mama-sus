# 04_base_modelagem.R - base de modelagem (modelos A e B) e auditoria de leakage/faltantes (D27-D29).
# População: desfecho principal (prévia + paliativa estádio IV). Desfecho: início > 60 dias.
# Uso (da raiz): Rscript ml/04_base_modelagem.R <saida>
source("R/funcoes.R")
saida <- commandArgs(TRUE)[1]
dir.create("ml/saidas", showWarnings = FALSE, recursive = TRUE)
norm6 <- function(x) { x <- substr(x, 1, 6); fifelse(startsWith(x, "53"), "530010", x) }   # DF = município único
REGIAO <- c(RO = "Norte", AC = "Norte", AM = "Norte", RR = "Norte", PA = "Norte", AP = "Norte", TO = "Norte",
            MA = "Nordeste", PI = "Nordeste", CE = "Nordeste", RN = "Nordeste", PB = "Nordeste", PE = "Nordeste",
            AL = "Nordeste", SE = "Nordeste", BA = "Nordeste", MG = "Sudeste", ES = "Sudeste", RJ = "Sudeste",
            SP = "Sudeste", PR = "Sul", SC = "Sul", RS = "Sul", MS = "Centro-Oeste", MT = "Centro-Oeste",
            GO = "Centro-Oeste", DF = "Centro-Oeste")

pac <- as.data.table(arrow::read_parquet(file.path(saida, "coorte_pacientes.parquet")))[pop_principal == 1]
cat("Coorte do desfecho principal:", br(nrow(pac)), "\n")

# ---------------------------------------------------------------- variáveis individuais
RACA <- c("01" = "Branca", "02" = "Preta", "03" = "Parda", "04" = "Amarela", "05" = "Indígena")   # TAB_SIA/CNV/RACA_COR.CNV
pac[, `:=`(raca_cor = fifelse(raca %in% names(RACA), RACA[raca], "Não informado"),
           regiao_res = REGIAO[uf_res],
           faixa_etaria = cut(idade_anos, c(-Inf, 39, 49, 59, 69, Inf), labels = c("<40", "40-49", "50-59", "60-69", "70+")),
           mes_diag_num = month(dt_diag),
           finalidade = estrato, tipo = tipo_1a_apac, estadio = estadio_cat,
           r6 = norm6(mun_res), e6 = norm6(mun_est), ano_ref_cnes = ano_diag - 1L)]
pac[, fora_municipio := as.integer(r6 != e6)]
dist <- as.data.table(arrow::read_parquet(file.path(saida, "ml", "distancias_pares.parquet")))
pac[dist, dist_km := i.dist_km, on = .(r6 = r, e6 = e)]

# ---------------------------------------------------------------- estabelecimento (CNES, dezembro do ano anterior ao diagnóstico)
le_cnes <- function(tp) {
  d <- rbindlist(lapply(list.files(file.path(saida, "cnes", tp), full.names = TRUE), function(f) as.data.table(arrow::read_parquet(f))), fill = TRUE)
  d[, ano := 2000L + as.integer(substr(ARQUIVO, 5, 6))][]
}
st <- le_cnes("ST"); hb <- le_cnes("HB")
cat(sprintf("CNES ST: %s linhas, anos %d-%d | HB: %s linhas\n", br(nrow(st)), min(st$ano), max(st$ano), br(nrow(hb))))
# natureza jurídica: NAT_JUR (agrupada como em TAB_CNES/CNV/ESFERAJURC.CNV) ou, se ausente, NATUREZA (NATUREZA.CNV)
st[, nj := suppressWarnings(as.integer(NAT_JUR))]
st[, natureza_juridica := fcase(
  !is.na(nj) & nj >= 1000 & nj < 2000, "Pública", !is.na(nj) & nj %in% c(2011L, 2038L), "Pública",
  !is.na(nj) & nj >= 3000 & nj < 4000, "Privada sem fins lucrativos",
  !is.na(nj) & ((nj >= 2000 & nj < 3000) | (nj >= 4000 & nj < 5000)), "Privada empresarial",
  NATUREZA %in% c("01", "02", "03", "04", "05", "06", "12"), "Pública",
  NATUREZA %in% c("08", "10", "11", "13"), "Privada sem fins lucrativos",
  NATUREZA %in% c("07", "09"), "Privada empresarial", default = "Não informado")]
st_u <- unique(st[, .(cnes = CNES, ano, natureza_juridica, fonte_nat = fifelse(!is.na(nj), "NAT_JUR", "NATUREZA"))], by = c("cnes", "ano"))
# habilitação oncológica (códigos conferidos em TAB_CNES/DBF/HABILITA.DBF; hierarquia D29)
HAB <- list(CACON = c("1701", "1702", "1703", "1712", "1713"), UNACON = c("1706", "1707", "1708", "1709", "1710", "1711"),
            `Oncologia clínica de complexo hospitalar` = "1716", `Serviço isolado de quimioterapia` = "1705",
            `Outra habilitação oncológica` = c("1704", "1714", "1715", "1717", "1718", "1722"))
hb[, ativo := is.na(CMPT_FIM) | CMPT_FIM == "" | CMPT_FIM >= paste0(ano, "12")]
hb_o <- hb[ativo == TRUE & SGRUPHAB %in% unlist(HAB)]
nivel <- setNames(rep(seq_along(HAB), lengths(HAB)), unlist(HAB))
hb_o[, nv := nivel[SGRUPHAB]]
hab <- hb_o[, .(nv = min(nv)), by = .(cnes = CNES, ano)][, habilitacao_onc := names(HAB)[nv]][, nv := NULL]
cat("Habilitações oncológicas ativas por ano (estabelecimentos):\n"); print(dcast(hab[, .N, by = .(ano, habilitacao_onc)], ano ~ habilitacao_onc, value.var = "N", fill = 0))

pac[st_u, `:=`(natureza_juridica = i.natureza_juridica, fonte_natureza = i.fonte_nat, cnes_no_st = TRUE), on = .(cnes = cnes, ano_ref_cnes = ano)]
pac[hab, habilitacao_onc := i.habilitacao_onc, on = .(cnes = cnes, ano_ref_cnes = ano)]
pac[is.na(cnes_no_st), `:=`(cnes_no_st = FALSE)]
pac[is.na(habilitacao_onc), habilitacao_onc := fifelse(cnes_no_st, "Sem habilitação oncológica", "Não localizado no CNES")]
pac[is.na(natureza_juridica), natureza_juridica := "Não localizado no CNES"]

# volume: pacientes distintos (CNS) do sexo feminino com APAC C50 no estabelecimento, no ano civil anterior ao diagnóstico
con <- DBI::dbConnect(duckdb::duckdb()); on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
DBI::dbExecute(con, "SET memory_limit = '3GB'; SET threads = 4;")
vol <- setDT(DBI::dbGetQuery(con, sprintf("
  SELECT AP_CODUNI AS cnes, CAST(substr(AP_CMP, 1, 4) AS INTEGER) AS ano, count(DISTINCT AP_CNSPCN) AS vol
  FROM read_parquet('%s/*.parquet', union_by_name = true)
  WHERE AP_SEXO = 'F' AND AP_CNSPCN IS NOT NULL AND AP_CODUNI IS NOT NULL GROUP BY 1, 2",
  normalizePath(file.path(saida, "brutos_filtrados", "AQ"), winslash = "/"))))
vol[, vol := as.integer(vol)]
pac[vol, volume_ano_anterior := i.vol, on = .(cnes = cnes, ano_ref_cnes = ano)]
pac[is.na(volume_ano_anterior), volume_ano_anterior := 0L]   # sem APAC C50 no ano anterior = volume 0 (estabelecimento novo)

# ---------------------------------------------------------------- base final
VARS_A <- c("idade_anos", "raca_cor", "estadio", "finalidade", "tipo", "uf_res", "regiao_res", "fora_municipio", "dist_km",
            "habilitacao_onc", "natureza_juridica", "volume_ano_anterior", "ano_diag", "mes_diag_num")
VARS_B <- c("idade_anos", "raca_cor", "estadio", "finalidade", "tipo", "uf_res", "regiao_res", "ano_diag", "mes_diag_num")
base <- pac[, c("cns", "cnes", "mais_60d", "atraso_dias", "faixa_etaria", VARS_A), with = FALSE]
arrow::write_parquet(base, file.path(saida, "ml", "base_modelagem.parquet"))
cat("Base de modelagem:", br(nrow(base)), "pacientes x", length(VARS_A), "variáveis (A) |", length(VARS_B), "(B) | estabelecimentos:", br(uniqueN(base$cnes)), "\n")

# ---------------------------------------------------------------- auditoria de leakage e faltantes
falt <- function(v) { x <- base[[v]]; n <- if (is.character(x) || is.factor(x)) sum(is.na(x) | x %in% c("Não informado", "Não localizado no CNES")) else sum(is.na(x)); round(100 * n / length(x), 2) }
aud <- data.table(
  variavel = c(VARS_A, "cnes (grupo)"),
  modelo = c(ifelse(VARS_A %in% VARS_B, "A e B", "só A"), "A (agrupamento/multinível)"),
  origem = c("AP_NUIDADE (com AP_COIDADE = 4), 1ª APAC com valor", "AP_RACACOR, 1º valor informado (RACA_COR.CNV)",
             "AQ_ESTADI, 1º registro com estádio informado", "forma SIGTAP do AP_PRIPAL da 1ª APAC (D15/D22)",
             "descrição SIGTAP do AP_PRIPAL da 1ª APAC (D16/D21)", "AP_MUNPCN da 1ª APAC (IBGE)", "derivada de uf_res",
             "AP_MUNPCN vs AP_UFMUN da 1ª APAC", "centroides IBGE 2022 (geobr) de AP_MUNPCN e AP_UFMUN",
             "CNES HB, dezembro do ano anterior ao diagnóstico (HABILITA.DBF)", "CNES ST, dezembro do ano anterior (NAT_JUR/NATUREZA)",
             "APACs C50 do estabelecimento no ano civil anterior ao diagnóstico", "AQ_DTIDEN", "AQ_DTIDEN", "AP_CODUNI da 1ª APAC"),
  momento_conhecido = c("no diagnóstico (idade registrada na 1ª APAC; pode diferir em até 1 ano)", "no diagnóstico", "no estadiamento, logo após o diagnóstico (registrado na 1ª APAC)",
                        "no planejamento do tratamento, após o diagnóstico (registrado na 1ª APAC)", "no planejamento do tratamento, após o diagnóstico",
                        "no diagnóstico (endereço registrado na 1ª APAC)", "no diagnóstico", "no início do tratamento (escolha do estabelecimento), após o diagnóstico",
                        "no início do tratamento, após o diagnóstico", "antes do diagnóstico (atributo do estabelecimento); o estabelecimento é definido após o diagnóstico",
                        "antes do diagnóstico (atributo); estabelecimento definido após o diagnóstico", "antes do diagnóstico (ano anterior); estabelecimento definido após o diagnóstico",
                        "no diagnóstico", "no diagnóstico", "no início do tratamento, após o diagnóstico"),
  risco_leakage = c("baixo", "baixo", "baixo a moderado", "moderado (plano terapêutico; proxy do que é decidido no diagnóstico)", "moderado (idem)",
                    "baixo", "baixo", "moderado (processo pós-diagnóstico; só no modelo explicativo A)", "moderado (idem)",
                    "moderado (idem)", "moderado (idem)", "moderado (idem)", "nenhum", "nenhum", "moderado (idem)"))
aud[, pct_faltante := c(vapply(VARS_A, falt, 0), round(100 * mean(is.na(base$cnes)), 2))]
fwrite(aud, "ml/saidas/auditoria_leakage.csv")
cat("\n== Auditoria de leakage e faltantes\n"); print(aud[, .(variavel, modelo, risco_leakage, pct_faltante)], row.names = FALSE)

excl <- data.table(variavel_excluida = c("dt_trat / atraso_dias", "primeira_cmp, ultima_cmp", "n_apacs", "sequencia_finalidades, n_trocas_finalidade, rotulos_1a_cmp",
                                         "n_finalidades_1a_cmp / conflito_1a_cmp", "AP_MOTSAI, AP_OBITO", "dt_trat_apac_inicial", "n_diag_distintos",
                                         "quimio_primeiro_trat, trante_1o_registro (AQ_TRANTE)", "proc / proc_desc (código bruto)", "cid / cid_topo"),
                   motivo = c("desfecho (ou derivado dele)", "datas posteriores ao diagnóstico", "conta registros posteriores", "registros posteriores",
                              "usa todas as APACs da 1ª competência (pós-diagnóstico); só usado como sensibilidade (iii)", "registros posteriores",
                              "data posterior ao diagnóstico", "conta datas em registros posteriores", "registrado na APAC; descartado por validade (D15)",
                              "redundante com finalidade e tipo (codificação direta)", "constante (C50) / muito faltante"))
fwrite(excl, "ml/saidas/variaveis_excluidas.csv")
cat("\n== Variáveis excluídas e motivo\n"); print(excl, row.names = FALSE)

cat("\n== Distribuições\n")
for (v in c("raca_cor", "estadio", "finalidade", "tipo", "regiao_res", "habilitacao_onc", "natureza_juridica", "fora_municipio"))
  print(base[, .(n = .N, pct = round(100 * .N / nrow(base), 1), pct_mais_60d = round(100 * mean(mais_60d), 1)), keyby = v])
for (v in c("idade_anos", "dist_km", "volume_ano_anterior")) { cat(v, ":\n"); print(summary(base[[v]])) }
cat(sprintf("Fonte da natureza jurídica: NAT_JUR %s | NATUREZA %s\n", pct(pac[, mean(fonte_natureza %in% "NAT_JUR")]), pct(pac[, mean(fonte_natureza %in% "NATUREZA")])))
cat("Partições temporais (n e % > 60 dias):\n")
print(base[, .(n = .N, pct_mais_60d = round(100 * mean(mais_60d), 1)),
           keyby = .(particao = fcase(ano_diag <= 2018, "treino 2009-2018", ano_diag == 2019, "teste 2019",
                                      ano_diag <= 2021, "teste 2020-2021", default = "teste 2022-2025"))])
