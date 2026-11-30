# site/R/gerar_dados.R — tabelas AGREGADAS e protegidas para o site público (D47).
# Uso (da raiz do projeto):  Rscript site/R/gerar_dados.R
# A pasta de dados locais (não publicada) vem da variável de ambiente DATASUS_MAMA_DADOS.
# Regras de proteção (D47): R1 só agregados; R2 n >= 10; R3 contagens implícitas (> 60 d e <= 60 d) >= 10;
# R4 supressão complementar iterativa; Kaplan-Meier e SHAP com n >= 10; mortalidade com >= 10 óbitos.
suppressPackageStartupMessages({ library(data.table); library(arrow) })
set.seed(20261129)
RAIZ <- Sys.getenv("DATASUS_MAMA_DADOS", "dados_datasus")
stopifnot(dir.exists(RAIZ))
OUT <- "site/dados"; dir.create(file.path(OUT, "geo"), recursive = TRUE, showWarnings = FALSE)
MIN <- 10
gravar <- function(x, nome) { fwrite(x, file.path(OUT, paste0(nome, ".csv")), bom = FALSE); cat(sprintf("%-32s %7d linhas\n", nome, nrow(x))) }

# ----------------------------------------------------------------- base individual (só em memória, nunca gravada)
co <- as.data.table(read_parquet(file.path(RAIZ, "coorte_pacientes.parquet"),
  col_select = c("cns", "mun_res", "uf_res", "tipo_1a_apac", "estrato", "ano_diag", "mes_diag", "mais_60d", "atraso_dias", "cnes", "pop_principal", "mun_est")))[pop_principal == TRUE]
b <- as.data.table(read_parquet(file.path(RAIZ, "ml", "base_modelagem.parquet"), col_select = c("cns", "raca_cor", "faixa_etaria", "regiao_res")))
co <- merge(co, b, by = "cns"); stopifnot(nrow(co) == 259421)
co[, `:=`(tipo = fifelse(tipo_1a_apac == "Hormonioterapia", "Hormonioterapia", "Quimio/terapia-alvo"),
          fin = fifelse(estrato == "Prévia", "Prévia", "Paliativa estádio IV"),
          faixa = fifelse(is.na(faixa_etaria), "Ignorada", as.character(faixa_etaria)),
          raca = as.character(raca_cor), mes = as.integer(format(mes_diag, "%m")),
          periodo = fcase(ano_diag <= 2013, "2009–2013", ano_diag <= 2018, "2014–2018", ano_diag <= 2021, "2019–2021", default = "2022–2025"))]
rs <- fread(file.path(RAIZ, "ml", "poshoc", "mapa_regiao_saude.csv"), colClasses = "character")
co <- merge(co, rs[, .(mun_res = r6, rs = regsaud)], by = "mun_res", all.x = TRUE)
UFS <- data.table(uf = c("RO","AC","AM","RR","PA","AP","TO","MA","PI","CE","RN","PB","PE","AL","SE","BA","MG","ES","RJ","SP","PR","SC","RS","MS","MT","GO","DF"),
                  uf_cod = c(11:17, 21:29, 31:33, 35, 41:43, 50:53))
UFS[, regiao := fcase(uf_cod < 20, "Norte", uf_cod < 30, "Nordeste", uf_cod < 40, "Sudeste", uf_cod < 50, "Sul", default = "Centro-Oeste")]
co[, uf_cod := as.integer(substr(mun_res, 1, 2))]
co[is.na(rs), rs := paste0(uf_cod, "999")]                       # sem região de saúde no mapa oficial
cat("Pacientes sem região de saúde no mapa:", co[endsWith(rs, "999"), .N], "\n")
co <- merge(co, UFS[, .(uf_cod, uf_sig = uf, regiao)], by = "uf_cod")
stopifnot(nrow(co) == 259421)

# ----------------------------------------------------------------- tabela longa com todas as células
wilson <- function(k, n) { p <- k / n; z <- 1.959964; d <- 1 + z^2 / n; c <- (p + z^2 / (2 * n)) / d; h <- z * sqrt(p * (1 - p) / n + z^2 / (4 * n^2)) / d; list(c - h, c + h) }
NIV <- list(BR = list(geo = "Brasil", pai = NA), REG = list(geo = "regiao", pai = "Brasil"), UF = list(geo = "uf_sig", pai = "regiao"),
            RS = list(geo = "rs", pai = "uf_sig"), MUN = list(geo = "mun_res", pai = "rs"))
co[, Brasil := "BR"]
agg <- function(d, by) d[, .(n = .N, k = sum(mais_60d), med = as.numeric(median(atraso_dias))), by = by]
celulas <- function(d, nivel, extra) {
  g <- NIV[[nivel]]; gcol <- g$geo
  base <- function(dd, per) {
    out <- list()
    for (tp in c("Todos", "tipo")) for (fn in c("Todos", "fin")) {
      by <- c(gcol, if (tp != "Todos") "tipo", if (fn != "Todos") "fin")
      a <- agg(dd, by); if (tp == "Todos") a[, tipo := "Todos"]; if (fn == "Todos") a[, fin := "Todos"]
      a[, `:=`(var = "Todos", cat = "Todos")]; out[[length(out) + 1]] <- a
    }
    if (extra) for (v in c("raca", "faixa")) { a <- agg(dd, c(gcol, v)); setnames(a, v, "cat"); a[, `:=`(tipo = "Todos", fin = "Todos", var = v)]; out[[length(out) + 1]] <- a }
    r <- rbindlist(out, use.names = TRUE); r[, periodo := per]; r
  }
  r <- rbind(base(d, "Total"), rbindlist(lapply(unique(d$periodo), function(p) base(d[periodo == p], p))))
  setnames(r, gcol, "geo")
  pais <- unique(d[, c(gcol, if (!is.na(g$pai)) g$pai), with = FALSE]); setnames(pais, gcol, "geo")
  if (!is.na(g$pai)) { setnames(pais, g$pai, "pai"); r <- merge(r, pais, by = "geo") } else r[, pai := NA_character_]
  r[, `:=`(nivel = nivel, ano = NA_integer_, mes = NA_integer_)]; r
}
G <- rbindlist(list(celulas(co, "BR", TRUE), celulas(co, "REG", TRUE), celulas(co, "UF", TRUE), celulas(co, "RS", TRUE), celulas(co, "MUN", FALSE)), use.names = TRUE)
G[nivel == "REG", pai := "BR"]
# série mensal (Brasil, região, UF) e totais anuais (mes = 0)
serie <- function(nivel) {
  g <- NIV[[nivel]]; gcol <- g$geo
  m <- agg(co, c(gcol, "ano_diag", "mes")); a <- agg(co, c(gcol, "ano_diag")); a[, mes := 0L]
  r <- rbind(m, a, use.names = TRUE); setnames(r, c(gcol, "ano_diag"), c("geo", "ano"))
  if (!is.na(g$pai)) { pais <- unique(co[, c(gcol, g$pai), with = FALSE]); setnames(pais, c("geo", "pai")); r <- merge(r, pais, by = "geo") } else r[, pai := NA_character_]
  r[, `:=`(nivel = nivel, tipo = "Todos", fin = "Todos", var = "Todos", cat = "Todos",
           periodo = fcase(ano <= 2013, "2009–2013", ano <= 2018, "2014–2018", ano <= 2021, "2019–2021", default = "2022–2025"))]; r
}
S <- rbindlist(list(serie("BR"), serie("REG"), serie("UF")), use.names = TRUE); S[nivel == "REG", pai := "BR"]
# hospitais (local de tratamento) por ano
H <- agg(co, c("cnes", "ano_diag")); setnames(H, c("cnes", "ano_diag"), c("geo", "ano"))
H[, `:=`(nivel = "CNES", pai = "BR", mes = 0L, tipo = "Todos", fin = "Todos", var = "Todos", cat = "Todos", periodo = NA_character_)]
HT <- agg(co, "cnes"); setnames(HT, "cnes", "geo")                 # total do hospital no período inteiro
HT[, `:=`(nivel = "CNESTOT", pai = "BR", ano = NA_integer_, mes = NA_integer_, tipo = "Todos", fin = "Todos", var = "Todos", cat = "Todos", periodo = "Total")]
L <- rbindlist(list(G, S, H, HT), use.names = TRUE, fill = TRUE)
L[, id := .I]
L[, sup := n < MIN | k < MIN | (n - k) < MIN]                   # R2 + R3
cat("Células:", nrow(L), "| suprimidas por R2/R3:", sum(L$sup), "\n")

# ----------------------------------------------------------------- R4: restrições (pai = soma dos filhos)
ch <- function(filhos, pais, chave) {        # junta filhos ao id do pai pela chave
  p <- pais[, c(chave, "id"), with = FALSE]; setnames(p, "id", "pid")
  r <- merge(filhos[, c(chave, "id"), with = FALSE], p, by = chave); r[, .(pid, cid = id)]
}
R <- list()
Gm <- L[is.na(ano)]
for (nv in c("REG", "UF", "RS", "MUN")) {                                    # geografia
  pn <- c(REG = "BR", UF = "REG", RS = "UF", MUN = "RS")[[nv]]
  f <- Gm[nivel == nv]; p <- Gm[nivel == pn]; f[, geo_pai := pai]; p[, geo_pai := geo]
  R[[length(R) + 1]] <- ch(f, p, c("geo_pai", "periodo", "tipo", "fin", "var", "cat"))
}
R[[length(R) + 1]] <- ch(Gm[periodo != "Total"], Gm[periodo == "Total"], c("nivel", "geo", "tipo", "fin", "var", "cat"))   # períodos
R[[length(R) + 1]] <- ch(Gm[var == "Todos" & tipo != "Todos"], Gm[var == "Todos" & tipo == "Todos"], c("nivel", "geo", "periodo", "fin", "var", "cat"))
R[[length(R) + 1]] <- ch(Gm[var == "Todos" & fin != "Todos"], Gm[var == "Todos" & fin == "Todos"], c("nivel", "geo", "periodo", "tipo", "var", "cat"))
tot <- Gm[var == "Todos" & tipo == "Todos" & fin == "Todos"]
for (v in c("raca", "faixa")) { f <- Gm[var == v]; R[[length(R) + 1]] <- ch(f, tot, c("nivel", "geo", "periodo")) }
Sm <- L[nivel %in% c("BR", "REG", "UF") & !is.na(ano)]
R[[length(R) + 1]] <- ch(Sm[mes > 0], Sm[mes == 0], c("nivel", "geo", "ano"))                                      # meses no ano
R[[length(R) + 1]] <- ch(Sm[mes == 0], tot[periodo != "Total"], c("nivel", "geo", "periodo"))                       # anos no período
for (nv in c("REG", "UF")) { pn <- c(REG = "BR", UF = "REG")[[nv]]; f <- Sm[nivel == nv]; p <- Sm[nivel == pn]; f[, geo_pai := pai]; p[, geo_pai := geo]
  R[[length(R) + 1]] <- ch(f, p, c("geo_pai", "ano", "mes")) }
Hm <- L[nivel == "CNES"]; R[[length(R) + 1]] <- ch(Hm, Sm[nivel == "BR" & mes == 0], "ano")                          # hospitais no ano
HTm <- L[nivel == "CNESTOT"]
R[[length(R) + 1]] <- ch(Hm, HTm, "geo")                                                                            # anos no total do hospital
R[[length(R) + 1]] <- ch(HTm[, k0 := 1], tot[nivel == "BR" & periodo == "Total"][, k0 := 1], "k0")                # hospitais no total do Brasil
R <- unique(rbindlist(R)); cat("Restrições pai-filho:", nrow(R), "\n")

it <- 0
repeat {
  it <- it + 1
  x <- merge(R, L[, .(cid = id, n, k, sup)], by = "cid")
  x <- merge(x, L[, .(pid = id, psup = sup)], by = "pid")[psup == FALSE]
  a <- x[, .(ns = sum(sup), nS = sum(n[sup]), kS = sum(k[sup])), by = pid][ns > 0 & (ns == 1 | nS < MIN | kS < MIN | (nS - kS) < MIN)]
  if (!nrow(a)) break
  cand <- x[pid %in% a$pid & sup == FALSE][order(n)][, .SD[1], by = pid]
  sem <- setdiff(a$pid, cand$pid)                     # sem irmã para suprimir: suprime-se o total
  L[id %in% c(cand$cid, sem), sup := TRUE]
  if (it > 200) stop("supressão complementar não convergiu")
}
cat("R4 convergiu em", it, "iterações | suprimidas no total:", sum(L$sup), "de", nrow(L), "\n")
# conferência final de R4
x <- merge(merge(R, L[, .(cid = id, n, k, sup)], by = "cid"), L[, .(pid = id, psup = sup)], by = "pid")[psup == FALSE]
viol <- x[, .(ns = sum(sup), nS = sum(n[sup]), kS = sum(k[sup])), by = pid][ns > 0 & (ns == 1 | nS < MIN | kS < MIN | (nS - kS) < MIN)]
stopifnot(nrow(viol) == 0)

ic <- wilson(L$k, L$n); L[, `:=`(pct = 100 * k / n, ic_inf = 100 * ic[[1]], ic_sup = 100 * ic[[2]])]

# ----------------------------------------------------------------- empirical Bayes (municípios), D47
M <- L[nivel == "MUN"]; M[, uf_cod := as.integer(substr(geo, 1, 2))]
mom <- function(n, k) { m <- sum(k) / sum(n); p <- k / n; s2 <- sum(n * (p - m)^2) / sum(n); nb <- mean(n)
  v0 <- m * (1 - m) / nb; Mx <- if (s2 > v0) (m * (1 - m) - s2) / (s2 - v0) else 1000; list(m = m, M = max(min(Mx, 1000), 1)) }
M[, c("pm", "pM") := { if (.N >= 5) mom(n, k) else list(NA_real_, NA_real_) }, by = .(uf_cod, periodo, tipo, fin)]
nac <- M[, mom(n, k), by = .(periodo, tipo, fin)]; setnames(nac, c("m", "M"), c("nm", "nM"))
M <- merge(M, nac, by = c("periodo", "tipo", "fin")); M[is.na(pm), `:=`(pm = nm, pM = nM)]
M[, pct_eb := 100 * (k + pm * pM) / (n + pM)]
L <- merge(L, M[, .(id, pct_eb)], by = "id", all.x = TRUE)

# ----------------------------------------------------------------- publicação das células (sem contagem de > 60 dias)
pub <- function(d) { d <- copy(d); d[sup == TRUE, `:=`(n = NA, pct = NA, ic_inf = NA, ic_sup = NA, med = NA, pct_eb = NA)]
  d[, `:=`(pct = round(pct, 1), ic_inf = round(ic_inf, 1), ic_sup = round(ic_sup, 1), pct_eb = round(pct_eb, 1))]; d[, suprimido := as.integer(sup)]; d }
nomes_rs <- unique(rs[, .(geo = regsaud, nome = nome_rs)])
geoT <- pub(L[nivel %in% c("BR", "REG", "UF", "RS") & is.na(ano)])
geoT <- merge(geoT, nomes_rs, by = "geo", all.x = TRUE); geoT[nivel == "RS" & is.na(nome), nome := "Sem região de saúde"]
geoT[nivel != "RS", nome := geo]; geoT[geo == "BR", nome := "Brasil"]
gravar(geoT[, .(nivel, geo, rotulo = nome, pai, periodo, tipo, fin, var, cat, n, pct, ic_inf, ic_sup, mediana = med, suprimido)][order(nivel, geo, periodo)], "geo_resumo")
munT <- pub(L[nivel == "MUN"])
gravar(munT[suprimido == 0, .(cod_mun = geo, rs = pai, periodo, tipo, fin, n, pct, ic_inf, ic_sup, mediana = med, pct_eb)][order(cod_mun, periodo)], "municipios")
serT <- pub(L[nivel %in% c("BR", "REG", "UF") & !is.na(ano)])
gravar(serT[, .(nivel, geo, ano, mes, n, pct, ic_inf, ic_sup, suprimido)][order(nivel, geo, ano, mes)], "serie_mensal")
hosT <- pub(L[nivel == "CNES"])

# ----------------------------------------------------------------- Kaplan-Meier agregado (meses completos, 0–12)
co[, meses := ceiling(atraso_dias / 30.4375)]
km <- function(d) { N <- nrow(d); out <- list()
  for (t in 0:12) { r <- sum(d$meses >= t); e <- sum(d$meses == t); if (r < MIN || e < MIN) break
    out[[length(out) + 1]] <- data.table(mes = t, em_risco = r, sobrevida = round(100 * sum(d$meses > t) / N, 2)) }
  r <- rbindlist(out); if (nrow(r)) r[, mediana_dias := as.numeric(median(d$atraso_dias))]; r }
km_g <- function(d, var, rot, g) rbindlist(lapply(unique(d[[var]]), function(v) { r <- km(d[get(var) == v]); if (!nrow(r)) return(NULL)
  r[, `:=`(variavel = rot, grupo = v, local = g)] }))
KM <- rbindlist(lapply(c("Brasil", unique(co$regiao)), function(g) { d0 <- if (g == "Brasil") co else co[regiao == g]
  rbind(km_g(d0, "tipo", "Tipo de terapia", g), km_g(d0, "fin", "Finalidade", g)) }))
KM[, em_risco := NULL]                      # o número em risco não é necessário no site
gravar(KM[, .(local, variavel, grupo, mes, sobrevida, mediana_dias)], "kaplan_meier")

# ----------------------------------------------------------------- hospitais: ranking pelo intercepto aleatório (D47)
suppressPackageStartupMessages(library(lme4))
gm <- readRDS(file.path(RAIZ, "ml", "modelos", "glmer_A.rds"))
re <- ranef(gm, condVar = TRUE)$cnes; pv <- attr(re, "postVar")[1, 1, ]
eta <- mean(predict(gm, re.form = NA, type = "link"))
ntr <- as.data.table(table(cnes = as.character(gm@frame$cnes)))
rk <- data.table(cnes = rownames(re), b = re[, 1], se = sqrt(pv))
rk <- merge(rk, ntr[, .(cnes, n_treino = N)], by = "cnes")[n_treino >= 30]
rk[, `:=`(or = exp(b), or_inf = exp(b - 1.96 * se), or_sup = exp(b + 1.96 * se),
          taxa_aj = 100 * plogis(eta + b), taxa_aj_inf = 100 * plogis(eta + b - 1.96 * se), taxa_aj_sup = 100 * plogis(eta + b + 1.96 * se))]
cat("Hospitais no ranking (n treino >= 30):", nrow(rk), "| média do preditor fixo:", round(plogis(eta), 3), "\n")
# metadados do estabelecimento (instituição): município e UF de atendimento, habilitação e natureza mais recentes
bm <- as.data.table(read_parquet(file.path(RAIZ, "ml", "base_modelagem.parquet"), col_select = c("cnes", "habilitacao_onc", "natureza_juridica", "ano_diag")))
meta <- bm[order(-ano_diag)][, .(habilitacao = habilitacao_onc[1], natureza = natureza_juridica[1]), by = cnes]
mun_est <- co[, .N, by = .(cnes, mun_est)][order(-N)][, .(mun_est = mun_est[1]), by = cnes]
meta <- merge(meta, mun_est, by = "cnes", all = TRUE); meta[, uf_cod := as.integer(substr(mun_est, 1, 2))]
meta <- merge(meta, UFS[, .(uf_cod, uf, regiao)], by = "uf_cod", all.x = TRUE)
cl <- fread("ml/saidas/clusters_principal_regiao.csv")[, .(cluster, grupo = rotulo)]
ce <- fread("ml/saidas/clusters_estabelecimentos_sem_regiao.csv", colClasses = c(cnes = "character"))[, .(cnes, cluster)]
meta <- merge(merge(meta, ce, by = "cnes", all.x = TRUE), cl, by = "cluster", all.x = TRUE)
# taxa bruta do período inteiro (todas as pacientes do hospital), com R2/R3/R4 aplicados na tabela longa
tot_h <- pub(L[nivel == "CNESTOT"])[, .(cnes = geo, n_total = n, pct_bruta = pct)]
hosp <- merge(meta, tot_h, by = "cnes", all.x = TRUE)
hosp <- merge(hosp, rk[, .(cnes, n_treino, or = round(or, 3), or_inf = round(or_inf, 3), or_sup = round(or_sup, 3),
                            taxa_aj = round(taxa_aj, 1), taxa_aj_inf = round(taxa_aj_inf, 1), taxa_aj_sup = round(taxa_aj_sup, 1))], by = "cnes", all.x = TRUE)
hosp <- hosp[!is.na(n_total) | !is.na(or)]
gravar(hosp[, .(cnes, mun_est, uf, regiao, habilitacao, natureza, grupo, n_total, pct_bruta, n_treino, or, or_inf, or_sup, taxa_aj, taxa_aj_inf, taxa_aj_sup)][order(cnes)], "hospitais")
gravar(hosT[suprimido == 0, .(cnes = geo, ano, n, pct, ic_inf, ic_sup)][order(cnes, ano)], "hospitais_ano")

# ----------------------------------------------------------------- SHAP agregado por faixa (sem valores individuais)
sv <- readRDS(file.path(RAIZ, "ml", "modelos", "shap_A.rds")); Sx <- as.data.table(sv$S); Xx <- as.data.table(sv$X)
faixa_num <- list(idade = c(18, 30, 40, 50, 60, 70, 80, 120), distancia_km = c(-Inf, 0.5, 50, 150, 300, Inf), ano = 2008:2018 + 0.5)
rot_dist <- c("0 (mesmo município)", "1–50", "50–150", "150–300", "> 300")
dep <- rbindlist(lapply(c("idade", "distancia_km", "ano", "tipo", "finalidade", "estadio", "raca_cor", "habilitacao", "natureza", "regiao_res", "fora_municipio"), function(v) {
  x <- Xx[[v]]
  f <- if (v == "idade") cut(x, faixa_num$idade, right = FALSE) else if (v == "distancia_km") factor(cut(x, faixa_num$distancia_km), labels = rot_dist) else
       if (v == "ano") factor(x) else if (v == "fora_municipio") factor(ifelse(x == 1, "Fora do município", "No município")) else factor(x)
  d <- data.table(faixa = as.character(f), shap = Sx[[v]])[!is.na(faixa), .(shap_medio = round(mean(shap), 4), n = .N), by = faixa]
  d[n >= MIN][, variavel := v] }))
gravar(dep[, .(variavel, faixa, shap_medio, n)], "shap_dependencia")
gravar(fread("ml/saidas/shap_importancia_A.csv")[, .(variavel, media_abs_shap = round(media_abs_shap, 4))], "shap_importancia")

# ----------------------------------------------------------------- mortalidade (D42), com >= 10 óbitos
mb <- fread("resultados/mortalidade/taxa_padronizada_brasil_regioes.csv")
mu <- fread("resultados/mortalidade/taxa_padronizada_uf.csv")[, uf_cod := as.integer(uf_cod)]
mu <- merge(mu, UFS[, .(uf_cod, local = uf, regiao)], by = "uf_cod")
mort <- rbind(mb[, .(nivel = fifelse(local == "Brasil", "BR", "REG"), local, ano, obitos, taxa, ic_inf, ic_sup, preliminar)],
              mu[, .(nivel = "UF", local, ano, obitos, taxa, ic_inf, ic_sup, preliminar)])
mort[obitos < MIN, `:=`(obitos = NA, taxa = NA, ic_inf = NA, ic_sup = NA)]
mort[, `:=`(taxa = round(taxa, 2), ic_inf = round(ic_inf, 2), ic_sup = round(ic_sup, 2))]
gravar(mort, "mortalidade_taxas")
gravar(fread("resultados/mortalidade/joinpoint_segmentos.csv"), "mortalidade_apc")
gravar(fread("resultados/mortalidade/joinpoint_aapc.csv"), "mortalidade_aapc")
gravar(fread("resultados/mortalidade/joinpoint_ajustado.csv"), "mortalidade_joinpoint_ajustado")
gravar(fread("resultados/mortalidade/ecologico_defasagens.csv"), "mortalidade_ecologico")

# ----------------------------------------------------------------- resultados de modelos (já agregados)
copiar <- function(arq, nome, cols = NULL) { x <- fread(arq); if (!is.null(cols)) x <- x[, ..cols]; gravar(x, nome) }
copiar("ml/saidas/or_logistica_multinivel_A.csv", "or_modelo_A")
copiar("ml/saidas/fora_cadeia.csv", "fora_cadeia")
copiar("ml/saidas/fora_faixas_distancia.csv", "fora_faixas_distancia")
copiar("ml/saidas/fora_periodo.csv", "fora_periodo")
copiar("ml/saidas/or_treino_vs_2022_25.csv", "or_treino_vs_2022_25")
copiar("ml/saidas/or_condicional_vs_marginal.csv", "or_condicional_vs_marginal")
copiar("ml/saidas/icc_mor.csv", "icc_mor")
copiar("ml/saidas/clusters_principal_regiao.csv", "clusters_grupos", c("cluster", "rotulo", "n_estab", "pacientes", "atraso_ponderado", "jaccard_bootstrap", "alerta"))
copiar("ml/saidas/clusters_perfil_sem_regiao.csv", "clusters_perfil")
copiar("ml/saidas/desempenho_resumo.csv", "desempenho_resumo")
copiar("ml/saidas/desempenho_testes_bootstrap.csv", "desempenho_bootstrap")
copiar("ml/saidas/desempenho_por_ano.csv", "desempenho_por_ano")
copiar("ml/saidas/desempenho_geografico.csv", "desempenho_geografico")
copiar("ml/saidas/validacao_adversarial.csv", "validacao_adversarial")
copiar("ml/saidas/validacao_adversarial_sem_volume.csv", "validacao_adversarial_sem_volume")
gravar(fread("ml/saidas/justica_t2022_25.csv")[n >= MIN], "justica")      # subgrupos com n < 10 fora (R2)
copiar("ml/saidas/modelo_A_vs_B.csv", "modelo_A_vs_B")
copiar("ml/saidas/recalibracao_intercepto.csv", "recalibracao")
copiar("ml/saidas/shap_principal_vs_mice.csv", "shap_principal_vs_mice")
copiar("resultados/sensibilidades.csv", "sensibilidades", c("definicao", "n", "pct_mais_60d", "ic95_inf", "ic95_sup", "mediana_dias", "p25", "p75"))
copiar("ml/saidas/poshoc_or_novas.csv", "poshoc_or")
copiar("ml/saidas/poshoc_desempenho_bootstrap.csv", "poshoc_desempenho")
copiar("ml/saidas/poshoc_variancia_hospital.csv", "poshoc_variancia")
copiar("resultados/fig2_contrafactual_principal.csv", "sarima_contrafactual")
copiar("resultados/fluxograma_contagens.csv", "fluxograma")
cat("Concluído.\n")
