# funcoes_ml.R - preparo, conjuntos de variáveis, modelos, métricas e bootstrap da fase de ML (D27-D33).
# Resultados são associações; nada aqui estima efeito causal.
source("R/funcoes.R")
suppressPackageStartupMessages({ library(splines)
  # carrega os namespaces dos modelos: sem isso, objetos lidos do cache (ex.: xgb.Booster) não acham o método predict
  for (p in c("xgboost", "ranger", "kernlab", "nnet", "lme4")) requireNamespace(p, quietly = TRUE) })

# Multinível em dois passos (D34): nAGQ = 0 só para valores iniciais; ajuste final por Laplace (nAGQ = 1)
# com limite de avaliações ampliado. O 1º ajuste (nAGQ = 1 direto, maxfun padrão) não convergiu.
ajustar_glmer <- function(f, dados) {
  g0 <- lme4::glmer(f, data = dados, family = binomial, nAGQ = 0, control = lme4::glmerControl(optimizer = "bobyqa"))
  g1 <- lme4::glmer(f, data = dados, family = binomial, nAGQ = 1, start = list(theta = lme4::getME(g0, "theta"), fixef = lme4::fixef(g0)),
                    control = lme4::glmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5)))
  conv <- g1@optinfo$conv$opt; msgs <- unlist(g1@optinfo$conv$lme4$messages)
  attr(g1, "convergencia") <- list(codigo_bobyqa = conv, mensagens = msgs, n_aval = g1@optinfo$feval)
  message(sprintf("    glmer: código de convergência %s; avaliações %s; mensagens: %s", conv, g1@optinfo$feval, if (length(msgs)) paste(msgs, collapse = " | ") else "nenhuma"))
  g1
}
SEED <- 20121122L
DIR_ML <- function(saida) file.path(saida, "ml")

# ---------------------------------------------------------------- dados
carregar_base <- function(saida) {
  b <- as.data.table(arrow::read_parquet(file.path(DIR_ML(saida), "base_modelagem.parquet")))
  b[, `:=`(
    y = as.integer(mais_60d),
    habilitacao = factor(fcase(habilitacao_onc == "CACON", "CACON", habilitacao_onc == "UNACON", "UNACON",
                               habilitacao_onc == "Oncologia clínica de complexo hospitalar", "Complexo hospitalar",
                               default = "Outros/sem habilitação"), levels = c("CACON", "UNACON", "Complexo hospitalar", "Outros/sem habilitação")),
    natureza = factor(fifelse(natureza_juridica %in% c("Pública", "Privada sem fins lucrativos", "Privada empresarial"), natureza_juridica, "Não localizado"),
                      levels = c("Pública", "Privada sem fins lucrativos", "Privada empresarial", "Não localizado")),
    raca_cor = factor(raca_cor, levels = c("Branca", "Parda", "Preta", "Amarela", "Indígena", "Não informado")),
    estadio = factor(estadio, levels = c("III", "0-I", "II", "IV")),
    finalidade = factor(finalidade, levels = c("Prévia", "Paliativa IV")),
    tipo = factor(tipo, levels = c("Quimio/terapia-alvo", "Hormonioterapia")),
    uf_res = factor(uf_res, levels = c("SP", setdiff(sort(unique(uf_res)), "SP"))),
    regiao_res = factor(regiao_res, levels = c("Sudeste", "Sul", "Nordeste", "Norte", "Centro-Oeste")),
    mes = factor(mes_diag_num, levels = 1:12),
    particao = factor(fcase(ano_diag <= 2018, "treino", ano_diag == 2019, "t2019", ano_diag <= 2021, "t2020_21", default = "t2022_25"),
                      levels = c("treino", "t2019", "t2020_21", "t2022_25")))]
  # numéricas com faltantes raros (idade 36; distância 1): mediana do TREINO (+ registrado no relatório)
  med <- b[particao == "treino", .(idade = median(idade_anos, na.rm = TRUE), dist = median(dist_km, na.rm = TRUE))]
  b[, `:=`(idade = fifelse(is.na(idade_anos), med$idade, as.numeric(idade_anos)),
           dist_km_imp = fifelse(is.na(dist_km), med$dist, dist_km))]
  b[, `:=`(log_dist = log1p(dist_km_imp), log_vol = log1p(volume_ano_anterior), ano = as.numeric(ano_diag))]
  b[]
}

# ---------------------------------------------------------------- conjuntos de variáveis (D27, D30-D32)
VARS <- list(
  A = c("idade", "raca_cor", "estadio", "finalidade", "tipo", "uf_res", "regiao_res", "fora_municipio", "dist", "habilitacao", "natureza", "volume", "ano", "mes"),
  B = c("idade", "raca_cor", "estadio", "finalidade", "tipo", "uf_res", "regiao_res", "ano", "mes"))
VARS$A_semano <- setdiff(VARS$A, "ano"); VARS$B_semano <- setdiff(VARS$B, "ano")
VARS$B_semFT <- setdiff(VARS$B, c("finalidade", "tipo"))

# Fórmula da logística (D30.4: só UF; D32: log da distância; splines naturais em idade e ano; volume em log com spline)
formula_glm <- function(vars, nos_ano = NULL) {
  termos <- c(idade = "ns(idade, df = 4)", raca_cor = "raca_cor", estadio = "estadio", finalidade = "finalidade", tipo = "tipo",
              uf_res = "uf_res", fora_municipio = "fora_municipio", dist = "log_dist", habilitacao = "habilitacao",
              natureza = "natureza", volume = "ns(log_vol, df = 3)", ano = "ns(ano, df = 4)", mes = "mes")
  as.formula(paste("y ~", paste(termos[intersect(names(termos), vars)], collapse = " + ")))
}
# Matriz para árvores/XGBoost/MLP: UF e região; distância em km (árvores) ou log (escala) - D32
matriz <- function(d, vars, escala = c("km", "log")) {
  escala <- match.arg(escala)
  cols <- c(idade = "idade", raca_cor = "raca_cor", estadio = "estadio", finalidade = "finalidade", tipo = "tipo", uf_res = "uf_res",
            regiao_res = "regiao_res", fora_municipio = "fora_municipio", dist = if (escala == "km") "dist_km_imp" else "log_dist",
            habilitacao = "habilitacao", natureza = "natureza", volume = if (escala == "km") "volume_ano_anterior" else "log_vol",
            ano = "ano", mes = "mes")
  cc <- cols[intersect(names(cols), vars)]
  f <- as.formula(paste("~", paste(cc, collapse = " + "), "- 1"))
  mm <- model.matrix(f, data = d, contrasts.arg = lapply(Filter(is.factor, as.list(d[, ..cc])), contrasts, contrasts = FALSE))
  mm
}

# folds agrupados por estabelecimento (CNES), estratificados de forma aproximada pelo tamanho
folds_por_cnes <- function(d, k = 5, seed = SEED) {
  set.seed(seed)
  g <- d[, .N, by = cnes][sample(.N)][order(-N)]
  g[, fold := rep(c(seq_len(k), rev(seq_len(k))), length.out = .N)]   # serpentina: equilibra tamanhos
  g[d, on = "cnes", fold]
}

# ---------------------------------------------------------------- métricas
auc_roc <- function(y, p) { r <- rank(p); n1 <- as.numeric(sum(y == 1)); n0 <- as.numeric(length(y)) - n1; (sum(r[y == 1]) - n1 * (n1 + 1) / 2) / (n1 * n0) }   # numeric: evita estouro de inteiro
auc_pr <- function(y, p) { o <- order(-p); y <- y[o]; tp <- cumsum(y); sum((tp / seq_along(y))[y == 1]) / sum(y) }   # precisão média
brier <- function(y, p) mean((p - y)^2)
logit <- function(p) { p <- pmin(pmax(p, 1e-6), 1 - 1e-6); log(p / (1 - p)) }
# Newton-Raphson direto: mesma máxima verossimilhança de glm(y ~ 1, offset = logit(p)) e glm(y ~ logit(p)),
# ~20x mais rápido (chamado milhares de vezes no bootstrap). Conferido contra glm() até 1e-8.
cal_int <- function(y, p) { o <- logit(p); a <- 0
  for (i in 1:50) { q <- plogis(o + a); s <- sum(y - q) / sum(q * (1 - q)); a <- a + s; if (abs(s) < 1e-10) break }
  a }
cal_slope <- function(y, p) { x <- logit(p); be <- c(0, 1)
  for (i in 1:50) { q <- plogis(be[1] + be[2] * x); w <- q * (1 - q); r <- y - q
    H <- matrix(c(sum(w), sum(w * x), sum(w * x), sum(w * x * x)), 2); s <- solve(H, c(sum(r), sum(r * x)))
    be <- be + s; if (max(abs(s)) < 1e-10) break }
  be[2] }
metricas <- function(y, p) c(auc = auc_roc(y, p), auc_pr = auc_pr(y, p), brier = brier(y, p), cal_int = cal_int(y, p), cal_slope = cal_slope(y, p))

# bootstrap pareado: IC 95% das métricas de cada modelo e da diferença para a logística
bootstrap_metricas <- function(y, P, ref = "Logística", B = 200, seed = SEED) {
  set.seed(seed); n <- length(y)
  pont <- sapply(P, function(p) metricas(y, p))
  bs <- replicate(B, { i <- sample.int(n, n, TRUE); sapply(P, function(p) metricas(y[i], p[i])) }, simplify = "array")
  out <- rbindlist(lapply(colnames(pont), function(m) rbindlist(lapply(rownames(pont), function(k) {
    v <- bs[k, m, ]; dv <- bs[k, m, ] - bs[k, ref, ]
    data.table(modelo = m, metrica = k, valor = pont[k, m], ic_inf = quantile(v, .025), ic_sup = quantile(v, .975),
               dif_vs_ref = pont[k, m] - pont[k, ref], dif_ic_inf = quantile(dv, .025), dif_ic_sup = quantile(dv, .975))
  }))))
  out[]
}
curva_calibracao <- function(y, p, grupos = 10) {
  q <- unique(quantile(p, seq(0, 1, length.out = grupos + 1)))
  g <- cut(p, q, include.lowest = TRUE)
  data.table(y, p, g)[, .(p_media = mean(p), y_obs = mean(y), n = .N), by = g][order(p_media)]
}
