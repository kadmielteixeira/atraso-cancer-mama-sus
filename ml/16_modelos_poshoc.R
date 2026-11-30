# 16_modelos_poshoc.R - Parte 3 (PÓS-HOC; D38): modelos com as novas variáveis, exatamente como em ml/PREREGISTRO_POSHOC.md.
# Roda UMA vez: ajusta no treino, grava previsões e só então avalia (bootstrap pareado B = 200, em paralelo).
# Etapas idempotentes (cache de modelos em <saida>/ml/modelos/poshoc_*.rds; previsões em <saida>/ml/previsoes_poshoc.parquet).
# Uso (da raiz): Rscript ml/16_modelos_poshoc.R <saida>
source("ml/modelos_def.R")
suppressPackageStartupMessages({ library(ggplot2); library(shapviz) })
saida <- commandArgs(TRUE)[1]
E <- preparar_modelos(saida); dout <- "ml/saidas"; dfig <- "ml/figuras"; dpo <- file.path(DIR_ML(saida), "poshoc")
NW <- max(1L, parallel::detectCores() - 1L)

# ------------------------------------------------------------------ base + novas variáveis
b <- carregar_base(saida)
for (bl in c("paciente", "servico_carga", "servico_onc", "taxa_hosp", "territorio", "taxa_rs")) {
  x <- as.data.table(arrow::read_parquet(file.path(dpo, paste0(bl, ".parquet")))); x[, intersect(names(x), c("n3", "n12", "n_hist_hosp", "n_hist_rs", "regsaud")) := NULL]
  b <- merge(b, x, by = "cns", all.x = TRUE, sort = FALSE)
}
stopifnot(nrow(b) == 259421L)
# faltantes: mediana do treino (+ indicador se > 0,1%) - pré-registro
NOVAS_NUM <- c("carga", "n_onc", "pac_por_onc", "taxa_hosp", "pop_mun", "dist_prox", "n_estab_rs", "idhm", "taxa_rs")
falt <- b[, lapply(.SD, function(x) mean(is.na(x))), .SDcols = NOVAS_NUM]; print(round(100 * falt, 3))
IND_FALTA <- character()
for (v in NOVAS_NUM) { m <- median(b[particao == "treino"][[v]], na.rm = TRUE)
  if (falt[[v]] > 0.001) { nm <- paste0(v, "_falta"); set(b, j = nm, value = as.integer(is.na(b[[v]]))); IND_FALTA <- c(IND_FALTA, nm) }
  set(b, i = which(is.na(b[[v]])), j = v, value = m) }
# escalas dos modelos lineares (pré-registro; carga em log1p porque há carga = 0 - ver Desvios)
b[, `:=`(l_carga = log1p(carga), l_n_onc = log1p(n_onc), l_pac_onc = log1p(pac_por_onc), lg_taxa_hosp = logit(taxa_hosp),
         l_pop = log(pop_mun), l_dist_prox = log1p(dist_prox), l_n_estab_rs = log1p(n_estab_rs), lg_taxa_rs = logit(taxa_rs))]
tr <- b[particao == "treino"]; tr[, fold := folds_por_cnes(tr)]; te <- b[particao != "treino"]

# blocos (termos lineares | colunas brutas para o XGBoost)
BL <- list(
  paciente = list(lin = "her2", xgb = "her2"),
  servico = list(lin = c("l_carga", "carga_sem_hist", "janela_incompleta", "l_n_onc", "l_pac_onc", "sem_onc"),
                 xgb = c("carga", "carga_sem_hist", "janela_incompleta", "n_onc", "pac_por_onc", "sem_onc")),
  territorio = list(lin = c("l_pop", "l_dist_prox", "l_n_estab_rs", "idhm"), xgb = c("pop_mun", "dist_prox", "n_estab_rs", "idhm")),
  taxa_hosp = list(lin = c("lg_taxa_hosp", "hosp_sem_hist"), xgb = c("taxa_hosp", "hosp_sem_hist")),
  taxa_rs = list(lin = c("lg_taxa_rs", "rs_sem_hist"), xgb = c("taxa_rs", "rs_sem_hist")))
ind_de <- function(bls) intersect(IND_FALTA, paste0(unlist(lapply(bls, function(k) BL[[k]]$xgb)), "_falta"))
ETAPAS <- list(   # nome = list(conjunto base, blocos)
  A0 = list("A", character()), A1 = list("A", "paciente"), A2 = list("A", c("paciente", "servico")),
  A3 = list("A", c("paciente", "servico", "territorio")), A4 = list("A", c("paciente", "servico", "territorio", "taxa_hosp")),
  B0 = list("B", character()), B1 = list("B", "territorio"), B2 = list("B", c("territorio", "taxa_rs")))
ROT_ETAPA <- c(A0 = "A original", A1 = "A + paciente (HER2)", A2 = "A + paciente + serviço", A3 = "A + novas (+ território)",
               A4 = "A+ (+ taxa histórica do hospital)", B0 = "B original", B1 = "B + território", B2 = "B+ (+ taxa da região de saúde)")
f_lin <- function(e) { s <- ETAPAS[[e]]; ex <- c(unlist(lapply(s[[2]], function(k) BL[[k]]$lin)), ind_de(s[[2]]))
  f <- formula_glm(VARS[[s[[1]]]]); if (length(ex)) update(f, as.formula(paste(". ~ . +", paste(ex, collapse = " + ")))) else f }
X_xgb <- function(d, e) { s <- ETAPAS[[e]]; ex <- c(unlist(lapply(s[[2]], function(k) BL[[k]]$xgb)), ind_de(s[[2]]))
  X <- matriz(d, VARS[[s[[1]]]], "km"); if (length(ex)) cbind(X, as.matrix(d[, ..ex])) else X }

# ------------------------------------------------------------------ ajuste (cache)
cache <- function(nome, expr) { f <- file.path(E$dm, paste0("poshoc_", nome, ".rds")); if (file.exists(f)) return(readRDS(f))
  t0 <- Sys.time(); m <- expr; saveRDS(m, f); message(sprintf("  %s: %.1f min", nome, as.numeric(difftime(Sys.time(), t0, units = "mins")))); m }
glmer0 <- function(f, d) lme4::glmer(f, data = d, family = binomial, nAGQ = 0, control = lme4::glmerControl(optimizer = "bobyqa"))
xgb_fit <- function(e) { X <- X_xgb(tr, e); p <- E$xgb_tune[1]; dm <- xgboost::xgb.DMatrix(X, label = tr$y)
  prm <- list(max_depth = p$max_depth, min_child_weight = p$min_child_weight, subsample = p$subsample, colsample_bytree = p$colsample_bytree,
              eta = p$eta, objective = "binary:logistic", nthread = parallel::detectCores())
  set.seed(SEED)
  cv <- xgboost::xgb.cv(params = c(prm, eval_metric = "auc"), data = dm, nrounds = 2000, folds = lapply(1:5, function(k) which(tr$fold == k)),
                        early_stopping_rounds = 50, verbose = 0)
  set.seed(SEED); list(m = xgboost::xgb.train(params = prm, data = dm, nrounds = cv$best_iteration, verbose = 0), nrounds = cv$best_iteration, cols = colnames(X)) }
M <- list()
for (e in names(ETAPAS)) {
  M[[paste0(e, "_glm")]] <- cache(paste0(e, "_glm"), glm(f_lin(e), data = tr, family = binomial))
  if (startsWith(e, "A")) M[[paste0(e, "_mult")]] <- cache(paste0(e, "_mult"), glmer0(update(f_lin(e), . ~ . + (1 | cnes)), tr))
  M[[paste0(e, "_xgb")]] <- cache(paste0(e, "_xgb"), xgb_fit(e))
}
nulo <- cache("nulo_mult", glmer0(y ~ 1 + (1 | cnes), tr))

# ------------------------------------------------------------------ previsões (gravadas antes de qualquer avaliação)
arq_prev <- file.path(DIR_ML(saida), "previsoes_poshoc.parquet")
if (!file.exists(arq_prev)) {
  P <- lapply(names(M), function(k) { e <- sub("_.*", "", k); m <- M[[k]]
    if (endsWith(k, "_glm")) predict(m, te, type = "response") else if (endsWith(k, "_mult")) predict(m, te, type = "response", allow.new.levels = TRUE)
    else predict(m$m, xgboost::xgb.DMatrix(X_xgb(te, e))) })
  names(P) <- names(M)
  arrow::write_parquet(cbind(te[, .(cns, cnes, particao, ano_diag, y)], as.data.table(P)), arq_prev)
}
pr <- as.data.table(arrow::read_parquet(arq_prev))

# ------------------------------------------------------------------ avaliação: bootstrap pareado (B = 200) em paralelo
mods <- names(M)
pares <- rbindlist(lapply(mods, function(k) { e <- sub("_.*", "", k); alg <- sub(".*_", "", k); o <- paste0(substr(e, 1, 1), "0_", alg)
  i <- match(e, names(ETAPAS)); ant <- if (i > 1 && substr(names(ETAPAS)[i - 1], 1, 1) == substr(e, 1, 1)) paste0(names(ETAPAS)[i - 1], "_", alg) else NA
  data.table(modelo = k, original = if (k == o) NA else o, anterior = if (!is.na(ant) && ant %in% mods) ant else NA) }))
arq_boot <- file.path(dout, "poshoc_desempenho_bootstrap.csv")
if (!file.exists(arq_boot)) {
  future::plan(future::multisession, workers = NW)
  res <- rbindlist(lapply(c("t2019", "t2020_21", "t2022_25"), function(g) {
    d <- pr[particao == g]; y <- d$y; Pm <- as.matrix(d[, ..mods]); n <- length(y)
    pont <- apply(Pm, 2, function(p) c(auc = auc_roc(y, p), brier = brier(y, p), cal_int = cal_int(y, p), cal_slope = cal_slope(y, p)))
    set.seed(SEED); idxs <- replicate(200, sample.int(n, n, TRUE), simplify = FALSE)
    bs <- future.apply::future_lapply(idxs, function(i) apply(Pm[i, , drop = FALSE], 2, function(p) c(auc = auc_roc(y[i], p), brier = brier(y[i], p))),
                                      future.seed = TRUE, future.globals = list(Pm = Pm, y = y, auc_roc = auc_roc, brier = brier))
    arr <- simplify2array(bs)   # métrica x modelo x B
    rbindlist(lapply(mods, function(k) { pa <- pares[modelo == k]
      dif <- function(ref, met) if (is.na(ref)) c(NA, NA, NA) else { v <- arr[met, k, ] - arr[met, ref, ]; c(pont[met, k] - pont[met, ref], quantile(v, c(.025, .975))) }
      da <- dif(pa$original, "auc"); db <- dif(pa$original, "brier"); sa <- dif(pa$anterior, "auc"); sb <- dif(pa$anterior, "brier")
      data.table(teste = g, n = n, modelo = k, etapa = sub("_.*", "", k), algoritmo = sub(".*_", "", k),
                 auc = pont["auc", k], auc_ic_inf = quantile(arr["auc", k, ], .025), auc_ic_sup = quantile(arr["auc", k, ], .975),
                 brier = pont["brier", k], cal_int = pont["cal_int", k], cal_slope = pont["cal_slope", k],
                 d_auc_vs_original = da[1], d_auc_vs_original_ic = sprintf("%.3f a %.3f", da[2], da[3]),
                 d_brier_vs_original = db[1], d_brier_vs_original_ic = sprintf("%.4f a %.4f", db[2], db[3]),
                 d_auc_vs_anterior = sa[1], d_auc_vs_anterior_ic = sprintf("%.3f a %.3f", sa[2], sa[3]),
                 d_brier_vs_anterior = sb[1], d_brier_vs_anterior_ic = sprintf("%.4f a %.4f", sb[2], sb[3])) }))
  }))
  future::plan(future::sequential)
  fwrite(res, arq_boot)
}
res <- fread(arq_boot)
cat("== Desempenho pós-hoc (AUC; Δ vs. original e vs. etapa anterior, com IC 95% bootstrap B = 200)\n")
print(res[, .(teste, etapa = ROT_ETAPA[etapa], algoritmo, auc = round(auc, 3), brier = round(brier, 4), cal_int = round(cal_int, 3),
              d_auc_orig = round(d_auc_vs_original, 3), d_auc_vs_original_ic, d_auc_ant = round(d_auc_vs_anterior, 3), d_auc_vs_anterior_ic,
              d_brier_ant = round(d_brier_vs_anterior, 4))], nrows = 200)

# ------------------------------------------------------------------ variância entre hospitais explicada por bloco (multinível)
v0 <- as.numeric(lme4::VarCorr(nulo)$cnes)
vb <- rbindlist(lapply(grep("^A[0-4]_mult$", names(M), value = TRUE), function(k) { v <- as.numeric(lme4::VarCorr(M[[k]])$cnes)
  data.table(etapa = sub("_mult", "", k), rotulo = ROT_ETAPA[sub("_mult", "", k)], var_cnes = v, prop_explicada_vs_nulo = 1 - v / v0,
             icc = v / (v + pi^2 / 3), mor = exp(sqrt(2 * v) * qnorm(.75))) }))
vb <- rbind(data.table(etapa = "nulo", rotulo = "Nulo (só CNES)", var_cnes = v0, prop_explicada_vs_nulo = 0, icc = v0 / (v0 + pi^2 / 3), mor = exp(sqrt(2 * v0) * qnorm(.75))), vb)
vb[, prop_adicional_bloco := prop_explicada_vs_nulo - shift(prop_explicada_vs_nulo)]
fwrite(vb, file.path(dout, "poshoc_variancia_hospital.csv")); cat("\n== Variância entre hospitais (multinível nAGQ = 0)\n"); print(vb[, lapply(.SD, function(x) if (is.numeric(x)) round(x, 3) else x)])

# ORs dos novos termos (logística e multinível A+novas / A+; logística B+)
or_t <- function(m, nome) { cf <- coef(summary(m)); t <- intersect(rownames(cf), c(unlist(lapply(BL, `[[`, "lin")), IND_FALTA))
  data.table(modelo = nome, termo = t, or = exp(cf[t, 1]), ic_inf = exp(cf[t, 1] - 1.96 * cf[t, 2]), ic_sup = exp(cf[t, 1] + 1.96 * cf[t, 2])) }
ors <- rbind(or_t(M$A3_glm, "A+novas logística"), or_t(M$A3_mult, "A+novas multinível"), or_t(M$A4_glm, "A+ logística"), or_t(M$A4_mult, "A+ multinível"),
             or_t(M$B1_glm, "B+território logística"), or_t(M$B2_glm, "B+ logística"))
fwrite(ors, file.path(dout, "poshoc_or_novas.csv")); cat("\n== ORs das novas variáveis (por unidade da escala do modelo)\n"); print(ors[, lapply(.SD, function(x) if (is.numeric(x)) round(x, 3) else x)], nrows = 100)

# ------------------------------------------------------------------ SHAP do XGBoost A + novas (sem taxa histórica)
set.seed(SEED); amostra <- tr[sample(.N, 20000)]
xa <- M$A3_xgb; X <- X_xgb(amostra, "A3")
grupo_col <- function(cn) { v <- c("raca_cor", "estadio", "finalidade", "tipo", "uf_res", "regiao_res", "habilitacao", "natureza", "mes")
  out <- cn; for (g in v) out[startsWith(cn, g)] <- g; out[cn == "dist_km_imp"] <- "distancia_km"; out[cn == "volume_ano_anterior"] <- "volume"; out }
colapsar <- split(colnames(X), grupo_col(colnames(X)))
XO <- data.frame(idade = amostra$idade, raca_cor = amostra$raca_cor, estadio = amostra$estadio, finalidade = amostra$finalidade, tipo = amostra$tipo,
                 uf_res = amostra$uf_res, regiao_res = amostra$regiao_res, fora_municipio = amostra$fora_municipio, distancia_km = amostra$dist_km_imp,
                 habilitacao = amostra$habilitacao, natureza = amostra$natureza, volume = amostra$volume_ano_anterior, ano = amostra$ano, mes = amostra$mes)
ex <- setdiff(colnames(X), unlist(colapsar[lengths(colapsar) > 1 | names(colapsar) %in% names(XO)]))
for (cc in setdiff(names(colapsar), names(XO))) XO[[cc]] <- amostra[[cc]]
sv <- shapviz(xa$m, X_pred = X, X = XO[, names(colapsar)], collapse = colapsar)
imp <- sort(colMeans(abs(sv$S)), decreasing = TRUE)
ti <- data.table(variavel = names(imp), media_abs_shap = imp)
BLOCO <- c(her2 = "Paciente (novo)", carga = "Serviço (novo)", carga_sem_hist = "Serviço (novo)", janela_incompleta = "Serviço (novo)", n_onc = "Serviço (novo)",
           pac_por_onc = "Serviço (novo)", sem_onc = "Serviço (novo)", pop_mun = "Território (novo)", dist_prox = "Território (novo)", n_estab_rs = "Território (novo)", idhm = "Território (novo)")
ti[, bloco := fifelse(variavel %in% names(BLOCO), BLOCO[variavel], "Original")]
fwrite(ti, file.path(dout, "poshoc_shap_importancia_A_novas.csv")); cat("\n== SHAP XGBoost A + novas\n"); print(ti[, .(variavel, bloco, media_abs_shap = round(media_abs_shap, 4))])
ggsave(file.path(dfig, "poshoc_shap_beeswarm_A_novas.png"), sv_importance(sv, kind = "beeswarm", max_display = 20) +
         labs(title = "SHAP - XGBoost, modelo A + novas variáveis (PÓS-HOC, exploratório)", subtitle = "Amostra de 20 mil do treino 2009-2018; log-odds de início > 60 dias") +
         theme_minimal(base_size = 11), width = 10, height = 8, dpi = 200, bg = "white")
message("16 concluído")
