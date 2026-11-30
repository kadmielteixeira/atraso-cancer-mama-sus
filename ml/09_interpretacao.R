# 09_interpretacao.R - interpretação do modelo A (D27): SHAP do XGBoost (global, dependência, interações),
# estabilidade entre folds, ORs da logística e do multinível, ICC e MOR, comparação SHAP x OR, SHAP com MICE.
# Uso (da raiz): Rscript ml/09_interpretacao.R <saida>
source("ml/modelos_def.R")
suppressPackageStartupMessages({ library(ggplot2); library(shapviz) })
saida <- commandArgs(TRUE)[1]
E <- preparar_modelos(saida); dout <- "ml/saidas"; dfig <- "ml/figuras"; dir.create(dfig, showWarnings = FALSE)
b <- carregar_base(saida); tr <- b[particao == "treino"]; tr[, fold := folds_por_cnes(tr)]
set.seed(SEED); amostra <- tr[sample(.N, 20000)]             # SHAP em amostra de 20 mil do treino
xa <- readRDS(file.path(E$dm, "xgb_A.rds"))
X <- matriz(amostra, VARS$A, "km")
# agrupa colunas one-hot de volta na variável original
grupo_col <- function(cn) { v <- c("raca_cor", "estadio", "finalidade", "tipo", "uf_res", "regiao_res", "habilitacao", "natureza", "mes")
  out <- cn; for (g in v) out[startsWith(cn, g)] <- g; out[cn == "dist_km_imp"] <- "distancia_km"; out[cn == "volume_ano_anterior"] <- "volume"; out }
colapsar <- split(colnames(X), grupo_col(colnames(X)))
# valores das variáveis originais (nomes = grupos colapsados), exigidos pelo shapviz quando há collapse
Xorig <- function(d) data.frame(idade = d$idade, raca_cor = d$raca_cor, estadio = d$estadio, finalidade = d$finalidade, tipo = d$tipo,
  uf_res = d$uf_res, regiao_res = d$regiao_res, fora_municipio = d$fora_municipio, distancia_km = d$dist_km_imp, habilitacao = d$habilitacao,
  natureza = d$natureza, volume = d$volume_ano_anterior, ano = d$ano, mes = d$mes)
XO <- Xorig(amostra)
sv <- shapviz(xa$m, X_pred = X, X = XO, collapse = colapsar)
saveRDS(sv, file.path(E$dm, "shap_A.rds"))

imp <- sort(colMeans(abs(sv$S)), decreasing = TRUE)
ti <- data.table(variavel = names(imp), media_abs_shap = imp); fwrite(ti, file.path(dout, "shap_importancia_A.csv"))
cat("== Importância SHAP (média |SHAP|, escala log-odds)\n"); print(ti[, .(variavel, media_abs_shap = round(media_abs_shap, 4))])

ggsave(file.path(dfig, "shap_beeswarm_A.png"), sv_importance(sv, kind = "beeswarm", max_display = 15) +
         labs(title = "SHAP global - XGBoost, modelo A", subtitle = "Amostra de 20 mil do treino 2009-2018; valores em log-odds de início > 60 dias") +
         theme_minimal(base_size = 10), width = 10, height = 7, dpi = 150, bg = "white")
ggsave(file.path(dfig, "shap_barras_A.png"), sv_importance(sv, kind = "bar", max_display = 15) + theme_minimal(base_size = 10),
       width = 8, height = 6, dpi = 150, bg = "white")
for (v in c("distancia_km", "idade", "ano", "volume")) {
  g <- sv_dependence(sv, v = v, color_var = if (v == "distancia_km") "regiao_res" else "auto") +
    labs(title = sprintf("Dependência SHAP: %s", v)) + theme_minimal(base_size = 10)
  if (v == "distancia_km") g <- g + scale_x_continuous(trans = "log1p", breaks = c(0, 10, 50, 100, 300, 1000, 3000))
  ggsave(file.path(dfig, sprintf("shap_dependencia_%s.png", v)), g, width = 8, height = 5, dpi = 150, bg = "white")
}

# interações (TreeSHAP) em subamostra de 3 mil: fora do município x região, distância x região
set.seed(SEED); i3 <- sample(nrow(X), 3000)
svi <- shapviz(xa$m, X_pred = X[i3, ], X = XO[i3, ], collapse = colapsar, interactions = TRUE)
inter <- sv_interaction(svi, kind = "no")
ti2 <- as.data.table(as.table(inter))[V1 < V2][order(-N)][, .(var1 = V1, var2 = V2, forca_interacao = N)]
fwrite(ti2, file.path(dout, "shap_interacoes_A.csv")); cat("\n== Interações SHAP mais fortes\n"); print(head(ti2, 12))
g <- sv_dependence(svi, v = "fora_municipio", color_var = "regiao_res", interactions = TRUE) +
  labs(title = "Interação SHAP: fora do município x região de residência") + theme_minimal(base_size = 10)
ggsave(file.path(dfig, "shap_interacao_fora_regiao.png"), g, width = 8, height = 5, dpi = 150, bg = "white")
# média do SHAP de 'fora do município' por região (efeito de tratar fora, por região)
fr <- data.table(fora = X[, "fora_municipio"], shap = sv$S[, "fora_municipio"], regiao = as.character(amostra$regiao_res))
tfr <- fr[, .(shap_medio = mean(shap)), keyby = .(regiao, fora)][, dcast(.SD, regiao ~ fora, value.var = "shap_medio")]
setnames(tfr, c("0", "1"), c("shap_dentro", "shap_fora")); tfr[, diferenca := shap_fora - shap_dentro]
fwrite(tfr, file.path(dout, "shap_fora_municipio_por_regiao.csv")); cat("\nSHAP de 'fora do município' por região:\n"); print(tfr)

# estabilidade do SHAP entre folds: XGBoost treinado sem cada fold; SHAP na mesma amostra
est <- rbindlist(lapply(1:5, function(k) {
  m <- ajustar_mod(E, "XGBoost", VARS$A, tr[fold != k], paste0("XGBoost_A_semfold", k), folds_cv = FALSE)
  s <- shapviz(m$m, X_pred = X, X = XO, collapse = colapsar)
  data.table(fold = k, variavel = colnames(s$S), media_abs = colMeans(abs(s$S)))
}))
est[, rank := frank(-media_abs), by = fold]
w <- dcast(est, variavel ~ fold, value.var = "rank")
cors <- cor(as.matrix(w[, -1]), method = "spearman")
cat(sprintf("\n== Estabilidade: correlação de Spearman entre rankings dos folds: mín %.3f, média %.3f\n", min(cors[upper.tri(cors)]), mean(cors[upper.tri(cors)])))
top5 <- est[rank <= 5, .(n_folds_no_top5 = .N), by = variavel][order(-n_folds_no_top5)]; print(top5)
fwrite(est, file.path(dout, "shap_estabilidade_folds.csv"))

# ORs: logística e multinível; efeitos das splines como contrastes (idade 70 vs 50; ano 2018 vs 2009; volume p75 vs p25)
gl <- readRDS(file.path(E$dm, "glm_A.rds")); gm <- readRDS(file.path(E$dm, "glmer_A.rds"))
or_tab <- function(fit, nome) {
  cf <- if (inherits(fit, "glm")) coef(summary(fit)) else coef(summary(fit))
  d <- data.table(termo = rownames(cf), est = cf[, 1], ep = cf[, 2])[!grepl("ns\\(|Intercept", termo)]
  d[, .(modelo = nome, termo, or = exp(est), ic_inf = exp(est - 1.96 * ep), ic_sup = exp(est + 1.96 * ep))]
}
contraste <- function(fit, nome, re = FALSE) {
  base_p <- tr[1][, `:=`(idade = 50, ano = 2014, log_vol = median(tr$log_vol), log_dist = log1p(15))]
  pred <- function(d) as.numeric(if (re) predict(fit, d, re.form = NA, type = "link") else predict(fit, d, type = "link"))
  cs <- list(`idade 70 vs 50` = list(idade = 70), `idade 35 vs 50` = list(idade = 35), `ano 2018 vs 2014` = list(ano = 2018), `ano 2010 vs 2014` = list(ano = 2010),
             `volume p75 vs p50` = list(log_vol = quantile(tr$log_vol, .75)), `volume p25 vs p50` = list(log_vol = quantile(tr$log_vol, .25)),
             `distância 100 vs 15 km` = list(log_dist = log1p(100)), `distância 300 vs 15 km` = list(log_dist = log1p(300)))
  rbindlist(lapply(names(cs), function(k) { d2 <- copy(base_p); for (v in names(cs[[k]])) set(d2, j = v, value = cs[[k]][[v]])
    data.table(modelo = nome, termo = k, or = exp(pred(d2) - pred(base_p))) }))
}
ors <- rbind(or_tab(gl, "Logística"), or_tab(gm, "Multinível"), contraste(gl, "Logística"), contraste(gm, "Multinível", TRUE), fill = TRUE)
fwrite(ors, file.path(dout, "or_logistica_multinivel_A.csv"))
cat("\n== ORs (termos não-UF)\n"); print(ors[!grepl("uf_res|mes", termo), lapply(.SD, function(x) if (is.numeric(x)) round(x, 3) else x)], nrows = 100)

# ICC e MOR do intercepto aleatório por estabelecimento
v <- as.numeric(lme4::VarCorr(gm)$cnes)
icc <- v / (v + pi^2 / 3); mor <- exp(sqrt(2 * v) * qnorm(0.75))
icc_tab <- data.table(variancia_cnes = v, icc = icc, mor = mor, n_cnes = lme4::ngrps(gm)[["cnes"]])
# modelo nulo (só intercepto + estabelecimento) para o ICC bruto
g0 <- lme4::glmer(y ~ 1 + (1 | cnes), data = tr, family = binomial, nAGQ = 1)
v0 <- as.numeric(lme4::VarCorr(g0)$cnes); icc_tab[, `:=`(variancia_cnes_nulo = v0, icc_nulo = v0 / (v0 + pi^2 / 3), mor_nulo = exp(sqrt(2 * v0) * qnorm(0.75)))]
fwrite(icc_tab, file.path(dout, "icc_mor.csv")); cat("\n== ICC e MOR (estabelecimento)\n"); print(icc_tab)

# comparação SHAP x OR: direção para variáveis binárias/categóricas (média do SHAP da coluna one-hot quando = 1 vs. = 0)
Sfull <- predict(xa$m, xgboost::xgb.DMatrix(X), predcontrib = TRUE)
dir_shap <- rbindlist(lapply(colnames(X), function(cn) { x <- X[, cn]; if (!all(x %in% c(0, 1)) || sum(x) < 50) return(NULL)
  data.table(coluna = cn, shap_quando_1_menos_0 = mean(Sfull[x == 1, cn]) - mean(Sfull[x == 0, cn])) }))
lg <- or_tab(gl, "Logística")[, coluna := termo]
cmp <- merge(dir_shap, lg[, .(coluna, or)], by = "coluna")
cmp[, concorda := sign(log(or)) == sign(shap_quando_1_menos_0)]
fwrite(cmp, file.path(dout, "shap_vs_or_direcao.csv"))
cat(sprintf("\n== Direção SHAP x OR concordante em %d de %d categorias (%s)\n", sum(cmp$concorda), nrow(cmp), pct(mean(cmp$concorda))))
print(cmp[!grepl("uf_res|mes", coluna), lapply(.SD, function(x) if (is.numeric(x)) round(x, 3) else x)])

# SHAP no cenário MICE (1ª imputação) vs. principal
fm <- file.path(E$dm, "XGBoost_A_mice1.rds")
if (file.exists(fm)) {
  imp <- readRDS(file.path(E$dm, "mice_A.rds")); ci <- mice::complete(imp, 1)
  bi <- copy(b)[, `:=`(raca_cor = factor(as.character(ci$raca_imp), levels = levels(b$raca_cor)), idade = ci$idade_imp, dist_km_imp = ci$dist_imp)]
  ai <- bi[cns %in% amostra$cns][match(amostra$cns, cns)]
  Xi <- matriz(ai, VARS$A, "km"); svm <- shapviz(readRDS(fm)$m, X_pred = Xi, X = Xorig(ai), collapse = colapsar)
  cm <- merge(ti, data.table(variavel = colnames(svm$S), media_abs_shap_mice = colMeans(abs(svm$S))), by = "variavel")
  cm[, `:=`(rank_principal = frank(-media_abs_shap), rank_mice = frank(-media_abs_shap_mice))]
  fwrite(cm, file.path(dout, "shap_principal_vs_mice.csv"))
  cat(sprintf("\n== SHAP principal x MICE: Spearman dos rankings = %.3f\n", cor(cm$rank_principal, cm$rank_mice, method = "spearman"))); print(cm[order(rank_principal)])
}
