# 08_avaliacao.R - desempenho (bootstrap), calibração, justiça e investigação de 2022 (D27, D31).
# Uso (da raiz): Rscript ml/08_avaliacao.R <saida>
source("ml/modelos_def.R")
suppressPackageStartupMessages(library(ggplot2))
saida <- commandArgs(TRUE)[1]
dout <- "ml/saidas"; dfig <- "ml/figuras"; dir.create(dfig, showWarnings = FALSE)
NB <- 200
ler_prev <- function(nome) { f <- file.path(DIR_ML(saida), sprintf("previsoes_%s.parquet", nome)); if (file.exists(f)) as.data.table(arrow::read_parquet(f)) }
modelos_de <- function(pr) setdiff(names(pr), c("cns", "cnes", "particao", "ano_diag", "y", "regiao_res", "raca_cor", "faixa_etaria", "regiao_fora", "ano"))
ROT_TESTE <- c(t2019 = "2019 (pré-pandemia)", t2020_21 = "2020-2021 (crise)", t2022_25 = "2022-2025 (principal)")

aval <- function(pr, grupo_col = "particao", ref = "Logística") {
  mods <- modelos_de(pr); if (!ref %in% mods) ref <- mods[1]
  rbindlist(lapply(split(pr, by = grupo_col, keep.by = TRUE, drop = TRUE), function(d)
    cbind(grupo = d[[grupo_col]][1], n = nrow(d), prev = mean(d$y), bootstrap_metricas(d$y, as.list(d[, ..mods]), ref = ref, B = NB))))
}
fmt <- function(t) t[, .(grupo, n, prev = round(prev, 3), modelo, metrica, valor = round(valor, 3),
                         ic = sprintf("%.3f-%.3f", ic_inf, ic_sup), dif_vs_log = sprintf("%+.3f (%.3f a %.3f)", dif_vs_ref, dif_ic_inf, dif_ic_sup))]

# ---------------------------------------------------------------- 1. desempenho principal (A e B) por teste temporal
res <- list()
f_des <- file.path(dout, "desempenho_testes_bootstrap.csv")
if (file.exists(f_des)) { des0 <- fread(f_des); res <- split(des0, by = "conjunto"); message("desempenho: reaproveitado de ", f_des) }   # retomável
for (conj in setdiff( c("A", "B", "A_semano", "B_semano", "B_semFT", "A_dist_p99", "A_sem300", "A_mice"), names(res))) {
  pr <- ler_prev(conj); if (is.null(pr)) { message("sem previsões: ", conj); next }
  t <- aval(pr); t[, conjunto := conj]; res[[conj]] <- t
  message(conj, " ok")
}
des <- rbindlist(res, fill = TRUE)
fwrite(des, file.path(dout, "desempenho_testes_bootstrap.csv"))
larga <- dcast(des[metrica %in% c("auc", "auc_pr", "brier", "cal_int", "cal_slope")], conjunto + grupo + modelo ~ metrica, value.var = "valor")
fwrite(larga, file.path(dout, "desempenho_resumo.csv"))
cat("== Desempenho (valor pontual) por conjunto, teste e modelo\n"); print(larga[, lapply(.SD, function(x) if (is.numeric(x)) round(x, 3) else x)], nrows = 300)

# ---------------------------------------------------------------- 2. curvas de calibração (A, testes)
prA <- ler_prev("A"); modsA <- modelos_de(prA)
cc <- rbindlist(lapply(names(ROT_TESTE), function(g) rbindlist(lapply(modsA, function(m) cbind(teste = ROT_TESTE[[g]], modelo = m,
                 curva_calibracao(prA[particao == g, y], prA[particao == g][[m]]))))))
g <- ggplot(cc, aes(p_media, y_obs, colour = modelo)) + geom_abline(linetype = "dashed", colour = "grey60") + geom_line() + geom_point(size = 1) +
  facet_wrap(~teste) + coord_equal(xlim = c(0, 1), ylim = c(0, 1)) +
  labs(title = "Calibração por teste temporal - modelo A", subtitle = "Decis de risco previsto; linha tracejada = calibração perfeita",
       x = "Probabilidade prevista", y = "Proporção observada > 60 dias", colour = NULL) + theme_minimal(base_size = 10) + theme(legend.position = "top")
ggsave(file.path(dfig, "calibracao_A.png"), g, width = 12, height = 5, dpi = 150, bg = "white")

# ---------------------------------------------------------------- 3. validação geográfica
geo <- ler_prev("geo")
if (!is.null(geo)) {
  tg <- aval(geo, "regiao_fora"); fwrite(tg, file.path(dout, "desempenho_geografico.csv"))
  cat("\n== Validação geográfica (região deixada de fora)\n")
  print(dcast(tg[metrica %in% c("auc", "brier", "cal_int", "cal_slope")], grupo + modelo ~ metrica, value.var = "valor")[, lapply(.SD, function(x) if (is.numeric(x)) round(x, 3) else x)])
}

# ---------------------------------------------------------------- 4. justiça (teste principal 2022-2025, modelo A)
d <- prA[particao == "t2022_25"]; for (v in c("regiao_res", "raca_cor", "faixa_etaria")) set(d, j = v, value = fifelse(is.na(d[[v]]), "Não informado", as.character(d[[v]])))   # split não aceita NA
just <- rbindlist(lapply(c("regiao_res", "raca_cor", "faixa_etaria"), function(v) rbindlist(lapply(split(d, by = v), function(x) {
  if (nrow(x) < 30 || length(unique(x$y)) < 2) return(data.table(variavel = v, grupo = as.character(x[[v]][1]), n = nrow(x), nota = "n insuficiente"))
  rbindlist(lapply(modsA, function(m) data.table(variavel = v, grupo = as.character(x[[v]][1]), n = nrow(x), modelo = m,
    prev_obs = mean(x$y), prev_prevista = mean(x[[m]]), auc = auc_roc(x$y, x[[m]]), brier = brier(x$y, x[[m]]), cal_int = cal_int(x$y, x[[m]]),
    nota = if (nrow(x) < 500) "n pequeno: interpretar com cautela" else "")))
}), fill = TRUE)), fill = TRUE)
just[grupo == "Indígena", nota := "n insuficiente para conclusões (provável sub-registro de raça/cor indígena)"]
fwrite(just, file.path(dout, "justica_t2022_25.csv"))
cat("\n== Justiça (2022-2025): XGBoost e Logística\n"); print(just[modelo %in% c("XGBoost", "Logística") | is.na(modelo), lapply(.SD, function(x) if (is.numeric(x)) round(x, 3) else x)])

# ---------------------------------------------------------------- 5. investigação de 2022
cat("\n== INVESTIGAÇÃO DE 2022\n")
# (a) desempenho por ano do teste
pa <- copy(prA)[, ano := as.character(ano_diag)]
ta <- aval(pa, "ano"); fwrite(ta, file.path(dout, "desempenho_por_ano.csv"))
cat("(a) Por ano:\n"); print(dcast(ta[metrica %in% c("auc", "cal_int", "brier")], grupo + metrica ~ modelo, value.var = "valor")[, lapply(.SD, function(x) if (is.numeric(x)) round(x, 3) else x)])
# (c) só 2023-2025
t23 <- aval(copy(prA[ano_diag >= 2023])[, particao := "t2023_25"]); fwrite(t23, file.path(dout, "desempenho_2023_25.csv"))
cat("(c) Só 2023-2025:\n"); print(dcast(t23[metrica %in% c("auc", "auc_pr", "brier", "cal_int", "cal_slope")], modelo ~ metrica, value.var = "valor")[, lapply(.SD, function(x) if (is.numeric(x)) round(x, 3) else x)])
# (d) recalibração do intercepto no próprio teste (mostra o quanto da perda é só de nível)
recal <- rbindlist(lapply(c("t2019", "t2020_21", "t2022_25"), function(gp) { x <- prA[particao == gp]
  rbindlist(lapply(modsA, function(m) { p <- x[[m]]; a <- cal_int(x$y, p); pr <- plogis(logit(p) + a)
    data.table(teste = gp, modelo = m, auc = auc_roc(x$y, p), brier_original = brier(x$y, p), brier_recalibrado = brier(x$y, pr),
               cal_int_original = a, cal_slope_original = cal_slope(x$y, p), cal_slope_recalibrado = cal_slope(x$y, pr),
               prev_obs = mean(x$y), prev_prevista = mean(p)) })) }))
fwrite(recal, file.path(dout, "recalibracao_intercepto.csv"))
cat("(d) Recalibração do intercepto:\n"); print(recal[, lapply(.SD, function(x) if (is.numeric(x)) round(x, 3) else x)])

# (b) mudança de perfil: diferença padronizada (SMD) entre 2019, 2022 e 2023-2025, e validação adversarial
b <- carregar_base(saida)
b[, periodo := fcase(ano_diag == 2019, "2019", ano_diag == 2022, "2022", ano_diag >= 2023, "2023-2025", default = NA_character_)]
smd_tab <- function(d, g1, g2) {
  x <- d[periodo %in% c(g1, g2)]; z <- x$periodo == g2
  out <- list()
  for (v in c("idade", "dist_km_imp", "volume_ano_anterior")) { a <- x[[v]][!z]; c2 <- x[[v]][z]
    out[[v]] <- data.table(variavel = v, nivel = "", p1 = mean(a), p2 = mean(c2), smd = (mean(c2) - mean(a)) / sqrt((var(a) + var(c2)) / 2)) }
  for (v in c("raca_cor", "estadio", "finalidade", "tipo", "regiao_res", "fora_municipio", "habilitacao", "natureza")) for (l in unique(as.character(x[[v]]))) {
    a <- mean(as.character(x[[v]][!z]) == l); c2 <- mean(as.character(x[[v]][z]) == l)
    out[[paste(v, l)]] <- data.table(variavel = v, nivel = l, p1 = a, p2 = c2, smd = (c2 - a) / sqrt((a * (1 - a) + c2 * (1 - c2)) / 2)) }
  cbind(comparacao = paste(g1, "vs", g2), rbindlist(out))
}
sm <- rbind(smd_tab(b, "2019", "2022"), smd_tab(b, "2022", "2023-2025"), smd_tab(b, "2019", "2023-2025"))
fwrite(sm, file.path(dout, "smd_periodos.csv"))
cat("(b) Maiores diferenças padronizadas (|SMD| > 0,1):\n"); print(sm[abs(smd) > 0.1][order(comparacao, -abs(smd))][, lapply(.SD, function(x) if (is.numeric(x)) round(x, 3) else x)])
cat("Desfecho: % > 60 dias:", paste(b[!is.na(periodo), .(p = round(100 * mean(y), 1)), keyby = periodo][, paste(periodo, p)], collapse = " | "), "\n")
adv <- rbindlist(lapply(list(c("2019", "2022"), c("2022", "2023-2025"), c("2019", "2023-2025")), function(pp) {
  x <- b[periodo %in% pp]; x[, alvo := as.integer(periodo == pp[2])]
  X <- matriz(x, setdiff(VARS$A, c("ano", "mes")), "km")
  set.seed(SEED); f <- sample(rep(1:5, length.out = nrow(x))); p <- numeric(nrow(x))
  for (k in 1:5) { m <- xgboost::xgboost(data = X[f != k, ], label = x$alvo[f != k], nrounds = 200, max_depth = 4, eta = 0.1, objective = "binary:logistic", verbose = 0, nthread = 4)
    p[f == k] <- predict(m, X[f == k, ]) }
  m <- xgboost::xgboost(data = X, label = x$alvo, nrounds = 200, max_depth = 4, eta = 0.1, objective = "binary:logistic", verbose = 0, nthread = 4)
  imp <- xgboost::xgb.importance(model = m)[1:5, paste(sprintf("%s (%.2f)", Feature, Gain), collapse = "; ")]
  data.table(comparacao = paste(pp, collapse = " vs "), auc_adversarial = auc_roc(x$alvo, p), principais_variaveis = imp)
}))
fwrite(adv, file.path(dout, "validacao_adversarial.csv"))
cat("Validação adversarial (AUC de um XGBoost que tenta distinguir os períodos; ano/mês excluídos; 0,5 = indistinguíveis):\n"); print(adv)
# relações: logística reajustada em 2022-2025 vs. treino (ORs dos termos categóricos)
f <- formula_glm(VARS$A_semano)
g_tr <- glm(f, data = b[particao == "treino"], family = binomial); g_te <- glm(f, data = b[particao == "t2022_25"], family = binomial)
co <- merge(data.table(termo = names(coef(g_tr)), or_treino = exp(coef(g_tr))), data.table(termo = names(coef(g_te)), or_2022_25 = exp(coef(g_te))), by = "termo")
co <- co[!grepl("ns\\(|Intercept|uf_res|mes", termo)][, razao := or_2022_25 / or_treino]
fwrite(co, file.path(dout, "or_treino_vs_2022_25.csv"))
cat("ORs (logística sem ano) treino vs. 2022-2025, termos categóricos/escala:\n"); print(co[, lapply(.SD, function(x) if (is.numeric(x)) round(x, 2) else x)])
