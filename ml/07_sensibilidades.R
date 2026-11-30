# 07_sensibilidades.R - sensibilidades da fase de ML (D27, D30-D33):
#   (a) sem o ano (A e B), (b) B sem finalidade e tipo, (c) distância limitada ao p99 e exclusão > 300 km,
#   (d) MICE (só no treino), (e) validação geográfica deixando uma região de fora (treino 2009-2018).
# Usa os hiperparâmetros de 06_modelos.R. Retomável (cache). Uso (da raiz): Rscript ml/07_sensibilidades.R <saida>
source("ml/modelos_def.R")
saida <- commandArgs(TRUE)[1]
E <- preparar_modelos(saida)
b <- carregar_base(saida); tr <- b[particao == "treino"]; tr[, fold := folds_por_cnes(tr)]; te <- b[particao != "treino"]
MOD_A <- c("Logística", "Multinível", "Random Forest", "XGBoost", "SVM", "MLP"); MOD_B <- setdiff(MOD_A, "Multinível")
salvar_prev <- function(nome, d, P) arrow::write_parquet(cbind(d[, .(cns, cnes, particao, ano_diag, y, regiao_res, raca_cor, faixa_etaria)], as.data.table(P)),
                                                         file.path(DIR_ML(saida), sprintf("previsoes_%s.parquet", nome)))
rodar <- function(nome, vars, modelos, dtr = tr, dte = te) {
  arq <- file.path(DIR_ML(saida), sprintf("previsoes_%s.parquet", nome))
  if (file.exists(arq)) return(invisible())
  message("== ", nome)
  P <- list(); for (k in modelos) P[[k]] <- prever_mod(ajustar_mod(E, k, vars, dtr, paste0(k, "_", nome)), k, dte, vars)
  salvar_prev(nome, dte, P)
}

# (a) sem o ano; (b) B sem finalidade e tipo
rodar("B_semano", VARS$B_semano, MOD_B)
rodar("B_semFT", VARS$B_semFT, MOD_B)

# (c) distância: limitada ao p99 do treino; exclusão > 300 km (treino e teste). Modelos principais: logística e XGBoost
p99 <- quantile(tr$dist_km_imp, .99)
cap <- function(d) { d <- copy(d); d[, `:=`(dist_km_imp = pmin(dist_km_imp, p99))][, log_dist := log1p(dist_km_imp)][] }
rodar("A_dist_p99", VARS$A, c("Logística", "XGBoost"), cap(tr), cap(te))
rodar("A_sem300", VARS$A, c("Logística", "XGBoost"), tr[dist_km_imp <= 300], te[dist_km_imp <= 300])
message(sprintf("p99 da distância no treino: %.0f km", p99))

# (d) MICE: raça "Não informado", idade e distância ausentes como NA; imputação ajustada SÓ no treino (argumento ignore);
#     m = 5; logística e XGBoost em cada imputação; previsões médias. Compara com a categoria "não informado".
arq_mice <- file.path(DIR_ML(saida), "previsoes_A_mice.parquet")
if (!file.exists(arq_mice)) {
  message("== MICE")
  d <- copy(b)[, `:=`(raca_imp = factor(fifelse(raca_cor == "Não informado", NA_character_, as.character(raca_cor)),
                                       levels = c("Branca", "Parda", "Preta", "Amarela", "Indígena")),
                      idade_imp = as.numeric(idade_anos), dist_imp = dist_km)]
  dm <- d[, .(raca_imp, idade_imp, dist_imp, estadio, finalidade, tipo, uf_res, fora_municipio, habilitacao, natureza, log_vol, ano, y)]
  meth <- mice::make.method(dm); meth[c("estadio", "finalidade", "tipo", "uf_res", "fora_municipio", "habilitacao", "natureza", "log_vol", "ano", "y")] <- ""
  meth["raca_imp"] <- "polyreg"; meth["idade_imp"] <- "pmm"; meth["dist_imp"] <- "pmm"
  t0 <- Sys.time()
  imp <- mice::mice(dm, m = 5, method = meth, maxit = 5, ignore = d$particao != "treino", seed = SEED, printFlag = FALSE)
  saveRDS(imp, file.path(E$dm, "mice_A.rds"))
  message(sprintf("  MICE: %.1f min", as.numeric(difftime(Sys.time(), t0, units = "mins"))))
  Pl <- Px <- matrix(NA_real_, sum(d$particao != "treino"), 5)
  shap_mice <- NULL
  for (i in 1:5) {
    ci <- mice::complete(imp, i)
    di <- copy(d)[, `:=`(raca_cor = factor(as.character(ci$raca_imp), levels = levels(b$raca_cor)), idade = ci$idade_imp,
                         dist_km_imp = ci$dist_imp)][, log_dist := log1p(dist_km_imp)]
    tri <- di[particao == "treino"]; tri[, fold := tr$fold]; tei <- di[particao != "treino"]
    ml <- ajustar_mod(E, "Logística", VARS$A, tri, paste0("Logística_A_mice", i)); Pl[, i] <- prever_mod(ml, "Logística", tei, VARS$A)
    mx <- ajustar_mod(E, "XGBoost", VARS$A, tri, paste0("XGBoost_A_mice", i), folds_cv = FALSE); Px[, i] <- prever_mod(mx, "XGBoost", tei, VARS$A)
  }
  salvar_prev("A_mice", te, list(`Logística` = rowMeans(Pl), XGBoost = rowMeans(Px)))
}

# (e) validação geográfica: treino 2009-2018 sem a região R; teste = pacientes de 2009-2018 da região R.
#     UF e região saem dos preditores (níveis não vistos). Multinível não se aplica (todos os hospitais seriam novos,
#     e a previsão se reduz aos efeitos fixos); SVM omitido por custo (amostra de 30 mil refeita 5 vezes).
arq_geo <- file.path(DIR_ML(saida), "previsoes_geo.parquet")
if (!file.exists(arq_geo)) {
  message("== Validação geográfica")
  vg <- setdiff(VARS$A, c("uf_res", "regiao_res"))
  res <- list()
  for (R in levels(b$regiao_res)) {
    dtr <- tr[regiao_res != R]; dte <- tr[regiao_res == R]
    dtr[, fold := folds_por_cnes(dtr)]
    P <- list(); for (k in c("Logística", "Random Forest", "XGBoost", "MLP")) P[[k]] <- prever_mod(ajustar_mod(E, k, vg, dtr, paste0(k, "_geo_sem_", R)), k, dte, vg)
    res[[R]] <- cbind(dte[, .(cns, regiao_fora = R, y, ano_diag)], as.data.table(P))
  }
  arrow::write_parquet(rbindlist(res), arq_geo)
}
# (a) A sem o ano por último: inclui o multinível, a etapa mais lenta
rodar("A_semano", VARS$A_semano, MOD_A)
message("Sensibilidades concluídas.")
