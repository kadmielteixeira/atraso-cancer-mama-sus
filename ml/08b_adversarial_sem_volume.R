# 08b_adversarial_sem_volume.R - complemento da investigação de 2022: a validação adversarial de 08_avaliacao.R
# foi dominada pelo volume do ano anterior, que identifica estabelecimento x ano (é um "relógio" e não perfil clínico).
# Repete sem volume (e sem ano/mês) para medir a mudança de PERFIL das pacientes e hospitais.
# Uso (da raiz): Rscript ml/08b_adversarial_sem_volume.R <saida>
source("ml/funcoes_ml.R")
saida <- commandArgs(TRUE)[1]
b <- carregar_base(saida)
b[, periodo := fcase(ano_diag == 2019, "2019", ano_diag == 2022, "2022", ano_diag >= 2023, "2023-2025", default = NA_character_)]
adv <- function(pp, vars, rotulo) {
  x <- b[periodo %in% pp]; x[, alvo := as.integer(periodo == pp[2])]
  X <- matriz(x, vars, "km")
  set.seed(SEED); f <- sample(rep(1:5, length.out = nrow(x))); p <- numeric(nrow(x))
  for (k in 1:5) { m <- xgboost::xgboost(data = X[f != k, ], label = x$alvo[f != k], nrounds = 200, max_depth = 4, eta = 0.1, objective = "binary:logistic", verbose = 0, nthread = 4)
    p[f == k] <- predict(m, X[f == k, ]) }
  m <- xgboost::xgboost(data = X, label = x$alvo, nrounds = 200, max_depth = 4, eta = 0.1, objective = "binary:logistic", verbose = 0, nthread = 4)
  data.table(comparacao = paste(pp, collapse = " vs "), conjunto = rotulo, auc_adversarial = auc_roc(x$alvo, p),
             principais_variaveis = xgboost::xgb.importance(model = m)[1:5, paste(sprintf("%s (%.2f)", Feature, Gain), collapse = "; ")])
}
pares <- list(c("2019", "2022"), c("2022", "2023-2025"), c("2019", "2023-2025"))
v1 <- setdiff(VARS$A, c("ano", "mes", "volume"))
v2 <- setdiff(v1, "raca_cor")   # raça: "não informado" quase desaparece após 2022 (mudança de registro)
res <- rbindlist(c(lapply(pares, adv, v1, "sem volume"), lapply(pares, adv, v2, "sem volume e sem raça")))
print(res); fwrite(res, "ml/saidas/validacao_adversarial_sem_volume.csv")
