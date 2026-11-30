# 06_modelos.R - ajuste de hiperparâmetros (CV 5 folds agrupada por CNES, só no treino 2009-2018), treino final e
# previsões nos testes temporais, para os modelos A e B. Retomável: cada modelo é salvo em <saida>/ml/modelos.
# Uso (da raiz): Rscript ml/06_modelos.R <saida>
source("ml/funcoes_ml.R")
saida <- commandArgs(TRUE)[1]
dm <- file.path(DIR_ML(saida), "modelos"); dir.create(dm, showWarnings = FALSE, recursive = TRUE)
b <- carregar_base(saida); tr <- b[particao == "treino"]; tr[, fold := folds_por_cnes(tr)]
cat(sprintf("Treino: %s pacientes, %d CNES; folds (n): %s\n", br(nrow(tr)), uniqueN(tr$cnes), paste(tr[, .N, keyby = fold]$N, collapse = "/")))
cron <- function(nome, expr) { t0 <- Sys.time(); r <- force(expr); message(sprintf("  %s: %.1f min", nome, as.numeric(difftime(Sys.time(), t0, units = "mins")))); r }
cache <- function(nome, expr) { f <- file.path(dm, paste0(nome, ".rds")); if (file.exists(f)) return(readRDS(f)); r <- cron(nome, expr); saveRDS(r, f); r }

# ---------------------------------------------------------------- 1. hiperparâmetros (conjunto A)
# XGBoost: grade aleatória + nº de árvores por early stopping na CV agrupada
xgb_tune <- cache("tune_xgb_A", {
  X <- matriz(tr, VARS$A, "km"); dtr <- xgboost::xgb.DMatrix(X, label = tr$y)
  folds <- lapply(1:5, function(k) which(tr$fold == k))
  set.seed(SEED)
  grade <- data.table(max_depth = sample(3:8, 12, TRUE), min_child_weight = sample(c(1, 5, 20, 50), 12, TRUE),
                      subsample = runif(12, .6, 1), colsample_bytree = runif(12, .5, 1), eta = 0.05)
  res <- rbindlist(lapply(seq_len(nrow(grade)), function(i) {
    p <- c(as.list(grade[i]), objective = "binary:logistic", eval_metric = "auc", nthread = 4)
    cv <- xgboost::xgb.cv(params = p, data = dtr, nrounds = 2000, folds = folds, early_stopping_rounds = 50, verbose = 0)
    cbind(grade[i], nrounds = cv$best_iteration, auc_cv = max(cv$evaluation_log$test_auc_mean))
  }))
  res[order(-auc_cv)]
})
cat("XGBoost - melhores configurações (AUC CV agrupada):\n"); print(head(xgb_tune, 3))

rf_tune <- cache("tune_rf_A", {
  d <- tr[, .(y = factor(y), idade, raca_cor, estadio, finalidade, tipo, uf_res, regiao_res, fora_municipio, dist_km_imp,
              habilitacao, natureza, volume_ano_anterior, ano, mes)]
  grade <- CJ(mtry = c(2, 4, 6), min.node.size = c(20, 100))
  rbindlist(lapply(seq_len(nrow(grade)), function(i) {
    p_oof <- numeric(nrow(d))
    for (k in 1:5) {
      m <- ranger::ranger(y ~ ., data = d[tr$fold != k], num.trees = 300, mtry = grade$mtry[i], min.node.size = grade$min.node.size[i],
                          probability = TRUE, respect.unordered.factors = "order", num.threads = 4, seed = SEED)
      p_oof[tr$fold == k] <- predict(m, d[tr$fold == k])$predictions[, "1"]
    }
    cbind(grade[i], auc_cv = auc_roc(tr$y, p_oof))
  }))[order(-auc_cv)]
})
cat("Random Forest - grade:\n"); print(rf_tune)

# MLP (nnet): entradas em escala log e padronizadas com média/DP do treino de cada fold (D27, D32)
padroniza <- function(Xtr, Xte = NULL) {
  mu <- colMeans(Xtr); s <- apply(Xtr, 2, sd); s[s == 0 | is.na(s)] <- 1
  list(tr = sweep(sweep(Xtr, 2, mu), 2, s, "/"), te = if (!is.null(Xte)) sweep(sweep(Xte, 2, mu), 2, s, "/"), mu = mu, s = s)
}
mlp_tune <- cache("tune_mlp_A", {
  set.seed(SEED); sub <- tr[sample(.N, min(.N, 50000))]          # ajuste em subamostra do treino, por tempo
  X <- matriz(sub, VARS$A, "log"); grade <- CJ(size = c(5, 15), decay = c(0.01, 0.1))
  rbindlist(lapply(seq_len(nrow(grade)), function(i) {
    p_oof <- numeric(nrow(sub))
    for (k in 1:5) {
      z <- padroniza(X[sub$fold != k, ], X[sub$fold == k, ])
      set.seed(SEED); m <- nnet::nnet(z$tr, sub$y[sub$fold != k], size = grade$size[i], decay = grade$decay[i], entropy = TRUE,
                                      maxit = 200, MaxNWts = 20000, trace = FALSE)
      p_oof[sub$fold == k] <- predict(m, z$te)[, 1]
    }
    cbind(grade[i], auc_cv = auc_roc(sub$y, p_oof))
  }))[order(-auc_cv)]
})
cat("MLP - grade:\n"); print(mlp_tune)

# SVM RBF: amostra estratificada de 30 mil do treino; C ajustado por CV agrupada em subamostra de 10 mil; sigma por sigest
set.seed(SEED)
amostra_svm <- tr[, .SD[sample(.N, round(30000 * .N / nrow(tr)))], by = y]
svm_tune <- cache("tune_svm_A", {
  set.seed(SEED); sub <- amostra_svm[sample(.N, 10000)]
  X <- matriz(sub, VARS$A, "log"); sig <- kernlab::sigest(X, scaled = TRUE)[2]
  rbindlist(lapply(c(0.5, 2, 8), function(C) {
    p_oof <- numeric(nrow(sub))
    for (k in 1:5) {
      m <- kernlab::ksvm(X[sub$fold != k, ], factor(sub$y[sub$fold != k]), kernel = "rbfdot", kpar = list(sigma = sig), C = C, prob.model = TRUE)
      p_oof[sub$fold == k] <- kernlab::predict(m, X[sub$fold == k, ], type = "probabilities")[, "1"]
    }
    data.table(C = C, sigma = sig, auc_cv = auc_roc(sub$y, p_oof))
  }))[order(-auc_cv)]
})
cat("SVM - grade:\n"); print(svm_tune)

# ---------------------------------------------------------------- 2. treino final e previsões
ajustar <- function(conj, modelos = c("Logística", "Multinível", "Random Forest", "XGBoost", "SVM", "MLP"), dados_tr = tr, sufixo = "") {
  vars <- VARS[[conj]]; tem_cnes <- "habilitacao" %in% vars
  out <- list()
  if ("Logística" %in% modelos) out[["Logística"]] <- cache(paste0("glm_", conj, sufixo), glm(formula_glm(vars), data = dados_tr, family = binomial))
  if ("Multinível" %in% modelos && tem_cnes) out[["Multinível"]] <- cache(paste0("glmer_", conj, sufixo), {
    ajustar_glmer(update(formula_glm(vars), . ~ . + (1 | cnes)), dados_tr)
  })
  if ("Random Forest" %in% modelos) out[["Random Forest"]] <- cache(paste0("rf_", conj, sufixo), {
    cols <- c(idade = "idade", raca_cor = "raca_cor", estadio = "estadio", finalidade = "finalidade", tipo = "tipo", uf_res = "uf_res",
              regiao_res = "regiao_res", fora_municipio = "fora_municipio", dist = "dist_km_imp", habilitacao = "habilitacao",
              natureza = "natureza", volume = "volume_ano_anterior", ano = "ano", mes = "mes")[vars]
    d <- dados_tr[, c("y", cols), with = FALSE][, y := factor(y)]
    list(m = ranger::ranger(y ~ ., data = d, num.trees = 500, mtry = min(rf_tune$mtry[1], length(cols)), min.node.size = rf_tune$min.node.size[1],
                            probability = TRUE, respect.unordered.factors = "order", importance = "permutation", num.threads = 4, seed = SEED), cols = cols)
  })
  if ("XGBoost" %in% modelos) out[["XGBoost"]] <- cache(paste0("xgb_", conj, sufixo), {
    X <- matriz(dados_tr, vars, "km"); p <- xgb_tune[1]
    if (conj != "A" || sufixo != "") {   # outros conjuntos: mesmos hiperparâmetros, nº de árvores reajustado por CV agrupada
      cv <- xgboost::xgb.cv(params = list(max_depth = p$max_depth, min_child_weight = p$min_child_weight, subsample = p$subsample,
                                          colsample_bytree = p$colsample_bytree, eta = p$eta, objective = "binary:logistic", eval_metric = "auc", nthread = 4),
                            data = xgboost::xgb.DMatrix(X, label = dados_tr$y), nrounds = 2000,
                            folds = lapply(1:5, function(k) which(dados_tr$fold == k)), early_stopping_rounds = 50, verbose = 0)
      p$nrounds <- cv$best_iteration
    }
    set.seed(SEED)
    list(m = xgboost::xgb.train(params = list(max_depth = p$max_depth, min_child_weight = p$min_child_weight, subsample = p$subsample,
                                              colsample_bytree = p$colsample_bytree, eta = p$eta, objective = "binary:logistic", nthread = 4),
                                data = xgboost::xgb.DMatrix(X, label = dados_tr$y), nrounds = p$nrounds, verbose = 0), vars = vars, nrounds = p$nrounds)
  })
  if ("SVM" %in% modelos) out[["SVM"]] <- cache(paste0("svm_", conj, sufixo), {
    a <- dados_tr[cns %in% amostra_svm$cns]
    X <- matriz(a, vars, "log"); sig <- kernlab::sigest(X, scaled = TRUE)[2]
    list(m = kernlab::ksvm(X, factor(a$y), kernel = "rbfdot", kpar = list(sigma = sig), C = svm_tune$C[1], prob.model = TRUE), vars = vars, n = nrow(a))
  })
  if ("MLP" %in% modelos) out[["MLP"]] <- cache(paste0("mlp_", conj, sufixo), {
    X <- matriz(dados_tr, vars, "log"); z <- padroniza(X)
    set.seed(SEED)
    list(m = nnet::nnet(z$tr, dados_tr$y, size = mlp_tune$size[1], decay = mlp_tune$decay[1], entropy = TRUE, maxit = 300, MaxNWts = 20000, trace = FALSE),
         mu = z$mu, s = z$s, vars = vars)
  })
  out
}
prever <- function(mods, d, conj) {
  vars <- VARS[[conj]]; P <- list()
  for (k in names(mods)) {
    m <- mods[[k]]
    P[[k]] <- switch(k,
      "Logística" = predict(m, d, type = "response"),
      "Multinível" = predict(m, d, type = "response", allow.new.levels = TRUE),
      "Random Forest" = predict(m$m, d[, m$cols, with = FALSE], num.threads = 4)$predictions[, "1"],
      "XGBoost" = predict(m$m, xgboost::xgb.DMatrix(matriz(d, vars, "km"))),
      "SVM" = kernlab::predict(m$m, matriz(d, vars, "log"), type = "probabilities")[, "1"],
      "MLP" = { X <- matriz(d, vars, "log"); predict(m$m, sweep(sweep(X, 2, m$mu), 2, m$s, "/"))[, 1] })
  }
  as.data.table(lapply(P, as.numeric))
}

te <- b[particao != "treino"]
for (conj in c("A", "B")) {
  mods <- ajustar(conj, if (conj == "A") c("Logística", "Multinível", "Random Forest", "XGBoost", "SVM", "MLP") else c("Logística", "Random Forest", "XGBoost", "SVM", "MLP"))
  arq <- file.path(DIR_ML(saida), sprintf("previsoes_%s.parquet", conj))
  if (!file.exists(arq)) {
    P <- cron(paste("previsões", conj), prever(mods, te, conj))
    arrow::write_parquet(cbind(te[, .(cns, cnes, particao, ano_diag, y, regiao_res, raca_cor, faixa_etaria)], P), arq)
  }
  pr <- as.data.table(arrow::read_parquet(arq))
  cat(sprintf("\n== Conjunto %s - AUC por teste\n", conj))
  print(pr[, lapply(.SD, function(p) round(auc_roc(y, p), 3)), by = particao, .SDcols = names(mods)])
}
