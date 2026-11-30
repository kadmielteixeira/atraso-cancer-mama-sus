# 12_fora_municipio.R - Parte 2 (itens 1 e 2) após o ponto de parada 2 (D37):
#  (1) análise focada da exposição do PICOT "tratamento fora do município de residência":
#      bruto -> ajustado (paciente) -> + distância -> + hospital (características) -> condicional ao hospital
#      (efeito fixo de CNES e intercepto aleatório); efeito marginal médio (AME); interação com período e distância;
#      perfil do hospital de destino (hipótese de confusão pelo tipo/porte do hospital).
#  (2) ORs condicionais (multinível) vs. marginais (população): efeitos population-averaged do multinível
#      por integração de Gauss-Hermite sobre o intercepto aleatório, comparados com g-computation da logística.
# Multinível auxiliar com nAGQ = 0 (equivalente ao Laplace no modelo A: D35). Associações, não efeitos causais.
# Uso (da raiz): Rscript ml/12_fora_municipio.R <saida>
source("ml/modelos_def.R")
saida <- commandArgs(TRUE)[1]
E <- preparar_modelos(saida); dout <- "ml/saidas"
b <- carregar_base(saida); tr <- b[particao == "treino"]; t22 <- b[particao == "t2022_25"]
glmer0 <- function(f, d) lme4::glmer(f, data = d, family = binomial, nAGQ = 0, control = lme4::glmerControl(optimizer = "bobyqa"))
or_de <- function(fit, termo = "fora_municipio") {
  cf <- if (inherits(fit, "merMod")) coef(summary(fit)) else coef(summary(fit))
  data.table(or = exp(cf[termo, 1]), ic_inf = exp(cf[termo, 1] - 1.96 * cf[termo, 2]), ic_sup = exp(cf[termo, 1] + 1.96 * cf[termo, 2]))
}
# AME: média de P(fora = 1) - P(fora = 0) mantendo as demais variáveis observadas (g-computation)
ame <- function(fit, d, tipo = c("glm", "mer_cond", "mer_pa", "xgb"), vars = VARS$A) {
  tipo <- match.arg(tipo); d1 <- copy(d)[, fora_municipio := 1L]; d0 <- copy(d)[, fora_municipio := 0L]
  pr <- function(x) switch(tipo, glm = predict(fit, x, type = "response"),
                           mer_cond = predict(fit, x, type = "response", allow.new.levels = TRUE),
                           mer_pa = pa_prob(fit, x), xgb = predict(fit$m, xgboost::xgb.DMatrix(matriz(x, vars, "km"))))
  mean(pr(d1) - pr(d0))
}
# probabilidade population-averaged: integra o intercepto aleatório N(0, s2) por Gauss-Hermite (30 nós)
GH <- local({ n <- 30; i <- 1:(n - 1); J <- matrix(0, n, n); J[cbind(i, i + 1)] <- J[cbind(i + 1, i)] <- sqrt(i / 2)
  e <- eigen(J, symmetric = TRUE); list(x = e$values, w = sqrt(pi) * e$vectors[1, ]^2) })
pa_prob <- function(fit, x) { eta <- predict(fit, x, re.form = NA, type = "link"); s <- sqrt(as.numeric(lme4::VarCorr(fit)$cnes))
  rowSums(sapply(seq_along(GH$x), function(k) GH$w[k] / sqrt(pi) * plogis(eta + sqrt(2) * s * GH$x[k]))) }

# ------------------------------------------------------------------ (1a) cadeia de ajuste no treino
fb <- formula_glm(VARS$B)
f_pac <- update(fb, . ~ . + fora_municipio)
f_dist <- update(f_pac, . ~ . + log_dist)
f_hosp <- formula_glm(VARS$A)                           # + habilitação, natureza, volume (= modelo A)
f_fe <- update(f_hosp, . ~ . + factor(cnes))            # condicional ao hospital (efeito fixo)
f_re <- update(f_hosp, . ~ . + (1 | cnes))              # condicional ao hospital (intercepto aleatório)
arq_cad <- file.path(dout, "fora_cadeia.csv")
fits <- list()
fits$bruto <- glm(y ~ fora_municipio, data = tr, family = binomial)
fits$paciente <- glm(f_pac, data = tr, family = binomial)
fits$mais_distancia <- glm(f_dist, data = tr, family = binomial)
fits$mais_hospital <- readRDS(file.path(E$dm, "glm_A.rds"))
fits$efeito_fixo_cnes <- glm(f_fe, data = tr, family = binomial)
fits$multinivel_laplace <- readRDS(file.path(E$dm, "glmer_A.rds"))
# 'fora' e distância são quase colineares (dentro do município => distância 0): com as duas no modelo, o OR de 'fora'
# compara 'fora' com distância ~0 vs. 'dentro' - um contraste quase vazio. Versões SEM a distância medem a associação
# total de tratar fora (inclui a distância):
f_semdist <- formula_glm(setdiff(VARS$A, "dist"))
fits$hospital_sem_distancia <- glm(f_semdist, data = tr, family = binomial)
fits$efeito_fixo_cnes_sem_distancia <- glm(update(f_semdist, . ~ . + factor(cnes)), data = tr, family = binomial)
fits$multinivel_sem_distancia_nagq0 <- glmer0(update(f_semdist, . ~ . + (1 | cnes)), tr)
cad <- rbindlist(lapply(names(fits), function(k) { f <- fits[[k]]
  tp <- if (inherits(f, "merMod")) "mer_cond" else "glm"
  cbind(modelo = k, or_de(f), ame_pp = 100 * ame(f, tr, tp),
        ame_pa_pp = if (inherits(f, "merMod")) 100 * ame(f, tr, "mer_pa") else NA_real_) }))
xa <- readRDS(file.path(E$dm, "xgb_A.rds"))
cad <- rbind(cad, data.table(modelo = "xgboost_A", or = NA, ic_inf = NA, ic_sup = NA, ame_pp = 100 * ame(xa, tr, "xgb"), ame_pa_pp = NA), fill = TRUE)
fwrite(cad, arq_cad); cat("== (1a) Cadeia de ajuste no treino 2009-2018 (OR de 'fora do município'; AME em pontos percentuais)\n"); print(cad[, lapply(.SD, function(x) if (is.numeric(x)) round(x, 3) else x)])

# ------------------------------------------------------------------ (1b) perfil do hospital de destino (confusão pelo tipo/porte?)
prof <- tr[, .(n = .N, pct_atraso = mean(y), dist_mediana = as.numeric(median(dist_km_imp)), pct_CACON = mean(habilitacao == "CACON"),
               pct_UNACON = mean(habilitacao == "UNACON"), pct_sem_hab = mean(habilitacao == "Outros/sem habilitação"),
               pct_publica = mean(natureza == "Pública"), pct_filantropica = mean(natureza == "Privada sem fins lucrativos"),
               pct_empresarial = mean(natureza == "Privada empresarial"), volume_mediano = as.numeric(median(volume_ano_anterior)),
               pct_hormonio = mean(tipo == "Hormonioterapia"), pct_paliativa = mean(finalidade == "Paliativa IV")), by = .(fora_municipio)]
cl <- fread(file.path(dout, "clusters_estabelecimentos_sem_regiao.csv"), colClasses = list(character = "cnes"))[, .(cnes, cluster)]
pc <- merge(tr[, .(cnes, fora_municipio, y)], cl, by = "cnes", all.x = TRUE)[, .(n = .N, pct_atraso = mean(y)), by = .(fora_municipio, cluster)][order(fora_municipio, cluster)]
pc[, pct_dos_pacientes := n / sum(n), by = fora_municipio]
# fração de 'fora' por hospital: hospitais-polo recebem mais pacientes de fora e são maiores?
hh <- tr[, .(n = .N, frac_fora = mean(fora_municipio), atraso = mean(y), volume = as.numeric(median(volume_ano_anterior)), cacon = habilitacao[1] == "CACON"), by = cnes]
cor_h <- hh[, .(spearman_fracfora_volume = cor(frac_fora, volume, method = "spearman"), spearman_fracfora_atraso = cor(frac_fora, atraso, method = "spearman"),
                frac_fora_media_CACON = weighted.mean(frac_fora[cacon], n[cacon]), frac_fora_media_outros = weighted.mean(frac_fora[!cacon], n[!cacon]))]
fwrite(prof, file.path(dout, "fora_perfil_destino.csv")); fwrite(pc, file.path(dout, "fora_por_cluster.csv")); fwrite(cor_h, file.path(dout, "fora_hospitais_correlacoes.csv"))
cat("\n== (1b) Perfil do hospital de destino, dentro vs. fora\n"); print(prof[, lapply(.SD, function(x) if (is.numeric(x)) round(x, 3) else x)])
cat("\nDistribuição por cluster (principal, sem região):\n"); print(pc[, lapply(.SD, function(x) if (is.numeric(x)) round(x, 3) else x)])
cat("\nHospitais (treino):\n"); print(round(cor_h, 3))
# dentro do mesmo hospital: % atraso fora vs. dentro, média ponderada das diferenças (comparação intra-hospital bruta)
intra <- tr[, .(n_fora = sum(fora_municipio), n_dentro = sum(!fora_municipio), a_fora = mean(y[fora_municipio == 1]), a_dentro = mean(y[fora_municipio == 0])), by = cnes][n_fora >= 20 & n_dentro >= 20]
cat(sprintf("\nComparação intra-hospital bruta (%d hospitais com >= 20 de cada): diferença média ponderada fora - dentro = %+.1f pp\n",
            nrow(intra), 100 * intra[, weighted.mean(a_fora - a_dentro, pmin(n_fora, n_dentro))]))

# ------------------------------------------------------------------ (1c) interação com a distância (treino)
tr[, faixa_dist := cut(dist_km_imp, c(-Inf, 0, 50, 150, 300, Inf), labels = c("0 (mesmo município)", "1-50", "50-150", "150-300", ">300"))]
f_faixa <- update(formula_glm(setdiff(VARS$A, c("fora_municipio", "dist"))), . ~ . + faixa_dist)
g_faixa <- glm(f_faixa, data = tr, family = binomial); m_faixa <- glmer0(update(f_faixa, . ~ . + (1 | cnes)), tr)
tf <- rbindlist(lapply(levels(tr$faixa_dist)[-1], function(l) { tm <- paste0("faixa_dist", l)
  data.table(faixa = l, n = sum(tr$faixa_dist == l), or_logistica = or_de(g_faixa, tm)$or, ic_log = sprintf("%.2f-%.2f", or_de(g_faixa, tm)$ic_inf, or_de(g_faixa, tm)$ic_sup),
             or_multinivel = or_de(m_faixa, tm)$or, ic_mult = sprintf("%.2f-%.2f", or_de(m_faixa, tm)$ic_inf, or_de(m_faixa, tm)$ic_sup)) }))
cat("\n== (1c) Faixas de distância (ref.: mesmo município), ajustado pelo modelo A sem 'fora' e sem distância contínua\n"); print(tf)
# interação fora x distância não é estimável: entre os 'dentro' a distância é 0 por construção (termo idêntico a log_dist)
col <- tr[, .(pct_dentro_dist_0 = mean(dist_km_imp[fora_municipio == 0] == 0), pct_fora_dist_0 = mean(dist_km_imp[fora_municipio == 1] == 0),
              cor_fora_logdist = cor(fora_municipio, log_dist))]
cat("Colinearidade fora x distância (treino):\n"); print(round(col, 4)); fwrite(col, file.path(dout, "fora_colinearidade_distancia.csv"))
fwrite(tf, file.path(dout, "fora_faixas_distancia.csv"))

# ------------------------------------------------------------------ (1d) interação com o período (treino vs. 2022-2025)
f_sa <- formula_glm(setdiff(VARS$A_semano, "dist"))    # associação total de tratar fora (sem ano e sem distância contínua)
t22[, faixa_dist := cut(dist_km_imp, c(-Inf, 0, 50, 150, 300, Inf), labels = levels(tr$faixa_dist))]
f_fx_sa <- update(formula_glm(setdiff(VARS$A_semano, c("fora_municipio", "dist"))), . ~ . + faixa_dist)
per <- rbindlist(lapply(list(treino = tr, t2022_25 = t22), function(d) { g <- glm(f_sa, data = d, family = binomial); m <- glmer0(update(f_sa, . ~ . + (1 | cnes)), d)
  gf <- glm(f_fx_sa, data = d, family = binomial)
  data.table(or_logistica = or_de(g)$or, ic_log = sprintf("%.2f-%.2f", or_de(g)$ic_inf, or_de(g)$ic_sup),
             or_multinivel = or_de(m)$or, ic_mult = sprintf("%.2f-%.2f", or_de(m)$ic_inf, or_de(m)$ic_sup), pct_fora = mean(d$fora_municipio),
             or_log_1_50 = exp(coef(gf)["faixa_dist1-50"]), or_log_50_150 = exp(coef(gf)["faixa_dist50-150"]),
             or_log_150_300 = exp(coef(gf)["faixa_dist150-300"]), or_log_300mais = exp(coef(gf)["faixa_dist>300"])) }), idcol = "periodo")
dd <- rbind(tr, t22, fill = TRUE)[, periodo := factor(fifelse(particao == "treino", "treino", "t2022_25"), levels = c("treino", "t2022_25"))]
gp <- glm(update(f_sa, . ~ . + periodo + fora_municipio:periodo), data = dd, family = binomial)
mp <- glmer0(update(f_sa, . ~ . + periodo + fora_municipio:periodo + (1 | cnes)), dd)
tm <- "periodot2022_25:fora_municipio"; if (!tm %in% names(coef(gp))) tm <- "fora_municipio:periodot2022_25"
per[, `:=`(razao_or_interacao_log = c(NA, exp(coef(gp)[tm])), p_interacao_log = c(NA, coef(summary(gp))[tm, 4]),
           razao_or_interacao_mult = c(NA, exp(lme4::fixef(mp)[tm])), p_interacao_mult = c(NA, coef(summary(mp))[tm, 4]))]
fwrite(per, file.path(dout, "fora_periodo.csv")); cat("\n== (1d) Período (modelo A sem ano; ORs ajustados em cada período e interação no modelo conjunto)\n"); print(per)

# ------------------------------------------------------------------ (2) ORs condicionais vs. marginais (population-averaged)
set.seed(SEED); am <- tr[sample(.N, 20000)]
gm <- fits$multinivel_laplace; gl <- fits$mais_hospital
alvos <- list(habilitacao = c("UNACON", "Complexo hospitalar", "Outros/sem habilitação"), natureza = c("Privada sem fins lucrativos", "Privada empresarial"),
              raca_cor = c("Parda", "Preta", "Amarela"), estadio = c("0-I", "II", "IV"), finalidade = "Paliativa IV", tipo = "Hormonioterapia", fora_municipio = 1L)
odds <- function(p) p / (1 - p)
marg <- function(nivel_fun) {   # retorna p0, p1 (média) para logística, multinível condicional (u = 0) e PA
  rbindlist(lapply(names(alvos), function(v) rbindlist(lapply(alvos[[v]], function(l) {
    ref <- if (v == "fora_municipio") 0L else levels(am[[v]])[1]
    d0 <- copy(am); d1 <- copy(am)
    if (is.factor(am[[v]])) { set(d0, j = v, value = factor(ref, levels = levels(am[[v]]))); set(d1, j = v, value = factor(l, levels = levels(am[[v]]))) } else { set(d0, j = v, value = ref); set(d1, j = v, value = l) }
    p <- function(f, d) switch(f, log = mean(predict(gl, d, type = "response")), cond = mean(predict(gm, d, re.form = NA, type = "response")), pa = mean(pa_prob(gm, d)))
    cf <- lme4::fixef(gm); tm <- if (v == "fora_municipio") v else paste0(v, l)
    data.table(variavel = v, nivel = as.character(l), referencia = as.character(ref),
               or_condicional_mult = exp(cf[tm]), or_logistica = exp(coef(gl)[tm]),
               or_marginal_mult_pa = odds(p("pa", d1)) / odds(p("pa", d0)), dr_pp_mult_pa = 100 * (p("pa", d1) - p("pa", d0)),
               or_marginal_logistica = odds(p("log", d1)) / odds(p("log", d0)), dr_pp_logistica = 100 * (p("log", d1) - p("log", d0)))
  }))))
}
mg <- marg()
fwrite(mg, file.path(dout, "or_condicional_vs_marginal.csv"))
cat(sprintf("\n== (2) ORs condicionais (multinível) vs. marginais population-averaged (DP do CNES = %.3f); g-computation em 20 mil do treino\n",
            sqrt(as.numeric(lme4::VarCorr(gm)$cnes)))); print(mg[, lapply(.SD, function(x) if (is.numeric(x)) round(x, 3) else x)])
message("12 concluído")
