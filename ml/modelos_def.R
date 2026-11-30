# modelos_def.R - ajuste e previsão dos modelos com os hiperparâmetros escolhidos em 06_modelos.R (cache em <saida>/ml/modelos).
# Usado pelas sensibilidades, validação geográfica, SHAP etc. Mesma lógica de 06_modelos.R.
source("ml/funcoes_ml.R")
preparar_modelos <- function(saida) {
  dm <- file.path(DIR_ML(saida), "modelos")
  e <- new.env()
  e$dm <- dm
  e$xgb_tune <- readRDS(file.path(dm, "tune_xgb_A.rds")); e$rf_tune <- readRDS(file.path(dm, "tune_rf_A.rds"))
  e$mlp_tune <- readRDS(file.path(dm, "tune_mlp_A.rds")); e$svm_tune <- readRDS(file.path(dm, "tune_svm_A.rds"))
  e
}
padroniza <- function(Xtr, Xte = NULL) {
  mu <- colMeans(Xtr); s <- apply(Xtr, 2, sd); s[s == 0 | is.na(s)] <- 1
  list(tr = sweep(sweep(Xtr, 2, mu), 2, s, "/"), te = if (!is.null(Xte)) sweep(sweep(Xte, 2, mu), 2, s, "/"), mu = mu, s = s)
}
COLS_RF <- c(idade = "idade", raca_cor = "raca_cor", estadio = "estadio", finalidade = "finalidade", tipo = "tipo", uf_res = "uf_res",
             regiao_res = "regiao_res", fora_municipio = "fora_municipio", dist = "dist_km_imp", habilitacao = "habilitacao",
             natureza = "natureza", volume = "volume_ano_anterior", ano = "ano", mes = "mes")

# vars: vetor de variáveis lógicas (ver VARS); nome: rótulo do cache (NULL = sem cache)
ajustar_mod <- function(E, modelo, vars, dados_tr, nome = NULL, folds_cv = TRUE) {
  f_cache <- if (!is.null(nome)) file.path(E$dm, paste0(nome, ".rds"))
  if (!is.null(f_cache) && file.exists(f_cache)) return(readRDS(f_cache))
  t0 <- Sys.time()
  m <- switch(modelo,
    "Logística" = glm(formula_glm(vars), data = dados_tr, family = binomial),
    "Multinível" = ajustar_glmer(update(formula_glm(vars), . ~ . + (1 | cnes)), dados_tr),
    "Random Forest" = { cols <- COLS_RF[vars]; d <- dados_tr[, c("y", cols), with = FALSE][, y := factor(y)]
      list(m = ranger::ranger(y ~ ., data = d, num.trees = 500, mtry = min(E$rf_tune$mtry[1], length(cols)), min.node.size = E$rf_tune$min.node.size[1],
                              probability = TRUE, respect.unordered.factors = "order", num.threads = 4, seed = SEED), cols = cols) },
    "XGBoost" = { X <- matriz(dados_tr, vars, "km"); p <- E$xgb_tune[1]
      prm <- list(max_depth = p$max_depth, min_child_weight = p$min_child_weight, subsample = p$subsample, colsample_bytree = p$colsample_bytree,
                  eta = p$eta, objective = "binary:logistic", nthread = 4)
      nr <- p$nrounds
      if (folds_cv && "fold" %in% names(dados_tr)) {
        cv <- xgboost::xgb.cv(params = c(prm, eval_metric = "auc"), data = xgboost::xgb.DMatrix(X, label = dados_tr$y), nrounds = 2000,
                              folds = lapply(sort(unique(dados_tr$fold)), function(k) which(dados_tr$fold == k)), early_stopping_rounds = 50, verbose = 0)
        nr <- cv$best_iteration
      }
      set.seed(SEED)
      list(m = xgboost::xgb.train(params = prm, data = xgboost::xgb.DMatrix(X, label = dados_tr$y), nrounds = nr, verbose = 0), vars = vars, nrounds = nr) },
    "SVM" = { set.seed(SEED); a <- dados_tr[, .SD[sample(.N, min(.N, round(30000 * .N / nrow(dados_tr))))], by = y]
      X <- matriz(a, vars, "log"); sig <- kernlab::sigest(X, scaled = TRUE)[2]
      list(m = kernlab::ksvm(X, factor(a$y), kernel = "rbfdot", kpar = list(sigma = sig), C = E$svm_tune$C[1], prob.model = TRUE), vars = vars) },
    "MLP" = { X <- matriz(dados_tr, vars, "log"); z <- padroniza(X); set.seed(SEED)
      list(m = nnet::nnet(z$tr, dados_tr$y, size = E$mlp_tune$size[1], decay = E$mlp_tune$decay[1], entropy = TRUE, maxit = 300, MaxNWts = 20000, trace = FALSE),
           mu = z$mu, s = z$s, vars = vars) })
  message(sprintf("    %s (%s): %.1f min", modelo, if (is.null(nome)) "-" else nome, as.numeric(difftime(Sys.time(), t0, units = "mins"))))
  if (!is.null(f_cache)) saveRDS(m, f_cache)
  m
}
prever_mod <- function(m, modelo, d, vars) {
  as.numeric(switch(modelo,
    "Logística" = predict(m, d, type = "response"),
    "Multinível" = predict(m, d, type = "response", allow.new.levels = TRUE),
    "Random Forest" = predict(m$m, d[, m$cols, with = FALSE], num.threads = 4)$predictions[, "1"],
    "XGBoost" = predict(m$m, xgboost::xgb.DMatrix(matriz(d, vars, "km"))),
    "SVM" = kernlab::predict(m$m, matriz(d, vars, "log"), type = "probabilities")[, "1"],
    "MLP" = { X <- matriz(d, vars, "log"); predict(m$m, sweep(sweep(X, 2, m$mu), 2, m$s, "/"))[, 1] }))
}
