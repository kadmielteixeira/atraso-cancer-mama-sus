# 06b_paralelo.R - treina, em paralelo ao multinível de 06_modelos.R, os modelos que não dependem dele
# (RF, XGBoost, SVM e MLP do conjunto A; todos do conjunto B) e grava as previsões do conjunto B.
# Usa os MESMOS nomes de cache de 06_modelos.R: o que terminar primeiro é reaproveitado pelo outro processo.
# Uso (da raiz): Rscript ml/06b_paralelo.R <saida>
source("ml/modelos_def.R")
saida <- commandArgs(TRUE)[1]
E <- preparar_modelos(saida)
b <- carregar_base(saida); tr <- b[particao == "treino"]; tr[, fold := folds_por_cnes(tr)]; te <- b[particao != "treino"]
nomes <- c("Logística" = "glm", "Random Forest" = "rf", "XGBoost" = "xgb", "SVM" = "svm", "MLP" = "mlp")
for (k in c("Random Forest", "XGBoost", "SVM", "MLP"))
  ajustar_mod(E, k, VARS$A, tr, paste0(nomes[[k]], "_A"), folds_cv = FALSE)     # A: nº de árvores do ajuste original (como em 06)
P <- list()
for (k in names(nomes)) P[[k]] <- prever_mod(ajustar_mod(E, k, VARS$B, tr, paste0(nomes[[k]], "_B"), folds_cv = TRUE), k, te, VARS$B)
arq <- file.path(DIR_ML(saida), "previsoes_B.parquet")
if (!file.exists(arq)) arrow::write_parquet(cbind(te[, .(cns, cnes, particao, ano_diag, y, regiao_res, raca_cor, faixa_etaria)], as.data.table(P)), arq)
message("06b concluído")
